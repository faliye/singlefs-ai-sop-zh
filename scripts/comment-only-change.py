#!/usr/bin/env python3
# gate-overlap:copy-kept courtesy-phrase.py 相同的是标准库 import、不写 pyc、把 scripts/ 放进路径、从 preflight 载入共用库那几行起手式；每份 python 门禁都要自己写这几行 import，抽不成函数
# gate-overlap:copy-kept halt-registration.py 相同的是标准库 import、不写 pyc、把 scripts/ 放进路径、从 preflight 载入共用库那几行起手式；每份 python 门禁都要自己写这几行 import，抽不成函数
# gate-overlap:copy-kept message-target.py 相同的是标准库 import、不写 pyc、把 scripts/ 放进路径、从 preflight 载入共用库那几行起手式；每份 python 门禁都要自己写这几行 import，抽不成函数
# gate-overlap:copy-kept unanswered-message.py 相同的是标准库 import、不写 pyc、把 scripts/ 放进路径、从 preflight 载入共用库那几行起手式；每份 python 门禁都要自己写这几行 import，抽不成函数
# admission: always 判的是此刻工作区里的文件与这一次给的基准，上一次的结论不替这一次作保
# run-condition: command git
"""Rust 源文件的改动是不是只动了注释：去掉注释与空白之后，代码词元与基准那一版逐个相同。

用法：
    comment-only-change.py <项目根> <基准> <路径>…   # 逐个判，只改了注释的路径一行一个打到标准输出
    comment-only-change.py --test-markers <项目根> <基准> <路径>…
                                                      # show-me-test.sh 用：这一次带进来的测试标注，一行一条（见「测试标注」）
    comment-only-change.py --selftest                 # 自证；弄坏开关见下

判法：
  - 基准那一版取 `git -C <项目根> show <基准>:<路径>`，此刻那一版读工作区里的文件；
    基准里没有（新文件）、工作区里没有（删掉的）、不是 .rs 的，都不算只改注释。
  - 词元：标识符与数字连成一个，标点一个字符一个，字符串、原始字符串、字节串、字符字面量整个算一个（里面的 // 与 /* 不是注释），
    生命周期的 ' 照标点算；行注释 // 到行尾、块注释 /* */（可嵌套）去掉；空白只分词，不算词元。
  - 文档注释（///、//!、/** */、/*! */）是给 rustdoc 的：里面的代码块会被编成 doctest 跑，所以代码块里的行
    （``` 或 ~~~ 围栏之间的，与围栏外缩进 4 格起的）要逐行相同；别的文档文字照注释算。块文档注释每行开头的 ` * ` 先去掉再认。
  - `#[doc = "…"]` 这类属性是代码，照词元比。
  - 注释在不在本身会改编译结果的两种照代码算：文档注释（开了 missing_docs 这类 lint 时，有没有决定编不编得过）与
    SAFETY 注释（clippy 的 undocumented_unsafe_blocks 按它判：注释的任一行去掉开头的 `*` 之后以 `SAFETY:` 起头，不分大小写）。
    词元流里各记一个占位，增删、挪位置算改了代码，只改文字不算；外层文档（///、/** */）与内层文档（//!、/*! */）记不同的占位，互换算改了代码。
  - 换行：两版都先把 \r\n 换成 \n 再比（rustc 读源码时也把字符串里的 \r\n 当 \n）。
测试标注（--test-markers）：
  - 只看会被编译的位置：crates/<包>/src、tests、benches、fuzz 下与仓根的 tests/、benches/、fuzz/ 下的 .rs。
  - 先把注释与字面量抹成空白（词法同 rust-lexer.py），再找 TEST_MARKER：#[test]、#[tokio::test]（带不带参数）、#[rstest]、
    #[cfg(test)] 与 #[cfg(all(test, …))]、proptest!、#[kani…]。注释里、字符串里写的不算。
  - 新加的行（与基准那一版逐行比，基准里没有的整份都算）上有标注的，打 `<路径>:<行号>`；
    tests、benches、fuzz 下改动了的测试文件里有标注的（改的是已有测试的函数体也算），打 `<路径>`。
用途：门禁判「改了代码要带测试」「改了产品代码要走评审」时，把只改了注释的文件摘出去，逐个报出来；--test-markers 给前者找测试。
退出码：0 判完（只改注释的一行一个打出来，一个没有就什么都不打）；2 用法错、项目根不是 git 仓、弄坏开关设错或不在自证里设着；
  3 基准在仓里认不出来（git rev-parse 不认；还没有提交的仓里给 HEAD 不算，当空树），或者某个路径的基准那一版取不出来、而 git 报的不是「基准里没有这个文件」
  （原话打到标准错误），不打任何路径。
弄坏开关（只给 --selftest 证红用，别的用法里设着拒绝）：
  COMMENT_ONLY_CHANGE_BREAK=strings-as-comments  字符串字面量也当注释去掉；自证「改了字符串里的 //」那一格红
  COMMENT_ONLY_CHANGE_BREAK=doc-code-ignored     文档注释里的代码块不比；自证「改了文档注释里的 doctest」那一格红
  COMMENT_ONLY_CHANGE_BREAK=flat-block-comments  块注释不认嵌套（第一个 */ 就收）；自证「嵌套块注释里改字」那一格红
  COMMENT_ONLY_CHANGE_BREAK=lint-comments-ignored 不给文档注释与 SAFETY 注释记占位；自证「删了 SAFETY 注释」「删掉整段文档注释」两格红
"""
import contextlib
import difflib
import io
import os
import re
import subprocess
import sys
import tempfile
# 开跑之前先判准入与运行条件（rules/preflight-discipline.md）；不写 __pycache__
sys.dont_write_bytecode = True
sys.path.insert(0, os.path.dirname(os.path.realpath(__file__)))
from preflight import load_package_module, preflight  # noqa: E402
RUST_LEXER = load_package_module('rust_lexer', 'rust-lexer.py')
BREAK_SWITCH_SELFTEST = load_package_module('break_switch_selftest', 'break-switch-selftest.py')

