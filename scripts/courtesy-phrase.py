#!/usr/bin/env python3
# gate-similar: borrowed-convention.py 同样是给 Claude Code 钩子做判定的 python、判 agent 写出去的文字，但它在派发与发消息之前判借用句带没带出处；这一道在收工时判最后一条回复里的客套话，触发点、对象与词表都不同
# gate-similar: gate-overlap.py 它经 gate-reuse-check.sh 也挂在 Stop 与 SubagentStop 上，判这一轮新写的门禁与钩子该不该单独存在；这一道判回复的文字，读的不是同一份输入
# gate-similar: handback-scratch.py 同挂 SubagentStop，判子 agent 交回前删没删自己建的目录；对象不同
# gate-similar: doc-lint.sh 它的文风词表判进仓的 .md 里的翻译腔与古风腔；这一道判的是还没进仓的对话回复，输入是钩子的 JSON
# admission: always Claude Code 在 agent 每一次收工时调它，每一条回复都要现判
# run-condition: none 只读钩子从标准输入给的 JSON 与它点名的会话记录、只用 python 标准库
"""agent 收工时的最后一条回复里不写客套话，不留没核实的推测、没带出处的断言与没依据的时长估计；这一轮的回复与插话用本包的语言
（rules/communication-discipline.md「不写客套」「推测先去核实，再回答」「回复与消息用本包的语言」）。

用法：
    courtesy-phrase.py --hook       # 从标准输入读 Claude Code 的 Stop / SubagentStop / PreToolUse 钩子 JSON
    courtesy-phrase.py --selftest   # 自证：内嵌红绿样本逐个判，整条钩子路径；再逐个打开弄坏开关另起子进程跑自证

判的文字：钩子输入的 last_assistant_message；没有这一项时取会话记录（agent_transcript_path，没有就 transcript_path）里最后一段回复。
判据：去掉代码块、反引号、「」与引号里的内容之后，文字里有 COURTESY_PHRASES 里的说法就算命中。
  「好的」「当然」这类应答只在一行的开头（前面可以有列表、引用、粗体记号）、后面紧跟标点或就是行尾时才认（「做好的那一份」不算）。
  同一份文字里有 SPECULATION_PHRASES 里的推测说法也算命中；那一行写了「未验证：<为什么验不了>」（理由至少 4 个字）的不算。
  断言现状的说法（ASSERTION_PHRASES：「没实现」「不存在」「卡死」「每条都要」这类）所在的那一行，没有出处（ASSERTION_EVIDENCE：
    反引号、路径、`路径:行号`、「」里至少 6 个字的原文、退出码）也没写「未验证：」，算命中。
  时长估计（DURATION_ESTIMATE：「还要 3 小时」「约 20 分钟」这类）所在的那一行，没有依据（DURATION_BASIS：已跑多少、用了多久、
    每片多久、几分之几）也没写「未验证：」，算命中。
  语言：最后一条回复与这一轮里（最近一条用户提示之后）别的插话，逐行用 package-family.py 的 other_language_lines 判，
    有不是本包的语言写的行就算命中。插话已经发出去改不了，被拦回来的续跑（stop_hook_active 为 true）里不再判插话，只判最后一条回复。
  每次工具调用之前（PreToolUse）：只判语言，判这一轮里已经记进会话记录的插话。紧挨着这次调用的那段插话此刻还没记进去，
    所以一段外文插话要到它之后的调用才拦得到。有没报过的外文行就拒这一次调用；报过的行记进状态目录，之后这次调用前、收工时都不再报。
    子 agent 里（输入带 agent_id）读子 agent 自己的记录：agent_transcript_path，没有这一项时按主记录拼
    `<transcript_path 去掉 .jsonl>/subagents/agent-<agent_id>.jsonl`；那份文件不在就不判。
    状态目录写不进时不拦（退 1，stderr 留原因）：记不下「报过」，拦了这一次之后同一行次次拦。
退出码：拦下 2（Claude Code 不让收工、或不执行这一次工具调用，把 stderr 交给 agent）；放行 0；判不了 1（输入不是 JSON 对象、取不到回复；不拦，stderr 留一行原因）。
不死循环：被拦回来的续跑（stop_hook_active 为 true）里，回复与上一次拦下时命中的说法一字不差就放行；换了说法照样再拦。
  状态目录默认 ${TMPDIR:-/tmp}/courtesy-phrase-check，COURTESY_PHRASE_STATE_DIRECTORY 可改。

够不着的（不判，不等于通过）：词表外的客套话、推测说法与断言说法；客套、推测、断言、时长四样在英文、日文的回复里（词表只有中文）；
  客套、推测、断言、时长四样在回复当中、不在收工那一条里的；带了出处、但出处与那句话对不上的；
  语言一样里少于阈值的短句（「Done.」）、夹在本包语言里的整段外文引文没放进引号的、写进文件的文字；
  发给别的会话与子 agent 的消息；先说没说结论、有没有软化判断；
  推测的那一句被拦之后是真去核实了还是只换了个说法；「未验证：」后面的理由成不成立。

COURTESY_PHRASE_BREAK=<开关名> 打开一个弄坏开关（自证专用，钩子里不许设），开关表见 BREAK_SWITCHES。
"""
from __future__ import annotations

import json
import os
import re
import subprocess
import sys
import tempfile

sys.dont_write_bytecode = True
sys.path.insert(0, os.path.dirname(os.path.realpath(__file__)))
from preflight import load_package_module, preflight  # noqa: E402
BREAK_SWITCH_SELFTEST = load_package_module("break_switch_selftest", "break-switch-selftest.py")
SESSION_TRANSCRIPT = load_package_module("session_transcript", "session-transcript.py")
PACKAGE_FAMILY = load_package_module("package_family", "package-family.py")

EXIT_PASS = 0
EXIT_NOT_JUDGED = 1
EXIT_BLOCKED = 2
BREAK_ENVIRONMENT_VARIABLE = "COURTESY_PHRASE_BREAK"
# 弄坏开关 → 打开后自证必须红在哪个样本上
BREAK_SWITCHES = {
    "leading-reply-ignored": "开头的应答",
    "quotes-read": "引号里举的例子放行",
    "fences-read": "代码块里的放行",
    "speculation-ignored": "推测的说法",
    "unverified-mark-ignored": "写明未验证的放行",
    "assertion-ignored": "断言没带出处",
    "assertion-evidence-ignored": "断言带了出处放行",
    "duration-ignored": "时长估计没依据",
    "duration-basis-ignored": "时长估计带依据放行",
    "language-ignored": "回复用了别的语言",
    "interim-ignored": "插话用了别的语言",
    "pretool-ignored": "调用之前报插话里的外文行",
    "reported-lines-forgotten": "报过的外文行不再报",
    "subagent-transcript-unfound": "子 agent 里按主记录拼出自己的记录",
    "unwritable-state-blocks": "状态目录写不进不拦",
}

