import json, os, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import bench
if sys.argv[1] == "prep":
    p = bench.nonce() + "以下是一个代码库的片段。\n" + bench.text_of(32000, offset=1700000) + "\n\n先回答 OK。"
    r = bench.stream("qwen4:fast", [{"role": "user", "content": p}], 8)
    print(f"  prep in={r['in']} ttft={r['ttft']}s", flush=True)
    msgs = [{"role": "user", "content": p}, {"role": "assistant", "content": r["text"] or "OK"},
            {"role": "user", "content": "补充：\n" + bench.text_of(1300, offset=2300000) + "\n它做什么？一句话。"}]
    json.dump(msgs, open("/tmp/omlx-bench/ssd-msgs.json", "w"))
else:
    msgs = json.load(open("/tmp/omlx-bench/ssd-msgs.json"))
    r = bench.stream("qwen4:fast", msgs, 8)
    print(f"  replay-after-restart in={r['in']} ttft={r['ttft']}s", flush=True)
