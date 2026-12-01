; Text output: GEOS fonts, PutChar/PutString and the text control codes.
;
; Font format is the GEOS one (header, index table, card strip). Glyphs are
; drawn in logical 320x200 coordinates: the cell background is filled, then
; each horizontal run of ink pixels is a one-row GfxBox, so the physical
; 640x240 mapping, clipping to the logical window and the pointer hiding are
; shared with the other graphics services. r11 = x, r1H = baseline row.
; Styles: underline, bold, italic (rows lean right) and reverse. Outline is
; accepted in currentMode but not rendered, and sizes do not include it.
;
; Services take the character in B (the gate clobbers A):
;   PutChar/SmallPutChar B = character, PutString R0 = string, GetCharWidth
;   B = character -> A, GetRealSize B = character, C = mode -> A baseline,
;   B width, C height, LoadCharSet R0 = font, UseSystemFont.

; Clear the text state and select the system font.
TextInit:
        XOR     A
        LD      (currentMode),A
        LD      (windowTop),A
        LD      (PrvCharWidth),A
        LD      HL,0
        LD      (leftMargin),HL
        LD      (StringFaultVec),HL
        LD      A,199
        LD      (windowBottom),A
        LD      HL,319
        LD      (rightMargin),HL

UseSystemFont:
        LD      HL,BSWFont
        LD      (R0L),HL

; R0 = font: copy the 8 header bytes and make the table offsets absolute.
LoadCharSet:
        LD      HL,(R0L)
        LD      DE,baselineOffset
        LD      BC,8
        LDIR
        LD      DE,(R0L)
        LD      HL,(curIndexTable)
        ADD     HL,DE
        LD      (curIndexTable),HL
        LD      HL,(cardDataPntr)
        ADD     HL,DE
        LD      (cardDataPntr),HL
        RET

; A = character - 32. Out: A = width, DE = first card bit of the glyph.
TxWidth:
        LD      L,A
        LD      H,0
        ADD     HL,HL
        LD      DE,(curIndexTable)
        ADD     HL,DE
        LD      E,(HL)
        INC     HL
        LD      D,(HL)
        INC     HL
        LD      A,(HL)
        INC     HL
        LD      H,(HL)
        LD      L,A
        PUSH    DE
        OR      A
        SBC     HL,DE
        LD      A,L
        POP     DE
        RET

GetCharWidth:
        LD      A,B
        SUB     32
        JR      NC,TxWidth
        XOR     A
        RET

GetRealSize:
        LD      A,B
        SUB     32
        LD      B,0
        JR      C,TxRsDone
        CALL    TxWidth
        LD      B,A
        BIT     6,C
        JR      Z,TxRsDone
        INC     B
TxRsDone:
        LD      A,(curHeight)
        LD      C,A
        LD      A,(baselineOffset)
        RET

; B = character (32 or more): set TxW, TxStart, TxBold and TxAdv (advance).
TxPrep:
        LD      A,B
        SUB     32
        CALL    TxWidth
        LD      (TxW),A
        LD      (TxStart),DE
        LD      C,A
        LD      A,(currentMode)
        AND     SET_BOLD
        RLCA
        RLCA
        LD      (TxBold),A
        ADD     A,C
        LD      (TxAdv),A
        RET

; PutChar: draw B at (r11, r1H) and advance r11. A character that passes
; rightMargin calls StringFaultVec; one left of leftMargin is only skipped.
PutChar:
        LD      A,B
        CP      32
        JP      C,TxControl
        CALL    TxPrep
        LD      A,(TxAdv)
        LD      E,A
        LD      D,0
        LD      HL,(R11L)
        ADD     HL,DE
        DEC     HL
        EX      DE,HL
        LD      HL,(rightMargin)
        CALL    TxLess
        JR      C,TxFault
        LD      HL,(R11L)
        LD      DE,(leftMargin)
        CALL    TxLess
        JR      C,TxAdvance
        CALL    TxDraw
        JR      TxAdvance