# (说法的名字, 正则)。应答类只认行首、后面紧跟标点。
# 前面可以有列表（- * + 1.）、引用（>）与粗体记号；后面是标点或行尾
LEADING_REPLY = ("开头的应答", re.compile(r"(?m)^[ \t]*(?:(?:[-*+]|[0-9]+[.)])[ \t]+|>[ \t]*)*(?:\*\*|__)?"
                                         r"(?:好的|好嘞|好滴|当然(?:可以)?|没问题|收到|明白了?|了解)(?:\*\*|__)?[ \t]*(?:[，。！!,.~～]|$)"))
COURTESY_PHRASES = (
    LEADING_REPLY,
    ("表示高兴", re.compile(r"很高兴|乐意(?:为|效劳)|荣幸")),
    ("道谢", re.compile(r"(?:谢谢|感谢)(?:你|您|提醒|指出|指正|反馈|耐心|理解)")),
    ("道歉", re.compile(r"(?:非常|十分|很|实在)?(?:抱歉|对不起|不好意思)")),
    ("夸提问", re.compile(r"(?:好|很好的?|很棒的?|非常好的?)问题(?!清单|列表|单)|问得好")),
    ("结尾问还要不要别的", re.compile(r"还(?:有|需要)[^。？?\n]{0,10}(?:别的|其他|其它|什么)[^。？?\n]{0,8}吗\s*[？?]")),
    ("随时找我", re.compile(r"(?:随时|尽管)(?:告诉我|找我|提出|问我|联系)|希望(?:这|以上)[^。\n]{0,8}(?:有帮助|有所帮助)")),
)
# (说法的名字, 正则)。「可能」「应该」「估计」单用时常常不是推测（「可能的取值」「应该加守卫」「估计值」「原估计是」），只认后面接了判断的那几种；
#   「可能在遍历时抛错」这类说风险的、「八成」（常当分数用）、「按理解」「说不准确」不认。
SPECULATION_PHRASES = (
    ("可能", re.compile(r"很可能|有可能|可能(?:是|因为|由于|已经?|没|还|就)")),
    ("应该", re.compile(r"应该(?:是|已经?|没|不会|不是|能|可以|会|还|就是)")),
    # 「时长估计没依据」「时间估计」里的估计是名词，不认
    ("估计", re.compile(r"我估计|(?<![原的个次长间])估计(?:是|有|会|要|在|已|没|不)")),
    ("大概", re.compile(r"大概|也许|或许|多半|恐怕|说不定|想必|不出意外")),
    # 后面接词表、说法这类名词的（「推测词表」「推测说法」）是在说这一类词，不认；「类型推断」「推测执行」是术语，不认
    ("猜测", re.compile(r"(?<!类型)(?:推测|推论|推断|推算|猜测|猜想)(?!执行|的?(?:词表|词|语|说法|那一格|一格|这一格))|我猜")),
    # 「推的」单用时常是 git 推送（「推的那个提交」），只认「是推的」「按 … 推的」「推出来的」
    ("推的", re.compile(r"(?:是|按[^，。；\n]{0,12})推的|推出来的")),
    # 理由太短的「未验证：」不另算一处：那一行本来的推测说法已经算了
    # 「没有验证码」「未验证的输入」说的是东西，不是自己没核：后面接码、器、的不认
    ("没核实", re.compile(r"(?!未验证[：:])(?:没有?|未|尚未|还没)(?:去)?(?:核实|核对|核过|验证|验过|确认|量过|查过|查证|实测)(?![码器的])|没去查|有待(?:核实|确认|验证)")),
    ("看起来", re.compile(r"似乎|好像|看起来(?:是|像|没|已)|看上去|看样子")),
    ("按理说", re.compile(r"按理(?!解)说?|照理说?|理论上(?![限界值])")),
    ("凭印象", re.compile(r"印象[中里]|我记得|没记错")),
    # 「次序不确定」「结果不确定」「不确定性」说的是东西本身不定，不是自己拿不准
    ("拿不准", re.compile(r"(?<![序果])不(?:太|大|能|敢)?确定(?!性)|拿不准|说不准(?!确)")),
)
# 断言现状的说法：全称、「没有了」「没实现」「卡死」这类，说的是此刻仓里或服务上的样子，说之前要现查过。
#   「没有」「都」「一直」单用太常见（「CPU 一直在用」是看着读数说的），只认后面接了判断的几种；「没有卡死」这类否定说法不认。
ASSERTION_PHRASES = (
    # 「路径不存在时放行」是条件，不是断言现状
    ("没实现", re.compile(r"(?:还)?没(?:有)?实现|(?:并)?不存在(?![时就则的])|已经没有|早就(?:没|不|有|做|改|修|删|实现)|从来(?:没|不)")),
    ("卡死", re.compile(r"(?<![没不非未])(?<!没有)(?<!不是)(?:卡死|卡住了|死等|不会动了)")),
    ("全称", re.compile(r"每(?:一)?(?:条|个|次|项)都(?:要|得|会|是|红|绿)|全都(?:要|是|红|绿|过|没)|一个都没")),
)
# 出处：反引号、路径或 `路径:行号`、「」里至少 6 个字的原文、退出码
#   路径只认 ASCII 写的、里面至少一个字母：「读/写」「3/4」不算
ASSERTION_EVIDENCE = re.compile(r"`[^`\n]+`|(?<![A-Za-z0-9_.@/-])(?=[A-Za-z0-9_.@/-]*[A-Za-z_])[A-Za-z0-9_.@-]*/[A-Za-z0-9_.@/-]+"
                                r"|[\w.-]+\.(?:py|sh|rs|md|toml|json|jsonl|log|txt)\b|「[^」\n]{6,}」|退出码|退\s*[0-9]+|rc=\d+|exit[ =]\d+")
# 时长估计：「还要 3 小时」「预计两天」「估计约 20 分钟」「大约需要 3 小时」「再有 20 分钟」「3 小时后出结果」。
#   只认往后看的说法；「约 38 分钟」单用多半是在报量过的用时，不认
DURATION_AMOUNT = r"[0-9一二两三四五六七八九十半几]+(?:\.[0-9]+)?\s*(?:多)?\s*(?:个)?\s*(?:半)?\s*(?:小时|分钟|天|周|钟头)"
DURATION_ESTIMATE = re.compile(
    r"(?:还要|还得|还需要?|再要|再等|要等|预计|估计|(?:大约|大概|约|差不多)需要|再有|还有)\s*(?:再)?\s*(?:约|大约|大概|差不多)?\s*"
    + DURATION_AMOUNT + r"|" + DURATION_AMOUNT + r"\s*(?:之?后|以后)(?:就|能|会|才能|出|跑完|完成|结束|有)")
