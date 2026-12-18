#!/usr/bin/env bash
# 样本：带了 :? 守卫的，续行写的、守卫带消息的，都不该红。
build_directory="${TMPDIR:-/tmp}/build"
rm -rf "${build_directory:?}/cache"
rm -rf \
  "${build_directory:?}/cache"
rm -rf "${build_directory:?先设 build_directory}/cache"
# 注释行末尾的反斜杠不续行，下一行的 rm 照常单独判 \
rm -rf "${build_directory:?}/x"
