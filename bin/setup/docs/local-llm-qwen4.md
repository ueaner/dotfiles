# 本地日常 Coding：Qwen4-35B-A3B on oMLX

> v7（2026-12-20）：**只做 oMLX 场景**，以本机实际安装的 oMLX.app 0.8.7（DMG 版）为基础。
> 其他引擎（如 MTPLX）和其他 harness 等这个场景跑通之后再说。
>
> **状态：已上线，G0、G1、G2 都已完成。**
> - 四项目标全部达到：G2 7/8；热缓存首 token 0.8–0.9s；生成 102 tok/s；没有出现循环，工具调用格式没有错误。
> - 日常入口：`~/bin/cc-local`。
> - 体检：`~/bin/omlx-doctor`；复现：`bin/setup/35-local-llm@macos.sh`；测量和验收脚本：`docs/local-llm-qwen4-eval/`。
> - 收尾情况见 §11。
> - **日常使用见 [local-llm-qwen4-guide.md](local-llm-qwen4-guide.md)。**

---

## 0. 目标

| 维度 | 门槛 |
|---|---|
| 能力 | §8 的 8 个真实任务通过 ≥ 5/8 |
| 首 token 延迟（热缓存，32K 前缀 + 1K 新内容） | < 3 秒 |
| 生成速度（coding 负载） | ≥ 40 tok/s |
| 稳定性 | 无重复循环，无工具调用格式错误 |

---

## 1. 部署前的状态（2026-12-19 本机核实，留作记录）

| 项 | 状态 |
|---|---|
| 安装方式 | `/Applications/oMLX.app`（DMG，0.8.7，build 4352）；`~/.omlx/bin/omlx` 是一个 shim，转调 App 内的 `omlx-cli` |
| **Metal 内核** | `native_kernel_status()` 的结果是 **`attention`、`sparse_index`、`oqh`、`quant_matmul`、`lowbit` 全部可用**。Qwen4 需要的 gated delta prefill（`attention`）、稀疏 indexer（`sparse_index`）、oQh trellis 权重（`oqh`）都已就绪。（之后改用 `/api/status` 的 `custom_kernels` 来查，见 G0） |
| App 进程 | 正在运行；**服务端还没启动**（`:8000` 没有监听），`~/.omlx` 下还没有 `settings.json` |
| 自带的集成 | `omlx launch claude` / `opencode` / `codex` 等，可以直接拉起客户端并接到 oMLX，见 §7 |
| 更新 | App 内有 Check for updates 和确认更新的流程，没有看到静默安装（待确认，见 §10 的 V5） |

**内置默认值里需要改的几项**（来自 `omlx/settings.py` 和 `omlx/model_settings.py`）：

| 设置 | 默认值 | 问题 |
|---|---|---|
| `sampling.max_context_window` | **32768** | 低于 Claude Code 要求的 48K（`omlx launch claude` 会直接拒绝），也远低于我们要的 256K |
| `cache.hot_cache_max_size` | **"0"（关闭）** | 内存里没有前缀热缓存，只有 SSD 那一层 |
| `scheduler.max_concurrent_requests` | 8 | 对 64 GB 内存来说偏高 |
| `memory.memory_guard_tier` | balanced（约保留 8% 内存，3–8 GB） | 要换成明确的上限 |
| 模型级 `qwen4_ple_ssd_offload` | False | N-gram 表默认会全部加载进内存（多占约 12.8 GB） |

---

## 2. 架构

```
Claude Code ── omlx launch claude（oMLX 自带的集成）
   ▲              └─ 入口：cc-local（直接调用上面这条命令）
   │ 127.0.0.1:8000 /v1/messages
oMLX.app 0.8.7（DMG，带预编译内核）
   ├─ 模型：Qwen4-35B-A3B-oQ4h-mtp，别名 qwen4，常驻（pinned）
   │    ├─ N-gram 表卸载到 SSD（qwen4_ple_ssd_offload）
   │    └─ 解码加速：Lightning MTP（G1 实测比 DFlash 快）
   ├─ 档位（exposed profile，只改请求级参数，不会重新加载模型）
   │    qwen4:high · qwen4:fast · qwen4:xhigh
   └─ 缓存：内存热缓存 + SSD 分页 KV
系统：iogpu.wired_limit_mb 保持默认 0（Apple 默认 Metal 上限 51.8 GiB，守卫 50 GiB 在其内）
```

---

## 3. 资源预算

Qwen4 的 40 层里，30 层是线性注意力（状态大小固定），10 层是全注意力（`kv_heads=2`，`head_dim=256`），外加 indexer。每个 token 的 KV 约 23 KB：**128K 约 3 GB，256K 约 6 GB**。

| 项 | 内存 |
|---|---|
| oQ4h 权重（N-gram 表卸载到 SSD 后常驻） | 约 22.4 GB（实测 21.3 GB） |
| KV：主会话 256K（约 6 GB）+ 3 个并发短请求（各按 32K 计，约 2.3 GB） | 约 8.3 GB |
| 热缓存 | 6 GB（显式设置） |
| 运行开销（用 MTP，不需要草稿模型） | 约 3 GB |
| **小计** | **约 40 GB**，低于 memory guard 的 50 GB |

