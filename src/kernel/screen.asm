; Logical-resolution front/back buffers for GEOS scanline and save services.
; Each buffer is 40 bytes x 200 rows; the display backend expands pixels.

GFX_ROW_BYTES    EQU 40
GFX_ROW_COUNT    EQU 200
GFX_BUFFER_SIZE  EQU GFX_ROW_BYTES*GFX_ROW_COUNT
GFX_BUFFER_DELTA EQU GFX_BACK-GFX_SHADOW

GfxScreenInit:
        LD      HL,GFX_SHADOW
        LD      DE,GFX_SHADOW+1
        LD      BC,GFX_BUFFER_SIZE-1
        XOR     A
        LD      (HL),A
        LDIR
        LD      HL,GFX_BACK
        LD      DE,GFX_BACK+1
        LD      BC,GFX_BUFFER_SIZE-1
        XOR     A
        LD      (HL),A
        LDIR
        RET

; A = logical row, return HL = front-buffer row pointer.
GfxLogicalRowAddress:
        CALL    GfxCalcRow40
        LD      DE,GFX_SHADOW
        ADD     HL,DE
        RET

; A = logical row, return HL = row offset (40 bytes per row).
GfxCalcRow40:
        LD      L,A
        LD      H,0
        ADD     HL,HL
        ADD     HL,HL
        ADD     HL,HL
        LD      D,H
        LD      E,L
        ADD     HL,HL
        ADD     HL,HL
        ADD     HL,DE
        RET

; GfxRow calls this after writing one physical byte. Collapse each doubled
; pair of physical pixels into one logical pixel in the front buffer.
GfxMirrorByte:
        LD      (GfxMirrorVal),A
        LD      A,D
        LD      (GfxMirrorCol),A
        PUSH    AF
        PUSH    BC
        PUSH    DE
        PUSH    HL

        LD      A,(GfxY)
        LD      E,A
        LD      D,0
        LD      HL,GFX_PHYSROW
        ADD     HL,DE
        LD      A,(HL)
        CALL    GfxLogicalRowAddress
        LD      A,(GfxMirrorCol)
        SRL     A
        LD      E,A
        LD      D,0
        ADD     HL,DE

        LD      A,(GfxMirrorVal)
        AND     0AAH
        SRL     A
        LD      B,0
        LD      C,4
GfxMirrorPack:
        SLA     B
        BIT     6,A
        JR      Z,GfxMirrorPackNext
        INC     B
GfxMirrorPackNext:
        ADD     A,A
        ADD     A,A
        DEC     C
        JR      NZ,GfxMirrorPack
        LD      A,(GfxMirrorCol)
        AND     1
        JR      NZ,GfxMirrorLowNibble
        LD      A,B
        RLCA
        RLCA
        RLCA
        RLCA
        AND     0F0H
        LD      C,A
        LD      A,(HL)
        AND     00FH
        OR      C
        LD      (HL),A
        JR      GfxMirrorDone
GfxMirrorLowNibble:
        LD      A,(HL)
        AND     0F0H
        LD      C,A
        LD      A,B
        OR      C
        LD      (HL),A
GfxMirrorDone:
        POP     HL
        POP     DE
        POP     BC
        POP     AF
        RET

; R1H = logical scanline. Return R5/R6 = front/back row pointers.
GetScanLine:
        LD      A,(R1H)
        CALL    GfxClampY
        CALL    GfxLogicalRowAddress
        LD      (R5L),HL
        LD      DE,GFX_BUFFER_DELTA
        ADD     HL,DE
        LD      (R6L),HL
        RET

RecoverRectangle:
        CALL    ScreenPrepareRect
        RET     C
        CALL    MouseHide
        LD      A,1
        LD      (ScrCopyMode),A
        JP      ScreenCopyRect

ImprintRectangle:
        CALL    ScreenPrepareRect
        RET     C
        CALL    MouseHide
        XOR     A
        LD      (ScrCopyMode),A
        JP      ScreenCopyRect

SaveScreen:
        CALL    ScreenSetFullRect
        CALL    ScreenPrepareRect
        RET     C
        CALL    MouseHide
        LD      A,2
        LD      (ScrCopyMode),A
        JP      ScreenCopyRect