BREAK_ENVIRONMENT_VARIABLE = 'COMMENT_ONLY_CHANGE_BREAK'
ENABLED_BREAK_SWITCH = os.environ.get(BREAK_ENVIRONMENT_VARIABLE, '')
# 弄坏开关 → 打开后自证必须红在哪个样本上
BREAK_SWITCHES = {
    'strings-as-comments': '改了字符串里的 //',
    'doc-code-ignored': '改了文档注释里的 doctest',
    'flat-block-comments': '嵌套块注释里改字',
    'lint-comments-ignored': '删了 SAFETY 注释',
}
CODE_FENCE = re.compile(r'^\s*(`{3,}|~{3,})')
BLOCK_COMMENT_LINE_PREFIX = re.compile(r'^\s*\*(?!/) ?')
OUTER_DOCUMENTATION_COMMENT_MARK = '\x00outer-doc-comment'
INNER_DOCUMENTATION_COMMENT_MARK = '\x00inner-doc-comment'
SAFETY_COMMENT_MARK = '\x00safety-comment'
# clippy 的认法：注释的任一行，去掉开头的空白与 * 之后以 safety: 起头，不分大小写
SAFETY_TAG = re.compile(r'^\s*\**\s*safety:', re.IGNORECASE | re.MULTILINE)
TEST_MARKER = re.compile(r'#\[\s*(?:tokio::)?test\b|#\[\s*rstest\b|#\[\s*cfg\s*\(\s*(?:all\s*\(\s*)?test\b|\bproptest!|#\[\s*kani')
COMPILED_TEST_LOCATION = re.compile(r'^(?:crates/[^/]+/(?:src|tests|benches|fuzz)/|(?:tests|benches|fuzz)/)')
EMPTY_TREE = '4b825dc642cb6eb9a060e54bf8d69288fbee4904'
TEST_FILE_LOCATION = re.compile(r'^(?:crates/[^/]+/)?(?:tests|benches|fuzz)/')


