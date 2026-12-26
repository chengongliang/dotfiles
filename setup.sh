#!/usr/bin/env bash
# ~/dotfiles/setup.sh - Bootstrap a new machine with dotfiles
set -euo pipefail

RED='\033[0;31m'
GREEN='\033[0;32m'
CYAN='\033[0;36m'
NC='\033[0m'

echo -e "${CYAN}=== Dotfiles Bootstrap ===${NC}"

# --- 0. Optional Hyprlock lock screen (config/hypr/) ---
# config/hypr/（Hyprlock-Dots Layout 12 锁屏）是可选项，只在需要的机器上启用。
# 环境变量可跳过询问：WITH_HYPR=1 启用，WITH_HYPR=0 跳过；未设置时交互询问。
WITH_HYPR="${WITH_HYPR:-}"
if [[ -z "$WITH_HYPR" ]]; then
    answer=""
    read -r -p "Install optional Hyprlock lock screen (config/hypr)? [y/N] " answer < /dev/tty 2>/dev/null || true
    [[ "${answer,,}" == y* ]] && WITH_HYPR=1 || WITH_HYPR=0
fi

# --- 1. Install paru (AUR helper) if missing ---
if ! command -v paru &>/dev/null; then
    echo -e "${CYAN}Installing paru (AUR helper)...${NC}"
    sudo pacman -S --needed --noconfirm base-devel git
    git clone https://aur.archlinux.org/paru.git /tmp/paru
    cd /tmp/paru && makepkg -si --noconfirm && cd -
    rm -rf /tmp/paru
fi

# --- 2. Install all packages ---
# NOTE: 包名已逐一核对存在性。底部工具是 bottom(非 bottom-git,AUR 上的 -git 版已废弃)。
PACKAGES=(
    # Core
    stow git

    # Shell + tools
    fish eza fzf zoxide

    # Editor
    neovim

    # Terminals (three of them, keep all)
    kitty kitty-shell-integration kitty-terminfo
    alacritty
    ghostty ghostty-shell-integration ghostty-terminfo

    # Multiplexers
    zellij

    # Herdr (agent multiplexer, AUR)
    herdr

    # System / tools
    btop
    fastfetch
    lazygit
    micro
    bottom
    yazi
    niri
    zed

    # Desktop shell（niri 的 bar / 面板 / 剪贴板 / 锁屏）
    # noctalia 是 Rust 版；旧 Quickshell/QML 版叫 noctalia-shell，勿混用。
    # noctalia 来自 CachyOS 仓库，纯 Arch 需从 AUR 或上游安装。
    # 可选：cachyos-niri-noctalia 提供 CachyOS 的 niri 默认配置与主题。
    noctalia
    # 托盘 quick panel（AUR），patches/apply-magpie-no-niri-panel.sh 针对它
    magpie-bin

    # fcitx5 输入法（中文引擎用 rime，classicui.conf 由 config/fcitx5/conf/ 部署）
    fcitx5 fcitx5-qt fcitx5-gtk fcitx5-configtool fcitx5-rime
    # mellow-wechat 主题来源，PNG 转换由 patches/ 脚本完成
    fcitx5-mellow-themes-git
    # patches/apply-fcitx5-mellow-wechat-theme.sh 需要 svg -> png
    librsvg

    # python：patches/restore-noctalia-workspace-icons.py 需要（tomllib 需 3.11+）
    python

    # Screenshot + annotation（niri ALT+Shift+X 直接复制 / ALT+Shift+S 标注）
    # mark-shot-bin（AUR，预编译）替代 grim + slurp + satty
    wl-clipboard
    mark-shot-bin

    # 字体：ttf-wps-fonts 提供 Segoe UI / Segoe MDL2 Assets（AUR），
    # noto-fonts-cjk 提供中文字形
    ttf-wps-fonts noto-fonts-cjk
)

# 可选包：仅在 WITH_HYPR=1 时安装
OPTIONAL_PACKAGES=(
    # Layout 12：Nerd Font 提供界面字体和图标，playerctl 读取播放器信息。
    hyprlock
    ttf-jetbrains-mono-nerd
    playerctl
)

echo -e "${CYAN}Installing packages via paru...${NC}"
sudo paru -S --noconfirm --needed "${PACKAGES[@]}"

if [[ "$WITH_HYPR" == 1 ]]; then
    echo -e "${CYAN}Installing optional Hyprlock lock screen packages...${NC}"
    sudo paru -S --noconfirm --needed "${OPTIONAL_PACKAGES[@]}"
fi

# --- 2b. g（Go 版本管理器） ---
# 非官方包，通过官方安装脚本安装到 ~/.g。fish 配置中 source ~/.g/env.fish。
if ! command -v g &>/dev/null && [ ! -d "$HOME/.g" ]; then
    echo -e "${CYAN}Installing g (Go version manager)...${NC}"
    curl -fsSL https://raw.githubusercontent.com/stefanmaric/g/main/install.sh | bash -s -- -y 2>/dev/null || true
fi

