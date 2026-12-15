; Six visible entries are cached; directory pages are rescanned on demand.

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
        LD      (DesktopModal),A
        ENDIF
        IFNDEF DESKTOP_SELFTEST
        LD      HL,0
        LD      (DesktopPageOffset),HL
        XOR     A
        LD      (DesktopWindowOpen),A
        ENDIF
        IFDEF DESKTOP_SELFTEST
        CALL    DesktopLoadItems
        XOR     A
        LD      (DesktopSelection),A
        ELSE
        CALL    DesktopRefreshDisk
        ENDIF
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
        XOR     A
        LD      (DesktopRestoreSelection),A
        CALL    DesktopPrepareVolume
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
        XOR     A
        LD      (DesktopCount),A
        LD      (DesktopOverflow),A
        LD      (DesktopDiskError),A
        IFDEF DESKTOP_IMAGE_BUILD
        LD      (DesktopIconFallback),A
        LD      (DesktopIconError),A
        ENDIF
        IFNDEF DESKTOP_SELFTEST
        LD      HL,(DesktopPageOffset)
        LD      (DesktopSkip),HL
        ENDIF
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
        IFNDEF DESKTOP_SELFTEST
        LD      HL,(DesktopSkip)
        LD      A,H
        OR      L
        JR      Z,DesktopLoadPageItem
        DEC     HL
        LD      (DesktopSkip),HL
        JR      DesktopLoadContinue
        ENDIF
DesktopLoadPageItem:
        LD      A,(DesktopCount)
        CP      DESKTOP_MAX_ITEMS
        JR      NC,DesktopMarkOverflow
        CALL    DesktopItemAddress
        EX      DE,HL
        LD      HL,FS_ENTRY
        LD      BC,FS_ENTRY_SIZE
        LDIR
        LD      HL,DesktopCount
        INC     (HL)
        JR      DesktopLoadContinue
DesktopMarkOverflow:
        LD      A,1
        LD      (DesktopOverflow),A
        IFDEF DESKTOP_SELFTEST
        RET
        ENDIF
DesktopLoadContinue:
        CALL    GetNextDirEntry
        JR      NC,DesktopLoadNext
DesktopLoadEnd:
        CP      FS_ERR_FILE_NOT_FOUND
        IFDEF DESKTOP_IMAGE_BUILD
        JP      Z,DesktopLoadIcons
        ELSE
        RET     Z
        ENDIF
DesktopLoadError:
        LD      (DesktopDiskError),A
        LD      (GEOS_ERROR_CODE),A
        XOR     A
        LD      (DesktopCount),A
        LD      (DesktopOverflow),A
        RET

        IFDEF DESKTOP_IMAGE_BUILD
; Cache icons only after the directory scan, leaving its cursor undisturbed.
DesktopLoadIcons:
        XOR     A
        LD      (DesktopIconIndex),A
DesktopLoadIconLoop:
        LD      A,(DesktopIconIndex)
        LD      B,A
        LD      A,(DesktopCount)
        CP      B
        RET     Z
        LD      A,B
        CALL    DesktopIconAddress
        EX      DE,HL
        LD      HL,DesktopDefaultIcon
        LD      BC,64
        LDIR
        LD      A,(DesktopIconIndex)
        CALL    DesktopItemAddress
        LD      DE,OFF_GHDR_PTR
        ADD     HL,DE
        LD      A,(HL)
        OR      A
        JR      Z,DesktopIconInvalid
        LD      B,A
        LD      A,(DiskTracks)
        CP      B
        JR      C,DesktopIconInvalid
        LD      A,B
        LD      (R1L),A
        INC     HL
        LD      A,(HL)
        CP      DISK_SECTORS
        JR      NC,DesktopIconInvalid
        LD      (R1H),A
        LD      HL,FS_HEADER
        LD      (R4L),HL
        CALL    ReadBlock
        JR      NC,DesktopIconHeader
        LD      (DesktopIconError),A
        JR      DesktopIconInvalid
DesktopIconHeader:
        LD      HL,FS_HEADER
        LD      DE,DesktopExpectedIconHeader
        LD      B,5
DesktopIconHeaderLoop:
        LD      A,(DE)
        CP      (HL)
        JR      NZ,DesktopIconInvalid
        INC     HL
        INC     DE
        DJNZ    DesktopIconHeaderLoop
        LD      A,(DesktopIconIndex)
        CALL    DesktopIconAddress
        EX      DE,HL
        LD      HL,FS_HEADER+4
        LD      BC,64
        LDIR
        JR      DesktopIconNext
DesktopIconInvalid:
        LD      A,1
        LD      (DesktopIconFallback),A
DesktopIconNext:
        LD      HL,DesktopIconIndex
        INC     (HL)
        JR      DesktopLoadIconLoop

; A = visible item index, HL = 64-byte literal bitmap stream.
DesktopIconAddress:
        LD      L,A
        LD      H,0
        ADD     HL,HL
        ADD     HL,HL
        ADD     HL,HL
        ADD     HL,HL
        ADD     HL,HL
        ADD     HL,HL
        LD      DE,DesktopIcons
        ADD     HL,DE
        RET
        ENDIF

        IFNDEF DESKTOP_SELFTEST
; Reopen the current volume, validate its allocation map, and rebuild the
; selected page from disk rather than trusting cached directory data.
DesktopRefreshDisk:
        LD      HL,0
        LD      (DesktopPageOffset),HL
        XOR     A
        LD      (DesktopCount),A
        LD      (DesktopOverflow),A
        LD      (DesktopDiskError),A
        LD      (DesktopMediaChanged),A
        LD      (DesktopErrorKind),A
        LD      (DesktopBamValid),A
        LD      HL,DesktopVolumeName
        LD      B,17
DesktopRefreshClearName:
        LD      (HL),A
        INC     HL
        DJNZ    DesktopRefreshClearName
        CALL    OpenDisk
        JR      C,DesktopRefreshFailed
        CALL    DesktopPrepareVolume
        JR      C,DesktopRefreshFailed
        CALL    DesktopLocateSavedPage
        JR      C,DesktopRefreshFailed
        CALL    DesktopLoadItems
        LD      A,(DesktopDiskError)
        OR      A
        JR      NZ,DesktopRefreshFailed
        LD      A,0FFH
        LD      (DesktopSelection),A
        LD      A,(DesktopCount)
        OR      A
        JR      Z,DesktopRefreshDone
        XOR     A
        LD      (DesktopSelection),A
        CALL    DesktopFindSavedSelection
