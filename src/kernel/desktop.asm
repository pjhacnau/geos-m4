; Built-in GEOS desktop. Complete directory entries are kept in a bounded
; six-item table so drawing and later launch selection share the same list.

DESKTOP_MAX_ITEMS EQU 6
DESKTOP_NAME_SIZE EQU 16
DESKTOP_DOUBLE_TICKS EQU 30

DesktopEntry:
        IFNDEF DESKTOP_SELFTEST
        DI
        LD      SP,GEOS_STACK
        ENDIF
        CALL    ClearMouseMode
        CALL    MouseInit
        CALL    InitMachine
        CALL    InitGraphics
        XOR     A
        LD      (GEOS_LAUNCH_STATE),A
        LD      (GEOS_LAUNCH_TYPE),A
        LD      (GEOS_ERROR_CODE),A
        LD      (DesktopError),A
        LD      (DesktopErrorKind),A
        LD      (DesktopDiskError),A
        LD      (DesktopClickValid),A
        LD      (DesktopCount),A
        LD      (DesktopOverflow),A
        LD      (DesktopDrawnFlag),A
        IFDEF DESKTOP_IMAGE_BUILD
        LD      A,(DesktopPendingError)
        OR      A
        JR      Z,DesktopNoPendingError
        LD      (DesktopError),A
        LD      (GEOS_ERROR_CODE),A
        LD      A,2
        LD      (DesktopErrorKind),A
        XOR     A
        LD      (DesktopPendingError),A
DesktopNoPendingError:
        ENDIF
        CALL    DesktopLoadItems
        LD      A,0FFH
        LD      (DesktopSelection),A
        LD      A,(DesktopCount)
        OR      A
        JR      Z,DesktopNoInitialSelection
        XOR     A
        LD      (DesktopSelection),A
        CALL    DesktopFindSavedSelection
DesktopNoInitialSelection:
        XOR     A
        LD      (DesktopRestoreSelection),A
        CALL    DesktopInitInput
        CALL    DesktopDraw
        LD      A,1
        LD      (DesktopDrawnFlag),A
        LD      (GEOS_DESKTOP_ACTIVE),A
        OR      A
DesktopDrawn:
        IFDEF LOADABLE_DESKTOP_SELFTEST
        JP      DesktopLoadTestDispatch
        ENDIF
        IFDEF DESKTOP_SELFTEST
        RET
        ELSE
        IFDEF DESKTOP_LAUNCH_SELFTEST
        LD      A,(DesktopLaunchTestStage)
        OR      A
        JP      Z,DesktopLaunchTestRun
        ENDIF
        EI
        JP      MainLoop
        ENDIF

DesktopLoadItems:
        LD      A,(GEOS_DISK_STATE)
        OR      A
        JR      NZ,DesktopLoadDirectory
        LD      A,(GEOS_DISK_ERROR)
        OR      A
        JR      NZ,DesktopLoadError
        LD      A,DERR_DEV_NOTFOUND
        JR      DesktopLoadError
DesktopLoadDirectory:
        CALL    Get1stDirEntry
        JR      C,DesktopLoadEnd
DesktopLoadNext:
        IFDEF DESKTOP_IMAGE_BUILD
        LD      A,(FS_ENTRY+OFF_GFILE_TYPE)
        CP      FILETYPE_DESKTOP_SYSTEM
        JR      NZ,DesktopVisibleItem
        CALL    GetNextDirEntry
        JR      NC,DesktopLoadNext
        JR      DesktopLoadEnd
DesktopVisibleItem:
        ENDIF
        LD      A,(DesktopCount)
        CP      DESKTOP_MAX_ITEMS
        JR      NC,DesktopLoadOverflow
        CALL    DesktopItemAddress
        EX      DE,HL
        LD      HL,FS_ENTRY
        LD      BC,FS_ENTRY_SIZE
        LDIR
        LD      HL,DesktopCount
        INC     (HL)
        CALL    GetNextDirEntry
        JR      NC,DesktopLoadNext
DesktopLoadEnd:
        CP      FS_ERR_FILE_NOT_FOUND
        RET     Z
DesktopLoadError:
        LD      (DesktopDiskError),A
        LD      (GEOS_ERROR_CODE),A
        XOR     A
        LD      (DesktopCount),A
        LD      (DesktopOverflow),A
        RET
DesktopLoadOverflow:
        LD      A,1
        LD      (DesktopOverflow),A
        RET

