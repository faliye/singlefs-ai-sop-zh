#!/usr/bin/env python3
# gate-similar: doc-lint.sh 它判全仓 .md 此刻的样子（词表、位置指代、编号登记）；这一道只判相对 diff 基准新加的行，读的是 diff 窗口，输入不同，并进去要给它另起一套取基准与行号的路子
# gate-similar: number-name-sync.sh 它判登记过的编号在别处引用时带没带简称；这一道判的是没登记的代号被拿来当称呼，判据与对象都不同
# gate-similar: history-ordinal.sh 它也只判相对基准新加的行，但判历史条目的序号撞没撞；取基准共用 gate-overlap.py 的 resolve_diff_base 与 changed_lines_by_path，不另抄
# admission: always 判的是此刻相对 diff 基准新加的行，几秒跑完；每一轮门禁都现判
# run-condition: command git
"""进仓的文字里不拿代号指东西：「5a 交回」「9g 另报一处」「SC02」这类，读的人不知道它指什么。

用法：
    code-name-lint.py --check [仓库根]   # 判相对 diff 基准（GATE_DIFF_BASE，单跑时按 lib.sh 的 diff_base 现算）新加的 .md 行
    code-name-lint.py --selftest         # 自证：内嵌红绿样本逐个判；再逐个打开弄坏开关另起子进程跑自证，每一个都必须红在开关表点名的样本上

判据（rules/writing-discipline.md「不写缩写，不用代号指东西」）：新加的一行里独立成词的这两种形态 ⇒ 红：
  ① 数字接一个小写字母，可以再接几段 `-<字母或数字>`：`5a`、`10g`、`5g-rs`、`5a-RS`；科学计数（`1e-9`、`3e5`）不算；
  ② 两个大写字母接两位数字：`SC02`、`PF13`。
  「独立成词」只看前后是不是 ASCII 字母、数字、`_./-#@%$+`：`第10b批` 里的 `10b` 算，`v1.5a`、`sha256`、`#5a` 不算；
  后面的 `.` 再接字母数字才算连着（`5a.md` 不算），句末的 `5a.` 算。
不判：围栏里的行（``` 与 ~~~ 各配各的，收尾的那一行要同一种符号、不比开头短）、反引号里的、
  HTML 注释里的（`<!-- doc-lint:not-numbers … -->` 这类声明，跨行的也算）、Markdown 链接的目标与网址；
  指编号步骤的（「第 1b 步」「第 2a 条」「step 1b」「手順 1b」），那是有序清单里那一步自己的编号；
  这一份 .md 自己用 `<!-- doc-lint:not-numbers … -->` 声明过的标号，在这一份里不判（别的文件照判）；项目根 `.claude/doc-lint-exclude` 登记的冻结证据；装进项目的本包副本。
登记：项目根 `.claude/code-names` 一行一条 `<正则>  # 理由`，代号整个匹配上某条正则就不判（项目自己的变异名、实验号这类编号体系）；
  正则写坏、理由不到 4 个字判红。

同一批新加的行另判两种写法：
  ③ 拿 `⇒` 当连词（rules/writing-discipline.md「连词写成连词，名词串拆回句子」）：表格行（`|` 起头）与反引号里的不判；
  ④ kb 文件里带日期的现状句（rules/kb-discipline.md「带日期的现状快照也是历史，会停在那一天」）：日期后面 4 个字以内接「现状」「目前状态」「当前状态」再接冒号。
     kb 文件指 `.claude/kb-directories` 登记的目录（没登记就是 `.claude/kb/`）与仓根 `kb/` 下的 .md。

够不着的（不判，不等于通过）：不带「现状」这类词的带日期现状句；名词串；代码注释与 .md 以外的文本；基准里已经有的行（只判新加的，存量不回扫）；
  读不出的 .md（不是 UTF-8 这类，逐个照「只跑了一部分」报给 gate.sh）；
  别的形态的代号（三个以上字母接数字、带连字符的会话名这类）；写成全称但读的人照样不知道指什么的称呼。

CODE_NAME_LINT_BREAK=<开关名> 打开一个弄坏开关（自证专用），开关表见 BREAK_SWITCHES；值不在表里、或 --check 时设着，都拒绝退 2。

退出码：0 通过；1 有红（或自证失败、或判不了）；2 参数问题（仓库根不在、弄坏开关设错）；77 不在 git 仓里，或这一次没有新加的 .md 行。
"""
from __future__ import annotations

