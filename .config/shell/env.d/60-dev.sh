# Environment configuration for programming languages and package management tools

# 密钥与代理（GITHUB_PROXY 等）必须最先加载：下文的 UV_PYTHON_INSTALL_MIRROR 等会引用它们。
# 放在末尾时，GUI 启动的第一层 login shell 里这些值缺少代理前缀（嵌套 shell 因继承才看似正常）
# shellcheck source=/dev/null
[[ -f ~/.local/etc/token.sh ]] && . ~/.local/etc/token.sh

#
# - /usr/local/bin or /usr/bin - System-wide binaries
#   - libinput-gestures
#   - dotool
#   - frpc
#
# - ~/.local/bin ($XDG_BIN_HOME) - User-wide binaries
#   1. Programming language and package manager binaries are linked to the $XDG_BIN_HOME
#   - ln -sf $XDG_DATA_HOME/go/bin/{go,gofmt} $XDG_BIN_HOME
#   - ln -sf $XDG_DATA_HOME/cargo/bin/* $XDG_BIN_HOME
#   - ln -sf $XDG_DATA_HOME/node/bin/* $XDG_BIN_HOME
#   - ln -sf $ANDROID_HOME/platform-tools/adb $XDG_BIN_HOME
#   - ln -sf $ANDROID_HOME/cmdline-tools/latest/bin/sdkmanager $XDG_BIN_HOME
#
#   2. Package Manager installs binaries into $XDG_BIN_HOME
#   - cargo install
#   - go install
#   - pip install --user
#   - pnpm install -g
#   - deno install -g
#   - composer global install
#   - plantuml.jar
#
# See what filetypes are in the ~/.local/bin/ directory:
#
# > file -F" " --mime-type * | awk '{print $2, $1}' | column -t | sort
#
#   application/octet-stream      composer
#   application/x-executable      lazygit
#   application/x-pie-executable  xremap
#   application/zip               plantuml.jar
#   text/x-script.python          ansible
#   text/x-shellscript            tsx
#

# https://github.com/golang/go/issues/9341#issuecomment-91626818
export GIT_TERMINAL_PROMPT=1

# git diff 默认用 difftastic。不写进 git config 的 diff.external：那样 PATH 里没有 difft 的场景
# （ssh host cmd、cron、新机器装 aqua 之前）git diff 会直接 fatal。这里只在找得到时启用
if command -v difft >/dev/null 2>&1; then
    export GIT_EXTERNAL_DIFF=difft
fi

# macOS 的打开文件数上限由 LaunchDaemon limit.maxfiles 在开机时设置（02-system.sh 安装），
# 不在 shell 启动阶段 sudo：每次重启后的第一个 shell（含非交互的）都会触发，
# 新机器未配置 NOPASSWD 时会弹密码，launchd 环境下无 tty 直接失败
if [[ "${OSTYPE}" != darwin* ]]; then
    ulimit -Sn 64000 # 只调软限制：bash 下 ulimit -n 会连硬限制一起降低，且本会话无法再调回
fi

#
# Python
#
# python3 -m site --user-base
# python3 -m site --user-site
# https://docs.python.org/3/using/cmdline.html#envvar-PYTHONUSERBASE
export PYTHONUSERBASE=~/.local # ~/.local/{bin,lib}
export UV_PYTHON_INSTALL_MIRROR=${GITHUB_PROXY}https://github.com/astral-sh/python-build-standalone/releases/download

# sudo dnf install conda
# # https://mirrors.tuna.tsinghua.edu.cn/anaconda/miniconda/Miniconda3-latest-Linux-x86_64.sh
# curl https://mirrors.tuna.tsinghua.edu.cn/anaconda/miniconda/Miniconda3-latest-MacOSX-x86_64.sh --create-dirs -o ~/.local/share/miniconda3/miniconda.sh
# bash ~/.local/share/miniconda3/miniconda.sh -b -u -p ~/.local/share/miniconda3
if [[ -f "/usr/etc/profile.d/conda.sh" ]]; then
    . "/usr/etc/profile.d/conda.sh"
elif [ -f ~/.local/share/miniconda3/etc/profile.d/conda.sh ]; then
    . ~/.local/share/miniconda3/etc/profile.d/conda.sh
fi

#
# Golang
#
# $(go env GOROOT)/src/os/file.go os.UserConfigDir()
# https://golang.org/design/30411-env
export GOENV=$XDG_CONFIG_HOME/go/env
# go install -v github.com/jesseduffield/lazygit@latest
export GOBIN=$XDG_BIN_HOME
export GOCACHE=$XDG_CACHE_HOME/go-build
export GOMODCACHE=$XDG_CACHE_HOME/go-mod # $GOPATH/pkg/mod
# if command -v go &>/dev/null; then
#     # go version go1.23.3 linux/amd64
#     GOVERSION=$(go version | {
#         read -r _ _ v _
#         echo "${v#go}"
#     })
#     export GOVERSION
# fi

#
# Rust
#
# https://doc.rust-lang.org/cargo/reference/environment-variables.html
export CARGO_HOME=$XDG_DATA_HOME/cargo
export RUSTUP_HOME=$XDG_DATA_HOME/rustup
export CARGO_INSTALL_ROOT=~/.local # ~/.local/bin
# base target directory: ~/.target
# export CARGO_BUILD_TARGET_DIR=~/.target
export CARGO_BUILD_TARGET_DIR=$XDG_CACHE_HOME/cargo-build

