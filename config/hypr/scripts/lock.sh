#!/usr/bin/env bash
# niri 和 noctalia 共用的锁屏入口。
set -u

HYPR_DIR="$HOME/.config/hypr"
LOCK_ARGS=(-q -c "$HYPR_DIR/hyprlock.conf" "$@")
if ! command -v playerctl >/dev/null || ! command -v python3 >/dev/null || ! command -v rsvg-convert >/dev/null; then
    exec hyprlock "${LOCK_ARGS[@]}"
fi

MEDIA_DIR=$(mktemp -d "${XDG_RUNTIME_DIR:-/tmp}/hyprlock-layout12.XXXXXXXX") || exec hyprlock "${LOCK_ARGS[@]}"
export HYPRLOCK_MEDIA_CARD="$MEDIA_DIR/card.png"
if ! cp -- "$HYPR_DIR/assets/media-empty.png" "$HYPRLOCK_MEDIA_CARD"; then
    rmdir -- "$MEDIA_DIR"
    unset HYPRLOCK_MEDIA_CARD
    exec hyprlock "${LOCK_ARGS[@]}"
fi

# 独立更新卡片，播放器或网络请求不会挡住锁屏绘制。
python3 "$HYPR_DIR/scripts/layout12-media.py" "$HYPRLOCK_MEDIA_CARD" &
media_pid=$!
lock_pid=''
cleanup() {
    kill "$media_pid" 2>/dev/null || true
    wait "$media_pid" 2>/dev/null || true
    rm -rf -- "$MEDIA_DIR"
}
trap cleanup EXIT
trap '[[ -z $lock_pid ]] || kill -TERM "$lock_pid" 2>/dev/null' HUP INT TERM

# 无 exec 才能在解锁后清理媒体进程和运行时文件。
hyprlock "${LOCK_ARGS[@]}" &
lock_pid=$!
wait "$lock_pid"
