; t_probe.asm - black-box machine-state probe for the 5Z001 BASIC hang.
; Runs at $1200 under a booted monitor (entrytest harness). Records:
;   $2000: ($E000) 8255 PA      $2001: ($E001) 8255 PB
;   $2002: ($E002) 8255 PC      $2003: ($E008) status port
;   $2004..$2009: 8253 counters 0,1,2 latched values (LSB,MSB) pre-program
;   $2010..$201F: first 8 latched counter-2 values during the TIMST poll
;   $2020..$2021: polls until counter-2 value != first polled value ($FFFF=never)
;   $2022..$2023: polls until counter-2 value == $A8C0 ($FFFF=never)
;   $3000: $EE completion marker
    ORG $1200
    DI
    ; init result sentinels
    LD HL,$FFFF
    LD ($2020),HL
    LD ($2022),HL
    XOR A
    LD ($2024),A        ; have-first flag
    LD ($2025),A        ; changed-recorded flag
    LD ($2026),A        ; equal-recorded flag
    LD HL,$2000
    LD A,($E000)
    LD (HL),A
    INC HL
    LD A,($E001)
    LD (HL),A
    INC HL
    LD A,($E002)
    LD (HL),A
    INC HL
    LD A,($E008)
    LD (HL),A
    INC HL
    ; --- latch-read 8253 counters 0,1,2 (latch cmds $00/$40/$80) ---
    LD B,3
    LD C,$00
    LD DE,$E007         ; control register
    LD IX,$E004         ; counter data: c0=$E004, c1=$E005, c2=$E006
RDLOOP:
    LD A,C
    LD (DE),A
    LD A,(IX+0)
    LD (HL),A
    INC HL
    LD A,(IX+0)
    LD (HL),A
    INC HL
    INC IX
    LD A,C
    ADD A,$40
    LD C,A
    DJNZ RDLOOP
    ; --- reproduce the RAM-monitor TIMST wait (same sequence as BASIC) ---
    LD HL,$E007
    LD A,$B4
    LD (HL),A           ; counter 2: RW both, mode 2
    LD A,$74
    LD (HL),A           ; counter 1: RW both, mode 2
    DEC HL              ; $E006
    LD A,$C0
    LD (HL),A
    LD A,$A8
    LD (HL),A           ; counter 2 count = $A8C0
    DEC HL              ; $E005
    LD A,$02
    LD (HL),A
    LD A,$00
    LD (HL),A           ; counter 1 count = $0002
    LD BC,0             ; poll counter
    LD IX,$2010
POLL:
    PUSH BC
    LD HL,$E007
    LD A,$80
    LD (HL),A           ; latch counter 2
    DEC HL              ; $E006
    LD A,(HL)
    LD E,A
    LD A,(HL)
    LD D,A              ; DE = latched count
    POP BC
    ; store first 8 polled values
    LD A,C
    CP 8
    JR NC,NOSTORE
    LD A,B
    OR A
    JR NZ,NOSTORE
    LD (IX+0),E
    LD (IX+1),D
    INC IX
    INC IX
NOSTORE:
    ; first value?
    LD A,($2024)
    OR A
    JR NZ,HAVEFIRST
    LD A,1
    LD ($2024),A
    LD ($2028),DE       ; save first value
    JR CHKEQ
HAVEFIRST:
    LD A,($2025)
    OR A
    JR NZ,CHKEQ
    LD HL,($2028)
    LD A,E
    CP L
    JR NZ,SETCHG
    LD A,D
    CP H
    JR Z,CHKEQ
SETCHG:
    LD A,1
    LD ($2025),A
    LD ($2020),BC
CHKEQ:
    LD A,($2026)
    OR A
    JR NZ,NEXT
    LD A,E
    CP $C0
    JR NZ,NEXT
    LD A,D
    CP $A8
    JR NZ,NEXT
    LD A,1
    LD ($2026),A
    LD ($2022),BC
NEXT:
    INC BC
    LD A,B
    CP $08              ; 2048 polls max
    JR NZ,POLL
    EI
    LD HL,$3000
    LD (HL),$EE
DONE:
    JR DONE
