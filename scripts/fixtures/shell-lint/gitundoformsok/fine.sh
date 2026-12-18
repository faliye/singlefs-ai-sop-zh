#!/usr/bin/env bash
# 样本：带全局选项、写成变量的 git，跑的不是撤销命令，不该红。
GIT=git; repo="$PWD"
git -C "$repo" log --oneline -1
git --no-pager log -p -1
git -c core.x=1 status
"$GIT" diff --stat
git commit -m "checkout 那处改好了"
