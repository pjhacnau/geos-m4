; UTIL_SELFTEST: exercise the memory, math and PutDecimal services through
; the call gate at $0040 and leave the results for tools/run_util_test.py.

        CALLSVC MACRO svc
        LD      A,svc
        CALL    0040H
        ENDM

        SETWORD MACRO reg,value
        LD      HL,value
        LD      (reg),HL
        ENDM

        SAVEWORD MACRO zp,dest
        LD      HL,(zp)
        LD      (dest),HL
        ENDM

; Store the 16 bytes 0..15 at SELFTEST_IN.
UtilFillSeq:
        LD      HL,SELFTEST_IN
        XOR     A
UtilFillSeqLoop:
        LD      (HL),A
        INC     HL
        INC     A
        CP      16
        JR      NZ,UtilFillSeqLoop
        RET

UtilSelfTest:
        CALL    UtilFillSeq
        SETWORD R0L,SELFTEST_IN+2
        SETWORD R1L,SELFTEST_IN
        SETWORD R2L,8
        CALLSVC GEOS_SVC_MOVEDATA
        LD      HL,SELFTEST_IN
        LD      DE,UtilResA
        LD      BC,16
        LDIR

        CALL    UtilFillSeq
        SETWORD R0L,SELFTEST_IN
        SETWORD R1L,SELFTEST_IN+2
        SETWORD R2L,8
        CALLSVC GEOS_SVC_MOVEDATA
        LD      HL,SELFTEST_IN
        LD      DE,UtilResB
        LD      BC,16
        LDIR

        LD      HL,SELFTEST_OUT
        LD      DE,SELFTEST_OUT+1
        LD      BC,15
        LD      (HL),011H
        LDIR
        SETWORD R0L,5
        SETWORD R1L,SELFTEST_OUT+1
        LD      A,0AAH
        LD      (R2L),A
        CALLSVC GEOS_SVC_FILLRAM
        SETWORD R0L,0
        SETWORD R1L,SELFTEST_OUT+10
        LD      A,0BBH
        LD      (R2L),A
        CALLSVC GEOS_SVC_FILLRAM
        LD      HL,SELFTEST_OUT
        LD      DE,UtilResC
        LD      BC,16
        LDIR

        CALL    UtilFillSeq
        CALLSVC GEOS_SVC_I_MOVEDATA
        DW      SELFTEST_IN+1
        DW      SELFTEST_OUT+8
        DW      4
        CALLSVC GEOS_SVC_I_FILLRAM
        DW      3
        DW      SELFTEST_OUT+13
        DB      0CCH
        LD      A,0C3H
        LD      (UtilInlineMarker),A
        LD      HL,SELFTEST_OUT
        LD      DE,UtilResD
        LD      BC,16
        LDIR

        ; Multiplication: X and Y address the words in R0 and R1.
        SETWORD R0L,200
        SETWORD R1L,199
        LD      B,R0L
        LD      C,R1L
        CALLSVC GEOS_SVC_BBMULT
        SAVEWORD R0L,UtilMath
        SETWORD R0L,1234
        SETWORD R1L,0FF00H+200
        LD      B,R0L
        LD      C,R1L
        CALLSVC GEOS_SVC_BMULT
        SAVEWORD R0L,UtilMath+2
        SAVEWORD R1L,UtilMath+4
        SETWORD R0L,300
        SETWORD R1L,217
        LD      B,R0L
        LD      C,R1L
        CALLSVC GEOS_SVC_DMULT
        SAVEWORD R0L,UtilMath+6

        SETWORD R0L,40000
        SETWORD R1L,7
        LD      B,R0L
        LD      C,R1L
        CALLSVC GEOS_SVC_DDIV
        SAVEWORD R0L,UtilMath+8
        SAVEWORD R8L,UtilMath+10
        SETWORD R0L,0FFFFH
        SETWORD R1L,08001H
        LD      B,R0L
        LD      C,R1L
        CALLSVC GEOS_SVC_DDIV
        SAVEWORD R0L,UtilMath+12
        SAVEWORD R8L,UtilMath+14
        SETWORD R0L,1234
        SETWORD R1L,0
        LD      B,R0L
        LD      C,R1L
        CALLSVC GEOS_SVC_DDIV
        SAVEWORD R0L,UtilMath+16
        SAVEWORD R8L,UtilMath+18

        SETWORD R0L,0100H
        LD      B,R0L
        CALLSVC GEOS_SVC_DDEC
        SAVEWORD R0L,UtilMath+20
        SETWORD R0L,0
        LD      B,R0L
        CALLSVC GEOS_SVC_DDEC
        SAVEWORD R0L,UtilMath+22
        SETWORD R0L,08001H
        LD      B,R0L
        LD      C,3
        CALLSVC GEOS_SVC_DSHIFTRIGHT
        SAVEWORD R0L,UtilMath+24
        SETWORD R0L,0ABCDH
        LD      B,R0L
        LD      C,0
        CALLSVC GEOS_SVC_DSHIFTRIGHT
        SAVEWORD R0L,UtilMath+26

        LD      BC,0
        CALLSVC GEOS_SVC_CALLROUTINE
        LD      A,(UtilCalled)
        LD      (UtilCallResult),A
        LD      BC,UtilCallTarget
        CALLSVC GEOS_SVC_CALLROUTINE
        LD      A,(UtilCalled)
        LD      (UtilCallResult+1),A

        CALLSVC GEOS_SVC_USESYSTEMFONT
        LD      B,'0'
        CALLSVC GEOS_SVC_GETCHARWIDTH
        LD      (UtilWidths),A
        LD      B,'4'
        CALLSVC GEOS_SVC_GETCHARWIDTH
        LD      (UtilWidths+1),A
        LD      B,'2'
        CALLSVC GEOS_SVC_GETCHARWIDTH
        LD      (UtilWidths+2),A
        LD      B,'1'
        CALLSVC GEOS_SVC_GETCHARWIDTH
        LD      (UtilWidths+3),A

        LD      HL,UtilDecimalCases
        LD      (UtilCasePtr),HL
        LD      HL,UtilDecimal
        LD      (UtilOutPtr),HL
