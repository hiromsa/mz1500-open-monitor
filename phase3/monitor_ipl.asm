; =====================================================================
; MZ-1500 OPEN MONITOR - Phase 3: IPL.ROM (1Z-009B equivalent, $0000-$0FFF)
; Phase 2 base + the cold-start initialisation contract (see COLD).
; Clean-room implementation. Specs: knowledge base 02 section 3/6,
; phase 1 PROGRESS.md, black-box measurements of the genuine IPL's
; observable hardware state (DESIGN_NOTE phase-3 draft), and the
; author's own emulator implementation treated as the "other side"
; specification. No original source code was consulted.
; Display/keyboard methods reuse phase 1 (own code).
; =====================================================================

; ---- work area (KB 02 section 6) ----
IBUFE   EQU $10F0       ; monitor work top (also stack top)
PCURX   EQU $1170       ; IPL private: cursor X (KB $1170 reserve block)
PCURY   EQU $1171       ; cursor Y
CURSAV  EQU $1172       ; attr saved while cursor is shown
CURON   EQU $1173       ; cursor currently displayed flag
TIMESEC EQU $1174       ; clock: seconds within half day (2 bytes)
TIMEAP  EQU $1176       ; clock: 0=AM, 1=PM
KBFLG   EQU $1177       ; last scan modifiers: bit0 shift, bit1 ctrl, bit2 break
SCANKEY EQU $1178       ; last scan: first key index or $FF
MUSFLG  EQU $1179       ; music: dotted-note flag
CKTMP   EQU $117A       ; CMT: received checksum high byte
VRFERR  EQU $117B       ; verify mismatch flag
LDTMP   EQU $117C       ; LOAD1 retry save: HL (2B) + BC (2B)
T1PTR   EQU $1180       ; TEST1: saved string pointer (2B)
CMTSUM  EQU $1197       ; KB: CMT work - count of '1' bits (2B)
CMTSP   EQU $1199       ; KB: CMT work - saved SP for BREAK abort
CMTCNT  EQU $119B       ; KB reserve: checksum counting enabled flag
CHKTMP  EQU $119C       ; KB reserve: CHKACC saved compare value
FRES    EQU $119D       ; KB SWRK: crafted F byte for CHKACC/TEST1 return
TEMPW   EQU $119E       ; KB: tempo work (1-7)
MUSOCT  EQU $119F       ; KB: music work - octave
MUSLEN  EQU $11A0       ; KB: music work - default length
MUSSEMI EQU $11A1       ; KB: music work - current semitone
MUSVAL  EQU $11A2       ; KB: music work - current length value (0=default)
KEYBM1  EQU $11A3       ; KB: key work
KEYBUF  EQU $11A4       ; line input buffer (EXT INBUF shared)

    ORG $0000

; =====================================================================
; Fixed entry table (KB 02 section 3). Addresses are contractual.
; =====================================================================
    JP COLD             ; $0000 cold start
    ASSERT $ == $0003
    JP GETL_E           ; $0003 GETL
    ASSERT $ == $0006
    JP CR1_E            ; $0006 CR1
    ASSERT $ == $0009
    JP CR2_E            ; $0009 CR2
    ASSERT $ == $000C
    JP PRNTS_E          ; $000C PRNTS
    ASSERT $ == $000F
    JP PRNTT_E          ; $000F PRNTT
    ASSERT $ == $0012
    JP PRNT_E           ; $0012 PRNT
    ASSERT $ == $0015
    JP MSG_E            ; $0015 MSG
    ASSERT $ == $0018
    JP RST3H            ; $0018 RST 18H safety stub (full RST 3: later phase)
    ASSERT $ == $001B
    JP GETKY_E          ; $001B GETKY
    ASSERT $ == $001E
    JP BRKEY_E          ; $001E BRKEY
    ASSERT $ == $0021
    JP SAVE1_E          ; $0021 SAVE1
    ASSERT $ == $0024
    JP SAVE2_E          ; $0024 SAVE2
    ASSERT $ == $0027
    JP LOAD1_E          ; $0027 LOAD1
    ASSERT $ == $002A
    JP LOAD2_E          ; $002A LOAD2
    ASSERT $ == $002D
    JP VRFY_E           ; $002D VRFY
    ASSERT $ == $0030
    JP MUSIC_E          ; $0030 MUSIC
    ASSERT $ == $0033
    JP TIMST_E          ; $0033 TIMST
    DS $0038 - $, $FF
    JP INT38H           ; $0038 IM 1 interrupt vector
    ASSERT $ == $003B
    JP TIMRD_E          ; $003B TIMRD
    ASSERT $ == $003E
    JP BEEP_E           ; $003E BEEP
    ASSERT $ == $0041
    JP TEMPO_E          ; $0041 TEMPO
    DS $0047 - $, $FF
    JP MLDSP_E          ; $0047 MLDSP
    DS $0058 - $, $FF
    JP INKEY_E          ; $0058 INKEY$
    DS $00E8 - $, $FF
    JP LDAHL_E          ; $00E8 LDAHL
    DS $00EE - $, $FF
    JP LDHLA_E          ; $00EE LDHLA
    DS $0108 - $, $FF

; ---- utility entries (KB 02 section 3, "?" group) ----
    ASSERT $ == $0108
PUSHR:                  ; $0108 push HL,DE,BC,IX (CALL-able: the return
    EX (SP),HL          ; address is shuttled through HL - a plain
    PUSH DE             ; PUSH x4/RET would "return" to the saved IX).
    PUSH BC             ; Stack after the call (top first): IX,BC,DE,HL;
    PUSH IX             ; restore with POP IX,BC,DE,HL then RET.
    PUSH HL             ; HL here still holds the return address
    LD HL,8             ; the saved original HL sits at SP+8
    ADD HL,SP
    LD A,(HL)
    INC HL
    LD H,(HL)
    LD L,A              ; HL = original HL (only AF is clobbered)
    RET
    DS $011B - $, $FF
    JP CHKACC_I         ; $011B CHKACC
    DS $012D - $, $FF
    ASSERT $ == $012D
LDDEMI:                 ; $012D DE <- (HL)16, HL advances past the word
    LD E,(HL)
    INC HL
    LD D,(HL)
    INC HL
    RET
    ASSERT $ == $0132
LDDEMD:                 ; $0132 DE <- (HL)16, HL unchanged
    LD E,(HL)
    INC HL
    LD D,(HL)
    DEC HL
    RET
    DS $0137 - $, $FF
    ASSERT $ == $0137
U_CLRHL:                 ; $0137 (HL..HL+B-1) <- 0
    XOR A
U_SETHL:                 ; $0138 (HL..HL+B-1) <- A
    LD (HL),A
    INC HL
    DJNZ U_SETHL
    RET
    ASSERT $ == $013D
U_CLRDE:                 ; $013D (DE..DE+B-1) <- 0
    XOR A
U_SETDE:                 ; $013E (DE..DE+B-1) <- A
    LD (DE),A
    INC DE
    DJNZ U_SETDE
    RET
    ASSERT $ == $0143
    JP LDDEHL_I         ; $0143 LDDEHL
    DS $014A - $, $FF
    JP LDHLE_I          ; $014A LDHLE
    DS $0151 - $, $FF
    ASSERT $ == $0151
INDRCT:                 ; $0151 HL <- (HL)16
    LD A,(HL)
    INC HL
    LD H,(HL)
    LD L,A
    RET
    DS $0158 - $, $FF
    ASSERT $ == $0158
ADDHLA:                 ; $0158 HL <- HL + A
    ADD A,L
    LD L,A
    RET NC
    INC H
    RET
    DS $015E - $, $FF
    JP HLFTCH_I         ; $015E HLFTCH
    DS $0164 - $, $FF
    JP TEST1_I          ; $0164 TEST1

