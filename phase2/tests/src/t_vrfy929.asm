; Entry test: LOAD1 -> VRFY. $2400 is pre-filled by the harness with
; the expected 929 data bytes. Results like t_cmtload ($2000..$2003).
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
    CALL $002D          ; VRFY
    LD ($2002),A
    LD A,0
    JR NC,C2
    LD A,1
C2:
    LD ($2003),A
DONE:
    JP DONE
