#!/usr/bin/env python3
# admission: always 每一次调都按此刻的登记位补此刻那几份文件里的引用，上一次的结论不替这一次作保
# run-condition: none 只读写点名的 Markdown 文件，除了 python3 之外没有环境要求
"""kb 里缺简称的编号引用，按登记位补成「编号（简称）」（rules/kb-discipline.md 第 5 条）。只补、不判：对不对仍由 doc-lint.sh 判。

用法：
    doc-lint-fix-names.py <文件.md> … [--registry-root <目录>]… [--dry-run]
        登记位从这些目录下的全部 .md 收：给了 --registry-root（可以给几次）就只收给的；
        没给就收当前目录（项目根）的 .claude/kb-directories 登记的全部目录（与 doc-lint.sh 同一份判法：lib.sh 的 kb_directories），
        没登记就收 .claude/kb
    doc-lint-fix-names.py --selftest
弄坏开关（DOC_LINT_FIX_NAMES_BREAK，只给自证用；打开后 --selftest 必须判红）：
    touch-registry          登记位那一行也补            → 「登记标题那一行不动」那一项红
    ignore-not-numbers      不认 not-numbers 声明        → 「not-numbers 声明过的 Z3」那一项红
    ignore-local            不认页内定义                  → 「页内表格首列定义了 C120」那一项红
    ignore-kb-directories   不读 .claude/kb-directories   → 「登记在 .claude/kb-directories 里的目录」那一项红
    fix-path-segments       前面是 / 或后面紧跟 - . 的也补 → 「后面紧跟 - 或前面是 / 的 D1」那一项红

登记位只认 doc-lint.sh 认的两种（与它判登记位的那一段同一份判法）：
    表格上方单独一行 <!-- doc-lint:registry name-col=N -->，该表每行首列的编号即登记位，简称取第 N 列；
    登记标题 `## D1 <简称> —— 已定`，简称取编号之后、破折号之前那一段。
补哪些：正文里（围栏代码块之外、历史节也算）孤零零的编号——后面没有紧跟「（」或「(」的；编号的形状与 doc-lint.sh 同：[A-Z]+-?[0-9]+([.][0-9]+)*。
不补：登记位所在的那一行（登记标题行、登记表的行）；一个编号在登记位里有多处、或没有登记位的（那是 doc-lint 该红的事，不替它遮）；
      前面紧挨着字母、数字、`-`、`.`、`_` 的（`-D1`、`e57_field`），后面紧挨着字母、数字、`_`、`.数字` 的（与 doc-lint.sh 同）；
      doc-lint 判缺简称、但多半是路径或文件名一段的：前面是 `/`，或后面紧跟 `-`、`.`（`notes/D1`、`D1-相关`、`D1.md`）——不补，逐处列成要手改；
      登记目录里被 <!-- doc-lint:not-numbers … --> 声明成术语的；
      要补的那一页自己像在定义它的（围栏与登记表之外，表格行首列就是它，或行首写成「N1：」「**N1**:」「N1 =」）：这一页的编号整页不补，列成补不了，由人判是页内局部名（改名）还是全局编号（手补）。
退出码：0 补完（或没有要补的）；1 有编号补不了（登记多处或没登记）或要手改，逐个列出；2 用法错、文件不在。
"""
import glob
import os
import re
import shutil
import sys
import tempfile

sys.dont_write_bytecode = True
sys.path.insert(0, os.path.dirname(os.path.realpath(__file__)))
from preflight import load_package_module, preflight  # noqa: E402
PACKAGE_FAMILY = load_package_module('package_family', 'package-family.py')
BREAK_SWITCH_SELFTEST = load_package_module('break_switch_selftest', 'break-switch-selftest.py')
REGISTRY_TABLE = load_package_module('registry_table', 'registry-table.py')

