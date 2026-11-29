#!/usr/bin/env bash
# hook-events: UserPromptSubmit PreToolUse:Skill
# gate-similar: session-number-title.sh 同样挂 UserPromptSubmit、读会话登记，但它改会话标题；这一道在终止时把登记挪走、醒来时挪回
# gate-similar: message-target-guard.sh 同样读会话登记，但它挂 PreToolUse:SendMessage、只判不改；PreToolUse 上没有别的钩子挂 Skill
# admission: always Claude Code 在每次提交提示与调技能之前调它，终止与醒来要当场做
# run-condition: command python3
# Claude Code 的 UserPromptSubmit 与 PreToolUse（Skill）钩子：终止（skills/halt/SKILL.md）时把这个会话的登记从
#   $CLAUDE_CONFIG_DIR/sessions 挪走，别的会话的 ListAgents 就列不出它；用户直接输入时挪回。
#
# 写法全在 scripts/halt-registration.py（它不是门禁阶段，只给这个钩子用），这里只转交钩子的 JSON，自证也由它做。
# 退出码：做了或不用做 0；输入不对、找不到登记、读写失败 1（不拦，stderr 留一行原因）；准入与运行条件不满足 78。
# 从不退 2：PreToolUse 上退 2 会挡掉终止技能，UserPromptSubmit 上退 2 会挡掉用户的提示。
#
# 怎么注册：项目 .claude/settings.json 的 hooks 里加两项；已经挂着别的钩子的，追加进同一个 hooks 列表：
#   "UserPromptSubmit": [{"hooks": [{"type": "command", "command": "bash \"$CLAUDE_PROJECT_DIR\"/.claude/singlefs-ai-sop/scripts/claude-hooks/halt-registration.sh"}]}]
#   "PreToolUse":       [{"matcher": "Skill", "hooks": [{"type": "command", "command": "bash \"$CLAUDE_PROJECT_DIR\"/.claude/singlefs-ai-sop/scripts/claude-hooks/halt-registration.sh"}]}]
#
#   halt-registration.sh             从 stdin 读钩子的 JSON
#   halt-registration.sh --selftest  转给 halt-registration.py --selftest：整条钩子路径、弄坏开关
HOOK_DIRECTORY="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$HOOK_DIRECTORY/../lib.sh"
preflight "${BASH_SOURCE[0]}" "$@"; set -- ${PREFLIGHT_ARGUMENTS[@]+"${PREFLIGHT_ARGUMENTS[@]}"}
JUDGE_SCRIPT="$(cd "$HOOK_DIRECTORY/.." && pwd)/halt-registration.py"

if [[ "${1:-}" == "--selftest" ]]; then
  exec python3 "$JUDGE_SCRIPT" --selftest
fi
exec python3 "$JUDGE_SCRIPT" --hook
