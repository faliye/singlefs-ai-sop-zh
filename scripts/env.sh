#!/usr/bin/env bash
# admission: always 它查的就是此刻这台机器缺什么，每次查都可能不一样
# run-condition: none 它自己就是查环境的：缺什么照报，不因为缺东西就不查
# 环境自检。缺什么直接报什么，不猜、不降级、不静默跳过。

# lib.sh 一载入就要 GNU awk：先只载入 preflight.sh 判条件，再用纯 bash 查 awk，缺了报出来再退，不让 lib.sh 先停。
# 文件头只有 always 与 none，缺 python3 时 preflight 照放行：python3 与别的项一样记成缺失，别的项照查
source "$(dirname "${BASH_SOURCE[0]}")/preflight.sh"
preflight "${BASH_SOURCE[0]}" "$@"; set -- ${PREFLIGHT_ARGUMENTS[@]+"${PREFLIGHT_ARGUMENTS[@]}"}
awk_version_line="$(awk --version 2>/dev/null || true)"
if [[ "$awk_version_line" != *GNU* ]]; then
  printf '  ✗ 缺 GNU awk（gawk）：环境自检停在载入 lib.sh 之前，别的项要等它装上才查得了\n'
  printf '  → 怎么办：装 gawk（Debian/Ubuntu：sudo apt install gawk），并让 PATH 里的 awk 指到它，再跑一次 bash scripts/env.sh\n'
  exit 1
fi
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

head1 "环境自检"
missing_count=0; checked_count=0

require_command() { # require_command <命令> <说明> <是否必须:hard|soft>
  local command_name="$1" description="$2" level="${3:-hard}" version_line
  checked_count=$((checked_count+1))
  if command -v "$command_name" >/dev/null 2>&1; then
    version_line="$("$command_name" --version 2>/dev/null | head -1 || true)"
    ok "$command_name${version_line:+  ($version_line)}"
  else
    if [[ "$level" == hard ]]; then
      bad "$command_name 缺失"
      howto "$description"
      missing_count=$((missing_count+1))
    else warn "$command_name 缺失 —— $description（非阻塞）"; fi
  fi
}

# 门禁脚本自己依赖的工具：缺了它们门禁照跑，但报错的方向不对（实测 sort 不认 -V 时，0.0.9 → 0.0.10 被判成降级）。
require_command gawk     "判定不许随 awk 实现变（lib.sh 已经拦，这里报出来是为了一次看全）。装：sudo apt install gawk" hard
require_command python3  "每个脚本开头判准入与运行条件（scripts/preflight.py），好几道门禁阶段也是 python 写的。没有它，别的脚本都按条件不满足拒绝" hard
require_command sha256sum "规则清单与译文溯源的哈希" hard
require_command timeout  "门禁自证给每个用例设超时；没有它挂死的检查既不红也不绿" hard

require_command cargo    "Rust 工具链。装：curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs | sh" hard
require_command rustc    "Rust 编译器，随 cargo 一起由 rustup 装上" hard
require_command git      "版本控制" hard
require_command shellcheck "脚本静态检查" soft

# 版本下限：selftest 用 git init -b（2.28 起），--staged 用 git worktree；
# 脚本里用了 mapfile 与 declare -A（bash 4），以及空数组展开（4.3 起不再当成未定义）。
# 主、次版本号分开取、分开比：拼成一个串再按位切（2.27 → "227"）的话，2.8–2.27 都会被算成够新
git_major_version=""; git_minor_version=""
read -r git_major_version git_minor_version < <(git --version 2>/dev/null | sed -n 's/^git version \([0-9][0-9]*\)\.\([0-9][0-9]*\).*/\1 \2/p' | head -1) || true
if [[ -n "$git_major_version" && -n "$git_minor_version" ]] \
   && (( 10#$git_major_version < 2 || (10#$git_major_version == 2 && 10#$git_minor_version < 28) )); then
  bad "git 版本过低（$(git --version)）：门禁自证要 git init -b，2.28 起才有"
  howto "升级 git 到 2.28 或更新；旧版上样本仓建不起来，自证会整体判错而不是判红。"
  missing_count=$((missing_count+1))
fi
if (( BASH_VERSINFO[0] < 4 || (BASH_VERSINFO[0] == 4 && BASH_VERSINFO[1] < 3) )); then
  bad "bash 版本过低（$BASH_VERSION）：门禁用了 mapfile、declare -A 与空数组展开，要 4.3 或更新"
  howto "装新版 bash 并让脚本跑在它上面（脚本头是 /usr/bin/env bash，改 PATH 即可）。"
  missing_count=$((missing_count+1))
fi
if [[ "$(date -d '2026-01-02 - 1 day' +%F 2>/dev/null || true)" != 2026-01-01 ]]; then
  bad "date 不认 -d（日期加减）：doc-lint 与 changelog-lint 的日期下界靠它算"
  howto "装 GNU coreutils 的 date；不认 -d 时这两个检查会直接停下。"
  missing_count=$((missing_count+1))
fi
older_of_two_versions="$(printf '1.10\n1.9\n' | sort -V 2>/dev/null | head -1 || true)"
if [[ "$older_of_two_versions" != 1.9 ]]; then
  bad "sort 不支持 -V（版本号排序）：版本纪律与「副本与上游同版本」靠它比大小"
  howto "装 GNU coreutils 的 sort；不支持时两边比较落空，方向会报反。"
  missing_count=$((missing_count+1))
fi

if [[ $missing_count -gt 0 ]]; then
  bad "环境自检失败：$missing_count 项缺失"   # gate-lint:summary
  exit 1
fi
ok "环境自检通过（查了 $checked_count 个命令与 4 项版本、功能）"
