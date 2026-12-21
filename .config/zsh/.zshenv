# .zshenv
# setopt SOURCE_TRACE
zmodload zsh/datetime

# 启动过程追踪日志，默认关闭：设置 SHELL_STARTUP_LOG=1 后写入 /tmp/shell.log。
# 不能叫 log：会在所有 zsh 中遮蔽 macOS 的 /usr/bin/log（log show/stream）。
shlog() {
    [[ -n "${SHELL_STARTUP_LOG:-}" ]] || return 0
    local file="${funcfiletrace[1]:-${(%):-%x}}"
    local now=$EPOCHREALTIME timestamp
    strftime -s timestamp "%F %T" "${now%.*}"
    printf "[%s.%s $$] [${file:t}] %s\n" "$timestamp" "${${now#*.}[1,6]}" "$*" >>/tmp/shell.log
}

shlog

# 非登录、非交互的 zsh（ssh host cmd、cron、zsh 脚本）不加载 ~/.config/shell/env，
# PATH 只有 sshd/cron 给的系统默认值，找不到 ~/bin、aqua 安装的工具。
# 上游也没加载过 env（PATH 里没有 ~/bin）时，从交互 shell 持久化到 environment.d 的
# 结果补上 PATH 和 aqua 变量。只读这两个 KEY=VALUE 文件，不 source env.d（那里有副作用）。
if [[ ! -o login && ! -o interactive && ":$PATH:" != *":$HOME/bin:"* ]]; then
    () {
        local f k v
        for f in ~/.config/environment.d/{60-paths,90-aqua}.conf(N); do
            while IFS='=' read -r k v; do
                case $k in
                PATH) PATH="$v:$PATH" ;;
                AQUA_*) [[ -n ${(P)k:-} ]] || export "$k=$v" ;;
                esac
            done <"$f"
        done
        typeset -gU path
    }
fi
