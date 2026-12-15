; GEOS memory, math and number-display utilities.
;
; Math calls keep the GEOS convention that X and Y are zero-page addresses
; of the operands; in this port X is B and Y is C (the DShiftRight shift
; count is the value in C, not an address).

; MoveData: R0 = source, R1 = destination, R2 = length. Overlapping blocks
; are copied in the direction that does not corrupt the source.
MoveData:
        LD      BC,(R2L)
        LD      A,B
        OR      C
        RET     Z
        LD      HL,(R1L)
        LD      DE,(R0L)
        OR      A
        SBC     HL,DE
        RET     Z
        JR      C,MoveForward
        OR      A
        SBC     HL,BC
        JR      NC,MoveForward
        LD      HL,(R0L)
        ADD     HL,BC
        DEC     HL
        PUSH    HL
        LD      HL,(R1L)
        ADD     HL,BC
        DEC     HL
        EX      DE,HL
        POP     HL
        LDDR
        RET
MoveForward:
        LD      HL,(R0L)
        LD      DE,(R1L)
        LDIR
        RET

; FillRam: R0 = length, R1 = address, R2L = fill byte.
FillRam:
        LD      BC,(R0L)
        LD      A,B
        OR      C
        RET     Z
        LD      HL,(R1L)
        LD      A,(R2L)
        LD      (HL),A
        DEC     BC
        LD      A,B
        OR      C
        RET     Z
        LD      D,H
        LD      E,L
        INC     DE
        LDIR
        RET

; i_MoveData: inline source, destination and length words.
i_MoveData:
        POP     HL
        LD      DE,R0L
        LD      BC,6
        LDIR
        PUSH    HL
        JR      MoveData

; i_FillRam: inline length word, address word and fill byte.
i_FillRam:
        POP     HL
        LD      DE,R0L
        LD      BC,5
        LDIR
        PUSH    HL
        JR      FillRam

; CallRoutine: BC = vector (the gate consumes A, so GEOS A/X become C/B).
; Nothing happens when the vector is zero; otherwise the routine runs and
; returns to the caller of CallRoutine.
CallRoutine:
        LD      A,B
        OR      C
        RET     Z
        PUSH    BC
        RET

; MathLoad: DE = word at zero-page X (B), HL = word at zero-page Y (C).
MathLoad:
        LD      H,0
        LD      L,B
        LD      E,(HL)
        INC     HL
        LD      D,(HL)
        LD      L,C
        LD      A,(HL)
        INC     HL
        LD      H,(HL)
        LD      L,A
        RET

; MathStoreX: store HL at zero-page X (B).
MathStoreX:
        LD      A,L
        LD      E,H
        LD      H,0
        LD      L,B
        LD      (HL),A
        INC     HL
        LD      (HL),E
        RET

; BBMult: 8 x 8 multiply of bytes at X and Y. Result word replaces X.
BBMult:
        LD      H,0
        LD      L,B
        INC     HL
        LD      (HL),0
; BMult: 16-bit X times the byte at Y. The byte after Y is cleared.
BMult:
        LD      H,0
        LD      L,C
        INC     HL
        LD      (HL),0
; DMult: unsigned 16-bit multiply; the low word replaces X.
DMult:
        CALL    MathLoad
        PUSH    BC
        LD      B,H
        LD      C,L
        LD      HL,0
        LD      A,16
DMultLoop:
        ADD     HL,HL
        SLA     C
        RL      B
        JR      NC,DMultNext
        ADD     HL,DE
DMultNext:
        DEC     A
        JR      NZ,DMultLoop
        POP     BC
        JR      MathStoreX

; Ddiv: X = X / Y (unsigned); the remainder is stored in R8. Division by
; zero gives quotient $FFFF and remainder equal to the dividend.
Ddiv:
        CALL    MathLoad
        PUSH    BC
        LD      B,H
        LD      C,L
        LD      HL,0
        LD      A,16
DdivLoop:
        SLA     E
        RL      D
        ADC     HL,HL
        JR      C,DdivSub
        OR      A
        SBC     HL,BC
        JR      NC,DdivBit
        ADD     HL,BC
        JR      DdivNext
