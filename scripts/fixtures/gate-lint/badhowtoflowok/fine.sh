#!/usr/bin/env bash
# 样本：出路写在走掉之前、消息里写着「; exit」、同一行先 howto 再 exit，都不该红。
a() {
  bad "第一种"
  howto "照这样改"
  exit 1
}
b() {
  bad "消息里提到; exit 不了"
  howto "照这样改"
}
[[ -f x ]] || { bad "第三种"; howto "照这样改"; exit 1; }
