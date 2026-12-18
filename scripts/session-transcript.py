#!/usr/bin/env python3
"""读 Claude Code 的会话记录（JSONL）：逐条取出记录、取出每一次工具调用与它进行的时间窗、取出开工的时刻。

读会话记录只在这一处。gate-overlap.py 用它找「这个会话写过哪些门禁与钩子」，
handback-scratch.py 用它找「这个子 agent 在哪些时间窗里动过手、提到过哪些目录」；两边各写一份的话，
Claude Code 的记录格式一变，一边跟上了、另一边还按旧格式读，读不到就当「什么都没做」放行。

不单独跑，由别的脚本按路径载入（importlib），函数照原名调。
"""
import json
import os
import hashlib
import re
import sys
from datetime import datetime

# 不写 __pycache__：避免门禁跑的过程中生成未跟踪文件
sys.dont_write_bytecode = True

# 后台任务（run_in_background）的完成通知里带着发起它的那次工具调用的编号
TOOL_USE_ID_IN_NOTIFICATION_RE = re.compile(r'<tool-use-id>([A-Za-z0-9_-]+)</tool-use-id>')

# 终止（skills/halt/SKILL.md）：调 halt 技能（可带 `<前缀>:`），或用户直接输入 /halt 斜杠命令
HALT_SKILL = re.compile(r"^(?:[\w.-]+:)?halt$")
HALT_COMMAND = re.compile(r"^\s*(?:<command-name>\s*)?/(?:[\w.-]+:)?halt(?:\s|<|$)")
# 会话记录里也算一条用户提示、但不是用户直接输入的：别的会话的消息、子 agent 的消息、跨会话的送达与空闲通知、
# 后台任务的完成通知、系统通知、本地命令的输出。
# 「这一轮」从任何一条用户提示切（is_user_prompt）；「醒来」只认用户直接输入（is_direct_user_input）
NOT_FROM_USER = re.compile(r"^\s*(?:<cross-session-message\b|<agent-message\b|\[Cross-session\b|<task-notification\b|\[SYSTEM NOTIFICATION"
                           r"|<local-command-|Another Claude session sent a message)")


def transcript_entries(transcript_path, must_contain):
    """逐行流式读会话记录（JSONL），只解析含 must_contain 的行（一个字符串，或几个里含任一个）：
    长会话的记录上百 MB，整份读进来再解析既慢又吃内存。"""
    needles = (must_contain,) if isinstance(must_contain, str) else tuple(must_contain)
    try:
        with open(transcript_path, encoding='utf-8', errors='replace') as transcript_file:
            for line in transcript_file:
                if not any(needle in line for needle in needles):
                    continue
                try:
                    entry = json.loads(line)
                except ValueError:
                    continue
                if isinstance(entry, dict):
                    yield entry
    except OSError:
        return


def content_blocks(entry):
    """一条记录的 content 块。Claude Code 写的是 {"message":{"content":[…]}}；顶层直接放 content 的也认。"""
    message = entry.get('message')
    content = message.get('content') if isinstance(message, dict) else entry.get('content')
    return [block for block in content if isinstance(block, dict)] if isinstance(content, list) else []


def tool_uses_in_transcript(transcript_path):
    """会话记录里每一次工具调用的（工具名, 输入）。一行解析不了就跳过那一行。"""
    tool_uses = []
    for entry in transcript_entries(transcript_path, '"tool_use"'):
        for block in content_blocks(entry):
            if block.get('type') == 'tool_use' and isinstance(block.get('input'), dict):
                tool_uses.append((block.get('name') or '', block['input']))
    return tool_uses


def first_timestamp(transcript_path):
    """会话记录里第一条带时间戳的记录的时间戳（ISO 8601 字符串）；一条都没有时是 None。
    会话记录按时间顺序写，第一条就是开工的时刻。"""
    for entry in transcript_entries(transcript_path, '"timestamp"'):
        if isinstance(entry.get('timestamp'), str):
            return entry['timestamp']
    return None


def epoch_seconds(timestamp_text):
    """ISO 8601 时间戳 → epoch 秒；认不出是 None。"""
    if not isinstance(timestamp_text, str):
        return None
    try:
        return datetime.fromisoformat(timestamp_text.replace('Z', '+00:00')).timestamp()
    except ValueError:
        return None


def text_of(value):
    """tool_result 的 content（字符串，或 [{"type":"text","text":…}] 这种块）拼成一段文本。"""
    if isinstance(value, str):
        return value
    if isinstance(value, list):
        return '\n'.join(block.get('text', '') for block in value if isinstance(block, dict) and isinstance(block.get('text'), str))
    return ''