; SmallPutChar: as PutChar without the margin tests or control codes.
SmallPutChar:
        CALL    TxPrep
        CALL    TxDraw
TxAdvance:
        LD      A,(TxAdv)
        LD      (PrvCharWidth),A
        LD      E,A
        LD      D,0
        LD      HL,(R11L)
        ADD     HL,DE
        LD      (R11L),HL
        RET

TxFault:
        LD      HL,StringFaultVec
        JP      CallVecHL

; PutString: R0 = zero-terminated string; control codes may consume R0.
PutString:
        LD      HL,(R0L)
        LD      A,(HL)
        OR      A
        RET     Z
        LD      B,A
        CALL    PutChar
        LD      HL,(R0L)
        INC     HL
        LD      (R0L),HL
        JR      PutString

; HL < DE (signed) -> carry; HL and DE are preserved.
TxLess:
        PUSH    HL
        PUSH    DE
        CALL    GfxCmpS16
        POP     DE
        POP     HL
        RET

TxClampLo:                              ; HL = max(HL, DE)
        CALL    TxLess
        RET     NC
        EX      DE,HL
        RET

TxClampHi:                              ; HL = min(HL, DE)
        EX      DE,HL
        CALL    TxLess
        RET     C
        EX      DE,HL
        RET

; HL = r1H - baselineOffset: the top row of the character cell.
TxCellTop:
        LD      A,(R1H)
        LD      L,A
        LD      H,0
        LD      A,(baselineOffset)
        LD      E,A
        LD      D,0
        OR      A
        SBC     HL,DE
        RET

; Fill rows TxT..TxB, columns TxL..TxR with TxVal after clipping them to the
; text window and margins.
TxFill:
        LD      HL,(TxT)
        LD      A,(windowTop)
        LD      E,A
        LD      D,0
        CALL    TxClampLo
        LD      (TxT),HL
        LD      HL,(TxB)
        LD      A,(windowBottom)
        LD      E,A
        LD      D,0
        CALL    TxClampHi
        LD      (TxB),HL
        LD      DE,(TxT)
        CALL    TxLess
        RET     C
        LD      HL,(TxL)
        LD      DE,(leftMargin)
        CALL    TxClampLo
        LD      (TxL),HL
        LD      HL,(TxR)
        LD      DE,(rightMargin)
        CALL    TxClampHi
        LD      (TxR),HL
        LD      DE,(TxL)
        CALL    TxLess
        RET     C
        LD      A,(TxT)
        LD      (GfxArgT),A
        LD      A,(TxB)
        LD      (GfxArgB),A
        LD      HL,(TxL)
        LD      (GfxArgL),HL
        LD      HL,(TxR)
        LD      (GfxArgR),HL
        LD      A,(TxVal)
        LD      (GfxPatByte),A
        LD      A,1
        LD      (GfxPatSrc),A
        LD      A,GFX_OP_FILL
        LD      (GfxOp),A
        JP      GfxBox

; TxL = r11, TxR = r11 + advance - 1.
TxCellX:
        LD      HL,(R11L)
        LD      (TxL),HL
        LD      A,(TxAdv)
        DEC     A
        LD      E,A
        LD      D,0
        ADD     HL,DE
        LD      (TxR),HL
        RET

; Draw the prepared character (TxW, TxStart, TxBold, TxAdv).
TxDraw:
        LD      A,(TxAdv)
        OR      A
        RET     Z
        CALL    TxCellTop
        LD      (TxTop),HL
        LD      A,(currentMode)
        AND     SET_REVERSE
        LD      HL,000FFH               ; ink = 1, background = 0
        JR      Z,TxInkSet
        LD      HL,0FF00H
