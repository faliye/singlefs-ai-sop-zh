#!/usr/bin/env python3
# gate-similar: root-entries.py 同样是给 Claude Code 钩子做判定的 python，但判写文件与 Bash 在项目根下建了什么；这一道判派发提示与转述里的借用句，对象与判法都不同
# gate-similar: code-name-lint.py 它判进仓的 .md 新行里有没有拿代号指东西；这一道判的是还没进仓的派发提示与跨会话消息，输入是钩子的 JSON，不是 diff
# gate-similar: pattern-process-guard.sh 同挂 PreToolUse，但它判 Bash 命令里按模式找进程的写法，工具与对象都不同
# admission: always Claude Code 在每一次派子 agent、给别的会话发消息之前调它，每一次都要现判
# run-condition: none 只读钩子从标准输入给的 JSON、只用 python 标准库，不碰文件与网络
"""派给子 agent 的提示、发给别的会话的消息里，借用别处口径的句子要带出处：同一句里有 `路径:行号`，或者原文引用；
转述别人结论的句子也要带出处；整份要用本包的语言写。

「与 X 同口径」「照 X 那一份」「同 X」这类话，是写的人凭印象把 X 的做法转述给对方；X 实际怎么做的，对方看不到，
转述错了对方就照着错的做（rules/communication-discipline.md「转述别处的做法，带出处或原文」）。
「子 agent 查出」「(xx) 说」这类转述，对方分不清是核过的结论还是别人的推论（同一篇「转述别人的结论，带出处」）。

用法：
    borrowed-convention.py --hook       # 从标准输入读 Claude Code PreToolUse 钩子的 JSON（Agent / Task 的 prompt、SendMessage 的 message）
    borrowed-convention.py --selftest   # 自证：内嵌红绿样本逐个判；再逐个打开弄坏开关另起子进程跑自证，每一个都必须红在开关表点名的样本上

判据：按「。」「；」「！」「？」与换行切成句子（「」『』“” 与反引号里的标点不切，换行照切）；一句里有借用说法（BORROW_PHRASES），而同一句里既没有 `路径:行号`
  （或路径、「同文件」加「第 N 行」）、
  也没有原文引用（「」里至少 MINIMUM_QUOTE_CHARACTERS 个字，"" 里至少 MINIMUM_QUOTE_CHARACTERS + 2 个字、而且不是一个词或一条路径，
  或这一句以冒号收尾、下一行是 `>` 起头的引用行或围栏），也没有「路径 + 反引号里的函数名或标题」⇒ 拒绝。
  借用句自己以 `>` 起头不算带了引用：引用行要在它之后。
  一行以逗号或顿号收尾时，这一句接到下一行：出处写在折下去的那一行里也算同一句。
  围栏（```）里的不判；「」『』“” 与反引号里举的说法不判（「同 `X`」里的反引号照认）。
  转述：一句里有转述说法（RELAY_PHRASES：「它说」「子 agent 查出」「(xx) 说」这类），同一句里没有上面三样出处、也没有一条路径（报告文件）⇒ 拒绝；
    转述的是用户的话（「用户说」「用户要」），同一句里要有「」或引号里至少 MINIMUM_QUOTE_CHARACTERS 个字的原话，或以 `>` 起头的引用行 ⇒ 不然拒绝。
  语言：整份文字用 package-family.py 的 other_language_lines 逐行判，有不是本包的语言写的行 ⇒ 拒绝（rules/communication-discipline.md「回复与消息用本包的语言」）。
退出码：拒绝 2（Claude Code 不派这一次，把 stderr 交给 agent）；放行 0；判不了 1（Claude Code 照常执行，stderr 留一行原因）。

够不着的（不判，不等于通过）：借用说法不在 BORROW_PHRASES 里的（「跟那边一样」「老规矩」）；带了出处、但出处指错了或原文抄错了的；
  派发之外的转述（写进文件、提交说明）；对方读没读那个出处；转述说法不在 RELAY_PHRASES 里的（「据说」「听 (xx) 讲」、
  以项目自己的角色名当主语的）；
  转述的原话改没改样；语言阈值以下的短句。

BORROWED_CONVENTION_BREAK=<开关名> 打开一个弄坏开关（自证专用，钩子里不许设），开关表见 BREAK_SWITCHES。
"""
from __future__ import annotations

