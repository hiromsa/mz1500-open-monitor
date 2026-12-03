# Phase 3, step 1 (IPL initialisation contract + 5Z001 BASIC retest)

Status: **contract implemented and verified; regression fully green;
5Z001 BASIC still does not reach READY — but the failure mode
changed materially and the divergence point is now localised.**
Phase 2 artefacts were left frozen; this phase copied
`monitor_ipl.asm` / `build.sh` / `test.sh` / `tests/` into
`phase3/` and modified only the copy. EXT is still the Phase 1 ROM.

Final ROM: `IPL.ROM` 4096 bytes, sha256
`c3719e176c4693068d944e28d5ca5725e6099d1015de99f468eb798e20db9b9d`,
code+data ends at $0DDC (3,549 bytes used, 547 free; the contract
cost 126 bytes over Phase 2). Entry-table machine check passes;
no fixed entry moved.

## What was implemented (in COLD, before the EXT signature check)

The minimal initialisation contract from the DESIGN_NOTE phase-3
draft §7, using only the black-box measured values of draft §2
(no genuine code was read or disassembled):

- 8255: control $8A; port A = $F8; port C written $08 → $0C → $0D
  (final $0D = SOUNDMSK=1, INTMSK=1, M-ON=1). Probe: the three
  port-C writes land at T=160/185/210 (genuine: $08 at T≈83,
  $0C at T≈95 — same sequence, slightly later because the
  interrupt-vector setup runs first).
- 8253 ch1: control $74, count $3D54 (15700; BLNK → ~1 Hz).
- 8253 ch2: control $B0, count $A8C0 (43200; 24-hour clock).
- 8253 ch0: control $36, count $03F8 (1016, ~880 Hz); two startup
  beeps via the $E008 gate (on ~0.13 s, off ~0.07 s, on ~0.13 s),
  then cleanup exactly as measured: control $36, count register
  $0000, gate OFF at handover. (Phase 2 never wrote $E008, so the
  gate stayed at its reset default ON forever.)
- IM 1 is now also set in the IPL (KB initial value; EXT already
  did it).

Probe verification (no-QD boot, `probe/out/p3ipl.log`): frame 1
shows ch0 $36/$03F8 gate ON (beep 1), ch1 $74/$3D54, ch2 $B0/$A8C0,
ppiWr=[F8 00 0D]; gate drops at frame ~9 (beep 1 end), rises again
at frame ~14 (beep 2 — the genuine IPL's beeps were observed at
frames 14 and 34, same scale); at frame 23 EXT STARTX takes over
with the gate still OFF — the gate state is the contract element
that survives EXT's own reprogramming (counts → 0, ch2 → $B4),
exactly as it does on the genuine pair.

## Regression (all with phase3 IPL + phase1 EXT + genuine FONT)

- `test.sh`: no-QD → EXT menu ✓; mzbasic.qdf → READY +
  `PRINT 123` → `123` ✓ (`shots/mzbasic.png`); HOSHI.mzt → title
  screen identical to genuine ✓ (`shots/hoshi.png`).
- $0000-load special rule: `tests/zerotest.mzt` was recreated
  (13-byte payload: writes "AB" to VRAM, JP $0000 loop) because
  the Phase 1 original lived in /tmp and was gone; the emulator's
  `QuickDiskImage.LoadMzt` synthesises the QD structure from the
  .mzt header. Result: PC=$000A in the payload loop ✓
  (`shots/zerotest.png`).
- IPLMOM fallback (doctored EXT, bad signature): fallback banner
  and prompt ✓ (`shots/iplmom_fallback.png`).
- t_keys — **full pass**, identical to Phase 2 (results RAM
  5A A5 8B 0E 01 4B 47 00 AA; GETL buffer "HI"$0D$00; screen
  HELLO / AB X / Y at column 10 / Z / HI; sound peak 0.265).
- t_util — **full pass**, every result cell matches Phase 2
  (LDDEMI/LDDEMD/LDDEHL/LDHLE/INDRCT/ADDHLA/HLFTCH/PUSHR
  pop-back/CHKACC/TEST1 match & no-match, ?SETHL fill, ?CLRDE
  clear).
- CMT: LOAD2 200 B → A=0/CF=0; VRFY 200 B → A=0/CF=0;
  LOAD2 929 B (real HOSHI.mzt) → A=0/CF=0 with the payload
  byte-identical to `hoshi_data.bin`; VRFY 929 B → A=0/CF=0;
  SAVE1/SAVE2 → independent WDATA decode: both info copies
  checksum OK and byte-identical, 200-byte data block checksum
  $0317 OK and byte-identical. (Note: t_cmtsave needs ~3600
  frames; at 900 frames it is still mid-SAVE2 — the Phase 2 IPL
  behaves identically at 900 frames, so this is a harness
  parameter, not a regression.)
