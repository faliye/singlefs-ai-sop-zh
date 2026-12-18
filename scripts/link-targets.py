#!/usr/bin/env python3
# gate-similar: doc-lint.sh 它按词表与形态判文档里的字句，不解析 ](相对路径) 链接，也不数「第 <数字> 节」指到哪；这一道在盘上解析链接目标、数目标文档的节
# admission: always 判的是此刻全仓的文本，几秒跑完；每一轮门禁都现判，上一轮的结论不替这一轮作保
# run-condition: none 只读仓里的 markdown，不碰别的环境
"""文档里的相对链接与「第 <数字> 节」指向，指不指得到。

两类都会静默失效：
  相对链接：`[链接文字](../../CLAUDE.md)` —— 路径少一层就指到不存在的地方，或恰好指到另一个同名文件；
  节序号：「见 <文件名>.md 第三节」 —— 目标文档加一节、删一节，序号就指向别的东西了。

枚举文件用 os.walk，不用 glob('**/*.md')：后者默认不匹配点开头的目录，`.claude/` 下的文档全漏掉、照样报绿
（实测：报「0 处指不到」时正有一条坏链接）。

链接认三种写法：行内 `[文字](目标)`，目标可以带标题（`(目标 "标题")`）或包在尖括号里（`(<带 空格.md>)`）；
引用式 `[文字][名]` 判它的定义行 `[名]: 目标`。目标里的 %20 这类转义先解码再找文件。
节序号认链接之后的「第 <数字> 节」，也认不是链接的「<文件名>.md 第 <数字> 节」（数字两边可以有空格，中文数字到九十九）；
文件名与节号之间隔着冒号或引号的不算：`<文件名>.md:<行号>` 指的是行，「」里照抄的原句中的节号指的是原句里那份文档；
不是链接的那种，文件名先按这份文档所在的目录找、再按项目根找；两处都没有的多半说的是仓外的文件（子 agent 的报告这类），不判，逐条列出来。
一份文档都没扫到时退 77（本阶段无对象可判）。
认不出的：引用式链接没有定义行的（渲染出来就是原文，不算链接）、HTML 的 <a href>。
"""
import os, re, sys
from urllib.parse import unquote
# 开跑之前先判准入与运行条件（rules/preflight-discipline.md）；不写 __pycache__：门禁跑到一半冒出一个未跟踪的目录，「工作区跑的过程中没变」就对不上
sys.dont_write_bytecode = True
sys.path.insert(0, os.path.dirname(os.path.realpath(__file__)))
from preflight import load_package_module, preflight, project_gate_directory  # noqa: E402
preflight(__file__)

SKIPPED_DIRECTORY_NAMES = {'.git', 'node_modules'}
# 编译目录（cargo 的 target/ 这类）认目录里的 CACHEDIR.TAG，不按名字认：项目里叫 target 的普通目录照扫（同 doc-lint.sh）。
CACHE_DIRECTORY_TAG = 'CACHEDIR.TAG'
# `gate.d/fixtures/` 里的红样本故意放着坏链接；样本在临时目录里以那里为根判，本仓跳过它不影响自证。


PACKAGE_FAMILY = load_package_module('package_family', 'package-family.py')
EVIDENCE_EXCLUDE = load_package_module('evidence_exclude', 'evidence-exclude.py')

# 装进项目的 SOP 副本不判：副本里的 templates/ 是给别的项目用的模板，相对路径按「拷到项目根之后」写，
# 在副本里当然指不到；副本也不许在项目里就地改（改共享规则只能改上游）。templates/ 在 SOP 仓自己里也跳过，理由相同。
# gate.sh 已经 cd 到项目根，project_gate_directory('.') 读的是这个项目登记的门禁目录（没登记就是默认值 .claude/gate.d）。
SKIPPED_PATH_PREFIXES = (PACKAGE_FAMILY.installed_package_directory(), project_gate_directory('.') + '/fixtures/',
                         'scripts/fixtures/', 'templates/') + EVIDENCE_EXCLUDE.frozen_evidence_prefixes('.')
CHINESE_DIGIT_VALUES = {'一': 1, '二': 2, '三': 3, '四': 4, '五': 5, '六': 6, '七': 7, '八': 8, '九': 9}