import json
import os
import re
import subprocess
import sys

sys.dont_write_bytecode = True
sys.path.insert(0, os.path.dirname(os.path.realpath(__file__)))
from preflight import load_package_module, preflight  # noqa: E402
BREAK_SWITCH_SELFTEST = load_package_module("break_switch_selftest", "break-switch-selftest.py")
PACKAGE_FAMILY = load_package_module("package_family", "package-family.py")

EXIT_PASS = 0
EXIT_NOT_JUDGED = 1
EXIT_BLOCKED = 2
MINIMUM_QUOTE_CHARACTERS = 6
JUDGED_TEXT_FIELDS = {"Agent": "prompt", "Task": "prompt", "SendMessage": "message"}
BREAK_ENVIRONMENT_VARIABLE = "BORROWED_CONVENTION_BREAK"
# 弄坏开关 → 打开后自证必须红在哪个样本上
BREAK_SWITCHES = {
    "line-reference-ignored": "带路径与行号放行",
    "quote-ignored": "带原文引用放行",
    "fences-read": "围栏里的借用句放行",
    "whole-text-evidence": "出处在别的句子里照样拒",
    "relay-ignored": "转述别人的结论没带出处",
    "user-quote-ignored": "转述用户的话带原话放行",
    "language-ignored": "派发提示用了别的语言",
    "split-inside-quotes": "引文里的句号不切句",
    "quoted-examples-read": "「」与反引号里举的说法不判",
    "own-quote-line-counts": "借用句自己以引用行起头照拒",
    "single-token-quote-counts": "ASCII 引号里只有一个词不算原文",
    "fence-after-colon-ignored": "冒号后面紧跟围栏放行",
    "continuation-ignored": "一句折成两行、出处在第二行放行",
}