DesktopDraw:
        LD      B,2
        CALL    SetPattern
        LD      HL,0
        LD      (R3L),HL
        LD      HL,319
        LD      (R4L),HL
        XOR     A
        LD      (R2L),A
        LD      A,199
        LD      (R2H),A
        CALL    Rectangle

        LD      B,1
        CALL    SetPattern
        LD      HL,0
        LD      (R3L),HL
        LD      HL,319
        LD      (R4L),HL
        XOR     A
        LD      (R2L),A
        LD      A,18
        LD      (R2H),A
        CALL    Rectangle

        LD      A,SET_REVERSE
        LD      (currentMode),A
        LD      HL,DesktopTitle
        LD      (R0L),HL
        LD      HL,4
        LD      (R11L),HL
        LD      A,14
        LD      (R1H),A
        CALL    PutString
        XOR     A
        LD      (currentMode),A

        LD      A,(DesktopDiskError)
        OR      A
        JR      Z,DesktopDrawDirectory
        LD      HL,DesktopReadErrorText
        CP      DERR_INCOMPATIBLE
        JR      Z,DesktopDrawInvalidDisk
        CP      DERR_DEV_NOTFOUND
        JR      NZ,DesktopDrawMessage
        LD      HL,DesktopNoDriveText
        JR      DesktopDrawMessage
DesktopDrawInvalidDisk:
        LD      HL,DesktopInvalidDiskText
DesktopDrawMessage:
        LD      (R0L),HL
        LD      HL,8
        LD      (R11L),HL
        LD      A,96
        LD      (R1H),A
        CALL    PutString
        RET
DesktopDrawDirectory:
        LD      A,(DesktopCount)
        OR      A
        JR      NZ,DesktopDrawItems
        LD      HL,DesktopEmptyText
        LD      (R0L),HL
        LD      HL,8
        LD      (R11L),HL
        LD      A,96
        LD      (R1H),A
        CALL    PutString
        RET

DesktopDrawItems:
        XOR     A
        LD      (DesktopCurrentIndex),A
DesktopDrawItemLoop:
        LD      A,(DesktopCurrentIndex)
        CALL    DesktopDrawSelectedCell
        LD      A,(DesktopCurrentIndex)
        LD      L,A
        LD      H,0
        LD      DE,DesktopIconLeft
        ADD     HL,DE
        LD      A,(HL)
        LD      L,A
        LD      H,0
        LD      (R3L),HL
        LD      DE,24
        ADD     HL,DE
        LD      (R4L),HL

        LD      A,(DesktopCurrentIndex)
        LD      L,A
        LD      H,0
        LD      DE,DesktopIconTop
        ADD     HL,DE
        LD      A,(HL)
        LD      (R2L),A
        ADD     A,26
        LD      (R2H),A
        LD      B,0FFH
        CALL    FrameRectangle

        LD      A,(DesktopCurrentIndex)
        CALL    DesktopItemAddress
        LD      DE,OFF_FNAME
        ADD     HL,DE
        LD      DE,DesktopNameBuffer
        LD      BC,DESKTOP_NAME_SIZE
        LDIR
        CALL    DesktopTrimName

        LD      A,(DesktopCurrentIndex)
        LD      L,A
        LD      H,0
        LD      DE,DesktopLabelX
        ADD     HL,DE
        LD      A,(HL)
        LD      L,A
        LD      H,0
        LD      (R11L),HL
        LD      HL,DesktopNameBuffer
        LD      (R0L),HL

        LD      A,(DesktopCurrentIndex)
        LD      L,A
        LD      H,0
        LD      DE,DesktopLabelY
        ADD     HL,DE
        LD      A,(HL)
        LD      (R1H),A
        LD      A,(DesktopCurrentIndex)
        LD      B,A
        LD      A,(DesktopSelection)
        CP      B
        JR      NZ,DesktopLabelNormal
        LD      A,SET_REVERSE
        JR      DesktopLabelMode
DesktopLabelNormal:
        XOR     A
DesktopLabelMode:
        LD      (currentMode),A
        CALL    PutString
        XOR     A
        LD      (currentMode),A

        LD      HL,DesktopCurrentIndex
        INC     (HL)
        LD      A,(HL)
        LD      B,A
        LD      A,(DesktopCount)
        CP      B
        JR      Z,DesktopItemsDrawn
        JR      C,DesktopItemsDrawn
        JP      DesktopDrawItemLoop