DesktopRefreshDone:
        XOR     A
        LD      (DesktopRestoreSelection),A
        RET
DesktopRefreshFailed:
        LD      (DesktopDiskError),A
        LD      (GEOS_ERROR_CODE),A
        XOR     A
        LD      (DesktopCount),A
        LD      (DesktopOverflow),A
        LD      (DesktopRestoreSelection),A
        RET

; Locate the page containing the saved filename before loading that page.
DesktopLocateSavedPage:
        IFDEF DESKTOP_SELFTEST
        OR      A
        RET
        ELSE
        LD      A,(DesktopRestoreSelection)
        OR      A
        RET     Z
        CALL    Get1stDirEntry
        JR      C,DesktopLocateEnd
        XOR     A
        LD      (DesktopLocateIndex),A
DesktopLocateLoop:
        IFDEF DESKTOP_IMAGE_BUILD
        LD      A,(FS_ENTRY+OFF_GFILE_TYPE)
        CP      FILETYPE_DESKTOP_SYSTEM
        JR      Z,DesktopLocateNext
        ENDIF
        LD      HL,FS_ENTRY+OFF_FNAME
        LD      DE,DesktopSavedName
        LD      B,DESKTOP_NAME_SIZE
DesktopLocateCompare:
        LD      A,(DE)
        CP      (HL)
        JR      NZ,DesktopLocateAdvance
        INC     HL
        INC     DE
        DJNZ    DesktopLocateCompare
        OR      A
        RET
DesktopLocateAdvance:
        LD      HL,DesktopLocateIndex
        INC     (HL)
        LD      A,(HL)
        CP      DESKTOP_MAX_ITEMS
        JR      NZ,DesktopLocateNext
        XOR     A
        LD      (HL),A
        LD      HL,(DesktopPageOffset)
        LD      DE,DESKTOP_MAX_ITEMS
        ADD     HL,DE
        LD      (DesktopPageOffset),HL
DesktopLocateNext:
        CALL    GetNextDirEntry
        JR      NC,DesktopLocateLoop
DesktopLocateEnd:
        CP      FS_ERR_FILE_NOT_FOUND
        JR      NZ,DesktopLocateError
        LD      HL,0
        LD      (DesktopPageOffset),HL
        OR      A
        RET
DesktopLocateError:
        CALL    DesktopLoadError
        SCF
        RET
        ENDIF
        ENDIF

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
        IFNDEF DESKTOP_SELFTEST
        LD      A,(DesktopWindowOpen)
        OR      A
        JR      Z,DesktopDrawFolderIcon
        CALL    DesktopDrawCloseButton
        JR      DesktopDrawWindowFrame
DesktopDrawFolderIcon:
        CALL    DesktopDrawFolder
        RET
DesktopDrawWindowFrame:
        LD      HL,0
        LD      (R3L),HL
        LD      HL,319
        LD      (R4L),HL
        LD      A,19
        LD      (R2L),A
        LD      A,199
        LD      (R2H),A
        LD      B,0FFH
        CALL    FrameRectangle
        ENDIF

        LD      A,(DesktopDiskError)
        OR      A
        JR      Z,DesktopDrawDirectory
        LD      HL,DesktopReadErrorText
        CP      FS_ERR_DIR_CYCLE
        JR      NZ,DesktopCheckInvalidDisk
        LD      HL,DesktopDirectoryErrorText
        JR      DesktopDrawMessage
DesktopCheckInvalidDisk:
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
        CALL    DesktopDrawVolume
        LD      A,(DesktopErrorKind)
        CP      3
        JP      Z,DesktopDrawChanged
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
        IFDEF DESKTOP_IMAGE_BUILD
        LD      A,(DesktopCurrentIndex)
        CALL    DesktopIconAddress
        LD      (R0L),HL
        LD      A,(DesktopCurrentIndex)
        LD      L,A
        LD      H,0
        LD      DE,DesktopIconByteLeft
        ADD     HL,DE
        LD      A,(HL)
        LD      (R1L),A
        LD      A,(DesktopCurrentIndex)
        LD      L,A
        LD      H,0
        LD      DE,DesktopIconTop
        ADD     HL,DE
        LD      A,(HL)
        LD      (R1H),A
        LD      A,3
        LD      (R2L),A
        LD      A,21
        LD      (R2H),A
        CALL    BitmapUp
        ELSE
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
        ENDIF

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
        CP      3
        JR      Z,DesktopDrawChanged
        OR      A
        JR      Z,DesktopDrawMore
        CP      1
        LD      HL,DesktopLoadErrorText
        JR      NZ,DesktopDrawStatus
        LD      HL,DesktopUnsupportedText
        JR      DesktopDrawStatus
DesktopDrawMore:
        IFDEF DESKTOP_IMAGE_BUILD
        LD      A,(DesktopIconError)
        OR      A
        LD      HL,DesktopIconReadErrorText
        JR      NZ,DesktopDrawStatus
        LD      A,(DesktopIconFallback)
        OR      A
        LD      HL,DesktopIconFallbackText
        JR      NZ,DesktopDrawStatus
        ENDIF
        LD      HL,DesktopMoreText
DesktopDrawStatus:
        LD      (R0L),HL
        LD      HL,8
        LD      (R11L),HL
        LD      A,192
        LD      (R1H),A
        JP      PutString
DesktopDrawChanged:
        LD      HL,DesktopChangedText
        LD      (R0L),HL
        LD      HL,8
        LD      (R11L),HL
        LD      A,192
        LD      (R1H),A
        JP      PutString

DesktopPrepareVolume:
        IFDEF DESKTOP_SELFTEST
        RET
        ELSE
        LD      A,(GEOS_DISK_STATE)
        OR      A
        RET     Z
        LD      HL,DISK_HDR+090H
        LD      DE,DesktopVolumeName
        LD      B,16
DesktopVolumeNameLoop:
        LD      A,(HL)
        CP      020H
        JR      C,DesktopVolumeSpace
        CP      07FH
        JR      C,DesktopVolumeChar
DesktopVolumeSpace:
        LD      A,' '