BORROW_PHRASES = re.compile(
    r"同一?口径|口径(?:相同|一致|一样)(?![不吗否])"
    r"|照(?:着)?(?!你|自己|现在|原样)[^。；！？\n]{1,40}?(?:那一份|那份|那一套|那套|那一版|那版|的做法|的写法|的取法|的算法)"
    r"|(?:与|和|跟)[^。；！？\n]{1,40}?(?:同一个做法|同样的做法|一样的做法|同一种写法|一样的写法)"
    r"|(?<![相共不如等大连一合协赞认])同\s*`[^`]{1,60}`"
)
# 转述别人的结论：主语是别的 agent 或别的会话（会话编号照 communication-discipline.md「会话标题开头写编号」的 `(编号)` 写法），
#   动词是说、报、查出、认为这一类。项目自己给 agent 起的角色名不在这里，转述时写成「子 agent」或会话编号
RELAY_SUBJECT = r"(?:它|他|她|对方|那边|子\s*agent|subagent|\([0-9a-z]{2,4}\)|（[0-9a-z]{2,4}）)"
# 动词后面接着这些字的不是在转述结论：「它报错」「它说明了」「它判断不了」「对方确认之前」「报告写进 …」（报告是名词）
RELAY_VERB_NOT_RELAYING = r"(?!错|明|不了|不出|之前|写|里|中|放|存|路径|文件)"
RELAY_PHRASES = re.compile(RELAY_SUBJECT + r"\s*(?:那边|刚才|已经|也)?(?:说|讲|报告|报(?!告)|查出|查到|认为|判断|推断|确认|回复说|交回说|的结论是)" + RELAY_VERB_NOT_RELAYING)
# 「等用户说「提交」再抬」这类说以后的条件的不认；「用户要有」「用户要是」「用户说明文档」不是转述
USER_RELAY_PHRASES = re.compile(r"(?<![等待])用户(?:刚才|已经|也|明确)?(?:说|讲|要求|要|让|定了|原话)(?![有是明])")
LINE_REFERENCE = re.compile(r"[\w.@/-]+\.[A-Za-z0-9]+:[0-9]+|[\w.@-]*/[\w.@/-]+:[0-9]+")
# ASCII 双引号里是一个词或一条路径（"abcdefgh"）的不算原文
QUOTED_ORIGINAL = re.compile(rf"「[^」]{{{MINIMUM_QUOTE_CHARACTERS},}}」|\"(?![A-Za-z0-9_.@/:-]+\")[^\"]{{{MINIMUM_QUOTE_CHARACTERS + 2},}}\"|“[^”]{{{MINIMUM_QUOTE_CHARACTERS},}}”")
SINGLE_TOKEN_QUOTED_ORIGINAL = re.compile(rf"「[^」]{{{MINIMUM_QUOTE_CHARACTERS},}}」|\"[^\"]{{{MINIMUM_QUOTE_CHARACTERS + 2},}}\"|“[^”]{{{MINIMUM_QUOTE_CHARACTERS},}}”")
BLOCK_QUOTE_LINE = re.compile(r"^\s*>")
CHINESE_LINE_NUMBER = re.compile(r"第\s*[0-9]+(?:\s*[–—-]\s*[0-9]+)?\s*行")
SAME_FILE = re.compile(r"同(?:一个?)?文件")
FILE_PATH = re.compile(r"[\w.@-]*/[\w.@/-]+\.[A-Za-z0-9]+|[\w.@-]+\.(?:py|sh|rs|md|toml|json|yaml|yml|tsv)\b")
BACKTICK_ANCHOR = re.compile(r"`[A-Za-z_][\w.:]*(?:\(\))?`|「[^」]{2,}」")
SENTENCE_SPLIT = re.compile(r"(?<=[。；！？\n])")
SENTENCE_ENDINGS = "。；！？"
OPENING_QUOTES = {"「": "」", "『": "』", "“": "”"}
FENCE_LINE = re.compile(r"^\s*(```|~~~)")
# 围栏整段在判的文字里换成这一行：保住「冒号收尾、下一行是围栏」这个位置，围栏里的字不判
FENCE_PLACEHOLDER = "\x00围栏"
# 以这些字收尾的一行，这一句还没说完，接到下一行
CONTINUED_LINE_ENDINGS = ("，", ",", "、")

LISTED_LANGUAGE_LINES = 8
RELAY_REMEDY = (
    "这一句在转述别人的结论（子 agent、别的会话）或用户的话，对方分不清它是核过的事实还是别人的推论。"
    "改法：转述别人的结论，同一句写出它出自哪（报告的路径、`路径:行号`），或把原句用「」引进来，没核过的标明「它推的，我没核」；"
    "转述用户的话，用「」逐字引原话，不改写（rules/communication-discipline.md「转述别人的结论，带出处」）。"
)
REMEDY = (
    "这一句说「照别处的做法办」，却没给出别处到底怎么做：对方看到的只是你的转述，转述错了它就照错的做。"
    "改法（任选一样，写在同一句里）：写出 `路径:行号` 让它自己去读；或把那一处的原文用「」引进来；"
    "或写出路径加反引号里的函数名、或「」里的标题。拿不准原文是什么，先自己读一遍再派"
    "（rules/communication-discipline.md「转述别处的做法，带出处或原文」）。"
)


def break_switch() -> str:
    return os.environ.get(BREAK_ENVIRONMENT_VARIABLE, "")


