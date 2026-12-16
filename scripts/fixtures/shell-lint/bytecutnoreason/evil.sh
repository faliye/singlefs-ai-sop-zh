#!/usr/bin/env bash
# 样本：只写了按字节截的豁免标记、没写理由。
report() {
  echo "摘要 $(sha256sum "$1" | cut -c1-12)"   # shell-lint:bytes-ok
}