BREAK_ENVIRONMENT_VARIABLE = "DOC_LINT_FIX_NAMES_BREAK"
ENABLED_BREAK_SWITCH = os.environ.get(BREAK_ENVIRONMENT_VARIABLE, "")
# 弄坏开关 → 打开后自证必须红在哪个样本上
BREAK_SWITCHES = {
    "touch-registry": "登记标题那一行不动、正文里的 D1 补一处",
    "ignore-not-numbers": "not-numbers 声明过的 Z3 不补也不列成补不了、D1 照补",
    "ignore-local": "页内表格首列定义了 C120：整页不补它、列成页内定义，D1 照补",
    "ignore-kb-directories": "登记在 .claude/kb-directories 里的目录应当收进登记位来源",
    "fix-path-segments": "doc-lint 判缺简称、后面紧跟 - 或前面是 / 的 D1 不补、逐处列成要手改",
}
NUMBER_IDENTIFIER_PATTERN = r"[A-Z]+-?[0-9]+(?:[.][0-9]+)*"
NUMBER_IDENTIFIER = re.compile(NUMBER_IDENTIFIER_PATTERN)
# 认哪些算引用，与 doc-lint.sh 编号引用那一段的边界判法一致（前面不是字母、数字、`.`、`_`、`-`，后面不是字母、数字、`_`、`.数字`）；
# 后面（隔着强调标记与空格也算，同 doc-lint）跟着（或 ( 的是已经带了简称，不算缺简称的引用：「D1 （简称）」再补就成了两份简称
SHORT_NAME_OPENING = r"[*`]* *[（(]"
REFERENCE_WITHOUT_SHORT_NAME = re.compile(r"(?<![A-Za-z0-9_.\-])(" + NUMBER_IDENTIFIER_PATTERN + r")(?![A-Za-z0-9_]|\.[0-9]|" + SHORT_NAME_OPENING + ")")
# doc-lint 判它缺简称、但补进去多半会改坏的：前面是 /，或后面紧跟 - 、. （路径、文件名的一段）。不补，逐处列出来手改
MANUAL_REFERENCE_PREVIOUS = "/"
MANUAL_REFERENCE_FOLLOWING = ("-", ".")
REGISTRY_MARK = re.compile(r"<!--\s*doc-lint:registry(?:\s+name-col=(\d+))?\s*-->")
HEADING_REGISTRY = re.compile(r"^#+\s*(" + NUMBER_IDENTIFIER_PATTERN + r")[ \t](.*?)(?:——|—)")
# 围栏认 ``` 与 ~~~ 两种，与 doc-lint.sh 的 fence_toggled 同：收尾要用开头那一种，另一种符号的行是围栏里的内容
CODE_FENCE = re.compile(r"^[ \t]*(```|~~~)")


class FenceState:
    """逐行喂 toggled(行)：这一行开或收了一个围栏返回 True；inside 是喂完这一行之后在不在围栏里。"""
    def __init__(self):
        self.marker = None

    @property
    def inside(self):
        return self.marker is not None

    def toggled(self, line):
        fence_match = CODE_FENCE.match(line)
        if not fence_match:
            return False
        if self.marker is None:
            self.marker = fence_match.group(1)
            return True
        if fence_match.group(1) == self.marker:
            self.marker = None
            return True
        return False
NOT_NUMBERS_DECLARATION = re.compile(r"<!--\s*doc-lint:not-numbers([^>]*)-->")
# 一行表格按 "|" 切开之后，首列（编号那一列）落在这个下标：行首的 "|" 前面切出一个空串
NUMBER_COLUMN_INDEX = 1
LOCAL_DEFINITION_LINE = re.compile(r"^[ \t]*(?:[-*+][ \t]+)?(?:\*\*)?(" + NUMBER_IDENTIFIER_PATTERN + r")(?:\*\*)?[ \t]*[：:=]")


