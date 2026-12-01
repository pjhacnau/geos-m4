; Graphics backend for the 640x240 monochrome hi-res card
; (generated-specs/geos-screen-graphics-setup.md).
;
; GEOS calls use the 320x200 logical space. Each logical pixel maps to a
; 2 x (1 or 2) block of physical pixels: x -> 2x..2x+1 and logical row y ->
; physical rows GfxYStart[y]..GfxYStart[y+1]-1 (start = y + y/5), so the 200
; logical rows cover all 240 physical rows without seams. Patterns repeat
; every 8 logical pixels (16 physical) and every 8 logical rows.
;
; Services that take the GEOS accumulator receive it in B because A holds the
; service selector. DrawLine/DrawPoint take the pen in B (non-zero = set,
; zero = erase) in place of the GEOS carry flag.

GFX_OP_FILL       EQU 0
GFX_OP_INVERT     EQU 1

InitGraphics:
        CALL    GfxBuildTables
        LD      A,GFX_MODE_XCLK
        OUT     (PORT_GFX_MODE),A
        LD      D,0
        LD      B,240
GfxClearRow:
        LD      A,D
        OUT     (PORT_GFX_Y),A
        XOR     A
        OUT     (PORT_GFX_X),A
        LD      E,80
GfxClearByte:
        OUT     (PORT_GFX_DATA),A       ; X advances after each write
        DEC     E
        JR      NZ,GfxClearByte
        INC     D
        DJNZ    GfxClearRow
        CALL    GfxScreenInit
        CALL    SpriteInit
        XOR     A
        LD      (MsShown),A             ; the clear removed any pointer
        LD      A,GFX_MODE_ON
        OUT     (PORT_GFX_MODE),A
        LD      HL,PatternTab+8         ; solid
        LD      (CurPattern),HL
        OR      A
        RET

; GfxYStart[y] = y + y/5 for y = 0..200 (physical start row of logical row y).
GfxBuildTables:
        LD      HL,GfxYStart
        LD      B,201
        XOR     A
        LD      E,1
GfxYLoop:
        LD      (HL),A
        INC     HL
        INC     A
        LD      D,A
        LD      A,E
        CP      5
        LD      A,D
        JR      NZ,GfxYNo
        INC     A
        LD      E,0
GfxYNo:
        INC     E
        DJNZ    GfxYLoop

; GFX_PHYSROW[r] = logical row containing physical row r (r = 0..239).
GfxBuildPhys:
        LD      HL,GFX_PHYSROW
        LD      DE,GfxYStart
        LD      C,0
GfxPhLog:
        INC     DE
        LD      A,(DE)
        DEC     DE
        LD      B,A
        LD      A,(DE)
        SUB     B
        NEG                             ; rows in this logical row
        LD      B,A
GfxPhRow:
        LD      (HL),C
        INC     HL
        DJNZ    GfxPhRow
        INC     DE
        INC     C
        LD      A,C
        CP      200
        JR      NZ,GfxPhLog
        RET

; ---------------------------------------------------------------------------
; Physical layer

; HL = pixel x -> L = byte column, A = x AND 7.
GfxSplitX:
        LD      A,L
        AND     7
        SRL     H
        RR      L
        SRL     H
        RR      L
        SRL     H
        RR      L
        RET

; Draw one physical row. In: GfxY, GfxX0..GfxX1 (inclusive, X0 <= X1),
; GfxE0/GfxE1 (pattern bytes for even/odd byte columns), GfxOp.
GfxRow:
        LD      A,(GfxY)
        OUT     (PORT_GFX_Y),A
        LD      HL,(GfxX0)
        CALL    GfxSplitX
        LD      B,L                     ; first column
        LD      HL,GfxLeftMask
        LD      E,A
        LD      D,0
        ADD     HL,DE
        LD      A,(HL)
        LD      (GfxLm),A
        LD      HL,(GfxX1)
        CALL    GfxSplitX
        LD      C,L                     ; last column
        LD      HL,GfxRightMask
        LD      E,A
        LD      D,0
        ADD     HL,DE
        LD      A,(HL)
        LD      (GfxRm),A
        LD      D,B
GfxColLoop:
        LD      A,D
        OUT     (PORT_GFX_X),A
        LD      E,0FFH
        LD      A,D
        CP      B
        JR      NZ,GfxNotLeft
        LD      A,(GfxLm)
        AND     E
        LD      E,A