DesktopItemsDrawn:
        LD      A,(DesktopErrorKind)
        OR      A
        JR      Z,DesktopDrawMore
        CP      1
        LD      HL,DesktopLoadErrorText
        JR      NZ,DesktopDrawStatus
        LD      HL,DesktopUnsupportedText
        JR      DesktopDrawStatus
DesktopDrawMore:
        LD      A,(DesktopOverflow)
        OR      A
        RET     Z
        LD      HL,DesktopMoreText
DesktopDrawStatus:
        LD      (R0L),HL
        LD      HL,8
        LD      (R11L),HL
        LD      A,192
        LD      (R1H),A
        JP      PutString

DesktopTrimName:
        LD      HL,DesktopNameBuffer+DESKTOP_NAME_SIZE-1
        LD      B,DESKTOP_NAME_SIZE
DesktopTrimLoop:
        LD      A,(HL)
        CP      ' '
        JR      NZ,DesktopTrimFound
        DEC     HL
        DJNZ    DesktopTrimLoop
        XOR     A
        LD      (DesktopNameBuffer),A
        RET
DesktopTrimFound:
        INC     HL
        XOR     A
        LD      (HL),A
        RET

; A = item index; returns HL = complete 32-byte directory entry.
DesktopItemAddress:
        LD      L,A
        LD      H,0
        ADD     HL,HL
        ADD     HL,HL
        ADD     HL,HL
        ADD     HL,HL
        ADD     HL,HL
        LD      DE,DesktopItems
        ADD     HL,DE
        RET

DesktopInitInput:
        LD      HL,DesktopKeyHandler
        LD      (KEYVECTOR),HL
        LD      HL,160
        LD      (R11L),HL
        LD      B,1
        LD      C,100
        CALL    StartMouseMode
        LD      HL,DesktopMouseHandler
        LD      (MOUSEVECTOR),HL
        RET

DesktopKeyHandler:
        LD      A,(KEYDATA)
        CP      00DH
        JP      Z,DesktopActivate
        XOR     A
        LD      (DesktopClickValid),A
        LD      A,(KEYDATA)
        CP      010H
        JR      Z,DesktopKeyUp
        CP      011H
        JR      Z,DesktopKeyDown
        CP      008H
        JR      Z,DesktopKeyLeft
        CP      01EH
        JR      Z,DesktopKeyRight
        CP      012H
        RET     NZ
        XOR     A
        JP      DesktopTrySelection

DesktopKeyUp:
        LD      A,(DesktopSelection)
        CP      3
        RET     C
        SUB     3
        JP      DesktopTrySelection
DesktopKeyDown:
        LD      A,(DesktopSelection)
        ADD     A,3
        JP      DesktopTrySelection
DesktopKeyLeft:
        LD      A,(DesktopSelection)
        OR      A
        RET     Z
        DEC     A
        JP      DesktopTrySelection
DesktopKeyRight:
        LD      A,(DesktopSelection)
        INC     A
        JP      DesktopTrySelection

DesktopTrySelection:
        LD      B,A
        LD      A,(DesktopCount)
        CP      B
        RET     C
        RET     Z
        LD      A,B
DesktopSetSelection:
        LD      B,A
        LD      A,(DesktopSelection)
        CP      B
        RET     Z
        LD      A,B
        LD      (DesktopSelection),A
        XOR     A
        LD      (DesktopError),A
        LD      (DesktopErrorKind),A
        LD      (GEOS_ERROR_CODE),A
        CALL    MouseHide
        JP      DesktopDraw

DesktopMouseHandler:
        LD      A,(MOUSEDATA)
        BIT     7,A
        JR      Z,DesktopMousePress
        LD      A,1
        LD      (DesktopClickReleased),A
        RET
DesktopMousePress:
        CALL    DesktopHitTest
        CP      0FFH
        JR      NZ,DesktopMouseHit
        XOR     A
        LD      (DesktopClickValid),A
        RET
DesktopMouseHit:
        LD      (DesktopClickCurrent),A
        LD      B,A
        LD      A,(DesktopClickValid)
        OR      A
        JR      Z,DesktopFirstClick
        LD      A,(DesktopClickReleased)
        OR      A
        JR      Z,DesktopFirstClick
        LD      A,(DesktopClickItem)
        CP      B
        JR      NZ,DesktopFirstClick
        CALL    GetTick
        LD      BC,(DesktopClickTick)
        OR      A
        SBC     HL,BC
        EX      DE,HL
        LD      BC,(DesktopClickTick+2)
        SBC     HL,BC
        LD      A,H
        OR      L
        JR      NZ,DesktopFirstClick
        LD      A,D
        OR      A
        JR      NZ,DesktopFirstClick
        LD      A,E
        CP      DESKTOP_DOUBLE_TICKS+1
        JR      NC,DesktopFirstClick
        XOR     A
        LD      (DesktopClickValid),A
        JP      DesktopActivate