def registry_of(registry_files):
    """→ ({编号: 简称} 只含登记恰好一次的, {编号: 次数} 登记多处的, {(文件, 行号)} 登记位所在的行)。"""
    short_names_by_identifier, registry_line_positions = {}, set()
    for path in registry_files:
        try:
            lines = open(path, encoding="utf-8", errors="replace").read().split("\n")
        except OSError:
            continue
        fence, in_table = FenceState(), False
        name_column = 2
        for line_number, line in enumerate(lines, 1):
            if fence.toggled(line) or fence.inside:
                continue
            registry_mark = REGISTRY_MARK.search(line)
            if registry_mark:
                in_table, name_column = True, int(registry_mark.group(1) or 2)
                continue
            if in_table:
                if not line.strip():
                    continue
                if not line.startswith("|"):
                    in_table = False
                else:
                    cells = [cell.strip() for cell in line.split("|")]
                    # split("|") 之后下标 NUMBER_COLUMN_INDEX 是首列（编号）、下标 k 是第 k 列：与 doc-lint.sh 里 awk 取首列与简称列的下标同一格
                    if len(cells) > name_column and NUMBER_IDENTIFIER.fullmatch(cells[NUMBER_COLUMN_INDEX] or ""):
                        short_names_by_identifier.setdefault(cells[NUMBER_COLUMN_INDEX], []).append(cells[name_column])
                        registry_line_positions.add((os.path.abspath(path), line_number))
                    continue
            registry_heading = HEADING_REGISTRY.match(line)
            if registry_heading:
                short_names_by_identifier.setdefault(registry_heading.group(1), []).append(registry_heading.group(2).strip())
                registry_line_positions.add((os.path.abspath(path), line_number))
    short_name_by_identifier = {identifier: short_names[0] for identifier, short_names in short_names_by_identifier.items() if len(short_names) == 1}
    duplicated_registration_counts = {identifier: len(short_names) for identifier, short_names in short_names_by_identifier.items() if len(short_names) > 1}
    return short_name_by_identifier, duplicated_registration_counts, registry_line_positions


def declared_not_numbers(registry_files):
    """→ {编号形状的记号} 登记目录里 <!-- doc-lint:not-numbers … --> 声明成术语的（围栏里的不算，与 doc-lint.sh 同）。"""
    declared = set()
    if ENABLED_BREAK_SWITCH == "ignore-not-numbers":
        return declared
    for path in registry_files:
        try:
            lines = open(path, encoding="utf-8", errors="replace").read().split("\n")
        except OSError:
            continue
        fence = FenceState()
        for line in lines:
            if fence.toggled(line) or fence.inside:
                continue
            for match in NOT_NUMBERS_DECLARATION.finditer(line):
                declared.update(match.group(1).split())
    return declared


def locally_defined(text):
    """→ {编号} 这一页自己像在定义的：围栏与登记表之外，表格行首列就是它，或行首写成「N1：」「**N1**:」「N1 =」。"""
    locally_defined_identifiers = set()
    fence, in_registry = FenceState(), False
    for line in text.split("\n"):
        if fence.toggled(line) or fence.inside:
            continue
        if REGISTRY_MARK.search(line):
            in_registry = True
            continue
        if in_registry and line.strip() and not line.startswith("|"):
            in_registry = False
        if line.startswith("|"):
            cells = [cell.strip().strip("*`") for cell in line.split("|")]
            if not in_registry and len(cells) > NUMBER_COLUMN_INDEX and NUMBER_IDENTIFIER.fullmatch(cells[NUMBER_COLUMN_INDEX] or ""):
                locally_defined_identifiers.add(cells[NUMBER_COLUMN_INDEX])
            continue
        definition_match = LOCAL_DEFINITION_LINE.match(line)
        if definition_match:
            locally_defined_identifiers.add(definition_match.group(1))
    return locally_defined_identifiers


def short_name_spans(line):
    """→ [(起, 止)] 这一行里跟在编号后面的「（简称）」括注（隔着强调标记与空格也算，半角括号也算），全角、半角括号一起配对；没闭合的算到行尾。
    括注里的编号是那条简称的一部分，补了就与登记位对不上（doc-lint 判「名字不符」）。"""
    spans = []
    for match in re.finditer("(" + NUMBER_IDENTIFIER_PATTERN + ")" + SHORT_NAME_OPENING, line):
        start = match.end() - 1
        bracket_depth, end = 0, len(line)
        for character_index in range(start, len(line)):
            if line[character_index] in "（(":
                bracket_depth += 1
            elif line[character_index] in "）)":
                bracket_depth -= 1
                if bracket_depth == 0:
                    end = character_index + 1
                    break
        spans.append((start, end))
    return spans


CODE_SPAN = re.compile(r"`[^`\n]+`")