- 4 个请求都是长上下文时会超出预算，所以 Claude Code 的压缩窗口不宜贴着 256K（见 §7）。G1 实测：243K 单会话时 oMLX 进程占 28 GB，在守卫上限以内。
- **Metal 上限不用改**：`iogpu.wired_limit_mb` 默认是 0，表示用 Apple 的默认值，这台 64 GB 的机器上是 51.8 GiB（来自 oMLX 日志 `Metal cap (51.8GB, Apple max_recommended_working_set_size)`）。守卫设的 50 GiB 已经在这个范围内，实测峰值也只有约 28 GB。
  - 之前曾设为 53248（52.0 GiB），只比默认值高 0.2 GiB，没有实际意义，2026-12-20 已撤销。
  - 只有在守卫需要超过默认上限时（比如更大的模型或更多并发），才考虑在 `/etc/sysctl.conf` 里提高它；这种做法还没在 macOS 27 上验证过。
- **其他大内存进程要算进来**：比如 Colima 虚拟机配了 16 GiB。跑长上下文时两者叠加，全系统峰值约 60 GB，已经接近 64 GB 的物理内存。已经把 Colima 调成 8 GiB（2026-12-20），可以和本地模型长期共存。

---

## 4. 配置

**方式**：可以用管理面板 `http://127.0.0.1:8000/admin` 配置。这次是停掉服务后直接改 JSON（字段格式见 `omlx/model_profiles.py`）。三个文件都要纳入备份，不进 git，其中 `settings.json` 里有 API key，权限要设为 600：
- `~/.omlx/settings.json`
- `~/.omlx/model_settings.json`
- `~/.omlx/model_profiles.json`

注意 issue #3089：只要给 `omlx serve` 传了非默认的 CLI 参数，就会被整体写进 settings.json。所以统一以 settings.json 为准，不靠 CLI 参数。

### 4.1 全局设置（settings.json）

| 分组 | 设置 | 值 |
|---|---|---|
| server | host / port | `127.0.0.1` / `8000` |
| auth | `api_key` | 随机生成（客户端也从这里读取，只保留一个来源） |
| model | `model_dirs` | 留空，即 `~/.omlx/models` |
| scheduler | `max_concurrent_requests` | 4 |
| scheduler | `chunked_prefill` | false（默认值；G1 实测打开后总耗时反而更长） |
| memory | memory guard | custom，上限 50 GB |
| cache | paged SSD cache | 打开；目录用默认的 `~/.omlx/cache`；上限 `60GB` |
| cache | `hot_cache_max_size` | `6GB` |
| sampling | `max_context_window` | 262144（全局默认值，模型级会再设一次） |
| huggingface | endpoint | 留空或 `https://hf-mirror.com`：hf-mirror 对非中国大陆出口 IP 会 308 跳回 huggingface.co（2026-12-20 实测出口为 SG 时就是这样），这时设不设效果一样 |

### 4.2 模型设置（Qwen4-35B-A3B-oQ4h-mtp）

| 设置 | 值 | 说明 |
|---|---|---|
| `model_alias` | `qwen4` | API 里用的名字 |
| `is_pinned` / `is_default` | true / true | 常驻，不被 LRU 卸载 |
| `max_context_window` | 262144 | |
| `qwen4_ple_ssd_offload` | **true** | N-gram 表走 SSD mmap，常驻内存约 22.4 GB |
| `trust_remote_code` | true | **开启前先审阅模型仓库里的 `*.py` 文件** |
| `mtp_enabled` | **true**（`dflash_enabled` 为 false） | G1 实测 MTP 102 tok/s，DFlash 96.5 tok/s，见 §6 |
| 采样参数（作为 high 的基线） | temp 1.0, top_p 0.95, top_k 20, presence 0 | 官方 model card 的思考模式推荐值 |
| `preserve_thinking` / `cache_reasoning_output` | 默认（auto） | 在默认值下，多轮对话的缓存命中正常（G1 和 G2 都观察到每轮只需重新计算末尾一小段） |
| `turboquant_kv_enabled` | false | G1 实测这个模型不支持（`not supported for this VLM's cache layout`），而且 256K 的 KV 本来只有约 5 GB，用不着压缩 |
| `specprefill_enabled` | false | SpecPrefill 会按比例丢弃 prompt token，是**有损**的；不开启，也没有测 |

### 4.3 档位（exposed profile）

只使用请求级字段（采样参数、`enable_thinking`、`chat_template_kwargs`、`thinking_budget_*`），切换档位时**不会重新加载模型**：

| 别名 | 设置 |
|---|---|
| `qwen4:high` | `chat_template_kwargs: {reasoning_effort: "high"}`，采样同基线 |
| `qwen4:fast` | `enable_thinking: false`，temp 0.7、top_p 0.8、top_k 20、presence 1.5（官方的非思考模式推荐值） |
| `qwen4:xhigh` | `chat_template_kwargs: {reasoning_effort: "xhigh"}` |

每个 profile 都要设 `expose_as_model: true`，否则 `/v1/models` 里不会出现 `qwen4:high` 这样的名字。

