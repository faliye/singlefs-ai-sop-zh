#!/usr/bin/env bash
# 样本：踩在边界上、不该红的几种。
set -euo pipefail
stat_out="$(git show --stat HEAD || true)"
# 没有前段：here-string，选项在前面也一样。
if grep -E -q needle <<<"$stat_out"; then echo 1; fi
# 管道末段的 grep 不静默：-c、-s（-s 只是不报文件错误）、-v 都读完全部输入。
count="$(git show HEAD | grep -c needle || true)"
git show HEAD | grep -s needle > /dev/null || true
# 行尾是 `||` 不是管道：下一行行首的 grep -q 读的是文件。
if [[ -z "$stat_out" ]] ||
   grep -q needle "$0"; then echo "$count"; fi
