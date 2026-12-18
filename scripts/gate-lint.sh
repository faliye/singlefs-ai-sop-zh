#!/usr/bin/env bash
# admission: always 判的是此刻全仓的文本，几秒跑完；每一轮门禁都现判，上一轮的结论不替这一轮作保
# run-condition: command gawk
# 门禁自身的门禁：每一条拒绝，都必须同时给出下一步。
# 规则：rules/sop-first.md「每一条拒绝都必须给出下一步」，rules/show-me-test.md「门禁不许假装通过」。
#
# 用法：gate-lint.sh [额外要扫的目录…]
#   GATE_LINT_DIR  要扫的目录（selftest 拿样本喂它用），默认扫本包根；位置参数是额外要扫的目录（gate.sh 拿它传项目登记的门禁目录，默认 .claude/gate.d/）。
#
#   GATE_LINT_BREAK  自证拿它弄坏判据，其余时候不设：anywhere-mark 把 ✗ / ✓ 改回在行里哪都认（旧判法），
#      selftest 的「gate-lint/弄坏开关 anywhere-mark」要在 printrejarrowtext 和 okmarkinnotice 两个样本上判红。
#    item-blind 认不出逐条打出跳过条目的行，selftest 的「gate-lint/弄坏开关 item-blind」要在 skiplisted 样本上判红。
#
# 查五条：「bad 带出路」「die 带出路」「直接打印的拒绝带出路」是拒绝的形态，「成功句报数」「跳过数带逐条」是「通过」的形态。
# 前两条与「成功句报数」「跳过数带逐条」只对 .sh 判，.py 只判「直接打印的拒绝带出路」。
#   bad 带出路：从 bad 那一行起 HOWTO_WINDOW 个非注释行内要有命令位置上的 howto（命令位置见 lib.sh 的 CMD_POS）；
#      注释里的 howto 字样不算。行尾写 `# gate-lint:summary` 的汇总行豁免，不按消息文本猜。
#      窗口在 howto 之前碰到 exit、return、continue、break（引号外、命令位置上），或者碰到行首的 `}`（函数收尾），就到头了：后面的 howto 轮不到这条 bad。
#   die 带出路：出路写在第二个参数起（lib.sh 的 die 交给 howto）；只带一句话、或第二个参数是空串的判红。
#      第一个参数后面直接是 `>&2`、`2>/dev/null` 这类重定向，或 `|| true`、`&&`、`)` 的，也算只带一句话。
#   成功句报数：扫一批对象的脚本，最后一句成功句要带一个在文件里数出来的计数（认哪些写法见 summary_reports_count）；
#      确实不扫对象的单独写一行注释 `# gate-lint:nocount <理由>`，理由至少 8 个字。
#   跳过数带逐条：输出里报了「跳过 N」「没记 N」「作废 N」「没跑 N」「未跑 N」这类数（跳过词紧挨着一个计数）的脚本，
#      同一份脚本里要有一行逐条打出那些条目的输出（跳过词紧挨着一个不是计数的变量，或这一行展开整个数组）；
#      那一行写进文件（> / >>，>&2 与 /dev/stderr 除外）的不算：收尾会删的临时文件里的清单没人看得到。
#      条目由别处逐条打出、这里认不出的，在报数那一行行尾写 `# gate-lint:skip-listed <理由>`，理由至少 8 个字。
#      认不出的不判：printf 的 %s 占位里的数、先拼进变量再打的消息；逐条打的是不是报数的那几样、是不是全打了（或前 N 条加余下条数），它不判。
#   直接打印的拒绝带出路：直接打印的拒绝（`echo "  ✗ …"` / python 的 `print('  ✗ …')`）到下一处拒绝之前要出现「→」，注释行里的「→」不算；
#      循环里的明细行标 `# gate-lint:detail`，汇总行标 `# gate-lint:summary`，两种都要显式写。
#   ✗ / ✓ 只认打印出来那一行的开头：引号之后、缩进与颜色占位（`%s`、`${变量}`、python f 串的 `{RED}`、`\033[…m`）之后紧跟的才算；
#      出路与错误说明正文里提到的 ✗ / ✓（「照它上面打的 ✗ 修」）不算下一处拒绝，也不算最后一句成功句。
#
#   成功句：命令位置上的 ok 接单引号或双引号的参数（`{ ok "…"; }`、`[[ … ]] && { ok '…'; }` 都算）。
#   扫哪些：.sh 与 .py，本包自己那一份 lib.sh（bad、die、howto 的定义处）除外；扫描目录里别的名叫 lib.sh 的照判。
#
# 认不出参数个数的形态（消息是变量、或引号被转义拆开）不判，交给 lib.sh 的运行期兜底。
# 「bad 带出路」管不到的：不看分支，`if …; then bad "x"; fi` 之后无条件的 howto 算出路；几条 bad 共用后面的一句 howto 也算
#   （case 各分支各打一句 bad、esac 之后一句 howto 是正当写法，按分支判会误伤它）；函数收尾的 `}` 缩进着写、不在行首时，窗口会跨进下一个函数。
#   单引号成功句里的 `$n` 不展开，它照样算报了数。
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
preflight "${BASH_SOURCE[0]}" "$@"; set -- ${PREFLIGHT_ARGUMENTS[@]+"${PREFLIGHT_ARGUMENTS[@]}"}

