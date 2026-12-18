#!/usr/bin/env bash
# 样本：选项中间夹着带值的参数、前面带变量赋值或 timeout、-f 写在模式串后面，都该红。
a() { pkill -u "$USER" -f batch-job; }
b() { pkill --signal TERM -f batch-job; }
c() { timeout 5 pkill -f batch-job; }
d() { pgrep -u "$USER" -f batch-job; }
e() { LANG=C pkill -f batch-job; }
f() { pkill batch-job -f; }
g() { \pgrep -f batch-job; }