import dataclasses
import os
import pathlib
import re
import sys

sys.dont_write_bytecode = True
sys.path.insert(0, os.path.dirname(os.path.realpath(__file__)))
from preflight import load_package_module, preflight  # noqa: E402
GATE_OVERLAP = load_package_module("gate_overlap", "gate-overlap.py")
EVIDENCE_EXCLUDE = load_package_module("evidence_exclude", "evidence-exclude.py")
PACKAGE_FAMILY = load_package_module("package_family", "package-family.py")
SOURCE_FILES = load_package_module("source_files", "source-files.py")
REGISTRY_TABLE = load_package_module("registry_table", "registry-table.py")
BREAK_SWITCH_SELFTEST = load_package_module("break_switch_selftest", "break-switch-selftest.py")

REGISTRY_RELATIVE_PATH = os.path.join(".claude", "code-names")
MINIMUM_REASON_CHARACTERS = 4
EXIT_NOTHING_TO_JUDGE = 77
BREAK_ENVIRONMENT_VARIABLE = "CODE_NAME_LINT_BREAK"
# 弄坏开关 → 打开后自证必须红在哪个样本上
BREAK_SWITCHES = {
    "backticks-kept": "反引号里的代号放行",
    "fences-read": "围栏里的代号放行",
    "registry-ignored": "登记过的编号体系放行",
    "scientific-notation-flagged": "科学计数放行",
    "uppercase-shape-dropped": "两个大写字母接两位数字",
    "html-comments-read": "HTML 注释里的放行",
    "step-numbers-flagged": "指编号步骤的放行",
    "file-declarations-ignored": "本页声明过的标号在本页放行",
    "arrow-ignored": "拿箭头当连词",
    "dated-status-ignored": "kb 里带日期的现状句",
}

TOKEN_BOUNDARY_CHARACTERS = r"A-Za-z0-9_./\-#@%$+"
# 后面的边界不收 `.`：句末的句点不算连着，`.` 再接字母数字（`5a.md`、`5a.1`）才算
FOLLOWING_BOUNDARY = r"(?![A-Za-z0-9_/\-#@%$+]|\.[A-Za-z0-9_])"
LOWERCASE_SUFFIX_CODE_NAME = re.compile(
    rf"(?<![{TOKEN_BOUNDARY_CHARACTERS}])[0-9]+[a-z](?:-[A-Za-z0-9]+)*{FOLLOWING_BOUNDARY}")
UPPERCASE_PREFIX_CODE_NAME = re.compile(
    rf"(?<![{TOKEN_BOUNDARY_CHARACTERS}])[A-Z]{{2}}[0-9]{{2}}{FOLLOWING_BOUNDARY}")
SCIENTIFIC_NOTATION = re.compile(r"[0-9]+e-?[0-9]+")
BACKTICK_SPAN = re.compile(r"`[^`]*`")
MARKDOWN_LINK_TARGET = re.compile(r"\]\([^)]*\)")
WEB_ADDRESS = re.compile(r"[a-z]+://\S+")
HTML_COMMENT = re.compile(r"<!--.*?-->")
FILE_DECLARED_TERMS = re.compile(r"<!--\s*doc-lint:not-numbers([^>]*?)-->")
STEP_NUMBER_REFERENCE = re.compile(
    r"第\s*[0-9]+[a-z]\s*(?:步|条|节|项)|\b[Ss]teps?\s+[0-9]+[a-z]\b|(?:手順|ステップ)\s*[0-9]+[a-z]")
FENCE_LINE = re.compile(r"^\s*(`{3,}|~{3,})")
HTML_COMMENT_OPEN = "<!--"
HTML_COMMENT_CLOSE = "-->"
ARROW_CONNECTIVE = "⇒"
DATED_STATUS_SENTENCE = re.compile(r"20[0-9]{2}-[0-9]{2}-[0-9]{2}[^。；\n]{0,4}(?:现状|目前状态|当前状态)\s*[：:]")
KB_DIRECTORIES_RELATIVE_PATH = os.path.join(".claude", "kb-directories")
DEFAULT_KB_PREFIXES = (".claude/kb/", "kb/")
KIND_CODE_NAME = "code-name"
KIND_ARROW = "arrow"
KIND_DATED_STATUS = "dated-status"
ARROW_REMEDY = (
    "该说「所以」「因为」「于是」「但是」的地方写连词，不用 ⇒；表格单元格里可以留符号"
    "（rules/writing-discipline.md「连词写成连词，名词串拆回句子」）。"
)
DATED_STATUS_REMEDY = (
    "现状句不带日期：删掉日期、保留事实，事实先现查一次，过时了就改成现值；那一天的样子要留的，写进文末「## 历史版本」"
    "（rules/kb-discipline.md「带日期的现状快照也是历史，会停在那一天」）。"
)

