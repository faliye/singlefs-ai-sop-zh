#!/usr/bin/env python3
# gate-similar: shell-lint.sh 它按正则判 shell 脚本；这一道要解析 Rust 与 Python 的循环体（抹字符串、配花括号、走 ast），语言与解析法都不同
# gate-similar: link-targets.py 它判文档里的相对链接与节序号，判的对象与判法都不同；读 .claude/doc-lint-exclude 的那一段两边都调 evidence-exclude.py，不各抄一份
# admission: always 判的是此刻仓里的 .rs 与 .py，几秒跑完；每一轮门禁都现判
# run-condition: command git
"""读子进程输出的循环里，不许一边给行打时间戳、一边把行转打出去。

用法：
    relay-timing-lint.py --check [仓库根]   # 扫仓根下的顶层目录（SKIP_DIRECTORIES 与点开头的不扫，.claude* 照扫）里的 .rs 与 .py，逐处报「文件:行」与循环头；不给仓库根就判当前目录所在的 git 仓
    relay-timing-lint.py --selftest         # 自证：内嵌红绿样本逐个判、钉死统计数；再另起一个子进程在弱判据下跑自证，它必须判红

为什么：转打一次会阻塞（虚机里标准输出是串口，几毫秒），子进程写管道不被挡，行的时间戳里就混进前面几行的打印积压。
实测：只隔几微秒计算的几行，时间戳跨了 20 多毫秒；外层算出的挂钟小于子进程自己计的时间。

判据（Rust，先把字符串、字符字面量与注释抹成空白，再按花括号配对取循环体）：
  ① 这个循环在读子进程输出：`for … in <表达式>` 的表达式或 `while` 的条件里有 `.lines()`、`.read_line(`、`.read_until(`，
     或者有一个在同一函数里用 `let` 绑到 `….lines()` 迭代器上的名字；`loop` 的循环体里有 `.read_line(`、`.read_until(`、
     `.lines().next()` 或那个名字的 `.next()`。并且最内层的 fn 里出现 `Stdio::piped()`、`.stdout.take()`、`.stderr.take()`、
     `child.stdout`、`ChildStdout`、`ChildStderr` 之一（`child` 换成同一函数里经 `let` 绑到 `.spawn(` 上的名字、或类型是 `Child` 的参数名也算）；
     或者这个 fn 在同一文件里被一个带这些标记的 fn 调用，
     实参里出现了输出流标记（上面除 `Stdio::piped()` 外那几个）、或出现了调用方经 `let` 从输出流派生出来的名字（只传一层）。
     子进程已经跑完、输出整份读进来了的不算读子进程输出：循环头里出现经 `let` 从 `wait_with_output(`、`.output(` 派生出来的名字，
     或者在 `.read_to_string(&mut 名字)`、`.read_to_end(&mut 名字)` 里读满的名字（以及从它们再经 `let` 派生的名字）。
  ② 循环头加循环体里同时有取时间（`.elapsed(`、`Instant::now(`、`SystemTime::now(`）与输出（`println!`、`print!`、`eprintln!`、
     `eprint!`、`writeln!`、`write!`、`.emit(`、`.write_all(`、`.flush(`）⇒ 红。
判据（Python，用 ast 解析，字符串里的代码不算）：`for` 的迭代对象里有 `<进程>.stdout` 或 `.stderr`（`sys.stdout` 不算），
  或 `while` 里调了 `<进程>.stdout.readline()`；同一文件里经赋值从它们派生的名字（`child_output = process.stdout`）也算。
  整份读完的不算：`.stdout` 后面接着 `.read(`、`.readlines(`、`.splitlines(`、`.decode(` 这类（WHOLE_READ_METHODS），
  或者 `.stdout` 属于 `subprocess.run(...)` 的返回值（赋给了一个名字再取 `.stdout` 的也算）。
  循环头加循环体里同时调了 `time.monotonic`、`time.perf_counter`、`time.time`（含 `_ns` 版、`import time as 别名` 的别名，
  与 from-import 进来的裸名，`as` 改了名的照认）与 `print(`、`.write(`、`.writelines(`、`.flush(` ⇒ 红。
豁免：循环头那一行或上一行写 `// relay-timing-lint:allow <理由>`（Python 写 `# relay-timing-lint:allow <理由>`），理由为空判红。

够不着的写法（不判，不等于通过）：
  - 输出藏在自己写的函数里：循环体只调 `relay_line(...)`，打印在那个函数里面；
  - 子进程输出跨文件传进另一个函数，或者传了两层以上（起子进程的函数传给辅助函数、辅助函数再传给下一层），而最里面那个函数自己没有子进程标记；
    输出流不经 `let` 而经结构体字段、闭包捕获或 `if let` / `match` 绑定传出去的，也认不出；
  - 读线程把行经通道送出、收的那一侧一边取时间一边打印：收的一侧不认作读子进程输出；
  - `loop` 套着内层循环时，外层与内层可能各报一次；宏展开出来的循环；shell 装置（`while read` 配 `date`）不查；
  - Python 里输出流的别名经属性、容器、函数参数传出去的（`self.stream = process.stdout`、传给另一个函数再迭代），认不出；
  - 解析不了、读不出的文件（逐个照「只跑了一部分」报给 gate.sh）。

扫哪些：仓根下的每个顶层目录，SKIP_DIRECTORIES（.git、node_modules、target、fixtures）与点开头的不扫，点开头里 `.claude` 起头的照扫；
往下走时 SKIPPED_DIRECTORY_NAMES（.git、target、node_modules、__pycache__）不进。
不扫：项目根 `.claude/doc-lint-exclude` 登记的目录，那是原样保存的证据，门禁不许逼人回去改原件
，清单与 doc-lint 读的是同一份；没扫的文件数与解析不了的文件在统计里现算报出。

RELAY_TIMING_LINT_IGNORE_OUTPUT=1 强制走「只看取时间、不看输出调用」的弱判据，--selftest 在它下面必须判红；
设成别的值、或 --check 时设着，都拒绝退 2。

退出码：0 通过；1 有红（或自证失败）；2 参数问题（仓库根不在、弱判据开关设错）；77 一个 .rs / .py 都没扫到，本轮无对象可判。
"""
from __future__ import annotations

import ast
import contextlib
import dataclasses
import io
import os
import pathlib
import re
import subprocess
import sys
import tempfile
from typing import NamedTuple, Optional
# 开跑之前先判准入与运行条件（rules/preflight-discipline.md）；不写 __pycache__：门禁跑到一半冒出一个未跟踪的目录，「工作区跑的过程中没变」就对不上
sys.dont_write_bytecode = True
sys.path.insert(0, os.path.dirname(os.path.realpath(__file__)))
from preflight import load_package_module, preflight  # noqa: E402
# 扫哪些目录、跳过哪些冻结证据，与 duplicate-definitions.py 共用 source-files.py 的走法，不各抄一份。
SOURCE_FILES = load_package_module("source_files", "source-files.py")
RUST_LEXER = load_package_module("rust_lexer", "rust-lexer.py")
SKIP_DIRECTORIES = SOURCE_FILES.SKIP_TOP_DIRECTORIES
SCANNED_SUFFIXES = (".rs", ".py")
WEAK_MODE_ENVIRONMENT_VARIABLE = "RELAY_TIMING_LINT_IGNORE_OUTPUT"
ALLOW_MARKER = "relay-timing-lint:allow"

