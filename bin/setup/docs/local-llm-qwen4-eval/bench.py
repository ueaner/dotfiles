"""G1 bench for oMLX (Anthropic /v1/messages, streaming)."""
import json, os, sys, time, uuid, glob, threading, subprocess, urllib.request
os.makedirs("/tmp/omlx-bench", exist_ok=True)

K = json.load(open(os.path.expanduser("~/.omlx/settings.json")))["auth"]["api_key"]
URL = "http://127.0.0.1:8000/v1/messages"
SRC = "/Applications/oMLX.app/Contents/Resources/omlx"


def corpus():
    files = sorted(glob.glob(SRC + "/**/*.py", recursive=True))
    out = []
    for f in files:
        try:
            out.append(f"# FILE: {f[len(SRC):]}\n" + open(f, encoding="utf-8").read())
        except Exception:
            pass
    return "\n".join(out)


CORPUS = None


def text_of(tokens, offset=0):
    global CORPUS
    if CORPUS is None:
        CORPUS = corpus()
    n = int(tokens * 3.3)
    return CORPUS[offset:offset + n]


def stream(model, messages, max_tokens, system=None):
    body = {"model": model, "max_tokens": max_tokens, "messages": messages, "stream": True}
    if system:
        body["system"] = system
    req = urllib.request.Request(URL, json.dumps(body).encode(), {
        "content-type": "application/json", "x-api-key": K, "anthropic-version": "2023-06-01"})
    t0 = time.time(); ttft = None; usage = {}; text = []
    with urllib.request.urlopen(req, timeout=3600) as r:
        for raw in r:
            line = raw.decode().strip()
            if not line.startswith("data:"):
                continue
            ev = json.loads(line[5:])
            ty = ev.get("type")
            if ty == "content_block_delta" and ttft is None:
                ttft = time.time() - t0
            if ty == "content_block_delta":
                d = ev["delta"]
                text.append(d.get("text") or d.get("thinking") or "")
            if ty == "message_start":
                usage.update(ev["message"].get("usage", {}))
            if ty == "message_delta":
                usage.update(ev.get("usage", {}))
    total = time.time() - t0
    out = usage.get("output_tokens", 0)
    dec = out / (total - ttft) if ttft and total > ttft and out > 1 else 0
    return {"ttft": round(ttft or 0, 2), "total": round(total, 2), "in": usage.get("input_tokens"),
            "cached": usage.get("cache_read_input_tokens"), "out": out, "dec_tps": round(dec, 1),
            "text": "".join(text)}


def nonce():
    return f"[run {uuid.uuid4().hex}]\n"


DECODE_PROMPTS = [
    "用 Python 写一个线程安全的 LRU 缓存类，支持 TTL 过期和 get/put/delete，附带 pytest 单元测试。",
    "写一个 Bash 脚本：递归查找目录下所有 .sh 文件，对每个文件运行 shellcheck，汇总每个文件的 warning 数并按数量降序输出，要求 set -euo pipefail 且兼容 Bash 3.2。",
    "解释并实现一个 Go 的 worker pool：固定 N 个 worker，支持 context 取消、错误收集和结果按输入顺序返回。",
]


def decode(model="qwen4:high", max_tokens=1500):
    rows = []
    for p in DECODE_PROMPTS:
        r = stream(model, [{"role": "user", "content": nonce() + p}], max_tokens)
        rows.append(r)
        print(f"  decode {model} out={r['out']} ttft={r['ttft']}s dec={r['dec_tps']} tok/s", flush=True)
    print(f"  decode mean = {sum(r['dec_tps'] for r in rows) / len(rows):.1f} tok/s", flush=True)
    return rows


def prefill(sizes=(8000, 32000, 64000, 128000)):
    for i, n in enumerate(sizes):
        body = nonce() + text_of(n, offset=i * 50000) + "\n\n用一句话概括上面代码的用途。"
        r = stream("qwen4:fast", [{"role": "user", "content": body}], 8)
        tps = (r["in"] or 0) / r["ttft"] if r["ttft"] else 0
        print(f"  cold prefill in={r['in']} ttft={r['ttft']}s => {tps:.0f} tok/s", flush=True)


def warm_turns(tag):
    """Realistic agent loop: turn1 = 32K prefix; turn2 = same history + assistant reply + 1K new user msg."""
    p = nonce() + "以下是一个代码库的片段，后面会问问题。\n" + text_of(32000, offset=1300000)
    r1 = stream("qwen4:fast", [{"role": "user", "content": p + "\n\n先回答 OK。"}], 8)
    print(f"  turn1 in={r1['in']} ttft={r1['ttft']}s", flush=True)
    hist = [{"role": "user", "content": p + "\n\n先回答 OK。"}, {"role": "assistant", "content": r1["text"] or "OK"}]
    sfx = text_of(1300, offset=2100000 + hash(tag) % 100000)
    r2 = stream("qwen4:fast", hist + [{"role": "user", "content": "补充一段代码：\n" + sfx + "\n它做什么？一句话。"}], 8)
    print(f"  turn2 in={r2['in']} ttft={r2['ttft']}s", flush=True)
    return p, hist


def warm(tag):
    """Fixed 32K prefix (deterministic, no nonce) + different 1K suffix."""
    prefix = "以下是一个代码库的片段，后面会问问题。\n" + text_of(32000, offset=900000)
    sfx = text_of(1000, offset=2000000 + hash(tag) % 100000)
    r = stream("qwen4:fast", [{"role": "user", "content": prefix + "\n\n" + nonce() + sfx + "\n问题：上面最后这段代码做什么？一句话。"}], 8)
    print(f"  warm[{tag}] in={r['in']} cached={r['cached']} ttft={r['ttft']}s", flush=True)
    return r


class MemSampler(threading.Thread):
    """Samples wired+active+compressed pages (GB) via vm_stat."""
    def __init__(self):
        super().__init__(daemon=True); self.peak = 0; self.stop = False

    def run(self):
        while not self.stop:
            out = subprocess.run(["vm_stat"], capture_output=True, text=True).stdout
            pg = 16384; v = {}
            for line in out.splitlines()[1:]:
                k, _, val = line.partition(":")
                try:
                    v[k.strip()] = int(val.strip().rstrip("."))
                except ValueError:
                    pass
            used = (v.get("Pages wired down", 0) + v.get("Pages active", 0)
                    + v.get("Pages occupied by compressor", 0)) * pg / 1e9
            self.peak = max(self.peak, used); time.sleep(0.5)


def longctx(n=250000):
    m = MemSampler(); m.start()
    body = nonce() + text_of(n, offset=0) + "\n\n用一句话概括上面代码的用途。"
    r = stream("qwen4:fast", [{"role": "user", "content": body}], 32)
    m.stop = True; time.sleep(0.6)
    print(f"  long in={r['in']} ttft={r['ttft']}s peak_sys_used={m.peak:.1f}GB", flush=True)


if __name__ == "__main__":
    what = sys.argv[1]
    if what == "decode":
        rows = decode(*(sys.argv[2:3] or []))
        json.dump(rows, open(f"/tmp/omlx-bench/decode-{sys.argv[-1]}.json", "w"), ensure_ascii=False, indent=1)
    elif what == "prefill":
        prefill()
    elif what == "turns":
        warm_turns(sys.argv[2])
    elif what == "warm":
        warm(sys.argv[2])
    elif what == "long":
        longctx(int(sys.argv[2]) if len(sys.argv) > 2 else 250000)
