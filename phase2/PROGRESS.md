# Phase 2 (IPL.ROM = first monitor, 1Z-009B equivalent) — progress & findings

Status: **implementation complete, verified, pending separate-copy review**
(same process as Phase 1). Final ROM: `IPL.ROM` 4096 bytes,
sha256 `2f41c0da118a0144535960c88d90e5eaf88285c40fc4060a22a8ad0fd45a5ecd`,
code+data ends at $0D5E (3,423 bytes used, 673 free). **Every required
entry and every "nice-to-have" utility fit — nothing was dropped.**

Source: `monitor_ipl.asm` (~2,080 lines). Build: `./build.sh`
(sjasmplus, `--raw=IPL.ROM`, plus a machine check that every fixed
entry address holds the expected opcode). Regression: `./test.sh`
(both ROMs self-made, FONT.ROM genuine). Entry tests:
`tests/entrytest/` (C# harness on Mz1500.Core) + `tests/src/*.asm`.

## What is implemented

- Cold start $0000: SP=$10F0, $1038 := own EI/RETI stub, EXT signature
  check ($E800 first byte == $00) → JP $E800 (Phase 1 EXT START0).
  If EXT is absent: fallback mini-monitor (own banner
  "** MZ-1500 IPL MONITOR **", GETL-based, `J xxxx` only) — verified
  with a doctored EXT (signature byte $FF), see
  `shots/iplmom_fallback.png`.
- All fixed entries $0003–$0058 (GETL, CR1, CR2, PRNTS, PRNTT, PRNT,
  MSG, GETKY, BRKEY, SAVE1, SAVE2, LOAD1, LOAD2, VRFY, MUSIC, TIMST,
  TIMRD, BEEP, TEMPO, MLDSP, INKEY$) with the KB register conventions.
- $00E8 LDAHL / $00EE LDHLA (bank-aware byte access).
- All utilities: $0108 PUSHR, $011B CHKACC, $012D LDDEMI, $0132 LDDEMD,
  $0137 ?CLRHL, $0138 ?SETHL, $013D ?CLRDE, $013E ?SETDE, $0143 LDDEHL,
  $014A LDHLE, $0151 INDRCT, $0158 ADDHLA, $015E HLFTCH, $0164 TEST1.
- $0018 (RST 18) is a minimal skip-and-return stub; $0038 (IM 1) jumps
  to the timer handler. Full RST services are out of scope.

## Design decisions (assumptions where the KB is silent)

- **Work area**: IPL-private state lives in the KB's $1170 reserve
  block (cursor X/Y, clock, flags) plus KB-designated cells ($1197
  CMTSUM, $1199 CMTSP, $119E TEMPW, $119F–$11A2 music work). KEYBUF is
  shared with EXT's INBUF at $11A4. The KB's $0054/$0055 CURX/CURY
  belong to the RAM-resident BASIC monitor and cannot be used while
  the ROM is mapped, so PRNT keeps its own cursor in $1170/$1171,
  independent of EXT's $11D0 cursor pointer (Phase 1 precedent).
- **Display**: PRNT executes $0D (newline), $0A (LF), $0C (CLS+home),
  $0B (home), $08 (BS, non-destructive), $7F (BS+erase), $09 (tab to
  next 10-column stop); other control codes are ignored. Characters
  ≥$20 go through the Phase 1 ASCII→display-code table (lowercase maps
  to uppercase codes). MSG's terminating $0D/$00 is *not* executed as
  a newline. Cursor is shown as an fg/bg attribute swap, blinked via
  port C bit 6 in wait loops (GETL, INKEY$ mode 1).
- **Keyboard**: full-matrix scan (strobe $E000, read $E001), base and
  SHIFT tables taken from the emulator's KeyMap as the hardware spec.
  Letters unshifted = uppercase, shifted = lowercase; shifted symbols
  follow the JP key layout. CR=$0D, BS key=$08, DEL=$7F, cursor keys
  $1C–$1F, INS=$12; F-keys/GRAPH/カナ/英数 return $00.
- **BRKEY position**: the KB's real-hardware SHIFT+BREAK is col 8
  bit 0 + col 9 bit 7. In the emulator's matrix col 9 bit 7 is F1's
  bit (BREAK does not exist there); BRKEY tests that position as
  specified, and the test harness exercises it as SHIFT+F1.
- **INKEY$**: mode 0 = single scan (GETKY-equivalent); mode 1 = blink
  cursor and wait for a press, return it; mode $FF = fresh press only
  (wait for release first if a key is held, then wait for the next
  press). Blocking semantics assumed (KB does not specify).
- **GETL**: max 255 chars, echo via PRNT, BS/DEL erase, CR stores
  $0D,$00 and returns CF=0; SHIFT+BREAK returns CF=1.
- **Clock**: TIMST stores DE (seconds in half-day) and AM/PM
  (0=AM, nonzero normalised to 1=PM), programs 8253 ch1 to ~1 Hz
  (count 15700 from the 15,699.7 Hz BLNK clock), ch2 as the interrupt
  one-shot, and enables the timer interrupt gate (8255 PC2). The
  $0038 handler increments the second count, wraps at 43200 toggling
  AM/PM, then chains to the $1038 vector. Interrupts only run after
  TIMST is called (boot default PC2=0, so Phase 1's timing-critical
  QD code is never disturbed).
- **Sound/MUSIC**: 8253 ch0 beeper, gate = 8255 PC0 (SOUNDMSK).
  BEEP ≈ 1 kHz for ≈0.125 s. MUSIC is a blocking mini-MML:
  CDEFGAB, #/+ sharp, − flat, R rest, O octave, < >, L default
  length, T tempo (also $0041 TEMPO, 1–7), length digits, '.'
  dotted; anything else is skipped; ends on $0D/$00; BREAK aborts.
  Tempo→length table (quarter note in 32 Hz toggles, tempo 1–7) =
  {48,40,34,28,24,20,16} — a design choice; the KB gives no table.
  Octave-4 divider table computed for A4=440 Hz against the
  894,886 Hz PIT clock.
- **CHKACC / TEST1 flags**: the contractual ZF is produced by popping
  a crafted F byte (all other registers, including A, preserved).
  TEST1's keyword (inline after CALL) is terminated by a byte with
  bit 7 set (low 7 bits = last character) — the KB does not specify
  the terminator, so this convention is documented here. Match:
  ZF=1, HL advanced past the matched text; no match: ZF=0, HL
  restored to its entry value; leading spaces in the string are
  skipped (also in HLFTCH).
- **PUSHR ($0108)**: implemented CALL-able via the EX (SP),HL
  return-address shuttle (a naive PUSH×4;RET would "return" to the
  saved IX — found by test). After the call the stack holds, top
  first: IX, BC, DE, HL; restore with POP IX,BC,DE,HL then RET.
  Only AF is clobbered. The KB does not detail PUSHR's internal
  contract; this is the standard idiom and is covered by t_util.
- **LDAHL/LDHLA**: for HL ≥ $D000 the high area is switched to RAM
  (OUT ($E1)), the byte is accessed, and the mapping is restored to
  VRAM/I/O (OUT ($E3)). The bank state is not readable on this
  hardware, so the restore target is fixed to $E3 (callers are
  expected to be RAM-resident programs, e.g. BASIC).
- **CMT format**: exactly the emulator's DataRecorder synthesis
  (the counterparty spec): block = data + 2 checksum bytes (count
  of '1' data bits, high byte first); byte = start '1' + 8 data
  bits MSB-first; '1' = 24 high + 29 low samples, '0' = 11 + 15 at
  48 kHz. The header part carries the info block **twice**: preamble
  (40 '1' + 40 '0' + 1 '1') precedes only the **first** copy; the
  second copy follows a '1' bit + 256 '0' bits with **no preamble**
  (see bug #3 below). The data part has its own preamble
  (20 '1' + 20 '0' + 1 '1'). LOAD1 therefore reads copy 1, then
  reads-and-discards copy 2 (skip trailing '1's, then RdByte's
  start-bit hunt crosses the zero gap) so a following LOAD2 starts
  at the data part. On a copy-1 checksum failure the second copy is
  read as the data (same skip-ones path). LOAD2/VRFY sync with the
  full preamble search (RdSync).
- **CMT read timing**: RdBit measures the EAR high-pulse width
  (loop ≈53 T/count): '0' measures 13–19, '1' 27–39; threshold 22.
  BREAK is polled with a dedicated 2-column quick scan every 128
  wait-polls (a full matrix scan, ~5000 T, would swallow whole
  pulses — bug #1 in Phase 2 development). SAVE timing mirrors the
  emulator's sample counts ('1': high ≈1790 T, low ≈2163 T;
  '0': high ≈820 T, low ≈1119 T) with a ~1 s low leader.
- **Motor control**: remote toggles on the PC3 L→H edge; CmtMotorOn
  pulses PC3 low→high only if the remote bit (port C bit 4) reads
  off. BREAK during CMT I/O aborts via the saved SP (CMTSP):
  motor off, CF=1, A=1 (A=2 is reserved for checksum errors).

## KB ↔ emulator discrepancies (emulator wins; KB should be fixed)

1. **.mzt / tape info-block layout**: KB 02 §5.2 puts lock at $12,
   secret at $13, size at $14, load at $16, exec at $18. Real .mzt
   files (HOSHI.mzt, QUEST.mzt) and the emulator's
   `DataRecorder.BuildWaveform` use the classic MZ layout:
   **size at $12, load at $14, exec at $16**. The KB's layout is the
   *QD* BSD header layout (Phase 1, verified) transplanted onto
   CMT. (My first test media used the KB layout and produced a
   doubly-nested bogus waveform — the monitor code itself treats
   the info block as opaque 128 bytes and was never at fault.)
2. **$E008 tempo bit**: KB 01 says bit 2. The emulator's
   VideoStatusPort toggles **bit 0** (bits 1–6 are fixed at $7E).
   BEEP/MUSIC poll bits 0+2 combined (AND $05), which works on both.
   Related: genuine BEEP ($003E) does not return within 400 frames
   in this emulator and is silent when it does return — consistent
   with the genuine monitor timing itself off the real-hardware
   bit-2 signal this emulator never toggles. A genuine↔emulator
   incompatibility worth the emulator author's attention.
   **Correction (2026-12-03, after the emulator author's fix
   commit `1fae29d`):** this discrepancy entry was itself wrong.
   The author verified against the genuine IPL ROM (its tempo-wait
   routine at $02D5–$02E2 does `LD A,($E008)` then `RRCA`, i.e. it
   samples **bit 0**) and the CSP reference implementation
   (bit 0 = tempo, bit 2 = joystick input). **Bit 0 is correct;
   the KB's bit 2 is the error**, and the emulator's VideoStatusPort
   needed no change. The genuine BEEP "not returning within 400
   frames" observation was a harness artifact: the no-boot harness
   called $003E without IPL initialisation (tempo work $119E = 0
   and 8255 PC0 = 0), which makes genuine BEEP take 256 counts =
   480 frames silently; after proper IPL init it returns in 8
   frames with sound (author's IplBootTests). My IPL's BEEP/MUSIC
   poll bits 0+2 combined (AND $05), which remains harmless and
   correct on the real bit-0 signal.
3. **Bank ports**: OUT ($E1) maps the high area ($D000–$FFFF) to
   main RAM, OUT ($E3) maps it to VRAM & I/O (an earlier research
   note had the direction backwards; the first LDAHL/LDHLA build
   followed it and hung BEEP by reading a constant RAM byte at
   $E008). MMIO $E000–$E00F is visible only while the high area is
   in the VRAM/I/O mapping.

## Bugs found and fixed during Phase 2 development

1. RdBit's wait loop originally ran a full key scan per poll
   (~5000 T), swallowing entire EAR pulses (820–1790 T). Replaced
   with BrkQuick (~150 T) every 32 polls, later relaxed to every
   128 polls (the check itself measurably shaved '1'-pulse widths).
2. RdByte's ones-count tested the carry *after* `RL C`, which is
   the bit shifted **out** of C, not the bit just read — the data
   was assembled correctly but the checksum count was garbage, so
   every block "failed" its checksum. Fixed by branching on RdBit's
   carry before the rotate.
3. RdSync clobbered B (its ones counter); LOAD1 set BC *before*
   calling RdSync, so RdBlock then read 2,176 bytes instead of 128
   and overran the whole tape. RdSync now preserves BC.
4. The LOAD1 discard/retry paths were briefly "fixed" to use full
   RdSync — wrong: the format has **no preamble before copy 2**
   (see CMT format above), so RdSync blew through copy 2 and locked
   onto the data preamble. Reverted to skip-ones + RdByte self-sync,
   which is the correct framing for copy 2.
5. PUSHR's naive PUSH×4;RET (see design decisions).

## Verification results (all on the final build)

Build: IPL.ROM exactly 4096 bytes; entry-table machine check OK.

Regression with **both ROMs self-made** (`test.sh`, screenshots in
`shots/`):
- No QD → EXT menu appears ("ERROR 32" as in Phase 1) ✓
- mzbasic.qdf → BASIC READY, typed `PRINT 123` → `123` ✓
- HOSHI.mzt via QD → title screen identical to genuine ✓
  (`shots/hoshi.png`)
- $0000-load zerotest → payload loop at PC=$000A ✓
- FD boot harness (`tests/fdboot/`) → payload executed,
  VRAM[0]=01, VRAM[1]=02 ✓

Entry tests (`tests/entrytest/`, results in RAM + screenshots):
- t_keys — **full pass**: screen "HELLO" / "AB X" / 'Y' at column 10
  (PRNTT) / "Z" (CR2 no-op at line start) / GETL echo "HI"
  (`shots/t_keys.png`); LDHLA/LDAHL round-trips ($5A via $D000
  window, $A5 low); TIMST/TIMRD 3723 s PM; INKEY$ $FF → 'K';
  GETKY → 'G'; GETL buffer "HI\0D\00", CF=0; MUSIC completes;
  BEEP+MUSIC audible (sound peak 0.265).
- t_util — **full pass**: ?SETHL fill, ?CLRDE clear, LDDEMI,
  LDDEMD, LDDEHL, LDHLE, INDRCT, ADDHLA, HLFTCH (char + pointer),
  PUSHR pop-back (HL/DE/BC/IX all restored), CHKACC match/no-match
  ZF, TEST1 match (HL advanced to $2D07) / no-match (HL restored).
- CMT LOAD: LOAD1 reads the 128-byte header exactly (checksum
  verified, A=0/CF=0) on synthetic media and on the real
  HOSHI.mzt; LOAD2 data payloads are **byte-exact** for 50, 200
  and 929 bytes. LOAD2 with a 50-byte block also returns
  A=0/CF=0 (checksum verified end-to-end).
- CMT VRFY (50-byte block): matching data → A=0/CF=0; one flipped
  byte → A=2/CF=1 ✓.
- CMT SAVE: SAVE1+SAVE2 captured on the WDATA line and decoded by
  an independent decoder in the harness — info block (both copies,
  checksums) and 200-byte data block **byte-exact**. (The emulator
  does not implement recording to an image, so the SAVE→LOAD loop
  is closed as SAVE→decode plus LOAD of the same content.)
- IPLMOM fallback: doctored EXT (bad signature) → fallback banner
  and prompt (`shots/iplmom_fallback.png`) ✓.

Differential vs genuine ROMs (same test programs, no-boot harness):
PRNT, MSG, CR1, CR2, PRNTS, PRNTT, PRNT $0C, TEMPO, TIMST/TIMRD
verified equivalent (genuine TIMRD returned 3724 vs my 3723 — one
tick of phase difference; AM/PM encoding identical). Genuine MUSIC
returns but silently and fast in this emulator; genuine BEEP does
not return within 400 frames (see discrepancy #2); genuine GETL,
INKEY$ mode $FF and LDAHL/LDHLA did not return in the no-boot
harness (they depend on genuine cold-start state the harness does
not provide), so those three are **not comparable** in this
environment — reported as an environment limitation, not as a
defect of either implementation. The genuine monitor's own CMT
boot loader reports "CMT:LOADING ERROR" on this emulator's
synthesised tape of my test media.

## Known remaining issue (emulator-side, evidenced)

**Long-block CMT checksum verdicts are unreliable in this
emulator.** For blocks of 200 and 929 bytes the data payload reads
byte-exact, but LOAD2/VRFY return CF=1/A=2 because the *checksum
bytes at the block tail* are misread (e.g. low byte $17 read as
$19). Pulse-level evidence: an independent tight-loop diagnostic
program measuring the EAR pin directly (no monitor code involved)
reads the same distorted widths at that stream position — one '0'
pulse stretched (~27 counts), the following two '1' pulses shrunk
(~12/~15 counts) — while thousands of other pulses, including both
header blocks' checksums (~11k pulses in) and a 50-byte data block
(~13k pulses), measure cleanly. The distortion sits deep in the
stream (≥ ~24k pulses) and is a property of the emulator's
DataRecorder playback as observed at the pin, not of the reader:
the reader's counts are correct where the pin is clean, and the
genuine monitor's CMT loader also fails on this emulator (above).
On real hardware (or a fixed emulator) the checksum path is the
same code that verifies correctly for the header and short blocks.
Worth reporting to the emulator author together with discrepancy
#2 (genuine BEEP/MUSIC timing).

### Correction (2026-12-03) — root cause found and fixed upstream; issue closed

The section above is kept as the record of what was observed, but
its diagnosis ("a property of the emulator's DataRecorder
playback") was **wrong about the primary cause**. The emulator
author fixed and pushed commit **`1fae29d`** ("fix(storage):
DataRecorderのCMTチェックサム計算バグと再生Tステート同期を修正")
and the true causes were:

1. **Primary: a waveform-synthesis bug, not playback distortion.**
   In `DataRecorder.BuildWaveform`/`PutBlock`, the checksum high
   byte was emitted via the same `PutByte` that accumulates the
   shared `oneBitCount`, so the high byte's own '1' bits were added
   before the low byte was emitted: the synthesised low byte came
   out larger by popcount(high byte). 200-byte block: true $0317
   synthesised as $0319 ($17 → $19 — exactly the "misread" value
   observed here); 929-byte block: $0E84 → $0E87. Blocks whose
   checksum high byte is $00 (header, 50-byte data) were unaffected,
   which is why they verified cleanly. The reader was faithfully
   reporting a checksum that really was wrong on the tape. Fixed
   by aggregating the count with `int.PopCount` over the data only.
2. **Secondary: a real playback quantisation jitter also existed
   and was fixed in the same commit.** `Mz1500Machine` only called
   `DataRecorder.AdvanceTo` at scanline end (every 228 T), so EAR
   edges were quantised to up to 228 T as seen by the CPU. It now
   advances the recorder immediately before port-C reads/writes
   (1-sample accuracy), plus EAR-Low clearing on tape
   open/close/reset/end and a separate `ResetClock()`. This
   presumably explains the genuinely distorted pulse widths the
   pin-level diagnostic measured at the tail position, but it was
   not what corrupted the checksum bytes.

**Re-verification (2026-12-03, this worktree updated to `1fae29d`,
CLI + entrytest harness rebuilt, both ROMs self-made + FONT
genuine):** the previously failing verdicts now pass end-to-end —
LOAD2 200 B: A=0/CF=0 with payload byte-exact; VRFY 200 B:
A=0/CF=0; LOAD2 929 B (real HOSHI.mzt): A=0/CF=0 with payload
byte-exact; VRFY 929 B: A=0/CF=0 (new `tests/src/t_cmtload929.asm`
/ `t_vrfy929.asm`). Phase 2 regression (`test.sh`) also re-run
clean: no-QD menu "ERROR 32", mzbasic READY + `PRINT 123` → `123`,
HOSHI title screen. The author independently confirmed all 287
emulator tests pass and genuine-IPL CMT boot of a 929 B MZT. The
long-block CMT checksum path is now verified with no known
remaining issue.

## Left for later phases / review

- QDIO-side CMT interplay is Phase 1 EXT territory (unchanged).
- RST 18 full service, monitor command set (Phase 3), CG font
  (Phase 4) are out of Phase 2 scope, as planned.
- The $0018 stub and the IPLMOM `J`-only fallback are intentionally
  minimal.

## 5Z001 BASIC differential test (2026-12-03)

Test target: the genuine Sharp 5Z001 BASIC (Hu-BASIC) QD image
`MZ1500Basic.qdf` (81,936 B), provided by the user for local
verification only (not uploaded or redistributed anywhere).
Emulator: `mz1500_emulator_main` @ `1fae29d`. ROM sets:

- **A (self-made)**: Phase 2 IPL.ROM + Phase 1 EXT.ROM + genuine FONT.ROM
- **B (genuine)**: the three genuine ROMs in `~/workspace/mz1500/roms/`
- **C**: genuine IPL + self-made EXT + genuine FONT
- **D**: self-made IPL + genuine EXT + genuine FONT

### Boot results

- **B (genuine)**: does NOT auto-boot the QD — shows the monitor
  menu (MAKE READY FD / PLEASE PUSH KEY / F/Q/C/M); pressing Q
  boots BASIC to `BASIC INTERPRETER MZ-5Z001 V1.0A / COPYRIGHT (C)
  1984 BY SHARP CORP. / 22944 BYTES FREE / READY`.
- **C (genuine IPL + my EXT)**: boots to the same READY, and BASIC
  commands work (below). **The self-made EXT's QD boot — including
  this image's disk-format handling — is therefore not the problem.**
- **A (self-made)**: auto-boots and loads, but the screen stays
  blank forever (checked to 3000 frames); typed commands produce
  no echo and nothing executes. See "Set A failure" below.
- **D**: fails earlier and differently, and is an invalid
  combination by design: black-box tracing shows the genuine
  EXT's START0 ($E810) jumps directly to IPL-internal **$073E** —
  not a published jump-table entry and not in the knowledge base.
  In my IPL that address falls inside MUSIC code, so execution
  wanders off. The genuine ROM pair is internally coupled beyond
  the published table; set D's failure does not indict my IPL's
  published entries.

### BASIC functions verified (genuine set B, reference behaviour)

- `PRINT 1+1` → `2`
- `PRINT "HELLO"` → `HELLO`
- Program entry + `LIST` (lines stored and listed back verbatim)
- Loop execution via `10 READ A / 20 PRINT A / 30 IF A<3 THEN 10 /
  40 DATA 1,2,3` + `RUN` → prints `1 2 3`, returns to READY
- `NEW`, then `10 PRINT 7*6` + `RUN` → `42`
- Set C spot-check: `PRINT 1+1` → `2`, banner/READY identical.

On set A none of these are reachable (never reaches READY).

Bench limitation (affects the genuine set identically, so NOT a
monitor difference): the `=` character cannot be produced through
the emulator's keyboard-matrix model as decoded by 5Z001 — every
single key and shift chord was probed with a `PRINT 3< key >2`
oracle (`+` is the unshifted 0xDE key, `*` is unshifted 0xDC,
shift+0xBD yields `\`, etc., but no chord yields `=`). FOR/NEXT
was therefore substituted with the equivalent READ/DATA/IF loop
above. Key entry itself needed long holds (~20 frames; 40 frames
trips 5Z001's auto-repeat, the CLI's 15-frame holds drop keys).

### Set A failure — what is proven

- The QD **load itself is correct**: at frame 1199 the loaded RAM
  image ($0000–$003F, $0800–$08FF) is byte-identical to the
  genuine run. BASIC installs its own RAM monitor ($0000 JP $0B9C
  cold start, $0033 JP $08C8 TIMST, ...).
- BASIC's cold start ($0B9C) runs exactly once (~frame 565),
  including its memory-probe routines ($363E/$3C10) and one TIMST
  call ($08C8, entered via $0033), which **completes** (~1,427
  T-states in trace conditions; the latch-wait on counter 2
  exits). A 1,000-iteration workspace fill loop ($06E3) also runs.
- After that, execution settles into a periodic cycle through the
  RAM monitor's low-level pages ($08xx TIMST / $0Axx–$0Bxx key
  scan & print routines) and never prints the banner: VRAM and
  the RAM behind $D000 stay all-zero, and keyboard input has no
  effect. Work areas are almost identical to the genuine run; the
  only diff in $0040–$009F is $0054/$0055 (set A $0108, set C
  $0900 — consistent with cursor state, i.e. a consequence).
- Sets A and C differ **only in the IPL**, so the failure tracks
  to IPL-side machine state established (or not) at cold start —
  my EXT's boot path calls few/no IPL entries, so the delta is
  essentially the $0000 cold-start's hardware initialisation.
- Measured boot-time state divergence (probe run at each
  monitor's menu): the genuine IPL leaves all 8253 counters
  programmed and counting (c0=$03E8, c1=$15BF, c2=$A8C0) and 8255
  port C reading $DD; my IPL leaves the counters unprogrammed
  (emulator power-on residue) and port C reading $C1 (incl. PC2:
  genuine 1, mine 0). $E008 reads $7E in both.
- Not implicated: QDIO QDPE/HDPT (load verified byte-identical),
  the CMT mid-entries $0436–$04F8 (unused in QD boot), and my
  IPL's $0018 RST-18 stub (after loading, BASIC uses its own
  RAM-monitor RST 18h).

Root-cause assessment: **proven** — the divergence is in
IPL-established hardware state, not in the EXT/QD path or the
loaded image. **Hypothesis (not yet pinned to one cell)** — the
genuine IPL cold start programs the 8253 (all three channels)
and leaves 8255 PC2 set; BASIC's initialisation appears to
depend on some part of that state (timer/PPI conditions) and,
not finding it, drops into its RAM monitor's low-level wait
cycle instead of entering the interpreter. A Phase 3 candidate
fix is to mirror the genuine cold start's observable 8253/8255
initialisation contract in the IPL (state-level, from these
black-box measurements — no genuine code was disassembled).

Evidence: `shots/basic5z_mine_boot.png` (blank),
`shots/basic5z_genuine_boot.png` / `basic5z_genuine_q.png`
(menu → banner), `shots/basic5z_genuine_func.png` (functional
run), `shots/basic5z_C.png` / `basic5z_C_func.png`,
`shots/basic5z_D.png`, plus matching `.txt` screen dumps.

### Follow-up (2026-12-03): image-structure inspection and menu-Q boot route

The user (who dumped this image) wondered whether the image
itself is slightly non-standard — "you may have to press Q to
boot it; the initial read region length may be a bit off".
Both angles were checked.

**Image structure (parsed as a file, following the emulator's
`QuickDiskImage.LoadQdf` semantics; all CRC-16/ARC verified):**

- Standard container: signature `-QD format-`, file size
  exactly 0x14010 (81,936 B), data from offset 2700, block file
  first (block count 10, CRC OK), **zero damaged blocks, every
  block CRC valid, every file's info SIZE exactly equal to its
  data-block byte count**. Nothing truncated or over-long
  anywhere in the read/load path.
- 5 files, all OBJ-style header+data pairs:
  1. `BASIC MZ-5Z001` attr $01, **SIZE 41493 ($A215),
     LOAD $0000, EXEC $0000** (the $0000 special rule; body
     spans $0000–$A214 after relocation) — the genuine 5Z001
     QD configuration.
  2. `AUTO RUN` attr $02, SIZE 313, LOAD/EXEC $0000.
  3. `QDCOPY` attr $01, SIZE 7837, LOAD/EXEC $0000.
  4. `DELETE` attr $01, SIZE 8450, LOAD/EXEC $0000.
  5. `CE-515P` attr $01, SIZE 4249, LOAD/EXEC $ED00.
  Boot reads file 1 only; the rest are the standard system-disk
  utilities. Layout matches `mzbasic.qdf`'s container format
  exactly (that image's first file merely differs in content:
  LOAD/EXEC $1200, SIZE 6696).
- Only non-standard byte pattern found: the `AUTO RUN` info
  block's comment field (bytes 32–63) contains non-zero,
  code-like bytes, where every other header in both images has
  zeros there. The monitor treats the comment area as opaque
  and the header CRC is valid, so this is a dump-surface
  artifact with no boot effect.
- Note on "must press Q": the genuine monitor never auto-boots
  a QD at power-on (set B showed the menu for this image, as it
  does for every QD); Q-at-menu is the genuine monitor's normal
  route, not a peculiarity of this dump. The self-made EXT's
  power-on auto-boot is an intentional design difference
  (Phase 1).

**Menu-Q boot route on set A** (boot with no QD → EXT menu →
`--qd-swap` the image in at frame 500 → press Q at frame 700 →
run to frame 3000): **result unchanged** — screen blank,
PC=$08D8, i.e. the load completed and execution sits in the
same RAM-monitor low-level cycle as the auto-boot run
(`shots/basic5z_mine_qpath.png/.txt`). Control: the identical
Q-route procedure on set C (genuine IPL + my EXT) reaches
`READY` (`shots/basic5z_C_qpath.png/.txt`).

**Hypothesis update:** the boot route (power-on auto-boot vs
menu-Q) makes no difference on either set, and the image is
structurally clean with a verified byte-identical load — so
the image-specific theory is now **weak**, and the IPL
cold-start hardware-state hypothesis (8253/8255 initialisation
contract) stands as the strong one: the only variable that
flips the outcome is the IPL, via both routes.
