; Serial mouse driver, GEOS mouse state and the software pointer
; (generated-specs/geos-mouse-setup.md, MOUSE_driver_spec.md).
;
; Interrupt side (IrqSerialRx): reads UART bytes, decodes the Microsoft
; 3-byte packet (1 L R Y7 Y6 X7 X6 / 0 X5..X0 / 0 Y5..Y0) and accumulates
; signed motion. A button change closes the current motion segment into a
; small queue so no transition is lost. No graphics or callbacks run there.
;
; Main-loop side (ProcessMouse): drains one queue record (or the pending
; motion), moves the position inside the GEOS mouse region, sets the
; INPUT/MOUSE event bits and redraws the pointer. DoCheckButtons then runs
; the GEOS vectors. Position is kept in physical 640x240 pixels and published
; to applications as logical 320x200 like every other GEOS coordinate.
;
; Register conventions of the gate: StartMouseMode takes B non-zero to set the
; position from R11 (x) and C (y), replacing the GEOS carry flag.

MS_PRESS_INPUT    EQU 40H
MS_PRESS_MOUSE    EQU 20H
MS_FAULT_UART     EQU 01H       ; UART overrun/framing/parity error
MS_FAULT_QUEUE    EQU 02H       ; transition queue overflowed
IRQ_MASK_SERIAL   EQU 20H

; ---------------------------------------------------------------------------
; Boot-time state

MouseInit:
        XOR     A
        LD      (MOUSEON),A
        LD      (MsOwner),A
        LD      (MsPhase),A
        LD      (MsPress),A
        LD      (MsShown),A
        LD      (MsEvHead),A
        LD      (MsEvTail),A
        LD      (MsFault),A
        LD      (MouseSense),A
        LD      (FAULTDATA),A
        LD      (MOUSETOP),A
        LD      (MOUSEYPOS),A
        LD      (MsPY),A
        LD      HL,0
        LD      (MOUSEVECTOR),HL
        LD      (INPUTVECTOR),HL
        LD      (MOUSEFAULTVEC),HL
        LD      (OTHERPRESSVEC),HL
        LD      (MsAccDX),HL
        LD      (MsAccDY),HL
        LD      (MOUSELEFT),HL
        LD      (MOUSEXPOS),HL
        LD      (MsPX),HL
        LD      HL,319
        LD      (MOUSERIGHT),HL
        LD      A,199
        LD      (MOUSEBOTTOM),A
        LD      A,80H
        LD      (MOUSEDATA),A
        LD      A,7
        LD      (MsBtnIsr),A
        LD      (MsBtnPub),A
        LD      (MouseBtnState),A
        RET

; ---------------------------------------------------------------------------
; UART ownership

; Configure the UART for the mouse and enable its receive interrupt.
; Idempotent while the mouse already owns the UART.
MsHwEnable:
        LD      A,(MsOwner)
        OR      A
        RET     NZ
        LD      A,I
        PUSH    AF
        DI
        XOR     A
        OUT     (PORT_UART_RESET),A     ; reset value is a profile constant
        LD      A,MS_BAUD
        OUT     (PORT_UART_BAUD),A
        LD      A,MS_CONTROL
        OUT     (PORT_UART_CONTROL),A
        LD      B,4
MsHwDrain:
        IN      A,(PORT_UART_CONTROL)
        BIT     7,A
        JR      Z,MsHwDrained
        IN      A,(PORT_UART_DATA)
        DJNZ    MsHwDrain
MsHwDrained:
        CALL    MsResetState
        LD      A,1
        LD      (MsOwner),A
        LD      A,(IrqMask)
        OR      IRQ_MASK_SERIAL
        LD      (IrqMask),A
        OUT     (PORT_UART_MASK),A
        POP     AF
        RET     PO
        EI
        RET