def section_number_value(text):
    """「3」「十一」「二十」「九十九」→ 数；认不出的返回 0（判成指不到，不当成指得到）。"""
    if text.isdigit():
        return int(text)
    tens_text, separator, ones_text = text.partition('十')
    if not separator:
        return CHINESE_DIGIT_VALUES.get(text, 0)
    tens = CHINESE_DIGIT_VALUES.get(tens_text, 0) if tens_text else 1
    ones = CHINESE_DIGIT_VALUES.get(ones_text, 0) if ones_text else 0
    if not tens or (ones_text and not ones):
        return 0
    return tens * 10 + ones

# 行内链接：目标是尖括号包着的（可以带空格），或者不带空白的一段；后面可以跟一个带引号或括号的标题
INLINE_LINK = re.compile(r'\[([^\]]*)\]\(\s*(<[^>\n]*>|[^)\s]+)(?:\s+(?:"[^"\n]*"|\'[^\'\n]*\'|\([^)\n]*\)))?\s*\)')
# 引用式链接的定义行：`[名]: 目标`，目标同样可以包在尖括号里
REFERENCE_DEFINITION = re.compile(r'^ {0,3}\[([^\]]+)\]:[ \t]*(<[^>\n]*>|\S+)', re.M)
SECTION_NUMBER = r'第\s*([一二三四五六七八九十0-9]+)\s*节'
# 文件名与节号之间的间隔：不跨句读，不跨冒号（`<文件名>.md:<行号>` 指的是行，后面的节号属于别的东西），不跨引号（「」里是照抄的原句，节号指的是原句里的那份文档）
SECTION_GAP = r'[^，。；、\n:：「」『』“”"]{0,8}?'
# 不是链接的「<文件名>.md 第 <数字> 节」：文件名前面不是 ]( 、/ 或别的文件名字符（链接与路径的一段另有一条认）
BARE_SECTION_REFERENCE = re.compile(r'(?<![\w./\-(])([\w\-.\u4e00-\u9fff]+(?:/[\w\-.\u4e00-\u9fff]+)*\.md)(?![\w)])' + SECTION_GAP + SECTION_NUMBER)

def link_target_path(raw_target):
    """链接目标 → 去掉尖括号与 #锚点、解码 %20 之后的路径；外部链接与纯锚点返回 None。"""
    target = raw_target[1:-1] if raw_target.startswith('<') and raw_target.endswith('>') else raw_target
    if target.startswith(('http://', 'https://', 'mailto:', '#')):
        return None
    target_path = unquote(target.partition('#')[0])
    return target_path or None

def markdown_files(root='.'):
    for directory_path, subdirectory_names, file_names in os.walk(root):
        subdirectory_names[:] = [subdirectory_name for subdirectory_name in subdirectory_names if subdirectory_name not in SKIPPED_DIRECTORY_NAMES
                                  and not os.path.exists(os.path.join(directory_path, subdirectory_name, CACHE_DIRECTORY_TAG))]
        for file_name in file_names:
            if file_name.endswith('.md'):
                yield os.path.normpath(os.path.join(directory_path, file_name))

def mask_code_spans(text):
    """把代码块（``` 与 ~~~ 两种围栏）与行内代码涂成同长的空格，行号不变。

    反引号里的东西不是链接：`[本该](决策|实验)` 是一条正则，不涂就会报成坏链接（实测撞过，报的是 doc-lint 自己的规则串）。
    """
    def blank_out(code_match):
        return re.sub(r'[^\n]', ' ', code_match.group(0))
    text = re.sub(r'(```|~~~).*?\1', blank_out, text, flags=re.S)
    text = re.sub(r'`[^`\n]*`', blank_out, text)
    return text


def section_headings(path):
    """→ 这份文档的 ## 节标题；读不了（不存在、没权限、不是 UTF-8）返回 None，别让「读不出」装成「没有这一节」。"""
    try:
        return re.findall(r'^## (.+)$', open(path, encoding='utf-8').read(), re.M)
    except (OSError, UnicodeDecodeError):
        return None

