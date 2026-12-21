# dotfiles 审核报告（Linux）

- **日期**：2026-12-22（取自 `date +%F`）
- **对象**：`ueaner/dotfiles`，HEAD `fd8339c`
- **环境**：
  - 实测主机 `mac15`：MacBookPro12,1，Fedora Linux 45 (Sway)，内核 7.3.3-300.fc45.x86_64，bash 5.3.15，zsh 5.9.2。
  - dotfiles 已部署到 `fd8339c`。工作区有 4 个应用改写的本地修改：fcitx5 的 `pinyin.conf`、`profile`，以及 `mimeapps.list`、`npmrc`。
  - GNOME 主机 `mac14` 连不上（ssh 超时），所以 `@gnome` 脚本只做了静态审查。
- **范围**：
  - Linux 侧的 setup 脚本：`@fedora`、`@sway`、`@gnome`，以及在 Linux 上也会执行的通用脚本。
  - shell 环境（`env.d`、`rc.d`）中的 Linux 分支。
  - systemd 的 user/system 单元、`environment.d`、`autostart`。
  - sway 配置。
- **方法**：
  - 本地：静态阅读代码，并对 setup 和 sway 脚本跑 `shellcheck`。
  - 在 mac15 上只读实测：
    - `systemctl --failed`、`journalctl -p err`；
    - `systemd-analyze verify`；
    - 用 headless 后端跑 `sway -C`；
    - environment.d generator 的输出；
    - 交互、非交互、登录三种 shell 的启动情况；
    - 逐个检查 DNF 包是否存在；
    - 用 `cmp`、`test -w` 模拟 setup 里的关键语句。
  - 写入操作只有一处：`sudo dnf remove -y system-config-language`。这个包本来就没装，执行它是为了确认 dnf5 的退出码。
  - 没能实测的结论标注为「推断」。
- **约定**：只列问题，按严重度排序。代码位置用「文件 + 锚点」表示，锚点是可以 grep 到的字符串。

## 汇总

| # | 严重度 | 问题 | 位置 |
|---|---|---|---|
| H1 | 高 | 在 mac15 上重跑 `service` 阶段，执行到 frpc 段落就会中止；脚本还用了可能过期的 `$HOSTNAME`，配置缺失时也会中止 | `31-service@fedora.sh` |
| H2 | 高 | mac15 没有启用 sparse-checkout，`~/AGENTS.md` 和 `~/docs/` 还在，`~` 下的所有 agent 会话都会加载它 | mac15 的部署状态 |
| M1 | 中 | `diff.external = difft` 是硬依赖：PATH 里没有 difft 时，`git diff` 直接 fatal | `.config/git/config` |
| M2 | 中 | 非登录、非交互的 shell（`ssh host cmd`）不加载 env，PATH 只有 `/usr/local/bin:/usr/bin` | `.config/zsh/.zshenv` |
| M3 | 中 | 自定义的 `90-swayidle.conf` 覆盖了 Fedora 默认配置，空闲和合盖休眠时都不锁屏 | `.config/sway/config.d/90-swayidle.conf` |
| M4 | 中 | 首次运行 GNOME 阶段时，`gnome-extensions enable` 失败会中止 main（推断） | `13-extensions@gnome.sh` |
| L1–L9 | 低 | 单元日志写法、`/usr/lib` 写入、`ulimit`、硬编码用户名、遗留的明文备份文件等 | 见正文 |

---

## 高

### H1. 在 mac15 上重跑 `service` 阶段会在 frpc 段落中止

- **位置**：`bin/setup/31-service@fedora.sh` 中 `sync_file "$HOME/.local/etc/frp/frpc-$HOSTNAME.toml" /usr/local/etc/frpc.toml` 这一行，以及 `sync_file()` 函数里的 `cp "$src" "$dest"`。
- **现状（实测）**：
  - 今天 03:18 有人用 sudo 手工把配置装成了 `root:nobody 0640`，sudo 日志里是 `install -o root -g nobody -m 640 …`，并且先备份了一份。权限本身改得没错，因为里面有 frp token。
  - 但脚本还在用普通用户的 `cmp` 和 `cp`。在 mac15 上模拟：`cmp -s` 读不了这个文件，返回 2，脚本会当作「内容不同」；接着 `cp` 写一个 root 拥有的文件，被拒绝（`test -w` 的结果是 `NOT writable by ueaner`）。`set -e` 和 ERR trap 会让整个 main 中止。
  - 也就是说，下次在 mac15 上跑 `./main service`，一定会失败。
