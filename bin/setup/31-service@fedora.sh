#!/usr/bin/env bash

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" && pwd)"
. "$SCRIPT_DIR/lib/init"

task "Configure auto-start service (Fedora)"

# 确保 user 服务开机自启并运行；已在运行时重启一次以应用配置变更
service_restart_or_enable() {
    local unit=${1:-}
    [[ -n $unit ]] || return 1
    systemctl --user daemon-reload
    systemctl --user enable "$unit"
    if systemctl --user is-active --quiet "$unit"; then
        systemctl --user restart "$unit"
    else
        systemctl --user start "$unit"
    fi
}

# 以 root 安装文件，内容或属主/权限不一致时才覆盖；有变更返回 0，无变更返回 1
# 用法：sudo_install_if_changed <mode> <owner:group> <src> <dest>
# 目标文件可能是 root 私有的（如含 token 的 frpc.toml，0640），比较也必须走 sudo
sudo_install_if_changed() {
    local mode=$1 owner=$2 src=$3 dest=$4
    if sudo cmp -s "$src" "$dest" &&
        [[ "$(sudo stat -c '%a %U:%G' "$dest")" == "$mode $owner" ]]; then
        return 1
    fi
    sudo install -D -m "$mode" -o "${owner%%:*}" -g "${owner##*:}" "$src" "$dest"
}

# ---------------------------------------------------------------
# sshd
# ---------------------------------------------------------------
step "Enable sshd.service"
sudo systemctl enable --now sshd

# ---------------------------------------------------------------
# ~/.config/autostart/xremap.desktop
# ---------------------------------------------------------------
step "Start xremap.service via a desktop entry in ~/.config/autostart."
if ! systemctl --user is-active --quiet xremap.service; then
    systemctl --user start xremap.service
fi

# ---------------------------------------------------------------
# ~/.config/autostart/cliphist.desktop
# ---------------------------------------------------------------
step "Start cliphist.service via a desktop entry in ~/.config/autostart."
if ! systemctl --user is-active --quiet cliphist.service; then
    systemctl --user start cliphist.service
fi

# ---------------------------------------------------------------
# shadowsocks (local)
# ---------------------------------------------------------------
step "Enable shadowsocks-rust-local.service"
service_restart_or_enable shadowsocks-rust-local.service

# ---------------------------------------------------------------
# caddy
# ---------------------------------------------------------------
step "Enable caddy.service"
service_restart_or_enable caddy.service

# ---------------------------------------------------------------
# gost
# ---------------------------------------------------------------
step "Enable gost.service"
service_restart_or_enable gost.service

# ---------------------------------------------------------------
# frpc 系统服务
# ---------------------------------------------------------------
# frpc 用作系统服务，以便在未登陆系统的情况下，也可以提供服务
step "Configure and enable frpc.service (system service)"
# 运行时取主机名：$HOSTNAME 在 bash 启动时就固定了，03-hostname.sh 刚改过主机名时是旧值
frpc_conf=~/.local/etc/frp/frpc-$(hostname -s).toml
if ! aqua which frpc &>/dev/null; then
    warn "frpc 未安装（aqua which frpc 失败），跳过 frpc 系统服务"
elif [[ ! -f $frpc_conf ]]; then
    warn "本机没有 frpc 配置 ${frpc_conf}，跳过 frpc 系统服务"
else
    # 二进制：拷贝真实文件到 /usr/local/bin（服务以 nobody 运行，读不到用户家目录
    # 里的 aqua 代理/配置）；frpc-sync.path 监听 aqua pkgs 目录，升级后自动同步，
    # 无需重跑本脚本。frpc-sync 中的 @USER@ 部署时替换为当前用户
    frpc_tmp=$(mktemp)
    sed "s|@USER@|$USER|g" "$SCRIPT_DIR/libexec/frpc-sync" >"$frpc_tmp"
    sudo_install_if_changed 755 root:root "$frpc_tmp" /usr/local/libexec/frpc-sync || true

    # 配置含 token：root 拥有、仅 nobody 组可读
    frpc_changed=0
    sudo_install_if_changed 640 root:nobody "$frpc_conf" /usr/local/etc/frpc.toml && frpc_changed=1

    # 服务文件更新（frpc + 二进制自同步单元）
    units_updated=0
    for unit in frpc.service frpc-sync.service; do
        sudo_install_if_changed 644 root:root ~/.config/systemd/system/$unit /etc/systemd/system/$unit &&
            units_updated=1
    done
    # frpc-sync.path 是模板：@HOME@ 部署时替换为实际家目录
    sed "s|@HOME@|$HOME|g" ~/.config/systemd/system/frpc-sync.path >"$frpc_tmp"
    sudo_install_if_changed 644 root:root "$frpc_tmp" /etc/systemd/system/frpc-sync.path && units_updated=1
    rm -f "$frpc_tmp"
    if [[ $units_updated -eq 1 ]]; then
        sudo systemctl daemon-reload
        # [Install] 段可能变了（如 WantedBy），reenable 刷新 .wants 软链
        sudo systemctl reenable frpc.service frpc-sync.path
    fi

    # 立即同步一次（含首次部署）；二进制有变更时 frpc-sync 会重启 frpc
    sudo /usr/local/libexec/frpc-sync

    sudo systemctl enable --now frpc-sync.path frpc.service
    if [[ $frpc_changed -eq 1 || $units_updated -eq 1 ]]; then
        sudo systemctl restart frpc.service
    fi
    unset frpc_tmp frpc_changed units_updated unit
fi
unset frpc_conf
unset -f service_restart_or_enable sudo_install_if_changed

# ---------------------------------------------------------------
# nginx
# ---------------------------------------------------------------

# sudo dnf install nginx

# SELINUX 切换到 Permissive 宽容模式:
# sudo sed -i 's/SELINUX=enforcing/SELINUX=permissive/' /etc/selinux/config
#
# 允许 nginx 转发本地端口:
# sudo setsebool -P httpd_can_network_connect 1

# 1. 为非标准路径添加 Nginx 日志文件的安全上下文标签
# sudo semanage fcontext -a -t httpd_log_t "/usr/local/var/log/nginx(/.*)?"
# 2. 刷新并应用新策略到该目录
# sudo restorecon -R -v /usr/local/var/log/nginx

# 允许 Nginx 穿透读取家目录（必须开启此布尔值）
# sudo setsebool -P httpd_enable_homedirs 1

# 为项目目录打上标准的 Web 静态资源标签
# sudo semanage fcontext -a -t httpd_sys_content_t "/usr/local/var/www(/.*)?"
# sudo restorecon -R -v /usr/local/var/www
