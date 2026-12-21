# Fedora + Sway 三指拖移

- **主机**：mac15（MacBookPro12,1，Fedora 45，触摸板 `bcm5974` / `usb:05ac:0273`，libinput 1.33.1）
- **最终方案**：方案 D。把上游 sway 的提交 `d6227fe`（"Support libinputs 3fg_drag option"）移植到 Fedora 的 sway 1.12，自己编译 RPM。配置写在 `.config/sway/config.d/host-specific/mac15.conf`，重新编译用 `bin/setup/libexec/sway-3fg-rpm`。
- **状态**：已编译并安装 `sway-1.12-2.fc45.3fg1`，配置已提交。2026-12-22 重启后验收通过，见 §6。

---

## 1. 功能定义

参照 macOS「辅助功能 → 指针控制 → 触控板选项 → 拖移方式：三指拖移」：

- 三指在触摸板上移动，等同于**按住左键移动**。所有需要按住左键的操作都适用，不只是拖窗口：
  - 选中文本；
  - 拖动文件、窗口、滑块；
  - 调整窗口大小，框选。
- 手指抬起后短暂保持按下状态，这段时间内放回手指可以接着拖。
- 单指、双指、四指手势和轻触点击不受影响。

这些行为全部由 libinput 实现（1.28 起提供 `libinput_device_config_3fg_drag_*` 接口）：它在内部合成左键事件，合成器只负责打开开关。

> 参考：mac26 上三指拖移是关着的（`TrackpadThreeFingerDrag = 0`）。

## 2. 约束

