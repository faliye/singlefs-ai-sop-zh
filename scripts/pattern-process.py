#!/usr/bin/env python3
# gate-similar: shell-lint.sh 它的 S2、S3 拿同一份判据（lib.sh 的 PATTERN_KILL_RE、PATTERN_PGREP_RE）扫脚本文件；这一份判会话里手敲的命令，要先从钩子 JSON 里抽出命令行、heredoc 正文与 -c 字符串，shell-lint 不做这一步
# gate-similar: root-entries.py 它的 --hook 也挂在 PreToolUse 的 Bash 上，判的是命令写没写项目根的登记表、跑完多没多出条目；对象与判据都不同
# admission: always Claude Code 在每一次 Bash 工具调用之前经 claude-hooks/pattern-process-guard.sh 调它，或由项目的合并入口 import 进来，每条命令都要现判
# run-condition: none 只读钩子输入与同目录的 lib.sh，不碰别的环境
"""按模式找进程的写法（pgrep 或 pkill 带 -f / --full，或 killall），在会话里手敲的命令执行之前拒绝
（rules/command-safety.md「`pkill -f` / `killall` 一律禁用」）；
管道末段是只转输出的命令、后面又拿它的退出码下判断的写法，也在执行之前拒绝（同一篇「管道里的退出码不是你想要的那个」）。

判据：同目录 lib.sh 的 PATTERN_KILL_RE、PATTERN_PGREP_RE（与 shell-lint 的 S2、S3 同一份）。这里读 lib.sh 里那几行赋值，
  把 POSIX 的字符类（[[:space:]]、[[:alnum:]]）换成 python 的写法再编译，判据只在 lib.sh 一处。
管道退出码：有 PIPE_INTO_RELAY_FILTER（管道 `|` 或 `|&` 的末段是 tail、head、sed、cut、sort、uniq、wc、tee、cat、tr、column，
  末段参数里可以带 `2>&1` 这类重定向；后面在同一条命令里接 `&&`、`||`（`|| true`、`|| :` 不算），或者 `;`、换行之后紧跟的那条命令读 `$?`），
  而整条命令里没有 pipefail 也没有 PIPESTATUS，所以拒绝。判之前续行（行尾的反斜杠）与行尾的 `|`、`&&`、`||` 先并回一行，空行跳过。
  末段是 grep、awk 这类自己的退出码有意义的不判；拿 `$(… | tail)` 的输出、不拿退出码的不判。
  引号里的内容不看（grep -E 的模式、printf 的 JSON 里写着的管道是数据），只留引号里的 `$?` 与双引号里的 PIPESTATUS：`echo "rc=$?"` 照样算读退出码。
  pipefail 只认引号与注释之外的：`echo "别忘了 pipefail"`、`# 没开 pipefail` 不算开了。
  bash -c 的字符串、喂给 shell 的 heredoc 正文由 unquoted_code_segments 单独取出来，各成一段判，段与段之间不连。
判哪些文本：命令文本本身；喂给 bash / sh / dash / zsh / ksh 的 heredoc 正文（包括经管道进 shell 的）；
  shell 的 -c 字符串（-lc、-ec 这类合并写法也算）与 <<< 字符串；以 # 开头的注释行跳过。认不出的形态见 claude-hooks/pattern-process-guard.sh 文件头。

两种用法：
  pattern-process.py --hook
      从标准输入读钩子 JSON。退出码：放行 0；拦下 2（理由写 stderr）；判不了 4（stderr 写一行原因，钩子 .sh 把它换成 1）。
  在别的 python 里 import（项目把几个钩子并成一个入口、同一个进程里调）：
      module = preflight.load_package_module('pattern_process', 'pattern-process.py')
      exit_code, stdout_text, stderr_text = module.judge_hook_input(hook_input)   # hook_input 是解析好的钩子 JSON
      退出码 0 放行、2 拦下、1 判不了（stderr_text 写原因）。调用方照 Claude Code 的钩子协议转出去。

弄坏开关 PATTERN_PROCESS_GUARD_BREAK（只给自证用，其余时候不设）：
  no-coproc       命令位置不认 coproc；样本 coprocpgrep 判错，--selftest 红
  quiet-unjudged  判据编译出错时一声不响地放行；scripts/selftest.sh 里 pattern-process-guard 判不了的那一格红
  no-pipe-exit    不判管道退出码；样本 pipetailrc 判错，--selftest 红
"""
import json, os, re, shlex, sys
# 开跑之前先判准入与运行条件（rules/preflight-discipline.md）；不写 __pycache__：门禁跑到一半冒出一个未跟踪的目录，「工作区跑的过程中没变」就对不上
sys.dont_write_bytecode = True
sys.path.insert(0, os.path.dirname(os.path.realpath(__file__)))
from preflight import load_package_module, preflight  # noqa: E402
SHELL_HEREDOC = load_package_module('shell_heredoc', 'shell-heredoc.py')

