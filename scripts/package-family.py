#!/usr/bin/env python3
"""本包的 family 名、它装进项目后的副本目录、本包的语言、一份文件按后缀算的语言，与一段文字是不是用本包的语言写的：只在这一处算。

family 读本包自己的 I18N（`family=` 那一行），不从项目里猜路径去找；install.sh 把副本装在项目的 `.claude/<family>/` 下。
I18N 读不到时取本包目录的真实名字：装进项目的副本，目录名就是 family。

不单独跑，由别的脚本按路径载入（preflight.py 的 load_package_module），函数照原名调。
"""
import os
import re
import sys

# 不写 __pycache__：避免门禁跑的过程中生成未跟踪文件
sys.dont_write_bytecode = True

PACKAGE_ROOT = os.path.dirname(os.path.dirname(os.path.realpath(__file__)))


def package_family():
    try:
        with open(os.path.join(PACKAGE_ROOT, 'I18N'), encoding='utf-8') as i18n_file:
            for line in i18n_file:
                if line.startswith('family='):
                    family = line.split('=', 1)[1].strip()
                    if family:
                        return family
    except OSError:
        pass
    return os.path.basename(PACKAGE_ROOT)


def package_language():
    """本包的语言：I18N 的 `this=` 那一行，读不到按 zh。"""
    try:
        with open(os.path.join(PACKAGE_ROOT, 'I18N'), encoding='utf-8') as i18n_file:
            for line in i18n_file:
                if line.startswith('this='):
                    language = line.split('=', 1)[1].strip()
                    if language:
                        return language
    except OSError:
        pass
    return 'zh'


LANGUAGE_BY_SUFFIX = {'.zh.md': 'zh', '.en.md': 'en', '.ja.md': 'ja'}


def file_language(path):
    """一份文件的语言：按语言后缀认，不带后缀的算本包的语言。编号的登记位与引用按它分组（doc-lint.sh 的 kb_file_language 同一个判法）。"""
    for suffix, language in LANGUAGE_BY_SUFFIX.items():
        if path.endswith(suffix):
            return language
    return package_language()


def installed_package_directory():
    """副本在项目里的位置，相对项目根、带结尾斜杠。"""
    return '.claude/' + package_family() + '/'


# 一段文字是不是用本包的语言写的（rules/communication-discipline.md「回复与消息用本包的语言」）。
# 逐行判；判之前去掉不算语言的部分：代码块、反引号、「」与引号里的、网址、路径与带 . _ / 的标识符、驼峰写的标识符（SessionStart）、Markdown 链接的目标。
#   外文字母：拉丁字母，以及西里尔、希腊、韩文与全角拉丁字母。
#   中文、日文的包：一行里外文字母不少于 LATIN_LETTERS_MINIMUM 个，而本包的字（中文算汉字，日文算汉字与假名）不到字母数的一成，就算没用本包的语言。
#   中文的包另外：一行里假名不少于 KANA_IN_CHINESE_MINIMUM 个，就算没用本包的语言（日文混进中文仓，汉字照样数得够）。
#   英文的包：一行里汉字、假名与别的非拉丁文字不少于 CJK_CHARACTERS_MINIMUM 个，而拉丁字母不到它的 3 倍，就算没用本包的语言。
LATIN_LETTERS_MINIMUM = 20
CJK_CHARACTERS_MINIMUM = 10
KANA_IN_CHINESE_MINIMUM = 5
LANGUAGE_FENCED_BLOCK = re.compile(r'(?ms)^\s*(```|~~~).*?^\s*\1\s*$')
LANGUAGE_IGNORED_SPANS = re.compile(
    r'`[^`\n]*`|「[^」\n]*」|“[^”\n]*”|"[^"\n]*"'
    r'|\]\([^)\n]*\)|https?://\S+'
    r'|[\w.@~-]*[/\\][\w.@/\\~-]*|\b\w+(?:[._-]\w+)+\b|\$\{?\w+\}?|--?\w[\w-]*'
    r'|\b[A-Za-z]*[a-z][A-Z][A-Za-z0-9]*\b')
LATIN_LETTER = re.compile(r'[A-Za-z]')
HAN_CHARACTER = re.compile(r'[\u3400-\u4dbf\u4e00-\u9fff\uf900-\ufaff]')
KANA_CHARACTER = re.compile(r'[\u3040-\u30ff]')
# 拉丁字母之外的外文字母：希腊、西里尔、韩文音节、全角拉丁字母
OTHER_SCRIPT_LETTER = re.compile(r'[\u0370-\u03ff\u0400-\u04ff\uac00-\ud7af\uff21-\uff3a\uff41-\uff5a]')


def package_characters(text, language):
    """本包的语言里的字数：中文数汉字，日文数汉字与假名。"""
    count = len(HAN_CHARACTER.findall(text))
    if language == 'ja':
        count += len(KANA_CHARACTER.findall(text))
    return count


def other_language_lines(text, language=None):
    """一段文字里没用本包的语言写的行（原样、去掉首尾空白）。language 不给时取本包的语言。"""
    language = language or package_language()
    found = []
    for line in LANGUAGE_FENCED_BLOCK.sub('', text).splitlines():
        judged = LANGUAGE_IGNORED_SPANS.sub(' ', line)
        latin_count = len(LATIN_LETTER.findall(judged))
        other_script_count = len(OTHER_SCRIPT_LETTER.findall(judged))
        if language == 'en':
            cjk_count = len(HAN_CHARACTER.findall(judged)) + len(KANA_CHARACTER.findall(judged)) + other_script_count
            if cjk_count >= CJK_CHARACTERS_MINIMUM and latin_count < cjk_count * 3:
                found.append(line.strip())
            continue
        foreign_letter_count = latin_count + other_script_count
        if foreign_letter_count >= LATIN_LETTERS_MINIMUM and package_characters(judged, language) * 10 < foreign_letter_count:
            found.append(line.strip())
        elif language == 'zh' and len(KANA_CHARACTER.findall(judged)) >= KANA_IN_CHINESE_MINIMUM:
            found.append(line.strip())
    return found


LANGUAGE_NAMES = {'zh': '中文', 'ja': '日文', 'en': '英文'}


def language_name(language=None):
    return LANGUAGE_NAMES.get(language or package_language(), language or package_language())
