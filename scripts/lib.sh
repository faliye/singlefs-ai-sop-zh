#!/usr/bin/env bash
# 公共函数。门禁脚本 source 它。
# 约定：任何"验证"函数都必须能返回非零。不许有只会成功的检查。

set -euo pipefail

# 字符数不许随 locale 变：C locale 下 awk 的 length() 按字节算，「24 字」会变成 8 个汉字。
# 前段的输出先落到变量再判：pipefail 下 `… | grep -q` 一命中就退出，前段吃 SIGPIPE、
# 管道返回 141，而 `if` 把它读成「没命中」（shell-lint 的 S7「pipefail 下以 grep -q 收尾的管道」判这一条）。
_installed_locales="$(locale -a 2>/dev/null || true)"
for _locale_candidate in C.UTF-8 C.utf8 en_US.UTF-8; do
  if grep -qix "$_locale_candidate" <<<"$_installed_locales"; then export LC_ALL="$_locale_candidate"; break; fi
done
unset _locale_candidate _installed_locales

if [[ -t 1 ]]; then
  C_RED=$'\033[31m'; C_GRN=$'\033[32m'; C_YEL=$'\033[33m'
  C_BLD=$'\033[1m'; C_RST=$'\033[0m'
else
  C_RED=''; C_GRN=''; C_YEL=''; C_BLD=''; C_RST=''
fi

say()   { printf '%s\n' "$*"; }
# awk 实现必须钉死：mawk 的 substr/length 按字节走，gawk 在 UTF-8 locale 下按字符走，同一份 kb 会得出不同判定。
_awk_version="$(awk --version 2>/dev/null | head -1 || true)"
if ! grep -q GNU <<<"$_awk_version"; then
  printf '%s  ✗%s 需要 gawk：当前 awk 不是 GNU awk\n' "${C_RED:-}" "${C_RST:-}" >&2
  printf '%s     → 怎么办：%s 装 gawk（Debian/Ubuntu: sudo apt install gawk），\n' "${C_YEL:-}" "${C_RST:-}" >&2
  printf '                或把 PATH 里的 awk 指到 gawk。判定结果不许随 awk 实现变。\n' >&2
  exit 1
fi

head1() { printf '\n%s══ %s ══%s\n' "$C_BLD" "$*" "$C_RST"; }
ok()    { printf '%s  ✓%s %s\n' "$C_GRN" "$C_RST" "$*"; }
bad()   { printf '%s  ✗%s %s\n' "$C_RED" "$C_RST" "$*"; }
warn()  { printf '%s  !%s %s\n' "$C_YEL" "$C_RST" "$*"; }

# 拒绝时说清下一步做什么（rules/sop-first.md「每一条拒绝都必须给出下一步」）；bad 之后的 howto 由 scripts/gate-lint.sh 判。
howto() { printf '%s     → 怎么办：%s %s\n' "$C_YEL" "$C_RST" "$1"; shift
          local continuation_line
          for continuation_line in "$@"; do printf '                %s\n' "$continuation_line"; done; }

