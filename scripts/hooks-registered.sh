#!/usr/bin/env bash
# gate-similar: stage-selftest.sh 它拿 fixtures 下的红绿样本证明 gate.d 的阶段会红；钩子的证据是在 settings.json 里注册着、带 --selftest 自证，输入与协议都不同
# admission: always 判的是此刻 settings.json 的注册与钩子的自证，两边随时在改
# run-condition: command python3
# 工具层的闸注册着、而且会拒绝。
#
# 钩子被删掉或改坏时那道闸静默消失，只有门禁会在它消失时说话。
#
# 判据，对项目登记的钩子目录（默认 `.claude/hooks/`）与装进来的 SOP 副本 `scripts/claude-hooks/` 下每个 `*.sh`，
#   与文件名带 `-`、或文件头写了 `# hook-events:` 的 `*.py`（文件名只用下划线、文件头没写 hook-events 的 .py 当被 import 的库，不判）：
#   注册：`.claude/settings.json` 的 hooks.* 里有一条 command 跑的就是它（命令词或解释器后面第一个词；带目录时目录的末几段
#      是它所在的钩子目录：项目的登记目录、副本的 scripts/claude-hooks；见 hook-registrations.py 的「指向」）；
#   自证：它带 `--selftest` 时，自证要通过（自证本身证明这道闸会拒绝；.py 用 python3 起，别的用 bash 起）；
#   事件：它文件头写了 `# hook-events: <事件> …` 时，每个事件都有一条注册指向它；
#      写成 `<事件>:<工具名>` 的，那条注册的 matcher 还要认得这个工具名（空 matcher 与 * 认全部）。
#   会话检查项：项目有 `.claude/session-checks/` 时，交给 session-checks.py --check-items 判每一项的文件头、执行位与 --selftest
#      （rules/communication-discipline.md「会话启动与压缩之后的检测」）；没有这个目录不判，成功那句里写明。
# 由合并入口分派的子判据：文件头写 `# hook-dispatched-by: <入口相对项目根的路径>`，入口文件头写 `# hook-dispatches: <子判据文件名…>`。
#   子判据本身不用注册，三条都成立才算注册着：入口在 settings.json 里注册着；入口的 hook-dispatches 点名了它；
#   它 `# hook-events:` 的每个事件（带工具名的照工具名），入口或它自己有一条注册在认得它的 matcher 上（它自己直接注册的照算）。任一条不成立照「没注册」判红，逐条列出缺的是哪一条。
#   子判据带 `--selftest` 的照跑。
#   装进来的副本里的钩子改不了自己的文件头：项目钩子目录下的入口在 `# hook-dispatches:` 里点名它，入口的注册就并进它的注册，
#   再照注册、事件两条判（它直接注册的那几条照算）。
# 例外：副本里的钩子文件头写了 `# hook-registration: optional <理由>`，项目可以不注册它，
#   成功那句逐个列出没注册的可选钩子；注册了就照自证、事件两条判。项目自己的钩子写这一行不算数：不用就连文件删掉。
# 一个钩子都没有时退 77（本次无对象可判），不报绿。有钩子却没有 settings.json 判红：那等于每一个都没注册。
# 仓根（参数）不存在判红：不判的话 cd 失败、仓根成了空串，去读 /.claude/settings.json。
#
# 用法：
#   hooks-registered.sh [仓根]
#   HOOKS_REGISTERED_SELFTEST_CACHE=<目录>   只给 scripts/selftest.sh 用：钩子的自证按内容哈希缓存，过了的不重跑
#   HOOKS_REGISTERED_BREAK=<项>  只给 scripts/selftest-repository-gates.sh 弄坏判据用：
#     dispatch-unchecked        写了 hook-dispatched-by 的一律算注册着
#     package-dispatch-ignored  项目入口点名副本里的钩子不算数，那个钩子照只看它自己的注册
#     own-registrations-ignored 写了 hook-dispatched-by 的子判据，判事件时只看入口的注册，不算它自己直接注册的
set -uo pipefail
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib.sh"
preflight "${BASH_SOURCE[0]}" "$@"; set -- ${PREFLIGHT_ARGUMENTS[@]+"${PREFLIGHT_ARGUMENTS[@]}"}
set +e
case "${HOOKS_REGISTERED_BREAK:-}" in
  ""|dispatch-unchecked|package-dispatch-ignored|own-registrations-ignored) ;;
  *) die "HOOKS_REGISTERED_BREAK 的值不认：${HOOKS_REGISTERED_BREAK}" "只认 dispatch-unchecked、package-dispatch-ignored、own-registrations-ignored；不是在自证里弄坏判据的话，不要设这个变量。" ;;