; =====================================================================
; Cold start ($0000 target)
; =====================================================================
COLD:
    DI
    LD SP,$10F0
    IM 1
    LD A,$C3
    LD ($1038),A            ; interrupt chain cell: JP IRET (EXT replaces it)
    LD HL,IRET
    LD ($1039),HL
    ; ---- Phase 3: cold-start initialisation contract ----
    ; Observable hardware state the genuine IPL establishes before it
    ; hands over to the second monitor, from black-box measurement
    ; only (DESIGN_NOTE phase-3 draft section 2/7; no genuine code
    ; was read). Phase 2 left the 8253 unprogrammed, port C at
    ; power-on residue and the ch0 gate ON (reset default), and the
    ; genuine 5Z001 BASIC then never reached READY on the self-made
    ; pair. This contract removes those observed differences:
    ;   8255 control $8A, port A $F8, port C $08 -> $0C -> $0D
    ;   8253 ch1 mode 2 count 15700 (BLNK -> ~1 Hz)
    ;   8253 ch2 mode 0 count 43200 (24-hour clock terminal count)
    ;   8253 ch0 mode 3 count 1016 (~880 Hz), two startup beeps,
    ;   then control $36 / count $0000, gate OFF at handover.
    LD A,$8A
    LD ($E003),A            ; 8255: A out / B in / C-up in / C-lo out
    LD A,$F8
    LD ($E000),A            ; port A: key-scan strobe idle value
    LD A,$08
    LD ($E002),A            ; port C: M-ON=1
    LD A,$0C
    LD ($E002),A            ; + INTMSK=1
    LD A,$0D
    LD ($E002),A            ; + SOUNDMSK=1 (final port C value $0D)
    LD A,$74
    LD ($E007),A            ; 8253 ch1: mode 2
    LD A,$54
    LD ($E005),A            ; count $3D54 = 15700
    LD A,$3D
    LD ($E005),A
    LD A,$B0
    LD ($E007),A            ; 8253 ch2: mode 0
    LD A,$C0
    LD ($E006),A            ; count $A8C0 = 43200
    LD A,$A8
    LD ($E006),A
    LD A,$36
    LD ($E007),A            ; 8253 ch0: mode 3
    LD A,$F8
    LD ($E004),A            ; count $03F8 = 1016 (~880 Hz)
    LD A,$03
    LD ($E004),A
    LD A,$01
    LD ($E008),A            ; GATE0 on: beep 1
    LD BC,$4600
    CALL WDELAY             ; ~0.13 s
    XOR A
    LD ($E008),A            ; GATE0 off (OUT0 held high = silence)
    LD BC,$2400
    CALL WDELAY             ; gap ~0.07 s
    LD A,$01
    LD ($E008),A            ; GATE0 on: beep 2
    LD BC,$4600
    CALL WDELAY             ; ~0.13 s
    XOR A
    LD ($E008),A            ; GATE0 off at handover (contract)
    LD A,$36
    LD ($E007),A            ; ch0 cleanup: control $36, count $0000
    XOR A
    LD ($E004),A
    LD ($E004),A
    LD A,($E800)            ; EXT.ROM presence signature (first byte $00)
    OR A
    JP Z,$E800              ; hand control to EXT START0
    JP IPLMOM               ; no EXT: minimal fallback monitor
IRET:
    EI
    RETI

WDELAY:                     ; busy delay, ~26 T per BC count
    DEC BC
    LD A,B
    OR C
    JR NZ,WDELAY
    RET

; RST 18H safety stub: skip the inline function byte and return.
; (Full RST 3 system-call support is a later phase.)
RST3H:
    EX (SP),HL
    INC HL
    EX (SP),HL
    RET

; =====================================================================
; Display core. Text VRAM $D000, attribute VRAM $D800, 40x25.
; Attribute: bits 0-2 bg, bits 4-6 fg, bit 7 = char code bit 11.
; Normal attribute $71 (white on blue). Cursor = fg/bg swap, blinked
; by the 556OUT signal (port C bit 6), phase 1 method.
; =====================================================================
CurAddr:                    ; -> HL = text VRAM address of cursor
    LD HL,$D000             ; clobbers AF, DE
    LD A,(PCURY)
    OR A
    JR Z,CA_1
    LD DE,40
CA_L:
    ADD HL,DE
    DEC A
    JR NZ,CA_L
CA_1:
    LD A,(PCURX)
    ADD A,L
    LD L,A
    RET NC
    INC H
    RET

ShowCur:                    ; preserves all registers
    PUSH AF
    PUSH BC
    PUSH DE
    PUSH HL
    LD A,(CURON)
    OR A
    JR NZ,SC_X
    CALL CurAddr
    LD A,H
    ADD A,$08
    LD H,A                  ; HL = attribute address
    LD A,(HL)
    LD (CURSAV),A
    LD C,A
    AND $07                 ; bg -> fg position
    RLCA
    RLCA
    RLCA
    RLCA
    LD B,A
    LD A,C
    AND $70                 ; fg -> bg position
    RRCA
    RRCA
    RRCA
    RRCA
    OR B
    LD B,A
    LD A,C
    AND $88                 ; keep bit 7 (and bit 3)
    OR B
    LD (HL),A
    LD A,1
    LD (CURON),A
SC_X:
    POP HL
    POP DE
    POP BC
    POP AF
    RET

HideCur:                    ; preserves all registers
    PUSH AF
    PUSH BC
    PUSH DE
    PUSH HL
    LD A,(CURON)
    OR A
    JR Z,HC_X
    CALL CurAddr
    LD A,H
    ADD A,$08
    LD H,A
    LD A,(CURSAV)
    LD (HL),A
    XOR A
    LD (CURON),A
HC_X:
    POP HL
    POP DE
    POP BC
    POP AF
    RET

CurBlink:                   ; call from wait loops; preserves all registers
    LD A,($E002)
    BIT 6,A
    JP NZ,ShowCur
    JP HideCur

Scroll:                     ; scroll text+attr up one line; preserves all
    PUSH AF
    PUSH BC
    PUSH DE
    PUSH HL
    LD HL,$D028
    LD DE,$D000
    LD BC,960
    LDIR
    LD HL,$D3C0
    LD B,40
    XOR A
SC_1:
    LD (HL),A
    INC HL
    DJNZ SC_1
    LD HL,$D828
    LD DE,$D800
    LD BC,960
    LDIR
    LD HL,$DBC0
    LD B,40
    LD A,$71
SC_2:
    LD (HL),A
    INC HL
    DJNZ SC_2
    POP HL
    POP DE
    POP BC
    POP AF
    RET

ClsScr:                     ; clear screen, cursor home; preserves all
    PUSH AF
    PUSH BC
    PUSH DE
    PUSH HL
    CALL HideCur
    LD HL,$D000
    LD DE,$D001
    LD BC,999
    LD (HL),0
    LDIR
    LD HL,$D800
    LD DE,$D801
    LD BC,999
    LD (HL),$71
    LDIR
    XOR A
    LD (PCURX),A
    LD (PCURY),A
    POP HL
    POP DE
    POP BC
    POP AF
    RET

LF_CORE:                    ; cursor down one line (scrolls at bottom)
    LD A,(PCURY)            ; clobbers AF only
    INC A
    CP 25
    JR C,LF_1
    LD A,24
    PUSH AF
    CALL Scroll
    POP AF
LF_1:
    LD (PCURY),A
    RET

NL_CORE:                    ; newline: X=0 + LF
    CALL HideCur
    XOR A
    LD (PCURX),A
    JP LF_CORE

PutDisp:                    ; A = display code -> print at cursor, advance
    PUSH BC                 ; preserves BC, DE
    PUSH DE
    PUSH AF
    CALL HideCur
    CALL CurAddr
    POP AF
    LD (HL),A
    LD HL,PCURX
    INC (HL)
    LD A,(HL)
    CP 40
    JR C,PD_X
    LD (HL),0
    LD HL,PCURY
    INC (HL)
    LD A,(HL)
    CP 25
    JR C,PD_X
    LD (HL),24
    CALL Scroll
PD_X:
    POP DE
    POP BC
    RET

