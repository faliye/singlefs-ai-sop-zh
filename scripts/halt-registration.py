#!/usr/bin/env python3
# gate-similar: session-number-title.py 同样挂 UserPromptSubmit、读 Claude Code 的会话登记，读登记、找祖先进程的几个函数直接载入它的，不另抄一份；它改会话标题，这一道把登记挪走与挪回，触发的提示也不同
# gate-similar: message-target.py 同样读会话登记、判 pid 活没活，但它在发消息之前判对象，不改登记
# gate-overlap:copy-kept message-target.py 相同的是载入共用库、退出码常量与自证收尾那几段；每份 python 钩子判定各带一份，读钩子输入与会话登记已经抽进 session-transcript.py 与 session-number-title.py
# gate-overlap:copy-kept courtesy-phrase.py 相同的是载入共用库与退出码常量那几段，理由同 message-target.py 那一行
# gate-overlap:copy-kept unanswered-message.py 相同的是载入共用库与退出码常量那几段，理由同 message-target.py 那一行
# gate-overlap:copy-kept session-checks.py 相同的是载入共用库与退出码常量那几段，理由同 message-target.py 那一行
# admission: always Claude Code 在每次提交提示与调技能之前调它，终止与醒来要当场做
# run-condition: none 只读钩子从标准输入给的 JSON、改 Claude Code 的会话登记目录与留底目录、读 /proc、只用 python 标准库
"""终止的会话不留在别的会话的会话列表里，用户直接输入时再回到列表（skills/halt/SKILL.md）。

用法：
    halt-registration.py --hook       # 从标准输入读 Claude Code UserPromptSubmit 或 PreToolUse（Skill）钩子的 JSON
    halt-registration.py --selftest   # 自证：整条钩子路径逐个判；再逐个打开弄坏开关另起子进程跑自证

终止（挪走登记）：
  PreToolUse 调 Skill、skill 是 halt（或 `<前缀>:halt`）；或者 UserPromptSubmit 的提示是 `/halt` 起头的斜杠命令。
  子 agent 里（输入带 agent_id）调的不动：登记是主会话的，子 agent 终止不该把主会话撤下。
  在会话登记目录（$CLAUDE_CONFIG_DIR/sessions）里找祖先进程的 <pid>.json，sessionId 与这一次的 session_id 相同才动：
  先整份写进留底目录（$CLAUDE_CONFIG_DIR/halted-sessions/<pid>.json），再从登记目录删掉。
  ListAgents 与 message-target-guard 都读登记目录，删掉之后别的会话列不出、发不到这个会话。
醒来（挪回登记）：
  UserPromptSubmit 的提示不是 /halt、也不是别的会话与子 agent 的消息、跨会话的通知、系统通知与本地命令的输出
  （<cross-session-message、<agent-message、[Cross-session、<task-notification、<local-command- 这一类起头的，认法在 session-transcript.py 的 NOT_FROM_USER），
  就把留底目录里 sessionId 相同的那一份挪回登记目录。进程已经退出、或 procStart 对不上（pid 被别的进程重用了）的，只删留底不挪回；
  登记目录里已经有这个 pid 的登记（Claude Code 自己写回了）的，也只删留底。
退出码：做了或不用做 0；输入不对、找不到自己的登记、读写失败 1（不拦，stderr 留一行原因）。
  PreToolUse 上退 2 会挡掉终止技能，UserPromptSubmit 上退 2 会挡掉用户的提示，所以这一道从不退 2。

够不着的：Claude Code 在别的时机（重命名、压缩、恢复会话）会不会自己重建登记，只验过一次「这一轮收尾、状态从 busy 变成 idle」不会重建；
  重建了就回到列表里，和没有这道钩子一样。别的会话的消息会不会触发 UserPromptSubmit 没验过，这里按会触发来防。
登记目录可由 SESSION_NUMBER_TITLE_REGISTRY_DIRECTORY 改，留底目录可由 HALT_REGISTRATION_BACKUP_DIRECTORY 改（自证用）。

HALT_REGISTRATION_BREAK=<开关名> 打开一个弄坏开关（自证专用，钩子里不许设），开关表见 BREAK_SWITCHES。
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
SESSION_NUMBER_TITLE = load_package_module("session_number_title", "session-number-title.py")

EXIT_PASS = 0
EXIT_NOT_DONE = 1
BREAK_ENVIRONMENT_VARIABLE = "HALT_REGISTRATION_BREAK"
# 弄坏开关 → 打开后自证必须红在哪个样本上
BREAK_SWITCHES = {
    "peer-message-wakes": "别的会话的消息不挪回",
    "foreign-registration-removed": "sessionId 对不上的登记不动",
    "dead-process-restored": "进程已经退出的只删留底",
    "subagent-halt-unregisters": "子 agent 里调 halt 技能不动",
}

# 终止与「用户直接输入」的认法与收工钩子共用一份（session-transcript.py）
HALT_SKILL = SESSION_TRANSCRIPT.HALT_SKILL
HALT_COMMAND = SESSION_TRANSCRIPT.HALT_COMMAND


def break_switch() -> str:
    return os.environ.get(BREAK_ENVIRONMENT_VARIABLE, "")


def backup_directory() -> str:
    override = os.environ.get("HALT_REGISTRATION_BACKUP_DIRECTORY")
    if override:
        return override
    config_directory = os.environ.get("CLAUDE_CONFIG_DIR") or os.path.join(os.path.expanduser("~"), ".claude")
    return os.path.join(config_directory, "halted-sessions")


def process_start(pid) -> str | None:
    """/proc/<pid>/stat 的第 22 个字段（进程起来的时刻），Claude Code 登记里的 procStart 记的就是它；进程不在是 None。"""
    try:
        with open(f"/proc/{int(pid)}/stat", encoding="utf-8") as stat_file:
            return stat_file.read().rsplit(")", 1)[1].split()[19]
    except (OSError, ValueError, IndexError, TypeError):
        return None


def write_atomically(path: str, registration: dict) -> None:
    directory = os.path.dirname(path)
    descriptor, temporary_path = tempfile.mkstemp(dir=directory, prefix=".halt-registration-", suffix=".tmp")
    try:
        with os.fdopen(descriptor, "w", encoding="utf-8") as handle:
            json.dump(registration, handle, ensure_ascii=False)
        os.replace(temporary_path, path)
    except BaseException:
        if os.path.exists(temporary_path):
            os.unlink(temporary_path)
        raise


def unregister(session_id: str) -> int:
    registry = SESSION_NUMBER_TITLE.registry_directory()
    for pid in SESSION_NUMBER_TITLE.ancestor_pids():
        path = os.path.join(registry, f"{pid}.json")
        registration = SESSION_NUMBER_TITLE.read_registration(path)
        if registration is None:
            continue
        if registration.get("sessionId") != session_id and break_switch() != "foreign-registration-removed":
            continue
        try:
            os.makedirs(backup_directory(), exist_ok=True)
            write_atomically(os.path.join(backup_directory(), f"{pid}.json"), registration)
            os.unlink(path)
        except OSError as error:
            print(f"halt-registration：挪走登记 {path} 失败（{error}），这个会话还留在会话列表里", file=sys.stderr)
            return EXIT_NOT_DONE
        return EXIT_PASS
    print(f"halt-registration：登记目录 {registry} 里没有祖先进程的、sessionId 是 {session_id!r} 的登记，没挪", file=sys.stderr)
    return EXIT_NOT_DONE


def restore(session_id: str) -> int:
    directory = backup_directory()
    try:
        names = sorted(name for name in os.listdir(directory) if name.endswith(".json"))
    except FileNotFoundError:
        return EXIT_PASS
    except OSError as error:
        print(f"halt-registration：读不了留底目录 {directory}（{error}），没挪回", file=sys.stderr)
        return EXIT_NOT_DONE
    exit_code = EXIT_PASS
    for name in names:
        backup_path = os.path.join(directory, name)
        registration = SESSION_NUMBER_TITLE.read_registration(backup_path)
        if registration is None or registration.get("sessionId") != session_id:
            continue
        registry_path = os.path.join(SESSION_NUMBER_TITLE.registry_directory(), name)
        started = process_start(registration.get("pid"))
        same_process = started is not None and str(registration.get("procStart") or started) == started
        try:
            if (same_process or break_switch() == "dead-process-restored") and not os.path.exists(registry_path):
                write_atomically(registry_path, registration)
            os.unlink(backup_path)
        except OSError as error:
            print(f"halt-registration：挪回登记 {registry_path} 失败（{error}），留底还在 {backup_path}", file=sys.stderr)
            exit_code = EXIT_NOT_DONE
    return exit_code


def judge_hook(hook_text: str) -> int:
    hook_input = SESSION_TRANSCRIPT.hook_input_object(hook_text)
    if hook_input is None:
        print("halt-registration：钩子输入不是 JSON 对象，这一次没做", file=sys.stderr)
        return EXIT_NOT_DONE
    session_id = hook_input.get("session_id")
    if not isinstance(session_id, str) or not session_id:
        print("halt-registration：钩子输入里没有 session_id，这一次没做", file=sys.stderr)
        return EXIT_NOT_DONE
    event = hook_input.get("hook_event_name")
    if event == "PreToolUse":
        tool_input = hook_input.get("tool_input") if isinstance(hook_input.get("tool_input"), dict) else {}
        if hook_input.get("agent_id") and break_switch() != "subagent-halt-unregisters":
            return EXIT_PASS
        if hook_input.get("tool_name") == "Skill" and HALT_SKILL.match(str(tool_input.get("skill") or "")):
            return unregister(session_id)
        return EXIT_PASS
    if event == "UserPromptSubmit":
        prompt = hook_input.get("prompt") if isinstance(hook_input.get("prompt"), str) else ""
        if HALT_COMMAND.match(prompt):
            return unregister(session_id)
        if not SESSION_TRANSCRIPT.is_direct_user_input(prompt) and break_switch() != "peer-message-wakes":
            return EXIT_PASS
        return restore(session_id)
    return EXIT_PASS


OWN = "11111111-2222-3333-4444-555555555555"
OTHER = "66666666-2222-3333-4444-555555555555"


def skill_call(skill: str, session_id: str = OWN, agent_id: str = "") -> str:
    hook_input = {"hook_event_name": "PreToolUse", "session_id": session_id, "tool_name": "Skill", "tool_input": {"skill": skill}}
    if agent_id:
        hook_input["agent_id"] = agent_id
    return json.dumps(hook_input)


def prompt_submit(prompt: str, session_id: str = OWN) -> str:
    return json.dumps({"hook_event_name": "UserPromptSubmit", "session_id": session_id, "prompt": prompt}, ensure_ascii=False)


PEER_MESSAGE = 'Another Claude session sent a message:\n<cross-session-message from="uds:/x.sock" from-name="(85) 门禁">\n问一处\n</cross-session-message>'


def run_hook_cases() -> list:
    """整条钩子路径：每个样本在一份新的登记目录与留底目录上跑，给定前后两边各有哪几份文件，比退出码与跑完之后的文件。"""
    own_pid = os.getpid()
    own_start = process_start(own_pid)
    registration = {"pid": own_pid, "sessionId": OWN, "procStart": own_start, "name": "(85) 门禁"}
    dead = {"pid": 0, "sessionId": OWN, "procStart": "1", "name": "(85) 门禁"}
    reused = dict(registration, procStart="1")
    foreign = dict(registration, sessionId=OTHER)
    own_name = f"{own_pid}.json"
    # 样本：(样本名, 钩子输入, 登记目录里先有的, 留底目录里先有的, 期望退出码, 跑完登记目录里有的, 跑完留底目录里有的)
    cases = (
        ("调 halt 技能挪走登记", skill_call("halt"), {own_name: registration}, {}, EXIT_PASS, {}, {own_name: registration}),
        ("带前缀的 halt 技能照样挪", skill_call("demo:halt"), {own_name: registration}, {}, EXIT_PASS, {}, {own_name: registration}),
        ("斜杠命令 /halt 挪走登记", prompt_submit("/halt"), {own_name: registration}, {}, EXIT_PASS, {}, {own_name: registration}),
        ("command-name 包着的 /halt 照样挪", prompt_submit("<command-name>/halt</command-name>"), {own_name: registration}, {},
         EXIT_PASS, {}, {own_name: registration}),
        ("别的技能不动", skill_call("gate"), {own_name: registration}, {}, EXIT_PASS, {own_name: registration}, {}),
        ("/halting 不算 /halt", prompt_submit("/halting"), {own_name: registration}, {}, EXIT_PASS, {own_name: registration}, {}),
        ("sessionId 对不上的登记不动", skill_call("halt"), {own_name: foreign}, {}, EXIT_NOT_DONE, {own_name: foreign}, {}),
        ("用户直接输入挪回登记", prompt_submit("接着做"), {}, {own_name: registration}, EXIT_PASS, {own_name: registration}, {}),
        ("别的会话的消息不挪回", prompt_submit(PEER_MESSAGE), {}, {own_name: registration}, EXIT_PASS, {}, {own_name: registration}),
        ("子 agent 里调 halt 技能不动", skill_call("halt", agent_id="a1"), {own_name: registration}, {}, EXIT_PASS, {own_name: registration}, {}),
        ("子 agent 的消息不挪回", prompt_submit('<agent-message from="a53">\n做完了\n</agent-message>'), {}, {own_name: registration},
         EXIT_PASS, {}, {own_name: registration}),
        ("跨会话的空闲通知不挪回", prompt_submit('[Cross-session idle notice] "uds:/x.sock", went idle'), {}, {own_name: registration},
         EXIT_PASS, {}, {own_name: registration}),
        ("本地命令的输出不挪回", prompt_submit("<local-command-stdout>Compacted</local-command-stdout>"), {}, {own_name: registration},
         EXIT_PASS, {}, {own_name: registration}),
        ("任务通知不挪回", prompt_submit("<task-notification>\n<task-id>b1</task-id>\n</task-notification>"), {},
         {own_name: registration}, EXIT_PASS, {}, {own_name: registration}),
        ("进程已经退出的只删留底", prompt_submit("接着做"), {}, {"0.json": dead}, EXIT_PASS, {}, {}),
        ("pid 被重用的只删留底", prompt_submit("接着做"), {}, {own_name: reused}, EXIT_PASS, {}, {}),
        ("登记已经写回的只删留底", prompt_submit("接着做"), {own_name: dict(registration, status="busy")}, {own_name: registration},
         EXIT_PASS, {own_name: dict(registration, status="busy")}, {}),
        ("别的会话的留底不动", prompt_submit("接着做", OTHER), {}, {own_name: registration}, EXIT_PASS, {}, {own_name: registration}),
        ("没有留底什么都不做", prompt_submit("接着做"), {}, {}, EXIT_PASS, {}, {}),
        ("输入不是 JSON 对象做不了", "[1]", {}, {}, EXIT_NOT_DONE, {}, {}),
    )
    misjudged_cases = []
    for case_name, hook_text, registry_before, backup_before, expected_exit, registry_after, backup_after in cases:
        with tempfile.TemporaryDirectory() as scratch_directory:
            registry = os.path.join(scratch_directory, "sessions")
            backup = os.path.join(scratch_directory, "halted-sessions")
            for directory, files in ((registry, registry_before), (backup, backup_before)):
                os.makedirs(directory)
                for name, content in files.items():
                    with open(os.path.join(directory, name), "w", encoding="utf-8") as handle:
                        json.dump(content, handle, ensure_ascii=False)
            environment = dict(os.environ, SESSION_NUMBER_TITLE_REGISTRY_DIRECTORY=registry, HALT_REGISTRATION_BACKUP_DIRECTORY=backup)
            hook_run = subprocess.run([sys.executable, os.path.abspath(__file__), "--hook"], input=hook_text,
                                      capture_output=True, text=True, check=False, env=environment)
            actual = (hook_run.returncode, directory_contents(registry), directory_contents(backup))
            expected = (expected_exit, registry_after, backup_after)
            if actual != expected:
                misjudged_cases.append((case_name, expected, actual))
    return misjudged_cases, len(cases)


def directory_contents(directory: str) -> dict:
    contents = {}
    for name in sorted(os.listdir(directory)):
        contents[name] = SESSION_NUMBER_TITLE.read_registration(os.path.join(directory, name))
    return contents


def selftest() -> int:
    misjudged_cases, case_count = run_hook_cases()
    exit_code = BREAK_SWITCH_SELFTEST.finish_selftest(__file__, BREAK_ENVIRONMENT_VARIABLE, BREAK_SWITCHES, misjudged_cases,
                                                      case_count, "unregister / restore / judge_hook")
    if exit_code is not None:
        return exit_code
    print(f"  ✓ halt-registration 自证：{case_count} 条钩子路径判得对；{len(BREAK_SWITCHES)} 个弄坏开关逐个打开，各自红在点名的样本上")
    return 0


def main(arguments: list) -> int:
    if arguments == ["--hook"]:
        return judge_hook(sys.stdin.read())
    if arguments == ["--selftest"]:
        return selftest()
    print("  ✗ 用法：halt-registration.py --hook（从标准输入读钩子 JSON），或 halt-registration.py --selftest")
    print("     → 怎么办：钩子里由 scripts/claude-hooks/halt-registration.sh 起它；改了这份脚本先跑 --selftest。")
    return 2


if __name__ == "__main__":
    preflight(__file__)
    sys.exit(main(sys.argv[1:]))