RecoverScreen:
        CALL    ScreenSetFullRect
        JP      RecoverRectangle

ScreenSetFullRect:
        XOR     A
        LD      (R2L),A
        LD      (R3L),A
        LD      (R3H),A
        LD      HL,319
        LD      (R4L),HL
        LD      A,199
        LD      (R2H),A
        RET

; Convert the requested inclusive logical rectangle to byte columns and masks.
ScreenPrepareRect:
        LD      A,(R2L)
        CALL    GfxClampY
        LD      (ScrY),A
        LD      A,(R2H)
        CALL    GfxClampY
        LD      (ScrYEnd),A
        LD      HL,(R3L)
        CALL    GfxClampX
        CALL    GfxSplitX
        LD      E,A
        LD      A,L
        LD      (ScrColStart),A
        LD      D,0
        LD      HL,GfxLeftMask
        ADD     HL,DE
        LD      A,(HL)
        LD      (ScrLeftMask),A
        LD      HL,(R4L)
        CALL    GfxClampX
        CALL    GfxSplitX
        LD      E,A
        LD      A,L
        LD      (ScrColEnd),A
        LD      D,0
        LD      HL,GfxRightMask
        ADD     HL,DE
        LD      A,(HL)
        LD      (ScrRightMask),A
        LD      A,(ScrColEnd)
        LD      HL,ScrColStart
        CP      (HL)
        JR      C,ScreenEmptyRect
        LD      A,(ScrYEnd)
        LD      HL,ScrY
        CP      (HL)
        JR      C,ScreenEmptyRect
        OR      A
        RET
ScreenEmptyRect:
        SCF
        RET

; Copy mode 0: front -> screen/back; 1: back -> screen/front;
; 2: screen -> front/back.
ScreenCopyRect:
        LD      A,(ScrY)
        LD      (ScrRow),A
ScrRowLoop:
        LD      A,(ScrRow)
        CALL    GfxLogicalRowAddress
        LD      (ScrFrontRow),HL
        LD      DE,GFX_BUFFER_DELTA
        ADD     HL,DE
        LD      (ScrBackRow),HL
        LD      A,(ScrColStart)
        LD      (ScrCol),A
ScrColLoop:
        CALL    ScreenGetMask
        LD      A,(ScrCopyMode)
        OR      A
        JR      Z,ScrCopyFront
        CP      1
        JR      Z,ScrCopyBack
        CALL    ScreenReadLogicalByte
        CALL    ScreenStoreBoth
        JR      ScrNextCol
ScrCopyFront:
        CALL    ScreenLoadFront
        LD      A,(ScrValue)
        LD      (ScrRenderValue),A
        CALL    ScreenLoadBack
        LD      A,(ScrValue)
        LD      B,A
        LD      A,(ScrRenderValue)
        CALL    ScreenMerge
        LD      (ScrValue),A
        CALL    ScreenStoreBack
        LD      A,(ScrRenderValue)
        LD      (ScrValue),A
        CALL    ScreenRenderByte
        JR      ScrNextCol
ScrCopyBack:
        CALL    ScreenLoadBack
        LD      A,(ScrValue)
        LD      (ScrRenderValue),A
        CALL    ScreenLoadFront
        LD      A,(ScrValue)
        LD      B,A
        LD      A,(ScrRenderValue)
        CALL    ScreenMerge
        LD      (ScrValue),A
        CALL    ScreenStoreFront
        CALL    ScreenRenderByte
ScrNextCol:
        LD      A,(ScrCol)
        LD      HL,ScrColEnd
        CP      (HL)
        JR      Z,ScrNextRow
        INC     A
        LD      (ScrCol),A
        JR      ScrColLoop
ScrNextRow:
        LD      A,(ScrRow)
        LD      HL,ScrYEnd
        CP      (HL)
        RET     Z
        INC     A
        LD      (ScrRow),A
        JP      ScrRowLoop

; A = source byte, B = destination byte. Return merged byte in A.
ScreenMerge:
        LD      C,A
        LD      A,(ScrMask)
        AND     C
        LD      C,A
        LD      A,(ScrMask)
        CPL
        AND     B
        OR      C
        RET

