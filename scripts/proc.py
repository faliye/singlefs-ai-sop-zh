#!/usr/bin/env python3
# admission: always 找、等、停进程，每次调的时候进程表都不一样
# run-condition: check test -d /proc :: 没有 /proc：proc.py 只在 Linux 上用
"""找进程、按 pid 等进程、按 pid 停进程：替掉 `pgrep -f` / `pkill -f` / `killall`。

`pgrep -f` / `pkill -f` 拿模式串比整条命令行，发出命令的 shell 自己也带着那个模式串：等待循环永远不退出，
杀进程会连自己一起杀（实测；rules/command-safety.md）。这里三件事都按 pid 办：

    proc.py find 可执行文件名 [--argument 参数]   # 列出进程：可执行文件名（argv[0] 或 /proc/<pid>/exe 的文件名）逐字相等，
                                                  # 给了 --argument 时还要有一个参数逐字等于它（或文件名等于它的文件名）；
                                                  # 发出这条命令的那一支进程树（自己与全部祖先）一律不列
    proc.py wait 进程号… --timeout 秒 [--interval 秒]  # 等这几个进程都退出；超时退出码 3 并列出还活着的（--timeout 必给）
    proc.py stop 进程号 [--grace 秒]               # 先 TERM，过 grace 秒还在就 KILL；自己与祖先拒绝停。
                                                  # 给的是线程号时，先按 /proc/<号>/status 的 Tgid 换成它所在的进程号再判、再停
    proc.py --selftest                           # 起几个 sleep 与一个多线程的 python 走一遍；PROC_BREAK 设着时必须判红（开关表见 BREAK_SWITCHES）

PROC_BREAK 只给 --selftest 用：值不在 BREAK_SWITCHES 里拒绝；find、wait、stop 时设着也拒绝（退 2）。
自证里另起的 proc.py 子进程带 --selftest-child 参数，只有它照开关弄坏判据。

自己起的进程用 `$!` 记下、`wait` 等；这个脚本给「进程不是自己起的、或 pid 没记下来」时用：先 `find` 拿 pid，再 `wait` / `stop`。

退出码：0 成；1 自证不过；2 参数错或拒绝（停自己、停祖先、进程号不存在、PROC_BREAK 设错或不在自证里设着）；3 等超时。
"""
import argparse
import os
import signal
import subprocess
import sys
import time
# 开跑之前先判准入与运行条件（rules/preflight-discipline.md）；不写 __pycache__：门禁跑到一半冒出一个未跟踪的目录，「工作区跑的过程中没变」就对不上
sys.dont_write_bytecode = True
sys.path.insert(0, os.path.dirname(os.path.realpath(__file__)))
from preflight import preflight  # noqa: E402

BREAK_ENVIRONMENT_VARIABLE = "PROC_BREAK"
ENABLED_BREAK_SWITCH = os.environ.get(BREAK_ENVIRONMENT_VARIABLE, "")
# 弄坏开关 → 打开后自证必须红在哪一项
BREAK_SWITCHES = {
    "ancestors": "find 列出了发出这条命令的进程自己",
    "timeout": "秒没返回",
    "stopself": "stop 停自己的祖先应当拒绝",
    "thread-ids": "stop 停祖先的线程应当拒绝",
}
SELFTEST_CHILD_ARGUMENT = "--selftest-child"
WAIT_HARD_TIMEOUT_SECONDS = 3


def ancestor_process_ids():
    """自己与全部祖先的进程号。"""
    found, current = set(), os.getpid()
    while current and current not in found:
        found.add(current)
        try:
            with open(f"/proc/{current}/stat") as handle:
                current = int(handle.read().rsplit(")", 1)[1].split()[1])
        except (OSError, ValueError, IndexError):
            break
    return found


def arguments_of(process_id):
    try:
        with open(f"/proc/{process_id}/cmdline", "rb") as handle:
            return [argument_bytes.decode(errors="replace") for argument_bytes in handle.read().split(b"\0") if argument_bytes]
    except OSError:
        return []


def executable_name_of(process_id, arguments):
    names = set()
    if arguments:
        names.add(os.path.basename(arguments[0]))
    try:
        names.add(os.path.basename(os.readlink(f"/proc/{process_id}/exe")))
    except OSError:
        pass
    return names


