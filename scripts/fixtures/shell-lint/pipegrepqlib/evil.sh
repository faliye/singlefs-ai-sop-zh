#!/usr/bin/env bash
# 样本：自己没写 set … pipefail，但 source 的库设了。管道照样返回 141，S7 照判。
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

if git show --stat HEAD | grep -q decisions.md; then
  echo "这次提交动了决策文件"
fi
