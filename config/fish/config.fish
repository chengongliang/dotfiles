# Cachyos 默认 fish 配置（提供 PATH、补全等基础环境）
source /usr/share/cachyos-fish-config/cachyos-config.fish

# g（Go 版本管理器）环境
if test -s "$HOME/.g/env.fish"; and source "$HOME/.g/env.fish"; end

# 覆盖 greeting：按终端宽度自适应显示 fastfetch，避免半屏/窄屏错位
function fish_greeting
    if test $LINES -ge 24
        if test $COLUMNS -ge 90
            fastfetch
        else if test $COLUMNS -ge 56
            fastfetch --logo none
        end
    end
end

# ─── Git fzf 辅助函数 ───
function fco -d "Use `fzf` to choose which branch to check out" --argument-names branch
  set -q branch[1]; or set branch ''
  git for-each-ref --format='%(refname:short)' refs/heads | fzf --height 10% --layout=reverse --border --query=$branch --select-1 | xargs git checkout
end

function fcoc -d "Fuzzy-find and checkout a commit"
  git log --pretty=oneline --abbrev-commit --reverse | fzf --tac +s -e | awk '{print $1;}' | read -l result; and git checkout "$result"
end

function snag -d "Pick desired files from a chosen branch"
  set branch (git for-each-ref --format='%(refname:short)' refs/heads | fzf --height 20% --layout=reverse --border)
  if test -n "$branch"
    set files (git diff --name-only $branch | fzf --height 20% --layout=reverse --border --multi)
  end
  if test -n "$files"
    git checkout $branch $files
  end
end

function fzum -d "View all unmerged commits across all local branches"
  set viewUnmergedCommits "echo {} | head -1 | xargs -I BRANCH sh -c 'git log master..BRANCH --no-merges --color --format=\"%C(auto)%h - %C(green)%ad%Creset - %s\" --date=format:\'%b %d %Y\''"
  git branch --no-merged master --format "%(refname:short)" | fzf --no-sort --reverse --tiebreak=index --no-multi \
    --ansi --preview="$viewUnmergedCommits"
end

# ─── alias: eza ───
# eza 新版本 --icons 需要显式取值 (always/auto/never)，不能裸写 --icons
# 覆盖 CachyOS 默认别名，避免路径被误当成 --icons 的参数
alias ls 'eza -al --color=always --group-directories-first --icons=auto'
alias la 'eza -a --color=always --group-directories-first --icons=auto'
alias ll 'eza -l --color=always --group-directories-first --icons=auto'
alias lt 'eza -aT --color=always --group-directories-first --icons=auto'

# ─── vim / vi 重定向到 nvim ───
# 命令级 shim：~/.local/bin/{vim,vi} -> /usr/bin/nvim（Stow 自 home/.local/bin，优先于 /usr/bin）
# 覆盖 /etc/environment 里系统默认的 EDITOR=vim / VISUAL=vim
alias vim nvim
alias vi nvim
set -gx EDITOR nvim
set -gx VISUAL nvim

# Docker
set -gx DOCKER_HOST "unix://$XDG_RUNTIME_DIR/docker.sock"

# zoxide
zoxide init fish | source


# Added by Antigravity CLI installer
set -gx PATH "/home/chengongliang/.local/bin" $PATH

# GitHub token (GITHUB_TOKEN / GH_TOKEN)
if test -f ~/.config/secrets/github.fish
    source ~/.config/secrets/github.fish
end
