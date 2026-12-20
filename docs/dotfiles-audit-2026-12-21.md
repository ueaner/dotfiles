# dotfiles 审核报告

- **日期**：2026-12-21（取自 `date +%F`）
- **对象**：`ueaner/dotfiles`，HEAD `9769d39`。工作区里有未提交的 `AGENTS.md`、`bin/setup/AGENTS.md`、`bin/setup/01-dotfiles.sh` 改动，以及未跟踪的 `docs/macos-compat-audit*.md`
- **环境**：macOS 27.2.1（Build 26B131，Apple Silicon，主机名 `mac26`；取自 `sw_vers`），`/bin/bash` 3.2.57，dotfiles 已部署为实时配置
- **范围**：
  - 全仓库，以 macOS 为重点：新 Mac 首次运行 setup、日常使用 shell 和 launchd 服务、多台 Mac 共用同一份配置。
  - 最近 10 个提交逐个审查了 diff。
  - `@fedora`、`@gnome`、`@sway` 脚本没有深入审查，Linux 侧只记录顺带发现的问题。
- **方法**：
  - 最近提交由我本人审查；setup 脚本、shell 环境与服务、`bin/` 与应用配置三块由子代理并行审查。
  - **每条发现都经我本人复核**：重跑命令或阅读代码。只靠阅读代码得出、没能实测的结论，标注为「推断」。
- **约定**：只列问题，按严重度排序。代码位置用「文件 + 锚点」表示，锚点是可以 grep 到的字符串。

## 汇总

| # | 严重度 | 问题 | 位置 |
|---|---|---|---|
| H1 | 高 | tmux LaunchAgent 每 10 秒崩溃重启一次，已累计 7.3 万次 | `.config/plist/LaunchAgents/io.github.tmux.plist` |
| H2 | 高 | 每个 shell 都在 `/tmp` 新建一个目录，现存 3.5 万个 | `env.d/00-xdg.sh` |
| H3 | 高 | `tmux-ssh-host` 每秒在远端重复执行 ssh 携带的命令 | `bin/tmux-ssh-host` |
| H4 | 高 | 按 README 在新 Mac 上首次运行 setup 会中止，且 brew/aqua 装完后 PATH 没更新 | `21-aqua.sh`、`05-packager@macos.sh` |
| H5 | 高 | 移除 aqua coreutils 后残留 107 个软链，核心命令变慢约 8 倍 | `22-app@macos.sh`、`env.d/05-path.sh` |
| H6 | 高 | zsh 的 `log()` 函数遮蔽了系统 `log` 命令，`/tmp/shell.log` 无限增长 | `.config/zsh/.zshenv` |
| H7 | 高 | 粘贴一次后 `extended_glob` 泄漏到全局，`HEAD^` 开始报错 | `rc.d/90-prompt.zsh` |
| H8 | 高 | colima 放进了 cask 列表，安装钩子永远不会执行 | `22-app@macos.sh` |
| M1–M13 | 中 | 补全缓存不更新、`git://`、gh 路径、frpc 写死主机名、`spctl`、libtool 等 | 见正文 |
| L1–L11 | 低 | 别名、个别脚本小缺陷、推断项 | 见正文 |

---

## 高

### H1. tmux LaunchAgent 每 10 秒崩溃重启一次

- **位置**：`.config/plist/LaunchAgents/io.github.tmux.plist` 的 `exec tmux -D` 和 `KeepAlive`；`.config/kitty/kitty.conf` 的 `tmux new-session -A -s TERM`。
- **触发条件**：登录时 kitty 先启动了 tmux server，或者 agent 的 server 退出过一次。之后 `tmux -D` 发现 server 已经存在，就转为客户端，执行默认的 `new-session`。launchd 下没有 tty，于是以退出码 1 退出。`KeepAlive` 每 10 秒把它拉起一次，循环不止。
- **后果**：
  - 实际托管 tmux server 的是 kitty，而不是 launchd，这正好是 plist 注释里想避免的情况：kitty 退出时 server 会被一起清掉。
  - 每次重启都会跑一遍 `zsh -l`，直接放大了 H2 和 H6。
- **证据**：
  - `launchctl list` 显示 `- 1 io.github.tmux`，即没有在运行，上次退出码为 1。
  - `/tmp/tmux-launchd.stderr.log` 共 73425 行，内容全是 `open terminal failed: not a terminal`，复核期间还在增长。
  - 子代理复现过：先在独立 socket 上 `tmux new -d` 起一个 server，再对同一 socket 执行 `tmux -D </dev/null`，得到同样的报错，rc=1。