PACKAGE_SCRIPTS_DIRECTORY="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# 默认扫整个包，不只是 scripts/：install.sh 在仓根。
# 样本排除写成相对本次扫描根的前缀：写死成 */fixtures/* 的话，
# 拿样本目录当扫描根跑时会把样本自己全排除掉，自证当场变成摆设。
DEFAULT_SCAN_ROOT="${GATE_LINT_DIR:-$(cd "$PACKAGE_SCRIPTS_DIRECTORY/.." && pwd)}"
SCAN_ROOTS=("$DEFAULT_SCAN_ROOT")
for extra_scan_directory in "$@"; do [[ -d "$extra_scan_directory" ]] && SCAN_ROOTS+=("$(cd "$extra_scan_directory" && pwd)"); done
head1 "门禁自检（每条拒绝都要给出路）"

# HOWTO_WINDOW 是 rules/sop-first.md 写下的那个数（bad 自己那行 + 后面 4 行），是判据的一部分：
# fixtures/gate-lint/farhowto 盯着它，改大改小都会让那个样本变绿，自证当场红。
HOWTO_WINDOW=5

# 命令位置的定义在 lib.sh 的 CMD_POS 一处，两个 lint 共用。
BAD_CALL_PATTERN="$CMD_POS"'bad[[:space:]]'
DIE_CALL_PATTERN="$CMD_POS"'die[[:space:]]'
HOWTO_CALL_PATTERN="$CMD_POS"'howto[[:space:]]'
# 成功句：命令位置上的 ok 接一个带引号的参数（双引号、单引号都算；前面是 `{`、`(`、`&&` 这类的也算）
SUCCESS_CALL_PATTERN="$CMD_POS"'ok[[:space:]]+["'"'"']'
# 「bad 带出路」的窗口到这里为止：bad 之后先走了 exit / return / continue / break，或者到了函数收尾的行首 `}`，后面的 howto 轮不到。
FLOW_LEAVE_PATTERN="$CMD_POS"'(exit|return|continue|break)([[:space:];)}]|$)'
FUNCTION_END_PATTERN='^\}[[:space:]]*(#.*)?$'
# 汇总行豁免只认行尾的显式标记：按消息文本猜的话，把拒绝写成「…检查失败：$n 处」就能永久免检。
SUMMARY_MARKER_PATTERN='#[[:space:]]*gate-lint:summary[[:space:]]*$'
# ✗ / ✓ 只认「打印出来的那一行的开头」：开引号之后，只隔着缩进与颜色占位就是标记。
# 按「行里有没有」认的话，出路写成「照它上面打的 ✗ 修」就被当成下一处拒绝、错误说明里的 ✓ 被当成最后一句成功句，判出假红。
# python 的 f 串里的颜色占位（`print(f"{RED}  ✗ …")`、`{Colors.RED}`）与 shell 的 `${变量}` 同样算占位。
MARK_LINE_START_PATTERN='["'"'"']([[:space:]]|\\n|\\t|%s|\$\{[A-Za-z_][A-Za-z0-9_]*\}|\$[A-Za-z_][A-Za-z0-9_]*|\{[A-Za-z_][A-Za-z0-9_.]*\}|\\(033|e|x1[bB])\[[0-9;]*m)*'
REJECTION_MARK_PATTERN="${MARK_LINE_START_PATTERN}✗"
SUCCESS_MARK_PATTERN="(^|[^A-Za-z0-9_])(echo|printf|say)[[:space:]][^\"']*${MARK_LINE_START_PATTERN}✓"
case "${GATE_LINT_BREAK:-}" in
  '') ;;
  anywhere-mark) REJECTION_MARK_PATTERN='✗'; SUCCESS_MARK_PATTERN='✓' ;;
  item-blind) ;;
  *) die "GATE_LINT_BREAK 的值不认：${GATE_LINT_BREAK}" "只认 anywhere-mark、item-blind；不是在自证里弄坏判据的话，不要设这个变量。" ;;
esac