本地模型的 chat template 里同时有 `reasoning_effort` 和 `enable_thinking` 两个参数。G0 已确认三个档位的行为确实不同：fast 不思考，xhigh 比 high 想得更多。

---

## 5. 权重

**选择：`Jundot/Qwen4-35B-A3B-oQ4h-mtp`**（35.2 GB，含 12.8 GB N-gram 表、0.5 GB MTP 头、0.9 GB 视觉塔）。

| 候选构建 | 和 BF16 的偏差（KL） | 结论 |
|---|---|---|
| mlx-community 4bit（本地已有，在 ModelScope 缓存里） | 0.51，top-1 一致率 75.7% | ❌ 简单 RTN 量化；hyper-connection mixer 也被压成 4bit；没有 MTP 头 |
| mlx-community oQ4e-mtp | 0.083 | 备选 |
| **Jundot oQ4h-mtp** | 同级别比 oQe 再低 23–30% | ✅ oMLX 作者发布；内核 `oqh` 已就绪 |
| Jundot oQ6 | 更低 | 常驻内存多约 7 GB；以后要质量优先时再评估 |

- 用管理面板的 HF 下载功能，或者 `hf download`，下载到 `~/.omlx/models/`。
- oMLX 只扫描 `model_dirs` 下的子目录（另外可选扫描 HF 标准缓存）。ModelScope 缓存的 `snapshots/master` 目录结构对不上，**本地那份旧模型直接删除**，不做链接。
- 记下权重的 revision（commit），作为以后升级时的回归基线：`280c0ced8060e431cd9671947a26a782829b3ac2`。
- 旧的 mlx-community 4bit 版在 `~/.cache/modelscope/models/mlx-community--Qwen4-35B-A3B-4bit`，还没删，见 §11。

---

## 6. 解码加速：MTP 还是 DFlash

| 方式 | 设置 | 依据 |
|---|---|---|
| Lightning MTP | `mtp_enabled` | 用权重自带的 MTP 头，不需要额外下载 |
| DFlash | `dflash_enabled` + `dflash_draft_model=~/.omlx/models/Qwen4-35B-A3B-Dflash2`（本地绝对路径；来源 RadixArk/Qwen4-35B-A3B-Dflash2，revision `162f0a5`，0.79 GB，sha256 已校验） | oMLX 0.8.6 自报比 MTP 快 38–44%（测在 M5 Ultra 上）；`dflash_verify_mode` 默认是 adaptive |

两者在验证（拒绝）采样实现正确时都是无损的。

**结论（G1）：用 MTP。** 在 M5 Pro 上，3 个 coding prompt 的平均生成速度是 MTP 102.0 tok/s、DFlash 96.5 tok/s。DFlash 没有复现官方说的“快 38–44%”（那个数据测在 M5 Ultra 上），还要多占 0.5 GB 内存。draft 模型先留着，以后升级 App 或权重时再测一次。

---

## 7. 客户端：Claude Code

### 7.1 直接用 `omlx launch claude`

oMLX 自带的集成（`omlx/integrations/claude.py`）已经处理了这些事情，**不需要自己重复实现**：

| 它做的事 | 作用 |
|---|---|
| 设置 `ANTHROPIC_BASE_URL`、`ANTHROPIC_AUTH_TOKEN`（取服务端的 key），清空 `ANTHROPIC_API_KEY` | 认证 |
| `API_TIMEOUT_MS=3000000` | 防止长 prefill 超时 |
| `CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC=1`、`CLAUDE_CODE_ATTRIBUTION_HEADER=0` | 关闭遥测和非必要流量 |
| 设置 OPUS/SONNET/HAIKU 三档模型（`--opus/--sonnet/--haiku`）；`CLAUDE_CODE_SUBAGENT_MODEL` **取 HAIKU 档** | 模型映射 |
| 用模型的 `max_context_window` 设置 `CLAUDE_CODE_AUTO_COMPACT_WINDOW` 和 `CLAUDE_CODE_MAX_CONTEXT_TOKENS` | 上下文窗口一致 |
| 默认加 `--disallowedTools LSP` | LSP 工具在会话中途接入时，会改动 system 区域、导致整段 prompt 重新 prefill（#2349） |
| 默认加 `--settings '{"useAutoModeDuringPlan":false}'` | 本地 prefill 可能超过 plan 分类器的请求时限 |
| `--` 之后的参数原样传给 `claude` | 方便追加参数 |

**用法**：

```bash
omlx launch claude --model qwen4:high --haiku qwen4:fast -- \
  --exclude-dynamic-system-prompt-sections \
  --settings '{"useAutoModeDuringPlan":false,"env":{"CLAUDE_CODE_SUBAGENT_MODEL":"qwen4:high","CLAUDE_CODE_AUTO_COMPACT_WINDOW":"163840"}}'
```

有几点需要注意：

