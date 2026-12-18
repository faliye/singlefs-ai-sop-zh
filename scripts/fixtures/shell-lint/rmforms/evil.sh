#!/usr/bin/env bash
# 样本：续行之后才是参数、变量展开带了别的修饰而不是 :?，都该红。
build_directory=""
rm -rf \
  "$build_directory/cache"
rm -rf "${build_directory%/}/cache"
rm -rf "${build_directory:-}/cache"
