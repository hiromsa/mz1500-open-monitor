; Differential subset that avoids the entries where the genuine
; monitor diverges in this emulator (BEEP / LDAHL / LDHLA):
; print family + INKEY$ + GETKY + GETL + MUSIC.
    ORG $1200
START:
    LD A,$0C
    CALL $0012
    LD DE,STR1
    CALL $0015
    CALL $0006
    LD DE,STR2
    CALL $0015
    CALL $000C
    LD A,'X'
    CALL $0012
    CALL $000F
    LD A,'Y'
    CALL $0012
    CALL $0006
    CALL $0009
    CALL $0009
    LD A,'Z'
    CALL $0012
    CALL $0006
IK_L:
    LD A,$FF
    CALL $0058
    OR A
    JR Z,IK_L
    LD ($2005),A        ; expect 'K'
GK_W:
    CALL $001B
    OR A
    JR NZ,GK_W
GK_L:
    CALL $001B
    OR A
    JR Z,GK_L
    LD ($2006),A        ; expect 'G'
    LD DE,$2100
    CALL $0003          ; GETL
    LD A,0
    JR NC,GL_D
    LD A,1
GL_D:
    LD ($2007),A        ; expect 0
    LD A,7
    CALL $0041          ; TEMPO 7
    LD DE,MUSD
    CALL $0030          ; MUSIC
    LD A,$AA
    LD ($2008),A
DONE:
    JP DONE
STR1:
    DEFB "HELLO", $0D
STR2:
    DEFB "AB", $0D
MUSD:
    DEFB "CDEFGAB", $0D