def split_sentences(text: str) -> list:
    """按 SENTENCE_ENDINGS 与换行切句；「」『』“” 与反引号里的句末标点不切，换行照切、并把没闭合的引号清掉。"""
    if break_switch() == "split-inside-quotes":
        return SENTENCE_SPLIT.split(text)
    sentences = []
    current_characters = []
    closing_quotes = []
    inside_backtick = False
    for character in text:
        current_characters.append(character)
        if character == "\n":
            sentences.append("".join(current_characters))
            current_characters, closing_quotes, inside_backtick = [], [], False
        elif inside_backtick:
            inside_backtick = character != "`"
        elif character == "`":
            inside_backtick = True
        elif character in OPENING_QUOTES:
            closing_quotes.append(OPENING_QUOTES[character])
        elif closing_quotes and character == closing_quotes[-1]:
            closing_quotes.pop()
        elif not closing_quotes and character in SENTENCE_ENDINGS:
            sentences.append("".join(current_characters))
            current_characters = []
    sentences.append("".join(current_characters))
    return sentences


def phrase_text(sentence: str) -> str:
    """判借用说法与转述说法用的文字：「」『』“” 与反引号里的字换成占位，引号与反引号本身留着。
    「同一口径」这类说法写在引号里是在举例；「同 `X`」里的反引号还在，照判。"""
    if break_switch() == "quoted-examples-read":
        return sentence
    kept_characters = []
    closing_quotes = []
    inside_backtick = False
    for character in sentence:
        if inside_backtick:
            inside_backtick = character != "`"
            kept_characters.append(character if not inside_backtick else "x")
        elif closing_quotes:
            if character == closing_quotes[-1]:
                closing_quotes.pop()
            elif character in OPENING_QUOTES:
                closing_quotes.append(OPENING_QUOTES[character])
            kept_characters.append(character if not closing_quotes else "…")
        elif character == "`":
            inside_backtick = True
            kept_characters.append(character)
        else:
            if character in OPENING_QUOTES:
                closing_quotes.append(OPENING_QUOTES[character])
            kept_characters.append(character)
    return "".join(kept_characters)


def quoted_original(text: str) -> bool:
    pattern = SINGLE_TOKEN_QUOTED_ORIGINAL if break_switch() == "single-token-quote-counts" else QUOTED_ORIGINAL
    if pattern.search(text):
        return True
    # 借用句自己以 `>` 起头不算：引用行要在它之后（quoted_next_line）
    return break_switch() == "own-quote-line-counts" and bool(BLOCK_QUOTE_LINE.search(text))


def quoted_next_line(sentence: str, following_sentence: str) -> bool:
    """这一句以冒号收尾，下一行是 `>` 起头的引用行，或者是围栏。"""
    if not sentence.rstrip().endswith(("：", ":")):
        return False
    if BLOCK_QUOTE_LINE.match(following_sentence):
        return True
    return following_sentence.startswith(FENCE_PLACEHOLDER) and break_switch() != "fence-after-colon-ignored"


def continued_sentence(sentences: list, index: int):
    """(这一句连同折下去的几行, 之后的那一句)：一行以 CONTINUED_LINE_ENDINGS 收尾时，这一句接到下一行。"""
    sentence = sentences[index]
    while break_switch() != "continuation-ignored" and sentence.endswith("\n") and sentence.rstrip().endswith(CONTINUED_LINE_ENDINGS) \
            and index + 1 < len(sentences):
        index += 1
        sentence += sentences[index]
    return sentence, sentences[index + 1] if index + 1 < len(sentences) else ""


def has_evidence(sentence: str, whole_text: str) -> bool:
    judged_text = whole_text if break_switch() == "whole-text-evidence" else sentence
    if break_switch() != "line-reference-ignored" and LINE_REFERENCE.search(judged_text):
        return True
    if break_switch() != "line-reference-ignored" and CHINESE_LINE_NUMBER.search(judged_text) \
            and (FILE_PATH.search(judged_text) or SAME_FILE.search(judged_text)):
        return True
    if break_switch() != "quote-ignored" and quoted_original(judged_text):
        return True
    return bool(FILE_PATH.search(judged_text) and BACKTICK_ANCHOR.search(judged_text))


