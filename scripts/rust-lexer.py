#!/usr/bin/env python3
"""Rust（与 WGSL）源码里哪几段是注释、哪几段是字面量：几道要「去掉注释与字面量再判」的门禁共用这一份词法。

  literal_and_comment_spans(text) → 按先后排的 (种类, 起, 止)，种类是 line-comment、block-comment、string、char；
    各段之间的空隙是代码。认法：
      `//` 到行尾是行注释；`/* */` 是块注释，可嵌套；
      `r"…"`、`r#"…"#`（可带 b、c 前缀，前一个字符不是标识符字符）是原始字符串，到同样个数的 `#` 收尾；
      `"…"` 是字符串，反斜杠转义下一个字符；
      `'\\x'` 这类带转义的、`'x'` 这类三个字符的是字符字面量；别的 `'`（生命周期、循环标签）算代码。
    nested_block_comments=False 把块注释当成不嵌套（只给调用方的弄坏开关用）；
    literals=False 不认字面量，引号算代码（同上）。
  is_identifier_character(c) → c 是不是标识符的一个字符（ASCII 字母数字与下划线，或者别的文字里的字母数字）。

调用方：code-length.py 数代码行、comment-only-change.py 比去掉注释之后的词元、relay-timing-lint.py 把注释与字面量抹成空白。
不单独跑，由别的脚本按路径载入（preflight.py 的 load_package_module），函数照原名调。
"""
import re
import sys

# 不写 __pycache__：避免门禁跑的过程中生成未跟踪文件
sys.dont_write_bytecode = True

RAW_STRING_START = re.compile(r'(?:b|c)?r(#*)"')
# 要停下来看的位置：可能开注释的 /、开字符串或字符字面量的引号、原始字符串的前缀；别的字符成段跳过
INTERESTING = re.compile(r'[/"\']|(?<![0-9A-Za-z_])[bc]?r#*"')
IDENTIFIER_CHARACTER = re.compile(r'[0-9A-Za-z_]')


def is_identifier_character(character):
    return bool(IDENTIFIER_CHARACTER.match(character)) or (not character.isascii() and character.isalnum())


def block_comment_end(text, start, nested_block_comments):
    """从 start 的 `/*` 起，到配对的 `*/` 之后；没闭合到文末。"""
    text_length, nesting_depth, end = len(text), 1, start + 2
    while end < text_length and nesting_depth:
        if nested_block_comments and text.startswith('/*', end):
            nesting_depth, end = nesting_depth + 1, end + 2
        elif text.startswith('*/', end):
            nesting_depth, end = nesting_depth - 1, end + 2
        else:
            end += 1
    return end


def literal_and_comment_spans(text, nested_block_comments=True, literals=True):
    spans = []
    text_length, position = len(text), 0
    while position < text_length:
        interesting = INTERESTING.search(text, position)
        if interesting is None:
            break
        position = interesting.start()
        character = text[position]
        if text.startswith('//', position):
            end = text.find('\n', position)
            end = text_length if end < 0 else end
            spans.append(('line-comment', position, end))
            position = end
            continue
        if text.startswith('/*', position):
            end = block_comment_end(text, position, nested_block_comments)
            spans.append(('block-comment', position, end))
            position = end
            continue
        if literals:
            raw_string_start = RAW_STRING_START.match(text, position)
            if raw_string_start and (position == 0 or not is_identifier_character(text[position - 1])):
                closing = '"' + raw_string_start.group(1)
                end = text.find(closing, raw_string_start.end())
                end = text_length if end < 0 else end + len(closing)
                spans.append(('string', position, end))
                position = end
                continue
            if character == '"':
                end = position + 1
                while end < text_length and text[end] != '"':
                    end += 2 if text[end] == '\\' else 1
                end = min(end + 1, text_length)
                spans.append(('string', position, end))
                position = end
                continue
            if character == "'":
                if position + 1 < text_length and text[position + 1] == '\\':
                    end = text.find("'", position + 3)
                    end = text_length if end < 0 else end + 1
                    spans.append(('char', position, end))
                    position = end
                    continue
                if position + 2 < text_length and text[position + 2] == "'":
                    spans.append(('char', position, position + 3))
                    position += 3
                    continue
        position += 1
    return spans
