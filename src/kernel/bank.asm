; Bank manager and GEOS RAM services (generated-specs/geos-bank-manager.md).
;
; Model 4 hardware banks 1 and 2 (32K each, visible at $8000-$FFFF) are
; presented to GEOS as one 64K "RAM bank" (R3L = 0): REU address $0000-$7FFF
; lives in hardware bank 1 and $8000-$FFFF in hardware bank 2. Every transfer
; goes through the common-memory bounce buffer, so the caller's buffer is only
; touched while bank 0 is selected. An alternate bank is mapped only inside a
; short DI window inside the common-memory core (common.asm).

; ProbeBanks: destructive probe of the upper window of banks 1 and 2.
; Sets GEOS_BANK_MASK (bit n = hardware bank n usable). Interrupts are off.
ProbeBanks:
        LD      A,(08000H)
        LD      (RamProbeSave),A
        LD      D,01H                   ; bank 0 always present
        LD      HL,08000H
        LD      A,05AH
        LD      (HL),A

        LD      C,0A1H
        LD      A,MODEL4_BANK1
        CALL    BankPoke
        LD      A,(HL)
        CP      05AH                    ; alias of bank 0: no extra RAM
        JR      NZ,ProbeDone
        LD      A,MODEL4_BANK1
        CALL    BankPeek
        CP      0A1H
        JR      NZ,ProbeDone
        SET     1,D

        LD      C,0A2H
        LD      A,MODEL4_BANK2
        CALL    BankPoke
        LD      A,(HL)
        CP      05AH
        JR      NZ,ProbeDone
        LD      A,MODEL4_BANK1
        CALL    BankPeek
        CP      0A1H                    ; bank 2 must not alias bank 1
        JR      NZ,ProbeDone
        LD      A,MODEL4_BANK2
        CALL    BankPeek
        CP      0A2H
        JR      NZ,ProbeDone
        SET     2,D
ProbeDone:
        LD      A,(RamProbeSave)
        LD      (08000H),A
        LD      A,D
        LD      (GEOS_BANK_MASK),A
        OR      A
        RET

RamProbeSave:
        DB      00H

; InitRamPages: mark pages absent or free according to GEOS_BANK_MASK.
InitRamPages:
        LD      A,(GEOS_BANK_MASK)
        LD      C,A
        LD      HL,RAM_PAGEMAP
        LD      B,128
        LD      A,0FFH
        BIT     1,C
        JR      Z,FillLow
        XOR     A
FillLow:
        LD      (HL),A
        INC     HL
        DJNZ    FillLow
        LD      B,128
        LD      A,0FFH
        BIT     2,C
        JR      Z,FillHigh
        XOR     A
FillHigh:
        LD      (HL),A
        INC     HL
        DJNZ    FillHigh
        OR      A
        RET

StashRAM:
        LD      B,0
        JR      DoRAMOp
FetchRAM:
        LD      B,1
        JR      DoRAMOp
SwapRAM:
        LD      B,2
        JR      DoRAMOp
VerifyRAM:
        LD      B,3

; DoRAMOp: B = 0 stash, 1 fetch, 2 swap, 3 verify.
; R0 = main address, R1 = address in the 64K RAM bank, R2 = byte count,
; R3L = RAM bank (0 only). Returns A = 0 and carry clear on success, else
; carry set with A = RAM_ERR_*. R0-R3 are preserved.
DoRAMOp:
        LD      A,B
        CP      4
        LD      A,RAM_ERR_BADOP
        JP      NC,RamFail
        LD      A,B
        LD      (RamOp),A
        LD      A,(R3L)
        OR      A
        LD      A,RAM_ERR_NOBANK
        JP      NZ,RamFail
        LD      HL,(R2L)
        LD      A,H
        OR      L
        RET     Z                       ; nothing to do (carry clear)
        LD      (RamLeft),HL
        EX      DE,HL
        LD      HL,(R1L)
        LD      (RamReu),HL
        CALL    RamCheckEnd
        LD      A,RAM_ERR_RANGE
        JP      C,RamFail
        LD      HL,(R0L)
        LD      (RamMain),HL
        LD      DE,(RamLeft)
        CALL    RamCheckEnd
        LD      A,RAM_ERR_RANGE
        JP      C,RamFail

        ; Required hardware banks: first byte decides bank 1 or 2, the last
        ; byte may add bank 2.
        LD      HL,(RamReu)
        LD      A,H
        RLCA
        LD      B,02H
        JR      NC,NeedFirst
        LD      B,04H