- **建议**：
  - 先判断 server 是否已存在，存在就 `exit 0`，例如 `tmux has-session 2>/dev/null && exit 0; exec tmux -D`。
  - 或者把 `KeepAlive` 改成 `{SuccessfulExit: false}` 并让上面的情况以 0 退出。
  - 同时让 kitty 只当客户端连接，不负责启动 server。

### H2. `XDG_RUNTIME_DIR` 每个 shell 新建一个 `/tmp/run-501.XXX` 目录

- **位置**：`.config/shell/env.d/00-xdg.sh` 的 `export XDG_RUNTIME_DIR=${XDG_RUNTIME_DIR:-$(/usr/bin/mktemp -d /tmp/run-$UID.XXX)}`。
- **触发条件**：macOS 的 launchd 环境里没有这个变量，所以每个没有从父进程继承它的 shell 都会执行一次 `mktemp`，非交互的 login shell 也不例外。
- **后果**：
  - 加上 H1 每 10 秒一次的循环，每天新增约 8600 个目录。
  - `XXX` 只有 3 个随机字符，目录越多，`mktemp` 冲突越多，最终可能失败。
  - 不同 shell 拿到的目录各不相同，失去了「运行时目录」本该有的共享语义。
- **证据**：`ls -d /tmp/run-501.* | wc -l` 结果为 35391。
- **建议**：在 macOS 上使用固定路径，例如 `${TMPDIR}runtime-$UID`，先 `mkdir -m 700 -p` 再导出；或者只在 Linux 上设置这个变量。修复后清理现有目录。

### H3. `tmux-ssh-host` 每秒在远端重复执行 ssh 携带的命令

- **位置**：`bin/tmux-ssh-host` 的 `host=$("$@" -G ...)`。调用方是 `.config/tmux/tmux.conf` 的 `automatic-rename-format ... #(~/bin/tmux-ssh-host #{pane_pid})`，且 `status-interval 1`。
- **触发条件**：pane 里运行的是带远端命令的 ssh，例如 `ssh host htop`、`ssh -t host tmux a`。
- **后果**：
  - `-G` 被追加在远端命令之后，ssh 不再把它当作选项，而是当作远端命令的参数。于是 ssh 会正常建立连接，并执行 `htop -G` 这样的命令。
  - 状态栏每秒刷新一次，所以**每秒都会新建一个 SSH 会话并在远端执行一次命令**。
  - 次要问题：
    - `/tmp/xreaker.log` 不断追加，没有轮转。
    - 前台进程是从 `ps -t` 列表里取第一个不是 shell 的进程，pane 里有后台作业时会选错。
    - `date +%6N` 依赖 GNU date。
- **证据**：
  - `ssh -o ConnectTimeout=2 nonexistent.invalid echo hi -G` 报 `Could not resolve hostname`，说明它在尝试连接。
  - 对照组 `ssh nonexistent.invalid -G` 正常输出 `host nonexistent.invalid`。
- **建议**：只取出 ssh 的选项和目标主机，再执行 `ssh -G <目标>`。可以先跳过选项和它们的参数，取第一个位置参数作为主机；或者直接解析 `ps` 输出里的 `user@host`。

### H4. 按 README 在新 Mac 上首次运行 setup 会中止

- **位置**：
  - `bin/setup/21-aqua.sh` 的 `if [[ -z "$AQUA_GLOBAL_CONFIG" ]]`；
  - `bin/setup/05-packager@macos.sh` 在**安装 brew 之前**就 source 了 `04-brew.sh`；
  - `README.md` 的「快速开始」。
- **触发条件**：README 的流程是在同一个 shell 里 clone、checkout 后直接运行 `~/bin/setup/main`，这时这个 shell 还没有加载 `~/.config/shell/env`。
- **后果**，按执行顺序：
  1. `05-packager`：`04-brew.sh` 里的 `[[ -x /opt/homebrew/bin/brew ]]` 此时为假，导出 PATH 的那段被跳过。brew 装完之后，当前进程的 PATH 里仍然没有它。
  2. `21-aqua`：`AQUA_GLOBAL_CONFIG` 只由 `env.d/90-apps.sh` 导出，`lib/init` 只给 `GITHUB_PROXY` 补了默认值。在 `set -u` 下这里报 unbound variable，**main 中止**，3x、4x、5x 阶段都不会执行。
  3. 即使修好第 2 步，问题还会接连出现：
     - `aqua install --all` 找不到刚装进 `~/.local/bin` 的 aqua；
     - `22-app` 里的裸 `brew` 全部失败，又被 `|| warn` 吞掉，整段静默失败；
     - `45-man` 的 `uv tool install` 和 `51-rust` 的 `rustup completions` 会让 main 中止。