DdivSub:
        OR      A
        SBC     HL,BC
DdivBit:
        INC     E
DdivNext:
        DEC     A
        JR      NZ,DdivLoop
        LD      (R8L),HL
        EX      DE,HL
        POP     BC
        JR      MathStoreX

; Ddec: decrement the word at X.
Ddec:
        LD      H,0
        LD      L,B
        LD      E,(HL)
        INC     HL
        LD      D,(HL)
        DEC     DE
        LD      (HL),D
        DEC     HL
        LD      (HL),E
        RET

; DShiftRight: logical right shift of the word at X by the count in C.
DShiftRight:
        LD      H,0
        LD      L,B
        LD      E,(HL)
        INC     HL
        LD      D,(HL)
        LD      A,C
        OR      A
        RET     Z
DShiftLoop:
        SRL     D
        RR      E
        DEC     A
        JR      NZ,DShiftLoop
        LD      (HL),D
        DEC     HL
        LD      (HL),E
        RET

; PutDecimal: B = control byte (the gate consumes A): bit 7 = left justify,
; bit 6 = skip leading zeros, bits 0-5 = right-justify field width in pixels.
; R0 = value; digits are drawn with PutChar at R11.
PutDecimal:
        LD      A,B
        LD      (PdCtl),A
        LD      HL,(R0L)
        LD      DE,PdBuf
        LD      BC,10000
        CALL    PdDigit
        LD      BC,1000
        CALL    PdDigit
        LD      BC,100
        CALL    PdDigit
        LD      BC,10
        CALL    PdDigit
        LD      BC,1
        CALL    PdDigit
        LD      HL,PdBuf
        LD      B,5
        LD      A,(PdCtl)
        AND     40H
        JR      Z,PdStart
PdSkip:
        LD      A,B
        CP      1
        JR      Z,PdStart
        LD      A,(HL)
        CP      '0'
        JR      NZ,PdStart
        INC     HL
        DEC     B
        JR      PdSkip
PdStart:
        LD      (PdPtr),HL
        LD      A,B
        LD      (PdLen),A
        LD      A,(PdCtl)
        OR      A
        JP      M,PdPrint
        XOR     A
        LD      (PdAcc),A
        LD      A,B
        LD      (PdCnt),A
        LD      (PdCur),HL
PdWidthLoop:
        LD      HL,(PdCur)
        LD      B,(HL)
        INC     HL
        LD      (PdCur),HL
        CALL    GetCharWidth
        LD      HL,PdAcc
        ADD     A,(HL)
        LD      (HL),A
        LD      HL,PdCnt
        DEC     (HL)
        JR      NZ,PdWidthLoop
        LD      A,(PdCtl)
        AND     3FH
        LD      HL,PdAcc
        SUB     (HL)
        JR      C,PdPrint
        LD      E,A
        LD      D,0
        LD      HL,(R11L)
        ADD     HL,DE
        LD      (R11L),HL
PdPrint:
        LD      A,(PdLen)
        LD      (PdCnt),A
        LD      HL,(PdPtr)
        LD      (PdCur),HL
PdPrintLoop:
        LD      HL,(PdCur)
        LD      B,(HL)
        INC     HL
        LD      (PdCur),HL
        CALL    PutChar
        LD      HL,PdCnt
        DEC     (HL)
        JR      NZ,PdPrintLoop
        RET

; HL = remainder, BC = power of ten, DE = digit output pointer.
PdDigit:
        LD      A,'0'
PdDigitLoop:
        OR      A
        SBC     HL,BC
        JR      C,PdDigitDone
        INC     A
        JR      PdDigitLoop
PdDigitDone:
        ADD     HL,BC
        LD      (DE),A
        INC     DE
        RET

PdCtl:  DB      0
PdLen:  DB      0
PdCnt:  DB      0
PdAcc:  DB      0
PdPtr:  DW      0
PdCur:  DW      0
PdBuf:  DS      5
