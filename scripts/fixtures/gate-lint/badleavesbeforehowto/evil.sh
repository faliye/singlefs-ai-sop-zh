#!/usr/bin/env bash
# 样本：bad 之后先 exit / return 了，或者函数先收了尾，后面的 howto 轮不到它。
a() {
  bad "第一种"; exit 1
  howto "这句永远打不出来"
}
b() {
  bad "第二种"
  return 1
  howto "这句也打不出来"
}
c() {
  bad "第三种"
}
howto "这句跟 c 里的 bad 不在一处"