def tool_calls(transcript_path):
    """每一次工具调用，按发起的先后排：
    {'id', 'name', 'input', 'started_at', 'ended_at', 'result_text', 'result_is_error'}，时刻是 epoch 秒。
    started_at 是发起那条记录的时刻；ended_at 是结果那条记录的时刻，后台跑的（输入里 run_in_background 为真）取它自己那条完成通知的时刻；
    还没有的 ended_at 是 None。result_is_error：结果那条标了 is_error（工具没执行成、被钩子拒了）。
    返回（调用列表, 认不出而没收的调用数：发起时刻认不出、或者 tool_use 块缺编号与输入）。"""
    calls = {}
    order = []
    unreadable_count = 0
    results = {}
    notifications = {}
    for entry in transcript_entries(transcript_path, ('"tool_use"', '"tool_result"', 'task-notification')):
        entry_seconds = epoch_seconds(entry.get('timestamp'))
        blocks = content_blocks(entry)
        for block in blocks:
            if block.get('type') == 'tool_use':
                if entry_seconds is None or not block.get('id') or not isinstance(block.get('input'), dict):
                    unreadable_count += 1
                    continue
                calls[block['id']] = {'id': block['id'], 'name': block.get('name') or '', 'input': block['input'],
                                      'started_at': entry_seconds, 'ended_at': None, 'result_text': '', 'result_is_error': False}
                order.append(block['id'])
            elif block.get('type') == 'tool_result' and block.get('tool_use_id'):
                results[block['tool_use_id']] = (entry_seconds, text_of(block.get('content')), block.get('is_error') is True)
        # 完成通知是单独一条记录（attachment 或 user），不在任何 tool_result 里
        if entry.get('type') != 'assistant' and not any(block.get('type') == 'tool_result' for block in blocks):
            for tool_use_id in TOOL_USE_ID_IN_NOTIFICATION_RE.findall(json.dumps(entry, ensure_ascii=False)):
                notifications[tool_use_id] = entry_seconds
    for call_id in order:
        call = calls[call_id]
        result_seconds, call['result_text'], call['result_is_error'] = results.get(call_id, (None, '', False))
        call['ended_at'] = notifications.get(call_id) if call['input'].get('run_in_background') is True else result_seconds
    return [calls[call_id] for call_id in order], unreadable_count


def assistant_texts(transcript_path):
    """agent 回复里的每一段文字：（时刻, 文字），时刻认不出的不收。"""
    texts = []
    for entry in transcript_entries(transcript_path, '"assistant"'):
        entry_seconds = epoch_seconds(entry.get('timestamp'))
        if entry.get('type') != 'assistant' or entry_seconds is None:
            continue
        for block in content_blocks(entry):
            if block.get('type') == 'text' and isinstance(block.get('text'), str):
                texts.append((entry_seconds, block['text']))
    return texts


def lines_from_end(transcript_path, block_size=1 << 20):
    """从文件尾往前逐行给出（不含换行）。长会话的记录上百 MB，只要最后一段时不整份读。"""
    try:
        with open(transcript_path, 'rb') as transcript_file:
            transcript_file.seek(0, os.SEEK_END)
            position = transcript_file.tell()
            remainder = b''
            while position > 0:
                read_size = min(block_size, position)
                position -= read_size
                transcript_file.seek(position)
                pieces = (transcript_file.read(read_size) + remainder).split(b'\n')
                remainder = pieces[0]
                for piece in reversed(pieces[1:]):
                    if piece.strip():
                        yield piece.decode('utf-8', errors='replace')
            if remainder.strip():
                yield remainder.decode('utf-8', errors='replace')
    except OSError:
        return


def is_user_prompt(entry):
    """用户敲进来的一条提示（不是工具结果、不是 Claude Code 自己插的元信息）。"""
    if entry.get('type') != 'user' or entry.get('isMeta') is True:
        return False
    message = entry.get('message')
    content = message.get('content') if isinstance(message, dict) else None
    if isinstance(content, str):
        return bool(content.strip())
    return isinstance(content, list) and any(isinstance(block, dict) and block.get('type') == 'text' for block in content) \
        and not any(isinstance(block, dict) and block.get('type') == 'tool_result' for block in content)


def prompt_text(entry):
    """一条用户提示的文字：字符串照原样，分块的把文字块接起来。"""
    message = entry.get('message')
    content = message.get('content') if isinstance(message, dict) else None
    if isinstance(content, str):
        return content
    if isinstance(content, list):
        return "\n".join(block.get('text', '') for block in content if isinstance(block, dict) and block.get('type') == 'text')
    return ""


def is_direct_user_input(text):
    """用户自己敲进来的，不是别的会话的消息、后台任务与系统的通知。"""
    return not NOT_FROM_USER.match(text)


