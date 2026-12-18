#!/usr/bin/env bash
# 样本：source 的库没设 pipefail，自己也没写，S7 不判。
source "$(dirname "${BASH_SOURCE[0]}")/helpers.sh"

if git show --stat HEAD | grep -q decisions.md; then
  echo "这次提交动了决策文件"
fi