# 依据：已跑多少、用了多久、每片多久（「每条 3 分钟」，「每个人」不算）、几分之几、剩多少
DURATION_BASIS = re.compile(r"已(?:经)?跑|跑了|用了|已过|过去了"
                            r"|每(?:一)?(?:条|个|项|轮|次|片|批)[^。，；\n]{0,8}?(?:[0-9一二两三四五六七八九十半几]+\s*(?:秒|分钟|小时|天)|多久)"
                            r"|(?:按|照)[^。，\n]{0,16}(?:速度|速率|算|推)|每(?:小时|分钟)|[0-9]+\s*[条项个][^。\n]{0,8}[0-9]+\s*[条项个]|[0-9]+\s*/\s*[0-9]+|[0-9]+\s*%|剩(?:下)?\s*[0-9一二两三四五六七八九十几]")

# 验不了的推测在同一行写明：「未验证：」后面跟理由，至少 4 个字
UNVERIFIED_MARK = re.compile(r"未验证[：:]\s*[^\s][^\n]{3,}")
LISTED_LANGUAGE_LINES = 8
# 围栏的开头行在记号之后不再有反引号：「```x``` 之后的正文」是行内写法，不是围栏
FENCED_BLOCK = re.compile(r"(?ms)^[ \t]*(`{3,}|~{3,})[^`\n]*\n.*?^[ \t]*\1[ \t]*$")
QUOTED_SPANS = re.compile(r"`[^`\n]*`|「[^」\n]*」|『[^』\n]*』|“[^”\n]*”|‘[^’\n]*’|\"[^\"\n]*\"")

SPECULATION_REMEDY = (
    "先去核实点到的每一句：读文件、跑命令、查记录，拿到结果后把那一句改写成核实过的结论，带上依据，重写这一条回复。"
    "验不了的（要等用户给信息、说的是还没发生的事），在那一行写「未验证：<为什么验不了>」，理由至少 4 个字。"
    "确实是在引用或举例，放进「」或反引号里（rules/communication-discipline.md「推测先去核实，再回答」）。"
)
ASSERTION_REMEDY = (
    "点到的那一句在断言现状（有没有、实现没有、卡没卡、全不全），同一行却没有出处：先现查一次（读文件、跑命令、查记录），"
    "把依据写进那一行（反引号里的命令或 `路径:行号`、「」里的原文、退出码）；查完发现不对就改口。"
    "验不了的在那一行写「未验证：<为什么验不了>」（rules/communication-discipline.md「推测先去核实，再回答」）。"
)
DURATION_REMEDY = (
    "点到的那一句在估计还要多久，同一行却没有依据：写出是按什么算的（已跑多少、用了多久、每片多久），"
    "算不出来就别报数，或在那一行写「未验证：<为什么算不了>」（rules/communication-discipline.md「推测先去核实，再回答」）。"
)
LANGUAGE_REMEDY_TEMPLATE = (
    "这一轮的回复或插话里有不是{language}写的行。把最后一条回复整份改用{language}重写；已经发出去的插话改不了，"
    "接下来的插话、回复、发给别的会话与子 agent 的消息一律用{language}。照抄的外文原文放进反引号或「」里"
    "（rules/communication-discipline.md「回复与消息用本包的语言」）。"
)
PRETOOL_LANGUAGE_REMEDY_TEMPLATE = (
    "已经发出去的插话改不了，这几行记下了、不会再拦；原样重发这一次调用就行。"
    "从下一段插话起，插话、回复、发给别的会话与子 agent 的消息一律用{language}，照抄的外文原文放进反引号或「」里"
    "（rules/communication-discipline.md「回复与消息用本包的语言」）。"
)
REMEDY = (
    "把点到的客套话删掉，直接说结论与依据，重写这一条回复；别的内容不用动。"
    "确实是在引用或举例，放进「」或反引号里（rules/communication-discipline.md「不写客套」）。"
)


def break_switch() -> str:
    return os.environ.get(BREAK_ENVIRONMENT_VARIABLE, "")


def judged_text(reply: str) -> str:
    text = reply
    if break_switch() != "fences-read":
        text = FENCED_BLOCK.sub("", text)
    if break_switch() != "quotes-read":
        text = QUOTED_SPANS.sub("", text)
    return text


def courtesy_hits(reply: str) -> list:
    """回复里命中的客套话：[(说法的名字, 命中的原文)]。"""
    text = judged_text(reply)
    hits = []
    for phrase_name, pattern in COURTESY_PHRASES:
        if phrase_name == LEADING_REPLY[0] and break_switch() == "leading-reply-ignored":
            continue
        for match in pattern.finditer(text):
            hits.append((phrase_name, match.group(0).strip()))
    return hits


def speculation_hits(reply: str) -> list:
    """回复里没写明「未验证：」的推测说法：[(说法的名字, 命中的那一行)]。"""
    if break_switch() == "speculation-ignored":
        return []
    hits = []
    for line in judged_text(reply).splitlines():
        if break_switch() != "unverified-mark-ignored" and UNVERIFIED_MARK.search(line):
            continue
        for phrase_name, pattern in SPECULATION_PHRASES:
            for match in pattern.finditer(line):
                hits.append((f"{phrase_name}（{match.group(0)}）", line.strip()))
    return hits


def language_state_file(hook_input: dict) -> str:
    """记「哪些外文行已经报过」的状态文件：调用之前与收工时共用。"""
    state_directory = os.environ.get("COURTESY_PHRASE_STATE_DIRECTORY") or os.path.join(os.environ.get("TMPDIR") or "/tmp", "courtesy-phrase-check")
    return SESSION_TRANSCRIPT.shown_state_file(state_directory, hook_input, (("session_id", "no-session"), ("agent_id", "main"))) + "-language-lines"


def line_key(foreign_line: str) -> str:
    return SESSION_TRANSCRIPT.fingerprint_of([foreign_line])


def reported_line_keys(state_file: str) -> set:
    try:
        with open(state_file, encoding="utf-8") as handle:
            return {line.strip() for line in handle if line.strip()}
    except OSError:
        return set()


def record_reported_lines(state_file: str, foreign_lines: list):
    """把报过的行记进状态文件；写不进时返回那个错误，写成了返回 None。"""
    try:
        os.makedirs(os.path.dirname(state_file), exist_ok=True)
        with open(state_file, "a", encoding="utf-8") as handle:
            for foreign_line in foreign_lines:
                handle.write(line_key(foreign_line) + "\n")
    except OSError as error:
        return error
    return None


def unreported_interim_lines(interim_texts, reported_keys: set, language=None) -> list:
    """插话里没报过的外文行（同一行在几段插话里出现只算一次）。"""
    if break_switch() == "pretool-ignored":
        return []
    unreported = []
    for interim_text in interim_texts:
        for foreign_line in PACKAGE_FAMILY.other_language_lines(interim_text, language):
            if foreign_line in unreported:
                continue
            if break_switch() != "reported-lines-forgotten" and line_key(foreign_line) in reported_keys:
                continue
            unreported.append(foreign_line)
    return unreported


