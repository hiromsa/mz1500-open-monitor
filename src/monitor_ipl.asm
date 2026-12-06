; =====================================================================
; MZ-1500 OPEN MONITOR - IPL.ROM (1Z-009B equivalent, $0000-$0FFF)
; Clean-room implementation including the cold-start hardware
; initialisation contract (see COLD). Specs: knowledge base 02
; section 3/6, black-box measurements of the genuine IPL's
; observable hardware state, and the author's own emulator
; implementation treated as the "other side" specification.
; No original source code was consulted.
; =====================================================================

; ---- work area (KB 02 section 6) ----
IBUFE   EQU $10F0       ; monitor work top (also stack top)
PCURX   EQU $1171       ; cursor X (0-39, genuine 1Z-009B contract)
PCURY   EQU $1172       ; cursor Y (0-24)
CURSAV  EQU $1182       ; attr saved while cursor is shown
CURON   EQU $1183       ; cursor currently displayed flag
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
    JP MSG_E            ; $0018 RST 18H (in ROM mode: 1Z-009B prints DE string, no skip)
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

; ---- CMT helpers relocated into $005B-$00E7 gap (141B free) ----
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
    LD A,1                  ; CF=1, A=1 (not checksum-error code 2)
    RET

BrkQuick:                   ; -> ZF=1 if SHIFT+BREAK; preserves all except AF
    PUSH BC
    LD A,8
    LD ($E000),A
    LD B,6
BQ_D1:
    DJNZ BQ_D1
    LD A,($E001)
    AND $01
    JR NZ,BQ_NO
    LD A,9
    LD ($E000),A
    LD B,6
BQ_D2:
    DJNZ BQ_D2
    LD A,($E001)
    AND $80
    POP BC
    RET
BQ_NO:
    OR 1
    POP BC
    RET

; ---- SAVE2 + CmtWrEnd relocated into remaining $00C4-$00E7 gap (24B <= 36B) ----
CmtWrEnd:
    SCF
    CALL WrBit
    CALL CmtMotorOff
    OR A                    ; CF=0
    RET

SAVE2_E:                    ; $0024: HL=data, BC=size
    LD (CMTSP),SP
    PUSH HL
    PUSH BC
    LD A,20
    CALL CmtWrPre
    POP BC
    POP HL
    CALL WrBlock
    JR CmtWrEnd

    DS $00E8 - $, $FF
    JP LDAHL_E          ; $00E8 LDAHL
    DS $00EE - $, $FF
    JP LDHLA_E          ; $00EE LDHLA