- FD boot harness: payload executed at frame 185 (Phase 2: 183),
  RAM[$2000]=$42, PC=$120F, VRAM[0..1]=01 02 ✓.

## 5Z001 BASIC retest — still no READY, but the failure moved

Set A (phase3 IPL + phase1 EXT + genuine FONT), `MZ1500Basic.qdf`,
probe run `probe/out/basicP3.log` (1500 frames + 120 watch):

- The QD load completes and BASIC's cold start runs. At frame
  ~588 BASIC programs its own clock/PIO **identically to set C**
  (genuine IPL + my EXT): ch0 $30/$22A5 gate ON→OFF, ch1
  $74/$7AA8, ch2 $B4/$A8C0, PIO A mode $C0/dir $3F/mask $EF/
  vec $FC/ictl $37, ppiWr=[09 00 00]. The mode-0 one-shot then
  completes identically in both sets (OUT0 falls and rises
  ~9.9 ms later, T≈35.17M/35.21M vs set C's 35.06M/35.09M).
- **Divergence**: in set C, ~10 frames later (f596) BASIC does a
  short ch0 blip ($36/$03F9, gate on→off, ppiWrC $01→$00) — its
  "alive" beep — and proceeds to the banner/READY; after f599
  there are no further PIT/PPI transitions. In set A-phase3
  **the blip never comes**: execution waits in a loop around
  $0956 (with occasional calls into the ROM's ClsScr via PRNT),
  and after ~150 frames (~2.5 s, f739) it **bails into the ROM
  cold start $0000** — the IPL contract re-runs (f740
  transitions), EXT reboots the QD, BASIC reloads, and the cycle
  repeats indefinitely (screenshot at frame 1000 shows the EXT
  banner mid-cycle, `shots/basic5z_p3.png`). OUT0 stays silent
  from the one-shot until the second boot's IPL beep (T≈44.2M).
- In Phase 2 the same wait settled into the $08D8 TIMST loop and
  never touched $0000 in 1200 frames; the contract changed which
  wait loop BASIC sits in and added the $0000 bail-out, but did
  not release it.

**Conclusion**: the 8253/8255 cold-start contract — the draft's
prime suspect — is **not** the missing piece, as the draft's §5/§9
had already warned (8253/8255 state converges before BASIC's main
loop; the timer-interrupt theory was already refuted). The
contract stays in: it removes real, measured differences from the
genuine IPL (including the user-visible startup beeps) and is
harmless to everything else (regression fully green).

**Localised remaining question**: what condition, checked by
BASIC between the mode-0 one-shot (which completes identically)
and its $03F9 beep, holds on the genuine pair but not on ours?
Per DESIGN_NOTE draft §6 the untested candidates are:

1. **SIO/FDC internal state** — the genuine IPL touches SIO/FDC
   during cold start (FD-first boot probe); my IPL does not touch
   them at all (EXT's SIO channel reset and FD check happen
   later and are common to both sets). A state comparison at
   BASIC start (SIO registers, FDC registers) is the next step.
2. **Phase-dependent reads** — BASIC's cold start may branch on
   the phase of a free-running signal (tempo 32 Hz / BLNK /
   VBLANK) sampled at a specific instruction. Set C reaches the
   clock setup at f586, phase3 at f588, phase2 at ~f565 — all
   different phases, but only set C proceeds, so a pure
   wall-clock phase explanation is weakened, not dead (the
   genuine IPL's internal pacing differs in more than total
   time).

Also worth recording: the bail-out target is the published
$0000 cold start, so on the genuine pair the same bail-out would
land in the genuine IPL → second-monitor menu (no auto-boot) and
simply wait there; our EXT's power-on auto-boot turns it into a
visible reboot cycle. The bail-out itself is a symptom of the
same unmet condition, not a separate bug.

## Files

- `monitor_ipl.asm` / `IPL.ROM` / `build.sh` / `test.sh` —
  phase3 copies with the contract; `tests/` — copied harness
  (entrytest/fdboot rebuilt against the current emulator core;
  fdboot's ROM path updated to /tmp/mz1500-phase3-roms) plus the
  recreated `tests/zerotest.mzt`.
- Evidence: `shots/` (above), `probe/out/p3ipl.log`,
  `probe/out/basicP3.log` (+ .csv/.events.csv/.ram.bin).
