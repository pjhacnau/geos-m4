; Production-path desktop launch fixture. The test disk is populated by the
; host runner; application startup and EnterDesktop retain production semantics.
DesktopLaunchTestRun:
        EI
        CALL    DesktopOpenFolder
        LD      A,1
        LD      (DesktopLaunchTestResult),A
        LD      A,00DH
        CALL    DesktopLaunchTestKey
        LD      A,(DesktopError)
        CP      FS_ERR_BAD_TYPE
        JP      NZ,DesktopLaunchTestFailed
        LD      A,(DesktopErrorKind)
        CP      1
        JP      NZ,DesktopLaunchTestFailed

        LD      A,2
        CALL    DesktopSetSelection
        LD      A,2
        LD      (DesktopLaunchTestResult),A
        LD      A,0FFH
        LD      (DesktopItems+2*FS_ENTRY_SIZE+OFF_GHDR_PTR),A
        LD      A,00DH
        CALL    DesktopLaunchTestKey
        LD      A,(DesktopError)
        CP      DERR_INV_TRACK
        JP      NZ,DesktopLaunchTestFailed
        LD      A,(DesktopErrorKind)
        CP      2
        JP      NZ,DesktopLaunchTestFailed
        LD      A,(GEOS_DESKTOP_ACTIVE)
        CP      1
        JP      NZ,DesktopLaunchTestFailed
        LD      A,2
        LD      (DesktopItems+2*FS_ENTRY_SIZE+OFF_GHDR_PTR),A
        LD      A,15
        LD      (DesktopItems+2*FS_ENTRY_SIZE+OFF_GHDR_PTR+1),A
        LD      A,00DH
        CALL    DesktopLaunchTestKey
        LD      A,(DesktopError)
        CP      FS_ERR_RANGE
        JP      NZ,DesktopLaunchTestFailed
        LD      A,(GEOS_LAUNCH_TYPE)
        OR      A
        JP      NZ,DesktopLaunchTestFailed
        LD      A,11
        LD      (DesktopItems+2*FS_ENTRY_SIZE+OFF_GHDR_PTR+1),A

        LD      A,3
        LD      (DesktopLaunchTestResult),A
        XOR     A
        LD      (GEOS_LAUNCHTEST),A
        LD      HL,250
        LD      (MOUSEXPOS),HL
        LD      A,45
        LD      (MOUSEYPOS),A
        LD      A,3
        CALL    MouseButtons
        CALL    DoCheckButtons
        LD      A,7
        CALL    MouseButtons
        CALL    DoCheckButtons
        LD      HL,42
        LD      (MOUSEXPOS),HL
        LD      A,120
        LD      (MOUSEYPOS),A
        LD      A,3
        CALL    MouseButtons
        CALL    DoCheckButtons
        LD      A,(DesktopSelection)
        CP      3
        JP      NZ,DesktopLaunchTestFailed
        LD      A,(GEOS_LAUNCHTEST)
        OR      A
        JP      NZ,DesktopLaunchTestFailed
        LD      A,7
        CALL    MouseButtons
        CALL    DoCheckButtons
        LD      A,(DesktopClickTick+3)
        XOR     080H
        LD      (DesktopClickTick+3),A
        LD      A,3
        CALL    MouseButtons
        CALL    DoCheckButtons
        LD      A,(GEOS_LAUNCHTEST)
        OR      A
        JP      NZ,DesktopLaunchTestFailed
        LD      A,7
        CALL    MouseButtons
        CALL    DoCheckButtons
        LD      A,3
        CALL    MouseButtons
        CALL    DoCheckButtons
        LD      A,(GEOS_LAUNCHTEST)
        CP      0A2H
        JP      NZ,DesktopLaunchTestFailed
        LD      A,(GEOS_DESKTOP_ACTIVE)
        CP      1
        JP      NZ,DesktopLaunchTestFailed

        LD      A,4
        LD      (DesktopLaunchTestResult),A
        LD      A,2
        CALL    DesktopSetSelection
        LD      A,1
        LD      (DesktopLaunchTestStage),A
        LD      A,00DH
        CALL    DesktopLaunchTestKey
        JP      DesktopLaunchTestFailed

DesktopLaunchTestKey:
        DI
        CALL    KbdEnqueue
        EI
        JP      DoCheckButtons

; The fixture application returns from init, then this queues an exit key for
; the application's installed key vector on a later main-loop iteration.
DesktopLaunchTestPoll:
        LD      A,(DesktopLaunchTestStage)
        CP      1
        RET     NZ
        LD      A,2
        LD      (DesktopLaunchTestStage),A
        LD      A,00DH
        DI
        CALL    KbdEnqueue
        EI
        RET

DesktopLaunchTestFailed:
        EI
        JP      MainLoop

DesktopLaunchTestStage:  DB 0
DesktopLaunchTestResult: DB 0FFH