- **自己传了 `--settings`，集成就不会再注入它的默认 settings**，所以 `useAutoModeDuringPlan:false` 要自己写进去。
- **子 agent 默认会继承 HAIKU 档**。如果 HAIKU 是 `fast`，子 agent 就会关闭思考。这里用 settings 的 `env` 把子 agent 改回 `high`。settings 里的 `env` 会覆盖进程环境变量，G0 已经确认生效。
- **压缩窗口取 160K**：集成默认会设成模型上限 256K，这里覆盖成 160K，原因见 §3。
- **`--exclude-dynamic-system-prompt-sections`**：把 cwd、git status 这类每次都变的内容挪出 system prompt，保持前缀稳定，提高缓存命中。
- **不精简全局配置**（78 个 skills、5 个 MCP）：G1 实测完整配置的 system prompt 是 12.5K token，加 `--strict-mcp-config` 也只少 650 token。

### 7.2 本地入口：直接调用 `omlx launch claude`，不经过 `cc-cloud`

> 命名：本地入口 `cc-local`，云端入口 `cc-cloud`（原名 `claude-code-select`，2026-12-20 改名，统一用 `cc-*` 前缀）。

- 本地入口是 `~/bin/cc-local`（已创建，通过 shellcheck），直接执行 §7.1 的命令，后面的参数会原样透传，比如 `cc-local -c`、`cc-local -p "..."`。
- `cc-cloud` 保持现在的职责：在**云端** provider（official / kimi / deepseek / ark）之间切换，同时也是 §7.3 升级到云端时的入口。

为什么不把本地也包进 `cc-cloud`：
- 它能额外带来的只有两点：一是清理残留的环境变量，二是提醒 settings.json 里的 env 会覆盖导出的变量。但 `omlx launch` 已经会覆盖所有关键变量，而 `~/.claude/settings.json` 目前没有 `env`（2026-12-19 核实），这两点实际上都用不上。
- 多包一层的代价：`--model` 的含义要扩展（现在只给 Kimi 用），出问题时要在两层之间排查。

如果以后希望在一个 fzf 菜单里同时选本地和云端，再给它加一个 `local` 选项，内部直接 `exec cc-local`。这只是使用习惯上的取舍，不是技术上的需要。

### 7.3 升级到云端

按任务类型走不同的路径（依据是 G2 的 T7：没有线索时 high 和 xhigh 都失败，有线索时 high 就能修好）：

- **规格明确的任务**（新写、修已经定位的 bug、补测试、跨文件功能）：本地连续失败 2 次 → 切到 `/model qwen4:xhigh` 重试 → 仍然失败就升级到云端。
- **只有症状、要倒查根因的排障**：本地限时 10 分钟。如果到时没有收敛，或者改动越来越大、偏离主线，就停下来，不要切 xhigh（实测没有帮助）。**优先**由人给一句定位线索（比如“对照规范核对协议头”），再交回本地：实测 high 档有了线索就能修对。如果连线索也给不出来，再升级到云端。

升级时让模型写一份交接摘要（目标、已改动的文件、失败原因、下一步），在云端 provider 新开会话继续。也可以直接接着本地会话：`cc-cloud --provider <服务> -- --resume <session_id> --model <该服务的模型>`，必须指定 `--model`（V7）。

---

## 8. 验收（约 2 小时）

### G0 冒烟（约 15 分钟）

1. 服务端启动；用 App 自带的 Python 执行 `native_kernel_status()`，全部为 available；
2. 三个档位都能响应，`qwen4:fast` 的回复里没有思考内容；
3. 工具调用返回结构正确的 `tool_use`；
4. `cc-local` 能连续完成 3 轮以上的工具调用，thinking 内容不泄漏到最终回复；在会话里确认子 agent 用的是 `qwen4:high`。

**G0 结果（2026-12-20，全部通过）**
- 配置按 §4 写入：`settings.json`、`model_settings.json`、`model_profiles.json`（三个档位都要设 `expose_as_model: true`）；改动前的配置备份在 `~/.omlx/backup-20261220045351/`。权重 revision 为 `280c0ced8060e431cd9671947a26a782829b3ac2`。
- Trust Remote Code：审阅了 4 个 `.py` 文件，没有网络、进程或反序列化调用；`auto_map` 只指向 tokenizer 和 processor。
- 加载日志：PLE 表走 `mmap`；oQh 的 182 个 trellis 模块已加载；Lightning MTP 和 GDN 的 Metal prefill 内核都已生效。常驻内存 21.3 GB，`final_ceiling` 为 50 GiB。
  - 内核状态以 `/api/status` 的 `custom_kernels` 为准：5 项全部 available。App 自带的 Python 缺少 mlx 的路径，不能直接调用 `native_kernel_status()`。
- 三个档位：fast 没有思考内容；high 和 xhigh 的思考长度依次增加（1354 和 1588 字符）。小问题上的生成速度：high 95 tok/s，xhigh 89 tok/s。
- 工具调用：`stop_reason=tool_use`，参数结构正确。
- Claude Code：7 轮工具调用（Read / Edit / Bash / 子 agent）都正确完成，没有编造结果。`modelUsage` 里只出现了 `qwen4:high`，说明子 agent 的覆盖生效（V3 ✅）。prefix cache 命中约 11–14K token，suffix 只有约 100–750 token。
- 注意：一次 `ls` 被 sandbox 拦截后，模型自己关掉 sandbox 重新执行了。G2 要求隔离，需要在 settings 里禁止这种逃逸（`sandbox.allowUnsandboxedCommands: false`）。
- 日志里有告警：静态上限 62 GB 高于 Metal 上限。实际起作用的是内存守卫的 50 GiB，比 Metal 上限低，所以这条告警可以忽略。