- **证据**：
  - 子代理在 `env -i HOME=$HOME PATH=/usr/bin:/bin...` 这样的干净环境下，复现了 `AQUA_GLOBAL_CONFIG: unbound variable`；在同一环境里 `command -v brew aqua uv rustup` 全部找不到。
  - 我核对了代码：21-aqua、05-packager、45-man、51-rust 的相关语句都和上面的描述一致。
- **建议**：
  - 在 `lib/init` 里补上 `: "${AQUA_GLOBAL_CONFIG:=$HOME/.config/aqua/aqua.yaml}"`，并把 `/opt/homebrew/bin`、`~/.local/bin`、`~/.local/share/aquaproj-aqua/bin` 预先加进 PATH。
  - 05 装完 brew 之后重新 source `04-brew.sh`，这和 `34-container@macos.sh` 的做法一致。
  - 另外，README 第 1 步可以补上 sparse-checkout 设置，与 `01-dotfiles.sh` 保持一致。

### H5. 移除 aqua coreutils 后残留软链，核心命令每次都要绕道 aqua

- **位置**：提交 `d9f4d9f` 移除了 `uutils/coreutils`，但 `bin/setup/22-app@macos.sh` 开头的 coreutils 段（`for cmd in $(coreutils --list)`）没有同步清理；`env.d/05-path.sh` 的 `path_prepend ... uutils/bin` 也还在。
- **后果**：
  - `~/.local/share/uutils/bin/` 下的 107 个软链（`ls`、`cat`、`sort`、`date` 等）仍然指向 aqua-proxy。aqua 先报 `command is not found`，再回退到 PATH 里的 GNU coreutils。
  - 这个 PATH 已经同步进 launchd，所以 GUI 进程和 tmux 同样受影响。
  - 22-app 里这段代码已经失效：新机器上直接跳过；本机重跑时既不会建链，也不会清理旧链。
  - 新 Mac 上如果没有 brew coreutils，就会回退到 BSD 版本，命令行为跟着改变。
- **证据**：
  - `aqua which coreutils` 返回 `error="command is not found"`。
  - `which -a ls` 第一个结果是 `~/.local/share/uutils/bin/ls`。
  - 调用 20 次取平均：经过 uutils 软链每次 30.5 ms，直接用 gnubin 每次 3.9 ms。
- **建议**：删掉 22-app 里的 coreutils 段和 `05-path.sh` 中的 `uutils/bin`，并清理 `~/.local/share/uutils/`。

### H6. `.zshenv` 的 `log()` 遮蔽了系统 `log` 命令

- **位置**：`.config/zsh/.zshenv` 的 `log() {`（`.bashrc` 里也有同名函数）。
- **触发条件**：在任何 zsh 中执行 `log show` 或 `log stream`，包括 `zsh -c` 和 zsh 脚本。
- **后果**：
  - 系统日志命令被吞掉：参数被写进 `/tmp/shell.log`，什么都不输出，返回 0。`41-terminal@macos.sh` 用 `log show` 检测 syspolicyd，在 zsh 环境下也会受影响。
  - 每启动一个 shell 都往日志里写内容，没有轮转。
- **证据**：
  - `zsh -c 'whence -w log'` 输出 `log: function`。
  - `/tmp/shell.log` 已有 22 MB。
- **建议**：把函数改名为 `_shell_log` 之类，并默认关闭，只在设置了调试变量时才写日志。

### H7. 粘贴一次后 `extended_glob` 泄漏到全局

- **位置**：`.config/shell/rc.d/90-prompt.zsh` 的 `clean-bracketed-paste()` 里执行了 `setopt extended_glob`，但没有配合 `LOCAL_OPTIONS`。
- **后果**：
  - 会话里第一次粘贴之后，`git show HEAD^`、`git reset HEAD^` 等命令报 `no matches found`，`#`、`~` 的含义也跟着改变。
  - 反过来，第一次粘贴之前，`cleanup-accept-line` 里依赖 extended_glob 的 `##` 模式不会生效。
- **证据**：`zsh -f -c 'f(){ setopt extended_glob; }; f; [[ -o extendedglob ]] && echo LEAKED'` 输出 `LEAKED`。
- **建议**：在函数开头改为 `setopt local_options extended_glob`；`cleanup-accept-line` 同样处理。