; ASCII -> display code (phase 1 table, compact table-driven version).
; In: A = ASCII. Out: A = display code. Clobbers AF, D, HL.
; Lowercase maps to uppercase codes (phase 1 simplification, kept).
A2D:
    CP ' '
    JR NZ,A2D_1
    XOR A
    RET
A2D_1:
    CP 'A'
    JR C,A2D_2
    CP 'Z'+1
    JR C,A2D_UP
    CP 'a'
    JR C,A2D_SYM
    CP 'z'+1
    JR C,A2D_LOW
    JR A2D_SYM
A2D_UP:
    SUB $40                 ; 'A'-'Z' -> $01-$1A
    RET
A2D_LOW:
    SUB $60                 ; 'a'-'z' -> same as uppercase
    RET
A2D_2:
    CP '0'
    JR C,A2D_SYM
    CP '9'+1
    JR NC,A2D_SYM
    SUB $10                 ; '0'-'9' -> $20-$29
    RET
A2D_SYM:
    LD D,A
    LD HL,A2DTBL
A2D_SL:
    LD A,(HL)
    INC HL
    OR A
    JR Z,A2D_FB
    CP D
    JR Z,A2D_FD
    INC HL
    JR A2D_SL
A2D_FD:
    LD A,(HL)
    RET
A2D_FB:
    LD A,$2E                ; unsupported char -> '.'
    RET
A2DTBL:
    DEFB '-',$2A, '.',$2E, '/',$2D, ':', $4F, '!', $61, '*', $6B
    DEFB '+',$1B, '=', $2B, ';', $2C, '(', $68, ')', $69, '<', $41
    DEFB '>', $47, '$', $64, '%', $65, '#', $63, '"', $62, '&', $66
    DEFB $27, $2F, 0

; =====================================================================
; Print entries. PRNT core preserves BC, DE, HL; entries add AF care.
; =====================================================================
PrntCore:                   ; A = char; control codes executed
    PUSH BC
    PUSH DE
    PUSH HL
    PUSH AF
    CALL HideCur
    POP AF
    CP $0D
    JR Z,PC_NL
    CP $0A
    JR Z,PC_LF
    CP $0C
    JR Z,PC_CLS
    CP $0B
    JR Z,PC_HOME
    CP $08
    JR Z,PC_BS
    CP $7F
    JR Z,PC_DEL
    CP $09
    JR Z,PC_TAB
    CP $20
    JR C,PC_X               ; other control codes: ignore
    CALL A2D
    CALL PutDisp
    JR PC_X
PC_NL:
    CALL NL_CORE
    JR PC_X
PC_LF:
    CALL LF_CORE
    JR PC_X
PC_CLS:
    CALL ClsScr
    JR PC_X
PC_HOME:
    XOR A
    LD (PCURX),A
    LD (PCURY),A
    JR PC_X
PC_BS:
    LD A,(PCURX)
    OR A
    JR Z,PC_X
    DEC A
    LD (PCURX),A
    JR PC_X
PC_DEL:
    LD A,(PCURX)
    OR A
    JR Z,PC_X
    DEC A
    LD (PCURX),A
    CALL CurAddr
    LD (HL),0
    JR PC_X
PC_TAB:
    LD A,0
    CALL PutDisp
    LD A,(PCURX)
    OR A
    JR Z,PC_X               ; wrapped to column 0 = a tab stop
PC_M10:
    SUB 10
    JR NC,PC_M10
    ADD A,10
    OR A
    JR NZ,PC_TAB
PC_X:
    POP HL
    POP DE
    POP BC
    RET

PRNT_E:                     ; $0012: preserve ALL registers
    PUSH AF
    CALL PrntCore
    POP AF
    RET

CR1_E:                      ; $0006: newline
    PUSH AF
    PUSH BC
    PUSH DE
    PUSH HL
    CALL NL_CORE
    POP HL
    POP DE
    POP BC
    POP AF
    RET

CR2_E:                      ; $0009: newline only if not at line start
    LD A,(PCURX)
    OR A
    RET Z
    JP CR1_E

PRNTS_E:                    ; $000C: print one space
    PUSH AF
    LD A,' '
    CALL PrntCore
    POP AF
    RET

PRNTT_E:                    ; $000F: tab to next 10-column stop
    PUSH AF
    PUSH BC
    LD B,10
PT_L:
    LD A,0
    CALL PutDisp
    LD A,(PCURX)
    OR A
    JR Z,PT_X               ; wrapped to column 0
PT_M:
    SUB 10
    JR NC,PT_M
    ADD A,10
    OR A
    JR Z,PT_X
    DJNZ PT_L
PT_X:
    POP BC
    POP AF
    RET

MSG_E:                      ; $0015: DE = string, ends $0D or $00
    PUSH AF                 ; (terminator is NOT printed as a newline)
    PUSH BC
    PUSH DE
    PUSH HL
MG_L:
    LD A,(DE)
    OR A
    JR Z,MG_X
    CP $0D
    JR Z,MG_X
    PUSH DE
    CALL PrntCore
    POP DE
    INC DE
    JR MG_L
MG_X:
    POP HL
    POP DE
    POP BC
    POP AF
    RET

; =====================================================================
; Keyboard. Matrix scan follows the emulator KeyboardMatrix layout
; (index = column * 8 + row, active low on port $E001, strobe $E000).
; =====================================================================
ScanAll:                    ; -> A = first char-key index or $FF
    PUSH BC                 ; KBFLG updated; preserves BC, DE, HL
    PUSH DE
    PUSH HL
    LD A,$FF
    LD (SCANKEY),A
    XOR A
    LD (KBFLG),A
    LD C,0                  ; column
SA_COL:
    LD A,C
    LD ($E000),A
    LD B,24
SA_DLY:
    DJNZ SA_DLY
    LD A,($E001)
    LD D,A                  ; row bits, active low
    LD A,C
    CP 8
    JR NZ,SA_N8
    LD A,D
    AND $01
    JR NZ,SA_S1             ; bit0 = 1 -> SHIFT not pressed
    LD A,(KBFLG)
    OR $01
    LD (KBFLG),A
SA_S1:
    LD A,D
    AND $40
    JR NZ,SA_N8             ; bit6 = 1 -> CTRL not pressed
    LD A,(KBFLG)
    OR $02
    LD (KBFLG),A
SA_N8:
    LD A,C
    CP 9
    JR NZ,SA_SCAN
    LD A,D
    AND $80
    JR NZ,SA_SCAN           ; bit7 = 1 -> BREAK not pressed
    LD A,(KBFLG)
    OR $04
    LD (KBFLG),A
SA_SCAN:
    LD E,D                  ; shifting copy of row bits
    LD B,0                  ; row
SA_ROW:
    LD A,E
    AND $01
    JR Z,SA_FND
    SRL E
    INC B
    LD A,B
    CP 8
    JR NZ,SA_ROW
    JR SA_NEXT
SA_FND:                     ; skip modifier positions (8,0) (8,6) (9,7)
    LD A,C
    CP 8
    JR NZ,SA_R1
    LD A,B
    OR A
    JR Z,SA_NEXT
    CP 6
    JR Z,SA_NEXT
SA_R1:
    LD A,C
    CP 9
    JR NZ,SA_REC
    LD A,B
    CP 7
    JR Z,SA_NEXT
SA_REC:
    LD A,(SCANKEY)
    CP $FF
    JR NZ,SA_NEXT           ; only the first key is recorded
    LD A,C
    SLA A
    SLA A
    SLA A
    ADD A,B
    LD (SCANKEY),A
SA_NEXT:
    INC C
    LD A,C
    CP 10
    JR NZ,SA_COL
    LD A,(SCANKEY)
    POP HL
    POP DE
    POP BC
    RET

GETKY_CORE:                 ; -> A = ASCII or 0; preserves all but AF
    PUSH HL
    CALL ScanAll
    CP $FF
    JR Z,GK_NO
    LD HL,KEYTBL1
    LD A,(KBFLG)
    AND $01
    JR Z,GK_T
    LD HL,SHFTBL