MsHwDisable:
        LD      A,(MsOwner)
        OR      A
        RET     Z
        LD      A,I
        PUSH    AF
        DI
        LD      A,(IrqMask)
        AND     255-IRQ_MASK_SERIAL
        LD      (IrqMask),A
        OUT     (PORT_UART_MASK),A
        XOR     A
        LD      (MsOwner),A
        CALL    MsResetState
        POP     AF
        RET     PO
        EI
        RET

; Clear packet, queue and button state (interrupts disabled).
MsResetState:
        XOR     A
        LD      (MsPhase),A
        LD      (MsEvHead),A
        LD      (MsEvTail),A
        LD      (MsFault),A
        LD      HL,0
        LD      (MsAccDX),HL
        LD      (MsAccDY),HL
        LD      A,7
        LD      (MsBtnIsr),A
        LD      (MsBtnPub),A
        LD      (MouseBtnState),A
        RET

; ---------------------------------------------------------------------------
; Interrupt side. Called from GEOSInterrupt with interrupts disabled; B is
; preserved. Bounded work only.

IrqSerialRx:
        PUSH    BC
        LD      B,8
MsRxLoop:
        IN      A,(PORT_UART_CONTROL)
        BIT     7,A
        JR      Z,MsRxDone
        AND     38H                     ; overrun, framing, parity
        LD      C,A
        IN      A,(PORT_UART_DATA)      ; the read clears the interrupt
        INC     C
        DEC     C
        JR      Z,MsRxGood
        LD      A,(MsFault)
        OR      MS_FAULT_UART
        LD      (MsFault),A
        XOR     A
        LD      (MsPhase),A             ; drop the partial packet
        JR      MsRxNext
MsRxGood:
        PUSH    BC
        CALL    MsDecodeByte
        POP     BC
MsRxNext:
        DJNZ    MsRxLoop
MsRxDone:
        POP     BC
        RET

; A = received byte.
MsDecodeByte:
        LD      C,A
        BIT     6,A
        JR      Z,MsDecData
        LD      (MsHdr),A               ; header: starts a new packet
        LD      A,1
        LD      (MsPhase),A
        LD      A,C
        AND     30H
        RRCA
        RRCA
        RRCA
        RRCA
        LD      E,A
        LD      D,0
        LD      HL,MsBtnTab
        ADD     HL,DE
        LD      B,(HL)                  ; normalized buttons, 0 = pressed
        LD      A,(MsBtnIsr)
        CP      B
        RET     Z
        LD      A,B
        LD      (MsBtnIsr),A
        JR      MsEnqueue
MsDecData:
        LD      A,(MsPhase)
        OR      A
        RET     Z                       ; stray data byte: wait for a header
        DEC     A
        JR      NZ,MsDecY
        LD      A,(MsHdr)
        AND     03H
        RRCA
        RRCA
        LD      D,A
        LD      A,C
        AND     3FH
        OR      D
        LD      HL,MsAccDX
        CALL    MsAddAcc
        LD      A,2
        LD      (MsPhase),A
        RET
MsDecY:
        LD      A,(MsHdr)
        AND     0CH
        RLCA
        RLCA
        RLCA
        RLCA
        LD      D,A
        LD      A,C
        AND     3FH
        OR      D
        LD      HL,MsAccDY
        CALL    MsAddAcc
        XOR     A
        LD      (MsPhase),A
        RET

; Saturating add of the sign-extended byte A to the word at HL.
MsAddAcc:
        LD      E,A
        LD      D,0
        BIT     7,E
        JR      Z,MsAddPos
        DEC     D
MsAddPos:
        PUSH    HL
        LD      C,(HL)
        INC     HL
        LD      B,(HL)
        LD      H,B
        LD      L,C
        OR      A
        ADC     HL,DE
        JP      PO,MsAddOk
        LD      HL,7FFFH
        BIT     7,D
        JR      Z,MsAddOk
        LD      HL,8000H
MsAddOk:
        EX      DE,HL
        POP     HL
        LD      (HL),E
        INC     HL
        LD      (HL),D
        RET