def unsupported_relay_sentences(text: str) -> list:
    """转述别人的结论、同一句没出处的；转述用户的话、同一句没引原话的。"""
    if break_switch() == "relay-ignored":
        return []
    judged_text = unfenced_text(text)
    sentences = split_sentences(judged_text)
    unsupported = []
    for sentence_index in range(len(sentences)):
        sentence, following_sentence = continued_sentence(sentences, sentence_index)
        phrase_sentence = phrase_text(sentences[sentence_index])
        has_quote = quoted_original(sentence) or quoted_next_line(sentence, following_sentence)
        if USER_RELAY_PHRASES.search(phrase_sentence):
            if not (has_quote and break_switch() != "user-quote-ignored"):
                unsupported.append(sentence.strip())
            continue
        if RELAY_PHRASES.search(phrase_sentence) and not (has_quote or has_evidence(sentence, judged_text) or FILE_PATH.search(sentence)):
            unsupported.append(sentence.strip())
    return unsupported


def other_language_lines(text: str, language=None) -> list:
    if break_switch() == "language-ignored":
        return []
    return PACKAGE_FAMILY.other_language_lines(text, language)


def unfenced_text(text: str) -> str:
    if break_switch() == "fences-read":
        return text
    kept_lines = []
    inside_fence = False
    for line_text in text.split("\n"):
        if FENCE_LINE.match(line_text):
            inside_fence = not inside_fence
            if inside_fence:
                kept_lines.append(FENCE_PLACEHOLDER)
            continue
        if not inside_fence:
            kept_lines.append(line_text)
    return "\n".join(kept_lines)


def unsupported_borrow_sentences(text: str) -> list:
    judged_text = unfenced_text(text)
    sentences = split_sentences(judged_text)
    unsupported = []
    for sentence_index in range(len(sentences)):
        if not BORROW_PHRASES.search(phrase_text(sentences[sentence_index])):
            continue
        sentence, following_sentence = continued_sentence(sentences, sentence_index)
        if has_evidence(sentence, judged_text):
            continue
        # 以冒号收尾、下一行是 `>` 引用行或围栏的，原文就在紧跟着的那一行
        if quoted_next_line(sentence, following_sentence) and break_switch() != "quote-ignored":
            continue
        unsupported.append(sentences[sentence_index].strip())
    return unsupported


def judge_hook(hook_text: str) -> int:
    try:
        hook_input = json.loads(hook_text)
    except ValueError:
        hook_input = None
    if not isinstance(hook_input, dict):
        print("borrowed-convention：钩子输入不是 JSON 对象，这一次没判", file=sys.stderr)
        return EXIT_NOT_JUDGED
    tool_name = hook_input.get("tool_name", "")
    field_name = JUDGED_TEXT_FIELDS.get(tool_name)
    tool_input = hook_input.get("tool_input")
    if field_name is None or not isinstance(tool_input, dict):
        return EXIT_PASS
    judged_text = tool_input.get(field_name)
    if not isinstance(judged_text, str):
        return EXIT_PASS
    unsupported = unsupported_borrow_sentences(judged_text)
    unsupported_relays = unsupported_relay_sentences(judged_text)
    foreign_lines = other_language_lines(judged_text)
    if not (unsupported or unsupported_relays or foreign_lines):
        return EXIT_PASS
    if unsupported:
        print(f"✗ {tool_name} 的 {field_name} 里有 {len(unsupported)} 句借用别处的做法，同一句里没有出处或原文：", file=sys.stderr)
        for sentence in unsupported:
            print(f"    {sentence[:160]}", file=sys.stderr)   # gate-lint:detail
        print(f"  → 怎么办：{REMEDY}", file=sys.stderr)
    if unsupported_relays:
        print(f"✗ {tool_name} 的 {field_name} 里有 {len(unsupported_relays)} 句转述别人的结论或用户的话，同一句里没有出处或原话：", file=sys.stderr)
        for sentence in unsupported_relays:
            print(f"    {sentence[:160]}", file=sys.stderr)   # gate-lint:detail
        print(f"  → 怎么办：{RELAY_REMEDY}", file=sys.stderr)
    if foreign_lines:
        language = PACKAGE_FAMILY.language_name()
        print(f"✗ {tool_name} 的 {field_name} 里有 {len(foreign_lines)} 行不是{language}写的：", file=sys.stderr)
        for foreign_line in foreign_lines[:LISTED_LANGUAGE_LINES]:
            print(f"    {foreign_line[:120]}", file=sys.stderr)   # gate-lint:detail
        if len(foreign_lines) > LISTED_LANGUAGE_LINES:
            print(f"    余下 {len(foreign_lines) - LISTED_LANGUAGE_LINES} 行不列", file=sys.stderr)   # gate-lint:detail
        print(f"  → 怎么办：整份改用{language}写，照抄的外文原文放进反引号、「」或围栏里（rules/communication-discipline.md「回复与消息用本包的语言」）。", file=sys.stderr)
    return EXIT_BLOCKED


