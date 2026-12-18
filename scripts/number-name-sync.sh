#!/usr/bin/env bash
# gate-similar: doc-lint.sh 它判 markdown 里的「编号（简称）」；这一道把同一条判据延到 kb 之外的源码注释与记录。登记标题的解析两边各写了一份，没抽成共用：doc-lint 那份在 awk 里、按 markdown 的结构认，抽出来要先把它从 awk 里拆出来
# gate-similar: link-targets.py 它判文档里的相对链接与节序号，判的对象与判法都不同；读 .claude/doc-lint-exclude 的那一段两边都调 evidence-exclude.py，不各抄一份
# admission: always 判的是此刻仓里的源码注释与记录，几秒跑完；每一轮门禁都现判
# run-condition: command python3
# 编号与简称在 doc-lint 够不到的地方也要一致。
#
# doc-lint.sh 只管 kb 里的 markdown；这一道管 kb 之外的源码注释（.rs）与记录（.md）
# （rules/kb-discipline.md 第 5 条：编号只能做索引，不能做称呼）。
#
# 登记位：只读 kb 目录（.claude/kb-directories 登记，没登记就是 .claude/kb）下 experiments/*.md（E 编号）与
#   decisions/*.md（D 编号）各文件的首行 `## <编号> <简称> —— <状态>`，与 doc-lint 的「登记标题」同形态。别处登记的编号这一道不认。
# 射程：默认扫仓根下的 .rs / .md（SCANNED_SUFFIXES；kb 目录、装进项目的 SOP 副本、fixtures 与冻结证据除外），
#   也可以把目录作为参数给，后缀照样只认这两种。
# 冻结证据按项目根的 .claude/doc-lint-exclude 绕开：原样保存的输入，要改只能连同重跑一起改。
# 比对前的规整法同 doc-lint.sh 的编号引用检查，括注里的内层编号带不带简称都行；引用认 `D1（简称）`、`D1 （简称）`，.md 里另认 `D1 (Name)`。
# 认不出的：括注跨行的引用（doc-lint 接上后两行判，这里只看一行；源码注释续行带着 // 前缀，接上就成了简称的一部分）；
#   比 doc-lint 窄的几种写法（紧跟的半角括号、隔着 ** 或反引号的括注、括注里没有字母与汉字的），理由写在 references_in_line 旁边。
#
# 用法：
#   number-name-sync.sh [仓根] [要扫的目录…]
# kb 目录不存在、或一个文件都没扫到时退 77（本次无对象可判），不报绿。
set -uo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/preflight.sh"
preflight "${BASH_SOURCE[0]}" "$@"; set -- ${PREFLIGHT_ARGUMENTS[@]+"${PREFLIGHT_ARGUMENTS[@]}"}
NUMBER_NAME_PACKAGE_SCRIPTS="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
export NUMBER_NAME_PACKAGE_SCRIPTS
REPOSITORY_ROOT="${1:-.}"
if ! cd "$REPOSITORY_ROOT" 2>/dev/null; then
  echo "  ✗ 找不到仓根：$REPOSITORY_ROOT" >&2
  echo "     → 怎么办：把仓根作为第一个参数传进来： bash scripts/number-name-sync.sh <仓根> [要扫的目录…]" >&2
  exit 2
fi
shift 2>/dev/null || true

export NUMBER_NAME_DIRS="$*"

python3 - <<'PY'
import re, glob, os, sys
sys.dont_write_bytecode = True
sys.path.insert(0, os.environ['NUMBER_NAME_PACKAGE_SCRIPTS'])
from preflight import load_package_module
PACKAGE_FAMILY = load_package_module('package_family', 'package-family.py')
EVIDENCE_EXCLUDE = load_package_module('evidence_exclude', 'evidence-exclude.py')

REGISTRY_TABLE = load_package_module('registry_table', 'registry-table.py')

# kb 目录登记（rules/kb-discipline.md）：.claude/kb-directories 登记的目录，没登记就是默认的 .claude/kb；判法在 registry-table.py
try:
    KB_SCAN_DIRECTORIES = REGISTRY_TABLE.kb_directory_paths('.') or ['.claude/kb']
except REGISTRY_TABLE.RegistryProblem as problem:
    print(f'  ✗ {problem.message}', file=sys.stderr)
    print(f'     → 怎么办：{problem.next_step}', file=sys.stderr)
    sys.exit(2)
if not any(os.path.isdir(directory) for directory in KB_SCAN_DIRECTORIES):
    print(f"  ! kb 目录（{'、'.join(KB_SCAN_DIRECTORIES)}）不在，没有登记位可比，本阶段无对象可判")
    sys.exit(77)