def turn_transcript_path(hook_input: dict):
    """这一轮的会话记录：子 agent 里认它自己的那份（session-transcript.py 的 agent_transcript_path），主会话认 transcript_path。"""
    if hook_input.get("agent_id"):
        return None if break_switch() == "subagent-transcript-unfound" else SESSION_TRANSCRIPT.agent_transcript_path(hook_input)
    for key in ("agent_transcript_path", "transcript_path"):
        transcript_path = hook_input.get(key)
        if isinstance(transcript_path, str) and os.path.isfile(transcript_path):
            return transcript_path
    return None


def judge_pretool(hook_input: dict) -> int:
    """工具调用之前：这一轮已经记下的插话里有没报过的外文行，就拒这一次调用。"""
    transcript_path = turn_transcript_path(hook_input)
    if transcript_path is None:
        return EXIT_PASS
    state_file = language_state_file(hook_input)
    unreported = unreported_interim_lines(SESSION_TRANSCRIPT.current_turn_assistant_texts(transcript_path), reported_line_keys(state_file))
    if not unreported:
        return EXIT_PASS
    record_error = None if break_switch() == "unwritable-state-blocks" else record_reported_lines(state_file, unreported)
    language = PACKAGE_FAMILY.language_name()
    if record_error is not None:
        # 记不下「报过」：拦了这一次，之后每次调用都会为同一行再拦，这一轮的工具就都用不了
        print(f"courtesy-phrase：插话里有 {len(unreported)} 行不是{language}写的，但状态文件 {state_file} 写不进（{record_error}），"
              f"记不下报过，这一次不拦（放行）", file=sys.stderr)
        return EXIT_NOT_JUDGED
    print(f"✗ 这一轮前面的插话里有 {len(unreported)} 行不是{language}写的，这一次工具调用先不执行：", file=sys.stderr)
    for foreign_line in unreported[:LISTED_LANGUAGE_LINES]:
        print(f"    {foreign_line[:80]}", file=sys.stderr)   # gate-lint:detail
    if len(unreported) > LISTED_LANGUAGE_LINES:
        print(f"    余下 {len(unreported) - LISTED_LANGUAGE_LINES} 行不列", file=sys.stderr)   # gate-lint:detail
    print(f"  → 怎么办：{PRETOOL_LANGUAGE_REMEDY_TEMPLATE.format(language=language)}", file=sys.stderr)
    return EXIT_BLOCKED


def unverified_lines(reply: str):
    """去掉代码块之后的每一行：(去掉引号的那一行, 原行)。判出处用原行，出处常写在反引号里；写了「未验证：」的行不给。"""
    original_text = reply if break_switch() == "fences-read" else FENCED_BLOCK.sub("", reply)
    for original_line in original_text.splitlines():
        if break_switch() != "unverified-mark-ignored" and UNVERIFIED_MARK.search(original_line):
            continue
        judged_line = original_line if break_switch() == "quotes-read" else QUOTED_SPANS.sub("", original_line)
        yield judged_line, original_line


def assertion_hits(reply: str) -> list:
    """断言现状、同一行没出处也没写「未验证：」的：[(说法的名字, 那一行)]。"""
    if break_switch() == "assertion-ignored":
        return []
    hits = []
    for judged_line, original_line in unverified_lines(reply):
        if break_switch() != "assertion-evidence-ignored" and ASSERTION_EVIDENCE.search(original_line):
            continue
        for phrase_name, pattern in ASSERTION_PHRASES:
            for match in pattern.finditer(judged_line):
                hits.append((f"{phrase_name}（{match.group(0)}）", original_line.strip()))
    return hits


def duration_hits(reply: str) -> list:
    """时长估计、同一行没依据也没写「未验证：」的：[(命中的原文, 那一行)]。"""
    if break_switch() == "duration-ignored":
        return []
    hits = []
    for judged_line, original_line in unverified_lines(reply):
        if break_switch() != "duration-basis-ignored" and DURATION_BASIS.search(original_line):
            continue
        for match in DURATION_ESTIMATE.finditer(judged_line):
            hits.append((match.group(0), original_line.strip()))
    return hits


def language_hits(reply: str, interim_texts=(), language=None) -> list:
    """不是本包的语言写的行：[(在哪, 那一行)]，在哪是「最后一条回复」或「插话」。language 不给时取本包的语言。"""
    if break_switch() == "language-ignored":
        return []
    hits = [("最后一条回复", line) for line in PACKAGE_FAMILY.other_language_lines(reply, language)]
    if break_switch() != "interim-ignored":
        for interim_text in interim_texts:
            hits += [("插话", line) for line in PACKAGE_FAMILY.other_language_lines(interim_text, language)]
    return hits


def interim_texts_of(hook_input: dict, reply: str) -> list:
    """这一轮里最后一条回复之外的插话。"""
    transcript_path = turn_transcript_path(hook_input)
    if transcript_path is None:
        return []
    return [text for text in SESSION_TRANSCRIPT.current_turn_assistant_texts(transcript_path) if text.strip() != reply.strip()]


def last_reply(hook_input: dict):
    """这一轮的最后一条回复。输入里没带时从会话记录里取，只取最近一条用户提示之后的；这一轮一个字都没写是空串，不回头取上一轮的。"""
    message = hook_input.get("last_assistant_message")
    if isinstance(message, str) and message.strip():
        return message
    for key in ("agent_transcript_path", "transcript_path"):
        transcript_path = hook_input.get(key)
        if isinstance(transcript_path, str) and os.path.isfile(transcript_path):
            texts = SESSION_TRANSCRIPT.current_turn_assistant_texts(transcript_path)
            return texts[-1] if texts else ""
    return None


def halted_session(hook_input: dict) -> bool:
    """终止了的会话（skills/halt/SKILL.md）以空回复收尾、只回固定的话，收工时不判。"""
    transcript_path = hook_input.get("transcript_path")
    return (not hook_input.get("agent_id") and isinstance(transcript_path, str) and os.path.isfile(transcript_path)
            and SESSION_TRANSCRIPT.halted(transcript_path))


def already_shown(hook_input: dict, hits: list) -> bool:
    """被拦回来的续跑里命中的说法与上一次一字不差：放行。其余情形记下指纹、照拦。"""
    state_directory = os.environ.get("COURTESY_PHRASE_STATE_DIRECTORY") or os.path.join(os.environ.get("TMPDIR") or "/tmp", "courtesy-phrase-check")
    return SESSION_TRANSCRIPT.already_shown(state_directory, hook_input, (("session_id", "no-session"), ("agent_id", "main")), hits,
                                            only_in_continuation=True)