; ---- GETKY_E ($001B) placed in $00F1-$0107 gap (18B <= 23B) ----
GETKY_E:                    ; $001B: preserves all but AF
    PUSH BC
    PUSH DE
    PUSH HL
    CALL GETKY_CORE
    PUSH AF
    LD BC,580               ; ~18,000 T-states (incl. ROM wait) matching 1Z-009B (~28,900 T total)
    CALL DelayT
    POP AF
    POP HL
    POP DE
    POP BC
    RET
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
    ; ---- Cold-start hardware initialisation contract ----
    ; Observable hardware state the genuine IPL establishes before it
    ; hands over to the second monitor, from black-box measurement
    ; only (no genuine code was read). Leaving the 8253 unprogrammed,
    ; port C at power-on residue and the ch0 gate ON (reset default)
    ; prevents genuine 5Z001 BASIC from reaching READY.
    ; This contract establishes the expected initial hardware state:
    ;   8255 control $8A, port A $F8, port C $08 -> $0C -> $0D
    ;   8253 ch1 mode 2 count 15700 (BLNK -> ~1 Hz)
    ;   8253 ch2 mode 0 count 43200 (24-hour clock terminal count)
    ;   8253 ch0 mode 3 count 1016 (~880 Hz), two startup beeps,
    ;   then control $36 / count $0000, gate OFF at handover.
    LD A,$8A
    LD ($E003),A            ; 8255: A out / B in / C-up in / C-lo out
    LD A,$F8
    LD ($E000),A            ; port A: key-scan strobe idle value
    LD HL,$E002
    LD (HL),$08             ; port C: M-ON=1
    LD (HL),$0C             ; + INTMSK=1
    LD (HL),$0D             ; + SOUNDMSK=1 (final port C value $0D)
    LD A,$74
    LD ($E007),A            ; 8253 ch1: mode 2
    LD HL,$E005
    LD (HL),$54             ; count $3D54 = 15700
    LD (HL),$3D
    LD A,$B0
    LD ($E007),A            ; 8253 ch2: mode 0
    INC HL                  ; HL = $E006
    LD (HL),$C0             ; count $A8C0 = 43200
    LD (HL),$A8
    LD A,$36
    LD ($E007),A            ; 8253 ch0: mode 3
    LD HL,$E004
    LD (HL),$F8             ; count $03F8 = 1016 (~880 Hz)
    LD (HL),$03
    LD A,$01
    LD ($E008),A            ; GATE0 on: beep 1
    LD BC,$4600
    CALL DelayT             ; ~0.13 s
    XOR A
    LD ($E008),A            ; GATE0 off (OUT0 held high = silence)
    LD BC,$2400
    CALL DelayT             ; gap ~0.07 s
    LD A,$01
    LD ($E008),A            ; GATE0 on: beep 2
    LD BC,$4600
    CALL DelayT             ; ~0.13 s
    XOR A
    LD ($E008),A            ; GATE0 off at handover (contract)
    LD A,$36
    LD ($E007),A            ; ch0 cleanup: control $36, count $0000
    LD (HL),0               ; HL = $E004
    LD (HL),0
    LD A,($E800)            ; EXT.ROM presence signature (first byte $00)
    OR A
    JP Z,$E800              ; hand control to EXT START0
    JP IPLMOM               ; no EXT: minimal fallback monitor
IRET:
    EI
    RETI

; =====================================================================
; Display core. Text VRAM $D000, attribute VRAM $D800, 40x25.
; Attribute: bits 0-2 bg, bits 4-6 fg, bit 7 = char code bit 11.
; Normal attribute $71 (white on blue). Cursor = fg/bg swap, blinked
; by the 556OUT signal (port C bit 6).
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

ClsScr:                     ; clear screen, cursor home; preserves all
    PUSH AF
    PUSH BC
    PUSH DE
    PUSH HL
    CALL HideCur
    LD HL,$D000
    LD BC,999
    XOR A
    CALL FillSpan
    LD HL,$D800
    LD BC,999
    LD A,$71
    CALL FillSpan
    XOR A
    LD (PCURX),A
    LD (PCURY),A
    POP HL
    POP DE
    POP BC
    POP AF
    RET

FillSpan:                   ; fill BC+1 bytes at HL with A
    LD (HL),A
    LD D,H
    LD E,L
    INC DE
    LDIR
    RET

; ---- SAVE1 relocated into $0285-$02AD gap (38B <= 41B) ----
SAVE1_E:                    ; $0021: HL=info block, BC=128
    LD (CMTSP),SP
    PUSH HL
    PUSH BC
    LD A,40
    CALL CmtWrPre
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
    JP CmtWrEnd

; ---- 5Z001 BASIC internal sound contracts ($02AE / $02BE) ----
    DS $02AE - $, $FF
    ASSERT $ == $02AE
SND_ON:                     ; $02AE: HL=ch0 divider -> load ch0, gate ON
    JP SND_ON_I             ; out: HL=$E004, A=1; preserves BC, DE

CurBlink:                   ; call from wait loops; preserves all registers
    LD A,($E002)
    BIT 6,A
    JP NZ,ShowCur
    JP HideCur

    DS $02BE - $, $FF
    ASSERT $ == $02BE
SND_OFF:                    ; $02BE: ch0 mode 3, gate OFF
    LD A,$36                ; out: A=0, ZF=1; preserves BC, DE, HL
    LD ($E007),A
    XOR A
    LD ($E008),A
    RET

