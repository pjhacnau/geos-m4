; Software replacement for the GEOS hardware-sprite calls. Sprite pixels are
; overlaid at native 24x21 physical size; zero bits are transparent.

SpriteInit:
        XOR     A
        LD      (SpriteEnabled),A
        LD      (SpriteShown),A
        RET

DrawSprite:
        LD      A,(R3L)
        CALL    SpriteValidate
        RET     C
        LD      (SpriteIndex),A
        CALL    MouseHide
        LD      HL,(R4L)
        LD      (SpriteSource),HL
        LD      A,(SpriteIndex)
        CALL    SpriteDataAddress
        EX      DE,HL
        LD      HL,(SpriteSource)
        LD      BC,64
        LDIR
        JP      SpriteRefresh

PosSprite:
        LD      A,(R3L)
        CALL    SpriteValidate
        RET     C
        LD      (SpriteIndex),A
        CALL    MouseHide
        LD      HL,(R4L)
        CALL    GfxClampX
        LD      (SpriteTempX),HL
        LD      A,(SpriteIndex)
        CALL    SpriteXAddress
        LD      DE,(SpriteTempX)
        LD      (HL),E
        INC     HL
        LD      (HL),D
        LD      A,(R5L)
        CALL    GfxClampY
        LD      B,A
        LD      A,(SpriteIndex)
        CALL    SpriteYAddress
        LD      (HL),B
        JP      SpriteRefresh

EnablSprite:
        LD      A,(R3L)
        CALL    SpriteValidate
        RET     C
        LD      (SpriteIndex),A
        CALL    MouseHide
        CALL    SpriteGetMask
        LD      B,A
        LD      A,(SpriteEnabled)
        OR      B
        LD      (SpriteEnabled),A
        JP      SpriteRefresh

DisablSprite:
        LD      A,(R3L)
        CALL    SpriteValidate
        RET     C
        LD      (SpriteIndex),A
        CALL    MouseHide
        CALL    SpriteGetMask
        CPL
        LD      B,A
        LD      A,(SpriteEnabled)
        AND     B
        LD      (SpriteEnabled),A
        JP      SpriteRefresh

SpriteValidate:
        CP      8
        JR      C,SpriteValid
        LD      A,0FFH
        LD      (GEOS_ERROR_CODE),A
        SCF
        RET
SpriteValid:
        OR      A
        RET

; Repaint enabled sprites, then put the GEOS mouse pointer back on top.
SpriteRefresh:
        CALL    SpriteShowEnabled
        LD      A,(MOUSEON)
        BIT     MOUSEON_BIT,A
        RET     Z
        JP      MouseShow

SpriteShowEnabled:
        XOR     A
        LD      (SpriteLoopIndex),A
SpriteShowLoop:
        LD      A,(SpriteLoopIndex)
        LD      (SpriteIndex),A
        CALL    SpriteGetMask
        LD      B,A
        LD      A,(SpriteEnabled)
        AND     B
        JR      Z,SpriteShowNext
        LD      A,(SpriteShown)
        AND     B
        CALL    Z,SpriteDrawOne
SpriteShowNext:
        LD      A,(SpriteLoopIndex)
        INC     A
        LD      (SpriteLoopIndex),A
        CP      8
        JR      C,SpriteShowLoop
        RET

; Reverse draw order so overlapping sprites restore their original underlay.
SpriteHideAll:
        LD      A,7
        LD      (SpriteLoopIndex),A
SpriteHideLoop:
        LD      A,(SpriteLoopIndex)
        LD      (SpriteIndex),A
        CALL    SpriteGetMask
        LD      B,A
        LD      A,(SpriteShown)
        AND     B
        CALL    NZ,SpriteRestoreOne
        LD      A,(SpriteLoopIndex)
        OR      A
        RET     Z
        DEC     A
        LD      (SpriteLoopIndex),A
        JR      SpriteHideLoop

SpriteDrawOne:
        CALL    SpriteCalcGeometry
        CALL    SpriteSaveBackground
        CALL    SpritePaintPixels
        CALL    SpriteGetMask
        LD      B,A
        LD      A,(SpriteShown)
        OR      B
        LD      (SpriteShown),A
        RET

SpriteRestoreOne:
        CALL    SpriteCalcGeometry
        CALL    SpriteRestoreBackground
        CALL    SpriteGetMask
        CPL
        LD      B,A
        LD      A,(SpriteShown)
        AND     B
        LD      (SpriteShown),A
        RET

SpriteCalcGeometry:
        LD      A,(SpriteIndex)
        CALL    SpriteXAddress
        LD      E,(HL)
        INC     HL
        LD      D,(HL)
        EX      DE,HL
        CALL    GfxClampX
        ADD     HL,HL
        LD      (SpritePhysX),HL
        CALL    GfxSplitX
        LD      A,L
        LD      (SpriteStartCol),A

        LD      HL,(SpritePhysX)
        LD      DE,23
        ADD     HL,DE
        LD      DE,640
        OR      A
        SBC     HL,DE
        JR      C,SpriteEndXValid
        LD      HL,639
        JR      SpriteEndXReady
SpriteEndXValid:
        ADD     HL,DE
