# 被 scripts/selftest.sh 在原位 source 的一段：gate.sh 自己的判决逻辑（阶段记录、汇总判读、--staged、最终退出码）。
# 不单独跑：要用 selftest.sh 里先定义好的断言器、样本跑法与 temporary_directory、SCRIPTS 这些变量；
# 拆出来是因为一个代码文件不算注释不超过 2000 行（rules/code-discipline.md「一个代码文件不超过 2000 行」）。
# gate-lint:nocount 这一段只搭样本、喂用例，用例数由 selftest.sh 末尾的汇总句报

# ════ gate.sh 自己（判决点）═══════════════════
# 不直接跑真 gate.sh：它把 selftest 当一个阶段跑，那样会无限递归。
# 改成把 gate.sh + lib.sh 拷进一个临时包，各子脚本换成**桩**（按参数决定退出码）。
# 这样测的正是 run_stage 的记录、汇总的判读、以及最终退出码——与子脚本无关。
head1 "门禁自证：gate.sh 判决逻辑的判别力"
scripted_defer=1
STUB_CONDITIONS='# admission: always 桩：selftest 里替真脚本占位，每次调都有意义
# run-condition: none 桩：不碰任何环境'
make_gate_package() { # make_gate_package <目录> [要让哪个桩失败]
  local package_directory="$1" failing_stub_name="${2:-}"
  mkdir -p "$package_directory/scripts" "$package_directory/rules"
  copy_with_core_scripts "$SCRIPTS/gate.sh" "$package_directory/scripts/"
  printf '0.0.0\n' > "$package_directory/VERSION"
  printf 'family=f\nthis=zh\nreference=zh\ndefault=zh\nlanguages=zh\n' > "$package_directory/I18N"
  printf '# 规则甲\n' > "$package_directory/rules/a.md"
  local stub_name
  for stub_name in gate-lint selftest shell-lint doc-lint rules-lint naming-lint show-me-test check manifest i18n-sync version-discipline changelog-lint script-modes stage-selftest history-ordinal hooks-registered number-name-sync; do
    # 桩也写准入与运行条件：gate.sh 起每个阶段之前先判它（rules/preflight-discipline.md），没写的会逐个报一句「没写，照跑」
    if [[ "$stub_name" == "$failing_stub_name" ]]; then
      printf '#!/usr/bin/env bash\n%s\necho "  桩 %s 判红"\nexit 1\n' "$STUB_CONDITIONS" "$stub_name" > "$package_directory/scripts/$stub_name.sh"
    else
      printf '#!/usr/bin/env bash\n%s\nexit 0\n' "$STUB_CONDITIONS" > "$package_directory/scripts/$stub_name.sh"
    fi
  done
  # 桩脚本也要可执行：门禁的「脚本执行位」阶段判暂存区里的模式，printf 写出来的是 644。
  chmod +x "$package_directory/scripts"/*.sh
  # python 写的共享脚本也要有桩：gate.sh 直接 python3 它，缺了就是退出码 2。
  local python_stub
  for python_stub in link-targets relay-timing-lint duplicate-definitions code-length code-name-lint gate-overlap preflight-lint root-entries soft-links; do
    printf '#!/usr/bin/env python3\n%s\nraise SystemExit(0)\n' "$STUB_CONDITIONS" > "$package_directory/scripts/$python_stub.py"
  done
}

# 全绿：退出码 0，且每个阶段名都要出现在汇总里，钉住「阶段没被人悄悄从 gate.sh 里删掉」
gate_package="$temporary_directory/gate-green"; make_gate_package "$gate_package"
run_scripted "gate/全绿则退出码 0" 0 \
  "已实现的门禁阶段全部通过" 门禁自检 准入与运行条件 门禁判别力 "shell 纪律" 门禁查重 项目根的新条目 软链接 同名定义 代码文件长度 代号 文档铁律 规则纪律 命名纪律 "Show me test" \
  规则清单 各语言同步 版本纪律 "CHANGELOG 连续" 跑完没留下临时文件 \
  -- bash "$gate_package/scripts/gate.sh" "$gate_package"

# 项目根给相对路径：gate.sh cd 进项目根之后，各阶段拿到的项目根照样指得到
gate_scenario_directory="$temporary_directory/gate-relative-root"; make_gate_package "$gate_scenario_directory/package"
run_scripted "gate/项目根给相对路径照样跑完" 0 "已实现的门禁阶段全部通过" -- \
  bash -c 'cd "$1" && bash package/scripts/gate.sh package' gate_relative_root "$gate_scenario_directory"

# 项目登记了自定义门禁目录（rules/sop-first.md）：gate.sh 自己扫「项目本地阶段」时要去那里找，不是默认的 .claude/gate.d
gate_package="$temporary_directory/gate-registered-gate-directory"; make_gate_package "$gate_package"; mkdir -p "$gate_package/scripts/gates" "$gate_package/.claude"
printf 'scripts/gates  # 工程脚本统一挪进项目仓根 scripts/\n' > "$gate_package/.claude/gate-directory"
printf '#!/usr/bin/env bash\n# gate-stage: 挪过去的本地阶段\necho "  ✓ 挪过去的阶段跑到了（查了 1 项）"\n' > "$gate_package/scripts/gates/50-moved.sh"
chmod +x "$gate_package/scripts/gates/50-moved.sh"
run_scripted "gate/登记了自定义门禁目录就跑那里的本地阶段" 0 "挪过去的本地阶段" -- bash "$gate_package/scripts/gate.sh" "$gate_package"

# 项目在 .claude/rules-lint-files 登记的文件交给「规则纪律（项目本地）」一并扫；登记写坏了这一阶段记失败（rules/rules-discipline.md）
make_rules_lint_files_package() { # make_rules_lint_files_package <目录> <登记表的内容>
  make_gate_package "$1"; mkdir -p "$1/.claude/rules"; printf '# 项目规则\n' > "$1/.claude/rules/local.md"
  printf '#!/usr/bin/env bash\n%s\nif [[ "${1:-}" == --not-impl ]]; then exit 0; fi\necho "  桩 rules-lint 扫的文件：$RULES_LINT_FILES"\n' "$STUB_CONDITIONS" > "$1/scripts/rules-lint.sh"
  printf '%s' "$2" > "$1/.claude/rules-lint-files"
}
gate_package="$temporary_directory/gate-rules-lint-files"
make_rules_lint_files_package "$gate_package" $'.claude/shared-agent-body.md  # 几份 agent 共用的正文\n'
run_scripted "gate/登记的文件交给项目本地的规则纪律" 0 "扫的文件：CLAUDE.md .claude/agents/*.md .claude/skills/*/SKILL.md .claude/shared-agent-body.md" -- bash "$gate_package/scripts/gate.sh" "$gate_package"
gate_package="$temporary_directory/gate-rules-lint-files-bad"
make_rules_lint_files_package "$gate_package" $'.claude/shared-agent-body.md\n'
run_scripted "gate/规则纪律的登记没写理由记失败" 1 "rules-lint-files 有 1 行写坏了" "没写理由" -- bash "$gate_package/scripts/gate.sh" "$gate_package"

# 任一阶段红 ⇒ 整道门禁必须红。这是判决点，缺了它前面所有检查都白做。
for failing_stage in doc-lint rules-lint naming-lint selftest gate-lint shell-lint show-me-test version-discipline changelog-lint manifest; do
  gate_package="$temporary_directory/gate-red-$failing_stage"; make_gate_package "$gate_package" "$failing_stage"
  run_scripted "gate/$failing_stage 红则门禁红" 1 门禁未通过 -- bash "$gate_package/scripts/gate.sh" "$gate_package"
done

# gate.sh 的编排：阶段的条件不满足就不起它，记失败；只因为「输入没变」没起的记本次未跑（rules/preflight-discipline.md「gate.sh 怎么编排」）。
# 拿「规则清单」那个桩当被判的阶段：它跑了就在包根留一个标记文件。
BLOCKED_STUB_CONDITIONS='# admission: always 桩：每次调都有意义
# run-condition: check test ! -e "$PREFLIGHT_SCRIPT_DIRECTORY/../blocked" :: 桩：包根有 blocked 文件就不许跑，删掉它'
MARK_STUB_RAN='touch "$(dirname "$0")/../manifest-ran"; exit 0'
make_condition_stub() { # make_condition_stub <包目录> <文件头的条件行> <正文>：把「规则清单」的桩换成带这些条件的
  printf '#!/usr/bin/env bash\n%s\n%s\n' "$2" "$3" > "$1/scripts/manifest.sh"; chmod +x "$1/scripts/manifest.sh"
}
gate_then_check_marker=(bash -c '
  gate_output="$(bash "$1/scripts/gate.sh" "$1" "${@:2}" 2>&1)"; gate_exit_code=$?
  printf "%s\n" "$gate_output"
  if [[ -e "$1/manifest-ran" ]]; then echo "标记：阶段跑过了"; else echo "标记：阶段没跑"; fi
  if grep -q "这一轮不前移 gate-ok" <<<"$gate_output"; then echo "gate-ok：这一轮不前移"; else echo "gate-ok：照常"; fi
  exit "$gate_exit_code"' gate_then_check_marker)
gate_package="$temporary_directory/gate-preflight-refused"; make_gate_package "$gate_package"; make_condition_stub "$gate_package" "$BLOCKED_STUB_CONDITIONS" "$MARK_STUB_RAN"; touch "$gate_package/blocked"
run_scripted "gate/阶段条件不满足就不起它、判红" 1 "规则清单：条件不满足，没起它，按失败记" "包根有 blocked 文件就不许跑" \
  "标记：阶段没跑" "门禁未通过：1 个阶段失败" -- "${gate_then_check_marker[@]}" "$gate_package"
gate_package="$temporary_directory/gate-preflight-forced"; make_gate_package "$gate_package"; make_condition_stub "$gate_package" "$BLOCKED_STUB_CONDITIONS" "$MARK_STUB_RAN"; touch "$gate_package/blocked"
run_scripted "gate/--force 照起，记「强制跑过」" 0 "规则清单（强制跑过" "这一轮不算「全部通过」" "标记：阶段跑过了" "gate-ok：这一轮不前移" \
  -- "${gate_then_check_marker[@]}" "$gate_package" --force
gate_package="$temporary_directory/gate-preflight-met"; make_gate_package "$gate_package"; make_condition_stub "$gate_package" "$BLOCKED_STUB_CONDITIONS" "$MARK_STUB_RAN"
run_scripted "gate/条件满足就照常起" 0 "已实现的门禁阶段全部通过" "标记：阶段跑过了" "gate-ok：照常" -- "${gate_then_check_marker[@]}" "$gate_package"
# 起了之后退 78：分不出是它自己的条件变了，还是它调的脚本拒绝了（传出来的 78），跑了一半的检查也可能被吞掉，按失败记
gate_package="$temporary_directory/gate-preflight-stage-exit-78"; make_gate_package "$gate_package"; make_condition_stub "$gate_package" "$STUB_CONDITIONS" 'echo "  桩：前一半判完了"; exit 78'
run_scripted "gate/阶段起了之后退 78 按失败记" 1 "规则清单：起了之后退了 78" "门禁未通过" -- "${gate_then_check_marker[@]}" "$gate_package"
gate_package="$temporary_directory/gate-preflight-malformed"; make_gate_package "$gate_package"; make_condition_stub "$gate_package" '# admission: sometimes 看情况
# run-condition: none 桩：不碰任何环境' "$MARK_STUB_RAN"
run_scripted "gate/阶段的条件写坏了判红、不起它" 1 "规则清单：判不了它的准入与运行条件" "门禁未通过" "标记：阶段没跑" \
  -- "${gate_then_check_marker[@]}" "$gate_package"
gate_package="$temporary_directory/gate-preflight-unchanged"; make_gate_package "$gate_package"; make_condition_stub "$gate_package" '# admission: inputs-changed ./manifest.sh
# run-condition: none 桩：不碰任何环境' "$MARK_STUB_RAN"
git -C "$gate_package" init -q; python3 "$gate_package/scripts/preflight.py" record "$gate_package/scripts/manifest.sh" >/dev/null
run_scripted "gate/只因输入没变而没起的阶段不挡 gate-ok" 0 "规则清单        本次未跑：输入自上次成功跑完以来没变" \
  "标记：阶段没跑" "gate-ok：照常" "已实现的门禁阶段全部通过" -- "${gate_then_check_marker[@]}" "$gate_package"
# 输入没变、同时别的条件也不满足：不是「只因为输入没变」，照样判红
gate_package="$temporary_directory/gate-preflight-unchanged-and-blocked"; make_gate_package "$gate_package"; make_condition_stub "$gate_package" '# admission: inputs-changed ./manifest.sh
# run-condition: check test ! -e "$PREFLIGHT_SCRIPT_DIRECTORY/../blocked" :: 桩：包根有 blocked 文件就不许跑，删掉它' "$MARK_STUB_RAN"
git -C "$gate_package" init -q; python3 "$gate_package/scripts/preflight.py" record "$gate_package/scripts/manifest.sh" >/dev/null; touch "$gate_package/blocked"
run_scripted "gate/输入没变又有别的条件不满足，照样判红" 1 "规则清单：条件不满足，没起它，按失败记" "标记：阶段没跑" "门禁未通过" \
  -- "${gate_then_check_marker[@]}" "$gate_package"
gate_package="$temporary_directory/gate-red-preflight-lint"; make_gate_package "$gate_package"
printf '#!/usr/bin/env python3\n%s\nprint("  桩 preflight-lint 判红")\nraise SystemExit(1)\n' "$STUB_CONDITIONS" > "$gate_package/scripts/preflight-lint.py"
run_scripted "gate/preflight-lint 红则门禁红" 1 门禁未通过 "桩 preflight-lint 判红" -- bash "$gate_package/scripts/gate.sh" "$gate_package"

# --staged：别的会话没暂存的改动不算，暂存了的算。
# 同一处改动不带 --staged 时要算进来——少了这一例，「--staged 的绿」分不清是没算进来还是那个阶段根本不红。
make_staged_project() { # make_staged_project <目录>：带一个项目本地阶段的最小项目仓，kb/ 里出现 BAD 就红
  local project_directory="$1"
  mkdir -p "$project_directory/.claude/gate.d" "$project_directory/kb"
  printf '0.0.0\n' > "$project_directory/.singlefs-ai-sop-version"
  printf '#!/usr/bin/env bash\n# gate-stage: 样本\ncd "${1:-.}" || exit 2\nif grep -rq BAD kb/; then echo "  ✗ kb 里有 BAD"; echo "     → 删掉"; exit 1; fi\necho "  ✓ kb 里没有 BAD"\n' > "$project_directory/.claude/gate.d/50-sample.sh"
  printf '干净\n' > "$project_directory/kb/a.md"; printf '干净\n' > "$project_directory/kb/b.md"
  git -C "$project_directory" init -q && git -C "$project_directory" add -A && git -C "$project_directory" -c user.name=t -c user.email=t@t commit -qm base
}
gate_scenario_directory="$temporary_directory/gate-staged"; make_gate_package "$gate_scenario_directory/package"; make_staged_project "$gate_scenario_directory/project"
printf 'BAD（别的会话没暂存的）\n' >> "$gate_scenario_directory/project/kb/a.md"
printf '这一轮的\n' >> "$gate_scenario_directory/project/kb/b.md"; git -C "$gate_scenario_directory/project" add kb/b.md
run_scripted "gate/--staged 不算没暂存的改动" 0 "只拿 HEAD + 暂存区跑" "已实现的门禁阶段全部通过" \
  -- bash "$gate_scenario_directory/package/scripts/gate.sh" --staged "$gate_scenario_directory/project"
run_scripted "gate/不带 --staged 时同一处要算进来" 1 门禁未通过 -- bash "$gate_scenario_directory/package/scripts/gate.sh" "$gate_scenario_directory/project"
printf 'BAD（这一轮的）\n' >> "$gate_scenario_directory/project/kb/b.md"; git -C "$gate_scenario_directory/project" add kb/b.md
run_scripted "gate/--staged 算暂存了的改动" 1 门禁未通过 -- bash "$gate_scenario_directory/package/scripts/gate.sh" --staged "$gate_scenario_directory/project"
# 调用方给了 GATE_STAGED_TREE，里层判那一棵、不再读暂存区：此刻暂存区里有 BAD，给的是 HEAD 那棵干净的树，要绿；
# 反过来暂存区干净、给的树里有 BAD，要红。两例缺一例，「判的是给的树」与「判的是暂存区」分不开。
run_scripted "gate/--staged 给了 GATE_STAGED_TREE 就判那棵树，不读暂存区" 0 "被判的树" "已实现的门禁阶段全部通过" -- \
  env GATE_STAGED_TREE="$(git -C "$gate_scenario_directory/project" rev-parse "HEAD^{tree}")" bash "$gate_scenario_directory/package/scripts/gate.sh" --staged "$gate_scenario_directory/project"
run_scripted "gate/设了 GATE_STAGED_TREE 却没带 --staged 要拒绝" 1 "没带 --staged" -- \
  env GATE_STAGED_TREE="$(git -C "$gate_scenario_directory/project" rev-parse "HEAD^{tree}")" bash "$gate_scenario_directory/package/scripts/gate.sh" "$gate_scenario_directory/project"
gate_given_tree_directory="$temporary_directory/gate-staged-given-tree"; make_gate_package "$gate_given_tree_directory/package"; make_staged_project "$gate_given_tree_directory/project"
printf 'BAD（只在给的树里）\n' > "$gate_given_tree_directory/bad-b.md"
gate_given_tree_blob="$(git -C "$gate_given_tree_directory/project" hash-object -w "$gate_given_tree_directory/bad-b.md")"
GIT_INDEX_FILE="$gate_given_tree_directory/given.index" git -C "$gate_given_tree_directory/project" read-tree HEAD
GIT_INDEX_FILE="$gate_given_tree_directory/given.index" git -C "$gate_given_tree_directory/project" update-index --cacheinfo "100644,$gate_given_tree_blob,kb/b.md"
gate_given_bad_tree="$(GIT_INDEX_FILE="$gate_given_tree_directory/given.index" git -C "$gate_given_tree_directory/project" write-tree)"
run_scripted "gate/--staged 给的树里有红就判红，暂存区干净也一样" 1 "被判的树" 门禁未通过 -- \
  env GATE_STAGED_TREE="$gate_given_bad_tree" bash "$gate_given_tree_directory/package/scripts/gate.sh" --staged "$gate_given_tree_directory/project"
run_scripted "gate/--staged 给的 GATE_STAGED_TREE 不是树要拒绝" 1 "不是这个仓里的一棵树" -- \
  env GATE_STAGED_TREE=0000000000000000000000000000000000000000 bash "$gate_given_tree_directory/package/scripts/gate.sh" --staged "$gate_given_tree_directory/project"
# 同一个仓同一时刻只许一趟 --staged：按仓根固定的 <临时目录>.lock 上的 flock 拿不到就拒绝；拿到了，目录里剩的都是残留，清掉接着跑。
gate_busy_scratch="${TMPDIR:-/tmp}/gate-staged-$(printf '%s' "$(cd "$gate_given_tree_directory/project" && pwd)" | git hash-object --stdin | cut -c1-12)"   # shell-lint:bytes-ok 十六进制摘要只有 ASCII
# 占着的那一趟用一个拿着锁的进程扮；它拿到锁之后才建 ready 文件，等到这个文件再起用例
rm -f "$gate_busy_scratch.ready"
python3 -c 'import fcntl, sys, time
lock_file = open(sys.argv[1], "w"); fcntl.flock(lock_file, fcntl.LOCK_EX); open(sys.argv[2], "w").close(); time.sleep(600)' \
  "$gate_busy_scratch.lock" "$gate_busy_scratch.ready" & gate_busy_holder_pid=$!
until [[ -f "$gate_busy_scratch.ready" ]]; do sleep 0.1; done
mkdir -p "$gate_busy_scratch"; printf '%s\n' "$gate_busy_holder_pid" > "$gate_busy_scratch/pid"
run_scripted "gate/--staged 另一趟拿着锁就拒绝" 1 "正在这个仓上跑" -- bash "$gate_given_tree_directory/package/scripts/gate.sh" --staged "$gate_given_tree_directory/project"
kill "$gate_busy_holder_pid" 2>/dev/null || true; wait "$gate_busy_holder_pid" 2>/dev/null || true; rm -f "$gate_busy_scratch.ready"
# 上一趟被 kill -9：锁文件与临时目录都还在，没人拿着锁
mkdir -p "$gate_busy_scratch"; printf '%s\n' 4000000000 > "$gate_busy_scratch/pid"; : > "$gate_busy_scratch.lock"
run_scripted "gate/--staged 锁文件与目录还在而没人拿着锁，清掉接着跑" 0 "已实现的门禁阶段全部通过" "锁文件已删" -- \
  bash -c 'bash "$1" --staged "$2" || exit $?; [[ ! -e "$3.lock" ]] && echo 锁文件已删' staged_stale "$gate_given_tree_directory/package/scripts/gate.sh" "$gate_given_tree_directory/project" "$gate_busy_scratch"
rm -rf "${gate_busy_scratch:?}" "$gate_busy_scratch.lock"
# 两趟同时起：每一趟要么跑完全绿，要么被拒；不许两趟都死在建临时树上，也不许一趟跑到一半被另一趟删了树
gate_concurrent_directory="$temporary_directory/gate-staged-concurrent"; make_gate_package "$gate_concurrent_directory/package"; make_staged_project "$gate_concurrent_directory/project"
run_scripted "gate/--staged 两趟同时起，各自跑完或被拒" 0 "两趟都有了结果" -- bash -c '
  bash "$1" --staged "$2" > "$3/first.out" 2>&1 & first_pid=$!
  bash "$1" --staged "$2" > "$3/second.out" 2>&1 & second_pid=$!
  wait "$first_pid" || true; wait "$second_pid" || true
  for run_output in "$3/first.out" "$3/second.out"; do
    if ! grep -q -e "已实现的门禁阶段全部通过" -e "正在这个仓上跑" "$run_output"; then echo "这一趟既没跑完也没被拒：$run_output"; cat "$run_output"; exit 1; fi
  done
  echo 两趟都有了结果' staged_concurrent "$gate_concurrent_directory/package/scripts/gate.sh" "$gate_concurrent_directory/project" "$gate_concurrent_directory"
# 判红的那一次也要清掉临时 worktree。外层在 set -e 下跑里层，写成「里层; rc=$?」时里层一红外层就当场退出，清理走不到。
staged_red_cleanup=(bash -c '
  bash "$1/scripts/gate.sh" --staged "$2" >/dev/null 2>&1; gate_exit_code=$?
  remaining_worktree_count="$(git -C "$2" worktree list --porcelain | grep -c "^worktree ")"
  echo "判红（退出码 $gate_exit_code）之后仓里登记的 worktree：$remaining_worktree_count 个"
  [[ "$gate_exit_code" == 1 && "$remaining_worktree_count" == 1 ]]' staged_red_cleanup)
run_scripted "gate/--staged 判红也清掉临时 worktree" 0 "判红（退出码 1）之后仓里登记的 worktree：1 个" \
  -- "${staged_red_cleanup[@]}" "$gate_scenario_directory/package" "$gate_scenario_directory/project"

# 项目根要认得出 git worktree（它的 .git 是文件）。只认目录的话，在 worktree 里不带参数跑，门禁零输出退 1。
gate_scenario_directory="$temporary_directory/gate-in-worktree"; make_gate_package "$gate_scenario_directory/package"
git -C "$gate_scenario_directory/package" init -q && git -C "$gate_scenario_directory/package" add -A && git -C "$gate_scenario_directory/package" -c user.name=t -c user.email=t@t commit -qm base
git -C "$gate_scenario_directory/package" worktree add --detach "$gate_scenario_directory/worktree" HEAD >/dev/null 2>&1
run_scripted "gate/在 git worktree 里不带参数也找得到项目根" 0 "已实现的门禁阶段全部通过" -- \
  bash -c 'cd "$1" && bash scripts/gate.sh' in_worktree "$gate_scenario_directory/worktree"
# 真找不到项目根时要说出来，不许零输出退出。
mkdir -p "$temporary_directory/no-project"
run_scripted "gate/找不到项目根要说出来" 1 "往上找不到项目根" -- \
  bash -c 'cd "$1" && bash "$2/scripts/gate.sh"' no_project "$temporary_directory/no-project" "$gate_scenario_directory/package"

# 「副本与上游同版本」分两个方向，出路相反：副本比上游新，去更新上游；副本落后上游，去重拷副本。
make_versioned_project() { # make_versioned_project <目录> <兄弟目录里上游的版本>
  make_gate_package "$1/project/.claude/f"
  printf '0.0.1\n' > "$1/project/.claude/f/VERSION"; printf '0.0.1\n' > "$1/project/.singlefs-ai-sop-version"
  mkdir -p "$1/f-zh"; printf '%s\n' "$2" > "$1/f-zh/VERSION"
}
gate_scenario_directory="$temporary_directory/gate-upstream-older"; make_versioned_project "$gate_scenario_directory" 0.0.0
run_scripted "gate/上游比副本旧要说上游旧" 1 "上游比副本旧：副本 0.0.1，上游 0.0.0" -- \
  bash "$gate_scenario_directory/project/.claude/f/scripts/gate.sh" "$gate_scenario_directory/project"
gate_scenario_directory="$temporary_directory/gate-upstream-newer"; make_versioned_project "$gate_scenario_directory" 0.0.2
run_scripted "gate/副本落后上游照旧说落后" 1 "副本落后上游：副本 0.0.1，上游 0.0.2" -- \
  bash "$gate_scenario_directory/project/.claude/f/scripts/gate.sh" "$gate_scenario_directory/project"

# 缺版本戳是拒绝，得带出路：用 warn 打、没有 howto 的话，gate-lint 只认 bad / die / ✗，看不见它。
gate_scenario_directory="$temporary_directory/gate-no-stamp"; make_gate_package "$gate_scenario_directory/project/.claude/f"; mkdir -p "$gate_scenario_directory/project/kb"
run_scripted "gate/缺版本戳要给出路" 1 "项目未声明规范版本" "它会写出 .singlefs-ai-sop-version" -- \
  bash "$gate_scenario_directory/project/.claude/f/scripts/gate.sh" "$gate_scenario_directory/project"

# 本脚本起的子进程看不到 GATE_BASE 与 GATE_STAGED_FROM（清的动作在 run_fixture / run_scripted 里）。
# 函数调用前的临时赋值会导出给函数起的子进程，所以这一行就是在模拟 gate.sh 带着这两样跑本脚本。
GATE_BASE=HEAD GATE_STAGED_FROM=/nonexistent run_scripted "selftest/自己起的子进程看不到 GATE_BASE 与 GATE_STAGED_FROM" 0 \
  "GATE_BASE=<空>" "GATE_STAGED_FROM=<空>" -- \
  bash -c 'echo "GATE_BASE=${GATE_BASE:-<空>}"; echo "GATE_STAGED_FROM=${GATE_STAGED_FROM:-<空>}"'

# 样本仓也不看用户的全局 / 系统 git 配置（头部 GIT_CONFIG_* 那一行 export 钉的就是这个）。
run_scripted "selftest/样本仓不看用户的全局 git 配置" 0 "GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1" -- \
  bash -c 'echo "GIT_CONFIG_GLOBAL=${GIT_CONFIG_GLOBAL:-<空>} GIT_CONFIG_NOSYSTEM=${GIT_CONFIG_NOSYSTEM:-<空>}"'

# --staged 的握手变量到里层就要消费掉，不许再漏给项目本地阶段（它们会拿它当自己的项目根去找兄弟目录）。
gate_scenario_directory="$temporary_directory/gate-staged-env"; make_gate_package "$gate_scenario_directory/package"; make_staged_project "$gate_scenario_directory/project"
printf '#!/usr/bin/env bash\n# gate-stage: 环境探针\necho "  ✓ GATE_STAGED_FROM=${GATE_STAGED_FROM:-<空>}"\n' > "$gate_scenario_directory/project/.claude/gate.d/60-env.sh"
git -C "$gate_scenario_directory/project" add -A && git -C "$gate_scenario_directory/project" -c user.name=t -c user.email=t@t commit -qm probe
run_scripted "gate/--staged 不把 GATE_STAGED_FROM 漏给本地阶段" 0 "GATE_STAGED_FROM=<空>" -- \
  bash "$gate_scenario_directory/package/scripts/gate.sh" --staged "$gate_scenario_directory/project"

# 被门禁的是 SOP 仓自身时，--staged 要跑临时树里那份脚本、按 SOP 仓判；跑源仓的脚本会把临时树当消费项目，
# 报「缺版本戳」判红，只在 SOP 仓跑的四个阶段还静默不跑。
gate_package="$temporary_directory/gate-staged-self"; make_gate_package "$gate_package"
git -C "$gate_package" init -q && git -C "$gate_package" add -A && git -C "$gate_package" -c user.name=t -c user.email=t@t commit -qm base
printf '# 规则乙\n' >> "$gate_package/rules/a.md"; git -C "$gate_package" add rules/a.md
run_scripted "gate/--staged 在 SOP 仓自身上按 SOP 仓判" 0 "本仓即 SOP 本身" "已实现的门禁阶段全部通过" -- \
  bash "$gate_package/scripts/gate.sh" --staged "$gate_package"

# --staged 的 diff 基准要与直接跑相同。临时树是 detached HEAD，里层自己算会落到 HEAD~1，
# 「分两次提交就绕过去」那条口子在 --staged 这边就开着。
# 这里的项目没有 Cargo.toml，「构建与单测」也会红，所以判据钉在 show-me-test 的「拒收」上，不只看退出码。
gate_scenario_directory="$temporary_directory/gate-staged-base"; make_gate_package "$gate_scenario_directory/package"; cp "$SCRIPTS/show-me-test.sh" "$SCRIPTS/comment-only-change.py" "$SCRIPTS/rust-lexer.py" "$SCRIPTS/break-switch-selftest.py" "$gate_scenario_directory/package/scripts/"
make_crates_repository "$gate_scenario_directory/project"; printf '0.0.0\n' > "$gate_scenario_directory/project/.singlefs-ai-sop-version"
git -C "$gate_scenario_directory/project" add -A && git -C "$gate_scenario_directory/project" -c user.email=t@t -c user.name=t commit -qm stamp
git init -q --bare -b master "$gate_scenario_directory/origin.git"
git -C "$gate_scenario_directory/project" remote add origin "$gate_scenario_directory/origin.git" && git -C "$gate_scenario_directory/project" push -q -u origin master
printf 'pub fn g() -> u32 { 2 }\n' >> "$gate_scenario_directory/project/crates/foo/src/lib.rs"
git -C "$gate_scenario_directory/project" add -A && git -C "$gate_scenario_directory/project" -c user.email=t@t -c user.name=t commit -qm "改代码不带测试"
printf '# 说明\n' > "$gate_scenario_directory/project/NOTES.md"
git -C "$gate_scenario_directory/project" add -A && git -C "$gate_scenario_directory/project" -c user.email=t@t -c user.name=t commit -qm "只改文档"
printf '再改一行\n' >> "$gate_scenario_directory/project/NOTES.md"; git -C "$gate_scenario_directory/project" add NOTES.md
run_scripted "gate/--staged 的 diff 基准与直接跑相同" 1 拒收 -- bash "$gate_scenario_directory/package/scripts/gate.sh" --staged "$gate_scenario_directory/project"

# 项目里的包装脚本把项目根放在 $1、用户的参数接在后面，所以文档推荐的 `gate.sh --staged` 到里层是 `gate.sh <项目根> --staged`。
# 写死「$1 == --staged」时它被静默吃掉，门禁照常跑工作区。
gate_scenario_directory="$temporary_directory/gate-wrap"; make_gate_package "$gate_scenario_directory/package"; make_staged_project "$gate_scenario_directory/project"
mkdir -p "$gate_scenario_directory/project/.claude/scripts"
printf '#!/usr/bin/env bash\nexec bash "%s/scripts/gate.sh" "%s" "$@"\n' "$gate_scenario_directory/package" "$gate_scenario_directory/project" > "$gate_scenario_directory/project/.claude/scripts/gate.sh"
printf 'BAD（别的会话没暂存的）\n' >> "$gate_scenario_directory/project/kb/a.md"
run_scripted "gate/经包装脚本带 --staged 也认得" 0 "只拿 HEAD + 暂存区跑" "已实现的门禁阶段全部通过" -- \
  bash "$gate_scenario_directory/project/.claude/scripts/gate.sh" --staged
run_scripted "gate/认不出的参数要拒绝" 1 "认不出的参数：--stagd" -- \
  bash "$gate_scenario_directory/package/scripts/gate.sh" --stagd "$gate_scenario_directory/project"

# 判「被门禁的是不是 SOP 仓自身」要按物理路径：只比 pwd 的话，经符号链接跑就判成消费项目，
# 报「缺版本戳」判红，只在 SOP 仓跑的四个阶段还静默不跑。
gate_scenario_directory="$temporary_directory/gate-symlink"; make_gate_package "$gate_scenario_directory/package"; ln -s "$gate_scenario_directory/package" "$gate_scenario_directory/link"
run_scripted "gate/经符号链接也认得出 SOP 仓自身" 0 "本仓即 SOP 本身" -- \
  bash "$gate_scenario_directory/link/scripts/gate.sh" "$gate_scenario_directory/package"

# ── 门禁中途退出时要自己喊出来 ──────────────────────
# 门禁半路死掉（比如一处函数先用后定）时，只在 stderr 留一句 command not found、没有汇总行的话，
# 外面看不出「没跑」和「跑过了」的区别。
gate_scenario_directory="$temporary_directory/gate-halt"; make_gate_package "$gate_scenario_directory/package"; make_staged_project "$gate_scenario_directory/project"
# 在「规范版本」那个阶段的标题之后插一处必然失败的调用，模拟脚本半路死掉
sed -i 's|^head1 "规范版本"$|head1 "规范版本"\nthis_function_does_not_exist|' "$gate_scenario_directory/package/scripts/gate.sh"
# 退出码原样保留（bash 的「命令未找到」是 127）：断点的性质比「统一成 1」有用
run_scripted "gate/中途退出时说出来并返回非 0" 127 "门禁没跑完就退出了" -- \
  bash "$gate_scenario_directory/package/scripts/gate.sh" "$gate_scenario_directory/project"

# gate-ok 记的是开跑时的 HEAD。跑完再解析一次的话，另一个会话在这一轮跑的过程中提交，
# 那个从没验过的提交会被一并盖章，此后永远落在 diff 窗口外。
gate_scenario_directory="$temporary_directory/gate-ok-reference"; make_gate_package "$gate_scenario_directory/package"; make_staged_project "$gate_scenario_directory/project"
# 中途提交的内容开跑之前就写进工作区：跑的过程中只让 HEAD 动、不让工作区内容动。
# 否则「工作区跑的过程中没变」那一项先判红，门禁不通过、gate-ok 根本不写，这条用例测的就不再是「记哪个 HEAD」。
printf '#!/usr/bin/env bash\n# gate-stage: 中途提交\ncd "${1:?}" || exit 2\ngit add kb/a.md\ngit -c user.name=t -c user.email=t@t commit -qm "跑的过程中提交" >/dev/null\necho "  %s 已提交（查了 1 项）"\n' ✓ > "$gate_scenario_directory/project/.claude/gate.d/60-commit.sh"
git -C "$gate_scenario_directory/project" add -A; git -C "$gate_scenario_directory/project" -c user.name=t -c user.email=t@t commit -qm stage
printf '别的会话写的\n' >> "$gate_scenario_directory/project/kb/a.md"
gate_ok_reference_check=(bash -c '
  head_at_start="$(git -C "$2" rev-parse HEAD)"
  bash "$1/scripts/gate.sh" "$2" >/dev/null 2>&1
  [[ "$(git -C "$2" rev-parse HEAD)" != "$head_at_start" ]] || { echo "场景没摆成：跑的过程中 HEAD 没变"; exit 1; }
  if [[ "$(git -C "$2" rev-parse refs/sop/gate-ok)" == "$head_at_start" ]]; then echo "gate-ok 指向开跑时那个提交"
  else echo "gate-ok 指向跑完时那个提交"; exit 1; fi' gate_ok_reference_check)
run_scripted "gate/gate-ok 记的是开跑时的 HEAD" 0 "gate-ok 指向开跑时那个提交" -- "${gate_ok_reference_check[@]}" "$gate_scenario_directory/package" "$gate_scenario_directory/project"

# --staged 跑到一半被打断（Ctrl-C）也要清掉临时 worktree：留下的会一直登记在仓里，下一次还得手工 git worktree prune。
# 一个睡 20 秒的项目阶段，worktree 建起来之后给整组发 INT；开 job control（set -m）是为了让后台那一组收得到 INT。
# 写成独立的 bash 程序：run_scripted 经 timeout 执行命令，timeout 看不见 shell 函数。
# 被打断的那道门禁用它自己的 TMPDIR：整组在任意一刻收到 INT，正在建的临时目录（工作区指纹那种）来不及删，
# 留在外层 TMPDIR 里的话，外层门禁的「跑完没留下临时文件」会偶发地判红。
staged_interrupt=(bash -c '
  package_directory="$1" project_directory="$2"
  set -m
  mkdir -p "$project_directory.temporary"
  TMPDIR="$project_directory.temporary" bash "$package_directory/scripts/gate.sh" --staged "$project_directory" >/dev/null 2>&1 &
  gate_job_pid="$!"
  for attempt in $(seq 1 100); do
    [[ "$(git -C "$project_directory" worktree list --porcelain | grep -c "^worktree ")" -ge 2 ]] && break
    sleep 0.1
  done
  kill -INT -- -"$gate_job_pid" 2>/dev/null; wait "$gate_job_pid" 2>/dev/null
  remaining_worktree_count="$(git -C "$project_directory" worktree list --porcelain | grep -c "^worktree ")"
  echo "打断之后仓里登记的 worktree：$remaining_worktree_count 个"
  [[ "$remaining_worktree_count" == 1 ]]' staged_interrupt)
gate_scenario_directory="$temporary_directory/gate-staged-interrupt"; make_gate_package "$gate_scenario_directory/package"; make_staged_project "$gate_scenario_directory/project"
printf '#!/usr/bin/env bash\n# gate-stage: 慢样本\nsleep 20\n' > "$gate_scenario_directory/project/.claude/gate.d/60-slow.sh"
git -C "$gate_scenario_directory/project" add .claude/gate.d/60-slow.sh
run_scripted "gate/--staged 跑到一半被打断也清掉临时 worktree" 0 "打断之后仓里登记的 worktree：1 个" \
  -- "${staged_interrupt[@]}" "$gate_scenario_directory/package" "$gate_scenario_directory/project"

# 未实现清单由项目阶段声明覆盖（# gate-covers:）。四个方向各一例：
# 通过 ⇒ 那一项换成「由谁覆盖」、收尾那句跟着换；跑红 ⇒ 照旧列着；退 77 ⇒ 记本次未跑、照旧列着；键写错 ⇒ 判红。
# 「列着 / 没列着」只看未实现那一段：收尾那句与 howto 里也会出现同一个词。
make_covers_project() { # make_covers_project <目录> <本地阶段的退出码> <gate-covers 的键>；项目登记一项「样本手段」，带覆盖之后的提醒句
  mkdir -p "$1/.claude/gate.d"
  printf '0.0.0\n' > "$1/.singlefs-ai-sop-version"
  printf '# 样本登记\n样本手段\t样本缺的东西\t样本提醒句\n' > "$1/.claude/gate-not-implemented.tsv"
  printf '#!/usr/bin/env bash\n# gate-stage: 样本重放\n# gate-covers: %s\necho "  样本阶段跑完"\nexit %s\n' "$3" "$2" \
    > "$1/.claude/gate.d/54-sample.sh"
}
gate_with_not_implemented_section=(bash -c '
  bash "$1/scripts/gate.sh" "$2" > "$3" 2>&1; gate_exit_code=$?
  cat "$3"
  not_implemented_keys="$(sed -n "/未实现的门禁阶段/,/^\$/p" "$3" | sed -n "s/^ *! \([^：]*\)：.*/\1/p" | tr -d " " | paste -sd " " -)"
  echo "未实现段：$not_implemented_keys"
  exit "$gate_exit_code"' gate_with_not_implemented_section)
# 覆盖声明的阶段退 0，却报了本次未跑一部分：覆盖到哪说不清，那一项留在未实现清单里
gate_scenario_directory="$temporary_directory/gate-covers-partial"; make_gate_package "$gate_scenario_directory/package"; make_covers_project "$gate_scenario_directory/project" 0 样本手段
sed -i '/^exit 0$/i if [[ -n "${GATE_NOT_RUN_FILE:-}" ]]; then echo "样本：缺 qemu，这一部分没跑" >> "$GATE_NOT_RUN_FILE"; fi' "$gate_scenario_directory/project/.claude/gate.d/54-sample.sh"
run_scripted "gate/只跑了一部分的本地阶段不算覆盖" 0 "样本重放        本次未跑一部分：样本：缺 qemu，这一部分没跑" \
  "未实现段：样本手段 最终判据 命名纪律（shell）" -- "${gate_with_not_implemented_section[@]}" "$gate_scenario_directory/package" "$gate_scenario_directory/project" "$gate_scenario_directory/out.txt"
gate_scenario_directory="$temporary_directory/gate-covers-pass"; make_gate_package "$gate_scenario_directory/package"; make_covers_project "$gate_scenario_directory/project" 0 样本手段
run_scripted "gate/覆盖声明的阶段通过，那一项换成由谁覆盖" 0 "样本手段 ← 样本重放" "项目登记了 1 项自己的验证手段" \
  "未实现段：最终判据 命名纪律（shell）" "样本手段由「样本重放」覆盖，样本提醒句" \
  -- "${gate_with_not_implemented_section[@]}" "$gate_scenario_directory/package" "$gate_scenario_directory/project" "$gate_scenario_directory/out.txt"
gate_scenario_directory="$temporary_directory/gate-covers-fail"; make_gate_package "$gate_scenario_directory/package"; make_covers_project "$gate_scenario_directory/project" 1 样本手段
run_scripted "gate/覆盖声明的阶段跑红，那一项照旧列着" 1 门禁未通过 "未实现段：样本手段 最终判据 命名纪律（shell）" \
  -- "${gate_with_not_implemented_section[@]}" "$gate_scenario_directory/package" "$gate_scenario_directory/project" "$gate_scenario_directory/out.txt"
gate_scenario_directory="$temporary_directory/gate-covers-77"; make_gate_package "$gate_scenario_directory/package"; make_covers_project "$gate_scenario_directory/project" 77 样本手段
run_scripted "gate/本地阶段退 77 记本次未跑，不算覆盖" 0 "本次未跑：阶段报了这一轮无对象可判（退出码 77）" \
  "未实现段：样本手段 最终判据 命名纪律（shell）" "样本手段还没有项目阶段覆盖" \
  -- "${gate_with_not_implemented_section[@]}" "$gate_scenario_directory/package" "$gate_scenario_directory/project" "$gate_scenario_directory/out.txt"
gate_scenario_directory="$temporary_directory/gate-covers-no-registry"; make_gate_package "$gate_scenario_directory/package"; make_covers_project "$gate_scenario_directory/project" 0 最终判据; rm "$gate_scenario_directory/project/.claude/gate-not-implemented.tsv"
run_scripted "gate/项目没登记自己的手段，清单只剩共享键" 0 "最终判据 ← 样本重放" "未实现段：命名纪律（shell）" \
  -- "${gate_with_not_implemented_section[@]}" "$gate_scenario_directory/package" "$gate_scenario_directory/project" "$gate_scenario_directory/out.txt"
gate_scenario_directory="$temporary_directory/gate-covers-bad-registry"; make_gate_package "$gate_scenario_directory/package"; make_covers_project "$gate_scenario_directory/project" 0 样本手段
printf '只有键没有说明\n最终判据\t与共享键重名\n说明空着\t\t只写了提醒句\n' >> "$gate_scenario_directory/project/.claude/gate-not-implemented.tsv"
run_scripted "gate/登记表少列或与共享键重名要红" 1 "少了键或说明：只有键没有说明" "「最终判据」与共享键或前面的行重名" \
  "少了键或说明：说明空着" "项目登记的未实现手段" \
  -- "${gate_with_not_implemented_section[@]}" "$gate_scenario_directory/package" "$gate_scenario_directory/project" "$gate_scenario_directory/out.txt"
gate_scenario_directory="$temporary_directory/gate-covers-typo"; make_gate_package "$gate_scenario_directory/package"; make_covers_project "$gate_scenario_directory/project" 0 样本手
run_scripted "gate/gate-covers 写了清单里没有的项要红" 1 "gate-covers 写了清单里没有的项：「样本手」" \
  -- "${gate_with_not_implemented_section[@]}" "$gate_scenario_directory/package" "$gate_scenario_directory/project" "$gate_scenario_directory/out.txt"

# 本地阶段的条件不满足：不起它、记失败、不算覆盖；带 --force 起了也只记「强制跑过」，同样不算覆盖（rules/preflight-discipline.md）
gate_forcing_with_not_implemented_section=(bash -c '
  bash "$1/scripts/gate.sh" "$2" "${@:4}" > "$3" 2>&1; gate_exit_code=$?
  cat "$3"
  not_implemented_keys="$(sed -n "/未实现的门禁阶段/,/^\$/p" "$3" | sed -n "s/^ *! \([^：]*\)：.*/\1/p" | tr -d " " | paste -sd " " -)"
  echo "未实现段：$not_implemented_keys"
  exit "$gate_exit_code"' gate_forcing_with_not_implemented_section)
make_blocked_covers_project() { # make_blocked_covers_project <目录>：覆盖样本手段、而条件永远不满足的本地阶段
  make_covers_project "$1" 0 样本手段
  sed -i '2a # admission: always 桩：每次调都有意义\n# run-condition: check false :: 桩：这条条件永远不满足' "$1/.claude/gate.d/54-sample.sh"
}
gate_scenario_directory="$temporary_directory/gate-covers-blocked"; make_gate_package "$gate_scenario_directory/package"; make_blocked_covers_project "$gate_scenario_directory/project"
run_scripted "gate/本地阶段条件不满足就不起、判红、不算覆盖" 1 "样本重放：条件不满足，没起它，按失败记" \
  "未实现段：样本手段 最终判据 命名纪律（shell）" -- "${gate_forcing_with_not_implemented_section[@]}" "$gate_scenario_directory/package" "$gate_scenario_directory/project" "$gate_scenario_directory/out.txt"
gate_scenario_directory="$temporary_directory/gate-covers-forced"; make_gate_package "$gate_scenario_directory/package"; make_blocked_covers_project "$gate_scenario_directory/project"
run_scripted "gate/本地阶段强制跑过也不算覆盖" 0 "样本重放（强制跑过" "未实现段：样本手段 最终判据 命名纪律（shell）" \
  -- "${gate_forcing_with_not_implemented_section[@]}" "$gate_scenario_directory/package" "$gate_scenario_directory/project" "$gate_scenario_directory/out.txt" --force

# ── gate.sh 与各脚本之间的约定 ──────────────────────────
# doc-lint 报的未实现项要出现在汇总里：汇总才是人会看的那一处，只在阶段输出里报、阶段照样记 PASS 不算。
gate_package="$temporary_directory/gate-not-implemented"; make_gate_package "$gate_package"
printf '#!/usr/bin/env bash\nif [[ "${1:-}" == --not-impl ]]; then echo "文档铁律的词表型检查（en）：本语言没有词表"; exit 0; fi\nexit 0\n' > "$gate_package/scripts/doc-lint.sh"
run_scripted "gate/汇总里列出 doc-lint 报的未实现项" 0 "文档铁律的词表型检查（en）：本语言没有词表" -- bash "$gate_package/scripts/gate.sh" "$gate_package"

# 命名纪律退 3 = 没有要查的 .rs，记「本次未跑」不记通过（与 Show me test 同一个约定）。
gate_package="$temporary_directory/gate-naming-exit-3"; make_gate_package "$gate_package"
printf '#!/usr/bin/env bash\nexit 3\n' > "$gate_package/scripts/naming-lint.sh"
run_scripted "gate/命名纪律无对象可判记本次未跑" 0 "命名纪律            本次无对象可判" -- bash "$gate_package/scripts/gate.sh" "$gate_package"

# 本地阶段拿得到这一轮的 diff 基准：各阶段各按各的口径取的话，同一轮里两个阶段判的不是同一批改动。
gate_scenario_directory="$temporary_directory/gate-diff-base"; make_gate_package "$gate_scenario_directory/package"; make_staged_project "$gate_scenario_directory/project"
printf '#!/usr/bin/env bash\n# gate-stage: 基准探针\nif [[ -n "${GATE_DIFF_BASE:-}" ]]; then echo "  %s 基准已导入（查了 1 项）"; else echo "  基准没导入"; exit 1; fi\n' ✓ > "$gate_scenario_directory/project/.claude/gate.d/70-base.sh"
git -C "$gate_scenario_directory/project" add -A; git -C "$gate_scenario_directory/project" -c user.name=t -c user.email=t@t commit -qm probe
run_scripted "gate/本地阶段拿得到这一轮的 diff 基准" 0 "基准已导入" -- bash "$gate_scenario_directory/package/scripts/gate.sh" "$gate_scenario_directory/project"

# 从 git 钩子里跑时 git 设了 GIT_DIR 这一组，它们压过 `git -C`：不清掉的话 worktree add 会失败，
# 而报出来的出路是「先跑 git worktree prune」，指的方向是错的。
# GIT_DIR 要用相对路径，而且要 cd 进项目再跑：git 给钩子设的就是相对的 `.git`。
# 写成绝对路径时它恰好还指着同一个仓，不清掉也照样跑得通，这条用例就分不出修没修；相对路径在 gate.sh 换了工作目录之后才会指错地方。
gate_scenario_directory="$temporary_directory/gate-hook-environment"; make_gate_package "$gate_scenario_directory/package"; make_staged_project "$gate_scenario_directory/project"
hook_environment_check=(bash -c 'cd "$2" && GIT_DIR=.git GIT_INDEX_FILE=.git/index bash "$1/scripts/gate.sh" --staged .' hook_environment_check)
run_scripted "gate/带着 git 钩子的环境变量也跑得了 --staged" 0 "只拿 HEAD + 暂存区跑" -- \
  "${hook_environment_check[@]}" "$gate_scenario_directory/package" "$gate_scenario_directory/project"

# --staged 中途 die 也要把临时 worktree 带走。只挂 INT / TERM 时，die 那几条路径会留下一个 worktree。
# 摆法：暂存区里删掉 scripts/gate.sh，临时树里就没有它，里层跑不起来，走 die。
gate_package="$temporary_directory/gate-exit-trap"; make_gate_package "$gate_package"
git -C "$gate_package" init -q && git -C "$gate_package" add -A && git -C "$gate_package" -c user.name=t -c user.email=t@t commit -qm base
git -C "$gate_package" rm -q --cached scripts/gate.sh >/dev/null
exit_trap_check=(bash -c '
  bash "$1/scripts/gate.sh" --staged "$1" >/dev/null 2>&1
  remaining_worktree_count="$(git -C "$1" worktree list --porcelain | grep -c "^worktree ")"
  echo "die 之后仓里登记的 worktree：$remaining_worktree_count 个"
  [[ "$remaining_worktree_count" == 1 ]]' exit_trap_check)
run_scripted "gate/--staged 中途 die 也清掉临时 worktree" 0 "die 之后仓里登记的 worktree：1 个" -- "${exit_trap_check[@]}" "$gate_package"

# 「规范版本不一致」那条拒绝里用到族名：族名定义在它之后的话，set -u 下它一出口就是 unbound variable，
# 拒绝本身一个字都打不出来。
gate_scenario_directory="$temporary_directory/gate-version-mismatch"; make_gate_package "$gate_scenario_directory/project/.claude/f"
printf '0.0.1\n' > "$gate_scenario_directory/project/.singlefs-ai-sop-version"
run_scripted "gate/版本戳对不上时那条拒绝打得出来" 1 "规范版本不一致" "install.sh 更新版本戳" -- \
  bash "$gate_scenario_directory/project/.claude/f/scripts/gate.sh" "$gate_scenario_directory/project"

# ── gate.sh 的判决分支：改成无条件记 PASS 也要有人发现 ──
# 本地阶段要交给两个 lint：它们和共享阶段一样会拒绝提交者。
gate_scenario_directory="$temporary_directory/gate-lint-extra"; make_gate_package "$gate_scenario_directory/package"; make_staged_project "$gate_scenario_directory/project"
cp "$SCRIPTS/gate-lint.sh" "$SCRIPTS/shell-lint.sh" "$gate_scenario_directory/package/scripts/"
# 放进 gate.d 的**子目录**：gate.sh 只把 maxdepth 1 的 *.sh 当阶段跑，而两个 lint 是递归扫的。
# 直接放在 gate.d 根下，它会作为一个阶段被执行、自己判红，于是去掉 LINT_EXTRA 之后门禁照样退 1、
# 输出里照样有这个文件名，这条用例就分不出「lint 扫到了」还是「阶段自己红了」。
mkdir -p "$gate_scenario_directory/project/.claude/gate.d/lib"
cp "$fixtures_directory/scan/root-nakeddie.sh" "$gate_scenario_directory/project/.claude/gate.d/lib/90-nakeddie.sh"
run_scripted "gate/本地阶段也交给两个 lint" 1 "90-nakeddie.sh:3  拒绝但没有出路" -- bash "$gate_scenario_directory/package/scripts/gate.sh" "$gate_scenario_directory/project"

# ── gate.sh：跑的过程中工作区变了要判红 ──
# 门禁的结论只对它读到的那一版成立。拿一个项目本地阶段在跑的时候改文件，模拟边改边跑与别的会话中途改动。
gate_scenario_directory="$temporary_directory/gate-worktree-changed"; make_gate_package "$gate_scenario_directory/package"; make_staged_project "$gate_scenario_directory/project"
printf '#!/usr/bin/env bash\n# gate-stage: 中途改文件\ncd "${1:-.}" || exit 2\nprintf "跑到一半有人改了\\n" >> kb/b.md\necho "  ✓ 改了 1 个文件"\n' > "$gate_scenario_directory/project/.claude/gate.d/60-edit-midway.sh"
git -C "$gate_scenario_directory/project" add -A && git -C "$gate_scenario_directory/project" -c user.name=t -c user.email=t@t commit -qm 加一个中途改文件的阶段
run_scripted "gate/跑的过程中工作区变了要判红" 1 "门禁跑的这段时间里工作区变了" "M	kb/b.md" 门禁未通过 -- bash "$gate_scenario_directory/package/scripts/gate.sh" "$gate_scenario_directory/project"
# 反面：跑的过程中只暂存、不改内容，不算工作区变了（指纹用临时索引算，与暂存区无关）。
# 少了这一例，指纹换成「git status 的输出」这种会被别的会话暂存搅动的算法也照样全绿。
gate_scenario_directory="$temporary_directory/gate-worktree-staged-only"; make_gate_package "$gate_scenario_directory/package"; make_staged_project "$gate_scenario_directory/project"
printf '#!/usr/bin/env bash\n# gate-stage: 中途只暂存\ncd "${1:-.}" || exit 2\ngit add kb/a.md\necho "  ✓ 暂存了 1 个文件"\n' > "$gate_scenario_directory/project/.claude/gate.d/60-stage-midway.sh"
git -C "$gate_scenario_directory/project" add .claude && git -C "$gate_scenario_directory/project" -c user.name=t -c user.email=t@t commit -qm 加一个中途只暂存的阶段
printf '这一轮改过\n' >> "$gate_scenario_directory/project/kb/a.md"
run_scripted "gate/中途只暂存不算工作区变了" 0 "开跑与收尾的工作区指纹相同" "已实现的门禁阶段全部通过" -- bash "$gate_scenario_directory/package/scripts/gate.sh" "$gate_scenario_directory/project"
# 指纹不许碰真索引：直接在真索引上 git add -A 的话，每跑一次门禁，使用者没暂存的改动都被悄悄暂存。
# 只比指纹的值看不出这一点（两种算法算出来的树逐字节相同），所以直接比调用前后的 git status。
fingerprint_index_check=(bash -c '
  source "$1/lib.sh"; repository="$2"
  status_before="$(git -C "$repository" status --porcelain)"
  fingerprint="$(worktree_fingerprint "$repository")"
  status_after="$(git -C "$repository" status --porcelain)"
  [[ -n "$fingerprint" ]] || { echo "指纹是空的"; exit 1; }
  if [[ "$status_before" == "$status_after" ]]; then echo "调用前后 git status 相同"
  else printf "调用前：\n%s\n调用后：\n%s\n" "$status_before" "$status_after"; exit 1; fi' fingerprint_index_check)
fingerprint_repository="$temporary_directory/fingerprint-index"; mkdir -p "$fingerprint_repository"; git -C "$fingerprint_repository" init -q
printf '甲\n' > "$fingerprint_repository/a.md"; git -C "$fingerprint_repository" add a.md; git -C "$fingerprint_repository" -c user.name=t -c user.email=t@t commit -qm a
printf '改了没暂存\n' >> "$fingerprint_repository/a.md"; printf '没跟踪\n' > "$fingerprint_repository/b.md"
run_scripted "lib/工作区指纹不碰真索引" 0 "调用前后 git status 相同" -- "${fingerprint_index_check[@]}" "$SCRIPTS" "$fingerprint_repository"
# 单独起的阶段（不经 gate.sh）也比开跑与收尾的指纹：中途改了文件判红并列出那个文件，没改放行，不是 git 仓报本次未跑
worktree_watch_check=(bash -c '
  source "$1/lib.sh"; repository="$2"; start="$(worktree_fingerprint "$repository")"
  [[ "$3" == edit ]] && printf "跑到一半有人改了\n" >> "$repository/a.md"
  worktree_unchanged_since "$repository" "$start" "长阶段"' worktree_watch_check)
for worktree_watch_repository in worktree-watch-edit worktree-watch-none; do
  mkdir -p "$temporary_directory/$worktree_watch_repository"; git -C "$temporary_directory/$worktree_watch_repository" init -q
  printf '甲\n' > "$temporary_directory/$worktree_watch_repository/a.md"
done
run_scripted "lib/单独起的阶段中途改了文件要判红" 1 "长阶段跑的这段时间里工作区变了" "M	a.md" -- "${worktree_watch_check[@]}" "$SCRIPTS" "$temporary_directory/worktree-watch-edit" edit
run_scripted "lib/单独起的阶段没改文件放行" 0 "长阶段开跑与收尾的工作区指纹相同" -- "${worktree_watch_check[@]}" "$SCRIPTS" "$temporary_directory/worktree-watch-none" none
mkdir -p "$temporary_directory/not-a-repository"
run_scripted "lib/不是 git 仓报本次未跑" 2 "本次未跑" -- "${worktree_watch_check[@]}" "$SCRIPTS" "$temporary_directory/not-a-repository" none

# ── gate.sh：这一轮各阶段在 TMPDIR 里建了、跑完没删的要判红（rules/command-safety.md「测试镜像一律放临时目录」）──
# 外面给门禁一个空的 TMPDIR，跑完再看它：门禁要替阶段删掉留下的，自己这一轮的临时目录也不许留；
# 放进 GATE_CROSS_RUN_TMPDIR 的跨轮缓存留在外面，门禁不管。
temporary_leftover_check=(bash -c '
  mkdir -p "$3"
  env -u GATE_CROSS_RUN_TMPDIR TMPDIR="$3" bash "$1/scripts/gate.sh" "$2"; gate_exit_code=$?
  echo "门禁跑完，外面的 TMPDIR 里剩：$(ls -A "$3" | tr "\n" " ")（共 $(ls -A "$3" | wc -l) 项）"
  exit "$gate_exit_code"' temporary_leftover_check)
gate_scenario_directory="$temporary_directory/gate-temporary-leftover"; make_gate_package "$gate_scenario_directory/package"; make_staged_project "$gate_scenario_directory/project"
cat > "$gate_scenario_directory/project/.claude/gate.d/60-leave-image.sh" <<'STAGE'
#!/usr/bin/env bash
# gate-stage: 建了镜像不删
truncate -s 64M "$TMPDIR/sample-pool.img"
echo "  ✓ 建了 1 个镜像"
STAGE
git -C "$gate_scenario_directory/project" add -A && git -C "$gate_scenario_directory/project" -c user.name=t -c user.email=t@t commit -qm 加一个建了镜像不删的阶段
run_scripted "gate/阶段在 TMPDIR 里留下镜像要判红" 1 "跑完没删的有 1 项" "sample-pool.img" 门禁未通过 \
  "外面的 TMPDIR 里剩：（共 0 项）" -- "${temporary_leftover_check[@]}" "$gate_scenario_directory/package" "$gate_scenario_directory/project" "$gate_scenario_directory/outer-temporary"
gate_scenario_directory="$temporary_directory/gate-temporary-clean"; make_gate_package "$gate_scenario_directory/package"; make_staged_project "$gate_scenario_directory/project"
cat > "$gate_scenario_directory/project/.claude/gate.d/60-clean-image.sh" <<'STAGE'
#!/usr/bin/env bash
# gate-stage: 镜像用完就删、缓存放跨轮的地方
work="$(mktemp -d)"
trap 'rm -rf "${work:?}"' EXIT
truncate -s 64M "$work/pool.img"
mkdir -p "${GATE_CROSS_RUN_TMPDIR:-${TMPDIR:-/tmp}}/sample-cache"
echo "  ✓ 用完删了 1 个镜像"
STAGE
git -C "$gate_scenario_directory/project" add -A && git -C "$gate_scenario_directory/project" -c user.name=t -c user.email=t@t commit -qm 加一个用完就删的阶段
run_scripted "gate/阶段用完就删、缓存放 GATE_CROSS_RUN_TMPDIR 不判红" 0 "跑完都删了（剩 0 项）" "已实现的门禁阶段全部通过" \
  "外面的 TMPDIR 里剩：sample-cache （共 1 项）" -- "${temporary_leftover_check[@]}" "$gate_scenario_directory/package" "$gate_scenario_directory/project" "$gate_scenario_directory/outer-temporary"
# 嵌套跑（外层门禁里再起一道门禁）：GATE_CROSS_RUN_TMPDIR 沿用外层给的，缓存落到外层指的地方，不落进里层的 TMPDIR
nested_cross_run_check=(bash -c '
  mkdir -p "$3" "$4"
  GATE_CROSS_RUN_TMPDIR="$4" TMPDIR="$3" bash "$1/scripts/gate.sh" "$2"; gate_exit_code=$?
  echo "里层 TMPDIR 剩 $(ls -A "$3" | wc -l) 项；外层指的跨轮目录里有：$(ls -A "$4" | tr "\n" " ")"
  exit "$gate_exit_code"' nested_cross_run_check)
run_scripted "gate/嵌套跑时沿用外层的 GATE_CROSS_RUN_TMPDIR" 0 "里层 TMPDIR 剩 0 项；外层指的跨轮目录里有：sample-cache" -- \
  "${nested_cross_run_check[@]}" "$gate_scenario_directory/package" "$gate_scenario_directory/project" "$gate_scenario_directory/inner-temporary" "$gate_scenario_directory/outer-cross-run"
# 有阶段判红、把现场留在 TMPDIR 里、出路里点了它的路径：这一项不判，这一轮的临时目录整个留着
gate_scenario_directory="$temporary_directory/gate-temporary-scene"; make_gate_package "$gate_scenario_directory/package"; make_staged_project "$gate_scenario_directory/project"
cat > "$gate_scenario_directory/project/.claude/gate.d/60-keep-scene.sh" <<'STAGE'
#!/usr/bin/env bash
# gate-stage: 判红时留现场
mkdir -p "$TMPDIR/scene" && echo 对不上 > "$TMPDIR/scene/check.txt"
echo "  ✗ 判红，现场没清：$TMPDIR/scene"
echo "     → 看 $TMPDIR/scene/check.txt"
exit 1
STAGE
git -C "$gate_scenario_directory/project" add -A && git -C "$gate_scenario_directory/project" -c user.name=t -c user.email=t@t commit -qm 加一个判红时留现场的阶段
scene_kept_check=(bash -c '
  mkdir -p "$3"
  env -u GATE_CROSS_RUN_TMPDIR TMPDIR="$3" bash "$1/scripts/gate.sh" "$2"; gate_exit_code=$?
  echo "门禁跑完，出路里点名的现场还在：$(find "$3" -path "*/scene/check.txt" | wc -l) 份"
  exit "$gate_exit_code"' scene_kept_check)
run_scripted "gate/有阶段判红时留着这一轮的临时目录" 1 "这一项不判" "跑完没留下临时文件  本次未判" \
  "出路里点名的现场还在：1 份" -- "${scene_kept_check[@]}" "$gate_scenario_directory/package" "$gate_scenario_directory/project" "$gate_scenario_directory/outer-temporary"
# 判红时留下的：同一个项目根的只留最近 3 个，更早的由之后那一轮删掉，还在的每一轮都列出来。
# 没标记的（别的会话正在跑的那一轮）与别的项目根留下的不碰、不列；删不掉的只报，门禁照样跑完、打汇总。
repeated_scene_check=(bash -c '
  project_root_physical="$(cd "$2" && pwd -P)"
  mkdir -p "$3/gate-run.unmarked-in-progress" "$3/gate-run.other-project" "$3/gate-run.stuck/read-only"
  printf "1\t/some/other/project\n" > "$3/gate-run.other-project/.kept-by-gate"
  printf "2\t%s\n" "$project_root_physical" > "$3/gate-run.stuck/.kept-by-gate"
  touch "$3/gate-run.stuck/read-only/file"; chmod 555 "$3/gate-run.stuck/read-only"
  for run_number in 1 2 3 4; do env -u GATE_CROSS_RUN_TMPDIR TMPDIR="$3" bash "$1/scripts/gate.sh" "$2" > "$3.run-$run_number" 2>&1; done
  chmod 755 "$3/gate-run.stuck/read-only"
  cat "$3.run-4"
  echo "没标记的还在 $(find "$3" -maxdepth 1 -name gate-run.unmarked-in-progress | wc -l) 个；别的项目留的还在 $(find "$3" -maxdepth 1 -name gate-run.other-project | wc -l) 个、列出来 $(grep -c other-project "$3.run-4") 次"
  echo "删不掉的那个还带着标记：$(find "$3/gate-run.stuck" -maxdepth 1 -name .kept-by-gate | wc -l)"
  echo "这个项目根留着能删的：$(grep -l "$project_root_physical" "$3"/gate-run.*/.kept-by-gate | grep -vc gate-run.stuck) 个"' repeated_scene_check)
run_scripted "gate/判红时留下的临时目录只留最近 3 个" 0 "删掉更早的" "删不掉（权限或挂载点）" "之前判红时留下的临时目录还在" "门禁未通过" \
  "没标记的还在 1 个；别的项目留的还在 1 个、列出来 0 次" "删不掉的那个还带着标记：1" "这个项目根留着能删的：3 个" -- \
  "${repeated_scene_check[@]}" "$gate_scenario_directory/package" "$gate_scenario_directory/project" "$gate_scenario_directory/outer-temporary-repeated"

# Show me test 退 3 = 无对象可判，记「本次未跑」不记通过。
gate_package="$temporary_directory/gate-show-me-test-exit-3"; make_gate_package "$gate_package"
printf '#!/usr/bin/env bash\nexit 3\n' > "$gate_package/scripts/show-me-test.sh"
run_scripted "gate/Show me test 无对象可判记本次未跑" 0 "Show me test        本次无对象可判" -- bash "$gate_package/scripts/gate.sh" "$gate_package"

# 跑的不是项目里装的那份副本时，这条检查测的就不是它名字说的东西，必须判红。
gate_scenario_directory="$temporary_directory/gate-not-copy"; make_gate_package "$gate_scenario_directory/package"; mkdir -p "$gate_scenario_directory/project/.claude/f"
printf '0.0.0\n' > "$gate_scenario_directory/project/.singlefs-ai-sop-version"
printf '0.0.9\n' > "$gate_scenario_directory/project/.claude/f/VERSION"
run_scripted "gate/跑的不是项目里那份副本要判红" 1 "跑的不是项目里那份副本" -- bash "$gate_scenario_directory/package/scripts/gate.sh" "$gate_scenario_directory/project"

# 有 .rs 却没有 Cargo.toml：这些代码根本没被构建过，不能当「本阶段不适用」放过。
gate_scenario_directory="$temporary_directory/gate-no-cargo"; make_gate_package "$gate_scenario_directory/project/.claude/f"
printf '0.0.0\n' > "$gate_scenario_directory/project/.singlefs-ai-sop-version"
mkdir -p "$gate_scenario_directory/project/crates/foo/src"; printf 'pub fn f() {}\n' > "$gate_scenario_directory/project/crates/foo/src/lib.rs"
run_scripted "gate/有 .rs 却没有 Cargo.toml 要判红" 1 "这些代码根本没被构建过" -- \
  bash "$gate_scenario_directory/project/.claude/f/scripts/gate.sh" "$gate_scenario_directory/project"

# 规范副本被 .gitignore 挡着时，--staged 要把它原样拷进临时树，否则项目里的包装脚本转发不到。
gate_scenario_directory="$temporary_directory/gate-copy-into"; mkdir -p "$gate_scenario_directory/project/.claude/gate.d"; make_gate_package "$gate_scenario_directory/project/.claude/f"
printf '0.0.0\n' > "$gate_scenario_directory/project/.singlefs-ai-sop-version"
printf '.claude/f/\n' > "$gate_scenario_directory/project/.gitignore"
printf '#!/usr/bin/env bash\n# gate-stage: 副本在不在\nif [[ -d "${1:?}/.claude/f" ]]; then echo "  %s 副本在（查了 1 项）"; else echo "  副本不在"; exit 1; fi\n' ✓ > "$gate_scenario_directory/project/.claude/gate.d/80-copy.sh"
git -C "$gate_scenario_directory/project" init -q && git -C "$gate_scenario_directory/project" add -A && git -C "$gate_scenario_directory/project" -c user.name=t -c user.email=t@t commit -qm base
run_scripted "gate/--staged 把不进 git 的副本拷进临时树" 0 "副本在" -- \
  bash "$gate_scenario_directory/project/.claude/f/scripts/gate.sh" --staged "$gate_scenario_directory/project"

# ── gate.sh：「本次未跑」都要进汇总，不记通过 ──────────────
# 阶段只跑了一部分时，用 lib.sh 的 report_not_run 报出来，gate.sh 收进汇总；侧信道的文件不算阶段留下的临时文件
gate_package="$temporary_directory/gate-not-run-side-channel"; make_gate_package "$gate_package"
printf '#!/usr/bin/env bash\n%s\nsource "$(dirname "$0")/lib.sh"\nreport_not_run "样本：缺一样工具，这几个用例没跑"\nexit 0\n' "$STUB_CONDITIONS" > "$gate_package/scripts/selftest.sh"
run_scripted "gate/阶段报的本次未跑一部分进汇总" 0 "门禁判别力        本次未跑一部分：样本：缺一样工具，这几个用例没跑" -- bash "$gate_package/scripts/gate.sh" "$gate_package"
run_scripted "gate/侧信道不算阶段留下的临时文件" 0 "跑完都删了（剩 0 项）" -- bash "$gate_package/scripts/gate.sh" "$gate_package"
# 无对象可判的几种都记本次未跑：SOP 仓自身没有版本戳可判；没有 .rs 也没有 Cargo.toml
gate_package="$temporary_directory/gate-self-not-run"; make_gate_package "$gate_package"
run_scripted "gate/SOP 仓自身的规范版本记本次未跑" 0 "规范版本            本次无对象可判：本仓即 SOP 本身" -- bash "$gate_package/scripts/gate.sh" "$gate_package"
run_scripted "gate/没有 .rs 也没有 Cargo.toml 记本次未跑" 0 "构建与单测          本次无对象可判：项目里没有 .rs" -- bash "$gate_package/scripts/gate.sh" "$gate_package"
# 规则清单、各语言同步、版本纪律退 77 记本次未跑，不当失败记
for stage_stub_and_name in manifest:规则清单 i18n-sync:各语言同步 version-discipline:版本纪律; do
  stage_stub="${stage_stub_and_name%%:*}"; stage_name="${stage_stub_and_name#*:}"
  gate_package="$temporary_directory/gate-77-$stage_stub"; make_gate_package "$gate_package"
  printf '#!/usr/bin/env bash\n%s\necho "  样本：本阶段无对象可判"\nexit 77\n' "$STUB_CONDITIONS" > "$gate_package/scripts/$stage_stub.sh"
  run_scripted "gate/$stage_name 退 77 记本次未跑" 0 "$stage_name        本次无对象可判" -- bash "$gate_package/scripts/gate.sh" "$gate_package"
done
# 有 .rs 就要有 Cargo.toml，不只看 crates/
gate_scenario_directory="$temporary_directory/gate-rust-source-elsewhere"; make_gate_package "$gate_scenario_directory/project/.claude/f"
printf '0.0.0\n' > "$gate_scenario_directory/project/.singlefs-ai-sop-version"
mkdir -p "$gate_scenario_directory/project/tools/probe/src"; printf 'pub fn f() {}\n' > "$gate_scenario_directory/project/tools/probe/src/lib.rs"
run_scripted "gate/crates 之外的 .rs 没有 Cargo.toml 也要判红" 1 "这些代码根本没被构建过（例：tools/probe/src/lib.rs）" -- \
  bash "$gate_scenario_directory/project/.claude/f/scripts/gate.sh" "$gate_scenario_directory/project"
# 项目根没有 Cargo.toml，而 .rs 在自带 Cargo.toml 的子目录里：它有自己的构建，不判「没被构建过」，记本次未跑
gate_scenario_directory="$temporary_directory/gate-rust-source-subcrate"; make_gate_package "$gate_scenario_directory/project/.claude/f"
printf '0.0.0\n' > "$gate_scenario_directory/project/.singlefs-ai-sop-version"
mkdir -p "$gate_scenario_directory/project/research/probe/src"; printf 'pub fn f() {}\n' > "$gate_scenario_directory/project/research/probe/src/lib.rs"
printf '[package]\nname = "probe"\nversion = "0.1.0"\n' > "$gate_scenario_directory/project/research/probe/Cargo.toml"
run_scripted "gate/.rs 在自带 Cargo.toml 的子目录里不判没构建过" 0 "构建与单测          本次无对象可判：项目根没有 Cargo.toml，.rs 都在自带 Cargo.toml 的子目录里" -- \
  bash "$gate_scenario_directory/project/.claude/f/scripts/gate.sh" "$gate_scenario_directory/project"
# doc-lint 报不出未实现清单（它的条件不满足、或崩了）要判红，不许吞掉、让未实现清单静默变短
gate_package="$temporary_directory/gate-doc-lint-not-implemented-fails"; make_gate_package "$gate_package"
printf '#!/usr/bin/env bash\n%s\nif [[ "${1:-}" == --not-impl ]]; then echo "  样本：未实现清单取不出来" >&2; exit 78; fi\nexit 0\n' "$STUB_CONDITIONS" > "$gate_package/scripts/doc-lint.sh"
run_scripted "gate/doc-lint 报不出未实现项要判红" 1 "取不到 doc-lint 报的未实现项（doc-lint.sh --not-impl 退出码 78）" -- bash "$gate_package/scripts/gate.sh" "$gate_package"
# rules-lint 在本包的语言上整项没实现（退 77）：记本次未跑、它报的那一行进未实现清单
gate_package="$temporary_directory/gate-rules-not-implemented"; make_gate_package "$gate_package"
printf '#!/usr/bin/env bash\n%s\nif [[ "${1:-}" == --not-impl ]]; then echo "规则纪律（xx）：本语言没有词表，这一项未实现"; exit 0; fi\nexit 77\n' "$STUB_CONDITIONS" > "$gate_package/scripts/rules-lint.sh"
run_scripted "gate/rules-lint 整项未实现记本次未跑并进未实现清单" 0 "规则纪律        本次无对象可判" \
  "未实现段：规则纪律（xx） 最终判据 命名纪律（shell）" -- \
  "${gate_with_not_implemented_section[@]}" "$gate_package" "$gate_package" "$temporary_directory/gate-rules-not-implemented.out"
# 只实现了一部分（英文、日文）：实现了的照判——判红就红，没实现的那几条照样进未实现清单
gate_package="$temporary_directory/gate-rules-partial-red"; make_gate_package "$gate_package"
printf '#!/usr/bin/env bash\n%s\nif [[ "${1:-}" == --not-impl ]]; then echo "规则纪律（en）：有几条只有中文词表"; exit 0; fi\necho "  桩 rules-lint 判红"; exit 1\n' "$STUB_CONDITIONS" > "$gate_package/scripts/rules-lint.sh"
run_scripted "gate/rules-lint 部分实现时照判、判红就红" 1 "桩 rules-lint 判红" "门禁未通过" \
  "未实现段：规则纪律（en） 最终判据 命名纪律（shell）" -- \
  "${gate_with_not_implemented_section[@]}" "$gate_package" "$gate_package" "$temporary_directory/gate-rules-partial-red.out"
gate_package="$temporary_directory/gate-rules-not-implemented-fails"; make_gate_package "$gate_package"
printf '#!/usr/bin/env bash\n%s\nif [[ "${1:-}" == --not-impl ]]; then exit 78; fi\nexit 0\n' "$STUB_CONDITIONS" > "$gate_package/scripts/rules-lint.sh"
run_scripted "gate/rules-lint 报不出未实现项要判红" 1 "取不到 rules-lint 报的未实现项" -- bash "$gate_package/scripts/gate.sh" "$gate_package"
# 符号链接形式的本地阶段也要跑：find -type f 会把它排掉，不跑、不进未跑清单，汇总里也没有
gate_scenario_directory="$temporary_directory/gate-symlink-stage"; make_gate_package "$gate_scenario_directory/package"; make_staged_project "$gate_scenario_directory/project"
mkdir -p "$gate_scenario_directory/project/.claude/stages"
printf '#!/usr/bin/env bash\n# gate-stage: 链接进来的阶段\necho "  %s 链接进来的阶段跑了（查了 1 项）"\n' ✓ > "$gate_scenario_directory/project/.claude/stages/probe.sh"
ln -s ../stages/probe.sh "$gate_scenario_directory/project/.claude/gate.d/65-linked.sh"
run_scripted "gate/符号链接形式的本地阶段也跑" 0 "链接进来的阶段跑了" -- bash "$gate_scenario_directory/package/scripts/gate.sh" "$gate_scenario_directory/project"
# gate-ok 写不进去要说出来（不判红：后果只是下一轮的窗口更宽）：update-ref 的失败被吞掉的话，人以为窗口已经前移了
gate_scenario_directory="$temporary_directory/gate-ok-reference-unwritable"; make_gate_package "$gate_scenario_directory/package"; make_staged_project "$gate_scenario_directory/project"
printf '占住 refs/sop 这个名字\n' > "$gate_scenario_directory/project/.git/refs/sop"
run_scripted "gate/gate-ok 写不进去要说出来" 0 "gate-ok 没写进去" -- bash "$gate_scenario_directory/package/scripts/gate.sh" "$gate_scenario_directory/project"
# --staged 中途在 set -e 下断掉（这里是往临时树里建 .claude 失败）也要说出来，不能只剩那条命令自己的一句 stderr
gate_scenario_directory="$temporary_directory/gate-staged-halt"; make_gate_package "$gate_scenario_directory/package"; mkdir -p "$gate_scenario_directory/project"
printf '0.0.0\n' > "$gate_scenario_directory/project/.singlefs-ai-sop-version"; printf '占位\n' > "$gate_scenario_directory/project/.claude"
git -C "$gate_scenario_directory/project" init -q && git -C "$gate_scenario_directory/project" add -A && git -C "$gate_scenario_directory/project" -c user.name=t -c user.email=t@t commit -qm base
rm "$gate_scenario_directory/project/.claude"; mkdir -p "$gate_scenario_directory/project/.claude/f"
run_scripted "gate/--staged 中途断掉要说出来" 1 "--staged 没跑完就退出了" -- bash "$gate_scenario_directory/package/scripts/gate.sh" --staged "$gate_scenario_directory/project"
# --staged 跑到一半收到 TERM：清理跑两次也不许把「没跑完」那句与退出码吞掉（第二次 git worktree remove 失败时，set -e 会在 trap 里退 128）。
# 用 TERM 不用 INT：非交互 shell 里 & 起的后台进程忽略 INT，trap 也设不上
gate_scenario_directory="$temporary_directory/gate-staged-term"; make_gate_package "$gate_scenario_directory/package"; make_staged_project "$gate_scenario_directory/project"
printf '#!/usr/bin/env bash\n# gate-stage: 慢阶段\ntouch "%s"\nsleep 2\necho "  ✓ 慢阶段跑完（查了 1 项）"\n' "$gate_scenario_directory/slow-stage-started" > "$gate_scenario_directory/project/.claude/gate.d/60-slow.sh"
git -C "$gate_scenario_directory/project" add -A && git -C "$gate_scenario_directory/project" -c user.name=t -c user.email=t@t commit -qm slow
gate_terminated_while_staged=(bash -c '
  mkdir -p "$2.temporary"
  TMPDIR="$2.temporary" bash "$1/scripts/gate.sh" --staged "$2" > "$3" 2>&1 & gate_pid=$!
  for attempt in $(seq 100); do [[ -e "$4" ]] && break; sleep 0.1; done
  kill -TERM "$gate_pid"; wait "$gate_pid"; gate_exit_code=$?
  cat "$3"; echo "worktree 剩 $(git -C "$2" worktree list | wc -l) 个"
  exit "$gate_exit_code"' gate_terminated_while_staged)
run_scripted "gate/--staged 被 TERM 打断也要说出来" 143 "--staged 没跑完就退出了（退出码 143）" "worktree 剩 1 个" \
  -- "${gate_terminated_while_staged[@]}" "$gate_scenario_directory/package" "$gate_scenario_directory/project" "$gate_scenario_directory/out.txt" "$gate_scenario_directory/slow-stage-started"
# --staged：clippy 特性组合登记源仓有而 HEAD + 暂存区里没有，里层的 clippy 会退回默认的两趟，判红
gate_scenario_directory="$temporary_directory/gate-staged-clippy-combinations"; make_gate_package "$gate_scenario_directory/package"; make_staged_project "$gate_scenario_directory/project"
printf -- '--all-features  # 样本：工作区里有、没进暂存区的特性组合登记\n' > "$gate_scenario_directory/project/.claude/clippy-feature-combinations"
run_scripted "gate/--staged 时 clippy 特性组合登记没进暂存区要判红" 1 "HEAD + 暂存区里没有它" "会退回默认的两趟特性组合" -- bash "$gate_scenario_directory/package/scripts/gate.sh" --staged "$gate_scenario_directory/project"