CODE_NAME_REMEDY = (
    "代号只有起它的人知道指什么，读的人（别的会话、以后检索到这一行的模型）要么猜、要么去翻来源。"
    "改法：写出它是什么——「5a 交回」写成「<那一批改了什么>交回」，「SC02 红」写成「<那一格判的是什么>红」；"
    "是单位就写全（「60 秒」「2 KiB」「3 倍」）；确实要原样出现的（命令、文件名、产物里的键），放进反引号。"
    "项目自己有登记位的编号体系（变异名、实验号），在 .claude/code-names 登记一条匹配它的正则，写明是什么编号、登记在哪"
    "（rules/writing-discipline.md「不写缩写，不用代号指东西」）。"
)


class CannotJudge(Exception):
    def __init__(self, problem, next_step):
        super().__init__(problem)
        self.problem = problem
        self.next_step = next_step


@dataclasses.dataclass
class CodeNameHit:
    relative_path: str
    line_number: int
    code_name: str
    line_text: str
    kind: str = KIND_CODE_NAME


def break_switch() -> str:
    return os.environ.get(BREAK_ENVIRONMENT_VARIABLE, "")


def break_switch_refusal(running_selftest: bool) -> int:
    return BREAK_SWITCH_SELFTEST.refuse_misused_break_switch(BREAK_ENVIRONMENT_VARIABLE, BREAK_SWITCHES, running_selftest)


def read_registry(project_root: str) -> tuple:
    """返回（编译好的正则列表，问题列表）。表的读法（理由下限、重复登记）在 registry-table.py。"""
    def pattern_text_of(pattern_text):
        try:
            re.compile(pattern_text)
        except re.error as regex_error:
            return None, f"正则写坏了（{regex_error}）：{pattern_text}"
        return pattern_text, None
    pattern_reasons, problems = REGISTRY_TABLE.reason_table(project_root, REGISTRY_RELATIVE_PATH, MINIMUM_REASON_CHARACTERS, pattern_text_of)
    return [re.compile(pattern_text) for pattern_text in pattern_reasons], problems


def judged_text(line_text: str) -> str:
    """挖掉不判的部分：反引号、HTML 注释、指编号步骤的、链接目标、网址。"""
    if break_switch() != "backticks-kept":
        line_text = BACKTICK_SPAN.sub(" ", line_text)
    if break_switch() != "html-comments-read":
        line_text = HTML_COMMENT.sub(" ", line_text)
    if break_switch() != "step-numbers-flagged":
        line_text = STEP_NUMBER_REFERENCE.sub(" ", line_text)
    line_text = MARKDOWN_LINK_TARGET.sub(" ", line_text)
    return WEB_ADDRESS.sub(" ", line_text)


def code_names_in_line(line_text: str, registered_patterns: list) -> list:
    text = judged_text(line_text)
    candidates = [match.group(0) for match in LOWERCASE_SUFFIX_CODE_NAME.finditer(text)]
    if break_switch() != "uppercase-shape-dropped":
        candidates += [match.group(0) for match in UPPERCASE_PREFIX_CODE_NAME.finditer(text)]
    code_names = []
    for candidate in candidates:
        if SCIENTIFIC_NOTATION.fullmatch(candidate) and break_switch() != "scientific-notation-flagged":
            continue
        if break_switch() != "registry-ignored" and any(pattern.fullmatch(candidate) for pattern in registered_patterns):
            continue
        code_names.append(candidate)
    return code_names


def terms_declared_in_file(all_lines: list) -> set:
    """这一份文件自己用 doc-lint:not-numbers 声明过的标号：只在这一份里放行。"""
    if break_switch() == "file-declarations-ignored":
        return set()
    declared_terms = set()
    for line_text in all_lines:
        for declaration in FILE_DECLARED_TERMS.finditer(line_text):
            declared_terms.update(declaration.group(1).split())
    return declared_terms


def kb_prefixes(project_root: str) -> tuple:
    """kb 文件在哪：项目登记的 kb 目录，没登记就是默认的那两处。"""
    registered = []
    try:
        registered = [directory.strip("/") + "/" for directory in REGISTRY_TABLE.first_fields(project_root, KB_DIRECTORIES_RELATIVE_PATH)
                      if directory.strip("/")]
    except OSError:
        pass
    return tuple(registered) if registered else DEFAULT_KB_PREFIXES


