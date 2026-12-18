#!/usr/bin/env bash
# hook-events: PreToolUse
# admission: always Claude Code 在每一次 Bash 工具调用之前调它，每条命令都要现判
# run-condition: command python3
# Claude Code 的 PreToolUse 钩子（Bash 工具）：命令里有按模式找进程的写法（pgrep 或 pkill 带 -f / --full，或 killall），执行前拒绝；
#   管道末段是只转输出的命令（tail、head、sed 这类）、后面又接 && / ||，或者 `;`、换行之后读 `$?` 拿它的退出码下判断的，也在执行前拒绝
#   （rules/command-safety.md「管道里的退出码不是你想要的那个」；判据是 pattern-process.py 的 PIPE_INTO_RELAY_FILTER，引号里的内容不看、只留 `$?`）。
#
# 规则：rules/command-safety.md「`pkill -f` / `killall` 一律禁用」。scripts/shell-lint.sh 的 S2、S3 只扫脚本文件，
#   会话里手敲的命令归这个钩子；拿 pgrep -f 当等待条件的循环不报错、只是一直空转，所以在执行之前拒绝。
#
# 判法在 scripts/pattern-process.py，这里只把钩子的 JSON 转给它、带自证；项目把几个钩子并成一个入口时，直接 import 它（用法见它的文件头）。
# 判据在哪：scripts/lib.sh 的 PATTERN_KILL_RE、PATTERN_PGREP_RE，与 shell-lint 的 S2、S3 是同一份（pattern-process.py 读 lib.sh 的那几行）；
#   只认命令位置（lib.sh 的 CMD_POS），写在 grep 参数、echo 字符串里当数据的不判。
# 判哪些文本（从钩子 JSON 的 tool_input.command 里取出来，逐行判）：
#   - 命令文本本身；
#   - 喂给 bash / sh / dash / zsh / ksh 的 heredoc 正文（它是代码），包括经管道进 shell 的（cat <<'EOF' | bash）；
#     喂给别的命令的正文（cat > 文件 <<'EOF'、python3 - <<'EOF'）是数据，去掉不判；找不到收尾行的不当 heredoc；
#   - bash / sh / dash / zsh / ksh 的 -c 字符串参数（-lc、-ec 这类合并写法也算）与 <<< 字符串，当成额外几行代码；
#   以 # 开头的注释行跳过。
# 退出码：命中 2（Claude Code 拦下这条命令，把 stderr 交给模型）；没命中、或输入里没有命令 0；
#   判不了 1：输入不是 JSON 对象、判法 pattern-process.py 自己出错、lib.sh 里的判据读不出或编译不了、lib.sh 找不到 gawk；
#   准入与运行条件不满足（缺 python3）78。
#   1 与 78 都是「没判」：Claude Code 照常执行命令（只有 2 才拦），stderr 留一行「这条命令没判」与原因，只在详细模式里给人看。
#
# 弄坏开关 PATTERN_PROCESS_GUARD_BREAK（只给自证用，其余时候不设）：
#   no-coproc       命令位置不认 coproc；样本 coprocpgrep 判错，--selftest 红
#   quiet-unjudged  判据编译不了时一声不响地放行、判法自己出错时照报「不是 JSON 对象」；
#                   scripts/selftest.sh 里 pattern-process-guard 判不了的那两格红
#   no-pipe-exit    不判管道退出码；样本 pipetailrc 判错，--selftest 红
#
# 怎么注册：在项目的 .claude/settings.json 里给 hooks.PreToolUse 加一项
#   {"matcher": "Bash", "hooks": [{"type": "command", "command": "bash \"$CLAUDE_PROJECT_DIR\"/.claude/singlefs-ai-sop/scripts/claude-hooks/pattern-process-guard.sh"}]}
# 没注册的会话里，这一条仍然只靠 rules/command-safety.md 的文字。
# 手喂一条看效果： printf '%s' '{"tool_name":"Bash","tool_input":{"command":"…"}}' | bash 本文件
#
# 管不到的（实测；判别力样本在 scripts/fixtures/pattern-process-guard/）：
#   漏判——包装命令带不是选项也不是数的值的（sudo -u 用户 pkill …、timeout -s KILL 5 …）、watch '…'、ssh 主机 '…' 后面跟着的那条命令；pkill 与 -f 之间夹着带汉字的词；
#         eval 带引号的参数（eval 后面不带引号的判得到）；变量里拼出来的命令；
#         先写进脚本文件再执行的：cat > x.sh <<'EOF' 的正文按数据去掉，之后的 bash x.sh 这一步看不到文件内容
#         （脚本文件归 shell-lint 管，前提是它在 shell-lint 的扫描范围里）。
#   误拒——引号里当数据写、而前面恰好是 ( | ; ! { } 或反引号的：grep -E "x|pgrep -f"、git commit -m "修好 (pgrep -f 那处)"；
#         -c 字符串里当数据写的同类形态也一样。要把这几个字当数据写进文件，放进喂给 cat 的 heredoc 正文。
#   判不准——heredoc 所在的那一行按标点切出它属于哪条命令，不管引号：引号里的 ; | ( 会切错，切错时按「不进 shell」算；
#         同一行开了几个 heredoc 的，按次序各找各的收尾行。
HOOK_DIRECTORY="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# 每一条 Bash 都要过这里：判的那一支只 source preflight.sh 与 claude-hook-lib.sh（lib.sh 要查 gawk、定义一批函数，判的时候用不上），弄坏开关的值不认与自证时再 source lib.sh
source "$HOOK_DIRECTORY/../preflight.sh"
source "$HOOK_DIRECTORY/../claude-hook-lib.sh"
preflight "${BASH_SOURCE[0]}" "$@"; set -- ${PREFLIGHT_ARGUMENTS[@]+"${PREFLIGHT_ARGUMENTS[@]}"}
JUDGE_SCRIPT="$(cd "$HOOK_DIRECTORY/.." && pwd)/pattern-process.py"
case "${PATTERN_PROCESS_GUARD_BREAK:-}" in
  ""|quiet-unjudged|no-coproc|no-pipe-exit) ;;
  *) source "$HOOK_DIRECTORY/../lib.sh"; die "PATTERN_PROCESS_GUARD_BREAK 的值不认：${PATTERN_PROCESS_GUARD_BREAK}" "只认 no-coproc、quiet-unjudged、no-pipe-exit；不是在自证里弄坏判据的话，不要设这个变量。" ;;
