#!/usr/bin/env bash
# Claude Code 钩子共用的：读钩子的输入（gate-reuse-check.sh 与 handback-scratch-check.sh 都用）、「同一份红不连拦两次」（gate-reuse-check.sh 用），
# 与把钩子的 JSON 转交给 scripts/ 下的判定脚本（只转交 JSON 的那几个外壳用）。
# claude-hooks/ 下的钩子 source 它；只定义函数，不改 shell 选项。
# 抽成一份：各写一份的话，钩子输入一变，一边跟上了、另一边还按旧字段读。
#
#   claude_hook_fields < 钩子 JSON
#       一行一样打印八样：hook_event_name、stop_hook_active（true / false）、agent_transcript_path、transcript_path、cwd、
#       session_id、agent_id、tool_name。session_id 与 agent_id 只留 [A-Za-z0-9_-]，空的记成 no-session / main（拿来拼路径与状态文件名）。
#       子 agent 里触发的 PreToolUse 带 agent_id，而 transcript_path 是主 agent 那一份；SubagentStop 另带 agent_transcript_path。
#       输入不是 JSON 对象时退出码 3，一行都不打。
#   stop_hook_already_shown <状态文件> <stop_hook_active> <判定输出>
#       被收工钩子拦回来之后的续跑（stop_hook_active 为 true）、而判定输出与上一次拦下时一字不差：返回 0，调用方放行
#       （agent 已经看过这一份，再拦只会原地打转）。其余情形把指纹记进状态文件、返回 1，调用方拦下。
#   require_hook_judge_script <判定脚本的路径>
#       钩子外壳把 JSON 转给判定脚本之前调：判定脚本不在就退 1（这一次没判，Claude Code 照常放行）。
#       不先判的话 python3 打不开文件自己退 2，Claude Code 把 2 当成拦下：副本只拷到一半时，挂在每一次工具调用上的钩子会把调用全拒掉。
#   exec_hook_judge <scripts/ 下的判定脚本文件名> [--selftest]
#       钩子外壳（scripts/claude-hooks/ 下只转交 JSON 的那几份）把判定整个交给 scripts/ 下的一份 python：
#       带 --selftest 转给它的 --selftest，否则从 stdin 读钩子的 JSON 转给它的 --hook。外壳自己先调 preflight，再调这一行。
#
# 判的时候不要 gawk：外壳只 source preflight.sh 与这一份，不 source lib.sh（lib.sh 一 source 就查 gawk，没有 gawk 时钩子退 1、什么都不判）。
# 这两个函数不放 preflight.sh：项目自己的脚本都 source preflight.sh，判定脚本的路径由调用处的文件名拼出，放那里会让项目算键时把它整份算成折不出的路径。

IFS= read -r -d '' CLAUDE_HOOK_FIELDS_PROGRAM <<'PY' || true
import json, re, sys
try:
    hook_input = json.load(sys.stdin)
except ValueError:
    sys.exit(3)
if not isinstance(hook_input, dict):
    sys.exit(3)
def text(key):
    value = hook_input.get(key)
    return value.replace('\n', ' ') if isinstance(value, str) else ''
print(text('hook_event_name'))
print('true' if hook_input.get('stop_hook_active') is True else 'false')
print(text('agent_transcript_path'))
print(text('transcript_path'))
print(text('cwd'))
print(re.sub(r'[^A-Za-z0-9_-]', '_', text('session_id')) or 'no-session')
print(re.sub(r'[^A-Za-z0-9_-]', '_', text('agent_id')) or 'main')
print(text('tool_name'))
PY

claude_hook_fields() {
  python3 -c "$CLAUDE_HOOK_FIELDS_PROGRAM"
}

stop_hook_already_shown() { # stop_hook_already_shown <状态文件> <stop_hook_active> <判定输出> → 0 放行、1 拦下
  local state_file="$1" stop_hook_active="$2" judgement="$3" fingerprint
  fingerprint="$(printf '%s' "$judgement" | sha256sum | cut -d' ' -f1)"
  if [[ "$stop_hook_active" == true && -f "$state_file" && "$(cat "$state_file" 2>/dev/null)" == "$fingerprint" ]]; then
    return 0
  fi
  mkdir -p "$(dirname "$state_file")" 2>/dev/null && printf '%s\n' "$fingerprint" > "$state_file" 2>/dev/null
  return 1
}

require_hook_judge_script() { # require_hook_judge_script <判定脚本的路径>
  if [[ -f "$1" ]]; then return 0; fi
  printf '  ✗ 判定脚本 %s 不在，这一次没判，照常放行\n' "$1" >&2
  printf '     → 怎么办： 规范副本没拷全：照 README 重新同步一份副本，再跑 bash <这个钩子> --selftest 看它转绿\n' >&2
  exit 1
}

exec_hook_judge() { # exec_hook_judge <scripts/ 下的判定脚本文件名> [--selftest]
  local judge_script
  judge_script="$(cd "$(dirname "${BASH_SOURCE[1]}")/.." && pwd)/$1"
  require_hook_judge_script "$judge_script"
  if [[ "${2:-}" == "--selftest" ]]; then exec python3 "$judge_script" --selftest; fi
  exec python3 "$judge_script" --hook
}
