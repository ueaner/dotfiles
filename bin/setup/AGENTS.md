# Agent 指南 — `bin/setup/`

> 本文档只讲 `bin/setup/` 初始化框架。仓库结构、跨平台约束、验证命令见开发 clone 根目录的
> `AGENTS.md`（`~/Projects/dotfiles/AGENTS.md`；部署到 `$HOME` 时不会包含这个文件，见 `01-dotfiles.sh`）。
> 事实以代码为准；发现过期请在同一次改动里修正。

基于 Bash 的工作站初始化与维护脚本集合，分阶段执行，支持平台特定脚本。目标平台是 Fedora（GNOME/Sway）和 macOS（Apple Silicon）。脚本直接在目标主机上运行，没有 CI。

## 入口

```bash
./main              # 交互式选择阶段（需要 fzf）
./main <section>    # 运行单个阶段：prelude | desktop | app | service | terminal | lang
./main all          # 按顺序运行所有阶段
./main help         # 显示帮助；非法 section 以 exit 2 退出
task                # Taskfile v3 包装，fzf 多选后调用 ./main <section>
```

文件名的**第一个数字**决定脚本属于哪个阶段（`main` 里的 `curr_idx="${filename:0:1}"`）：

| 数字 | 阶段 | 含义 |
|------|------|------|
| 0 | prelude | dotfiles、系统、主机名、包管理器底座 |
| 1 | desktop | 桌面环境 |
| 2 | app | 应用程序（含 aqua） |
| 3 | service | 服务 / 虚拟化 / 容器 / 本地 LLM |
| 4 | terminal | 终端环境 |
| 5 | lang | 编程语言工具 |

例如 `09-intel-based-macbook@fedora.sh` 属于阶段 0。新增脚本时编号要和阶段保持一致。

`Taskfile-v1.yml` 已废弃，只作参考；新行为只改 `Taskfile.yml`。

## 执行模型

1. `main` 开启 `set -euo pipefail`，然后 source `lib/init`。
2. `lib/init` 加载 `lib/` 下所有 `*.sh`（跳过 `*_test.sh`），再设置平台变量：
   - `ARCH`：取自 `uname -m`。
   - `KERNEL`：`darwin` 或 `linux`。
   - `SYSTEM`：`macos`，或 Linux 上 `/etc/os-release` 的 `ID`（例如 `fedora`）。
   - `DESKTOP`：macOS 上**直接设为 `aqua`**；Linux 上由 `lib/platform.sh` 的 `current_desktop()` 探测（`gnome` / `sway`，SSH 会话中可能为空）。

   此外，`lib/init` 还会为**首次运行**做准备。README 的引导流程是 clone 之后在同一个 shell 里直接运行 `main`，这时 dotfiles 的 env 还没有加载，所以 `lib/init` 会：
   - 预先把 `~/.local/bin`、aqua 的 bin 目录、`/opt/homebrew/{bin,sbin}` 加进 PATH；
   - 给 `AQUA_GLOBAL_CONFIG` 和 `AQUA_POLICY_CONFIG` 补上默认值。

   有了这两步，后续阶段刚装好的 brew、aqua 等工具不用重新 source 就能找到。`21-aqua.sh` 会再按当前主机名重新拼接 `AQUA_GLOBAL_CONFIG`。
3. `lib/trap.sh` 注册 ERR trap（`on_error`）并开启 `errtrace`，同时注册 EXIT/INT/TERM 处理；`main` 再通过 `push_exit_handler kill_bg_jobs` 注册后台作业清理。
4. `main` 遍历 `[0-9][0-9]-*.sh`，按阶段过滤，并按平台后缀过滤：

   ```bash
   PLATFORM_PATTERN="@(${KERNEL}|${SYSTEM}|${DESKTOP})"   # DESKTOP 为空时不加这个分支
   ```

   文件名含 `@` 的脚本，必须匹配三者之一才会执行；不含 `@` 的脚本在所有平台上都执行。
5. 匹配到的脚本用 `. "$f"` **source 到同一个进程**中执行。所有库函数、变量、trap、工作目录都在脚本之间共享。

## 脚本模板

