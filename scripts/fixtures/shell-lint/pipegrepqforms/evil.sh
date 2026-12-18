#!/usr/bin/env bash
# 样本：pipefail 下以 grep -q 收尾的管道，几种不同的拼法都该红。
set -euo pipefail
if git show HEAD | grep -E -q needle; then echo 1; fi
if git show HEAD | grep --quiet needle; then echo 2; fi
if git show HEAD |& grep -q needle; then echo 3; fi
if git show HEAD |
   grep -q needle; then echo 4; fi
if git show HEAD | \
   grep -q needle; then echo 5; fi
if git show HEAD | grep -m 1 --silent needle; then echo 6; fi