# die 的第一个参数之后，接着的是这些就算参数列表到头了：行尾、`;`、`}`、`)`、注释、`&` / `|`（`|| true`、`&& …`、`&`）、重定向（`>&2`、`2>/dev/null`）。
DIE_ARGUMENT_LIST_END_PATTERN='^($|[;})#&|]|[0-9]*[<>])'
# 这处 die 只带了一句话（没有第二个参数）吗？
# 认不出来就返回非零 —— 「不判」与「判过」要分开，前者不该悄悄算通过。
die_without_next_step() {
  local remaining_text="${1#*die }" text_after_first_argument=""
  remaining_text="${remaining_text#"${remaining_text%%[![:space:]]*}"}"
  case "$remaining_text" in
    '"'*) text_after_first_argument="${remaining_text#\"}"; [[ "$text_after_first_argument" == *'"'* ]] || return 1; text_after_first_argument="${text_after_first_argument#*\"}" ;;
    "'"*) text_after_first_argument="${remaining_text#\'}"; [[ "$text_after_first_argument" == *"'"* ]] || return 1; text_after_first_argument="${text_after_first_argument#*\'}" ;;
    *)    return 1 ;;                       # 变量或裸词，参数个数认不出，不判
  esac
  text_after_first_argument="${text_after_first_argument#"${text_after_first_argument%%[![:space:]]*}"}"
  # 只带一句话 → 没给出路
  [[ "$text_after_first_argument" =~ $DIE_ARGUMENT_LIST_END_PATTERN ]] && return 0
  # 第二个参数是空串也一样：运行期 `$# -gt 0` 成立，兜底那句不打，
  # 提交者看到的是「→ 怎么办：」后面一片空白。
  case "$text_after_first_argument" in '""'*|"''"*) return 0 ;; esac
  return 1
}

