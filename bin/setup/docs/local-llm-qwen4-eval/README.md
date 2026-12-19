# local-llm-qwen4 的测量与验收脚本

对应 `../local-llm-qwen4.md` 的 §8。重跑之前要先启动 oMLX 服务，并确认默认模型已经加载。

| 文件 | 用途 |
|---|---|
| `smoke.py` | G0：三个档位和工具调用的冒烟测试 |
| `bench.py` | G1：`decode <profile> <tag>`、`prefill`、`turns <tag>`、`long <chars>` |
| `ssd.py` | G1：`prep`；重启服务后执行 `replay`，验证 SSD 缓存是否跨重启生效 |
| `g2/harness/run.sh T1 [T2 ...]` | G2：为每个任务准备一份隔离副本，然后在 sandbox 里让本地模型作答，最后跑隐藏检查 |
| `g2/hidden/` | 隐藏检查（`check.sh`、`py/test_t*.py`）和 T8 的评分细则。运行时通过 deny 规则禁止模型读取 |

环境变量：
- `G2_MODEL`：指定档位，默认 `qwen4:high`；
- `G2_RUNS`：副本目录，默认 `/tmp/g2/runs`。

每个任务的上限是 10 分钟。结果在 `$G2_RUNS/Tn/{meta.json,check.txt,answer.md}`。