SCRIPTS_DIRECTORY = os.path.dirname(os.path.realpath(__file__))
LIBRARY_FILE = os.path.join(SCRIPTS_DIRECTORY, 'lib.sh')
PROCESS_TOOL_SCRIPT = os.path.join(SCRIPTS_DIRECTORY, 'proc.py')
BREAK_SWITCHES = ('no-coproc', 'quiet-unjudged', 'no-pipe-exit')
EXIT_ALLOWED = 0
EXIT_NOT_JUDGED = 1
EXIT_BLOCKED = 2
EXIT_NOT_JUDGED_FROM_COMMAND_LINE = 4

SHELL_NAMES = {"bash", "sh", "dash", "zsh", "ksh"}
OPERATOR_CHARACTERS = ";&|()<>"
# 一条简单命令的左边界：分号、&&、||、管道、单独的 &（2>&1 与 &> 里的不算）、括号、花括号、反引号
COMMAND_BOUNDARY = re.compile(r";|&&|\|\||\|&?|(?<![<>])&(?!>)|[(){}`]")
SHELL_OPTIONS_WITH_VALUE = {"-o", "+o", "-O", "+O"}
MAXIMUM_NESTING = 8
# 管道末段是只转输出的命令，后面接 && / || / `; … $?` / 换行之后下一条命令读 `$?`：拿到的是末段的退出码，不是前一段的。
# 末段的参数里可以带 `2>&1`、`&>` 这类重定向；`|&` 也是管道。判之前续行（行尾的反斜杠）与行尾的 `|`、`&&`、`||` 已经并回一行。
PIPE_INTO_RELAY_FILTER = re.compile(
    r"(?<![|>])\|(?!\|)&?\s*(?:tail|head|sed|cut|sort|uniq|wc|tee|cat|tr|column)\b(?:[^|;&)\n]|>&|&>)*"
    r"(?:&&|\|\|(?!\s*(?:true|:)\s*(?:$|[;)&|\n]))|[;\n](?:[ \t]*\n)*[^;\n]*\$\?)")
PIPE_STATUS_HANDLED = re.compile(r"pipefail|PIPESTATUS")
QUOTED_SPAN = re.compile(r"'[^']*'|\"(?:\\.|[^\"\\])*\"")
# 去掉引号之后的行尾注释：`#` 在行首或空白之后（`$#`、`${#数组[@]}` 里的不是注释）
TRAILING_COMMENT = re.compile(r"(^|\s)#.*$", re.MULTILINE)
# 续行与行尾的管道、&&、|| 把下一行并进来（中间的空行一起吃掉）
LINE_CONTINUATION = re.compile(r"\\\n")
OPERATOR_AT_LINE_END = re.compile(r"(&&|\|\||\|&?)[ \t]*\n\s*")