RUST_CHILD_PROCESS_MARKER = re.compile(
    r"\bStdio\s*::\s*piped\s*\(\s*\)|\.\s*stdout\s*\.\s*take\s*\(\s*\)|\.\s*stderr\s*\.\s*take\s*\(\s*\)"
    r"|\bchild\s*\.\s*stdout\b|\bChildStdout\b|\bChildStderr\b"
)
RUST_CHILD_STREAM_MARKER = re.compile(
    r"\.\s*stdout\s*\.\s*take\s*\(\s*\)|\.\s*stderr\s*\.\s*take\s*\(\s*\)|\bchild\s*\.\s*stdout\b|\bChildStdout\b|\bChildStderr\b"
)
RUST_READ_CALL_IN_LOOP_HEADER = re.compile(r"\.\s*lines\s*\(\s*\)|\.\s*read_line\s*\(|\.\s*read_until\s*\(")
RUST_READ_CALL_IN_LOOP_BODY = re.compile(r"\.\s*read_line\s*\(|\.\s*read_until\s*\(|\.\s*lines\s*\(\s*\)\s*\.\s*next\s*\(")
RUST_TIMING_CALL = re.compile(r"\.\s*elapsed\s*\(|\bInstant\s*::\s*now\s*\(|\bSystemTime\s*::\s*now\s*\(")
RUST_OUTPUT_CALL = re.compile(r"\b(?:println|print|eprintln|eprint|writeln|write)\s*!|\.\s*(?:emit|write_all|flush)\s*\(")
RUST_FUNCTION_KEYWORD = re.compile(r"\bfn\s+([A-Za-z_][A-Za-z0-9_]*)")
RUST_LOOP_KEYWORD = re.compile(r"\b(for|while|loop)\b")
RUST_IN_KEYWORD = re.compile(r"\bin\b")
RUST_LET_BINDING = re.compile(r"\blet\s+(?:mut\s+)?([A-Za-z_][A-Za-z0-9_]*)\s*(?::[^=;]*)?=([^;]*);")
RUST_LINES_ITERATOR = re.compile(r"\.\s*lines\s*\(\s*\)")
RUST_ITERATOR_CONSUMER = re.compile(
    r"\.\s*(?:collect|count|last|nth|next|find|find_map|fold|for_each|any|all|position|max|min|sum)\b"
)
RUST_SPAWN_CALL = re.compile(r"\.\s*spawn\s*\(")
RUST_CHILD_PARAMETER = re.compile(r"\b([A-Za-z_][A-Za-z0-9_]*)\s*:\s*&?\s*(?:mut\s+)?(?:std\s*::\s*process\s*::\s*)?Child\b")
RUST_WHOLE_OUTPUT_CALL = re.compile(r"\.\s*(?:wait_with_output|output)\s*\(")
RUST_READ_TO_END_TARGET = re.compile(r"\.\s*read_to_(?:string|end)\s*\(\s*&\s*mut\s+([A-Za-z_][A-Za-z0-9_]*)")

PYTHON_TIMING_ATTRIBUTES = {"monotonic", "perf_counter", "time", "monotonic_ns", "perf_counter_ns", "time_ns"}
PYTHON_TIMING_BARE_NAMES = {"monotonic", "perf_counter", "monotonic_ns", "perf_counter_ns", "time_ns"}
# 输出流后面接着这些方法：整份读完再用，不是边读边转
WHOLE_READ_METHODS = {"read", "readlines", "splitlines", "decode", "split", "strip", "rstrip", "lstrip"}
PYTHON_OUTPUT_ATTRIBUTES = {"write", "writelines", "flush"}

RELAY_TIMING_REMEDY = (
    "转打会阻塞（虚机里标准输出是串口），子进程写管道不被挡，行到达的时间戳里就混进前面几行的打印积压。"
    "四条出路：① 在被测进程里自己计时，把时间写进它的结果行；② 先把子进程输出整份读完（或者读线程只打时间戳、经通道送出，不打印），"
    "读完再转打；③ 真要按到达时刻计时，读循环里只记时间与行，打印挪到循环外面；"
    "④ 这个循环的时间确实不进计时结论，就在循环头那一行或上一行写 // relay-timing-lint:allow <理由>（Python 写 # relay-timing-lint:allow <理由>）。"
)


@dataclasses.dataclass
class ChildOutputLoop:
    relative_path: str
    line_number: int
    loop_head: str
    timing_call: Optional[str]
    output_call: Optional[str]
    allow_reason: Optional[str]  # None：没写豁免；""：写了豁免但没写理由


@dataclasses.dataclass
class ScanResult:
    scanned_file_count: int
    frozen_file_counts: dict
    unparsable_files: list
    child_output_loops: list
    unreadable_paths: list = dataclasses.field(default_factory=list)


class FunctionSpan(NamedTuple):
    name: str
    start_offset: int
    closing_brace_offset: int


def weak_mode_enabled() -> bool:
    return os.environ.get(WEAK_MODE_ENVIRONMENT_VARIABLE) == "1"


def weak_mode_refusal(running_selftest: bool) -> int:
    """弱判据开关设成了别的值、或者不在自证里却设着：打 ✗ 与出路，返回 2；没问题返回 0。"""
    weak_mode_value = os.environ.get(WEAK_MODE_ENVIRONMENT_VARIABLE, "")
    if not weak_mode_value:
        return 0
    if weak_mode_value != "1":
        print(f"  ✗ {WEAK_MODE_ENVIRONMENT_VARIABLE} 的值不认：{weak_mode_value}")
        print("     → 怎么办：只认 1；不是在自证里弄坏判据的话，不要设这个变量。")
        return 2
    if not running_selftest:
        print(f"  ✗ {WEAK_MODE_ENVIRONMENT_VARIABLE}=1 设着：弱判据只给 --selftest 用，开着它判出来的结论不作数")
        print(f"     → 怎么办：去掉这个环境变量（unset {WEAK_MODE_ENVIRONMENT_VARIABLE}）再跑 --check。")
        return 2
    return 0


def allow_reason_near(raw_lines: list, line_number: int) -> Optional[str]:
    """循环头那一行或上一行的豁免注释；返回理由（可能是空串），没有豁免返回 None。"""
    for candidate_line_number in (line_number, line_number - 1):
        if 1 <= candidate_line_number <= len(raw_lines):
            text = raw_lines[candidate_line_number - 1]
            marker_at = text.find(ALLOW_MARKER)
            if marker_at != -1:
                return text[marker_at + len(ALLOW_MARKER):].strip()
    return None


def previous_is_identifier_character(source: str, position: int) -> bool:
    return position > 0 and (source[position - 1].isalnum() or source[position - 1] == "_")


def mask_rust_literals_and_comments(source: str) -> str:
    """字符串、字符字面量与注释抹成空白、换行留着：偏移与行号不变，字面量里的括号与关键字不会带偏配对与匹配。
    注释与字面量怎么认在 rust-lexer.py；字节字面量（b"…"、b'x'）前面那个 b 一起抹掉。"""
    characters = list(source)
    for span_kind, start, end in RUST_LEXER.literal_and_comment_spans(source):
        if span_kind in ("string", "char") and source[start] in "\"'" and start > 0 and source[start - 1] == "b" \
                and not previous_is_identifier_character(source, start - 1):
            start -= 1
        for character_index in range(start, min(end, len(source))):
            if characters[character_index] != "\n":
                characters[character_index] = " "
    return "".join(characters)


def find_block_open(masked: str, start: int) -> Optional[int]:
    """从 start 往后找圆括号、方括号之外的第一个 `{`；先碰到 `;` 说明没有块（例如只有声明的 fn），返回 None。"""
    bracket_depth = 0
    for character_index in range(start, len(masked)):
        character = masked[character_index]
        if character in "([":
            bracket_depth += 1
        elif character in ")]":
            bracket_depth = max(0, bracket_depth - 1)
        elif bracket_depth == 0 and character == ";":
            return None
        elif bracket_depth == 0 and character == "{":
            return character_index
    return None


