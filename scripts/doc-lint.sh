#!/usr/bin/env bash
# admission: always 判的是此刻全仓的文本，几秒跑完；每一轮门禁都现判，上一轮的结论不替这一轮作保
# run-condition: command git gawk
# 文档铁律的自动检查。rules/writing-discipline.md 和它分出去的 design-doc、kb 两篇靠这个脚本强制，不靠自觉。
#
#   bash scripts/doc-lint.sh [项目根]
#   bash scripts/doc-lint.sh --not-impl    只报本语言没实现的检查，一行一条，退 0（gate.sh 收进汇总的未实现清单）
#   DOC_LINT_LANG=<语言>    只给 scripts/selftest.sh 用，设了就自报（见「语言」一段）
#   DOC_LINT_VERBOSE=1      逐份报结果，列出跳过的文件与编号引用的全量清单
#   DOC_LINT_BREAK=<项>     只给 scripts/selftest.sh 弄坏判据用，其余时候不设：
#                           read-once-copy-only  K 的项目那一路只认副本里的规则，开会话读一次登记的项目本地规则也报悬空；
#                                                样本 projreadoncelocal 判红
#                           worker-exit          逐文件判的每个并行块一开始就退出；回读发现块没写出计数，整道红：
#                                                样本 good 判红「并行判的 … 个块没跑完」
#                           quote-blind          kb 与规范文本之外的 .md 不再挖掉「」里的原话；样本 quotedok 判红
# 退出码：0 通过；1 判红或判不了；77 一份 .md 都没检查到（本阶段无对象可判）。
#
# 检查 A–M（判据与堵过的绕法写在各段代码旁）：
#   A   正文（「## 历史版本」之前）的历史陈述与就地废弃标注
#   A2  围栏配对；「## 历史版本」之后不许再开节——任一不成立，其后内容躲开全部扫描
#   B   CLAUDE.md、rules/*.md 不留历史节；B2 agents/*.md 同样不留，且 frontmatter 的 name 与文件名一致、有 description
#   B3  GLOSSARY.md 的说明列三语并列（zh<br>en<br>ja）
#   C   kb/*.md 以「## 历史版本」收尾；有 .claude/history-carriers 时只判登记的，没登记的不许有这一节。INDEX.md 不判
#   D   kb 与规范文本（CLAUDE.md、rules/、agents/、skills/*/SKILL.md）的 D-1 位置指代、D-2 自指称呼；D-3 kb 的时间指代
#   E   kb 引用的不变量编号（I-<类>.<号>）要有定义；F 编号只许一处登记位；G 引用带简称且与登记位一致；H 反复出现（≥3 次）的编号形状要登记
#       F、G、H 按语言各判各的：kb 文件按语言后缀（.zh.md、.en.md、.ja.md，不带后缀算默认语言）分组，成功句报每组份数
#   I   给人读的 .md 里翻译腔、古风腔、过度解释的固定构式
#   J   .claude/doc-lint-exclude 的排除项带理由、指向真实目录、真排到了东西
#   K   rules/*.md 与 @ 引用逐项相等；项目里开会话读一次登记的名字，在副本或项目本地的 .claude/rules/ 里有一份就不算悬空
#   L   .claude/warnings/ 的警告记录：目录下每一份的文件名都是 YYYY-MM-DD.md、日历上有那一天且不晚于今天，每个 ## 小节四项齐全
#   M   历史条目的 `### 日期` 与「实测（日期）」不许是编的（日历上没有、早于起点出宽限、晚于今天）
# A、D、I 是词表型，只在有词表的语言上跑（日文另有 D-1、D-2），别的报未实现。围栏（``` 与 ~~~）里的内容不查（那是示例）。
# 编译目录（带 CACHEDIR.TAG 的目录）里的 .md 不查，计进「跳过」并逐份列出。
#
# 文件头 5 行内独占一行的两张牌：
#   <!-- doc-lint:rule-definition -->   规则定义文件：正文照查，只把反引号与「」里的举例在比对词表前挖掉
# kb 与规范文本之外的 .md（records/ 这类）不用贴牌：「」里照抄的原话不比对历史陈述与文风两张词表（I 与 A），「」外照查。
#   <!-- doc-lint:history-registry -->  kb 里全篇是历史登记的文件（一条一节、节内就是完整历史）：A、D-1、D-2、I 从第一个 `## ` 起不判，
#                                       等于把 body_of 的停机点从历史节挪到第一个 `## `；D-3、C、E–H、A2 照判，它们不读 body_of 的输出

source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
preflight "${BASH_SOURCE[0]}" "$@"; set -- ${PREFLIGHT_ARGUMENTS[@]+"${PREFLIGHT_ARGUMENTS[@]}"}
case "${DOC_LINT_BREAK:-}" in
  ""|read-once-copy-only|worker-exit|quote-blind) ;;
  *) die "DOC_LINT_BREAK 的值不认：${DOC_LINT_BREAK}" "只认 read-once-copy-only、worker-exit 与 quote-blind；不是在自证里弄坏判据的话，不要设这个变量。" ;;
esac

# `--not-impl` 要在解析项目根之前认出来，不然它被当成项目根拒掉；项目根换成本包目录，这一支跑不到扫描。
NOT_IMPLEMENTED_LIST_ONLY=0
if [[ "${1:-}" == --not-impl ]]; then
  NOT_IMPLEMENTED_LIST_ONLY=1
  set -- "$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
fi

PROJECT_ROOT="${1:-$(project_root)}"
[[ -d "$PROJECT_ROOT" ]] || die "找不到项目根：$PROJECT_ROOT" \
  "把项目根作为第一个参数传进来： bash scripts/doc-lint.sh <项目根>"
# 换成绝对路径：kb 目录登记拼出的是绝对路径，项目根是相对路径时 kb 文件一份都认不出，kb 专属的几条静默不判。
PROJECT_ROOT="$(cd "$PROJECT_ROOT" && pwd)"
# 削掉末尾斜杠：带 `/` 时 EXCLUDED_PATH_ARGUMENTS 里的 `$PROJECT_ROOT//<目录>/*` 一个都匹配不上，排除静默失效，输出看不出区别。
if [[ "$PROJECT_ROOT" != "/" ]]; then PROJECT_ROOT="${PROJECT_ROOT%/}"; fi

temporary_directory="$(mktemp -d)"; trap 'rm -rf "$temporary_directory"' EXIT

# 日期下界取被查项目第一个提交，拿不到（样本目录、没有 .git 的副本、浅克隆）用本包的；判据在 lib.sh 的 date_out_of_range。
PROJECT_START_DATE="$(project_start_date "$PROJECT_ROOT")"; PROJECT_START_DATE="${PROJECT_START_DATE:-$SOP_START_DATE}"
require_date_arithmetic
DATE_TODAY_CACHED="$(latest_today)"; DATE_LOWER_BOUND_CACHED="$(date_lower_bound "$PROJECT_START_DATE")"   # 日期检查逐行判，今天与下界只算一次

# 不扫 $PROJECT_ROOT/scripts/fixtures/（故意写坏的样本，selftest.sh 拿去证明检查会红）与 $PROJECT_ROOT/.claude/<族名>/
# （装进来的副本，由上游门禁管；项目侧再扫会与项目 kb 的编号撞成假红）。
# 两条都写成相对本次项目根的路径：写成 */…/* 的话 selftest 拿样本目录当项目根跑时样本全被跳过，自证成了摆设，
# 扫描范围也会随包所在的路径变。
EXCLUDED_PATH_ARGUMENTS=(-not -path "$PROJECT_ROOT/scripts/fixtures/*")
PACKAGE_FAMILY_NAME="$(package_i18n_value family)"
EXCLUDED_PATH_ARGUMENTS+=(-not -path "$PROJECT_ROOT/.claude/${PACKAGE_FAMILY_NAME:-singlefs-ai-sop}/*")

# ── kb 目录登记（rules/kb-discipline.md）────────────────
# 项目把 kb 文本（不变量、决策、实验这类）挪出 .claude/kb/ 时，登记项目根的 .claude/kb-directories（kb_directories，lib.sh）：
# 一行一条，相对项目根，`#` 后写理由；没有这份文件时，kb 文件按路径认：任何 */kb/*.md。登记的目录指向不存在的路径判红。
KB_DIRECTORIES=()
kb_directories_text="$(kb_directories "$PROJECT_ROOT")"
if [[ -n "$kb_directories_text" ]]; then mapfile -t KB_DIRECTORIES <<< "$kb_directories_text"; fi
is_kb_path() { # is_kb_path <路径> → 0 表示它在 kb 范围内（不管后缀）；登记了就按登记的目录判，没登记按 */kb/* 的老规矩
  local path="$1"
  if ((${#KB_DIRECTORIES[@]})); then
    local kb_directory
    for kb_directory in "${KB_DIRECTORIES[@]}"; do
      [[ "$path" == "$kb_directory"/* || "$path" == "$kb_directory" ]] && return 0
    done
    return 1
  fi
  [[ "$path" == */kb/* ]]
}
# agent 定义只住两处、各只算那一层：项目的 .claude/agents/<名>.md，本包自己的 agents/<名>.md。
# 别的目录叫 agents/ 的（研究脚本的说明这类）不是定义，不按定义判。
is_agent_definition_path() { # is_agent_definition_path <绝对路径> → 0 表示它是 agent 定义（含 INDEX.md）
  local relative_path="${1#"$PROJECT_ROOT"/}" file_name_under_agents
  case "$relative_path" in
    .claude/agents/*.md) file_name_under_agents="${relative_path#.claude/agents/}" ;;
    agents/*.md)         file_name_under_agents="${relative_path#agents/}" ;;
    *) return 1 ;;
  esac
  [[ "$file_name_under_agents" != */* ]]
}
is_kb_markdown() { [[ "$1" == *.md ]] && is_kb_path "$1"; } # is_kb_markdown <路径> → 0 表示它是 kb 范围内的 .md
kb_markdown_files() { # kb 范围内全部 .md 的绝对路径，排除表与 fixtures/副本照旧挡在外面
  if ((${#KB_DIRECTORIES[@]})); then
    local kb_directory
    for kb_directory in "${KB_DIRECTORIES[@]}"; do
      find "$kb_directory" -name '*.md' -not -path '*/.git/*' "${EXCLUDED_PATH_ARGUMENTS[@]}"
    done | sort
  else
    find "$PROJECT_ROOT" -path '*/kb/*.md' -not -path '*/.git/*' "${EXCLUDED_PATH_ARGUMENTS[@]}" | sort
  fi
}

# ── 语言 ────────────────────────────────────────────────
# 判据（历史陈述的词、历史节标题、指代词表）全是语言相关的字面量，按本包 I18N 的 this= 取，读不到按 zh。
# 没有词表的语言，词表型检查显式报未实现，不静默通过（rules/show-me-test.md「门禁不许假装通过」）：照翻词表会误拒，误拒比漏检更糟。
# DOC_LINT_LANG 只给 scripts/selftest.sh 用：样本是中文写的、逐字节复制进每个语言仓，样本的语言是样本的属性，不是仓的属性。
# 拿它跑真实项目等于换判据，所以设了就打印出来。
# `|| true`：I18N 不在时 sed 退 2，set -e 会当场把脚本带走、一个字都不打。
PACKAGE_LANGUAGE="$(package_i18n_value this)"
LANGUAGE_FORCED=0
DOCUMENT_LANGUAGE="$PACKAGE_LANGUAGE"
if [[ -n "${DOC_LINT_LANG:-}" ]]; then DOCUMENT_LANGUAGE="$DOC_LINT_LANG"; LANGUAGE_FORCED=1; fi
[[ -n "$DOCUMENT_LANGUAGE" ]] || DOCUMENT_LANGUAGE=zh

# 混合语言项目按文件后缀选判据；没有语言后缀的文件仍按规范包语言。
set_document_language() {
  DOCUMENT_LANGUAGE="$1"
  case "$DOCUMENT_LANGUAGE" in
    zh) HISTORY_HEADING='## 历史版本'
        WARNING_RECORD_ITEMS=('**提议**' '**异议**' '**已知风险**' '**结果**') ;;
    en) HISTORY_HEADING='## Revision history'
        WARNING_RECORD_ITEMS=('**Proposal**' '**Objection**' '**Known risk**' '**Outcome**') ;;
    ja) HISTORY_HEADING='## 改訂履歴'
        WARNING_RECORD_ITEMS=('**提案**' '**異議**' '**既知のリスク**' '**結末**') ;;
    *)  HISTORY_HEADING='## 历史版本'
        WARNING_RECORD_ITEMS=('**提议**' '**异议**' '**已知风险**' '**结果**') ;;
  esac
  
  # 词表型检查（A、D、I）只有中文词表，不给别的语言硬造：这类判据拿字形黑名单判语义，中文这套是按撞到的假红逐个补出来的，
  # 再造两套等于假红面乘三。结构型检查（围栏、历史节的有无与位置、编号治理）所有语言照跑。
  WORDLIST=0
  [[ "$DOCUMENT_LANGUAGE" == zh ]] && WORDLIST=1
  # 位置指代与自称（D-1、D-2）另算一档：日文指文档位置的是「上記」「前述」「本節」这类专用词，平常说话不这么用，
  # 照中文的收法（左边只认句首、标点与助词）换几个词就判得了；英文的 above / below / this section 满篇都是正常用法，照翻就是假红，没有这一档。
  REFERENCE_WORDLIST=0
  case "$DOCUMENT_LANGUAGE" in zh|ja) REFERENCE_WORDLIST=1 ;; esac
  
  case "$DOCUMENT_LANGUAGE" in
    en) HISTORY_HEADING_PATTERN='## (Revision history|Historical Versions)' ;;
    ja) HISTORY_HEADING_PATTERN='## (改訂履歴|履歴バージョン)' ;;
    *) HISTORY_HEADING_PATTERN="$HISTORY_HEADING" ;;
  esac
}
DEFAULT_DOCUMENT_LANGUAGE="$DOCUMENT_LANGUAGE"
set_document_language "$DEFAULT_DOCUMENT_LANGUAGE"

# --not-impl：哪几条依赖词表只在这一处判，gate.sh 不再自己判语言。
if [[ $NOT_IMPLEMENTED_LIST_ONLY -eq 1 ]]; then
  if [[ $WORDLIST -eq 1 ]]; then exit 0; fi
  if [[ $REFERENCE_WORDLIST -eq 1 ]]; then
    printf '%s\n' "文档铁律的词表型检查（$DOCUMENT_LANGUAGE）：历史陈述、kb 的时间指代、文风——本语言没有词表"
  else
    printf '%s\n' "文档铁律的词表型检查（$DOCUMENT_LANGUAGE）：历史陈述、kb 的指代与自称、文风——本语言没有词表"
  fi
  exit 0
fi