NeedFirst:
        LD      DE,(RamLeft)
        ADD     HL,DE
        DEC     HL
        LD      A,H
        RLCA
        JR      NC,NeedLast
        LD      A,B
        OR      04H
        LD      B,A
NeedLast:
        LD      A,(GEOS_BANK_MASK)
        AND     B
        CP      B
        LD      A,RAM_ERR_NOBANK
        JP      NZ,RamFail

RamLoop:
        LD      HL,(RamLeft)
        LD      A,H
        OR      L
        JP      Z,RamSuccess
        LD      BC,RAM_CHUNK
        OR      A
        SBC     HL,BC
        JR      NC,ChunkSized
        LD      BC,(RamLeft)
ChunkSized:
        LD      HL,(RamReu)             ; stay inside one 32K hardware bank
        LD      A,H
        AND     7FH
        LD      H,A
        EX      DE,HL
        LD      HL,08000H
        OR      A
        SBC     HL,DE                   ; bytes left in this hardware bank
        OR      A
        SBC     HL,BC
        JR      NC,ChunkFits
        ADD     HL,BC
        LD      B,H
        LD      C,L
ChunkFits:
        LD      (RamN),BC
        LD      HL,(RamReu)
        LD      A,H
        AND     7FH
        OR      80H
        LD      H,A
        LD      (RamWin),HL
        LD      A,(RamReu+1)
        RLCA
        LD      A,MODEL4_BANK1
        JR      NC,ChunkBank
        LD      A,MODEL4_BANK2
ChunkBank:
        LD      (RamCfg),A

        LD      A,I
        PUSH    AF                      ; P/V = interrupt state to restore
        DI
        LD      A,(RamOp)
        OR      A
        JR      Z,RamStash
        DEC     A
        JR      Z,RamFetch
        DEC     A
        JR      Z,RamSwap

RamVerify:
        CALL    RamWinToB
        LD      HL,RAM_BOUNCE+RAM_CHUNK
        LD      DE,(RamMain)
        LD      BC,(RamN)
VerifyLoop:
        LD      A,(DE)
        CP      (HL)
        JR      NZ,VerifyBad
        INC     HL
        INC     DE
        DEC     BC
        LD      A,B
        OR      C
        JR      NZ,VerifyLoop
        JR      ChunkDone
VerifyBad:
        POP     AF
        JP      PO,VerifyFail
        EI
VerifyFail:
        LD      A,RAM_ERR_VERIFY
        JR      RamFail

RamStash:
        CALL    RamMainToA
        CALL    RamAToWin
        JR      ChunkDone

RamFetch:
        CALL    RamWinToB
        LD      HL,RAM_BOUNCE+RAM_CHUNK
        LD      DE,(RamMain)
        LD      BC,(RamN)
        LDIR
        JR      ChunkDone

RamSwap:
        CALL    RamMainToA
        CALL    RamSwapWin
        LD      HL,RAM_BOUNCE+RAM_CHUNK
        LD      DE,(RamMain)
        LD      BC,(RamN)
        LDIR

ChunkDone:
        POP     AF
        JP      PO,ChunkAdvance
        EI
ChunkAdvance:
        LD      BC,(RamN)
        LD      HL,(RamMain)
        ADD     HL,BC
        LD      (RamMain),HL
        LD      HL,(RamReu)
        ADD     HL,BC
        LD      (RamReu),HL
        LD      HL,(RamLeft)
        OR      A
        SBC     HL,BC
        LD      (RamLeft),HL
        JP      RamLoop

RamSuccess:
        XOR     A
        RET

RamFail:
        LD      (GEOS_ERROR_CODE),A
        SCF
        RET

; RamCheckEnd: HL = start, DE = length. Carry set when start+length passes
; 64K (ending exactly at 64K is allowed).
RamCheckEnd:
        ADD     HL,DE
        RET     NC
        LD      A,H
        OR      L
        RET     Z
        SCF
        RET