DesktopVolumeChar:
        LD      (DE),A
        INC     HL
        INC     DE
        DJNZ    DesktopVolumeNameLoop
        XOR     A
        LD      (DE),A
        CALL    DesktopValidateBam
        JR      NC,DesktopBamStructureValid
        CP      FS_ERR_BAD_BAM
        RET     NZ
        XOR     A
        LD      (DesktopBamValid),A
        RET
DesktopBamStructureValid:
        LD      HL,DISK_BAM1
        LD      A,(HL)
        INC     HL
        OR      (HL)
        INC     HL
        OR      (HL)
        INC     HL
        OR      (HL)
        INC     HL
        OR      (HL)
        JR      NZ,DesktopBadBam
        INC     HL
        LD      A,(HL)
        AND     00FH
        JR      NZ,DesktopBadBam
        LD      HL,DISK_BAM1
        LD      DE,0
        XOR     A
        LD      (DesktopBamTrack),A
DesktopBamTrackLoop:
        LD      C,4
DesktopBamByteLoop:
        LD      A,(HL)
        INC     HL
        LD      B,8
        CALL    DesktopCountBits
        DEC     C
        JR      NZ,DesktopBamByteLoop
        LD      A,(HL)
        INC     HL
        BIT     7,A
        JR      NZ,DesktopBadBam
        BIT     6,A
        JR      NZ,DesktopBadBam
        BIT     5,A
        JR      NZ,DesktopBadBam
        BIT     4,A
        JR      NZ,DesktopBadBam
        LD      B,4
        CALL    DesktopCountBits
        LD      A,(DesktopBamTrack)
        INC     A
        LD      (DesktopBamTrack),A
        LD      B,A
        LD      A,(DISK_HDR+HDR_OFF_TRACKS)
        CP      B
        JR      Z,DesktopBamDone
        LD      A,B
        CP      40
        JR      NZ,DesktopBamTrackLoop
        LD      HL,DISK_BAM2
        JR      DesktopBamTrackLoop
DesktopBamDone:
        EX      DE,HL
        LD      DE,DesktopFreeDigits
        LD      BC,1000
        CALL    DesktopDecimalDigit
        LD      BC,100
        CALL    DesktopDecimalDigit
        LD      BC,10
        CALL    DesktopDecimalDigit
        LD      BC,1
        CALL    DesktopDecimalDigit
        LD      A,1
        LD      (DesktopBamValid),A
        XOR     A
        RET
DesktopBadBam:
        XOR     A
        LD      (DesktopBamValid),A
        LD      A,FS_ERR_BAD_BAM
        SCF
        RET
DesktopCountBits:
        SRL     A
        JR      NC,DesktopCountBitNext
        INC     DE
DesktopCountBitNext:
        DJNZ    DesktopCountBits
        RET
DesktopDecimalDigit:
        LD      A,'0'
DesktopDecimalLoop:
        OR      A
        SBC     HL,BC
        JR      C,DesktopDecimalDone
        INC     A
        JR      DesktopDecimalLoop
DesktopDecimalDone:
        ADD     HL,BC
        LD      (DE),A
        INC     DE
        RET
        ENDIF

        IFNDEF DESKTOP_SELFTEST
DesktopValidateBam:
        LD      A,(DISK_HDR+HDR_OFF_TRACKS)
        OR      A
        JP      Z,DesktopInvalidBam
        CP      81
        JP      NC,DesktopInvalidBam
        LD      (DesktopBamLimit),A
        LD      A,1
        LD      (R1L),A
        XOR     A
        LD      (R1H),A
        LD      HL,FS_BLOCK
        LD      (R4L),HL
        CALL    ReadBlock
        RET     C
        LD      A,(FS_BLOCK+2)
        INC     A
        LD      B,A
        LD      A,(DISK_HDR+HDR_OFF_TRACKS)
        CP      B
        JR      C,DesktopInvalidBam
        JR      Z,DesktopInvalidBam
        LD      A,B
        LD      (DesktopBamDirectoryTrack),A
        LD      HL,DISK_BAM1
        XOR     A
        LD      (DesktopBamTrack),A
DesktopValidateBamTrack:
        LD      DE,DesktopBamBytes
        LD      BC,5
        LDIR
        LD      A,(DesktopBamBytes+4)
        AND     0F0H
        JR      NZ,DesktopInvalidBam
        LD      A,(DesktopBamTrack)
        LD      B,A
        LD      A,(DesktopBamLimit)
        CP      B
        JR      C,DesktopValidateUnusedTrack
        JR      Z,DesktopValidateUnusedTrack
        LD      A,B
        OR      A
        JR      NZ,DesktopValidateTrackTwo
        PUSH    HL
        CALL    DesktopBamBytesZero
        POP     HL
        JR      NZ,DesktopInvalidBam
        JR      DesktopValidateBamNext
DesktopValidateTrackTwo:
        DEC     B
        JR      Z,DesktopValidateTrackTwoCheck
        INC     B
        JR      DesktopValidateDirectoryTrack
DesktopValidateTrackTwoCheck:
        LD      A,(DesktopBamBytes)
        AND     00FH
        JR      NZ,DesktopInvalidBam
        JR      DesktopValidateBamNext
DesktopValidateDirectoryTrack:
        LD      A,(DesktopBamDirectoryTrack)
        DEC     A
        CP      B
        JR      NZ,DesktopValidateBamNext
        PUSH    HL
        CALL    DesktopBamBytesZero
        POP     HL
        JR      NZ,DesktopInvalidBam
        JR      DesktopValidateBamNext
DesktopValidateUnusedTrack:
        PUSH    HL
        CALL    DesktopBamBytesZero
        POP     HL
        JR      NZ,DesktopInvalidBam
DesktopValidateBamNext:
        PUSH    HL
        LD      HL,DesktopBamTrack
        INC     (HL)
        LD      A,(HL)
        CP      40
        JR      NZ,DesktopValidateBamCheckEnd
        POP     HL
        LD      HL,DISK_BAM2
        JR      DesktopValidateBamSourceReady
DesktopValidateBamCheckEnd:
        POP     HL
DesktopValidateBamSourceReady:
        LD      A,(DesktopBamTrack)
        CP      80
        JR      NZ,DesktopValidateBamTrack
        XOR     A
        RET
DesktopInvalidBam:
        LD      A,FS_ERR_BAD_BAM
        SCF
        RET
DesktopBamBytesZero:
        LD      HL,DesktopBamBytes
        LD      B,5
        XOR     A