def rust_code_tokens_and_documentation_code(text):
    """→ (代码词元的列表, 文档注释里代码块的行的列表)。注释与字面量怎么认在 rust-lexer.py。"""
    tokens, documentation_comment_lines = [], []

    def add_code_tokens(code_text):
        """代码那几段切成词元：连着的标识符字符是一个词，别的非空白字符各算一个。"""
        word = []
        for character in code_text:
            if RUST_LEXER.is_identifier_character(character):
                word.append(character)
                continue
            if word:
                tokens.append(''.join(word))
                word.clear()
            if not character.isspace():
                tokens.append(character)
        if word:
            tokens.append(''.join(word))

    def mark_comment(comment_text, documentation_mark):
        """文档注释与 SAFETY 注释在词元流里记占位：在不在会改编译结果，只改文字不会。连着的几行同一种文档注释只记一个。"""
        if ENABLED_BREAK_SWITCH == 'lint-comments-ignored':
            return
        if documentation_mark and not (tokens and tokens[-1] == documentation_mark):
            tokens.append(documentation_mark)
        if SAFETY_TAG.search(comment_text):
            tokens.append(SAFETY_COMMENT_MARK)

    cursor = 0
    for span_kind, start, end in RUST_LEXER.literal_and_comment_spans(text, nested_block_comments=ENABLED_BREAK_SWITCH != 'flat-block-comments'):
        add_code_tokens(text[cursor:start])
        segment = text[start:end]
        if span_kind == 'line-comment':
            documentation_mark = (OUTER_DOCUMENTATION_COMMENT_MARK if segment.startswith('///') and not segment.startswith('////')
                                  else INNER_DOCUMENTATION_COMMENT_MARK if segment.startswith('//!') else None)
            if documentation_mark:
                documentation_comment_lines.append(segment[3:])
            mark_comment(segment[3:] if documentation_mark else segment[2:], documentation_mark)
        elif span_kind == 'block-comment':
            documentation_mark = (OUTER_DOCUMENTATION_COMMENT_MARK if segment.startswith('/**') and not segment.startswith('/***') and segment != '/**/'
                                  else INNER_DOCUMENTATION_COMMENT_MARK if segment.startswith('/*!') else None)
            if documentation_mark:
                # 块文档注释每行开头的 ` * ` 是排版，rustdoc 认代码块之前先去掉
                documentation_comment_lines.extend(BLOCK_COMMENT_LINE_PREFIX.sub('', line, count=1) for line in segment[3:-2].split('\n'))
            mark_comment(segment[3:-2] if documentation_mark else segment[2:-2], documentation_mark)
        elif span_kind == 'char' or ENABLED_BREAK_SWITCH != 'strings-as-comments':
            tokens.append(segment)
        cursor = end
    add_code_tokens(text[cursor:])
    return tokens, documentation_code_lines(documentation_comment_lines)


def documentation_code_lines(documentation_comment_lines):
    """文档注释里会被当 doctest 编译的行：``` 或 ~~~ 围栏之间的（收尾要同一种符号、不比开头短），与围栏外去掉一个前导空格后缩进 4 格起的。"""
    if ENABLED_BREAK_SWITCH == 'doc-code-ignored':
        return []
    code_lines, open_fence = [], None
    for line in documentation_comment_lines:
        fence_match = CODE_FENCE.match(line)
        if fence_match and (open_fence is None or (fence_match.group(1)[0] == open_fence[0] and len(fence_match.group(1)) >= len(open_fence))):
            open_fence = fence_match.group(1) if open_fence is None else None
            code_lines.append(line.strip())
            continue
        line_without_leading_space = line[1:] if line.startswith(' ') else line
        if open_fence is not None or (line_without_leading_space.startswith('    ') and line_without_leading_space.strip()):
            code_lines.append(line.rstrip())
    return code_lines


def with_newline_line_endings(text):
    return text.replace('\r\n', '\n')


def only_comments_changed(base_text, current_text):
    return (rust_code_tokens_and_documentation_code(with_newline_line_endings(base_text))
            == rust_code_tokens_and_documentation_code(with_newline_line_endings(current_text)))


def file_text_at_base_revision(project_root, base_revision, path):
    """→ (文本, None)；基准里没有这个文件 → (None, None)；git 报别的错 → (None, 原话)。"""
    git_show_result = subprocess.run(['git', '-C', project_root, 'show', f'{base_revision}:{path}'], capture_output=True)
    if git_show_result.returncode == 0:
        return git_show_result.stdout.decode('utf-8', errors='surrogateescape'), None
    git_error_message = git_show_result.stderr.decode('utf-8', errors='replace')
    if 'does not exist in' in git_error_message or 'exists on disk, but not in' in git_error_message:
        return None, None
    return None, git_error_message.strip()