# --- 2c. LM Studio CLI (lms) ---
# 非官方包，通过官方脚本安装到 ~/.lmstudio/bin。fish 配置中已加入该 PATH。
if ! command -v lms &>/dev/null && [ ! -d "$HOME/.lmstudio/bin" ]; then
    echo -e "${CYAN}Installing LM Studio CLI (lms)...${NC}"
    curl -fsSL https://raw.githubusercontent.com/lmstudio-ai/lms/main/scripts/install.sh | bash 2>/dev/null || true
fi

# --- 3. Install Fish plugins ---
if command -v fish &>/dev/null; then
    echo -e "${CYAN}Installing Fish plugins...${NC}"
    fish -c "curl -sL https://git.io/fisher | source && fisher install jorgebucaran/fisher" 2>/dev/null || true
    fish -c "fisher install tuvistavie/fish-autopair" 2>/dev/null || true
fi

# --- 4. Install fnm (Node version manager) ---
if ! command -v fnm &>/dev/null; then
    echo -e "${CYAN}Installing fnm...${NC}"
    curl -fsSL https://fnm.vercel.app/install | bash -s -- --skip-shell 2>/dev/null || true
fi

# --- 5. Clone dotfiles ---
DOTFILES_DIR="${1:-$HOME/dotfiles}"
if [ ! -d "$DOTFILES_DIR/.git" ]; then
    if [ -d "$DOTFILES_DIR" ]; then
        echo -e "${RED}$DOTFILES_DIR exists but is not a git repo.${NC}"
        exit 1
    fi
    echo -e "${CYAN}Cloning dotfiles...${NC}"
    git clone git@github.com:chengongliang/dotfiles.git "$DOTFILES_DIR"
fi

cd "$DOTFILES_DIR"

# --- 6. Deploy symlinks ---
# 若目标位置已存在非符号链接文件/目录（旧配置），stow 会冲突。
# 备份后替换，避免阻塞部署。
backup_existing() {
    local target="$1"
    if [ -e "$target" ] && [ ! -L "$target" ]; then
        local bk="${target}.prestow.$(date +%Y%m%d%H%M%S)"
        echo -e "${CYAN}Backing up existing $target → $bk${NC}"
        mv "$target" "$bk"
    fi
}

echo -e "${CYAN}Deploying home dotfiles (.npmrc, .local/bin)...${NC}"
for f in .gitconfig .npmrc; do
    backup_existing "$HOME/$f"
done
stow --no-folding -t "$HOME" home

echo -e "${CYAN}Deploying XDG config (~/.config/)...${NC}"
# 对 config/ 下的每个 app 目录，备份本地已存在的同名目录/文件；
# 未启用可选的 hyprlock 锁屏时跳过 config/hypr/。
for app in $(find config -maxdepth 1 -mindepth 1 -type d -printf '%f\n'); do
    [[ "$WITH_HYPR" == 0 && "$app" == "hypr" ]] && continue
    backup_existing "$HOME/.config/$app"
done

# fcitx5 的 conf/ 里混着运行时数据（cached_layouts、kimpanel.conf、各输入法配置）。
# 若 ~/.config/fcitx5/conf 不存在，stow 会把整个目录折叠成指向仓库的符号链接，
# 之后 fcitx5 的运行时写入会直接落到仓库里。预先建好目录即可强制按文件级链接。
mkdir -p "$HOME/.config/fcitx5/conf"

if [[ "$WITH_HYPR" == 1 ]]; then
    stow --no-folding -t "$HOME/.config" config
else
    stow --no-folding --ignore='^hypr$' -t "$HOME/.config" config
fi

# --- 7. Set default shell to fish ---
if [[ "$SHELL" != *fish ]]; then
    echo -e "${CYAN}Setting default shell to fish...${NC}"
    chsh -s /usr/bin/fish 2>/dev/null || echo -e "${RED}chsh failed — run manually: chsh -s /usr/bin/fish${NC}"
fi

# --- Done ---
echo ""
echo -e "${GREEN}=== All done! Symlinks are in place. ===${NC}"
echo ""
echo -e "${CYAN}Post-install steps:${NC}"
echo "  1. Neovim plugins:   nvim --headless '+Lazy! sync' +qa"
echo "  2. SSH keys:         ssh-keygen or copy manually"
echo "  3. GPG keys:         gpg --import or gpg --gen-key"
echo "  4. Kube config:      place ~/.kube/config"
echo "  5. Optional Hyprlock lock screen: re-run WITH_HYPR=1 ./setup.sh (idempotent)"
echo "  6. External patches (手动执行，见 patches/):"
echo "       patches/apply-magpie-no-niri-panel.sh"
echo "       patches/apply-magpie-panel-keep-open.sh"
echo "       patches/restore-noctalia-workspace-icons.py"
echo "       patches/apply-fcitx5-mellow-wechat-theme.sh   # mellow-wechat 主题转 PNG，兼容微信候选窗"
echo "       patches/apply-niri-keyboard-wake.sh           # 锁屏/息屏时键盘唤醒，需已解压的 niri 源码"
echo ""
echo -e "${CYAN}To undo symlinks:${NC}"
echo "  cd ~/dotfiles && stow --delete -t ~ home && stow --delete -t ~/.config config"
