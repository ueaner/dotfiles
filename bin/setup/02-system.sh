#!/usr/bin/env bash
# Configure system-level settings including sudo permissions, directory ownership,
# input device access, inotify limits, and laptop lid behavior

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" && pwd)"
. "$SCRIPT_DIR/lib/init"

task "System Configuration"

# ---------------------------------------------------------------
# sudo
# ---------------------------------------------------------------
# 不能用 sudo -n true 判断：sudo 凭证还在缓存期（如刚输过密码）时也会成功，从而跳过写入。
# 直接看规则里有没有 NOPASSWD（无缓存且无 NOPASSWD 时 sudo -n -l 失败，同样进入写入分支）
if ! sudo -n -l 2>/dev/null | grep -q 'NOPASSWD: ALL'; then
    step "Allow user to use sudo without password"
    echo "$USER ALL=(ALL) NOPASSWD:ALL" | sudo tee "/etc/sudoers.d/$USER"
fi

# ----------------------------------------------------------------
# /usr/local/{bin,etc} permissions
# ----------------------------------------------------------------
# macOS 上 Homebrew 使用标准前缀 /opt/homebrew，目录归属由安装器自行处理，无需干预
if [[ "${OSTYPE}" == linux* ]]; then
    if [[ ! -O /usr/local/bin ]]; then
        step "Change the owner of the /usr/local/{bin,etc} directory to $USER:wheel"
        mkdir -p /usr/local/{bin,etc}
        sudo chown -R "${USER}:wheel" /usr/local/{bin,etc}
    fi
fi

if [[ "${OSTYPE}" == linux* ]]; then
    # ----------------------------------------------------------------
    # Allow normal user access to uinput and input devices
    # ----------------------------------------------------------------
    if ! id -nG "$USER" | grep -qw "input"; then
        step "Add current user to the input group"
        sudo gpasswd -a "$USER" input
    fi
    # 管理员配置放 /etc（/usr/lib 归发行版和 rpm 管理）。早期版本写在 /usr/lib，存在则迁移过来；
    # 同名文件 /etc 优先，两处都有时只是冗余
    for sys_cfg in udev/rules.d/99-uinput.rules sysctl.d/00-inotify.conf; do
        if [[ -f /usr/lib/$sys_cfg && ! -e /etc/$sys_cfg ]]; then
            step "Move /usr/lib/$sys_cfg to /etc/$sys_cfg"
            sudo mkdir -p "$(dirname "/etc/$sys_cfg")"
            sudo mv "/usr/lib/$sys_cfg" "/etc/$sys_cfg"
        fi
    done
    unset sys_cfg

    if [[ ! -f /etc/udev/rules.d/99-uinput.rules ]]; then
        step "Enable uinput access for the input group via udev"
        echo 'KERNEL=="uinput", GROUP="input", MODE="0660", OPTIONS+="static_node=uinput"' |
            sudo tee /etc/udev/rules.d/99-uinput.rules

        sudo udevadm control --reload && sudo udevadm trigger
    fi

    # ----------------------------------------------------------------
    # Increase inotify watch limits
    # ----------------------------------------------------------------
    if [[ ! -f /etc/sysctl.d/00-inotify.conf ]]; then
        step "Fix 'too many open files' by increasing inotify limits"
        printf "user.max_inotify_instances = 1024\nuser.max_inotify_watches = 65536\n" |
            sudo tee /etc/sysctl.d/00-inotify.conf
        sudo sysctl -p /etc/sysctl.d/00-inotify.conf
    fi

    # ----------------------------------------------------------------
    # Configure laptop lid behavior
    # ----------------------------------------------------------------
    if [[ ! -f /etc/systemd/logind.conf.d/99-lid-power.conf ]]; then
        step "Ignore lid switch on AC power"
        sudo mkdir -p /etc/systemd/logind.conf.d
        printf '[Login]\nHandleLidSwitch=suspend\nHandleLidSwitchExternalPower=ignore' |
            sudo tee /etc/systemd/logind.conf.d/99-lid-power.conf
        sudo systemctl restart systemd-logind.service
    fi

    # 可同时使用 systemd-oomd 十秒级, earlyoom 100 毫秒级
    # 在内存耗尽前主动射死最高占用进程
    if ! rpm --quiet -q earlyoom; then
        step "Install earlyoom"
        sudo dnf install -y earlyoom
    fi
    sudo systemctl enable --now earlyoom
fi

if [[ "${OSTYPE}" == darwin* ]]; then
    # 接通电源时禁用睡眠，包括合盖触发的睡眠
    step "Disable sleep on AC power, including when the lid is closed"
    sudo pmset -c disablesleep 1

    # 打开文件数上限：launchctl limit 不跨重启保留，用 LaunchDaemon 在开机时设置
    # （取代在 shell 启动阶段 sudo，见 env.d/60-dev.sh）。LaunchDaemon 须为 root 拥有的普通文件
    maxfiles_src=~/.config/plist/LaunchDaemons/limit.maxfiles.plist
    maxfiles_dst=/Library/LaunchDaemons/limit.maxfiles.plist
    if [[ -f "$maxfiles_src" ]] && ! cmp -s "$maxfiles_src" "$maxfiles_dst"; then
        step "Install LaunchDaemon limit.maxfiles (10240 unlimited)"
        sudo install -m 644 -o root -g wheel "$maxfiles_src" "$maxfiles_dst"
        sudo launchctl bootout system "$maxfiles_dst" 2>/dev/null || true
        sudo launchctl bootstrap system "$maxfiles_dst"
    fi
    unset maxfiles_src maxfiles_dst
fi