esac

PROJECT_ROOT="$(cd "${1:-.}" 2>/dev/null && pwd)"
[[ -n "$PROJECT_ROOT" ]] || die "找不到仓根：${1:-.} 不是一个进得去的目录" "传项目根的路径（不传就用当前目录），确认它在、有权限进去。"
SETTINGS_FILE="$PROJECT_ROOT/.claude/settings.json"
PACKAGE_HOOKS_DIRECTORY="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/claude-hooks"

# run_hook_selftest <钩子文件>：跑它的 --selftest，输出写标准输出，退出码就是自证的退出码。
# HOOKS_REGISTERED_SELFTEST_CACHE 指向一个目录时：同一份钩子内容的自证只跑一次，过了的结果按内容哈希存进去、之后直接回放。
# 只给 scripts/selftest.sh 用（它拿几十个样本反复喂这个脚本，每次都重跑全部钩子的自证要几分钟）；平时不设，每次现跑。失败的不存，下次照样现跑。
run_hook_selftest() {
  local hook_file="$1" cache_key="" raw_output exit_code
  if [[ -n "${HOOKS_REGISTERED_SELFTEST_CACHE:-}" ]]; then
    cache_key="$(sha256sum < "$hook_file")"; cache_key="${cache_key%% *}"
    if [[ -f "$HOOKS_REGISTERED_SELFTEST_CACHE/$cache_key.out" ]]; then cat "$HOOKS_REGISTERED_SELFTEST_CACHE/$cache_key.out"; return 0; fi
  fi
  if [[ "$hook_file" == *.py ]]; then raw_output="$(python3 "$hook_file" --selftest 2>&1)"; exit_code=$?
  else raw_output="$(bash "$hook_file" --selftest 2>&1)"; exit_code=$?; fi
  printf '%s\n' "$raw_output"
  if [[ $exit_code -eq 0 && -n "$cache_key" ]]; then
    mkdir -p "$HOOKS_REGISTERED_SELFTEST_CACHE" && printf '%s\n' "$raw_output" > "$HOOKS_REGISTERED_SELFTEST_CACHE/$cache_key.out.$$" \
      && mv "$HOOKS_REGISTERED_SELFTEST_CACHE/$cache_key.out.$$" "$HOOKS_REGISTERED_SELFTEST_CACHE/$cache_key.out"
  fi
  return "$exit_code"
}
# --prime-selftest-cache：只把本包钩子的自证跑一遍、存进缓存就退出（selftest.sh 开头放后台，让最慢的那几个躲在前面几节后面）。
if [[ "${1:-}" == --prime-selftest-cache ]]; then
  [[ -n "${HOOKS_REGISTERED_SELFTEST_CACHE:-}" ]] || die "--prime-selftest-cache 要配 HOOKS_REGISTERED_SELFTEST_CACHE" "只给 scripts/selftest.sh 用：先设好缓存目录再调。"
  prime_pids=(); prime_count=0
  for prime_hook in "$PACKAGE_HOOKS_DIRECTORY"/*.sh; do
    grep -q -- '--selftest' "$prime_hook" || continue
    run_hook_selftest "$prime_hook" > /dev/null 2>&1 &
    prime_pids+=("$!"); prime_count=$((prime_count+1))
  done
  for prime_pid in ${prime_pids[@]+"${prime_pids[@]}"}; do wait "$prime_pid" || true; done   # shell-lint:exit-collected 失败的不存缓存，正式那一遍会现跑并报红
  ok "预热了 $prime_count 个钩子的自证缓存"
  exit 0
fi
HOOKS_RELATIVE_DIRECTORY="$(project_hooks_dir "$PROJECT_ROOT")" || exit 1
HOOKS_DIRECTORY="$PROJECT_ROOT/$HOOKS_RELATIVE_DIRECTORY"

hook_files=()
for directory in "$HOOKS_DIRECTORY" "$PACKAGE_HOOKS_DIRECTORY"; do
  [[ -d "$directory" ]] || continue
  while IFS= read -r found_hook_file; do
    [[ -n "$found_hook_file" ]] || continue
    # .py 只认文件名带 - 的（import 不进来，只能当入口跑）与文件头写了 hook-events 的：只用下划线的是钩子 import 的库
    if [[ "$found_hook_file" == *.py && "$(basename "$found_hook_file")" != *-* ]] && ! grep -q '^# hook-events:' "$found_hook_file"; then continue; fi
    hook_files+=("$found_hook_file")
  done < <(find "$directory" -maxdepth 1 \( -name '*.sh' -o -name '*.py' \) -type f | sort)
done
((${#hook_files[@]})) || { warn "项目的 $HOOKS_DIRECTORY 与装进来的副本里一个钩子都没有，本阶段无对象可判（这不是通过）"; exit 77; }
if [[ ! -f "$SETTINGS_FILE" ]]; then
  bad "没有 $SETTINGS_FILE，而 $HOOKS_DIRECTORY 与装进来的副本里共有 ${#hook_files[@]} 个钩子：它们一个都没注册"
  howto "建 .claude/settings.json，在 hooks.<事件> 里把它们注册上，写法见各钩子文件头的「怎么注册」：" \
        "{\"hooks\": {\"PreToolUse\": [{\"matcher\": \"Bash\", \"hooks\": [{\"type\": \"command\", \"command\": \"bash \\\"\$CLAUDE_PROJECT_DIR\\\"/$HOOKS_RELATIVE_DIRECTORY/<名>.sh\"}]}]}}" \
        "装进来的副本里的钩子归上游管，不删，只注册。"
  exit 1
fi

# 读 settings.json、认「一条注册命令指向哪个钩子」都只在 hook-registrations.py 一处，gate-overlap.py 也用它。
# 按文件名的边界认：按子串认的话，`guard.sh` 会被认成 `old-guard.sh` 的注册。
REGISTRATIONS_READER="$(dirname "${BASH_SOURCE[0]}")/hook-registrations.py"
if ! all_registrations="$(python3 "$REGISTRATIONS_READER" "$SETTINGS_FILE" 2>&1)"; then
  bad "$SETTINGS_FILE 读不了（不是合法的 JSON，或 hooks 的结构不对）"
  howto "python3 -m json.tool $SETTINGS_FILE 看错在哪，改成合法的 JSON 再跑。" \
        "读不了的时候哪个钩子都算没注册，而问题出在文件本身，不在钩子。"
  exit 1
fi
if [[ -z "$all_registrations" ]]; then
  bad "$SETTINGS_FILE 里一条钩子都没注册，而 $HOOKS_DIRECTORY 与装进来的副本里共有 ${#hook_files[@]} 个"
  howto "在 settings.json 的 hooks.<事件> 里把它们注册回去：" \
        "{\"matcher\": \"Bash\", \"hooks\": [{\"type\": \"command\", \"command\": \"bash \\\"\$CLAUDE_PROJECT_DIR\\\"/$HOOKS_RELATIVE_DIRECTORY/<名>.sh\"}]}" \
        "每个钩子要挂哪几个事件，看它文件头的 # hook-events: 与「怎么注册」。"
  exit 1
fi

hook_events_of() { sed -n 's/^# hook-events:[[:space:]]*//p' "$1" | head -1; }
# 注册命令里那个词带目录时，目录的末几段要是这一串（hook-registrations.py --directory）：副本的钩子是 scripts/claude-hooks，项目的是登记的钩子目录
registration_directory_of() { # registration_directory_of <钩子文件>
  if [[ "$(dirname "$1")" == "$PACKAGE_HOOKS_DIRECTORY" ]]; then printf 'scripts/claude-hooks'; else printf '%s' "$HOOKS_RELATIVE_DIRECTORY"; fi
}
# 副本里的钩子声明可以不注册时，echo 出它的理由；没声明、或是项目自己的钩子，什么都不出
optional_registration_reason_of() {
  [[ "$(dirname "$1")" == "$PACKAGE_HOOKS_DIRECTORY" ]] || return 0
  sed -n 's/^# hook-registration:[[:space:]]*optional[[:space:]]\{1,\}//p' "$1" | head -1
}
OPTIONAL_REASON_MINIMUM_CHARACTERS=8
# 注册里有没有一条认得这个事件（可带 :<工具名>）：<注册清单> <事件[:工具名]> → 退 0 表示有
registrations_cover_event() {
  local event_name="${2%%:*}" tool_name=''
  [[ "$2" == *:* ]] && tool_name="${2#*:}"
  awk -F'\t' -v event="$event_name" -v tool="$tool_name" '
        $1 == event && (tool == "" || $2 == "" || $2 == "*" || tool ~ ("^(" $2 ")$")) { found = 1 }
        END { exit !found }' <<<"$1"
}
# 子判据经合并入口注册的三条，缺哪条打哪条（「；」隔开），都成立什么都不打：dispatch_problems_of <子判据> <入口相对项目根的路径>
dispatch_problems_of() {
  local child_file="$1" dispatcher_relative="$2" child_name dispatcher_file dispatcher_registrations problems=() declared_event
  child_name="$(basename "$child_file")"
  dispatcher_file="$PROJECT_ROOT/$dispatcher_relative"
  if [[ ! -f "$dispatcher_file" ]]; then echo "入口 $dispatcher_relative 不存在"; return 0; fi
  if ! dispatcher_registrations="$(python3 "$REGISTRATIONS_READER" --for "$(basename "$dispatcher_file")" --directory "$(dirname "$dispatcher_relative")" "$SETTINGS_FILE" 2>&1)"; then
    echo "入口 $dispatcher_relative 的注册读不出来：$dispatcher_registrations"; return 0
  fi
  [[ -n "$dispatcher_registrations" ]] || problems+=("入口 $dispatcher_relative 没在 settings.json 里注册")
  local dispatched_names
  dispatched_names="$(sed -n 's/^# hook-dispatches:[[:space:]]*//p' "$dispatcher_file" | head -1 | tr -s ' \t' '\n\n')"
  if ! grep -Fxq -- "$child_name" <<<"$dispatched_names"; then
    problems+=("入口 $dispatcher_relative 的 # hook-dispatches: 没点名它")
  fi
  if [[ -n "$dispatcher_registrations" ]]; then
    # 子判据自己在 settings.json 里直接注册的几条照算，与入口的注册合起来判每个事件挂没挂上
    local own_registrations covering_registrations
    if ! own_registrations="$(python3 "$REGISTRATIONS_READER" --for "$child_name" --directory "$(registration_directory_of "$child_file")" "$SETTINGS_FILE" 2>&1)"; then
      echo "它自己的注册读不出来：$own_registrations"; return 0
    fi
    covering_registrations="$dispatcher_registrations"
    [[ -z "$own_registrations" || "${HOOKS_REGISTERED_BREAK:-}" == own-registrations-ignored ]] || covering_registrations+=$'\n'"$own_registrations"
    for declared_event in $(hook_events_of "$child_file"); do
      registrations_cover_event "$covering_registrations" "$declared_event" || problems+=("入口与它自己的注册都没挂在 $declared_event 上")
    done
  fi
  ((${#problems[@]})) || return 0
  local IFS='；'; echo "${problems[*]}"
}
dispatch_failures=(); dispatched_hook_count=0
# 项目钩子目录下写了 # hook-dispatches: 的入口点名的副本钩子：一项「<副本钩子文件名><制表符><入口文件>」
package_dispatch_pairs=()
if [[ -d "$HOOKS_DIRECTORY" && "${HOOKS_REGISTERED_BREAK:-}" != package-dispatch-ignored ]]; then
  while IFS= read -r dispatcher_file; do
    [[ -n "$dispatcher_file" ]] || continue
    for dispatched_name in $(sed -n 's/^# hook-dispatches:[[:space:]]*//p' "$dispatcher_file" | head -1); do
      [[ -f "$PACKAGE_HOOKS_DIRECTORY/$dispatched_name" ]] && package_dispatch_pairs+=("$dispatched_name"$'\t'"$dispatcher_file")
    done
  done < <(find "$HOOKS_DIRECTORY" -maxdepth 1 -type f -exec grep -l '^# hook-dispatches:' {} + | sort)
fi
unregistered_hooks=(); failed_selftest_hooks=(); unhooked_events=(); unreadable_registration_hooks=(); optional_unregistered=(); malformed_optional=(); checked_hook_count=0; selftested_hook_count=0
# 各钩子的自证互不依赖：逐个放后台起，输出各写各的文件，循环之后按起的次序逐个收退出码、回读输出（command-safety.md「并行不许把失败吃掉」）
selftest_scratch="$(mktemp -d)"; selftest_pids=(); selftest_names=()
for hook_file in "${hook_files[@]}"; do
  hook_file_name="$(basename "$hook_file")"
  checked_hook_count=$((checked_hook_count + 1))
  dispatcher_relative="$(sed -n 's/^# hook-dispatched-by:[[:space:]]*//p' "$hook_file" | head -1 | sed 's/[[:space:]]*$//')"
  if [[ -n "$dispatcher_relative" ]]; then
    dispatched_hook_count=$((dispatched_hook_count + 1))
    dispatch_problems=""
    [[ "${HOOKS_REGISTERED_BREAK:-}" == dispatch-unchecked ]] || dispatch_problems="$(dispatch_problems_of "$hook_file" "$dispatcher_relative")"
    [[ -z "$dispatch_problems" ]] || dispatch_failures+=("$hook_file_name（经 $dispatcher_relative 分派）：$dispatch_problems")
  else
  # 读注册失败与「没注册」分开：吞掉的话，这一次读失败的钩子被报成「没在 settings.json 里注册」，出路指错了地方
  if ! hook_registrations="$(python3 "$REGISTRATIONS_READER" --for "$hook_file_name" --directory "$(registration_directory_of "$hook_file")" "$SETTINGS_FILE" 2>/dev/null)"; then
    unreadable_registration_hooks+=("$hook_file_name")
    continue
  fi
  # 副本里的钩子被项目入口点名：入口的注册并进它的注册
  if [[ "$(dirname "$hook_file")" == "$PACKAGE_HOOKS_DIRECTORY" ]]; then
    dispatched_by_project_entry=0; dispatcher_unreadable=0
    for package_dispatch_pair in ${package_dispatch_pairs[@]+"${package_dispatch_pairs[@]}"}; do
      [[ "${package_dispatch_pair%%$'\t'*}" == "$hook_file_name" ]] || continue
      dispatched_by_project_entry=1
      if ! dispatcher_registrations="$(python3 "$REGISTRATIONS_READER" --for "$(basename "${package_dispatch_pair#*$'\t'}")" --directory "$HOOKS_RELATIVE_DIRECTORY" "$SETTINGS_FILE" 2>/dev/null)"; then
        dispatcher_unreadable=1; break
      fi
      [[ -z "$dispatcher_registrations" ]] || hook_registrations+="${hook_registrations:+$'\n'}$dispatcher_registrations"
    done
    if [[ $dispatcher_unreadable -eq 1 ]]; then unreadable_registration_hooks+=("$hook_file_name"); continue; fi
    dispatched_hook_count=$((dispatched_hook_count + dispatched_by_project_entry))
  fi
  if [[ -z "$hook_registrations" ]]; then
    optional_reason="$(optional_registration_reason_of "$hook_file")"
    if [[ -z "$optional_reason" ]]; then
      unregistered_hooks+=("$hook_file")
    elif (( ${#optional_reason} < OPTIONAL_REASON_MINIMUM_CHARACTERS )); then
      malformed_optional+=("$hook_file_name")
    else
      optional_unregistered+=("$hook_file_name")
    fi
    continue
  fi
  for declared_event in $(hook_events_of "$hook_file"); do
    registrations_cover_event "$hook_registrations" "$declared_event" || unhooked_events+=("$hook_file_name→$declared_event")
  done
  fi
  grep -q -- '--selftest' "$hook_file" || continue
  selftested_hook_count=$((selftested_hook_count + 1))
  run_hook_selftest "$hook_file" > "$selftest_scratch/${#selftest_pids[@]}.out" 2>&1 &
  selftest_pids+=("$!"); selftest_names+=("$hook_file_name")
done
selftests_collected=0
for selftest_index in "${!selftest_pids[@]}"; do
  if wait "${selftest_pids[$selftest_index]}"; then selftest_exit_code=0; else selftest_exit_code=$?; fi
  selftests_collected=$((selftests_collected + 1))
  if (( selftest_exit_code != 0 )); then
    failed_selftest_hooks+=("${selftest_names[$selftest_index]}")
    sed 's/^/        /' "$selftest_scratch/$selftest_index.out"   # gate-lint:detail
  fi
done
rm -rf "${selftest_scratch:?}"
if (( selftests_collected != selftested_hook_count )); then
  bad "起了 $selftested_hook_count 个钩子的自证，只收回 $selftests_collected 个的退出码"
  howto "看 \$TMPDIR 满没满、有没有写权限，修好再跑；收不全的这一轮不算判过。"
  exit 1
fi

if ((${#unreadable_registration_hooks[@]})); then
  bad "${#unreadable_registration_hooks[@]} 个钩子的注册读不出来（hook-registrations.py --for 失败）：${unreadable_registration_hooks[*]}"   # gate-lint:summary
  howto "单跑 python3 $REGISTRATIONS_READER --for <钩子文件名> $SETTINGS_FILE 看它为什么失败（settings.json 跑到一半被改了、或读它的脚本坏了），修好再跑。" \
        "读不出来不等于没注册：这一条没判，所以不许当成通过。"
  exit 1
fi
if ((${#malformed_optional[@]})); then
  bad "${#malformed_optional[@]} 个钩子写了 # hook-registration: optional，理由不到 $OPTIONAL_REASON_MINIMUM_CHARACTERS 个字：${malformed_optional[*]}"   # gate-lint:summary
  howto "在那个钩子文件头写全：# hook-registration: optional <为什么项目可以不注册它>，理由至少 $OPTIONAL_REASON_MINIMUM_CHARACTERS 个字；" \
        "或者在 settings.json 里照它的 # hook-events: 把它注册上。"
  exit 1
fi
if ((${#dispatch_failures[@]})); then
  bad "${#dispatch_failures[@]} 个由合并入口分派的钩子算不上注册着（照「没注册」判）："   # gate-lint:summary
  for dispatch_failure in "${dispatch_failures[@]}"; do
    say "        $dispatch_failure"   # gate-lint:detail
  done
  howto "按上面每一条缺的补：入口在 settings.json 里注册上；入口文件头的 # hook-dispatches: 点名这个子判据的文件名；" \
        "子判据 # hook-events: 里的每个事件，入口都注册在认得它的 matcher 上。" \
        "不再经入口分派的，删掉子判据文件头的 # hook-dispatched-by:，照它的 # hook-events: 直接注册它。"
  exit 1
fi
if ((${#unregistered_hooks[@]})); then
  bad "${#unregistered_hooks[@]} 个钩子没在 settings.json 里注册："   # gate-lint:summary
  for hook_file in "${unregistered_hooks[@]}"; do
    declared_events="$(hook_events_of "$hook_file")"
    say "        $(basename "$hook_file")  要挂的事件：${declared_events:-文件头没写 # hook-events:，看它的说明}  （$hook_file）"   # gate-lint:detail
  done
  howto "在 settings.json 的 hooks.<事件> 里，按上面列的事件各注册一次，写法见各钩子文件头的「怎么注册」。" \
        "项目自己的钩子不再用了，就连文件一起删掉；装进来的副本里的钩子归上游管，不删，只注册。" \
        "留着不注册最糟：看着有一道闸，实际什么都不拦。"
  exit 1
fi
if ((${#unhooked_events[@]})); then
  bad "${#unhooked_events[@]} 处钩子没挂在它声明的事件上：${unhooked_events[*]}"   # gate-lint:summary
  howto "按那个钩子文件头的 # hook-events: 一行，在 settings.json 的 hooks.<事件> 里每个事件各注册一次（写法见它文件头的「怎么注册」）；" \
        "写成 <事件>:<工具名> 的，那条注册的 matcher 要认得这个工具名。" \
        "只挂了一部分，没挂上的那一类 agent 那里这道闸不在。"
  exit 1
fi
if ((${#failed_selftest_hooks[@]})); then
  bad "${#failed_selftest_hooks[@]} 个钩子的自证没过：${failed_selftest_hooks[*]}"   # gate-lint:summary
  howto "上面是它自证的输出。修那个钩子，再跑 bash <钩子> --selftest 看它转绿。" \
        "自证就是这道闸「会拒绝」的证据，自证不过等于闸开着。"
  exit 1
fi
SESSION_CHECKS_JUDGE="$(dirname "${BASH_SOURCE[0]}")/session-checks.py"
session_checks_summary="项目没有 .claude/session-checks/，会话检查项没判"
if [[ -d "$PROJECT_ROOT/.claude/session-checks" ]]; then
  if session_checks_output="$(python3 "$SESSION_CHECKS_JUDGE" --check-items "$PROJECT_ROOT" 2>&1)"; then
    session_checks_summary="$(sed -n 's/^  ✓ //p' <<<"$session_checks_output" | head -1)"
  else
    say "$session_checks_output"
    bad "会话检查项没过 session-checks.py --check-items（明细与出路在上面那几行）"
    howto "照上面列的逐项改：文件头写全 # session-check-sources: 与 # session-check-timeout:，加执行位，带 --selftest 的自证要过；" \
          "改完单跑 python3 $SESSION_CHECKS_JUDGE --check-items $PROJECT_ROOT 看它转绿。"
    exit 1
  fi
fi
if ((${#optional_unregistered[@]})); then
  ok "$checked_hook_count 个钩子里 $((checked_hook_count - ${#optional_unregistered[@]})) 个注册着（$dispatched_hook_count 个经合并入口分派），其中 $selftested_hook_count 个的自证通过；${#optional_unregistered[@]} 个可选钩子没注册：${optional_unregistered[*]}；$session_checks_summary"
else
  ok "$checked_hook_count 个钩子都注册着（$dispatched_hook_count 个经合并入口分派），其中 $selftested_hook_count 个的自证通过；$session_checks_summary"
fi