GfxNotLeft:
        LD      A,D
        CP      C
        JR      NZ,GfxNotRight
        LD      A,(GfxRm)
        AND     E
        LD      E,A
GfxNotRight:
        LD      A,(GfxOp)
        OR      A
        JR      NZ,GfxInvert
        LD      A,D
        AND     1
        LD      A,(GfxE0)
        JR      Z,GfxHavePat
        LD      A,(GfxE1)
GfxHavePat:
        LD      L,A                     ; pattern
        LD      A,E
        CP      0FFH
        LD      A,L
        JR      Z,GfxWrite              ; whole byte: no read needed
        IN      A,(PORT_GFX_DATA)
        LD      H,A
        LD      A,E
        CPL
        AND     H
        LD      H,A
        LD      A,L
        AND     E
        OR      H
GfxWrite:
        OUT     (PORT_GFX_DATA),A
        CALL    GfxMirrorByte
        LD      A,D
        CP      C
        RET     Z
        INC     D
        JR      GfxColLoop
GfxInvert:
        IN      A,(PORT_GFX_DATA)
        XOR     E
        JR      GfxWrite

; HL = physical x, A = physical y. Carry set if the pixel is set.
GfxReadPixel:
        OUT     (PORT_GFX_Y),A
        CALL    GfxSplitX
        PUSH    AF
        LD      A,L
        OUT     (PORT_GFX_X),A
        POP     AF
        LD      E,A
        LD      D,0
        LD      HL,GfxPixMask
        ADD     HL,DE
        IN      A,(PORT_GFX_DATA)
        AND     (HL)
        RET     Z
        SCF
        RET

; ---------------------------------------------------------------------------
; Logical layer helpers

; A = pattern byte -> GfxE0/GfxE1 (each pattern bit doubled horizontally).
GfxSetPatByte:
        LD      C,A
        RRCA
        RRCA
        RRCA
        RRCA
        AND     0FH
        CALL    GfxDblNib
        LD      (GfxE0),A
        LD      A,C
        AND     0FH
        CALL    GfxDblNib
        LD      (GfxE1),A
        RET

GfxDblNib:
        LD      HL,GfxDbl
        LD      E,A
        LD      D,0
        ADD     HL,DE
        LD      A,(HL)
        RET

; HL = logical x -> clamped to 0..319.
GfxClampX:
        BIT     7,H
        JR      NZ,GfxClampNeg
        LD      DE,320
        PUSH    HL
        OR      A
        SBC     HL,DE
        POP     HL
        RET     C
        LD      HL,319
        RET
GfxClampNeg:
        LD      HL,0
        RET

; A = logical y -> clamped to 0..199.
GfxClampY:
        CP      200
        RET     C
        LD      A,199
        RET

; A = logical row: draw its physical rows with the current GfxX0/X1/E0/E1/Op.
GfxLogRow:
        LD      E,A
        LD      D,0
        LD      HL,GfxYStart
        ADD     HL,DE
        LD      A,(HL)
        INC     HL
        LD      C,(HL)                  ; first row of the next logical row
GfxLogRowLoop:
        PUSH    AF
        PUSH    BC
        LD      (GfxY),A
        CALL    GfxRow
        POP     BC
        POP     AF
        INC     A
        CP      C
        JR      NZ,GfxLogRowLoop
        RET

; Logical box from GfxArgT/B/L/R with GfxOp. GfxPatSrc 0 = CurPattern rows,
; 1 = the fixed byte GfxPatByte. Out-of-range coordinates are clamped and an
; empty box is a no-op.
GfxBox:
        CALL    MouseHide
        LD      HL,(GfxArgL)
        CALL    GfxClampX
        ADD     HL,HL
        LD      (GfxX0),HL
        LD      HL,(GfxArgR)
        CALL    GfxClampX
        ADD     HL,HL
        INC     HL
        LD      (GfxX1),HL
        LD      A,(GfxArgT)
        CALL    GfxClampY
        LD      (GfxRowCur),A
        LD      A,(GfxArgB)
        CALL    GfxClampY
        LD      (GfxRowEnd),A
        LD      HL,(GfxX1)
        LD      DE,(GfxX0)
        OR      A
        SBC     HL,DE
        RET     C
        LD      A,(GfxRowEnd)
        LD      HL,GfxRowCur
        CP      (HL)
        RET     C
