#!/bin/bash
# Phase 3 build (sjasmplus)
# Output: IPL.ROM (4KB, $0000-$0FFF), EXT.ROM (6KB, $E800-$FFFF)
set -e
cd "$(dirname "$0")"
~/tools/bin/sjasmplus --raw=IPL.ROM monitor_ipl.asm
SIZE=$(stat -c%s IPL.ROM)
echo "IPL.ROM: ${SIZE} bytes"
if [ "$SIZE" -ne 4096 ]; then
    echo "ERROR: IPL.ROM not exactly 4096 bytes"
    exit 1
fi

~/tools/bin/sjasmplus --raw=EXT.ROM monitor_ext.asm
EXT_SIZE=$(stat -c%s EXT.ROM)
echo "EXT.ROM: ${EXT_SIZE} bytes"
if [ "$EXT_SIZE" -ne 6144 ]; then
    echo "ERROR: EXT.ROM not exactly 6144 bytes"
    exit 1
fi
# Mechanical check of the fixed entry tables: IPL ($0000-$0FCE) and EXT ($E800-$E80D, QDIO $FA00).
python3 - <<'EOF'
data = open('IPL.ROM','rb').read()
assert len(data) == 4096
jp_entries = [0x0000,0x0003,0x0006,0x0009,0x000C,0x000F,0x0012,0x0015,
              0x0018,0x001B,0x001E,0x0021,0x0024,0x0027,0x002A,0x002D,
              0x0030,0x0033,0x0038,0x003B,0x003E,0x0041,0x0047,0x0058,
              0x00E8,0x00EE,0x011B,0x0143,0x014A,0x015E,0x0164,
              0x02AE,0x0BB9,0x0BCE]
for a in jp_entries:
    assert data[a] == 0xC3, f"entry ${a:04X}: expected JP (C3), got {data[a]:02X}"
inline = {0x0108:0xE3,  # PUSHR: EX (SP),HL (return-address shuttle)
          0x012D:0x5E,  # LDDEMI: LD E,(HL)
          0x0132:0x5E,  # LDDEMD: LD E,(HL)
          0x0137:0xAF,  # ?CLRHL: XOR A
          0x0138:0x77,  # ?SETHL: LD (HL),A
          0x013D:0xAF,  # ?CLRDE: XOR A
          0x013E:0x12,  # ?SETDE: LD (DE),A
          0x0151:0x7E,  # INDRCT: LD A,(HL)
          0x0158:0x85,  # ADDHLA: ADD A,L
          0x02BE:0x3E,  # SND_OFF: LD A,$36
          0x0946:0xD5,  # PRNT_C: PUSH DE
          0x0DA6:0xC5,  # WAIT_VBLK: PUSH BC
          0x0DDC:0xC5}  # CTRL_D: PUSH BC
for a, op in inline.items():
    assert data[a] == op, f"entry ${a:04X}: expected {op:02X}, got {data[a]:02X}"

ext = open('EXT.ROM','rb').read()
assert len(ext) == 6144
assert ext[0] == 0x00, f"EXT signature $E800: expected 00, got {ext[0]:02X}"
for off in [0x0001, 0x0004, 0x0007, 0x000A, 0x000D]:
    assert ext[off] == 0xC3, f"EXT entry ${0xE800+off:04X}: expected JP (C3), got {ext[off]:02X}"
assert ext[0x000E] == 0x00 and ext[0x000F] == 0xFA, "EXT $E80D target must be $FA00"
ext_compat = {0xEA0E:0xC3, 0xEF1D:0xC3, 0xEF7A:0xB7, 0xEFB5:0x3E, 0xF2BB:0x32, 0xF318:0x3E}
for a, op in ext_compat.items():
    assert ext[a - 0xE800] == op, f"EXT compat ${a:04X}: expected {op:02X}, got {ext[a - 0xE800]:02X}"
print("entry table check: OK (IPL and EXT fixed entries verified)")
EOF
echo "OK"