esac

if [[ "${1:-}" == "--selftest" ]]; then
  source "$HOOK_DIRECTORY/../lib.sh"
  fixtures_directory="$(cd "$HOOK_DIRECTORY/../fixtures/pattern-process-guard" 2>/dev/null && pwd)"
  [[ -d "$fixtures_directory" ]] || die "找不到样本目录：$HOOK_DIRECTORY/../fixtures/pattern-process-guard" \
    "自证依赖样本目录；确认样本在场再跑。"
  failed_cases=()
  checked_count=0
  for case_directory in "$fixtures_directory"/*/; do
    [[ -d "$case_directory" ]] || continue
    checked_count=$((checked_count + 1))
    case_name="$(basename "$case_directory")"
    expected_exit=""
    expected_wants=()
    if [[ ! -f "$case_directory/expect" ]]; then
      failed_cases+=("$case_name: 缺 expect 文件，不知道该判几")
      continue
    fi
    while IFS= read -r expect_line || [[ -n "$expect_line" ]]; do
      case "$expect_line" in
        exit=*) expected_exit="${expect_line#exit=}" ;;
        want=*) expected_wants+=("${expect_line#want=}") ;;
      esac
    done < "$case_directory/expect"
    if [[ ! "$expected_exit" =~ ^[0-9]+$ ]]; then
      failed_cases+=("$case_name: expect 里的 exit= 不是数：「$expected_exit」")
      continue
    fi
    actual_exit=0
    case_output="$(bash "${BASH_SOURCE[0]}" < "$case_directory/input.json" 2>&1)" || actual_exit=$?
    if [[ "$actual_exit" -ne "$expected_exit" ]]; then
      failed_cases+=("$case_name: 期望退出码 $expected_exit，实际 $actual_exit")
      continue
    fi
    for want_text in ${expected_wants[@]+"${expected_wants[@]}"}; do
      if ! grep -Fq "$want_text" <<<"$case_output"; then
        failed_cases+=("$case_name: 输出中未出现期望片段「$want_text」")
      fi
    done
  done
  if ((${#failed_cases[@]} > 0)); then
    bad "pattern-process-guard 自证失败（${#failed_cases[@]} 处）："
    for failed_case in "${failed_cases[@]}"; do
      say "        $failed_case"
    done
    howto "看上面失败的情形，修好再跑；钩子自己的自证过不了，这道闸就不能信。"
    exit 1
  fi
  ok "pattern-process-guard 自证：$checked_count 种情形判得都对"
  exit 0
fi

require_hook_judge_script "$JUDGE_SCRIPT"
judge_exit_code=0
python3 "$JUDGE_SCRIPT" --hook || judge_exit_code=$?
case "$judge_exit_code" in
  0|2|78) exit "$judge_exit_code" ;;
  4) exit 1 ;;   # 判法自己判不了，原因它已经写进 stderr
esac
if [[ "${PATTERN_PROCESS_GUARD_BREAK:-}" == quiet-unjudged ]]; then
  printf '%s\n' "! pattern-process-guard：钩子输入不是 JSON 对象，这条命令没判（照常执行）。" \
    "  看一眼 .claude/settings.json 里这个钩子是不是挂在 PreToolUse 的 Bash 上。" >&2
  exit 1
fi
printf '%s\n' "! pattern-process-guard：判法 $JUDGE_SCRIPT 自己出错了（python 退出码 $judge_exit_code），这条命令没判（照常执行）。" \
  "  它的报错在上面；手喂同一份输入复现： printf '%s' '<钩子 JSON>' | bash $HOOK_DIRECTORY/pattern-process-guard.sh" >&2
exit 1
