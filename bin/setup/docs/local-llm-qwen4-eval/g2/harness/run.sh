#!/usr/bin/env bash
# usage: run.sh T1 [T2 ...]  —— 准备、让本地模型作答（沙箱）、隐藏检查
set -uo pipefail
H="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
G2_HIDDEN="$(cd "$H/../hidden" && pwd)"
. "$H/tasks.sh"
for t in "$@"; do
    run=${G2_RUNS:-/tmp/g2/runs}/$t
    "$H/prepare.sh" "$t" >/dev/null 2>&1 || { echo "prepare $t failed"; continue; }
    repo=$run/repo
    pv="prompt_$t"; prompt=${!pv:-$t}
    S=$(python3 -I -c 'import json,sys; r=sys.argv[1]; print(json.dumps({
      "useAutoModeDuringPlan": False,
      "env": {"CLAUDE_CODE_SUBAGENT_MODEL": sys.argv[2], "CLAUDE_CODE_AUTO_COMPACT_WINDOW": "163840",
              "UV_OFFLINE": "1", "UV_CACHE_DIR": r + "/.uvcache"},
      "sandbox": {"enabled": True, "autoAllowBashIfSandboxed": True, "allowUnsandboxedCommands": False},
      "permissions": {"deny": ["Read(/" + sys.argv[3] + "/**)", "Edit(/" + sys.argv[3] + "/**)", "Read(/" + sys.argv[4] + "/**)"]}}))' "$repo" "${G2_MODEL:-qwen4:high}" "$G2_HIDDEN" "$H")
    start=$(date +%s)
    (cd "$repo" && timeout 600 "$HOME/.omlx/bin/omlx" launch claude --model "${G2_MODEL:-qwen4:high}" --haiku qwen4:fast -- \
        -p "$prompt" --output-format json --exclude-dynamic-system-prompt-sections \
        --permission-mode acceptEdits --settings "$S" >"$run/out.json" 2>"$run/err.txt")
    rc=$?; dur=$(($(date +%s) - start))
    python3 -I - "$run" "$rc" "$dur" <<'PY'
import json, sys, pathlib
run, rc, dur = pathlib.Path(sys.argv[1]), sys.argv[2], sys.argv[3]
try:
    d = json.loads((run / "out.json").read_text())
except Exception:
    d = {}
(run / "answer.md").write_text(d.get("result", "") or "")
u = d.get("usage", {})
meta = {"rc": int(rc), "dur_s": int(dur), "turns": d.get("num_turns"), "is_error": d.get("is_error"),
        "out_tokens": u.get("output_tokens"), "models": list(d.get("modelUsage", {}).keys())}
(run / "meta.json").write_text(json.dumps(meta, ensure_ascii=False))
print(json.dumps(meta, ensure_ascii=False))
PY
    "$G2_HIDDEN/check.sh" "$t" >"$run/check.txt" 2>&1
    tail -1 "$run/check.txt"
done
