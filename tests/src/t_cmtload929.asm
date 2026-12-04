; Entry test: LOAD1 -> LOAD2 sequential tape load.
; Results: $2000 = LOAD1 A, $2001 = LOAD1 CF(0/1),
;          $2002 = LOAD2 A, $2003 = LOAD2 CF(0/1).
; Header lands at $2200, data (929 bytes) at $2400.
    ORG $1200
    LD HL,$2200
    LD BC,128
    CALL $0027          ; LOAD1
    LD ($2000),A
    LD A,0
    JR NC,C1
    LD A,1
C1:
    LD ($2001),A
    LD HL,$2400
    LD BC,929
    CALL $002A          ; LOAD2
    LD ($2002),A
    LD A,0
    JR NC,C2
    LD A,1
C2:
    LD ($2003),A
DONE:
    JP DONE