def resolved_base_revision(project_root, base_revision):
    """→ 能拿来 git show 的基准；认不出来是 None。还没有提交的仓里给的是 HEAD 时，基准是空树（每个文件都算新加的）。"""
    def verifies(revision):
        return subprocess.run(['git', '-C', project_root, 'rev-parse', '--verify', '--quiet', revision], capture_output=True).returncode == 0
    if verifies(f'{base_revision}^{{tree}}'):
        return base_revision
    if base_revision == 'HEAD' and not verifies('HEAD'):
        return EMPTY_TREE
    return None


def comment_only_paths(project_root, base_revision, paths):
    comment_only_paths_found = []
    for path in paths:
        if not path.endswith('.rs'):
            continue
        current_file_path = os.path.join(project_root, path)
        if not os.path.isfile(current_file_path):
            continue
        base_text, problem = file_text_at_base_revision(project_root, base_revision, path)
        if problem is not None:
            raise RuntimeError(f'取不出 {base_revision}:{path}：{problem}')
        if base_text is None:
            continue
        with open(current_file_path, encoding='utf-8', errors='surrogateescape', newline='') as handle:
            current_text = handle.read()
        if only_comments_changed(base_text, current_text):
            comment_only_paths_found.append(path)
    return comment_only_paths_found


def code_only_text(text):
    """注释与字面量抹成空格，换行留着：行号不变，注释、字符串里写的标注不算。"""
    characters = list(text)
    for _, start, end in RUST_LEXER.literal_and_comment_spans(text):
        for position in range(start, end):
            if characters[position] != '\n':
                characters[position] = ' '
    return ''.join(characters)


def test_markers(project_root, base_revision, paths):
    """→ 这一次带进来的测试标注：['<路径>:<行号>' 或 '<路径>' …]。"""
    found = []
    for path in paths:
        if not path.endswith('.rs') or not COMPILED_TEST_LOCATION.match(path):
            continue
        current_file_path = os.path.join(project_root, path)
        if not os.path.isfile(current_file_path):
            continue
        with open(current_file_path, encoding='utf-8', errors='surrogateescape', newline='') as handle:
            current_text = with_newline_line_endings(handle.read())
        marker_line_numbers = sorted({line_number for line_number, line in enumerate(code_only_text(current_text).split('\n'), 1)
                                      if TEST_MARKER.search(line)})
        if not marker_line_numbers:
            continue
        if TEST_FILE_LOCATION.match(path):
            found.append(path)
            continue
        base_text, problem = file_text_at_base_revision(project_root, base_revision, path)
        if problem is not None:
            raise RuntimeError(f'取不出 {base_revision}:{path}：{problem}')
        current_lines = current_text.split('\n')
        added_line_numbers = set(range(1, len(current_lines) + 1))
        if base_text is not None:
            base_lines = with_newline_line_endings(base_text).split('\n')
            for tag, _, _, current_start, current_end in difflib.SequenceMatcher(None, base_lines, current_lines, autojunk=False).get_opcodes():
                if tag == 'equal':
                    added_line_numbers -= set(range(current_start + 1, current_end + 1))
        found.extend(f'{path}:{line_number}' for line_number in marker_line_numbers if line_number in added_line_numbers)
    return found


