; Common-memory core (generated-specs/geos-memory-map.md).
;
; Everything in $0000-$7FFF belongs to GEOS applications except the 64
; bytes at COMMON_CORE and the bounce buffer at RAM_BOUNCE. This code must
; stay visible while hardware bank 1 or 2 replaces $8000-$FFFF, so it never
; touches upper memory (including the stack) between selecting a bank and
; restoring bank 0. Callers keep interrupts off around these routines.

CurrentMemConfig:
        DB      MODEL4_ALL_RAM

; BankXfer: A = hardware bank configuration, HL = source, DE = destination,
; BC = count. Copies with that bank selected, then reselects bank 0.
BankXfer:
        OUT     (PORT_MEMCFG),A
        LDIR
        LD      A,MODEL4_BANK0
        OUT     (PORT_MEMCFG),A
        RET

; BankPeek: A = bank configuration, HL = address. Returns the byte in A.
BankPeek:
        OUT     (PORT_MEMCFG),A
        LD      B,(HL)
        LD      A,MODEL4_BANK0
        OUT     (PORT_MEMCFG),A
        LD      A,B
        RET

; BankPoke: A = bank configuration, HL = address, C = byte to store.
BankPoke:
        OUT     (PORT_MEMCFG),A
        LD      (HL),C
        LD      A,MODEL4_BANK0
        OUT     (PORT_MEMCFG),A
        RET
CommonCoreEnd:
