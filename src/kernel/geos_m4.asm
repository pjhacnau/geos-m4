        INCLUDE "platform.inc"
        INCLUDE "geos.inc"

        ORG KERNEL_BASE

        JP      CrossDeviceInit

        ORG KERNEL_BASE+3

CrossDeviceInit:
        DI
        XOR     A
        OUT     (PORT_NMI_MASK),A       ; stop LBOOT's FDC NMIs before changing vectors
        LD      SP,GEOS_STACK
        LD      (GEOS_INIT_STATE),A
        LD      (GEOS_ERROR_CODE),A

        IFDEF APP_AREA_TEST
        CALL    AppAreaFill
        ENDIF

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
        CALL    FsInit
        CALL    KbdInit
        CALL    MouseInit
        CALL    InitGraphics
        JR      C,InitFailure
        CALL    TextInit
        CALL    OpenDisk
        IFDEF DIRECTORY_SELFTEST
        CALL    DirectorySelfTest
        ENDIF
        IFDEF GEOS_FILE_SELFTEST
        CALL    FsLoadSelfTest
        ENDIF
        IFDEF BANK_SELFTEST
        CALL    BankSelfTest
        ENDIF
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

        IFDEF APP_AREA_TEST
        CALL    AppAreaCheck
        ENDIF
        LD      A,01H
        LD      (GEOS_INIT_STATE),A
        EI
        IFDEF PRODUCTION_LAUNCH_SELFTEST
        JP      ProductionLaunchSelfTest
        ENDIF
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
        LD      A,PROFILE_MODEL4
        LD      (GEOS_PROFILE),A
        CALL    ProbeBanks
        JP      InitRamPages

InstallVectors:
        ; LBOOT owns low memory until the CMD transfer; install vectors only
        ; after the entire kernel has been loaded.
        LD      A,0C3H                  ; JP nn
        LD      (0038H),A
        LD      (0040H),A
        LD      (0066H),A
        LD      HL,GEOSInterrupt
        LD      (0039H),HL
        LD      HL,GEOSCallGate
        LD      (0041H),HL
        LD      HL,NMIEntry
        LD      (0067H),HL
        IM      1
        XOR     A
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
        LD      (GEOS_LAUNCH_STATE),A
        LD      (GEOS_LAUNCH_TYPE),A
        LD      (GEOS_DA_ACTIVE),A
        LD      (GEOS_LAUNCH_ENTRY),A
        LD      (GEOS_LAUNCH_ENTRY+1),A
        LD      (GEOS_DESKTOP_ENTRY),A
        LD      (GEOS_DESKTOP_ENTRY+1),A
        IFDEF DESKTOP_IMAGE_BUILD
        LD      HL,DesktopManager
        ELSE
        LD      HL,DesktopEntry
        ENDIF
        LD      (GEOS_DESKTOP_ENTRY),HL
        XOR     A
        LD      (GEOS_DESKTOP_ACTIVE),A
        LD      (DesktopRestoreSelection),A
        RET

GEOSResetHandle:
        CALL    FirstInit
        IFDEF UTIL_SELFTEST
        CALL    UtilSelfTest
        JP      UtilTestDone
        ELSE
        IFDEF MSE_SELFTEST
        JP      MainLoop
        ELSE
        IFDEF DESKTOP_SELFTEST
        CALL    DesktopEntry
        CALL    DesktopSelectionSelfTest
        JP      MainLoop
        ELSE
        IFDEF DESKTOP_IMAGE_BUILD
        JP      EnterDesktop
        ELSE
        JP      DesktopEntry
        ENDIF
        ENDIF
        ENDIF
        ENDIF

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
        DW      FindBAMBit
        DW      FreeBlock
        DW      BlkAlloc
        DW      NxtBlkAlloc
        DW      Get1stDirEntry
        DW      GetNextDirEntry
        DW      FindFile
        DW      ReadFile
        DW      WriteFile
        DW      FollowChain
        DW      DeleteFile
        DW      AllocRAM
        DW      FreeRAM
        DW      GetRAMInfo
        DW      GetFile
        DW      LdFile
        DW      ReadRecord
        DW      LdDeskAcc
        DW      LdApplic
        DW      StartAppl
        DW      EnterDesktop
        IFDEF DESKTOP_IMAGE_BUILD
        DW      MoveData
        DW      FillRam
        DW      i_MoveData
        DW      i_FillRam
        DW      BBMult
        DW      BMult
        DW      DMult
        DW      Ddiv
        DW      Ddec
        DW      DShiftRight
        DW      PutDecimal
        DW      CallRoutine
        ENDIF