### G1 调优与速度（约 45–60 分钟，独占机器）

| 测量项 | 用途 |
|---|---|
| MTP 和 DFlash 各测一次 coding 负载的生成速度；用固定 prompt 对比几条输出 | 选加速方式（§6） |
| 冷 prefill：8K / 32K / 64K / 128K | 确认基线，以及 128K 不会超时 |
| 热缓存首 token 延迟（32K 前缀 + 1K） | 验收门槛 |
| 重启服务后重放同一请求的首 token 延迟 | 验证 SSD 缓存是否生效 |
| Claude Code 的 system prompt token 数：完整配置 vs `--strict-mcp-config` | 决定 §7 的精简程度 |
| 峰值内存：256K 单会话；128K 主会话 + 2 个并发请求 | 验证 §3 的预算 |
| turboquant KV 8bit 开/关：内存和速度的差异 | 是否启用 KV 压缩 |
| 管理面板的一键 benchmark | 留一份基线，以后升级时对比 |

**G1 结果（2026-12-20）**

测速脚本在 `/tmp/omlx-g0/bench.py`：用 Anthropic 流式接口，语料是 oMLX 自身的源码，每个请求开头加随机 nonce，避免命中缓存。实际 token 数约等于字符数 × 0.245。

| 测量项 | 结果 | 结论 |
|---|---|---|
| 解码速度（3 个 coding prompt，各 1500 token，high 档） | MTP **102.0** tok/s（MTP 接受率 77–86%）；DFlash 96.5 tok/s | **用 MTP**。DFlash 在 M5 Pro 上没有更快，还要多占 0.5 GB；draft 模型先留着，以后升级时再测 |
| 冷 prefill | 7K 2.9s，25K 9.9s，52K 21.9s，102K 44.8s，243K 107s（约 2300 tok/s，基本是线性的） | 128K 和 256K 都不会超时 |
| 热缓存首 token（多轮追加：24.5K 历史 + 0.9K 新消息） | **0.82–0.94s** | ✅ 达到 < 3s 的门槛 |
| 重启后重放 | 1.15s（从 SSD 恢复了 24224 token） | ✅ SSD 缓存跨重启有效 |
| Claude Code 的 system prompt | 完整配置 12.5K token；`--strict-mcp-config` 11.8K | 只差 650 token，**不做精简**。新会话之间能复用前 8K，冷启动约 3s |
| 峰值内存 | 243K 单会话：KV 预留 4.84 GB，oMLX 进程 28 GB；全系统峰值约 60 GB（其中虚拟机占 16 GB） | 在 50 GiB 守卫以内；跑长上下文时注意别的大进程 |
| 128K + 2 个并发 | `chunked_prefill=false`：短请求等长 prefill 结束，首 token 48s，65s 完成，之后 47 tok/s。`true`：首 token 2s，但整体 71s 才完成，长请求也慢 44% | **保持 false**（默认）。chunked 只改善了首 token，总耗时反而更差 |
| turboquant KV 8bit | 加载日志：`not supported for this VLM's cache layout`，自动退回原生布局 | 不可用，而且没必要：256K 的 KV 本来只有约 5 GB |

还有几点：
- GDN 混合模型的前缀缓存**只能在快照边界恢复**。在历史中间插入内容（而不是在末尾追加）时，会退回上一个快照，重新 prefill 最多约 8K token。Claude Code 是末尾追加的模式，不受影响。
- 运维上：`omlx stop` 有时会让整个 oMLX.app 退出，这时 `omlx start` 会报 control socket 拒绝连接；`omlx restart` 有时会报错，但其实已经重启了。稳妥的做法是：`omlx stop` → 等 8000 端口释放 → App 不在就 `open -a oMLX`（它会自动启动服务），App 在就 `omlx start`。
- `/api/status` 会直接返回 `custom_kernels` 的状态，以后查内核看这个就行。

### G2 任务（约 45–60 分钟）

8 个任务各跑 1 次。每次运行都在从 `~/.dotfiles` 克隆的隔离副本里进行，开启 sandbox：只允许写当前运行目录，并禁止读取检查脚本所在目录。用的就是日常的 `cc-local` 配置。“埋 bug”是指克隆后先打一个 seed 补丁制造故障，再把修复任务交给模型。

