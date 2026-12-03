#!/bin/bash
# Phase 1 スケルトンのビルド (sjasmplus)
# 出力: EXT.ROM (6KB, $E800〜$FFFF にマップ)
set -e
cd "$(dirname "$0")"
~/tools/bin/sjasmplus --raw=EXT.ROM monitor_ext.asm
SIZE=$(stat -c%s EXT.ROM)
echo "EXT.ROM: ${SIZE} bytes"
if [ "$SIZE" -ne 6144 ]; then
    echo "警告: 6144 バイトではありません (エミュレータは 6KB を \$E800 にマップします)"
    exit 1
fi
echo "OK"