def selftest():
    cases = [
        ('改了行注释', 'fn a() {\n    // 旧的说法\n    let x = 1;\n}\n', 'fn a() {\n    // 新的说法，长一点\n    let x = 1;\n}\n', True),
        ('只改空白与换行', 'fn a(){let x=1+2;}\n', 'fn a() {\n    let x = 1 + 2;\n}\n', True),
        ('嵌套块注释里改字', 'fn a() { /* 外 /* 里 */ 还在注释里 x */ let y = 2; }\n',
         'fn a() { /* 外 /* 里改了 */ 还在注释里 z */ let y = 2; }\n', True),
        ('改了字符串里的 //', 'fn a() { let s = "http://a"; }\n', 'fn a() { let s = "http://b"; }\n', False),
        ('改了原始字符串里的 /*', 'fn a() { let s = r#"/* x */"#; }\n', 'fn a() { let s = r#"/* y */"#; }\n', False),
        ('改了代码', 'fn a() { let x = 1; }\n', 'fn a() { let x = 2; }\n', False),
        ('字符字面量是引号后面跟注释', "fn a() { let q = '\"'; // 旧\n}\n", "fn a() { let q = '\"'; // 新\n}\n", True),
        ('生命周期后面的注释', "fn a<'x>(v: &'x u8) {} // 旧\n", "fn a<'x>(v: &'x u8) {} // 新的\n", True),
        ('改了文档注释的文字', '/// 旧说明\nfn a() {}\n', '/// 新说明，写清契约\nfn a() {}\n', True),
        ('改了文档注释里的 doctest', '/// ```\n/// assert_eq!(1, 1);\n/// ```\nfn a() {}\n',
         '/// ```\n/// assert_eq!(1, 2);\n/// ```\nfn a() {}\n', False),
        ('改了 #[doc] 属性', '#[doc = "旧"]\nfn a() {}\n', '#[doc = "新"]\nfn a() {}\n', False),
        ('改了 SAFETY 注释的文字', 'fn a(p: *const u8) -> u8 {\n    // SAFETY: 旧理由\n    unsafe { *p }\n}\n',
         'fn a(p: *const u8) -> u8 {\n    // SAFETY: 调用方保证 p 指向活的一个字节\n    unsafe { *p }\n}\n', True),
        ('删了 SAFETY 注释', 'fn a(p: *const u8) -> u8 {\n    // SAFETY: 调用方保证\n    unsafe { *p }\n}\n',
         'fn a(p: *const u8) -> u8 {\n    // 调用方保证\n    unsafe { *p }\n}\n', False),
        ('删掉整段文档注释', '/// 返回 1\n/// 不会 panic\npub fn a() -> u32 { 1 }\n', '// 返回 1\npub fn a() -> u32 { 1 }\n', False),
        ('改了块文档注释里带 * 前缀的 doctest', '/**\n * ```\n * assert_eq!(1, 1);\n * ```\n */\nfn a() {}\n',
         '/**\n * ```\n * assert_eq!(1, 2);\n * ```\n */\nfn a() {}\n', False),
        ('改了块文档注释里带 * 前缀的文字', '/**\n * 旧说明\n */\nfn a() {}\n', '/**\n * 新说明\n */\nfn a() {}\n', True),
        ('改了 ~~~ 围栏里的 doctest', '/// ~~~\n/// assert_eq!(1, 1);\n/// ~~~\nfn a() {}\n',
         '/// ~~~\n/// assert_eq!(1, 2);\n/// ~~~\nfn a() {}\n', False),
        ('删了小写的 Safety 注释', 'fn a(p: *const u8) -> u8 {\n    // Safety: 调用方保证\n    unsafe { *p }\n}\n',
         'fn a(p: *const u8) -> u8 {\n    // 调用方保证\n    unsafe { *p }\n}\n', False),
        ('删了块注释第二行的 SAFETY', 'fn a(p: *const u8) -> u8 {\n    /*\n     * SAFETY: 调用方保证\n     */\n    unsafe { *p }\n}\n',
         'fn a(p: *const u8) -> u8 {\n    /*\n     * 调用方保证\n     */\n    unsafe { *p }\n}\n', False),
        ('/// 改成 //!', '/// 说明\nfn a() {}\n', '//! 说明\nfn a() {}\n', False),
        ('CRLF 文件里有跨行字符串，只改注释', '// 旧\r\nfn a() { let s = "x\r\ny"; }\r\n', '// 新\nfn a() { let s = "x\ny"; }\n', True),
    ]
    judged_as = {True: '只改注释', False: '改了代码'}
    misjudged_cases = []
    for case_name, before, after, expected_only_comments in cases:
        actually_only_comments = only_comments_changed(before, after)
        if actually_only_comments != expected_only_comments:
            misjudged_cases.append((case_name, judged_as[expected_only_comments], judged_as[actually_only_comments]))
    with tempfile.TemporaryDirectory() as scratch_repository:
        def run_git_in_scratch_repository(*arguments):
            subprocess.run(['git', '-C', scratch_repository, *arguments], check=True, capture_output=True)
        run_git_in_scratch_repository('init', '-q')
        run_git_in_scratch_repository('config', 'user.email', 'selftest@example.invalid')
        run_git_in_scratch_repository('config', 'user.name', 'selftest')
        os.makedirs(os.path.join(scratch_repository, 'crates/sample/src'))
        file_contents_before_and_after = {'crates/sample/src/comment.rs': ('// a\nfn f() {}\n', '// b\nfn f() {}\n'),
                 'crates/sample/src/code.rs': ('fn f() { 1; }\n', 'fn f() { 2; }\n'),
                 'crates/sample/src/gone.rs': ('fn f() {}\n', None),
                 'crates/sample/src/crlf.rs': ('// a\r\nfn f() { let s = "x\r\ny"; }\r\n', '// b\r\nfn f() { let s = "x\r\ny"; }\r\n')}
        for path, (before, _) in file_contents_before_and_after.items():
            with open(os.path.join(scratch_repository, path), 'w', encoding='utf-8', newline='') as handle:
                handle.write(before)
        run_git_in_scratch_repository('add', '-A')
        run_git_in_scratch_repository('commit', '-q', '-m', 'base')
        for path, (_, after) in file_contents_before_and_after.items():
            if after is None:
                os.remove(os.path.join(scratch_repository, path))
            else:
                with open(os.path.join(scratch_repository, path), 'w', encoding='utf-8', newline='') as handle:
                    handle.write(after)
        with open(os.path.join(scratch_repository, 'crates/sample/src/new.rs'), 'w', encoding='utf-8') as handle:
            handle.write('// 新文件\nfn f() {}\n')
        paths_asked = ['crates/sample/src/comment.rs', 'crates/sample/src/code.rs', 'crates/sample/src/gone.rs', 'crates/sample/src/new.rs',
                       'crates/sample/src/crlf.rs', 'README.md']
        paths_reported = comment_only_paths(scratch_repository, 'HEAD', paths_asked)
        if paths_reported != ['crates/sample/src/comment.rs', 'crates/sample/src/crlf.rs']:
            # 新文件、删掉的、改了代码的、不是 .rs 的都不报；CRLF 文件里有跨行字符串、只改了注释的照报
            misjudged_cases.append(('git 取基准、只报只改注释的那一份', ['crates/sample/src/comment.rs', 'crates/sample/src/crlf.rs'], paths_reported))
        with contextlib.redirect_stdout(io.StringIO()), contextlib.redirect_stderr(io.StringIO()):
            exit_code_for_bad_base = main([scratch_repository, 'no-such-revision', 'crates/sample/src/comment.rs'], running_inside_selftest=True)
        if exit_code_for_bad_base != 3:
            misjudged_cases.append(('基准写错退 3', 3, exit_code_for_bad_base))
        # 测试标注：注释与字符串里的不算；带参数的 tokio::test、cfg(all(test, …))、rstest 算；不会被编译的位置不算
        marker_files = {
            'crates/sample/src/comment.rs': '// b\nfn f() {}\nconst N: u32 = 8192 /* #[test] */;\n/*\n#[test]\n*/\nconst S: &str = "#[test]";\n',
            'crates/sample/src/code.rs': 'fn f() { 2; }\n#[tokio::test(flavor = "multi_thread")]\nasync fn g() {}\n#[cfg(all(test, feature = "slow"))]\nmod slow {}\n',
            'crates/sample/tests/new_case.rs': '#[rstest]\nfn case() {}\n',
            'docs/tests/old.rs': '#[test]\nfn t() {}\n',
        }
        for path, content in marker_files.items():
            os.makedirs(os.path.dirname(os.path.join(scratch_repository, path)), exist_ok=True)
            with open(os.path.join(scratch_repository, path), 'w', encoding='utf-8') as handle:
                handle.write(content)
        markers_reported = test_markers(scratch_repository, 'HEAD', list(marker_files))
        markers_expected = ['crates/sample/src/code.rs:2', 'crates/sample/src/code.rs:4', 'crates/sample/tests/new_case.rs']
        if markers_reported != markers_expected:
            misjudged_cases.append(('测试标注：注释与字符串里的不算、带参数的与 rstest 算、编不到的位置不算', markers_expected, markers_reported))
    with tempfile.TemporaryDirectory() as unborn_repository:
        # 还没有提交的仓里给 HEAD：基准是空树，文件都算新加的，不是「基准写错」
        subprocess.run(['git', '-C', unborn_repository, 'init', '-q'], check=True, capture_output=True)
        os.makedirs(os.path.join(unborn_repository, 'crates/sample/src'))
        with open(os.path.join(unborn_repository, 'crates/sample/src/lib.rs'), 'w', encoding='utf-8') as handle:
            handle.write('// 说明\nfn f() {}\n')
        unborn_output = io.StringIO()
        with contextlib.redirect_stdout(unborn_output), contextlib.redirect_stderr(io.StringIO()):
            exit_code_for_unborn_head = main([unborn_repository, 'HEAD', 'crates/sample/src/lib.rs'], running_inside_selftest=True)
        if (exit_code_for_unborn_head, unborn_output.getvalue()) != (0, ''):
            misjudged_cases.append(('还没有提交的仓里 HEAD 当空树', (0, ''), (exit_code_for_unborn_head, unborn_output.getvalue())))
    exit_code = BREAK_SWITCH_SELFTEST.finish_selftest(__file__, BREAK_ENVIRONMENT_VARIABLE, BREAK_SWITCHES, misjudged_cases,
                                                      len(cases) + 4, 'rust_code_tokens_and_documentation_code / comment_only_paths / test_markers')
    if exit_code is not None:
        return exit_code
    print(f'  ✓ comment-only-change 自证通过：{len(cases) + 4} 格都对（行注释、空白、嵌套块注释、字符串与原始字符串、字符字面量、生命周期、文档文字、doctest、#[doc]、SAFETY 注释、文档注释的有无与内外层、CRLF、git 取基准、基准写错、空仓的 HEAD、测试标注）；'
          f'{len(BREAK_SWITCHES)} 个弄坏开关逐个打开，各自红在点名的样本上')
    return 0