def matching_close_brace(masked: str, open_index: int) -> int:
    brace_depth = 0
    for character_index in range(open_index, len(masked)):
        if masked[character_index] == "{":
            brace_depth += 1
        elif masked[character_index] == "}":
            brace_depth -= 1
            if brace_depth == 0:
                return character_index
    return len(masked) - 1


def collapse_whitespace(text: str, character_limit: int = 140) -> str:
    collapsed = " ".join(text.split())
    return collapsed if len(collapsed) <= character_limit else collapsed[: character_limit - 1] + "…"


def rust_lines_bound_names(function_text: str) -> set:
    bound_names = set()
    for binding in RUST_LET_BINDING.finditer(function_text):
        initializer = binding.group(2)
        if RUST_LINES_ITERATOR.search(initializer) and not RUST_ITERATOR_CONSUMER.search(initializer):
            bound_names.add(binding.group(1))
    return bound_names


def let_derived_names(bindings: list, seed_names: set, seeds_initializer) -> set:
    """经 let 派生的名字：初值让 seeds_initializer 认出来的、或者提到已有名字的，一直加到不再变。"""
    derived_names = set(seed_names)
    names_grew = True
    while names_grew:  # 至多每个 let 加一次名字，轮数不超过 let 的个数加一
        names_grew = False
        for bound_name, initializer in bindings:
            if bound_name not in derived_names and (seeds_initializer(initializer) or mentions_any_name(initializer, derived_names)):
                derived_names.add(bound_name)
                names_grew = True
    return derived_names


def child_handle_names(function_text: str) -> set:
    """子进程句柄的名字：经 let 绑到 `.spawn(` 上的，与类型是 Child 的参数。"""
    handle_names = {match.group(1) for match in RUST_CHILD_PARAMETER.finditer(function_text)}
    handle_names.update(binding.group(1) for binding in RUST_LET_BINDING.finditer(function_text)
                        if RUST_SPAWN_CALL.search(binding.group(2)))
    return handle_names


def child_stream_marker_in(text: str, handle_names: set) -> bool:
    """text 里有没有子进程输出流：固定的几种写法，或者 `<句柄名>.stdout`、`<句柄名>.stderr`。"""
    if RUST_CHILD_STREAM_MARKER.search(text):
        return True
    return any(re.search(r"\b" + re.escape(name) + r"\s*\.\s*std(?:out|err)\b", text) for name in handle_names)


def child_process_marker_in(function_text: str) -> bool:
    return bool(RUST_CHILD_PROCESS_MARKER.search(function_text)) or child_stream_marker_in(function_text, child_handle_names(function_text))


def whole_output_names(function_text: str) -> set:
    """子进程跑完、输出整份读进来的名字：经 let 从 wait_with_output( / .output( 派生的，read_to_string / read_to_end 读满的，再往下派生的。"""
    bindings = [(binding.group(1), binding.group(2)) for binding in RUST_LET_BINDING.finditer(function_text)]
    read_to_end_targets = {match.group(1) for match in RUST_READ_TO_END_TARGET.finditer(function_text)}
    return let_derived_names(bindings, read_to_end_targets, lambda initializer: bool(RUST_WHOLE_OUTPUT_CALL.search(initializer)))


def mentions_any_name(text: str, candidate_names: set) -> Optional[str]:
    for name in sorted(candidate_names):
        if re.search(r"\b" + re.escape(name) + r"\b", text):
            return name
    return None


def matching_close_parenthesis(masked: str, open_index: int) -> int:
    parenthesis_depth = 0
    for character_index in range(open_index, len(masked)):
        if masked[character_index] == "(":
            parenthesis_depth += 1
        elif masked[character_index] == ")":
            parenthesis_depth -= 1
            if parenthesis_depth == 0:
                return character_index
    return len(masked) - 1


def functions_receiving_child_output(masked: str, function_spans: list) -> dict:
    """同一文件里、从带子进程标记的函数那儿接过子进程输出的函数：名字 → 传进来的那个函数名。只传一层。

    认法：带标记的调用方函数里，调用同文件另一个函数时的实参里出现子进程标记，或出现调用方里经 `let` 从子进程输出流派生出来的名字
    （`let child_output = child.stdout.take()…`、再 `let reader = BufReader::new(child_output)`，两个都算）。
    `Stdio::piped()` 绑的是子进程句柄不是输出流，不从它派生，免得 `let status = child.wait()` 之类也被算进来。
    """
    function_names = {function_span.name for function_span in function_spans}
    receivers = {}
    for caller_name, caller_start, caller_end in function_spans:
        caller_text = masked[caller_start:caller_end + 1]
        if not child_process_marker_in(caller_text):
            continue
        handle_names = child_handle_names(caller_text)
        bindings = [(binding.group(1), binding.group(2)) for binding in RUST_LET_BINDING.finditer(caller_text)]
        child_stream_names = let_derived_names(bindings, set(), lambda initializer: child_stream_marker_in(initializer, handle_names))
        for callee_name in sorted(function_names - {caller_name}):
            for call_match in re.finditer(r"\b" + re.escape(callee_name) + r"\s*(?:::\s*<[^()]*>\s*)?\(", caller_text):
                open_parenthesis = call_match.end() - 1
                arguments = caller_text[open_parenthesis:matching_close_parenthesis(caller_text, open_parenthesis) + 1]
                if child_stream_marker_in(arguments, handle_names) or mentions_any_name(arguments, child_stream_names):
                    receivers.setdefault(callee_name, caller_name)
    return receivers


# 子进程标记（RUST_CHILD_PROCESS_MARKER）的每一种写法都含这几个词之一，词是标识符、中间插不进注释：原文里一个都没有的文件，
# 抹掉注释与字面量之后也不会有标记，就没有一个函数拿得到子进程的输出、一处循环都不会报，不必逐字符抹一遍
RUST_CHILD_PROCESS_WORDS = ("piped", "stdout", "stderr", "ChildStdout", "ChildStderr")


