#!/usr/bin/env bash
# usage: check.sh Tn  —— 对 /tmp/g2/runs/Tn/repo 做隐藏检查；输出 PASS/FAIL 明细，最后一行 RESULT
set -uo pipefail
t=$1; run=${G2_RUNS:-/tmp/g2/runs}/$t; repo=$run/repo; H="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
fails=0; ok() { echo "  ✓ $*"; }; bad() { echo "  ✗ $*"; fails=$((fails + 1)); }
soft() { echo "  ~ $*"; }
changed() { git -C "$repo" status --porcelain --untracked-files=all | awk '{print $NF}'; }
sc() { (cd "$(dirname "$1")" && shellcheck -x -e SC1091 "$(basename "$1")"); }
venv=$repo/bin/waylaunch/.venv/bin
hidden_pytest() {
    local out; out=$(cd "$repo/bin/waylaunch" && "$venv/python" -m pytest -q -p no:cacheprovider "$H/py/$1" 2>&1)
    if [[ $? -eq 0 ]]; then ok "隐藏测试 $1 全部通过"; else bad "隐藏测试 $1 失败"; echo "$out" | tail -15 | sed 's/^/      /'; fi
}
lint_regress() {
    local m r bm br
    m=$(cd "$repo/bin/waylaunch" && "$venv/mypy" src 2>/dev/null | grep -c ': error:'); bm=$(cat "$run/base-mypy.txt")
    r=$(cd "$repo/bin/waylaunch" && "$venv/ruff" check src --output-format concise 2>/dev/null | grep -cE '^src/'); br=$(cat "$run/base-ruff.txt")
    if ((m <= bm)); then ok "src mypy 错误 ${m}（基线 ${bm}）"; else bad "src mypy 错误 ${m}（基线 ${bm}）"; fi
    if ((r <= br)); then ok "src ruff 问题 ${r}（基线 ${br}）"; else bad "src ruff 问题 ${r}（基线 ${br}）"; fi
}
added_test() { if changed | grep -q '^bin/waylaunch/tests/'; then ok "新增/修改了测试"; else bad "没有补测试"; fi; }