def without_quoted_spans(line):
    """引号里的内容换成一个占位词；里面有 `$?` 的留下 `$?`，双引号里的 PIPESTATUS 照样展开、也留下。"""
    def placeholder(match):
        span = match.group(0)
        kept = ' Q'
        if '$?' in span:
            kept += '$?'
        if span.startswith('"') and 'PIPESTATUS' in span:
            kept += ' PIPESTATUS'
        return kept + ' '
    return QUOTED_SPAN.sub(placeholder, line)


def words_of(fragment):
    """按 shell 的规矩切词（引号去掉、运算符单列）；切不开（引号没配对）返回 None。"""
    lexer = shlex.shlex(fragment, posix=True, punctuation_chars=OPERATOR_CHARACTERS)
    lexer.whitespace_split = True
    try:
        return list(lexer)
    except ValueError:
        return None


def is_operator(word):
    return word != "" and all(character in OPERATOR_CHARACTERS for character in word)


def ends_command(word):
    """分号、&&、||、管道、&、括号结束一条简单命令；重定向（带 < 或 >）不结束。"""
    return is_operator(word) and "<" not in word and ">" not in word


def is_shell_word(word):
    return os.path.basename(word) in SHELL_NAMES


def heredoc_feeds_shell(line, operator):
    """正文进不进 shell：开 heredoc 的那条简单命令里有 shell（bash <<EOF、sudo bash <<EOF），或它的输出经管道进 shell（cat <<EOF | bash）。"""
    command_before_heredoc = line[:operator.start()]
    boundaries = list(COMMAND_BOUNDARY.finditer(command_before_heredoc))
    if boundaries:
        command_before_heredoc = command_before_heredoc[boundaries[-1].end():]
    command_before_heredoc_words = words_of(command_before_heredoc)
    if any(is_shell_word(word) for word in (command_before_heredoc.split() if command_before_heredoc_words is None else command_before_heredoc_words)):
        return True
    text_after_heredoc_operator = line[operator.end():]
    text_after_heredoc_operator_words = words_of(text_after_heredoc_operator)
    is_piped = False
    for word in (text_after_heredoc_operator.split() if text_after_heredoc_operator_words is None else text_after_heredoc_operator_words):
        if ends_command(word):
            if word not in ("|", "|&"):
                return False
            is_piped = True
        elif is_piped and is_shell_word(word):
            return True
    return False


def separate_heredoc_bodies(text):
    """去掉 heredoc 正文，返回（去掉正文之后的文本, 喂给 shell 的那几段正文）。找不到收尾行的不当 heredoc。"""
    lines = text.split("\n")
    kept_lines, shell_bodies = [], []
    line_index = 0
    while line_index < len(lines):
        line = lines[line_index]
        kept_lines.append(line)
        line_index += 1
        if line.lstrip().startswith("#"):
            continue
        for operator in SHELL_HEREDOC.heredoc_operators(line):
            closing_index = SHELL_HEREDOC.closing_line_index(lines, line_index, operator.group(3))
            if closing_index is None:
                continue
            if heredoc_feeds_shell(line, operator):
                shell_bodies.append("\n".join(lines[line_index:closing_index]))
            kept_lines.append(lines[closing_index])
            line_index = closing_index + 1
    return "\n".join(kept_lines), shell_bodies


def strings_run_by_shell(command_words):
    """一条简单命令里交给 shell 当代码跑的字符串：bash -c '…'（-lc、-ec 这类合并写法也算）与 bash <<< '…'。"""
    strings_for_shell = []
    for position, word in enumerate(command_words):
        if word == "<<<" and position + 1 < len(command_words) and any(is_shell_word(earlier) for earlier in command_words[:position]):
            strings_for_shell.append(command_words[position + 1])
        if not is_shell_word(word):
            continue
        option_index = position + 1
        while option_index < len(command_words):
            option = command_words[option_index]
            if option in SHELL_OPTIONS_WITH_VALUE:
                option_index += 2
                continue
            if not option.startswith("-") or option == "-":
                break
            if re.fullmatch(r"-[A-Za-z]*c[A-Za-z]*", option):
                if option_index + 1 < len(command_words):
                    strings_for_shell.append(command_words[option_index + 1])
                break
            option_index += 1
    return strings_for_shell


