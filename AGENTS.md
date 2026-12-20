# Agent 指南 — ueaner/dotfiles

> 本文档描述**这个仓库**：它是什么、怎么组织、有哪些约束，以及改完怎么验证。
> `bin/setup/AGENTS.md` 补充 setup 框架的细节。
> 文档会过期，事实以代码为准；发现不一致时，请在同一次改动里修正本文档。

## 1. 仓库是什么

- 遵循 [XDG Base Directory] 规范的个人 dotfiles，目标平台是 **Fedora（GNOME/Sway）和 macOS（Apple Silicon）**，两者都是一等公民。
- 包含工作站初始化框架 `bin/setup/`，以及一个 Python 小项目 `bin/waylaunch/`（Wayland 启动器）。
- 没有 CI，也没有正式测试；验证靠静态检查和手动运行（见 §6）。

[XDG Base Directory]: https://specifications.freedesktop.org/basedir-spec/basedir-spec-latest.html

### 实时配置：两种 Git 使用方式

开发时用普通 clone（`~/Projects/dotfiles`）。在目标机器上，`bin/setup/01-dotfiles.sh` 会把仓库部署成 **bare** 仓库，work-tree 直接就是 `$HOME`：

```bash
alias dotfiles='git --git-dir=$HOME/.dotfiles --work-tree=$HOME'
alias dotlocal='git --git-dir=$HOME/.dotlocal --work-tree=$HOME/.local'
```

因此 `$HOME` 下被跟踪的文件就是**正在生效的配置**，改错了会直接影响用户的 shell 和桌面。
改动需要提交，再通过 `git push` 加 `dotfiles pull` 同步到各台机器。

部署时，`01-dotfiles.sh` 会用 sparse-checkout 排除根目录的 `AGENTS.md`、`README.md` 和 `docs/`。
原因是 coding agent 会从工作目录逐级向上加载 `AGENTS.md`，如果它放在 `$HOME`，`~` 下的所有项目都会引用到。
所以**本文件只存在于开发 clone 中，开发工作也应该在那里进行**。查看当前排除规则：`dotfiles sparse-checkout list`。

## 2. 目录结构

| 路径 | 含义 |
|------|------|
| `.bashrc`、`.bash_profile`、`.zshenv` | 部署到 `$HOME` 的 Shell 启动文件 |
| `.config/` | XDG 应用配置（shell、zsh、sway、tmux、aqua、hammerspoon 等） |
| `.config/plist/` | macOS 的 LaunchAgents / LaunchDaemons |
| `Library/KeyBindings/` | macOS Cocoa 按键绑定，直接部署到 `~/Library` |
| `.local/` | 只跟踪少量文件（背景图、desktop 文件、图标等）；其余内容（如存放密钥的 `.local/etc/`）由 `dotlocal` bare 仓库管理 |
| `.ssh/` | 只跟踪 `config.example` 和目录占位文件 |
| `.cargo/`、`.gradle/` | 国内镜像配置 |
| `bin/` | 个人可执行脚本（见 §4） |
| `bin/setup/` | 分阶段初始化框架，见 `bin/setup/AGENTS.md` |
| `bin/setup/docs/` | 本地 LLM（oMLX + Qwen4）的方案、使用指南和评测 |
| `bin/waylaunch/` | Python 写的 Wayland 启动器 |
| `docs/` | 仓库级文档。`architecture.md` 是架构重设计 RFC，**只是提案，不代表现状** |

## 3. Shell 环境加载

- `~/.zshenv` 设置 `ZDOTDIR=~/.config/zsh`，然后 source `~/.config/zsh/.zshenv`。
- login shell 和交互式 shell 最终都会 source `~/.config/shell/env`，入口分别在 `.config/zsh/.zprofile`、`.config/zsh/.zshrc` 和 `.bashrc`。
  `env` 用 `SHELL_ENV_LOADED` 防止重复加载，再按编号 source `env.d/*`。