def code_spans(line):
    """→ [(起, 止)] 行内反引号包着的一段（含两端的反引号）；反引号数是奇数的行不认任何一段。"""
    if line.count("`") % 2:
        return []
    return [(match.start(), match.end()) for match in CODE_SPAN.finditer(line)]


def fixed_text(path, text, short_name_by_identifier, duplicated_registration_counts, registry_line_positions, not_numbers=frozenset()):
    """→ (改后的文本, 补了几处, [补不了的编号], [页内像有定义、没补的编号], [(行号, 编号) 要手改的])。
    反引号里的编号是命令或路径的一段，简称不能补进去：编号是那一段最后一个词时，简称补在闭合反引号后面
    （`replay.sh E1`（简称）——doc-lint 认这一形态）；夹在中间的 doc-lint 不判，这里不动也不列。"""
    output_lines, fixed_count, unfixable_identifiers, manual_references = [], 0, [], []
    locally_defined_identifiers = locally_defined(text) if ENABLED_BREAK_SWITCH != "ignore-local" else set()
    fence = FenceState()
    for line_number, line in enumerate(text.split("\n"), 1):
        if fence.toggled(line):
            output_lines.append(line)
            continue
        if fence.inside or ((os.path.abspath(path), line_number) in registry_line_positions and ENABLED_BREAK_SWITCH != "touch-registry"):
            output_lines.append(line)
            continue
        protected_spans = short_name_spans(line)
        code_span_ranges = code_spans(line)
        edits = []   # (起, 止, 换成什么)，止 == 起 的是插入
        for match in REFERENCE_WITHOUT_SHORT_NAME.finditer(line):
            identifier = match.group(1)
            if identifier in not_numbers or identifier in locally_defined_identifiers:
                continue
            if any(start <= match.start() < end for start, end in protected_spans):
                continue
            enclosing_code_spans = [(start, end) for start, end in code_span_ranges if start <= match.start() < end]
            if enclosing_code_spans:
                start, end = enclosing_code_spans[0]
                if identifier not in short_name_by_identifier:
                    continue
                if line[match.end():end - 1].strip() != "":
                    continue   # 夹在中间的：doc-lint 不判，也就不补、不列
                if not line[end:].startswith("（"):
                    edits.append((end, end, f"（{short_name_by_identifier[identifier]}）"))
                    fixed_count += 1
                continue
            if identifier in short_name_by_identifier and ENABLED_BREAK_SWITCH != "fix-path-segments" and (
                    line[match.start() - 1:match.start()] == MANUAL_REFERENCE_PREVIOUS or line[match.end():match.end() + 1] in MANUAL_REFERENCE_FOLLOWING):
                manual_references.append((line_number, identifier))
            elif identifier in short_name_by_identifier:
                edits.append((match.start(), match.end(), f"{identifier}（{short_name_by_identifier[identifier]}）"))
                fixed_count += 1
            elif identifier in duplicated_registration_counts or re.match(r"^[A-Z]{1,2}-?\d", identifier):
                unfixable_identifiers.append(identifier)
        for start, end, replacement in sorted(edits, reverse=True):
            line = line[:start] + replacement + line[end:]
        output_lines.append(line)
    referenced_identifiers = {match.group(1) for match in REFERENCE_WITHOUT_SHORT_NAME.finditer(text)}
    skipped_as_local = sorted(identifier for identifier in locally_defined_identifiers & referenced_identifiers
                              if identifier not in not_numbers and (identifier in short_name_by_identifier or identifier in duplicated_registration_counts))
    return "\n".join(output_lines), fixed_count, sorted(set(unfixable_identifiers)), skipped_as_local, manual_references


def registered_kb_directories(project_root):
    """→ [绝对路径] 项目 .claude/kb-directories 登记的目录（registry-table.py 的 kb_directory_paths，判法与 lib.sh 的 kb_directories 相同）；登记写坏了抛 RuntimeError。"""
    try:
        return [os.path.abspath(os.path.join(project_root, directory)) for directory in REGISTRY_TABLE.kb_directory_paths(project_root)]
    except REGISTRY_TABLE.RegistryProblem as problem:
        raise RuntimeError(f"{problem.message}；{problem.next_step}") from problem


