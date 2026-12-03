#!/bin/bash
# Phase 4 build (Clean-room CG Font ROM: FONT.ROM, 4,096 bytes)
set -e
cd "$(dirname "$0")"
python3 gen_font.py
SIZE=$(stat -c%s FONT.ROM)
echo "FONT.ROM: ${SIZE} bytes"
if [ "$SIZE" -ne 4096 ]; then
    echo "ERROR: FONT.ROM not exactly 4096 bytes"
    exit 1
fi
echo "OK"
