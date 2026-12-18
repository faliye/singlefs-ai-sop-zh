#!/usr/bin/env bash
# 样本：带了参数的 wait 收得到退出码，不该红；名字以 wait 开头的函数也不是 wait。
( false ) & pid=$!
wait "$pid" || echo "后台那一项红了"
wait -n || echo "有一项红了"
wait 2>/dev/null "$pid" || true
wait_for_ready() { sleep 1; }
wait_for_ready