DesktopBamBytesZeroLoop:
        OR      (HL)
        INC     HL
        DJNZ    DesktopBamBytesZeroLoop
        RET
        ENDIF
DesktopDrawVolume:
        IFDEF DESKTOP_SELFTEST
        RET
        ELSE
        LD      A,SET_REVERSE
        LD      (currentMode),A
        LD      HL,204
        LD      (rightMargin),HL
        LD      HL,DesktopVolumeName
        LD      (R0L),HL
        LD      HL,100
        LD      (R11L),HL
        LD      A,14
        LD      (R1H),A
        CALL    PutString
        LD      HL,319
        LD      (rightMargin),HL
        LD      HL,DesktopFreeUnknown
        LD      A,(DesktopBamValid)
        OR      A
        JR      Z,DesktopDrawFree
        LD      HL,DesktopFreeText
DesktopDrawFree:
        LD      (R0L),HL
        LD      HL,210
        LD      (R11L),HL
        LD      A,14
        LD      (R1H),A
        CALL    PutString
        XOR     A
        LD      (currentMode),A
        RET
        ENDIF

        IFNDEF DESKTOP_SELFTEST
DesktopDrawCloseButton:
        LD      HL,301
        LD      (R3L),HL
        LD      HL,317
        LD      (R4L),HL
        LD      A,1
        LD      (R2L),A
        LD      A,17
        LD      (R2H),A
        LD      B,0FFH
        CALL    FrameRectangle
        LD      HL,DesktopCloseText
        LD      (R0L),HL
        LD      HL,306
        LD      (R11L),HL
        LD      A,14
        LD      (R1H),A
        JP      PutString

DesktopDrawFolder:
        LD      HL,138
        LD      (R3L),HL
        LD      HL,163
        LD      (R4L),HL
        LD      A,62
        LD      (R2L),A
        LD      A,71
        LD      (R2H),A
        LD      B,0FFH
        CALL    FrameRectangle
        LD      HL,132
        LD      (R3L),HL
        LD      HL,187
        LD      (R4L),HL
        LD      A,69
        LD      (R2L),A
        LD      A,103
        LD      (R2H),A
        LD      B,0FFH
        CALL    FrameRectangle
        LD      HL,DesktopVolumeName
        LD      A,(HL)
        OR      A
        JR      NZ,DesktopDrawFolderName
        LD      HL,DesktopDiskLabel
DesktopDrawFolderName:
        LD      (R0L),HL
        LD      HL,112
        LD      (R11L),HL
        LD      A,112
        LD      (R1H),A
        CALL    PutString
        LD      HL,DesktopOpenHint
        LD      (R0L),HL
        LD      HL,97
        LD      (R11L),HL
        LD      A,136
        LD      (R1H),A
        JP      PutString

DesktopOpenFolder:
        LD      A,1
        LD      (DesktopWindowOpen),A
        XOR     A
        LD      (DesktopClickValid),A
DesktopFolderOpened:
        CALL    MouseHide
        JP      DesktopDraw

DesktopCloseFolder:
        XOR     A
        LD      (DesktopWindowOpen),A
        LD      (DesktopClickValid),A
DesktopFolderClosed:
        CALL    MouseHide
        JP      DesktopDraw
        ENDIF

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
        IFDEF DESKTOP_IMAGE_BUILD
        LD      A,(DesktopModal)
        OR      A
        JP      NZ,DesktopModalKey
        ENDIF
        LD      A,(KEYDATA)
        CP      00DH
        JR      NZ,DesktopKeyNotEnter
        IFNDEF DESKTOP_SELFTEST
        LD      A,(DesktopWindowOpen)
        OR      A
        JP      Z,DesktopOpenFolder
        ENDIF
        JP      DesktopActivate
DesktopKeyNotEnter:
        XOR     A
        LD      (DesktopClickValid),A
        LD      A,(KEYDATA)
        IFNDEF DESKTOP_SELFTEST
        CP      01BH
        JP      Z,DesktopEscapeKey
        LD      A,(DesktopWindowOpen)
        OR      A
        RET     Z
        LD      A,(KEYDATA)
        IFDEF DESKTOP_IMAGE_BUILD
        CP      'M'
        JP      Z,DesktopOpenMenu
        CP      'm'
        JP      Z,DesktopOpenMenu
        CP      'I'
        JP      Z,DesktopShowInfo
        CP      'i'
        JP      Z,DesktopShowInfo
        ENDIF
        CP      'R'
        JP      Z,DesktopRefreshKey
        CP      'r'
        JP      Z,DesktopRefreshKey
        ENDIF
        IFNDEF DESKTOP_SELFTEST
        CP      'N'
        JP      Z,DesktopNextPage
        CP      'n'
        JP      Z,DesktopNextPage
        CP      'P'
        JP      Z,DesktopPreviousPage
        CP      'p'
        JP      Z,DesktopPreviousPage
        ENDIF
        CP      010H
        JP      Z,DesktopKeyUp
        CP      011H
        JP      Z,DesktopKeyDown
        CP      008H
        JP      Z,DesktopKeyLeft
        CP      01EH
        JP      Z,DesktopKeyRight
        CP      012H
        RET     NZ
        XOR     A
        JP      DesktopTrySelection

        IFNDEF DESKTOP_SELFTEST
DesktopEscapeKey:
        LD      A,(DesktopWindowOpen)
        OR      A
        JP      NZ,DesktopCloseFolder
        RET

DesktopRefreshKey:
        IFNDEF DESKTOP_SELFTEST
        LD      A,(DesktopSelection)
        LD      B,A
        LD      A,(DesktopCount)
        CP      B
        JR      C,DesktopRefreshNoSelection
        JR      Z,DesktopRefreshNoSelection
        LD      A,B
        CALL    DesktopItemAddress
        LD      DE,OFF_FNAME
        ADD     HL,DE
        LD      DE,DesktopSavedName
        LD      BC,DESKTOP_NAME_SIZE
        LDIR
        LD      A,1
        LD      (DesktopRestoreSelection),A
        JR      DesktopRefreshRun
DesktopRefreshNoSelection:
        XOR     A
        LD      (DesktopRestoreSelection),A
DesktopRefreshRun:
        CALL    DesktopRefreshDisk
        XOR     A
        LD      (DesktopError),A
        LD      (DesktopErrorKind),A
        CALL    MouseHide
        JP      DesktopDraw
        ENDIF