```bash
#!/usr/bin/env bash
# 单行描述

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" && pwd)"
. "$SCRIPT_DIR/lib/init"

task "人类可读的任务名称"

# step "原子步骤" / info / success / warn / error / note
```

- `SCRIPT_DIR` 相对脚本自身计算，因此脚本既可以被 `main` source，也可以直接执行。
- 输出统一用 `lib/color.sh` 里的函数：`task` 是 L3 标题，`step` 是原子步骤，`info` / `success` / `warn` / `error` 是状态反馈；阶段标题 `main` 会自动打印。
- 平台特定脚本命名为 `NN-purpose@<macos|fedora|darwin|linux|gnome|sway|aqua>.sh`。同一编号可以有多个平台变体（例如 `16-gsettings-ui@gnome.sh` 和 `16-gsettings-ui@sway.sh`）。如果引入新的平台后缀，要同步更新 `main` 里的 `PLATFORM_PATTERN`。

## 编写规则（setup 专属）

在根 `AGENTS.md` §5 跨平台约束之外，setup 脚本还要遵守下面几条：

- **兼容 Bash 3.2**：prelude 阶段和 `@macos` 脚本会在只有 `/bin/bash` 3.2 的全新 Mac 上运行。可以用普通数组，但不能用 Bash 4+ 特性（见根 `AGENTS.md` §5）。
- **严格模式**：`set -euo pipefail` 加上 ERR trap，意味着任何非零返回、未定义变量、管道失败都会中止整个 `main`。可以容忍的失败用 `|| true`，或写成 `cmd || warn "..."`。变量引用一律加 `${VAR:-}` 默认值或先确认已定义（`GITHUB_PROXY` 等密钥变量的空默认值由 `lib/init` 提供）。
- **不污染共享进程**：不要 `cd`（需要切目录就放进子 shell `( cd ... )`）；临时函数用完 `unset -f`；不要修改全局 trap。
- **幂等**：每次 `./main all` 都可能重复执行脚本，所以要先检查状态再动作，例如 `brew list --formula/--cask`、`rpm -q`、文件是否存在、`launchctl list`，或用 done 标记文件。
- **安装钩子跟着包类型走**：`22-app@macos.sh` 里有 `CASK_PACKAGES` 和 `PACKAGES` 两个列表，各自有安装循环。安装后要执行的动作（例如 `brew services start`）必须写在该包所属类型的循环里。
- **路径**：引用框架内部文件时，用 `"$SCRIPT_DIR/lib/init"`、`"$SCRIPT_DIR/libexec/..."` 这样的绝对路径。新工具的安装目录如果不在 `lib/init` 预置的 PATH 里，要么把目录加进去，要么调用时写绝对路径。
- **不依赖父 shell 的环境变量**：用户 env（`env.d/*`）导出的变量，首次运行时都不存在。要用的话，必须在 `lib/init` 里给默认值，或者在脚本里自己计算，参考 `21-aqua.sh` 拼接 `AQUA_GLOBAL_CONFIG` 的做法。
- **按主机名区分的配置**：用 `$(hostname -s)` 在运行时获取主机名，因为 `03-hostname.sh` 可能刚改过它；同时要处理本机没有对应配置的情况，参考 `31-service@macos.sh` 的 frpc 段落。
- **macOS 上已移除的命令**：`spctl --add`、`spctl --list` 在 macOS 15 以后已不可用（返回 rc=4）。在 set -e 下调用会中止 main。

### 「禁用后续段落」开关不是 bug

脚本**中间**出现的 `is_sourced && return 0 || exit 0` 表示有意停用它后面的段落（通常是暂时的）。目前的用法：

- `32-lima.sh`、`33-lima-socket_vmnet@macos.sh`：开头就停用，整个脚本实际不执行（Lima 方案已暂停）。
- `31-service@macos.sh`：frpc 段落之后停用，后面的 shadowsocks、caddy、gost 段落不执行。锚点是注释「禁用后续段落」。

**给这类脚本新增配置时，必须写在停用行之前**，否则会静默失效。

注意区分：出现在 `if` 分支里的 `is_sourced && return 1 || exit 1`（以及 `return 0` 的前置检查跳过，比如 `34-container@macos.sh` 的平台检查）是正常的提前退出，不属于这个开关。

## 静态检查