# 成功句报数：nocount 的理由至少几个字
NOCOUNT_REASON_MINIMUM_CHARACTERS=8
# 这一行成功句带没带计数（成功句报数那一条）。计数变量要在同一个文件里累加过，算「报了数」；随便一个变量（$PROJECT_ROOT、$language）不算。
# 认的累加形态：NAME=$(( … ))、(( NAME++ / ++NAME / NAME+= / NAME-= / NAME= … ))、let NAME、NAME=${#数组[@]}、NAME=… wc -l / wc -w / grep -c / ${#数组[@]}，
# python 里 NAME += …（+= 前面有空白：shell 的 NAME+=… 是拼字符串、追加数组，不是计数）、NAME = len( / sum( …。
# 认不出的写法多半让它判红。已知会放过没报数的：失败计数（failure_count 也是累加过的变量，而通过时它恒为 0）、
# 同一行两个赋值时取错名字、heredoc 正文里的 ok 句被当成最后一句——这几样靠 review。
# 「成功句报数」与「跳过数带逐条」认计数变量用同一份：counter_names_in_file。
counter_names_in_file() { # counter_names_in_file → 一行一个在 FILE_LINES 里累加过的变量名（去重）
  printf '%s\n' "${FILE_LINES[@]}" | grep -oE \
      '([A-Za-z_][A-Za-z0-9_]*)=\$\(\(|\(\([[:space:]]*(\+\+|--)?[A-Za-z_][A-Za-z0-9_]*[[:space:]]*(\+\+|--|[-+]=|=[^=])|(^|[^A-Za-z0-9_])let[[:space:]]+"?[A-Za-z_][A-Za-z0-9_]*|([A-Za-z_][A-Za-z0-9_]*)=("?\$\{#[A-Za-z_][A-Za-z0-9_]*\[[@*]\]|[^=].*(wc[[:space:]]+-[lw]|grep[[:space:]]+-[A-Za-z]*c|\$\{#[A-Za-z_][A-Za-z0-9_]*\[[@*]\]))|[A-Za-z_][A-Za-z0-9_]*[[:space:]]+\+=|[A-Za-z_][A-Za-z0-9_]*[[:space:]]*=[[:space:]]*(len|sum)\(' \
    | sed -E 's/^\(\([[:space:]]*(\+\+|--)?//; s/^[^A-Za-z0-9_]?let[[:space:]]+"?//; s/[^A-Za-z0-9_].*$//' | sort -u || true
}
summary_reports_count() { # summary_reports_count <成功句> ；读全局的 FILE_LINES（正在判的那个文件的全部行）
  local summary="$1" counter_name
  [[ "$summary" =~ \$\{#[A-Za-z_][A-Za-z0-9_]*\[[@*]\]\} ]] && return 0
  [[ "$summary" == *'$(('* ]] && return 0
  [[ "$summary" =~ wc[[:space:]]+-[lw]|grep[[:space:]]+-[A-Za-z]*c|\{len\( ]] && return 0
  while IFS= read -r counter_name; do
    [[ -n "$counter_name" ]] || continue
    if [[ "$summary" =~ \$\{?$counter_name([^A-Za-z0-9_]|$) || "$summary" =~ \{$counter_name[}:!] ]]; then return 0; fi
  done < <(counter_names_in_file)
  return 1
}

# 跳过数带逐条：跳过词与紧挨着它的一处展开（中间隔不到 16 个字、不隔引号与 $）。
# 正着写（「跳过 $n」「作废：${#rows[@]}」「没跑 $((total - ran))」）与倒着写（「$n 条跳过」「${n} 个没记」，中间只许量词与「的」）都认。
SKIP_WORD_PATTERN='(没记|跳过|作废|没跑|未跑)'
SKIP_EXPANSION_PATTERN='\$(\(\(|\{#?[A-Za-z_][A-Za-z0-9_]*(\[[@*]\])?|[A-Za-z_][A-Za-z0-9_]*)'
SKIP_ADJACENT_EXPANSION_PATTERN="${SKIP_WORD_PATTERN}[^\$\"']{0,16}${SKIP_EXPANSION_PATTERN}|${SKIP_EXPANSION_PATTERN}\}?[[:space:]]*(条|个|项|份|张|行|处|件)?的?[[:space:]]*${SKIP_WORD_PATTERN}"
# 报数与逐条都只认命令位置上的输出（命令位置见 lib.sh 的 CMD_POS）。
SKIP_OUTPUT_CALL_PATTERN="$CMD_POS"'(ok|say|warn|bad|howto|echo|printf|report_not_run)[[:space:]]'
# 往文件里写：> 或 >> 后面接的不是 &（>&2 是写到 stderr）；2> 这类带 fd 号的不算。/dev/stderr、/dev/stdout 另行放过。
# 只拿输出命令之后、引号里的正文换成占位词的那一段来判。
FILE_WRITE_REDIRECT_PATTERN='(^|[^0-9&<>])>>?[[:space:]]*[^&[:space:]>]'
SKIP_LISTED_MARKER_PATTERN='#[[:space:]]*gate-lint:skip-listed([[:space:]]+(.*))?$'
skip_expansion_kind() { # skip_expansion_kind <跳过词与展开的片段> <计数变量名，一行一个> → 打 count 或 item
  local fragment="$1" counter_names="$2" expansion name
  expansion="\$${fragment#*\$}"
  if [[ "$expansion" == '$(('* || "$expansion" =~ ^\$\{# ]]; then echo count; return 0; fi
  if [[ "$expansion" =~ ^\$\{[A-Za-z_][A-Za-z0-9_]*\[[@*]\] ]]; then echo item; return 0; fi
  [[ "$expansion" =~ ^\$\{?([A-Za-z_][A-Za-z0-9_]*) ]] || { echo item; return 0; }
  name="${BASH_REMATCH[1]}"
  if grep -qxF -- "$name" <<<"$counter_names"; then echo count; else echo item; fi
}

failure_count=0; checked_rejection_count=0; scanned_file_count=0
for scan_root in "${SCAN_ROOTS[@]}"; do
# 装进项目的 SOP 副本不扫：副本里的样本是故意写坏的，项目里单跑这个 lint 时会被当成项目自己的违规。
PACKAGE_FAMILY_NAME="$(package_i18n_value family)"
EXCLUDED_PATH_ARGUMENTS=(-not -path "$scan_root/.git/*" -not -path "$scan_root/scripts/fixtures/*" -not -path "$scan_root/fixtures/*" -not -name "*.case.sh" -not -path "$scan_root/.claude/${PACKAGE_FAMILY_NAME:-singlefs-ai-sop}/*")
while IFS= read -r scanned_file; do
  # 只排本包自己那一份 lib.sh（bad、die、howto 的定义处，按调用点去判会判出假红）；扫描目录里别的 lib.sh 照判。
  [[ "$scanned_file" -ef "$PACKAGE_SCRIPTS_DIRECTORY/lib.sh" ]] && continue
  relative_path="${scanned_file#"$scan_root"/}"
  scanned_file_count=$((scanned_file_count+1))
  mapfile -t FILE_LINES < "$scanned_file"
  # .py 也扫（项目本地的阶段常用 python 写），但只判「直接打印的拒绝带出路」：「bad 带出路」「die 带出路」认的是 lib.sh 的 bad / die，
  # 「成功句报数」认的是 shell 的成功摘要，套到 python 上只会造假红。
  is_shell=0; [[ "$scanned_file" == *.sh ]] && is_shell=1
  heredoc_terminator=""
# 整份文件里没有 bad / die 这几个字的，这一遍一处都判不到，不逐行走。
if [[ $is_shell -eq 1 ]] && grep -qE 'bad[[:space:]]|die[[:space:]]' "$scanned_file"; then
  for ((line_index=0; line_index<${#FILE_LINES[@]}; line_index++)); do
    line="${FILE_LINES[$line_index]}"
    # heredoc 体不是代码：脚本里用 heredoc 生成「故意写坏的样本」是正当写法，按代码读会把样本内容当成真实拒绝。
    if [[ -n "$heredoc_terminator" ]]; then
      [[ "$line" == "$heredoc_terminator" || "$line" =~ ^[[:space:]]*"$heredoc_terminator"[[:space:]]*$ ]] && heredoc_terminator=""
      continue
    fi
    # 注释行先跳过，再判 heredoc：反过来写的话，注释里一句 `# 用法：python3 - <<PY`
    # 就把这一行之后的整个文件当成 heredoc 体，一条拒绝都不再检查。
    [[ "$line" == *'#'* && "$line" =~ ^[[:space:]]*# ]] && continue        # 注释里的拒绝不算
    if [[ "$line" == *'<<'* && "$line" =~ $HEREDOC_RE ]]; then
      heredoc_terminator="${BASH_REMATCH[2]}"
    fi
    # 算术展开不是命令位置：`bad=$((bad + 1))` 里的 `bad ` 紧跟在 `(` 后面，按 CMD_POS 读就成了一处「拒绝」。
    # 配对的 `))` 只在 `$((` 之后找：在整行里找第一个 `))` 的话，`if ((ok_count)); then …; pass_count=$((pass_count+1)); fi`
    # 切完之后不变短，当场无限循环。每轮删掉一整对 `$(( … ))`，长度严格递减，一定停得下来。
    while :; do
      text_before_arithmetic="${line%%'$(('*}"
      [[ "$text_before_arithmetic" == "$line" ]] && break              # 没有 $((
      text_after_arithmetic_start="${line#*'$(('}"
      [[ "$text_after_arithmetic_start" == *'))'* ]] || break              # 没有配对的 ))
      line="$text_before_arithmetic${text_after_arithmetic_start#*'))'}"
    done

    # 先按字面筛再跑正则：两条判据都要行里有 bad / die 这几个字，没有的行不用编正则。
    [[ "$line" == *bad* || "$line" == *die* ]] || continue
    if [[ "$line" == *die* && "$line" =~ $DIE_CALL_PATTERN ]] && die_without_next_step "$line"; then
      checked_rejection_count=$((checked_rejection_count+1))
      bad "$relative_path:$((line_index+1))  拒绝但没有出路（die 只带了一句话）"
      say "        ${FILE_LINES[$line_index]}"
      howto "给这处 die 补上第二个参数，写清提交者下一步做什么：" \
            "die \"卡在哪了\" \"下一步做什么\"" \
            "die 是 bad + exit，同样是拒绝——rules/sop-first.md 不给它开例外。"
      failure_count=$((failure_count+1))
      continue
    fi

    [[ "$line" =~ $BAD_CALL_PATTERN ]] || continue
    text_after_bad_call="${line#*"${BASH_REMATCH[0]}"}"
    [[ "$line" =~ $SUMMARY_MARKER_PATTERN ]] && continue           # 汇总行豁免：行尾带 # gate-lint:summary 的那一行
    checked_rejection_count=$((checked_rejection_count+1))
    has_next_step=0; window_line_count=0
    # 从 bad 自己那行起：bad "x"; howto 合法
    for ((window_line_index=line_index; window_line_count<HOWTO_WINDOW && window_line_index<${#FILE_LINES[@]}; window_line_index++)); do
      # 注释行不占窗口名额：在 bad 与 howto 之间写注释解释缘由是合法的，
      # 但注释里出现 howto 字样不算出路
      [[ "${FILE_LINES[$window_line_index]}" =~ ^[[:space:]]*# ]] && continue
      window_line_count=$((window_line_count+1))
      window_text="${FILE_LINES[$window_line_index]}"
      [[ $window_line_index -eq $line_index ]] && window_text="$text_after_bad_call"
      [[ "$window_text" =~ $HOWTO_CALL_PATTERN ]] && { has_next_step=1; break; }
      # 先走掉了（exit、return 这类）或到了函数收尾，后面的 howto 不是这条 bad 的出路。引号里的字先挖掉：消息里写着「; exit」不算走掉。
      [[ $window_line_index -ne $line_index && "$window_text" =~ $FUNCTION_END_PATTERN ]] && break
      text_outside_quotes="$window_text"
      while [[ "$text_outside_quotes" =~ \"[^\"]*\"|\'[^\']*\' ]]; do text_outside_quotes="${text_outside_quotes/"${BASH_REMATCH[0]}"/Q}"; done
      [[ "$text_outside_quotes" =~ $FLOW_LEAVE_PATTERN ]] && break
    done
    if [[ $has_next_step -eq 0 ]]; then
      bad "$relative_path:$((line_index+1))  拒绝但没有 howto"
      say "        ${FILE_LINES[$line_index]}"
      howto "从这条拒绝起 $HOWTO_WINDOW 行内加一句 howto \"...\"，写清楚提交者下一步做什么。" \
            "不知道写什么，说明这条检查的判据自己也还没想清楚。"
      failure_count=$((failure_count+1))
    fi
  done

fi   # ← 「bad 带出路」「die 带出路」到此为止，只对 shell 脚本判

  # ── 直接打印的拒绝，也要给出路 ───────────────────────
  # 窗口是「这一处拒绝到下一处拒绝之间（或到文件末）」，不是 5 行：python 的拒绝常常先打一句 ✗、
  # 再用一个循环逐条列明细、最后才给出路。
  # heredoc 体默认不当代码读（那是生成样本用的），但解释器 heredoc（`python3 - <<'PY'`）里的 print
  # 是真的会打给提交者看的：这一遍只对解释器 heredoc 的体照读。
  rejection_line_indexes=()
  print_pass_heredoc_terminator=""; heredoc_body_is_interpreter_code=0
  # 整份文件里没有 ✗ 的，这一遍一处都判不到，不逐行走。
  file_line_count_for_print_pass=${#FILE_LINES[@]}
  grep -qF '✗' "$scanned_file" || file_line_count_for_print_pass=0
  for ((line_index=0; line_index<file_line_count_for_print_pass; line_index++)); do
    line="${FILE_LINES[$line_index]}"
    if [[ -n "$print_pass_heredoc_terminator" ]]; then
      if [[ "$line" == "$print_pass_heredoc_terminator" || "$line" =~ ^[[:space:]]*"$print_pass_heredoc_terminator"[[:space:]]*$ ]]; then print_pass_heredoc_terminator=""; heredoc_body_is_interpreter_code=0; continue; fi
      [[ $heredoc_body_is_interpreter_code -eq 1 ]] || continue
    elif [[ $is_shell -eq 1 ]] && [[ "$line" == *'<<'* ]] && [[ ! "$line" =~ ^[[:space:]]*# ]] && [[ "$line" =~ $HEREDOC_RE ]]; then
      print_pass_heredoc_terminator="${BASH_REMATCH[2]}"
      heredoc_body_is_interpreter_code=0
      [[ "$line" =~ (python3?|perl|node|gawk|awk)[[:space:]] ]] && heredoc_body_is_interpreter_code=1
      continue
    fi
    [[ "$line" == *✗* ]] || continue
    [[ "$line" =~ ^[[:space:]]*# ]] && continue
    [[ "$line" =~ $REJECTION_MARK_PATTERN ]] || continue
    [[ "$line" =~ (echo|printf|print\() ]] || continue
    rejection_line_indexes+=("$line_index")
  done
  for ((rejection_index=0; rejection_index<${#rejection_line_indexes[@]}; rejection_index++)); do
    line_index="${rejection_line_indexes[$rejection_index]}"
    [[ "${FILE_LINES[$line_index]}" =~ $SUMMARY_MARKER_PATTERN ]] && continue
    [[ "${FILE_LINES[$line_index]}" =~ '#'[[:space:]]*gate-lint:detail ]] && continue
    checked_rejection_count=$((checked_rejection_count+1))
    window_end_index=${#FILE_LINES[@]}; [[ $((rejection_index+1)) -lt ${#rejection_line_indexes[@]} ]] && window_end_index="${rejection_line_indexes[$((rejection_index+1))]}"
    has_next_step=0
    for ((window_line_index=line_index; window_line_index<window_end_index; window_line_index++)); do
      # 注释行里的「→」不是打给提交者看的出路
      [[ "${FILE_LINES[$window_line_index]}" =~ ^[[:space:]]*# ]] && continue
      [[ "${FILE_LINES[$window_line_index]}" == *→* || "${FILE_LINES[$window_line_index]}" == *怎么办* ]] && { has_next_step=1; break; }
      [[ "${FILE_LINES[$window_line_index]}" =~ $HOWTO_CALL_PATTERN ]] && { has_next_step=1; break; }
    done
    if [[ $has_next_step -eq 0 ]]; then
      bad "$relative_path:$((line_index+1))  拒绝但没有出路（直接打印的 ✗，到下一处拒绝之前没有「→」）"
      say "        ${FILE_LINES[$line_index]}"
      howto "在这条拒绝后面补一行出路，例： echo '     → 怎么办：<下一步做什么>'" \
            "循环里逐条列明细的那种行，在行尾标 # gate-lint:detail（出路写在它的汇总上）；" \
            "汇总行标 # gate-lint:summary。两种豁免都要显式写出来。"
      failure_count=$((failure_count+1))
    fi
  done

if [[ $is_shell -eq 1 ]]; then
  # ── 成功句报数：成功摘要要报出检查了多少项 ───────────────────────
  # 这里不许用 `… | grep -q`：grep 找到就退出，上游 printf 写不完拿 SIGPIPE，pipefail 下整个管道退 141、
  # 条件当假——文件大过管道缓冲（64 KiB）就静默不判了。grep -c 会读完全部输入。
  loop_count="$(printf '%s\n' "${FILE_LINES[@]}" | grep -cE 'while[[:space:]]+.*read|for[[:space:]]+[A-Za-z_]+[[:space:]]+in|find[[:space:]]' || true)"
  # nocount 只认单独一行的注释：写在代码里、字符串里的不算豁免（按子串认的话，一句 echo 里提到它就免检了）。
  nocount_exempt=0
  for ((line_index=0; line_index<${#FILE_LINES[@]}; line_index++)); do
    [[ "${FILE_LINES[$line_index]}" == *gate-lint:nocount* ]] || continue
    [[ "${FILE_LINES[$line_index]}" =~ ^[[:space:]]*#[[:space:]]*gate-lint:nocount([[:space:]]+(.*))?$ ]] || continue
    nocount_reason="${BASH_REMATCH[2]}"
    nocount_reason="${nocount_reason%"${nocount_reason##*[![:space:]]}"}"
    if (( ${#nocount_reason} >= NOCOUNT_REASON_MINIMUM_CHARACTERS )); then nocount_exempt=1; continue; fi
    checked_rejection_count=$((checked_rejection_count+1))
    bad "$relative_path:$((line_index+1))  gate-lint:nocount 的理由不到 $NOCOUNT_REASON_MINIMUM_CHARACTERS 个字（「$nocount_reason」），不算豁免"
    howto "写清为什么这个脚本不扫一批对象，至少 $NOCOUNT_REASON_MINIMUM_CHARACTERS 个字：# gate-lint:nocount <理由>；" \
          "说不出理由，就在成功那句里报出检查了多少项。"
    failure_count=$((failure_count+1))
  done
  if [[ "$loop_count" -gt 0 && "$nocount_exempt" -eq 0 ]]; then
    # 只对报了成功的脚本判；一个字都不说的脚本是另一类问题，这里不判。
    # 判的是最后一句成功句：任一句成功句带任一个变量就算报了数的话，前面一句「扫描 $ROOT」就能替没报数的总结句作保。
    # 成功句以反斜杠续行的（printf 的格式串一行、参数下一行），连同续行一起算那一句。
    summary_line_number=0; summary_line=""
    for ((line_index=0; line_index<${#FILE_LINES[@]}; line_index++)); do
      [[ "${FILE_LINES[$line_index]}" == *ok* || "${FILE_LINES[$line_index]}" == *✓* ]] || continue
      [[ "${FILE_LINES[$line_index]}" =~ ^[[:space:]]*# ]] && continue
      # 成功句是命令位置上的 ok（见 SUCCESS_CALL_PATTERN）：(( failure_count == 0 )) && ok "…"、{ ok "…"; }、ok '…' 都是成功句
      if [[ "${FILE_LINES[$line_index]}" =~ $SUCCESS_CALL_PATTERN || "${FILE_LINES[$line_index]}" =~ $SUCCESS_MARK_PATTERN ]]; then
        summary_line_number=$((line_index+1)); summary_line="${FILE_LINES[$line_index]}"
        for ((continuation_line_index=line_index; continuation_line_index+1<${#FILE_LINES[@]}; continuation_line_index++)); do
          [[ "${FILE_LINES[$continuation_line_index]}" == *\\ ]] || break
          summary_line+=$'\n'"${FILE_LINES[$((continuation_line_index+1))]}"
        done
      fi
    done
    if [[ -n "$summary_line" ]] && ! summary_reports_count "$summary_line"; then
      checked_rejection_count=$((checked_rejection_count+1))
      bad "$relative_path:$summary_line_number  成功摘要没报出检查了多少项（判的是文件里最后一句成功句）——扫到 0 项也会报绿"
      say "        $summary_line"
      howto "在成功那句里带上计数，例： ok \"检查通过（共 \$checked 项）\"，并让它真的在循环里累加（checked=\$((checked+1))）；" \
            "认得出的计数：在这个文件里累加过的变量、\${#数组[@]}、算术展开、行内的 wc -l / wc -w / grep -c、python 的 {len(…)} 或累加过的名字。" \
            "确实不扫对象的脚本，单独写一行注释 # gate-lint:nocount <理由>（至少 $NOCOUNT_REASON_MINIMUM_CHARACTERS 个字）显式豁免（rules/show-me-test.md）。"
      failure_count=$((failure_count+1))
    fi
  fi

  # ── 跳过数带逐条：报了跳过、没记、作废这类数的脚本，同一份里要逐条打出那些条目 ───────────────────────
  # heredoc 体一律不算（解释器 heredoc 里的输出也不算：.py 本来就不判这一条）；注释行不算。
  # 整份文件里没有跳过词的，这一遍一处都判不到：不取计数变量名，不逐行走。
  file_line_count_for_skip_pass=${#FILE_LINES[@]}
  if grep -qE "$SKIP_WORD_PATTERN" "$scanned_file"; then file_counter_names="$(counter_names_in_file)"; else file_counter_names=""; file_line_count_for_skip_pass=0; fi
  skip_count_line_number=0; skip_count_line=""; has_skip_item_output=0; skip_pass_heredoc_terminator=""
  for ((line_index=0; line_index<file_line_count_for_skip_pass; line_index++)); do
    line="${FILE_LINES[$line_index]}"
    if [[ -n "$skip_pass_heredoc_terminator" ]]; then
      if [[ "$line" =~ ^[[:space:]]*"$skip_pass_heredoc_terminator"[[:space:]]*$ ]]; then skip_pass_heredoc_terminator=""; fi
      continue
    fi
    if [[ "$line" == *'#'* && "$line" =~ ^[[:space:]]*# ]]; then continue; fi
    if [[ "$line" == *'<<'* && "$line" =~ $HEREDOC_RE ]]; then skip_pass_heredoc_terminator="${BASH_REMATCH[2]}"; fi
    if [[ "$line" != *没记* && "$line" != *跳过* && "$line" != *作废* && "$line" != *没跑* && "$line" != *未跑* ]]; then continue; fi
    if [[ ! "$line" =~ $SKIP_OUTPUT_CALL_PATTERN ]]; then continue; fi
    # 往文件里写只看输出命令之后、引号外的那一段：前面 (( n > 0 )) 里的 > 与消息正文里的 > 都不是重定向。
    # 引号里的整段换成一个占位词 Q，重定向的目标写在引号里（>> "$log"）照样认得出。
    output_call_text="${line#*"${BASH_REMATCH[0]}"}"
    output_call_text_outside_quotes="$(sed -E "s/\"[^\"]*\"/Q/g; s/'[^']*'/Q/g" <<<"$output_call_text")"
    line_reports_skip_count=0; line_lists_skip_items=0
    while IFS= read -r skip_fragment; do
      [[ -n "$skip_fragment" ]] || continue
      if [[ "$(skip_expansion_kind "$skip_fragment" "$file_counter_names")" == count ]]; then line_reports_skip_count=1; else line_lists_skip_items=1; fi
    done < <(grep -oE "$SKIP_ADJACENT_EXPANSION_PATTERN" <<<"$line" || true)
    if [[ "$line" =~ \$\{[A-Za-z_][A-Za-z0-9_]*\[[@*]\] ]]; then line_lists_skip_items=1; fi
    if [[ "$output_call_text_outside_quotes" =~ $FILE_WRITE_REDIRECT_PATTERN && "$output_call_text" != *'>'*/dev/stderr* && "$output_call_text" != *'>'*/dev/stdout* ]]; then line_lists_skip_items=0; fi
    if [[ "${GATE_LINT_BREAK:-}" == item-blind ]]; then line_lists_skip_items=0; fi
    if [[ $line_lists_skip_items -eq 1 ]]; then has_skip_item_output=1; fi
    [[ $line_reports_skip_count -eq 1 ]] || continue
    if [[ "$line" =~ $SKIP_LISTED_MARKER_PATTERN ]]; then
      skip_listed_reason="${BASH_REMATCH[2]}"
      skip_listed_reason="${skip_listed_reason%"${skip_listed_reason##*[![:space:]]}"}"
      if (( ${#skip_listed_reason} >= NOCOUNT_REASON_MINIMUM_CHARACTERS )); then continue; fi
      checked_rejection_count=$((checked_rejection_count+1))
      bad "$relative_path:$((line_index+1))  gate-lint:skip-listed 的理由不到 $NOCOUNT_REASON_MINIMUM_CHARACTERS 个字（「$skip_listed_reason」），不算豁免"
      howto "写清那些条目在哪逐条打出来、为什么这里认不出，至少 $NOCOUNT_REASON_MINIMUM_CHARACTERS 个字：# gate-lint:skip-listed <理由>；" \
            "说不出在哪，就在这份脚本里逐条打出那些条目。"
      failure_count=$((failure_count+1))
      continue
    fi
    if [[ $skip_count_line_number -eq 0 ]]; then skip_count_line_number=$((line_index+1)); skip_count_line="$line"; fi
  done
  if [[ $skip_count_line_number -gt 0 && $has_skip_item_output -eq 0 ]]; then
    checked_rejection_count=$((checked_rejection_count+1))
    bad "$relative_path:$skip_count_line_number  报了跳过、没记、作废这类数，同一份脚本里没有逐条打出那些条目的输出"
    say "        $skip_count_line"
    howto "在输出里逐条打出这些条目（条目多的打前 N 条，余下报条数），例： say \"  跳过 \$file：\$reason\"，或 printf '  跳过 %s\\n' \"\${skipped_files[@]:0:20}\"；" \
          "只写进收尾会删的临时文件不算打出（rules/show-me-test.md「门禁不许假装通过」）。" \
          "条目已在别处逐条打出、这里认不出的，在报数那一行行尾写 # gate-lint:skip-listed <在哪打出、为什么认不出>（至少 $NOCOUNT_REASON_MINIMUM_CHARACTERS 个字）。"
    failure_count=$((failure_count+1))
  fi
fi   # ← 「成功句报数」「跳过数带逐条」到此为止，只对 shell 脚本判
done < <(find "$scan_root" \( -name '*.sh' -o -name '*.py' \) "${EXCLUDED_PATH_ARGUMENTS[@]}" | sort)
done

say ""
if [[ $failure_count -gt 0 ]]; then
  bad "门禁自检失败：$failure_count 处（共 $scanned_file_count 个脚本、$checked_rejection_count 条拒绝）"   # gate-lint:summary
  exit 1
fi
if [[ $scanned_file_count -eq 0 ]]; then
  warn "一个 .sh、.py 都没扫到（扫了 ${#SCAN_ROOTS[@]} 个目录：${SCAN_ROOTS[*]}），本阶段无对象可判"
  exit 77
fi
ok "门禁自检通过：$scanned_file_count 个脚本（.sh 与 .py）、$checked_rejection_count 条拒绝都带了出路"