GK_T:
    LD A,(SCANKEY)
    ADD A,L
    LD L,A
    JR NC,GK_R
    INC H
GK_R:
    LD A,(HL)
    POP HL
    RET
GK_NO:
    XOR A
    POP HL
    RET

GETKY_E:                    ; $001B: preserves all but AF
    PUSH BC
    PUSH DE
    PUSH HL
    CALL GETKY_CORE
    POP HL
    POP DE
    POP BC
    RET

BRKEY_E:                    ; $001E: ZF=1 when SHIFT+BREAK; preserves
    CALL ScanAll            ; all but AF (ScanAll preserves BC/DE/HL)
    LD A,(KBFLG)
    AND $05
    CP $05
    RET

; Key tables: index = column*8 + row (emulator KeyboardMatrix order).
; Unshifted letters are uppercase; shifted letters are lowercase.
KEYTBL1:
    DEFB $0D, ':', ';', 0, 0, 0, 0, 0          ; col 0
    DEFB 0, 0, 0, ']', '[', '@', 'Z', 'Y'      ; col 1
    DEFB 'X', 'W', 'V', 'U', 'T', 'S', 'R', 'Q' ; col 2
    DEFB 'P', 'O', 'N', 'M', 'L', 'K', 'J', 'I' ; col 3
    DEFB 'H', 'G', 'F', 'E', 'D', 'C', 'B', 'A' ; col 4
    DEFB '8', '7', '6', '5', '4', '3', '2', '1' ; col 5
    DEFB '.', ',', '9', '0', ' ', '-', '^', $5C ; col 6
    DEFB '/', $5C, $1D, $1C, $1F, $1E, $7F, $12 ; col 7 (cursors/DEL/INS)
    DEFB 0, 0, 0, 0, 0, 0, 0, $08              ; col 8 (BS)
    DEFB 0, 0, 0, 0, 0, 0, 0, 0                ; col 9 (F keys/BREAK)
SHFTBL:
    DEFB $0D, '*', '+', 0, 0, 0, 0, 0
    DEFB 0, 0, 0, '}', '{', '`', 'z', 'y'
    DEFB 'x', 'w', 'v', 'u', 't', 's', 'r', 'q'
    DEFB 'p', 'o', 'n', 'm', 'l', 'k', 'j', 'i'
    DEFB 'h', 'g', 'f', 'e', 'd', 'c', 'b', 'a'
    DEFB '(', '&', $27, '%', '$', '#', '"', '!'
    DEFB '>', '<', ')', 0, ' ', '=', '~', '|'
    DEFB '?', '_', $1D, $1C, $1F, $1E, $7F, $12
    DEFB 0, 0, 0, 0, 0, 0, 0, $08
    DEFB 0, 0, 0, 0, 0, 0, 0, 0

INKEY_E:                    ; $0058: A = mode (0 / 1 / $FF)
    PUSH BC                 ; preserves all but AF
    PUSH DE
    PUSH HL
    CP $FF
    JR Z,IK_FF
    CP 1
    JR Z,IK_1
    CALL GETKY_CORE         ; mode 0 (other values treated as 0)
    JR IK_X
IK_1:                       ; wait for a key, blinking cursor
    CALL CurBlink
    CALL GETKY_CORE
    OR A
    JR Z,IK_1
    PUSH AF
    CALL HideCur
    POP AF
    JR IK_X
IK_FF:                      ; fresh press only: wait release, then press
IKF_R:
    CALL CurBlink
    CALL ScanAll
    CP $FF
    JR NZ,IKF_R
IKF_P:
    CALL CurBlink
    CALL GETKY_CORE
    OR A
    JR Z,IKF_P
    PUSH AF
    CALL HideCur
    POP AF
IK_X:
    POP HL
    POP DE
    POP BC
    RET

; GETL wait: fresh press with cursor blink. -> A = char, $03 = BREAK.
GL_WAIT:
GW_R:                       ; first make sure no key is held
    CALL CurBlink
    CALL ScanAll
    CP $FF
    JR NZ,GW_R
GW_L:
    CALL CurBlink
    CALL ScanAll
    CP $FF
    JR Z,GW_L
    LD A,(KBFLG)
    AND $05
    CP $05
    JR Z,GW_BRK
    CALL GETKY_CORE
    OR A
    JR Z,GW_R               ; non-character key: ignore
    RET
GW_BRK:
    LD A,$03
    RET

GETL_E:                     ; $0003: DE = buffer; CF=1 on BREAK
    PUSH BC                 ; preserves all but AF; max 255 chars
    PUSH DE
    PUSH HL
    LD H,D
    LD L,E                  ; HL = write pointer
    LD B,0                  ; length
GL_LP:
    CALL GL_WAIT
    CP $03
    JR Z,GL_BRK
    CP $0D
    JR Z,GL_CR
    CP $08
    JR Z,GL_BS
    CP $7F
    JR Z,GL_BS
    CP $20
    JR C,GL_LP              ; other control keys: ignore
    LD C,A
    LD A,B
    CP 255
    JR Z,GL_LP              ; buffer full: ignore
    LD A,C
    LD (HL),A
    INC HL
    INC B
    CALL PrntCore           ; echo (preserves BC, HL)
    JR GL_LP
GL_BS:
    LD A,B
    OR A
    JR Z,GL_LP
    DEC HL
    DEC B
    LD A,$08
    CALL PrntCore
    LD A,$20
    CALL PrntCore
    LD A,$08
    CALL PrntCore
    JR GL_LP
GL_CR:
    LD (HL),$0D
    INC HL
    LD (HL),$00
    CALL NL_CORE
    POP HL
    POP DE
    POP BC
    OR A                    ; CF=0
    RET
GL_BRK:
    LD (HL),$00
    POP HL
    POP DE
    POP BC
    SCF                     ; CF=1
    RET

; =====================================================================
; Clock. TIMST programs 8253 ch1 (mode 2, count 15700 ~= 1 Hz from
; the BLNK clock) clocking ch2 (mode 0, count 1); OUT2 raises INT
; through the PC2 gate once per second. The $0038 handler ticks
; TIMESEC and chains to the vector cell at $1038.
; =====================================================================
TIMST_E:                    ; $0033: DE = seconds, A: 0=AM, nonzero=PM
    LD (TIMESEC),DE         ; preserves all but AF
    OR A
    LD A,0
    JR Z,TS_1
    LD A,1
TS_1:
    LD (TIMEAP),A
    LD A,$74                ; ch1: LSB+MSB, mode 2, binary
    LD ($E007),A
    LD A,$54                ; 15700 = $3D54
    LD ($E005),A
    LD A,$3D
    LD ($E005),A
    LD A,$B0                ; ch2: LSB+MSB, mode 0, binary
    LD ($E007),A
    LD A,1
    LD ($E006),A
    XOR A
    LD ($E006),A
    LD A,$05                ; BSR set PC2: timer interrupt gate ON
    LD ($E003),A
    RET

TIMRD_E:                    ; $003B: -> DE = seconds, A = 0 AM / 1 PM
    LD DE,(TIMESEC)
    LD A,(TIMEAP)
    RET

INT38H:                     ; IM 1 handler: 1-second tick, then chain
    PUSH AF
    PUSH BC
    PUSH HL
    LD A,1                  ; reload ch2 (mode 0 restarts on write)
    LD ($E006),A
    XOR A
    LD ($E006),A
    LD HL,(TIMESEC)
    INC HL
    LD A,L
    CP $90                  ; 43200 = $A890
    JR NZ,I38_S
    LD A,H
    CP $A8
    JR NZ,I38_S
    LD HL,0                 ; half day wrapped: toggle AM/PM
    LD A,(TIMEAP)
    XOR 1
    LD (TIMEAP),A
I38_S:
    LD (TIMESEC),HL
    POP HL
    POP BC
    POP AF
    JP $1038