; Queue (AccDX, AccDY, B = new buttons). When full the record is dropped, the
; motion stays accumulated and a fault is recorded; MsBtnIsr already holds the
; latest state so the final button state is still published.
MsEnqueue:
        LD      A,(MsEvTail)
        LD      E,A
        INC     A
        AND     7
        LD      HL,MsEvHead
        CP      (HL)
        JR      Z,MsQFull
        PUSH    AF
        LD      D,0
        LD      H,D
        LD      L,E
        ADD     HL,HL
        ADD     HL,HL
        ADD     HL,DE                   ; index * 5
        LD      DE,MsEvQ
        ADD     HL,DE
        LD      DE,(MsAccDX)
        LD      (HL),E
        INC     HL
        LD      (HL),D
        INC     HL
        LD      DE,(MsAccDY)
        LD      (HL),E
        INC     HL
        LD      (HL),D
        INC     HL
        LD      (HL),B
        POP     AF
        LD      (MsEvTail),A
        LD      HL,0
        LD      (MsAccDX),HL
        LD      (MsAccDY),HL
        RET
MsQFull:
        LD      A,(MsFault)
        OR      MS_FAULT_QUEUE
        LD      (MsFault),A
        RET

MsBtnTab:       DB      7,6,3,5         ; index = L*2+R: none, R, L, chord=middle

; ---------------------------------------------------------------------------
; Main-loop side

; Atomically take the next queued transition or, when the queue is empty, the
; pending motion and current buttons. Out: HL = dx, DE = dy, B = buttons,
; C = 1 for a queued record.
MsFetch:
        LD      A,I
        PUSH    AF
        DI
        LD      A,(MsEvHead)
        LD      HL,MsEvTail
        CP      (HL)
        JR      Z,MsFetchTail
        LD      E,A
        INC     A
        AND     7
        LD      (MsEvHead),A
        LD      D,0
        LD      H,D
        LD      L,E
        ADD     HL,HL
        ADD     HL,HL
        ADD     HL,DE
        LD      DE,MsEvQ
        ADD     HL,DE
        LD      C,(HL)
        INC     HL
        LD      B,(HL)
        INC     HL
        LD      E,(HL)
        INC     HL
        LD      D,(HL)
        INC     HL
        LD      A,(HL)
        LD      H,B
        LD      L,C
        LD      B,A
        LD      C,1
        JR      MsFetchEnd
MsFetchTail:
        LD      HL,(MsAccDX)
        LD      DE,(MsAccDY)
        PUSH    HL
        LD      HL,0
        LD      (MsAccDX),HL
        LD      (MsAccDY),HL
        POP     HL
        LD      A,(MsBtnIsr)
        LD      B,A
        LD      C,0
MsFetchEnd:
        POP     AF
        RET     PO
        EI
        RET

; Consume at most one queued button transition (plus its motion).
MouseDrain:
        LD      A,(MsOwner)
        OR      A
        RET     Z
        CALL    MsFetch
        LD      A,B
        PUSH    AF
        CALL    MouseMove
        POP     AF
        JP      MouseButtons

; HL < DE (signed) -> carry; HL and DE are preserved.
MsLess:
        PUSH    HL
        PUSH    DE
        CALL    GfxCmpS16
        POP     DE
        POP     HL
        RET

; HL = value, DE = low, BC = high (all signed). Out: HL clamped,
; A = 0 inside, 1 below, 2 above.
MsClamp:
        PUSH    BC
        PUSH    HL
        CALL    MsLess
        JR      NC,MsClHi
        POP     HL
        POP     BC
        EX      DE,HL
        LD      A,1
        RET
MsClHi:
        POP     DE                      ; value
        POP     HL                      ; high
        CALL    MsLess                  ; high < value ?
        JR      C,MsClAbove
        EX      DE,HL
        XOR     A
        RET
MsClAbove:
        LD      A,2
        RET

; HL = raw delta -> limited to +-1000, then scaled by 2^MouseSense.
MsStep:
        EX      DE,HL
        LD      HL,1000
        CALL    MsLess                  ; 1000 < delta ?
        JR      NC,MsStepLo
        LD      HL,1000
        JR      MsStepSh