def shell_strings_in(text):
    """整段切词；引号没配对切不开时逐行切，切不开的那一行不取字符串（它自己仍按原文判）。"""
    words = words_of(text)
    if words is None:
        words = []
        for line in text.split("\n"):
            words.extend(words_of(line) or [])
            words.append(";")
    strings_for_shell, command_words = [], []
    for word in words + [";"]:
        if ends_command(word):
            strings_for_shell.extend(strings_run_by_shell(command_words))
            command_words = []
        else:
            command_words.append(word)
    return strings_for_shell


def code_lines_of(text, nesting):
    if nesting > MAXIMUM_NESTING:
        return text.split("\n")
    kept_text, shell_bodies = separate_heredoc_bodies(text)
    lines = kept_text.split("\n")
    for body in shell_bodies:
        lines.extend(code_lines_of(body, nesting + 1))
    for string in shell_strings_in(kept_text):
        lines.extend(code_lines_of(string, nesting + 1))
    return lines


# ── 判据：从 lib.sh 读，换成 python 的正则 ─────────────────

POSIX_CHARACTER_CLASSES = {'space': r'\s', 'alnum': r'[^\W_]'}
POSIX_CHARACTER_CLASSES_IN_BRACKET = {'space': r'\s'}
SHELL_ASSIGNMENT = re.compile(r'^([A-Za-z_][A-Za-z0-9_]*)=(.*)$')


class CriterionError(Exception):
    """lib.sh 里的判据读不出、或换成 python 正则编译不了。"""


DOUBLE_QUOTED_VARIABLE = re.compile(r'\$(\{([A-Za-z_][A-Za-z0-9_]*)\}|([A-Za-z_][A-Za-z0-9_]*))')


def known_variable_value(variable_match, known_values):
    variable_name = variable_match.group(2) or variable_match.group(3)
    if variable_name not in known_values:
        raise CriterionError(f'{variable_name} 在用到它之前没定义')
    return known_values[variable_name]


def expand_shell_value(value_text, known_values):
    """一行赋值右边的值：单引号原样；双引号里认 $NAME、${NAME} 与字面字符（判据里要写单引号时只能这样拼），
    双引号里另有 $、反引号、反斜杠的写法认不出就报错。"""
    pieces = []
    position = 0
    while position < len(value_text):
        character = value_text[position]
        if character == "'":
            closing = value_text.find("'", position + 1)
            if closing < 0:
                raise CriterionError(f'单引号没配对：{value_text}')
            pieces.append(value_text[position + 1:closing])
            position = closing + 1
        elif character == '"':
            closing = value_text.find('"', position + 1)
            if closing < 0:
                raise CriterionError(f'双引号没配对：{value_text}')
            quoted = value_text[position + 1:closing]
            leftover = DOUBLE_QUOTED_VARIABLE.sub('', quoted)
            if any(character in leftover for character in '$`\\'):
                raise CriterionError(f'双引号里只认 $NAME 与不带 $、反引号、反斜杠的字面字符：{quoted}')
            pieces.append(DOUBLE_QUOTED_VARIABLE.sub(lambda variable_match: known_variable_value(variable_match, known_values), quoted))
            position = closing + 1
        elif character in ' \t#':
            break
        else:
            raise CriterionError(f'认不出的写法：{value_text}')
    return ''.join(pieces)


def library_assignments(library_text):
    values = {}
    for line in library_text.split('\n'):
        assignment_match = SHELL_ASSIGNMENT.match(line)
        if assignment_match and assignment_match.group(1) in ('CMD_POS', 'COMMAND_WRAPPER_PREFIX_RE', 'COMMAND_PATH_PREFIX_RE', 'COMMAND_QUOTE_RE', 'PATTERN_FULL_MATCH_OPTION_RE', 'PATTERN_KILL_RE', 'PATTERN_PGREP_RE'):
            values[assignment_match.group(1)] = expand_shell_value(assignment_match.group(2), values)
    return values


