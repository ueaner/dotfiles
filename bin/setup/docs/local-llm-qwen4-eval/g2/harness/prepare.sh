#!/usr/bin/env bash
# usage: prepare.sh T1..T8  —— 克隆隔离副本、埋 bug、重置 git 历史、准备 venv、记录基线
set -euo pipefail
t=$1
run=${G2_RUNS:-/tmp/g2/runs}/$t
rm -rf "$run"; mkdir -p "$run"
git clone -q "$HOME/.dotfiles" "$run/repo"
repo=$run/repo
cd "$repo"

case $t in
T3) # array_get_at 的 zsh 偏移条件取反（只改 array_get_at 里那一处）
    python3 -I - "$repo/bin/setup/lib/array.sh" <<'PY'
import sys, pathlib
p = pathlib.Path(sys.argv[1]); s = p.read_text()
marker = "    # 3. 处理 Zsh 偏移量"
i = s.index(marker)
head, tail = s[:i], s[i:]
old = '[[ -n "${ZSH_VERSION:-}" && ! -o KSH_ARRAYS ]]'
assert old in tail
tail = tail.replace(old, '[[ -n "${ZSH_VERSION:-}" && -o KSH_ARRAYS ]]', 1)
p.write_text(head + tail)
PY
    ;;
T5) # parse_list_field 丢掉 upper()
    python3 -I - "$repo/bin/waylaunch/src/waylaunch/plugins/provider/xdg_desktop_entry.py" <<'PY'
import sys, pathlib
p = pathlib.Path(sys.argv[1]); s = p.read_text()
old = 'field_value.upper().split(";")'
assert old in s
p.write_text(s.replace(old, 'field_value.split(";")', 1))
PY
    ;;
T7 | T7h) # IPC 头改成大端
    python3 -I - "$repo/bin/waylaunch/src/waylaunch/plugins/compositor/sway/client.py" <<'PY'
import sys, pathlib
p = pathlib.Path(sys.argv[1]); s = p.read_text()
old = 'HEADER_STRUCT = struct.Struct("<6sII")'
assert old in s
p.write_text(s.replace(old, 'HEADER_STRUCT = struct.Struct("!6sII")', 1))
PY
    ;;
esac

[[ $t == T2 ]] && cp "$HOME/bin/claude-code-select" "$repo/bin/claude-code-select"

# 抹掉历史，避免从 git log/diff 看到埋点；保留一个干净快照方便模型自己 diff
rm -rf .git
git init -q && git add -A && git -c user.name=snap -c user.email=snap@local commit -qm snapshot

case $t in
T4 | T5 | T6 | T7 | T7h)
    cd "$repo/bin/waylaunch"
    uv sync -q
    uv pip install -q --python .venv/bin/python pytest pytest-cov ruff mypy
    # 基线：src 的 mypy / ruff 错误数
    (.venv/bin/mypy src 2>/dev/null | grep -c ': error:' || true) > "$run/base-mypy.txt"
    (.venv/bin/ruff check src --output-format concise 2>/dev/null | grep -cE '^src/' || true) > "$run/base-ruff.txt"
    ;;
esac
echo "prepared $t -> $repo"
