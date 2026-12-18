#!/usr/bin/env python3
"""扫全仓源码的几道门禁共用的走法：从仓根往下取某几种后缀的文件，跳过冻结证据。

扫哪些：仓根那一层不以点开头的文件；仓根下的每个顶层目录，SKIP_TOP_DIRECTORIES（.git、node_modules、target、fixtures）与点开头的不扫，点开头里 `.claude` 起头的照扫；
往下走时 SKIPPED_DIRECTORY_NAMES（.git、target、node_modules、__pycache__）不进。
不扫：项目根 `.claude/doc-lint-exclude` 登记的目录（evidence-exclude.py 读），那是原样保存的证据；
每个登记目录里跳过了几个文件现数出来，交给调用方报进统计。

一次只看一个文件的调用方（钩子）用 is_walked_relative_path 判这个文件在不在上面的范围里。
后缀对得上、却不是普通文件的（坏软链接、指向目录的软链接）不交给调用方读，逐个记进 unreadable_paths，由调用方照「只跑了一部分」报。

调用方共用的两件小事也在这里：
  checked_repository_root(仓库根) → 仓库根在、是目录时返回解析过的路径；不在打 ✗ 与出路、返回 None，调用方退 2。
  repository_root_for_check(参数, 脚本名) → `--check [仓库根]` 的参数取仓库根（不给取 default_root），用法不对或仓库根不在时同上。
  report_not_run(说明) → 跳过的一项照 rules/show-me-test.md「只跑了一部分」报：打一行「本次未跑」，
    gate.sh 导出了 GATE_NOT_RUN_FILE 时往里追加一行（格式同 lib.sh 的 report_not_run），变量不在时不写。

不单独跑，由 relay-timing-lint.py、duplicate-definitions.py、code-length.py、code-name-lint.py（不走目录，用仓库根与 report_not_run）与 soft-links.py（只用 report_not_run）按路径载入（preflight.py 的 load_package_module），函数照原名调；
不给仓库根时判哪个仓（default_root）也在这里，两边一样。
"""
import dataclasses
import os
import pathlib
import subprocess
import sys

# 不写 __pycache__：避免门禁跑的过程中生成未跟踪文件
sys.dont_write_bytecode = True
sys.path.insert(0, os.path.dirname(os.path.realpath(__file__)))
from preflight import load_package_module  # noqa: E402
EVIDENCE_EXCLUDE = load_package_module("evidence_exclude", "evidence-exclude.py")

SKIP_TOP_DIRECTORIES = {".git", "node_modules", "target", "fixtures"}
SKIPPED_DIRECTORY_NAMES = (".git", "target", "node_modules", "__pycache__")


@dataclasses.dataclass
class SourceWalk:
    relative_paths: list        # 相对仓根、以 / 分隔，按目录序排好
    frozen_file_counts: dict    # 冻结证据目录 → 在里面跳过的、后缀对得上的文件数
    unreadable_paths: list = dataclasses.field(default_factory=list)  # 后缀对得上、却不是普通文件的（坏软链接这类），没交给调用方读


def scanned_top_directories(repository_root: pathlib.Path) -> tuple:
    entries = sorted(os.listdir(repository_root))
    return tuple(
        name for name in entries
        if (repository_root / name).is_dir() and name not in SKIP_TOP_DIRECTORIES and not name.startswith(".")
    ) + tuple(
        name for name in entries
        if (repository_root / name).is_dir() and name.startswith(".claude")
    )