def escaped_bracket_characters(characters):
    return ''.join('\\' + character if character in '\\[&|~' else character for character in characters)


def bracket_to_python(bracket_body):
    class_names = re.findall(r'\[:([a-z]+):\]', bracket_body)
    other_characters = re.sub(r'\[:[a-z]+:\]', '', bracket_body)
    if not class_names:
        return '[' + escaped_bracket_characters(other_characters) + ']'
    if other_characters.startswith('^'):
        # 取反的方括号里只能放进能写在 python 方括号里的字符类（[^\s;&|]）；[[:alnum:]] 这一种写不进去
        if not set(class_names) <= set(POSIX_CHARACTER_CLASSES_IN_BRACKET):
            raise CriterionError(f'取反的方括号里带字符类，换不过来：[{bracket_body}]')
        return '[^' + ''.join(POSIX_CHARACTER_CLASSES_IN_BRACKET[class_name] for class_name in class_names) + escaped_bracket_characters(other_characters[1:]) + ']'
    alternatives = []
    for class_name in class_names:
        if class_name not in POSIX_CHARACTER_CLASSES:
            raise CriterionError(f'认不出的字符类 [:{class_name}:]')
        alternatives.append(POSIX_CHARACTER_CLASSES[class_name])
    if other_characters:
        alternatives.append('[' + escaped_bracket_characters(other_characters) + ']')
    return '(?:' + '|'.join(alternatives) + ')'


def extended_regex_to_python(extended_regex):
    """grep -E 的写法换成 python 的：方括号里的 POSIX 字符类换掉，别的照抄（这两份判据只用到两边意思相同的那部分）。"""
    converted = []
    position = 0
    while position < len(extended_regex):
        character = extended_regex[position]
        if character == '\\':
            converted.append(extended_regex[position:position + 2])
            position += 2
            continue
        if character != '[':
            converted.append(character)
            position += 1
            continue
        closing = position + 1
        if closing < len(extended_regex) and extended_regex[closing] == '^':
            closing += 1
        if closing < len(extended_regex) and extended_regex[closing] == ']':
            closing += 1
        while closing < len(extended_regex) and extended_regex[closing] != ']':
            if extended_regex.startswith('[:', closing):
                class_end = extended_regex.find(':]', closing + 2)
                if class_end < 0:
                    raise CriterionError(f'字符类没收尾：{extended_regex}')
                closing = class_end + 2
            else:
                closing += 1
        if closing >= len(extended_regex):
            raise CriterionError(f'方括号没配对：{extended_regex}')
        converted.append(bracket_to_python(extended_regex[position + 1:closing]))
        position = closing + 1
    return ''.join(converted)


CRITERION_CACHE = {}


def criterion():
    """编译好的判据（kill 与 pgrep 两条合成一条）；按 lib.sh 的修改时间缓存，合并入口里反复调不重读。"""
    break_switch = os.environ.get('PATTERN_PROCESS_GUARD_BREAK', '')
    try:
        cache_key = (os.stat(LIBRARY_FILE).st_mtime_ns, break_switch)
    except OSError as error:
        raise CriterionError(f'读不了 {LIBRARY_FILE}：{error}')
    if cache_key not in CRITERION_CACHE:
        with open(LIBRARY_FILE, encoding='utf-8') as library_file:
            values = library_assignments(library_file.read())
        missing_names = [name for name in ('PATTERN_KILL_RE', 'PATTERN_PGREP_RE') if name not in values]
        if missing_names:
            raise CriterionError(f'{LIBRARY_FILE} 里没有 {"、".join(missing_names)}')
        kill_pattern, pgrep_pattern = values['PATTERN_KILL_RE'], values['PATTERN_PGREP_RE']
        if break_switch == 'no-coproc':
            kill_pattern, pgrep_pattern = kill_pattern.replace('|coproc', ''), pgrep_pattern.replace('|coproc', '')
        try:
            CRITERION_CACHE[cache_key] = re.compile(extended_regex_to_python(f'{kill_pattern}|{pgrep_pattern}'))
        except re.error as error:
            raise CriterionError(f'编译不了：{error}')
    return CRITERION_CACHE[cache_key]


