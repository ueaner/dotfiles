#!/usr/bin/env bash
# 平台检测函数库

# 检测当前桌面环境
# Returns: gnome, sway, aqua (用于 macOS), 或无法检测时返回空值
# Usage: current_desktop
current_desktop() {
    # /usr/share/wayland-sessions/sway.desktop
    desktop=

    # :- 与 || true：main 在 set -euo pipefail 下 source 本文件；SSH 会话里没有桌面变量、
    # pgrep 也匹配不到时，不能让 lib/init 中止
    if [[ -n "${XDG_CURRENT_DESKTOP:-}" ]]; then
        desktop=$(tr '[:upper:]' '[:lower:]' <<<"$XDG_CURRENT_DESKTOP")
    else # ssh
        # grep -q '/usr/bin/[s]way'
        compositor_proc=$(pgrep -ax 'gnome-shell|sway') || true
        case "$compositor_proc" in
        *gnome-shell*)
            desktop=gnome
            ;;
        *sway*)
            desktop=sway
            ;;
        esac
    fi

    echo "$desktop"
}

# 检查当前脚本文件是否被导入 (sourced)
# Returns: 如果被导入返回 0，如果直接执行返回 1
# Usage: is_sourced
is_sourced() {
    if [[ -n "${ZSH_VERSION:-}" ]]; then
        [[ "${zsh_eval_context:-}" == *file* ]]
    else
        # 注意：函数内 BASH_SOURCE[0] 是函数定义所在文件（platform.sh），不能用。
        # BASH_SOURCE[1] 是调用方的文件：被 source 时（stage 脚本顶层调用）与 $0 不同；
        # 直接执行时相同。:- 兜底防 set -u（如 bash -c 场景下无调用方文件）。
        [[ "${BASH_SOURCE[1]:-}" != "${0}" ]]
    fi
}