DesktopNextPage:
        LD      A,(DesktopOverflow)
        OR      A
        RET     Z
        LD      HL,(DesktopPageOffset)
        LD      DE,DESKTOP_MAX_ITEMS
        ADD     HL,DE
        JR      DesktopChangePage
DesktopPreviousPage:
        LD      HL,(DesktopPageOffset)
        LD      A,H
        OR      L
        RET     Z
        LD      DE,DESKTOP_MAX_ITEMS
        OR      A
        SBC     HL,DE
DesktopChangePage:
        LD      (DesktopPageOffset),HL
        CALL    DesktopLoadItems
        LD      A,(DesktopDiskError)
        OR      A
        JR      NZ,DesktopPageSelection
        LD      A,(DesktopCount)
        OR      A
        JR      NZ,DesktopPageSelection
        LD      HL,(DesktopPageOffset)
        LD      A,H
        OR      L
        JR      Z,DesktopPageSelection
        LD      HL,0
        LD      (DesktopPageOffset),HL
        CALL    DesktopLoadItems
DesktopPageSelection:
        LD      A,0FFH
        LD      (DesktopSelection),A
        LD      A,(DesktopCount)
        OR      A
        JR      Z,DesktopPageDraw
        XOR     A
        LD      (DesktopSelection),A
DesktopPageDraw:
        XOR     A
        LD      (DesktopError),A
        LD      (DesktopErrorKind),A
        LD      A,(DesktopDiskError)
        OR      A
        JR      NZ,DesktopPageRedraw
        LD      (GEOS_ERROR_CODE),A
DesktopPageRedraw:
        CALL    MouseHide
        JP      DesktopDraw
        ENDIF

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
DesktopMouseReleased:
        RET
DesktopMousePress:
        IFDEF DESKTOP_IMAGE_BUILD
        LD      A,(DesktopModal)
        OR      A
        JP      NZ,DesktopModalMouse
        ENDIF
        IFNDEF DESKTOP_SELFTEST
        LD      A,(DesktopWindowOpen)
        OR      A
        JR      Z,DesktopMouseCheckItems
        LD      A,(MOUSEYPOS)
        CP      18
        JR      NC,DesktopMouseCheckItems
        LD      HL,(MOUSEXPOS)
        IFDEF DESKTOP_IMAGE_BUILD
        LD      DE,90
        OR      A
        SBC     HL,DE
        JP      C,DesktopOpenMenu
        LD      HL,(MOUSEXPOS)
        ENDIF
        LD      DE,300
        OR      A
        SBC     HL,DE
        JP      NC,DesktopCloseFolder
DesktopMouseCheckItems:
        ENDIF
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
        IFNDEF DESKTOP_SELFTEST
        LD      A,(DesktopClickItem)
        CP      0FEH
        JP      Z,DesktopOpenFolder
        ENDIF
        JP      DesktopActivate
DesktopFirstClick:
        LD      A,(DesktopClickCurrent)
        LD      (DesktopClickItem),A
        IFNDEF DESKTOP_SELFTEST
        CP      0FEH
        JR      Z,DesktopRecordClick
        ENDIF
        CALL    DesktopSetSelection
DesktopRecordClick:
        CALL    GetTick
        LD      (DesktopClickTick),HL
        LD      (DesktopClickTick+2),DE
        LD      A,1
        LD      (DesktopClickValid),A
        XOR     A
        LD      (DesktopClickReleased),A
DesktopClickRecorded:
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
        IFDEF DESKTOP_IMAGE_BUILD
        CALL    DesktopVerifySelection
        JR      C,DesktopActivationStale
        ENDIF
        LD      A,(DesktopSelection)
        CALL    DesktopItemAddress
        LD      (R9L),HL
        LD      DE,OFF_GFILE_TYPE
        ADD     HL,DE
        LD      A,(HL)
        IFDEF DESKTOP_IMAGE_BUILD
        OR      A
        JP      Z,DesktopViewFile
        ENDIF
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

        IFDEF DESKTOP_IMAGE_BUILD
DesktopActivationStale:
        LD      A,3
        LD      (DesktopErrorKind),A
        CALL    MouseHide
        JP      DesktopDraw

DesktopVerifySelection:
        LD      HL,DesktopSavedName
        LD      DE,DesktopPriorSavedName
        LD      BC,DESKTOP_NAME_SIZE
        LDIR
        LD      A,(DesktopSelection)
        CALL    DesktopItemAddress
        LD      DE,DesktopLaunchEntry
        LD      BC,FS_ENTRY_SIZE
        LDIR
        LD      HL,DesktopLaunchEntry+OFF_FNAME
        LD      DE,DesktopSavedName
        LD      BC,DESKTOP_NAME_SIZE
        LDIR
        LD      A,1
        LD      (DesktopRestoreSelection),A
        CALL    DesktopRefreshDisk
        LD      HL,DesktopPriorSavedName
        LD      DE,DesktopSavedName
        LD      BC,DESKTOP_NAME_SIZE
        LDIR
        LD      A,(DesktopDiskError)
        OR      A
        JR      NZ,DesktopVerifyFailed
        LD      A,(DesktopSelection)
        CP      0FFH
        JR      Z,DesktopVerifyChanged
        CALL    DesktopItemAddress
        EX      DE,HL
        LD      HL,DesktopLaunchEntry
        LD      B,FS_ENTRY_SIZE
DesktopVerifyEntry:
        LD      A,(DE)
        CP      (HL)
        JR      NZ,DesktopVerifyChanged
        INC     DE
        INC     HL
        DJNZ    DesktopVerifyEntry
        OR      A
        RET
DesktopVerifyChanged:
        LD      A,1
        LD      (DesktopMediaChanged),A
DesktopVerifyFailed:
        SCF
        RET
        ENDIF

        IFDEF DESKTOP_IMAGE_BUILD
DesktopOpenMenu:
        XOR     A
        LD      (DesktopClickValid),A
        INC     A
        LD      (DesktopModal),A
        CALL    MouseHide
        CALL    DesktopModalBox
        LD      HL,DesktopMenuInfoText
        LD      DE,60
        LD      A,72
        CALL    DesktopModalText
        LD      HL,DesktopMenuRefreshText
        LD      DE,60
        LD      A,96
        CALL    DesktopModalText
        LD      HL,DesktopMenuCancelText
        LD      DE,60
        LD      A,120
DesktopMenuReady:
        JP      DesktopModalText

