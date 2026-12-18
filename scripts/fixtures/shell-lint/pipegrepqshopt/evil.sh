#!/usr/bin/env bash
# 样本：pipefail 用 shopt -so 开，一样算开了。
shopt -so pipefail
if git show HEAD | grep -q needle; then echo 有; fi
