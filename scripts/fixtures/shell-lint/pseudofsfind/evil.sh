#!/usr/bin/env bash
# 样本：find 的起点写成不带尾斜杠的 /proc、/sys，一样是伪文件系统。
find /proc -maxdepth 1 -empty
find /sys -size +0