# 样本：(样本名, 文本, 期望拒绝的句数)
SELFTEST_CASES = (
    ("凭印象说同口径", "取名照 crates-mutation-rows 那一份同一口径：取限定名。", 1),
    ("与某处一样的做法", "超时的算法与门禁库一样的做法，不用另想。", 1),
    ("同反引号里的名字", "键的拼法同 `qualified_name`，直接用。", 1),
    ("带路径与行号放行", "取名照 scripts/mutation/rows.py:3241 那一份同一口径。", 0),
    ("带原文引用放行", "照门禁库那一份办：「限定名取到 crate 为止，不带模块路径」。", 0),
    ("带路径与函数名放行", "照 scripts/mutation/rows.py 里 `qualified_name()` 的写法取。", 0),
    ("引用行放行", "照规则那一份的写法：\n> 名字自己站得住，不靠模块路径补全\n", 0),
    ("围栏里的借用句放行", "```\n照旧版那一份同一口径\n```\n其余照常。", 0),
    ("出处在别的句子里照样拒", "先读 scripts/mutation/rows.py:3241。取名与那边同一口径。", 1),
    ("同文件加行号放行", "照同文件 `base-fingerprint` 第 1418–1419 行的写法补出路。", 0),
    ("没有借用说法放行", "把 scripts/a.py 的超时改成 30 秒，跑完报数。", 0),
    ("要对方去核口径一致不一致放行", "核对两个脚本的口径一致不一致，把不一致的列出来。", 0),
    ("赞同某个选项不是借用放行", "我赞同 `--force` 这个选项留着。", 0),
    ("验收里的两样相比不算借用", "验收：模型与实现逐项相同，改动与现状一致。", 0),
    ("照对方自己的写法不算借用", "交回记进调度记录（照你现在的写法）。", 0),
    ("说了内容也要带出处", "长度 0 的 discard 与后端同一口径——长度 0 不记一步。", 1),
    ("两句各算各的", "取名照门禁库那一份。超时同一口径。", 2),
    ("引文里的句号不切句", "照门禁库那一份办：「限定名取到 crate 为止。不带模块路径」。", 0),
    ("「」与反引号里举的说法不判", "「同一口径」与 `同一口径` 这两种说法都要带出处。", 0),
    ("没闭合的引号到换行为止，下一行照判", "照「门禁库那一份办\n超时同一口径。", 1),
    ("借用句自己以引用行起头照拒", "> 取名与门禁库同一口径。", 1),
    ("借用句之后的引用行放行", "取名与门禁库同一口径：\n> 限定名取到 crate 为止\n", 0),
    ("ASCII 引号里只有一个词不算原文", "取名与门禁库同一口径 \"abcdefgh\"。", 1),
    ("ASCII 引号里的整句原文放行", "取名与门禁库同一口径 \"take the qualified name\"。", 0),
    ("冒号后面紧跟围栏放行", "按照下面的写法补一行：\n```\nhowto \"先跑 --selftest\"\n```\n", 0),
    ("围栏不紧跟在冒号之后照拒", "按照门禁库的写法补一行。\n```\nhowto \"先跑 --selftest\"\n```\n", 1),
    ("一句折成两行、出处在第二行放行", "取名照门禁库那一份办，\n出处是 scripts/mutation/rows.py:3241。", 0),
    ("两行各成一句、出处在第二行照拒", "取名照门禁库那一份办。\n出处是 scripts/mutation/rows.py:3241。", 1),
)