problems, unresolved_bare_references = [], []
link_count = section_reference_count = file_count = 0
for document_path in sorted(markdown_files()):
    if document_path.startswith(SKIPPED_PATH_PREFIXES):
        continue
    document_directory = os.path.dirname(document_path) or '.'
    # 读不了的文档（坏掉的符号链接、没有读权限、不是 UTF-8）判红：跳过的话它里面的链接一条都没查，而成功那句照报「都到得了」
    try:
        text = open(document_path, encoding='utf-8').read()
    except (OSError, UnicodeDecodeError) as error:
        problems.append(f"{document_path} 读不了，里面的链接一条都没查：{error}")
        continue
    file_count += 1
    text = mask_code_spans(text)
    link_occurrences = [(link_match.start(), f"[{link_match.group(1)[:24]}]", link_match.group(2)) for link_match in INLINE_LINK.finditer(text)]
    link_occurrences += [(definition_match.start(), f"[{definition_match.group(1)[:24]}]:", definition_match.group(2)) for definition_match in REFERENCE_DEFINITION.finditer(text)]
    for link_position, link_label, link_target in sorted(link_occurrences):
        target_path = link_target_path(link_target)
        if target_path is None:
            continue
        link_count += 1
        resolved_target = os.path.normpath(os.path.join(document_directory, target_path))
        if not os.path.exists(resolved_target):
            line_number = text[:link_position].count('\n') + 1
            problems.append(f"{document_path}:{line_number} 链接 {link_label}({link_target}) 指到 {resolved_target}，那里没有东西")
    # 「见 <文件名>.md 第 <数字> 节」：目标文档到底有没有那么多个 `##` 节。链接形式按链接的目录算；不是链接的先按这份文档的目录、再按项目根找
    section_references = []
    for section_match in INLINE_LINK.finditer(text):
        target_path = link_target_path(section_match.group(2))
        following_match = re.match(SECTION_GAP + SECTION_NUMBER, text[section_match.end():])
        if target_path and target_path.endswith('.md') and following_match:
            section_references.append((section_match.start(), section_match.group(2), following_match.group(1), [os.path.normpath(os.path.join(document_directory, target_path))]))
    for section_match in BARE_SECTION_REFERENCE.finditer(text):
        candidates = [os.path.normpath(os.path.join(document_directory, section_match.group(1))), os.path.normpath(section_match.group(1))]
        section_references.append((section_match.start(), section_match.group(1), section_match.group(2), candidates))
    for section_position, section_target, section_number_text, candidates in sorted(section_references):
        section_reference_count += 1
        section_number = section_number_value(section_number_text)
        resolved_target = next((candidate for candidate in candidates if os.path.exists(candidate)), candidates[0])
        if not os.path.exists(resolved_target):
            line_number = text[:section_position].count('\n') + 1
            if len(candidates) == 1:
                problems.append(f"{document_path}:{line_number} 指「{section_target} 第{section_number_text}节」，而 {resolved_target} 没有这份文档")
            else:
                unresolved_bare_references.append(f"{document_path}:{line_number}「{section_target} 第{section_number_text}节」")
            continue
        headings = section_headings(resolved_target)
        if headings is None:
            line_number = text[:section_position].count('\n') + 1
            problems.append(f"{document_path}:{line_number} 指「{section_target} 第{section_number_text}节」，而那个文档读不出来（不存在、读不了或不是 UTF-8），数不了它有几节")
        elif not (0 < section_number <= len(headings)):
            line_number = text[:section_position].count('\n') + 1
            problems.append(f"{document_path}:{line_number} 指「{section_target} 第{section_number_text}节」，而那个文档只有 {len(headings)} 个 ## 节")

if problems:
    print(f"  ✗ 文档指向失效 {len(problems)} 处")
    for problem in problems[:40]:
        print("    ", problem)
    print("     → 相对路径按**该文件所在目录**算，不是按仓库根算；「第 <数字> 节」改成指小节标题。"
          "读不了的那几份：修好权限或编码（要 UTF-8），坏掉的符号链接删掉或指回去。")
    sys.exit(1)
if file_count == 0:
    print("  ! 当前目录下一份要判的 .md 都没有，本阶段无对象可判（这不是通过）")
    sys.exit(77)
for unresolved_bare_reference in unresolved_bare_references[:20]:
    print(f"  ! 不是链接、按文档目录与项目根都找不到那份文档，没判：{unresolved_bare_reference}")
if len(unresolved_bare_references) > 20:
    print(f"  ! 另有 {len(unresolved_bare_references) - 20} 处同样没判")
print(f"  ✓ 文档指向都到得了（{file_count} 份文档、{link_count} 条相对链接、{section_reference_count} 处「第 <数字> 节」指向，"
      f"其中不是链接、找不到文档没判的 {len(unresolved_bare_references)} 处）")  # gate-lint:skip-listed 没判的那几处在上面逐条打出，多的报条数