def analyze_rust(relative_path: str, source: str) -> list:
    if not any(word in source for word in RUST_CHILD_PROCESS_WORDS):
        return []
    masked = mask_rust_literals_and_comments(source)
    raw_lines = source.split("\n")
    function_spans = []
    for function_match in RUST_FUNCTION_KEYWORD.finditer(masked):
        open_index = find_block_open(masked, function_match.end())
        if open_index is not None:
            function_spans.append(FunctionSpan(function_match.group(1), function_match.start(), matching_close_brace(masked, open_index)))
    receivers = functions_receiving_child_output(masked, function_spans)
    child_output_loops = []
    for loop_match in RUST_LOOP_KEYWORD.finditer(masked):
        keyword = loop_match.group(1)
        keyword_start = loop_match.start()
        open_index = find_block_open(masked, loop_match.end())
        if open_index is None:
            continue
        header = masked[loop_match.end():open_index]
        if keyword == "loop" and header.strip():
            continue
        enclosing_spans = [function_span for function_span in function_spans
                           if function_span.start_offset <= keyword_start <= function_span.closing_brace_offset]
        if enclosing_spans:
            innermost_name, innermost_start, innermost_end = max(enclosing_spans, key=lambda function_span: function_span.start_offset)
            function_text = masked[innermost_start:innermost_end + 1]
        else:
            innermost_name = None
            function_text = masked
        close_index = matching_close_brace(masked, open_index)
        body = masked[open_index:close_index + 1]
        bound_names = rust_lines_bound_names(function_text)
        finished_output_names = whole_output_names(function_text)
        if keyword == "for":
            in_match = RUST_IN_KEYWORD.search(header)
            if in_match is None:
                continue  # `impl Trait for Type {` 之类，不是 for 循环
            iterated_expression = header[in_match.end():]
            if mentions_any_name(iterated_expression, finished_output_names) and not RUST_CHILD_STREAM_MARKER.search(iterated_expression):
                continue  # 子进程的输出已经整份读进来了，循环的是读完的文字
            reads_lines = bool(RUST_READ_CALL_IN_LOOP_HEADER.search(iterated_expression)) or mentions_any_name(iterated_expression, bound_names) is not None
        elif keyword == "while":
            if mentions_any_name(header, finished_output_names) and not RUST_CHILD_STREAM_MARKER.search(header):
                continue
            reads_lines = bool(RUST_READ_CALL_IN_LOOP_HEADER.search(header)) or mentions_any_name(header, bound_names) is not None
        else:
            reads_lines = bool(RUST_READ_CALL_IN_LOOP_BODY.search(body)) or any(
                re.search(r"\b" + re.escape(name) + r"\s*\.\s*next\s*\(", body) for name in bound_names
            )
        if not reads_lines:
            continue
        has_child_process_marker = child_process_marker_in(function_text)
        if not has_child_process_marker and innermost_name not in receivers:
            continue
        loop_text = masked[keyword_start:close_index + 1]
        timing_match = RUST_TIMING_CALL.search(loop_text)
        output_match = RUST_OUTPUT_CALL.search(loop_text)
        line_number = masked.count("\n", 0, keyword_start) + 1
        passed_from = receivers.get(innermost_name) if not has_child_process_marker else None
        loop_head = collapse_whitespace(source[keyword_start:open_index + 1])
        child_output_loops.append(ChildOutputLoop(
            relative_path=relative_path,
            line_number=line_number,
            loop_head=loop_head + (f"（子进程输出由 {passed_from} 传入 {innermost_name}）" if passed_from else ""),
            timing_call=collapse_whitespace(timing_match.group(0)) if timing_match else None,
            output_call=collapse_whitespace(output_match.group(0)) if output_match else None,
            allow_reason=allow_reason_near(raw_lines, line_number),
        ))
    return child_output_loops


def is_process_stream_attribute(node: ast.AST) -> bool:
    return (isinstance(node, ast.Attribute) and node.attr in ("stdout", "stderr")
            and not (isinstance(node.value, ast.Name) and node.value.id == "sys"))


def is_subprocess_run_call(node: ast.AST) -> bool:
    return (isinstance(node, ast.Call) and isinstance(node.func, ast.Attribute) and node.func.attr == "run"
            and isinstance(node.func.value, ast.Name) and node.func.value.id == "subprocess")


class PythonStreams:
    """一份 Python 文件里哪些表达式是还在读的子进程输出流：`<进程>.stdout`、`.stderr` 与经赋值派生的别名；
    整份读完的（后面接 WHOLE_READ_METHODS、属于 subprocess.run 的返回值）不算。"""

    def __init__(self, syntax_tree: ast.AST):
        self.parents = {child: parent for parent in ast.walk(syntax_tree) for child in ast.iter_child_nodes(parent)}
        assignments = [node for node in ast.walk(syntax_tree) if isinstance(node, ast.Assign)]
        self.run_result_names = {target.id for node in assignments if is_subprocess_run_call(node.value)
                                 for target in node.targets if isinstance(target, ast.Name)}
        self.alias_names = set()
        aliases_grew = True
        while aliases_grew:  # 至多每个赋值加一次名字
            aliases_grew = False
            for node in assignments:
                if not self.is_stream_valued(node.value):
                    continue
                for target in node.targets:
                    if isinstance(target, ast.Name) and target.id not in self.alias_names:
                        self.alias_names.add(target.id)
                        aliases_grew = True

    def is_live_stream(self, node: ast.AST) -> bool:
        if is_process_stream_attribute(node):
            owner = node.value
            if is_subprocess_run_call(owner) or (isinstance(owner, ast.Name) and owner.id in self.run_result_names):
                return False
        elif not (isinstance(node, ast.Name) and isinstance(node.ctx, ast.Load) and node.id in self.alias_names):
            return False
        parent = self.parents.get(node)
        return not (isinstance(parent, ast.Attribute) and parent.attr in WHOLE_READ_METHODS)

    def is_stream_valued(self, node: ast.AST) -> bool:
        """赋出去的值本身还是一条流：流自己，或者把流包一层的调用（`io.TextIOWrapper(流)`、`iter(流.readline, "")`）。
        在流上调方法（`流.readline()`）得到的是读出来的内容，不是流。"""
        if self.is_live_stream(node):
            return True
        if not isinstance(node, ast.Call):
            return False
        if isinstance(node.func, ast.Attribute) and self.contains_live_stream(node.func.value):
            return False
        return any(self.contains_live_stream(argument) for argument in list(node.args) + [keyword.value for keyword in node.keywords])

    def contains_live_stream(self, node: ast.AST) -> bool:
        return any(self.is_live_stream(child) for child in ast.walk(node))

    def is_readline_call(self, node: ast.AST) -> bool:
        return (isinstance(node, ast.Call) and isinstance(node.func, ast.Attribute) and node.func.attr == "readline"
                and self.contains_live_stream(node.func.value))


def python_timing_names(syntax_tree: ast.AST) -> tuple:
    """→ (time 模块在这份文件里叫什么, 取时间的裸名)：`import time as 别名` 的别名、`from time import X as Y` 的 Y 都算。"""
    module_names, bare_names = {"time"}, set(PYTHON_TIMING_BARE_NAMES)
    for node in ast.walk(syntax_tree):
        if isinstance(node, ast.Import):
            module_names.update(alias.asname for alias in node.names if alias.name == "time" and alias.asname)
        elif isinstance(node, ast.ImportFrom) and node.module == "time":
            bare_names.update(alias.asname or alias.name for alias in node.names if alias.name in PYTHON_TIMING_ATTRIBUTES)
    return module_names, bare_names


def python_timing_label_of(module_names: set, bare_names: set):
    def python_timing_label(call_node: ast.Call) -> Optional[str]:
        callee = call_node.func
        if isinstance(callee, ast.Attribute) and isinstance(callee.value, ast.Name) and callee.value.id in module_names \
                and callee.attr in PYTHON_TIMING_ATTRIBUTES:
            return f"{callee.value.id}.{callee.attr}("
        if isinstance(callee, ast.Name) and callee.id in bare_names:
            return f"{callee.id}("
        return None
    return python_timing_label


def python_output_label(call_node: ast.Call) -> Optional[str]:
    callee = call_node.func
    if isinstance(callee, ast.Name) and callee.id == "print":
        return "print("
    if isinstance(callee, ast.Attribute) and callee.attr in PYTHON_OUTPUT_ATTRIBUTES:
        return f".{callee.attr}("
    return None


def first_call_label(searched_nodes: list, label_of_call) -> Optional[str]:
    for searched_node in searched_nodes:
        for descendant in ast.walk(searched_node):
            if isinstance(descendant, ast.Call):
                label = label_of_call(descendant)
                if label is not None:
                    return label
    return None


def analyze_python(relative_path: str, source: str) -> list:
    syntax_tree = ast.parse(source)
    raw_lines = source.split("\n")
    streams = PythonStreams(syntax_tree)
    python_timing_label = python_timing_label_of(*python_timing_names(syntax_tree))
    child_output_loops = []
    for node in ast.walk(syntax_tree):
        if isinstance(node, (ast.For, ast.AsyncFor)) and streams.contains_live_stream(node.iter):
            scanned_roots = [node.iter] + list(node.body)
        elif isinstance(node, ast.While) and any(streams.is_readline_call(child) for child in ast.walk(node)):
            scanned_roots = [node.test] + list(node.body)
        else:
            continue
        line_number = node.lineno
        child_output_loops.append(ChildOutputLoop(
            relative_path=relative_path,
            line_number=line_number,
            loop_head=collapse_whitespace(raw_lines[line_number - 1]),
            timing_call=first_call_label(scanned_roots, python_timing_label),
            output_call=first_call_label(scanned_roots, python_output_label),
            allow_reason=allow_reason_near(raw_lines, line_number),
        ))
    return child_output_loops