SpriteEndXReady:
        CALL    GfxSplitX
        LD      A,L
        LD      B,A
        LD      A,(SpriteStartCol)
        CPL
        INC     A
        ADD     A,B
        INC     A
        LD      (SpriteByteCount),A

        LD      A,(SpriteIndex)
        CALL    SpriteYAddress
        LD      A,(HL)
        CALL    GfxClampY
        LD      E,A
        LD      D,0
        LD      HL,GfxYStart
        ADD     HL,DE
        LD      A,(HL)
        LD      (SpritePhysY),A
        LD      B,A
        LD      A,240
        SUB     B
        CP      21
        JR      C,SpriteRowsClipped
        LD      A,21
SpriteRowsClipped:
        LD      (SpriteRowCount),A
        LD      A,(SpriteIndex)
        CALL    SpriteSaveAddress
        LD      (SpriteSavePtr),HL
        LD      A,(SpriteIndex)
        CALL    SpriteDataAddress
        LD      (SpriteDataPtr),HL
        RET

SpriteSaveBackground:
        XOR     A
        LD      (SpriteRow),A
        LD      HL,(SpriteSavePtr)
        LD      (SpriteSaveRowPtr),HL
SpriteSaveRowLoop:
        LD      A,(SpriteRow)
        LD      B,A
        LD      A,(SpritePhysY)
        ADD     A,B
        OUT     (PORT_GFX_Y),A
        LD      A,(SpriteStartCol)
        LD      (SpriteCol),A
        XOR     A
        LD      (SpriteColIndex),A
        LD      HL,(SpriteSaveRowPtr)
SpriteSaveColLoop:
        LD      A,(SpriteCol)
        OUT     (PORT_GFX_X),A
        IN      A,(PORT_GFX_DATA)
        LD      (HL),A
        INC     HL
        LD      A,(SpriteCol)
        INC     A
        LD      (SpriteCol),A
        LD      A,(SpriteColIndex)
        INC     A
        LD      (SpriteColIndex),A
        LD      B,A
        LD      A,(SpriteByteCount)
        CP      B
        JR      NZ,SpriteSaveColLoop
        LD      HL,(SpriteSaveRowPtr)
        LD      DE,4
        ADD     HL,DE
        LD      (SpriteSaveRowPtr),HL
        LD      A,(SpriteRow)
        INC     A
        LD      (SpriteRow),A
        LD      B,A
        LD      A,(SpriteRowCount)
        CP      B
        JR      NZ,SpriteSaveRowLoop
        RET

SpriteRestoreBackground:
        XOR     A
        LD      (SpriteRow),A
        LD      HL,(SpriteSavePtr)
        LD      (SpriteSaveRowPtr),HL
SpriteRestoreRowLoop:
        LD      A,(SpriteRow)
        LD      B,A
        LD      A,(SpritePhysY)
        ADD     A,B
        OUT     (PORT_GFX_Y),A
        LD      A,(SpriteStartCol)
        LD      (SpriteCol),A
        XOR     A
        LD      (SpriteColIndex),A
        LD      HL,(SpriteSaveRowPtr)
SpriteRestoreColLoop:
        LD      A,(SpriteCol)
        OUT     (PORT_GFX_X),A
        LD      A,(HL)
        OUT     (PORT_GFX_DATA),A
        INC     HL
        LD      A,(SpriteCol)
        INC     A
        LD      (SpriteCol),A
        LD      A,(SpriteColIndex)
        INC     A
        LD      (SpriteColIndex),A
        LD      B,A
        LD      A,(SpriteByteCount)
        CP      B
        JR      NZ,SpriteRestoreColLoop
        LD      HL,(SpriteSaveRowPtr)
        LD      DE,4
        ADD     HL,DE
        LD      (SpriteSaveRowPtr),HL
        LD      A,(SpriteRow)
        INC     A
        LD      (SpriteRow),A
        LD      B,A
        LD      A,(SpriteRowCount)
        CP      B
        JR      NZ,SpriteRestoreRowLoop
        RET

SpritePaintPixels:
        XOR     A
        LD      (SpriteRow),A
        LD      HL,(SpriteDataPtr)
        LD      (SpriteSourceRowPtr),HL
SpritePaintRowLoop:
        LD      A,(SpritePhysY)
        LD      B,A
        LD      A,(SpriteRow)
        ADD     A,B
        LD      (SpriteDestY),A
        OUT     (PORT_GFX_Y),A
        LD      HL,(SpriteSourceRowPtr)
        LD      (SpriteSourcePtr),HL
        LD      A,080H
        LD      (SpriteSourceMask),A
        XOR     A
        LD      (SpritePixel),A
        LD      HL,(SpritePhysX)
        LD      (SpriteDestX),HL
SpritePixelLoop:
        LD      HL,(SpriteSourcePtr)
        LD      A,(HL)
        LD      B,A
        LD      A,(SpriteSourceMask)
        AND     B
        JR      Z,SpriteAdvanceSource
        LD      HL,(SpriteDestX)
        LD      DE,640
        OR      A
        SBC     HL,DE
        CALL    C,SpriteSetPixel
