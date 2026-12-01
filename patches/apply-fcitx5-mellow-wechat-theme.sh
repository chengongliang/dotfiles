#!/usr/bin/env bash
# 把 AUR 包 fcitx5-mellow-themes-git 的 mellow-wechat 主题改造成微信兼容版
# （背景图 SVG -> PNG），安装到 ~/.local/share/fcitx5/themes/ 并设为当前主题。
#
# 为什么背景图必须是 PNG 而不是 SVG：
# 微信 Linux 版静态内嵌了一份 fcitx5-qt（Qt 5.15.14），微信窗口里的候选窗由它自己的
# fcitx::FcitxCandidateWindow 绘制：读 ~/.config/fcitx5/conf/classicui.conf 的 Theme，
# 再到 ~/.local/share/fcitx5/themes/<theme>/theme.conf 找背景图。但这份内嵌 Qt 没编译
# QtSvg（二进制里没有 QSvgRenderer），QPixmap 解不了 SVG，加载失败后回退到 Color 的
# 默认值 #ffffff —— 候选窗变成直角白块，高亮背景也一起丢；而 HighlightCandidateColor
# 仍是 #ffffff，于是第一个候选白底白字、完全看不见。换成 PNG 后（Qt 内置支持），
# fcitx5 classicui（X11/XIM 应用）和微信内嵌的 Qt 都能正常渲染。
#
# 为什么不再在仓库里存 PNG 二进制：
# AUR 包里只有 SVG。用 rsvg-convert 按 SVG 自带的 31x31 尺寸转出来的 PNG，与手工
# 导出的版本逐像素一致（magick compare RMSE = 0），所以这里改成运行时生成，仓库里
# 不再需要跟踪 GIF 时代的二进制文件。AUR 包升级后重跑本脚本即可同步配色。
#
# 明暗两套都处理：classicui.conf 里 Theme=mellow-wechat、DarkTheme=mellow-wechat-dark、
# UseDarkTheme=True，由桌面明暗设置决定用哪套。两个变体必须都转 PNG，否则切到深色
# 时微信候选窗又变白块。
#
# 主题不放 config/ 走 Stow：它覆盖的是 /usr/share 下 AUR 包安装的第三方主题，
# 属于"外部组件的本地修改"，按仓库约定应放在 patches/。
#
# 用法：
#   ./apply-fcitx5-mellow-wechat-theme.sh          # 安装并切换主题
#   ./apply-fcitx5-mellow-wechat-theme.sh --check  # 只报告当前状态，不改文件
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$(readlink -f "$0")")" && pwd)"
THEMES=("mellow-wechat" "mellow-wechat-dark")
SRC_ROOT="/usr/share/fcitx5/themes"
DEST_ROOT="$HOME/.local/share/fcitx5/themes"
CONF_FILE="$HOME/.config/fcitx5/conf/classicui.conf"
LIGHT_THEME="mellow-wechat"
DARK_THEME="mellow-wechat-dark"

CHECK_ONLY=0
[[ "${1:-}" == "--check" ]] && CHECK_ONLY=1

if ! command -v fcitx5 >/dev/null 2>&1; then
    echo "未找到 fcitx5，先安装输入法（如 sudo pacman -S fcitx5 fcitx5-qt fcitx5-chinese-addons）" >&2
    exit 1
fi

if [[ "$CHECK_ONLY" == 1 ]]; then
    echo "源主题目录: $SRC_ROOT"
    for t in "${THEMES[@]}"; do
        if [[ -d "$SRC_ROOT/$t" ]]; then
            src="AUR 已安装"
        else
            src="缺失（sudo pacman -S fcitx5-mellow-themes-git）"
        fi
        dst="$DEST_ROOT/$t"
        if [[ -d "$dst" ]]; then
            if [[ -f "$dst/panel.png" && -f "$dst/highlight.png" ]]; then
                patch="PNG 已就位，微信兼容"
            else
                patch="仍是 SVG，微信里会显示纯白候选窗"
            fi
        else
            patch="未安装补丁版"
        fi
        printf '  %-22s 源: %-38s 本地: %s\n' "$t" "$src" "$patch"
    done
    echo "当前 Theme: $(grep -E '^Theme=' "$CONF_FILE" 2>/dev/null || echo '(classicui.conf 不存在或未设置)')"
    echo "当前 DarkTheme: $(grep -E '^DarkTheme=' "$CONF_FILE" 2>/dev/null || echo '(未设置)')"
    echo "当前 UseDarkTheme: $(grep -E '^UseDarkTheme=' "$CONF_FILE" 2>/dev/null || echo '(未设置)')"
    exit 0
