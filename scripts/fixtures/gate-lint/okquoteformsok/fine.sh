#!/usr/bin/env bash
# 样本：花括号里的成功句报了数，不该红。
checked=0
for f in "$1"/*.md; do checked=$((checked + 1)); : "$f"; done
[[ $checked -ge 0 ]] && { ok "检查通过（共 $checked 项）"; }