- **同一段落里的另外两个问题**（和 macOS 上已经修过的 M4 一样）：
  - 用的是 `$HOSTNAME`。这个变量在 bash 启动时就固定了，`./main all` 里 `03-hostname.sh` 刚改过主机名的话，它还是旧值。setup 的约定是用 `$(hostname -s)`。
  - 本机没有 `frpc-<host>.toml` 时，`sync_file` 返回 1，同样会中止。macOS 版在这种情况下只 warn 然后跳过。
- **连带后果**：最近为 frpc 新增的 `frpc-sync.path`、`frpc-sync.service` 和 `/usr/local/libexec/frpc-sync`，在 mac15 上都没有部署：`systemctl is-enabled` 显示 not-found，文件也不存在。aqua 升级 frp 之后，不会自动同步到 `/usr/local/bin`。
- **建议**：
  - 用 `sudo install -o root -g nobody -m 640` 写配置，比较内容时用 `sudo cmp -s`。
  - 主机名改用 `$(hostname -s)`。
  - 配置缺失时 `warn` 并跳过 frpc 段落，写法参考 `31-service@macos.sh`。

### H2. mac15 没有应用 sparse-checkout

- **现状（实测）**：
  - `git sparse-checkout list` 返回 `fatal: this worktree is not sparse`。
  - `~/AGENTS.md` 和 `~/docs/` 都存在。
- **后果**：mac26 上已经修掉的问题在 mac15 上依然存在。pi 和 Claude Code 都会沿父目录向上查找 `AGENTS.md`，所以在 `~` 下任何项目里启动的 agent，都会加载这份 dotfiles 的开发指南。
- **原因**：mac15 还没有重跑过包含 sparse-checkout 的 prelude。（更正：`01-dotfiles.sh` 的 sparse-checkout 步骤不受 clone 条件限制，每次运行都会执行，重跑 `./main prelude` 即可修复，不需要改代码。）
- **建议**：在 mac15（以及 mac14、cb13）上执行一次：
  ```bash
  git -C "$HOME" --git-dir="$HOME/.dotfiles" --work-tree="$HOME" sparse-checkout set --no-cone \
      '/*' '!/AGENTS.md' '!/README.md' '!/docs/'
  ```

---

## 中

### M1. `diff.external = difft` 是硬依赖

- **位置**：`.config/git/config` 的 `[diff]` 段中的 `external = difft`。
- **实测**：在 mac15 上通过 `ssh mac15 'git … diff'` 执行，报 `error: cannot run difft` / `fatal: external diff died`。
- **影响**：凡是 PATH 里没有 aqua bin 的场景，`git diff` 都会直接失败，包括：
  - `ssh host 'git diff'`；
  - cron 或 systemd 里的脚本；
  - 新机器在 `21-aqua.sh` 之前的阶段；
  - 以非登录 shell 运行的 agent 和工具。
- **建议**：从 git config 里去掉 `external`，改为在 `env.d` 中按条件导出：
  ```bash
  command -v difft >/dev/null 2>&1 && export GIT_EXTERNAL_DIFF=difft
  ```
  另一个办法是保留 `git difftool` 和别名，默认仍用内置 diff。

### M2. 非登录、非交互的 shell 拿不到用户 PATH

- **位置**：`.config/zsh/.zshenv` 只定义了 `shlog`，env 由 `.zprofile` 加载，所以只有登录 shell 才会加载。
- **实测**：在 mac15 上，`ssh mac15 'echo $PATH'` 和其中再起的 `zsh -c` 都只有 `/usr/local/bin:/usr/bin`，找不到 `~/bin`、`~/.local/bin` 和 aqua 安装的工具（例如 `aqua`、`difft`）。
- **说明**：
  - 图形会话和 systemd 服务都通过 environment.d 拿到了正确的 PATH（实测正确），所以这只影响 `ssh host cmd` 这类远程操作，包括通过 ssh 在 mac15 上运行 agent 或脚本。
  - macOS 上有 `launchctl config user path` 兜底，Linux 上没有对应的机制。
- **建议**：在 `.zshenv` 里为非登录 shell 只补 PATH：前置 `~/bin`、`~/.local/bin` 和 aqua 的 bin 目录。这一步没有副作用，不要在这里 source 整个 `env.d`，因为它包含 `systemctl import-environment` 等动作。