### H8. colima 放错了列表，安装钩子永远不会执行（最近提交 `e9ea2b6`）

- **位置**：`bin/setup/22-app@macos.sh`。`colima` 在 `CASK_PACKAGES` 里，而 `case "$pkg" in colima)` 这段钩子写在 formula 的 `PACKAGES` 循环里。
- **后果**：
  - colima 是 formula 而不是 cask，所以 `brew install --cask colima` 会失败，只打一条 warn。
  - 钩子里的 `brew services start colima` 和 `docker context use colima` 永远不会执行。
  - 这次改动还和 `34-container@macos.sh` 冲突：后者使用名为 `socktainer` 的 docker context，并在结尾提示用户切换过去。两套方案在争同一个 docker context。
- **证据**：`brew info --json=v2 colima` 只有 formula，没有 cask。
- **建议**：把 colima 移到 `PACKAGES` 列表，并决定默认使用哪个 docker context，再同步修改 34 的提示语。

---

## 中

### M1. compinit 实际上总是走 `-C`，新安装的补全一直不生效

- **位置**：`rc.d/20-completion.zsh` 的 `! "$ZSH_COMPDUMP" -nt "${TMPDIR:-/tmp}"`。
- **问题**：macOS 上 `$TMPDIR` 的修改时间几乎时刻在变，所以补全缓存永远不会比它新，于是每次都走 `compinit -C`。注释里说的「24 小时」逻辑实际并不成立。
- **证据**：`~/.cache/zsh/zcompdump` 的修改时间停在 11-11，而 `$TMPDIR` 是 12-21。子代理逐个检查过，`_docker`、`_limactl`、`_container` 都不在缓存里。
- **建议**：改成按缓存文件自身的年龄判断，例如 `[[ -n $ZSH_COMPDUMP(#qN.mh-24) ]]`，或者比较 fpath 目录的修改时间。

### M2. `github:` / `gist:` 简写被改写成已废弃的 `git://` 协议

- **位置**：`.config/git/config` 中 `insteadOf = "github:"`、`insteadOf = "gist:"` 所在的两个 `[url "git://..."]` 段。
- **后果**：GitHub 从 2022 年起关闭了 `git://` 协议，所以用这两个简写做 clone 或 fetch 会一直卡到超时。push 走的是 `pushInsteadOf`，不受影响。
- **证据**：`git ls-remote --get-url github:foo/bar` 输出 `git://github.com/foo/bar`；子代理实测 `git ls-remote git://github.com/git/git.git` 超时。
- **建议**：改成 `https://github.com/`。

### M3. git credential helper 写死了 `/usr/bin/gh`

- **位置**：`.config/git/config` 里 `[credential "https://github.com"]` 和 `[credential "https://gist.github.com"]` 两段的 `helper = !/usr/bin/gh auth git-credential`。
- **后果**：macOS 上 `/usr/bin/gh` 不存在，本机的 gh 来自 aqua，所以通过 HTTPS 远端操作 GitHub 时认证会失败。
- **建议**：改成 `!gh auth git-credential`，让它走 PATH。这样会经过 `bin/gh` 包装脚本，用的是钥匙串里的凭据。

### M4. frpc 的 plist 写死了 `frpc-mac26.toml`

- **位置**：`.config/plist/LaunchAgents/org.gofrp.frpc.plist` 的 `ProgramArguments`；`31-service@macos.sh` 中 `frpc-mac26.toml` 的软链逻辑。
- **后果**：在 mac14、mac15 上，只有 `frpc-mac26.toml` 存在时才会建软链，但 plist 无论如何都会被加载。结果 frpc 带着一个不存在的配置文件启动，加上 `KeepAlive=true`，会陷入崩溃循环。
- **证据**：`~/.local/etc/frp/` 下的配置文件按主机命名：`frpc-cb13.toml`、`frpc-mac14.toml`、`frpc-mac15.toml`、`frpc-mac26.toml`、`frpc-mi11.toml` 等。
- **建议**：plist 改用与主机无关的路径 `/opt/homebrew/etc/frpc.toml`，由脚本按 `$HOSTNAME` 把它软链到对应的配置文件；如果当前主机没有对应配置，就不加载 plist。

### M5. `41-terminal@macos.sh` 用到的 `spctl --add` 已经被系统移除

