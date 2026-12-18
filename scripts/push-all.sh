#!/usr/bin/env bash
# admission: always 由人决定什么时候推；它自己先把全部语言仓验一遍，验不过一个都不推
# run-condition: command git
# run-condition: single-instance
# 各语言仓一起验、一起推：先把 I18N 里声明的全部语言仓验一遍，验完才连远端，逐个推验过的那个提交。
#
#   push-all.sh [各语言仓所在目录]      推 master 只走这一条路
#   钩子 scripts/githooks/pre-push 拒绝直接 git push master，指回这里（每个语言仓各启用一次：
#   git config core.hooksPath scripts/githooks）。
#
# 门禁只在本地跑、看不见远端，一个仓一个仓推会让远端上几种语言不是同一版规矩（实测只推了 zh、en / ja 落后两个提交，没人报警）。
# 先验、后连远端：git push 先连上远端再跑 pre-push，十几分钟的验证会让连接闲到被掐断（实测验完之后 Broken pipe）。
#
# 任何一项不过就一个仓都不推：语言仓都在（兄弟目录，同 i18n-sync.sh 的约定）；在 master 上、工作区干净
# （推的是提交，门禁验的是工作区）；VERSION 相同；scripts/gate.sh 全绿；验完到推之间 HEAD 没变、工作区仍干净。
# 推的是 <验过的提交>:refs/heads/master，其余语言仓先推、本仓最后；每次 push 带 SOP_PUSH_ALL_INNER=1，钩子见它放行。
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
preflight "${BASH_SOURCE[0]}" "$@"; set -- ${PREFLIGHT_ARGUMENTS[@]+"${PREFLIGHT_ARGUMENTS[@]}"}

# 从 git 钩子或 worktree 里调时 GIT_DIR 指向本仓、压过 `git -C`，不清掉的话对其余语言仓的查验和 push 都落在本仓上
# （实测；自证「带着 GIT_DIR 在 git worktree 里跑」那一例守着这一行）。
# shellcheck disable=SC2046
unset $(git rev-parse --local-env-vars)

PACKAGE_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
repositories_parent="${1:-$(dirname "$PACKAGE_ROOT")}"
[[ -d "$repositories_parent" ]] || die "找不到各语言仓所在的目录：$repositories_parent" \
  "给各语言仓所在的目录（绝对路径，或相对当前目录），或者不带参数跑（默认是本仓的上一层）。"
# 先取成绝对路径：各仓的门禁要 cd 进仓里跑，相对路径到那里就指歪了
repositories_parent="$(cd "$repositories_parent" && pwd)"

