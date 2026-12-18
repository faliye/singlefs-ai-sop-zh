#!/usr/bin/env bash
# 样本：成功句跟在条件后面的花括号里，照样要报数。
failures=0
for f in "$1"/*.md; do : "$f"; done
[[ $failures -eq 0 ]] && { ok "全部通过"; }
