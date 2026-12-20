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