; Bank 0 is selected on entry and exit of each helper below. Only the
; common-memory BankXfer touches a hardware bank. RamCfg holds the hardware
; bank of the current chunk.
RamMainToA:
        LD      HL,(RamMain)
        LD      DE,RAM_BOUNCE
        LD      BC,(RamN)
        LDIR
        RET

RamAToWin:
        LD      A,(RamCfg)
        LD      HL,RAM_BOUNCE
        LD      DE,(RamWin)
        LD      BC,(RamN)
        JP      BankXfer

RamWinToB:
        LD      A,(RamCfg)
        LD      HL,(RamWin)
        LD      DE,RAM_BOUNCE+RAM_CHUNK
        LD      BC,(RamN)
        JP      BankXfer

; Exchange the window with the bounce halves: A -> window, window -> B.
RamSwapWin:
        CALL    RamWinToB
        LD      A,(RamCfg)
        LD      HL,RAM_BOUNCE
        LD      DE,(RamWin)
        LD      BC,(RamN)
        JP      BankXfer

RamOp:
        DB      00H
RamCfg:
        DB      00H
RamMain:
        DW      0000H
RamReu:
        DW      0000H
RamLeft:
        DW      0000H
RamN:
        DW      0000H
RamWin:
        DW      0000H

; AllocRAM: B = pages (256 bytes each) of contiguous RAM-bank space.
; Returns R1 = RAM-bank address, A = 0, carry clear; otherwise carry set with
; A = RAM_ERR_NOSPACE (or RAM_ERR_RANGE for a zero request).
AllocRAM:
        LD      A,B
        OR      A
        LD      A,RAM_ERR_RANGE
        JP      Z,RamFail
        LD      C,B
        LD      HL,RAM_PAGEMAP
        LD      D,0                     ; run of free pages
        LD      E,0                     ; page index
AllocScan:
        LD      A,(HL)
        OR      A
        JR      NZ,AllocBreak
        INC     D
        LD      A,D
        CP      C
        JR      Z,AllocFound
        JR      AllocNext
AllocBreak:
        LD      D,0
AllocNext:
        INC     HL
        INC     E
        JR      NZ,AllocScan
        LD      A,RAM_ERR_NOSPACE
        JP      RamFail
AllocFound:
        LD      A,E
        SUB     C
        INC     A                       ; first page of the run
        LD      (R1H),A
        LD      L,A
        LD      H,HIGH RAM_PAGEMAP
        LD      B,C
AllocMark:
        LD      (HL),1
        INC     HL
        DJNZ    AllocMark
        XOR     A
        LD      (R1L),A
        RET

; FreeRAM: R1 = RAM-bank address from AllocRAM, B = pages. Carry set with
; RAM_ERR_RANGE when the span is not entirely allocated.
FreeRAM:
        LD      A,(R1L)
        OR      A
        LD      A,RAM_ERR_RANGE
        JP      NZ,RamFail
        LD      A,B
        OR      A
        LD      A,RAM_ERR_RANGE
        JP      Z,RamFail
        LD      A,(R1H)
        LD      E,A
        ADD     A,B
        JR      NC,FreeSpanOk
        OR      A
        LD      A,RAM_ERR_RANGE
        JP      NZ,RamFail
FreeSpanOk:
        LD      H,HIGH RAM_PAGEMAP
        LD      L,E
        LD      C,B
FreeCheck:
        LD      A,(HL)
        CP      1
        LD      A,RAM_ERR_RANGE
        JP      NZ,RamFail
        INC     HL
        DEC     C
        JR      NZ,FreeCheck
        LD      H,HIGH RAM_PAGEMAP
        LD      L,E
FreeClear:
        LD      (HL),0
        INC     HL
        DJNZ    FreeClear
        XOR     A
        RET

; GetRAMInfo: A = GEOS_BANK_MASK, R0 = free pages in the 64K RAM bank.
GetRAMInfo:
        LD      HL,RAM_PAGEMAP
        LD      DE,0
        LD      B,0
InfoScan:
        LD      A,(HL)
        OR      A
        JR      NZ,InfoNext
        INC     DE
InfoNext:
        INC     HL
        DJNZ    InfoScan
        LD      (R0L),DE
        LD      A,(GEOS_BANK_MASK)
        OR      A
        RET

        IFDEF BANK_SELFTEST