SND_ON_I:
    LD A,L
    LD ($E004),A
    LD A,H
    LD ($E004),A
    LD HL,$E004
    LD A,$01
    LD ($E008),A
    RET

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
    LD BC,39
    XOR A
    CALL FillSpan
    LD HL,$D828
    LD DE,$D800
    LD BC,960
    LDIR
    LD HL,$DBC0
    LD BC,39
    LD A,$71
    CALL FillSpan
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
    JR Z,PC_CR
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
    LD C,A
    CALL PRNT_C
    JR PC_X
PC_CR:
    LD A,$CD
    JR PC_CTRL
PC_CLS:
    LD A,$C6
    JR PC_CTRL
PC_HOME:
    LD A,$C5
    JR PC_CTRL
PC_BS:
    LD A,$C4
PC_CTRL:
    CALL CTRL_D
    JR PC_X
PC_LF:
    CALL LF_CORE
    JR PC_X
PC_DEL:
    LD A,$C7
    JR PC_CTRL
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
    ADD A,A
    ADD A,A
    ADD A,A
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

GETKY_CORE:                 ; -> A = key code or 0 (ZF=1/CF=0 on none); preserves all but AF
    PUSH HL
    CALL ScanAll
    CP 71                   ; col 8 row 7 = BS ($08)
    JR NZ,GK_NBS
    LD A,$08
    JR GK_RET
GK_NBS:
    CP 5                    ; col 0 row 5 = '=' ($3D)
    JR NZ,GK_NEQ
    LD A,'='
    JR GK_RET
GK_NEQ:
    CP 64                   ; col 8 (other) / col 9 / $FF -> 0
    JR NC,GK_NO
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
GK_RET:
    OR A                    ; Z=1 when A=0, Z=0 & C=0 when key pressed
    POP HL
    RET
GK_NO:
    XOR A
    POP HL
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
    DEFB '/', $5C, $14, $13, $11, $12, $60, $61 ; col 7 (cursors L/R/D/U, DEL/INS)
SHFTBL:
    DEFB $0D, '*', '+', 0, 0, 0, 0, 0
    DEFB 0, 0, 0, '}', '{', '`', 'z', 'y'
    DEFB 'x', 'w', 'v', 'u', 't', 's', 'r', 'q'
    DEFB 'p', 'o', 'n', 'm', 'l', 'k', 'j', 'i'
    DEFB 'h', 'g', 'f', 'e', 'd', 'c', 'b', 'a'
    DEFB '(', '&', $27, '%', '$', '#', '"', '!'
    DEFB '>', '<', ')', 0, ' ', '=', '~', '|'
    DEFB '?', '_', $14, $13, $11, $12, $15, $16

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
    JP GW_POST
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
; tempo 1-7 are defined in QTBL.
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
; CMT (cassette): read/write routines (motor/abort helpers at $005B)
; =====================================================================
;   '1' bit = high 1790T + low 2163T; '0' bit = high 820T + low 1119T
;   byte = start bit '1' + 8 data bits, MSB first
;   block = data + 2 checksum bytes (count of '1' data bits, BE)
;   SAVE1 stream: low 1s, 10000x'0', 40x'1', 40x'0', '1', block,
;                 '1', 256x'0', block again, '1'
;   SAVE2 stream: low 1s, 10000x'0', 20x'1', 20x'0', '1', block, '1'
;   motor: port C bit3 L->H edge toggles remote; state at bit 4;
;   EAR (read data) at bit 5; WDATA (write data) at bit 1.
;   Read threshold: '1' high = ~39 poll counts, '0' high = ~18 counts
;   (poll loop ~46T); threshold 26 counts (~1200T).
; =====================================================================

; ---- $08E8-$0945 gap: Fallback mini-monitor IPLMOM (90B <= 94B) ----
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
    ADD HL,HL
    ADD HL,HL
    ADD HL,HL
    ADD HL,HL
    ADD A,L
    LD L,A
    JR NC,IM_N
    INC H
IM_N:
    DJNZ IM_H
    JP (HL)

; ---- read side ----
    DS $0946 - $, $FF
    ASSERT $ == $0946