# https://rsproxy.cn 字节 Rust 生态代理，USTC rust-static 对 rustup-init
# 的下载请求持续返回 403（普通 curl GET 正常，WAF 特征拦截），换 rsproxy
export RUSTUP_DIST_SERVER=https://rsproxy.cn
export RUSTUP_UPDATE_ROOT=https://rsproxy.cn/rustup
# # https://mirrors.ustc.edu.cn/help/rust-static.html
# export RUSTUP_DIST_SERVER=https://mirrors.ustc.edu.cn/rust-static
# export RUSTUP_UPDATE_ROOT=https://mirrors.ustc.edu.cn/rust-static/rustup
# # https://mirrors.tuna.tsinghua.edu.cn/help/rustup/
# export RUSTUP_UPDATE_ROOT=https://mirrors.tuna.tsinghua.edu.cn/rustup/rustup
# export RUSTUP_DIST_SERVER=https://mirrors.tuna.tsinghua.edu.cn/rustup
# # https://developer.aliyun.com/mirror/rustup/
# export RUSTUP_UPDATE_ROOT=https://mirrors.aliyun.com/rustup/rustup
# export RUSTUP_DIST_SERVER=https://mirrors.aliyun.com/rustup
# # https://help.mirrors.cernet.edu.cn/rustup/
# export RUSTUP_UPDATE_ROOT=https://mirrors.cernet.edu.cn/rustup/rustup
# export RUSTUP_DIST_SERVER=https://mirrors.cernet.edu.cn/rustup

#
# JavaScript
#
export NPM_CONFIG_USERCONFIG=$HOME/.config/npm/npmrc
export PNPM_HOME=$XDG_DATA_HOME/pnpm

# https://docs.deno.com/runtime/reference/env_variables/
export DENO_DIR=$XDG_DATA_HOME/deno
export DENO_INSTALL_ROOT=$XDG_BIN_HOME

# https://bun.com/docs/runtime/bunfig
export BUN_INSTALL_GLOBAL_DIR="$HOME/.local/share/bun"
export BUN_INSTALL_BIN=$XDG_BIN_HOME

#
# Android
#
# https://developer.android.com/tools/variables
# https://developer.android.com/ndk/guides/graphics/getting-started#creating
export ANDROID_HOME=$XDG_DATA_HOME/android

if [[ -d "$ANDROID_HOME/ndk" ]]; then
    # 可能并存多个 NDK 版本（升级后旧版仍保留），取最新的一个
    if [[ -n "$ZSH_VERSION" ]]; then
        # 通过 eval 避免 Bash 解析 Zsh 专属的 glob qualifier
        eval 'ndk_dirs=("$ANDROID_HOME"/ndk/*(N/On))'
        export ANDROID_NDK_HOME="${ndk_dirs[1]}"
        unset ndk_dirs
    else
        # NDK 目录名均为版本号，用 ls 足够
        sort_cmd=sort
        tail_cmd=tail
        if [[ "${OSTYPE}" == darwin* && -x "${HOMEBREW_PREFIX}/opt/coreutils/libexec/gnubin/sort" ]]; then
            sort_cmd="${HOMEBREW_PREFIX}/opt/coreutils/libexec/gnubin/sort"
            tail_cmd="${HOMEBREW_PREFIX}/opt/coreutils/libexec/gnubin/tail"
        fi
        # shellcheck disable=SC2155,SC2012
        export ANDROID_NDK_HOME="$ANDROID_HOME/ndk/$(/bin/ls -1 "$ANDROID_HOME/ndk" | "$sort_cmd" -V | "$tail_cmd" -1)"
        unset sort_cmd tail_cmd
    fi
    # for tauri only
    # https://tauri.app/start/prerequisites/#android
    export NDK_HOME=$ANDROID_NDK_HOME

    export PATH=$ANDROID_HOME/cmdline-tools/latest/bin:$ANDROID_HOME/platform-tools:$PATH
fi

# /opt/homebrew/Cellar/openjdk/17.0.2/libexec/openjdk.jdk/Contents/Home
# export JAVA_HOME=`/usr/libexec/java_home`
# export JAVA_HOME="/Library/Java/JavaVirtualMachines/openjdk-11.jdk/Contents/Home"
# export JAVA_HOME="$(/usr/libexec/java_home -v 21)"

#export GRADLE_USER_HOME="/opt/homebrew/opt/gradle/libexec"
# Linux下: sudo alternatives --config java
#export JAVA_HOME=/usr/java/default

# export CAPACITOR_ANDROID_STUDIO_PATH="$HOME/Applications/Android Studio.app"

#
# Misc
#
export PHP_CS_FIXER_IGNORE_ENV=1

# https://docs.ansible.com/ansible/latest/reference_appendices/config.html#the-configuration-file
export ANSIBLE_CONFIG=~/.local/ansible/ansible.cfg

[[ -f $XDG_DATA_HOME/emsdk/emsdk_env.sh ]] && . $XDG_DATA_HOME/emsdk/emsdk_env.sh &>/dev/null
