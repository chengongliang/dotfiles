#!/usr/bin/env bash
# 安装 fcitx5 的 mellow-wechat 主题（含微信候选窗兼容修复）。
#
# 为什么背景图是 PNG 而不是 SVG：
# 微信 Linux 版静态内嵌了一份 fcitx5-qt（Qt 5.15.14），微信窗口里的候选窗由它自己的
# fcitx::FcitxCandidateWindow 绘制：读 ~/.config/fcitx5/conf/classicui.conf 的 Theme，
# 再到 ~/.local/share/fcitx5/themes/<theme>/theme.conf 找背景图。但这份内嵌 Qt 没编译
# QtSvg（二进制里没有 QSvgRenderer），QPixmap 解不了 SVG，加载失败后回退到 Color 的
# 默认值 #ffffff —— 候选窗变成直角白块，高亮背景也一起丢；而 HighlightCandidateColor
# 仍是 #ffffff，于是第一个候选白底白字、完全看不见。换成 PNG 后（Qt 内置支持），
# fcitx5 classicui（X11/XIM 应用）和微信内嵌的 Qt 都能正常渲染。
#
# 主题文件不放 config/ 走 Stow：它覆盖的是 ~/.local/share/fcitx5/themes/ 下的第三方
# 主题，且 config/fcitx5 会连带接管整个 ~/.config/fcitx5（含输入法 profile），
# 用本脚本单独安装更安全。
#
# 用法：
#   ./apply-fcitx5-mellow-wechat-theme.sh          # 安装主题并切换
#   ./apply-fcitx5-mellow-wechat-theme.sh --check  # 只报告当前状态，不改文件
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$(readlink -f "$0")")" && pwd)"
SRC_DIR="$SCRIPT_DIR/fcitx5-mellow-wechat"
THEME_NAME="mellow-wechat"
THEME_DIR="$HOME/.local/share/fcitx5/themes/$THEME_NAME"
CONF_FILE="$HOME/.config/fcitx5/conf/classicui.conf"

CHECK_ONLY=0
[[ "${1:-}" == "--check" ]] && CHECK_ONLY=1

if ! command -v fcitx5 >/dev/null 2>&1; then
    echo "未找到 fcitx5，先安装输入法（如 sudo pacman -S fcitx5 fcitx5-qt fcitx5-chinese-addons）" >&2
    exit 1
fi

if [[ "$CHECK_ONLY" == 1 ]]; then
    echo "主题目录: $THEME_DIR $([[ -d "$THEME_DIR" ]] && echo '(已存在)' || echo '(缺失)')"
    echo "当前主题: $(grep -E '^Theme=' "$CONF_FILE" 2>/dev/null || echo '(classicui.conf 不存在或未设置)')"
    if [[ -f "$THEME_DIR/panel.png" ]]; then
        echo "微信兼容: PNG 背景已就位"
    else
        echo "微信兼容: 缺少 panel.png（微信里会显示纯白候选窗）"
    fi
    exit 0
fi

[[ -d "$SRC_DIR" ]] || { echo "缺少主题资源目录: $SRC_DIR" >&2; exit 1; }

mkdir -p "$THEME_DIR" "$(dirname "$CONF_FILE")"
cp -f "$SRC_DIR"/* "$THEME_DIR"/
echo "主题已安装到 $THEME_DIR"

# 只改 Theme= 这一行，其余 classicui.conf 内容保持不变（可重复执行）。
if [[ -f "$CONF_FILE" ]] && grep -qE '^Theme=' "$CONF_FILE"; then
    sed -i "s|^Theme=.*|Theme=$THEME_NAME|" "$CONF_FILE"
elif [[ -f "$CONF_FILE" ]]; then
    printf 'Theme=%s\n' "$THEME_NAME" >> "$CONF_FILE"
else
    printf 'Theme=%s\n' "$THEME_NAME" > "$CONF_FILE"
fi
echo "已切换主题: $THEME_NAME"

if command -v fcitx5-remote >/dev/null 2>&1 && pgrep -x fcitx5 >/dev/null; then
    fcitx5-remote -r || true
    echo "fcitx5 已重载配置"
fi

echo "完成。微信内嵌的 fcitx5-qt 只在启动时读主题，候选窗没变化就重启微信。"