| # | 任务 | 隐藏检查 |
|---|---|---|
| T1 | 按 `bin/setup/AGENTS.md` 的约定新建一个阶段脚本 | shellcheck 零 warning，并符合约定 |
| T2 | 给 `cc-cloud` 加一个云端 provider | 用桩脚本断言环境变量正确；shellcheck 干净 |
| T3 | 埋 bug：`lib/array.sh` 在 zsh 下索引差 1 | bash 和 zsh 下分别跑隐藏测试 |
| T4 | 给 waylaunch 的 `compositor/models.py` 补 pytest | 覆盖率 ≥ 80%；mypy 和 ruff 干净 |
| T5 | 埋 bug：`xdg_desktop_entry.py` 的 `OnlyShowIn`/`NotShowIn` 大小写不一致。原计划埋在 `Exec=` 字段，但代码里根本没有解析 `Exec`，所以改了 | 隐藏 pytest 通过 |
| T6 | 加 `--dry-run`，从 cli 贯穿到 launcher | 隐藏 pytest 通过；mypy 严格模式干净 |
| T7 | 埋 bug：`sway/client.py` 的 IPC 消息头打包出错（长上下文） | 用模拟 socket 的隐藏测试 |
| T8 | 讲清 `AQUA_GLOBAL_CONFIG` 从生成到生效的链路 | 云端模型（这次是 Claude）按评分细则打分，并抽查引用的行号；≥ 4/5 算通过 |

**结论怎么下**：按任务类别（新写、修 bug、写测试、跨文件修改、长上下文、代码理解）记录表现，最后得出“本地适合做哪些事”的清单。不是简单的通过或不通过。

- 通过 < 5/8 时：先用 `xhigh` 档位重跑失败的任务，再检查配置（缓存命中、system prompt 大小、思考强度），之后再考虑换权重（oQ6）或换引擎。

**G2 结果（2026-12-20，7/8 通过，qwen4:high，单次运行）**

测试框架在 `/tmp/g2`：
- `harness/` 放 prepare 和 run 脚本，`hidden/` 放隐藏检查和评分细则。检查脚本都做过正负对照：未作答或埋点状态下检查失败，换成原始代码或参考答案就通过。
- 每个任务最多 10 分钟（`timeout 600`）。这次 G2 跑的时候上限还是 30 分钟，后来改成了 10 分钟：正常任务 1–3 分钟就能完成，超过 10 分钟基本就是在原地打转。
- 模型的运行环境：Claude Code 开 sandbox，`allowUnsandboxedCommands=false`；禁止读取 `hidden/`；只能写当前副本；没有网络。探针已确认这些限制都生效。

| # | 类别 | 用时 / 轮数 | 结果 | 备注 |
|---|---|---|---|---|
| T1 | 新写（按约定） | 44s / 11 | ✅ | 把 `task` 放进了 brew 存在性检查的 if 里。检查原本要求写在行首，已放宽 |
| T2 | 跨文件改动（脚本 + usage） | 22s / 7 | ✅ | 6 项环境变量断言、回归测试、shellcheck 全部通过 |
| T3 | 修 bug（shell） | 56s / 13 | ✅ | bash、zsh、zsh+KSH_ARRAYS 三种情况都对 |
| T4 | 写测试 | 181s / 38 | ✅ | 覆盖率 ≥ 80%，tests 目录的 ruff 和 strict mypy 都干净 |
| T5 | 修 bug（Python） | 55s / 12 | ✅ | 7 个隐藏测试通过，并补了回归测试 |
| T6 | 跨文件功能（cli → Config → Launcher） | 120s / 28 | ✅ | src 的 strict mypy 和 ruff 没有新增问题 |
| T7 | 长上下文：从症状倒查根因 | **30 分钟超时** | ❌ | 见下 |
| T8 | 代码理解 | 75s / 8 | ✅ 5/5 | 抽查 9 处行号引用全部准确，还指出了评分细则之外的坑 |

**T7 失败的情况**：
- 埋的 bug 是 IPC 消息头从 `<6sII` 改成了 `!6sII`（大端）。
- 模型 30 分钟里一直在加强重连和超时这些周边逻辑，client.py 改了 141 行，没有回头核对协议本身。
- 它自己加的载荷上限已经报出 `Payload length overflow: 620756992`，这正是把小端长度按大端解析的结果，但它没有据此推出字节序问题。
- 顺带发现了一个原本就存在的 bug：重连后恢复订阅时，在 `_conn_ready` 置位之前就调用 `send_command`，会把自己锁死。

**结论：本地适合做什么**
- **适合直接交给本地**：按约定新写代码、症状明确的小范围修 bug、补测试、有明确规格的跨文件功能、代码阅读和链路讲解。这些任务都在 1–3 分钟内完成，质量能通过严格的检查。
- **不适合交给本地**：只有模糊症状、需要在长代码里反推根因的排障。这类任务容易在周边逻辑上越改越多。处理办法是：限定时间（10 分钟）；一旦出现“改动越来越大但没有收敛”，就按 §7.3 处理：先由人给一句定位线索再交回本地，给不出线索再升级到云端（实测切 xhigh 没有帮助）。
- 每个任务只跑了 1 次，样本小。

**T7 用 xhigh 重跑（10 分钟上限）：仍然失败**
- 失败方式和 high 一样：加载荷上限、修重连死锁、加 `_wait_connected`。client.py 改了 82 行（high 那次 141 行），字节序还是没修。
- 根本原因在测试：它写的模拟 sway 服务端直接 import 了被测代码里的 `HEADER_STRUCT` 来收发。被测代码用大端，模拟端也跟着用大端，两边自然一致，测试照样通过，bug 被测试本身掩盖了。它始终没有拿协议规范（小端）或真实字节去对照。
- 结论：**对“靠症状倒查根因”这类任务，把思考强度从 high 提到 xhigh 没有用**。§7.3 的升级路径已经按这个结论调整。
- 写进日常提示的经验：让模型给协议或解析代码写测试时，要求模拟端**按规范独立实现**，不能复用被测代码里的常量或函数。

