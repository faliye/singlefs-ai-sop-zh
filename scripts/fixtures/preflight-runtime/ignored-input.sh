#!/usr/bin/env bash
# 样本：登记的输入目录里有被 .gitignore 忽略的文件，它变了也算输入变了；字节码缓存不算。
# admission: inputs-changed ../ignored-data
# run-condition: none 样本：不碰别的环境
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
preflight "${BASH_SOURCE[0]}" "$@"; set -- ${PREFLIGHT_ARGUMENTS[@]+"${PREFLIGHT_ARGUMENTS[@]}"}
echo "跑了"
preflight_record_success