; =====================================================================
; Sound: 8253 ch0 beeper (894886 Hz), audible gate = SOUNDMSK (PC0).
; =====================================================================
TEMPO_E:                    ; $0041: A = tempo 1-7 (clamped)
    CP 1
    JR NC,TP_1
    LD A,1
TP_1:
    CP 8
    JR C,TP_2
    LD A,7
TP_2:
    LD (TEMPW),A
    RET

MLDSP_E:                    ; $0047: stop music / silence beeper
    LD A,$00                ; BSR reset PC0: SOUNDMSK off
    LD ($E003),A
    LD A,$36                ; ch0: mode 3
    LD ($E007),A
    LD A,$FF
    LD ($E004),A
    LD ($E004),A
    RET

BEEP_E:                     ; $003E: ~1 kHz, ~0.125 s; preserves all but AF
    PUSH BC
    PUSH DE
    PUSH HL
    LD A,$36
    LD ($E007),A
    LD A,$7F                ; 895 = $037F -> ~1000 Hz
    LD ($E004),A
    LD A,$03
    LD ($E004),A
    LD A,$01                ; BSR set PC0: sound on
    LD ($E003),A
    LD B,8                  ; 8 tempo toggles (32 Hz) = 0.125 s
    LD A,($E008)
    AND $05               ; tempo signal: KB says bit 2, the emulator implements bit 0 - poll both
    LD C,A
BE_L:
    LD A,($E008)
    AND $05               ; tempo signal: KB says bit 2, the emulator implements bit 0 - poll both
    CP C
    JR Z,BE_L
    LD C,A
    DJNZ BE_L
    LD A,$00                ; BSR reset PC0: sound off
    LD ($E003),A
    POP HL
    POP DE
    POP BC
    RET

; =====================================================================
; MUSIC ($0030): blocking MML player on the beeper.
; Supports CDEFGAB, #/+/-/R, O, <, >, L, T, length digits, '.' dotted.
; Other characters are skipped. Ends on $0D or $00. SHIFT+BREAK aborts.
; Timing unit: $E008 bit2 toggles (32 Hz). Quarter-note toggles by
; tempo 1-7 are the QTBL design values (documented in PROGRESS.md).
; =====================================================================
ParseNum:                   ; DE -> digits; -> A = value, DE advanced
    PUSH BC                 ; preserves BC, HL
    LD C,0
PN_L:
    LD A,(DE)
    SUB '0'
    JR C,PN_X
    CP 10
    JR NC,PN_X
    LD B,A
    LD A,C
    ADD A,A
    ADD A,A
    ADD A,C
    ADD A,A                 ; A = C * 10
    ADD A,B
    LD C,A
    INC DE
    JR PN_L
PN_X:
    LD A,C
    POP BC
    RET

ParseLen:                   ; optional length digits + '.' at (DE)
    LD A,(DE)
    CP '0'
    JR C,PL_DOT
    CP '9'+1
    JR NC,PL_DOT
    CALL ParseNum
    LD (MUSVAL),A
PL_DOT:
    LD A,(DE)
    CP '.'
    RET NZ
    LD A,1
    LD (MUSFLG),A
    INC DE
    RET

NoteTicks:                  ; -> A = toggle count for MUSVAL/MUSLEN
    LD A,(TEMPW)
    CP 1
    JR C,NT_T4
    CP 8
    JR C,NT_TOK
NT_T4:
    LD A,4
NT_TOK:
    DEC A
    LD HL,QTBL
    ADD A,L
    LD L,A
    JR NC,NT_1
    INC H
NT_1:
    LD A,(HL)
    LD C,A                  ; C = quarter-note ticks
    LD A,(MUSVAL)
    OR A
    JR NZ,NT_2
    LD A,(MUSLEN)
NT_2:
    OR A
    JR NZ,NT_3
    LD A,4                  ; guard: value 0 treated as 4
NT_3:
    LD B,A
    LD A,C
    ADD A,A
    ADD A,A                 ; A = quarter ticks * 4 (<= 192)
    LD C,0
NT_D:                       ; divide by B (note value)
    CP B
    JR C,NT_DD
    SUB B
    INC C
    JR NT_D
NT_DD:
    LD A,C
    OR A
    JR NZ,NT_DOT
    INC A                   ; minimum 1 tick
    LD C,A
NT_DOT:
    LD A,(MUSFLG)
    OR A
    JR Z,NT_X
    LD A,C
    SRL A                   ; dotted: + 1/2
    ADD A,C
    LD C,A
NT_X:
    LD A,C
    RET

WaitTicks:                  ; A = toggles to wait; CF=1 on BREAK
    OR A
    RET Z                   ; CF=0 (from OR)
    LD B,A
    LD A,($E008)
    AND $05               ; tempo signal: KB says bit 2, the emulator implements bit 0 - poll both
    LD C,A
WT_L:
    CALL BRKEY_E
    JR Z,WT_BRK
    LD A,($E008)
    AND $05               ; tempo signal: KB says bit 2, the emulator implements bit 0 - poll both
    CP C
    JR Z,WT_L
    LD C,A
    DJNZ WT_L
    OR A                    ; CF=0
    RET
WT_BRK:
    SCF
    RET

PlayNote:                   ; play MUSSEMI at MUSOCT; CF=1 on BREAK
    LD A,(MUSSEMI)
    LD C,A
    LD A,(MUSOCT)
    LD B,A
    LD A,C
    CP 12
    JR C,PN_NEG
    SUB 12                  ; e.g. B# -> C of next octave
    LD C,A
    INC B
PN_NEG:
    BIT 7,A
    JR Z,PN_O2
    ADD A,12                ; e.g. Cb -> B of previous octave
    LD C,A
    DEC B
PN_O2:                      ; clamp octave 1-8
    LD A,B
    CP 1
    JR NC,PN_O3
    LD B,1
PN_O3:
    CP 9
    JR C,PN_O4
    LD B,8
PN_O4:
    LD A,C
    ADD A,A                 ; semitone * 2
    LD HL,NOTEDIV
    ADD A,L
    LD L,A
    JR NC,PN_5
    INC H
PN_5:
    LD E,(HL)
    INC HL
    LD D,(HL)               ; DE = octave-4 divider
    LD A,B
    CP 4
    JR Z,PN_SET
    JR C,PN_LT
    SUB 4
    LD B,A
PN_SR:
    SRL D
    RR E
    DJNZ PN_SR
    JR PN_SET
PN_LT:
    LD A,4
    SUB B
    LD B,A
PN_SL:
    SLA E
    RL D
    DJNZ PN_SL
PN_SET:
    LD A,$36                ; ch0: mode 3
    LD ($E007),A
    LD A,E
    LD ($E004),A
    LD A,D
    LD ($E004),A
    LD A,$01                ; BSR set PC0: sound on
    LD ($E003),A
    CALL NoteTicks
    CALL WaitTicks          ; CF=1 on BREAK
    PUSH AF
    LD A,$00                ; BSR reset PC0: sound off
    LD ($E003),A
    POP AF
    RET

MUSIC_E:                    ; $0030: DE = data; preserves nothing
    LD A,4
    LD (MUSOCT),A
    LD A,4
    LD (MUSLEN),A
MU_LP:
    CALL BRKEY_E
    JP Z,MU_END
    LD A,(DE)
    INC DE
    OR A
    JP Z,MU_END
    CP $0D
    JP Z,MU_END
    CP 'R'
    JP Z,MU_REST
    CP 'O'
    JP Z,MU_OCT
    CP '<'
    JP Z,MU_UP
    CP '>'
    JP Z,MU_DN
    CP 'L'
    JP Z,MU_LEN
    CP 'T'
    JP Z,MU_TMP
    CP 'A'
    JP C,MU_LP              ; below 'A': ignore
    CP 'H'
    JP NC,MU_LP             ; 'H' and above: ignore
    SUB 'A'                 ; note A-G
    LD HL,NOTETBL7
    ADD A,L
    LD L,A
    JR NC,MN_1
    INC H