DesktopModalKey:
        LD      A,(KEYDATA)
        CP      01BH
        JP      Z,DesktopDismissModal
        LD      A,(DesktopModal)
        CP      3
        JP      Z,DesktopViewerKey
        CP      2
        JR      NZ,DesktopMenuKey
        LD      A,(KEYDATA)
        CP      00DH
        JP      Z,DesktopDismissModal
        RET
DesktopMenuKey:
        LD      A,(KEYDATA)
        CP      00DH
        JP      Z,DesktopShowInfo
        CP      'I'
        JP      Z,DesktopShowInfo
        CP      'i'
        JP      Z,DesktopShowInfo
        CP      'R'
        JR      Z,DesktopMenuRefresh
        CP      'r'
        RET     NZ
DesktopMenuRefresh:
        XOR     A
        LD      (DesktopModal),A
        JP      DesktopRefreshKey

DesktopModalMouse:
        LD      A,(DesktopModal)
        CP      3
        RET     Z
        CP      2
        JP      Z,DesktopDismissModal
        LD      HL,(MOUSEXPOS)
        LD      DE,48
        OR      A
        SBC     HL,DE
        JP      C,DesktopDismissModal
        LD      HL,(MOUSEXPOS)
        LD      DE,272
        OR      A
        SBC     HL,DE
        JP      NC,DesktopDismissModal
        LD      A,(MOUSEYPOS)
        CP      56
        JP      C,DesktopDismissModal
        CP      80
        JP      C,DesktopShowInfo
        CP      104
        JR      C,DesktopMenuRefresh
        JP      DesktopDismissModal

DesktopShowInfo:
        XOR     A
        LD      (DesktopModal),A
        LD      A,(DesktopSelection)
        LD      B,A
        LD      A,(DesktopCount)
        CP      B
        JR      C,DesktopInfoNoSelection
        JR      Z,DesktopInfoNoSelection
        CALL    DesktopVerifySelection
        JP      C,DesktopActivationStale
        LD      A,(DesktopSelection)
        CALL    DesktopItemAddress
        PUSH    HL
        LD      DE,OFF_FNAME
        ADD     HL,DE
        CALL    DesktopCopyName
        POP     HL
        PUSH    HL
        LD      DE,OFF_GFILE_TYPE
        ADD     HL,DE
        LD      A,(HL)
        LD      DE,DesktopInfoTypeDigits
        CALL    DesktopInfoHexByte
        POP     HL
        LD      DE,OFF_SIZE+1
        ADD     HL,DE
        LD      A,(HL)
        LD      DE,DesktopInfoSizeDigits
        CALL    DesktopInfoHexByte
        DEC     HL
        LD      A,(HL)
        CALL    DesktopInfoHexByte
        LD      HL,DesktopNameBuffer
        JR      DesktopInfoDraw
DesktopInfoNoSelection:
        LD      HL,DesktopNoSelectionText
DesktopInfoDraw:
        LD      (DesktopInfoNamePtr),HL
        LD      A,2
        LD      (DesktopModal),A
        CALL    MouseHide
        CALL    DesktopModalBox
        LD      HL,(DesktopInfoNamePtr)
        LD      DE,60
        LD      A,70
        CALL    DesktopModalText
        LD      HL,(DesktopInfoNamePtr)
        LD      DE,DesktopNoSelectionText
        OR      A
        SBC     HL,DE
        JR      Z,DesktopInfoDrawClose
        LD      HL,DesktopInfoTypeText
        LD      DE,60
        LD      A,92
        CALL    DesktopModalText
        LD      HL,DesktopInfoSizeText
        LD      DE,60
        LD      A,112
        CALL    DesktopModalText
DesktopInfoDrawClose:
        LD      HL,DesktopInfoCloseText
        LD      DE,60
        LD      A,132
DesktopInfoReady:
        JP      DesktopModalText

; HL = padded directory name.
DesktopCopyName:
        LD      DE,DesktopNameBuffer
        LD      B,DESKTOP_NAME_SIZE
DesktopInfoNameLoop:
        LD      A,(HL)
        CP      020H
        JR      C,DesktopInfoNameSpace
        CP      07FH
        JR      C,DesktopInfoNameCopy
DesktopInfoNameSpace:
        LD      A,' '
DesktopInfoNameCopy:
        LD      (DE),A
        INC     DE
        INC     HL
        DJNZ    DesktopInfoNameLoop
        JP      DesktopTrimName

; A = byte, DE = output; preserves HL and advances DE by two.
DesktopInfoHexByte:
        PUSH    AF
        RRCA
        RRCA
        RRCA
        RRCA
        CALL    DesktopInfoHexDigit
        POP     AF
DesktopInfoHexDigit:
        AND     0FH
        ADD     A,'0'
        CP      '9'+1
        JR      C,DesktopInfoHexStore
        ADD     A,7
DesktopInfoHexStore:
        LD      (DE),A
        INC     DE
        RET

; Type-zero sequential files use this project's byte-count convention.
; A single block bounds both the read and the viewer's page index.
DesktopViewFile:
        LD      HL,(R9L)
        LD      DE,OFF_FNAME
        ADD     HL,DE
        CALL    DesktopCopyName
        LD      HL,(R9L)
        LD      DE,OFF_GSTRUC_TYPE
        ADD     HL,DE
        LD      A,(HL)
        OR      A
        JR      NZ,DesktopViewerFormat
        LD      HL,(R9L)
        LD      DE,OFF_SIZE
        ADD     HL,DE
        LD      A,(HL)
        LD      (DesktopViewerLength),A
        INC     HL
        LD      A,(HL)
        OR      A
        JR      NZ,DesktopViewerTooLarge
        LD      A,(DesktopViewerLength)
        CP      255
        JR      Z,DesktopViewerTooLarge
        OR      A
        JR      Z,DesktopViewerLoaded
        LD      HL,(R9L)
        INC     HL
        LD      E,(HL)
        INC     HL
        LD      D,(HL)
        LD      (R1L),DE
        LD      HL,FS_BLOCK
        LD      (R4L),HL
        CALL    ReadBlock
        JR      C,DesktopViewerReadError
        LD      HL,(FS_BLOCK)
        LD      A,H
        OR      L
        JR      NZ,DesktopViewerFormat
        LD      HL,FS_BLOCK+2
        LD      DE,DesktopViewerData
        LD      A,(DesktopViewerLength)
        LD      C,A
        LD      B,0
        LDIR