# 违规模式：正则 → 为什么违规
# ⚠️ 每条模式后面那句违规说明都要不一样：共用一句的话，样本一条 want 就盖住几条，删掉其中任一条都不会红。
# ⚠️ 方括号集合里不许用 \] \[ 转义：POSIX 里括号内的反斜杠是字面量，'[〕】\]]' 从来不命中。
#    要收进 ] 就放在集合首位 '[]〕】]'，要收进 [ 直接写 '[[〔【]'；fixtures/doc-lint/histstate 盯着它。
HISTORY_STATEMENT_PATTERNS=(
  # 前一个字不是 ~：三个及以上的 ~ 连写（~~~ 围栏行、分隔线）不是删除线
  '\(^\|[^~]\)~~[^~]'          '正文不许用删除线标注废弃，直接删掉并写进「历史版本」'
  '[[〔【]已废弃[]〕】]'         '正文不许用方括号就地标注（〔已废弃〕这类），删掉旧内容并写进「历史版本」'
  '[（〔【(]已废弃'              '正文不许用圆括号就地标注（（已废弃…这类），删掉旧内容并写进「历史版本」'
  '[（(][[:space:]]*原为'        '正文不许写"（原为 <旧值>）"，直接改成现行值'
  '[^还复恢化]原先[^前]'         '正文不许写"原先 <旧值>"，直接改成现行值'
  '以前[叫是][^否]'              '正文不许写"以前叫/是 <旧值>"，直接改成现行值'
  '之前[叫][^否]'                '正文不许写"之前叫 <旧名>"，直接改成现行值'
  '曾经[叫是]'                   '"曾经叫/是"只能出现在「历史版本」节内'
  # 前缀只认本 SOP 的编号（D 决策 / E 实验 / C 欠检查 / I 不变量 / A 前提 / O oracle）：写成 [A-Z]… 的话
  # 「已被 U9 覆盖」这种讲盘上字节被写掉的句子也中，两个义项只能靠「被覆盖的是不是一条编号条款」分开。
  '已被[[:space:]]*[DECIAO][0-9]\{1,3\}[^，。；]\{0,4\}覆盖'  '正文不许就地标注被某条覆盖，删掉并写进「历史版本」'
  # 「此前」一族只认「此前写的是 <旧值>」这类回述，不认「此前没有」「此前只量了两样」：那是至今仍成立的缺口，不是历史；
  # 不分的话命中里假红压倒真红。
  '此前写的是'                   '正文不许写"此前写的是 <旧值>"，直接改成现行值'
  '此前写着'                     '正文不许写"此前写着 <旧值>"，直接改成现行值'
  '正文此前写'                   '正文不许回述自己此前写过什么，改成现行值'
  '本决策此前'                   '正文不许回述某条决策此前怎么写，改成现行值'
  '此前从未写'                   '"此前从未写"是历史陈述，写进「历史版本」'
  '此前没有写过'                 '"此前没有写过"是历史陈述，写进「历史版本」'
  '此前没写过'                   '"此前没写过"是历史陈述，写进「历史版本」'
  '此前不存在'                   '"此前不存在"是历史陈述，写进「历史版本」'
  '曾经写作'                     '"曾经写作"只能出现在「历史版本」节内'
  '曾经写着'                     '"曾经写着"只能出现在「历史版本」节内'
  '原先写的是'                   '正文不许写"原先写的是 <旧值>"，直接改成现行值'
  '已经不是现行'                 '"已经不是现行"是历史陈述，把现行值写出来'
)

# ── I. 文风：翻译腔与古风腔的固定构式（rules/writing-discipline.md「文风要简单自然」）──────
# 只查词表里的固定说法。句子顺不顺、解释啰不啰嗦机器判不了，词表全绿只代表没踩到最明显的几个坑。
STYLE_PATTERNS=(
  '在[^，。；：]\{0,10\}的情况下'   '翻译腔：「在……的情况下」→ 直接说「……的时候」，或者整句重写'
  '对[^，。；：]\{1,10\}而言'       '翻译腔：「对……而言」→「对……来说」'
  '就[^，。；：]\{1,10\}来说'       '翻译腔：「就……来说」→「对……来说」，或者删掉'
  '使得[^到以]'                    '翻译腔：「使得」→「让」'
  # 「进行」后面跟标点、「中」「的」「着」是「还在进行，」「正在进行的实验」那种不及物用法；跟「业」是「先进行业」的「进行」跨词，「进行业务…」照判
  '\(^\|[^不未别]\)\(进行\([^中的着业，。；：、！？）」』,.;:!?)]\|业务\)\|予以.\|加以.\).'  '翻译腔：「进行/予以/加以 + 动词」→ 直接用那个动词'
  '\(此乃\|实乃\|是故[^意障]\|然则\|殊为\|不失为\)'  '古风腔：直接说这是什么、所以怎样'
  '\(众所周知\|毋庸置疑\|不言而喻\|无可厚非\)'  '过度解释：这几个词说了等于没说，删掉'
  '诚然[^，。]\{0,12\}[，。]'      '不必要的转折：「诚然……但是」多半两边不冲突，只留你真想说的那半'
)

failed_file_count=0; skipped_file_count=0; checked_file_count=0
prefilter_language=""; prefilter_arguments=()