MsStepLo:
        EX      DE,HL
        LD      DE,0FC18H               ; -1000
        CALL    MsLess
        JR      NC,MsStepSh
        LD      HL,0FC18H
MsStepSh:
        LD      A,(MouseSense)
        AND     3
        RET     Z
        LD      B,A
MsStepLp:
        ADD     HL,HL
        DJNZ    MsStepLp
        RET

; Apply a raw motion HL = dx, DE = dy inside the mouse region and publish the
; logical position. Leaving the region records the GEOS fault bits.
MouseMove:
        PUSH    DE
        CALL    MsStep
        LD      DE,(MsPX)
        ADD     HL,DE
        LD      DE,(MOUSELEFT)
        EX      DE,HL
        ADD     HL,HL
        EX      DE,HL                   ; DE = left * 2
        LD      BC,(MOUSERIGHT)
        PUSH    HL
        LD      H,B
        LD      L,C
        ADD     HL,HL
        INC     HL
        LD      B,H
        LD      C,L                     ; BC = right * 2 + 1
        POP     HL
        CALL    MsClamp
        CALL    MsFaultLR
        LD      DE,(MsPX)
        LD      (MsPX),HL
        OR      A
        SBC     HL,DE
        CALL    MsNoteMove
        POP     HL                      ; dy
        CALL    MsStep
        LD      A,(MsPY)
        LD      E,A
        LD      D,0
        ADD     HL,DE
        LD      A,(MOUSETOP)
        LD      E,A
        LD      D,0
        PUSH    HL
        LD      HL,GfxYStart
        ADD     HL,DE
        LD      E,(HL)
        LD      D,0                     ; DE = physical top
        LD      A,(MOUSEBOTTOM)
        INC     A
        LD      C,A
        LD      B,0
        LD      HL,GfxYStart
        ADD     HL,BC
        LD      C,(HL)
        DEC     BC                      ; BC = physical bottom (B was 0)
        LD      B,0
        POP     HL
        CALL    MsClamp
        CALL    MsFaultTB
        LD      A,(MsPY)
        LD      E,A
        LD      D,0
        LD      A,L
        LD      (MsPY),A
        OR      A
        SBC     HL,DE
        CALL    MsNoteMove
        LD      HL,(MsPX)
        SRL     H
        RR      L
        LD      (MOUSEXPOS),HL
        LD      A,(MsPY)
        LD      E,A
        LD      D,0
        LD      HL,GFX_PHYSROW
        ADD     HL,DE
        LD      A,(HL)
        LD      (MOUSEYPOS),A
        RET

; A = clamp result (1 below, 2 above): record the GEOS fault bit.
MsFaultLR:
        LD      B,SET_OFFLEFT
        LD      C,SET_OFFRIGHT
        JR      MsFaultSet
MsFaultTB:
        LD      B,SET_OFFTOP
        LD      C,SET_OFFBOTTOM
MsFaultSet:
        OR      A
        RET     Z
        DEC     A
        LD      A,B
        JR      Z,MsFaultOr
        LD      A,C
MsFaultOr:
        LD      DE,FAULTDATA
        PUSH    HL
        LD      HL,FAULTDATA
        OR      (HL)
        LD      (HL),A
        POP     HL
        RET

; HL = position difference: flag input when non-zero.
MsNoteMove:
        LD      A,H
        OR      L
        RET     Z
        LD      A,(MsPress)
        OR      MS_PRESS_INPUT
        LD      (MsPress),A
        RET

; A = buttons (bit 2 left, 1 middle, 0 right; 0 = pressed). Only changes of
; the left button (GEOS mouseData bit 7) raise a mouse event.
MouseButtons:
        LD      B,A
        LD      A,(MsBtnPub)
        CP      B
        RET     Z
        LD      A,B
        LD      (MsBtnPub),A
        LD      (MouseBtnState),A
        LD      A,80H
        BIT     2,B
        JR      NZ,MsBtnUp
        XOR     A
