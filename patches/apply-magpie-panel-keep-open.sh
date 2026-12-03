#!/usr/bin/env bash
# 让 magpie 的托盘快速面板（点托盘图标弹出的小窗）不再「失焦即关」。
#
# 背景：panel 是 Wails 窗口，panelOptions 里写死 HideOnFocusLost: true
# （internal/gui/app.go）。Wails 在 Linux 上若认定当前是焦点跟随鼠标的
# 平铺 WM（hyprland/sway/i3），会跳过这一行为：
#   shouldSkipHideOnFocusLost = detectFocusFollowsMouse   (init)
# niri 不在名单里，于是只要焦点被别处拿走（点其他窗口、其他程序弹窗），
# 面板立刻消失，里面的控件根本来不及点。
#
# 做法：detectFocusFollowsMouse 里比较的 "sway" 常量等长换成 "niri"。
# 只改这一处：isTilingWM 的同款比较已被内联到 Wails 的托盘定位里，一并
# 改掉会让定位逻辑把面板挪到屏幕中央，覆盖 niri 窗口规则定的右下角。
#
# 用法：
#   ./apply-magpie-panel-keep-open.sh           # 应用（需要 sudo 写 /usr/bin）
#   ./apply-magpie-panel-keep-open.sh --revert  # 还原（用 /usr/bin/magpie.keep-open-backup）
#
# 生效方式：重启 magpie（托盘菜单 Quit 后重开，或重新登录）。magpie 自动
# 更新会覆盖二进制，升级后重跑本脚本即可。
#
# 注意：跳过 HideOnFocusLost 后，点面板外面不再自动收起；仍需按 Escape
# 或再点一次托盘图标关闭。
set -euo pipefail

BIN="${MAGPIE_BIN:-/usr/bin/magpie}"
BACKUP="$BIN.keep-open-backup"
# detectFocusFollowsMouse 的独有字节序列：cmp "sway" 后面紧跟 hyprland
# 比较，且比较的是 H9 08（另一处内联副本是 H9 10，不能碰）。
# 81 38 "sway" 74 17 eb 1c 48 83 fb 08 75 16 48 b9 "hyprland" 48 39 08 75 07 b8 01
PATTERN='8138737761797417eb1c4883fb08751648b9687970726c616e644839087507b801'

die() { echo "错误：$*" >&2; exit 1; }

applied() { # 补丁已应用：特征串里的 sway 已变成 niri
    python3 - "$BIN" <<'PY'
import sys
data = open(sys.argv[1], 'rb').read()
hit = b'\x81\x38niri\x74\x17\xeb\x1c\x48\x83\xfb\x08\x75\x16\x48\xb9hyprland\x48\x39\x08\x75\x07\xb8\x01'
sys.exit(0 if hit in data else 1)
PY
}

revert() {
    [[ -f "$BACKUP" ]] || die "没有备份 $BACKUP（可重装：paru -S magpie-bin）"
    sudo install -m 755 "$BACKUP" "$BIN.new" && sudo mv "$BIN.new" "$BIN"
    echo "已还原 $BIN。重启 magpie 后恢复原来的失焦即关行为。"
}

apply() {
    [[ -e "$BIN" ]] || die "$BIN 不存在"
    if applied; then
        echo "$BIN 已经打过本补丁，跳过。"
        exit 0
    fi
    tmp="$(mktemp)"
    python3 - "$BIN" "$tmp" "$PATTERN" <<'PY'
import sys
src, dst, pattern = sys.argv[1:4]
pattern = bytes.fromhex(pattern)
data = bytearray(open(src, 'rb').read())
first = data.find(pattern)
if first == -1:
    sys.exit('找不到 detectFocusFollowsMouse 的特征串，magpie 版本可能已变')
if data.find(pattern, first + 1) != -1:
    sys.exit('特征串出现多次，拒绝猜测要改哪一处')
data[first + 2:first + 6] = b'niri'   # cmp $4, "sway" -> cmp $4, "niri"
open(dst, 'wb').write(data)
print(f'已在 {src} 的 {hex(first)} 处把 sway 换成 niri')
PY
    sudo cp -a "$BIN" "$BACKUP"
    chmod +x "$tmp"
    sudo install -m 755 "$tmp" "$BIN.new" && sudo mv "$BIN.new" "$BIN"
    rm -f "$tmp"
    echo "已应用。重启 magpie 后，托盘面板不再因失焦自动关闭。"
}

case "${1:-}" in
    --revert) revert ;;
    "") apply ;;
    *) die "用法：$0 [--revert]" ;;
esac
