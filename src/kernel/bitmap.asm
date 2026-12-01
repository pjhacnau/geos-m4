; GEOS bitmap decoder and logical-screen bitmap services.
; Bitmap rows use the GEOS packet encoding: 01-7F repeats the following byte,
; 80-DB introduce literal runs, and DC-FF repeat a prior source block.

BitmapUp:
        XOR     A
        LD      (BmpCallback),A
        CALL    BitmapInit
        LD      A,(R2L)
        LD      (BmpVisibleWidth),A
        LD      A,(R2H)
        LD      (BmpRowsLeft),A
BmpUpRow:
        LD      A,(BmpRowsLeft)
        OR      A
        RET     Z
        LD      A,(BmpVisibleWidth)
        LD      (BmpCount),A
        XOR     A
        LD      (BmpDestByte),A
BmpUpByte:
        LD      A,(BmpCount)
        OR      A
        JR      Z,BmpUpNextRow
        CALL    BmpNext
        CALL    BmpDrawByte
        LD      HL,BmpCount
        DEC     (HL)
        LD      HL,BmpDestByte
        INC     (HL)
        JR      BmpUpByte
BmpUpNextRow:
        LD      A,(BmpRowsLeft)
        OR      A
        RET     Z
        DEC     A
        LD      (BmpRowsLeft),A
        RET     Z
        LD      A,(R1H)
        INC     A
        LD      (R1H),A
        JR      BmpUpRow

; BitmapClip uses R11L/R11H source bytes cropped from each row, R12 the
; number of source rows cropped from the top, R1 the destination, R2 the
; visible byte width/row count. BitOtherClip obtains encoded bytes from R13
; and calls R14 before a new encoded block when provided.
BitmapClip:
        XOR     A
        LD      (BmpCallback),A
        JP      BmpClipStart
BitOtherClip:
        LD      A,1
        LD      (BmpCallback),A
BmpClipStart:
        CALL    BitmapInit
        LD      A,(R2L)
        LD      (BmpVisibleWidth),A
        LD      (BmpWidth),A
        LD      A,(R2H)
        LD      (BmpRowsLeft),A
        LD      A,(R11L)
        LD      (BmpLeft),A
        LD      A,(R11H)
        LD      (BmpRight),A
        LD      A,(BmpWidth)
        LD      B,A
        LD      A,(BmpLeft)
        ADD     A,B
        LD      B,A
        LD      A,(BmpRight)
        ADD     A,B
        LD      (BmpRowWidth),A
BmpClipTop:
        LD      HL,(R12L)
        LD      A,H
        OR      L
        JR      Z,BmpClipRows
        LD      A,(BmpRowWidth)
        CALL    BmpSkip
        LD      HL,(R12L)
        DEC     HL
        LD      (R12L),HL
        JR      BmpClipTop
BmpClipRows:
        LD      A,(BmpRowsLeft)
        OR      A
        RET     Z
        LD      A,(BmpLeft)
        CALL    BmpSkip
        LD      A,(BmpVisibleWidth)
        LD      (BmpCount),A
        XOR     A
        LD      (BmpDestByte),A
BmpClipBytes:
        LD      A,(BmpCount)
        OR      A
        JR      Z,BmpClipRight
        CALL    BmpNext
        CALL    BmpDrawByte
        LD      HL,BmpCount
        DEC     (HL)
        LD      HL,BmpDestByte
        INC     (HL)
        JR      BmpClipBytes
BmpClipRight:
        LD      A,(BmpRight)
        CALL    BmpSkip
        LD      A,(BmpRowsLeft)
        DEC     A
        LD      (BmpRowsLeft),A
        RET     Z
        LD      A,(R1H)
        INC     A
        LD      (R1H),A
        JR      BmpClipRows

BitmapInit:
        XOR     A
        LD      (BmpCtl),A
        LD      (BmpLast),A
        LD      (BmpRepLo),A
        LD      (BmpRepHi),A
        LD      (BmpRepBlockHi),A
        LD      HL,0
        LD      (BmpRepeatPtr),HL
        RET

; A = count of decoded bytes to discard.
BmpSkip:
        LD      (BmpCount),A
BmpSkipLoop:
        LD      A,(BmpCount)
        OR      A
        RET     Z
        CALL    BmpNext
        LD      HL,BmpCount
        DEC     (HL)
        JR      BmpSkipLoop

; Decode one byte into A.
BmpNext:
        LD      A,(BmpCtl)
        AND     7FH
        OR      A
        JR      Z,BmpNewPacket
        LD      A,(BmpCtl)
        BIT     7,A
        JR      Z,BmpRepeatByte
        CALL    BmpReadByte
        LD      HL,BmpCtl
        DEC     (HL)
        RET
BmpRepeatByte:
        LD      A,(BmpLast)
        LD      HL,BmpCtl
        DEC     (HL)
        RET
BmpNewPacket:
        LD      A,(BmpCallback)
        OR      A
        CALL    NZ,BmpCallSync
        CALL    BmpReadByte
        LD      (BmpCtl),A
        CP      0DCH
        JR      C,BmpShortPacket
        SUB     0DCH
        LD      (BmpRepBlockHi),A
        LD      (BmpRepHi),A
        CALL    BmpReadByte
        DEC     A
        LD      (BmpRepLo),A
        LD      HL,(R0L)
        LD      (BmpRepeatPtr),HL
        JR      BmpNext