# 样本：(样本名, 文本, 期望拒绝的转述句数, 期望拒绝的外文行数)。语言按 zh 判
SELFTEST_EXTRA_CASES = (
    ("转述别人的结论没带出处", "子 agent 查出缓存目录混了两份，按它删。(5f) 说结论一致就行了。", 2, 0),
    ("转述带报告路径放行", "子 agent 查出缓存目录混了两份，见 reports/cache/result.md 第 3 节。", 0, 0),
    ("转述带原句放行", "它说「记录在压缩时全丢了」，这句我没核。", 0, 0),
    ("转述用户的话没引原话", "用户说结论一致就行了，你照这个做。", 1, 0),
    ("等用户说的条件不算转述", "版本等用户说「提交」时再抬。", 0, 0),
    ("转述用户的话带原话放行", "用户说「结论一致就行了」，你照这个做。", 0, 0),
    ("派发提示用了别的语言", "Re-dispatch the writer with a sourced reference.\n读 scripts/a.py。", 0, 1),
    ("转述用户的话、原话里带句号放行", "这次的任务，用户原话：「严格审核仓库中的技能和脚本。 找到矛盾的地方」。", 0, 0),
    ("「」里举的转述说法不判", "「子 agent 查出」这类说法要带出处。", 0, 0),
    ("中文派发夹英文术语放行", "读 scripts/a.py，跑 cargo clippy，报 `other_language_lines` 的行数。", 0, 0),
    ("它报错、它说明不是转述放行", "脚本跑起来它报错退出，把报错贴回来；读 README，它说明了三种接法。", 0, 0),
    ("它判断不了、对方确认之前不是转述放行", "这个函数它判断不了空串，补一个分支；对方确认之前不要推。", 0, 0),
    ("报告当名词不是转述放行", "子 agent 报告写进草稿目录。", 0, 0),
    ("用户要有、用户要是、用户说明不是转述放行", "每个用户要有自己的目录；如果用户要是没回，先读用户说明文档。", 0, 0),
    ("它报告的结论照判", "它报告缓存目录混了两份。", 1, 0),
    ("转述句自己以引用行起头照判", "> 子 agent 查出缓存目录混了两份。", 1, 0),
    ("转述折成两行、报告路径在第二行放行", "子 agent 查出缓存目录混了两份，\n见 reports/cache/result.md 第 3 节。", 0, 0),
)


def run_extra_cases() -> list:
    misjudged_cases = []
    for case_name, text, expected_relays, expected_foreign in SELFTEST_EXTRA_CASES:
        actual_counts = (len(unsupported_relay_sentences(text)), len(other_language_lines(text, "zh")))
        if actual_counts != (expected_relays, expected_foreign):
            misjudged_cases.append((case_name, (expected_relays, expected_foreign), actual_counts))
    return misjudged_cases


def run_selftest_cases() -> list:
    misjudged_cases = run_extra_cases()
    for case_name, text, expected_count in SELFTEST_CASES:
        actual_count = len(unsupported_borrow_sentences(text))
        if actual_count != expected_count:
            misjudged_cases.append((case_name, expected_count, actual_count))
    return misjudged_cases