def halted(transcript_path):
    """最近一次用户直接输入之后，这个会话终止了没有：调成了 halt 技能，或者那次直接输入就是 /halt。
    halt 技能那次调用的结果标了 is_error（被钩子拒了、没执行成）的不算终止；压缩摘要那条记录不算用户输入。"""
    failed_tool_use_ids = set()
    for line in lines_from_end(transcript_path):
        if '"user"' not in line and '"assistant"' not in line:
            continue
        try:
            entry = json.loads(line)
        except ValueError:
            continue
        if not isinstance(entry, dict):
            continue
        if entry.get('type') == 'assistant':
            for block in content_blocks(entry):
                block_input = block.get('input') if isinstance(block.get('input'), dict) else {}
                if block.get('type') == 'tool_use' and block.get('name') == 'Skill' and HALT_SKILL.match(str(block_input.get('skill') or '')) \
                        and block.get('id') not in failed_tool_use_ids:
                    return True
            continue
        # 从尾往前读，结果那条在调用那条之前读到
        for block in content_blocks(entry):
            if block.get('type') == 'tool_result' and block.get('is_error') is True and block.get('tool_use_id'):
                failed_tool_use_ids.add(block['tool_use_id'])
        if entry.get('isCompactSummary') is True:
            continue
        if is_user_prompt(entry):
            text = prompt_text(entry)
            if HALT_COMMAND.match(text):
                return True
            if is_direct_user_input(text):
                return False
    return False


def current_turn_assistant_texts(transcript_path):
    """最近一条用户提示之后 agent 写的每一段文字，按先后排；会话记录里没有用户提示时取整份。"""
    texts = []
    for line in lines_from_end(transcript_path):
        if '"user"' not in line and '"assistant"' not in line:
            continue
        try:
            entry = json.loads(line)
        except ValueError:
            continue
        if not isinstance(entry, dict):
            continue
        if is_user_prompt(entry):
            break
        if entry.get('type') == 'assistant':
            for block in reversed(content_blocks(entry)):
                if block.get('type') == 'text' and isinstance(block.get('text'), str):
                    texts.append(block['text'])
    texts.reverse()
    return texts


def agent_transcript_path(hook_input):
    """子 agent 自己的会话记录：输入里的 agent_transcript_path；没有这一项时按主记录拼
    `<transcript_path 去掉 .jsonl>/subagents/agent-<agent_id>.jsonl`（同 claude-hooks/handback-scratch-check.sh 的拼法）。
    子 agent 里触发的 PreToolUse 只带 agent_id 与主记录的 transcript_path。文件不在是 None。"""
    candidates = [hook_input.get('agent_transcript_path')]
    main_transcript = hook_input.get('transcript_path')
    agent_id = hook_input.get('agent_id')
    if isinstance(main_transcript, str) and main_transcript.endswith('.jsonl') and isinstance(agent_id, str) and agent_id:
        safe_agent_id = re.sub(r'[^A-Za-z0-9_-]', '_', agent_id)
        candidates.append(os.path.join(main_transcript[:-len('.jsonl')], 'subagents', f'agent-{safe_agent_id}.jsonl'))
    for candidate in candidates:
        if isinstance(candidate, str) and os.path.isfile(candidate):
            return candidate
    return None


def hook_input_object(hook_text):
    """钩子从标准输入给的文本 → JSON 对象；不是 JSON 对象时是 None。"""
    try:
        hook_input = json.loads(hook_text)
    except ValueError:
        return None
    return hook_input if isinstance(hook_input, dict) else None


def shown_state_file(state_directory, hook_input, keys_with_fallbacks):
    """收工钩子记「上一次拦下的是什么」的状态文件路径：文件名由钩子输入里的几项拼成，取不到的用各自的替代名。"""
    name_parts = []
    for key, fallback in keys_with_fallbacks:
        value = hook_input.get(key)
        name_parts.append(re.sub(r'[^A-Za-z0-9_-]', '_', value) if isinstance(value, str) and value else fallback)
    return os.path.join(state_directory, '-'.join(name_parts))


def fingerprint_of(listed):
    return hashlib.sha256(json.dumps(listed, ensure_ascii=False).encode('utf-8')).hexdigest()


def stored_fingerprint(state_file):
    """状态文件里记的指纹；没有这份文件或读不了是 None。"""
    try:
        with open(state_file, encoding='utf-8') as handle:
            return handle.read().strip()
    except OSError:
        return None


def store_fingerprint(state_file, fingerprint):
    try:
        os.makedirs(os.path.dirname(state_file), exist_ok=True)
        with open(state_file, 'w', encoding='utf-8') as handle:
            handle.write(fingerprint + '\n')
    except OSError:
        pass


def already_shown(state_directory, hook_input, keys_with_fallbacks, listed, only_in_continuation):
    """收工钩子「同一份红不连拦」：这一次要拦的（listed）与状态文件里记的上一次一样就放行，返回 True；否则记下这一次，返回 False 照拦。
    only_in_continuation=True：只在被拦回来的续跑里（钩子输入的 stop_hook_active）放行；False：同一份整个会话只拦一次。
    状态文件按 keys_with_fallbacks 里那几项分开（shown_state_file）。shell 写的钩子用 claude-hook-lib.sh 的 stop_hook_already_shown。"""
    state_file = shown_state_file(state_directory, hook_input, keys_with_fallbacks)
    fingerprint = fingerprint_of(listed)
    if (hook_input.get('stop_hook_active') is True or not only_in_continuation) and stored_fingerprint(state_file) == fingerprint:
        return True
    store_fingerprint(state_file, fingerprint)
    return False