DesktopViewerLoaded:
        XOR     A
        LD      (DesktopViewerPage),A
        LD      (DesktopViewerOffsets),A
        LD      A,3
        LD      (DesktopModal),A
        JP      DesktopViewerDraw
DesktopViewerFormat:
        LD      HL,DesktopViewerFormatText
        JR      DesktopViewerError
DesktopViewerTooLarge:
        LD      HL,DesktopViewerLargeText
        JR      DesktopViewerError
DesktopViewerReadError:
        LD      (GEOS_ERROR_CODE),A
        LD      DE,DesktopViewerErrorDigits
        CALL    DesktopInfoHexByte
        LD      HL,DesktopViewerErrorText
DesktopViewerError:
        LD      (DesktopInfoNamePtr),HL
        LD      A,2
        LD      (DesktopModal),A
        CALL    MouseHide
        CALL    DesktopModalBox
        LD      HL,(DesktopInfoNamePtr)
        LD      DE,60
        LD      A,80
        CALL    DesktopModalText
        LD      HL,DesktopInfoCloseText
        LD      DE,60
        LD      A,132
        JP      DesktopModalText

DesktopViewerKey:
        LD      A,(KEYDATA)
        CP      00DH
        JP      Z,DesktopDismissModal
        CP      'N'
        JR      Z,DesktopViewerNext
        CP      'n'
        JR      Z,DesktopViewerNext
        CP      'P'
        JR      Z,DesktopViewerPrevious
        CP      'p'
        RET     NZ
DesktopViewerPrevious:
        LD      A,(DesktopViewerPage)
        OR      A
        RET     Z
        DEC     A
        LD      (DesktopViewerPage),A
        JP      DesktopViewerDraw
DesktopViewerNext:
        LD      A,(DesktopViewerNextOffset)
        LD      B,A
        LD      A,(DesktopViewerLength)
        CP      B
        RET     Z
        LD      A,(DesktopViewerPage)
        INC     A
        LD      (DesktopViewerPage),A
        LD      E,A
        LD      D,0
        LD      HL,DesktopViewerOffsets
        ADD     HL,DE
        LD      (HL),B
        JP      DesktopViewerDraw

DesktopViewerDraw:
        CALL    MouseHide
        LD      B,0
        CALL    SetPattern
        LD      HL,8
        LD      (R3L),HL
        LD      HL,311
        LD      (R4L),HL
        LD      A,8
        LD      (R2L),A
        LD      A,190
        LD      (R2H),A
        CALL    Rectangle
        LD      B,0FFH
        CALL    FrameRectangle
        LD      HL,DesktopViewerTitle
        LD      DE,20
        LD      A,24
        CALL    DesktopModalText
        LD      HL,DesktopNameBuffer
        LD      DE,150
        LD      A,24
        CALL    DesktopModalText
        LD      HL,DesktopViewerHelp
        LD      DE,20
        LD      A,180
        CALL    DesktopModalText
        LD      A,(DesktopViewerPage)
        LD      E,A
        LD      D,0
        LD      HL,DesktopViewerOffsets
        ADD     HL,DE
        LD      A,(HL)
        LD      (DesktopViewerNextOffset),A
        LD      A,6
        LD      (DesktopViewerRows),A
        LD      A,45
        LD      (DesktopViewerBaseline),A
DesktopViewerRow:
        LD      HL,DesktopViewerLine
        LD      (DesktopViewerLinePtr),HL
        LD      A,28
        LD      (DesktopViewerColumns),A
DesktopViewerChar:
        LD      A,(DesktopViewerNextOffset)
        LD      B,A
        LD      A,(DesktopViewerLength)
        CP      B
        JR      Z,DesktopViewerEndRow
        LD      E,B
        LD      D,0
        LD      HL,DesktopViewerData
        ADD     HL,DE
        LD      A,(HL)
        LD      C,A
        LD      A,B
        INC     A
        LD      (DesktopViewerNextOffset),A
        LD      A,C
        CP      13
        JR      Z,DesktopViewerCR
        CP      10
        JR      Z,DesktopViewerEndRow
        CP      32
        JR      C,DesktopViewerReplace
        CP      127
        JR      C,DesktopViewerStore
DesktopViewerReplace:
        LD      A,'.'
DesktopViewerStore:
        LD      HL,(DesktopViewerLinePtr)
        LD      (HL),A
        INC     HL
        LD      (DesktopViewerLinePtr),HL
        LD      HL,DesktopViewerColumns
        DEC     (HL)
        JR      NZ,DesktopViewerChar
        LD      A,(DesktopViewerNextOffset)
        LD      B,A
        LD      A,(DesktopViewerLength)
        CP      B
        JR      Z,DesktopViewerEndRow
        LD      E,B
        LD      D,0
        LD      HL,DesktopViewerData
        ADD     HL,DE
        LD      A,(HL)
        CP      13
        JR      Z,DesktopViewerWrapCR
        CP      10
        JR      NZ,DesktopViewerEndRow
        LD      A,B
        INC     A
        LD      (DesktopViewerNextOffset),A
        JR      DesktopViewerEndRow
DesktopViewerWrapCR:
        LD      A,B
        INC     A
        LD      (DesktopViewerNextOffset),A
        JR      DesktopViewerCR
DesktopViewerCR:
        LD      A,(DesktopViewerNextOffset)
        LD      B,A
        LD      A,(DesktopViewerLength)
        CP      B
        JR      Z,DesktopViewerEndRow
        LD      E,B
        LD      D,0
        LD      HL,DesktopViewerData
        ADD     HL,DE
        LD      A,(HL)
        CP      10
        JR      NZ,DesktopViewerEndRow
        LD      A,B
        INC     A
        LD      (DesktopViewerNextOffset),A
DesktopViewerEndRow:
        LD      HL,(DesktopViewerLinePtr)
        LD      (HL),0
        LD      HL,DesktopViewerLine
        LD      DE,20
        LD      A,(DesktopViewerBaseline)
        CALL    DesktopModalText
        LD      A,(DesktopViewerBaseline)
        ADD     A,20
        LD      (DesktopViewerBaseline),A
        LD      HL,DesktopViewerRows
        DEC     (HL)
        JP      NZ,DesktopViewerRow
DesktopViewerReady:
        RET