# die <消息> <出路…>：bad + howto + exit 1。少了出路时这里兜一句，静态那半由 scripts/gate-lint.sh 判调用点的参数个数。
die()   { bad "$1"; shift
          if [[ $# -gt 0 ]]; then howto "$@"
          else howto "这条拒绝没写出路，是本仓自己的缺陷。请给这处 die 补上第二个参数。"; fi
          exit 1; }

# ── 准入与运行条件（rules/preflight-discipline.md）──────────
# 每个脚本在 source 本文件之后、第一件干活的事之前照抄这一行：
#   preflight "${BASH_SOURCE[0]}" "$@"; set -- ${PREFLIGHT_ARGUMENTS[@]+"${PREFLIGHT_ARGUMENTS[@]}"}
# preflight、preflight_record_success 定义在 preflight.sh；不 source 本文件的钩子直接 source 它。
source "$(dirname "${BASH_SOURCE[0]}")/preflight.sh"

# ── 「命令位置」的唯一定义 ──────────────────────────────
# gate-lint 与 shell-lint 都要判「这个记号是被执行了，还是只是出现在字符串里」。
# 各写一份时一份漏了 `(){}`，`( bad "不合格" )` 与 `eval bad "..."` 整体漏检。
# coproc 后面跟的是它在后台起的那条命令，与 if / while / ! 后面同样算命令位置。
CMD_POS='(^[[:space:]]*|[;&|(){}`!][[:space:]]*|(then|else|do|if|while|until|sudo|env|xargs|exec|eval|command|time|coproc)[[:space:]]+)'

# ── 「按模式找进程」的唯一定义 ────────────────────────────
# shell-lint（S2、S3，判脚本）与 claude-hooks/pattern-process-guard.sh（判手敲的命令）共用；
# 为什么禁用、换成什么写法，见 rules/command-safety.md「`pkill -f` / `killall` 一律禁用」。
# 命令名认任意路径前缀（/usr/bin/pkill 也是 pkill）；选项认「有没有全模式匹配那一位」（-f / --full / 合并写法 -af），
# 不按拼写枚举：写死 `-f` 时 `pkill --full 模式`、`pkill -af 模式`、`/usr/bin/killall 进程名` 都漏检。
# 命令名前面可以有变量赋值（`X=1 pkill`）与只转一手的包装命令（`timeout 5`、`nohup`、`nice -n 19`），
# 包装命令后面只认 `-` 开头的选项与数开头的值（时长、优先级）：认任意词的话，`timeout 60 grep "pkill -f x"` 这种当数据写的也红。
# 命令名本身可以带反斜杠（`\pkill`），或前后都带引号（`"pkill"`）：只认一边的引号会把 `grep "x\|killall" 文件` 里的模式串当成命令。
COMMAND_WRAPPER_PREFIX_RE='(([A-Za-z_][A-Za-z0-9_]*=[^[:space:];&|()<>]*|timeout|nohup|nice|setsid|stdbuf|ionice|taskset|chrt)([[:space:]]+(-[^[:space:];&|()<>]*|[0-9][^[:space:];&|()<>]*))*[[:space:]]+)*'
COMMAND_PATH_PREFIX_RE='([A-Za-z0-9_/.-]*/)?'
COMMAND_QUOTE_RE='["'"'"']'
# 全模式匹配那一位可以出现在命令名之后的任一个词上（选项带值 `-u 用户`、`--signal TERM`，或写在模式串之后 `pkill 模式 -f`），
# 到这条简单命令结束（`;`、`&`、`|`、括号、重定向）为止；合并写法 `-af`、`-cnf` 按 getopt 拆开算，也算带了。
# 中间的词只认 ASCII 的字母、数字与常见标点：消息正文 `bad "${x}  pgrep 的全模式匹配 —— 与 pkill -f 同一个风险"` 里，
# `}` 之后是命令位置，词认任意字符的话汉字词一路接到 `-f` 就判红。
PATTERN_FULL_MATCH_OPTION_RE='([[:space:]]+[A-Za-z0-9_./=:@%+,$"'"'"'{}*?~-]+)*[[:space:]]+(-[[:alnum:]]*f[[:alnum:]]*|--full)([[:space:];&|)]|$)'
# S2：pkill 带全模式匹配，或 killall。
PATTERN_KILL_RE="$CMD_POS$COMMAND_WRAPPER_PREFIX_RE"'((\\?'"$COMMAND_PATH_PREFIX_RE"'pkill|'"$COMMAND_QUOTE_RE$COMMAND_PATH_PREFIX_RE"'pkill'"$COMMAND_QUOTE_RE"')'"$PATTERN_FULL_MATCH_OPTION_RE"'|(\\?'"$COMMAND_PATH_PREFIX_RE"'killall|'"$COMMAND_QUOTE_RE$COMMAND_PATH_PREFIX_RE"'killall'"$COMMAND_QUOTE_RE"')([[:space:];&|)]|$))'
# S3：pgrep -f 在命令位置上出现就红，不看同一行有没有 kill / while：`pids=$(pgrep -f 模式)` 下一行再 kill、
# 循环与 pgrep -f 分两行写，都会漏；按子串找 if 又会把 `pgrep -f notify` 判成等待循环。
PATTERN_PGREP_RE="$CMD_POS$COMMAND_WRAPPER_PREFIX_RE"'(\\?'"$COMMAND_PATH_PREFIX_RE"'pgrep|'"$COMMAND_QUOTE_RE$COMMAND_PATH_PREFIX_RE"'pgrep'"$COMMAND_QUOTE_RE"')'"$PATTERN_FULL_MATCH_OPTION_RE"

# ── 「这一行开了一个 heredoc」的唯一定义 ────────────────
# gate-lint 与 shell-lint 都要跳过 heredoc 体（里面是数据，不是代码）。误判一行，从那行起整个文件都被当成
# heredoc 体不再检查，而且一声不响。所以：`<<` 前面不许是 `<`（排掉 `<<<`），定界符后面必须是空白、
# 引号或行尾（排掉 `$((1<<SHIFT))`）；注释行（`# 用法：python3 - <<PY`）由调用方在判之前跳过。定界符是第 2 个捕获组。
HEREDOC_RE="(^|[^<])<<-?[[:space:]]*['\"]?([A-Za-z_][A-Za-z0-9_]*)(['\"[:space:]]|\$)"

# 项目登记的门禁目录下有哪些本地阶段：扁平的 <门禁目录>/<名>.sh（旧形态），与嵌套的 <门禁目录>/<名>/<名>.sh（新形态，
# 同目录下的 <用例>.case.sh 是它的用例，不算阶段）。符号链接也算。python 一侧的同一份找法是 preflight.py 的 nested_gate_stages_in。
local_stage_files() { # local_stage_files <门禁目录> → 一行一个「flat 或 nested<Tab>路径」，先扁平后嵌套，各自按路径排
  local gate_directory="$1" stage_file
  [[ -d "$gate_directory" ]] || return 0
  find "$gate_directory" -maxdepth 1 -name '*.sh' \( -type f -o -type l \) | sort | sed 's/^/flat\t/'
  while IFS= read -r stage_file; do
    [[ -n "$stage_file" && "$stage_file" != *.case.sh ]] || continue
    [[ "$(basename "$(dirname "$stage_file")")" == "$(basename "$stage_file" .sh)" ]] && printf 'nested\t%s\n' "$stage_file"
  done < <(find "$gate_directory" -mindepth 2 -maxdepth 2 -name '*.sh' \( -type f -o -type l \) | sort)
}

# 版本号比新旧只在这一处：按 sort -V 排（0.0.9 < 0.0.10），一样的不算新
newer_than() { # newer_than <候选版本> <对照版本> → 候选版本比对照版本新则返回 0
  [[ "$1" != "$2" && "$(printf '%s\n%s\n' "$1" "$2" | sort -V | tail -1)" == "$1" ]]
}

# 本包 I18N 里一个键的值（family、this、reference、languages），没有这一行或 I18N 不在时是空串。shell 一侧读 I18N 只在这一处；
# I18N 不在时 sed 退 2，`|| true` 不能省：调用方开着 set -e 与 pipefail。
PACKAGE_I18N_FILE="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/I18N"
package_i18n_value() { sed -n "s/^$1=//p" "$PACKAGE_I18N_FILE" 2>/dev/null | head -1 || true; } # package_i18n_value <键>

# 给人看的输出截到 N 个字节以内、不留半个字：先按字节截，再丢掉截断处不成字的尾巴（shell-lint 的 S10 判往人看的输出里按字节截的写法）。
clip_text() { cut -c "1-$1" | iconv -c -f UTF-8 -t UTF-8 2>/dev/null; }

# ── 日期能不能是真的：唯一定义 ──────────────────────────
# 编出来的日期看不出是编的，除非它落在不可能的区间里：早于起点（放宽 DATE_GRACE_DAYS 天）或晚于今天。
# 本包自己的起点（`git log --reverse` 现查）。样本、模板、规则里的日期说的都是这个包的事，下界就用它，不随包被拷到哪里而变。
SOP_START_DATE=2026-08-26

# 被检查的那个项目自己的起点。只在 <目录> 本身就是 git 仓的顶层时才问 git：不然 `git -C` 一路往上找，
# SOP 副本放在项目的 .claude/ 下时找到的是项目的历史。
# 不拿 CHANGELOG 最早那一节兜底：它不是从第一版起逐节记的，比真起点晚，会把真日期判成不可能。
# 拿不到就返回空，由调用方决定退到哪。
project_start_date() { # project_start_date <目录> → YYYY-MM-DD 或空
  local checked_directory toplevel
  checked_directory="$(cd "$1" 2>/dev/null && pwd -P)" || return 0
  toplevel="$(git -C "$checked_directory" rev-parse --show-toplevel 2>/dev/null || true)"
  [[ -n "$toplevel" && "$(cd "$toplevel" && pwd -P)" == "$checked_directory" ]] || return 0
  # 浅克隆里「第一个提交」是截断处，不是项目的起点，这时也返回空。
  [[ "$(git -C "$checked_directory" rev-parse --is-shallow-repository 2>/dev/null || true)" != true ]] || return 0
  git -C "$checked_directory" log --reverse --format=%ad --date=short 2>/dev/null | head -1 || true
}
# 下界从第一个提交往前放宽 DATE_GRACE_DAYS 天：git init 之前做的工作，会带着当时的日期进第一个提交（实测早一天）。
# 宽得越多，放过的编造日期越多。
DATE_GRACE_DAYS=7
date_lower_bound() { # date_lower_bound <起点 YYYY-MM-DD 或空> → 下界或空
  [[ -n "${1:-}" ]] || return 0
  date -d "$1 - $DATE_GRACE_DAYS days" +%F
}
# 下界要做日期减法，靠 GNU date 的 -d。不认 -d 时 date_out_of_range 在 if 条件里调、set -e 不管，
# 下界静默变空、早得不可能的日期照样放行。所以查日期的脚本开头先调它。
require_date_arithmetic() {
  [[ "$(date -d '2026-01-02 - 1 day' +%F 2>/dev/null || true)" == 2026-01-01 ]] || die "这台机器的 date 不认 -d，算不出日期下界" \
    "日期检查要 GNU date（coreutils）：装上它，或把它放到 PATH 前面，再重跑。env.sh 也查这一项。"
}
# 「今天」按地球上最晚的那个时区（UTC+14）算：比它还晚的日期，在哪儿都还没到。
# 只取本机时钟的日期不行：本机是 UTC、人在东京时，东京 00:00–09:00 写下的当天日期会被判成「晚于今天」。
# 用 POSIX 写法 UTC-14（符号与直觉相反，表示 UTC+14），不依赖系统装没装时区数据。
latest_today() { TZ=UTC-14 date +%F; }
# 日历上没有的日子（2026-11-31、2026-02-29、月份 13）按字符串比落在范围里，照样是编的：按年月算出这个月有几天再比，不起 date 进程。
date_on_calendar() { # date_on_calendar <YYYY-MM-DD> → 日历上有这一天返回 0，没有或不是这个形态返回 1
  [[ "$1" =~ ^([0-9]{4})-([0-9]{2})-([0-9]{2})$ ]] || return 1
  local year=$((10#${BASH_REMATCH[1]})) month=$((10#${BASH_REMATCH[2]})) day=$((10#${BASH_REMATCH[3]})) last_day=31
  (( month >= 1 && month <= 12 && day >= 1 )) || return 1
  case "$month" in
    2) if (( (year % 4 == 0 && year % 100 != 0) || year % 400 == 0 )); then last_day=29; else last_day=28; fi ;;
    4|6|9|11) last_day=30 ;;
  esac
  (( day <= last_day ))
}
# 在范围内时不输出、返回 1；不在范围内时打印「为什么不可能」、返回 0。
# 纯比较、不起进程：调用方在循环里反复判日期时，先算一次今天与下界，再逐个调它。
# date_range_reason <日期> <今天> <下界或空> <项目起点>：不在范围内（含日历上没有这一天）返回 0，原因写进 DATE_REASON；在范围内返回 1。
date_range_reason() {
  if ! date_on_calendar "$1"; then DATE_REASON="日历上没有这一天"; return 0; fi
  if [[ "$1" > "$2" ]]; then DATE_REASON="$(printf '晚于今天（%s，按最晚的时区算）' "$2")"; return 0; fi
  if [[ -n "$3" && "$1" < "$3" ]]; then
    DATE_REASON="$(printf '早于这个仓第一个提交（%s）%s 天以上' "$4" "$DATE_GRACE_DAYS")"; return 0
  fi
  return 1
}
date_out_of_range() { # date_out_of_range <YYYY-MM-DD> [项目起点]
  local checked_date="$1" start_date="${2:-}" today lower_bound
  today="$(latest_today)"; lower_bound="$(date_lower_bound "$start_date")"
  if date_range_reason "$checked_date" "$today" "$lower_bound" "$start_date"; then printf '%s' "$DATE_REASON"; return 0; fi
  return 1
}

# 找到项目根：向上找到含 .singlefs-ai-sop-version 或 .git 的目录（.git 可以是文件：git worktree 里它是指路的文件）。
# 找不到要说出来：调用方写成 ROOT="${1:-$(project_root)}"，set -e 下静默返回 1 门禁就一句话都没有地退出了。
# 说明写到 stderr，stdout 只留路径。
project_root() {
  local candidate_directory="${1:-$PWD}"
  while [[ "$candidate_directory" != "/" ]]; do
    [[ -f "$candidate_directory/.singlefs-ai-sop-version" || -e "$candidate_directory/.git" ]] && { printf '%s' "$candidate_directory"; return 0; }
    candidate_directory="$(dirname "$candidate_directory")"
  done
  { bad "从 ${1:-$PWD} 往上找不到项目根（含 .singlefs-ai-sop-version 或 .git 的目录）"
    howto "在项目目录里跑，或者把项目根作为第一个参数传进来。"; } >&2
  return 1
}

# 本包自身的根
pkg_root() { cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd; }

# 确定 diff 基准。优先 $GATE_BASE，否则与默认分支的 merge-base；默认分支按 master、main、
# origin/HEAD 指的那一支的次序认，都认不出时把当前分支当默认分支（站在它的尖上）算；
# 连 HEAD 都还没有（空仓）才用 HEAD（即只看工作区改动）。
diff_base() {
  local root="$1"
  if [[ -n "${GATE_BASE:-}" ]]; then
    # 写错的 ref 不许静默放行：changed_files 解析不到基准时按「空仓」处理，只看未跟踪文件，
    # show-me-test 报「无对象可判」、整道门禁绿。
    if ! git -C "$root" rev-parse --verify -q "${GATE_BASE}^{commit}" >/dev/null 2>&1; then
      { bad "GATE_BASE=$GATE_BASE 解析不到提交"
        howto "写成真实存在的 ref 或提交号（git -C $root log --oneline 看一眼），" \
              "或者不设它，让门禁自己算基准。解析不到就往下跑的话，这一轮等于没判。"; } >&2
      return 1
    fi
    printf '%s' "$GATE_BASE"; return 0
  fi
  local default_branch default_branch_candidates=(master main) remote_default_branch
  # 默认分支叫别的名字（trunk、develop）的仓：origin/HEAD 指的就是它
  if remote_default_branch="$(git -C "$root" symbolic-ref -q --short refs/remotes/origin/HEAD 2>/dev/null)" && [[ -n "$remote_default_branch" ]]; then
    default_branch_candidates+=("$remote_default_branch")
  fi
  for default_branch in "${default_branch_candidates[@]}"; do
    if git -C "$root" rev-parse --verify -q "$default_branch" >/dev/null; then
      local merge_base
      if merge_base="$(git -C "$root" merge-base HEAD "$default_branch" 2>/dev/null)" && [[ -n "$merge_base" ]]; then
        if [[ "$merge_base" == "$(git -C "$root" rev-parse HEAD 2>/dev/null)" ]] && diff_base_at_branch_tip "$root"; then return 0; fi
        printf '%s' "$merge_base"; return 0
      fi
    fi
  done
  # 一个默认分支都认不出（本地仓的默认分支叫 trunk、又没有远端）：落到 HEAD 的话，已经提交的改动全不进窗口。
  # 把当前分支当默认分支，照「站在默认分支尖上」那一套往回退
  if git -C "$root" rev-parse -q --verify HEAD >/dev/null 2>&1 && diff_base_at_branch_tip "$root"; then return 0; fi
  printf 'HEAD'
}

# 站在默认分支尖上（与它的 merge-base 就是 HEAD）时往回退到哪：打出基准、返回 0；一样都取不到返回 1。
# 只退 HEAD~1 不够：分两次提交就绕过去了（先改代码不带测试、再只改文档，基准落在改代码的那次提交上，「本次无 crates 改动」）。
# 所以退到已经过闸的点，本地还没推的提交全部纳入判定。优先级：上游 > 门禁上次通过的位置 > HEAD~1。
diff_base_at_branch_tip() { # diff_base_at_branch_tip <仓根>
  local root="$1" upstream_merge_base gate_ok_commit parent_of_head
  # 取与上游的 merge-base，不是上游的 tip：fetch 了没 merge、或本地与上游分叉时，
  # 上游 tip 上有本地没有的提交，拿它当基准就是把别人的改动算进这一轮。
  # 与上游的 merge-base 就是 HEAD：本地的提交都已经推上去了，这一次的改动只有工作区与暂存区。
  # 再往回退到 gate-ok 或 HEAD~1 的话，已经推上去的那个提交会被算进这一次（新克隆的仓里，上一版抬的 VERSION 替这一次的改动作保）。
  if upstream_merge_base="$(git -C "$root" merge-base HEAD "@{upstream}" 2>/dev/null)" && [[ -n "$upstream_merge_base" ]]; then
    printf '%s' "$upstream_merge_base"; return 0
  fi
  if gate_ok_commit="$(git -C "$root" rev-parse -q --verify refs/sop/gate-ok 2>/dev/null)" \
     && [[ -n "$gate_ok_commit" ]] \
     && git -C "$root" merge-base --is-ancestor "$gate_ok_commit" HEAD 2>/dev/null; then
    printf '%s' "$gate_ok_commit"; return 0
  fi
  if parent_of_head="$(git -C "$root" rev-parse -q --verify HEAD~1 2>/dev/null)"; then
    printf '%s' "$parent_of_head"; return 0
  fi
  return 1
}

# 列出相对基准变更的文件（含工作区未提交改动）。任一条 git 失败就返回 1、一行都不输出：
# 少一截的清单与「没有改动」长得一样，调用方会把它判成无对象可判。调用方写成
#   files="$(changed_files "$ROOT" "$BASE")" || die "取不到改动清单" "<出路>"
changed_files() {
  local root="$1" base="$2" worktree_changes cached_changes untracked_files
  # 空仓（还没有任何 commit）时 HEAD 不存在，对基准的 diff 会失败——看暂存区（没有 HEAD 时 --cached 对的是空树）与未跟踪文件
  if ! git -C "$root" rev-parse --verify -q "$base^{commit}" >/dev/null 2>&1; then
    cached_changes="$(git -C "$root" diff --name-only --cached --)" || return 1
    untracked_files="$(git -C "$root" ls-files --others --exclude-standard)" || return 1
    printf '%s\n%s\n' "$cached_changes" "$untracked_files" | sort -u | grep -v '^$' || true
    return 0
  fi
  worktree_changes="$(git -C "$root" diff --name-only "$base" --)" || return 1
  cached_changes="$(git -C "$root" diff --name-only --cached --)" || return 1
  untracked_files="$(git -C "$root" ls-files --others --exclude-standard)" || return 1
  printf '%s\n%s\n%s\n' "$worktree_changes" "$cached_changes" "$untracked_files" | sort -u | grep -v '^$' || true
}

# 项目给 clippy 登记的特性组合，相对项目根。check.sh 读它，一行一个组合、每个组合跑一趟；没有这个文件就跑默认的两趟（不带特性、--all-features）。
# gate.sh --staged 查临时树里有没有它。
CLIPPY_FEATURE_COMBINATIONS_FILE=.claude/clippy-feature-combinations

# 项目要规则纪律另外扫的文件，相对项目根（rules/rules-discipline.md「门禁管哪一半」）。gate.sh 的「规则纪律（项目本地）」读它：
# 一行 `<相对项目根的路径或通配>  # 理由`，理由至少 RULES_LINT_FILES_REASON_MINIMUM 个字；没有这个文件就是一条都没登记。
RULES_LINT_FILES_REGISTRATION_FILE=.claude/rules-lint-files
RULES_LINT_FILES_REASON_MINIMUM=4

# ── 项目登记的门禁目录与钩子目录（rules/sop-first.md）──────────────
# 项目要把门禁或钩子挪出 .claude/ 时，各登记一个文件（项目根，一行，相对项目根的路径，去掉结尾的 /）；
# 不存在就是默认值。preflight-lint.py、gate-overlap.py、link-targets.py 读的是同一份登记（各自的 project_gate_directory /
# project_hooks_directory），两边的默认值与解析规则必须一致，改一处要跟着改另一处。
GATE_DIRECTORY_REGISTRATION_FILE=.claude/gate-directory
GATE_DIRECTORY_DEFAULT=.claude/gate.d
HOOKS_DIRECTORY_REGISTRATION_FILE=.claude/hooks-directory
HOOKS_DIRECTORY_DEFAULT=.claude/hooks

# bad / howto / die 都写 stdout；这几个读登记的函数设计成 变量="$(函数 ...)" 来用，拒绝时若也走 bad/howto，
# 消息会被命令替换吃进那个变量，终端上什么都看不见，只剩一个解释不出来的非零退出码。拒绝一律走这个，直写 stderr。
die_to_stderr() { # die_to_stderr <消息> <出路…>：同 die，但写 stderr，给要用命令替换取值的函数用
  printf '%s  ✗%s %s\n' "$C_RED" "$C_RST" "$1" >&2; shift
  printf '%s     → 怎么办：%s %s\n' "$C_YEL" "$C_RST" "$1" >&2; shift
  local continuation_line; for continuation_line in "$@"; do printf '                %s\n' "$continuation_line" >&2; done
  return 1
}

_project_registered_directory() { # _project_registered_directory <根> <登记文件相对路径> <默认值>
  local root="$1" default="$3" line
  local file="$root/$2"
  if [[ -f "$file" ]]; then
    line="$(grep -vE '^[[:space:]]*(#|$)' "$file" | head -1)" || true
    line="${line%%#*}"   # 去掉行内注释：一行写成 `<路径>  # 理由`
    line="${line%"${line##*[![:space:]]}"}"; line="${line#"${line%%[![:space:]]*}"}"   # 去掉首尾空白
    if [[ -z "$line" ]]; then
      die_to_stderr "$file 登记了但一行有效路径都没有" \
        "写一行相对项目根的路径（比如 scripts/gates），或者删掉这个文件改用默认值 $default。"
      return 1
    fi
    printf '%s' "${line%/}"
  else
    printf '%s' "$default"
  fi
}

# 项目登记的门禁目录（没登记就是 $GATE_DIRECTORY_DEFAULT），相对项目根，不带结尾的 /。
project_gate_dir() { _project_registered_directory "$1" "$GATE_DIRECTORY_REGISTRATION_FILE" "$GATE_DIRECTORY_DEFAULT"; }
# 项目登记的钩子目录（没登记就是 $HOOKS_DIRECTORY_DEFAULT），相对项目根，不带结尾的 /。
project_hooks_dir() { _project_registered_directory "$1" "$HOOKS_DIRECTORY_REGISTRATION_FILE" "$HOOKS_DIRECTORY_DEFAULT"; }

# ── 项目登记的 kb 目录（rules/kb-discipline.md）──────────────────
# 项目把 kb 文本（不变量、决策、实验这类）挪出 .claude/kb/ 时，登记项目根的 .claude/kb-directories：
# 一行一条，相对项目根，`#` 后写理由（理由不许省）；可以登记多条（kb 的一部分搬走、其余留在 .claude/kb/ 也认）。
# 没有这份文件时什么都不打印，调用方按各自的默认值（多半是 .claude/kb 或 */kb/*）处理。
KB_DIRECTORIES_FILE=.claude/kb-directories
kb_directories() { # kb_directories <项目根> → 登记的目录，一行一个绝对路径；没登记什么都不打印
  local root="$1" line_number=0 raw_line stripped path reason absolute_directory
  local file="$root/$KB_DIRECTORIES_FILE"
  [[ -f "$file" ]] || return 0
  while IFS= read -r raw_line || [[ -n "$raw_line" ]]; do
    line_number=$((line_number + 1))
    stripped="${raw_line#"${raw_line%%[![:space:]]*}"}"
    [[ -z "$stripped" || "$stripped" == \#* ]] && continue
    path="${raw_line%%#*}"; path="${path%"${path##*[![:space:]]}"}"; path="${path#"${path%%[![:space:]]*}"}"
    reason="${raw_line#*#}"
    if [[ "$raw_line" != *'#'* || -z "${reason//[[:space:]]/}" || -z "$path" ]]; then
      die_to_stderr "$file:$line_number 没写理由，或路径是空的：$raw_line" \
        "一行一条： <相对项目根的路径>  # 为什么（理由不许省）。"
      return 1
    fi
    absolute_directory="$root/${path%/}"
    if [[ ! -d "$absolute_directory" ]]; then
      die_to_stderr "$file:$line_number 登记的目录不存在：$path" \
        "改对路径（相对项目根 $root），或删掉这一行。"
      return 1
    fi
    printf '%s\n' "$(cd "$absolute_directory" && pwd)"
  done < "$file"
}

# 项目里的 Rust 源码：默认不看编译产物、git 自己、.claude/（工具、样本、装进来的 SOP 副本）与本包的样本目录。
# naming-lint 与 gate.sh 的「构建与单测」共用这一份口径。
rust_source_files() { # rust_source_files <根> [额外的 find 条件…] → 一行一个 .rs 的路径
  local root="$1"; shift
  find "$root" -name '*.rs' -type f -not -path '*/target/*' -not -path "$root/.git/*" -not -path "$root/.claude/*" \
    -not -path "$root/scripts/fixtures/*" "$@"
}

# ── 「本次未跑」的侧信道（rules/show-me-test.md「门禁不许假装通过」）──
# gate.sh 导出 GATE_NOT_RUN_FILE，阶段用 report_not_run 往里追加一行，gate.sh 在记这个阶段的结果时收进汇总。
# 读进本地变量就从环境里拿掉：漏给阶段再起的子进程（selftest 嵌套跑的门禁与样本），
# 它们跳过的东西就记到了外层门禁的账上。
GATE_NOT_RUN_SIDE_CHANNEL="${GATE_NOT_RUN_FILE:-}"; unset GATE_NOT_RUN_FILE
report_not_run() { # report_not_run <哪一部分没跑：为什么、怎么补>
  warn "本次未跑（这不是通过）：$1"
  if [[ -n "$GATE_NOT_RUN_SIDE_CHANNEL" ]]; then printf '%s\n' "$1" >> "$GATE_NOT_RUN_SIDE_CHANNEL"; fi
  # 跳过了一部分的那一次，preflight_record_success 不记成「上次成功」（preflight.sh）
  PREFLIGHT_PARTS_NOT_RUN=$((PREFLIGHT_PARTS_NOT_RUN + 1))
}

# 工作区指纹：把工作区此刻的内容（跟踪的文件 + 没被忽略的未跟踪文件）写成一棵树，输出树的哈希；不是 git 仓时输出空。
# 用一份拷出来的临时索引算，不碰真索引：别人暂存了什么不改变指纹，只有文件内容变了才变。
# 指纹按 git 仓算，不按项目根：项目根是外层仓的一个子目录时，外层别处的改动也算「变了」。
# 代价：没进过对象库的内容会被写成松散对象，由 git gc 收掉。
worktree_fingerprint() { # worktree_fingerprint <目录> → 树哈希或空
  local root="$1" git_directory fingerprint_directory
  git_directory="$(git -C "$root" rev-parse --absolute-git-dir 2>/dev/null)" || return 0
  fingerprint_directory="$(mktemp -d)"
  cp "$git_directory/index" "$fingerprint_directory/index" 2>/dev/null || true
  if GIT_INDEX_FILE="$fingerprint_directory/index" git -C "$root" add -A >/dev/null 2>&1; then
    GIT_INDEX_FILE="$fingerprint_directory/index" git -C "$root" write-tree 2>/dev/null || true
  fi
  rm -rf "${fingerprint_directory:?}"
}

# 跑的过程中工作区变没变：开跑时记 start="$(worktree_fingerprint "$ROOT")"，收尾时调
#   worktree_unchanged_since <目录> "$start" <这一段的名字>
# gate.sh 的整轮用它；不经 gate.sh 单独起的长阶段也用它。
# 返回 0 没变；1 变了（判红，逐个列出变了的文件，多于 WORKTREE_CHANGE_LIST_LIMIT 个的报余下个数）；
# 2 判不了（不是 git 仓或取不到指纹，用 report_not_run 报，不算通过）。
WORKTREE_CHANGE_LIST_LIMIT=20
worktree_unchanged_since() {
  local root="$1" start_fingerprint="$2" part_name="$3" end_fingerprint changed_files changed_count
  end_fingerprint="$(worktree_fingerprint "$root")"
  if [[ -z "$start_fingerprint" || -z "$end_fingerprint" ]]; then
    report_not_run "${part_name}跑的过程中工作区变没变：不是 git 仓，或取不到工作区指纹"
    return 2
  fi
  if [[ "$start_fingerprint" == "$end_fingerprint" ]]; then
    ok "${part_name}开跑与收尾的工作区指纹相同（${start_fingerprint:0:12}）：读到的是同一版"
    return 0
  fi
  changed_files="$(git -C "$root" diff-tree -r --no-renames --name-status "$start_fingerprint" "$end_fingerprint" 2>&1)"
  changed_count="$(grep -c . <<<"$changed_files")"
  bad "${part_name}跑的这段时间里工作区变了（开跑 ${start_fingerprint:0:12}，收尾 ${end_fingerprint:0:12}，变了 $changed_count 个文件）：读到的不一定是同一版，这一趟的结论不对应任何一版"
  printf '%s\n' "$changed_files" | head -n "$WORKTREE_CHANGE_LIST_LIMIT" | sed 's/^/      /'
  if (( changed_count > WORKTREE_CHANGE_LIST_LIMIT )); then echo "      余下 $((changed_count - WORKTREE_CHANGE_LIST_LIMIT)) 个没列出"; fi
  howto "等自己与别的会话的改动都停下再跑一遍；几个会话共写一个仓时，在不会被人改的快照上跑（gate.sh --staged 用临时 worktree，单独起的阶段自己拷一份出去跑）。"
  return 1
}