MN_1:
    LD A,(HL)
    LD (MUSSEMI),A
    XOR A
    LD (MUSVAL),A
    LD (MUSFLG),A
    LD A,(DE)               ; accidental?
    CP '#'
    JR Z,MN_SH
    CP '+'
    JR Z,MN_SH
    CP '-'
    JR Z,MN_FL
    JR MN_LEN
MN_SH:
    LD A,(MUSSEMI)
    INC A
    LD (MUSSEMI),A
    INC DE
    JR MN_LEN
MN_FL:
    LD A,(MUSSEMI)
    DEC A
    LD (MUSSEMI),A
    INC DE
MN_LEN:
    CALL ParseLen
    CALL PlayNote
    JP C,MU_END
    JP MU_LP
MU_REST:
    XOR A
    LD (MUSVAL),A
    LD (MUSFLG),A
    CALL ParseLen
    CALL NoteTicks
    CALL WaitTicks
    JP C,MU_END
    JP MU_LP
MU_OCT:
    LD A,(DE)
    SUB '0'
    JP C,MU_LP              ; not a digit: ignore the 'O'
    CP 9
    JP NC,MU_LP
    LD (MUSOCT),A
    INC DE
    JP MU_LP
MU_UP:
    LD A,(MUSOCT)
    CP 8
    JP NC,MU_LP
    INC A
    LD (MUSOCT),A
    JP MU_LP
MU_DN:
    LD A,(MUSOCT)
    CP 1
    JP Z,MU_LP
    DEC A
    LD (MUSOCT),A
    JP MU_LP
MU_LEN:
    CALL ParseNum
    OR A
    JP Z,MU_LP
    LD (MUSLEN),A
    JP MU_LP
MU_TMP:
    CALL ParseNum
    OR A
    JP Z,MU_LP
    CP 8
    JP NC,MU_LP
    LD (TEMPW),A
    JP MU_LP
MU_END:
    CALL MLDSP_E
    RET

NOTETBL7:                   ; semitone base for A,B,C,D,E,F,G
    DEFB 9, 11, 0, 2, 4, 5, 7
NOTEDIV:                    ; octave-4 dividers, 8253 clock 894886 Hz
    DEFW 3420, 3228, 3047, 2876, 2715, 2563
    DEFW 2419, 2283, 2155, 2034, 1920, 1812
QTBL:                       ; quarter-note toggles (32 Hz) by tempo 1-7
    DEFB 48, 40, 34, 28, 24, 20, 16

; =====================================================================
; CMT (cassette). Signal spec taken from the author's own emulator
; DataRecorder implementation (the "other side"):
;   '1' bit = high 1790T + low 2163T; '0' bit = high 820T + low 1119T
;   byte = start bit '1' + 8 data bits, MSB first
;   block = data + 2 checksum bytes (count of '1' data bits, BE)
;   SAVE1 stream: low 1s, 10000x'0', 40x'1', 40x'0', '1', block,
;                 '1', 256x'0', block again, '1'
;   SAVE2 stream: low 1s, 10000x'0', 20x'1', 20x'0', '1', block, '1'
;   motor: port C bit3 L->H edge toggles remote; state at bit 4;
;   EAR (read data) at bit 5; WDATA (write data) at bit 1.
; Read threshold: '1' high = ~39 poll counts, '0' high = ~18 counts
; (poll loop ~46T); threshold 26 counts (~1200T).
; =====================================================================
DelayT:                     ; BC iterations, ~26 T-states each
    DEC BC
    LD A,B
    OR C
    JR NZ,DelayT
    RET

CmtMotorOn:                 ; preserves BC
    PUSH BC
    LD A,($E002)
    BIT 4,A
    JR NZ,CM_X1             ; already on
    LD A,$06                ; BSR reset PC3 (ensure low)
    LD ($E003),A
    LD BC,300
    CALL DelayT
    LD A,$07                ; BSR set PC3: rising edge toggles remote
    LD ($E003),A
CM_X1:
    POP BC
    RET

CmtMotorOff:                ; preserves BC
    PUSH BC
    LD A,($E002)
    BIT 4,A
    JR Z,CM_X2              ; already off
    LD A,$06
    LD ($E003),A
    LD BC,300
    CALL DelayT
    LD A,$07                ; rising edge toggles remote off
    LD ($E003),A
    LD A,$06                ; leave PC3 low
    LD ($E003),A
CM_X2:
    POP BC
    RET

CmtAbort:                   ; BREAK during CMT: restore entry stack
    LD SP,(CMTSP)
    CALL CmtMotorOff
    SCF
    LD A,1                  ; CF=1, A=1 (not the checksum-error code 2)
    RET

; ---- read side ----
BrkQuick:                   ; -> ZF=1 if SHIFT+BREAK; preserves all
    PUSH BC                 ; but AF. Reads only the two modifier
    LD A,8                  ; columns (a full ScanAll takes ~5000 T,
    LD ($E000),A            ; far too slow for the CMT wait loop).
    LD B,6
BQ_D1:
    DJNZ BQ_D1
    LD A,($E001)
    AND $01
    JR NZ,BQ_NO             ; SHIFT not pressed
    LD A,9
    LD ($E000),A
    LD B,6
BQ_D2:
    DJNZ BQ_D2
    LD A,($E001)
    AND $80                 ; ZF=1 iff BREAK pressed (active low)
    POP BC
    RET
BQ_NO:
    OR 1                    ; ZF=0
    POP BC
    RET

RdBit:                      ; -> CF = bit; preserves BC, DE, HL
    PUSH BC
    PUSH DE
    PUSH HL
    LD E,0                  ; wait-poll counter (BREAK check every 128)
RB_W:                       ; wait for EAR high (BREAK aborts)
    LD A,($E002)
    BIT 5,A
    JR NZ,RB_M
    INC E
    LD A,E
    AND $7F                 ; a 32-poll interval let the BREAK check land
    JR NZ,RB_W              ; inside too many pulse windows and shave the
    CALL BrkQuick           ; measured width of '1' bits below threshold
    JR Z,RB_ABT
    JR RB_W
RB_ABT:
    JP CmtAbort             ; saved SP discards this frame
RB_M:                       ; measure high-pulse width in DE
    LD DE,0
RB_C:
    LD A,($E002)
    BIT 5,A
    JR Z,RB_D
    INC DE
    JR RB_C
RB_D:
    LD A,E
    CP 22                   ; threshold: '0' measures 13-19, '1' 27-39
    CCF                     ; CF = (count >= 22) = bit '1'
    POP HL
    POP DE
    POP BC
    RET

RdByte:                     ; -> A = byte; self-syncs on start bit
    PUSH BC                 ; preserves BC, HL
RB_S:
    CALL RdBit
    JR NC,RB_S              ; skip '0' bits until a '1' start bit
    LD B,8
    LD C,0
RB_B:
    CALL RdBit
    JR NC,RB_Z              ; '0' bit: CF=0 shifts in via RL below
    LD A,(CMTCNT)           ; '1' bit: count it while enabled
    OR A
    JR Z,RB_O
    PUSH HL
    LD HL,(CMTSUM)
    INC HL
    LD (CMTSUM),HL
    POP HL
RB_O:
    SCF
    RL C                    ; shift the '1' in (RL's own CF output is
    JR RB_N                 ; the bit shifted OUT of C - never test it)
RB_Z:
    RL C                    ; CF=0: shift a '0' in
RB_N:
    DJNZ RB_B
    LD A,C
    POP BC
    RET

RdSync:                     ; preamble sync: a run of >= 8 '1' bits,
    PUSH BC                 ; then a '0', then skip '0's to the final '1'.
                            ; BC is preserved: callers set up HL/BC for
                            ; RdBlock BEFORE calling RdSync, and an early
                            ; version that clobbered B (the ones counter)
                            ; made RdBlock read thousands of bytes.
    LD B,0
RS_A:
    CALL RdBit
    JR NC,RS_A0             ; '0' before 8 ones: restart the count
    INC B
    LD A,B
    CP 8
    JR NZ,RS_A
    JR RS_W
