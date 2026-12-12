#!/usr/bin/python3
"""niri 动态浮动脚本（dynamic open-float）。

Firefox/Zen 系应用先以占位标题打开窗口、之后才更新标题，导致 niri
window-rule 的 open-floating 按 title 匹配不到（见 niri FAQ）。本脚本
监听 niri IPC 事件流，只在新窗口的标题/应用 ID 初始化阶段匹配浮动
规则；最多等待 10 秒，首个非占位标题匹配完成后不再处理该窗口。
收到完整窗口快照后，只有事件流中首次出现的新窗口 ID 才参与匹配；
连接时已有的窗口、断线重连的窗口均不处理，普通标签页不会被视为新窗口。
改写自官方方案：
https://github.com/niri-wm/niri/discussions/1599

由 autostart.kdl 通过 spawn-sh-at-startup 启动。规则列表 RULES（见下方）
的语义等同 niri 配置里的 window-rule {}（match 任一命中且不命中 exclude），
另支持 size=（浮动后固定尺寸）、center=True（浮动后居中到所在显示器）与
follow=True（持续跟随：保持浮动，并在每次窗口尺寸变化后重新居中）。
"""

import fcntl
import glob
import json
import os
import re
import subprocess
import sys
import time
from dataclasses import dataclass, field
from socket import AF_UNIX, SHUT_WR, socket


@dataclass(kw_only=True)
class Match:
    title: str | None = None
    app_id: str | None = None

    def matches(self, window) -> bool:
        if self.title is None and self.app_id is None:
            return False
        matched = True
        if self.title is not None:
            matched &= re.search(self.title, window.get("title") or "") is not None
        if self.app_id is not None:
            matched &= re.search(self.app_id, window.get("app_id") or "") is not None
        return matched


@dataclass
class Rule:
    match: list[Match] = field(default_factory=list)
    exclude: list[Match] = field(default_factory=list)
    # 浮动后把窗口调整到固定尺寸（逻辑像素），如 size=(950, 970)
    size: tuple[int, int] | None = None
    # 浮动后在窗口所在显示器内居中
    center: bool = False
    # 匹配后直接关闭窗口（用于钉钉透明覆盖层等无功能、
    # 且经 xwayland-satellite 丢失 input region 而遮挡点击的弹层）
    close: bool = False
    # close 仅对窗口尺寸命中白名单时生效：钉钉 title 同名的窗口里有
    # 交互弹窗（如表情面板 514x334），不能一刀切
    close_sizes: tuple[tuple[int, int], ...] | None = None
    # 匹配后把焦点还给上一个窗口。只在该窗口仍是焦点时才动手，
    # 避免事件延迟到窗口已关闭、niri 已自行回退后再多退一个窗口。
    refocus: bool = False
    # follow：窗口打开后会自己 resize（Little Zen 680x66 → 1200x800），
    # 需要持续监听：保持浮动，并在每次尺寸变化后重新居中。
    follow: bool = False

    def matches(self, window) -> bool:
        if len(self.match) > 0 and not any(m.matches(window) for m in self.match):
            return False
        if any(m.matches(window) for m in self.exclude):
            return False
        return True


# 在这里添加规则，一个 Rule() = 一个 window-rule {}
RULES = [
    # Zen 后台打开的「扩展：…」窗口（title 形如
    # "扩展： (Vimium C - 全键盘操作浏览器) - — Zen Browser"，存活不到 1 秒）。
    # 它会把 zen 主窗口一起激活，niri 于是切到 zen 所在工作区；弹回焦点即可。
    Rule([Match(title=r"^扩展：", app_id=r"^zen$")], refocus=True),
    # ZenLittleWindow.sys.mjs 的网页小窗默认尺寸（逻辑像素）
    Rule(
        [Match(title=r" — (?:Zen 小窗|Little Zen)$", app_id=r"^zen$")],
        size=(1200, 800),
        follow=True,
    ),
    # Zen OAuth 授权弹窗，如 "Authorize - LINUX DO Connect — Zen Browser"
    Rule(
        [Match(title=r"^Authorize\b", app_id=r"^zen$")],
        size=(950, 970),
        center=True,
    ),
    # Zen Bitwarden 密码管理器弹窗（同样存在标题延迟设置的问题）
    Rule([Match(title=r"[Bb]itwarden", app_id=r"^zen$")]),
    # Zen Little Zen（1.25b+）浮窗：标题 "Little Zen"（地址栏形态）或
    # "<页面标题> — Little Zen"（展开后）。初始 680x66，导航后 Zen 自己
    # resize 到上次尺寸（默认 1200x800）。Wayland 下 window.moveTo 无效，
    # 展开后不会自动居中，靠 follow 持续补 center-window。
    Rule([Match(title=r"^(?:Zen 小窗|Little Zen)$", app_id=r"^zen$")], follow=True),
    # 钉钉透明覆盖层 / toast 载体（title 与 app-id 同名）：经 xwayland-satellite
    # 丢失 X11 input region，整层悬浮挡住主窗口点击，只能等它自动消失。
    # 直接关闭（钉钉自身几秒后也会销毁它，提前关闭无副作用）。
    # 仅关已知尺寸：1280x900 主覆盖层、220x70 小 toast 条；
    # 同 title 的交互弹窗（表情面板 514x334 等）不关。
    #
    # 【临时停用 2026-09-28】疑似误关 @人候选弹窗（title 同名、尺寸疑似
    # 撞上 220x70 白名单）。先停用自动关闭，确认精确白名单后再恢复。
    # Rule(
    #     [Match(title=r"^com\.alibabainc\.dingtalk$", app_id=r"^com\.alibabainc\.dingtalk$")],
    #     close=True,
    #     close_sizes=((1280, 900), (220, 70)),
    # ),
]