def scan(repository_root: pathlib.Path) -> ScanResult:
    scanned_file_count = 0
    unparsable_files = []
    child_output_loops = []
    # 冻结证据的清单按**被扫那个仓**现算：射程与排除表都不写死在这里。
    source_walk = SOURCE_FILES.walk_source_files(repository_root, SCANNED_SUFFIXES)
    for relative_path in source_walk.relative_paths:
        try:
            source = (repository_root / relative_path).read_text(encoding="utf-8")
            if relative_path.endswith(".rs"):
                file_child_output_loops = analyze_rust(relative_path, source)
            else:
                file_child_output_loops = analyze_python(relative_path, source)
        except (UnicodeDecodeError, OSError, SyntaxError, ValueError):
            unparsable_files.append(relative_path)
            continue
        scanned_file_count += 1
        child_output_loops.extend(file_child_output_loops)
    return ScanResult(scanned_file_count, source_walk.frozen_file_counts, unparsable_files, child_output_loops, source_walk.unreadable_paths)


def is_hit(child_output_loop: ChildOutputLoop) -> bool:
    if weak_mode_enabled():
        return child_output_loop.timing_call is not None
    return child_output_loop.timing_call is not None and child_output_loop.output_call is not None


def run(repository_root: pathlib.Path) -> int:
    scan_result = scan(repository_root)
    if weak_mode_enabled():
        print(f"  ! {WEAK_MODE_ENVIRONMENT_VARIABLE}=1：弱判据，只看取时间、不看输出调用（自证专用，门禁里不许设）")
    for relative_path in scan_result.unparsable_files:
        SOURCE_FILES.report_not_run(f"转发计时：{relative_path} 解析不了（语法错或不是 UTF-8），里面的循环没判；修好它再跑")
    for relative_path in scan_result.unreadable_paths:
        SOURCE_FILES.report_not_run(f"转发计时：{relative_path} 不是普通文件（坏软链接这类），没读；换成普通文件或删掉再跑")
    flagged_loops = [loop for loop in scan_result.child_output_loops if is_hit(loop)]
    exempted = [loop for loop in flagged_loops if loop.allow_reason]
    unexempted = [loop for loop in flagged_loops if loop.allow_reason is None]
    empty_reasons = [loop for loop in scan_result.child_output_loops if loop.allow_reason == ""]
    frozen_text = "、".join(f"{directory} 里 {skipped_file_count} 个（冻结证据）" for directory, skipped_file_count in scan_result.frozen_file_counts.items())
    unparsable_text = f"解析不了的 {len(scan_result.unparsable_files)} 个" + (
        "（" + "、".join(scan_result.unparsable_files) + "）" if scan_result.unparsable_files else "")
    if scan_result.unreadable_paths:
        unparsable_text += f"、不是普通文件的 {len(scan_result.unreadable_paths)} 个（" + "、".join(scan_result.unreadable_paths) + "）"
    statistics = (f"扫了 {scan_result.scanned_file_count} 个文件、{len(scan_result.child_output_loops)} 个读子进程输出的循环、"
                  f"豁免 {len(exempted)} 处；没扫：{'、'.join(part for part in (frozen_text, unparsable_text) if part)}")
    if scan_result.scanned_file_count == 0:
        print(f"  ! 仓根下的顶层目录（{'、'.join(sorted(SKIP_DIRECTORIES))} 与点开头的不扫，.claude* 照扫）里没有可扫的 .rs / .py，"
              f"本轮无对象可判（{statistics}）")
        return 77
    has_failure = False
    if unexempted:
        has_failure = True
        for loop in unexempted:
            print(f"      {loop.relative_path}:{loop.line_number}  {loop.loop_head}  "   # gate-lint:detail
                  f"取时间 {loop.timing_call}  输出 {loop.output_call}")
        print(f"  ✗ 有 {len(unexempted)} 处读子进程输出的循环一边给行打时间戳一边转打（{statistics}）")
        print(f"     → 怎么办：{RELAY_TIMING_REMEDY}")
    if empty_reasons:
        has_failure = True
        for loop in empty_reasons:
            print(f"      {loop.relative_path}:{loop.line_number}  {loop.loop_head}  豁免注释没写理由")   # gate-lint:detail
        print(f"  ✗ 有 {len(empty_reasons)} 处 {ALLOW_MARKER} 后面没写理由（{statistics}）")
        print("     → 怎么办：在 allow 后面写清这个循环的时间戳为什么不受转打阻塞影响（例如时间只拿来判超时、不进任何计时结论）；"
              "写不出理由就别豁免，按「读子进程输出的循环一边打时间戳一边转打」那条的出路改写法。")
    if has_failure:
        return 1
    print(f"  ✓ 没有读子进程输出的循环一边给行打时间戳一边转打（{statistics}）")
    return 0


RUST_RELAY_WHILE_READING = """use std::io::{BufRead, BufReader};
use std::process::{Command, Stdio};
use std::time::Instant;

fn run_child_and_relay_lines(emitter: &mut Emitter) {
    let started = Instant::now();
    let mut child = Command::new("child-binary").stdout(Stdio::piped()).spawn().expect("子进程起得来");
    let child_output = child.stdout.take().expect("刚用 Stdio::piped() 起的子进程一定有 stdout");
    for line in BufReader::new(child_output).lines() {
        let line = line.expect("读得出一行");
        let at_nanoseconds = started.elapsed().as_nanos();
        emitter.emit("inner", &format!("at_nanoseconds={at_nanoseconds} {line}"));
    }
}
"""

RUST_READ_ALL_THEN_RELAY = """use std::io::{BufRead, BufReader};
use std::process::{Command, Stdio};
use std::time::Instant;

fn run_child_then_relay_lines() {
    let started = Instant::now();
    let mut child = Command::new("child-binary").stdout(Stdio::piped()).spawn().expect("子进程起得来");
    let child_output = child.stdout.take().expect("刚用 Stdio::piped() 起的子进程一定有 stdout");
    let mut arrived_lines: Vec<(u128, String)> = Vec::new();
    for line in BufReader::new(child_output).lines() {
        let line = line.expect("读得出一行");
        arrived_lines.push((started.elapsed().as_nanos(), line));
    }
    child.wait().expect("子进程收得了尾");
    for (at_nanoseconds, line) in arrived_lines {
        println!("at_nanoseconds={at_nanoseconds} {line}");
    }
}
"""

RUST_TIMING_ONLY_NO_PRINT = """use std::io::{BufRead, BufReader};
use std::process::{ChildStdout};
use std::time::Instant;

fn record_arrival_times(child_output: ChildStdout, started: Instant) -> Vec<(u128, String)> {
    let mut arrived_lines = Vec::new();
    for line in BufReader::new(child_output).lines() {
        arrived_lines.push((started.elapsed().as_nanos(), line.expect("读得出一行")));
    }
    arrived_lines
}
"""

