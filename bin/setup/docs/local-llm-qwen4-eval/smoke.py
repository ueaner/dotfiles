import json, os, sys, time, urllib.request
K = json.load(open(os.path.expanduser("~/.omlx/settings.json")))["auth"]["api_key"]
def post(body):
    req = urllib.request.Request("http://127.0.0.1:8000/v1/messages", json.dumps(body).encode(),
        {"content-type": "application/json", "x-api-key": K, "anthropic-version": "2023-06-01"})
    t = time.time(); r = json.load(urllib.request.urlopen(req, timeout=600)); return r, time.time() - t
q = [{"role": "user", "content": "一个 bash 函数如何判断变量是否已定义（包括定义为空字符串）？一句话加一行代码回答。"}]
for m in ["qwen4:fast", "qwen4:high", "qwen4:xhigh"]:
    r, dt = post({"model": m, "max_tokens": 4096, "messages": q})
    kinds = [c["type"] for c in r["content"]]
    th = sum(len(c.get("thinking", "")) for c in r["content"] if c["type"] == "thinking")
    txt = "".join(c.get("text", "") for c in r["content"] if c["type"] == "text")
    u = r["usage"]
    print(f"{m:12} {dt:5.1f}s blocks={kinds} thinking_chars={th} out_tok={u['output_tokens']} tok/s={u['output_tokens']/dt:.1f}")
    print("   ", txt.strip().replace("\n", " ")[:160])
tools = [{"name": "read_file", "description": "Read a file", "input_schema": {"type": "object",
          "properties": {"path": {"type": "string"}}, "required": ["path"]}}]
r, dt = post({"model": "qwen4:high", "max_tokens": 2048, "tools": tools,
              "messages": [{"role": "user", "content": "读取 /etc/hosts 的内容"}]})
tu = [c for c in r["content"] if c["type"] == "tool_use"]
print(f"tool  {dt:.1f}s stop={r['stop_reason']} tool_use={json.dumps(tu, ensure_ascii=False)}")
