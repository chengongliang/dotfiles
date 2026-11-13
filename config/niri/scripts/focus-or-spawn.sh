#!/bin/bash
# focus-or-spawn.sh — 已有窗口则聚焦，否则启动应用
# Usage: focus-or-spawn.sh <app-id> <command> [resize-width] [resize-height]
#
# 依次尝试：niri 窗口 → 托盘 SNI Activate → spawn。
# 中间一步不能省：对已运行的单实例应用直接 spawn 会拉起完整进程再转发，
# 钉钉 9.0.0 实测 spawn 冷启动 ~2.4s，SNI Activate ~1s。

if [ $# -lt 2 ]; then
    echo "Usage: $0 <app-id> <command> [resize-width] [resize-height]" >&2
    exit 1
fi

APP_ID="$1"
CMD_NAME="$2"
RESIZE_W="${3:-}"
RESIZE_H="${4:-}"

find_window() {
    niri msg --json windows 2>/dev/null | python3 -c "
import json, sys
for w in json.load(sys.stdin):
    if w.get('app_id') == '$APP_ID':
        print(w['id'])
        break
"
}

focus_and_resize() {
    niri msg action focus-window --id "$1"
    if [ -n "$RESIZE_W" ] && [ -n "$RESIZE_H" ]; then
        sleep 0.1
        niri msg action set-window-width "$RESIZE_W" 2>/dev/null
        niri msg action set-window-height "$RESIZE_H" 2>/dev/null
    fi
}

sni_item_for() {
    gdbus call --session --dest org.freedesktop.DBus \
        --object-path /org/freedesktop/DBus \
        --method org.freedesktop.DBus.ListNames 2>/dev/null \
        | python3 -c "
import sys, subprocess, re
for name in re.findall(r\"'([^']+)'\", sys.stdin.read()):
    if not name.startswith('org.kde.StatusNotifierItem-'):
        continue
    try:
        r = subprocess.run(
            ['gdbus', 'call', '--session', '--dest', name,
             '--object-path', '/StatusNotifierItem',
             '--method', 'org.freedesktop.DBus.Properties.Get',
             'org.kde.StatusNotifierItem', 'Id'],
            capture_output=True, text=True, timeout=2
        )
    except Exception:
        continue
    if '$APP_ID' in r.stdout:
        print(name)
        break
"
}

# 轮询等窗口出现，$1 = 轮数（1 轮 ≈ 0.1s）
wait_for_window() {
    local wid
    for _ in $(seq 1 "$1"); do
        sleep 0.1
        wid=$(find_window)
        if [ -n "$wid" ]; then
            focus_and_resize "$wid"
            exit 0
        fi
    done
}

WINDOW_ID=$(find_window)
if [ -n "$WINDOW_ID" ]; then
    focus_and_resize "$WINDOW_ID"
    exit 0
fi

SNI_NAME=$(sni_item_for)
if [ -n "$SNI_NAME" ]; then
    gdbus call --session --dest "$SNI_NAME" \
        --object-path /StatusNotifierItem \
        --method org.kde.StatusNotifierItem.Activate 0 0 >/dev/null 2>&1
    # 等托盘窗口回来，上限 ~1.8s
    wait_for_window 10
fi

# SNI 没应答：应用没在跑或托盘失效，退回 spawn
niri msg action spawn -- "$CMD_NAME" >/dev/null 2>&1
wait_for_window 50
