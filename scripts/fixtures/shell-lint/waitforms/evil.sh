#!/usr/bin/env bash
# 样本：不带参数的 wait，后面接了别的东西也一样吃掉失败。
( false ) &
wait; echo done
wait || true
wait 2>/dev/null
wait && echo ok
{ wait; }
