        ORG 01300H

        INCLUDE "platform.inc"
        INCLUDE "geos.inc"

        JP      CrossDeviceInit

; RST 38h: common-memory interrupt entry.
        ORG 00038H
        JP      GEOSInterrupt

; NMI: FDC events only.
        ORG 00066H
        JP      NMIEntry

; RST 40h: GEOS service gate.
        ORG 00040H
        JP      GEOSCallGate

        ORG 01303H

CrossDeviceInit:
        DI
        LD      SP,GEOS_STACK
        XOR     A
        LD      (GEOS_INIT_STATE),A
        LD      (GEOS_ERROR_CODE),A

        ; The first image has a Model 4 boot contract. The boot sector has
        ; already selected this map; repeat it here so the kernel owns it.
        LD      A,MODEL4_ALL_RAM
        OUT     (PORT_MEMCFG),A
        LD      (CurrentMemConfig),A
        LD      A,MODEL4_MODOUT_FAST
        OUT     (PORT_MODOUT),A

        CALL    ProbeCommonRam
        JR      C,InitFailure
        CALL    InitBankManager
        JR      C,InitFailure
        CALL    InstallVectors
        CALL    InitWorkspace
        CALL    KbdInit
        CALL    MouseInit
        CALL    InitGraphics
        JR      C,InitFailure
        CALL    TextInit
        CALL    OpenDisk        ; failure is recorded in GEOS_DISK_ERROR
        IFDEF DISK_SELFTEST
        CALL    DiskSelfTest
        ENDIF
        IFDEF KBD_SELFTEST
        CALL    KbdSelfTest
        ENDIF
        IFDEF INT_SELFTEST
        CALL    IntSelfTest
        ENDIF
        IFDEF GFX_SELFTEST
        CALL    GfxSelfTest
        ENDIF
        IFDEF MSE_SELFTEST
        CALL    MseSelfTestInit
        ENDIF

        LD      A,01H
        LD      (GEOS_INIT_STATE),A
        EI
        JP      GEOSResetHandle

InitFailure:
        DI
        LD      A,0FFH
        LD      (GEOS_ERROR_CODE),A
FailureLoop:
        JR      FailureLoop

ProbeCommonRam:
        LD      HL,GEOS_PROBE
        LD      A,(HL)
        LD      B,A
        CPL
        LD      (HL),A
        CP      (HL)
        JR      NZ,ProbeFailed
        LD      (HL),B
        OR      A
        RET
ProbeFailed:
        SCF
        RET

InitBankManager:
        ; Bank 0 is mandatory. Alternate-bank probing is isolated so it can
        ; be replaced by the full destructive-test implementation.
        LD      A,PROFILE_MODEL4
        LD      (GEOS_PROFILE),A
        LD      A,01H
        LD      (GEOS_BANK_MASK),A
        LD      A,MODEL4_BANK0
        OUT     (PORT_MEMCFG),A
        LD      (CurrentMemConfig),A
        OR      A
        RET

InstallVectors:
        LD      HL,GEOSInterrupt
        LD      (0039H),HL
        LD      HL,GEOSCallGate
        LD      (0041H),HL
        IM      1
        XOR     A
        OUT     (PORT_NMI_MASK),A       ; no FDC NMI until a transfer needs it
        LD      (IrqPending),A
        LD      (DiskNmiPending),A
        LD      (GeosTick),A
        LD      (GeosTick+1),A
        LD      (GeosTick+2),A
        LD      (GeosTick+3),A
        LD      (MainLoopTicks),A
        LD      (MainLoopTicks+1),A
        IN      A,(PORT_MODOUT)         ; clear any pending RTC interrupt
        LD      A,IRQ_MASK_RTC
        LD      (IrqMask),A
        OUT     (PORT_UART_MASK),A
        RET

InitWorkspace:
        LD      HL,R0L
        LD      DE,R0L+1
        LD      BC,01FH
        XOR     A
        LD      (HL),A
        LDIR
        XOR     A
        LD      (GEOS_INPUT_STATE),A
        RET

GEOSResetHandle:
        CALL    FirstInit
        JP      MainLoop

FirstInit:
        LD      A,01H
        LD      (GEOS_INIT_STATE),A
        RET

GEOSCallGate:
        CP      GEOS_SVC_COUNT
        JR      NC,UnsupportedService
        LD      HL,ServiceTable
        LD      E,A
        LD      D,00H
        ADD     HL,DE
        ADD     HL,DE
        LD      E,(HL)
        INC     HL
        LD      D,(HL)
        EX      DE,HL
        JP      (HL)

UnsupportedService:
        LD      A,0FFH
        LD      (GEOS_ERROR_CODE),A
        SCF
        RET

ServiceTable:
        DW      FirstInit
        DW      MainLoop
        DW      GetNextChar
        DW      SetNewMode
        DW      StashRAM
        DW      FetchRAM
        DW      SwapRAM
        DW      VerifyRAM
        DW      DoRAMOp
        DW      ReadBlock
        DW      WriteBlock
        DW      GetDirHead
        DW      PutDirHead
        DW      OpenDisk
        DW      ChkDkGEOS
        DW      GetTick
        DW      SetPattern
        DW      Rectangle
        DW      FrameRectangle
        DW      InvertRectangle
        DW      HorizontalLine
        DW      InvertLine
        DW      VerticalLine
        DW      DrawLine
        DW      DrawPoint
        DW      TestPoint
        DW      StartMouseMode
        DW      ClearMouseMode
        DW      MouseOff
        DW      MouseUp
        DW      IsMseInRegion
        DW      DoCheckButtons
        DW      PutChar
        DW      SmallPutChar
        DW      PutString
        DW      GetCharWidth
        DW      GetRealSize
        DW      LoadCharSet
        DW      UseSystemFont
        DW      GetScanLine
        DW      BitmapUp
        DW      BitmapClip
        DW      BitOtherClip
        DW      RecoverRectangle
        DW      ImprintRectangle
        DW      SaveScreen
        DW      RecoverScreen
        DW      i_Rectangle
        DW      i_FrameRectangle
        DW      i_RecoverRectangle
        DW      i_ImprintRectangle
        DW      i_BitmapUp
        DW      DrawSprite
        DW      PosSprite
        DW      EnablSprite
        DW      DisablSprite

SetNewMode:
        CALL    InitGraphics
        RET

StashRAM:
        SCF
        RET

FetchRAM:
        SCF
        RET

SwapRAM:
        SCF
        RET

VerifyRAM:
        SCF
        RET

DoRAMOp:
        SCF
        RET

CurrentMemConfig:
        DB      MODEL4_ALL_RAM
GEOS_PROBE:
        DB      05AH

        INCLUDE "interrupt.asm"
        INCLUDE "keyboard.asm"
        INCLUDE "disk.asm"
        INCLUDE "graphics.asm"
        INCLUDE "mouse.asm"
        INCLUDE "text.asm"
        INCLUDE "screen.asm"
        INCLUDE "bitmap.asm"
        INCLUDE "sprites.asm"

        END