DesktopModalBox:
        LD      B,0
        CALL    SetPattern
        LD      HL,48
        LD      (R3L),HL
        LD      HL,271
        LD      (R4L),HL
        LD      A,50
        LD      (R2L),A
        LD      A,145
        LD      (R2H),A
        CALL    Rectangle
        LD      B,0FFH
        JP      FrameRectangle

; HL = text, DE = x, A = baseline y.
DesktopModalText:
        LD      (R0L),HL
        LD      (R11L),DE
        LD      (R1H),A
        JP      PutString

DesktopDismissModal:
        XOR     A
        LD      (DesktopModal),A
        LD      (DesktopClickValid),A
        CALL    MouseHide
        JP      DesktopDraw
        ENDIF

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
        IFNDEF DESKTOP_SELFTEST
        LD      A,(DesktopWindowOpen)
        OR      A
        JR      NZ,DesktopHitTestItems
        LD      A,(MOUSEYPOS)
        CP      58
        JR      C,DesktopHitMiss
        CP      119
        JR      NC,DesktopHitMiss
        LD      HL,(MOUSEXPOS)
        LD      DE,128
        OR      A
        SBC     HL,DE
        JR      C,DesktopHitMiss
        LD      HL,(MOUSEXPOS)
        LD      DE,192
        OR      A
        SBC     HL,DE
        JR      NC,DesktopHitMiss
        LD      A,0FEH
        RET
DesktopHitTestItems:
        ENDIF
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

        IFDEF DESKTOP_IMAGE_BUILD
DesktopTitle:   DB      "MENU [M]",0
DesktopModal:   DB      0
DesktopInfoNamePtr: DW  0
DesktopMenuInfoText: DB "I: FILE INFO",0
DesktopMenuRefreshText: DB "R: REFRESH DISK",0
DesktopMenuCancelText: DB "ESC: CANCEL",0
DesktopNoSelectionText: DB "NO FILE SELECTED",0
DesktopInfoTypeText: DB "GEOS TYPE: $"
DesktopInfoTypeDigits: DB "00",0
DesktopInfoSizeText: DB "SIZE FIELD: $"
DesktopInfoSizeDigits: DB "0000",0
DesktopInfoCloseText: DB "ENTER/ESC: CLOSE",0
DesktopViewerTitle: DB "PLAIN TEXT VIEW",0
DesktopViewerHelp: DB "P/N: PAGE  ENTER/ESC: CLOSE",0
DesktopViewerFormatText: DB "UNSUPPORTED FORMAT",0
DesktopViewerLargeText: DB "MAXIMUM 254 BYTES",0
DesktopViewerErrorText: DB "READ ERROR: $"
DesktopViewerErrorDigits: DB "00",0
DesktopViewerLength: DB 0
DesktopViewerPage: DB 0
DesktopViewerNextOffset: DB 0
DesktopViewerRows: DB 0
DesktopViewerColumns: DB 0
DesktopViewerBaseline: DB 0
DesktopViewerLinePtr: DW 0
DesktopViewerOffsets: DS 43
DesktopViewerLine: DS 29
DesktopViewerData: DS 254
DesktopIconReadErrorText: DB "ICON READ ERROR  P/N PAGE  R REFRESH",0
DesktopIconFallbackText: DB "DEFAULT ICON  P/N PAGE  R REFRESH",0
DesktopExpectedIconHeader: DB 0,0FFH,3,21,0BFH
DesktopDefaultIcon:
        DB      0BFH
        DB      00H,00H,00H, 01H,0FFH,00H, 01H,01H,80H
        DB      01H,01H,40H, 01H,01H,20H, 01H,01H,10H
        DB      01H,01H,0F8H, 01H,00H,08H, 01H,00H,08H
        DB      01H,7CH,08H, 01H,00H,08H, 01H,7CH,08H
        DB      01H,00H,08H, 01H,7CH,08H, 01H,00H,08H
        DB      01H,00H,08H, 01H,00H,08H, 01H,00H,08H
        DB      01H,0FFH,0F8H, 00H,00H,00H, 00H,00H,00H
DesktopIconIndex: DB 0
DesktopIconFallback: DB 0
DesktopIconError: DB 0
DesktopIcons: DS DESKTOP_MAX_ITEMS*64
DesktopIconByteLeft: DB 5,18,31,5,18,31
        ELSE
DesktopTitle:   DB      "GEOS DESKTOP",0
        ENDIF
        IFNDEF DESKTOP_SELFTEST
DesktopCloseText: DB    "X",0
DesktopDiskLabel: DB    "GEOS DISK",0
DesktopOpenHint: DB     "ENTER/DOUBLE CLICK",0
DesktopWindowOpen: DB   0
DesktopMediaChanged: DB 0
DesktopFreeText: DB     "FREE:"
DesktopFreeDigits: DB   "0000",0
DesktopFreeUnknown: DB  "FREE:?",0
DesktopVolumeName: DS   17
DesktopBamTrack: DB     0
DesktopBamValid: DB     0
        IFNDEF DESKTOP_SELFTEST
DesktopBamLimit: DB      0
DesktopBamDirectoryTrack: DB 0
DesktopBamBytes: DS      5
        ENDIF
        IFDEF DESKTOP_IMAGE_BUILD
DesktopLaunchEntry: DS   FS_ENTRY_SIZE
DesktopPriorSavedName: DS DESKTOP_NAME_SIZE
        ENDIF
        ENDIF
DesktopEmptyText:
                DB      "NO FILES",0
DesktopReadErrorText:
                DB      "DISK READ ERROR",0
DesktopDirectoryErrorText:
                DB      "INVALID DIRECTORY",0
DesktopInvalidDiskText:
                DB      "NOT A GEOS DISK",0
DesktopNoDriveText:
                DB      "DRIVE UNAVAILABLE",0
DesktopMoreText:
                DB      "P: PREV  N: NEXT  ESC: CLOSE",0
DesktopUnsupportedText:
                DB      "UNSUPPORTED FILE TYPE",0
DesktopChangedText:
                DB      "DISK CHANGED - SELECT AGAIN",0
DesktopLoadErrorText:
                DB      "FILE LAUNCH FAILED",0

DesktopCount:       DB 0
DesktopOverflow:    DB 0
        IFNDEF DESKTOP_SELFTEST
DesktopPageOffset:  DW 0
DesktopSkip:        DW 0
DesktopLocateIndex: DB 0
        ENDIF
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