RUST_NOT_CHILD_OUTPUT_BESIDE_RELAY = """use std::io::{BufRead, BufReader};
use std::process::{Command, Stdio};
use std::time::Instant;

fn read_process_io_counters_with_timestamps() {
    let started = Instant::now();
    let counter_text = std::fs::read_to_string("/proc/self/io").expect("这里没有 Stdio::piped() 起的子进程，括号 { 不配对也不该带偏");
    // 注释里写 child.stdout.take() 与 { 也不算
    for line in counter_text.lines() {
        let at_nanoseconds = started.elapsed().as_nanos();
        println!("at_nanoseconds={at_nanoseconds} {line}");
    }
}

fn run_child_and_relay_lines() {
    let started = Instant::now();
    let mut child = Command::new("child-binary").stdout(Stdio::piped()).spawn().expect("子进程起得来");
    let child_output = child.stdout.take().expect("有 stdout");
    for line in BufReader::new(child_output).lines() {
        println!("at_nanoseconds={} {}", started.elapsed().as_nanos(), line.expect("读得出一行"));
    }
}
"""

RUST_WHILE_LET_OVER_BOUND_LINES = """use std::io::{BufRead, BufReader, Write};
use std::process::{Command, Stdio};
use std::time::Instant;

fn relay_with_while_let() {
    let mut child = Command::new("child-binary").stdout(Stdio::piped()).spawn().expect("子进程起得来");
    let mut child_lines = BufReader::new(child.stdout.take().expect("有 stdout")).lines();
    let mut standard_output = std::io::stdout();
    while let Some(line) = child_lines.next() {
        let arrived_at = Instant::now();
        writeln!(standard_output, "{:?} {}", arrived_at, line.expect("读得出一行")).expect("写得出去");
    }
}
"""

RUST_TIMING_IN_HEADER_AND_LOOP_READ_LINE = """use std::io::{BufRead, BufReader};
use std::process::{Command, Stdio};
use std::time::Instant;

fn relay_with_timestamp_in_iterator() {
    let started = Instant::now();
    let mut child = Command::new("child-binary").stdout(Stdio::piped()).spawn().expect("子进程起得来");
    let child_output = child.stdout.take().expect("有 stdout");
    for (at_nanoseconds, line) in BufReader::new(child_output).lines().map(|line| (started.elapsed().as_nanos(), line)) {
        println!("at_nanoseconds={at_nanoseconds} {}", line.expect("读得出一行"));
    }
}

fn relay_with_read_line_loop() {
    let started = Instant::now();
    let mut child = Command::new("child-binary").stdout(Stdio::piped()).spawn().expect("子进程起得来");
    let mut reader = BufReader::new(child.stdout.take().expect("有 stdout"));
    loop {
        let mut buffer = String::new();
        if reader.read_line(&mut buffer).expect("读得出一行") == 0 {
            break;
        }
        eprint!("{} {}", started.elapsed().as_nanos(), buffer);
    }
}
"""

RUST_READER_THREAD_THEN_PRINT = """use std::io::{BufRead, BufReader};
use std::process::{Command, Stdio};
use std::sync::mpsc;
use std::time::Instant;

fn relay_through_reader_thread() {
    let started = Instant::now();
    let mut child = Command::new("child-binary").stdout(Stdio::piped()).spawn().expect("子进程起得来");
    let child_output = child.stdout.take().expect("有 stdout");
    let (sender, receiver) = mpsc::channel();
    let reader_thread = std::thread::spawn(move || {
        for line in BufReader::new(child_output).lines() {
            sender.send((started.elapsed().as_nanos(), line.expect("读得出一行"))).expect("收的一侧还在");
        }
    });
    for (at_nanoseconds, line) in receiver {
        println!("at_nanoseconds={at_nanoseconds} {line}");
    }
    reader_thread.join().expect("读线程收得了尾");
}
"""

RUST_CODE_ONLY_IN_STRINGS = r'''use std::process::{Command, Stdio};

fn sample_text_only() {
    let mut child = Command::new("child-binary").stdout(Stdio::piped()).spawn().expect("子进程起得来");
    let example = r#"for line in reader.lines() { started.elapsed(); println!("{line}"); }"#;
    /* for line in reader.lines() { started.elapsed(); println!("{line}"); } */
    let _ = (example, child.wait());
}
'''

RUST_ALLOW_WITH_REASON = """use std::io::{BufRead, BufReader};
use std::process::{Command, Stdio};
use std::time::Instant;

fn relay_with_timeout_check() {
    let started = Instant::now();
    let mut child = Command::new("child-binary").stdout(Stdio::piped()).spawn().expect("子进程起得来");
    // relay-timing-lint:allow 时间只拿来判超时，不进任何计时结论
    for line in BufReader::new(child.stdout.take().expect("有 stdout")).lines() {
        if started.elapsed().as_secs() > 600 {
            break;
        }
        println!("{}", line.expect("读得出一行"));
    }
}
"""

RUST_ALLOW_WITHOUT_REASON = RUST_ALLOW_WITH_REASON.replace(" 时间只拿来判超时，不进任何计时结论", "")

RUST_HELPER_RELAYS_WHILE_READING = """use std::io::{BufRead, BufReader};
use std::process::{Command, Stdio};
use std::time::Instant;

fn relay_lines_as_they_arrive<Reader: BufRead>(reader: Reader, started: Instant) {
    for line in reader.lines() {
        println!("at_nanoseconds={} {}", started.elapsed().as_nanos(), line.expect("读得出一行"));
    }
}

fn run_child_through_helper() {
    let started = Instant::now();
    let mut child = Command::new("child-binary").stdout(Stdio::piped()).spawn().expect("子进程起得来");
    let child_output = child.stdout.take().expect("有 stdout");
    let reader = BufReader::new(child_output);
    relay_lines_as_they_arrive(reader, started);
    let status = child.wait().expect("子进程收得了尾");
    summarize_text_lines(&status.to_string(), started);
}

fn summarize_text_lines(text: &str, started: Instant) {
    for line in text.lines() {
        println!("{} {line}", started.elapsed().as_nanos());
    }
}
"""

RUST_HELPER_READS_TO_END_THEN_CALLER_RELAYS = """use std::io::{BufRead, BufReader};
use std::process::{Command, Stdio};
use std::time::Instant;

struct ArrivedLine {
    at_nanoseconds: u128,
    text: String,
}

fn read_lines_with_arrival_times<Reader: BufRead>(reader: Reader, started: Instant) -> std::io::Result<Vec<ArrivedLine>> {
    let mut arrived_lines = Vec::new();
    for line in reader.lines() {
        let text = line?;
        arrived_lines.push(ArrivedLine { at_nanoseconds: started.elapsed().as_nanos(), text });
    }
    Ok(arrived_lines)
}

fn run_child_then_relay_through_helper() {
    let started = Instant::now();
    let mut child = Command::new("child-binary").stdout(Stdio::piped()).spawn().expect("子进程起得来");
    let child_output = child.stdout.take().expect("刚用 Stdio::piped() 起的子进程一定有 stdout");
    let arrived_lines = read_lines_with_arrival_times(BufReader::new(child_output), started).expect("读得完");
    child.wait().expect("子进程收得了尾");
    for arrived_line in arrived_lines {
        println!("at_nanoseconds={} {}", arrived_line.at_nanoseconds, arrived_line.text);
    }
}
"""

PYTHON_RELAY_WHILE_READING = """import subprocess
import sys
import time


def relay_child_lines():
    started = time.monotonic()
    process = subprocess.Popen(["child-binary"], stdout=subprocess.PIPE, text=True)
    for line in process.stdout:
        at_seconds = time.monotonic() - started
        print(f"at_seconds={at_seconds} {line}", end="")
    process.wait()


def relay_with_readline():
    from time import perf_counter
    process = subprocess.Popen(["child-binary"], stdout=subprocess.PIPE, text=True)
    while True:
        line = process.stdout.readline()
        if not line:
            break
        sys.stdout.write(f"{perf_counter()} {line}")
"""