DesktopFirstClick:
        LD      A,(DesktopClickCurrent)
        LD      (DesktopClickItem),A
        CALL    DesktopSetSelection
        CALL    GetTick
        LD      (DesktopClickTick),HL
        LD      (DesktopClickTick+2),DE
        LD      A,1
        LD      (DesktopClickValid),A
        XOR     A
        LD      (DesktopClickReleased),A
        RET

; Launch from the saved directory entry. Applications exit via EnterDesktop;
; a return from their initialization vector still enters their MainLoop.
DesktopActivate:
        XOR     A
        LD      (DesktopClickValid),A
        LD      A,(DesktopSelection)
        LD      B,A
        LD      A,(DesktopCount)
        CP      B
        RET     C
        RET     Z
        LD      A,B
        CALL    DesktopItemAddress
        LD      (R9L),HL
        LD      DE,OFF_GFILE_TYPE
        ADD     HL,DE
        LD      A,(HL)
        CP      FILETYPE_DESK_ACC
        JR      Z,DesktopActivateAccessory
        CP      FILETYPE_APPLICATION
        JR      Z,DesktopActivateApplication
        CP      FILETYPE_AUTO_EXEC
        JR      Z,DesktopActivateApplication
        LD      A,1
        LD      (DesktopErrorKind),A
        LD      A,FS_ERR_BAD_TYPE
        JR      DesktopReportError
DesktopActivateAccessory:
        CALL    LdDeskAcc
        JR      C,DesktopActivateError
        XOR     A
        LD      (DesktopError),A
        LD      (DesktopErrorKind),A
        LD      (GEOS_ERROR_CODE),A
        CALL    MouseHide
        JP      DesktopDraw
DesktopActivateApplication:
        LD      A,(DesktopSelection)
        CALL    DesktopItemAddress
        LD      DE,OFF_FNAME
        ADD     HL,DE
        LD      DE,DesktopSavedName
        LD      BC,DESKTOP_NAME_SIZE
        LDIR
        LD      A,1
        LD      (DesktopRestoreSelection),A
        XOR     A
        LD      (GEOS_DESKTOP_ACTIVE),A
        IFDEF DESKTOP_IMAGE_BUILD
        JP      DesktopStartApplication
        ELSE
        CALL    LdApplic
        JR      C,DesktopApplicationError
        ; GEOS_FILE_SELFTEST uses a returning StartAppl.
        RET
DesktopApplicationError:
        PUSH    AF
        LD      A,1
        LD      (GEOS_DESKTOP_ACTIVE),A
        XOR     A
        LD      (DesktopRestoreSelection),A
        LD      (GEOS_LAUNCH_STATE),A
        LD      (GEOS_LAUNCH_TYPE),A
        POP     AF
        ENDIF
DesktopActivateError:
        PUSH    AF
        LD      A,2
        LD      (DesktopErrorKind),A
        POP     AF
DesktopReportError:
        LD      (GEOS_ERROR_CODE),A
        LD      (DesktopError),A
        CALL    MouseHide
        JP      DesktopDraw

DesktopFindSavedSelection:
        LD      A,(DesktopRestoreSelection)
        OR      A
        RET     Z
        LD      C,0
DesktopFindSavedLoop:
        LD      A,C
        CALL    DesktopItemAddress
        LD      DE,OFF_FNAME
        ADD     HL,DE
        LD      DE,DesktopSavedName
        LD      B,DESKTOP_NAME_SIZE
DesktopFindSavedCompare:
        LD      A,(DE)
        CP      (HL)
        JR      NZ,DesktopFindSavedNext
        INC     HL
        INC     DE
        DJNZ    DesktopFindSavedCompare
        LD      A,C
        LD      (DesktopSelection),A
        RET
DesktopFindSavedNext:
        INC     C
        LD      A,(DesktopCount)
        CP      C
        JR      NZ,DesktopFindSavedLoop
        RET

DesktopHitTest:
        LD      A,(MOUSEYPOS)
        CP      25
        JR      C,DesktopHitMiss
        CP      101
        JR      C,DesktopHitRow0
        CP      103
        JR      C,DesktopHitMiss
        CP      178
        JR      NC,DesktopHitMiss
        LD      B,3
        JR      DesktopHitColumn