RS_A0:
    LD B,0
    JR RS_A
RS_W:                       ; ones run found: wait for its end ('0')
    CALL RdBit
    JR C,RS_W
RS_B:                       ; skip '0's, consume the preamble-final '1'
    CALL RdBit
    JR NC,RS_B
    POP BC
    RET

RdBlock:                    ; HL=dest, BC=len -> CF=1 on checksum error
    XOR A
    LD (CMTSUM),A
    LD (CMTSUM+1),A
    LD A,1
    LD (CMTCNT),A
    LD A,B
    OR C
    JR Z,RD_CK
RD_L:
    CALL RdByte
    LD (HL),A
    INC HL
    DEC BC
    LD A,B
    OR C
    JR NZ,RD_L
RD_CK:
    XOR A
    LD (CMTCNT),A
    CALL RdByte
    LD (CKTMP),A
    CALL RdByte
    LD C,A
    LD A,(CMTSUM+1)
    LD B,A
    LD A,(CKTMP)
    CP B
    JR NZ,RD_ERR
    LD A,(CMTSUM)
    CP C
    JR NZ,RD_ERR
    RET                     ; CF=0 (final CP was equal)
RD_ERR:
    SCF
    RET

RdBlockV:                   ; verify variant of RdBlock
    XOR A
    LD (CMTSUM),A
    LD (CMTSUM+1),A
    LD (VRFERR),A
    LD A,1
    LD (CMTCNT),A
    LD A,B
    OR C
    JR Z,RDV_CK
RDV_L:
    CALL RdByte
    CP (HL)
    JR Z,RDV_O
    LD A,1
    LD (VRFERR),A
RDV_O:
    INC HL
    DEC BC
    LD A,B
    OR C
    JR NZ,RDV_L
RDV_CK:
    XOR A
    LD (CMTCNT),A
    CALL RdByte
    LD (CKTMP),A
    CALL RdByte
    LD C,A
    LD A,(CMTSUM+1)
    LD B,A
    LD A,(CKTMP)
    CP B
    JR NZ,RD_ERR
    LD A,(CMTSUM)
    CP C
    JR NZ,RD_ERR
    LD A,(VRFERR)
    OR A
    JR NZ,RD_ERR
    RET

LOAD1_E:                    ; $0027: HL=dest, BC=size (info block)
    LD (CMTSP),SP
    LD (LDTMP),HL
    LD (LDTMP+2),BC
    CALL CmtMotorOn
    CALL RdSync
    CALL RdBlock
    JR NC,L1_DISC
    LD HL,(LDTMP)           ; first copy bad: the second copy is the data
    LD BC,(LDTMP+2)
L1_R:
    CALL RdBit
    JR C,L1_R               ; skip '1' bits (copy 1 trailing bit)
    CALL RdBlock            ; NO preamble precedes copy 2 in this format:
    JR NC,CM_OK             ; RdByte's start hunt crosses the zero gap
    CALL CmtMotorOff
    SCF
    LD A,2                  ; checksum error
    RET
L1_DISC:                    ; copy 1 good: read and discard copy 2 so the
    LD BC,(LDTMP+2)         ; tape ends up positioned before the data
    LD HL,$C100             ; part (this is what makes a following
L1_D:                       ; LOAD2 work). Scratch buffer at $C100.
    CALL RdBit
    JR C,L1_D               ; skip '1' bits (copy 1 trailing bit); copy 2
    CALL RdBlock            ; has no preamble - RdByte self-syncs to it
    JR CM_OK
CM_OK:
    CALL CmtMotorOff
    XOR A                   ; CF=0, A=0
    RET

LOAD2_E:                    ; $002A: HL=dest, BC=size (data block)
    LD (CMTSP),SP
    CALL CmtMotorOn
    CALL RdSync
    CALL RdBlock
    JR NC,CM_OK
    CALL CmtMotorOff
    SCF
    LD A,2
    RET

VRFY_E:                     ; $002D: compare tape data against (HL)
    LD (CMTSP),SP
    CALL CmtMotorOn
    CALL RdSync
    CALL RdBlockV
    JR NC,CM_OK
    CALL CmtMotorOff
    SCF
    LD A,2
    RET

; ---- write side ----
WrBit:                      ; CF = bit; preserves BC, DE, HL
    PUSH BC
    JR C,WB_1
    LD A,$03                ; BSR set PC1: WDATA high ('0': ~820T)
    LD ($E003),A
    LD BC,28
    CALL DelayT
    LD A,$02                ; BSR reset PC1: WDATA low (~1119T)
    LD ($E003),A
    LD BC,40
    CALL DelayT
    POP BC
    RET
WB_1:                       ; '1': high ~1790T, low ~2163T
    LD A,$03
    LD ($E003),A
    LD BC,66
    CALL DelayT
    LD A,$02
    LD ($E003),A
    LD BC,80
    CALL DelayT
    POP BC
    RET

WrByte:                     ; A = byte; start bit + 8 bits MSB first
    PUSH BC
    PUSH DE
    LD C,A
    LD A,(CMTCNT)           ; add popcount(byte) to CMTSUM if enabled
    OR A
    JR Z,WBY_1
    LD B,8
    LD D,0
    LD E,C
WBY_P:
    LD A,E
    AND 1
    ADD A,D
    LD D,A
    SRL E
    DJNZ WBY_P
    LD A,D
    PUSH HL
    LD HL,(CMTSUM)
    ADD A,L
    LD L,A
    JR NC,WBY_2
    INC H
WBY_2:
    LD (CMTSUM),HL
    POP HL
WBY_1:
    SCF
    CALL WrBit              ; start bit '1'
    LD B,8
WBY_L:
    SLA C
    CALL WrBit              ; CF from SLA is the data bit
    DJNZ WBY_L
    POP DE
    POP BC
    RET

WrBlock:                    ; HL=src, BC=len; data + checksum appended
    XOR A
    LD (CMTSUM),A
    LD (CMTSUM+1),A
    LD A,1
    LD (CMTCNT),A
WBK_L:
    LD A,B
    OR C
    JR Z,WBK_C
    LD A,(HL)
    INC HL
    DEC BC
    PUSH BC
    PUSH HL
    CALL WrByte
    POP HL
    POP BC
    JR WBK_L
WBK_C:
    XOR A
    LD (CMTCNT),A
    LD A,(CMTSUM+1)
    CALL WrByte
    LD A,(CMTSUM)
    CALL WrByte
    RET

WrZeros:                    ; HL = count of '0' bits (BREAK aborts)
    LD A,H
    OR L
    RET Z
    OR A
    CALL WrBit
    DEC HL
    LD A,L                  ; BREAK check every 16 bits (a full key
    AND $0F                 ; scan per bit would stretch the stream)
    JR NZ,WrZeros
    CALL BRKEY_E
    JP Z,CmtAbort
    JR WrZeros

WrOnes:                     ; HL = count of '1' bits (BREAK aborts)
    LD A,H
    OR L
    RET Z
    SCF
    CALL WrBit
    DEC HL
    LD A,L
    AND $0F
    JR NZ,WrOnes
    CALL BRKEY_E
    JP Z,CmtAbort
    JR WrOnes

IdleLow:                    ; ~1 s with WDATA low (leader silence)
    PUSH BC
    LD B,22
IL_L:
    PUSH BC
    LD BC,6500
    CALL DelayT
    POP BC
    DJNZ IL_L
    POP BC
    RET

SAVE1_E:                    ; $0021: HL=info block, BC=128
    LD (CMTSP),SP
    PUSH HL
    PUSH BC
    CALL CmtMotorOn
    CALL IdleLow
    LD HL,10000
    CALL WrZeros
    LD HL,40
    CALL WrOnes
    LD HL,40
    CALL WrZeros
    SCF
    CALL WrBit
    POP BC
    POP HL
    PUSH HL
    PUSH BC
    CALL WrBlock            ; first copy
    SCF
    CALL WrBit
    LD HL,256
    CALL WrZeros
    POP BC
    POP HL
    CALL WrBlock            ; second copy
    SCF
    CALL WrBit
    CALL CmtMotorOff
    OR A                    ; CF=0
    RET