def default_registry_roots(project_root):
    registered_directories = registered_kb_directories(project_root) if ENABLED_BREAK_SWITCH != "ignore-kb-directories" else []
    return registered_directories if registered_directories else [os.path.join(project_root, ".claude", "kb")]


def run(paths, registry_roots, dry_run):
    registry_files = sorted({path for registry_root in registry_roots
                             for path in glob.glob(os.path.join(registry_root, "**", "*.md"), recursive=True)})
    # 登记位按语言分开收：给一份译文补简称，拿的是同一种语言的登记位（译文带语言后缀，简称是译过的）
    registry_files_by_language = {}
    for registry_file in registry_files:
        registry_files_by_language.setdefault(PACKAGE_FAMILY.file_language(registry_file), []).append(registry_file)
    registry_by_language = {language: registry_of(language_registry_files) + (declared_not_numbers(language_registry_files),)
                            for language, language_registry_files in registry_files_by_language.items()}
    if not any(registry[0] for registry in registry_by_language.values()):
        print(f"  ✗ {'、'.join(registry_roots)} 下一处登记位都没找到\n  → 怎么办：--registry-root 给放决策、实验、欠账表的 kb 目录，或在 .claude/kb-directories 登记它们")
        return 2
    total_fixed, problems = 0, []
    # 先把每一份都读出来再动手：后面哪一份读不了，前面的已经改写了一半就退不回去。
    # 严格按 UTF-8 解、newline="" 保住原来的换行：带着替换字符写回去，原来的字节就没了；文本模式读写会把 CRLF 改成 LF。
    text_by_path = {}
    for path in paths:
        if not os.path.isfile(path):
            print(f"  ✗ 文件不在：{path}\n  → 怎么办：给存在的 Markdown 文件；这一次一份都没改")
            return 2
        try:
            with open(path, encoding="utf-8", newline="") as source_file:
                text_by_path[path] = source_file.read()
        except UnicodeDecodeError as problem:
            print(f"  ✗ {path} 不是 UTF-8（第 {problem.start} 个字节起解不开），这一次一份都没改\n"
                  f"  → 怎么办：先把它转成 UTF-8（iconv -f <原编码> -t UTF-8），再跑一次")
            return 2
    for path in paths:
        text = text_by_path[path]
        short_name_by_identifier, duplicated_registration_counts, registry_line_positions, not_numbers = registry_by_language.get(
            PACKAGE_FAMILY.file_language(path), ({}, {}, set(), frozenset()))
        new_text, fixed_count, unfixable_identifiers, skipped_as_local, manual_references = fixed_text(path, text, short_name_by_identifier, duplicated_registration_counts, registry_line_positions, not_numbers)
        total_fixed += fixed_count
        for identifier in unfixable_identifiers:
            problems.append(f"{path}：{identifier} " + ("登记了多处，补不了" if identifier in duplicated_registration_counts else "没有登记位，补不了"))
        for line_number, identifier in manual_references:
            problems.append(f"{path}:{line_number}：{identifier} 前面是 /、或后面紧跟 - 或 .，像路径、文件名的一段，没补；"
                            f"是路径就放进反引号，是引用就手补成「{identifier}（{short_name_by_identifier[identifier]}）」")
        for identifier in skipped_as_local:
            problems.append(f"{path}：{identifier} 这一页自己像在定义它（表格首列或行首「{identifier}：」），整页没补；"
                            f"是页内局部名就改个不与全局编号同形的名字，是全局编号就手补「{identifier}（{short_name_by_identifier.get(identifier, '简称')}）」")
        if fixed_count and not dry_run and new_text != text:
            temporary_file = tempfile.NamedTemporaryFile("w", dir=os.path.dirname(path) or ".", delete=False, encoding="utf-8", newline="")
            temporary_file.write(new_text)
            temporary_file.close()
            shutil.copymode(path, temporary_file.name)
            os.replace(temporary_file.name, path)
        print(f"  {'会补' if dry_run else '补了'} {fixed_count} 处：{path}")
    for problem in problems:
        print(f"  ✗ {problem}")   # gate-lint:detail
    if problems:
        print(f"  → 怎么办：没登记的先在 kb 里登记（登记表或带破折号的登记标题），重复的登记位收成一处，页内局部名与要手改的按上面各行处理，再跑一次")
        return 1
    print(f"  ✓ {len(paths)} 份文件共{'会补' if dry_run else '补了'} {total_fixed} 处缺简称的引用（登记位 {sum(len(registry[0]) for registry in registry_by_language.values())} 个）")
    return 0