SetNewMode:
        CALL    InitGraphics
        RET

        INCLUDE "bank.asm"
        INCLUDE "filesystem.asm"
        INCLUDE "launch.asm"
        IFDEF DESKTOP_IMAGE_BUILD
        INCLUDE "desktop_manager.asm"
        ENDIF
        IFDEF LOADABLE_DESKTOP_SELFTEST
        INCLUDE "desktop_load_test.asm"
        ENDIF
        IFNDEF DESKTOP_IMAGE_BUILD
        INCLUDE "desktop.asm"
        ENDIF
        IFDEF DIRECTORY_SELFTEST
DirectorySelfTest:
        LD      HL,0A55AH
        LD      (FS_HEADER),HL
        LD      HL,DirectoryTestName
        LD      (R0L),HL
        CALL    FindFile
        LD      (DirectoryTestResult),A
        LD      A,0
        ADC     A,0
        LD      (DirectoryTestCarry),A
        LD      HL,(FS_ENTRY+30)
        LD      (DirectoryTestTail),HL
        RET
DirectoryTestName:   DB "MISSING FILE    "
DirectoryTestResult: DB 0
DirectoryTestCarry:  DB 0
DirectoryTestTail:   DW 0
        ENDIF
        IFDEF DESKTOP_LAUNCH_SELFTEST
        INCLUDE "desktop_launch_test.asm"
        ENDIF

        IFDEF PRODUCTION_LAUNCH_SELFTEST
ProductionLaunchSelfTest:
        LD      HL,ProductionLaunchAppName
        LD      (R0L),HL
        CALL    FindFile
        JP      C,ProductionLaunchMissing
        LD      HL,FS_ENTRY
        LD      (R9L),HL
        JP      LdApplic
ProductionLaunchMissing:
        LD      A,0EEH
        LD      (ProdLaunchEntered),A
        JP      MainLoop
ProductionLaunchAppName:
        DB      "APPTEST         "
ProdLaunchStack:
        DW      0
ProdLaunchIff:
        DB      0FFH
ProdLaunchEntered:
        DB      0
        ENDIF



GEOS_PROBE:
        DB      05AH

        IFDEF APP_AREA_TEST
; The kernel must never write the GEOS application area. Fill it at the
; start of boot, then confirm after all self-tests that it is unchanged.
AppAreaPattern:
        XOR     H
        XOR     5AH
        RET

AppAreaFill:
        LD      A,0FFH
        LD      (GEOS_APPTEST),A
        LD      HL,APP_AREA_BASE
AppFillLoop:
        LD      A,L
        CALL    AppAreaPattern
        LD      (HL),A
        INC     HL
        LD      A,H
        CP      (APP_AREA_END+1)/256
        JR      NZ,AppFillLoop
        RET

AppAreaCheck:
        LD      HL,APP_AREA_BASE
AppCheckLoop:
        LD      A,L
        CALL    AppAreaPattern
        CP      (HL)
        JR      NZ,AppCheckBad
        INC     HL
        LD      A,H
        CP      (APP_AREA_END+1)/256
        JR      NZ,AppCheckLoop
        XOR     A
        LD      (GEOS_APPTEST),A
        RET
AppCheckBad:
        LD      A,01H
        LD      (GEOS_APPTEST),A
        RET
        ENDIF

        INCLUDE "interrupt.asm"
        INCLUDE "keyboard.asm"
        INCLUDE "disk.asm"
        INCLUDE "graphics.asm"
        INCLUDE "mouse.asm"
        INCLUDE "text.asm"
        INCLUDE "screen.asm"
        INCLUDE "bitmap.asm"
        INCLUDE "sprites.asm"
        IFDEF DESKTOP_IMAGE_BUILD
        INCLUDE "util.asm"
        IFDEF UTIL_SELFTEST
        INCLUDE "util_test.asm"
        ENDIF
        ENDIF
KernelEnd:
        IF KernelEnd > KERNEL_LIMIT+1
        ERROR   kernel image overlaps RAM_PAGEMAP
        ENDIF

        ; Only these bytes sit below $8000; see common.asm.
        ORG     COMMON_CORE
        INCLUDE "common.asm"
        IF CommonCoreEnd > RAM_BOUNCE
        ERROR   common core overlaps the bounce buffer
        ENDIF

        IFDEF DESKTOP_IMAGE_BUILD
        ORG     APP_AREA_BASE
        INCLUDE "desktop.asm"
DesktopImageEnd:
        IF DesktopImageEnd > APP_AREA_END+1
        ERROR   desktop image exceeds application area
        ENDIF
        ENDIF

        END
