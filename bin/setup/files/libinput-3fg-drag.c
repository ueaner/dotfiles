// 为 sway 开启 libinput 原生的三指拖移（macOS 式 three-finger drag）
//
// libinput 1.28 起提供 libinput_device_config_3fg_drag_set_enabled()，但 sway
// （截至 1.12）没有暴露对应的配置项。本库通过 LD_PRELOAD 预加载进 sway，
// 拦截 wlroots 在设备加入时必然调用的 libinput_device_has_capability()，
// 对支持三指以上的触摸板打开三指拖移，然后照常返回原函数结果。
//
// 构建与安装：bin/setup/19-libinput-3fg-drag@sway.sh
// 加载方式：~/.config/sway/environment（Fedora 的 start-sway 会读取）
//
// 注意：
// - 开启后 libinput 不再产生三指滑动手势，sway 的 bindgesture swipe:3:* 会失效。
// - 只在 sway 进程内清除 LD_PRELOAD：start-sway 通过 exec systemd-cat 启动 sway，
//   若在 systemd-cat 中清除，sway 就加载不到本库；在 sway 中清除，
//   则 sway 启动的终端、应用、Xwayland 不会继承预加载。

#define _GNU_SOURCE
#include <dlfcn.h>
#include <errno.h>
#include <libinput.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

__attribute__((constructor)) static void init(void)
{
    if (strcmp(program_invocation_short_name, "sway") == 0)
        unsetenv("LD_PRELOAD");
}

static void enable_3fg_drag(struct libinput_device *device)
{
    if (libinput_device_config_3fg_drag_get_finger_count(device) < 3)
        return;
    if (libinput_device_config_3fg_drag_get_enabled(device) == LIBINPUT_CONFIG_3FG_DRAG_ENABLED_3FG)
        return;

    enum libinput_config_status status =
        libinput_device_config_3fg_drag_set_enabled(device, LIBINPUT_CONFIG_3FG_DRAG_ENABLED_3FG);
    fprintf(stderr, "libinput-3fg-drag: %s: %s\n", libinput_device_get_name(device),
            status == LIBINPUT_CONFIG_STATUS_SUCCESS ? "3-finger drag enabled"
                                                     : libinput_config_status_to_str(status));
}

int libinput_device_has_capability(struct libinput_device *device, enum libinput_device_capability capability)
{
    static int (*real)(struct libinput_device *, enum libinput_device_capability);
    if (!real)
        real = dlsym(RTLD_NEXT, "libinput_device_has_capability");

    enable_3fg_drag(device);
    return real(device, capability);
}
