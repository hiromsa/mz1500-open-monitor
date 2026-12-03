# Phase 3, steps 1–2 (IPL initialisation contract + 5Z001 BASIC internal contracts)

Status: **5Z001 BASIC fixed and verified on the self-made pair; full regression green.**
Phase 2 artefacts were left frozen; this phase copied
`monitor_ipl.asm` / `build.sh` / `test.sh` / `tests/` into
`phase3/` and modified only the copy. EXT is still the Phase 1 ROM.

Final ROM: `IPL.ROM` 4096 bytes, sha256
`2712a57bceb25a44b8ff4aaf155ce3d7f3c8a80c6dd3305414604e23cca25ec1`,
code+data ends at $0FF8 (4,088 bytes used, 8 free). Entry-table
machine check (`build.sh`) passes for both the published `$0000-$0164`
table and the 5Z001 internal entries (`$02AE`, `$02BE`, `$0BB9`, `$0BCE`).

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
  phase3 copies with the cold-start contract and 5Z001 internal
  contracts; `tests/` — copied harness (note: `MZ1500Basic.qdf` used
  for verification sits under gitignored `romsample/` and is not
  committed).
- Evidence (Step 1): `shots/`, `probe/out/p3ipl.log`,
  `probe/out/basicP3.log` (+ .csv/.events.csv/.ram.bin).

## Phase 3, step 2 — 5Z001 BASIC root cause & fix (2026-12-03)

Black-box ROM-access tracing on `MZ1500Basic.qdf` (Set C vs Set A)
showed why Step 1 moved the hang from `$08D8` to `$0956` / `$0000`:
the Step 1 8253/8255 contract resolved the mode-0 one-shot wait,
allowing BASIC to proceed to printing its banner (`$1394: OUT ($E2)`
-> `CALL $0BB9`). However, 5Z001 BASIC relies on several fixed
`1Z-009B` internal addresses outside the published `$0003-$0164`
entry table:

1. **`$02AE`** (ch0 sound start): input `HL` = 16-bit divider;
   writes `L, H` to `$E004`, sets `HL = $E004`, writes `$01` to
   `$E008`, returns `A = $01`; preserves `BC, DE`.
2. **`$02BE`** (ch0 sound stop): writes `$36` to `$E007` and `$00`
   to `$E008`, returns `A = $00, ZF = 1`; preserves `BC, DE, HL`.
3. **`$0BB9` (`?ADCN`)**: MZ-ASCII (`A`) -> Display code (`A`),
   preserves `BC, DE, HL, IX, IY`.
4. **`$0BCE` (`?DACN`)**: Display code (`A`) -> MZ-ASCII (`A`),
   preserves `BC, DE, HL, IX, IY`.
5. **`$0BF2-$0D20` keyboard matrix display-code tables**: BASIC
   maps `MonitorLow` and reads directly from memory (`PC=$13FD`)
   across Normal (`$0BF2-$0C21`), Shift (`$0C32-$0C61`), Graph
   (`$0C72-$0CA1`), and Kana (`$0CF1-$0D20`, offset `$FF`) for
   matrix columns 1..6.

### Implementation (clean-room, 4,096 bytes)

- All five contracts were black-box measured from `romsample/IPL.ROM`
  (256-input sweeps on `$0BB9`/`$0BCE`, full matrix key sweeps across
  Normal/Shift/Graph/Kana, I/O & register observation on `$02AE`/`$02BE`).
- Added pinned entry stubs/routines at `$02AE`, `$02BE`, `$0BB9`,
  `$0BCE`, and the 4 keyboard tables at `$0BF2-$0D20`, packing short
  routines (`DelayT`, `HLFTCH_I`, `LDHLE_I`, `LDDEHL_I`, `CHKACC_I`,
  `ADCN_I`, `CurBlink`, etc.) into the table gaps (`$0B95-$0CF0`).
- Compressed `DACN` (`$00-$1A` arithmetic, `$1B-$7F` 101-byte table,
  `$80-$FF` inverse `CPIR` scan over `ADCN_TBL[$00..$BF]`), shared
  `ADCN_I` with `PrntCore` (replacing the smaller `A2D` subset), and
  unified `WDELAY`/`DelayT`, `WrZeros`/`WrOnes`, `FillSpan`, and
  `CmtWrPre`/`CmtWrEnd` to stay within 4,096 bytes.

### Verification (self-made IPL + phase1 EXT + genuine FONT)

- `$0BB9` and `$0BCE` match genuine `1Z-009B` on **256/256** inputs
  with `BC, DE, HL, IX, IY` preserved.
- **5Z001 BASIC (`MZ1500Basic.qdf`)**: `READY` at frame 619;
  `PRINT 1+1` -> `2`, `10 PRINT "HI"` / `LIST` / `RUN` -> `HI`,
  `BEEP`, `TEMPO 4`, `MUSIC "CDEF"` -> `READY`; Shift/Graph/Kana key
  inputs verified (`61 62 63 01 5C 98`).