fi

# 依赖检查：rsvg-convert 来自 librsvg，用于 SVG -> PNG
if ! command -v rsvg-convert >/dev/null 2>&1; then
    echo "缺少 rsvg-convert（librsvg），先安装：sudo pacman -S librsvg" >&2
    exit 1
fi

missing=()
for t in "${THEMES[@]}"; do
    [[ -d "$SRC_ROOT/$t" ]] || missing+=("$t")
done
if ((${#missing[@]} > 0)); then
    echo "找不到源主题：${missing[*]}" >&2
    echo "先安装 AUR 包：paru -S fcitx5-mellow-themes-git" >&2
    exit 1
fi

for t in "${THEMES[@]}"; do
    src="$SRC_ROOT/$t"
    dst="$DEST_ROOT/$t"
    mkdir -p "$dst"

    # 复制 theme.conf 及非位图资源（radio.svg / arrow.svg 在菜单里，Qt 会自己渲染
    # 或者降级为纯色，保留原样即可），然后只替换候选窗/高亮两张背景图。
    cp -f "$src/theme.conf" "$dst/theme.conf"
    for extra in "$src"/*.svg; do
        base="$(basename "$extra")"
        case "$base" in
            panel.svg|highlight.svg) continue ;;
        esac
        cp -f "$extra" "$dst/$base"
    done

    # 不传 -w/-h：rsvg-convert 默认按 SVG 自带的尺寸输出（AUR 包是 31x31），
    # 与上游 PNG 逐像素一致。
    for img in panel highlight; do
        rsvg-convert "$src/$img.svg" -o "$dst/$img.png"
    done

    # theme.conf 里把 Image=panel.svg / Image=highlight.svg 换成 .png
    sed -i -E 's@^Image=(panel|highlight)\.svg$@Image=\1.png@' "$dst/theme.conf"

    echo "已安装 $t -> $dst（PNG: panel $(wc -c < "$dst/panel.png") 字节 / highlight $(wc -c < "$dst/highlight.png") 字节）"
done

# 设置明暗双主题；只改这三行，其余 classicui.conf 内容保持不变（可重复执行）。
# 用 --follow-symlinks：classicui.conf 可能由 Stow 符号链接到 dotfiles 仓库，普通 sed -i
# 会“写临时文件再 rename”，把符号链接替换成普通文件，导致 Stow 管理失效、仓库改动丢失。
set_conf() {
    local key="$1" val="$2"
    if [[ -f "$CONF_FILE" ]] && grep -qE "^${key}=" "$CONF_FILE"; then
        sed --follow-symlinks -i -E "s@^${key}=.*@${key}=${val}@" "$CONF_FILE"
    elif [[ -f "$CONF_FILE" ]]; then
        printf '%s=%s\n' "$key" "$val" >> "$CONF_FILE"
    else
        mkdir -p "$(dirname "$CONF_FILE")"
        printf '%s=%s\n' "$key" "$val" > "$CONF_FILE"
    fi
}

set_conf Theme "$LIGHT_THEME"
set_conf DarkTheme "$DARK_THEME"
set_conf UseDarkTheme True
echo "已切换主题: 浅色=$LIGHT_THEME 深色=$DARK_THEME（跟随系统明暗）"

if command -v fcitx5-remote >/dev/null 2>&1 && pgrep -x fcitx5 >/dev/null; then
    fcitx5-remote -r || true
    echo "fcitx5 已重载配置"
fi

echo "完成。微信内嵌的 fcitx5-qt 只在启动时读主题，候选窗没变化就重启微信。"
