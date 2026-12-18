#!/usr/bin/env bash
# 样本：带了出路的 die，后面接重定向也不该红。
next_step="先跑 cargo build"
[[ -f Cargo.toml ]] || die "单测失败" "先跑 cargo test 看哪一条红" >&2
[[ -d target ]] || die "没编译" "$next_step" 2>/dev/null
