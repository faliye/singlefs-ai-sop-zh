#!/usr/bin/env bash
# 样本：项目门禁目录里自己的 lib.sh 不是本包那一份，里面的拒绝照判。
check_layout() {
  bad "目录结构不对"
  : pad
}