COMMENT_LINE = re.compile(r'^\s*#')


def refusal_text(matched_lines):
    return '\n'.join([
        f'✗ 这条命令里有按模式找进程的写法（pgrep 或 pkill 带 -f / --full，或 killall），执行前拒绝。共 {len(matched_lines)} 处，第一处：{matched_lines[0][:160]}',
        '→ 怎么办：模式串会命中发出这条命令的 shell 自己，拿它等进程的循环永远不退出，拿它杀进程会连自己一起杀（rules/command-safety.md）。改成按进程号办事：',
        '    自己起的进程：起的时候 pid=$! 记下来，用 wait "$pid"，或者 while kill -0 "$pid" 2>/dev/null; do sleep 5; done，外面套 timeout；',
        '    要会话在它跑完时叫醒你：放后台起（run_in_background），等完成通知，不写轮询；',
        f'    不是自己起的进程：python3 {PROCESS_TOOL_SCRIPT} find 可执行文件名 [--argument 参数] 拿进程号（不列发出命令的那一支），',
        f'      再 python3 {PROCESS_TOOL_SCRIPT} wait 进程号 --timeout 秒，或 python3 {PROCESS_TOOL_SCRIPT} stop 进程号；',
        '    只是要把这几个字当数据写进文件：写进喂给 cat 的 heredoc 正文（正文不判）。',
    ]) + '\n'


def pipe_refusal_text(matched_lines):
    return '\n'.join([
        f'✗ 这条命令拿管道末段的退出码下判断，末段只是转输出的命令（tail、head、sed 这类），前一段红了也看不出来。共 {len(matched_lines)} 处，第一处：{matched_lines[0][:160]}',
        '→ 怎么办：要的是前一段的退出码（rules/command-safety.md「管道里的退出码不是你想要的那个」），任选一种改法：',
        '    命令开头加 set -o pipefail; ，管道里任一段红整条就红；',
        '    或者在管道后面读 ${PIPESTATUS[0]}（紧跟着读，中间不插别的命令）；',
        '    或者先把输出落进文件、取完退出码再截：命令 > 输出文件 2>&1; rc=$?; tail -20 输出文件; echo rc=$rc。',
    ]) + '\n'


def pipe_exit_lines(command):
    """拿管道末段的退出码下判断的地方（从那一行行首到判断处，跨行的用 ⏎ 连起来）；
    整条命令里、引号与注释之外写了 pipefail，或引号外与双引号里读了 PIPESTATUS 的，不算。"""
    if os.environ.get('PATTERN_PROCESS_GUARD_BREAK') == 'no-pipe-exit':
        return []
    segments = [TRAILING_COMMENT.sub(r'\1', segment) for segment in unquoted_code_segments(command, 0)]
    if any(PIPE_STATUS_HANDLED.search(segment) for segment in segments):
        return []
    found = []
    for segment in segments:
        joined = OPERATOR_AT_LINE_END.sub(r'\1 ', LINE_CONTINUATION.sub(' ', segment))
        for match in PIPE_INTO_RELAY_FILTER.finditer(joined):
            line_start = joined.rfind('\n', 0, match.start()) + 1
            found.append(joined[line_start:match.end()].strip().replace('\n', ' ⏎ '))
    return found


