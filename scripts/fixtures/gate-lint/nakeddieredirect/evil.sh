#!/usr/bin/env bash
# 样本：die 只带一句话，后面接重定向或 || 也一样没给出路。
[[ -f Cargo.toml ]] || die "单测失败" >&2
[[ -f Cargo.lock ]] || die "锁文件不在" || true
[[ -d target ]] || die "没编译" 2>/dev/null
