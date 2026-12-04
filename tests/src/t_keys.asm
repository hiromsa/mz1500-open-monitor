; Entry test: PRNT/MSG/CR1/CR2/PRNTS/PRNTT, LDAHL/LDHLA, TEMPO,
; TIMST/TIMRD, BEEP, INKEY$ (mode FF), GETKY, GETL, MUSIC.
; Results land at $2000..; GETL buffer at $2100.
    ORG $1200
START:
    LD A,$0C
    CALL $0012          ; PRNT: clear screen
    LD DE,STR1
    CALL $0015          ; MSG "HELLO"
    CALL $0006          ; CR1
    LD DE,STR2
    CALL $0015          ; MSG "AB"
    CALL $000C          ; PRNTS (space)
    LD A,'X'
    CALL $0012          ; PRNT 'X'      -> line 2: "AB X"
    CALL $000F          ; PRNTT         -> tab to column 10
    LD A,'Y'
    CALL $0012          ; PRNT 'Y' at column 10
    CALL $0006          ; CR1
    CALL $0009          ; CR2 at line start: must NOT newline
    CALL $0009          ; CR2 again
    LD A,'Z'
    CALL $0012          ; 'Z' at line 3, column 0
    CALL $0006          ; CR1
    ; --- LDAHL / LDHLA round trips ---
    LD HL,$D005
    LD A,$5A
    CALL $00EE          ; LDHLA (bank-switched write)
    LD HL,$D005
    CALL $00E8          ; LDAHL
    LD ($2000),A        ; expect $5A
    LD HL,$3000
    LD A,$A5
    CALL $00EE
    LD HL,$3000
    CALL $00E8
    LD ($2001),A        ; expect $A5
    ; --- clock ---
    LD A,5
    CALL $0041          ; TEMPO 5
    LD DE,3723
    LD A,1
    CALL $0033          ; TIMST: 3723 s, PM
    CALL $003B          ; TIMRD
    LD ($2002),DE       ; expect 3723 (3724 if a tick intervened)
    LD ($2004),A        ; expect 1 (PM)
    ; --- BEEP ---
    CALL $003E
    ; --- INKEY$ mode $FF (loop until a key: works for both the
    ;     blocking and the polling interpretation) ---
IK_L:
    LD A,$FF
    CALL $0058
    OR A
    JR Z,IK_L
    LD ($2005),A        ; expect 'K' ($4B)
    ; --- GETKY poll (wait for release of 'K' first, then next press) ---
GK_W:
    CALL $001B
    OR A
    JR NZ,GK_W
GK_L:
    CALL $001B
    OR A
    JR Z,GK_L
    LD ($2006),A        ; expect 'G' ($47)
    ; --- GETL: type "HI" + CR ---
    LD DE,$2100
    CALL $0003
    LD A,0
    JR NC,GL_D
    LD A,1
GL_D:
    LD ($2007),A        ; expect 0 (CF=0)
    ; --- MUSIC at tempo 7 ---
    LD A,7
    CALL $0041
    LD DE,MUSD
    CALL $0030
    LD A,$AA
    LD ($2008),A        ; music finished marker
DONE:
    JP DONE
STR1:
    DEFB "HELLO", $0D
STR2:
    DEFB "AB", $0D
MUSD:
    DEFB "CDEFGAB", $0D