# 围栏认 ``` 与 ~~~ 两种（同 rules-lint 的 FENCE），收尾要用开头那一种：~~~ 围栏里举例写的 ``` 是内容，不收围栏。
# 下面各段 awk 都把这个函数拼在程序前面，围栏状态记在 in_fence；一次读多份文件的，每份开头自己把 in_fence 清零。
# fence_toggled(行) → 这一行开或收了一个围栏返回 1，否则返回 0。
FENCE_AWK_FUNCTION='
  function fence_toggled(line,   marker) {
    if (!match(line, /^[ \t]*(```|~~~)/)) return 0
    marker = substr(line, RSTART + RLENGTH - 3, 3)
    if (!in_fence) { in_fence = 1; fence_marker = marker; return 1 }
    if (marker == fence_marker) { in_fence = 0; return 1 }
    return 0
  }'

# 输出正文：截到「## 历史版本」之前（$2 = 1 时截到第一个「## 」之前，history-registry 那张牌），剔除围栏代码块。
body_of() {
  awk -v history_heading="$HISTORY_HEADING_PATTERN" -v registry_mode="${2:-0}" "$FENCE_AWK_FUNCTION"'
    # 标题按「去掉行尾空白之后相等」认：行尾多一个空格时正文扫描不在历史节停，kb 还被报缺历史节。
    # 围栏里的「## 历史版本」是举例，不是历史节：先认围栏，围栏之外的标题才让正文停。
    fence_toggled($0) { next }
    !in_fence && $0 ~ ("^" history_heading "[ \t]*$") { exit }
    !in_fence && registry_mode == 1 && /^## / { exit }
    { if (!in_fence) print NR "\t" $0; else print NR "\t" }
  ' "$1"
}

head1 "文档铁律检查"

if [[ $LANGUAGE_FORCED -eq 1 ]]; then
  warn "语言由 DOC_LINT_LANG 指定为 $DOCUMENT_LANGUAGE（本包是 ${PACKAGE_LANGUAGE:-zh}）——这个变量只给门禁自证用"
  howto "跑真实项目不要设它：判据换成别的语言，等于自己给自己改判据。" \
        "要让本包换语言，改 I18N 的 this=，别在命令行上盖。"
fi

# ── 原样保存的证据：扫描要绕开 ──────────────────────────
# 原样存下的提示与原始输出，事后改一个字就对不上产物，
# 由项目登记进 $PROJECT_ROOT/.claude/doc-lint-exclude 绕开扫描，一行一条 `<相对目录>  # 为什么`。
# 理由不许省：排除范围会被照抄，抄的人得看得见为什么。排除项一律报出来：静悄悄少扫一批文件，和没实现长得一样。
EXCLUDE_FILE="$PROJECT_ROOT/.claude/doc-lint-exclude"
exclude_failure_count=0; excluded_paths=(); excluded_reasons=(); excluded_file_counts=(); excluded_directory_count=0
if [[ -f "$EXCLUDE_FILE" ]]; then
  exclude_line_number=0
  while IFS= read -r line || [[ -n "$line" ]]; do
    exclude_line_number=$((exclude_line_number+1))
    [[ -z "${line//[[:space:]]/}" || "${line#"${line%%[![:space:]]*}"}" == \#* ]] && continue
    if [[ "$line" != *\#* ]]; then
      bad ".claude/doc-lint-exclude:$exclude_line_number  这一条没写理由：$line"
      howto "每条排除都要写清为什么，格式： research/prompts/  # 原样发给模型的提示，改了产物就对不上输入" \
            "排除范围会被后来人照抄，抄的人得看得见当初为什么排。"
      exclude_failure_count=$((exclude_failure_count+1)); continue
    fi
    excluded_path="${line%%#*}"; excluded_reason="${line#*#}"
    excluded_path="${excluded_path#"${excluded_path%%[![:space:]]*}"}"; excluded_path="${excluded_path%"${excluded_path##*[![:space:]]}"}"
    excluded_reason="${excluded_reason#"${excluded_reason%%[![:space:]]*}"}";   excluded_reason="${excluded_reason%"${excluded_reason##*[![:space:]]}"}"
    excluded_path="${excluded_path%/}"
    # 「./evidence/」与「evidence/」是同一个目录：find 打出的路径不带 ./，不去掉就一个都排不掉（evidence-exclude.py 同样去掉）
    while [[ "$excluded_path" == ./* ]]; do excluded_path="${excluded_path#./}"; done
    if [[ -z "$excluded_reason" ]]; then
      bad ".claude/doc-lint-exclude:$exclude_line_number  # 后面是空的，等于没写理由"
      howto "在 # 后面写清为什么这批文件不许事后改，例：原样发给模型的提示，改了产物就对不上输入。"
      exclude_failure_count=$((exclude_failure_count+1)); continue
    fi
    # 只收项目根之下的子目录：收 `.` 或绝对路径的话，一行就能把整棵树排掉而门禁照绿。
    if [[ -z "$excluded_path" || "$excluded_path" == "." || "$excluded_path" == /* || "$excluded_path" == *..* ]]; then
      bad ".claude/doc-lint-exclude:$exclude_line_number  路径不合法：「$excluded_path」"
      howto "只收项目根之下的相对子目录，例： research/prompts/" \
            "不收 . 、绝对路径、含 .. 的路径——那些一行就能把整棵树排掉。"
      exclude_failure_count=$((exclude_failure_count+1)); continue
    fi
    if [[ ! -d "$PROJECT_ROOT/$excluded_path" ]]; then
      bad ".claude/doc-lint-exclude:$exclude_line_number  目录不存在：$excluded_path"
      howto "排除项烂掉了：要么路径拼错，要么那批文件已经挪走或删了。" \
            "改成现在的路径，或者把这一行删掉——留着的排除项会让人以为还有东西在被绕开。"
      exclude_failure_count=$((exclude_failure_count+1)); continue
    fi
    excluded_file_count="$(find "$PROJECT_ROOT/$excluded_path" -name '*.md' -not -path '*/.git/*' | wc -l)"
    if [[ "$excluded_file_count" -eq 0 ]]; then
      bad ".claude/doc-lint-exclude:$exclude_line_number  $excluded_path 下一个 .md 都没有，这条排除没有作用"
      howto "删掉这一行。不起作用的排除项只会让人以为这批文件被绕开了，" \
            "而真正该排的那个目录还在被扫。"
      exclude_failure_count=$((exclude_failure_count+1)); continue
    fi
    EXCLUDED_PATH_ARGUMENTS+=(-not -path "$PROJECT_ROOT/$excluded_path/*")
    excluded_paths+=("$excluded_path"); excluded_reasons+=("$excluded_reason"); excluded_file_counts+=("$excluded_file_count")
    excluded_directory_count=$((excluded_directory_count+1))
  done < "$EXCLUDE_FILE"
fi
if [[ ${#excluded_paths[@]} -gt 0 ]]; then
  total_excluded_file_count=0; for excluded_index in "${!excluded_paths[@]}"; do total_excluded_file_count=$((total_excluded_file_count+excluded_file_counts[excluded_index])); done
  warn "按 .claude/doc-lint-exclude 绕开 $total_excluded_file_count 个 .md —— 原样保存的证据，改了就断证据链："
  for excluded_index in "${!excluded_paths[@]}"; do warn "  ${excluded_paths[$excluded_index]}/  （${excluded_file_counts[$excluded_index]} 个）—— ${excluded_reasons[$excluded_index]}"; done
fi

# ── C 的登记表：哪些 kb 文件带「## 历史版本」 ──────────────────────────
# $PROJECT_ROOT/.claude/history-carriers：一行一条 `<相对项目根的目录或文件>  # 为什么`，判法同 doc-lint-exclude；C 的判据见文件头。
CARRIERS_FILE="$PROJECT_ROOT/.claude/history-carriers"
carrier_failure_count=0; history_carriers=(); carriers_registered=0
if [[ -f "$CARRIERS_FILE" ]]; then
  carriers_registered=1
  carrier_line_number=0
  while IFS= read -r line || [[ -n "$line" ]]; do
    carrier_line_number=$((carrier_line_number+1))
    [[ -z "${line//[[:space:]]/}" || "${line#"${line%%[![:space:]]*}"}" == \#* ]] && continue
    if [[ "$line" != *\#* ]]; then
      bad ".claude/history-carriers:$carrier_line_number  这一条没写理由：$line"
      howto "每条登记都要写清为什么这份文件带历史，格式： kb/decisions/  # 决策的历史住在这里"
      carrier_failure_count=$((carrier_failure_count+1)); continue
    fi
    carrier_path="${line%%#*}"; carrier_reason="${line#*#}"
    carrier_path="${carrier_path#"${carrier_path%%[![:space:]]*}"}"; carrier_path="${carrier_path%"${carrier_path##*[![:space:]]}"}"
    carrier_reason="${carrier_reason#"${carrier_reason%%[![:space:]]*}"}";   carrier_reason="${carrier_reason%"${carrier_reason##*[![:space:]]}"}"
    carrier_path="${carrier_path%/}"
    if [[ -z "$carrier_reason" ]]; then
      bad ".claude/history-carriers:$carrier_line_number  # 后面是空的，等于没写理由"
      howto "在 # 后面写清为什么这份文件带历史。"
      carrier_failure_count=$((carrier_failure_count+1)); continue
    fi
    if [[ -z "$carrier_path" || "$carrier_path" == "." || "$carrier_path" == /* || "$carrier_path" == *..* ]]; then
      bad ".claude/history-carriers:$carrier_line_number  路径不合法：「$carrier_path」"
      howto "只收项目根之下的相对目录或文件，例： kb/decisions/ ；不收 . 、绝对路径、含 .. 的路径。"
      carrier_failure_count=$((carrier_failure_count+1)); continue
    fi
    if [[ ! -e "$PROJECT_ROOT/$carrier_path" ]]; then
      bad ".claude/history-carriers:$carrier_line_number  路径不存在：$carrier_path"
      howto "登记项烂掉了：改成现在的路径，或者把这一行删掉。"
      carrier_failure_count=$((carrier_failure_count+1)); continue
    fi
    history_carriers+=("$carrier_path")
  done < "$CARRIERS_FILE"
fi
is_history_carrier() {
  local relative_path="$1" carrier
  for carrier in ${history_carriers[@]+"${history_carriers[@]}"}; do
    [[ "$relative_path" == "$carrier" || "$relative_path" == "$carrier"/* ]] && return 0
  done
  return 1
}

# 并行数跟着系统走：nproc（已含 CPU 亲和性）与 cgroup 的 CPU 配额（容器、任务服务限了核数时）取小的那个；DOC_LINT_JOBS 优先。
adaptive_job_count() {
  local logical_cpu_count cgroup_limit quota period
  logical_cpu_count="$(nproc 2>/dev/null || true)"; [[ "$logical_cpu_count" =~ ^[1-9][0-9]*$ ]] || logical_cpu_count=4
  cgroup_limit=""
  if [[ -r /sys/fs/cgroup/cpu.max ]]; then cgroup_limit="$(< /sys/fs/cgroup/cpu.max)"
  elif [[ -r /sys/fs/cgroup/cpu/cpu.cfs_quota_us && -r /sys/fs/cgroup/cpu/cpu.cfs_period_us ]]; then
    cgroup_limit="$(< /sys/fs/cgroup/cpu/cpu.cfs_quota_us) $(< /sys/fs/cgroup/cpu/cpu.cfs_period_us)"
  fi
  read -r quota period <<< "$cgroup_limit"
  if [[ "$quota" =~ ^[0-9]+$ && "$period" =~ ^[1-9][0-9]*$ ]]; then
    local quota_cpu_count=$(( (quota + period - 1) / period ))
    (( quota_cpu_count >= 1 && quota_cpu_count < logical_cpu_count )) && logical_cpu_count=$quota_cpu_count
  fi
  printf '%d' "$logical_cpu_count"
}
parallel_job_count="${DOC_LINT_JOBS:-$(adaptive_job_count)}"
[[ "$parallel_job_count" =~ ^[1-9][0-9]*$ ]] || die "DOC_LINT_JOBS 要写正整数：$parallel_job_count" "不设就按系统的核数与 cgroup 配额自适应；要单线程跑写 DOC_LINT_JOBS=1。"

# run_in_size_chunks <作业函数> <文件名前缀> <清单文件：每行「路径<TAB>字节数」，已排好序>
# 按字节数把清单切成连续的块：文件大小差几个数量级，按个数平分会让装着大文件的那一块拖住整趟。
# 一块的字节预算 = 总字节 /（并行数 × 4），单个文件超预算就独占一块；块小，空出来的核马上接下一块，大块先派，同时在跑的不超过并行数。
# 作业函数 <计数文件> 从标准输入读该块的路径（一行一个），输出写标准输出，把一行计数写进计数文件。
# 各块的输出按切块的顺序回读到标准输出，计数按同样的顺序逐块一行写进 <前缀>.counts-all。成败看计数文件在不在：没写出来就是没跑完（包括里面 die 退出的），整道红。
run_in_size_chunks() {
  local job_function="$1" prefix="$2" entries_path="$3"
  local entry total_bytes=0 byte_budget chunk_bytes=0 chunk_files=0 job_total=0 job failed_jobs=0 chunk_file_limit=32
  local -a entries chunk_bytes_list dispatch_order
  mapfile -t entries < "$entries_path"
  for entry in ${entries[@]+"${entries[@]}"}; do total_bytes=$((total_bytes + ${entry##*$'\t'})); done
  byte_budget=$(( total_bytes / (parallel_job_count * 4) + 1 ))
  for entry in ${entries[@]+"${entries[@]}"}; do
    if (( chunk_files > 0 && (chunk_bytes >= byte_budget || chunk_files >= chunk_file_limit) )); then
      chunk_bytes_list[job_total]=$chunk_bytes; chunk_bytes=0; chunk_files=0
    fi
    if (( chunk_files == 0 )); then job_total=$((job_total+1)); : > "$prefix-$job_total.in"; fi
    printf '%s\n' "${entry%$'\t'*}" >> "$prefix-$job_total.in"
    chunk_bytes=$((chunk_bytes + ${entry##*$'\t'})); chunk_files=$((chunk_files+1))
  done
  (( chunk_files == 0 )) || chunk_bytes_list[job_total]=$chunk_bytes
  mapfile -t dispatch_order < <(for (( job = 1; job <= job_total; job++ )); do printf '%d %d\n' "${chunk_bytes_list[job]}" "$job"; done | sort -k1,1nr -k2,2n | cut -d' ' -f2)
  # 只等自己起的进程：别处（编号检查的各路）同时在后台跑，不算在并行数里，也不在这里等。
  local -a live_pids chunk_pids=()
  local pid
  for job in ${dispatch_order[@]+"${dispatch_order[@]}"}; do
    while :; do
      live_pids=(); for pid in ${chunk_pids[@]+"${chunk_pids[@]}"}; do kill -0 "$pid" 2>/dev/null && live_pids+=("$pid"); done
      (( ${#live_pids[@]} >= parallel_job_count )) || break
      # wait -n 带进程号是 bash 5.1 起才有的；env.sh 的下限是 4.3，旧版上退回等最早派出的那一条
      if (( BASH_VERSINFO[0] > 5 || (BASH_VERSINFO[0] == 5 && BASH_VERSINFO[1] >= 1) )); then
        wait -n "${live_pids[@]}" || true   # shell-lint:exit-collected 成败由计数文件判，见下面的回读
      else
        wait "${live_pids[0]}" || true   # shell-lint:exit-collected 成败由计数文件判，见下面的回读
      fi
    done
    "$job_function" "$prefix-$job.counts" < "$prefix-$job.in" > "$prefix-$job.out" 2>&1 &
    chunk_pids+=($!)
  done
  for pid in ${chunk_pids[@]+"${chunk_pids[@]}"}; do wait "$pid" || true; done   # shell-lint:exit-collected 成败由计数文件判，见下面的回读
  : > "$prefix.counts-all"
  for (( job = 1; job <= job_total; job++ )); do
    cat "$prefix-$job.out"
    if [[ -s "$prefix-$job.counts" ]]; then cat "$prefix-$job.counts" >> "$prefix.counts-all"; else failed_jobs=$((failed_jobs+1)); fi
  done
  (( failed_jobs == 0 )) || die "并行判的 $failed_jobs 个块没跑完（共 $job_total 块，上面是它们各自的输出）" \
    "看上面该块最后一行的报错；要单线程复现：DOC_LINT_JOBS=1 bash scripts/doc-lint.sh。"
}

file_head_has_line() { # file_head_has_line <整行内容>：文件头 5 行（file_head_lines）里有没有恰好等于它的一行
  local head_line
  for head_line in ${file_head_lines[@]+"${file_head_lines[@]}"}; do [[ "$head_line" == "$1" ]] && return 0; done
  return 1
}

# analyze_document_file <文件> <registry 模式 0/1>：一遍读完，把后面逐文件要用的几样都算出来，不再各起一个 awk 与 grep：
#   has_history_section（围栏之外有没有「## 历史版本」）、fence_line_count（开、收围栏的行数，奇数就是没收）、
#   headings_after_history（历史节之后违规的标题行号，一行一个）、analyzed_body（body_of 同样的正文，行号 TAB 正文）、
#   analyzed_date_lines（含「### 日期」「实测（日期）」的行，行号:正文）。
# 围栏状态只有一份：正文在围栏之外的历史节标题处停（围栏里的「## 历史版本」是举例，不让正文停）；历史节有无与标题同样只认围栏之外的。
analyze_document_file() {
  local meta_path="$temporary_directory/meta.$BASHPID" tag rest
  analyzed_body="$(awk -v history_heading="$HISTORY_HEADING_PATTERN" -v registry_mode="$2" -v meta_path="$meta_path" "$FENCE_AWK_FUNCTION"'
    BEGIN { history_pattern = "^" history_heading "[ \t]*$" }
    {
      line = $0
      is_fence = fence_toggled(line)
      if (is_fence) fence_count++
      else if (!in_fence) {
        if (line ~ history_pattern) { history_found = 1; after_history = 1 }
        else if (after_history && line ~ /^#{1,3}[ \t]/ && line !~ /^###[ \t]+<?[0-9YyMmDd]{4}-[0-9MmDd]{2}-[0-9Dd]{2}>?/) headings = headings "A\t" FNR "\n"
      }
      if (!body_done && !is_fence) {
        if (!in_fence && line ~ history_pattern) body_done = 1
        else if (!in_fence && registry_mode == 1 && line ~ /^## /) body_done = 1
        else if (!in_fence) print NR "\t" line
        else print NR "\t"
      }
      if (line ~ /(^###[[:space:]]+|实测（|実測（|Measured \()[0-9]{4}-[0-9]{2}-[0-9]{2}/) dates = dates "D\t" FNR ":" line "\n"
    }
    END { printf "F\t%d\nH\t%d\n%s%s", fence_count + 0, history_found + 0, headings, dates > meta_path }
  ' "$1")"
  has_history_section=0; fence_line_count=0; headings_after_history=""; analyzed_date_lines=""
  while IFS=$'\t' read -r tag rest; do
    case "$tag" in
      F) fence_line_count="$rest" ;;
      H) has_history_section="$rest" ;;
      A) headings_after_history+="$rest"$'\n' ;;
      D) analyzed_date_lines+="$rest"$'\n' ;;
    esac
  done < "$meta_path"
  rm -f "$meta_path"
  headings_after_history="${headings_after_history%$'\n'}"
}

# 逐文件的判（A、B、C、D、I、M 与 GLOSSARY、agent 定义）：每份文件互不相干，切成连续的几块各起一个子 shell 并行判。
# 每块的输出写自己的文件、计数写自己的计数文件，收的时候按切块的顺序回读，输出顺序与单线程一致。
scan_document_files() { # scan_document_files <计数文件>：从标准输入读文件路径，一行一份
[[ "${DOC_LINT_BREAK:-}" != worker-exit ]] || exit 1   # 弄坏开关：每一块一开始就退出，并行判的回读必须发现它没跑完
local counts_path="$1"
while IFS= read -r document_file; do
  relative_path="${document_file#"$PROJECT_ROOT"/}"
  # CHANGELOG 是规则指定的历史落点（rules/rules-discipline.md 第 3、5 条），整份就是历史，拿历史陈述去扫它是范畴错误。
  if [[ "${document_file##*/}" == "CHANGELOG.md" ]]; then
    [[ -n "${DOC_LINT_VERBOSE:-}" ]] && warn "跳过 $relative_path（历史文件）"
    skipped_file_count=$((skipped_file_count+1)); continue
  fi
  file_name="${document_file##*/}"
  # 文件头 5 行读一次：牌要独占一行、在头 5 行内（不起 head 与 grep 子进程）。
  mapfile -t -n 5 file_head_lines < "$document_file"
  document_language="$DEFAULT_DOCUMENT_LANGUAGE"
  case "$file_name" in
    *.en.md) document_language=en ;;
    *.ja.md) document_language=ja ;;
    *.zh.md) document_language=zh ;;
  esac
  set_document_language "$document_language"
  # 一份文件只读一遍：围栏行数、历史节有无、历史节之后的标题、正文、日期行都在同一个 awk 里出。
  # 历史节的有无认围栏：design-doc-discipline 的示例块里就有一行「## 历史版本」，围栏里的不算数。
  registry_mode_for_body=0
  if file_head_has_line '<!-- doc-lint:history-registry -->' && is_kb_path "$document_file"; then registry_mode_for_body=1; fi
  analyze_document_file "$document_file" "$registry_mode_for_body"

  # ⚠️ 历史节的有无要在免检牌之前判：免检牌只管模式匹配。规范文本全带着这张牌，连结构一起豁免的话，
  # 「规则文件不留历史节」（rules/rules-discipline.md 第 5 条）对它真正管的那批文件一次也红不了。
  structure_failed=0
    if [[ "$file_name" == "CLAUDE.md" && $has_history_section -eq 1 ]]; then
    bad "$relative_path  CLAUDE.md 不许有「$HISTORY_HEADING」节"
    howto "把这一节整段删掉，不另立落点；共享规则的历史进 CHANGELOG.md，一版一节" \
          "（rules/rules-discipline.md 第 3、5 条）。"
    structure_failed=1
  fi
  if { [[ "$document_file" == */rules/*.md ]] || is_agent_definition_path "$document_file"; } && [[ $has_history_section -eq 1 ]]; then
    bad "$relative_path  规则/agent 定义连文末「$HISTORY_HEADING」都不留"
    howto "把这一节整段删掉，不另立落点；共享规则的历史进 CHANGELOG.md，一版一节" \
          "（rules/rules-discipline.md 第 3、5 条）。"
    structure_failed=1
  fi

  # 标记要独占一行、在文件头 5 行内：否则正文里提到这个串就被当成带了牌。
  # 只许用在规则本体的位置：kb 贴这张牌，kb 里的「」就成了藏违规的口子。
  examples_exempted=0
  if file_head_has_line '<!-- doc-lint:rule-definition -->'; then
    # kb 分支要排在白名单前面：kb/rules/x.md 否则先匹配上 */rules/*.md 溜掉。
    if is_kb_path "$document_file"; then
      bad "$relative_path  rule-definition 标记不许出现在 kb 里"
      howto "删掉文件头的 <!-- doc-lint:rule-definition -->。kb 是给模型检索的内容，" \
            "必须受检；规则定义住在 rules/，不住在 kb（rules/writing-discipline.md）。"
      checked_file_count=$((checked_file_count+1)); failed_file_count=$((failed_file_count+1)); continue
    elif [[ "$document_file" == */CLAUDE.md || "$document_file" == */rules/*.md || "$document_file" == */skills/*/SKILL.md ]] || is_agent_definition_path "$document_file"; then
      if [[ $structure_failed -eq 1 ]]; then
        checked_file_count=$((checked_file_count+1)); failed_file_count=$((failed_file_count+1)); continue
      fi
      [[ -n "${DOC_LINT_VERBOSE:-}" ]] && warn "规则定义文件，反引号与「」里的举例不比对词表  $relative_path"
      examples_exempted=1
    else
      bad "$relative_path  rule-definition 标记只许用于 CLAUDE.md、rules/、agents/、skills/*/SKILL.md"
      howto "删掉文件头的 <!-- doc-lint:rule-definition -->——这份文件不是规则定义，" \
            "内容就该受检。要引用规则，链到 rules/ 对应文件。"
      checked_file_count=$((checked_file_count+1)); failed_file_count=$((failed_file_count+1)); continue
    fi
  fi
  # history-registry 只许在 kb 里：别处贴这张牌，等于把整份文件免检。
  is_history_registry=0
  if file_head_has_line '<!-- doc-lint:history-registry -->'; then
    if is_kb_path "$document_file"; then
      [[ -n "${DOC_LINT_VERBOSE:-}" ]] && warn "历史登记文件，从第一个「## 」标题起不比对指代/历史陈述词表  $relative_path"
      is_history_registry=1
    else
      bad "$relative_path  history-registry 标记只许用于 kb 里的文件"
      howto "删掉文件头的 <!-- doc-lint:history-registry -->——这份文件不是历史登记表，" \
            "内容就该受检；要留档的历史，写进文末「$HISTORY_HEADING」。"
      checked_file_count=$((checked_file_count+1)); failed_file_count=$((failed_file_count+1)); continue
    fi
  fi
  checked_file_count=$((checked_file_count+1))
  document_body="$analyzed_body"
  # D-3 用不截断的正文：它判祖先标题里有没有日期，历史登记文件的节本身按日期分组，不需要那张牌的豁免。
  if [[ $is_history_registry -eq 1 ]]; then
    body_for_time_reference="$(body_of "$document_file" 0)"
  else
    body_for_time_reference="$document_body"
  fi
  # 词表比对（A、I，以及 D）用 $scanned_text：规则定义文件把反引号、「」里的举例挖掉，行号不变。
  scanned_text="$document_body"
  if [[ $examples_exempted -eq 1 ]]; then
    scanned_text="$(printf '%s\n' "$document_body" | sed -E 's/`[^`]*`//g; s/「[^」]*」//g')"
  elif ! is_kb_markdown "$document_file" && ! is_agent_definition_path "$document_file" \
       && [[ "$document_file" != */rules/*.md && "$file_name" != "CLAUDE.md" && "$document_file" != */skills/*/SKILL.md ]] \
       && [[ "${DOC_LINT_BREAK:-}" != quote-blind ]]; then
    # kb 与规范文本之外的 .md：「」里是照抄的原话，不能改字，历史陈述与文风两张词表不判它；「」外照判。
    # 这类文件不跑 D，挖掉的只影响 A 与 I 两张词表。留一对空的「」：整个挖掉的话，引号两边的字会接成词表里的词（进「本次未跑」行 → 进行）。
    scanned_text="$(printf '%s\n' "$document_body" | sed -E 's/「[^」]*」/「」/g')"
  fi
  file_failed=0

  # 落单的 ``` 让其后全文被当代码块跳过，全部检查一起失明，而且极易无意犯出。
  if (( fence_line_count % 2 )); then
    bad "$relative_path  围栏代码块未闭合（开、收围栏的 \`\`\` 或 ~~~ 共 $fence_line_count 处，奇数）"
    howto "找到落单的那行 \`\`\` 或 ~~~ 补上闭合，收尾用开头那一种符号。围栏没配对时，其后全文不受任何检查。"
    file_failed=1
  fi

  # 历史节必须是文末最后一节：正文扫描在历史节停机，之后再开的节躲开全部检查；任何级别的标题都认。
  #   `#` / `##` 判红；`###` 必须以日期开头（历史条目，`### YYYY-MM-DD（其八）：…` 算）；`####` 起是条目内部的小标题，放行。
  # 要求整行只有日期会报出几百行假红，连 `####` 一起拦会拦下条目里的分节；`### 当前口径（现行）` 这种不以日期开头的照拦。
  if [[ -n "$headings_after_history" ]]; then
    bad "$relative_path  「$HISTORY_HEADING」之后又出现了标题小节（行 $(printf '%s' "$headings_after_history" | tr '\n' ' ' | sed 's/ $//')）"
    howto "历史版本只能是最后一节。新内容写回正文（历史节之前）；" \
          "第二个历史节与第一个合并。"
    file_failed=1
  fi

  # 预筛：把历史陈述与文风两张词表的全部模式合成一次 grep，没有候选行的文件（绝大多数）一次过；有候选行时逐条判只看候选行。
  # 候选行保持「行号<TAB>正文」的形态，逐条判里取行号的那一段照旧。
  candidate_lines=""
  if [[ $WORDLIST -eq 1 ]]; then
    if [[ "$prefilter_language" != "$DOCUMENT_LANGUAGE" ]]; then
      prefilter_arguments=(); prefilter_index=0
      while [[ $prefilter_index -lt ${#HISTORY_STATEMENT_PATTERNS[@]} ]]; do prefilter_arguments+=(-e "${HISTORY_STATEMENT_PATTERNS[$prefilter_index]}"); prefilter_index=$((prefilter_index+2)); done
      prefilter_index=0
      while [[ $prefilter_index -lt ${#STYLE_PATTERNS[@]} ]]; do prefilter_arguments+=(-e "${STYLE_PATTERNS[$prefilter_index]}"); prefilter_index=$((prefilter_index+2)); done
      prefilter_language="$DOCUMENT_LANGUAGE"
    fi
    candidate_lines="$(printf '%s\n' "$scanned_text" | grep "${prefilter_arguments[@]}" || true)"
  fi

  history_pattern_index=0
  [[ $WORDLIST -eq 1 && -n "$candidate_lines" ]] || history_pattern_index=${#HISTORY_STATEMENT_PATTERNS[@]}      # 没有本语言的词表就不跑，末尾统一报未实现
  while [[ $history_pattern_index -lt ${#HISTORY_STATEMENT_PATTERNS[@]} ]]; do
    history_pattern="${HISTORY_STATEMENT_PATTERNS[$history_pattern_index]}"; history_reason="${HISTORY_STATEMENT_PATTERNS[$((history_pattern_index+1))]}"
    if history_matched_lines="$(printf '%s\n' "$candidate_lines" | grep -n "$history_pattern" || true)"; [[ -n "$history_matched_lines" ]]; then
      while IFS= read -r matched_line; do
        line_number="$(printf '%s' "$matched_line" | sed 's/^[0-9]*://; s/\t.*//')"
        line_text="$(printf '%s' "$matched_line" | sed 's/^[0-9]*://; s/^[0-9]*\t//')"
        bad "$relative_path:$line_number  $history_reason"
        say "        > $(printf '%s' "$line_text" | clip_text 80)"
        howto "删掉正文里这句，改写成现行值；确实要留档的，挪到文末「## 历史版本」，" \
              "写成「曾经 <旧做法> / 现在 <新做法> / 改动依据：<为什么改>」，放在「$HISTORY_HEADING」之下。"
        file_failed=1
      done <<< "$history_matched_lines"
    fi
    history_pattern_index=$((history_pattern_index+2))
  done

  # 文风：所有给人读的 .md 都查，不只 kb。
  if [[ $WORDLIST -eq 1 && -n "$candidate_lines" ]]; then
    style_index=0
    while [[ $style_index -lt ${#STYLE_PATTERNS[@]} ]]; do
      style_pattern="${STYLE_PATTERNS[$style_index]}"; style_reason="${STYLE_PATTERNS[$((style_index+1))]}"
      if style_matched_lines="$(printf '%s\n' "$candidate_lines" | grep -n "$style_pattern" || true)"; [[ -n "$style_matched_lines" ]]; then
        while IFS= read -r matched_line; do
          line_number="$(printf '%s' "$matched_line" | sed 's/^[0-9]*://; s/\t.*//')"
          line_text="$(printf '%s' "$matched_line" | sed 's/^[0-9]*://; s/^[0-9]*\t//')"
          bad "$relative_path:$line_number  $style_reason"
          say "        > $(printf '%s' "$line_text" | clip_text 80)"
          howto "换成平时说话会用的说法。判据是「这句你会对同事说出口吗」——" \
                "不会就改（rules/writing-discipline.md「文风要简单自然」）。"
          file_failed=1
        done <<< "$style_matched_lines"
      fi
      style_index=$((style_index+2))
    done
  fi

  # D：kb 与规范文本会被检索单条端出来，指着「上文」「此处」的话端出来就断
  # （rules/kb-discipline.md 第 1 条、rules/rules-discipline.md 第 7 条）。
  #   D-1 位置指代；D-2 自指称呼，尾字有排除（kb 里真有「该节点」），「本工程」「本仓」「本轮」「本机」指项目，不算。
  # 规则定义文件扫的是 $scanned_text，列举指代词的那几张表不判。
  if ( is_kb_markdown "$document_file" || is_agent_definition_path "$document_file" || [[ "$document_file" == */rules/*.md || "$file_name" == "CLAUDE.md" || "$document_file" == */skills/*/SKILL.md ]] ) && [[ $REFERENCE_WORDLIST -eq 1 ]]; then
    if is_kb_markdown "$document_file"; then document_kind="kb 正文"; else document_kind="规范正文"; fi
    # 「上一条」「下一条」只认指条目的两种：前面是「见」，或者左边是句首、标点或「同 如 照」、右边紧跟标点或行尾。
    # 后面跟名词的（「上一条时间线的残留」「下一条用例」）、嵌在动宾里的（「记下一条自评」「装得下一条记录」「序列的下一条」）指的是别的东西。
    # 「同上」只认独立成词：写成左右排除的话排除表补不完（协同、合同、相同上下文、共同上报、同上游清单）。
    position_reference_pattern='如上所述|如前所述|同上[，。；：、）」]|同上$|见上文|见上面|前面提到|上一节([^点拍]|$)|前述|下面会说|后面会说'
    position_reference_pattern="$position_reference_pattern"'|见[上下](表|文|节|条|图|面|$|[，。；：、）」])|[如照][上下](表|图)|上面[那这]|下面[那这]'
    # 不带「见 / 如 / 照」的光秃形态，每一格的收窄都在使用者项目的 kb 上量过：
    #   「上面 / 下面」有物理意义（「它上面的四个点」「多层树下面的单元」「标题下面一行」），左边只认句首、标点、粗体星号、
    #   表格竖线或「以 把 按 取 在 是 了 成 进 含 从 为」，右边只认「的 / 是 / 数量词 / 第 / 保留 / 圈码或数字」；
    #   「下一节」撞「下一节点」、「下一段」「下一行」在文件系统与程序里另有所指，这三样只在「见」后面算，「上一行」另认
    #   「同上一行」「晚于 / 早于上一行」；「如下」后面要紧跟标点；「上文」「下文」排掉「上下文」「上文件」。
    # 不查「前面 / 后面」「以上 / 以下」（多是代码前后与数值阈值）、「上方 / 下方」（多指带名字的位置）。
    position_reference_left_boundary='(^|[，。；：、！？（）()「」『』【】〔〕〈〉《》“”"*|[:space:]])'
    position_reference_pattern="$position_reference_pattern"'|[上下]述|[上下]表([^格头面达]|$)|上文([^件]|$)|(^|[^上])下文([^件]|$)'
    position_reference_pattern="$position_reference_pattern"'|见[上下]一(段|行|节)|同上一行|[早晚]于[上下]一行|如下[：:，。；—]'
    # 「见上方 / 见下方」带了「见」只能是文档位置，光秃的「上方 / 下方」仍不判；「下一节」与「上一节」对称排掉「下一节点」「下一节拍」。
    position_reference_pattern="$position_reference_pattern"'|见[上下]方|下一节([^点拍]|$)'
    position_reference_pattern="$position_reference_pattern|${position_reference_left_boundary}以[上下](是|几[条点项段]|各[条点项段])"
    position_reference_pattern="$position_reference_pattern|(${position_reference_left_boundary}|[以把按取在是了成进含从为])(上面|下面)(的|是|[一二三四五六七八九十几两各每]|第|保留| ?[0-9①②③④⑤⑥⑦⑧⑨⑩⑪⑫⑬⑭⑮⑯⑰⑱⑲⑳])"
    position_reference_pattern="$position_reference_pattern"'|(列|照录|附|放)在(上面|下面)'
    position_reference_pattern="$position_reference_pattern|见[上下]一条|(${position_reference_left_boundary}|[同如照])[上下]一条([，。；：、！？）」』]|$)"
    # 日文：只认指文档位置的专用词。「この節」「この表」「この文書」不认：它们常指正在讲的那一类东西（「この文書が誰のためか」），
    # 不是自指；「上表」「下表」排掉「上表面」这类构词。
    if [[ "$DOCUMENT_LANGUAGE" == ja ]]; then
      position_reference_pattern='(^|[^以])上記|下記|前述|後述|上述|前節|次節|前項|次項|同上|[上下]表([^面]|$)|[上下]の表|(以下|次)の(とおり|通り)'
    fi
    # 判据先单独编一次：下面那条 grep 带 `|| true`，编不过（退 2）与没命中长得一样，整条检查静默判绿（grep 不认非 ASCII 字符的区间）。
    position_reference_grep_exit_code=0; printf '\n' | grep -E "$position_reference_pattern" > /dev/null || position_reference_grep_exit_code=$?
    [[ $position_reference_grep_exit_code -le 1 ]] || die "位置指代的判据 grep 编不过（退出码 $position_reference_grep_exit_code），这一条对哪份 kb 都没判过" \
      "是 doc-lint 的判据写坏了，不是文档的错：把 position_reference_pattern 单独喂给 grep -E 看报错（非 ASCII 字符的区间 grep 不认），改好再跑。"
    if position_references="$(printf '%s\n' "$scanned_text" | grep -nE "$position_reference_pattern" || true)"; [[ -n "$position_references" ]]; then
      while IFS= read -r reference_line; do
        reference_line_number="$(printf '%s' "$reference_line" | sed 's/^[0-9]*://; s/\t.*//')"
        reference_line_text="$(printf '%s' "$reference_line" | sed 's/^[0-9]*://; s/^[0-9]*\t//')"
        bad "$relative_path:$reference_line_number  $document_kind不许用位置指代"
        say "        > $(printf '%s' "$reference_line_text" | clip_text 80)"
        howto "把被指代的内容直接写出来：小节写成它的标题，表写成它判的那件事，" \
              "别处的事实链到它所在的文件。" \
              "检索会把这一条单独端出来，指代当场断掉——而模型不会说看不懂，它会补一个。"
        file_failed=1
      done <<< "$position_references"
    fi
    # D-2 左右都只认白名单：「脚本文件」「副本文件」「成本表」「应该文件化」里的「本」「该」是构词，按撞到的假红逐个补的黑名单补不完
    # （`脚副样文版译抄剧根基成日资蓝范母拓孤标课` 是那份黑名单的存档）。
    # 「文件」只跟「本」、只在 kb 里认：文件系统项目里「该文件」指盘上的文件；「本文件系统」「本文件夹」排掉，规范正文的自称不含「本文件」（rules/rules-discipline.md 第 7 条）。
    self_reference_tails='(决策|不变量|章节|文档|文件([^系夹]|$)|实验([^室]|$)|条([^件目]|$)|节([^点]|$)|表([^格]|$))'
    # 左侧只在句首或标点之后才算自指。
    self_reference_left_boundary='(^|[，。；：、！？（）()「」『』【】〔〕〈〉《》“”"[:space:]])'
    # 「表」只跟「本」不跟「该」：「槽位表有 4096 项，该表常驻内存」里的「该表」指内存里的表。
    that_reference_tails='(决策|不变量|章节|文档|实验([^室]|$)|条([^件目]|$)|节([^点]|$))'
    # 规范文本只判指文档结构的词：规则里「这个实验」「这条决策」指工作对象，不是文档位置；kb 里「本决策」指被检索出来的那一条，才是自指。
    if [[ "$document_kind" == "kb 正文" ]]; then
      self_reference_pattern="$self_reference_left_boundary本$self_reference_tails|$self_reference_left_boundary该$that_reference_tails|$self_reference_left_boundary这(条|个)(决策|实验|不变量)"
    else
      self_reference_pattern="$self_reference_left_boundary本(章节|文档|条([^件目]|$)|节([^点]|$)|表([^格]|$))"
    fi
    # 指被测系统而不是文档位置的，一律排除。只挖掉这个词开头的「本」，同一行别处的自称照判（「本条说明本机的配置」红在「本条」）；
    # 挖掉的是「本」而不是整个词：剩下的字不是左边界，挖完不会让后面的字凑成新的自称。
    self_reference_exclusion_tails='(工程|仓|轮|机|文件系统|系统|盘|实现|包|次)'
    # 日文：左边在中文那套之外再认助词（「は本節で」），右边排掉「本条件」「本節点」「本表面」这类构词；
    # kb 里另认「本決定」「本実験」。「本プロジェクト」「本リポジトリ」指的是项目，不是文档位置。
    if [[ "$DOCUMENT_LANGUAGE" == ja ]]; then
      japanese_left_boundary='(^|[、。，．：；！？（）()「」『』【】〔〕〈〉《》“”"*|[:space:]]|[はがをにでとのもへや])'
      self_reference_pattern="${japanese_left_boundary}本(節([^点]|$)|項([^目]|$)|表([^面]|$)|章|文書|条([^件目]|$))"
      if [[ "$document_kind" == "kb 正文" ]]; then self_reference_pattern="$self_reference_pattern|${japanese_left_boundary}本(決定|実験|不変条件)"; fi
      self_reference_exclusion_tails='(プロジェクト|リポジトリ|機|ファイルシステム|システム|パッケージ)'
    fi
    self_reference_exclusion_pattern="本$self_reference_exclusion_tails"
    # 同位置指代那一处：判据编不过时 `|| true` 会把它吞成「没命中」。
    self_reference_grep_exit_code=0; printf '\n' | grep -E -e "$self_reference_pattern" -e "$self_reference_exclusion_pattern" > /dev/null || self_reference_grep_exit_code=$?
    [[ $self_reference_grep_exit_code -le 1 ]] || die "自指称呼的判据 grep 编不过（退出码 $self_reference_grep_exit_code），这一条对哪份 kb 都没判过" \
      "是 doc-lint 的判据写坏了，不是文档的错：把 self_reference_pattern 与 self_reference_exclusion_pattern 单独喂给 grep -E 看报错，改好再跑。"
    if self_references="$(printf '%s\n' "$scanned_text" | sed -E "s/$self_reference_exclusion_pattern/\\1/g" | grep -nE "$self_reference_pattern" || true)"; [[ -n "$self_references" ]]; then
      while IFS= read -r reference_line; do
        reference_line_number="$(printf '%s' "$reference_line" | sed 's/^[0-9]*://; s/\t.*//')"
        # 打出来的是原文那一行，不是挖掉「本」之后的。awk 读完全部输入才退：中途 exit 的话前面的 printf 吃 SIGPIPE，pipefail 与 set -e 下这一块整个退出
        reference_line_text="$(printf '%s\n' "$scanned_text" | awk -F'\t' -v wanted="$reference_line_number" '!found && $1 == wanted { sub(/^[0-9]*\t/, ""); print; found = 1 }')"
        bad "$relative_path:$reference_line_number  $document_kind不许用自指称呼"
        say "        > $(printf '%s' "$reference_line_text" | clip_text 80)"
        howto "把当前位置写成名字：条目写成「D1（数据可移动性）」，" \
              "章节写成它的标题，文档写成它的文件名。" \
              "检索端出来的那一条没有「此处」——它已经被从文件里摘下来了。"
        file_failed=1
      done <<< "$self_references"
    fi

    # D-3 时间指代：「本轮」被单条端出来时锚不到哪一轮，模型不会说看不懂，它会补一个。
    # 该行或它的任何一层祖先标题带日期就放行。按层记标题：`### 日期` 下另开 `#### 摘要` 的写法，只看最近一个标题会全部误判。
    # 不判「下一轮」（本来泛指）、「本次 / 上次 / 这次」（多挂在技术对象上，自足）；历史节在 body_of 的停机点之后，本来不扫。
    if [[ "$document_kind" == "kb 正文" && $WORDLIST -eq 1 ]]; then
      if time_references="$(printf '%s\n' "$body_for_time_reference" | awk '
            { tab_position = index($0, "\t"); line_number = substr($0, 1, tab_position - 1); line = substr($0, tab_position + 1) }
            line ~ /^#/ {
              match(line, /^#+/); heading_level = RLENGTH
              heading_by_level[heading_level] = line
              for (heading_level_index = heading_level + 1; heading_level_index <= 6; heading_level_index++) delete heading_by_level[heading_level_index]
            }
            # 左边界排掉构词：「样本轮判决」里的「本轮」不是时间指代
            # 锚只认带年份的日期（YYYY-MM-DD）：「从 10-20 调到 30」这种数字区间不是日期
            line ~ /(^|[^样])本轮|这一轮|上一轮|前一轮|(^|[^以])上轮/ {
              if (line ~ /(^|[^0-9])[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]([^0-9]|$)/) next
              anchored = 0
              for (heading_level_index = 1; heading_level_index <= 6; heading_level_index++) if (heading_by_level[heading_level_index] ~ /(^|[^0-9])[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]([^0-9]|$)/) anchored = 1
              if (anchored) next
              print line_number "\t" line
            }')"; [[ -n "$time_references" ]]; then
        while IFS= read -r reference_line; do
          reference_line_number="${reference_line%%$'\t'*}"; reference_line_text="${reference_line#*$'\t'}"
          bad "$relative_path:$reference_line_number  kb 正文里的「本轮」锚不到具体哪一轮"
          say "        > $(printf '%s' "$reference_line_text" | clip_text 80)"
          howto "把指代换成锚：写明是哪一天的那一轮，或者点名那次实验的编号。" \
                "确实泛指任何一轮的规则句，改写成不带指代的说法（「跑它的那一轮」→「产出这份输出的那次运行」）。" \
                "判据是检索：这一条被单独端出来时，读的人能不能知道是哪一轮。"
          file_failed=1
        done <<< "$time_references"
      fi
    fi
  fi

  [[ $structure_failed -eq 1 ]] && file_failed=1
  # GLOSSARY 各语言仓共用一份，说明列必须三语并列（zh<br>en<br>ja）：少一段不报错，只让用那种语言的人拿到读不懂的说明。
  if [[ "$file_name" == "GLOSSARY.md" ]]; then
    while IFS=$'\037' read -r glossary_line_number glossary_term glossary_segment_count; do
      [[ -z "$glossary_line_number" ]] && continue
      bad "$relative_path:$glossary_line_number  术语「$glossary_term」的说明不是三语（分出 $glossary_segment_count 段，应为 3）"
      howto "说明列写成「中文<br>English<br>日本語」，三段都要有，用 <br> 分隔。" \
            "这一份各语言仓共用、不翻译，所以说明必须自带三语——" \
            "少一段就是让用那种语言的人拿到一份他读不懂的说明。"
      file_failed=1
    done < <(awk -F'|' "$FENCE_AWK_FUNCTION"'
      fence_toggled($0) { next }
      in_fence { next }
      /^\|/ && NF > 4 {
        term = $2; gsub(/^[ \t]+|[ \t]+$/, "", term)
        if (term ~ /^-+$/ || term == "中文" || term == "") next
        note = $5; gsub(/^[ \t]+|[ \t]+$/, "", note)
        segment_count = split(note, segments, /<br[[:space:]]*\/?>/)
        is_trilingual = (segment_count == 3)
        # 每段要有实质内容：写成 `-` / `—` / `TODO` / `n/a` 等于没写（`中文<br>-<br>-` 不算三语）
        if (is_trilingual) for (segment_index = 1; segment_index <= 3; segment_index++) {
          segment_text = segments[segment_index]; gsub(/^[ \t]+|[ \t]+$/, "", segment_text)
          if (segment_text == "" || segment_text ~ /^[-—–~.*_[:space:]]+$/ || tolower(segment_text) ~ /^(todo|tbd|n\/a|na|\?+)$/) is_trilingual = 0 }
        if (!is_trilingual) printf "%d\037%s\037%d\n", FNR, term, segment_count
      }' "$document_file")
  fi

  # agent 定义：frontmatter 不从第 1 行起整个定义不被识别，name 与文件名对不上派不到；两样都不报错，只会安静地不生效。
  if is_agent_definition_path "$document_file" && [[ "$file_name" != "INDEX.md" ]]; then
    agent_name="$(awk 'NR==1 && $0!="---" {exit} NR==1{next} /^---[[:space:]]*$/{exit} /^name:/{sub(/^name:[[:space:]]*/,""); print; exit}' "$document_file")"
    agent_description="$(awk 'NR==1 && $0!="---" {exit} NR==1{next} /^---[[:space:]]*$/{exit} /^description:/{sub(/^description:[[:space:]]*/,""); print; exit}' "$document_file")"
    expected_agent_name="${file_name%.md}"
    if [[ -z "$agent_name" || -z "$agent_description" ]]; then
      bad "$relative_path  agent 定义缺 frontmatter 的 name 或 description"
      howto "文件第 1 行起写 YAML frontmatter（前后各一行 ---），含 name 与 description。" \
            "description 是主模型唯一的选取依据，写清什么时候该委派它——" \
            "写成「审查代码」没人知道何时该派（agents/INDEX.md）。"
      file_failed=1
    elif [[ "$agent_name" != "$expected_agent_name" ]]; then
      bad "$relative_path  agent 的 name「$agent_name」与文件名「$expected_agent_name」对不上"
      howto "两者必须一致，否则按文件名去派它会派不到，而且不会报错。" \
            "改 frontmatter 里的 name，或把文件改名成 $agent_name.md。"
      file_failed=1
    fi
  fi

  if is_kb_markdown "$document_file" && [[ "$file_name" != "INDEX.md" ]]; then
    if [[ $carriers_registered -eq 1 ]]; then
      if is_history_carrier "$relative_path"; then
        if [[ $has_history_section -eq 0 ]]; then
          bad "$relative_path  登记在 .claude/history-carriers 里的 kb 文件必须有「$HISTORY_HEADING」节收尾"
          howto "在文末补上（没有历史也要留这个节，供以后写）：" \
                "$HISTORY_HEADING" "" "### $(date +%F)" "- 建档。"
          file_failed=1
        fi
      elif [[ $has_history_section -eq 1 ]]; then
        bad "$relative_path  没登记在 .claude/history-carriers 里的 kb 文件不留「$HISTORY_HEADING」节"
        howto "把这一节整段删掉：改动直接改正文，经过靠 git（要查就 git log 这份文件）；" \
              "这份文件确实要带历史，登记进 .claude/history-carriers 并写明为什么。"
        file_failed=1
      fi
    elif [[ $has_history_section -eq 0 ]]; then
      bad "$relative_path  kb 文档必须有「$HISTORY_HEADING」节收尾"
      howto "在文末补上（没有历史也要留这个节，供以后写）：" \
            "$HISTORY_HEADING" "" "### $(date +%F)" "- 建档。"
      file_failed=1
    fi
  fi

  # ── M. 日期不许是编的 ───────────────────────────────────
  # 编出来的日期只在落进不可能的区间时看得出：早于本仓第一个提交出宽限（lib.sh 的 DATE_GRACE_DAYS），或晚于最晚时区的今天。
  # 三种语言的「实测（日期）」写法都认（实测（、Measured (、実測（）。
  while IFS=: read -r date_line_number date_line_text; do
    [[ -n "$date_line_number" ]] || continue
    [[ "$date_line_text" =~ [0-9]{4}-[0-9]{2}-[0-9]{2} ]] || continue
    date_value="${BASH_REMATCH[0]}"
    if date_range_reason "$date_value" "$DATE_TODAY_CACHED" "$DATE_LOWER_BOUND_CACHED" "$PROJECT_START_DATE"; then
      date_reason="$DATE_REASON"
      bad "$relative_path:$date_line_number  日期 $date_value 不可能：$date_reason"
      howto "写真实发生的那一天：历史条目写这一条是哪天记下的，实测写它是哪天跑的。" \
            "不知道是哪天就去查（git log 那个文件、或者当时的产物），别填一个占位日期——" \
            "占位日期读起来和真日期一模一样，而后面每一个引用它的人都会当真。"
      file_failed=1
    fi
  done <<< "$analyzed_date_lines"

  if [[ $file_failed -eq 0 ]]; then
    [[ -n "${DOC_LINT_VERBOSE:-}" ]] && ok "$relative_path"
  else
    failed_file_count=$((failed_file_count+1))
  fi
done
printf '%d %d %d\n' "$checked_file_count" "$failed_file_count" "$skipped_file_count" > "$counts_path"
}

# 编号检查（F、G、H）：三种语言各起一个后台子 shell，与下面的逐文件判同时跑；输出各写自己的文件，在 E 之后按语言的顺序回读。
kb_files="$(kb_markdown_files)"
# F/G/H. 编号只能做索引，不能做称呼（rules/kb-discipline.md 第 5 条）。登记位只认两种：
#   1. 登记表：表格上方单独一行 <!-- doc-lint:registry name-col=<列号> -->，每行首列的编号是登记位，简称取那一列（默认第 2 列，必须 ≥2）
#   2. 登记标题：`## D1 数据可移动性 —— 已定`，简称取编号之后、破折号之前那一段
#   不从「表格首列是编号」去猜：首列也被当行标签用（`| D2 | 节点内 parity 与 D2 的… |`），猜的话全是假红。
#   其余每一次出现都是引用，写成 `D1（数据可移动性）`。F 查登记位，G 查引用，H 查反复出现却没登记。
SHORT_NAME_MAXIMUM_WIDTH=48     # 简称的显示宽度上限（汉字算 2、ASCII 算 1，即 24 个汉字）。
                # 带不动的名字等于没名字；按显示宽度算，24 个汉字与 24 个 ASCII 字符的信息量差三倍。
NUMBER_MINIMUM_OCCURRENCES=3        # H：出现几次才算「在当称呼用」。一两次算顺带提及。
numbering_failure_count=0
# 编号按语言各判各的：kb 文件按语言后缀（.zh.md、.en.md、.ja.md；不带后缀的算默认语言）分组，F、G、H 在每一组里单独判。
# 译文里的标题与简称是译过的：同一个编号在每种语言里各有一处登记位，那种语言的引用对那种语言的登记位比。
# 混在一起判的话，每个编号多出几处登记位，译文的引用拿去对默认语言的简称又全对不上。只按后缀认，不读项目自己的译名表。
kb_file_language() { # kb_file_language <路径> → 打出它的语言
  case "${1##*/}" in
    *.zh.md) printf zh ;;
    *.en.md) printf en ;;
    *.ja.md) printf ja ;;
    *) printf '%s' "$DEFAULT_DOCUMENT_LANGUAGE" ;;
  esac
}
check_numbering_of_language() { # check_numbering_of_language：判 numbering_kb_files 里那一组（一行一份），红的记进 numbering_failure_count
  [[ -n "$numbering_kb_files" ]] || return 0
  mapfile -t kb_file_array <<< "$numbering_kb_files"
  registry_records_file="$temporary_directory/defs-$numbering_language.raw"; definitions_file="$temporary_directory/defs-$numbering_language.tsv"
  : > "$registry_records_file"
  while IFS= read -r kb_file; do
    awk -v document_name="${kb_file#"$PROJECT_ROOT"/}" "$FENCE_AWK_FUNCTION"'
      BEGIN { NUMBER_PATTERN = "[A-Z]+-?[0-9]+([.][0-9]+)*" }
      fence_toggled($0) { next }
      in_fence  { next }
      /<!-- *doc-lint:registry/ {
        in_registry_marker = 1; in_registry_table = 0; name_column = 2; marker_line = FNR
        if (match($0, /name-col=[0-9]+/)) name_column = substr($0, RSTART + 9, RLENGTH - 9) + 0
        if (name_column < 2) printf "ERR\037%s\037%d\037name-col=%d 会把简称取成编号自己\n", document_name, FNR, name_column
        next }
      in_registry_marker && /^[ \t]*$/ { next }              # 标记与表头之间允许空行
      in_registry_marker && !/^\|/ {
        # 标记没管住任何一张表：再往下就会捕获后面某张不相干的表，并按 name-col 错取简称。
        if (!in_registry_table) printf "ERR\037%s\037%d\037登记标记后面第一处非空内容不是表格\n", document_name, marker_line
        in_registry_marker = 0; in_registry_table = 0 }
      in_registry_marker && /^\|/ {
        in_registry_table = 1
        column_count = split($0, columns, "|")
        number = columns[2]; gsub(/^[ \t]+|[ \t]+$/, "", number)
        if (number ~ "^" NUMBER_PATTERN "$") {
          if (column_count <= name_column) {
            printf "ERR\037%s\037%d\037这一行取不到第 %d 列（简称列），登记不上\n", document_name, FNR, name_column
          } else {
            short_name = columns[name_column + 1]; gsub(/^[ \t]+|[ \t]+$/, "", short_name)
            printf "DEF\037%s\037%s\037%s\037%d\n", number, short_name, document_name, FNR }
        }
        next }
      # 登记标题要带破折号：否则「### D1 与 parity 的关系」这种讨论标题成了第二处登记位，还把简称顶掉，让正确的引用一起红。
      match($0, "^#+[ ]*" NUMBER_PATTERN "[ \t].*(——|—)") {
        heading_text = $0; sub(/^#+[ ]*/, "", heading_text)
        match(heading_text, "^" NUMBER_PATTERN); number = substr(heading_text, 1, RLENGTH)
        short_name = substr(heading_text, RLENGTH + 1)
        gsub(/^[ \t]+|[ \t]+$/, "", short_name); sub(/ *(——|—).*$/, "", short_name)
        printf "DEF\037%s\037%s\037%s\037%d\n", number, short_name, document_name, FNR }
      END { if (in_registry_marker && !in_registry_table) printf "ERR\037%s\037%d\037登记标记后面没有表格\n", document_name, marker_line }
    ' "$kb_file" >> "$registry_records_file"
  done <<< "$numbering_kb_files"
  grep '^DEF' "$registry_records_file" | cut -d$'\037' -f2- > "$definitions_file" || true

  # F. 登记表本身写坏了：不在这里报的话，最后由 H 报成「没有任何登记位」，指错方向
  while IFS=$'\037' read -r record_tag definition_file definition_line error_reason; do
    [[ -z "$definition_file" ]] && continue
    bad "$definition_file:$definition_line  登记表写坏了：$error_reason"
    howto "登记标记要紧挨着它管的那张表（中间只许空行），表里每一行都要能取到简称列，" \
          "且 name-col 必须 ≥2——取第 1 列等于把编号自己当简称，登记位与引用两项检查当场失效。"
    numbering_failure_count=$((numbering_failure_count+1))
  done < <(grep '^ERR' "$registry_records_file" || true)

  # F. 一个编号只许有一处登记位
  while IFS= read -r number; do
    [[ -z "$number" ]] && continue
    bad "编号 $number 有多处登记位——一个编号只许有一处登记"
    awk -F'\037' -v wanted_number="$number" '$1==wanted_number {printf "        %s:%s  简称「%s」\n", $3, $4, $2}' "$definitions_file"
    howto "留一处当登记位，别处改成引用：写成「$number（简称）」并链过去。" \
          "两处登记会各自漂移，而检索只端出一条、并且不告诉你它挑了哪条。"
    numbering_failure_count=$((numbering_failure_count+1))
  done < <(cut -d$'\037' -f1 "$definitions_file" | sort | uniq -d)

  # F. 两个编号共用一个简称 —— 带上名字也分不开，等于没带
  while IFS= read -r short_name; do
    [[ -z "$short_name" ]] && continue
    numbers_sharing_name="$(awk -F'\037' -v wanted_short_name="$short_name" '$2==wanted_short_name {printf "%s ", $1}' "$definitions_file")"
    bad "简称「$short_name」被多个编号共用：$numbers_sharing_name"
    howto "各起各的名。共用简称时「带上名字」这条就白做了——两处引用长得一模一样。"
    numbering_failure_count=$((numbering_failure_count+1))
  done < <(cut -d$'\037' -f2 "$definitions_file" | sort | uniq -d)

  # F. 简称要能被带着走：不许为空，不许长到没人愿意在引用处写
  while IFS=$'\037' read -r number short_name definition_file definition_line; do
    [[ -z "$number" ]] && continue
    # 按字节数：临时切到 C 区域，${#变量} 就是字节数；不起 wc 与 tr 子进程（登记位多的 kb 上这三个进程占掉十来秒）。
    saved_locale_all="${LC_ALL-}"; LC_ALL=C
    byte_count=${#short_name}; non_ascii_bytes="${short_name//[^$'\200'-$'\377']/}"; ascii_byte_count=$(( byte_count - ${#non_ascii_bytes} ))
    if [[ -n "$saved_locale_all" ]]; then LC_ALL="$saved_locale_all"; else unset LC_ALL; fi
    display_width=$(( ascii_byte_count + (byte_count - ascii_byte_count) / 3 * 2 ))      # 按字节算显示宽度，不随 locale 与 awk 实现变
    if [[ -z "$short_name" ]]; then
      bad "$definition_file:$definition_line  编号 $number 的登记位没有简称"
      howto "在登记表的简称列（或标题里编号之后）写一个短名，例：「## $number 反向索引 —— 已定」。" \
            "没有简称的编号在引用处只剩一个符号，含义可以被悄悄改掉。"
      numbering_failure_count=$((numbering_failure_count+1))
    elif [[ "$short_name" == "$number" ]]; then
      bad "$definition_file:$definition_line  编号 $number 的简称就是它自己"
      howto "简称要说清这个编号是什么，写成编号自己等于没写（多半是 name-col 指错了列）。"
      numbering_failure_count=$((numbering_failure_count+1))
    elif [[ "$display_width" -gt "$SHORT_NAME_MAXIMUM_WIDTH" ]]; then
      bad "$definition_file:$definition_line  编号 $number 的简称显示宽度 $display_width，超过 $SHORT_NAME_MAXIMUM_WIDTH（汉字算 2、ASCII 算 1）"
      howto "起一个更短的简称——引用处每次都要带着它，带不动的名字等于没名字。" \
            "完整陈述留在登记位的其它列里，别塞进简称列。"
      numbering_failure_count=$((numbering_failure_count+1))
    fi
  done < "$definitions_file"

  # H. 编号形状的记号反复出现却一处登记都没有，是拿编号当称呼：少了这一条，一处登记都没有的 kb 全绿（F、G 无事可做）。
  #    领域术语（RAID5、SHA256、Z3）形状上与编号分不开，靠 not-numbers 显式声明摘出去。
  exempt_numbers_file="$temporary_directory/exempt-$numbering_language.txt"
  cut -d$'\037' -f1 "$definitions_file" | sort -u > "$exempt_numbers_file"
  declared_terms_file="$temporary_directory/declared-$numbering_language.txt"
  # 读豁免声明也要认围栏：不认的话，在 ```markdown 块里「举例」写一行声明就把豁免真的打开了。
  # 一次读多份文件，围栏状态每份从头算：前一份没闭合的围栏不许漏到后一份。
  awk "$FENCE_AWK_FUNCTION"'FNR == 1 { in_fence = 0 }
       fence_toggled($0) { next } in_fence { next }
       /<!-- *doc-lint:not-numbers/ { print }' "${kb_file_array[@]}" 2>/dev/null \
    | grep -oE '<!-- *doc-lint:not-numbers[^>]*-->' \
    | sed -E 's/<!-- *doc-lint:not-numbers//; s/-->//' | tr -s ' \t' '\n' \
    | grep -v '^$' | sort -u > "$declared_terms_file" || true
  # 已有登记位的编号再声明 not-numbers，等于一行注释把检查对它关掉，判红；没登记过的照放行（形状上分不开 Z3 与 O2）。
  while IFS= read -r token; do
    [[ -z "$token" ]] && continue
    if grep -qx "$token" "$exempt_numbers_file"; then
      bad "编号 $token 已有登记位，却被 not-numbers 声明成术语"
      howto "删掉 not-numbers 声明里的 $token——它是编号不是术语，引用处写成「$token（简称）」。" \
            "豁免只留给 RAID5、SHA256 这类与编号形状撞车的领域术语。"
      numbering_failure_count=$((numbering_failure_count+1))
    fi
  done < "$declared_terms_file"
  cat "$declared_terms_file" >> "$exempt_numbers_file"
  while IFS=$'\037' read -r token occurrence_count; do
    [[ -z "$token" ]] && continue
    bad "编号 $token 出现 $occurrence_count 次，却没有任何登记位"
    howto "在登记表（表上方加 <!-- doc-lint:registry name-col=2 -->）或标题里登记它并给个简称，" \
          "然后每处引用写成「$token（简称）」。它若根本不是编号而是领域术语，" \
          "在任一 kb 文件里声明摘出去：<!-- doc-lint:not-numbers $token -->"
    numbering_failure_count=$((numbering_failure_count+1))
  done < <(awk -v minimum_occurrences="$NUMBER_MINIMUM_OCCURRENCES" -v exempt_file="$exempt_numbers_file" "$FENCE_AWK_FUNCTION"'
      BEGIN { NUMBER_PATTERN = "[A-Z]+-?[0-9]+([.][0-9]+)*"
              while ((getline exempt_line < exempt_file) > 0) exempt[exempt_line] = 1
              close(exempt_file) }
      FNR == 1 { in_fence = 0 }
      fence_toggled($0) { next }
      in_fence  { next }
      {
        line = $0
        while (match(line, NUMBER_PATTERN)) {
          token = substr(line, RSTART, RLENGTH)
          previous_character = (RSTART > 1) ? substr(line, RSTART - 1, 1) : ""
          line = substr(line, RSTART + RLENGTH)
          if (previous_character ~ /[A-Za-z0-9._-]/) continue
          if (line ~ /^[A-Za-z]/) continue          # SHA256sum 这种，不是编号
          if (!(token in exempt)) occurrence_count[token]++
        }
      }
      END { for (counted_token in occurrence_count) if (occurrence_count[counted_token] >= minimum_occurrences) printf "%s\037%d\n", counted_token, occurrence_count[counted_token] }
    ' "${kb_file_array[@]}" | sort)

  # G. 引用处必须带简称，且与登记位一致
  # 每份 kb 一次 awk，互不相干：切成连续几块并行，每块的输出与计数写自己的文件，按切块顺序回读。
  check_reference_citations() { # check_reference_citations <计数文件>：从标准输入读 kb 文件路径；红了几份写进计数文件
    local reference_failure_count=0 kb_file relative_path reference_problems problem_count
  while IFS= read -r kb_file; do
    relative_path="${kb_file#"$PROJECT_ROOT"/}"
    reference_problems="$(awk -F'\037' -v document_name="$relative_path" -v definitions_path="$definitions_file" "$FENCE_AWK_FUNCTION"'
      # 去掉强调标记，把连续空白压成一个，再去掉编号后面的那个空格：去掉内层括注之后「D1（名字）的」成了「D1的」，
      # 与登记的「D1 的」只差这一个空格，两边都去掉再比（number-name-sync.sh 同一个规整法）
      function normalize(text) {
        gsub(/[*`]/, "", text); gsub(/[ \t]+/, " ", text)
        text = gensub("(" NUMBER_PATTERN ") ", "\\1", "g", text)
        gsub(/^ | $/, "", text); return text }
      function closing_parenthesis_position(text,   position, depth, character) {     # 与开头那个括号配对的闭括号位置
        depth = 0
        for (position = 1; position <= length(text); position++) {
          character = substr(text, position, 1)
          if (character == "（" || character == "(") depth++
          else if (character == "）" || character == ")") { depth--; if (depth == 0) return position }
        }
        return 0 }
      # 简称里带别的编号时，引用处可以给里面的编号也套上简称：比对前把简称里「编号（…）」的内层括注去掉，两边按同一个形态比。
      # 内层括注认紧跟（`D13（名字）`）与隔着空格（`D13 (Name)`，英文写法）两种，与外层引用同口径；去掉括注时连那段空格一起去掉
      function without_inner_names(text,   head, tail, rest, closing_position, number_segment) {
        head = ""; tail = text
        while (match(tail, NUMBER_PATTERN " *[（(]")) {
          number_segment = substr(tail, RSTART, RLENGTH); sub(/ *[（(]$/, "", number_segment)
          head = head substr(tail, 1, RSTART - 1) number_segment
          rest = substr(tail, RSTART + RLENGTH - 1)
          closing_position = closing_parenthesis_position(rest)
          if (closing_position == 0) { return head rest }
          tail = substr(rest, closing_position + 1)
        }
        return head tail }
      # 行内反引号包着的一段：返回包着 position 的那一段的闭合反引号位置，不在任何一段里（或这一行反引号数是奇数）返回 0。
      function code_span_end(text, position,   scan_index, tick_count, tick_positions) {
        tick_count = 0
        for (scan_index = 1; scan_index <= length(text); scan_index++)
          if (substr(text, scan_index, 1) == "`") { tick_count++; tick_positions[tick_count] = scan_index }
        if (tick_count % 2) return 0
        for (scan_index = 1; scan_index < tick_count; scan_index += 2)
          if (tick_positions[scan_index] < position && position < tick_positions[scan_index + 1]) return tick_positions[scan_index + 1]
        return 0 }
      BEGIN { NUMBER_PATTERN = "[A-Z]+-?[0-9]+([.][0-9]+)*"
              while ((getline definition_line < definitions_path) > 0) {
                split(definition_line, definition_fields, "\037")
                short_name_by_number[definition_fields[1]] = normalize(without_inner_names(definition_fields[2])); raw_short_name_by_number[definition_fields[1]] = definition_fields[2]
                if (definition_fields[3] == document_name) number_registered_on_line[definition_fields[4]] = definition_fields[1] }
              close(definitions_path) }
      { file_lines[FNR] = $0 }
      END {
        for (line_number = 1; line_number <= FNR; line_number++) {
          line = file_lines[line_number]
          if (fence_toggled(line)) continue
          if (in_fence) continue
          # 引用可以被硬折行拆开（`O2（独立解析器\n+ checker）`，或编号在行尾、
          # 括注在下一行）。判定用接上后两行的那一段，报的行号还是编号所在这行。
          joined_text = line " " file_lines[line_number + 1] " " file_lines[line_number + 2]
          registered_number_skipped = 0
          search_position = 1
          while (match(substr(joined_text, search_position), NUMBER_PATTERN)) {
            number_start = search_position + RSTART - 1
            number = substr(joined_text, number_start, RLENGTH)
            if (number_start > length(line)) break                 # 已经扫进下一行，交给下一轮
            previous_character = (number_start > 1) ? substr(joined_text, number_start - 1, 1) : ""
            following_character  = substr(joined_text, number_start + length(number), 1)
            second_following_character    = substr(joined_text, number_start + length(number) + 1, 1)
            search_position = number_start + length(number)
            # `-` `.` `_` 留在排除集里：拿掉能堵住「写成 `-D1` 藏掉裸引用」，但在真实项目的 kb 上误拒正常引用，
            # 误拒比漏检更会把人推去绕过门禁。这条绕法记在 kb-discipline.md 第 5 条的「已知但没拦」里。
            if (previous_character ~ /[A-Za-z0-9._-]/) continue
            if (following_character ~ /[A-Za-z]/) continue
            if (following_character ~ /[0-9]/) continue
            if (following_character == "_") continue              # 标识符的一段（编号后面紧跟 _ 的环境变量名、变量名），不是引用
            if (following_character == "." && second_following_character ~ /[0-9]/) continue  # I-6 出现在 I-6.1 里面
            if (!(number in short_name_by_number)) continue
            # 行内反引号里的编号是命令、路径或照抄的原文的一段：只有它是那一段最后一个词时才算引用（简称补在闭合反引号后面，doc-lint-fix-names.py 补的就是这一形态），夹在中间的不判。
            span_end = code_span_end(line, number_start)
            if (span_end > 0 && substr(line, number_start + length(number), span_end - number_start - length(number)) !~ /^[ \t]*$/) continue
            if (line_number in number_registered_on_line) {
              # 登记行/登记标题：放过它登记的那个编号与简称里含的编号（简称再要求带名字是无限递归）；
              # 同一行对别的编号的引用照查，那正是出过事的位置（登记表的「判什么」列）。
              if (number_registered_on_line[line_number] == number && !registered_number_skipped) { registered_number_skipped = 1; continue }
              if (index(raw_short_name_by_number[number_registered_on_line[line_number]], number) > 0) continue
            }
            text_after_number = substr(joined_text, number_start + length(number))
            prefix_length = 0
            if (match(text_after_number, /^[*`]+/)) { prefix_length += RLENGTH; text_after_number = substr(text_after_number, RLENGTH + 1) }
            if (match(text_after_number, /^ +[（(]/)) {               # 英文写法 `O2 (name)`
              sub(/^ +/, "", text_after_number); prefix_length += RLENGTH - 1 }
            if (text_after_number ~ /^[（(]/) {
              closing_position = closing_parenthesis_position(text_after_number)                      # 配对计数：简称本身可以含括号
              if (closing_position == 0) {
                printf "%d\t括注没闭合\t%s\t%s\n", line_number, number, substr(line, 1, 60)
              } else {
                written_short_name = substr(text_after_number, 2, closing_position - 2)
                if (normalize(without_inner_names(written_short_name)) != short_name_by_number[number])
                  printf "%d\t名字不符\t%s\t写的是「%s」，登记处是「%s」\n", line_number, number, written_short_name, raw_short_name_by_number[number]
                # 跳过简称内部：简称里含别的编号时，不跳就成了新的裸引用，补上名字又引出下一个，无限递归。
                search_position = number_start + length(number) + prefix_length + closing_position
              }
            } else {
              printf "%d\t裸引用\t%s\t%s\n", line_number, number, substr(line, 1, 60)
            }
          }
        }
      }
    ' "$kb_file")"
    [[ -z "$reference_problems" ]] && continue
    problem_count="$(printf '%s\n' "$reference_problems" | wc -l)"
    bad "$relative_path  $problem_count 处编号引用没带简称或简称不符"
    # 只列前 3 条，但要读完全部输入：用 head 截的话前段 printf 吃 SIGPIPE，pipefail 与 set -e 下整个脚本退 141
    printf '%s\n' "$reference_problems" | awk -F'\t' 'NR <= 3 {printf "        :%s  %s %s —— %s\n", $1, $3, $2, $4}'
    howto "每处引用都写成「编号（简称）」，简称照登记位抄，例：「D1（数据可移动性）」。" \
          "编号在引用处只剩一个符号，含义能被悄悄改掉而没有一个字看起来别扭——" \
          "规矩见 rules/kb-discipline.md「编号只能做索引，不能做称呼」。全量清单：DOC_LINT_VERBOSE=1"
    [[ -n "${DOC_LINT_VERBOSE:-}" ]] && printf '%s\n' "$reference_problems" | awk -F'\t' '{printf "        :%s  %s %s —— %s\n", $1, $3, $2, $4}'
    reference_failure_count=$((reference_failure_count+1))
  done
    printf '%d\n' "$reference_failure_count" > "$1"
  }
  printf '%s\n' "$numbering_kb_files" | while IFS= read -r reference_kb_file; do stat --printf='%n\t%s\n' -- "$reference_kb_file"; done > "$temporary_directory/reference-$numbering_language.entries"
  run_in_size_chunks check_reference_citations "$temporary_directory/reference-$numbering_language" "$temporary_directory/reference-$numbering_language.entries"
  while read -r reference_block_failures; do
    numbering_failure_count=$((numbering_failure_count+reference_block_failures))
  done < "$temporary_directory/reference-$numbering_language.counts-all"
}
NUMBERING_LANGUAGES=(zh en ja)
numbering_language_summary=""; numbering_started_languages=(); numbering_pids=()
for numbering_language in "${NUMBERING_LANGUAGES[@]}"; do
  numbering_kb_files=""; numbering_language_file_count=0
  while IFS= read -r kb_file; do
    [[ -n "$kb_file" ]] || continue
    [[ "$(kb_file_language "$kb_file")" == "$numbering_language" ]] || continue
    numbering_kb_files+="$kb_file"$'\n'; numbering_language_file_count=$((numbering_language_file_count+1))
  done <<< "$kb_files"
  numbering_kb_files="${numbering_kb_files%$'\n'}"
  ((numbering_language_file_count)) || continue
  numbering_language_summary+="${numbering_language_summary:+、}$numbering_language $numbering_language_file_count 份"
  # 三种语言互不相干：各起一个子 shell 并行判，输出与失败数各写自己的文件，按语言的顺序回读。
  ( check_numbering_of_language; printf '%d\n' "$numbering_failure_count" > "$temporary_directory/numbering-$numbering_language.count" ) \
    > "$temporary_directory/numbering-$numbering_language.out" 2>&1 &
  numbering_started_languages+=("$numbering_language"); numbering_pids+=($!)
done

# 编译目录（cargo 的 target/ 这类）里的 .md 是工具产物，不扫：认它靠目录里的 CACHEDIR.TAG（缓存目录的通用标记），不按目录名认，
# kb 里叫 target/ 的子目录照扫。跳过的计进「跳过」，逐份打出来（多的打前 20 份）。
find "$PROJECT_ROOT" -not -path '*/.git/*' \( -name '*.md' -o -name CACHEDIR.TAG \) \
     "${EXCLUDED_PATH_ARGUMENTS[@]}" -printf '%p\t%s\n' \
  | awk -F'\t' -v skipped_path="$temporary_directory/cache-skipped" '
      { entry_path[NR] = $1; entry_line[NR] = $0 }
      $1 ~ /\/CACHEDIR\.TAG$/ { cache_directory = $1; sub(/CACHEDIR\.TAG$/, "", cache_directory); cache_directories[cache_directory] = 1 }
      END {
        printf "" > skipped_path
        for (entry = 1; entry <= NR; entry++) {
          if (entry_path[entry] ~ /\/CACHEDIR\.TAG$/) continue
          inside_cache = 0
          for (cache_directory in cache_directories) if (index(entry_path[entry], cache_directory) == 1) { inside_cache = 1; break }
          if (inside_cache) print entry_path[entry] > skipped_path; else print entry_line[entry]
        }
      }' | sort > "$temporary_directory/scan.entries"
run_in_size_chunks scan_document_files "$temporary_directory/scan" "$temporary_directory/scan.entries"
while read -r scan_checked scan_failed scan_skipped; do
  checked_file_count=$((checked_file_count+scan_checked)); failed_file_count=$((failed_file_count+scan_failed)); skipped_file_count=$((skipped_file_count+scan_skipped))
done < "$temporary_directory/scan.counts-all"
mapfile -t cache_skipped_files < <(sort "$temporary_directory/cache-skipped")
if ((${#cache_skipped_files[@]})); then
  skipped_file_count=$((skipped_file_count+${#cache_skipped_files[@]}))
  warn "跳过编译目录（带 CACHEDIR.TAG）里的 ${#cache_skipped_files[@]} 份 .md："
  for cache_skipped_file in "${cache_skipped_files[@]:0:20}"; do warn "  ${cache_skipped_file#"$PROJECT_ROOT"/}"; done
  ((${#cache_skipped_files[@]} <= 20)) || warn "  另有 $(( ${#cache_skipped_files[@]} - 20 )) 份没列出"
fi

# E. 引用了不存在的不变量编号：检索只端出那条引用，模型照单全收。
undefined_reference_count=0
if [[ -n "$kb_files" ]]; then
  # 定义 = 表格行首的编号，别处都是引用。围栏与历史节里的不算：历史节的表是删除记录，不能给引用背书；
  # 历史节里记的是删掉了哪些，提到已删的编号也不算引用。
  # 两遍 awk 一把过：第一遍收定义，第二遍逐行查引用；逐行起 grep 的写法在大 kb 上占掉整趟的八成时间。
  defined_invariants_file="$temporary_directory/defined-invariants.txt"
  mapfile -t kb_file_list <<< "$kb_files"
  awk -v history_heading="$HISTORY_HEADING_PATTERN" "$FENCE_AWK_FUNCTION"'
    BEGIN { history_pattern = "^" history_heading "[ \t]*$" }
    FNR == 1 { in_fence = 0; in_history = 0 }
    in_history { next }
    $0 ~ history_pattern { in_history = 1; next }
    fence_toggled($0) { next }
    in_fence { next }
    match($0, /^\| *I-[0-9]+(\.[0-9]+)+ *\|/) { id = substr($0, RSTART, RLENGTH); match(id, /I-[0-9]+(\.[0-9]+)+/); print substr(id, RSTART, RLENGTH) }
  ' "${kb_file_list[@]}" | sort -u > "$defined_invariants_file"

  while IFS=$'\t' read -r kb_file line_number invariant_id; do
    [[ -n "$kb_file" ]] || continue
    relative_path="${kb_file#"$PROJECT_ROOT"/}"
    bad "$relative_path:$line_number  引用了没有定义的不变量编号 $invariant_id"
    howto "要么在 kb/invariants.md 里把 $invariant_id 真的写成一行（可判定的陈述 + 检查状态），" \
          "要么删掉这处引用。引用一个不存在的编号，检索出来看不出它不存在——" \
          "而模型不会说找不到，它会补一个。"
    undefined_reference_count=$((undefined_reference_count+1))
  done < <(awk -v defined_path="$defined_invariants_file" -v history_heading="$HISTORY_HEADING_PATTERN" "$FENCE_AWK_FUNCTION"'
    BEGIN { while ((getline defined_line < defined_path) > 0) defined[defined_line] = 1; close(defined_path)
            PROCINFO["sorted_in"] = "@ind_str_asc"; history_pattern = "^" history_heading "[ \t]*$" }
    FNR == 1 { in_fence = 0; in_history = 0 }
    in_history { next }
    fence_toggled($0) { next }
    in_fence { next }
    $0 ~ history_pattern { in_history = 1; next }
    /^\| *I-[0-9]+(\.[0-9]+)+ *\|/ { next }
    {
      line = $0; delete seen
      while (match(line, /I-[0-9]+(\.[0-9]+)+/)) { seen[substr(line, RSTART, RLENGTH)] = 1; line = substr(line, RSTART + RLENGTH) }
      for (id in seen) if (!(id in defined)) printf "%s\t%d\t%s\n", FILENAME, FNR, id
    }
  ' "${kb_file_list[@]}")
fi

for numbering_pid in ${numbering_pids[@]+"${numbering_pids[@]}"}; do wait "$numbering_pid" || true; done   # shell-lint:exit-collected 成败由计数文件判，见下面的回读
for numbering_language in ${numbering_started_languages[@]+"${numbering_started_languages[@]}"}; do
  cat "$temporary_directory/numbering-$numbering_language.out"
  [[ -s "$temporary_directory/numbering-$numbering_language.count" ]] \
    || die "编号检查的 $numbering_language 那一路没跑完（上面是它的输出）" \
           "看上面最后一行的报错；要单线程复现：DOC_LINT_JOBS=1 bash scripts/doc-lint.sh。"
  read -r numbering_language_failures < "$temporary_directory/numbering-$numbering_language.count"
  numbering_failure_count=$((numbering_failure_count+numbering_language_failures))
done

# ── K. 规则清单：rules/ 与 @ 引用必须逐项相等 ─────────────
# 没被 @ 引用的规则不进上下文，看起来却和生效的一样；引用不存在的文件只是不展开，也不报错。同一个判据管三处：
#   SOP 仓的 CLAUDE.md ↔ rules/
#   SOP 仓的 templates/CLAUDE.project.md ↔ rules/：install.sh 拿它铺新项目的 CLAUDE.md，模板漏一条，新项目从第一天起就少读一条
#   项目的 CLAUDE.md ↔ 装进来的副本 .claude/<族名>/rules/
# 项目本地的 .claude/rules/ 由项目自己的门禁阶段管。
# 有意不 @ 常驻、开会话读一次的规则，在同一份 .md 文件里写 <!-- doc-lint:read-once <文件名> … -->（空格分隔）登记，不算漏引；
# 登记了却不在 rules/ 里的照报「引用了不存在的文件」。项目那一路另认项目本地的 .claude/rules/：
# 开会话读一次登记的名字在那里有一份，也不算悬空；两处都没有的照报。@ 引用只认副本那一个前缀，不另认。
metadata_failure_count=0
# `|| true`：I18N 不在时 sed 退 2，pipefail 下整条管道跟着退 2，set -e 把脚本当场带走。
RULES_PACKAGE_FAMILY="$(package_i18n_value family)"
[[ -n "$RULES_PACKAGE_FAMILY" ]] || RULES_PACKAGE_FAMILY=singlefs-ai-sop
check_rule_references() { # check_rule_references <被查的 .md 文件，相对项目根> <@ 之后的前缀> <rules 目录> <sop|template|project>
  local markdown_relative_path="$1" prefix="$2" rules_directory="$3" reference_kind="$4" rule_files_on_disk referenced unreferenced_rules dangling_references
  rule_files_on_disk="$(find "$rules_directory" -maxdepth 1 -name '*.md' -printf '%f\n' | sort)"
  referenced="$(grep -oE "@${prefix//./\\.}[A-Za-z0-9._-]+\.md" "$PROJECT_ROOT/$markdown_relative_path" | sed 's|.*/||' | sort -u || true)"
  read_once_rules="$(grep -oE '<!-- *doc-lint:read-once[^>]*-->' "$PROJECT_ROOT/$markdown_relative_path" | grep -oE '[A-Za-z0-9._-]+\.md' | sort -u || true)"
  referenced="$(printf '%s\n%s\n' "$referenced" "$read_once_rules" | grep -v '^$' | sort -u || true)"
  unreferenced_rules="$(comm -23 <(printf '%s\n' "$rule_files_on_disk" | grep -v '^$' || true) \
                      <(printf '%s\n' "$referenced" | grep -v '^$' || true))"
  dangling_references="$(comm -13 <(printf '%s\n' "$rule_files_on_disk" | grep -v '^$' || true) \
                    <(printf '%s\n' "$referenced" | grep -v '^$' || true))"
  if [[ "$reference_kind" == project && -n "$dangling_references" && "${DOC_LINT_BREAK:-}" != read-once-copy-only ]]; then
    local dangling_reference still_dangling_references=""
    while IFS= read -r dangling_reference; do
      [[ -n "$dangling_reference" ]] || continue
      if grep -qxF -- "$dangling_reference" <<<"$read_once_rules" && [[ -f "$PROJECT_ROOT/.claude/rules/$dangling_reference" ]]; then continue; fi
      still_dangling_references+="$dangling_reference"$'\n'
    done <<<"$dangling_references"
    dangling_references="${still_dangling_references%$'\n'}"
  fi
  if [[ -n "$unreferenced_rules" ]]; then
    case "$reference_kind" in
      sop) bad "这些规则文件存在，但 CLAUDE.md 没有 @ 引用：$(printf '%s' "$unreferenced_rules" | tr '\n' ' ')"
           howto "在 CLAUDE.md 的规则清单里补一行 @rules/<文件名>。" \
                 "没被引用的规则不会被读进上下文——它躺在 rules/ 里，看起来却和生效的规则一模一样。" ;;
      template) bad "这些规则文件存在，但 $markdown_relative_path 没有 @ 引用：$(printf '%s' "$unreferenced_rules" | tr '\n' ' ')"
           howto "在 $markdown_relative_path 的规则清单里补一行 @$prefix<文件名>。" \
                 "install.sh 拿它铺新项目的 CLAUDE.md：模板漏一条，新项目从第一天起就少读一条规则。" ;;
      project) bad "装进来的副本里有这些规则，但 CLAUDE.md 没有 @ 引用：$(printf '%s' "$unreferenced_rules" | tr '\n' ' ')"
           howto "在 CLAUDE.md 的规则清单里补一行 @$prefix<文件名>。" \
                 "副本里有、CLAUDE.md 没 @ 的规则不会被读进上下文——装了等于没装。" ;;
    esac
    metadata_failure_count=$((metadata_failure_count+1))
  fi
  if [[ -n "$dangling_references" ]]; then
    case "$reference_kind" in
      sop) bad "CLAUDE.md 引用了不存在的规则：$(printf '%s' "$dangling_references" | tr '\n' ' ')"
           howto "把这几行删掉，或者把文件补上。引用不存在的文件不会报错，那一行只是不展开——" \
                 "CLAUDE.md 读起来照样完整，而那条规矩根本没进来。" ;;
      template) bad "$markdown_relative_path 引用了不存在的规则：$(printf '%s' "$dangling_references" | tr '\n' ' ')"
           howto "把这几行删掉，或者改成现在的文件名。模板里悬空的引用会原样铺进新项目。" ;;
      project) bad "CLAUDE.md 引用了副本里没有的规则：$(printf '%s' "$dangling_references" | tr '\n' ' ')"
           howto "上游多半把这条规则合并或改名了：看 .claude/$RULES_PACKAGE_FAMILY/CHANGELOG.md 里是哪一版动的，" \
                 "把这一行换成现在的文件名，或者删掉。悬空的引用不报错，那条规矩根本没进来。" \
                 "开会话读一次登记的是项目自己的规则的，规则文件要在 .claude/rules/ 下（那里有一份就不算悬空）。" ;;
    esac
    metadata_failure_count=$((metadata_failure_count+1))
  fi
}
if [[ -d "$PROJECT_ROOT/rules" ]]; then
  if [[ -f "$PROJECT_ROOT/CLAUDE.md" ]]; then check_rule_references CLAUDE.md "rules/" "$PROJECT_ROOT/rules" sop; fi
  if [[ -f "$PROJECT_ROOT/templates/CLAUDE.project.md" ]]; then
    check_rule_references templates/CLAUDE.project.md ".claude/$RULES_PACKAGE_FAMILY/rules/" "$PROJECT_ROOT/rules" template
  fi
elif [[ -d "$PROJECT_ROOT/.claude/$RULES_PACKAGE_FAMILY/rules" && -f "$PROJECT_ROOT/CLAUDE.md" ]]; then
  check_rule_references CLAUDE.md ".claude/$RULES_PACKAGE_FAMILY/rules/" "$PROJECT_ROOT/.claude/$RULES_PACKAGE_FAMILY/rules" project
fi

# ── L. 警告记录：.claude/warnings/<日期>.md ────────────────
# 门禁看不见对话，只查写下来的那一半（rules/pushback-discipline.md）：文件名按日期、每个小节四项齐全。
warnings_directory="$PROJECT_ROOT/.claude/warnings"
if [[ -d "$warnings_directory" ]]; then
  while IFS= read -r warning_file; do
    [[ -n "$warning_file" ]] || continue
    warning_relative_path="${warning_file#"$PROJECT_ROOT"/}"; warning_file_name="$(basename "$warning_file")"
    if [[ ! "$warning_file_name" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}\.md$ ]]; then
      bad "$warning_relative_path  警告记录的文件名必须是 YYYY-MM-DD.md"
      howto "按日期建文件，一天一个，例： .claude/warnings/2026-09-06.md" \
            "分日期是为了不用回头改旧文件——警告写下就是当时的记录" \
            "。"
      metadata_failure_count=$((metadata_failure_count+1)); continue
    fi
    # 形态对了，日子还要真有、不晚于今天：2026-99-99、2026-11-31 照样是编的（判据同 M，lib.sh 的 date_range_reason）
    if date_range_reason "${warning_file_name%.md}" "$DATE_TODAY_CACHED" "$DATE_LOWER_BOUND_CACHED" "$PROJECT_START_DATE"; then
      bad "$warning_relative_path  文件名里的日期 ${warning_file_name%.md} 不可能：$DATE_REASON"
      howto "文件名写提出警告的那一天，例： .claude/warnings/2026-09-06.md" \
            "不知道是哪天就去查（git log 这份文件、或者当时的对话记录），别填一个占位日期。"
      metadata_failure_count=$((metadata_failure_count+1)); continue
    fi
    warning_problems="$(awk -v proposal_item="${WARNING_RECORD_ITEMS[0]}" -v objection_item="${WARNING_RECORD_ITEMS[1]}" -v risk_item="${WARNING_RECORD_ITEMS[2]}" -v outcome_item="${WARNING_RECORD_ITEMS[3]}" "$FENCE_AWK_FUNCTION"'
      function report_section_missing_items(   missing_items) {
        section_count++; missing_items = ""
        if (!has_proposal) missing_items = missing_items " " proposal_item
        if (!has_objection) missing_items = missing_items " " objection_item
        if (!has_risk) missing_items = missing_items " " risk_item
        if (!has_outcome) missing_items = missing_items " " outcome_item
        if (missing_items != "") printf "%d\t%s\t%s\n", section_line, section_title, missing_items
      }
      fence_toggled($0) { next }
      in_fence { next }
      /^## / { if (section_title != "") report_section_missing_items(); section_title = substr($0, 4); has_proposal=has_objection=has_risk=has_outcome=0; section_line=FNR; next }
      section_title != "" {
        if (index($0, proposal_item)) has_proposal=1
        if (index($0, objection_item)) has_objection=1
        if (index($0, risk_item)) has_risk=1
        if (index($0, outcome_item)) has_outcome=1
      }
      END { if (section_title != "") report_section_missing_items(); if (section_count == 0) print "0\t\tNO_SECTION" }
    ' "$warning_file")"
    [[ -z "$warning_problems" ]] && continue
    while IFS= read -r warning_problem; do
      warning_line_number="$(printf '%s' "$warning_problem" | cut -f1)"; warning_section="$(printf '%s' "$warning_problem" | cut -f2)"
      warning_missing_items="$(printf '%s' "$warning_problem" | cut -f3)"
      if [[ "$warning_missing_items" == NO_SECTION ]]; then
        bad "$warning_relative_path  里一个 ## 小节都没有，这份警告记录是空的"
        howto "一次警告一个 ## 小节，四项都要有：${WARNING_RECORD_ITEMS[0]} ${WARNING_RECORD_ITEMS[1]} ${WARNING_RECORD_ITEMS[2]} ${WARNING_RECORD_ITEMS[3]}" \
              "格式见 rules/pushback-discipline.md。建了个空文件比没建更糟：" \
              "它看起来像「记过了」。"
      else
        bad "$warning_relative_path:$warning_line_number  「$warning_section」缺这几项：$warning_missing_items"
        howto "四项都要有：${WARNING_RECORD_ITEMS[0]} ${WARNING_RECORD_ITEMS[1]} ${WARNING_RECORD_ITEMS[2]} ${WARNING_RECORD_ITEMS[3]}" \
              "缺哪一项就少哪一半：没有异议不知道当初反对的是什么，" \
              "没有已知风险不知道该盯什么现象，没有结果不知道最后到底怎么办了。"
      fi
      metadata_failure_count=$((metadata_failure_count+1))
    done <<< "$warning_problems"
  # 目录下每一份都要是警告记录：只找 *.md 的话 2026-12-10.txt 这种写错后缀的一份都看不见。点开头的（.keep 这类占位文件）不算
  done < <(find "$warnings_directory" -mindepth 1 -maxdepth 1 -not -type d -not -name '.*' | sort)
fi

say ""
set_document_language "$DEFAULT_DOCUMENT_LANGUAGE"
if [[ $WORDLIST -ne 1 ]]; then
  warn "本语言（$DOCUMENT_LANGUAGE）没有词表，以下检查**未实现**，不是通过："
  warn "  A 正文历史陈述（原为 / 曾经 / 已废弃 …）"
  if [[ $REFERENCE_WORDLIST -eq 1 ]]; then
    warn "  D kb 的时间指代（本轮 / 这一轮 …）；位置指代与自称按本语言的词表判了"
  else
    warn "  D kb 的位置指代与自指称呼"
  fi
  warn "  I 文风（翻译腔 / 古风腔 / 过度解释）"
  howto "要补就在 scripts/doc-lint.sh 的 HISTORY_STATEMENT_PATTERNS 与 position_reference_pattern / self_reference_pattern 里加本语言的词表，" \
        "并在 scripts/fixtures/ 下配该语言的红样本与踩边界的绿样本（日文的在 doc-lint-ja/）。" \
        "在那之前这几类违规不会被拦——绿灯不代表这几条验过了。"
fi
if [[ $failed_file_count -gt 0 || $undefined_reference_count -gt 0 || $numbering_failure_count -gt 0 || $exclude_failure_count -gt 0 || $carrier_failure_count -gt 0 || $metadata_failure_count -gt 0 ]]; then
  bad "文档铁律检查失败：$failed_file_count 个文件违规、$undefined_reference_count 处编号引用无定义、$numbering_failure_count 处编号定义/引用不合规、$exclude_failure_count 条排除项不合规、$carrier_failure_count 条历史登记不合规、$metadata_failure_count 处规则清单/警告记录不合规（检查 $checked_file_count，跳过 $skipped_file_count）"   # gate-lint:summary
  exit 1
fi
if [[ $checked_file_count -eq 0 ]]; then
  warn "一份 .md 都没检查到（跳过 $skipped_file_count 份），本阶段无对象可判"
  exit 77
fi
warn "位置指代与自指称呼这两条是**启发式**：只认句首或标点之后的常见说法，"
warn "  「按本决策办」这种嵌在句中的漏得掉。绿不代表这两条穷举过了。"
ok "文档铁律检查通过（检查 $checked_file_count，跳过 $skipped_file_count；kb 的编号按语言各判：${numbering_language_summary:-0 份}；DOC_LINT_VERBOSE=1 看全部）"
