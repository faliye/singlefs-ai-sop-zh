#!/usr/bin/env bash
# 样本：名字以 /proc、/sys 开头的普通目录，与镜像根下面的 sys，不该红。
image_root="${TMPDIR:-/tmp}/image"
find /process-data -maxdepth 1 -empty
find /system -size +0
find "$image_root/sys" -empty