def judge_hook(hook_text: str) -> int:
    hook_input = SESSION_TRANSCRIPT.hook_input_object(hook_text)
    if hook_input is None:
        print("courtesy-phrase：钩子输入不是 JSON 对象，这一次收工没判", file=sys.stderr)
        return EXIT_NOT_JUDGED
    if hook_input.get("hook_event_name") == "PreToolUse":
        return judge_pretool(hook_input)
    if halted_session(hook_input):
        return EXIT_PASS
    reply = last_reply(hook_input)
    if reply is None:
        print("courtesy-phrase：输入里没有 last_assistant_message，会话记录里也取不到回复，这一次收工没判", file=sys.stderr)
        return EXIT_NOT_JUDGED
    hits = courtesy_hits(reply)
    unverified_speculations = speculation_hits(reply)
    unsupported_assertions = assertion_hits(reply)
    unsupported_durations = duration_hits(reply)
    # 被拦回来的续跑里只判最后一条回复：插话在第一次拦下时已经报过，重写之后上一条回复也成了插话，再判就拦个没完
    interim_texts = [] if hook_input.get("stop_hook_active") is True else interim_texts_of(hook_input, reply)
    state_file = language_state_file(hook_input)
    other_language = language_hits(reply) + [("插话", line) for line in unreported_interim_lines(interim_texts, reported_line_keys(state_file))]
    record_reported_lines(state_file, [line for where, line in other_language if where == "插话"])
    every_hit = hits + unverified_speculations + unsupported_assertions + unsupported_durations + other_language
    if not every_hit or already_shown(hook_input, every_hit):
        return EXIT_PASS
    if hits:
        print(f"✗ 最后一条回复里有 {len(hits)} 处客套话：", file=sys.stderr)
        for phrase_name, matched_text in hits:
            print(f"    {phrase_name}：{matched_text[:60]}", file=sys.stderr)   # gate-lint:detail
        print(f"  → 怎么办：{REMEDY}", file=sys.stderr)
    if unverified_speculations:
        print(f"✗ 最后一条回复里有 {len(unverified_speculations)} 处推测，没核实也没写明未验证：", file=sys.stderr)
        for phrase_name, speculating_line in unverified_speculations:
            print(f"    {phrase_name}：{speculating_line[:80]}", file=sys.stderr)   # gate-lint:detail
        print(f"  → 怎么办：{SPECULATION_REMEDY}", file=sys.stderr)
    if unsupported_assertions:
        print(f"✗ 最后一条回复里有 {len(unsupported_assertions)} 处断言现状，同一行没有出处：", file=sys.stderr)
        for phrase_name, asserting_line in unsupported_assertions:
            print(f"    {phrase_name}：{asserting_line[:80]}", file=sys.stderr)   # gate-lint:detail
        print(f"  → 怎么办：{ASSERTION_REMEDY}", file=sys.stderr)
    if unsupported_durations:
        print(f"✗ 最后一条回复里有 {len(unsupported_durations)} 处时长估计，同一行没有依据：", file=sys.stderr)
        for matched_text, estimating_line in unsupported_durations:
            print(f"    {matched_text}：{estimating_line[:80]}", file=sys.stderr)   # gate-lint:detail
        print(f"  → 怎么办：{DURATION_REMEDY}", file=sys.stderr)
    if other_language:
        language = PACKAGE_FAMILY.language_name()
        print(f"✗ 这一轮有 {len(other_language)} 行不是{language}写的：", file=sys.stderr)
        for where, foreign_line in other_language[:LISTED_LANGUAGE_LINES]:
            print(f"    {where}：{foreign_line[:80]}", file=sys.stderr)   # gate-lint:detail
        if len(other_language) > LISTED_LANGUAGE_LINES:
            print(f"    余下 {len(other_language) - LISTED_LANGUAGE_LINES} 行不列", file=sys.stderr)   # gate-lint:detail
        print(f"  → 怎么办：{LANGUAGE_REMEDY_TEMPLATE.format(language=language)}", file=sys.stderr)
    return EXIT_BLOCKED


# 样本：(样本名, 回复, 期望命中的客套话处数, 期望命中的推测处数)
SELFTEST_CASES = (
    ("开头的应答", "好的，已经改完。\n门禁通过 21 个阶段。", 1, 0),
    ("表示高兴", "改完了。很高兴能帮上忙。", 1, 0),
    ("道歉", "非常抱歉，上一条的数算错了，应为 18 处。", 1, 0),
    ("道谢与夸提问", "谢谢你的提醒。这是个好问题。", 2, 0),
    ("结尾问还要不要别的", "三仓已推。还有别的需要我做的吗？", 1, 0),
    ("随时找我", "已同步。有问题随时告诉我。", 1, 0),
    ("直说结论放行", "三仓已推，下游副本已同步。门禁红 2 处，都在下游自己的脚本里。", 0, 0),
    ("句中的好的不算", "做好的那一份在草稿目录里，当然这一步还没验。", 0, 0),
    ("引号里举的例子放行", "规则里的例子是「好的」「很高兴」，以及 `抱歉` 这个词。", 0, 0),
    ("代码块里的放行", "输出如下：\n```\n好的，抱歉，谢谢你\n```\n共 1 行。", 0, 0),
    ("推测的说法", "红的那一格可能是缓存没清。\n这个函数应该已经删了，我记得上周改过。", 0, 3),
    ("单用的可能与应该不算", "可能的取值有 3 个，这里应该加守卫，估计值是 40 MiB。", 0, 0),
    ("字面相近的不算", "持卡占总用时的八成，原估计是三到四周。\n我按理解改了，上一条说不准确，没加锁可能在遍历时抛错。", 0, 0),
    ("按理与说不准照拦", "按理不改任何键，落到哪张卡说不准。", 0, 2),
    ("说词表的名词不算推测", "推测词表拦了两次，时长估计没依据那一格也拦了。", 0, 0),
    ("自己标成推的照拦", "还要一两个小时，这是推的，没量过。\n这一条是推论，还没核实。", 0, 4),
    ("推送的推不算", "三仓已推，推的那个提交是 00222af。", 0, 0),
    ("写明未验证的放行", "下游的副本大概还是旧版，未验证：那边的工作区这个会话没权限读。", 0, 0),
    ("未验证的理由太短照拦", "下游的副本大概还是旧版，未验证：没空", 0, 1),
    ("引号里的推测说法放行", "词表里有「大概」「应该是」，以及 `我猜`。", 0, 0),
    ("技术名词不当推测", "块大小的理论上限是 16 KiB；类型推断在这一行失败；先推测执行再回滚；登录页没有验证码；它对未验证的输入直接拼路径；哈希表的遍历次序不确定。", 0, 0),
    ("好问题清单不是夸提问", "这是好问题清单里的第 2 条。", 0, 0),
    ("『』与弯单引号里的不判", "钩子拦的是『非常抱歉』与‘大概’这两种说法。", 0, 0),
    ("列表引用粗体与行尾的应答照拦", "- 好的，已经改完。\n> 好的，已经改完。\n**好的**，已经改完。\n好的\n已经改完。", 4, 0),
    ("列表里句中的好的不算", "- 好的那一份在草稿目录里\n收到的消息有 3 条。", 0, 0),
    ("行内三个反引号不当围栏", "```x``` 之后大概是缓存没清。\n另一段\n```", 0, 1),
)