SAVE2_E:                    ; $0024: HL=data, BC=size
    LD (CMTSP),SP
    PUSH HL
    PUSH BC
    CALL CmtMotorOn
    CALL IdleLow
    LD HL,10000
    CALL WrZeros
    LD HL,20
    CALL WrOnes
    LD HL,20
    CALL WrZeros
    SCF
    CALL WrBit
    POP BC
    POP HL
    CALL WrBlock
    SCF
    CALL WrBit
    CALL CmtMotorOff
    OR A
    RET

; =====================================================================
; Bank-aware byte access. The I/O area and VRAM are only visible
; while the high bank is mapped (MonitorHigh). For addresses
; >= $D000 the high area is switched to RAM ($E1), accessed, then
; switched back to the normal VRAM/I/O mapping ($E3). Intended for
; RAM-resident callers (e.g. BASIC); the bank state is not readable,
; so the restore target is fixed to $E3 (documented design decision).
; =====================================================================
LDAHL_E:                    ; $00E8: A <- (HL); preserves all but AF
    LD A,H
    CP $D0
    JR C,LA_LO
    OUT ($E1),A             ; high area -> RAM (data byte ignored)
    LD A,(HL)
    OUT ($E3),A             ; restore VRAM/I/O mapping (A preserved)
    RET
LA_LO:
    LD A,(HL)
    RET

LDHLA_E:                    ; $00EE: (HL) <- A; preserves all registers
    PUSH AF
    LD A,H
    CP $D0
    POP AF
    JR C,LH_LO
    OUT ($E1),A
    LD (HL),A
    OUT ($E3),A
    RET
LH_LO:
    LD (HL),A
    RET

; =====================================================================
; CHKACC ($011B): A is compared against an inline table after CALL:
;   CALL CHKACC / DEFB n, v1..vn / (execution continues here)
; ZF=1 on match. All registers preserved except flags. The return
; address is advanced past the table either way. The final flags are
; produced by popping a crafted F byte (only ZF is contractual).
; =====================================================================
CHKACC_I:
    LD (CHKTMP),A
    EX (SP),HL              ; HL = return addr; (SP) = caller HL
    PUSH BC
    PUSH DE
    PUSH HL                 ; save return addr copy
    XOR A
    LD (FRES),A             ; default: no match (F = $00)
    LD C,(HL)               ; count
    INC HL                  ; HL -> values
    LD B,C
CK_L:
    LD A,B
    OR A
    JR Z,CK_FIN
    LD A,(CHKTMP)
    CP (HL)
    JR Z,CK_M
    INC HL
    DEC B
    JR CK_L
CK_M:
    LD A,$40                ; ZF bit set
    LD (FRES),A
CK_FIN:
    POP HL                  ; return addr (points at count)
    INC HL                  ; past count
    LD A,C
    ADD A,L
    LD L,A
    JR NC,CK_R
    INC H                   ; HL = address after the table
CK_R:
    POP DE
    POP BC
    EX (SP),HL              ; (SP) = new return addr; HL restored
    PUSH HL
    LD A,(CHKTMP)
    PUSH AF
    LD HL,0
    ADD HL,SP
    LD A,(FRES)
    LD (HL),A               ; craft the F byte of the pushed AF
    POP AF                  ; A restored, F = crafted
    POP HL
    RET

; =====================================================================
; TEST1 ($0164): HL = string pointer; keyword inline after CALL,
; terminated by a byte with bit 7 set (that byte's low 7 bits are
; the last keyword character). Leading spaces in the string are
; skipped. Match: ZF=1, HL advanced past the matched text.
; No match: ZF=0, HL restored to its entry value. The return
; address skips the keyword either way. (Convention documented in
; PROGRESS.md; KB does not specify the terminator.)
; =====================================================================
TEST1_I:
    LD (T1PTR),HL
    PUSH BC
    PUSH DE
    XOR A
    LD (FRES),A
T1_S:                       ; skip leading spaces
    LD A,(HL)
    CP ' '
    JR NZ,T1_B
    INC HL
    JR T1_S
T1_B:
    LD (LDTMP),HL           ; current string pointer
    LD HL,4                 ; return addr sits at SP+4
    ADD HL,SP
    LD E,(HL)
    INC HL
    LD D,(HL)               ; DE = keyword start
    LD HL,(LDTMP)
T1_L:
    LD A,(DE)
    LD C,A
    AND $7F
    CP (HL)
    JR NZ,T1_NG
    INC HL
    INC DE
    LD A,C
    AND $80
    JR Z,T1_L
    LD A,$40                ; match
    LD (FRES),A
    JR T1_END
T1_NG:
    LD HL,(T1PTR)           ; restore entry pointer
T1_SK:                      ; advance DE past the keyword
    LD A,(DE)
    INC DE
    AND $80
    JR Z,T1_SK
T1_END:
    LD (LDTMP),HL           ; save resulting string pointer
    LD HL,4
    ADD HL,SP
    LD (HL),E               ; return addr := after keyword
    INC HL
    LD (HL),D
    LD HL,(LDTMP)
    POP DE
    POP BC
    PUSH HL
    PUSH AF
    LD HL,0
    ADD HL,SP
    LD A,(FRES)
    LD (HL),A
    POP AF
    POP HL
    RET

HLFTCH_I:                   ; $015E target: skip spaces, fetch char
HF_L:
    LD A,(HL)
    CP ' '
    JR NZ,HF_1
    INC HL
    JR HF_L
HF_1:
    INC HL                  ; HL advances past the fetched char
    RET

LDDEHL_I:                   ; $0143 target: DE <- (HL)16, HL <- (DE)16
    LD E,(HL)
    INC HL
    LD D,(HL)
    LD A,(DE)
    LD L,A
    INC DE
    LD A,(DE)
    LD H,A
    DEC DE
    RET

LDHLE_I:                    ; $014A target: HL <- (DE)16, DE preserved
    LD A,(DE)
    LD L,A
    INC DE
    LD A,(DE)
    LD H,A
    DEC DE
    RET

; =====================================================================
; Fallback mini-monitor, used only when no EXT.ROM is present
; (cannot happen in the emulator, where EXT is always loaded;
; kept for real-hardware completeness). Commands: J xxxx = jump.
; =====================================================================
IPLMOM:
    CALL ClsScr
    LD DE,IPLBAN
    CALL MSG_E
    CALL CR1_E
    LD DE,IPLBAN2
    CALL MSG_E
    CALL CR1_E
    LD DE,IPLBAN3
    CALL MSG_E
    CALL CR1_E
IM_L:
    LD DE,IPLPMT
    CALL MSG_E
    LD DE,KEYBUF
    CALL GETL_E
    JR C,IM_L
    LD HL,KEYBUF
    CALL HLFTCH_I
    CP 'J'
    JR NZ,IM_L
    EX DE,HL                ; DE = text pointer
    LD HL,0                 ; HL = jump address value
    LD B,4
IM_H:
    LD A,(DE)
    INC DE
    SUB '0'
    JR C,IM_L
    CP 10
    JR C,IM_D
    SUB 7                   ; 'A'-'F' -> 10-15
    CP 16
    JR NC,IM_L
IM_D:
    PUSH AF
    ADD HL,HL
    ADD HL,HL
    ADD HL,HL
    ADD HL,HL
    POP AF
    ADD A,L
    LD L,A
    JR NC,IM_N
    INC H
IM_N:
    DJNZ IM_H
    JP (HL)
IPLBAN:
    DEFB "** MZ-1500 IPL MONITOR **", $0D
IPLBAN2:
    DEFB "NO EXT ROM - MINIMAL MODE", $0D
IPLBAN3:
    DEFB "J XXXX : JUMP", $0D
IPLPMT:
    DEFB "> ", $00

    DS $1000 - $, $FF       ; pad to exactly 4096 bytes
    ASSERT $ == $1000