# 编号的形状与 doc-lint.sh 的 NUMBER_PATTERN 同：简称里带的别的编号不只 D、E 两种
NUMBER_PATTERN = r'[A-Z]+-?[0-9]+(?:[.][0-9]+)*'
# 简称里带别的编号时，引用处可以给里面的编号也套上简称（rules/kb-discipline.md 第 5 条）：比对前把「编号（…）」的内层括注去掉，
# 两边按同一个形态比。内层括注认紧跟与隔着空格两种、全角与半角括号，连那段空格一起去掉；判法照 doc-lint.sh 的 without_inner_names。
INNER_NUMBER_WITH_NAME = re.compile('(' + NUMBER_PATTERN + ') *[（(]')
def without_inner_names(text):
    kept_parts = []
    remaining_text = text
    while True:
        inner_match = INNER_NUMBER_WITH_NAME.search(remaining_text)
        if inner_match is None:
            return ''.join(kept_parts) + remaining_text
        kept_parts.append(remaining_text[:inner_match.start()] + inner_match.group(1))
        nesting_depth = 0
        closing_position = None
        for position in range(inner_match.end() - 1, len(remaining_text)):
            if remaining_text[position] in '（(':
                nesting_depth += 1
            elif remaining_text[position] in '）)':
                nesting_depth -= 1
                if nesting_depth == 0:
                    closing_position = position
                    break
        if closing_position is None:
            return ''.join(kept_parts) + remaining_text[inner_match.end() - 1:]
        remaining_text = remaining_text[closing_position + 1:]

# 比对前与 doc-lint.sh 判「名字不符」同一个规整法（它的 normalize）：去掉内层括注，去掉强调标记 * 与 `，连续空白压成一个，
# 去掉编号后面的那个空格（去掉内层括注后「D1（名字）的」成了「D1的」，与登记的「D1 的」只差这一个空格），去掉两端空白
NUMBER_FOLLOWED_BY_SPACE = re.compile('(' + NUMBER_PATTERN + ') ')
def normalized_short_name(text):
    text = re.sub(r'[ \t]+', ' ', re.sub(r'[*`]', '', without_inner_names(text)))
    return NUMBER_FOLLOWED_BY_SPACE.sub(r'\1', text).strip()

# 引用的边界与 doc-lint.sh 判编号引用那一段同：编号前面不是字母、数字、`.`、`_`、`-`，后面不是字母、数字、`_`、`.数字`。
# 括注认三种：紧跟的全角「（」；隔着空格的全角「（」；.md 里隔着空格的半角「(」（英文写法 `D1 (Name)`）。两种括号一起配对计深度（简称本身可以含括号）。
# 比 doc-lint 窄的地方（kb 之外的文本不按「编号后面的括注就是简称」的约定写，照 doc-lint 那样认会把注释当简称）：
#   紧跟的半角「(」与源码里的半角括号不认（`D2(k)` 是代码）；编号与括注之间隔着 `**`、反引号的不认（「`E2`（`mount.rs:1374`）」是注释）；
#   括注里没有一个字母或汉字的不认（「D18 (28)」是次数）；半角括注落在「」里的不认（照抄的原话，「改装置重跑 E139 (Recommended)」是选项标签）。
# 行内反引号里的编号不判（命令、路径、照抄的原文，doc-lint 同样不判夹在中间的）。
# 一处引用的括注里的编号是简称的一部分，不再当引用判。括注不配对的不认。
REFERENCE_NUMBER = re.compile(r'(?<![A-Za-z0-9._-])([ED]\d+)(?![A-Za-z0-9_]|\.[0-9])')
FULL_WIDTH_OPENING = re.compile(r' *（')
SPACED_HALF_WIDTH_OPENING = re.compile(r' +\(')
NAME_CHARACTER = re.compile(r'[A-Za-z\u3040-\u30ff\u4e00-\u9fff]')
CODE_SPAN = re.compile(r'`[^`]*`')
QUOTATION = re.compile(r'「[^「」]*」')
def inside_any(spans, position):
    return any(span.start() < position < span.end() for span in spans)
def references_in_line(line, registered_numbers, half_width_allowed):
    covered_until = 0
    code_spans = list(CODE_SPAN.finditer(line)) if line.count('`') % 2 == 0 else []
    quotations = list(QUOTATION.finditer(line))
    for number_match in REFERENCE_NUMBER.finditer(line):
        if number_match.start() < covered_until or number_match.group(1) not in registered_numbers:
            continue
        if inside_any(code_spans, number_match.start()):
            continue
        opening_match = FULL_WIDTH_OPENING.match(line, number_match.end())
        if opening_match is None and half_width_allowed and not inside_any(quotations, number_match.start()):
            opening_match = SPACED_HALF_WIDTH_OPENING.match(line, number_match.end())
        if opening_match is None:
            continue
        opening_position = opening_match.end() - 1
        nesting_depth = 0
        for position in range(opening_position, len(line)):
            if line[position] in '（(':
                nesting_depth += 1
            elif line[position] in '）)':
                nesting_depth -= 1
                if nesting_depth == 0:
                    written_short_name = line[opening_position + 1:position]
                    if NAME_CHARACTER.search(written_short_name):
                        yield number_match.group(1), written_short_name
                    covered_until = position + 1
                    break

