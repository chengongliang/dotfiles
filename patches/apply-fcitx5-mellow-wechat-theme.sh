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
# 为什么还要自己生成 radio.png / arrow.png：
# 上游 theme.conf 的 [Menu/CheckBox] 和 [Menu/SubMenu] 引用了 radio.svg / arrow.svg，
# 但仓库里从来没这两个文件（37 个 commit 全历史都没有），10 个主题全都这样引用。
# fcitx5 classicui 走 cairo+librsvg，SVG 加载失败时会 fallback 成纯色矩形，不至于崩；
# 微信内嵌的那份 Qt 没编译 QtSvg，直接读不到 → 菜单里的单选框和子菜单箭头是空白。
# 所以这里按同样的几何自己生成一对 PNG：圆点 24x24、箭头 6x12，与 fcitx5 自带
# default 主题的图标逐像素一致（magick compare AE = 0），只是颜色按主题明暗单独选。
#
# 为什么不直接拷贝 /usr/share/fcitx5/themes/default/radio.svg：
# default 的图标写死 #c0c0c0，在浅色面板 #f9f9f9 上对比度只有 1.73:1（几乎看不见），
# 在暗色面板 #1e2022 上才是正常的 8.98:1。所以明暗两套要各用各的颜色，
# 不能在仓库里存一份二进制、也不适合从别处拷。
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

# 菜单图标颜色：按候选窗里的文字颜色（InputPanel/NormalColor）走，
# 保证和候选词同深同浅。浅色主题 #000000 直接用会太重（像实心圆盘），
# 取 #5f6368（Google Material 的次级文字灰）：在 #f9f9f9 面板上 5.75:1，够醒目但不抢眼。
# 深色主题用 #bcbcbc，与它的 NormalColor 一致，#1e2022 面板上 8.61:1。
ICON_COLOR_LIGHT="#5f6368"
ICON_COLOR_DARK="#bcbcbc"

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
            if [[ -f "$dst/radio.png" && -f "$dst/arrow.png" ]]; then
                patch+="；菜单图标已就位"
            else
                patch+="；菜单图标缺失（子菜单箭头/单选框空白）"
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

# 生成菜单图标 PNG。几何照抄 fcitx5 自带 default 主题：
#   radio.svg  24x24，viewBox 0 0 6.35 6.35，圆心 (3.175,3.175) r=1.0583334
#   arrow.svg   6x12，viewBox 0 0 1.5875 3.175，三角形 (0,0)-(1.5875,1.5875)-(0,3.175)
# 与 default 的图标逐像素一致（magick compare AE = 0），只把写死的 #c0c0c0 换成主题色。
emit_icon() {
    local kind="$1" dest="$2" color="$3"
    local svg
    case "$kind" in
        radio) svg='<svg xmlns="http://www.w3.org/2000/svg" width="24" height="24" viewBox="0 0 6.35 6.35"><circle cx="3.175" cy="3.175" r="1.0583334" fill="'"$color"'"/></svg>' ;;
        arrow) svg='<svg xmlns="http://www.w3.org/2000/svg" width="6" height="12" viewBox="0 0 1.5875 3.175"><path d="M 0,0 1.5875,1.5875 0,3.175 z" fill="'"$color"'"/></svg>' ;;
        *) echo "emit_icon: 未知图标类型 $kind" >&2; return 1 ;;
    esac
    printf '%s' "$svg" | rsvg-convert -o "$dest" -
}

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

    # 菜单图标：同样走 PNG（微信内嵌 Qt 读不了 SVG），几何跟 default 主题一致。
    icon_color="$ICON_COLOR_LIGHT"
    [[ "$t" == "$DARK_THEME" ]] && icon_color="$ICON_COLOR_DARK"
    emit_icon radio  "$dst/radio.png"   "$icon_color"
    emit_icon arrow  "$dst/arrow.png"   "$icon_color"

    # theme.conf 里把 Image=panel.svg / Image=highlight.svg / Image=radio.svg /
    # Image=arrow.svg 都换成对应的 .png
    sed -i -E 's@^Image=(panel|highlight|radio|arrow)\.svg$@Image=\1.png@' "$dst/theme.conf"

    # 防御：AUR 的 PKGBUILD 用 `find . -name "*mellow-*" -type d` 全量 cp，
    # mellow-2x/ 里的同名主题会覆盖 1x 版本（顺序取决于 readdir，不稳定）。
    # 被覆盖后 panel.svg 是 62x62、Margin 是 30，在本机（niri/Wayland，1.25/1.75
    # 分数缩放）下候选窗会大一圈。2x 素材是给 X11 HiDPI 补的，Wayland 由
    # classicui 自己缩放，该用 1x。这里直接比对边距拦截。
    if ! grep -qE '^Left=15$' "$dst/theme.conf"; then
        echo "警告: $t 的 Margin Left 不是 15，疑似被 mellow-2x 覆盖（AUR 打包顺序问题）" >&2
        echo "      用 2x 素材在 Wayland 下候选窗会偏大，建议重装 AUR 包再跑本脚本" >&2
    fi

    echo "已安装 $t -> $dst（panel $(wc -c < "$dst/panel.png")B / highlight $(wc -c < "$dst/highlight.png")B / radio $(wc -c < "$dst/radio.png")B / arrow $(wc -c < "$dst/arrow.png")B）"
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