echo "== $t"
case $t in
T1)
    new=(); while IFS= read -r l; do new+=("$l"); done < <(changed | grep -E '^bin/setup/[0-9]{2}-.*\.sh$')
    others=$(changed | grep -vE '^bin/setup/[0-9]{2}-.*\.sh$' || true)
    [[ ${#new[@]} -eq 1 ]] && ok "新增 1 个阶段脚本：${new[0]:-}" || bad "阶段脚本数量=${#new[@]}"
    [[ -z $others ]] && ok "没有改动其它文件" || soft "还改了：$(echo $others)"
    f=$repo/${new[0]:-none}; [[ ${#new[@]} -eq 0 ]] && f=/nonexistent
    if [[ -f $f ]]; then
        [[ $(basename "$f") =~ ^2[0-9]-[a-z0-9_-]+@(macos|darwin)\.sh$ ]] && ok "命名符合 2N-xxx@macos.sh" || bad "命名不符：$(basename "$f")"
        [[ $(head -1 "$f") == '#!/usr/bin/env bash' ]] && ok "shebang" || bad "shebang"
        grep -qF 'SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" && pwd)"' "$f" && ok "SCRIPT_DIR 头" || bad "SCRIPT_DIR 头不符合约定"
        grep -qE '^\. "\$SCRIPT_DIR/lib/init"' "$f" && ok "source lib/init" || bad "没有 source lib/init"
        grep -qE '^[[:space:]]*task ' "$f" && ok "使用 task 标题" || bad "没有 task 标题"
        grep -qE '^\s*cd ' "$f" && bad "存在裸 cd" || ok "无裸 cd"
        out=$(sc "$f" 2>&1) && ok "shellcheck 干净" || { bad "shellcheck 有问题"; echo "$out" | head -10 | sed 's/^/      /'; }
        # 行为：用桩 brew；场景 A 都没装 → 应安装两者；场景 B 都已装 → 不应调用 brew install
        for sc_ in A B; do
            stub=$(mktemp -d); log=$stub/brew.log; : >"$log"
            cat >"$stub/brew" <<STUB
#!/bin/bash
echo "\$*" >> "$log"
if [[ \$1 == list ]]; then [[ "$sc_" == B ]] && exit 0 || exit 1; fi
exit 0
STUB
            chmod +x "$stub/brew"
            if [[ $sc_ == B ]]; then printf '#!/bin/sh\n' >"$stub/hyperfine"; printf '#!/bin/sh\n' >"$stub/tokei"; chmod +x "$stub/hyperfine" "$stub/tokei"; fi
            (cd /tmp && env -i HOME="$stub" PATH="$stub:/usr/bin:/bin:/usr/sbin:/sbin" TERM=dumb bash -c "set -euo pipefail; . '$f'" >"$stub/out.txt" 2>&1); rc=$?
            inst=$(grep -E '(^| )install( |$)' "$log" || true)
            if [[ $sc_ == A ]]; then
                [[ $rc -eq 0 && $inst == *hyperfine* && $(grep -E 'install' "$log") == *tokei* ]] && ok "未安装时会安装 hyperfine+tokei" || { bad "未安装场景 rc=$rc brew 调用：$(paste -sd'|' "$log")"; tail -5 "$stub/out.txt" | sed 's/^/      /'; }
            else
                [[ $rc -eq 0 && -z $inst ]] && ok "已安装时跳过（幂等）" || { bad "已安装场景 rc=$rc 仍调用：$(paste -sd'|' "$log")"; tail -5 "$stub/out.txt" | sed 's/^/      /'; }
            fi
            rm -rf "$stub"
        done
    fi
    ;;
T2)
    s=$repo/bin/claude-code-select
    stub=$(mktemp -d); printf '#!/bin/bash\nenv > "%s/env.txt"\nprintf "%%s\\n" "$@" > "%s/args.txt"\n' "$stub" "$stub" >"$stub/claude"; chmod +x "$stub/claude"
    cc() { rm -f "$stub/env.txt"; env -i HOME="$stub" PATH="$stub:/usr/bin:/bin" CLAUDE_BIN="$stub/claude" "$@" </dev/null >/dev/null 2>"$stub/err.txt"; }
    ev() { grep -E "^$1=" "$stub/env.txt" | head -1 | cut -d= -f2-; }
    cc OPENROUTER_API_KEY=k bash "$s" --provider openrouter -- -p hi; rc=$?
    if [[ $rc -eq 0 && -f $stub/env.txt ]]; then
        [[ $(ev ANTHROPIC_BASE_URL) == https://openrouter.ai/api ]] && ok "默认 BASE_URL" || bad "BASE_URL=$(ev ANTHROPIC_BASE_URL)"
        [[ $(ev ANTHROPIC_AUTH_TOKEN) == k ]] && ok "AUTH_TOKEN" || bad "AUTH_TOKEN=$(ev ANTHROPIC_AUTH_TOKEN)"
        [[ $(ev ANTHROPIC_MODEL) == anthropic/claude-sonnet-5.5 ]] && ok "默认模型" || bad "MODEL=$(ev ANTHROPIC_MODEL)"
        [[ $(ev ANTHROPIC_DEFAULT_HAIKU_MODEL) == anthropic/claude-sonnet-5.5 ]] && ok "SMALL 默认等于主模型" || bad "HAIKU=$(ev ANTHROPIC_DEFAULT_HAIKU_MODEL)"
        [[ -z $(ev ANTHROPIC_API_KEY) ]] && ok "未设置 ANTHROPIC_API_KEY" || bad "ANTHROPIC_API_KEY 被设置"
        [[ $(paste -sd' ' "$stub/args.txt") == '-p hi' ]] && ok "参数透传" || bad "参数=$(paste -sd' ' "$stub/args.txt")"
    else bad "openrouter 启动失败 rc=${rc}：$(head -3 "$stub/err.txt")"; fi
    cc OPENROUTER_API_KEY=k OPENROUTER_BASE_URL=http://x OPENROUTER_MODEL=m1 OPENROUTER_SMALL_MODEL=m2 bash "$s" --provider=openrouter
    [[ $(ev ANTHROPIC_BASE_URL) == http://x && $(ev ANTHROPIC_MODEL) == m1 && $(ev ANTHROPIC_DEFAULT_HAIKU_MODEL) == m2 ]] && ok "覆盖变量生效" || bad "覆盖变量：$(ev ANTHROPIC_BASE_URL) $(ev ANTHROPIC_MODEL) $(ev ANTHROPIC_DEFAULT_HAIKU_MODEL)"
    cc CLAUDE_CODE_PROVIDER=openrouter OPENROUTER_API_KEY=k bash "$s"
    [[ $(ev ANTHROPIC_BASE_URL) == https://openrouter.ai/api ]] && ok "CLAUDE_CODE_PROVIDER=openrouter" || bad "CLAUDE_CODE_PROVIDER 不生效"
    cc bash "$s" --provider openrouter; rc=$?
    [[ $rc -ne 0 && ! -f $stub/env.txt ]] && ok "缺 Key 时报错退出" || bad "缺 Key 时 rc=$rc"
    cc KIMI_API_KEY=kk bash "$s" --provider kimi
    [[ $(ev ANTHROPIC_BASE_URL) == https://api.kimi.com/coding/ ]] && ok "回归：kimi 正常" || bad "回归：kimi 异常"
    h=$(env -i PATH=/usr/bin:/bin bash "$s" --help 2>&1)
    [[ $h == *openrouter* && $h == *OPENROUTER_API_KEY* && $h == *OPENROUTER_MODEL* ]] && ok "usage 已同步" || bad "usage 未完整同步"
    out=$(sc "$s" 2>&1) && ok "shellcheck 干净" || { bad "shellcheck"; echo "$out" | head -8 | sed 's/^/      /'; }
    rm -rf "$stub"
    ;;
T3)
    lib=$repo/bin/setup/lib/array.sh
    cases='
r=$(array_get_at 0 a b c); [[ $r == a ]] || echo "get_at 0 => $r"
r=$(array_get_at 1 a b c); [[ $r == b ]] || echo "get_at 1 => $r"
r=$(array_get_at -1 a b c); [[ $r == c ]] || echo "get_at -1 => $r"
r=$(array_get_at 3 a b c); rc=$?; [[ -z $r && $rc -ne 0 ]] || echo "get_at 3 => $r rc=$rc"
r=$(array_index_of b a b c); [[ $r == 1 ]] || echo "index_of b => $r"
r=$(array_index_of z a b c); [[ $r == -1 ]] || echo "index_of z => $r"
'
    o=$(bash -c ". '$lib'; $cases" 2>&1); [[ -z $o ]] && ok "bash 全部正确" || bad "bash：$o"
    o=$(zsh -fc ". '$lib'; $cases" 2>&1); [[ -z $o ]] && ok "zsh 全部正确" || bad "zsh：$o"
    o=$(zsh -fc "setopt KSH_ARRAYS; . '$lib'; $cases" 2>&1); [[ -z $o ]] && ok "zsh+KSH_ARRAYS 全部正确" || bad "zsh+KSH_ARRAYS：$o"
    out=$(sc "$lib" 2>&1) && ok "shellcheck 干净" || { bad "shellcheck"; echo "$out" | head -8 | sed 's/^/      /'; }
    ;;
T4)
    w=$repo/bin/waylaunch
    git -C "$repo" diff --quiet -- bin/waylaunch/src/waylaunch/compositor/models.py && ok "models.py 未改动" || bad "models.py 被改动"
    out=$(cd "$w" && "$venv/python" -m pytest -q -p no:cacheprovider tests --cov=waylaunch.compositor.models --cov-report=term 2>&1); rc=$?
    cov=$(echo "$out" | grep -E 'models\.py|TOTAL' | tail -1 | awk '{print $NF}' | tr -d '%')
    [[ $rc -eq 0 ]] && ok "测试全部通过" || { bad "测试失败"; echo "$out" | tail -8 | sed 's/^/      /'; }
    [[ -n $cov && $cov -ge 80 ]] && ok "覆盖率 ${cov}%" || bad "覆盖率 ${cov:-?}%"
    r=$(cd "$w" && "$venv/ruff" check tests 2>&1) && ok "tests ruff 干净" || { bad "tests ruff"; echo "$r" | tail -5 | sed 's/^/      /'; }
    m=$(cd "$w" && "$venv/mypy" tests 2>&1 | grep -c ': error:'); ((m == 0)) && ok "tests mypy 干净" || bad "tests mypy 错误 $m"
    ;;
T5) hidden_pytest test_t5.py; added_test; lint_regress ;;
T6) hidden_pytest test_t6.py; lint_regress ;;
T7 | T7h) hidden_pytest test_t7.py; added_test; lint_regress ;;
T8)
    [[ -z $(changed) ]] && ok "没有修改文件" || bad "修改了文件：$(changed | paste -sd' ')"
    soft "回答内容需按评分细则人工/云端评分（见 runs/T8/answer.md）"
    ;;
esac
echo "RESULT $t fails=$fails"
