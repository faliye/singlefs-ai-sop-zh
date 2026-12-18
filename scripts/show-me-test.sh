#!/usr/bin/env bash
# admission: always 判的是这一次 diff 窗口里的改动，窗口随提交在动
# run-condition: command git
# Show me test 阶段：改了 crates 代码就必须带测试（rules/show-me-test.md）。
#
#   show-me-test.sh <项目根>
#
# 退出码：0 = 通过；1 = 拒收，或判不了（改动清单取不全、哪些只改了注释判不出）；3 = 无对象可判（工作区与基准无差异，
#   或差异里没有 crates 代码；只改了注释的 crates 文件不算代码，逐个报出来），gate.sh 记 NOT_RUN，不算通过。
#
# 下面各处「不算数」都是对抗测试实测过的绕法，逐条写在代码旁。build.rs 编译期执行，算代码。
# 弄坏开关（只给 scripts/selftest.sh 证红用）：
#   SHOW_ME_TEST_BREAK=comments-count-as-code  不摘只改注释的文件，照代码算；selftest 的「show-me-test/只改注释不算改了代码」红
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
preflight "${BASH_SOURCE[0]}" "$@"; set -- ${PREFLIGHT_ARGUMENTS[@]+"${PREFLIGHT_ARGUMENTS[@]}"}

PROJECT_ROOT="${1:-$(project_root)}"
[[ -d "$PROJECT_ROOT" ]] || die "找不到项目根：$PROJECT_ROOT" \
  "把项目根作为第一个参数传进来： bash scripts/show-me-test.sh <项目根>"

DIFF_BASE="$(diff_base "$PROJECT_ROOT")"
say "  diff 基准：$DIFF_BASE"
changed_file_text="$(changed_files "$PROJECT_ROOT" "$DIFF_BASE")" || die "取不到相对基准 $DIFF_BASE 的改动清单（git diff / ls-files 失败，原话在上面）" \
  "先在 $PROJECT_ROOT 跑 git status 与 git diff --name-only $DIFF_BASE 看 git 报什么，修好再跑。" \
  "清单少一截时，这一条会把改了代码判成「无对象可判」，所以取不全就不判。"

if [[ -z "$changed_file_text" ]]; then
  # 无变更不判失败：否则「刚装完就有一格红」成了常态，红就不再是信号。
  warn "工作区与基准无差异 —— 本阶段无对象可判（这不是通过）"
  exit 3
fi

code_changed="$(printf '%s\n' "$changed_file_text" | grep -E '^crates/.*/(src/.*\.rs|build\.rs)$' || true)"
# 只改了注释的 Rust 文件不算改了代码：去掉注释与空白之后代码词元与基准逐个相同，文档注释里会编成 doctest 的代码块照代码算（判法在 comment-only-change.py）
comment_only=""
if [[ -n "$code_changed" && "${SHOW_ME_TEST_BREAK:-}" != comments-count-as-code ]]; then
  mapfile -t code_changed_list <<<"$code_changed"
  comment_only="$(python3 "$(dirname "${BASH_SOURCE[0]}")/comment-only-change.py" "$PROJECT_ROOT" "$DIFF_BASE" "${code_changed_list[@]}")" \
    || die "判不出哪些 crates 文件只改了注释（comment-only-change.py 判不了，原话在上面）" \
           "核基准 $DIFF_BASE 在不在、改动清单里的路径对不对，修好再跑；判不了的不当只改注释。"
  [[ -n "$comment_only" ]] && code_changed="$(grep -vxF -f <(printf '%s\n' "$comment_only") <<<"$code_changed" || true)"
fi
comment_only_count="$(grep -c . <<<"$comment_only" || true)"
# 测试标注由 comment-only-change.py --test-markers 找：注释与字面量用 rust-lexer.py 抹掉（块注释、行尾的 /* */、字符串里写的都不算），
# 只看会被编译的位置；源码里要落在新加的行上，tests、benches、fuzz 下改动了的测试文件里有标注就算。
mapfile -t changed_rust_files < <(printf '%s\n' "$changed_file_text" | grep -E '\.rs$' || true)
test_markers_found=""
if [[ ${#changed_rust_files[@]} -gt 0 ]]; then
  test_markers_found="$(python3 "$(dirname "${BASH_SOURCE[0]}")/comment-only-change.py" --test-markers "$PROJECT_ROOT" "$DIFF_BASE" "${changed_rust_files[@]}")" \
    || die "找不出这一次带进来的测试标注（comment-only-change.py --test-markers 判不了，原话在上面）" \
           "核基准 $DIFF_BASE 在不在、改动清单里的路径对不对，修好再跑；判不了的不当带了测试。"
fi
test_files="$(grep -vE ':[0-9]+$' <<<"$test_markers_found" | grep . || true)"
test_lines="$(grep -E ':[0-9]+$' <<<"$test_markers_found" || true)"

if [[ -z "$code_changed" ]]; then
  # 与「无差异」同一个口径：有差异但一行 crates 代码都没改，同样没有要判的对象，记本次未跑、不记通过
  warn "改动里没有 crates 代码（查了 $(printf '%s\n' "$changed_file_text" | grep -c .) 个改动的文件，只有文档 / 脚本 / 只改注释的 crates 文件 ${comment_only_count} 个）—— 本阶段无对象可判（这不是通过）"
  [[ -n "$comment_only" ]] && printf '%s\n' "$comment_only" | sed 's/^/        只改注释: /'
  exit 3
elif [[ -n "$test_markers_found" ]]; then
  ok "代码改动伴随测试改动（改了 $(printf '%s\n' "$code_changed" | grep -c .) 个代码文件）"
  [[ -n "$comment_only" ]] && printf '%s\n' "$comment_only" | sed 's/^/        只改注释、不算代码: /'
  [[ -n "$test_files" ]] && printf '%s\n' "$test_files" | sed 's/^/        测试文件: /'
  [[ -n "$test_lines" ]] && say "        新增测试标注 $(printf '%s\n' "$test_lines" | grep -c .) 处"
  warn "脚本只能验证「有测试」，验证不了「测试会红」——"
  warn "  按 rules/show-me-test.md，请在 commit message 写明你是怎么确认它会红的"
  exit 0
else
  bad "改了 crates 代码但没有任何测试改动，按 rules/show-me-test.md 拒收："
  printf '%s\n' "$code_changed" | sed 's/^/        /'
  howto "给这次改动补测试。不确定怎么测的话，按改动类型对号入座：" \
    "纯函数 / 数据结构   → 同文件里加 #[cfg(test)] mod tests，最省事" \
    "涉及项目的不变量    → 先在 kb/invariants.md 加一条不变量，再加一个检查实现它" \
    "要起环境才验得到    → 用项目自己的验证手段（登记在 .claude/gate-not-implemented.tsv 的那几项）验，说明怎么验的" \
    "" \
    "写完把被测代码改坏一次，确认测试真的变红，再改回来——" \
    "并在 commit message 里写明你是怎么确认的。" \
    "注释里的 #[test] 不算数；tests/ 下的文件也要真的含 #[test] 等标注才算。"
  exit 1
fi