def selftest():
    scratch_directory = tempfile.mkdtemp(prefix="doc-lint-fix-names-selftest-")
    failures, checked_count = [], 0
    try:
        kb_directory = os.path.join(scratch_directory, "kb")
        os.makedirs(os.path.join(kb_directory, "decisions"))
        open(os.path.join(kb_directory, "decisions", "01-data-mobility.md"), "w", encoding="utf-8").write("## D1 数据可移动性 —— 已定\n\n正文提到 D1 自己不补。\n")
        open(os.path.join(kb_directory, "checks-owed.md"), "w", encoding="utf-8").write(
            "# 欠账\n\n<!-- doc-lint:registry name-col=2 -->\n| 编号 | 简称 | 说明 |\n|---|---|---|\n| C120 | 撤回没回扫 | x |\n| C121 | 又一条 | y |\n")
        note_path = os.path.join(kb_directory, "note.md")
        open(note_path, "w", encoding="utf-8").write(
            "# 笔记\n\n按 D1 与 C120 办；D1（数据可移动性） 已经带了；路径 kb/decisions/01-D1.md 与 e57_field 不动；-D1 不动。\n\n```\nD1 在代码块里不动\n```\n\nX9 没登记。\n")
        short_name_by_identifier, duplicated_registration_counts, registry_line_positions = registry_of(sorted(glob.glob(os.path.join(kb_directory, "**", "*.md"), recursive=True)))
        checked_count += 1
        if short_name_by_identifier.get("D1") != "数据可移动性" or short_name_by_identifier.get("C120") != "撤回没回扫" or short_name_by_identifier.get("C121") != "又一条":
            failures.append(("登记位应当收到 D1、C120、C121", "对", f"{short_name_by_identifier}"))
        text = open(note_path, encoding="utf-8").read()
        new_text, fixed_count, unfixable_identifiers, _, _ = fixed_text(note_path, text, short_name_by_identifier, duplicated_registration_counts, registry_line_positions)
        checked_count += 1
        expected_note_line = "按 D1（数据可移动性） 与 C120（撤回没回扫） 办；D1（数据可移动性） 已经带了；路径 kb/decisions/01-D1.md 与 e57_field 不动；-D1 不动。"
        if fixed_count != 2 or expected_note_line not in new_text or "D1 在代码块里不动" not in new_text or "D1（数据可移动性）（" in new_text:
            failures.append(("应当只补两处、不碰带简称的、路径里的、代码块里的", "对", f"补 {fixed_count}：\n{new_text}"))
        checked_count += 1
        if unfixable_identifiers != ["X9"]:
            failures.append(("没登记的 X9 应当列成补不了", "对", f"{unfixable_identifiers}"))
        registry_path = os.path.join(kb_directory, "decisions", "01-data-mobility.md")
        registry_text = open(registry_path, encoding="utf-8").read()
        registry_fixed_text, registry_fixed_count, _, _, _ = fixed_text(registry_path, registry_text, short_name_by_identifier, duplicated_registration_counts, registry_line_positions)
        checked_count += 1
        if "## D1 数据可移动性 —— 已定" not in registry_fixed_text or registry_fixed_count != 1:
            failures.append(("登记标题那一行不动、正文里的 D1 补一处", "对", f"补 {registry_fixed_count}：\n{registry_fixed_text}"))
        code_path = os.path.join(kb_directory, "code.md")
        code_text = "复跑 `bash replay.sh C120` 与 `C121_ROOT=1 run`，别碰 `run C121 now` 与 `已带 C120`（撤回没回扫）。\n"
        code_fixed_text, code_fixed_count, code_unfixable, _, _ = fixed_text(code_path, code_text, short_name_by_identifier, duplicated_registration_counts, registry_line_positions)
        checked_count += 1
        if (code_fixed_text != "复跑 `bash replay.sh C120`（撤回没回扫） 与 `C121_ROOT=1 run`，别碰 `run C121 now` 与 `已带 C120`（撤回没回扫）。\n"
                or code_fixed_count != 1 or code_unfixable != []):
            failures.append(("反引号里收尾的编号把简称补到闭合反引号后面、夹在中间的不动也不列、标识符里的与已带的不动", "对", f"补 {code_fixed_count}、补不了 {code_unfixable}：\n{code_fixed_text}"))
        nested_path = os.path.join(kb_directory, "nested.md")
        nested_text = "引 C121（D1 之后的又一条） 与 D1。\n"
        nested_fixed_text, nested_fixed_count, _, _, _ = fixed_text(nested_path, nested_text, short_name_by_identifier, duplicated_registration_counts, registry_line_positions)
        checked_count += 1
        if nested_fixed_text != "引 C121（D1 之后的又一条） 与 D1（数据可移动性）。\n" or nested_fixed_count != 1:
            failures.append(("别的编号的简称括注里的 D1 不动、括注外的 D1 补一处", "对", f"补 {nested_fixed_count}：\n{nested_fixed_text}"))
        open(os.path.join(kb_directory, "terms.md"), "w", encoding="utf-8").write("# 术语\n\n<!-- doc-lint:not-numbers Z3 -->\n")
        registry_files = sorted(glob.glob(os.path.join(kb_directory, "**", "*.md"), recursive=True))
        not_numbers = declared_not_numbers(registry_files)
        terms_fixed_text, terms_fixed_count, terms_unfixable, _, _ = fixed_text(os.path.join(kb_directory, "terms-reference.md"), "求解用 Z3，按 D1 办。\n", short_name_by_identifier, duplicated_registration_counts, registry_line_positions, not_numbers)
        checked_count += 1
        if terms_unfixable or terms_fixed_count != 1 or "Z3（" in terms_fixed_text:
            failures.append(("not-numbers 声明过的 Z3 不补也不列成补不了、D1 照补", "对", f"补 {terms_fixed_count}、补不了 {terms_unfixable}：\n{terms_fixed_text}"))
        local_text = "# 实验页\n\n| 臂 | 做法 |\n|---|---|\n| C120 | 本页的一条臂 |\n\nC120 胜出，按 D1 办。\n"
        local_fixed_text, local_fixed_count, _, local_skipped, _ = fixed_text(os.path.join(kb_directory, "experiment-page.md"), local_text, short_name_by_identifier, duplicated_registration_counts, registry_line_positions)
        checked_count += 1
        if local_skipped != ["C120"] or "C120（" in local_fixed_text or local_fixed_count != 1:
            failures.append(("页内表格首列定义了 C120：整页不补它、列成页内定义，D1 照补", "对", f"补 {local_fixed_count}、页内定义 {local_skipped}：\n{local_fixed_text}"))
        boundary_text = "按 D1-相关的做；见 notes/D1 那页；结论是 D1.\n"
        boundary_fixed_text, boundary_fixed_count, _, _, boundary_manual = fixed_text(os.path.join(kb_directory, "boundary.md"), boundary_text, short_name_by_identifier, duplicated_registration_counts, registry_line_positions)
        checked_count += 1
        if boundary_fixed_text != boundary_text or boundary_fixed_count != 0 or boundary_manual != [(1, "D1"), (1, "D1"), (1, "D1")]:
            failures.append(("doc-lint 判缺简称、后面紧跟 - 或前面是 / 的 D1 不补、逐处列成要手改", "对", f"补 {boundary_fixed_count}、要手改 {boundary_manual}：\n{boundary_fixed_text}"))
        spaced_text = "按 D1 （数据可移动性） 办，也按 D1 (数据可移动性) 办；~~~ 开头的围栏里不动：\n~~~\nD1 在围栏里\n```\nD1 还在围栏里\n~~~\n再按 D1 办。\n"
        spaced_fixed_text, spaced_fixed_count, _, _, _ = fixed_text(os.path.join(kb_directory, "spaced.md"), spaced_text, short_name_by_identifier, duplicated_registration_counts, registry_line_positions)
        checked_count += 1
        if spaced_fixed_count != 1 or spaced_fixed_text != spaced_text.replace("再按 D1 办", "再按 D1（数据可移动性） 办"):
            failures.append(("编号与括注之间隔着空格的已经带了简称、~~~ 围栏里的不动，只补最后一处", "对", f"补 {spaced_fixed_count}：\n{spaced_fixed_text}"))
        project_root = os.path.join(scratch_directory, "project")
        moved_kb_directory = os.path.join(project_root, "crates", "checker", "invariants")
        os.makedirs(moved_kb_directory)
        os.makedirs(os.path.join(project_root, ".claude", "kb"))
        open(os.path.join(project_root, ".claude", "kb-directories"), "w", encoding="utf-8").write(
            "crates/checker/invariants  # 不变量跟着检查器放\n.claude/kb  # 其余照旧\n")
        registry_roots_found = default_registry_roots(project_root)
        checked_count += 1
        if os.path.realpath(moved_kb_directory) not in {os.path.realpath(registry_root) for registry_root in registry_roots_found}:
            failures.append(("登记在 .claude/kb-directories 里的目录应当收进登记位来源", "对", f"{registry_roots_found}"))
    finally:
        shutil.rmtree(scratch_directory, ignore_errors=True)
    exit_code = BREAK_SWITCH_SELFTEST.finish_selftest(__file__, BREAK_ENVIRONMENT_VARIABLE, BREAK_SWITCHES, failures, checked_count,
                                                      "registry_of / fixed_text / default_registry_roots")
    if exit_code is not None:
        return exit_code
    print(f"  ✓ 自证通过（查了 {checked_count} 项，{len(BREAK_SWITCHES)} 个弄坏开关逐个打开，各自红在点名的样本上）：两种登记位都认；登记目录照 .claude/kb-directories 收；not-numbers 声明过的不补不列；页内自己定义的编号整页不补、列出来；孤零零的编号补简称，带简称的、别的编号简称括注里的、路径与标识符里的、代码块里的、登记位那一行不动，前面是 / 或后面紧跟 - . 的列成要手改；反引号里收尾的编号把简称补到闭合反引号后面，夹在中间的不动也不列，没登记的列成补不了")
    return 0


