; Keyboard: Model 4 matrix scanner, translator and GEOS key queue
; (generated-specs/geos-keyboard-setup.md).
;
; KbdScan runs from the RTC interrupt. It debounces the matrix (two equal
; samples), turns new presses into GEOS key codes and queues them in a
; 15-byte ring. MainLoop and GetNextChar drain the ring.
; Matrix rows are active high; row 7 bits 0-2 are Shift, Shift, Control.
; Key index = 8 * row + bit.

KBD_ROW0          EQU 0F401H    ; row n is at 0F400H + (1 << n)
KBD_IDX_CLEAR     EQU 49
KBD_IDX_BREAK     EQU 50
KBD_IDX_ZERO      EQU 32
KBD_IDX_CAPS      EQU 59
KBD_IDX_NOREPEAT  EQU 56        ; row 7 keys (Caps, F1-F3) do not repeat
KBD_REPEAT_DELAY  EQU 45        ; ticks at 60 Hz = 0.75 s
KBD_REPEAT_RATE   EQU 4         ; ticks = 0.067 s
KBD_MOD_ROW       EQU KbdCur+7
KBD_CLEAR_ROW     EQU KbdCur+6

KbdInit:
        LD      HL,KBD_ROW0
        LD      IX,KbdRaw
        LD      B,8
KbdInitLoop:
        LD      A,(HL)
        LD      (IX+0),A
        LD      (IX+8),A
        LD      (IX+16),A
        INC     IX
        SLA     L
        DJNZ    KbdInitLoop
        XOR     A
        LD      (KbdQueHead),A
        LD      (KbdQueTail),A
        LD      (PressFlag),A
        LD      (KbdCaps),A
        LD      (KbdOverflow),A
        LD      (KEYDATA),A
        LD      (KEYVECTOR),A
        LD      (KEYVECTOR+1),A
        DEC     A
        LD      (KbdRepKey),A
        RET

KbdReadRows:
        IFNDEF KBD_SELFTEST
        LD      HL,KBD_ROW0
        LD      DE,KbdCur
        LD      B,8
KbdReadLoop:
        LD      A,(HL)
        LD      (DE),A
        INC     DE
        SLA     L
        DJNZ    KbdReadLoop
        ENDIF
        RET

; KbdScan: called from the RTC interrupt (all registers are saved by caller).
KbdScan:
        CALL    KbdReadRows
        LD      IX,KbdRaw
        LD      D,0
KbdRowLoop:
        LD      A,(IX+16)
        CP      (IX+0)
        JR      Z,KbdSame
        LD      (IX+0),A                ; changed: wait for a second sample
        JR      KbdNextRow
KbdSame:
        LD      E,A
        CP      (IX+8)
        JR      Z,KbdNextRow
        LD      A,(IX+8)
        CPL
        AND     E                       ; newly pressed bits
        LD      (IX+8),E
        LD      B,A
        LD      A,D
        CP      7
        LD      A,B
        JR      NZ,KbdNoMask
        AND     78H                     ; ignore Shift/Control as keys
KbdNoMask:
        LD      B,A
        OR      A
        CALL    NZ,KbdPressRow
KbdNextRow:
        INC     IX
        INC     D
        LD      A,D
        CP      8
        JR      NZ,KbdRowLoop
        JP      KbdRepeat

; B = new key bits, D = row. Preserves IX and D.
KbdPressRow:
        PUSH    IX
        PUSH    DE
        LD      A,D
        ADD     A,A
        ADD     A,A
        ADD     A,A
        LD      C,A
        LD      E,B
        LD      B,8
KbdBitLoop:
        SRL     E
        JR      NC,KbdBitNext
        PUSH    BC
        PUSH    DE
        LD      A,C
        CALL    KbdKeyDown
        POP     DE
        POP     BC
KbdBitNext:
        INC     C
        DJNZ    KbdBitLoop
        POP     DE
        POP     IX
        RET

