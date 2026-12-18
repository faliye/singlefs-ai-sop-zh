#!/usr/bin/env bash
# 样本：git 与子命令之间夹着全局选项、git 写成变量，都该红。
GIT=git; repo="$PWD"; root="$PWD"
a() { git -c core.x=1 checkout -- f; }
b() { git --no-pager restore f; }
c() { git -C "$repo root" checkout -- f; }
d() { git -C "$root" -c core.x=1 reset --hard; }
e() { "$GIT" checkout -- f; }
