#!/bin/bash
# Build all three clean-room ROMs:
#   roms/IPL.ROM  (4,096 bytes, $0000-$0FFF)
#   roms/EXT.ROM  (6,144 bytes, $E800-$FFFF)
#   roms/FONT.ROM (4,096 bytes, CG-I / CG-II)
set -e
cd "$(dirname "$0")"

SJASMPLUS="${SJASMPLUS:-sjasmplus}"
if ! command -v "$SJASMPLUS" >/dev/null 2>&1 && [ -x "$HOME/tools/bin/sjasmplus" ]; then
    SJASMPLUS="$HOME/tools/bin/sjasmplus"
fi
PYTHON="${PYTHON:-python3}"

mkdir -p roms

"$SJASMPLUS" --raw=roms/IPL.ROM src/monitor_ipl.asm
"$SJASMPLUS" --raw=roms/EXT.ROM src/monitor_ext.asm
"$PYTHON" src/gen_font.py

"$PYTHON" - <<'EOF'
ipl = open('roms/IPL.ROM', 'rb').read()
assert len(ipl) == 4096, f"IPL.ROM size mismatch: {len(ipl)}"
jp_entries = [
    0x0000, 0x0003, 0x0006, 0x0009, 0x000C, 0x000F, 0x0012, 0x0015,
    0x0018, 0x001B, 0x001E, 0x0021, 0x0024, 0x0027, 0x002A, 0x002D,
    0x0030, 0x0033, 0x0038, 0x003B, 0x003E, 0x0041, 0x0047, 0x0058,
    0x00E8, 0x00EE, 0x011B, 0x0143, 0x014A, 0x015E, 0x0164,
    0x02AE, 0x0BB9, 0x0BCE,
]
for a in jp_entries:
    assert ipl[a] == 0xC3, f"IPL ${a:04X}: expected C3, got {ipl[a]:02X}"
inline = {
    0x0108: 0xE3, 0x012D: 0x5E, 0x0132: 0x5E, 0x0137: 0xAF, 0x0138: 0x77,
    0x013D: 0xAF, 0x013E: 0x12, 0x0151: 0x7E, 0x0158: 0x85, 0x02BE: 0x3E,
    0x0946: 0xD5, 0x0DA6: 0xC5, 0x0DDC: 0xC5,
}
for a, op in inline.items():
    assert ipl[a] == op, f"IPL ${a:04X}: expected {op:02X}, got {ipl[a]:02X}"

ext = open('roms/EXT.ROM', 'rb').read()
assert len(ext) == 6144, f"EXT.ROM size mismatch: {len(ext)}"
assert ext[0] == 0x00, f"EXT signature $E800: expected 00, got {ext[0]:02X}"
for off in [0x0001, 0x0004, 0x0007, 0x000A, 0x000D]:
    assert ext[off] == 0xC3, f"EXT ${0xE800 + off:04X}: expected C3, got {ext[off]:02X}"
assert ext[0x000E] == 0x00 and ext[0x000F] == 0xFA, "EXT $E80D target must be $FA00"
for a, op in {0xEA0E: 0xC3, 0xEF1D: 0xC3, 0xEF7A: 0xB7, 0xEFB5: 0x3E, 0xF2BB: 0x32, 0xF318: 0x3E}.items():
    assert ext[a - 0xE800] == op, f"EXT ${a:04X}: expected {op:02X}, got {ext[a - 0xE800]:02X}"

font = open('roms/FONT.ROM', 'rb').read()
assert len(font) == 4096, f"FONT.ROM size mismatch: {len(font)}"
print("Build & verify OK: IPL.ROM (4096B), EXT.ROM (6144B), FONT.ROM (4096B)")
EOF