; A = key index.
KbdKeyDown:
        LD      (KbdKeyIdx),A
        CP      KBD_IDX_CAPS
        JR      Z,KbdToggleCaps
        CP      KBD_IDX_ZERO
        JR      NZ,KbdXlate
        LD      A,(KBD_MOD_ROW)         ; Shift-0 also toggles caps lock
        AND     03H
        JR      NZ,KbdToggleCaps
KbdXlate:
        LD      A,(KbdKeyIdx)
        CALL    KbdTranslate
        OR      A
        RET     Z
        CALL    KbdEnqueue
        LD      A,(KbdKeyIdx)
        CP      KBD_IDX_BREAK
        JR      Z,KbdNoRepeat
        CP      KBD_IDX_NOREPEAT
        JR      NC,KbdNoRepeat
        LD      (KbdRepKey),A
        LD      A,(GeosTick)
        ADD     A,KBD_REPEAT_DELAY
        LD      (KbdRepDue),A
        RET
KbdNoRepeat:
        LD      A,0FFH
        LD      (KbdRepKey),A
        RET
KbdToggleCaps:
        LD      A,(KbdCaps)
        XOR     0FFH
        LD      (KbdCaps),A
        RET

; Auto-repeat of the most recently pressed key.
KbdRepeat:
        LD      A,(KbdRepKey)
        CP      0FFH
        RET     Z
        LD      C,A
        RRCA
        RRCA
        RRCA
        AND     07H                     ; row
        LD      E,A
        LD      D,0
        LD      HL,KbdRaw+8
        ADD     HL,DE
        LD      A,C
        AND     07H
        INC     A
        LD      B,A
        LD      A,(HL)
KbdRepShift:
        RRA
        DJNZ    KbdRepShift
        JR      NC,KbdRepStop           ; released
        LD      A,(GeosTick)
        LD      HL,KbdRepDue
        SUB     (HL)
        RET     M                       ; not due yet
        LD      A,C
        CALL    KbdTranslate
        OR      A
        JR      Z,KbdRepNext
        CALL    KbdEnqueue
KbdRepNext:
        LD      A,(KbdRepDue)
        ADD     A,KBD_REPEAT_RATE
        LD      (KbdRepDue),A
        RET
KbdRepStop:
        LD      A,0FFH
        LD      (KbdRepKey),A
        RET

; A = key index -> A = GEOS code (0 = none). Clear + printable sets bit 7.
KbdTranslate:
        CALL    KbdTranslateCore
        OR      A
        RET     Z
        CP      20H
        RET     C
        CP      7FH
        RET     NC
        LD      D,A
        LD      A,(KBD_CLEAR_ROW)
        BIT     1,A
        LD      A,D
        RET     Z
        OR      80H
        RET

KbdTranslateCore:
        LD      E,A
        LD      D,0
        LD      A,(KBD_MOD_ROW)
        LD      C,A                     ; C = row 7 sample
        AND     03H
        LD      B,A                     ; B <> 0 when Shift is down
        LD      A,E
        CP      27
        JR      NC,KbdNotLetter
        OR      A
        JR      Z,KbdAtSign
        BIT     2,C                     ; Control: A-Z -> 01-1A
        RET     NZ
        ADD     A,60H
        LD      D,A
        LD      A,(KbdCaps)
        OR      B
        LD      A,D
        RET     Z
        SUB     20H
        RET
KbdAtSign:
        LD      A,B
        OR      A
        LD      A,'@'
        RET     Z
        LD      A,60H
        RET
KbdNotLetter:
        CP      32
        JR      C,KbdNoKey
        LD      HL,KbdUnshift-32
        LD      A,B
        OR      A
        JR      Z,KbdTabAdd
        LD      HL,KbdShift-32
KbdTabAdd:
        ADD     HL,DE
        LD      A,(HL)
        RET
KbdNoKey:
        XOR     A
        RET