GfxBoxLoop:
        LD      A,(GfxPatSrc)
        OR      A
        LD      A,(GfxPatByte)
        JR      NZ,GfxBoxPat
        LD      A,(GfxRowCur)
        AND     7
        LD      E,A
        LD      D,0
        LD      HL,(CurPattern)
        ADD     HL,DE
        LD      A,(HL)
GfxBoxPat:
        CALL    GfxSetPatByte
        LD      A,(GfxRowCur)
        CALL    GfxLogRow
        LD      A,(GfxRowCur)
        LD      HL,GfxRowEnd
        CP      (HL)
        RET     Z
        INC     A
        LD      (GfxRowCur),A
        JR      GfxBoxLoop

GfxLoadRect:
        LD      A,(R2L)
        LD      (GfxArgT),A
        LD      A,(R2H)
        LD      (GfxArgB),A
        LD      HL,(R3L)
        LD      (GfxArgL),HL
        LD      HL,(R4L)
        LD      (GfxArgR),HL
        RET

; ---------------------------------------------------------------------------
; GEOS services

; SetPattern: B = pattern number 0-33.
SetPattern:
        LD      A,B
        CP      34
        JR      C,SetPatOk
        LD      A,33
SetPatOk:
        LD      L,A
        LD      H,0
        ADD     HL,HL
        ADD     HL,HL
        ADD     HL,HL
        LD      DE,PatternTab
        ADD     HL,DE
        LD      (CurPattern),HL
        RET

; Rectangle: R2L top, R2H bottom, R3 left, R4 right.
Rectangle:
        XOR     A
        LD      (GfxOp),A
        LD      (GfxPatSrc),A
        CALL    GfxLoadRect
        JP      GfxBox

InvertRectangle:
        LD      A,GFX_OP_INVERT
        LD      (GfxOp),A
        CALL    GfxLoadRect
        JP      GfxBox

; HorizontalLine: B = pattern byte, R11L = y, R3 = left, R4 = right.
HorizontalLine:
        LD      A,B
        LD      (GfxPatByte),A
        LD      A,GFX_OP_FILL
        JR      GfxHLineCommon

InvertLine:
        LD      A,GFX_OP_INVERT
GfxHLineCommon:
        LD      (GfxOp),A
        LD      A,1
        LD      (GfxPatSrc),A
        LD      A,(R11L)
        LD      (GfxArgT),A
        LD      (GfxArgB),A
        LD      HL,(R3L)
        LD      (GfxArgL),HL
        LD      HL,(R4L)
        LD      (GfxArgR),HL
        JP      GfxBox

; VerticalLine: B = pattern byte (MSB for rows 0 mod 8), R3L top, R3H bottom,
; R4 = x.
VerticalLine:
        LD      A,B
        LD      (GfxVPat),A
        LD      A,(R3L)
        LD      (GfxVRow),A
        LD      A,(R3H)
        LD      (GfxVEnd),A
        LD      HL,(R4L)
        JR      GfxVLineCore

; In: HL = x, GfxVPat, GfxVRow (top), GfxVEnd (bottom).
GfxVLineCore:
        LD      (GfxArgL),HL
        LD      (GfxArgR),HL
        LD      A,(GfxVRow)
        CALL    GfxClampY
        LD      (GfxVRow),A
        LD      A,(GfxVEnd)
        CALL    GfxClampY
        LD      (GfxVEnd),A
        LD      HL,GfxVRow
        CP      (HL)
        RET     C
        LD      A,1
        LD      (GfxPatSrc),A
        XOR     A
        LD      (GfxOp),A
GfxVLoop:
        LD      A,(GfxVRow)
        LD      (GfxArgT),A
        LD      (GfxArgB),A
        AND     7
        INC     A
        LD      C,A
        LD      A,(GfxVPat)
GfxVBit:
        RLCA
        DEC     C
        JR      NZ,GfxVBit
        SBC     A,A                     ; carry = pattern bit for this row
        LD      (GfxPatByte),A
        CALL    GfxBox
        LD      A,(GfxVRow)
        LD      HL,GfxVEnd
        CP      (HL)
        RET     Z
        INC     A
        LD      (GfxVRow),A
        JR      GfxVLoop

