#!/usr/bin/env bash
# little-zen.sh — Alt+L 全局唤醒 Zen 的 Little Zen 浮窗（Zen 1.25b+）
#
# 流程：
#   1. 已有 Little Zen 浮窗 → 直接聚焦（真正的「唤醒」，不重复开窗）
#   2. 没有 → 聚焦 Zen 主窗口，用 wtype 向它合成一次 Alt+L（Zen 内置快捷键）
#   3. 等新窗口出现 → 聚焦并居中
#
# 为什么要绕这一圈：Little Zen 只能由 Zen 内部命令 cmd_zenNewLittleWindow
# 创建，没有 CLI 参数，也没有 D-Bus 方法；niri 没有 global shortcuts
# portal，Zen 自带的「从任何应用打开」在 niri 下不生效。wtype 走 Wayland
# 虚拟键盘，不经过 niri 的物理按键绑定，所以不会递归触发 ALT+L。
set -u

XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}"
export XDG_RUNTIME_DIR

# Hermes / ssh 等非图形会话里没有 NIRI_SOCKET / WAYLAND_DISPLAY，按 socket 名回退。
if [[ -z ${NIRI_SOCKET:-} ]]; then
    NIRI_SOCKET=$(ls -t "$XDG_RUNTIME_DIR"/niri.*.sock 2>/dev/null | head -n1) || true
    [[ -n ${NIRI_SOCKET:-} ]] && export NIRI_SOCKET
fi
if [[ -z ${WAYLAND_DISPLAY:-} && -n ${NIRI_SOCKET:-} ]]; then
    # /run/user/1000/niri.wayland-1.1220.sock → wayland-1
    base=${NIRI_SOCKET##*/niri.}
    WAYLAND_DISPLAY=${base%.*}
    export WAYLAND_DISPLAY
fi

if [[ ${LITTLE_ZEN_DEBUG:-} == 1 ]]; then
    set -x
fi

# 连按 / 合成按键递归时只跑一个实例（flock 随进程退出自动释放）。
exec 9>"$XDG_RUNTIME_DIR/little-zen.lock"
flock -n 9 || exit 0

notify() {
    if command -v notify-send >/dev/null 2>&1; then
        notify-send -a "Little Zen" "$1" "$2" >/dev/null 2>&1 || true
    else
        printf 'Little Zen: %s — %s\n' "$1" "$2" >&2
    fi
}

# 输出 "<little-id或-> <main-id或->"。Little Zen 的标题是
# "Little Zen"（地址栏形态）或 "<页面标题> — Little Zen"（展开后）。
read_zen_windows() {
    niri msg --json windows 2>/dev/null | python3 -c '
import json, sys
try:
    windows = json.load(sys.stdin)
except Exception:
    print("- -")
    sys.exit(0)
little = main = None
for w in windows:
    if (w.get("app_id") or "").lower() != "zen":
        continue
    title = (w.get("title") or "").strip()
    if title.endswith("Little Zen"):
        little = little or w["id"]
    else:
        main = main or w["id"]
print(little or "-", main or "-")
'
}

read -r LITTLE MAIN < <(read_zen_windows)
LITTLE=${LITTLE:--}
MAIN=${MAIN:--}

# 1. 已有浮窗：直接唤醒。
if [[ $LITTLE != - ]]; then
    niri msg action focus-window --id "$LITTLE" >/dev/null 2>&1
    exit 0
fi

# 2. 没有浮窗：确保 Zen 主窗口存在并聚焦。
if [[ $MAIN == - ]]; then
    niri msg action spawn -- zen-browser >/dev/null 2>&1
    for _ in $(seq 1 80); do
        sleep 0.1
        read -r LITTLE MAIN < <(read_zen_windows)
        LITTLE=${LITTLE:--}
        MAIN=${MAIN:--}
        # 启动期间若有别的路径先开出了浮窗，也直接接管。
        [[ $LITTLE != - ]] && break
        [[ $MAIN != - ]] && break
    done
    if [[ $LITTLE != - ]]; then
        niri msg action focus-window --id "$LITTLE" >/dev/null 2>&1
        niri msg action center-window --id "$LITTLE" >/dev/null 2>&1
        exit 0
    fi
fi

if [[ $MAIN == - ]]; then
    notify "启动失败" "没有找到 Zen 主窗口"
    exit 1
fi

if ! command -v wtype >/dev/null 2>&1; then
    notify "缺少 wtype" "安装 wtype 后才能从全局快捷键唤醒 Little Zen"
    exit 1
fi

# 3. 聚焦主窗口后立刻发 Alt+L。焦点跟随鼠标只在鼠标移动时生效，
#    这里不发鼠标事件，按键能落在 Zen 上。
niri msg action focus-window --id "$MAIN" >/dev/null 2>&1
# timeout 兜底：Wayland 会话异常时 wtype 可能等键盘 enter 事件等到天荒地老。
timeout 2 wtype -M alt -k l -m alt || {
    notify "按键发送失败" "wtype 无法连接 Wayland 会话（或等待焦点超时）"
    exit 1
}

# 4. 等 Little Zen 出现（冷启动通常 <500ms，最多等 2s）。
for _ in $(seq 1 20); do
    sleep 0.1
    read -r LITTLE MAIN < <(read_zen_windows)
    LITTLE=${LITTLE:--}
    if [[ $LITTLE != - ]]; then
        niri msg action focus-window --id "$LITTLE" >/dev/null 2>&1
        niri msg action center-window --id "$LITTLE" >/dev/null 2>&1
        exit 0
    fi
done

notify "没有打开 Little Zen" "Zen 的快捷键可能被改过（设置 → 快捷键 → 新建 Little 窗口）"
exit 1