# 样本：(样本名, 回复, 插话, 期望命中的断言处数, 时长估计处数, 语言行数)。语言按 zh 判（三个语言仓拷的是同一份脚本）
SELFTEST_EXTRA_CASES = (
    ("断言没带出处", "缓存复用还没实现，每条都要重跑。", (), 2, 0, 0),
    ("条件句的不存在不当断言", "路径不存在时钩子放行。", (), 0, 0, 0),
    ("断言带了出处放行", "缓存复用还没实现：`grep -n cache scripts/gate.sh` 没有输出。", (), 0, 0, 0),
    ("断言写明未验证放行", "另一台机器上的目录已经没有了，未验证：那台此刻关机。", (), 0, 0, 0),
    ("断言引原文放行", "规则里写「这几样由主 agent 在本机直接起」，从来没交给别人。", (), 0, 0, 0),
    ("单用的没有与都不算断言", "没有新的红；三仓都推了。", (), 0, 0, 0),
    ("时长估计没依据", "还要 4 个小时，预计 20 分钟后出第一条结果。", (), 0, 2, 0),
    ("按进度推的估计放行", "15 项判了 9 项，大约还要 10 分钟；照每小时 400 条，还要 8 小时。", (), 0, 0, 0),
    ("报量过的用时不算估计", "合并约 38 分钟，白费约 31 小时。", (), 0, 0, 0),
    ("否定的卡死与一直不算断言", "没有卡死的进程，CPU 一直在用，不是卡死。", (), 0, 0, 0),
    ("时长估计带依据放行", "已跑 12/40 项、用了 50 分钟，按这个速度还要 3 小时。", (), 0, 0, 0),
    ("时长估计写明未验证放行", "还要两天，未验证：没有前一趟的计时可比。", (), 0, 0, 0),
    ("回复用了别的语言", "This turn's work is all running in the background.", (), 0, 0, 1),
    ("插话用了别的语言", "三仓已推。", ("Re-dispatch the writer with a sourced reference.", "先读汇总。"), 0, 0, 1),
    ("中文夹英文术语放行", "跑 cargo clippy 与 cargo test，看 gate.sh 的输出。", ("改 `other_language_lines` 的阈值。",), 0, 0, 0),
    ("中文仓里的日文回复", "これは日本語の文章です。ひらがなとカタカナだけで書いてみました。", (), 0, 0, 1),
    ("中文仓里的西里尔字母回复", "Проверка завершена, все тесты прошли успешно.", (), 0, 0, 1),
    ("驼峰写的事件名当标识符放行", "| SessionStart | UserPromptSubmit | PreCompact |", (), 0, 0, 0),
    ("汉字与数字夹着斜线不算出处", "缓存复用还没实现，读/写都要重跑。\n缓存复用还没实现，3/4 的用例要重跑。", (), 2, 0, 0),
    ("ASCII 路径算出处", "缓存复用还没实现，见 kb/decisions 那一节。", (), 0, 0, 0),
    ("别的开头的时长估计照拦", "大约需要 3 小时。\n再有 20 分钟就能跑完。\n3 小时后出结果。\n还要 3 小时，每个人都知道。", (), 0, 4, 0),
    ("每条多久算依据", "每条 3 分钟，还要 2 小时。\n合并 38 分钟后才看到报错。", (), 0, 0, 0),
    ("代码块与引号里的英文放行", "报错原文：\n```\nerror: could not compile the whole workspace in time\n```\n钩子拦的是「Re-dispatch the writer」。", (), 0, 0, 0),
)


# 样本：(样本名, 插话, 已经报过的行, 期望报出的行数)。语言按 zh 判
SELFTEST_PRETOOL_CASES = (
    ("调用之前报插话里的外文行", ("Now read the batch results.", "先读汇总。", "Run 2 and 3 now, then wait for them."), (), 2),
    ("报过的外文行不再报", ("Now read the batch results.", "Run 2 and 3 now, then wait for them."), ("Now read the batch results.",), 1),
    ("同一行出现两次只报一次", ("Now read the batch results.", "Now read the batch results."), (), 1),
)


def run_pretool_cases() -> list:
    misjudged_cases = []
    for case_name, interim_texts, reported_lines, expected_count in SELFTEST_PRETOOL_CASES:
        actual_count = len(unreported_interim_lines(interim_texts, {line_key(line) for line in reported_lines}, "zh"))
        if actual_count != expected_count:
            misjudged_cases.append((case_name, expected_count, actual_count))
    return misjudged_cases


def run_extra_cases() -> list:
    misjudged_cases = run_pretool_cases()
    for case_name, reply, interim_texts, expected_assertions, expected_durations, expected_language in SELFTEST_EXTRA_CASES:
        expected_counts = (expected_assertions, expected_durations, expected_language)
        actual_counts = (len(assertion_hits(reply)), len(duration_hits(reply)), len(language_hits(reply, interim_texts, "zh")))
        if actual_counts != expected_counts:
            misjudged_cases.append((case_name, expected_counts, actual_counts))
    return misjudged_cases


def run_selftest_cases() -> list:
    misjudged_cases = run_extra_cases()
    for case_name, reply, expected_courtesy_count, expected_speculation_count in SELFTEST_CASES:
        expected_counts = (expected_courtesy_count, expected_speculation_count)
        actual_counts = (len(courtesy_hits(reply)), len(speculation_hits(reply)))
        if actual_counts != expected_counts:
            misjudged_cases.append((case_name, expected_counts, actual_counts))
    return misjudged_cases