def prose_hits_in_line(relative_path: str, line_number: int, line_text: str, kb_path_prefixes: tuple) -> list:
    """③ 拿 ⇒ 当连词，④ kb 里带日期的现状句。"""
    hits = []
    text = judged_text(line_text)
    if ARROW_CONNECTIVE in text and not line_text.lstrip().startswith("|") and break_switch() != "arrow-ignored":
        hits.append(CodeNameHit(relative_path, line_number, ARROW_CONNECTIVE, line_text.strip(), KIND_ARROW))
    if relative_path.startswith(kb_path_prefixes) and break_switch() != "dated-status-ignored":
        dated_status = DATED_STATUS_SENTENCE.search(text)
        if dated_status:
            hits.append(CodeNameHit(relative_path, line_number, dated_status.group(0), line_text.strip(), KIND_DATED_STATUS))
    return hits


def without_html_comments(line_text: str, inside_comment: bool) -> tuple:
    """挖掉这一行里 HTML 注释的部分（跨行的从上一行接着挖）→ (挖完的行, 行尾还在注释里没有)。
    找 <!-- 与 --> 时反引号里的不算：`<!--` 是举例，不开注释。"""
    searched_text = BACKTICK_SPAN.sub(lambda span: " " * len(span.group()), line_text)
    kept_pieces, position = [], 0
    while position <= len(line_text):
        if inside_comment:
            close_at = searched_text.find(HTML_COMMENT_CLOSE, position)
            if close_at < 0:
                return "".join(kept_pieces), True
            kept_pieces.append(" ")
            position, inside_comment = close_at + len(HTML_COMMENT_CLOSE), False
            continue
        open_at = searched_text.find(HTML_COMMENT_OPEN, position)
        if open_at < 0:
            kept_pieces.append(line_text[position:])
            break
        kept_pieces.append(line_text[position:open_at])
        position, inside_comment = open_at + len(HTML_COMMENT_OPEN), True
    return "".join(kept_pieces), inside_comment


def judge_lines(relative_path: str, all_lines: list, added_line_numbers: set, registered_patterns: list,
                kb_path_prefixes: tuple = DEFAULT_KB_PREFIXES) -> list:
    hits = []
    declared_terms = terms_declared_in_file(all_lines)
    open_fence = None  # 开头那一行的符号串（``` 或 ~~~，可以更长）；None 是不在围栏里
    inside_html_comment = False
    for line_number, line_text in enumerate(all_lines, start=1):
        fence_match = FENCE_LINE.match(line_text)
        if fence_match and not inside_html_comment:
            fence = fence_match.group(1)
            if open_fence is None:
                open_fence = fence
                continue
            if fence[0] == open_fence[0] and len(fence) >= len(open_fence) and not line_text[fence_match.end():].strip():
                open_fence = None
                continue
        if open_fence is not None and break_switch() != "fences-read":
            continue
        if break_switch() != "html-comments-read":
            line_text, inside_html_comment = without_html_comments(line_text, inside_html_comment)
        if line_number not in added_line_numbers:
            continue
        for code_name in dict.fromkeys(code_names_in_line(line_text, registered_patterns)):
            if code_name in declared_terms:
                continue
            hits.append(CodeNameHit(relative_path, line_number, code_name, line_text.strip()))
        hits.extend(prose_hits_in_line(relative_path, line_number, line_text, kb_path_prefixes))
    return hits


def is_skipped_path(relative_path: str, frozen_prefixes: tuple, installed_package_prefix: str) -> bool:
    return relative_path.startswith(frozen_prefixes) or relative_path.startswith(installed_package_prefix)