- **位置**：`sudo spctl --add "$nvim_bin"`，以及其后的 `sudo spctl --list | grep nvim`。
- **触发条件**：恰好是这段代码要处理的场景，即 syspolicyd 正在反复验证 nvim。
- **后果**：命令返回非零，main 中止。即使不中止，规则也没有加上，后面的 `grep` 匹配不到，一样会中止。
- **证据**：本机执行 `spctl --add --label test /usr/bin/true`，输出 `This operation is no longer supported`，rc=4。sudo 下的结果是推断的，没有实测。
- **建议**：只保留 `codesign -s - -f`；把 `spctl` 那两行删掉，或者加上 `|| true`。

### M6. gnubin 通配让 GNU libtool 遮蔽了 Apple libtool

- **位置**：`env.d/05-path.sh` 的 `path_prepend "${HOMEBREW_PREFIX}"/opt/*/libexec/gnubin`。
- **后果**：`libtool` 解析到 brew 的 GNU 版本。原生构建流程（Xcode、cc-rs、CMake）里 Apple 风格的 `libtool -static` 会失败。这个 PATH 还会同步进 launchd，GUI 应用也受影响。
- **证据**：`which -a libtool` 的第一个结果是 `/opt/homebrew/opt/libtool/libexec/gnubin/libtool`，用它执行 `-static` 直接输出 usage 报错。
- **建议**：不再用通配，改为显式列出需要的包（coreutils、findutils、gnu-sed、gnu-tar、grep 等），把 libtool 排除在外。

### M7. Homebrew 已经禁用了 alacritty 和 qq 两个 cask

- **位置**：`22-app@macos.sh` 的 `CASK_PACKAGES`。
- **后果**：每次运行这两个 cask 都安装失败，只打一条 warn。仓库里有 `.config/alacritty` 配置，但新 Mac 上已经装不上 alacritty 了。
- **证据**：`brew info --cask --json=v2` 显示 alacritty `disabled=true 2026-09-01 fails_gatekeeper_check`，qq `disabled=true 2026-12-02`。
- **建议**：从列表中移除，或者改用官方 DMG，用 `libexec/install-dmg` 安装。

### M8. `telnet` 函数在 bash 下必然 command not found

- **位置**：`rc.d/00-functions.sh` 的 `telnet()` 里 `if type -p telnet`。
- **问题**：函数自己也叫 telnet，而 bash 的 `type -p` 遇到函数时不输出任何内容，却返回 0。于是函数总是进入 `command telnet` 分支，但 macOS 默认没有 telnet。zsh 下这段逻辑是正常的。
- **证据**：在 bash 下定义 `f(){ :; }` 后执行 `type -p f`，没有输出，rc=0。
- **建议**：改成 `command -v telnet >/dev/null` 判断外部命令，bash 下也可以用 `type -P`。

### M9. grep 别名里的 `--exclude-dir={.git}` 没有排除任何目录

- **位置**：`rc.d/05-aliases.sh` 的 `alias grep=...`。
- **问题**：只有一个元素的花括号，bash 和 zsh 都不会展开，grep 收到的是字面量 `{.git}`，而 grep 自己的通配不支持花括号。
- **证据**：`bash -c 'echo --exclude-dir={.git}'` 和 `zsh -c 'echo --exclude-dir={.git}'` 都原样输出。
- **建议**：改成 `--exclude-dir=.git`。

### M10. `GITHUB_PROXY` 在定义之前就被使用

- **位置**：`env.d/60-dev.sh` 中 `UV_PYTHON_INSTALL_MIRROR=${GITHUB_PROXY}...` 一行在前，同一文件后面的 `. ~/.local/etc/token.sh` 才定义 `GITHUB_PROXY`。
- **后果**：从 GUI 这类干净环境启动的第一层 login shell 里，uv 的镜像地址不带代理前缀。嵌套 shell 继承了已导出的变量，所以看起来一切正常，问题很隐蔽。
- **建议**：把 `token.sh` 的 source 挪到文件开头。

### M11. shell 启动阶段会执行 sudo

- **位置**：`env.d/60-dev.sh` 的 `sudo launchctl limit maxfiles 10240 unlimited`；`env.d/05-path.sh` 的 `sudo launchctl config user path "$PATH"`。
- **后果**：
  - `launchctl limit` 的设置在重启后会丢失，所以每次开机后的第一个 shell 都会执行 sudo。非交互 shell 也一样，包括 H1 里每 10 秒一次的 `zsh -l`。
  - 新机器在 `02-system` 写入 NOPASSWD 之前开 shell，会弹出密码提示；launchd 环境下没有 tty，sudo 会直接失败。
  - 本机之所以静默通过，只是因为 sudoers 里配了 NOPASSWD。