MsBtnUp:
        LD      C,A
        LD      A,(MOUSEDATA)
        CP      C
        RET     Z
        LD      A,C
        LD      (MOUSEDATA),A
        LD      A,(MsPress)
        OR      MS_PRESS_MOUSE
        LD      (MsPress),A
        RET

; Consume mouse input and keep the pointer image in step with the state.
ProcessMouse:
        CALL    MouseDrain
        LD      A,(MOUSEON)
        OR      A
        JP      P,ProcessMouseNoPointer
        LD      A,(MsShown)
        OR      A
        JR      Z,MouseShow
        LD      HL,(MsPX)
        LD      DE,(MsDX)
        OR      A
        SBC     HL,DE
        JR      NZ,MsRedraw
        LD      A,(MsPY)
        LD      HL,MsDY
        CP      (HL)
        RET     Z
MsRedraw:
        CALL    MouseHide

; ---------------------------------------------------------------------------
; Pointer compositor: image/mask rows are shifted to the pixel position and
; combined with the screen bytes; the covered bytes are saved for MouseHide.
; Anything that draws on the screen calls MouseHide first.

MouseShow:
        PUSH    IX
        CALL    SpriteShowEnabled
        CALL    MsShowRows
        POP     IX
        RET

MsShowRows:
        LD      HL,(MsPX)
        LD      (MsDX),HL
        LD      A,(MsPY)
        LD      (MsDY),A
        CALL    MsGeom
        LD      HL,CursorBits
        LD      DE,MsSave
        XOR     A
        LD      (MsRow),A
MsShRow:
        PUSH    DE
        LD      A,(MsShift)
        CALL    MsShiftRead
        LD      A,D
        LD      (MsBuf),A
        LD      A,E
        LD      (MsBuf+1),A
        INC     HL
        INC     HL
        LD      A,(MsShift)
        CALL    MsShiftRead
        LD      A,D
        LD      (MsBuf+2),A
        LD      A,E
        LD      (MsBuf+3),A
        INC     HL
        INC     HL
        POP     DE
        PUSH    HL
        CALL    MsRowY
        LD      A,(MsCol0)
        LD      C,A
        LD      A,(MsNCols)
        LD      B,A
        LD      IX,MsBuf
MsShCol:
        LD      A,C
        OUT     (PORT_GFX_X),A
        IN      A,(PORT_GFX_DATA)
        LD      (DE),A
        INC     DE
        LD      L,A
        LD      A,(IX+0)
        CPL
        AND     L
        OR      (IX+2)
        OUT     (PORT_GFX_DATA),A
        INC     IX
        INC     C
        DJNZ    MsShCol
        POP     HL
        LD      A,(MsRow)
        INC     A
        LD      (MsRow),A
        LD      B,A
        LD      A,(MsRows)
        CP      B
        JR      NZ,MsShRow
        LD      A,1
        LD      (MsShown),A
        RET

; Restore the bytes saved by MouseShow.
MouseHide:
        LD      A,(MsShown)
        OR      A
        JP      Z,SpriteHideAll
        XOR     A
        LD      (MsShown),A
        CALL    MsGeom
        LD      HL,MsSave
        XOR     A
        LD      (MsRow),A
MsHdRow:
        CALL    MsRowY
        LD      A,(MsCol0)
        LD      C,A
        LD      A,(MsNCols)
        LD      B,A
MsHdCol:
        LD      A,C
        OUT     (PORT_GFX_X),A
        LD      A,(HL)
        INC     HL
        OUT     (PORT_GFX_DATA),A
        INC     C
        DJNZ    MsHdCol
        LD      A,(MsRow)
        INC     A
        LD      (MsRow),A
        LD      B,A
        LD      A,(MsRows)
        CP      B
        JR      NZ,MsHdRow
        JP      SpriteHideAll

ProcessMouseNoPointer:
        LD      A,(MsShown)
        OR      A
        CALL    NZ,MouseHide
        JP      SpriteShowEnabled