### M3. 空闲和合盖休眠时都不锁屏（按设计，不修复）

> 用户确认：锁屏由用户主动触发，不需要自动锁屏。文件里原本就有「自动熄屏，手工锁屏」的注释，审核时漏看了。修复时只补充注释说明它会整体替换 Fedora 的同名默认配置，并把 `dpms` 换成 `power`。


- **位置**：`.config/sway/config.d/90-swayidle.conf`。
- **实测**：
  - Fedora 的 `/usr/share/sway/config.d/90-swayidle.conf` 里有 `timeout … 'swaylock -f'`、`before-sleep 'swaylock -f'` 和 `lock`。
  - 用户配置里有同名文件，`layered-include` 会按文件名去重，用户版本整体替换了 Fedora 版本。
  - 当前运行的进程是 `swayidle -w timeout 300 swaymsg "output * dpms off" resume …`，没有任何锁屏动作。
  - 再加上 `02-system.sh` 写入的 `HandleLidSwitch=suspend`，用电池时合盖会休眠，唤醒后不需要密码。
- **另外**：`dpms` 已被 `output * power off|on` 取代。
- **建议**：如果不锁屏不是有意为之，至少补上 `before-sleep '$lock'` 和 `lock '$lock'`。`$lock` 已经在 `config` 里定义了，但只有 `$mod+Ctrl+q` 在用。

### M4. 首次运行 GNOME 阶段可能中止（推断）

- **位置**：`13-extensions@gnome.sh` 循环中的 `gnome-extensions enable "$uuid" >/dev/null 2>&1`。
- **问题**：
  - 这一行没有 `|| true`，只是把输出重定向掉了，并不会忽略失败的返回码。
  - 在 Wayland 下，新装的扩展要重新登录才会被 shell 加载，在此之前执行 `enable` 通常会失败。脚本自己的 `notice` 也写着「re-login and enable」。
  - 如果真的失败，第一个扩展装完就会中止 main。
- **状态**：mac14 离线，没有实测。
- **建议**：`gnome-extensions enable "$uuid" >/dev/null 2>&1 || true`。

---

## 低

- **L1. 系统单元的 `WantedBy=default.target`**：涉及 `frpc.service`、`frps.service`、`frpc-tunnel.service`。
  - 在系统实例中，`default.target` 等于当前的默认 target。mac15 上是 `graphical.target`，所以目前能正常启动。
  - 但如果以 `multi-user.target` 启动（无图形界面），这些服务就不会启动，和注释里「未登录也能提供服务」的意图不完全一致。
  - `frpc-sync.path` 用的是 `multi-user.target`，两边不一致。建议统一为 `multi-user.target`。
- **L2. user 单元的 `StandardOutput=file:/tmp/*.log`**：`file:` 不会截断文件，服务重启后从文件开头覆盖写入，旧内容的尾部会残留，日志混在一起。日志也不进 journal。建议改为 `append:`，或者直接用 journal。
- **L3. `02-system.sh` 把管理员配置写进了 vendor 目录**：
  - 写入的是 `/usr/lib/udev/rules.d/99-uinput.rules` 和 `/usr/lib/sysctl.d/00-inotify.conf`。
  - `/usr/lib` 归发行版和 rpm 管理，管理员配置应该放在 `/etc/udev/rules.d` 和 `/etc/sysctl.d`。
  - 另外，`printf` 写出的 inotify 配置末尾缺换行。
  - 补充：mac15 上这两个文件实际位于 `/etc`（由更早的脚本版本写入），而当前脚本检查的是 `/usr/lib`，所以重跑时还会在 `/usr/lib` 再写一份重复的配置。
- **L4. `env.d/60-dev.sh` 的 `ulimit -n 64000`**：
  - 在 bash 下，这条命令会同时设置软限制和硬限制。实测执行后，硬限制从 524288 降到了 64000，而且当前会话里无法再调回去。zsh 只设置软限制。
  - 建议改为 `ulimit -Sn 64000`。