- **Regression**: entry table check ✓, no-QD EXT menu ✓, `IPLMOM`
  fallback ✓, `zerotest.mzt` (`$0000` load) ✓, `mzbasic.qdf`
  (`PRINT 123`) ✓, `t_keys` (100 preframes, after EXT `PCGCLR`) ✓,
  `t_util` ✓, CMT `LOAD2`/`VRFY`/`SAVE1`/`SAVE2` (200 B, 1800 frames)
  ✓, FD boot (`booted at frame 185`) ✓.
- **第2モニタ（EXT.ROM）UI 刷新（`phase3/monitor_ext.asm`）**
  - `phase1/` を凍結したまま `phase3/monitor_ext.asm`（`EXT.ROM`, 6,144B）へコピーし、起動画面・ブートメニューの配色・行間・文言を改善。
  - `$11EF` を `CURATTR` として割り当て、`PutCh` で `$D800` 属性 VRAM を更新、`PrintStr` に `$10,<attr>` インライン色指定・`NewLine` で既定色 `$70`（黒背景）復帰を実装。
  - 上段シアンヘッダバー（`MZ-1500 OPEN MONITOR / VER 0.3`）、`BOOT MENU - SELECT DEVICE` 見出し、黄バッジ付き 1 行空けメニュー項目（`F`/`Q`/`C`/`M`）、ステータス行（`$32` は `NO BOOT MEDIA`、`$FF` は `CMT BOOT NOT SUPPORTED`）を左上基準で配置。

## Phase 3, step 3 — Commercial game compatibility, CMT Boot & Monitor upgrade (2026-12-03)

Black-box verification across commercial games (`.qdf`, `.mzt`, `.d88`) and CMT/monitor workflows uncovered and resolved several key contracts:

1. **EXT `monitor_ext.asm` bugfixes**:
   - `FdWaitBusy`: saved/restored `BC` so `FdReadLsec` no longer corrupts cylinder/sector (`B=CYL, C=SEC`) on track > 0 seeks -> `ROPOKO (Program).d88` FD boot passes.
   - `QB_NORM`: added `OUT ($E0),A` when load address `< $1000` in addition to exec `< $1000`.
   - `STARTX` 8253 PIT ch2 mode changed from `$B4` (mode 2, `OUT2=High`) to `$B0` (mode 0, `OUT2=Low`), preventing spurious immediate interrupt when software enables `PC2` (`INTMSK=1`) with `EI` -> fixes multi-disk `Dark Storm A->B` swap (`PC=45CB`).
   - `QDIO cmd03`: fixed `HDPT` block-index tracking (`QdSkipBlk`), enabling multi-file QD disks (`sample.qdf` / `GALAGA`, `MeikyuEnoTobira A->B`).
   - Pinned internal EXT compatibility entries: `$EA0E` (`QdBootMenu`), `$EF1D` (`QbFromIbufeWrap`), `$EF7A` (`OR A / RET`), `$EFB5` (QD Ready check), `$F2BB` (`LD (ERRCODE),A / JP MENU`), `$F318` (HDPT clear).
   - Fixed `A2D` punctuation codes (`'<'=$51`, `'>'=$57`, `'\''=$67`, `'+'=$6A`, added `'['=$52` / `']'=$54`).
2. **IPL `monitor_ipl.asm` compatibility contracts (4,096 bytes)**:
   - Pinned `$0946` (`PRNT_C`), `$0DA6` (`WAIT_VBLK`), `$0DDC` (`CTRL_D`).
   - Fixed `$0018` (`RST 18H` -> `JP MSG_E` per black-box measurement in ROM mode).
   - Moved private cursor coords to `$1171` (`PCURX`), `$1172` (`PCURY`), `$1182` (`CURSAV`), `$1183` (`CURON`) to match `1Z-009B` (`GATE OF LABYRINTH` pixel alignment).
3. **CMT Boot & Enhanced ROM Monitor (`monitor_ext.asm`)**:
   - Added `CmtIdleOff` at `STARTX` so menu idle does not advance inserted cassette tapes.
   - Implemented `CmtBoot` (`C` key / `* C` / startup `C`) using `$0027 LOAD1` + `$002A LOAD2`, supporting `< $1000` / `$0000` staging, `SHIFT+BREAK` abort (`CMT ABORTED`), and checksum error reporting. Verified on `ROPOKO (Program).mzt`, `sample.MZT` stage 1, and `SHIFT+BREAK`.
   - Added 25-row hardware VRAM scroll (`ScrollUp`) and upgraded monitor commands: `H` (colorized command help), `D [ADDR]` (8x8 Hex+ASCII dump with auto-continue), `M <ADDR>` (interactive byte edit), `C` (CMT boot), `X` (return to boot menu).
4. **Phase 4 Clean-Room `FONT.ROM` (`phase4/gen_font.py` -> `phase4/FONT.ROM`, 4,096 bytes)**:
   - Built an original 8x8 CG-I/CG-II font ROM from clean-room display-code mappings (`ADCN_TBL` / `KTBL_KANA`) covering uppercase/lowercase ASCII, digits, punctuation, Katakana, Hiragana, semi-graphics, and `5Z001 BASIC` border glyphs. Verified booting Boot Menu, Monitor, `5Z001 BASIC`, `PAC-MAN`, `MARIO BROS. Special`, and `Dark Storm B` on a 100% self-made 3-ROM set.