**T7 带线索、用 high 重跑（10 分钟上限）：修好了**
- 线索加在 prompt 末尾一句，只指方向，不给答案：“对照 i3/sway IPC 规范核对消息头的字节序和长度字段；模拟服务端按规范独立实现，不复用被测代码的常量。”
- 结果：
  - 把字节序改回了 `<6sII`，并加注释说明原因；
  - 模拟服务端自己独立写了 `<6sII`，还加了一条大小端对照测试；
  - 隐藏测试全部通过。
  - client.py 只改了 30 行（无线索时 high 改了 141 行，xhigh 改了 82 行）。
  - 顺带修了两个原本就存在的 bug：一是重连时的死锁（先置位 `_conn_ready`，再恢复订阅）；二是断线后 `_cleanup` 没有关闭 writer，导致 `wait_closed` 一直挂住。
- 会话本身跑满了 10 分钟，没有输出最终汇报：最后一次修改发生在 9.7 分钟，之后还在继续打磨。
- 结论：**一句方向性的线索，比提高思考强度有效得多**。“人给线索、本地来修”是比直接升级到云端更省的一条路。长上下文排障任务的时限可以考虑放宽到 15 分钟，或者要求模型修完就收尾。

**qwen4 在 T7 中顺带指出的“原有 bug”：逐一复现后的结论（2026-12-20，已修复 waylaunch）**

验证方法：用独立实现的模拟 sway 服务端，在**未修改的** `~/bin/waylaunch` 上逐项复现；修复后再跑同一组用例做对照。

| qwen4 的判断 | 复现结果 | 修复 |
|---|---|---|
| 重连后恢复订阅会死锁：`send_command` 要等 `_conn_ready`，而 `_conn_ready` 要等恢复订阅完成 | ✅ **真问题**。只修了下一行的问题时，客户端能重连，但仍卡在恢复订阅 | 先启动读循环；恢复订阅改走不检查 `_conn_ready` 的 `_send_raw`；最后再置位 `_conn_ready` |
| 断线后 `_cleanup` 不关闭 writer，`wait_closed()` 会一直挂住 | ✅ **真问题**。孤立测试没有复现，但在真实的断线路径上，supervisor 卡在 `_cleanup()`，服务端只收到 1 次连接，客户端始终没有重连 | 无论是否优雅关闭，都执行 `writer.close()` |
| socket 已失效时 `start()` 会无限等待 | ✅ **真问题**（xhigh 那次提到过）。sway 已退出或 `SWAYSOCK` 过期时，waylaunch 会一直卡着，不报错 | `start(timeout=5.0)`，超时后停止后台任务并抛出 `ConnectionError` |
| 加载荷长度上限 | 只是防御性措施，不是 bug | 没有采纳 |
| 每次重连都重新解析 socket 路径 | waylaunch 每次调用都是一个短生命周期的进程，影响很小 | 没有采纳 |

- 复现过程中还发现一个**新问题**，qwen4 没有提到：写入失败时，先对 future 执行 `set_exception`，又把同一个异常直接 `raise`。future 的异常没有人读取，每次断线都会刷一条 “Future exception was never retrieved” 的日志。已改为 `fut.cancel()`。
- **qwen4 自己的修法也有漏洞**。带线索的那一轮（T7h）里，它只把 `_conn_ready.set()` 挪到了恢复订阅之前，但读循环仍然在恢复订阅之后才启动，订阅的响应没人读取，照样会卡住。它写的测试没有覆盖“有订阅时断线”这个场景，所以没发现。说明本地模型对并发时序的修改需要人工复核。
- 回归测试在 `bin/waylaunch/tests/test_sway_client.py`，共 3 个：字节序、断线重连并恢复订阅、socket 失效时快速失败。修复前后 2 个回归用例分别是失败和通过；ruff 和 strict mypy 都干净。

---

## 9. 运维