; A = code. Drops the newest key when the queue is full.
KbdEnqueue:
        PUSH    AF
        LD      A,(KbdQueTail)
        LD      E,A
        LD      D,0
        INC     A
        AND     0FH
        LD      B,A
        LD      HL,KbdQueHead
        CP      (HL)
        JR      Z,KbdQueFull
        LD      HL,KbdQueue
        ADD     HL,DE
        POP     AF
        LD      (HL),A
        LD      A,B
        LD      (KbdQueTail),A
        LD      A,(PressFlag)
        OR      80H
        LD      (PressFlag),A
        RET
KbdQueFull:
        POP     AF
        LD      A,1
        LD      (KbdOverflow),A
        RET

; GetNextChar service: A = next key (also stored in keyData) or 0 if empty.
GetNextChar:
        LD      A,I
        PUSH    AF
        DI
        LD      A,(KbdQueHead)
        LD      HL,KbdQueTail
        CP      (HL)
        LD      C,0
        JR      Z,KbdDeqDone
        LD      E,A
        LD      D,0
        LD      HL,KbdQueue
        ADD     HL,DE
        LD      C,(HL)
        INC     A
        AND     0FH
        LD      (KbdQueHead),A
        LD      HL,KbdQueTail
        CP      (HL)
        JR      NZ,KbdDeqKey
        LD      A,(PressFlag)
        AND     7FH
        LD      (PressFlag),A
KbdDeqKey:
        LD      A,C
        LD      (KEYDATA),A
KbdDeqDone:
        POP     AF
        LD      A,C
        RET     PO
        EI
        RET

; Translation tables for key indexes 32-63 (matrix rows 4-7).
; Control codes follow geossym const.inc (KEY_*).
KbdUnshift:
        DB      '0','1','2','3','4','5','6','7'
        DB      '8','9',':',';',',','-','.','/'
        DB      0DH,12H,16H,10H,11H,08H,1EH,20H
        DB      0,0,0,0,01H,03H,05H,0
KbdShift:
        DB      0,'!',22H,'#','$','%','&',27H
        DB      '(',')','*','+','<','=','>','?'
        DB      0DH,13H,1BH,10H,11H,1CH,1DH,20H
        DB      0,0,0,0,02H,04H,06H,0

; State (common memory).
KbdSnapshotStart:
KbdRaw:         DS      8               ; last sample
KbdStable:      DS      8               ; debounced image
KbdCur:         DS      8               ; current sample
KbdQueHead:     DB      0
KbdQueTail:     DB      0
KbdQueue:       DS      16
KbdCaps:        DB      0
KbdOverflow:    DB      0
KbdRepKey:      DB      0FFH
KbdRepDue:      DB      0
KbdKeyIdx:      DB      0
PressFlag:      DB      0               ; bit 7: key queue not empty
KbdSnapshotEnd:

        IFDEF KBD_SELFTEST
; Drive the scanner with injected matrix samples (KBD_SELFTEST disables the
; hardware read) and check the translated queue contents.
; GEOS_SELFTEST+3: 0 = pass, 6 = translation mismatch (step in +4),
; 7 = repeat wrong, 8 = queue capacity wrong.
KbdSelfTest:
        XOR     A
        LD      (GEOS_SELFTEST+3),A
        LD      (KbdTestStep),A
        LD      HL,KbdRaw
        LD      DE,KbdRaw+1
        LD      BC,23
        LD      (HL),A
        LDIR
        LD      HL,KbdTestSteps
