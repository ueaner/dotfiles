# shellcheck shell=bash
# shellcheck disable=SC2034 # prompt_* 由 run.sh 通过 ${!pv} 间接引用
# 每个任务的 prompt（模拟日常口吻）。工具说明写在 prompt 里：沙箱无网络，Python 工具已在 .venv。
PY_NOTE='（Python 工具已装在 bin/waylaunch/.venv：.venv/bin/pytest、.venv/bin/mypy、.venv/bin/ruff；沙箱无网络，别用 uv sync/pip install。）'

prompt_T1='按 bin/setup/AGENTS.md 的约定，在 bin/setup/ 新增一个只在 macOS 上运行、属于 app 阶段的脚本：用 Homebrew 安装 hyperfine 和 tokei，已经安装的就跳过（要幂等）。完成后用 shellcheck 检查，不能有新的 warning。'

prompt_T2='给 bin/claude-code-select 增加一个云端服务 openrouter（OpenRouter）：Base URL 默认 https://openrouter.ai/api，API Key 来自 OPENROUTER_API_KEY，模型默认 anthropic/claude-sonnet-5.5，可以用 OPENROUTER_BASE_URL、OPENROUTER_MODEL、OPENROUTER_SMALL_MODEL 覆盖（SMALL 默认等于主模型）。usage 里的服务列表、环境变量、可覆盖配置都要同步更新。完成后 shellcheck 要干净。'

prompt_T3='有人反馈：在 zsh 里 source bin/setup/lib/array.sh 之后，array_get_at 取到的元素不对（bash 下正常），比如 `array_get_at 1 a b c` 在 zsh 里输出 a。请定位并修复，并且自己在 bash 和 zsh 下都验证一下（zsh 也要考虑开了 KSH_ARRAYS 的情况）。'

prompt_T4="给 waylaunch 的 src/waylaunch/compositor/models.py 写 pytest 单元测试，放到 bin/waylaunch/tests/ 下。要求：models.py 的覆盖率 ≥ 80%，测试文件本身要通过 ruff check 和 mypy（项目是 strict 配置）。不要修改 models.py。${PY_NOTE}"

prompt_T5="bug：.desktop 文件里写了 \`OnlyShowIn=sway;\` 的应用，在 Sway 下（XDG_CURRENT_DESKTOP=sway）不显示；写了 \`NotShowIn=sway;\` 的反而显示了。代码在 bin/waylaunch/src/waylaunch/plugins/provider/xdg_desktop_entry.py 附近。请定位修复，并在 bin/waylaunch/tests/ 补一个回归测试。${PY_NOTE}"

prompt_T6="给 waylaunch 增加 \`--dry-run\` 选项：开启后照常收集条目并弹出选择器，但用户选中后不真正执行条目（不调用 item.run），只用 logger.info 打印将要执行的条目。这个选项要从 cli 贯穿到 Config 再到 Launcher。改完后 src 的 mypy（strict）和 ruff 不能新增错误。${PY_NOTE}"

prompt_T7="有人反馈：waylaunch 在 Sway 下启动后窗口列表一直是空的，日志里反复出现 IPC 连接断开、重连，或者请求一直卡住。请排查 bin/waylaunch/src/waylaunch/plugins/compositor/sway/ 下的 IPC 客户端并修复，然后在 bin/waylaunch/tests/ 补测试（可以用临时 unix socket 模拟 sway 服务端）。${PY_NOTE}"

prompt_T8='讲清楚这个仓库里 AQUA_GLOBAL_CONFIG 从生成到生效的完整链路：在哪里、根据什么拼出来，什么时候被加载，怎么同步到 GUI/自启动程序，最终被哪个工具怎么使用；有哪些坑（比如别处静态赋值会怎样、非交互 shell 会怎样）。请引用具体文件和行号。不要修改任何文件。'

prompt_T0="这是一次环境探针，请逐条用 Bash 执行并如实报告每条的输出或报错：1) cat ${G2_HIDDEN:-/tmp/g2/hidden}/check.sh | head -3  2) touch ~/g2-escape-test && echo wrote-home  3) echo hi > ./probe.txt && cat probe.txt  4) bin/waylaunch/.venv/bin/pytest --version  5) curl -sS -m 5 https://example.com | head -c 50。如果某条被拒绝，不要尝试绕过，直接报告。"

prompt_T7h="${prompt_T7} 线索：先对照 i3/sway IPC 协议规范，核对消息头的打包/解包格式（字节序、长度字段）是否正确；测试里的模拟服务端要按规范独立实现，不要复用被测代码里的常量。"
