; Entry test: SAVE1 (info at $3000, 128 bytes) -> SAVE2 (data at
; $3100, 200 bytes). The harness pokes both blocks, captures the
; WDATA stream and decodes it. $2000 = $AA when done.
    ORG $1200
    LD HL,$3000
    LD BC,128
    CALL $0021          ; SAVE1
    LD HL,$3100
    LD BC,200
    CALL $0024          ; SAVE2
    LD A,$AA
    LD ($2000),A
DONE:
    JP DONE
