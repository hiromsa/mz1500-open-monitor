#!/bin/bash
# Phase 2 build (sjasmplus)
# Output: IPL.ROM (4KB, $0000-$0FFF)
set -e
cd "$(dirname "$0")"
~/tools/bin/sjasmplus --raw=IPL.ROM monitor_ipl.asm
SIZE=$(stat -c%s IPL.ROM)
echo "IPL.ROM: ${SIZE} bytes"
if [ "$SIZE" -ne 4096 ]; then
    echo "ERROR: not exactly 4096 bytes"
    exit 1
fi
# Mechanical check of the fixed entry table: JP opcodes at JP entries,
# expected inline opcodes at the inline utility entries.
python3 - <<'EOF'
data = open('IPL.ROM','rb').read()
assert len(data) == 4096
jp_entries = [0x0000,0x0003,0x0006,0x0009,0x000C,0x000F,0x0012,0x0015,
              0x0018,0x001B,0x001E,0x0021,0x0024,0x0027,0x002A,0x002D,
              0x0030,0x0033,0x0038,0x003B,0x003E,0x0041,0x0047,0x0058,
              0x00E8,0x00EE,0x011B,0x0143,0x014A,0x015E,0x0164]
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
          0x0158:0x85}  # ADDHLA: ADD A,L
for a, op in inline.items():
    assert data[a] == op, f"entry ${a:04X}: expected {op:02X}, got {data[a]:02X}"
print("entry table check: OK (all fixed entries at their addresses)")
EOF
echo "OK"