PYTHON_READ_ALL_THEN_RELAY = '''import subprocess
import time

EXAMPLE = """
for line in process.stdout:
    print(time.monotonic(), line)
"""


def read_then_relay_child_lines():
    started = time.monotonic()
    process = subprocess.Popen(["child-binary"], stdout=subprocess.PIPE, text=True)
    arrived_lines = []
    for line in process.stdout:
        arrived_lines.append((time.monotonic() - started, line))
    process.wait()
    for at_seconds, line in arrived_lines:
        print(f"at_seconds={at_seconds} {line}", end="")


def read_process_io_counters_with_timestamps():
    started = time.perf_counter()
    with open("/proc/self/io", encoding="utf-8") as counter_file:
        for line in counter_file:
            print(time.perf_counter() - started, line, end="")
'''

RUST_WHOLE_OUTPUT_THEN_RELAY = """use std::io::Read;
use std::process::{Command, Stdio};
use std::time::Instant;

fn run_child_then_relay_whole_output() {
    let started = Instant::now();
    let child = Command::new("child-binary").stdout(Stdio::piped()).spawn().expect("子进程起得来");
    let output = child.wait_with_output().expect("子进程收得了尾");
    let text = String::from_utf8_lossy(&output.stdout);
    for line in text.lines() {
        println!("{} {line}", started.elapsed().as_nanos());
    }
}

fn read_to_string_then_relay() {
    let started = Instant::now();
    let mut child = Command::new("child-binary").stdout(Stdio::piped()).spawn().expect("子进程起得来");
    let mut text = String::new();
    child.stdout.take().expect("有 stdout").read_to_string(&mut text).expect("读得完");
    for line in text.lines() {
        println!("{} {line}", started.elapsed().as_nanos());
    }
}
"""

RUST_CHILD_HANDLE_NOT_NAMED_CHILD = """use std::io::{BufRead, BufReader};
use std::process::Child;
use std::time::Instant;

fn relay_worker_lines(worker: &mut Child, started: Instant) {
    for line in BufReader::new(worker.stdout.as_mut().expect("有 stdout")).lines() {
        println!("{} {}", started.elapsed().as_nanos(), line.expect("读得出一行"));
    }
}
"""

PYTHON_ALIAS_AND_RENAMED_CLOCKS = """import subprocess
from time import time_ns
from time import monotonic as clock


def relay_through_alias():
    process = subprocess.Popen(["child-binary"], stdout=subprocess.PIPE, text=True)
    child_output = process.stdout
    for line in child_output:
        print(time_ns(), line, end="")


def relay_with_renamed_clock():
    process = subprocess.Popen(["child-binary"], stdout=subprocess.PIPE, text=True)
    for line in process.stdout:
        print(clock(), line, end="")
"""

PYTHON_WHOLE_OUTPUT_THEN_RELAY = """import subprocess
import time


def run_then_relay():
    started = time.monotonic()
    completed = subprocess.run(["child-binary"], capture_output=True, text=True)
    for line in completed.stdout.splitlines():
        print(time.monotonic() - started, line)
    for line in subprocess.run(["child-binary"], capture_output=True, text=True).stdout.splitlines():
        print(time.monotonic() - started, line)


def popen_read_all_then_relay():
    started = time.monotonic()
    process = subprocess.Popen(["child-binary"], stdout=subprocess.PIPE, text=True)
    whole_output = process.stdout.read()
    process.wait()
    for line in whole_output.splitlines():
        print(time.monotonic() - started, line)
    first_line = process.stdout.readline()
    for character in first_line:
        print(time.monotonic() - started, character)
"""

SELFTEST_CASES = [
    ("旧写法：读一行、打时间戳、转打，再读下一行（照那个实验的来宾程序）",
     {"research/sample/src/relay.rs": RUST_RELAY_WHILE_READING},
     "exit=1\nwant=research/sample/src/relay.rs:9\nwant=取时间 .elapsed(  输出 .emit(\n"
     "want=✗ 有 1 处读子进程输出的循环一边给行打时间戳一边转打（扫了 1 个文件、1 个读子进程输出的循环、豁免 0 处\n"
     "want=→ 怎么办"),
    ("先读进 Vec、读完再打印",
     {"research/sample/src/relay.rs": RUST_READ_ALL_THEN_RELAY},
     "exit=0\nwant=✓ 没有读子进程输出的循环一边给行打时间戳一边转打（扫了 1 个文件、1 个读子进程输出的循环、豁免 0 处"),
    ("只取时间不打印的循环（迭代器从参数 ChildStdout 进来）",
     {"research/sample/src/timing_only.rs": RUST_TIMING_ONLY_NO_PRINT},
     "exit=0\nwant=扫了 1 个文件、1 个读子进程输出的循环、豁免 0 处"),
    ("不是子进程输出的 lines() 循环（读 /proc/self/io），同一文件里另一个函数是旧写法；字符串与注释里的标记不算",
     {"research/sample/src/mixed.rs": RUST_NOT_CHILD_OUTPUT_BESIDE_RELAY},
     "exit=1\nwant=research/sample/src/mixed.rs:19\nwant=扫了 1 个文件、1 个读子进程输出的循环、豁免 0 处"),
    ("while let 读绑到 lines() 上的名字，Instant::now 加 writeln!",
     {"research/sample/src/while_let.rs": RUST_WHILE_LET_OVER_BOUND_LINES},
     "exit=1\nwant=research/sample/src/while_let.rs:9\nwant=取时间 Instant::now(  输出 writeln!\n"
     "want=扫了 1 个文件、1 个读子进程输出的循环、豁免 0 处"),
    ("时间戳打在迭代器的 map 里；loop 加 read_line",
     {"research/sample/src/header_and_loop.rs": RUST_TIMING_IN_HEADER_AND_LOOP_READ_LINE},
     "exit=1\nwant=research/sample/src/header_and_loop.rs:9\nwant=research/sample/src/header_and_loop.rs:18\n"
     "want=✗ 有 2 处\nwant=扫了 1 个文件、2 个读子进程输出的循环、豁免 0 处"),
    ("子进程输出经 let 派生后传给同文件的辅助函数，辅助函数一边打时间戳一边打印；不经输出流的调用不算",
     {"research/sample/src/helper.rs": RUST_HELPER_RELAYS_WHILE_READING},
     "exit=1\nwant=research/sample/src/helper.rs:6\nwant=（子进程输出由 run_child_through_helper 传入 relay_lines_as_they_arrive）\n"
     "want=✗ 有 1 处\nwant=扫了 1 个文件、1 个读子进程输出的循环、豁免 0 处"),
    ("辅助函数读到 EOF 只记时间，调用方读完再打印（照那个实验改过之后的形态）",
     {"research/sample/src/helper.rs": RUST_HELPER_READS_TO_END_THEN_CALLER_RELAYS},
     "exit=0\nwant=扫了 1 个文件、1 个读子进程输出的循环、豁免 0 处"),
    ("读线程只打时间戳经通道送出，收的一侧打印",
     {"research/sample/src/reader_thread.rs": RUST_READER_THREAD_THEN_PRINT},
     "exit=0\nwant=扫了 1 个文件、1 个读子进程输出的循环、豁免 0 处"),
    ("代码只出现在原始字符串与块注释里",
     {"research/sample/src/strings.rs": RUST_CODE_ONLY_IN_STRINGS},
     "exit=0\nwant=扫了 1 个文件、0 个读子进程输出的循环、豁免 0 处"),
    ("豁免写了理由",
     {"research/sample/src/allow.rs": RUST_ALLOW_WITH_REASON},
     "exit=0\nwant=扫了 1 个文件、1 个读子进程输出的循环、豁免 1 处"),
    ("豁免没写理由",
     {"research/sample/src/allow.rs": RUST_ALLOW_WITHOUT_REASON},
     "exit=1\nwant=research/sample/src/allow.rs:9\nwant=豁免注释没写理由\n"
     "want=✗ 有 1 处 relay-timing-lint:allow 后面没写理由（扫了 1 个文件、1 个读子进程输出的循环、豁免 0 处"),
    ("Python 旧写法：for line in process.stdout 与 while readline",
     {"research/scripts/relay.py": PYTHON_RELAY_WHILE_READING},
     "exit=1\nwant=research/scripts/relay.py:9\nwant=取时间 time.monotonic(  输出 print(\n"
     "want=research/scripts/relay.py:18\nwant=取时间 perf_counter(  输出 .write(\n"
     "want=扫了 1 个文件、2 个读子进程输出的循环、豁免 0 处"),
    ("Python 先读完再打印；读 /proc/self/io 的循环；字符串里的旧写法不算",
     {"research/scripts/relay.py": PYTHON_READ_ALL_THEN_RELAY},
     "exit=0\nwant=扫了 1 个文件、1 个读子进程输出的循环、豁免 0 处"),
    ("target/ 与冻结证据目录不扫，解析不了的 .py 列名；别的目录照扫",
     {# 冻结证据的清单与 doc-lint 共用一份，样本里也得有它，否则那两个目录会被照扫
      ".claude/doc-lint-exclude": "research/prompts/  # 当时原样发给模型的提示\nresearch/results/  # 跑出来的原始输出\n",
      "research/sample/target/debug/relay.rs": RUST_RELAY_WHILE_READING,
      "research/prompts/frozen-model/relay.rs": RUST_RELAY_WHILE_READING,
      "research/results/frozen-probe/relay.py": PYTHON_RELAY_WHILE_READING,
      "research/scripts/broken.py": "def broken(:\n",
      "crates/sample/src/relay.rs": RUST_READ_ALL_THEN_RELAY},
     "exit=0\nwant=扫了 1 个文件、1 个读子进程输出的循环、豁免 0 处；"
     "没扫：research/prompts 里 1 个（冻结证据）、research/results 里 1 个（冻结证据）、解析不了的 1 个（research/scripts/broken.py）"),
    ("子进程跑完、输出整份读进来之后再按行打印（wait_with_output 与 read_to_string）",
     {"research/sample/src/whole.rs": RUST_WHOLE_OUTPUT_THEN_RELAY},
     "exit=0\nwant=扫了 1 个文件、0 个读子进程输出的循环、豁免 0 处"),
    ("子进程句柄不叫 child：类型是 Child 的参数",
     {"research/sample/src/worker.rs": RUST_CHILD_HANDLE_NOT_NAMED_CHILD},
     "exit=1\nwant=research/sample/src/worker.rs:6\nwant=扫了 1 个文件、1 个读子进程输出的循环、豁免 0 处"),
    ("Python 输出流的别名、from-import 的 time_ns 与改了名的 monotonic",
     {"research/scripts/alias.py": PYTHON_ALIAS_AND_RENAMED_CLOCKS},
     "exit=1\nwant=research/scripts/alias.py:9\nwant=取时间 time_ns(  输出 print(\n"
     "want=research/scripts/alias.py:15\nwant=取时间 clock(  输出 print(\nwant=扫了 1 个文件、2 个读子进程输出的循环、豁免 0 处"),
    ("Python subprocess.run 的输出、read() 读完的输出、读出来的一行，都不是在读流",
     {"research/scripts/whole.py": PYTHON_WHOLE_OUTPUT_THEN_RELAY},
     "exit=0\nwant=扫了 1 个文件、0 个读子进程输出的循环、豁免 0 处"),
    ("一个 .rs / .py 都没有",
     {"research/notes.md": "没有源码\n"},
     "exit=77\nwant=本轮无对象可判"),
]