- 交互式 shell 接着按编号 source `rc.d/`：bash 只加载 `*.sh`，zsh 会加载 `*.sh` 和 `*.zsh`。
- `rc.d/99-include-localrc.sh` 最后 source `~/.config/shell/.localrc`，用于本机私有覆盖。

关键的 env 文件：

- `00-xdg.sh`：定义 `XDG_*` 目录，以及 `XDG_BACKUP_DIR=~/backup`。macOS 上 `XDG_RUNTIME_DIR` 是固定的 `$TMPDIR/run-$UID`（存在即复用）。
- `03-user-environment.sh`：`sync_vars_to_user_environment()` 把变量写入 `~/.config/environment.d/<file>`，并导入 systemd（Linux）或 launchd（macOS）的用户环境。它**只在交互式 shell 中执行**，`$-` 不含 `i` 时直接返回。
- `04-brew.sh`：只在 macOS 上生效。硬编码 `/opt/homebrew` 前缀，效果等同于 `brew shellenv`，但不用每次 fork 子进程；同时配置 TUNA 镜像。
- `05-path.sh`：重建 `PATH`（macOS 上会把 brew 的 gnubin 放到前面，但排除 libtool，避免遮蔽 Apple 的 `/usr/bin/libtool`），并持久化到用户环境。
- `90-apps.sh`：根据桌面（`gnome.yaml`、`sway.yaml`）和主机名（`$HOSTNAME.yaml`）动态拼接 `AQUA_GLOBAL_CONFIG`。在别处静态赋值会被这里覆盖。

启动过程追踪：设置 `SHELL_STARTUP_LOG=1` 后，`shlog` 会把各启动文件的加载顺序写入 `/tmp/shell.log`；默认关闭。

已被 gitignore 的本地覆盖文件：`~/.bashrc.local`、`~/.zshrc.local`、`~/.config/shell/.localrc`。
运行时生成、不应提交的文件：`~/.config/environment.d/60-paths.conf`、`90-aqua.conf`。

## 4. `bin/` 与 `bin/waylaunch/`

**`bin/` 下的脚本：**

- 统一使用 `#!/usr/bin/env bash`。共享工具库是 `base.sh`，提供 `command-exists`、`version-lt`、`url-exists` 等函数。
- `bin/setup/` 下的脚本会被 `setup/main` **source** 到同一个进程中执行，所以不能 `cd`，也不能泄漏变量。
- `gh`：包装真正的 gh，去掉 `GITHUB_TOKEN`/`GH_TOKEN` 后改用钥匙串里的凭据。其他地方应该通过 PATH 调用它，不要写死路径。
- `cc-cloud` / `cc-local`：分别用云端模型、本地 oMLX 模型启动 Claude Code。`omlx-doctor` 是本地 LLM 的体检脚本。方案见 `bin/setup/docs/local-llm-qwen4.md`。
- `sway-*`：依赖 `swaymsg`、`grim`、`slurp`、`wl-copy` 等工具，只能在 Linux 上用。
- `sendmail.go`：靠 shebang 技巧直接运行（`/// 2>/dev/null ; /usr/bin/env go run "$0" "$@"`），需要设置 `MAIL_*` 环境变量。
- `mytask`：从 `~/.local/etc/token.sh` 读取密钥。
- `topmem`：由 Neovim 执行的 Lua 脚本。

**`bin/waylaunch/`（Python）：**

- PEP 517 项目，构建后端是 `hatchling`，源码在 `src/waylaunch`；要求 Python 3.12 及以上，运行时依赖 `pydantic`。
- 入口是控制台脚本 `waylaunch.cli:main`，也可以用 `python -m waylaunch`。
- 架构基于 Protocol，分为 picker / provider / compositor 三层；配置文件放在 `~/.config/waylaunch/`。
- 类型检查是严格模式（mypy、basedpyright），ruff 行长 100，使用绝对导入 `from waylaunch...`。

## 5. 跨平台约束（macOS / Fedora）

