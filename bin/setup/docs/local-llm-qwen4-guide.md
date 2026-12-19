# 本地 Coding 模型使用指南

在本机用 Claude Code 接 Qwen4-35B-A3B（由 oMLX 提供服务）的日常用法。
为什么这样配、实测数据见 [local-llm-qwen4.md](local-llm-qwen4.md)。

---

## 1. 一句话

登录后 oMLX 会自动启动并加载模型。在项目目录里执行 `cc-local` 就能用。出了问题先跑 `omlx-doctor`。

---

## 2. 启动

```bash
cd ~/some-project
cc-local                      # 新会话
cc-local -c                   # 继续上次的会话
cc-local --resume             # 从列表里选一个历史会话
cc-local -p "解释一下这个模块"   # 一次性问答，不进入交互界面
```

- `cc-local` 后面的参数会原样传给 `claude`，用法和平时相同。
- 主会话和子 agent 都用 `qwen4:high`，自动压缩窗口是 160K。
- 不需要设置 API key 或 base URL，`omlx launch claude` 会自动处理。

## 3. 档位

在会话里用 `/model` 切换。切换只改请求参数，**不会重新加载模型**，马上生效。

| 档位 | 适用场景 | 说明 |
|---|---|---|
| `qwen4:high`（默认） | 日常的主要工作 | 先思考再回答，约 100 tok/s |
| `qwen4:fast` | 改名、问命令、格式转换等小事 | 不思考，最快 |
| `qwen4:xhigh` | 需求明确、但 high 已经失败两次的任务 | 思考更充分，稍慢 |

## 4. 哪些活交给本地

### 适合直接交给本地

下表来自实测，每类任务都在 1–3 分钟内完成，并通过了严格检查：

| 类型 | 例子 |
|---|---|
| 按约定新写 | 按 `AGENTS.md` 的规范新建 setup 脚本 |
| 修已经定位的 bug | “zsh 下 `array_get_at 1 a b c` 输出 a” |
| 补测试 | 给某个模块写 pytest，覆盖率 ≥ 80%，strict mypy 也通过 |
| 需求明确的跨文件功能 | 加一个 `--dry-run`，从 cli 一路贯穿到 Launcher |
| 读代码、讲链路 | 讲清某个环境变量从生成到生效的全过程，并给出行号 |

### 需要你介入的：只有症状、要倒查根因的排障

这类任务里，模型容易一直在重连、超时这些周边逻辑上加代码，而不去核对根本原因。处理顺序：

1. **限时 10 分钟。** 看到改动越改越多、离主线越来越远，就叫停。
2. **先给一句方向性的线索，再交回本地。** 例如“对照规范核对协议头的字节序和长度字段”。实测：给了线索后，high 档能修对。
3. **不要指望换成 xhigh。** 实测没有线索时，xhigh 和 high 一样修不出来。
4. 连线索也给不出来时，升级到云端（见 §6）。

## 5. 提示词习惯

- **把症状说具体**：给出输入、实际输出和期望输出，而不是“好像有问题”。
- **测试要独立**：让模型给协议或解析代码写测试时，加一句“模拟端按规范独立实现，不要复用被测代码里的常量或函数”。否则测试会和 bug 保持一致，照样通过。
- **说明工具环境**：比如“工具在 `.venv/bin` 里”“没有网络，别装包”，可以少绕弯路。
- **大任务拆小**：一次只给一个目标。本地模型在边界清楚的任务上表现最稳。

## 6. 升级到云端

**直接接着本地的会话继续**，必须加 `--model`，否则会沿用 `qwen4:high` 而报错：

```bash
claude-code-select --provider official -- --resume <session_id> --model sonnet
# 第三方服务：--provider kimi / deepseek / ark …，--model 填该服务的模型名
```

session_id 可以用 `cc-local --resume` 在列表里查看，`-p --output-format json` 的输出里也有。