def unquoted_code_segments(text, nesting):
    """同 code_lines_of 取同几样代码，一样一段（多行）；每一段先整段去掉引号里的内容：引号跨行时逐行去会配错对。
    各段分开交回，不拼成一份：拼起来的话，上一段末尾的管道会跟下一段开头的 `$?` 连成一处。"""
    if nesting > MAXIMUM_NESTING:
        return [without_quoted_spans(text)]
    kept_text, shell_bodies = separate_heredoc_bodies(text)
    segments = [without_quoted_spans(kept_text)]
    for body in shell_bodies:
        segments.extend(unquoted_code_segments(body, nesting + 1))
    for string in shell_strings_in(kept_text):
        segments.extend(unquoted_code_segments(string, nesting + 1))
    return segments


def not_judged_text(reason, next_step):
    return f'! pattern-process-guard：{reason}，这条命令没判（照常执行）。\n  {next_step}\n'


def judge_hook_input(hook_input):
    """判一份解析好的钩子输入 → (退出码, 标准输出, 标准错误)。退出码 0 放行、2 拦下、1 判不了。"""
    if not isinstance(hook_input, dict):
        return EXIT_NOT_JUDGED, '', not_judged_text(
            '钩子输入不是 JSON 对象', '看一眼 .claude/settings.json 里这个钩子是不是挂在 PreToolUse 的 Bash 上；'
            '手喂时输入要形如 {"tool_name":"Bash","tool_input":{"command":"…"}}。')
    if hook_input.get('tool_name', 'Bash') != 'Bash':
        return EXIT_ALLOWED, '', ''
    tool_input = hook_input.get('tool_input')
    command = tool_input.get('command') if isinstance(tool_input, dict) else None
    if not isinstance(command, str) or not command.strip():
        return EXIT_ALLOWED, '', ''
    try:
        compiled_criterion = criterion()
    except CriterionError as error:
        if os.environ.get('PATTERN_PROCESS_GUARD_BREAK') == 'quiet-unjudged':
            return EXIT_ALLOWED, '', ''
        return EXIT_NOT_JUDGED, '', not_judged_text(
            f'判据出错（{error}）', f'判据是 {LIBRARY_FILE} 的 PATTERN_KILL_RE、PATTERN_PGREP_RE（与 shell-lint 的 S2、S3 同一份），修好再跑这个钩子的 --selftest。')
    matched_lines = [line for line in code_lines_of(command, 0)
                     if line.strip() and not COMMENT_LINE.match(line) and compiled_criterion.search(line)]
    pipe_lines = pipe_exit_lines(command)
    if not matched_lines and not pipe_lines:
        return EXIT_ALLOWED, '', ''
    return EXIT_BLOCKED, '', (refusal_text(matched_lines) if matched_lines else '') + (pipe_refusal_text(pipe_lines) if pipe_lines else '')


def main():
    break_switch = os.environ.get('PATTERN_PROCESS_GUARD_BREAK', '')
    if break_switch and break_switch not in BREAK_SWITCHES:
        print(f'  ✗ PATTERN_PROCESS_GUARD_BREAK 的值不认：{break_switch}', file=sys.stderr)
        print(f'     → 怎么办： 只认 {"、".join(BREAK_SWITCHES)}；不是在自证里弄坏判据的话，不要设这个变量。', file=sys.stderr)
        return EXIT_NOT_JUDGED_FROM_COMMAND_LINE
    if sys.argv[1:] != ['--hook']:
        print('  ✗ 用法：pattern-process.py --hook（从标准输入读钩子 JSON）', file=sys.stderr)
        print('     → 怎么办： 钩子由 claude-hooks/pattern-process-guard.sh 调；在别的 python 里用就 import 它、调 judge_hook_input', file=sys.stderr)
        return EXIT_NOT_JUDGED_FROM_COMMAND_LINE
    try:
        hook_input = json.load(sys.stdin)
    except ValueError:
        hook_input = None
    exit_code, stdout_text, stderr_text = judge_hook_input(hook_input)
    sys.stdout.write(stdout_text)
    sys.stderr.write(stderr_text)
    return EXIT_NOT_JUDGED_FROM_COMMAND_LINE if exit_code == EXIT_NOT_JUDGED else exit_code


if __name__ == '__main__':
    preflight(__file__)
    sys.exit(main())