BmpShortPacket:
        CP      80H
        JR      NC,BmpNext
        CALL    BmpReadByte
        LD      (BmpLast),A
        JR      BmpNext

; Fetch a coded-stream byte through R13, or from (R0) when no callback exists.
; A repeat block redirects R0 to its remembered source when its count expires.
BmpReadByte:
        LD      A,(BmpCallback)
        OR      A
        JR      Z,BmpReadMemory
        LD      HL,(R13L)
        LD      A,H
        OR      L
        JR      Z,BmpReadMemory
        PUSH    DE
        LD      DE,BmpR13Return
        PUSH    DE
        JP      (HL)
BmpR13Return:
        POP     DE
        JR      BmpReadCount
BmpReadMemory:
        LD      HL,(R0L)
        LD      A,(HL)
        INC     HL
        LD      (R0L),HL
BmpReadCount:
        LD      (BmpReadVal),A
        LD      A,(BmpRepLo)
        OR      A
        JR      Z,BmpReadReturn
        LD      A,(BmpRepHi)
        DEC     A
        LD      (BmpRepHi),A
        JR      NZ,BmpReadReturn
        LD      HL,(BmpRepeatPtr)
        LD      (R0L),HL
        LD      A,(BmpRepBlockHi)
        LD      (BmpRepHi),A
        LD      A,(BmpRepLo)
        DEC     A
        LD      (BmpRepLo),A
BmpReadReturn:
        LD      A,(BmpReadVal)
        RET

BmpCallSync:
        LD      HL,(R14L)
        LD      A,H
        OR      L
        RET     Z
        PUSH    DE
        LD      DE,BmpR14Return
        PUSH    DE
        JP      (HL)
BmpR14Return:
        POP     DE
        RET

; A = bitmap byte, destination is R1L*8 + BmpDestByte*8, row R1H.
BmpDrawByte:
        LD      (BmpPattern),A
        LD      A,(R1L)
        LD      L,A
        LD      H,0
        LD      A,(BmpDestByte)
        LD      E,A
        LD      D,0
        ADD     HL,DE
        ADD     HL,HL
        ADD     HL,HL
        ADD     HL,HL
        LD      (GfxArgL),HL
        LD      DE,7
        ADD     HL,DE
        LD      (GfxArgR),HL
        LD      A,(R1H)
        LD      (GfxArgT),A
        LD      (GfxArgB),A
        LD      A,(BmpPattern)
        LD      (GfxPatByte),A
        LD      A,1
        LD      (GfxPatSrc),A
        XOR     A
        LD      (GfxOp),A
        JP      GfxBox

; Inline services advance the RST return address past their inline parameters.
; Rectangle descriptors are R2 (2 bytes), R3 (2), R4 (2); FrameRectangle
; appends its pattern byte. i_BitmapUp uses bitmap pointer, x, y, width, height.
i_Rectangle:
        POP     HL
        CALL    InlineRectArgs
        PUSH    HL
        JP      Rectangle

i_RecoverRectangle:
        POP     HL
        CALL    InlineRectArgs
        PUSH    HL
        JP      RecoverRectangle

i_ImprintRectangle:
        POP     HL
        CALL    InlineRectArgs
        PUSH    HL
        JP      ImprintRectangle

i_FrameRectangle:
        POP     HL
        CALL    InlineRectArgs
        LD      A,(HL)
        INC     HL
        LD      B,A
        PUSH    HL
        JP      FrameRectangle

InlineRectArgs:
        LD      A,(HL)
        INC     HL
        LD      (R2L),A
        LD      A,(HL)
        INC     HL
        LD      (R2H),A
        LD      A,(HL)
        INC     HL
        LD      (R3L),A
        LD      A,(HL)
        INC     HL
        LD      (R3H),A
        LD      A,(HL)
        INC     HL
        LD      (R4L),A
        LD      A,(HL)
        INC     HL
        LD      (R4H),A
        RET

i_BitmapUp:
        POP     HL
        LD      E,(HL)
        INC     HL
        LD      D,(HL)
        INC     HL
        LD      A,(HL)
        INC     HL
        LD      (R1L),A
        LD      A,(HL)
        INC     HL
        LD      (R1H),A
        LD      A,(HL)
        INC     HL
        LD      (R2L),A
        LD      A,(HL)
        INC     HL
        LD      (R2H),A
        EX      DE,HL
        LD      (R0L),HL
        EX      DE,HL
        PUSH    HL
        JP      BitmapUp

BmpCtl:         DB 0
BmpLast:        DB 0
BmpRepLo:       DB 0
BmpRepHi:       DB 0
BmpRepBlockHi:  DB 0
BmpRepeatPtr:   DW 0
BmpReadVal:     DB 0
BmpCallback:    DB 0
BmpPattern:     DB 0
BmpCount:       DB 0
BmpRowsLeft:    DB 0
BmpVisibleWidth: DB 0
BmpWidth:       DB 0
BmpLeft:        DB 0
BmpRight:       DB 0
BmpRowWidth:    DB 0
BmpDestByte:    DB 0