ScreenGetMask:
        LD      A,0FFH
        LD      (ScrMask),A
        LD      A,(ScrCol)
        LD      HL,ScrColStart
        CP      (HL)
        JR      NZ,ScrMaskRight
        LD      A,(ScrLeftMask)
        LD      (ScrMask),A
ScrMaskRight:
        LD      A,(ScrCol)
        LD      HL,ScrColEnd
        CP      (HL)
        RET     NZ
        LD      A,(ScrMask)
        LD      B,A
        LD      A,(ScrRightMask)
        AND     B
        LD      (ScrMask),A
        RET

ScreenReadLogicalByte:
        LD      A,(ScrRow)
        LD      E,A
        LD      D,0
        LD      HL,GfxYStart
        ADD     HL,DE
        LD      A,(HL)
        OUT     (PORT_GFX_Y),A
        LD      A,(ScrCol)
        ADD     A,A
        LD      (ScrPhysCol),A
        OUT     (PORT_GFX_X),A
        IN      A,(PORT_GFX_DATA)
        CALL    ScreenCollapseByte
        LD      A,B
        RLCA
        RLCA
        RLCA
        RLCA
        LD      (ScrValue),A
        LD      A,(ScrPhysCol)
        INC     A
        OUT     (PORT_GFX_X),A
        IN      A,(PORT_GFX_DATA)
        CALL    ScreenCollapseByte
        LD      A,(ScrValue)
        OR      B
        LD      (ScrValue),A
        RET

; A = doubled physical pixels, return the collapsed four-bit value in B.
ScreenCollapseByte:
        AND     0AAH
        SRL     A
        LD      B,0
        LD      C,4
ScreenCollapseLoop:
        SLA     B
        BIT     6,A
        JR      Z,ScreenCollapseNext
        INC     B
ScreenCollapseNext:
        ADD     A,A
        ADD     A,A
        DEC     C
        JR      NZ,ScreenCollapseLoop
        RET

ScreenLoadFront:
        LD      HL,(ScrFrontRow)
        JR      ScreenLoadByte

ScreenLoadBack:
        LD      HL,(ScrBackRow)
ScreenLoadByte:
        LD      A,(ScrCol)
        LD      E,A
        LD      D,0
        ADD     HL,DE
        LD      A,(HL)
        LD      (ScrValue),A
        RET

ScreenStoreBoth:
        CALL    ScreenStoreFront
        JP      ScreenStoreBack

ScreenStoreFront:
        LD      HL,(ScrFrontRow)
        JR      ScreenStoreByte

ScreenStoreBack:
        LD      HL,(ScrBackRow)
ScreenStoreByte:
        LD      A,(ScrCol)
        LD      E,A
        LD      D,0
        ADD     HL,DE
        LD      A,(ScrValue)
        LD      (HL),A
        RET

ScreenRenderByte:
        LD      A,(ScrValue)
        LD      (GfxPatByte),A
        LD      A,1
        LD      (GfxPatSrc),A
        XOR     A
        LD      (GfxOp),A
        LD      A,(ScrRow)
        LD      (GfxArgT),A
        LD      (GfxArgB),A
        LD      A,(ScrCol)
        LD      L,A
        LD      H,0
        ADD     HL,HL
        ADD     HL,HL
        ADD     HL,HL
        LD      (GfxArgL),HL
        LD      DE,7
        ADD     HL,DE
        LD      (GfxArgR),HL
        JP      GfxBox

GfxMirrorVal:  DB 0
GfxMirrorCol:  DB 0
ScrY:          DB 0
ScrYEnd:       DB 0
ScrRow:        DB 0
ScrCol:        DB 0
ScrPhysCol:    DB 0
ScrColStart:   DB 0
ScrColEnd:     DB 0
ScrLeftMask:   DB 0
ScrRightMask:  DB 0
ScrMask:       DB 0
ScrValue:      DB 0
ScrRenderValue: DB 0
ScrCopyMode:   DB 0
ScrFrontRow:   DW 0
ScrBackRow:    DW 0