# 外文样本按本包的语言挑：三个语言仓拷的是同一份脚本
FOREIGN_SAMPLE = ("这一轮的活都在后台跑，等它们出结局之后再报数，现在先不动它们。" if PACKAGE_FAMILY.package_language() == "en"
                  else "Re-dispatch the writer with a sourced reference, then wait for it.")
HOOK_PATH_COUNT = 7


def run_hook_cases() -> list:
    """整条钩子路径：JSON 进、退出码出。"""
    hook_cases = (
        ("Agent 的借用句被拒", {"tool_name": "Agent", "tool_input": {"prompt": "超时同一口径。"}}, EXIT_BLOCKED),
        ("SendMessage 的借用句被拒", {"tool_name": "SendMessage", "tool_input": {"to": "x", "message": "照那边那一份办。"}}, EXIT_BLOCKED),
        ("别的工具不管", {"tool_name": "Bash", "tool_input": {"command": "echo 同一口径"}}, EXIT_PASS),
        ("干净的提示放行", {"tool_name": "Agent", "tool_input": {"prompt": "读 scripts/a.py，报行数。"}}, EXIT_PASS),
        ("转述没带出处被拒", {"tool_name": "SendMessage", "tool_input": {"to": "x", "message": "子 agent 查出缓存混了两份。"}}, EXIT_BLOCKED),
        ("外文消息被拒", {"tool_name": "SendMessage", "tool_input": {"to": "x", "message": FOREIGN_SAMPLE}}, EXIT_BLOCKED),
    )
    misjudged_cases = []
    for case_name, hook_input, expected_exit in hook_cases:
        hook_run = subprocess.run([sys.executable, os.path.abspath(__file__), "--hook"], input=json.dumps(hook_input, ensure_ascii=False),
                                  capture_output=True, text=True, check=False)
        if hook_run.returncode != expected_exit:
            misjudged_cases.append((case_name, expected_exit, hook_run.returncode))
    not_json_run = subprocess.run([sys.executable, os.path.abspath(__file__), "--hook"], input="[1, 2]",
                                  capture_output=True, text=True, check=False)
    if not_json_run.returncode != EXIT_NOT_JUDGED or "这一次没判" not in not_json_run.stderr:
        misjudged_cases.append(("输入不是 JSON 对象判不了", EXIT_NOT_JUDGED, not_json_run.returncode))
    return misjudged_cases


def selftest() -> int:
    misjudged_cases = run_selftest_cases()
    if not break_switch():
        misjudged_cases += run_hook_cases()
    exit_code = BREAK_SWITCH_SELFTEST.finish_selftest(__file__, BREAK_ENVIRONMENT_VARIABLE, BREAK_SWITCHES, misjudged_cases,
                                                      len(SELFTEST_CASES) + len(SELFTEST_EXTRA_CASES),
                                                      "unsupported_borrow_sentences / unsupported_relay_sentences / other_language_lines / judge_hook")
    if exit_code is not None:
        return exit_code
    print(f"  ✓ borrowed-convention 自证：{len(SELFTEST_CASES) + len(SELFTEST_EXTRA_CASES)} 个红绿样本与 {HOOK_PATH_COUNT} 条钩子路径判得对；"
          f"{len(BREAK_SWITCHES)} 个弄坏开关逐个打开，各自红在点名的样本上")
    return 0


def main(arguments: list) -> int:
    if arguments == ["--hook"]:
        return judge_hook(sys.stdin.read())
    if arguments == ["--selftest"]:
        return selftest()
    print("  ✗ 用法：borrowed-convention.py --hook（从标准输入读钩子 JSON），或 borrowed-convention.py --selftest")
    print("     → 怎么办：钩子里由 scripts/claude-hooks/borrowed-convention-guard.sh 起它；改了这份脚本先跑 --selftest。")
    return 2


if __name__ == "__main__":
    preflight(__file__)
    sys.exit(main(sys.argv[1:]))