def run_hook_cases() -> list:
    """整条钩子路径：JSON 进、退出码出。"""
    misjudged_cases = []
    with tempfile.TemporaryDirectory() as scratch_directory:
        transcript_path = os.path.join(scratch_directory, "session.jsonl")
        with open(transcript_path, "w", encoding="utf-8") as handle:
            handle.write(json.dumps({"type": "assistant", "timestamp": "2026-01-01T00:00:00Z",
                                     "message": {"role": "assistant", "content": [{"type": "text", "text": "好的，改完了。"}]}}, ensure_ascii=False) + "\n")
        # 这一轮的插话用了别的语言：会话记录里一条用户提示、一段外文插话、一段本包语言的最后回复。外文按本包的语言挑
        foreign_interim = ("这一轮的活都在后台跑，等它们出结局之后再报数，现在先不动它们。" if PACKAGE_FAMILY.package_language() == "en"
                           else "This turn's work is all running in the background, waiting for results.")
        interim_transcript_path = os.path.join(scratch_directory, "interim.jsonl")
        with open(interim_transcript_path, "w", encoding="utf-8") as handle:
            for entry in ({"type": "assistant", "message": {"role": "assistant", "content": [{"type": "text", "text": foreign_interim}]}},
                          {"type": "user", "message": {"role": "user", "content": "开工"}},
                          {"type": "assistant", "message": {"role": "assistant", "content": [{"type": "text", "text": foreign_interim}]}},
                          {"type": "assistant", "message": {"role": "assistant", "content": [{"type": "text", "text": "三仓已推。"}]}}):
                handle.write(json.dumps(entry, ensure_ascii=False) + "\n")
        # 外文插话只在上一轮（用户提示之前）：这一轮不判它
        earlier_turn_transcript_path = os.path.join(scratch_directory, "earlier-turn.jsonl")
        with open(earlier_turn_transcript_path, "w", encoding="utf-8") as handle:
            for entry in ({"type": "assistant", "message": {"role": "assistant", "content": [{"type": "text", "text": foreign_interim}]}},
                          {"type": "user", "message": {"role": "user", "content": "开工"}},
                          {"type": "assistant", "message": {"role": "assistant", "content": [{"type": "text", "text": "三仓已推。"}]}}):
                handle.write(json.dumps(entry, ensure_ascii=False) + "\n")
        # 终止（skills/halt/SKILL.md）：上一轮的客套话、终止那一轮、终止之后收到通知的那一轮，与用户直接输入醒来之后
        def transcript_of(name: str, entries: list) -> str:
            path = os.path.join(scratch_directory, name)
            with open(path, "w", encoding="utf-8") as handle:
                for entry in entries:
                    handle.write(json.dumps(entry, ensure_ascii=False) + "\n")
            return path
        user_prompt = lambda text: {"type": "user", "message": {"role": "user", "content": text}}
        halt_call = {"type": "assistant", "message": {"role": "assistant", "content": [
            {"type": "tool_use", "id": "h", "name": "Skill", "input": {"skill": "halt"}}]}}
        polite_text = {"type": "assistant", "message": {"role": "assistant", "content": [{"type": "text", "text": "好的，改完了。"}]}}
        earlier_reply_path = transcript_of("earlier-reply.jsonl", [polite_text, user_prompt("/halt")])
        halted_path = transcript_of("halted.jsonl", [user_prompt("开工"), halt_call])
        notified_path = transcript_of("notified.jsonl", [user_prompt("开工"), halt_call, user_prompt("<task-notification>\n<status>completed</status>\n</task-notification>")])
        woken_path = transcript_of("woken.jsonl", [user_prompt("开工"), halt_call, user_prompt("接着做")])
        compacted_path = transcript_of("compacted.jsonl", [user_prompt("开工"), halt_call,
                                                           dict(user_prompt("This session is being continued from a previous conversation."), isCompactSummary=True)])
        local_command_path = transcript_of("local-command.jsonl", [user_prompt("开工"), halt_call,
                                                                   user_prompt("<local-command-stdout>Compacted</local-command-stdout>")])
        agent_message_path = transcript_of("agent-message.jsonl", [user_prompt("开工"), halt_call, user_prompt('<agent-message from="a53">\n做完了\n</agent-message>'),
                                                                   user_prompt('[Cross-session idle notice] "uds:/x.sock", went idle')])
        failed_halt_path = transcript_of("failed-halt.jsonl", [user_prompt("开工"), halt_call, {"type": "user", "message": {"role": "user", "content": [
            {"type": "tool_result", "tool_use_id": "h", "is_error": True, "content": "PreToolUse hook blocked"}]}}])
        environment = dict(os.environ, COURTESY_PHRASE_STATE_DIRECTORY=os.path.join(scratch_directory, "state"))
        # 要放行的回复写得短：英文的包里 10 个以上汉字的行算外文
        hook_cases = (
            ("回复里有客套话就拦", {"session_id": "s", "last_assistant_message": "好的，改完了。"}, EXIT_BLOCKED),
            ("续跑里同一份命中不连拦", {"session_id": "s", "stop_hook_active": True, "last_assistant_message": "好的，改完了。"}, EXIT_PASS),
            ("续跑里换了说法照样拦", {"session_id": "s", "stop_hook_active": True, "last_assistant_message": "改完了，非常抱歉。"}, EXIT_BLOCKED),
            ("干净的回复放行", {"session_id": "s", "last_assistant_message": "改完了，门禁通过。"}, EXIT_PASS),
            ("回复里有推测就拦", {"session_id": "v", "last_assistant_message": "红的那一格大概是缓存没清。"}, EXIT_BLOCKED),
            ("推测写明未验证放行", {"session_id": "v", "last_assistant_message": "缓存大概没清，未验证：host b is off now。"}, EXIT_PASS),
            ("没有 last_assistant_message 时读会话记录", {"session_id": "t", "transcript_path": transcript_path}, EXIT_BLOCKED),
            ("取不到回复判不了", {"session_id": "u"}, EXIT_NOT_JUDGED),
            ("这一轮没写字不回头判上一轮的回复", {"session_id": "h1", "transcript_path": earlier_reply_path}, EXIT_PASS),
            ("终止的那一轮不判", {"session_id": "h2", "transcript_path": halted_path, "last_assistant_message": "好的，改完了。"}, EXIT_PASS),
            ("终止之后收到通知的那一轮不判", {"session_id": "h3", "transcript_path": notified_path, "last_assistant_message": "好的，改完了。"}, EXIT_PASS),
            ("用户直接输入醒来之后照判", {"session_id": "h4", "transcript_path": woken_path, "last_assistant_message": "好的，改完了。"}, EXIT_BLOCKED),
            ("终止之后的压缩摘要不算醒来", {"session_id": "h5", "transcript_path": compacted_path, "last_assistant_message": "好的，改完了。"}, EXIT_PASS),
            ("终止之后的本地命令输出不算醒来", {"session_id": "h6", "transcript_path": local_command_path, "last_assistant_message": "好的，改完了。"}, EXIT_PASS),
            ("终止之后子 agent 的消息与跨会话通知不算醒来", {"session_id": "h7", "transcript_path": agent_message_path,
                                                            "last_assistant_message": "好的，改完了。"}, EXIT_PASS),
            ("halt 调用失败不算终止", {"session_id": "h8", "transcript_path": failed_halt_path, "last_assistant_message": "好的，改完了。"}, EXIT_BLOCKED),
            ("这一轮的插话用了别的语言就拦", {"session_id": "w", "last_assistant_message": "三仓已推。", "transcript_path": interim_transcript_path}, EXIT_BLOCKED),
            ("上一轮的外文插话不算这一轮的", {"session_id": "x", "last_assistant_message": "三仓已推。",
                                              "transcript_path": earlier_turn_transcript_path}, EXIT_PASS),
            ("续跑里上一条外文回复成了插话也不再拦", {"session_id": "y", "stop_hook_active": True, "last_assistant_message": "三仓已推。",
                                                     "transcript_path": interim_transcript_path}, EXIT_PASS),
            ("调用之前插话有外文就拒", {"session_id": "p", "hook_event_name": "PreToolUse", "tool_name": "Bash",
                                       "transcript_path": interim_transcript_path}, EXIT_BLOCKED),
            ("调用之前报过的不再拒", {"session_id": "p", "hook_event_name": "PreToolUse", "tool_name": "Bash",
                                     "transcript_path": interim_transcript_path}, EXIT_PASS),
            ("调用之前报过的收工时也不再拦", {"session_id": "p", "last_assistant_message": "三仓已推。", "transcript_path": interim_transcript_path}, EXIT_PASS),
            ("子 agent 里没有自己的会话记录不判", {"session_id": "q", "agent_id": "a1", "hook_event_name": "PreToolUse", "tool_name": "Bash",
                                                 "transcript_path": interim_transcript_path}, EXIT_PASS),
            ("调用之前上一轮的外文不算", {"session_id": "r", "hook_event_name": "PreToolUse", "tool_name": "Bash",
                                         "transcript_path": earlier_turn_transcript_path}, EXIT_PASS),
            ("续跑里同一批插话不连拦", {"session_id": "w", "stop_hook_active": True, "last_assistant_message": "三仓已推。",
                                         "transcript_path": interim_transcript_path}, EXIT_PASS),
        )
        hook_path_count = len(hook_cases) + 1
        for case_name, hook_input, expected_exit in hook_cases:
            hook_run = subprocess.run([sys.executable, os.path.abspath(__file__), "--hook"], input=json.dumps(hook_input, ensure_ascii=False),
                                      capture_output=True, text=True, check=False, env=environment)
            if hook_run.returncode != expected_exit:
                misjudged_cases.append((case_name, expected_exit, hook_run.returncode))
        not_json_run = subprocess.run([sys.executable, os.path.abspath(__file__), "--hook"], input="[1, 2]",
                                      capture_output=True, text=True, check=False, env=environment)
        if not_json_run.returncode != EXIT_NOT_JUDGED or "没判" not in not_json_run.stderr:
            misjudged_cases.append(("输入不是 JSON 对象判不了", EXIT_NOT_JUDGED, not_json_run.returncode))
    return misjudged_cases, hook_path_count


