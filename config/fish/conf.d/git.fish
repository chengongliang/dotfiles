# ─── git / lazygit 常用缩写 ───
# 统一使用 abbr：输入前缀后按空格/Tab 即展开为完整命令，
# 好处是 shell 历史里保留可读的完整命令，且不会污染命令环境。
#
# 注意：本文件刻意不占用 `g`，它已被 conf.d/g.fish 的 Go 版本管理器使用。
# 注意：`gs`、`gc` 会遮蔽系统里的 ghostscript / graphviz-gc，
#       需要原命令时用 `command gs` / `command gc`。

# ─── lazygit 入口 ───
abbr -a lg lazygit              # 直接打开 lazygit
abbr -a lgf 'lazygit -f'        # 只看指定路径的改动：lgf src/foo.c
abbr -a lgp 'lazygit -p'        # 指定仓库目录打开：lgp ~/code/repo

# ─── 状态与查看 ───
abbr -a gs 'git status -sb'
abbr -a gd 'git diff'
abbr -a gds 'git diff --staged'
abbr -a gl 'git log --oneline --graph --decorate -20'
abbr -a gla 'git log --oneline --graph --decorate --all'
abbr -a gsh 'git show'
abbr -a gbl 'git blame'

# ─── 暂存与提交 ───
abbr -a ga 'git add'
abbr -a gaa 'git add -A'
abbr -a gap 'git add -p'
abbr -a gc 'git commit'
abbr -a gcm 'git commit -m'
abbr -a gca 'git commit --amend'
abbr -a gcf 'git commit --fixup'        # 配合 grbi 做 autosquash

# ─── 分支与切换 ───
abbr -a gb 'git branch'
abbr -a gba 'git branch -a'
abbr -a gco 'git checkout'
abbr -a gcb 'git checkout -b'
abbr -a gsw 'git switch'
abbr -a gswc 'git switch -c'

# ─── 远程 ───
abbr -a gf 'git fetch --all --prune'
abbr -a gp 'git push'
abbr -a gpl 'git pull'
abbr -a gpf 'git push --force-with-lease'   # 比 --force 安全，被覆盖会失败
abbr -a gpsu 'git push --set-upstream origin'

# ─── 变基与冲突处理 ───
abbr -a grb 'git rebase'
abbr -a grbi 'git rebase -i --autosquash'   # -i 不会自动折叠 fixup!（未设 rebase.autoSquash），必须显式带上
abbr -a grbc 'git rebase --continue'
abbr -a grba 'git rebase --abort'
abbr -a gcp 'git cherry-pick'

# ─── 撤销与恢复 ───
abbr -a grs 'git restore'
abbr -a grss 'git restore --staged'

# ─── stash ───
abbr -a gst 'git stash'
abbr -a gstp 'git stash pop'
abbr -a gstl 'git stash list'