PRNT_C:                     ; $0946: C = MZ-ASCII char -> convert & print/ctrl; preserves B,DE,HL; out C=disp
    PUSH DE
    PUSH HL
    CALL HideCur
    LD A,C
    CALL ADCN_I
    LD C,A                  ; C = display code (contract)
    CP $C0
    JR C,PRC_OUT
    CP $D0
    JR C,PRC_CTRL
    CP $F0
    JR NC,PRC_X             ; $F0..$FF (CR/BREAK/KANA flags etc.)
PRC_OUT:
    CALL PutDisp
PRC_X:
    POP HL
    POP DE
    RET
PRC_CTRL:
    CALL CTRL_D
    JR PRC_X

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
    LD E,0
    JR WrBits
WrOnes:                     ; HL = count of '1' bits (BREAK aborts)
    LD E,1
WrBits:
    LD A,H
    OR L
    RET Z
    LD A,E
    RRA
    CALL WrBit
    DEC HL
    LD A,L                  ; BREAK check every 16 bits (a full key
    AND $0F                 ; scan per bit would stretch the stream)
    JR NZ,WrBits
    CALL BRKEY_E
    JP Z,CmtAbort
    JR WrBits

; ---- $0B87-$0BB8 gap: IdleLow + CmtWrPre (39B <= 50B) ----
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

CmtWrPre:                   ; A = sync pulse count (40 or 20)
    PUSH AF
    CALL CmtMotorOn
    CALL IdleLow
    LD HL,10000
    CALL WrZeros
    POP AF
    LD L,A
    LD H,0
    PUSH HL
    CALL WrOnes
    POP HL
    CALL WrZeros
    SCF
    JP WrBit

; ---- 5Z001 BASIC internal character conversion contracts ($0BB9 / $0BCE) ----
    DS $0BB9 - $, $FF
    ASSERT $ == $0BB9
ADCN:                       ; $0BB9: MZ-ASCII (A) -> Display code (A)
    JP ADCN_I               ; preserves BC, DE, HL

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

    DS $0BCE - $, $FF
    ASSERT $ == $0BCE
DACN:                       ; $0BCE: Display code (A) -> MZ-ASCII (A)
    JP DACN_I               ; preserves BC, DE, HL

; Bank-aware byte access ($00E8 / $00EE), packed before $0BF2.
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

; ---- 5Z001 BASIC keyboard matrix display-code tables ($0BF2-$0D20) ----
; Black-box measured across Normal / Shift / Graph / Kana modes.
    DS $0BF2 - $, $FF
    ASSERT $ == $0BF2
KTBL_NORM:                  ; $0BF2-$0C21: col 1..6 (row 7 down to row 0)
    DEFB $19,$1A,$55,$68,$69,$00,$00,$00 ; col 1: Y Z @ [ ] - - -
    DEFB $11,$12,$13,$14,$15,$16,$17,$18 ; col 2: Q R S T U V W X
    DEFB $09,$0A,$0B,$0C,$0D,$0E,$0F,$10 ; col 3: I J K L M N O P
    DEFB $01,$02,$03,$04,$05,$06,$07,$08 ; col 4: A B C D E F G H
    DEFB $21,$22,$23,$24,$25,$26,$27,$28 ; col 5: 1 2 3 4 5 6 7 8
    DEFB $6B,$6A,$2A,$00,$20,$29,$2F,$2E ; col 6: * + - SP 0 9 , .

    ASSERT $ == $0C22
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
DelayT:                     ; BC iterations, ~26 T-states each (6B exact fit)
    DEC BC
    LD A,B
    OR C
    JR NZ,DelayT
    RET

    ASSERT $ == $0C32
KTBL_SHFT:                  ; $0C32-$0C61: shifted col 1..6
    DEFB $19,$1A,$55,$50,$80,$00,$00,$00
    DEFB $11,$12,$13,$14,$15,$16,$17,$18
    DEFB $09,$0A,$0B,$0C,$0D,$0E,$0F,$10
    DEFB $01,$02,$03,$04,$05,$06,$07,$08
    DEFB $61,$62,$63,$64,$65,$66,$67,$52
    DEFB $59,$DE,$DD,$00,$60,$54,$51,$57

    ASSERT $ == $0C62
ADCN_I:
    PUSH HL
    LD HL,ADCN_TBL
