#!/usr/bin/env bash
# 构建 libinput-3fg-drag 预加载库，为 sway 开启 macOS 式三指拖移
# 原理与注意事项见 files/libinput-3fg-drag.c；加载入口为 ~/.config/sway/environment

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" && pwd)"
. "$SCRIPT_DIR/lib/init"

task "Three-finger drag for Sway (libinput preload)"

src="$SCRIPT_DIR/files/libinput-3fg-drag.c"
lib=~/.local/lib/libinput-3fg-drag.so

# libinput 1.28 起才有三指拖移接口
if ! pkg-config --atleast-version=1.28 libinput 2>/dev/null; then
    for pkg in gcc libinput-devel; do
        if ! rpm --quiet -q "$pkg"; then
            step "Install $pkg"
            sudo dnf install -y "$pkg"
        fi
    done
fi

if ! pkg-config --atleast-version=1.28 libinput; then
    warn "libinput < 1.28，不支持三指拖移，跳过"
elif [[ ! -f $lib || $src -nt $lib ]]; then
    step "Build $lib"
    mkdir -p "$(dirname "$lib")"
    # shellcheck disable=SC2046
    gcc -shared -fPIC -O2 -Wall -Werror -o "$lib" "$src" $(pkg-config --cflags --libs libinput) -ldl
    note "重新登录 sway 后生效；swaymsg reload 不会重新加载预加载库"
fi

unset src lib pkg