; FrameRectangle: B = pattern byte, R2L/R2H/R3/R4 as Rectangle.
FrameRectangle:
        LD      A,B
        LD      (GfxPatByte),A
        LD      (GfxVPat),A
        XOR     A
        LD      (GfxOp),A
        INC     A
        LD      (GfxPatSrc),A
        CALL    GfxLoadRect
        LD      A,(R2L)
        LD      (GfxArgB),A
        CALL    GfxBox                  ; top
        LD      A,(R2H)
        LD      (GfxArgT),A
        LD      (GfxArgB),A
        LD      A,(GfxVPat)
        LD      (GfxPatByte),A
        LD      A,1
        LD      (GfxPatSrc),A
        XOR     A
        LD      (GfxOp),A
        CALL    GfxBox                  ; bottom
        LD      A,(R2L)
        LD      (GfxVRow),A
        LD      A,(R2H)
        LD      (GfxVEnd),A
        LD      HL,(R3L)
        CALL    GfxVLineCore
        LD      A,(R2L)
        LD      (GfxVRow),A
        LD      A,(R2H)
        LD      (GfxVEnd),A
        LD      HL,(R4L)
        JP      GfxVLineCore

; DrawPoint: B = pen, R3 = x, R11L = y.
DrawPoint:
        CALL    GfxPenByte
        LD      A,(R11L)
        LD      (GfxArgT),A
        LD      (GfxArgB),A
        LD      HL,(R3L)
        LD      (GfxArgL),HL
        LD      (GfxArgR),HL
        JP      GfxBox

; B = pen -> GfxPatByte (FF/00), fixed pattern, fill op.
GfxPenByte:
        LD      A,B
        OR      A
        JR      Z,GfxPenSet
        LD      A,0FFH
GfxPenSet:
        LD      (GfxPatByte),A
        LD      A,1
        LD      (GfxPatSrc),A
        XOR     A
        LD      (GfxOp),A
        RET

; TestPoint: R3 = x, R11L = y. Carry set if the pixel is set.
TestPoint:
        CALL    MouseHide
        LD      HL,(R3L)
        CALL    GfxClampX
        ADD     HL,HL
        LD      A,(R11L)
        CALL    GfxClampY
        PUSH    HL
        LD      E,A
        LD      D,0
        LD      HL,GfxYStart
        ADD     HL,DE
        LD      A,(HL)
        POP     HL
        JP      GfxReadPixel

; HL < DE (signed) -> carry set.
GfxCmpS16:
        LD      A,H
        XOR     80H
        LD      H,A
        LD      A,D
        XOR     80H
        LD      D,A
        OR      A
        SBC     HL,DE
        RET

; DrawLine: B = pen, R3 = x0, R11L = y0, R4 = x1, R11H = y1 (Bresenham in
; logical coordinates; every logical pixel is drawn as its block).
DrawLine:
        CALL    GfxPenByte
        LD      HL,(R3L)
        CALL    GfxClampX
        LD      (LnX),HL
        LD      HL,(R4L)
        CALL    GfxClampX
        LD      (LnX1),HL
        LD      A,(R11L)
        CALL    GfxClampY
        LD      L,A
        LD      H,0
        LD      (LnY),HL
        LD      A,(R11H)
        CALL    GfxClampY
        LD      L,A
        LD      H,0
        LD      (LnY1),HL
        ; dx = |x1-x0|, sx
        LD      HL,(LnX1)
        LD      DE,(LnX)
        OR      A
        SBC     HL,DE
        LD      DE,1
        BIT     7,H
        JR      Z,GfxLnDx
        LD      DE,0FFFFH
        LD      A,H
        CPL
        LD      H,A
        LD      A,L
        CPL
        LD      L,A
        INC     HL
GfxLnDx:
        LD      (LnDX),HL
        LD      (LnSX),DE
        ; dy = -|y1-y0|, sy
        LD      HL,(LnY1)
        LD      DE,(LnY)
        OR      A
        SBC     HL,DE
        LD      DE,0FFFFH
        BIT     7,H
        JR      NZ,GfxLnDy
        LD      DE,1
        LD      A,H
        CPL
        LD      H,A
        LD      A,L
        CPL
        LD      L,A
        INC     HL
GfxLnDy:
        LD      (LnDY),HL
        LD      (LnSY),DE
        LD      DE,(LnDX)
        ADD     HL,DE
        LD      (LnErr),HL