# 登记位按语言分开收：译文（.en.md、.ja.md 这类带语言后缀的）里的简称是译过的，一个编号在每种语言里各有一处登记位
registered_short_names_by_language = {}
for kb_directory in KB_SCAN_DIRECTORIES:
  for registry_glob, number_prefix in ((os.path.join(kb_directory, 'experiments', '*.md'), 'E'), (os.path.join(kb_directory, 'decisions', '*.md'), 'D')):
    for registry_file in glob.glob(registry_glob):
        first_line = open(registry_file, encoding='utf-8').read().split('\n', 1)[0]
        heading_match = re.match(r'## (' + number_prefix + r'\d+) (.+?)\s*——', first_line)
        if heading_match:
            registered_short_names_by_language.setdefault(PACKAGE_FAMILY.file_language(registry_file), {})[heading_match.group(1)] = heading_match.group(2).strip()



SKIPPED_DIRECTORY_NAMES = {'.git', 'node_modules'}
# 编译目录（cargo 的 target/ 这类）认目录里的 CACHEDIR.TAG，不按名字认：项目里叫 target 的普通目录照扫（同 doc-lint.sh）。
CACHE_DIRECTORY_TAG = 'CACHEDIR.TAG'


# 装进项目的 SOP 副本不扫：它是上游的文件，判它等于在项目侧判上游。
SKIPPED_PATH_PREFIXES = tuple(directory.rstrip('/') + '/' for directory in KB_SCAN_DIRECTORIES) + (PACKAGE_FAMILY.installed_package_directory(),) + EVIDENCE_EXCLUDE.frozen_evidence_prefixes('.')
# 不扫 .sh / .py：脚本里的 `D1（简称）` 多半是格式说明或样本数据，扫它们假红压倒真红（实测）。
SCANNED_SUFFIXES = ('.rs', '.md')
given_directories = [directory for directory in os.environ.get('NUMBER_NAME_DIRS', '').split() if directory]
scan_roots = given_directories or ['.']
scanned_files = []
for scan_root in scan_roots:
    for directory, subdirectories, file_names in os.walk(scan_root):
        subdirectories[:] = [subdirectory for subdirectory in subdirectories if subdirectory not in SKIPPED_DIRECTORY_NAMES and subdirectory != 'fixtures'
                             and not os.path.exists(os.path.join(directory, subdirectory, CACHE_DIRECTORY_TAG))]
        for name in file_names:
            if not name.endswith(SCANNED_SUFFIXES):
                continue
            path = os.path.normpath(os.path.join(directory, name))
            if any(path.startswith(prefix) for prefix in SKIPPED_PATH_PREFIXES):
                continue
            scanned_files.append(path)

mismatches = []
for scanned_file in sorted(set(scanned_files)):
    registered_short_name_by_number = registered_short_names_by_language.get(PACKAGE_FAMILY.file_language(scanned_file), {})
    for line_number, line in enumerate(open(scanned_file, encoding='utf-8', errors='ignore'), 1):
        for number, written_short_name in references_in_line(line, registered_short_name_by_number, scanned_file.endswith('.md')):
            if normalized_short_name(registered_short_name_by_number[number]) != normalized_short_name(written_short_name):
                mismatches.append((scanned_file, line_number, number, written_short_name, registered_short_name_by_number[number]))

if mismatches:
    print('  ✗ 编号的简称与登记位不符：')
    # 默认只列前 15 处；NUMBER_NAME_SYNC_VERBOSE=1 逐处全列、不截断写的那一段（同 doc-lint 的 DOC_LINT_VERBOSE）
    is_verbose = os.environ.get('NUMBER_NAME_SYNC_VERBOSE') == '1'
    listed_mismatches = mismatches if is_verbose else mismatches[:15]
    for scanned_file, line_number, number, written_short_name, registered_short_name in listed_mismatches:
        written_text = written_short_name if is_verbose else written_short_name[:24]
        print(f'     {scanned_file}:{line_number}  {number} 写的「{written_text}」，登记处是「{registered_short_name}」')
    if len(mismatches) > len(listed_mismatches):
        print(f'     …… 另有 {len(mismatches)-len(listed_mismatches)} 处；全量清单：NUMBER_NAME_SYNC_VERBOSE=1')
    print('     → 简称照登记位抄（各正文首行 `## D<n> 简称 —— 状态`）。')
    print('     → 括注里全角、半角括号一起配对：简称自己带括号的，左右括号的个数要对得上。')
    print('     → 冻结证据目录不在扫描范围：那是原样保存的输入，改它等于让产物对不上输入。')
    sys.exit(1)

scanned_file_count = len(set(scanned_files))
if scanned_file_count == 0:
    print(f"  ! 扫描范围（{'、'.join(scan_roots)}）里一个 {' / '.join(SCANNED_SUFFIXES)} 文件都没有，本阶段无对象可判")
    sys.exit(77)
print(f'  ✓ 编号与简称一致（扫 {scanned_file_count} 个文件，冻结证据按证据链原样保留）')
PY