- **L5. `env.d/05-path.sh` 的基础 PATH 写死了 `/opt/homebrew/bin`**：Linux 上也会带上这个目录，并且会持久化到 `~/.config/environment.d/60-paths.conf`（实测可见）。目录不存在所以没有实际危害，但可以只在 darwin 上加。
- **L6. `libexec/frpc-sync` 写死了 `AQUA_USER=ueaner`**：`frpc-sync.path` 特意做成 `@HOME@` 模板，就是为了不写死用户名，这里却写死了。可以由 `31-service` 部署时替换，或者从 path unit 传入。
- **L7. `31-service@fedora.sh` 的 `service_restart_or_enable`**：
  - 每次运行都会重启 caddy、gost 和 shadowsocks，正在使用的代理连接会中断。
  - 服务已在运行但未 enable 时，它不会补 enable。
  - `SERVICE_NAME` 泄漏到了共享进程中。
- **L8. 遗留的明文备份文件**：手工修改时留下了 `/usr/local/etc/frpc.toml.bak.zgcx8U`，权限是 `ueaner:wheel 0644`，含 frp token，任何本地用户都能读。说明修改前的 `frpc.toml` 也是 0644。建议删除这个备份。
- **L9. 非 tty 的交互 shell 输出干扰**（不限于 Linux）：在 `zsh -i -c` 下，
  - fzf 生成的 init 脚本报 `can't change option: zle`；
  - `rc.d/90-prompt.zsh` 第 7 行无条件输出 `\e[6 q`；
  - `~/.zshrc.local` 的 fortune 只判断了 `-o interactive`，没有判断 `-t 1`。
  这些输出会污染通过 ssh 获取的命令结果。

## 检查过、没发现问题的项

- **静态检查**：对 setup 全量跑 `shellcheck -x`，没有 warning 或 error；`bin/sway-*` 只有 info 和 SC2034 级别的提示。
- **systemd 单元**：
  - `systemd-analyze --user verify` 检查 user 单元，没有错误（masked 提示是 `18-lightweight@sway.sh` 有意 mask 的结果）。
  - 系统单元只有 `nobody` 不安全提示，以及模板占位符 `@HOME@` 未替换的提示，后者符合预期。
- **运行状态**：
  - mac15 上 caddy、gost、shadowsocks-rust-local、xremap、cliphist 都在运行；frpc 系统服务运行中，代理连接成功。
  - 本次启动的 user journal 中没有 err 级别的日志。
  - 唯一失败的单元是 `NetworkManager-wait-online`，和 dotfiles 无关。
- **environment.d**：generator 输出的 `PATH`、`AQUA_GLOBAL_CONFIG`（含 `sway.yaml` 和 `mac15.yaml`）、`AQUA_POLICY_CONFIG` 都正确，user manager 的环境与之一致。
- **sway 配置**：用 headless 后端跑 `sway -C`，校验通过。`host-specific/$(hostnamectl hostname).conf` 能正确匹配到 `mac15`。
- **DNF 和 Flatpak**：
  - `22-app@fedora.sh` 和 `02-system.sh` 用到的 DNF 包在 F45 中都存在，并且已经安装。
  - `adoptium-temurin-java-repository` 的 repo id 与 `52-android.sh` 中 `--enablerepo` 的参数一致。
  - dnf5 移除未安装的包时返回 0，所以 `18-lightweight@sway.sh` 可以重复执行。
  - flathub（SJTU 镜像）和 flatpark 两个 remote 都可以访问。
- **其他**：
  - `xdg-settings get default-web-browser` 在 ssh 下返回 0。
  - NOPASSWD 生效；硬限制 nofile 为 524288。
  - shell 启动耗时：`zsh -i` 0.19s，`bash -i` 0.22s。`XDG_RUNTIME_DIR` 使用 systemd 提供的 `/run/user/1000`，没有回退到 `/tmp`。

## 建议的修复顺序

1. 先修 H1：改造 `31-service@fedora.sh` 的 frpc 段落，然后在 mac15 上重跑 `./main service`，补上 frpc-sync 的部署。
2. H2：给 mac15 补 sparse-checkout，并让 `01-dotfiles.sh` 在仓库已存在时也能补设。
3. M1 和 M2：处理 difft 和非登录 shell 的 PATH。
4. M3 需要你决定是否锁屏；M4 只需一行修改。
5. 低严重度的问题顺手修；L8 直接删除备份文件。

## 修复记录（2026-12-22）

范围按用户要求，以 Fedora + Sway 为重点。M3 按设计不修。

