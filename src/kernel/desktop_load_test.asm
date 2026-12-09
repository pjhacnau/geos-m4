; Exercise reload after successful and partially failed application loads.
DesktopLoadTestDispatch:
        LD      A,(DesktopLoadTestStage)
        OR      A
        JR      Z,DesktopLoadTestStart
        CP      1
        JR      Z,DesktopLoadTestReturned
        CP      2
        JR      Z,DesktopLoadTestFailedLaunch
        JP      DesktopLoadTestFailure

DesktopLoadTestStart:
        LD      A,(DesktopCount)
        CP      6
        JP      NZ,DesktopLoadTestFailure
        LD      HL,DesktopLoadTestSystemEntry
        LD      (R5L),HL
        CALL    DeleteFile
        JP      NC,DesktopLoadTestFailure
        CP      FS_ERR_BAD_TYPE
        JP      NZ,DesktopLoadTestFailure
        LD      A,2
        CALL    DesktopSetSelection
        LD      A,1
        LD      (DesktopLoadTestStage),A
        JP      DesktopActivate

DesktopLoadTestReturned:
        LD      A,(GEOS_LAUNCHTEST)
        CP      0A5H
        JP      NZ,DesktopLoadTestFailure
        LD      A,(DesktopSelection)
        CP      2
        JP      NZ,DesktopLoadTestFailure
        LD      A,(APP_AREA_BASE)
        CP      0F3H
        JP      NZ,DesktopLoadTestFailure
        LD      A,41
        LD      (DesktopItems+2*FS_ENTRY_SIZE+OFF_DE_TR_SC),A
        LD      A,2
        LD      (DesktopLoadTestStage),A
DesktopLoadTestFailedLaunchDiskReady:
        ; The runner mirrors this cached-entry change onto disk before launch.
        JP      DesktopActivate

DesktopLoadTestFailedLaunch:
        LD      A,(DesktopSelection)
        CP      2
        JR      NZ,DesktopLoadTestFailure
        LD      A,(DesktopError)
        CP      DERR_INV_TRACK
        JR      NZ,DesktopLoadTestFailure
        LD      A,(DesktopErrorKind)
        CP      2
        JR      NZ,DesktopLoadTestFailure
        LD      A,(APP_AREA_BASE)
        CP      0F3H
        JR      NZ,DesktopLoadTestFailure
        LD      A,3
        CALL    DesktopSetSelection
        LD      A,05CH
        LD      (DesktopPendingError),A
        CALL    DesktopActivate
        LD      A,(GEOS_LAUNCHTEST)
        CP      0A2H
        JR      NZ,DesktopLoadTestFailure
        LD      A,(APP_AREA_BASE)
        CP      0F3H
        JR      NZ,DesktopLoadTestFailure
        LD      A,(DesktopPendingError)
        CP      05CH
        JR      NZ,DesktopLoadTestFailure
        LD      A,(DesktopRestoreSelection)
        OR      A
        JR      NZ,DesktopLoadTestFailure
        LD      A,(DesktopSavedName)
        CP      'A'
        JR      NZ,DesktopLoadTestFailure
        XOR     A
        LD      (DesktopPendingError),A
        LD      A,3
        LD      (DesktopLoadTestStage),A
DesktopLoadTestDone:
        EI
        JP      MainLoop
DesktopLoadTestFailure:
        LD      A,0FFH
        LD      (DesktopLoadTestStage),A
        EI
        JP      MainLoop

DesktopLoadTestPoll:
        LD      A,(DesktopLoadTestStage)
        CP      1
        RET     NZ
        LD      A,(GEOS_LAUNCH_STATE)
        CP      1
        RET     NZ
        LD      A,(DesktopLoadTestExitQueued)
        OR      A
        RET     NZ
        INC     A
        LD      (DesktopLoadTestExitQueued),A
        LD      A,00DH
        DI
        CALL    KbdEnqueue
        EI
        RET

DesktopLoadTestStage: DB 0
DesktopLoadTestExitQueued: DB 0
DesktopLoadTestSystemEntry:
        DS      OFF_GFILE_TYPE
        DB      FILETYPE_DESKTOP_SYSTEM