def run_pretool_transcript_cases():
    """调用之前那一路读哪份记录、状态目录写不进时怎么办：整条钩子路径，弄坏开关下也跑（开关经环境变量传给子进程）。"""
    misjudged_cases = []
    foreign_interim = ("这一轮的活都在后台跑，等它们出结局之后再报数，现在先不动它们。" if PACKAGE_FAMILY.package_language() == "en"
                       else "This turn's work is all running in the background, waiting for results.")
    with tempfile.TemporaryDirectory() as scratch_directory:
        main_transcript_path = os.path.join(scratch_directory, "main.jsonl")
        with open(main_transcript_path, "w", encoding="utf-8") as handle:
            handle.write(json.dumps({"type": "user", "message": {"role": "user", "content": "开工"}}, ensure_ascii=False) + "\n")
        foreign_entries = ({"type": "user", "message": {"role": "user", "content": "开工"}},
                           {"type": "assistant", "message": {"role": "assistant", "content": [{"type": "text", "text": foreign_interim}]}})
        subagent_directory = os.path.join(scratch_directory, "main", "subagents")
        os.makedirs(subagent_directory)
        with open(os.path.join(subagent_directory, "agent-a1.jsonl"), "w", encoding="utf-8") as handle:
            for entry in foreign_entries:
                handle.write(json.dumps(entry, ensure_ascii=False) + "\n")
        foreign_transcript_path = os.path.join(scratch_directory, "foreign.jsonl")
        with open(foreign_transcript_path, "w", encoding="utf-8") as handle:
            for entry in foreign_entries:
                handle.write(json.dumps(entry, ensure_ascii=False) + "\n")
        # 状态目录指到一个普通文件底下：写不进
        blocking_file = os.path.join(scratch_directory, "not-a-directory")
        with open(blocking_file, "w", encoding="utf-8") as handle:
            handle.write("x\n")
        writable = os.path.join(scratch_directory, "state")
        unwritable = os.path.join(blocking_file, "state")
        pretool = {"hook_event_name": "PreToolUse", "tool_name": "Bash"}
        # (样本名, 钩子输入, 状态目录, 期望退出码)
        cases = (
            ("子 agent 里按主记录拼出自己的记录", dict(pretool, session_id="sa", agent_id="a1", transcript_path=main_transcript_path), writable, EXIT_BLOCKED),
            ("子 agent 的记录不在不判", dict(pretool, session_id="sb", agent_id="a2", transcript_path=main_transcript_path), writable, EXIT_PASS),
            ("状态目录写不进不拦", dict(pretool, session_id="sc", transcript_path=foreign_transcript_path), unwritable, EXIT_NOT_JUDGED),
            ("状态目录写不进第二次也不拦", dict(pretool, session_id="sc", transcript_path=foreign_transcript_path), unwritable, EXIT_NOT_JUDGED),
            ("状态目录写得进照拦", dict(pretool, session_id="sd", transcript_path=foreign_transcript_path), writable, EXIT_BLOCKED),
        )
        for case_name, hook_input, state_directory, expected_exit in cases:
            hook_run = subprocess.run([sys.executable, os.path.abspath(__file__), "--hook"], input=json.dumps(hook_input, ensure_ascii=False),
                                      capture_output=True, text=True, check=False,
                                      env=dict(os.environ, COURTESY_PHRASE_STATE_DIRECTORY=state_directory))
            if hook_run.returncode != expected_exit:
                misjudged_cases.append((case_name, expected_exit, hook_run.returncode))
    return misjudged_cases, len(cases)


def selftest() -> int:
    misjudged_cases, pretool_transcript_count = run_pretool_transcript_cases()
    misjudged_cases += run_selftest_cases()
    hook_path_count = pretool_transcript_count
    if not break_switch():
        misjudged_hook_cases, other_hook_path_count = run_hook_cases()
        hook_path_count += other_hook_path_count
        misjudged_cases += misjudged_hook_cases
    exit_code = BREAK_SWITCH_SELFTEST.finish_selftest(__file__, BREAK_ENVIRONMENT_VARIABLE, BREAK_SWITCHES, misjudged_cases,
                                                      len(SELFTEST_CASES) + len(SELFTEST_EXTRA_CASES) + len(SELFTEST_PRETOOL_CASES),
                                                      "courtesy_hits / speculation_hits / assertion_hits / duration_hits / language_hits / judge_hook")
    if exit_code is not None:
        return exit_code
    print(f"  ✓ courtesy-phrase 自证：{len(SELFTEST_CASES) + len(SELFTEST_EXTRA_CASES) + len(SELFTEST_PRETOOL_CASES)} 个红绿样本与 {hook_path_count} 条钩子路径判得对；"
          f"{len(BREAK_SWITCHES)} 个弄坏开关逐个打开，各自红在点名的样本上")
    return 0


def main(arguments: list) -> int:
    if arguments == ["--hook"]:
        return judge_hook(sys.stdin.read())
    if arguments == ["--selftest"]:
        return selftest()
    print("  ✗ 用法：courtesy-phrase.py --hook（从标准输入读钩子 JSON），或 courtesy-phrase.py --selftest")
    print("     → 怎么办：钩子里由 scripts/claude-hooks/courtesy-phrase-check.sh 起它；改了这份脚本先跑 --selftest。")
    return 2


if __name__ == "__main__":
    preflight(__file__)
    sys.exit(main(sys.argv[1:]))