def main(arguments, running_inside_selftest=False):
    if BREAK_SWITCH_SELFTEST.refuse_misused_break_switch(BREAK_ENVIRONMENT_VARIABLE, BREAK_SWITCHES,
                                                         running_inside_selftest or arguments == ['--selftest'], sys.stderr):
        return 2
    if arguments == ['--selftest']:
        return selftest()
    finding_test_markers = arguments[:1] == ['--test-markers']
    if finding_test_markers:
        arguments = arguments[1:]
    if len(arguments) < 2:
        print('  ✗ 用法：comment-only-change.py <项目根> <基准> <路径>…', file=sys.stderr)
        print('    → 怎么办：照文件头的用法给项目根、基准（提交号或树）与要判的路径', file=sys.stderr)
        return 2
    project_root, base_revision, paths = arguments[0], arguments[1], arguments[2:]
    if subprocess.run(['git', '-C', project_root, 'rev-parse', '--git-dir'], capture_output=True).returncode != 0:
        print(f'  ✗ {project_root} 不是 git 仓，取不出基准那一版', file=sys.stderr)
        print('    → 怎么办：给 git 工作树的根', file=sys.stderr)
        return 2
    usable_base_revision = resolved_base_revision(project_root, base_revision)
    if usable_base_revision is None:
        print(f'  ✗ 基准 {base_revision} 在 {project_root} 里认不出来（git rev-parse --verify 不认），判不了哪些只改了注释', file=sys.stderr)
        print('    → 怎么办：核基准写对没有（提交号、分支名或树的哈希）；判不了的不当只改注释', file=sys.stderr)
        return 3
    base_revision = usable_base_revision
    try:
        comment_only_paths_found = (test_markers if finding_test_markers else comment_only_paths)(project_root, base_revision, paths)
    except RuntimeError as problem:
        print(f'  ✗ {problem}', file=sys.stderr)
        print('    → 怎么办：核基准在不在（git rev-parse 它）、路径写对没有；判不了的不当只改注释', file=sys.stderr)
        return 3
    for path in comment_only_paths_found:
        print(path)
    return 0


if __name__ == '__main__':
    preflight(__file__)
    sys.exit(main(sys.argv[1:]))