; Boot-time RAM-bank test. GEOS_BANKTEST = 0 on success, otherwise the
; number of the first failing step.
BankSelfTest:
        LD      A,(GEOS_BANK_MASK)
        CP      07H
        LD      A,1
        JP      NZ,BankTestDone
        LD      HL,SELFTEST_IN          ; pattern A in IN, B (= not A) in OUT
        LD      DE,SELFTEST_OUT
        LD      B,0
        LD      A,03CH
BankFill:
        LD      (HL),A
        CPL
        LD      (DE),A
        CPL
        INC     HL
        INC     DE
        ADD     A,5
        DJNZ    BankFill

        ; 2: stash 256 bytes straddling the 32K hardware-bank boundary.
        LD      HL,SELFTEST_IN
        LD      (R0L),HL
        LD      HL,07F80H
        LD      (R1L),HL
        LD      HL,00100H
        LD      (R2L),HL
        XOR     A
        LD      (R3L),A
        CALL    StashRAM
        LD      C,2
        JP      C,BankFailStep
        ; 3: verify matches.
        CALL    VerifyRAM
        LD      C,3
        JP      C,BankFailStep
        ; 4: swap with pattern B: OUT becomes pattern A.
        LD      HL,SELFTEST_OUT
        LD      (R0L),HL
        CALL    SwapRAM
        LD      C,4
        JP      C,BankFailStep
        LD      HL,SELFTEST_IN
        LD      DE,SELFTEST_OUT
        LD      B,0
BankCmpA:
        LD      A,(DE)
        CP      (HL)
        LD      C,5
        JP      NZ,BankFailStep
        INC     HL
        INC     DE
        DJNZ    BankCmpA
        ; 6: verify of pattern B against the (now swapped) bank must fail.
        LD      HL,SELFTEST_IN
        LD      (R0L),HL
        CALL    VerifyRAM
        LD      C,6
        JP      NC,BankFailStep
        CP      RAM_ERR_VERIFY
        JP      NZ,BankFailStep
        ; 7: fetch returns pattern B (= not A).
        LD      HL,SELFTEST_OUT
        LD      (R0L),HL
        CALL    FetchRAM
        LD      C,7
        JP      C,BankFailStep
        LD      HL,SELFTEST_IN
        LD      DE,SELFTEST_OUT
        LD      B,0
BankCmpB:
        LD      A,(DE)
        XOR     (HL)
        CP      0FFH
        LD      C,8
        JP      NZ,BankFailStep
        INC     HL
        INC     DE
        DJNZ    BankCmpB
        ; 9: range overrun is rejected.
        LD      HL,0FFFFH
        LD      (R1L),HL
        LD      HL,00002H
        LD      (R2L),HL
        CALL    FetchRAM
        LD      C,9
        JP      NC,BankFailStep
        CP      RAM_ERR_RANGE
        JP      NZ,BankFailStep
        ; 10: bank 0 stays selected and common state is intact.
        LD      A,(CurrentMemConfig)
        CP      MODEL4_BANK0
        LD      C,10
        JP      NZ,BankFailStep
        ; 11: allocator hands out distinct pages and reuses freed space.
        LD      B,2
        CALL    AllocRAM
        LD      C,11
        JP      C,BankFailStep
        LD      A,(R1H)
        LD      (BankTestPage),A
        OR      A
        JP      NZ,BankFailStep
        LD      B,1
        CALL    AllocRAM
        LD      C,12
        JP      C,BankFailStep
        LD      A,(R1H)
        CP      2
        JP      NZ,BankFailStep
        XOR     A
        LD      (R1L),A
        LD      (R1H),A
        LD      B,2
        CALL    FreeRAM
        LD      C,13
        JP      C,BankFailStep
        LD      B,1
        CALL    AllocRAM
        LD      C,14
        JP      C,BankFailStep
        LD      A,(R1H)
        OR      A
        JP      NZ,BankFailStep
        LD      B,0FFH                  ; no 255-page hole remains
        CALL    AllocRAM
        LD      C,15
        JP      NC,BankFailStep
        XOR     A
        JR      BankTestDone
BankFailStep:
        LD      A,C
BankTestDone:
        LD      (GEOS_BANKTEST),A
        RET
BankTestPage:
        DB      00H
        ENDIF