- **建议**：用 LaunchDaemon plist 持久化 maxfiles，由 `02-system.sh` 部署；shell 启动阶段不再执行 sudo。

### M12. `bin/git-ls-files-x` 在仓库子目录下没有任何输出

- **位置**：`abs_file="$wt_root/$file"`。
- **问题**：`git ls-files` 输出的是相对当前目录的路径，脚本却把它拼在仓库根目录后面，于是所有文件都被判定为不存在。
- **证据**：在仓库根目录运行输出 71 行，在 `bin/` 下运行输出 0 行。
- **建议**：改用 `git ls-files --full-name`，或者先 `git -C "$wt_root" ls-files`。

### M13. `bin/plview` 在 BSD mktemp 下第二次运行就失败

- **位置**：`tmpf=$(mktemp /tmp/plist-XXX.$fmt)`、`cat $tmpf`。
- **问题**：BSD mktemp 只替换结尾的 X，而这里的 X 后面还跟着扩展名，所以第一次运行会创建一个字面量文件 `/tmp/plist-XXX.xml`，第二次就因为文件已存在而失败。之后 `$tmpf` 为空，没加引号的 `cat $tmpf` 退化成不带参数的 `cat`，会一直等待 stdin（这一点是推断）。目前本机能正常用，只是因为 PATH 里有 GNU mktemp。
- **证据**：`/usr/bin/mktemp -u /tmp/plist-XXX.xml` 原样返回 `/tmp/plist-XXX.xml`。
- **建议**：改用 `mktemp -t plist`，或者直接 `plutil -convert ... -o -` 输出到 stdout，省掉临时文件。

---

## 低

| # | 问题 | 位置 | 说明 |
|---|---|---|---|
| L1 | 三个 Linux 专属别名在 macOS 上执行即报错 | `rc.d/05-aliases.sh` 的 `free`、`lip`、`ifactive` | `lip` 还依赖 `clipcopy`，而它定义在 `10-clipboard.zsh` 里，bash 下不存在 |
| L2 | 编号菜单输入以 0 开头的数字时报错 | `bin/cc-cloud` 的 `((choice >= 1 && ...))` | 输入 `08` 时 bash 按八进制解析，报 `value too great for base` |
| L3 | 邮件模板引用的路径已经失效 | `bin/mytask` heredoc 中的 `~/bin/kernel-broadcom-wl` | 脚本已移到 `bin/setup/libexec/`（只影响 Fedora） |
| L4 | `default-terminal` 随启动 server 的一方变化 | `tmux.conf` 中 `%if "#{!=:${TERM},}"` 那一段 | 有意沿用 `$TERM`，以解决 launchd 下 TERM 为空的问题。但当前值为 `xterm-kitty`，而 tmux 文档要求使用 tmux/screen 系列。H1 修好、由 launchd 启动 server 后会变回 `tmux-256color`，仍建议固定为 `tmux-256color` |
| L5 | `MOZ_ENABLE_WAYLAND` 无条件导出 | `env.d/90-apps.sh` 的 `# Native Wayland for Firefox` | 在 macOS 上没有意义，无害 |
| L6 | 使用了 Bash 4 语法 | `bin/setup/libexec/pinyin-dict-import` 的 `${ext,,}` | Linux 专用工具，不会在 macOS 上运行 |
| L7 | kata 内核下载步骤不幂等（推断） | `34-container@macos.sh` 中 `kata_tar` 相关段落 | 中断后留下的半截 tarball 会被复用，`tar -tf` 失败后 main 中止；`--recommended` 分支没有加 `\|\|` 保护 |
| L8 | 用 `sudo -n true` 判断是否已配置 NOPASSWD（推断） | `02-system.sh` | sudo 凭证还在缓存期内时会误判为已配置，于是跳过写入 sudoers |
| L9 | 首次运行时漏掉按主机区分的 aqua 配置（推断） | `03-hostname.sh` 与 `env.d/90-apps.sh` | `AQUA_GLOBAL_CONFIG` 是按改名前的主机名拼出来的，需要换一个新 shell 重跑才能补上 |
| L10 | 内核检查遇到非 JSON 响应时误报通过（推断） | `bin/omlx-doctor` 的 `missing=$(python3 ...)` | `curl` 没有加 `-f`，python 解析异常后 `missing` 为空，于是判定为全部可用 |
| L11 | clone 失败后继续执行后续命令（推断） | `bin/git-sparse-checkout` | 没有 `set -e`；如果目标目录位于另一个仓库内部，可能误改外层仓库的 sparse-checkout 规则 |