def thread_group_id(task_id):
    """线程号所在进程的进程号（/proc/<号>/status 的 Tgid）；给的就是进程号时等于它自己；读不出是 None。"""
    try:
        with open(f"/proc/{task_id}/status") as handle:
            for status_line in handle:
                if status_line.startswith("Tgid:"):
                    return int(status_line.split()[1])
    except (OSError, ValueError, IndexError):
        return None
    return None


def is_alive(process_id):
    try:
        with open(f"/proc/{process_id}/stat") as handle:
            return handle.read().rsplit(")", 1)[1].split()[0] != "Z"
    except (OSError, IndexError):
        return False


def find(executable_name, argument):
    excluded = set() if ENABLED_BREAK_SWITCH == "ancestors" else ancestor_process_ids()
    matches = []
    for process_table_entry_name in os.listdir("/proc"):
        if not process_table_entry_name.isdigit() or int(process_table_entry_name) in excluded:
            continue
        process_id = int(process_table_entry_name)
        arguments = arguments_of(process_id)
        if not arguments or executable_name not in executable_name_of(process_id, arguments):
            continue
        if argument is not None and not any(process_argument == argument or os.path.basename(process_argument) == os.path.basename(argument) for process_argument in arguments[1:]):
            continue
        matches.append((process_id, arguments))
    return sorted(matches)


def wait(process_ids, timeout_seconds, interval_seconds):
    deadline = time.monotonic() + timeout_seconds
    while True:
        alive = [process_id for process_id in process_ids if is_alive(process_id)]
        if not alive:
            return []
        if ENABLED_BREAK_SWITCH != "timeout" and time.monotonic() >= deadline:
            return alive
        time.sleep(min(interval_seconds, max(0.05, deadline - time.monotonic())))


def stop(task_id, grace_seconds):
    """→ (结果, 实际停的进程号)。线程号先换成所在的进程号：信号本来就投给整个进程，祖先也按进程号比。"""
    process_id = task_id if ENABLED_BREAK_SWITCH == "thread-ids" else (thread_group_id(task_id) or task_id)
    if process_id in ancestor_process_ids() and ENABLED_BREAK_SWITCH != "stopself":
        return "refused", process_id
    if not is_alive(process_id):
        return "missing", process_id
    os.kill(process_id, signal.SIGTERM)
    if not wait([process_id], grace_seconds, 0.1):
        return "terminated", process_id
    os.kill(process_id, signal.SIGKILL)
    return ("killed" if not wait([process_id], 5, 0.1) else "still-alive"), process_id


# 自证里起的多线程 python：起一个线程、把它的线程号打出来，等标准输入关掉再退出
THREADED_HOLDER_CODE = """import sys, threading
ready = threading.Event()
def hold():
    print(threading.get_native_id(), flush=True)
    ready.set()
    sys.stdin.read()
threading.Thread(target=hold, daemon=True).start()
ready.wait(10)
sys.stdin.read()
"""
# 自证里起的多线程 python，再让它的子进程 proc.py 去停它自己的一个线程：那个线程所在的进程是 proc.py 的祖先
ANCESTOR_THREAD_CODE = """import subprocess, sys, threading
ready, release, holder = threading.Event(), threading.Event(), {}
def hold():
    holder["id"] = threading.get_native_id()
    ready.set()
    release.wait(30)
threading.Thread(target=hold, daemon=True).start()
ready.wait(10)
stop_run = subprocess.run([sys.executable, sys.argv[1], "--selftest-child", "stop", str(holder["id"]), "--grace", "1"], capture_output=True, text=True)
print(f"exit={stop_run.returncode}", flush=True)
release.set()
"""


SELFTEST_CHECK_COUNT = 8