**或者交接之后开新会话**：先让本地模型写一份摘要，包括目标、已改动的文件、失败原因和下一步，再到云端新开会话，把摘要贴进去。

## 7. 资源与开销

| 项 | 数值 |
|---|---|
| 模型常驻内存 | 约 22 GB |
| 长上下文时 oMLX 峰值 | 约 28 GB（243K token） |
| 内存守卫 | 50 GiB（低于 Apple 默认的 Metal 上限 51.8 GiB） |
| Colima | 8 GiB，可以和本地模型长期一起运行 |
| SSD KV 缓存 | `~/.omlx/cache`，上限 60 GB，满了会自动淘汰 |

- **GPU 保温**：最后一次请求之后的 5 分钟内，GPU 会有少量周期性占用，这是正常的。
- **暂时不用、想腾出内存**：执行 `omlx stop`，要用时再 `omlx start`。
- **长 prefill 会挡住其他请求**：一次冷启动 100K 以上的上下文大约要 45 秒，这期间其他请求要排队。日常多轮对话大多能命中缓存，首 token 不到 1 秒。

## 8. 排障

```bash
omlx-doctor
```

它会检查以下几项：
- 服务是否健康、模型是否已加载；
- Metal 内核是否可用；
- 三个档位是否都在；
- 内存守卫是否低于 Metal 上限；
- 内存和 SSD 缓存的余量；
- 模型自带的 `*.py` 是否和当初审阅时一致。

全部通过时，最后一行显示“全部通过”。

| 现象 | 处理 |
|---|---|
| `cc-local` 连不上 | 先跑 `omlx-doctor`。服务没响应时：App 还在运行就 `omlx start`，App 不在就 `open ~/Applications/oMLX.app`（打开后会自动启动服务） |
| `omlx start` 报 control socket 拒绝连接 | `omlx stop` 有时会让整个 App 一起退出，用 `open ~/Applications/oMLX.app` 重新打开 |
| `omlx restart` 报错 | 它往往其实已经重启成功了，用 `omlx-doctor` 确认一下 |
| 第一次请求特别慢 | 冷启动 prefill 加 GPU 预热，第二轮开始就快了 |
| 模型反复改周边代码、不收敛 | 见 §4：先叫停，给一句线索 |
| doctor 报 `*.py` 和审阅时不一致 | 模型被更新过。要重新审阅这些 `.py`，确认后更新 `docs/local-llm-qwen4-eval/trc-reviewed.sha256` |

## 9. 升级 App 或权重

1. 备份 `~/.omlx/settings.json`、`model_settings.json`、`model_profiles.json`。
2. 升级 App 后，在 App 里点 Install Update（它不会静默安装）。
3. 跑 `omlx-doctor`。
4. 回归测试，脚本说明见 `docs/local-llm-qwen4-eval/README.md`：
   - 速度：`bench.py decode qwen4:high <tag>`、`bench.py prefill`、`bench.py turns <tag>`
   - 能力：`g2/harness/run.sh T1 T2 … T8`
5. 和 `local-llm-qwen4.md` §8 记录的数据对比。明显退步就回滚：用上一个 DMG，并恢复备份的配置。

## 10. 相关文件

| 路径 | 作用 |
|---|---|
| `~/bin/cc-local` | 日常入口 |
| `~/bin/omlx-doctor` | 体检 |
| `~/bin/claude-code-select` | 在云端服务之间切换，也是升级到云端的入口 |
| `~/bin/setup/35-local-llm@macos.sh` | 新机器上安装 oMLX、添加登录项 |
| `~/.omlx/` | oMLX 配置、模型（`models/`）、日志（`logs/server.log`）、SSD 缓存（`cache/`） |
| `bin/setup/docs/local-llm-qwen4.md` | 方案说明和实测依据 |
| `bin/setup/docs/local-llm-qwen4-eval/` | 测速和验收脚本 |
