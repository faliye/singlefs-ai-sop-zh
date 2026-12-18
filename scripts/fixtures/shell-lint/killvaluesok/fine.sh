#!/usr/bin/env bash
# 样本：不带全模式匹配的 pgrep、pkill，与模式串里当数据写的，不该红。
pidfile="${TMPDIR:-/tmp}/x.pid"
pgrep -x sleep || true
pgrep -u "$USER" -x sleep || true
pkill -F "$pidfile" || true
timeout 60 grep -rn "pkill -f x" . || true
grep -n "pgrep\|pkill\|killall" notes.md || true
grep "a\|pkill" -f patterns.txt || true
# 消息正文里 `}` 之后是命令位置，后面的汉字词不是 pkill 的参数。
x=1; echo "${x}  pgrep 的全模式匹配 —— 与 pkill -f 同一个风险"
