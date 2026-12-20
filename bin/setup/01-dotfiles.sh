#!/usr/bin/env bash
# Configure dotfiles and dotlocal repositories using git bare repositories

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" && pwd)"
. "$SCRIPT_DIR/lib/init"

task "Dotfiles Setup"

# ---------------------------------------------------------------
# dotfiles
# ---------------------------------------------------------------
if [[ ! -d "$HOME/.dotfiles" ]]; then
    step "git clone dotfiles"
    # git config --global http.version HTTP/1.1
    git clone --bare https://github.com/ueaner/dotfiles.git "$HOME/.dotfiles"
fi

# checkout 独立于 clone：首次运行若因 $HOME 中已存在的同名文件冲突而失败，
# 修复后重跑会再次尝试 checkout，而不是被 [[ ! -d ]] 挡住
step "checkout dotfiles"
git --git-dir="$HOME/.dotfiles" --work-tree="$HOME" checkout
git --git-dir="$HOME/.dotfiles" --work-tree="$HOME" config --local status.showUntrackedFiles no

# 仓库级的工程文档不部署到 $HOME：coding agent 会从工作目录逐级向上加载 AGENTS.md，
# 放在 $HOME 会被 ~ 下的所有项目引用。开发请在普通 clone 中进行。
# 必须放在 checkout 之后：先 sparse 再 checkout 时，同名文件冲突只会告警（返回 0），
# 冲突文件被静默保留，修复后重跑也不会恢复。sparse-checkout set 可重复执行。
# non-cone 模式要求在 work-tree 顶层执行（main 常在 ~/bin/setup 下运行），
# 用 git -C 切换 git 自身的目录，不影响被 source 的 shell 进程。
step "exclude repo docs from \$HOME (sparse-checkout)"
git -C "$HOME" --git-dir="$HOME/.dotfiles" --work-tree="$HOME" sparse-checkout set --no-cone \
    '/*' '!/AGENTS.md' '!/README.md' '!/docs/'

# ---------------------------------------------------------------
# dotlocal
# ---------------------------------------------------------------
if [[ ! -d "$HOME/.dotlocal" ]]; then
    step "git clone dotlocal"
    git clone --bare https://github.com/ueaner/local.git "$HOME/.dotlocal"
fi

step "checkout dotlocal"
git --git-dir="$HOME/.dotlocal" --work-tree="$HOME/.local" checkout
git --git-dir="$HOME/.dotlocal" --work-tree="$HOME/.local" config --local status.showUntrackedFiles no
