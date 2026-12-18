#!/usr/bin/env python3
# admission: always 是纯函数式的文本转换，没有可缓存的输入
# run-condition: none 只读标准输入、写标准输出，没有环境要求
"""从一份 kb 文档的文本里抽「历史条目的位置钥匙」，给 history-ordinal.sh 判撞号用。

读标准输入（一份 .md 文件的整份内容），每条**带编号**的历史条目产一行到标准输出，
四段用 \\x1f 隔开：最近的「## 」标题、最近的「### 日期」标题、点名词（或去掉编号后的整句）、
「（其 <序号>）」编号本身。没有编号的条目不产行——这份脚本只管编号撞不撞，不管别的。

三种输入形态都认：
  - 新形态：`### 2026-09-28` 单独一行，下面挂 `#### 已定项 7（其一）：……` 这样的子标题；
  - 列表项形态：`### 2026-09-28` 下面一行一条 `- 已定项 7（其一）：……`（顶格的列表项，编号前面只许是点名词，后面紧跟冒号）；
  - 旧形态（还没搬迁的文件）：日期与编号融合在同一行，`### 2026-09-28（其一）：……`。
围栏（``` 与 ~~~）里的是举例，不产键。
"""
import os
import re
import sys
# 开跑之前先判准入与运行条件（rules/preflight-discipline.md）；不写 __pycache__
sys.dont_write_bytecode = True
sys.path.insert(0, os.path.dirname(os.path.realpath(__file__)))
from preflight import preflight  # noqa: E402

SECTION_HEADING = re.compile(r'^## (.*)')
DATE_HEADING = re.compile(r'^### (20\d\d-\d\d-\d\d)(.*)$')
ENTRY_HEADING = re.compile(r'^#### (.*)$')
ORDINAL = re.compile(r'（其[^）]*）')
# 点名词：已定项 <数字> / 未定项 <数字> / E<数字>（后面跟左括号，避免把普通单词里的 E 加数字也认成点名词）。
# 在挖掉编号之前的整句上找：「E12（其二）：丙」的左括号就是编号自己的，挖掉之后 E12 后面没有括号，会退成整句当钥匙。
MENTION = re.compile(r'已定项\s*\d+|未定项\s*\d+|(?<![A-Za-z0-9])E\d+(?=（)')
# 列表项形态的条目：顶格列表项，编号前面只许是点名词（可带简称括注），编号后面紧跟冒号；正文里提到别的条目（「- 见 2026-09-17（其四）」）不算
LIST_ENTRY = re.compile(r'^[-*+]\s+(?:\*\*)?((?:(?:已定项|未定项)\s*\d+|E\d+(?:（[^（）]*）)?)?\s*（其[^）]*）)(?:\*\*)?\s*[：:]')
FENCE = re.compile(r'^[ \t]*(```|~~~)')


def ordinal_of(text):
    """旧融合写法（日期后面直接跟内容）的键：只认「（其 <序号>）」本身，标题文字不算进键——
    旧约定里编号是按整个日期编的，不按标题文字分组，见文件头。"""
    match = ORDINAL.search(text)
    return match.group(0) if match else ''


def stem_and_ordinal(text):
    """新嵌套写法（#### 子标题）的键：编号 +（点名词，没有就用去掉编号后的整句）。"""
    match = ORDINAL.search(text)
    ordinal = match.group(0) if match else ''
    without_ordinal = (text[:match.start()] + text[match.end():]) if match else text
    mention = MENTION.search(text)
    stem = mention.group(0) if mention else without_ordinal.strip()
    return stem, ordinal


def keys_of(text):
    section_heading = ''
    entry_date = None
    keys = []
    fence_marker = None
    for line in text.splitlines():
        fence_match = FENCE.match(line)
        if fence_match:
            if fence_marker is None:
                fence_marker = fence_match.group(1)
            elif fence_match.group(1) == fence_marker:
                fence_marker = None
            continue
        if fence_marker is not None:
            continue
        section_heading_match = SECTION_HEADING.match(line)
        if section_heading_match:
            section_heading = section_heading_match.group(1).strip()
            entry_date = None
            continue
        date_heading_match = DATE_HEADING.match(line)
        if date_heading_match:
            date, suffix = date_heading_match.group(1), date_heading_match.group(2).strip()
            if suffix:
                # 融合旧写法：日期后面直接跟内容，整段当一条目；键不含标题文字
                ordinal = ordinal_of(suffix)
                if ordinal:
                    keys.append((section_heading, date, '', ordinal))
                entry_date = None
            else:
                entry_date = date
            continue
        entry_heading_match = ENTRY_HEADING.match(line)
        list_entry_match = LIST_ENTRY.match(line)
        entry_text = entry_heading_match.group(1).strip() if entry_heading_match else (list_entry_match.group(1) if list_entry_match else None)
        if entry_text is not None and entry_date is not None:
            stem, ordinal = stem_and_ordinal(entry_text)
            if ordinal:
                keys.append((section_heading, entry_date, stem, ordinal))
    return keys


def main():
    text = sys.stdin.read()
    for key in keys_of(text):
        sys.stdout.write('\x1f'.join(key) + '\n')


if __name__ == '__main__':
    preflight(__file__)
    main()