改动涉及 macOS 或跨平台文件时，逐项对照：

| 约束 | 说明 | 检查方法 |
|------|------|----------|
| **Bash 3.2** | 新 Mac 第一次跑 setup 时，`#!/usr/bin/env bash` 解析到的是 `/bin/bash` 3.2（brew 的 bash 还没装）。`bin/setup/` 里的通用脚本和 `@macos` 脚本不能用 `declare -A`、`${v,,}` / `${v^^}`、`mapfile` / `readarray`、`declare -n`、`&>>`、`\|&` | `rg -n 'declare -A\|mapfile\|readarray\|,,\}\|\^\^\}\|declare -n\|&>>' <file>` |
| **BSD 与 GNU 工具** | setup 第一次运行时还没有 GNU coreutils，所以 setup 脚本要按 BSD 工具的行为写；交互 shell 的配置也要保证缺少 gnubin 时不报错。常见坑：`sed -i`（BSD 要写成 `sed -i ''`）、`readlink -f`、`date -d`、`date +%N`、`stat -c`、`grep -P`、`sort -V`、`xargs -r`、`base64 -w`、`find -printf`、`mktemp` 模板（BSD 只替换结尾的 X）、`hostname -I`、`free` | 用 `rg -n` 搜索这些写法 |
| **验证 BSD 行为要用绝对路径** | 部署后的 macOS 上，`05-path.sh` 把 brew 的 gnubin 放在 PATH 前面，直接敲 `date`、`sed`、`mktemp` 得到的是 GNU 版本。要验证「新机器 / BSD 下的行为」，必须调用 `/bin/date`、`/usr/bin/sed`、`/usr/bin/mktemp` 等绝对路径，或在 `env -i PATH=/usr/bin:/bin` 下运行 | `which -a <tool>` |
| **命令路径** | 不要写死 `/usr/bin/<tool>`。同一个工具在不同机器上来源不同：dnf 装在 `/usr/bin`，brew 装在 `/opt/homebrew/bin`，aqua 装在 `~/.local/share/aquaproj-aqua/bin`，还有仓库自己的包装脚本（比如 `bin/gh`）。应该走 PATH，或用 `command -v` 查找 | `which -a <tool>` |
| **launchd / GUI 环境** | launchd 或 GUI 启动的进程拿不到 shell 里设置的 PATH，也就看不到 aqua 装的工具。另外，`env.d/*` 会被 launchd 拉起的非交互 shell（如 tmux agent 的 `zsh -l -c`）执行：env 里不能有每次都产生副作用的操作（创建随机目录、`sudo`、无限追加日志） | 参考 `env.d/03-user-environment.sh`，以及 `31-service@macos.sh` 给 frpc 生成包装脚本的做法；`launchctl list` 看服务的退出码 |
| **`KeepAlive` 的 LaunchAgent** | 进程启动即失败时，launchd 会每 10 秒重启一次，形成无声的崩溃循环。新增或修改这类 plist 后，要确认 `launchctl list` 里 PID 列有值、退出码不是持续非零，并查看 `StandardErrorPath` 日志 | `launchctl list \| grep <label>` |
| **按主机区分的配置** | 很多配置按主机名区分（`~/.local/etc/frp/frpc-<host>.toml`、`.config/aqua/<host>.yaml`）。仓库里共用的文件（比如 plist）不要写死某一台主机的名字 | `rg -n 'mac[0-9]+\|cb13\|mi11' .config bin` |
| **brew formula 与 cask** | 新增包之前先确认它是 formula 还是 cask，再放进 `22-app@macos.sh` 对应的列表（`CASK_PACKAGES` 或 `PACKAGES`）。安装后要执行的钩子必须写在同一类型的安装循环里 | `brew info --json=v2 <name> \| jq -r '.formulae[].name, .casks[].token'` |
| **Linux 专属命令** | 跨平台文件里用到 `nmcli`、`systemctl`、`gsettings`、`swaymsg`、`dnf`、`loginctl` 等命令时，要加平台分支或 `command -v` 判断 | 参考 `rc.d/05-aliases.sh` 开头的写法 |
| **bash 与 zsh 共用** | `rc.d/` 和 `env.d/` 下的 `*.sh` 会同时被 bash 和 zsh source，写法要两者都兼容；`*.zsh` 只有 zsh 加载，里面定义的函数（例如 `clipcopy`）在 bash 里不存在。另外 zsh 的数组下标从 1 开始（见 `bin/setup/lib/array.sh`）。函数里 `setopt` 必须配合 `local_options`，否则选项会泄漏到全局；shell 函数不要与系统命令同名（如 `log` 会遮蔽 macOS 的 `/usr/bin/log`） | `bash -n <f>`、`zsh -n <f>`；`zsh -i -c 'whence -w <name>'` |
| **「桌面」的两种含义** | setup 的 `lib/init` 在 macOS 上直接把 `DESKTOP` 设为 `aqua`；而 shell 环境里的 `env.d/90-apps.sh` 只看 `XDG_CURRENT_DESKTOP` 和进程探测，在 macOS 上取不到值，所以只会拼接按主机区分的 aqua 配置 | — |

