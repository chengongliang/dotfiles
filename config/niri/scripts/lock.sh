#!/usr/bin/env bash
# ============================================================
#  lock.sh — niri 统一锁屏入口（Mod+Alt+L）
#  锁屏后端按机器自动选择：
#  1) 本机有 ~/.config/hypr/scripts/lock.sh（Win11 风格 hyprlock 锁屏，
#     不在本仓库管理，属机器本地配置）且装有 hyprlock 时，走它；
#  2) 其余情况回退到 noctalia 自带锁屏。
# ============================================================
set -u

HYPR_LOCK_SH="$HOME/.config/hypr/scripts/lock.sh"

if [[ -x "$HYPR_LOCK_SH" ]] && command -v hyprlock &>/dev/null; then
    exec "$HYPR_LOCK_SH"
fi

exec noctalia msg session lock
