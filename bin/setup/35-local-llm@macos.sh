#!/usr/bin/env bash
# 本地 LLM（oMLX + Qwen4）：安装 App、持久化 GPU wired limit、登录自启
# 方案与实测见 docs/local-llm-qwen4.md；模型权重与 ~/.omlx 配置不在此处理（含 API key，单独恢复）

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" && pwd)"
. "$SCRIPT_DIR/lib/init"

task "本地 LLM：oMLX"

OMLX_VERSION=0.8.7
OMLX_WIRED_LIMIT_MB=53248
OMLX_DAEMON_LABEL=local.iogpu.wired-limit
OMLX_DAEMON_PLIST=/Library/LaunchDaemons/$OMLX_DAEMON_LABEL.plist

# 1. App：用带预编译 Metal 内核的 DMG 版（brew 版不含内核，Qwen4 prefill 会退化到慢路径）
#    按仓库约定装到 ~/Applications（install-dmg 默认目标）；已手动装在 /Applications 的也认
#    oMLX 运行时按自身位置定位 CLI，~/.omlx/bin/omlx shim 由 App 按实际路径生成
omlx_app=
for omlx_dir in "$HOME/Applications" /Applications; do
    if [[ -d $omlx_dir/oMLX.app ]]; then
        omlx_app=$omlx_dir/oMLX.app
        break
    fi
done
if [[ -n $omlx_app ]]; then
    info "oMLX.app 已安装：$omlx_app（$(defaults read "$omlx_app/Contents/Info.plist" CFBundleShortVersionString 2>/dev/null || echo '?')）"
else
    step "安装 oMLX $OMLX_VERSION（DMG → ~/Applications）"
    if "$SCRIPT_DIR/libexec/install-dmg" \
        "https://github.com/jundot/omlx/releases/download/v$OMLX_VERSION/oMLX-$OMLX_VERSION-macos26-27.dmg"; then
        omlx_app=$HOME/Applications/oMLX.app
    else
        warn "oMLX 安装失败，请手动下载：https://github.com/jundot/omlx/releases"
    fi
fi

# 2. iogpu.wired_limit_mb：sysctl 重启即失效，用 LaunchDaemon 在开机时设置
omlx_daemon_content="<?xml version=\"1.0\" encoding=\"UTF-8\"?>
<!DOCTYPE plist PUBLIC \"-//Apple//DTD PLIST 1.0//EN\" \"http://www.apple.com/DTDs/PropertyList-1.0.dtd\">
<plist version=\"1.0\">
<dict>
    <key>Label</key>
    <string>$OMLX_DAEMON_LABEL</string>
    <key>ProgramArguments</key>
    <array>
        <string>/usr/sbin/sysctl</string>
        <string>-w</string>
        <string>iogpu.wired_limit_mb=$OMLX_WIRED_LIMIT_MB</string>
    </array>
    <key>RunAtLoad</key>
    <true/>
</dict>
</plist>"

if [[ -f $OMLX_DAEMON_PLIST && "$(cat "$OMLX_DAEMON_PLIST")" == "$omlx_daemon_content" ]]; then
    info "wired limit LaunchDaemon 已就绪"
else
    step "安装 $OMLX_DAEMON_PLIST"
    printf '%s\n' "$omlx_daemon_content" | sudo tee "$OMLX_DAEMON_PLIST" >/dev/null
    sudo chown root:wheel "$OMLX_DAEMON_PLIST"
    sudo chmod 644 "$OMLX_DAEMON_PLIST"
    sudo launchctl bootout system "$OMLX_DAEMON_PLIST" &>/dev/null || true
    sudo launchctl bootstrap system "$OMLX_DAEMON_PLIST"
fi
info "iogpu.wired_limit_mb = $(sysctl -n iogpu.wired_limit_mb)"
unset omlx_daemon_content

# 3. 登录自启（App 设置里 auto_start_on_launch 会随 App 启动服务端）
if [[ -n $omlx_app ]]; then
    if osascript -e 'tell application "System Events" to get the name of every login item' 2>/dev/null | grep -q 'oMLX'; then
        info "oMLX 已在登录项中"
    else
        step "添加 oMLX 到登录项"
        osascript -e "tell application \"System Events\" to make login item at end with properties {path:\"$omlx_app\", hidden:true}" >/dev/null ||
            warn "添加登录项失败，可在 系统设置 → 通用 → 登录项 中手动添加"
    fi
fi

unset OMLX_VERSION OMLX_WIRED_LIMIT_MB OMLX_DAEMON_LABEL OMLX_DAEMON_PLIST omlx_app omlx_dir