def check(project_root: str) -> int:
    if GATE_OVERLAP.run_git(project_root, "rev-parse", "--is-inside-work-tree").returncode != 0:
        print(f"  ! {project_root} 不在 git 仓里，分不出哪些行是这一次新加的，本阶段无对象可判（这不是通过）")
        return EXIT_NOTHING_TO_JUDGE
    try:
        diff_base = GATE_OVERLAP.resolve_diff_base(project_root)
    except GATE_OVERLAP.CannotJudge as error:
        raise CannotJudge(error.problem, error.next_step) from None
    registered_patterns, registry_problems = read_registry(project_root)
    added_lines_by_path, _ = GATE_OVERLAP.changed_lines_by_path(project_root, diff_base, ["*.md"])
    frozen_prefixes = EVIDENCE_EXCLUDE.frozen_evidence_prefixes(project_root)
    installed_package_prefix = PACKAGE_FAMILY.installed_package_directory()
    kb_path_prefixes = kb_prefixes(project_root)
    hits = []
    judged_line_count = 0
    judged_file_count = 0
    skipped_paths = []
    for relative_path in sorted(added_lines_by_path):
        added_line_numbers = added_lines_by_path[relative_path]
        if not added_line_numbers:
            continue
        if is_skipped_path(relative_path, frozen_prefixes, installed_package_prefix):
            skipped_paths.append(relative_path)
            continue
        try:
            all_lines = pathlib.Path(project_root, relative_path).read_text(encoding="utf-8").splitlines()
        except (OSError, UnicodeDecodeError) as read_error:
            skipped_paths.append(relative_path + "（读不出）")
            reason = "不是 UTF-8" if isinstance(read_error, UnicodeDecodeError) else read_error.strerror
            SOURCE_FILES.report_not_run(f"代号：{relative_path} 读不出（{reason}），里面新加的行没判；转成 UTF-8 或修好权限再跑")
            continue
        judged_file_count += 1
        judged_line_count += len(added_line_numbers)
        hits.extend(judge_lines(relative_path, all_lines, added_line_numbers, registered_patterns, kb_path_prefixes))
    base_text = "空树（仓里还没有提交）" if diff_base == GATE_OVERLAP.EMPTY_TREE else diff_base
    statistics = (f"相对 {base_text}：判了 {judged_file_count} 个 .md 里新加的 {judged_line_count} 行，"
                  f"登记的编号体系 {len(registered_patterns)} 条；没判 {len(skipped_paths)} 个"
                  + ("：" + "、".join(skipped_paths) if skipped_paths else ""))
    if registry_problems:
        for problem in registry_problems:
            print(f"      {problem}")   # gate-lint:detail
        print(f"  ✗ {REGISTRY_RELATIVE_PATH} 有 {len(registry_problems)} 行写坏了（{statistics}）")
        print("     → 怎么办：一行一条 `<正则>  # 理由`，正则整个匹配要放过的代号，理由写清它是哪一套编号、登记在哪，至少 4 个字。")
    for kind, complaint, remedy in ((KIND_CODE_NAME, "拿代号指东西", CODE_NAME_REMEDY),
                                    (KIND_ARROW, "拿 ⇒ 当连词", ARROW_REMEDY),
                                    (KIND_DATED_STATUS, "kb 里带日期的现状句", DATED_STATUS_REMEDY)):
        kind_hits = [hit for hit in hits if hit.kind == kind]
        if not kind_hits:
            continue
        for hit in kind_hits:
            print(f"      {hit.relative_path}:{hit.line_number}  {hit.code_name}  ← {hit.line_text[:80]}")   # gate-lint:detail
        print(f"  ✗ 新加的行里有 {len(kind_hits)} 处{complaint}（{statistics}）")
        print(f"     → 怎么办：{remedy}")
    if registry_problems or hits:
        return 1
    if judged_line_count == 0:
        print(f"  ! 这一次没有新加的 .md 行，本阶段无对象可判（{statistics}）")
        return EXIT_NOTHING_TO_JUDGE
    print(f"  ✓ 新加的行里没有拿代号指东西、拿 ⇒ 当连词、kb 里带日期的现状句（{statistics}）")
    return 0


