# Dotfiles

Personal dotfiles managed with [GNU Stow](https://www.gnu.org/software/stow/) and Git.

[简体中文](README.zh-CN.md)

## Overview

This repository stores my Linux desktop and development environment configuration.
It is mainly designed for Arch-based systems, uses `paru` for package
installation, and deploys files as symlinks through GNU Stow.

The bootstrap script is intentionally opinionated: it installs packages, sets up
Fish, deploys symlinks, and leaves private machine-specific files out of the
repository.

## Structure

```text
~/dotfiles/
├── home/          # deployed to $HOME
│   ├── .npmrc
│   └── .local/bin/
├── config/        # deployed to $HOME/.config
│   ├── fish/
│   ├── nvim/
│   ├── kitty/
│   ├── alacritty/
│   └── ...
├── setup.sh       # bootstrap script for new machines
└── README.md
```

## Quick Start

On a new Arch-based machine:

```bash
curl -fsSL https://raw.githubusercontent.com/chengongliang/dotfiles/main/setup.sh | bash
```

By default, the script clones this repository into `~/dotfiles`. To use another
directory:

```bash
curl -fsSL https://raw.githubusercontent.com/chengongliang/dotfiles/main/setup.sh | bash -s -- ~/src/dotfiles
```

What the script does:

- Installs `paru` if it is missing.
- Installs packages with `paru`.
- Installs `g`, `lms`, Fish plugins, and `fnm` when missing.
- Clones the repository.
- Backs up existing non-symlink targets with a `.prestow.<timestamp>` suffix.
- Deploys `home/` to `$HOME` and `config/` to `$HOME/.config`.
- Attempts to set Fish as the default shell.

## Manual Install

Install the required tools first:

```bash
sudo pacman -S --needed git stow
```

Clone:

```bash
git clone git@github.com:chengongliang/dotfiles.git ~/dotfiles
cd ~/dotfiles
```

Preview the symlink plan:

```bash
stow --simulate -t ~ home
stow --simulate -t ~/.config config
```

Deploy:

```bash
cd ~/dotfiles
stow -t ~ home
stow -t ~/.config config
```

## What's Included

| Area | Config |
| --- | --- |
| Shell | Fish, Fisher plugins, `fnm`, `g`, `zoxide`, `fzf` |
| Editors | Neovim, micro, Zed |
| Terminals | Kitty, Alacritty, Ghostty |
| Zellij | Explicit keybindings, strider filepicker, session-manager welcome screen |
| Window manager | niri |
| Lock screen | optional hyprlock with Hyprlock-Dots Layout 12; noctalia fallback elsewhere |
| CLI tools | btop, bottom, fastfetch, lazygit, yazi, paru |
| Git | XDG global ignore file (identity/proxy config is local-only) |

### Lock screen

`config/hypr/` adapts [Hyprlock-Dots Layout 12](https://github.com/mahaveergurjar/Hyprlock-Dots#layout-12).
The original starry wallpaper has a blurred left panel for the clock, date,
username, password field, and media card. It does not follow the noctalia desktop wallpaper.

This is an **optional** component, enabled only on machines that use it:
`setup.sh` asks once (or force it with `WITH_HYPR=1`); when disabled it skips
the `hyprlock`/font packages and stows the config with `--ignore='^hypr$'`.
The niri keybind always points at `~/.config/niri/scripts/lock.sh`, a small
shim: on machines with the optional config deployed (and `hyprlock` installed)
it runs the hyprlock script, everywhere else it falls back to noctalia's own
lock screen.

The layout uses `ttf-jetbrains-mono-nerd`. The media card reads track and artist
information through `playerctl` and stays hidden when nothing is playing.
Set noctalia's idle `lockCommand` to `~/.config/hypr/scripts/lock.sh` to use the same
layout on idle. Noctalia's own settings are not tracked in this repository.
## Verification

Useful checks after changes:

```bash
bash -n setup.sh
stow --simulate -t ~ home
stow --simulate -t ~/.config config
```

For lock screen script changes:

```bash
bash -n config/hypr/scripts/lock.sh
```

For Fish config changes:

```bash
fish -n config/fish/config.fish
```

For Neovim changes:

```bash
nvim --headless '+Lazy! sync' +qa
```

## Updating

```bash
cd ~/dotfiles
git pull --recurse-submodules
git submodule update --init --recursive
stow -t ~ home
stow -t ~/.config config
```

## Excluded (manual setup)

These files are intentionally not tracked:

- `~/.gitconfig`: Git identity, credential helpers, and proxy settings.
- `~/.config/zed/settings.json`: Private model settings.
- Existing local copies under `home/` are Git-ignored; prepare these files manually on new machines.
- `~/.ssh/`: SSH keys and host-specific SSH config.
- `~/.gnupg/`: GPG keys and trust database.
- `~/.kube/`: Kubernetes credentials and cluster config.
- Tokens, private certificates, cloud credentials, and other secrets.

## Reverting

```bash
cd ~/dotfiles && stow --delete -t ~ home && stow --delete -t ~/.config config
```

Review any `.prestow.<timestamp>` backups before deleting them.