KbdTestLoop:
        LD      A,(HL)
        CP      0FFH
        JR      Z,KbdTestRepeat
        LD      (KbdCur+7),A
        INC     HL
        LD      A,(HL)
        LD      (KbdCur+6),A
        INC     HL
        LD      A,(HL)
        LD      (KbdCur+4),A
        INC     HL
        LD      A,(HL)
        LD      (KbdCur),A
        INC     HL
        PUSH    HL
        CALL    KbdScan
        CALL    KbdScan
        CALL    GetNextChar
        POP     HL
        LD      C,A
        LD      A,(KbdTestStep)
        INC     A
        LD      (KbdTestStep),A
        LD      A,C
        CP      (HL)
        INC     HL
        JR      NZ,KbdTestMismatch
        PUSH    HL
        CALL    GetNextChar             ; no extra keys may be queued
        POP     HL
        OR      A
        JR      Z,KbdTestLoop
KbdTestMismatch:
        LD      A,(KbdTestStep)
        LD      (GEOS_SELFTEST+4),A
        LD      A,6
        LD      (GEOS_SELFTEST+3),A
        RET
KbdTestRepeat:
        XOR     A
        LD      (KbdCur+4),A
        LD      (KbdCur+6),A
        LD      (KbdCur+7),A
        LD      A,04H                   ; key 'b'
        LD      (KbdCur),A
        CALL    KbdScan
        CALL    KbdScan
        CALL    GetNextChar
        CP      'b'
        JR      NZ,KbdTestRepBad
        LD      A,(GeosTick)
        PUSH    AF
        ADD     A,KBD_REPEAT_DELAY+1
        LD      (GeosTick),A
        CALL    KbdScan
        CALL    GetNextChar
        CP      'b'
        JR      NZ,KbdTestRepPop
        CALL    KbdScan                 ; same tick: not due again
        CALL    GetNextChar
        OR      A
        JR      NZ,KbdTestRepPop
        POP     AF
        LD      (GeosTick),A
        XOR     A
        LD      (KbdCur),A
        CALL    KbdScan
        CALL    KbdScan
        LD      B,20
KbdTestFill:
        LD      A,'x'
        PUSH    BC
        CALL    KbdEnqueue
        POP     BC
        DJNZ    KbdTestFill
        LD      B,0
KbdTestDrain:
        CALL    GetNextChar
        OR      A
        JR      Z,KbdTestCount
        INC     B
        JR      KbdTestDrain
KbdTestCount:
        LD      A,B
        CP      15
        RET     Z
        LD      A,8
        LD      (GEOS_SELFTEST+3),A
        RET
KbdTestRepPop:
        POP     AF
KbdTestRepBad:
        LD      A,7
        LD      (GEOS_SELFTEST+3),A
        RET

KbdTestStep:    DB      0

; Row 7, row 6, row 4, row 0 samples and the expected GEOS code (0 = none).
KbdTestSteps:
        DB      00H,00H,00H,02H,'a'
        DB      00H,00H,00H,00H,00H
        DB      01H,00H,00H,02H,'A'
        DB      00H,00H,00H,00H,00H
        DB      04H,00H,00H,08H,03H
        DB      00H,00H,00H,00H,00H
        DB      00H,01H,00H,00H,0DH
        DB      00H,00H,00H,00H,00H
        DB      00H,40H,00H,00H,1EH
        DB      00H,00H,00H,00H,00H
        DB      10H,00H,00H,00H,01H
        DB      00H,00H,00H,00H,00H
        DB      11H,00H,00H,00H,02H
        DB      00H,00H,00H,00H,00H
        DB      00H,02H,00H,00H,12H
        DB      00H,02H,00H,02H,0E1H
        DB      00H,00H,00H,00H,00H
        DB      00H,00H,02H,00H,'1'
        DB      00H,00H,00H,00H,00H
        DB      01H,00H,02H,00H,'!'
        DB      00H,00H,00H,00H,00H
        DB      08H,00H,00H,00H,00H
        DB      00H,00H,00H,00H,00H
        DB      00H,00H,00H,02H,'A'
        DB      00H,00H,00H,00H,00H
        DB      08H,00H,00H,00H,00H
        DB      00H,00H,00H,00H,00H
        DB      00H,00H,00H,02H,'a'
        DB      00H,00H,00H,00H,00H
        DB      0FFH
        ENDIF