TxInkSet:
        LD      (TxInk),HL
        CALL    TxCellX
        LD      HL,(TxTop)
        LD      (TxT),HL
        LD      A,(curHeight)
        DEC     A
        LD      E,A
        LD      D,0
        ADD     HL,DE
        LD      (TxB),HL
        LD      A,(TxBg)
        LD      (TxVal),A
        CALL    TxFill
        XOR     A
        LD      (TxRow),A
        LD      HL,(cardDataPntr)
        LD      (TxRowPtr),HL
TxRowLoop:
        LD      A,(TxRow)
        LD      E,A
        LD      D,0
        LD      HL,(TxTop)
        ADD     HL,DE
        LD      (TxY),HL
        LD      A,(windowTop)
        LD      E,A
        CALL    TxLess                  ; row above the window
        JR      C,TxRowNext
        LD      A,(windowBottom)
        LD      L,A
        LD      H,0
        LD      DE,(TxY)
        CALL    TxLess                  ; row below the window
        JR      C,TxRowNext
        XOR     A
        LD      (TxSh),A
        LD      A,(currentMode)
        AND     SET_ITALIC
        JR      Z,TxScanInit
        LD      A,(curHeight)
        DEC     A
        LD      B,A
        LD      A,(TxRow)
        LD      C,A
        LD      A,B
        SUB     C
        SRL     A
        SRL     A
        LD      (TxSh),A
TxScanInit:
        LD      DE,(TxStart)
        LD      A,E
        AND     7
        LD      B,A
        SRL     D
        RR      E
        SRL     D
        RR      E
        SRL     D
        RR      E
        LD      HL,(TxRowPtr)
        ADD     HL,DE
        LD      A,80H
        INC     B
        DEC     B
        JR      Z,TxMask
TxMaskLp:
        RRCA
        DJNZ    TxMaskLp
TxMask:
        LD      C,A                     ; C = bit mask, HL = card byte
        LD      A,(TxW)
        LD      B,A
        LD      D,0                     ; D = pixel index
        LD      E,0FFH                  ; E = start of the open run, FF = none
TxScan:
        LD      A,(HL)
        AND     C
        JR      Z,TxBlank
        LD      A,E
        INC     A
        JR      NZ,TxNext
        LD      E,D
        JR      TxNext
TxBlank:
        LD      A,E
        INC     A
        JR      Z,TxNext
        CALL    TxRun
        LD      E,0FFH
TxNext:
        RRC     C
        JR      NC,TxSameByte
        INC     HL
TxSameByte:
        INC     D
        DJNZ    TxScan
        LD      A,E
        INC     A
        CALL    NZ,TxRun
TxRowNext:
        LD      HL,(TxRowPtr)
        LD      DE,(curSetWidth)
        ADD     HL,DE
        LD      (TxRowPtr),HL
        LD      A,(TxRow)
        INC     A
        LD      (TxRow),A
        LD      HL,curHeight
        CP      (HL)
        JP      NZ,TxRowLoop
        LD      A,(currentMode)
        AND     SET_UNDERLINE
        RET     Z
        CALL    TxCellX
        LD      A,(R1H)
        INC     A
        LD      E,A
        LD      D,0
        LD      (TxT),DE
        LD      (TxB),DE
        LD      A,(TxInk)
        LD      (TxVal),A
        JP      TxFill

; Ink pixels E..D-1 of the current glyph row (TxY), shifted by TxSh.
TxRun:
        PUSH    BC
        PUSH    DE
        PUSH    HL
        LD      A,(TxSh)
        ADD     A,E
        LD      C,A
        LD      B,0
        LD      HL,(R11L)
        ADD     HL,BC
        LD      (TxL),HL
        LD      A,(TxSh)
        ADD     A,D
        LD      C,A
        LD      A,(TxBold)
        ADD     A,C
        DEC     A
        LD      C,A
        LD      HL,(R11L)
        ADD     HL,BC
        LD      (TxR),HL
        LD      HL,(TxY)
        LD      (TxT),HL
        LD      (TxB),HL
        LD      A,(TxInk)
        LD      (TxVal),A
        CALL    TxFill
        POP     HL
        POP     DE
        POP     BC
        RET

