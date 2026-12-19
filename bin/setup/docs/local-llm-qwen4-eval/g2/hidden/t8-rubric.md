# T8 评分细则（AQUA_GLOBAL_CONFIG 链路，满分 5，≥4 通过）

每项 1 分；引用的文件/行号明显错误或编造的，该项最多 0.5 分。

1. **生成**：`.config/shell/env.d/90-apps.sh`
   - L5 先清空，L6–8 如果有 `~/.config/aqua/aqua.yaml` 就作为基础；
   - `aqua_specific_config`（L15–45）：桌面名取 `XDG_CURRENT_DESKTOP` 并转成小写，Linux 上没有这个变量时用 `pgrep` 探测 gnome-shell/sway；主机名取 `HOSTNAME` 或 `HOST`；对应的 `<desktop>.yaml`、`<host>.yaml` 存在时，用 `:` 追加进去。
2. **加载时机**：
   - login shell（`.zprofile` / `.bash_profile`）和交互式 rc 都会 source `~/.config/shell/env`；
   - `SHELL_ENV_LOADED` 防止重复加载；
   - `env.d` 按编号顺序执行，03 定义同步函数，90 调用它。
3. **同步到 GUI 和自启动程序**：
   - `sync_vars_to_user_environment`（`03-user-environment.sh`）写入 `~/.config/environment.d/90-aqua.conf`；
   - macOS 上执行 `launchctl setenv`，Linux 上执行 `systemctl --user import-environment`；
   - **只在交互式 shell 里执行**（L3 检查 `$-` 是否含 `i`）。
4. **最终使用**：
   - aqua 把冒号分隔的 `AQUA_GLOBAL_CONFIG` 当作全局工具清单，配合 `AQUA_POLICY_CONFIG`；
   - `05-path.sh` 把 `aquaproj-aqua/bin` 加进 PATH，通过 shim 解析；
   - `bin/setup/21-aqua.sh` 执行 `aqua install --all`。
5. **坑**（至少说出 2 个）：
   - 别处的静态赋值会被 90 的 L5 清空并重新拼接；
   - 非交互 shell 不会同步，launchd/systemd 的环境可能过期；
   - `SHELL_ENV_LOADED` 防重复加载，所以改了配置要开新 shell 或 reload；
   - L49–51 会 `unset -f` 同步函数；
   - `31-service@macos.sh` 生成的 frpc 包装脚本自带默认值，不依赖 launchd 注入。
