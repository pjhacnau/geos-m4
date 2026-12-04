; Interrupt processing: IM 1 RST 38h dispatcher and the NMI stub
; (generated-specs/geos-interrupt-processing.md).
;
; Everything here lives in common memory (below $8000). The handler runs on
; its own stack, saves the memory-configuration image, selects bank 0, samples
; the Model 4 latch (port $E0, active low), services only bounded hardware
; work (RTC tick) and leaves GEOS callbacks to MainLoop through IrqPending.

IRQ_RTC_BIT       EQU 2
IRQ_SERIAL_RX_BIT EQU 5
IRQ_MASK_RTC      EQU 04H
IRQ_KNOWN         EQU 24H       ; bits with a handler (serial added by mouse)

IRQ_PEND_TICK     EQU 01H

; GEOSInterrupt: RST 38h entry (interrupts are disabled by the CPU).
GEOSInterrupt:
        LD      (IrqSavedSP),SP
        LD      SP,GEOS_IRQ_STACK
        PUSH    AF
        PUSH    BC
        PUSH    DE
        PUSH    HL
        PUSH    IX
        PUSH    IY
        LD      A,(CurrentMemConfig)
        PUSH    AF
        LD      A,MODEL4_ALL_RAM
        OUT     (PORT_MEMCFG),A         ; bank 0 plus common memory

        IN      A,(PORT_INT_LATCH)
        CPL                             ; latch bits are active low
        LD      B,A
        LD      A,(IrqMask)
        AND     B
        LD      B,A
        BIT     IRQ_RTC_BIT,B
        CALL    NZ,IrqRtc
        BIT     IRQ_SERIAL_RX_BIT,B
        CALL    NZ,IrqSerialRx

        LD      A,B                     ; stuck or unowned sources: mask them
        AND     255-IRQ_KNOWN
        JR      Z,IrqDone
        CPL
        LD      C,A
        LD      A,(IrqMask)
        AND     C
        LD      (IrqMask),A
        OUT     (PORT_UART_MASK),A
IrqDone:
        POP     AF
        LD      (CurrentMemConfig),A
        OUT     (PORT_MEMCFG),A
        POP     IY
        POP     IX
        POP     HL
        POP     DE
        POP     BC
        POP     AF
        LD      SP,(IrqSavedSP)
        EI
        RET

; RTC: any read of port $EC clears the interrupt. Preserves B.
IrqRtc:
        IN      A,(PORT_MODOUT)
        LD      HL,GeosTick
        INC     (HL)
        JR      NZ,IrqRtcPending
        INC     HL
        INC     (HL)
        JR      NZ,IrqRtcPending
        INC     HL
        INC     (HL)
        JR      NZ,IrqRtcPending
        INC     HL
        INC     (HL)
IrqRtcPending:
        PUSH    BC
        CALL    KbdScan
        POP     BC
        LD      A,(IrqPending)
        OR      IRQ_PEND_TICK
        LD      (IrqPending),A
        RET

; NMI is reserved for FDC events: disable the FDC sources, flag the disk
; service and return with RETN. It never touches banks or GEOS state.
NMIEntry:
        PUSH    AF
        XOR     A
        OUT     (PORT_NMI_MASK),A
        LD      A,01H
        LD      (DiskNmiPending),A
        POP     AF
        RETN

; GetTick service: DE:HL = 32-bit tick count, read atomically.
GetTick:
        LD      A,I
        PUSH    AF
        DI
        LD      HL,(GeosTick)
        LD      DE,(GeosTick+2)
        POP     AF
        RET     PO
        EI
        RET

; MainLoop: sleep until an interrupt, then run deferred work.
MainLoop:
        HALT
MainLoopPoll:
        IFDEF DESKTOP_LAUNCH_SELFTEST
        CALL    DesktopLaunchTestPoll
        ENDIF
        IFDEF LOADABLE_DESKTOP_SELFTEST
        CALL    DesktopLoadTestPoll
        ENDIF
        LD      A,(IrqPending)
        OR      A
        JR      Z,MainLoopKeys
        DI
        LD      A,(IrqPending)
        LD      B,A
        XOR     A
        LD      (IrqPending),A
        EI
        BIT     0,B
        CALL    NZ,MainLoopTickWork
MainLoopKeys:
        CALL    ProcessMouse
        CALL    DoCheckButtons
        JP      MainLoop

MainLoopTickWork:
        LD      HL,(MainLoopTicks)
        INC     HL
        LD      (MainLoopTicks),HL
        RET

; Interrupt-visible state (common memory).
IrqSavedSP:
        DW      0
IrqMask:
        DB      0
IrqPending:
        DB      0
DiskNmiPending:
        DB      0
GeosTick:
        DW      0,0
MainLoopTicks:
        DW      0

        IFDEF INT_SELFTEST
; Verify that interrupts preserve every register and the memory-config image.
; GEOS_SELFTEST+2: 0 = pass, 4 = register/config corrupted, 5 = ticks missing.
IntSelfTest:
        LD      HL,(GeosTick)
        LD      (IntTick0),HL
        LD      IX,0DEF0H
        LD      IY,01357H
        LD      BC,01234H
        LD      DE,05678H
        LD      HL,09ABCH
        LD      A,0A5H
        EI
        HALT
        HALT
        HALT
        DI
        LD      (IntSaveBC),BC
        LD      (IntSaveDE),DE
        LD      (IntSaveHL),HL
        LD      (IntSaveIX),IX
        LD      (IntSaveIY),IY
        LD      (IntSaveA),A
        LD      A,4
        LD      HL,IntExpect
        LD      DE,IntSaveBC
        LD      B,IntExpectEnd-IntExpect
IntCompare:
        PUSH    AF
        LD      A,(DE)
        CP      (HL)
        JR      NZ,IntBad
        POP     AF
        INC     HL
        INC     DE
        DJNZ    IntCompare
        LD      A,(CurrentMemConfig)
        CP      MODEL4_ALL_RAM
        LD      A,4
        JR      NZ,IntStore
        LD      HL,(GeosTick)
        LD      DE,(IntTick0)
        OR      A
        SBC     HL,DE
        LD      A,5
        LD      DE,3
        JR      C,IntStore
        SBC     HL,DE                   ; carry clear here: need >= 3 ticks
        JR      C,IntStore
        XOR     A
        JR      IntStore
IntBad:
        POP     AF
        LD      A,4
IntStore:
        LD      (GEOS_SELFTEST+2),A
        RET
IntTick0:
        DW      0
IntSaveBC:
        DW      0
IntSaveDE:
        DW      0
IntSaveHL:
        DW      0
IntSaveIX:
        DW      0
IntSaveIY:
        DW      0
IntSaveA:
        DB      0
IntExpect:
        DW      01234H,05678H,09ABCH,0DEF0H,01357H
        DB      0A5H
IntExpectEnd:
        ENDIF