```bash
cd ~/Projects/dotfiles/bin/setup   # 或部署后的 ~/bin/setup
shellcheck -x main lib/*.sh libexec/* [0-9][0-9]-*.sh
```

- `.shellcheckrc` 只设置了 `shell=bash` 和 `source=/dev/null`，没有全局禁用任何检查。确实需要 word splitting 的行，就在该行加 `# shellcheck disable=SC2086`。
- 不要引入新的 warning 或 error。
- 只能静态检查、无法在当前平台实测的脚本（`@fedora` / `@gnome` / `@sway`），在交付说明里写明「未实测」。
- `lib/color_test.sh` 是 UI 库输出效果的手动演示：`./lib/color_test.sh`。

## 文件布局

```text
bin/setup/
├── main                  # 入口
├── Taskfile.yml          # 当前的 task 包装
├── Taskfile-v1.yml       # 已废弃
├── README.md             # 面向用户的文档（中文）
├── .shellcheckrc
├── docs/                 # 本地 LLM（oMLX + Qwen4）方案 local-llm-qwen4.md、使用指南、评测脚本
├── files/                # 静态文件：chrome-flags.conf、dnf.conf、sway-3fg-drag.patch（上游 sway 三指拖移补丁）
├── lib/                  # 被 lib/init 自动加载
│   ├── init              # 加载器 + 平台检测
│   ├── array.sh          # array_index_of / array_get_at（兼容 zsh 的 1-based 下标）
│   ├── color.sh          # title/section/task/step/info/success/warn/error/note/item/spinner/progress …
│   ├── color_test.sh     # 手动演示，不会被自动加载
│   ├── platform.sh       # current_desktop / is_sourced
│   └── trap.sh           # on_error / push_exit_handler / on_exit / kill_bg_jobs
├── libexec/              # 独立的辅助可执行文件
│   ├── dnf-util
│   ├── frpc-sync         # Fedora：把 aqua 安装的 frpc 同步到 /usr/local/bin（供 nobody 运行的系统服务使用）
│   ├── gnome-custom-keybinding
│   ├── gnome-shell-extensions-downloader
│   ├── install-dmg       # macOS：默认装到 ~/Applications
│   ├── kernel-broadcom-wl
│   ├── pinyin-dict-import
│   └── sway-3fg-rpm      # Fedora：把三指拖移补丁打进 sway SRPM 并编译（docs/sway-3fg-drag.md）
└── NN-*.sh               # 阶段脚本（用 `ls [0-9][0-9]-*.sh` 查看当前列表）
```

## 关键脚本速记

- `01-dotfiles.sh`：把 `ueaner/dotfiles`、`ueaner/local` 分别 clone 成 `$HOME/.dotfiles`、`$HOME/.dotlocal` 两个 bare 仓库，再 checkout 到 `$HOME`、`$HOME/.local`。checkout 之后，用 sparse-checkout 排除根目录的 `AGENTS.md`、`README.md` 和 `docs/`。这一步必须放在 checkout 之后，并且要用 `git -C "$HOME"`，原因见脚本里的注释。
- `02-system.sh`：**会修改系统**，包括 NOPASSWD sudoers、input 用户组、udev 规则、inotify 限制、合盖行为（macOS 上是 `pmset -c disablesleep 1`）、`earlyoom`。macOS 上还会安装 LaunchDaemon `limit.maxfiles`，在开机时设置打开文件数上限。
- `05-packager@macos.sh`：引导安装 CLT，运行 Homebrew 官方安装脚本（前缀 `/opt/homebrew`），配置 TUNA 镜像与 `homebrew/cask` tap。
- `21-aqua.sh`：安装定制版 `aqa`（来自 `ueaner/aqua` releases），然后执行 `aqua install --all`；依赖 `AQUA_GLOBAL_CONFIG`。
- `22-app@macos.sh`：安装 brew 的 cask 和 formula。colima 是默认的 docker 运行时，并负责切换 docker context。
- `34-container@macos.sh`：apple/container + socktainer，提供兼容 Docker 的 socket 和名为 `socktainer` 的 docker context，作为可选方案。
- `35-local-llm@macos.sh`：从 DMG 安装 oMLX 并加入登录项，方案见 `docs/local-llm-qwen4.md`。