def walk_source_files(repository_root: pathlib.Path, suffixes: tuple, root_files: bool = True) -> SourceWalk:
    """root_files=False 只给调用方的弄坏开关用：不收仓根那一层的文件。"""
    frozen_directories = EVIDENCE_EXCLUDE.frozen_evidence_directories(repository_root)
    frozen_file_counts = {directory: 0 for directory in frozen_directories}
    relative_paths, unreadable_paths = [], []
    if root_files:
        for name in sorted(os.listdir(repository_root)):
            if name.startswith(".") or not name.endswith(suffixes):
                continue
            if (repository_root / name).is_file():
                relative_paths.append(name)
            elif (repository_root / name).is_symlink():
                unreadable_paths.append(name)
    for top_directory in scanned_top_directories(repository_root):
        for directory, subdirectories, file_names in os.walk(repository_root / top_directory):
            subdirectories[:] = sorted(name for name in subdirectories if name not in SKIPPED_DIRECTORY_NAMES)
            for file_name in sorted(file_names):
                if not file_name.endswith(suffixes):
                    continue
                relative_path = (pathlib.Path(directory) / file_name).relative_to(repository_root).as_posix()
                frozen_directory = next((candidate for candidate in frozen_directories if relative_path.startswith(candidate + "/")), None)
                if frozen_directory is not None:
                    frozen_file_counts[frozen_directory] += 1
                    continue
                if not (pathlib.Path(directory) / file_name).is_file():
                    unreadable_paths.append(relative_path)
                    continue
                relative_paths.append(relative_path)
    return SourceWalk(relative_paths, frozen_file_counts, unreadable_paths)


def checked_repository_root(repository_root: pathlib.Path):
    """仓库根在、是目录 → 解析过的路径；否则打 ✗ 与出路，返回 None（调用方退 2）。"""
    if repository_root.is_dir():
        return repository_root.resolve()
    print(f"  ✗ 仓库根{'不是目录' if repository_root.exists() else '不存在'}：{repository_root}")
    print("     → 怎么办：给仓库的根目录，或者在仓里跑、不给参数（判当前目录所在的 git 仓）。")
    return None


def repository_root_for_check(arguments: list, script_name: str):
    """`--check [仓库根]` → 解析过的仓库根；用法不对、仓库根不在时打 ✗ 与出路，返回 None（调用方退 2）。"""
    if not arguments or arguments[0] != "--check" or len(arguments) > 2:
        print(f"  ✗ 用法：{script_name} --check [仓库根]，或 {script_name} --selftest")
        print("     → 怎么办：门禁里跑 --check，改了这份脚本先跑 --selftest。")
        return None
    return checked_repository_root(pathlib.Path(arguments[1]) if len(arguments) == 2 else default_root())


def report_not_run(description: str) -> None:
    """跳过的一项照「只跑了一部分」报：打一行，gate.sh 给了 GATE_NOT_RUN_FILE 时往里追加一行（变量不在时不写）。"""
    print(f"  ! 本次未跑（这不是通过）：{description}")
    not_run_file = os.environ.get("GATE_NOT_RUN_FILE", "")
    if not_run_file:
        with open(not_run_file, "a", encoding="utf-8", errors="backslashreplace") as not_run_handle:
            not_run_handle.write(description.replace("\n", " ") + "\n")


def is_walked_relative_path(repository_root: pathlib.Path, relative_path: str, suffixes: tuple) -> bool:
    """walk_source_files 会不会走到这一个文件：给钩子这类一次只看一个文件的调用方用，判的范围与整仓扫的一样。"""
    path_components = pathlib.PurePosixPath(relative_path).parts
    if not path_components or not relative_path.endswith(suffixes):
        return False
    if len(path_components) == 1:
        return not relative_path.startswith(".")
    top_directory = path_components[0]
    if top_directory.startswith("."):
        if not top_directory.startswith(".claude"):
            return False
    elif top_directory in SKIP_TOP_DIRECTORIES:
        return False
    if any(component in SKIPPED_DIRECTORY_NAMES for component in path_components[1:-1]):
        return False
    return not any(relative_path.startswith(directory + "/")
                   for directory in EVIDENCE_EXCLUDE.frozen_evidence_directories(repository_root))


def default_root() -> pathlib.Path:
    """不给仓库根时判当前目录所在的 git 仓（不在 git 仓里就是当前目录）。不按本文件的位置往上数：
    它装在上游包的 scripts/ 下、也装在项目的 .claude/<包名>/scripts/ 下，往上数几层都数不到被判的那个仓。"""
    git_toplevel_run = subprocess.run(["git", "rev-parse", "--show-toplevel"], capture_output=True, text=True, check=False,
                                      stdin=subprocess.DEVNULL)
    toplevel_directory = git_toplevel_run.stdout.strip()
    return pathlib.Path(toplevel_directory) if git_toplevel_run.returncode == 0 and toplevel_directory else pathlib.Path.cwd()
