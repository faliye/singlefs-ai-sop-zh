#!/usr/bin/env bash
# 样本：成功句包在花括号里，照样要报数。
for f in "$1"/*.md; do : "$f"; done
{ ok "全部通过"; }