| 事实 | 依据 |
|---|---|
| libinput 1.33.1 支持三指拖移 | 库中导出了 `…3fg_drag…@@LIBINPUT_1.28` |
| 触摸板支持 | `3fg_drag_get_finger_count()` 返回 16 |
| sway 1.12 没有对应配置项 | `man 5 sway-input` 中没有；二进制里也没有相关字符串 |
| 只能在合成器进程内打开 | libinput 的设备配置只对当前这个 libinput 上下文生效，外部另开上下文设置不影响 sway |
| sway 带 `cap_sys_nice=ep` | `getcap /usr/bin/sway`。Fedora 打包时用 `%caps` 设置，用于提高合成器的调度优先级 |
| 上游已实现 | [PR #9228](https://github.com/swaywm/sway/pull/9228) 于 2026-07-18 合入（commit `d6227fe`）；之后这些文件没有修正提交；最新 tag 仍是 1.12，所以要到 1.13 才会正式发布 |

## 3. libinput 在这块触摸板上的实测（与 sway 无关）

方法：用 `libinput debug-events --enable-3fg-drag=3fg --enable-tap --set-click-method=clickfinger --enable-drag --enable-drag-lock`，另开一个 libinput 上下文观察真实触摸板的事件。其余设置和 sway 的配置保持一致。

| 操作 | 记录到的事件 | 判断 |
|---|---|---|
| 三指慢移后抬起 | `BTN_LEFT` 按下，移动 2.07 秒，然后松开 | ✅ |
| 抬起后马上放回接着移 | 只有一次按下和松开（共 12.77 秒），中途约 0.56 秒没有移动，左键一直按着 | ✅ 可以接着拖 |
| 三指快速一扫（3 次） | ① 识别为滑动，但多出一次中键点击，libinput 报内部错误；② 干净的滑动；③ 变成 0.15 秒的短拖动，伴随内核报告触点跳变 | ⚠️ 不可靠 |
| 三指轻触 | 中键 | ✅ |
| 三指按下点击 | 右键（被当成两指） | ❌ 手指数识别错误，与是否开启三指拖移无关 |
| 四指滑动（3 次） | 2 次识别为四指，1 次被当成三指滑动 | ⚠️ 硬件和驱动的手指识别问题 |

结论：

- **核心功能符合 macOS 的行为**：按住左键移动、抬手后可以接着拖。
- **快速三指一扫可能误触**：中键在 Linux 上通常是「粘贴选中文本」。所以在 mac15 上停用了三指滑动绑定，并且拖动时尽量不要按下触摸板。
- 「libinput bug: invalid gesture event GESTURE_EVENT_3FG_DRAG_OR_SWIPE_TIMEOUT」是 libinput 1.33.1 的内部错误，可以考虑附上日志向上游报告。

## 4. 方案比较与选择

| 方案 | 做法 | 结论与理由 |
|---|---|---|
| A0. 按路径预加载库（第一版，`52a2718`，已在 `7a8054e` 撤销） | `~/.local/lib` 加上 `LD_PRELOAD=<路径>` | **无效**。sway 带 `cap_sys_nice`，启动时进入安全执行模式（`AT_SECURE=1`），glibc 会忽略 `LD_PRELOAD` 中含路径的库。已用带同样权限的测试程序复现。注意：测试时不能放在 `nosuid` 挂载的 `/tmp`，否则权限不生效，会得到假的成功 |
| A. setuid 预加载库 | 以 `4755` 权限装到 `/usr/lib64`，`LD_PRELOAD` 只写库名 | 可行，已在测试程序里验证。缺点：扩大了系统信任范围；依赖 wlroots 的内部实现（设备加入时会调用 `has_capability`）；失效时没有任何提示；运行中不能关闭；看不到状态 |
| B. 去掉 sway 的 `cap_sys_nice` | `setcap -r` | 失去实时调度优先级，老机器高负载时更容易卡；包更新后权限会恢复，功能悄悄失效 |
| C. 用户态模拟 | uinput 模拟按键和移动 | 不是原生实现，时序和精度较差，还要多维护一个常驻进程 |
| **D. 移植上游提交（采用）** | Fedora SRPM 加入上游补丁后重新编译 | 用的是 sway 官方配置项，代码经上游审查；不扩大信任范围，调度权限由 `%caps` 照常设置；能配置、能关闭，`swaymsg -t get_inputs` 能看到状态；被官方包替换后会弹出配置报错提示；sway 1.13 到来后**配置那一行不用改** |
| E. `/etc/ld.so.preload` | 全局预加载 | 影响所有进程 |
| F. 等待上游 | — | 是 D 的退出路径 |

**A 与 D 在代码上的差异**：两者最终都调用 `libinput_device_config_3fg_drag_set_enabled(…, ENABLED_3FG)`，打开之后的行为相同。差别在于触发时机（钩子 vs 配置流程）、作用范围（所有支持三指以上的设备 vs 配置匹配到的设备）、能否关闭和恢复默认、能否查看状态、是否依赖 wlroots 的内部实现。另外，上游补丁没有先检查设备支持几指；对不支持的设备，libinput 只返回「不支持」并记一条日志。所以配置要写在 `type:touchpad` 段里。

## 5. 实施

### 5.1 编译：`bin/setup/libexec/sway-3fg-rpm [-i]`

1. 安装 `rpm-build` 和 `rpmdevtools`，以及编译依赖。dnf.conf 里有意设了 `exclude=kernel*` 来锁定内核，它也会挡住 rpm-build 依赖的 `kernel-srpm-macros`，所以这几次安装要临时加 `--setopt=disable_excludes=main`。dnf.conf 本身不改。
2. `dnf download --source sway`。镜像站没有 source 仓库的路径时，改用 Fedora 官方的 metalink。
3. 修改 spec：
   - Release 改为 `%{?dist}.3fg1`；
   - 加入 `Patch90: sway-3fg-drag.patch`（编号必须 ≤ 99，因为 Fedora 的 spec 用 `%autopatch -M99`）；
   - 启用 `%autopatch`。
   - 任何一处没改成功就退出，避免编出一个没打补丁的包。
4. `dnf builddep` 安装编译依赖，然后 `rpmbuild -bb`。
5. 检查编出的 sway 二进制里有 `three_finger_drag`。
6. 加 `-i` 时只安装 `sway` 主包。mac15 上没有装 config-upstream、config-minimal、wallpapers 这几个子包；`sway-config-fedora` 是另一个源码包，不受影响。

首次编译的结果：

| 检查项 | 结果 |
|---|---|
| 补丁 | `patch -p1 --fuzz=0` 成功，没有靠模糊匹配 |
| 调度权限 | `/usr/bin/sway cap_sys_nice=ep` |
| 依赖 | 新增依赖 `LIBINPUT_1.28`，系统装的是 1.33.1 |
| 配置解析（headless） | `three_finger_drag three_finger` 通过；写错参数时报错并提示正确写法；官方 1.12 报 `Unknown/invalid command` |

### 5.2 配置：`host-specific/mac15.conf`

```text
input type:touchpad {
    three_finger_drag three_finger
}
unbindgesture swipe:3:right   # left / up / down 同样处理
```

- 只写在 mac15 的配置里，因为其他主机用的是官方 sway。
- 用 `unbindgesture` 只在 mac15 上停用三指滑动，`60-bindings-00.conf` 保持不变。

## 6. 验收

| 层次 | 内容 | 状态 |
|---|---|---|
| 编译 | 见 §5.1 的表格 | ✅ |
| 安装 | `rpm -q sway` 为 `sway-1.12-2.fc45.3fg1`；`getcap` 仍是 `cap_sys_nice=ep` | ✅ |
| 会话 | 重新登录后，`swaymsg -t get_inputs` 显示 `"three_finger_drag": "three_finger"`，没有配置报错 | ✅ 重启后 `bcm5974` 显示 `three_finger_drag=three_finger`；日志里没有配置错误，也没有弹出 swaynag |
| 功能 | 三指选中终端和浏览器里的文字；三指拖文件、窗口、滑块；拖窗口边框调整大小；抬手后接着拖 | ✅ 用户实测正常 |
| 交互 | 三指轻触仍是中键；四指切换工作区不受影响；三指快速一扫不再挪动窗口 | ✅ 用户实测正常。快速一扫偶尔多出中键点击（§3），尚未在日常使用中出现，继续观察 |

## 7. 升级

Release 写成 `2.fc45.3fg1`，标记放在发行版后缀之后：

- 和同版本的官方包 `2.fc45` 比，自编译包更新，所以会保留；
- Fedora 推送 `1.12-3`、`1.13`，或者升级到下一个 `fcNN` 时，官方包更新，**会自动替换自编译包**；
- 不使用 versionlock，不挡任何官方更新。

被官方包替换后：

- 换成官方 1.12.x：sway 会对 `three_finger_drag` 弹出配置报错，其余配置照常生效。执行 `sway-3fg-rpm -i` 重新编译安装即可。
- 换成 1.13 或更新：原生支持，什么都不用做。之后删掉 `sway-3fg-rpm`、`files/sway-3fg-drag.patch` 和本文档中的 D 方案部分。

这些结论是根据 rpm 的版本比较规则推断的，首次遇到官方更新时，用 `dnf upgrade` 的输出确认。

## 8. 停用与卸载

- **临时停用**：在 `mac15.conf` 里改成 `three_finger_drag disabled`，然后 `swaymsg reload`。
- **换回官方包**：`sudo dnf distro-sync sway`，同时删掉配置里的 `three_finger_drag` 和 `unbindgesture` 几行，否则官方 1.12 会报配置错误。
- **永久卸载**：在上一步的基础上，再删掉 `libexec/sway-3fg-rpm` 和 `files/sway-3fg-drag.patch`。它们不在任何 setup 阶段中自动执行，所以删掉后不会被重新安装。

## 9. 顺带发现的 dotfiles 问题

- （已修）`dnf-util` 生成的镜像覆盖配置把 `updates-source` 指向了 USTC 上不存在的 `updates/45/Everything/SRPMS/`。现在只覆盖二进制仓库，`-source` 和 `-debuginfo` 仓库保留官方 metalink。

## 参考

- [sway PR #9228：Support libinputs 3fg_drag option](https://github.com/swaywm/sway/pull/9228)
- [libinput MR !678：touchpad 三指拖移](https://gitlab.freedesktop.org/libinput/libinput/-/merge_requests/678)
- [Phoronix：libinput 支持三指拖移](https://www.phoronix.com/news/libinput-3-Finger-Dragging)
- [Apple：打开三指拖移](https://support.apple.com/102341)
- `man 8 ld.so`：安全执行模式下对 `LD_PRELOAD` 的限制