def main(arguments):
    if ENABLED_BREAK_SWITCH and ENABLED_BREAK_SWITCH not in BREAK_SWITCHES:
        print(f"  ✗ {BREAK_ENVIRONMENT_VARIABLE} 的值不认：{ENABLED_BREAK_SWITCH}\n  → 怎么办：只认 {'、'.join(BREAK_SWITCHES)}；不是在自证里弄坏判据的话，不要设这个变量。")
        return 2
    if arguments[:1] == ["--selftest"]:
        return selftest()
    paths, registry_roots, dry_run = [], [], False
    remaining_arguments = list(arguments)
    while remaining_arguments:
        argument = remaining_arguments.pop(0)
        if argument == "--registry-root" and remaining_arguments:
            registry_roots.append(remaining_arguments.pop(0))
        elif argument == "--dry-run":
            dry_run = True
        elif argument.startswith("--"):
            print(f"  ✗ 认不出参数 {argument}\n  → 怎么办：只认 --registry-root <目录> 与 --dry-run")
            return 2
        else:
            paths.append(argument)
    if not paths:
        print("  ✗ 没给要补的文件\n  → 怎么办：doc-lint-fix-names.py <文件.md> … [--registry-root <目录>] [--dry-run]")
        return 2
    if not registry_roots:
        try:
            registry_roots = default_registry_roots(os.getcwd())
        except RuntimeError as error:
            print(f"  ✗ 读不了 .claude/kb-directories：{error}\n  → 怎么办：照上面那句改好登记，或用 --registry-root 显式给登记目录")
            return 2
    return run(paths, registry_roots, dry_run)


if __name__ == "__main__":
    preflight(__file__)
    sys.exit(main(sys.argv[1:]))