; Select the physical row MsDY + MsRow. Preserves BC, DE, HL.
MsRowY:
        PUSH    BC
        LD      A,(MsDY)
        LD      B,A
        LD      A,(MsRow)
        ADD     A,B
        OUT     (PORT_GFX_Y),A
        POP     BC
        RET

; Geometry of the pointer at (MsDX, MsDY), clipped to the 80x240 screen.
MsGeom:
        LD      A,(MsDY)
        LD      B,A
        LD      A,240
        SUB     B
        CP      CURSOR_ROWS
        JR      C,MsGeomRows
        LD      A,CURSOR_ROWS
MsGeomRows:
        LD      (MsRows),A
        LD      HL,(MsDX)
        CALL    GfxSplitX
        LD      (MsShift),A
        LD      A,L
        LD      (MsCol0),A
        LD      B,A
        LD      A,80
        SUB     B
        CP      2
        JR      C,MsGeomCols
        LD      A,2
MsGeomCols:
        LD      (MsNCols),A
        RET

; HL -> hi,lo of a 16-bit row, A = shift 0-7. Out: D,E shifted right.
; Preserves HL.
MsShiftRead:
        LD      D,(HL)
        INC     HL
        LD      E,(HL)
        DEC     HL
        OR      A
        RET     Z
        LD      B,A
MsShLoop:
        SRL     D
        RR      E
        DJNZ    MsShLoop
        RET

; ---------------------------------------------------------------------------
; GEOS mouse services

; Set the position from logical HL = x, A = y (clamped to the screen).
MouseSetPos:
        PUSH    AF
        CALL    GfxClampX
        LD      (MOUSEXPOS),HL
        ADD     HL,HL
        LD      (MsPX),HL
        POP     AF
        CALL    GfxClampY
        LD      (MOUSEYPOS),A
        LD      E,A
        LD      D,0
        LD      HL,GfxYStart
        ADD     HL,DE
        LD      A,(HL)
        LD      (MsPY),A
        RET

; StartMouseMode: B non-zero and R11 non-zero set the position to (R11, C).
; Installs the default vectors and takes the UART.
StartMouseMode:
        LD      A,B
        OR      A
        JR      Z,SmmNoPos
        LD      HL,(R11L)
        LD      A,H
        OR      L
        JR      Z,SmmNoPos
        LD      A,C
        CALL    MouseSetPos
SmmNoPos:
        LD      HL,CheckClickPos
        LD      (MOUSEVECTOR),HL
        LD      HL,DoMouseFault
        LD      (MOUSEFAULTVEC),HL
        XOR     A
        LD      (FAULTDATA),A
        CALL    MsHwEnable
        JR      MouseUp

ClearMouseMode:
        XOR     A
        LD      (MOUSEON),A
        CALL    MouseHide
        JP      MsHwDisable

MouseOff:
        LD      A,(MOUSEON)
        AND     7FH
        LD      (MOUSEON),A
        JP      MouseHide

MouseUp:
        LD      A,(MOUSEON)
        OR      80H
        LD      (MOUSEON),A
        RET

; IsMseInRegion: R2L top, R2H bottom, R3 left, R4 right (logical).
; Out: A = 0FFH inside, 0 outside (flags set accordingly).
IsMseInRegion:
        LD      A,(MOUSEYPOS)
        LD      B,A
        LD      A,(R2L)
        LD      C,A
        LD      A,B
        CP      C
        JR      C,ImrOut
        LD      A,(R2H)
        CP      B
        JR      C,ImrOut
        LD      HL,(MOUSEXPOS)
        LD      DE,(R3L)
        OR      A
        SBC     HL,DE
        JR      C,ImrOut
        LD      HL,(R4L)
        LD      DE,(MOUSEXPOS)
        OR      A
        SBC     HL,DE
        JR      C,ImrOut
        LD      A,0FFH
        OR      A
        RET
ImrOut:
        XOR     A
        RET