TBL_LK:
    ADD A,L
    LD L,A
    JR NC,TBL_RD
    INC H
TBL_RD:
    LD A,(HL)
    POP HL
    RET

    DS $0C72 - $, $FF
    ASSERT $ == $0C72
KTBL_GRPH:                  ; $0C72-$0CA1: GRAPH mode col 1..6
    DEFB $3D,$5A,$6D,$36,$4A,$00,$00,$00
    DEFB $72,$33,$5D,$71,$70,$46,$73,$53
    DEFB $3C,$1E,$5E,$78,$56,$43,$77,$76
    DEFB $5C,$41,$44,$1C,$32,$1D,$1F,$5F
    DEFB $D0,$D1,$D2,$D3,$D4,$D5,$D6,$D7
    DEFB $DC,$DB,$DA,$00,$D9,$D8,$42,$4D

    ASSERT $ == $0CA2
CHKACC_I:                   ; $011B target
    LD (CHKTMP),A
    EX (SP),HL
    PUSH BC
    PUSH DE
    PUSH HL
    XOR A
    LD (FRES),A
    LD C,(HL)
    INC HL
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
    LD A,$40
    LD (FRES),A
CK_FIN:
    POP HL
    INC HL
    LD A,C
    ADD A,L
    LD L,A
    JR NC,CK_R
    INC H
CK_R:
    POP DE
    POP BC
    EX (SP),HL
    PUSH HL
    LD A,(CHKTMP)
    PUSH AF
    LD HL,0
    ADD HL,SP
    LD A,(FRES)
    LD (HL),A
    POP AF
    POP HL
    RET

LDHLE_I:                    ; $014A target: HL <- (DE)16, DE preserved
    LD A,(DE)
    LD L,A
    INC DE
    LD A,(DE)
    LD H,A
    DEC DE
    RET

    DS $0CF1 - $, $FF
    ASSERT $ == $0CF1
KTBL_KANA:                  ; $0CF1-$0D20: KANA mode col 1..6 (offset $FF)
    DEFB $86,$91,$A0,$B4,$B8,$00,$00,$00
    DEFB $94,$9C,$84,$82,$96,$97,$87,$81
    DEFB $A2,$8E,$B0,$AD,$8C,$8F,$AB,$AA
    DEFB $98,$93,$9A,$92,$88,$90,$83,$8A
    DEFB $A3,$85,$A4,$A5,$A6,$95,$89,$A1
    DEFB $A9,$A8,$A7,$00,$8B,$AF,$AE,$AC

; =====================================================================
; TEST1 ($0164): HL = string pointer; keyword inline after CALL,
; terminated by a byte with bit 7 set (that byte's low 7 bits are
; the last keyword character).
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

IPLBAN:
    DEFB "** MZ-1500 IPL **", $0D
IPLBAN2:
    DEFB "NO EXT ROM", $0D
IPLBAN3:
    DEFB "J XXXX", $0D
IPLPMT:
    DEFB "> ", $00

; =====================================================================
; Pinned internal contracts used by games:
;   $0DA6 : WAIT_VBLK (V-BLANK falling-edge wait; preserves A,BC,DE,HL)
;   $0DDC : CTRL_D    (display control codes $C0..$CF; preserves A,BC,DE,HL)
; =====================================================================
    DS $0DA6 - $, $FF
    ASSERT $ == $0DA6
WAIT_VBLK:                  ; $0DA6: wait V-BLANK falling edge ($E002 bit7)
    PUSH BC
    LD B,A
WV_1:
    LD A,($E002)
    ADD A,A                 ; bit7 -> CF (0=VBLANK, 1=display)
    JR NC,WV_1
WV_2:
    LD A,($E002)
    ADD A,A
    JR C,WV_2
    LD A,B
    POP BC
    RET

CD_BS_CORE:                 ; packed in $0DB7-$0DDB gap (<= 37B)
    LD A,(PCURX)
    OR A
    RET Z
    DEC A
    LD (PCURX),A
    LD C,A
    CALL CurAddr
    LD D,H
    LD E,L
    INC HL
    LD A,39
    SUB C
    JR Z,CD_BS0
    LD C,A
    LD B,0
    LDIR