顺带发现（Linux）：`lib/platform.sh` 的 `current_desktop` 里 `$XDG_CURRENT_DESKTOP` 没有加 `:-`，而且 `pgrep` 匹配不到时会返回非零。Fedora 下通过 SSH 登录、又没有桌面变量时，`lib/init` 本身就会中止。这一条是推断，没有在 Fedora 上实测。

---

## 检查过、没发现问题的项

- **最近提交**：
  - `9769d39`：eza 版本号格式正确。
  - `3ef8f30`：tmux 的 `update-environment` 写法正确。
  - `b691e3c`：tag 的 versionsort 后缀顺序正确。
  - `1018fa6`：Hammerspoon 按键转发逻辑没有发现缺陷。
  - `b456b5b`：bottom 的过滤规则用的是忽略列表，不依赖具体网卡名；btm 确实读取 `~/.config/bottom/`。
  - `642bf2b`：waylaunch 的 pytest 3 个用例通过，ruff 和 mypy 都没有报错。
  - `9194142`：旧名 `claude-code-select` 只剩一处改名说明。
  - `d9f4d9f`：lazysql 和 rainfrog 在其他地方没有残留引用（coreutils 的残留见 H5）。
- **Bash 3.2 兼容**：`bin/setup` 下的 macOS 脚本、`main` 和 `lib/` 用 `/bin/bash -n` 检查语法全部通过，也没有用到 Bash 4 的特性（唯一例外见 L6）。
- **静态检查**：`shellcheck -x -S warning` 检查 setup 框架，没有任何输出；`.config` 下的 shell 文件用 `bash -n` / `zsh -n` 检查全部通过。
- **shell 启动**：bash 3.2 和 zsh 在干净环境下做 login 交互启动，stderr 没有报错。zsh 约 0.08 秒，bash 约 0.21 秒，启动时没有联网，也不会 fork brew。
- **配置文件语法**：7 个 plist 用 `plutil -lint` 检查全部通过；`.config` 下的 yaml、toml、json 都能正常解析；kitty 配置能正常加载；aqua 配置没有重复包，所有 `registry: local` 包都能在本地 registry 里找到。
- **共享进程状态**：setup 的各阶段脚本没有 `cd`、`trap`、`set` 或 `shopt`，也不会覆盖 `main` 自己用到的变量。
- **其他**：
  - 新部署的 `01-dotfiles.sh` sparse-checkout 在沙箱里复现通过，本机规则也符合预期。
  - `bin/gh` 包装脚本在 BSD 环境下工作正常。
  - `base.sh` 里的 `sort -C -V` 在 BSD sort 下结果正确。
  - `libexec/install-dmg` 在 `~/Applications` 不存在时能自动创建目录。
  - 主机名在 bash（`HOSTNAME`）和 zsh（`HOST`）下都能正确取到。

## 建议的修复顺序

1. **先止血**，这几项还在持续造成损害：H1（tmux 崩溃循环）→ H2（清理 `/tmp/run-501.*`）→ H3（`tmux-ssh-host`）→ H6（`log()`）。
2. **影响日常使用**：H5、H7、M1、M2、M3、M6。
3. **新机器首次部署**：H4、H8、M5、M7、M11，修完后在全新环境里实测一遍 `main all`。
4. **其余各项**：按需修复。

---

## 修复记录（2026-12-21）

除 L4 外全部修复，改动位于开发 clone，尚未提交。L4 是有意的设计，保持不变；H1 修好后，`default-terminal` 会自然变回 `tmux-256color`。

**验证方式**：
- **静态检查**：setup 框架 `shellcheck -S warning` 无输出；改过的脚本用 `/bin/bash` 3.2 做语法检查；shell 配置用 `bash -n` / `zsh -n` 检查；plist 用 `plutil -lint` 检查。
- **集成测试**：把仓库复制到临时 HOME，用真实的 zsh/bash 交互式启动逐项验证。测试时把 `sync_vars_to_user_environment` 替换成空操作，避免写入 launchd。