DesktopHitRow0:
        LD      B,0
DesktopHitColumn:
        LD      HL,(MOUSEXPOS)
        LD      DE,104
        OR      A
        SBC     HL,DE
        JR      C,DesktopHitColumn0
        LD      HL,(MOUSEXPOS)
        LD      DE,208
        OR      A
        SBC     HL,DE
        JR      C,DesktopHitColumn1
        LD      A,B
        ADD     A,2
        JR      DesktopHitCheck
DesktopHitColumn1:
        LD      A,B
        INC     A
        JR      DesktopHitCheck
DesktopHitColumn0:
        LD      A,B
DesktopHitCheck:
        LD      B,A
        LD      A,(DesktopCount)
        CP      B
        JR      C,DesktopHitMiss
        JR      Z,DesktopHitMiss
        LD      A,B
        RET
DesktopHitMiss:
        LD      A,0FFH
        RET

; Redraw a selected item with an outer cell frame and reverse-video label.
DesktopDrawSelectedCell:
        LD      A,(DesktopCurrentIndex)
        LD      B,A
        LD      A,(DesktopSelection)
        CP      B
        RET     NZ
        LD      L,B
        LD      H,0
        LD      DE,DesktopCellLeft
        ADD     HL,DE
        LD      A,(HL)
        LD      L,A
        LD      H,0
        LD      (R3L),HL
        LD      L,B
        LD      H,0
        LD      DE,DesktopCellRight
        ADD     HL,HL
        ADD     HL,DE
        LD      E,(HL)
        INC     HL
        LD      D,(HL)
        EX      DE,HL
        LD      (R4L),HL
        LD      L,B
        LD      H,0
        LD      DE,DesktopCellTop
        ADD     HL,DE
        LD      A,(HL)
        LD      (R2L),A
        LD      L,B
        LD      H,0
        LD      DE,DesktopCellBottom
        ADD     HL,DE
        LD      A,(HL)
        LD      (R2H),A
        LD      B,0FFH
        JP      FrameRectangle

        IFDEF DESKTOP_SELFTEST
DesktopSelectionSelfTest:
        LD      A,0FFH
        LD      (DesktopInputTestResult),A
        LD      A,(DesktopSelection)
        LD      (DesktopSavedSelection),A
        LD      A,(KEYDATA)
        LD      (DesktopSavedKeyData),A
        LD      HL,(MOUSEXPOS)
        LD      (DesktopSavedMouseX),HL
        LD      A,(MOUSEYPOS)
        LD      (DesktopSavedMouseY),A
        LD      A,(MOUSEDATA)
        LD      (DesktopSavedMouseData),A
        LD      A,(DesktopCount)
        CP      DESKTOP_MAX_ITEMS
        JP      C,DesktopInputFail1
        LD      HL,(KEYVECTOR)
        LD      DE,DesktopKeyHandler
        OR      A
        SBC     HL,DE
        JP      NZ,DesktopInputFail2
        LD      HL,(MOUSEVECTOR)
        LD      DE,DesktopMouseHandler
        OR      A
        SBC     HL,DE
        JP      NZ,DesktopInputFail2

        LD      HL,150
        LD      (MOUSEXPOS),HL
        LD      A,45
        LD      (MOUSEYPOS),A
        XOR     A
        LD      (MOUSEDATA),A
        CALL    DesktopMouseHandler
        LD      A,(DesktopSelection)
        CP      1
        JP      NZ,DesktopInputFail3

        LD      A,011H
        LD      (KEYDATA),A
        CALL    DesktopKeyHandler
        LD      A,(DesktopSelection)
        CP      4
        JR      NZ,DesktopInputFail4
        LD      A,008H
        LD      (KEYDATA),A
        CALL    DesktopKeyHandler
        LD      A,(DesktopSelection)
        CP      3
        JR      NZ,DesktopInputFail5
        LD      A,01EH
        LD      (KEYDATA),A
        CALL    DesktopKeyHandler
        LD      A,(DesktopSelection)
        CP      4
        JR      NZ,DesktopInputFail6

        LD      HL,260
        LD      (MOUSEXPOS),HL
        LD      A,120
        LD      (MOUSEYPOS),A
        CALL    DesktopMouseHandler
        LD      A,(DesktopSelection)
        CP      5
        JR      NZ,DesktopInputFail7
        LD      A,011H
        LD      (KEYDATA),A
        CALL    DesktopKeyHandler
        LD      A,(DesktopSelection)
        CP      5
        JR      NZ,DesktopInputFail8

        LD      HL,10
        LD      (MOUSEXPOS),HL
        LD      A,190
        LD      (MOUSEYPOS),A
        CALL    DesktopMouseHandler
        LD      A,(DesktopSelection)
        CP      5
        JR      NZ,DesktopInputFail9
        LD      A,080H
        LD      (MOUSEDATA),A
        LD      A,45
        LD      (MOUSEYPOS),A
        CALL    DesktopMouseHandler
        LD      A,(DesktopSelection)
        CP      5
        JR      NZ,DesktopInputFail10
        XOR     A
        LD      (DesktopInputTestResult),A
        JR      DesktopInputRestore