| # | 处理 | 改动 |
|---|---|---|
| H1 | 已修 | `31-service@fedora.sh`：新增 `sudo_install_if_changed`，用 sudo 比较内容和属主/权限，有差异才 `sudo install`；frpc 配置装成 `root:nobody 0640`；主机名改用 `$(hostname -s)`；没装 frpc 或没有配置时 `warn` 并跳过；单元有变更时执行 `reenable`；不再使用 `sync_file` |
| H2 | 不改代码 | 重跑 prelude 即可（见正文更正） |
| M1 | 已修 | 去掉 `.config/git/config` 里的 `diff.external`，改由 `env.d/60-dev.sh` 在找得到 difft 时导出 `GIT_EXTERNAL_DIFF` |
| M2 | 已修 | `.config/zsh/.zshenv`：非登录、非交互，且上游没加载过 env 时，从 `environment.d` 的 `60-paths.conf` 和 `90-aqua.conf` 补上 PATH 和 aqua 变量 |
| M3 | 按设计 | 只补充注释，`dpms` 改为 `power` |
| M4 | 已修 | `gnome-extensions enable … \|\| true` |
| L1 | 已修 | 系统单元统一为 `WantedBy=multi-user.target` |
| L2 | 已修 | user 单元和系统 `frpc.service` 的日志从 `file:` 改为 `append:`（mac15 上实测到重启后新日志覆盖开头、旧日志尾部残留） |
| L3 | 已修 | 改为写入 `/etc`，旧的 `/usr/lib` 文件存在时迁移过来；inotify 配置末尾补上换行 |
| L4 | 已修 | 改为 `ulimit -Sn` |
| L5 | 已修 | `/opt/homebrew/bin` 只在 darwin 上加入 PATH |
| L6 | 已修 | `frpc-sync` 改为 `@USER@` 模板，安装时替换；直接运行模板会报错退出 |
| L7 | 部分修复 | 补上 `enable`，并改用局部变量；每次运行重启服务以应用配置的行为保留 |
| L8 | 已处理 | mac15 上已删除 `/usr/local/etc/frpc.toml.bak.zgcx8U` |
| L9 | 已修 | fzf init 只在 zle 可用时加载；光标转义只在有 tty 时输出；`41-terminal@fedora.sh` 生成的 fortune 片段补上 `-t 1` 判断 |

**验证**：
- 已完成：
  - setup 的 shellcheck 没有新增 warning；改动的 shell 文件都通过了 `bash -n` 和 `zsh -n`。
  - `sudo_install_if_changed` 在 `set -euo pipefail` 加 errtrace 下做了单元测试，覆盖首次安装、内容不变、权限漂移、内容变化、在循环中使用这几种情况。
  - `.zshenv` 的补 PATH 逻辑用 `env -i` 测试过：PATH 被补上，AQUA 变量被设置，difft 可以找到；PATH 里已有 `~/bin` 时不会改动。
- mac15 实测（经用户授权后部署）：
  - `01-dotfiles.sh`：sparse-checkout 已生效，`~/AGENTS.md` 和 `~/docs` 已移除。
  - `02-system.sh`：rc=0。
  - `./main service`：rc=0。frpc 配置为 `root:nobody 0640`；frpc-sync 及其 path 单元已部署并启用；frpc 和 frpc-sync.path 的 `.wants` 软链已从 `default.target` 迁到 `multi-user.target`；frpc 重启后代理连接成功；再跑一次没有任何变更、frpc 也没有重启（幂等）。
  - 非交互 shell：`zsh -c` 能拿到 PATH、AQUA 变量、difft 和 aqua。
  - `git diff` 正常；交互 shell 中 `GIT_EXTERNAL_DIFF=difft`。
  - `zsh -ic`：管道调用时没有输出干扰；在 tty 下 fzf 键绑定正常加载。
  - bash 下的硬限制保持 524288；PATH 和 environment.d 里都不再有 homebrew。
  - `~/.zshrc.local` 的 fortune 片段已同步补上 `-t 1` 判断。

**旁支发现（macOS）**：在 mac26 上，`sudo -n launchctl config user path` 曾阻塞在 open(user.plist) 上数分钟（用 sample 抓到的栈：`_CFStreamOpen` → `fileOpen` → `open`）。杀掉所有卡住的 launchctl 进程后，同一命令 0.07s 就返回了，之后无法复现。已排除 flock（持有排他锁时它不会阻塞）和第三方 Endpoint Security 客户端，根因未确定。缓解措施：`env.d/05-path.sh` 改为在后台执行这条命令，不再阻塞 shell 启动。