GfxLnLoop:
        LD      HL,(LnX)
        LD      (GfxArgL),HL
        LD      (GfxArgR),HL
        LD      HL,(LnY)
        LD      A,L
        LD      (GfxArgT),A
        LD      (GfxArgB),A
        CALL    GfxBox
        LD      HL,(LnX)
        LD      DE,(LnX1)
        OR      A
        SBC     HL,DE
        JR      NZ,GfxLnStep
        LD      HL,(LnY)
        LD      DE,(LnY1)
        OR      A
        SBC     HL,DE
        RET     Z
GfxLnStep:
        LD      HL,(LnErr)
        ADD     HL,HL
        LD      (LnE2),HL
        LD      DE,(LnDY)
        CALL    GfxCmpS16               ; e2 < dy ?
        JR      C,GfxLnNoX
        LD      HL,(LnErr)
        LD      DE,(LnDY)
        ADD     HL,DE
        LD      (LnErr),HL
        LD      HL,(LnX)
        LD      DE,(LnSX)
        ADD     HL,DE
        LD      (LnX),HL
GfxLnNoX:
        LD      HL,(LnDX)
        LD      DE,(LnE2)
        CALL    GfxCmpS16               ; dx < e2 ?
        JR      C,GfxLnLoop
        LD      HL,(LnErr)
        LD      DE,(LnDX)
        ADD     HL,DE
        LD      (LnErr),HL
        LD      HL,(LnY)
        LD      DE,(LnSY)
        ADD     HL,DE
        LD      (LnY),HL
        JR      GfxLnLoop

; Tables.
GfxLeftMask:    DB      0FFH,7FH,3FH,1FH,0FH,07H,03H,01H
GfxRightMask:   DB      80H,0C0H,0E0H,0F0H,0F8H,0FCH,0FEH,0FFH
GfxPixMask:     DB      80H,40H,20H,10H,08H,04H,02H,01H
GfxDbl:         DB      00H,03H,0CH,0FH,30H,33H,3CH,3FH
                DB      0C0H,0C3H,0CCH,0CFH,0F0H,0F3H,0FCH,0FFH

        INCLUDE "patterns.inc"

; State.
CurPattern:     DW      0
GfxY:           DB      0
GfxX0:          DW      0
GfxX1:          DW      0
GfxE0:          DB      0
GfxE1:          DB      0
GfxOp:          DB      0
GfxLm:          DB      0
GfxRm:          DB      0
GfxPatSrc:      DB      0
GfxPatByte:     DB      0
GfxArgT:        DB      0
GfxArgB:        DB      0
GfxArgL:        DW      0
GfxArgR:        DW      0
GfxRowCur:      DB      0
GfxRowEnd:      DB      0
GfxVPat:        DB      0
GfxVRow:        DB      0
GfxVEnd:        DB      0
LnX:            DW      0
LnY:            DW      0
LnX1:           DW      0
LnY1:           DW      0
LnDX:           DW      0
LnDY:           DW      0
LnSX:           DW      0
LnSY:           DW      0
LnErr:          DW      0
LnE2:           DW      0
GfxYStart:      DS      202

        IFDEF GFX_SELFTEST
        INCLUDE "gfxscene.inc"

; Run the generated scene, then copy the 80x240 screen to a test-only buffer.
; GEOS_SELFTEST+5 = 0 pass, 9 = a TestPoint result was wrong.
GfxSelfTest:
        XOR     A
        LD      (GEOS_SELFTEST+5),A
        LD      IX,GfxScene
GfxStLoop:
        LD      A,(IX+0)
        CP      9
        JR      Z,GfxStDone
        LD      B,(IX+1)
        LD      A,(IX+2)
        LD      (R2L),A
        LD      A,(IX+3)
        LD      (R2H),A
        LD      A,(IX+0)
        CP      7
        JR      Z,GfxStSetLineRegs
        CP      4                       ; HorizontalLine uses R11L for y
        JR      Z,GfxStSetPointY
        CP      8                       ; DrawPoint uses R11L for y
        JR      Z,GfxStSetPointY
        CP      10                      ; TestPoint uses R11L for y
        JR      NZ,GfxStR11Done
GfxStSetPointY:
        LD      A,(IX+2)
        LD      (R11L),A
        JR      GfxStR11Done
GfxStSetLineRegs:
        LD      A,(IX+2)
        LD      (R11L),A
        LD      A,(IX+3)
        LD      (R11H),A