CD_BS0:
    XOR A
    LD (DE),A
    RET

    DS $0DDC - $, $FF
    ASSERT $ == $0DDC
CTRL_D:                     ; $0DDC: A = control display code $C0..$CF
    PUSH BC
    PUSH DE
    PUSH HL
    PUSH AF
    CP $C0
    JR Z,CD_SCR             ; $C0: scroll up
    CP $C1
    JR Z,CD_DN              ; $C1: cursor down
    CP $C2
    JR Z,CD_UP              ; $C2: cursor up
    CP $C3
    JR Z,CD_RT              ; $C3: cursor right
    CP $C4
    JR Z,CD_LT              ; $C4: cursor left
    CP $C5
    JR Z,CD_HM              ; $C5: home (0,0)
    CP $C6
    JR Z,CD_CL              ; $C6: clear screen + (0,0)
    CP $C7
    JR Z,CD_BS              ; $C7: backspace / shift left
    CP $CD
    JR Z,CD_CR              ; $CD: newline
CD_X:
    POP AF
    POP HL
    POP DE
    POP BC
    RET
CD_SCR:
    CALL Scroll
    JR CD_X
CD_RT:
    LD HL,PCURX
    INC (HL)
    LD A,(HL)
    CP 40
    JR C,CD_X
    LD (HL),0
CD_DN:
    CALL LF_CORE
    JR CD_X
CD_UP:
    LD HL,PCURY
    LD A,(HL)
    OR A
    JR Z,CD_X
    DEC (HL)
    JR CD_X
CD_LT:
    LD HL,PCURX
    LD A,(HL)
    OR A
    JR Z,CD_LTW
    DEC (HL)
    JR CD_X
CD_LTW:
    LD A,(PCURY)
    OR A
    JR Z,CD_X
    DEC A
    LD (PCURY),A
    LD (HL),39
    JR CD_X
CD_HM:
    XOR A
    LD (PCURX),A
    LD (PCURY),A
    JR CD_X
CD_CL:
    CALL ClsScr
    JR CD_X
CD_BS:
    CALL CD_BS_CORE
    JR CD_X
CD_CR:
    CALL NL_CORE
    JR CD_X

; =====================================================================
; MZ-ASCII <-> Display code tables (?ADCN $0BB9 / ?DACN $0BCE)
; Black-box measured from genuine 1Z-009B across all 256 inputs.
; Both preserve BC, DE, HL, IX, IY.
; DACN compresses $00-$1A (arithmetic) and $80-$FF (inverse lookup in
; ADCN_TBL[$00..$BF] via CPIR), keeping only $1B-$7F in DACN_1B.
; =====================================================================
DACN_I:
    CP $80
    JR NC,DC_HI
    OR A
    JR NZ,DC_NZ
    LD A,' '                ; $00 -> $20
    RET
DC_NZ:
    CP $1B
    JR NC,DC_1B
    ADD A,$40               ; $01-$1A -> 'A'-'Z'
    RET
DC_1B:
    SUB $1B
    PUSH HL
    LD HL,DACN_1B
    JP TBL_LK
DC_HI:
    PUSH BC
    PUSH HL
    LD HL,ADCN_TBL
    LD BC,192               ; scan $00..$BF (only range producing >= $80)
    CPIR
    JR NZ,DC_NF
    LD A,$BF
    SUB C                   ; matched index ($00..$BF)
    POP HL
    POP BC
    RET
DC_NF:
    LD A,$F0
    POP HL
    POP BC
    RET