UtilDecimalLoop:
        LD      HL,(UtilCasePtr)
        LD      A,(HL)
        CP      0FFH
        JR      Z,UtilDecimalDone
        LD      C,A
        INC     HL
        LD      A,(HL)
        LD      (R0L),A
        INC     HL
        LD      A,(HL)
        LD      (R0H),A
        INC     HL
        LD      (UtilCasePtr),HL
        SETWORD R11L,10
        LD      A,20
        LD      (R1H),A
        LD      B,C
        CALLSVC GEOS_SVC_PUTDECIMAL
        LD      DE,(UtilOutPtr)
        LD      HL,(R11L)
        EX      DE,HL
        LD      (HL),E
        INC     HL
        LD      (HL),D
        INC     HL
        LD      (UtilOutPtr),HL
        JR      UtilDecimalLoop
UtilDecimalDone:
        LD      A,05AH
        LD      (UtilDone),A
        RET

UtilCallTarget:
        LD      A,1
        LD      (UtilCalled),A
        RET

; control byte, value word; terminated by $FF.
UtilDecimalCases:
        DB      068H
        DW      42
        DB      068H
        DW      0
        DB      0C0H
        DW      42
        DB      080H
        DW      42
        DB      0C0H
        DW      11111
        DB      048H
        DW      11111
        DB      0FFH

UtilResA:   DS      16
UtilResB:   DS      16
UtilResC:   DS      16
UtilResD:   DS      16
UtilMath:   DS      28
UtilCalled: DB      0
UtilCallResult: DS  2
UtilWidths: DS      4
UtilDecimal: DS     12
UtilInlineMarker: DB 0
UtilDone:   DB      0
UtilCasePtr: DW     0
UtilOutPtr: DW      0

UtilTestDone:
        JP      MainLoop