def selftest():
    failures = []
    # 参数带本进程号：几份自证同时跑时（几个语言仓并行跑 selftest），写死的话 find 会列出别的那份起的 sleep，两份一起判红（实测）
    marker = f"4242.{os.getpid()}"
    sleepers = [subprocess.Popen(["sleep", marker]) for _ in range(2)]
    # 等超时与停进程两项都拿这一个；另一个只给 find 凑「列出全部」的数
    sleeper_to_wait_and_stop = sleepers[0]
    try:
        sleep_process_ids_found = [process_id for process_id, _ in find("sleep", marker)]
        if sorted(sleep_process_ids_found) != sorted(process.pid for process in sleepers):
            failures.append(f"find sleep --argument {marker} 应当正好列出起的两个 sleep {[sleeper.pid for sleeper in sleepers]}，实际 {sleep_process_ids_found}")
        python_process_ids_found = [process_id for process_id, _ in find(os.path.basename(sys.executable), None)]
        if os.getpid() in python_process_ids_found:
            failures.append("find 列出了发出这条命令的进程自己（祖先那一支应当排除）")
        # 超时那一项在子进程里跑、外面套硬超时：破坏开关打开时 wait 不会自己返回，不能把自证挂死。
        # 正常 0.3 秒加起解释器就返回，WAIT_HARD_TIMEOUT_SECONDS 给的是十倍的余量
        try:
            wait_timeout_run = subprocess.run([sys.executable, os.path.abspath(__file__), SELFTEST_CHILD_ARGUMENT, "wait", str(sleeper_to_wait_and_stop.pid), "--timeout", "0.3", "--interval", "0.05"],
                                              capture_output=True, text=True, timeout=WAIT_HARD_TIMEOUT_SECONDS)
            if wait_timeout_run.returncode != 3:
                failures.append(f"wait 在进程还活着时应当超时退出码 3，实际 {wait_timeout_run.returncode}")
        except subprocess.TimeoutExpired:
            failures.append(f"wait 给了 --timeout 0.3 却 {WAIT_HARD_TIMEOUT_SECONDS} 秒没返回")
        outcome, _ = stop(sleeper_to_wait_and_stop.pid, 2)
        sleeper_to_wait_and_stop.wait()
        if outcome not in ("terminated", "killed"):
            failures.append(f"stop 应当停掉 sleep，实际 {outcome}")
        if wait([sleeper_to_wait_and_stop.pid], 2, 0.05) != []:
            failures.append("停掉之后 wait 应当立刻返回")
        # 拒绝停祖先：让 proc.py 去停一次性的 bash（它的父进程）。破坏开关打开时停掉的只是这个 bash，
        # 不是跑自证的那一支（实测：拿真的 getppid 试，把调用它的 shell 一起停了）
        stop_ancestor_run = subprocess.run(["bash", "-c", f'"{sys.executable}" "{os.path.abspath(__file__)}" {SELFTEST_CHILD_ARGUMENT} stop $$ --grace 1; echo "exit=$?"'],
                                           capture_output=True, text=True, timeout=30)
        if "exit=2" not in stop_ancestor_run.stdout:
            failures.append(f"stop 停自己的祖先应当拒绝（退出码 2），实际输出 {stop_ancestor_run.stdout.strip()[:80]!r}、bash 退出码 {stop_ancestor_run.returncode}")
        # 拒绝停祖先的线程：线程号不在祖先的进程号里，要先换成所在的进程号再比。
        # 弄坏开关打开时信号投给的是这里自己起的那个 python，不碰别的进程
        stop_ancestor_thread_run = subprocess.run([sys.executable, "-c", ANCESTOR_THREAD_CODE, os.path.abspath(__file__)],
                                                  capture_output=True, text=True, timeout=30)
        if "exit=2" not in stop_ancestor_thread_run.stdout:
            failures.append(f"stop 停祖先的线程应当拒绝（退出码 2），实际输出 {stop_ancestor_thread_run.stdout.strip()[:80]!r}、"
                            f"python 退出码 {stop_ancestor_thread_run.returncode}")
        # 给别的进程的线程号：换成它所在的进程号停掉（这里自己起的多线程 python）
        threaded_holder = subprocess.Popen([sys.executable, "-c", THREADED_HOLDER_CODE], stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True)
        try:
            holder_thread_id = int(threaded_holder.stdout.readline())
            thread_outcome, stopped_process_id = stop(holder_thread_id, 2)
            threaded_holder.wait(timeout=10)
            if thread_outcome not in ("terminated", "killed") or stopped_process_id != threaded_holder.pid:
                failures.append(f"stop 给线程号 {holder_thread_id} 应当停掉它所在的进程 {threaded_holder.pid}，实际 {thread_outcome}、停的是 {stopped_process_id}")
        finally:
            if threaded_holder.poll() is None:
                threaded_holder.kill()
                threaded_holder.wait()
    finally:
        for process in sleepers:
            if process.poll() is None:
                process.kill()
                process.wait()
    for failure in failures:
        print(f"  ✗ 自证：{failure}")  # gate-lint:detail
    if failures:
        print("    → 看 find() 的祖先排除、wait() 的超时与 stop() 的祖先拒绝；PROC_BREAK 设着的话这里本来就该红")
        return 1
    print(f"  ✓ proc.py 自证通过：find 按可执行文件名加参数逐字找、不列自己那一支，wait 到点超时、进程没了立刻返回，"
          f"stop 停得掉、停祖先拒绝、线程号换成进程号再判（查了 {SELFTEST_CHECK_COUNT} 项）")
    return 0