GfxStR11Done:
        LD      L,(IX+4)
        LD      H,(IX+5)
        LD      (R3L),HL
        LD      L,(IX+6)
        LD      H,(IX+7)
        LD      (R4L),HL
        LD      A,(IX+0)
        LD      DE,GfxStOps
        LD      L,A
        LD      H,0
        ADD     HL,HL
        ADD     HL,DE
        LD      E,(HL)
        INC     HL
        LD      D,(HL)
        EX      DE,HL
        LD      DE,GfxStNext
        PUSH    DE
        JP      (HL)
GfxStNext:
        LD      E,0
        RL      E                       ; E = carry from TestPoint
        LD      A,(IX+0)
        CP      10
        JR      NZ,GfxStAdv
        LD      A,E
        CP      (IX+1)
        JR      Z,GfxStAdv
        LD      A,9
        LD      (GEOS_SELFTEST+5),A
GfxStAdv:
        LD      DE,8
        ADD     IX,DE
        JR      GfxStLoop
GfxStDone:
        LD      A,5
        LD      (R1H),A
        CALL    GetScanLine
        LD      HL,(R5L)
        LD      DE,4
        ADD     HL,DE
        LD      (HL),0AAH
        LD      A,5
        LD      (R2L),A
        LD      (R2H),A
        LD      HL,32
        LD      (R3L),HL
        LD      HL,39
        LD      (R4L),HL
        CALL    ImprintRectangle
        LD      B,0
        CALL    SetPattern
        CALL    Rectangle
        CALL    RecoverRectangle
        LD      HL,32
        LD      (R3L),HL
        LD      A,5
        LD      (R11L),A
        CALL    TestPoint
        JP      NC,GfxStBufferFail
        LD      HL,33
        LD      (R3L),HL
        CALL    TestPoint
        JP      C,GfxStBufferFail
        LD      A,5
        LD      (R1H),A
        CALL    GetScanLine
        LD      HL,(R5L)
        LD      DE,4
        ADD     HL,DE
        LD      (HL),0
        LD      A,5
        LD      (R2L),A
        LD      (R2H),A
        LD      HL,32
        LD      (R3L),HL
        LD      HL,39
        LD      (R4L),HL
        CALL    ImprintRectangle

        XOR     A
        LD      (R2L),A
        LD      (R2H),A
        LD      HL,0
        LD      (R3L),HL
        LD      HL,23
        LD      (R4L),HL
        CALL    ImprintRectangle
        CALL    i_BitmapUp
        DW      GfxStBitmap
        DB      0,0,3,1
        LD      HL,0
        LD      (R3L),HL
        XOR     A
        LD      (R11L),A
        CALL    TestPoint
        JP      C,GfxStBufferFail
        LD      HL,1
        LD      (R3L),HL
        XOR     A
        LD      (R11L),A
        CALL    TestPoint
        JP      NC,GfxStBufferFail
        LD      HL,9
        LD      (R3L),HL
        CALL    TestPoint
        JP      NC,GfxStBufferFail
        LD      HL,17
        LD      (R3L),HL
        CALL    TestPoint
        JP      NC,GfxStBufferFail
        XOR     A
        LD      (R2L),A
        LD      (R2H),A
        LD      HL,0
        LD      (R3L),HL
        LD      HL,23
        LD      (R4L),HL
        CALL    RecoverRectangle

        LD      A,6
        LD      (R2L),A
        LD      (R2H),A
        LD      HL,32
        LD      (R3L),HL
        LD      HL,39
        LD      (R4L),HL
        CALL    ImprintRectangle
        LD      HL,GfxStClipBitmap
        LD      (R0L),HL
        LD      A,4
        LD      (R1L),A
        LD      A,6
        LD      (R1H),A
        LD      A,1
        LD      (R2L),A
        LD      (R2H),A
        LD      (R11L),A
        LD      (R11H),A
        LD      HL,0
        LD      (R12L),HL
        CALL    BitmapClip
        LD      HL,32
        LD      (R3L),HL
        LD      A,6
        LD      (R11L),A
        CALL    TestPoint
        JP      C,GfxStBufferFail
        LD      HL,33
        LD      (R3L),HL
        CALL    TestPoint
        JP      NC,GfxStBufferFail
        LD      A,6
        LD      (R2L),A
        LD      (R2H),A
        LD      HL,32
        LD      (R3L),HL
        LD      HL,39
        LD      (R4L),HL
        CALL    RecoverRectangle

        CALL    GfxStSpriteTest
        JR      GfxStRestore