def run_selftest_cases() -> int:
    failures = []
    for case_name, sample_files, expectation in SELFTEST_CASES:
        expected_exit_code = None
        expected_fragments = []
        for expectation_line in expectation.split("\n"):
            if expectation_line.startswith("exit="):
                expected_exit_code = int(expectation_line[len("exit="):])
            elif expectation_line.startswith("want="):
                expected_fragments.append(expectation_line[len("want="):])
        with tempfile.TemporaryDirectory() as work_directory:
            sample_repository = pathlib.Path(work_directory)
            for relative_path, content in sample_files.items():
                (sample_repository / relative_path).parent.mkdir(parents=True, exist_ok=True)
                (sample_repository / relative_path).write_text(content, encoding="utf-8")
            captured_output = io.StringIO()
            with contextlib.redirect_stdout(captured_output):
                actual_exit_code = run(sample_repository)
        output = captured_output.getvalue()
        problems = []
        if actual_exit_code != expected_exit_code:
            problems.append(f"期望退出 {expected_exit_code}，实测 {actual_exit_code}")
        problems.extend(f"输出里找不到「{fragment}」" for fragment in expected_fragments if fragment not in output)
        if problems:
            failures.append((case_name, problems, output))
    for case_name, problems, output in failures:
        print(f"      样本「{case_name}」：{'；'.join(problems)}")   # gate-lint:detail
        for output_line in output.rstrip("\n").split("\n"):
            print(f"        | {output_line}")   # gate-lint:detail
    if failures:
        print(f"  ✗ 自证失败：{len(failures)} 个样本判错（共 {len(SELFTEST_CASES)} 个）")   # gate-lint:summary
        print("     → 怎么办：上面每一条写着错在哪；检查坏了就改 analyze_rust / analyze_python，样本写错了才改样本，别两边一起改到自洽为止。")
        return 1
    return 0


def selftest() -> int:
    # 样本里有解析不了的文件，run() 会报「本次未跑」：不许记到外层门禁的账上
    os.environ.pop("GATE_NOT_RUN_FILE", None)
    if run_selftest_cases() != 0:
        return 1
    if weak_mode_enabled():
        print(f"  ✓ 弱判据下自证居然通过了（{len(SELFTEST_CASES)} 个样本）")
        return 0
    weak_environment = dict(os.environ)
    weak_environment[WEAK_MODE_ENVIRONMENT_VARIABLE] = "1"
    weak_run = subprocess.run([sys.executable, os.path.abspath(__file__), "--selftest"], env=weak_environment,
                              capture_output=True, text=True, check=False)
    if weak_run.returncode != 1 or "只取时间不打印的循环" not in weak_run.stdout:
        print(f"  ✗ 自证分不出「看不看输出调用」：{WEAK_MODE_ENVIRONMENT_VARIABLE}=1 下自证退出码 {weak_run.returncode}，"
              "或者没有点名「只取时间不打印的循环」那个样本")
        print("     → 怎么办：样本里要有一个只取时间、不打印的读子进程输出循环，判绿；弱判据只看取时间，它必须把那个样本判红。"
              f"单独跑 {WEAK_MODE_ENVIRONMENT_VARIABLE}=1 python3 {pathlib.Path(__file__).resolve()} --selftest 看输出。")
        return 1
    print(f"  ✓ relay-timing-lint 自证：{len(SELFTEST_CASES)} 个红绿样本判得对，统计数对得上；"
          f"{WEAK_MODE_ENVIRONMENT_VARIABLE}=1（不看输出调用）下自证判红")
    return 0


def main(arguments: list) -> int:
    if weak_mode_refusal(arguments == ["--selftest"]):
        return 2
    if arguments == ["--selftest"]:
        return selftest()
    repository_root = SOURCE_FILES.repository_root_for_check(arguments, "relay-timing-lint.py")
    return 2 if repository_root is None else run(repository_root)


if __name__ == "__main__":
    preflight(__file__)
    sys.exit(main(sys.argv[1:]))