def main():
    if ENABLED_BREAK_SWITCH and ENABLED_BREAK_SWITCH not in BREAK_SWITCHES:
        print(f"  ✗ {BREAK_ENVIRONMENT_VARIABLE} 的值不认：{ENABLED_BREAK_SWITCH}")
        print(f"    → 怎么办：只认 {'、'.join(BREAK_SWITCHES)}；不是在自证里弄坏判据的话，不要设这个变量。")
        return 2
    if len(sys.argv) >= 2 and sys.argv[1] == "--selftest":
        return selftest()
    command_arguments = sys.argv[1:]
    if command_arguments[:1] == [SELFTEST_CHILD_ARGUMENT]:
        command_arguments = command_arguments[1:]
    elif ENABLED_BREAK_SWITCH:
        print(f"  ✗ {BREAK_ENVIRONMENT_VARIABLE}={ENABLED_BREAK_SWITCH} 设着：弄坏开关只给 --selftest 用，开着它找、等、停都可能弄错进程")
        print(f"    → 怎么办：去掉这个环境变量（unset {BREAK_ENVIRONMENT_VARIABLE}）再跑。")
        return 2
    parser = argparse.ArgumentParser(description="找进程、按 pid 等进程、按 pid 停进程（替掉 pgrep -f / pkill -f / killall）")
    subcommand_parsers = parser.add_subparsers(dest="command", required=True)
    find_command = subcommand_parsers.add_parser("find")
    find_command.add_argument("executable_name")
    find_command.add_argument("--argument")
    wait_command = subcommand_parsers.add_parser("wait")
    wait_command.add_argument("process_ids", nargs="+", type=int)
    wait_command.add_argument("--timeout", type=float, required=True)
    wait_command.add_argument("--interval", type=float, default=5)
    stop_command = subcommand_parsers.add_parser("stop")
    stop_command.add_argument("process_id", type=int)
    stop_command.add_argument("--grace", type=float, default=10)
    arguments = parser.parse_args(command_arguments)
    if arguments.command == "find":
        for process_id, process_arguments in find(arguments.executable_name, arguments.argument):
            print(process_id, " ".join(process_arguments)[:200])
        return 0
    if arguments.command == "wait":
        alive = wait(arguments.process_ids, arguments.timeout, arguments.interval)
        if alive:
            print(f"  ✗ 等了 {arguments.timeout:g} 秒，这些进程还在：{alive}")
            print("    → 怎么办：看它在不在动（ps -o pid,etimes,time,args -p 进程号），在动就再等一次；不动就报给调度的一方定，不自己停；报了之后调度的一方没有响应，可以终止它（proc.py stop 进程号）")
            return 3
        print(f"  ✓ {arguments.process_ids} 都已退出")
        return 0
    outcome, stopped_process_id = stop(arguments.process_id, arguments.grace)
    if stopped_process_id != arguments.process_id:
        print(f"  {arguments.process_id} 是线程号，所在的进程是 {stopped_process_id}：按进程 {stopped_process_id} 判、停")
    if outcome == "refused":
        print(f"  ✗ {stopped_process_id} 是发出这条命令的进程自己或它的祖先，不停")
        print("    → 怎么办：先 ps -eo pid,ppid,etimes,cmd 看清要停的是哪一个，再给它的进程号")
        return 2
    if outcome == "missing":
        print(f"  ✗ {arguments.process_id} 已经不在了")
        print("    → 怎么办：它可能已经跑完；用 proc.py find 或 ps 再核一次要停的是不是这个号")
        return 2
    print(f"  ✓ {stopped_process_id}：{outcome}")
    return 0 if outcome in ("terminated", "killed") else 2


if __name__ == "__main__":
    preflight(__file__)
    sys.exit(main())
