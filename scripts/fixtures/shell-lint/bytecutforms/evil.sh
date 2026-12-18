#!/usr/bin/env bash
# 样本：往人看的输出里按字节截，经 ok、die、warn 打出去、用长写法、选项在别的选项后面，都该红。
line="多字节的一行"
ok "摘要 $(head -c 40 <<<"$line")"
die "坏行 $(cut -c1-40 <<<"$line")" "改掉它"
warn "摘要 $(head --bytes=40 <<<"$line")"
echo "列 $(cut -d, -c1-3 <<<"$line")"