INITIALIZATION_TIMEOUT = 10.0
PLACEHOLDER_TITLES = {
    "",
    "zen",
    "zen browser",
    "about:blank",
    "about:blank — zen browser",
}


def resolve_niri_socket() -> str | None:
    """定位 niri IPC socket。

    优先使用 NIRI_SOCKET；systemd 用户服务可能在会话环境导入之前就已启动，
    而进程环境不会随 manager 环境更新，此时回退到 XDG_RUNTIME_DIR 下
    最新创建的 niri.*.sock。每次重试都会重新探测。
    """
    if path := os.environ.get("NIRI_SOCKET"):
        return path
    runtime_dir = os.environ.get("XDG_RUNTIME_DIR") or f"/run/user/{os.getuid()}"
    candidates = glob.glob(os.path.join(runtime_dir, "niri.*.sock"))
    if not candidates:
        return None
    return max(candidates, key=os.path.getmtime)


def niri_json(*args):
    """执行 niri msg --json <args> 并解析输出。"""
    r = subprocess.run(
        ["niri", "msg", "--json", *args], capture_output=True, text=True
    )
    return json.loads(r.stdout)


def niri_action(*args):
    subprocess.run(
        ["niri", "msg", "action", *args],
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
    )


def find_window(window_id: int):
    return next(
        (window for window in niri_json("windows") if window["id"] == window_id),
        None,
    )


def focus_previous_if_focused(window_id: int) -> None:
    """把焦点还给上一个窗口，仅当 window_id 仍是焦点窗口时。"""
    # zen 在后台打开「扩展：…」窗口时会顺手激活主窗口，niri 跟着切走工作区；
    # 那个窗口往往不到 1 秒就自己关掉，事件若延迟到关闭之后，niri 已经回退过
    # 一次，此时再退一次会落到更早的窗口上。
    focused = next((w for w in niri_json("windows") if w.get("is_focused")), None)
    if focused is not None and focused["id"] == window_id:
        niri_action("focus-window-previous")


def float_window(window_id: int) -> None:
    # move-window-to-floating 对已浮动窗口是 no-op（非 toggle），可安全重复调用
    niri_action("move-window-to-floating", "--id", str(window_id))


def resize_window(window_id: int, size: tuple[int, int]) -> tuple[int, int] | None:
    window = find_window(window_id)
    if window is None:
        return None
    workspace = next(
        (
            workspace
            for workspace in niri_json("workspaces")
            if workspace["id"] == window.get("workspace_id")
        ),
        None,
    )
    if workspace is None:
        return None
    output = niri_json("outputs").get(workspace.get("output"))
    logical = output.get("logical") if output else None
    if logical is None:
        return None

    width = max(1, min(size[0], int(logical["width"]) - 40))
    height = max(1, min(size[1], int(logical["height"]) - 40))
    niri_action("set-window-width", "--id", str(window_id), str(width))
    niri_action("set-window-height", "--id", str(window_id), str(height))
    return width, height


def center_window(window_id: int, size: tuple[int, int] | None) -> None:
    try:
        deadline = time.monotonic() + 1.0
        window = find_window(window_id)
        while window is not None:
            size_ready = size is None or tuple(window["layout"]["window_size"]) == size
            if window.get("is_floating") and size_ready:
                break
            if time.monotonic() >= deadline:
                break
            time.sleep(0.05)
            window = find_window(window_id)
        if window is not None and window.get("is_floating"):
            niri_action("center-window", "--id", str(window_id))
    except Exception as error:
        print(f"center window {window_id} error: {error}", flush=True)