| # | 修复 | 验证结果 |
|---|---|---|
| H1 | plist 先检测 server：已有 server 就 `wait-for` 等它退出，否则 `tmux -D` | 在独立 socket 上测了 3 个场景：已有 server 时不崩溃、server 退出后 agent 跟着退出、没有 server 时由 agent 接管 |
| H2 | 改为固定的 `$TMPDIR/run-$UID`，存在即复用，权限 700 | bash/zsh 共 6 次启动都拿到同一个目录，随机目录数不再增加 |
| H3 | 只取目标主机之前的 ssh 选项，执行 `ssh -G <目标>`；调试日志默认关闭 | 5 种命令行都解析正确，耗时 0 秒，没有发起连接 |
| H4 | `lib/init` 预置 PATH 并给 aqua 变量默认值；05 装完 brew 后重新 source `04-brew.sh`；21 在运行时重新拼接配置 | 干净环境 + bash 3.2 + `set -euo pipefail` 下能找到 brew、aqua、uv，不再报 unbound variable |
| H5 | 删除 22-app 的 coreutils 段，`05-path.sh` 不再加入 `uutils/bin` | PATH 中不再包含 uutils |
| H6 | 函数改名为 `shlog`，默认关闭，设置 `SHELL_STARTUP_LOG=1` 才记录；41-terminal 改用 `/usr/bin/log` | `log` 解析为系统命令，`/tmp/shell.log` 增长 0 字节 |
| H7 | 两个 widget 都改为 `setopt local_options extended_glob` | 调用后 `extended_glob` 没有泄漏 |
| H8 | colima 移到 formula 列表并排在 docker 之后；钩子加上 `\|\| warn`；34 的提示改为 colima 为默认 | 代码审查 |
| M1 | 用 `(N.mh-24)` 按缓存文件自身的修改时间判断；完整初始化后 `touch` 刷新 | 过期缓存被重建（包含 `_docker`），第二次启动走 `-C` |
| M2 | `git://` 改为 `https://` | `github:foo/bar` 解析为 `https://github.com/foo/bar` |
| M3 | helper 改为 `!gh auth git-credential` | 用真实登录状态测试，能拿到凭据 |
| M4 | plist 改用固定路径 `frpc.toml`，由 31 按 `hostname -s` 建软链；本机没有对应配置时不加载 plist | 代码审查，确认本机的 `frpc-mac26.toml` 存在 |
| M5 | 删除 `spctl --add/--list`，只保留 `codesign` | 代码审查 |
| M6 | gnubin 通配排除 libtool | `libtool` 解析到 `/usr/bin/libtool` |
| M7 | 注释掉已禁用的 alacritty 和 qq | — |
| M8 | 只查 PATH 中的外部命令（bash 用 `type -P`，zsh 用 `whence -p`） | bash 下调用时走 nc 分支 |
| M9 | 改为 `--exclude-dir=.git` | 测试目录里 `.git` 下的匹配被排除 |
| M10 | `token.sh` 移到 `60-dev.sh` 开头加载 | 干净环境的 login shell 中，镜像地址带上了代理前缀 |
| M11 | maxfiles 改由 LaunchDaemon `limit.maxfiles` 设置（02 负责安装）；`05-path.sh` 改用 `sudo -n` | 代码审查；plist 通过 lint |
| M12 | 改为 `git -C "$wt_root" ls-files` | 在仓库根目录和子目录下都输出 71 行 |
| M13 | 用 `plutil -o -` 直接输出，去掉临时文件；支持 `-h` | 在 BSD 环境下连续运行两次都返回 0 |
| L1 | free 和 ifactive 加 `command -v` 判断；`lip` 改成函数，macOS 上用 `ipconfig getifaddr` | 在 macOS 上不再定义这两个别名 |
| L2 | 先用 `10#` 把输入归一化为十进制 | 输入 `08`、`09` 能选中对应项 |
| L3、L5、L6 | 修正路径；仅在 Linux 上导出；改用 `tr` 转小写 | L6 已实测 |
| L7 | 先下载到 `.part` 再改名；内核成员匹配失败时退回 `--recommended`，并加 `\|\|` 保护 | 代码审查 |
| L8 | 改用 `sudo -n -l` 检查 NOPASSWD 规则 | 已确认本机的输出格式 |
| L9 | 见 H4 | 拼接逻辑在 3 种情况下实测正确 |
| L10 | `curl -f`；JSON 解析失败时输出 unknown | 非 JSON 输入时输出 unknown |
| L11 | clone 失败即退出；确认 `$ldir` 就是仓库根目录（用 `pwd -P` 对齐物理路径） | clone 失败时外层仓库不受影响 |
| 顺带 | `platform.sh` 加 `:-` 和 `\|\| true`；`main` 用绝对路径重新执行自身；`vi-yank` 改用 `printf '%s'` | `set -u` 下 `current_desktop` 返回 0 |
