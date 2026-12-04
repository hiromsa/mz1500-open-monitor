; Entry test: utility entries $0108-$0164.
; Data is pre-poked by the harness:
;   $2A00: DW $BEEF        $2A10: DW $2B00        $2B00: DW $CAFE
;   $2C00: "   XY"         $2D00: "  HELLO WORLD" $2900: $FF x 8
    ORG $1200
    ; ?SETHL ($0138): fill $2800..$280F with $A5
    LD HL,$2800
    LD B,16
    LD A,$A5
    CALL $0138
    ; ?CLRDE ($013D): clear $2900..$2907 (pre-filled $FF)
    LD DE,$2900
    LD B,8
    CALL $013D
    ; LDDEMI ($012D): DE <- ($2A00), HL advances
    LD HL,$2A00
    CALL $012D
    LD ($2000),DE       ; expect $BEEF
    LD ($2002),HL       ; expect $2A02
    ; LDDEMD ($0132): DE <- ($2A00), HL unchanged
    LD HL,$2A00
    CALL $0132
    LD ($2004),DE       ; expect $BEEF
    LD ($2006),HL       ; expect $2A00
    ; LDDEHL ($0143): DE <- ($2A10) = $2B00, HL <- ($2B00) = $CAFE
    LD HL,$2A10
    CALL $0143
    LD ($2008),DE       ; expect $2B00
    LD ($200A),HL       ; expect $CAFE
    ; LDHLE ($014A): HL <- ($2B00)
    LD DE,$2B00
    CALL $014A
    LD ($200C),HL       ; expect $CAFE
    ; INDRCT ($0151): HL <- ($2A10)
    LD HL,$2A10
    CALL $0151
    LD ($200E),HL       ; expect $2B00
    ; ADDHLA ($0158): HL = $1000 + $34
    LD HL,$1000
    LD A,$34
    CALL $0158
    LD ($2010),HL       ; expect $1034
    ; HLFTCH ($015E): skip spaces, fetch 'X'
    LD HL,$2C00
    CALL $015E
    LD ($2012),A        ; expect 'X' ($58)
    LD ($2013),HL       ; expect $2C04 (past the fetched char)
    ; PUSHR ($0108): pushes HL, DE, BC, IX; pop them back in reverse
    LD HL,$1111
    LD DE,$2222
    LD BC,$3333
    LD IX,$4444
    CALL $0108
    LD HL,0
    LD DE,0
    LD BC,0
    LD IX,0
    POP IX
    POP BC
    POP DE
    POP HL
    LD ($2015),HL       ; expect $1111
    LD ($2017),DE       ; expect $2222
    LD ($2019),BC       ; expect $3333
    ; CHKACC ($011B): match case
    LD A,'B'
    CALL $011B
    DEFB 3, 'A', 'B', 'C'
    JR Z,CH_1
    LD A,0
    JR CH_2
CH_1:
    LD A,1
CH_2:
    LD ($201B),A        ; expect 1 (ZF=1: matched)
    ; CHKACC: no-match case
    LD A,'Z'
    CALL $011B
    DEFB 2, 'X', 'Y'
    JR Z,CH_3
    LD A,0
    JR CH_4
CH_3:
    LD A,1
CH_4:
    LD ($201C),A        ; expect 0 (ZF=0: no match)
    ; TEST1 ($0164): keyword "HELLO" (last char | $80) vs "  HELLO..."
    LD HL,$2D00
    CALL $0164
    DEFB 'H', 'E', 'L', 'L', 'O' + $80
    JR Z,T1_1
    LD A,0
    JR T1_2
T1_1:
    LD A,1
T1_2:
    LD ($201D),A        ; expect 1 (matched)
    LD ($201E),HL       ; expect $2D07 (2 spaces + 5 chars)
    ; TEST1: no-match case, HL restored
    LD HL,$2D00
    CALL $0164
    DEFB 'B', 'Y', 'E' + $80
    JR Z,T1_3
    LD A,0
    JR T1_4
T1_3:
    LD A,1
T1_4:
    LD ($2020),A        ; expect 0 (no match)
    LD ($2021),HL       ; expect $2D00 (restored)
DONE:
    JP DONE
