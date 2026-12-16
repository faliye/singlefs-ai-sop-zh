#!/usr/bin/env python3
"""项目根 .claude/ 下「一行一条 `<键>  # 理由`」那几张登记表的读法：python 一侧只在这一处读。

几张表的写法一样：空行与 `#` 起头的行不算；`#` 前面是键（路径、名字），后面是理由。
  reason_table           带理由下限、键要校验、不许重复登记的表（root-entries、soft-link-exempt）：返回键到理由的字典与写坏的行
  first_fields           只取每行 `#` 前面那一段、不判理由的读法（doc-lint-exclude、kb 目录登记的宽松读法）
  kb_directory_paths     kb 目录登记（.claude/kb-directories，rules/kb-discipline.md）：判法与 lib.sh 的 kb_directories 相同，
                         理由不许空、目录要存在；写坏了抛 RegistryProblem，带「卡在哪」与「下一步」
shell 一侧的 kb 目录登记只读 lib.sh 的 kb_directories 那一份。

不单独跑，由别的脚本按路径载入（preflight.py 的 load_package_module），函数照原名调。
"""
import os
import sys

# 不写 __pycache__：避免门禁跑的过程中生成未跟踪文件
sys.dont_write_bytecode = True

KB_DIRECTORIES_RELATIVE_PATH = os.path.join('.claude', 'kb-directories')


class RegistryProblem(Exception):
    def __init__(self, message, next_step):
        super().__init__(message)
        self.message = message
        self.next_step = next_step


def table_lines(project_root, relative_path):
    """→ [(行号, 去掉首尾空白的整行)]，空行与 `#` 起头的行不算。没有这份文件是 None。"""
    try:
        with open(os.path.join(str(project_root), relative_path), encoding='utf-8', errors='replace') as table_file:
            raw_lines = table_file.read().splitlines()
    except FileNotFoundError:
        return None
    return [(line_number, raw_line.strip()) for line_number, raw_line in enumerate(raw_lines, start=1)
            if raw_line.strip() and not raw_line.strip().startswith('#')]


def first_fields(project_root, relative_path):
    """每行 `#` 前面那一段（去掉首尾空白），空的不收；不判理由。没有这份文件就是空列表。"""
    return [key for _, stripped_line in (table_lines(project_root, relative_path) or [])
            if (key := stripped_line.split('#', 1)[0].strip())]


def reason_table(project_root, relative_path, minimum_reason_characters, key_of):
    """读一张带理由的登记表 → (键到理由的字典, 写坏了的行的说明列表)。没有这份文件就是空字典、没有问题。
    key_of(写的键) → (规整后的键, None) 或 (None, 写坏了的说明，不带位置)。"""
    reasons, problems = {}, []
    for line_number, stripped_line in table_lines(project_root, relative_path) or []:
        location = f'{relative_path}:{line_number}'
        if '#' not in stripped_line:
            problems.append(f'{location} 没写理由：{stripped_line}')
            continue
        key_part, reason = stripped_line.split('#', 1)
        key, key_problem = key_of(key_part.strip())
        reason = reason.strip()
        if key is None:
            problems.append(f'{location} {key_problem}')
            continue
        if len(reason) < minimum_reason_characters:
            problems.append(f'{location} 理由不到 {minimum_reason_characters} 个字：{key}  # {reason}')
            continue
        if key in reasons:
            problems.append(f'{location} 重复登记：{key}')
            continue
        reasons[key] = reason
    return reasons, problems


def kb_directory_paths(project_root):
    """kb 目录登记 → [相对项目根的目录]，没登记是空列表。判法同 lib.sh 的 kb_directories：理由不许空、目录要存在。"""
    registered_directories = []
    for line_number, stripped_line in table_lines(project_root, KB_DIRECTORIES_RELATIVE_PATH) or []:
        location = f'{KB_DIRECTORIES_RELATIVE_PATH}:{line_number}'
        directory, separator, reason = stripped_line.partition('#')
        directory = directory.strip().rstrip('/')
        if not separator or not reason.strip() or not directory:
            raise RegistryProblem(f'{location} 没写理由，或路径是空的：{stripped_line}',
                                  '一行一条： <相对项目根的路径>  # 为什么（理由不许省）。')
        if not os.path.isdir(os.path.join(str(project_root), directory)):
            raise RegistryProblem(f'{location} 登记的目录不存在：{directory}',
                                  f'改对路径（相对项目根 {project_root}），或删掉这一行。')
        registered_directories.append(directory)
    return registered_directories