ADCN_TBL:
    DEFB $F0,$F0,$F0,$F3,$F0,$F5,$F0,$F0,$F0,$F0,$F0,$F0,$F0,$F0,$F0,$F0 ; 00
    DEFB $F0,$C1,$C2,$C3,$C4,$C5,$C6,$F0,$F0,$F0,$F0,$F0,$F0,$F0,$F0,$F0 ; 10
    DEFB $00,$61,$62,$63,$64,$65,$66,$67,$68,$69,$6B,$6A,$2F,$2A,$2E,$2D ; 20
    DEFB $20,$21,$22,$23,$24,$25,$26,$27,$28,$29,$4F,$2C,$51,$2B,$57,$49 ; 30
    DEFB $55,$01,$02,$03,$04,$05,$06,$07,$08,$09,$0A,$0B,$0C,$0D,$0E,$0F ; 40
    DEFB $10,$11,$12,$13,$14,$15,$16,$17,$18,$19,$1A,$52,$59,$54,$50,$45 ; 50
    DEFB $C7,$C8,$C9,$CA,$CB,$CC,$CD,$CE,$CF,$DF,$E7,$E8,$E9,$EA,$EC,$ED ; 60
    DEFB $D0,$D1,$D2,$D3,$D4,$D5,$D6,$D7,$D8,$D9,$DA,$DB,$DC,$DD,$DE,$C0 ; 70
    DEFB $80,$BD,$9D,$B1,$B5,$B9,$B4,$9E,$B2,$B6,$BA,$BE,$9F,$B3,$B7,$BB ; 80
    DEFB $BF,$A3,$85,$A4,$A5,$A6,$94,$87,$88,$9C,$82,$98,$84,$92,$90,$83 ; 90
    DEFB $91,$81,$9A,$97,$93,$95,$89,$A1,$AF,$8B,$86,$96,$A2,$AB,$AA,$8A ; A0
    DEFB $8E,$B0,$AD,$8D,$A7,$A8,$A9,$8F,$8C,$AE,$AC,$9B,$A0,$99,$BC,$B8 ; B0
    DEFB $40,$3B,$3A,$70,$3C,$71,$5A,$3D,$43,$56,$3F,$1E,$4A,$1C,$5D,$3E ; C0
    DEFB $5C,$1F,$5F,$5E,$37,$7B,$7F,$36,$7A,$7E,$33,$4B,$4C,$1D,$6C,$5B ; D0
    DEFB $78,$41,$35,$34,$74,$30,$38,$75,$39,$4D,$6F,$6E,$32,$77,$76,$72 ; E0
    DEFB $73,$47,$7C,$53,$31,$4E,$6D,$48,$46,$7D,$44,$1B,$58,$79,$42,$60 ; F0

DACN_1B:                    ; Display codes $1B..$7F -> MZ-ASCII
    DEFB $FB,$CD,$DD,$CB,$D1                                             ; 1B-1F
    DEFB $30,$31,$32,$33,$34,$35,$36,$37,$38,$39,$2D,$3D,$3B,$2F,$2E,$2C ; 20-2F
    DEFB $E5,$F4,$EC,$DA,$E3,$E2,$D7,$D4,$E6,$E8,$C2,$C1,$C4,$C7,$CF,$CA ; 30-3F
    DEFB $C0,$E1,$FE,$C8,$FA,$5F,$F8,$F1,$F7,$3F,$CC,$DB,$DC,$E9,$F5,$3A ; 40-4F
    DEFB $5E,$3C,$5B,$F3,$5D,$40,$C9,$3E,$FC,$5C,$C6,$DF,$D0,$CE,$D3,$D2 ; 50-5F
    DEFB $FF,$21,$22,$23,$24,$25,$26,$27,$28,$29,$2B,$2A,$DE,$F6,$EB,$EA ; 60-6F
    DEFB $C3,$C5,$EF,$F0,$E4,$E7,$EE,$ED,$E0,$FD,$D8,$D5,$F2,$F9,$D9,$D6 ; 70-7F

; ---- GETL DEL/INS filter placed in $0FEE-$0FFF tail gap (18B <= 18B) ----
GW_POST:
    LD C,A
    LD A,(SCANKEY)
    CP 62                   ; col 7 row 6 = DEL -> treat as BS without colliding with '`'
    JR Z,GWP_DEL
    CP 63                   ; col 7 row 7 = INS -> ignore without colliding with 'a'
    JP Z,GW_R
    LD A,C
    RET
GWP_DEL:
    LD A,$08
    RET

    DS $1000 - $, $FF       ; pad to exactly 4096 bytes
    ASSERT $ == $1000