GfxStBufferFail:
        LD      A,9
        LD      (GEOS_SELFTEST+5),A
GfxStRestore:
        CALL    ProcessMouse
        LD      HL,GFX_TEST_CAPTURE
        LD      D,0
GfxRbRow:
        LD      A,D
        OUT     (PORT_GFX_Y),A
        LD      E,0
GfxRbByte:
        LD      A,E
        OUT     (PORT_GFX_X),A
        IN      A,(PORT_GFX_DATA)
        LD      (HL),A
        INC     HL
        INC     E
        LD      A,E
        CP      80
        JR      NZ,GfxRbByte
        INC     D
        LD      A,D
        CP      240
        JR      NZ,GfxRbRow
        RET

GfxStSpriteTest:
        LD      A,239
        OUT     (PORT_GFX_Y),A
        LD      A,79
        OUT     (PORT_GFX_X),A
        IN      A,(PORT_GFX_DATA)
        LD      (GfxStSpriteByte),A

        LD      HL,GfxStSpriteBits
        LD      (R4L),HL
        XOR     A
        LD      (R3L),A
        CALL    DrawSprite
        LD      HL,319
        LD      (R4L),HL
        LD      A,199
        LD      (R5L),A
        CALL    PosSprite
        XOR     A
        LD      (R3L),A
        CALL    EnablSprite

        LD      A,239
        OUT     (PORT_GFX_Y),A
        LD      A,79
        OUT     (PORT_GFX_X),A
        IN      A,(PORT_GFX_DATA)
        AND     02H
        JP      Z,GfxStBufferFail

        XOR     A
        LD      (R3L),A
        CALL    DisablSprite
        LD      A,239
        OUT     (PORT_GFX_Y),A
        LD      A,79
        OUT     (PORT_GFX_X),A
        IN      A,(PORT_GFX_DATA)
        LD      HL,GfxStSpriteByte
        CP      (HL)
        JP      NZ,GfxStBufferFail
        RET

GfxStSpriteByte: DB 0
GfxStSpriteBits: DB 080H
                 DS 63

GfxStOps:       DW      SetPattern,Rectangle,FrameRectangle,InvertRectangle
                DW      HorizontalLine,InvertLine,VerticalLine,DrawLine
                DW      DrawPoint,GfxStDone,TestPoint
                DW      GfxStMpos,GfxStMoff,ProcessMouse,GfxStMphys
                DW      GfxStTxMode,GfxStTxPos,PutChar,GfxStTxWin,GfxStPStr,GfxStTxSz

GfxStTxMode:
        LD      A,B
        LD      (currentMode),A
        RET
GfxStTxPos:
        LD      HL,(R3L)
        LD      (R11L),HL
        LD      A,(R2L)
        LD      (R1H),A
        RET
GfxStTxWin:
        LD      A,(R2L)
        LD      (windowTop),A
        LD      A,(R2H)
        LD      (windowBottom),A
        LD      HL,(R3L)
        LD      (leftMargin),HL
        LD      HL,(R4L)
        LD      (rightMargin),HL
        RET
GfxStPStr:
        LD      HL,GfxStStr
        LD      DE,(R3L)
        ADD     HL,DE
        LD      (R0L),HL
        JP      PutString
; GetCharWidth and GetRealSize against the expected values in the scene.
GfxStTxSz:
        CALL    GetCharWidth
        CP      (IX+2)
        JR      NZ,GfxStTxBad
        LD      B,(IX+1)
        LD      C,(IX+3)
        CALL    GetRealSize
        LD      A,B
        CP      (IX+4)
        JR      NZ,GfxStTxBad
        LD      A,C
        CP      (IX+6)
        RET     Z
GfxStTxBad:
        LD      A,8
        LD      (GEOS_SELFTEST+5),A
        RET

GfxStMpos:
        LD      HL,(R3L)
        LD      A,(R2L)
        CALL    MouseSetPos
        CALL    MouseUp
        JP      ProcessMouse
GfxStMoff:
        JP      MouseOff
GfxStMphys:
        LD      HL,(R3L)
        LD      (MsPX),HL
        LD      A,(R2L)
        LD      (MsPY),A
        CALL    MouseUp
        JP      ProcessMouse
GfxStBitmap:    DB      0DDH,3,055H
GfxStClipBitmap: DB     081H,0AAH,081H,055H,081H,0CCH
        ENDIF