def apply_rule(window_id: int, rule: Rule) -> None:
    if rule.close:
        if rule.close_sizes is not None:
            window = find_window(window_id)
            if window is None:
                return
            size = tuple(window.get("layout", {}).get("window_size") or ())
            if size not in rule.close_sizes:
                return
        # 略作延迟，让提示文字短暂可见后再关闭（不阻塞主循环太久）
        time.sleep(0.5)
        niri_action("close-window", "--id", str(window_id))
        return
    if rule.refocus:
        focus_previous_if_focused(window_id)
        return
    float_window(window_id)
    size = resize_window(window_id, rule.size) if rule.size else None
    if rule.center:
        center_window(window_id, size)


def apply_follow_rule(window, windows) -> None:
    """保持窗口浮动，并在尺寸变化后重新居中（Little Zen 地址栏 ↔ 页面）。"""
    window_id = window["id"]
    previous = windows.get(window_id) or {}
    if not window.get("is_floating"):
        # 事件流很密，move-window-to-floating 对已浮动窗口虽是 no-op，
        # 也别每个事件都 fork 一次 niri。
        float_window(window_id)
        window["is_floating"] = True

    size = tuple((window.get("layout") or {}).get("window_size") or ())
    previous_size = tuple(previous.get("follow_size") or ())
    now = time.monotonic()
    if size:
        window["follow_size"] = size
    elif previous_size:
        window["follow_size"] = previous_size

    if size and (not previous_size or size != previous_size):
        # 首次出现立即居中；之后等 120ms 让 resize 落定再居中，避免
        # 连续 resize 事件把窗口来回搬。
        window["center_due"] = now if not previous_size else now + 0.12
    else:
        window["center_due"] = previous.get("center_due")

    due = window.get("center_due")
    if due is not None and now >= due:
        niri_action("center-window", "--id", str(window_id))
        window["center_due"] = None


def update_matched(window, windows, *, allow_new: bool = False) -> None:
    now = time.monotonic()
    previous_window = windows.get(window["id"])
    deadline = previous_window.get("match_deadline") if previous_window else None
    if previous_window is None and allow_new:
        deadline = now + INITIALIZATION_TIMEOUT
    window["match_deadline"] = deadline
    if not window.get("app_id"):
        return

    matched_rule = next((rule for rule in RULES if rule.matches(window)), None)
    if matched_rule is not None and matched_rule.follow:
        # follow 规则不受 10s 初始化窗口限制：Little Zen 打开后还会从
        # 地址栏条展开成页面窗口。
        window["match_deadline"] = None
        apply_follow_rule(window, windows)
        if matched_rule.size and not (previous_window or {}).get("page_sized"):
            resize_window(window["id"], matched_rule.size)
        window["page_sized"] = matched_rule.size is not None
        return

    if deadline is None or now >= deadline:
        window["match_deadline"] = None
        return

    if matched_rule is None:
        title = (window.get("title") or "").strip().casefold()
        if title not in PLACEHOLDER_TITLES:
            window["match_deadline"] = None
        return

    window["match_deadline"] = None
    apply_rule(window["id"], matched_rule)


def main() -> None:
    while True:
        try:
            windows: dict = {}
            snapshot_received = False
            socket_path = resolve_niri_socket()
            if socket_path is None:
                raise RuntimeError(
                    "NIRI_SOCKET not set and no niri.*.sock found in XDG_RUNTIME_DIR"
                )
            # systemd 启动的服务环境里没有 NIRI_SOCKET，导出给 niri msg 子进程
            os.environ["NIRI_SOCKET"] = socket_path
            niri_socket = socket(AF_UNIX)
            niri_socket.connect(socket_path)
            file = niri_socket.makefile("rw")
            _ = file.write('"EventStream"')
            file.flush()
            niri_socket.shutdown(SHUT_WR)
            for line in file:
                event = json.loads(line)
                if changed := event.get("WindowsChanged"):
                    # 配置重载等时机发来的全量窗口快照
                    windows = {win["id"]: win for win in changed["windows"]}
                    snapshot_received = True
                    print(
                        f"watching {len(windows)} existing windows; "
                        "floating only newly opened windows",
                        flush=True,
                    )
                elif changed := event.get("WindowOpenedOrChanged"):
                    win = changed["window"]
                    update_matched(
                        win,
                        windows,
                        allow_new=snapshot_received and win["id"] not in windows,
                    )
                    windows[win["id"]] = win
                elif changed := event.get("WindowClosed"):
                    windows.pop(changed["id"], None)
                elif changed := event.get("WindowsDeleted"):
                    # 兼容旧版事件名
                    windows.pop(changed["id"], None)
        except Exception as e:
            print(f"event stream error: {e}, retrying in 5s", flush=True)
            time.sleep(5)


if __name__ == "__main__":
    # 单实例锁：避免重复运行多个监听
    lock = open("/tmp/niri-dynamic-float.lock", "w")
    try:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
    except BlockingIOError:
        print("another instance is running, exit", flush=True)
        sys.exit(0)

    main()