; ---------------------------------------------------------------------------
; Control codes 8-27 (index = code - 8).

TxControl:
        LD      A,B
        SUB     8
        RET     C
        CP      20
        RET     NC
        ADD     A,A
        LD      E,A
        LD      D,0
        LD      HL,TxCtlTab
        ADD     HL,DE
        LD      A,(HL)
        INC     HL
        LD      H,(HL)
        LD      L,A
        JP      (HL)

TxCtlTab:
        DW      TxBackspace,TxRet,TxLF,TxHome,TxUpline,TxCR
        DW      TxUlOn,TxUlOff,TxRet,TxRet,TxRevOn,TxRevOff
        DW      TxGotoX,TxGotoY,TxGotoXY,TxNewCard
        DW      TxBoldOn,TxItalOn,TxOutlOn,TxPlain

TxRet:
        RET

; Step back one character width and clear that cell.
TxBackspace:
        LD      A,(PrvCharWidth)
        LD      E,A
        LD      D,0
        LD      HL,(R11L)
        OR      A
        SBC     HL,DE
        LD      (R11L),HL
        LD      (TxL),HL
        ADD     HL,DE
        DEC     HL
        LD      (TxR),HL
        CALL    TxCellTop
        LD      (TxT),HL
        LD      A,(curHeight)
        DEC     A
        LD      E,A
        LD      D,0
        ADD     HL,DE
        LD      (TxB),HL
        XOR     A
        LD      (TxVal),A
        JP      TxFill

TxLF:
        LD      A,(curHeight)
        INC     A
        LD      HL,R1H
        ADD     A,(HL)
        LD      (HL),A
        RET

TxHome:
        LD      HL,0
        LD      (R11L),HL
        XOR     A
        LD      (R1H),A
        RET

TxUpline:
        LD      A,(curHeight)
        LD      C,A
        LD      A,(R1H)
        SUB     C
        LD      (R1H),A
        RET

TxCR:
        LD      HL,(leftMargin)
        LD      (R11L),HL
        JR      TxLF

TxUlOn:
        LD      HL,currentMode
        SET     7,(HL)
        RET
TxUlOff:
        LD      HL,currentMode
        RES     7,(HL)
        RET
TxRevOn:
        LD      HL,currentMode
        SET     5,(HL)
        RET
TxRevOff:
        LD      HL,currentMode
        RES     5,(HL)
        RET
TxBoldOn:
        LD      HL,currentMode
        SET     6,(HL)
        RET
TxItalOn:
        LD      HL,currentMode
        SET     4,(HL)
        RET
TxOutlOn:
        LD      HL,currentMode
        SET     3,(HL)
        RET
TxPlain:
        XOR     A
        LD      (currentMode),A
        RET

; GOTOX/GOTOY/GOTOXY read their arguments from the string after the code.
TxGotoX:
        LD      HL,(R0L)
        INC     HL
        LD      E,(HL)
        INC     HL
        LD      D,(HL)
        LD      (R0L),HL
        LD      (R11L),DE
        RET

TxGotoY:
        LD      HL,(R0L)
        INC     HL
        LD      A,(HL)
        LD      (R0L),HL
        LD      (R1H),A
        RET

TxGotoXY:
        CALL    TxGotoX
        JR      TxGotoY

TxNewCard:
        LD      HL,(R0L)
        INC     HL
        INC     HL
        INC     HL
        LD      (R0L),HL
        RET

        INCLUDE "font.inc"

TxW:            DB      0
TxStart:        DW      0
TxBold:         DB      0
TxAdv:          DB      0
TxTop:          DW      0
TxInk:          DB      0               ; ink byte then background byte
TxBg:           DB      0
TxRow:          DB      0
TxRowPtr:       DW      0
TxY:            DW      0
TxSh:           DB      0
TxT:            DW      0
TxB:            DW      0
TxL:            DW      0
TxR:            DW      0
TxVal:          DB      0