family="$(package_i18n_value family)"; this_language="$(package_i18n_value this)"
read -r -a languages <<< "$(package_i18n_value languages)"
[[ -n "$family" && ${#languages[@]} -gt 0 ]] || die "读不出 $PACKAGE_ROOT/I18N 里的 family 或 languages" \
  "I18N 要有 family=<仓名前缀> 与 languages=<语言…> 两行，写法见 i18n-sync.sh"
# 本仓最后推、推的是验过的那个提交：this= 不在 languages= 里的话，本仓既没验也没记 HEAD，要等别的仓都推完才在这里断掉
[[ -n "$this_language" && " ${languages[*]} " == *" $this_language "* ]] || die "I18N 的 this=${this_language:-（空）} 不在 languages=（${languages[*]}）里，一个仓都没推" \
  "改 $PACKAGE_ROOT/I18N：this= 写本仓的语言，languages= 里要有它；各语言仓的 I18N 由参照仓的 i18n-sync.sh --update 统一写"

repository_of() { # 本仓就用本仓自己的路径，不要求它也在兄弟目录里
  if [[ "$1" == "$this_language" ]]; then printf '%s' "$PACKAGE_ROOT"
  else printf '%s' "$repositories_parent/$family-$1"; fi
}

work_directory="$(mktemp -d)"; trap 'rm -rf "${work_directory:?}"' EXIT
failures=0; reference_language=""; reference_version=""
declare -A verified_head=() push_remote=()

head1 "各语言仓一起验"
for language in "${languages[@]}"; do
  repository="$(repository_of "$language")"
  if ! git -C "$repository" rev-parse --git-dir >/dev/null 2>&1; then
    bad "$language：找不到语言仓 $repository"
    howto "把 $family-$language clone 到 $repositories_parent 下，或把各语言仓所在的目录作为参数传进来"
    failures=$((failures+1)); continue
  fi
  branch="$(git -C "$repository" symbolic-ref --quiet --short HEAD || echo '（游离 HEAD）')"
  if [[ "$branch" != master ]]; then
    bad "$language：当前在 $branch，不在 master"
    howto "在 $repository 里切回 master 再推；别的分支不走这条一起推的路"
    failures=$((failures+1))
  fi
  if [[ -n "$(git -C "$repository" status --porcelain)" ]]; then
    bad "$language：工作区不干净，推出去的提交和门禁验的工作区不是同一份"
    howto "在 $repository 里把改动提交或挪走（git stash）再推；git -C $repository status 看是哪些"
    failures=$((failures+1))
  fi
  verified_head[$language]="$(git -C "$repository" rev-parse HEAD)"
  # 推往 master 跟踪的那个远端，不写死 origin：远端另起了名字的仓，验完十几分钟才在推那一步红，几个仓推了一半。
  push_remote[$language]="$(git -C "$repository" config --get branch.master.remote || true)"
  [[ -n "${push_remote[$language]}" ]] || push_remote[$language]=origin
  if ! git -C "$repository" remote get-url "${push_remote[$language]}" >/dev/null 2>&1; then
    bad "$language：没有远端 ${push_remote[$language]}（master 跟踪的远端，没设跟踪时取 origin）"
    howto "在 $repository 里 git remote -v 看远端叫什么，再 git branch --set-upstream-to=<远端>/master master"
    failures=$((failures+1))
  fi
  version="$(cat "$repository/VERSION" 2>/dev/null || true)"
  if [[ -z "$reference_language" ]]; then
    reference_language="$language"; reference_version="$version"
  elif [[ "$version" != "$reference_version" ]]; then
    bad "$language：VERSION 是 ${version:-（空）}，而 $reference_language 是 $reference_version"
    howto "用 scripts/bump.sh <版本> 一次升全部语言，别一个仓一个仓手改"
    failures=$((failures+1))
  fi
done

if (( failures == 0 )); then
  for language in "${languages[@]}"; do
    repository="$(repository_of "$language")"
    gate_log="$work_directory/gate-$language.log"
    if ( cd "$repository" && bash scripts/gate.sh "$repository" ) > "$gate_log" 2>&1; then
      ok "$language：门禁全绿（输出 $(wc -l < "$gate_log") 行）"
    else
      bad "$language：门禁没过，末尾 15 行："
      tail -n 15 "$gate_log" | sed 's/^/        /'
      howto "在 $repository 里跑 bash scripts/gate.sh 看红在哪，修完提交后重推"
      failures=$((failures+1))
    fi
  done
else
  warn "前面有 $failures 项不过，各仓的门禁这次没跑"
fi

if (( failures > 0 )); then
  bad "一个仓都没推：$failures 项不过"
  howto "按上面每一项的「怎么办」修完，再跑 bash scripts/push-all.sh"
  exit 1
fi

# 验完到推之间有人提交、或改了工作区，推出去的就不是验过的那一份。门禁要跑十几分钟，这段时间足够别的会话动手。
for language in "${languages[@]}"; do
  repository="$(repository_of "$language")"
  if [[ "$(git -C "$repository" rev-parse HEAD)" != "${verified_head[$language]}" ]]; then
    bad "$language：验完之后 HEAD 变了（验的是 ${verified_head[$language]:0:7}，现在是 $(git -C "$repository" rev-parse --short HEAD)），推的就不是验过的那一份"
    howto "等改动停下，再跑一次 bash scripts/push-all.sh，让它把现在的 HEAD 重新验一遍"
    failures=$((failures+1))
  elif [[ -n "$(git -C "$repository" status --porcelain)" ]]; then
    bad "$language：验完之后工作区又有了改动"
    howto "把改动提交或挪走（git stash），再跑一次 bash scripts/push-all.sh"
    failures=$((failures+1))
  fi
done
if (( failures > 0 )); then
  bad "一个仓都没推：验完之后有 $failures 个仓变了"
  howto "按上面每一项的「怎么办」处理完，重跑 bash scripts/push-all.sh"
  exit 1
fi
ok "${#languages[@]} 个语言仓都验过：同在 master、工作区干净、VERSION 都是 $reference_version、门禁全绿"

head1 "各语言仓一起推"
push_order=()
for language in "${languages[@]}"; do [[ "$language" == "$this_language" ]] || push_order+=("$language"); done
push_order+=("$this_language")
pushed_languages=()
for language in "${push_order[@]}"; do
  repository="$(repository_of "$language")"
  push_log="$work_directory/push-$language.log"
  if SOP_PUSH_ALL_INNER=1 git -C "$repository" push "${push_remote[$language]}" "${verified_head[$language]}:refs/heads/master" > "$push_log" 2>&1; then
    pushed_languages+=("$language")
    ok "$language：已推（${verified_head[$language]:0:7}）"
  else
    bad "$language：推送失败，git 的原话："
    sed 's/^/        /' "$push_log"
    howto "已经推上去的：${pushed_languages[*]:-无}；排在 $language 后面的都没推。" \
          "修好 $language 的推送（多半是远端有本地没有的提交：先 git -C $repository pull --rebase，连接断了就直接重跑）" \
          "再跑 bash scripts/push-all.sh，已经推上去的仓会显示 up-to-date"
    exit 1
  fi
done
ok "${#languages[@]} 个语言仓都推上去了，同在 $reference_version"