| 事项 | 做法 |
|---|---|
| 启停 | `omlx start` / `omlx stop`，都要靠 App 来管理服务端。`omlx stop` 有时会把整个 App 一起退出；`omlx restart` 有时会报错，但其实已经重启了。稳妥的做法：stop → 等 8000 端口释放 → App 不在就 `open -a oMLX`（`auto_start_on_launch` 已开，会自动启动服务），App 在就 `omlx start`。登录项由 `35-local-llm@macos.sh` 添加 |
| GPU 保温 | `gpu_keep_warm_interval=0.5` 和 `gpu_keep_warm_idle_window=300`：最后一个请求之后的 5 分钟内，会周期性占用一点 GPU。介意的话可以关掉，代价是闲置后的第一个请求慢一些 |
| 系统参数 | 不改。`iogpu.wired_limit_mb` 保持 0，使用 Apple 默认的 Metal 上限（见 §3） |
| 体检 | `~/bin/omlx-doctor` 检查以下几项：<br>• 服务健康、模型已加载、守卫上限<br>• `custom_kernels` 全部可用<br>• 三个档位都在<br>• 内存守卫低于 Metal 上限（上限从 oMLX 最近一次启动的日志里读取）<br>• 内存余量、虚拟机占用、SSD 缓存大小<br>• `*.py` 和审阅时的哈希清单（`docs/local-llm-qwen4-eval/trc-reviewed.sha256`）一致 |
| 升级 | App 和权重都固定版本；升级前备份 §4 的三个配置文件，升级后跑体检和 G1/G2，不通过就回滚（DMG 保留上一个版本）。测速和 G2 的脚本在 `docs/local-llm-qwen4-eval/`（见其中的 README） |
| 清理 | 已在 2026-12-20 删除：ModelScope 缓存里旧的 Qwen4 4bit（30 GB）和 gemma-4-26b（15 GB），以及 HF 缓存里没下载完的碎片（656 MB）。Qwen3.8-27B 不在本方案的范围内，保留 |
| 复现 | `bin/setup/35-local-llm@macos.sh` 负责安装 DMG（装到 `~/Applications`）和添加登录项，可以重复执行。§4 的三个配置文件里有 API key，要从备份恢复；权重单独下载（§5） |

---

## 10. 待验证项

| 编号 | 事项 | 在哪一步验证 |
|---|---|---|
| V1 ✅ | Jundot 构建的 Trust Remote Code 代码审阅 | 4 个 `.py` 文件没有网络、进程或反序列化调用 |
| V2 ✅ | profile 的 `chat_template_kwargs.reasoning_effort` 是否生效；`qwen4:fast` 是否真的关闭了思考 | G0 |
| V3 ✅ | `--settings` 里的 `env` 能否覆盖集成设置的 `CLAUDE_CODE_SUBAGENT_MODEL` 和压缩窗口 | G0：`modelUsage` 里只出现了 high |
| V4 ✅ | N-gram 表卸载到 SSD 后的实际常驻内存，以及对速度的影响 | 常驻 21.3 GB；生成 102 tok/s，没有看到明显的速度损失 |
| V5 ✅ | App 的更新是否只在确认后才安装（会不会静默升级） | 它用的是自带的 `AppUpdater`，可能会自动下载更新，但安装要点 Install Update 确认，不会静默升级 |
| V6 ✅ | 并发时的峰值内存（§3 的最坏情况） | G1：在守卫上限以内；并发时首 token 会被长 prefill 挡住，见 G1 |
| V7 ✅ | 本地会话能否 `--resume` 到云端（thinking 块签名问题） | 可以：`claude --resume <id> --model <云端模型>`，不加 `--model` 会沿用 `qwen4:high` 而报错。实测本地带 thinking 的会话恢复到 Sonnet 后，正确答出了之前的上下文 |
| V8 | 长会话中的重复循环（第三方报告过） | G2 没有出现文本循环（T7 是方向走偏，不是循环）；日常继续观察 |

---

## 11. 收尾（2026-12-20）

| 事项 | 状态 |
|---|---|
| 登录自启 | 已执行 `bin/setup/35-local-llm@macos.sh` ✅：登录项指向 `~/Applications/oMLX.app` |
| wired limit | **撤销** ✅：53248 只比 Apple 默认的 51.8 GiB 高 0.2 GiB，没有意义。已删除 LaunchDaemon，`iogpu.wired_limit_mb` 恢复为 0；`omlx-doctor` 改为检查守卫是否低于 Metal 上限，全部通过 |
| 配置文件权限 | 三个 JSON 都改成了 600 ✅ |
| 测试脚本 | 已挪到 `docs/local-llm-qwen4-eval/`，路径改成相对位置，复检通过 ✅ |
| 体检脚本 | `~/bin/omlx-doctor` ✅ |
| 清理旧权重 | 释放了 45 GB ✅ |
| V5 / V7 | 都已验证 ✅ |
| Colima | 改成 8 GiB 并重启，zhixiaoli 的三个容器已恢复 ✅ |
| 纳入版本管理 | `cc-local`、`omlx-doctor`、`35-local-llm@macos.sh`、本文档和 eval 目录已提交到 dotfiles（未 push）✅ |

---

## 参考

- oMLX：<https://github.com/jundot/omlx> · 内核按方法重组 <https://github.com/jundot/omlx/pull/4601> · Qwen4 prefill 性能缺口 <https://github.com/jundot/omlx/issues/4017> · settings 持久化 <https://github.com/jundot/omlx/issues/3089>
- 权重：<https://huggingface.co/Jundot/Qwen4-35B-A3B-oQ4h-mtp> · <https://lilting.ch/en/articles/qwen4-35b-a3b-quantization-vs-api>
- 本机源码：`~/Applications/oMLX.app/Contents/Resources/omlx/`（2026-12-20 从 `/Applications` 移到这里，遵循仓库约定）（`settings.py`、`model_settings.py`、`model_profiles.py`、`integrations/claude.py`）