# 样本：(样本名, 内容, 新加的行号；None 表示全部是新加的, 期望的红处数[, 文件路径；不写就是 sample.md])
SELFTEST_REGISTRY = (re.compile(r"E[0-9]+"), re.compile(r"[0-9]+[a-z]-mutant"))
SELFTEST_CASES = (
    ("数字接小写字母", "第 5a 批交回，9g 另报一处。\n", None, 2),
    ("数字接小写字母再接连字符", "改动并进 5g-rs 那一份。\n", None, 1),
    ("汉字紧挨着也算独立成词", "第10b批合入之后再跑。\n", None, 1),
    ("两个大写字母接两位数字", "SC02 那一格还红着。\n", None, 1),
    ("反引号里的代号放行", "原样写进命令：`run --batch 5a`。\n", None, 0),
    ("围栏里的代号放行", "```\nbatch 5a\n```\n", None, 0),
    ("登记过的编号体系放行", "E12 与 3b-mutant 都登记了。\n", None, 0),
    ("科学计数放行", "误差上界 1e-9，样本 3e5 个。\n", None, 0),
    ("版本号与哈希不算", "装到 v1.5a 上，sha256 对得上，#5a 是议题号。\n", None, 0),
    ("链接目标与网址不判", "见 [记录](records/5a-notes.md) 与 https://example.org/5a。\n", None, 0),
    ("HTML 注释里的放行", "<!-- 起草时的备注：5a 那一批 -->\n", None, 0),
    ("指编号步骤的放行", "照第 2b 步核它；单测归第 1b 步。See step 1b.\n", None, 0),
    ("同一行同一个代号只报一次", "10z 合入之后 10z 再跑一次。\n", None, 1),
    ("本页声明过的标号在本页放行", "<!-- doc-lint:not-numbers PQ14 PD19 -->\nPQ14 与 PD19 照旧，SC02 没声明。\n", {2}, 1),
    ("只判新加的行", "旧行写着 5a。\n新行干净。\n", {2}, 0),
    ("新加的行在围栏之后照判", "```\nx\n```\n新加的 7c 交回。\n", {4}, 1),
    ("拿箭头当连词", "两边对不上 ⇒ 这一轮作废。\n", None, 1),
    ("表格行与反引号里的箭头放行", "| 打中 ⇒ 回落 | 记一次输 |\n写法是 `a ⇒ b`。\n", None, 0),
    ("kb 里带日期的现状句", "2026-01-05 现状：门禁有 21 个阶段。\n", None, 1, ".claude/kb/gates.md"),
    ("kb 里带日期的事件句放行", "2026-01-05 改成按周合批。\n", None, 0, ".claude/kb/gates.md"),
    ("kb 以外带日期的现状句不判", "2026-01-05 现状：门禁有 21 个阶段。\n", None, 0, "records/notes.md"),
    ("连字符后接大写的代号", "合进 5a-RS 那一份。\n", None, 1),
    ("句末句点前的代号", "先做完 5a.\n", None, 1),
    ("文件名里的代号不算", "照 notes.5a.md 与 5a.md 写。\n", None, 0),
    ("~~~ 围栏里的 ``` 不收围栏", "~~~\n```\n~~~\n这一行的 8k 批。\n", {4}, 1),
    ("跨行 HTML 注释里的放行", "<!--\n5a 那一批还没核\n-->\n注释之后的 7c 照判。\n", None, 1),
    ("反引号里的 <!-- 不开注释", "写法是 `<!--`，\n这一行的 7c 照判。\n", None, 1),
)


def run_selftest_cases() -> list:
    misjudged_cases = []
    for case_name, content, added_line_numbers, expected_red_count, *case_path in SELFTEST_CASES:
        all_lines = content.splitlines()
        judged_line_numbers = set(range(1, len(all_lines) + 1)) if added_line_numbers is None else added_line_numbers
        red_count = len(judge_lines(case_path[0] if case_path else "sample.md", all_lines, judged_line_numbers, list(SELFTEST_REGISTRY)))
        if red_count != expected_red_count:
            misjudged_cases.append((case_name, expected_red_count, red_count))
    return misjudged_cases


def selftest() -> int:
    misjudged_cases = run_selftest_cases()
    exit_code = BREAK_SWITCH_SELFTEST.finish_selftest(__file__, BREAK_ENVIRONMENT_VARIABLE, BREAK_SWITCHES, misjudged_cases,
                                                      len(SELFTEST_CASES), "code_names_in_line / judge_lines")
    if exit_code is not None:
        return exit_code
    print(f"  ✓ code-name-lint 自证：{len(SELFTEST_CASES)} 个红绿样本判得对；"
          f"{len(BREAK_SWITCHES)} 个弄坏开关逐个打开，各自红在点名的样本上")
    return 0


def main(arguments: list) -> int:
    if break_switch_refusal(arguments == ["--selftest"]):
        return 2
    if arguments == ["--selftest"]:
        return selftest()
    repository_root = SOURCE_FILES.repository_root_for_check(arguments, "code-name-lint.py")
    if repository_root is None:
        return 2
    project_root = str(repository_root)
    try:
        return check(project_root)
    except CannotJudge as error:
        print(f"  ✗ 判不了：{error.problem}")
        print(f"     → 怎么办：{error.next_step}")
        return 1


if __name__ == "__main__":
    preflight(__file__)
    sys.exit(main(sys.argv[1:]))
