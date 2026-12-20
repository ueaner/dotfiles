#!/usr/bin/env bash

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" && pwd)"
. "$SCRIPT_DIR/lib/init"

# GNU 基础命令由下方 brew 的 coreutils/findutils/gnu-sed 等提供，
# 经 env.d/05-path.sh 的 gnubin 进入 PATH（uutils 已于 d9f4d9f 从 aqua 移除）

# ---------------------------------------------------------------
# brew
# ---------------------------------------------------------------

# Use lima-vm whenever possible
# 从 App Store 具体的包详情页面，查看最低系统兼容版本
if [[ -x /opt/homebrew/bin/brew ]]; then
    task "Install packages via brew (macOS)"
    CASK_PACKAGES=(
        hammerspoon
        # alacritty # Homebrew 已禁用（2026-09-01，未通过 Gatekeeper 检查）
        # kitty
        google-chrome
        wechat
        wechatwebdevtools
        dbx
        lark
        tencent-meeting
        # qq # Homebrew 已禁用（2026-12-02，需要签名下载链接）
        zed
        wetype
        appcleaner
        # visual-studio-code
        # baidunetdisk
        # dingtalk
        # sogouinput
        # kap
        # keycastr
        # tencent-docs
        # drawio
        # wpsoffice
        # the-unarchiver
        # vlc
        # omnigraffle
        # pdfexpert
        # wireshark-app
        # charles
        # tableplus
    )

    # 逐个安装：某个 cask 不可用或与新系统版本不兼容时仅告警，
    # 避免一批安装中单个失败导致 set -e 中止其余全部软件
    for cask in "${CASK_PACKAGES[@]}"; do
        if brew list --cask "$cask" &>/dev/null; then
            info "cask installed: $cask"
        else
            step "brew install --cask $cask"
            brew install --cask "$cask" || warn "cask 安装失败（可能不兼容当前系统版本）: $cask"
        fi
    done

    # notify:
    #   - Disable netdisk_service automatic startup

    PACKAGES=(
        iproute2mac # ip, ss
        docker # Docker CLI 客户端
        docker-compose
        # colima 是 formula（不是 cask），默认的 docker 运行时；必须排在 docker 之后，
        # 安装钩子要用到 docker CLI。socktainer（34-container）作为可选 context 保留
        colima
        # docker-buildx # 先关闭 buildx 插件，docker build 构建很慢
        tmux
        tig
        coreutils # 对齐 Linux 环境基础命令
        diffutils
        findutils
        gawk
        gnu-sed
        gnu-tar
        grep
        imagemagick # 实用工具
        macmon
    )
    for pkg in "${PACKAGES[@]}"; do
        if brew list --formula "$pkg" &>/dev/null; then
            info "package installed: $pkg"
        else
            step "brew install $pkg"
            brew install "$pkg" || warn "package 安装失败: $pkg"

            case "$pkg" in
            colima)
                # colima start 首次要下载 VM 镜像，context 未必立即可用，失败只告警
                brew services start colima || warn "colima 服务启动失败"
                docker context use colima || warn "docker context colima 尚不可用，稍后手动执行: docker context use colima"
                ;;
            esac
        fi
    done

    # 注册为 docker-compose 为 docker cli 插件
    mkdir -p ~/.docker/cli-plugins
    ln -sfn "$(brew --prefix)/opt/docker-compose/bin/docker-compose" ~/.docker/cli-plugins/docker-compose
    # ln -sfn "$(brew --prefix)/opt/docker-buildx/bin/docker-buildx" ~/.docker/cli-plugins/docker-buildx
fi
