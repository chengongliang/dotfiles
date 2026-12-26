#!/usr/bin/env bash
# 给 Spicetify 2.x 的 Hazy 主题补回 Spotify 1.3.8 的模糊封面背景。
# 只更新 Hazy/user.css 的标记区块，保留其余自定义样式，不改变当前主题。
# 用法：./apply-spotify-hazy-background.sh [--revert]
# Spotify/主题更新后可重跑。脚本不重启 Spotify，重新打开客户端即可载入。
set -euo pipefail

case "${1:-}" in
    ''|--revert) ;;
    *) printf '用法：%s [--revert]\n' "$0" >&2; exit 2 ;;
esac
(( $# <= 1 )) || exit 2

fail() { printf '错误：%s\n' "$*" >&2; exit 1; }
[[ "$(spicetify config current_theme)" == Hazy ]] || fail '当前主题不是 Hazy。'
[[ "$(spicetify config inject_css)" == 1 ]] || fail 'Hazy 的 CSS 注入未启用。'
css="$(spicetify path -s css)"
[[ -f "$css" ]] || fail "找不到 Hazy 样式：$css"
patch="$(dirname "$(realpath "$0")")/spotify-hazy-background.css"

# 按字节替换标记区块，不覆盖用户原来的 @import/CSS，也不破坏符号链接。
python3 - "$css" "$patch" "${1:-}" <<'PY'
from pathlib import Path
import sys

css, patch = map(Path, sys.argv[1:3])
revert = sys.argv[3] == "--revert"
begin = b"\n\n/* BEGIN dotfiles: Hazy background */\n"
end = b"/* END dotfiles: Hazy background */\n"
original = css.read_bytes()
base = original
if begin in base or end in base:
    if base.count(begin) != 1 or base.count(end) != 1:
        raise SystemExit(f"补丁标记不完整或重复，未修改：{css}")
    start = base.index(begin)
    finish = base.find(end, start + len(begin))
    if finish == -1:
        raise SystemExit(f"补丁标记顺序有误，未修改：{css}")
    base = base[:start] + base[finish + len(end):]
updated = base if revert else base + begin + patch.read_bytes().rstrip() + b"\n" + end
if updated != original:
    css.write_bytes(updated)
    print(f"已{'移除' if revert else '写入'} Hazy 背景补丁：{css}")
PY

# 即使主题源文件已包含补丁，也刷新已安装的 CSS（Spotify 升级后可能被覆盖）。
spicetify -n refresh
printf '样式已刷新；重新打开 Spotify 后生效。\n'
