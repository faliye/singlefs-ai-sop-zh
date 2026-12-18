#!/usr/bin/env python3
"""shell 的 heredoc 怎么认：几道要「去掉 heredoc 正文再判」的门禁与钩子共用这一份。

  heredoc_operators(line) → 这一行里开 heredoc 的那几处（re.Match，按先后排），列号对得上原行。
    group(1) 是 `-`（`<<-` 允许收尾行前面带制表符）或空，group(2) 是定界符外面的引号，group(3) 是定界符。
    认法：`<<` 或 `<<-` 接定界符，定界符可以带引号；`<<<` 是字符串，不是 heredoc；
    算术 `$(( 1 << WIDTH ))`、`(( mask <<= 2 ))` 里的 `<<` 是左移：找之前先把 ((…)) 里的内容抹成空格。
  closing_line_index(lines, start_index, delimiter) → 从 start_index 起，第一行去掉首尾空白之后等于定界符的下标；没有是 None。
    判一条命令的调用方拿它认「找不到收尾行的不当 heredoc」：当了的话后面各行全当正文，那几行就一处都判不到。

调用方：duplicate-definitions.py、code-length.py、gate-overlap.py、handback-scratch.py、pattern-process.py。
收尾行怎么比（逐字相同、去掉前导制表符、去掉首尾空白）各调用方按自己判的对象定，不在这里统一。
不单独跑，由别的脚本按路径载入（preflight.py 的 load_package_module），函数照原名调。
"""
import re
import sys

# 不写 __pycache__：避免门禁跑的过程中生成未跟踪文件
sys.dont_write_bytecode = True

HEREDOC_OPERATOR = re.compile(r"(?<!<)<<(?!<)(-?)[ \t]*(['\"]?)([A-Za-z_][A-Za-z0-9_]*)\2")
ARITHMETIC_SPAN = re.compile(r"\(\((?:[^()]|\([^()]*\))*\)\)")


def heredoc_operators(line):
    """这一行里开 heredoc 的那几处；算术 ((…)) 里的左移不算。"""
    line_without_arithmetic = ARITHMETIC_SPAN.sub(lambda span: " " * len(span.group()), line)
    return list(HEREDOC_OPERATOR.finditer(line_without_arithmetic))


def closing_line_index(lines, start_index, delimiter):
    """从 start_index 起第一行去掉首尾空白之后等于 delimiter 的下标；没有是 None。"""
    return next((index for index in range(start_index, len(lines)) if lines[index].strip() == delimiter), None)
