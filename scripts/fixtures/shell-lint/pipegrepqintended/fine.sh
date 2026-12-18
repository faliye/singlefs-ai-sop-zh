#!/usr/bin/env bash
# 样本：弄坏开关故意复现 S7 的坑，那一行写了记号和够长的理由，放行。
set -uo pipefail

if git show --stat HEAD | grep -q decisions.md; then  # shell-lint:pipe-early-exit-intended 弄坏开关故意复现管道提前退出吃 SIGPIPE
  echo "这次提交动了决策文件"
fi
