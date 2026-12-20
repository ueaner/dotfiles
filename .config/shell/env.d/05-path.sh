# path_helper 是 macOS 下初始化 $PATH 环境变量的一个工具，
# 在 /etc/zprofile /etc/profile 中被引入执行，会先加载 /etc/paths /etc/paths.d/* 中的路径信息

path_prepend() {
    for p in "$@"; do
        # 仅当目录存在且不在 PATH 中时，才插入到最前端
        if [[ -d "$p" && ":$PATH:" != *":$p:"* ]]; then
            PATH="$p:$PATH"
        fi
    done
}

sync_path_to_user_environment() {
    # NOTE: 若 ExecStart 主程序依赖该 PATH 查找，可使用 /usr/bin/env <cmd>
    sync_vars_to_user_environment 60-paths.conf PATH
    local synced=$?

    if [[ "${OSTYPE}" == darwin* ]]; then
        # macOS: 持久化 PATH；普通变量已由 sync_vars_to_user_environment setenv
        # sudo -n：shell 启动阶段不能弹密码（新机器尚未配置 NOPASSWD、或无 tty 时会卡住/失败）
        if [[ $synced -eq 0 ]] && ! sudo -n launchctl config user path "$PATH" 2>/dev/null; then
            echo "05-path: PATH 已变化，持久化需要: sudo launchctl config user path \"\$PATH\"" >&2
        fi
    fi

    return 0
}

# 1. 基础路径
PATH="/opt/homebrew/bin:/usr/local/bin:/usr/bin:/usr/sbin:/bin:/sbin"

# 2. Homebrew 路径
# HOMEBREW_PREFIX is defined in env.d/04-brew.sh
if [[ -n "${HOMEBREW_PREFIX:-}" ]]; then
    # zsh 对无匹配的全局通配直接报错（bash 保留字面量会被 path_prepend 的 -d 检查过滤），
    # 新机器 /opt/homebrew/opt 为空时不能让 env 加载报错；
    # LOCAL_OPTIONS 使 NULL_GLOB 仅在本函数内生效
    # 排除 libtool：GNU libtool 的 gnubin 会遮蔽 Apple 的 /usr/bin/libtool，
    # 原生构建（Xcode、cc-rs、CMake 的 libtool -static）会失败；该 PATH 还会同步进 launchd
    prepend_brew_gnubin() {
        if [[ -n "${ZSH_VERSION:-}" ]]; then
            setopt LOCAL_OPTIONS NULL_GLOB
        fi
        local d
        for d in "${HOMEBREW_PREFIX}"/opt/*/libexec/gnubin; do
            [[ "$d" == */opt/libtool/* ]] && continue
            path_prepend "$d"
        done
    }
    prepend_brew_gnubin
    unset -f prepend_brew_gnubin
    # brew install llvm lld
    # brew install qemu --build-from-source --cc=llvm_clang -v
    # use /opt/homebrew/opt/man-db/libexec/bin/man instead of /usr/bin/man
    path_prepend "${HOMEBREW_PREFIX}"/opt/{curl,openssl,gnu-getopt,llvm,man-db/libexec}/bin

    # For LightGBM
    if [[ -d "${HOMEBREW_PREFIX}/opt/libomp/lib" ]]; then
        # POSIX 语法：${VAR:+...} Bash/Zsh 均支持
        export DYLD_LIBRARY_PATH="${HOMEBREW_PREFIX}/opt/libomp/lib${DYLD_LIBRARY_PATH:+:$DYLD_LIBRARY_PATH}"
    fi
fi

# 3. 个人工具路径
path_prepend "$HOME"/.local/share/{pnpm,nvim/mason/bin}
PATH="$HOME/bin:$HOME/.local/share/aquaproj-aqua/bin:$HOME/.local/bin:$PATH"

export PATH

# 同步更新 environment.d，确保下次重启电脑后，自启动服务也能拿到 PATH
sync_path_to_user_environment

unset -f path_prepend
unset -f sync_path_to_user_environment