; Default vectors installed by StartMouseMode. Menus and icons are not ported
; yet, so a click goes straight to otherPressVec and a fault does nothing.
CheckClickPos:
        LD      HL,OTHERPRESSVEC
        JR      CallVecHL
DoMouseFault:
        RET

; Call the routine whose address is stored at HL (nothing if zero).
CallVecHL:
        LD      E,(HL)
        INC     HL
        LD      D,(HL)
        LD      A,D
        OR      E
        RET     Z
        EX      DE,HL
        JP      (HL)

; DoCheckButtons: run the pending GEOS input, mouse and key vectors, then the
; fault vector.
DoCheckButtons:
        LD      A,(MsPress)
        BIT     6,A
        JR      Z,DcbNoInput
        AND     0BFH
        LD      (MsPress),A
        LD      HL,INPUTVECTOR
        CALL    CallVecHL
DcbNoInput:
        LD      A,(MsPress)
        BIT     5,A
        JR      Z,DcbNoMouse
        AND     0DFH
        LD      (MsPress),A
        LD      HL,MOUSEVECTOR
        CALL    CallVecHL
DcbNoMouse:
        LD      A,(PressFlag)
        OR      A
        JP      P,DcbNoKey
        CALL    GetNextChar
        LD      HL,KEYVECTOR
        CALL    CallVecHL
DcbNoKey:
        LD      A,(FAULTDATA)
        OR      A
        RET     Z
        LD      HL,MOUSEFAULTVEC
        CALL    CallVecHL
        XOR     A
        LD      (FAULTDATA),A
        RET

        INCLUDE "cursor.inc"

; State shared with the interrupt handler (common memory).
MouseSnapshotStart:
MsOwner:        DB      0
MsPhase:        DB      0
MsHdr:          DB      0
MsBtnIsr:       DB      7
MsAccDX:        DW      0
MsAccDY:        DW      0
MsFault:        DB      0
MsEvHead:       DB      0
MsEvTail:       DB      0
MsEvQ:          DS      40

; Main-loop state.
MsBtnPub:       DB      7
MouseBtnState:  DB      7               ; bit 2 left, 1 middle, 0 right; 0 = down
MouseSense:     DB      0               ; motion is multiplied by 2^(0-3)
MsPress:        DB      0               ; bit 6 input, bit 5 mouse event
MsPX:           DW      0               ; physical pointer position
MsPY:           DB      0
MsShown:        DB      0
MsDX:           DW      0               ; position the pointer is drawn at
MsDY:           DB      0
MsRow:          DB      0
MsRows:         DB      0
MsCol0:         DB      0
MsNCols:        DB      0
MsShift:        DB      0
MsBuf:          DS      4
MsSave:         DS      CURSOR_ROWS*2
MsSnapshotEnd:

        IFDEF MSE_SELFTEST
; Live test: take the mouse at logical (160,100) with recording callbacks.
; The runner feeds packets to the emulated serial port and reads the results.
MseSelfTestInit:
        LD      HL,160
        LD      (R11L),HL
        LD      B,1
        LD      C,100
        CALL    StartMouseMode
        LD      HL,MseTestMouse
        LD      (MOUSEVECTOR),HL
        LD      HL,MseTestInput
        LD      (INPUTVECTOR),HL
        LD      HL,MseTestFault
        LD      (MOUSEFAULTVEC),HL
        RET

MseTestMouse:
        LD      A,(MseCntMouse)
        LD      E,A
        INC     A
        LD      (MseCntMouse),A
        LD      A,E
        CP      16
        RET     NC
        LD      D,0
        LD      HL,MseLog
        ADD     HL,DE
        LD      A,(MOUSEDATA)
        LD      (HL),A
        RET

MseTestInput:
        LD      HL,MseCntInput
        INC     (HL)
        RET

MseTestFault:
        LD      HL,MseFaultSeen
        LD      A,(FAULTDATA)
        OR      (HL)
        LD      (HL),A
        RET

MseCntMouse:    DB      0
MseCntInput:    DB      0
MseFaultSeen:   DB      0
MseLog:         DS      16
        ENDIF
