#!/usr/bin/env bash
# 样本：按字段截、按行截，不按字节，不该红。
line="多字节的一行,第二列"
ok "第一列 $(cut -d, -f1 <<<"$line")"
warn "前几行 $(head -n 5 <<<"$line")"
