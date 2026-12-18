#!/usr/bin/env bash
# 样本：记号后面的理由太短，不算豁免。
set -uo pipefail

if git show --stat HEAD | grep -q decisions.md; then  # shell-lint:pipe-early-exit-intended 故意的
  echo "这次提交动了决策文件"
fi