## 6. 修改与验证

- **实时配置**：改完 shell 启动文件后，开一个新进程确认没有报错：`zsh -i -c exit`、`bash -i -c exit`。
- **静态检查**：

  | 对象 | 命令 |
  |------|------|
  | setup 框架 | `cd bin/setup && shellcheck -x main lib/*.sh libexec/* [0-9][0-9]-*.sh` |
  | 其他 Shell 脚本 | `shellcheck -x <script>`（不少旧脚本还有警告，**但不要引入新的**） |
  | bash/zsh 共用配置 | `bash -n <f>`、`zsh -n <f>` |
  | waylaunch | 在 `bin/waylaunch/` 下运行 `uv run mypy .` 和 `uv run ruff check .` |

- **跨平台**：在当前平台没法运行的代码（比如在 macOS 上改了 `@fedora` 脚本），交付时要说明「未实测」。
- **文档约定**：`AGENTS.md`、`docs/` 和代码注释里引用代码位置时，用「文件 + 可以 grep 到的锚点」（函数名、变量名或唯一的字符串），**不要写行号**，因为行号会随编辑变化。
  改动影响到 `AGENTS.md`、`README.md` 或 `docs/` 里的描述时，要一起更新。
- **提交信息**：用 Conventional Commits 格式 `type(scope): 中文描述`。scope 填模块名，如 `setup`、`macos`、`zsh`、`tmux`、`aqua`、`git`、`llm`、`hammerspoon`，可以参考 `git log --oneline`。

## 7. 编辑风格

- `.editorconfig` 的约定：Shell 用 4 个空格缩进；JS/TS/JSON/YAML/CSS/Lua/Markdown 用 2 个空格；Makefile 和 Caddyfile 用 tab；全局 `max_line_length = 140`。
- Shell：优先用 `[[ ]]`，变量要加引号；需要禁用 ShellCheck 检查时，只在具体那一行上加注释。
- 用编号前缀（`NN-...`）控制 env、rc、setup 脚本的加载顺序。
- 注释里经常有中文，这是正常注释，不是 TODO。

## 8. 容易踩的坑

- **`bin/setup/02-system.sh` 会改系统**：包括 sudoers、udev、inotify、合盖行为、`pmset` 等。
- **提交 `0491d9b` 的标题有误导性**："fix: 暂时不兼容 macOS" 实际上只是注释掉了 alacritty 配置 `[env]` 下写死的 `PATH`，macOS 支持并没有暂停。
- **aqua 是定制版**：`21-aqua.sh` 装的是 `ueaner/aqua` 发布的 `aqa`，不是上游的 aquaproj。
- **`docs/architecture.md` 只是提案**：里面描述的目标结构还没有落地，不要当成现状引用。
