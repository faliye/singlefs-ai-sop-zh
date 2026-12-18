#!/usr/bin/env python3
# admission: always 读的是此刻的 settings.json，被 hooks-registered.sh 与 gate-overlap.py 每次现调
# run-condition: none 只读一份 settings.json，不碰别的环境
"""列出 .claude/settings.json 里注册的每一条钩子命令：事件、matcher、命令，一行一条，制表符分隔。

读 settings.json 的钩子、判「一条注册命令指向哪个钩子」都只在这一处。hooks-registered.sh 判「注册着没有、事件挂全没有」，
gate-overlap.py 判「新钩子和谁挂在同一个触发点上」，两边各写一份的话，一边认了新写法、另一边没跟，
就会一个说注册着、一个说找不到。

用法：
  hook-registrations.py <settings.json>               全部注册
  hook-registrations.py --for <钩子文件名> [--directory <钩子目录的末几段>] <settings.json>   只列指向这个钩子的那几条

「指向」：命令按 && || ; | & 切成几段简单命令，有一段的命令词（跳过开头的 NAME=值、env、exec）就是这个钩子，
  或者命令词是解释器（INTERPRETER_NAMES）、它后面第一个不是选项的词是这个钩子。只在命令里提到文件名（echo …/x.sh）不算。
  给了 --directory 时，那个词带目录的话，目录的末几段要与它相同（.claude/hooks、scripts/claude-hooks）：
  /别的项目/.claude-外/x.sh 不算；不带目录的（bash x.sh，按工作目录找）照算。
读不了（不存在、不是 JSON、结构不对）退 1，一行都不打；一条都没有时退 0、什么都不打。
"""
import json
import re
import shlex
import sys
# 开跑之前先判准入与运行条件（rules/preflight-discipline.md）；不写 __pycache__：门禁跑到一半冒出一个未跟踪的目录，「工作区跑的过程中没变」就对不上
import os  # noqa: E402
sys.dont_write_bytecode = True
sys.path.insert(0, os.path.dirname(os.path.realpath(__file__)))
from preflight import preflight  # noqa: E402


def registered_hooks(settings_path):
    with open(settings_path, encoding='utf-8') as settings_file:
        settings = json.load(settings_file)
    registrations = []
    for event_name, event_entries in (settings.get('hooks') or {}).items():
        for matcher_entry in event_entries or []:
            matcher = matcher_entry.get('matcher') or ''
            for hook in matcher_entry.get('hooks') or []:
                command = hook.get('command') or ''
                if command:
                    registrations.append((event_name, matcher, command))
    return registrations


# 命令词是这些时，它后面第一个不是选项的词才是被跑的脚本
INTERPRETER_NAMES = {'bash', 'sh', 'zsh', 'dash', 'python', 'python3', 'node', 'perl', 'ruby'}
# 命令词之前可以有的：变量赋值，与只转一手的包装
ASSIGNMENT = re.compile(r'^[A-Za-z_][A-Za-z0-9_]*=')
PASS_THROUGH_COMMANDS = {'env', 'exec', 'command'}
COMMAND_OPERATORS = {'&&', '||', ';', '|', '&', ';;', '|&'}


def simple_commands(command):
    """命令按运算符切成的几段，每段是去掉引号之后的词。引号没配对、切不开时整条按空白切。"""
    try:
        lexer = shlex.shlex(command, posix=True, punctuation_chars=';&|')
        lexer.whitespace_split = True
        words = list(lexer)
    except ValueError:
        words = command.split()
    segments, current = [], []
    for word in words:
        if word in COMMAND_OPERATORS:
            segments.append(current)
            current = []
        else:
            current.append(word)
    segments.append(current)
    return [segment for segment in segments if segment]


def executed_script_word(words):
    """一段简单命令里被跑的那个词：命令词；命令词是解释器时，它后面第一个不是选项的词。没有是 None。"""
    position = 0
    while position < len(words) and (ASSIGNMENT.match(words[position]) or words[position] in PASS_THROUGH_COMMANDS
                                     or (position > 0 and words[position - 1] == 'env' and words[position].startswith('-'))):
        position += 1
    if position >= len(words):
        return None
    if os.path.basename(words[position]) not in INTERPRETER_NAMES:
        return words[position]
    position += 1
    while position < len(words) and words[position].startswith('-'):
        position += 1
    return words[position] if position < len(words) else None


def path_components(path):
    return [component for component in path.split('/') if component not in ('', '.')]


def command_points_to_hook(command, hook_file_name, directory_suffix=None):
    """命令里有一段简单命令跑的就是这个钩子（见文件头「指向」）。按子串认的话，`guard.sh` 会认成 `old-guard.sh` 的注册；
    按文件名边界在整条命令里找的话，`echo 以后再接 guard.sh` 也算注册了。"""
    for words in simple_commands(command):
        script_word = executed_script_word(words)
        if script_word is None or os.path.basename(script_word) != hook_file_name:
            continue
        script_directory = path_components(os.path.dirname(script_word))
        expected_directory = path_components(directory_suffix or '')
        if not script_directory or not expected_directory or script_directory[-len(expected_directory):] == expected_directory:
            return True
    return False


def main():
    arguments = sys.argv[1:]
    hook_file_name = None
    directory_suffix = None
    if arguments[:1] == ['--for']:
        if len(arguments) < 2:
            sys.exit(1)
        hook_file_name = arguments[1]
        arguments = arguments[2:]
        if arguments[:1] == ['--directory']:
            if len(arguments) < 2:
                sys.exit(1)
            directory_suffix = arguments[1]
            arguments = arguments[2:]
    if len(arguments) != 1:
        sys.exit(1)
    settings_path = arguments[0]
    try:
        registrations = registered_hooks(settings_path)
    except (OSError, ValueError, AttributeError, TypeError):
        sys.exit(1)
    for event_name, matcher, command in registrations:
        if hook_file_name is None or command_points_to_hook(command, hook_file_name, directory_suffix):
            print(f'{event_name}\t{matcher}\t{command}')


if __name__ == '__main__':
    preflight(__file__)
    main()