DesktopInputFail1:
        LD      A,1
        JR      DesktopInputFail
DesktopInputFail2:
        LD      A,2
        JR      DesktopInputFail
DesktopInputFail3:
        LD      A,3
        JR      DesktopInputFail
DesktopInputFail4:
        LD      A,4
        JR      DesktopInputFail
DesktopInputFail5:
        LD      A,5
        JR      DesktopInputFail
DesktopInputFail6:
        LD      A,6
        JR      DesktopInputFail
DesktopInputFail7:
        LD      A,7
        JR      DesktopInputFail
DesktopInputFail8:
        LD      A,8
        JR      DesktopInputFail
DesktopInputFail9:
        LD      A,9
        JR      DesktopInputFail
DesktopInputFail10:
        LD      A,10
DesktopInputFail:
        LD      (DesktopInputTestResult),A
DesktopInputRestore:
        LD      A,(DesktopSavedKeyData)
        LD      (KEYDATA),A
        LD      HL,(DesktopSavedMouseX)
        LD      (MOUSEXPOS),HL
        LD      A,(DesktopSavedMouseY)
        LD      (MOUSEYPOS),A
        LD      A,(DesktopSavedMouseData)
        LD      (MOUSEDATA),A
        LD      A,(DesktopSavedSelection)
        CALL    DesktopSetSelection
DesktopInputSelfTestDone:
        RET
        ENDIF

DesktopTitle:   DB      "GEOS DESKTOP",0
DesktopEmptyText:
                DB      "NO FILES",0
DesktopReadErrorText:
                DB      "DISK READ ERROR",0
DesktopInvalidDiskText:
                DB      "NOT A GEOS DISK",0
DesktopNoDriveText:
                DB      "DRIVE UNAVAILABLE",0
DesktopMoreText:
                DB      "MORE FILES NOT SHOWN",0
DesktopUnsupportedText:
                DB      "UNSUPPORTED FILE TYPE",0
DesktopLoadErrorText:
                DB      "FILE LAUNCH FAILED",0

DesktopCount:       DB 0
DesktopOverflow:    DB 0
DesktopDrawnFlag:   DB 0
DesktopCurrentIndex: DB 0
DesktopSelection:   DB 0FFH
DesktopError:       DB 0
DesktopErrorKind:   DB 0
DesktopDiskError:   DB 0
        IFNDEF DESKTOP_IMAGE_BUILD
DesktopRestoreSelection: DB 0
DesktopSavedName:   DS DESKTOP_NAME_SIZE
        ENDIF
DesktopClickValid:  DB 0
DesktopClickReleased: DB 0
DesktopClickItem:   DB 0
DesktopClickCurrent: DB 0
DesktopClickTick:   DW 0,0
DesktopNameBuffer:  DS 17
DesktopItems:       DS DESKTOP_MAX_ITEMS*FS_ENTRY_SIZE
DesktopIconLeft:    DB 42,146,250,42,146,250
DesktopIconTop:     DB 36,36,36,110,110,110
DesktopLabelX:      DB 4,108,212,4,108,212
DesktopLabelY:      DB 78,78,78,152,152,152
DesktopCellLeft:    DB 0,104,208,0,104,208
DesktopCellRight:   DW 103,207,319,103,207,319
DesktopCellTop:     DB 25,25,25,103,103,103
DesktopCellBottom:  DB 100,100,100,177,177,177
        IFDEF DESKTOP_SELFTEST
DesktopInputTestResult: DB 0FFH
DesktopSavedSelection:  DB 0FFH
DesktopSavedKeyData:    DB 0
DesktopSavedMouseX:     DW 0
DesktopSavedMouseY:     DB 0
DesktopSavedMouseData:  DB 080H
        ENDIF