SpriteAdvanceSource:
        LD      A,(SpriteSourceMask)
        SRL     A
        JR      NZ,SpriteKeepSourceByte
        LD      A,080H
        LD      (SpriteSourceMask),A
        LD      HL,(SpriteSourcePtr)
        INC     HL
        LD      (SpriteSourcePtr),HL
        JR      SpriteAdvancePixel
SpriteKeepSourceByte:
        LD      (SpriteSourceMask),A
SpriteAdvancePixel:
        LD      HL,(SpriteDestX)
        INC     HL
        LD      (SpriteDestX),HL
        LD      A,(SpritePixel)
        INC     A
        LD      (SpritePixel),A
        CP      24
        JR      NZ,SpritePixelLoop
        LD      HL,(SpriteSourceRowPtr)
        LD      DE,3
        ADD     HL,DE
        LD      (SpriteSourceRowPtr),HL
        LD      A,(SpriteRow)
        INC     A
        LD      (SpriteRow),A
        LD      B,A
        LD      A,(SpriteRowCount)
        CP      B
        JR      NZ,SpritePaintRowLoop
        RET

SpriteSetPixel:
        LD      HL,(SpriteDestX)
        CALL    GfxSplitX
        LD      (SpriteBitOffset),A
        LD      A,L
        LD      (SpriteDestCol),A
        LD      A,(SpriteBitOffset)
        LD      E,A
        LD      D,0
        LD      HL,GfxPixMask
        ADD     HL,DE
        LD      C,(HL)
        LD      A,(SpriteDestCol)
        OUT     (PORT_GFX_X),A
        IN      A,(PORT_GFX_DATA)
        OR      C
        OUT     (PORT_GFX_DATA),A
        RET

SpriteGetMask:
        LD      A,(SpriteIndex)
        LD      E,A
        LD      D,0
        LD      HL,SpriteBitMasks
        ADD     HL,DE
        LD      A,(HL)
        RET

SpriteDataAddress:
        LD      E,A
        LD      D,0
        LD      HL,SpriteDataTable
        ADD     HL,DE
        ADD     HL,DE
        LD      E,(HL)
        INC     HL
        LD      D,(HL)
        EX      DE,HL
        RET

SpriteSaveAddress:
        LD      E,A
        LD      D,0
        LD      HL,SpriteSaveTable
        ADD     HL,DE
        ADD     HL,DE
        LD      E,(HL)
        INC     HL
        LD      D,(HL)
        EX      DE,HL
        RET

SpriteXAddress:
        LD      E,A
        LD      D,0
        LD      HL,SpriteXTable
        ADD     HL,DE
        ADD     HL,DE
        LD      E,(HL)
        INC     HL
        LD      D,(HL)
        EX      DE,HL
        RET

SpriteYAddress:
        LD      E,A
        LD      D,0
        LD      HL,SpriteYTable
        ADD     HL,DE
        ADD     HL,DE
        LD      E,(HL)
        INC     HL
        LD      D,(HL)
        EX      DE,HL
        RET

SpriteDataTable:
        DW      SpriteData+0*64,SpriteData+1*64,SpriteData+2*64,SpriteData+3*64
        DW      SpriteData+4*64,SpriteData+5*64,SpriteData+6*64,SpriteData+7*64
SpriteSaveTable:
        DW      SpriteSave+0*84,SpriteSave+1*84,SpriteSave+2*84,SpriteSave+3*84
        DW      SpriteSave+4*84,SpriteSave+5*84,SpriteSave+6*84,SpriteSave+7*84
SpriteXTable:
        DW      SpritePosX+0,SpritePosX+2,SpritePosX+4,SpritePosX+6
        DW      SpritePosX+8,SpritePosX+10,SpritePosX+12,SpritePosX+14
SpriteYTable:
        DW      SpritePosY+0,SpritePosY+1,SpritePosY+2,SpritePosY+3
        DW      SpritePosY+4,SpritePosY+5,SpritePosY+6,SpritePosY+7
SpriteBitMasks:
        DB      1,2,4,8,16,32,64,128

SpriteData:       DS 8*64
SpriteSave:       DS 8*84
SpritePosX:       DS 16
SpritePosY:       DS 8
SpriteEnabled:    DB 0
SpriteShown:      DB 0
SpriteSnapshotEnd:
SpriteIndex:      DB 0
SpriteLoopIndex:  DB 0
SpriteSource:     DW 0
SpriteTempX:      DW 0
SpritePhysX:      DW 0
SpritePhysY:      DB 0
SpriteStartCol:   DB 0
SpriteByteCount:  DB 0
SpriteRowCount:   DB 0
SpriteRow:        DB 0
SpriteCol:        DB 0
SpriteColIndex:   DB 0
SpriteSavePtr:    DW 0
SpriteSaveRowPtr: DW 0
SpriteDataPtr:    DW 0
SpriteSourceRowPtr: DW 0
SpriteSourcePtr:  DW 0
SpriteSourceMask: DB 0
SpritePixel:      DB 0
SpriteDestX:      DW 0
SpriteDestY:      DB 0
SpriteDestCol:    DB 0
SpriteBitOffset:  DB 0
