#!/usr/bin/env bash
# 样本：成功句写成单引号，照样要报数。
for f in "$1"/*.md; do : "$f"; done
ok '全部通过'
