; Higher-level GEOS file launch policy.
;
; R9 points at a directory entry, with zero selecting FS_ENTRY.  The loader
; reads the file into the header start address, then transfers to the header
; init vector.
;
; Applications follow the original _StartAppl: the stack is reset, InitMachine
; clears the application vectors and text state, the init vector is called and
; its return falls into MainLoop.  Desk accessories are called from the running
; application: its memory, screens, vectors and launch state are saved before
; loading and restored on return or load failure. GEOS_FILE_SELFTEST keeps the
; caller's stack and returns instead of entering MainLoop.

DA_PAGES        EQU 243
DA_APP_SIZE     EQU GFX_BACK+GFX_BUFFER_SIZE-APP_AREA_BASE
DA_SHADOW_OFF   EQU DA_APP_SIZE
DA_PHYS_OFF     EQU DA_SHADOW_OFF+GFX_BUFFER_SIZE
DA_SPRITE_OFF   EQU DA_PHYS_OFF+80*240
DA_MOUSE_OFF    EQU DA_SPRITE_OFF+SpriteSnapshotEnd-SpriteData
DA_KBD_OFF      EQU DA_MOUSE_OFF+MsSnapshotEnd-MouseSnapshotStart
DA_TEXT_OFF     EQU DA_KBD_OFF+KbdSnapshotEnd-KbdSnapshotStart
DA_SYSTEM_OFF   EQU DA_TEXT_OFF+PrvCharWidth+1-baselineOffset
DA_FSSTATE_OFF  EQU DA_SYSTEM_OFF+8
DA_DISKBUF_OFF  EQU DA_FSSTATE_OFF+FsSnapshotEnd-FsSnapshotStart
DA_FSBUF_OFF    EQU DA_DISKBUF_OFF+3*256
DA_DISKSTATE_OFF EQU DA_FSBUF_OFF+4*256
        IFDEF DESKTOP_IMAGE_BUILD
DA_DESKTOP_OFF  EQU DA_DISKSTATE_OFF+DiskSnapshotEnd-DiskSnapshotStart
DA_SNAPSHOT_END EQU DA_DESKTOP_OFF+DesktopManagerSnapshotEnd-DesktopManagerSnapshot
        ELSE
DA_SNAPSHOT_END EQU DA_DISKSTATE_OFF+DiskSnapshotEnd-DiskSnapshotStart
        ENDIF

        IF DA_SNAPSHOT_END > DA_PAGES*256
        ERROR   desk accessory snapshot exceeds allocation
        ENDIF

LdApplic:
        CALL    LaunchSelectEntry
        LD      A,(FS_ENTRY+OFF_GFILE_TYPE)
        CP      FILETYPE_APPLICATION
        JR      Z,LdApplicationTypeReady
        CP      FILETYPE_AUTO_EXEC
        JR      Z,LdApplicationTypeReady
        JP      LaunchBadType
LdApplicationTypeReady:
        XOR     A
        LD      (R7L),A
        LD      (R7H),A
        CALL    LdFile
        RET     C
        LD      HL,(FS_HEADER+OFF_GHST_VEC)
        LD      (R7L),HL
        LD      A,LAUNCH_APPLICATION
        LD      (GEOS_LAUNCH_TYPE),A
        JP      StartAppl

LdDeskAcc:
        CALL    LaunchSelectEntry
        LD      A,(FS_ENTRY+OFF_GFILE_TYPE)
        CP      FILETYPE_DESK_ACC
        JP      NZ,LaunchBadType
        LD      A,(GEOS_DA_ACTIVE)
        OR      A
        LD      A,FS_ERR_DA_BUSY
        JP      NZ,LaunchError
        CALL    DaSave
        RET     C
        XOR     A
        LD      (R7L),A
        LD      (R7H),A
        CALL    LdFile
        JR      C,DaFinish
        LD      HL,(FS_HEADER+OFF_GHST_VEC)
        LD      (R7L),HL
        CALL    RunDeskAcc
DaFinish:
        PUSH    AF
        CALL    DaRestore
        JR      C,DaRestoreFailed
        POP     AF
        RET     NC
        LD      (GEOS_ERROR_CODE),A
        SCF
        RET
DaRestoreFailed:
        POP     BC
        SCF
        RET

StartAppl:
        LD      HL,(R7L)
        CALL    LaunchCheckTarget
        RET     C
        LD      HL,(R7L)
        LD      (GEOS_LAUNCH_ENTRY),HL
        XOR     A
        LD      (GEOS_DA_ACTIVE),A
        LD      (GEOS_DESKTOP_ACTIVE),A
        INC     A
        LD      (GEOS_LAUNCH_STATE),A
        IFNDEF GEOS_FILE_SELFTEST
        DI
        LD      SP,GEOS_STACK
        ENDIF
        CALL    InitMachine
        LD      HL,StartApplReturn
        PUSH    HL
        LD      HL,(R7L)
        JP      (HL)
StartApplReturn:
        IFDEF GEOS_FILE_SELFTEST
        XOR     A
        RET
        ELSE
        EI
        JP      MainLoop
        ENDIF

; Reset the application-visible state: input vectors, the string fault vector
; and the text/font state.  Device state (keyboard, mouse, disk) is kept.
InitMachine:
        LD      HL,MOUSEVECTOR
        LD      DE,MOUSEVECTOR+1
        LD      BC,9
        XOR     A
        LD      (HL),A
        LDIR
        JP      TextInit

; R7 = desk accessory entry.
RunDeskAcc:
        LD      HL,(R7L)
        CALL    LaunchCheckTarget
        RET     C
        LD      HL,(R7L)
        LD      (GEOS_LAUNCH_ENTRY),HL
        LD      A,LAUNCH_DESK_ACC
        LD      (GEOS_LAUNCH_TYPE),A
        LD      A,1
        LD      (GEOS_LAUNCH_STATE),A
        LD      HL,RunDeskAccReturn
        PUSH    HL
        LD      HL,(R7L)
        OR      A
        JP      (HL)
RunDeskAccReturn:
        XOR     A
        RET

; Allocate a private snapshot before the loader can overwrite the caller.
DaSave:
        ; The loader and restore must not run on the memory being replaced.
        LD      A,I
        JP      PO,DaSaveIffOff
        LD      A,1
        JR      DaSaveIffReady
DaSaveIffOff:
        XOR     A
DaSaveIffReady:
        LD      (DaCallerIff),A
        LD      HL,0
        ADD     HL,SP
        LD      A,H
        CP      081H
        JP      NZ,DaBadStack
        LD      B,DA_PAGES
        CALL    AllocRAM
        RET     C
        LD      HL,(R1L)
        LD      (DaBankBase),HL
        LD      A,1
        LD      (GEOS_DA_ACTIVE),A
        LD      HL,(GEOS_DESKTOP_ENTRY)
        LD      (DaDesktopEntry),HL
        LD      A,(GEOS_DESKTOP_ACTIVE)
        LD      (DaDesktopActive),A
        LD      HL,MOUSEVECTOR
        LD      DE,GEOS_DA_SAVE
        LD      BC,10
        LDIR
        LD      HL,(GEOS_LAUNCH_ENTRY)
        LD      (GEOS_DA_ENTRY),HL
        LD      A,(GEOS_LAUNCH_TYPE)
        LD      (GEOS_DA_TYPE),A
        LD      A,(GEOS_LAUNCH_STATE)
        LD      (DaLaunchState),A
        CALL    DaSaveInput
        JP      C,DaSaveFailed
        LD      HL,APP_AREA_BASE
        LD      (R0L),HL
        LD      HL,(DaBankBase)
        LD      (R1L),HL
        LD      HL,DA_APP_SIZE
        LD      (R2L),HL
        XOR     A
        LD      (R3L),A
        CALL    StashRAM
        JP      C,DaSaveFailed
        LD      HL,GFX_SHADOW
        LD      (R0L),HL
        LD      HL,(DaBankBase)
        LD      DE,DA_SHADOW_OFF
        ADD     HL,DE
        LD      (R1L),HL
        LD      HL,GFX_BUFFER_SIZE
        LD      (R2L),HL
        CALL    StashRAM
        JP      C,DaSaveFailed
        XOR     A
        CALL    DaPhysicalScreen
        JP      C,DaSaveFailed
        LD      HL,SpriteData
        LD      (R0L),HL
        LD      HL,(DaBankBase)
        LD      DE,DA_SPRITE_OFF
        ADD     HL,DE
        LD      (R1L),HL
        LD      HL,SpriteSnapshotEnd-SpriteData
        LD      (R2L),HL
        CALL    StashRAM
        JP      C,DaSaveFailed
        LD      HL,baselineOffset
        LD      DE,DA_TEXT_OFF
        LD      BC,PrvCharWidth+1-baselineOffset
        CALL    DaStash
        JP      C,DaSaveFailed
        LD      HL,GEOS_PROFILE
        LD      DE,DA_SYSTEM_OFF
        LD      BC,8
        CALL    DaStash
        JP      C,DaSaveFailed
        LD      HL,DISK_HDR
        LD      DE,DA_DISKBUF_OFF
        LD      BC,3*256
        CALL    DaStash
        JP      C,DaSaveFailed
        LD      HL,FS_BLOCK
        LD      DE,DA_FSBUF_OFF
        LD      BC,4*256
        CALL    DaStash
        JP      C,DaSaveFailed
        LD      HL,FsSnapshotStart
        LD      DE,DA_FSSTATE_OFF
        LD      BC,FsSnapshotEnd-FsSnapshotStart
        CALL    DaStash
        JP      C,DaSaveFailed
        LD      HL,DiskSnapshotStart
        LD      DE,DA_DISKSTATE_OFF
        LD      BC,DiskSnapshotEnd-DiskSnapshotStart
        CALL    DaStash
        JP      C,DaSaveFailed
        IFDEF DESKTOP_IMAGE_BUILD
        LD      HL,DesktopManagerSnapshot
        LD      DE,DA_DESKTOP_OFF
        LD      BC,DesktopManagerSnapshotEnd-DesktopManagerSnapshot
        CALL    DaStash
        JP      C,DaSaveFailed
        ENDIF
        RET     NC
DaSaveFailed:
        PUSH    AF
        CALL    DaFree
        JR      C,DaSaveFreeFailed
        POP     AF
        LD      (GEOS_ERROR_CODE),A
        SCF
        RET
DaSaveFreeFailed:
        POP     BC
        SCF
        RET
DaBadStack:
        LD      A,FS_ERR_DA_STACK
        JP      LaunchError

DaRestore:
        LD      HL,APP_AREA_BASE
        LD      (R0L),HL
        LD      HL,(DaBankBase)
        LD      (R1L),HL
        LD      HL,DA_APP_SIZE
        LD      (R2L),HL
        XOR     A
        LD      (R3L),A
        CALL    FetchRAM
        RET     C
        LD      HL,GFX_SHADOW
        LD      (R0L),HL
        LD      HL,(DaBankBase)
        LD      DE,DA_SHADOW_OFF
        ADD     HL,DE
        LD      (R1L),HL
        LD      HL,GFX_BUFFER_SIZE
        LD      (R2L),HL
        CALL    FetchRAM
        RET     C
        LD      A,1
        CALL    DaPhysicalScreen
        RET     C
        LD      HL,SpriteData
        LD      (R0L),HL
        LD      HL,(DaBankBase)
        LD      DE,DA_SPRITE_OFF
        ADD     HL,DE
        LD      (R1L),HL
        LD      HL,SpriteSnapshotEnd-SpriteData
        LD      (R2L),HL
        CALL    FetchRAM
        RET     C
        LD      HL,baselineOffset
        LD      DE,DA_TEXT_OFF
        LD      BC,PrvCharWidth+1-baselineOffset
        CALL    DaFetch
        RET     C
        LD      HL,GEOS_PROFILE
        LD      DE,DA_SYSTEM_OFF
        LD      BC,8
        CALL    DaFetch
        RET     C
        LD      HL,DISK_HDR
        LD      DE,DA_DISKBUF_OFF
        LD      BC,3*256
        CALL    DaFetch
        RET     C
        LD      HL,FS_BLOCK
        LD      DE,DA_FSBUF_OFF
        LD      BC,4*256
        CALL    DaFetch
        RET     C
        LD      HL,FsSnapshotStart
        LD      DE,DA_FSSTATE_OFF
        LD      BC,FsSnapshotEnd-FsSnapshotStart
        CALL    DaFetch
        RET     C
        LD      HL,DiskSnapshotStart
        LD      DE,DA_DISKSTATE_OFF
        LD      BC,DiskSnapshotEnd-DiskSnapshotStart
        CALL    DaFetch
        RET     C
        IFDEF DESKTOP_IMAGE_BUILD
        LD      HL,DesktopManagerSnapshot
        LD      DE,DA_DESKTOP_OFF
        LD      BC,DesktopManagerSnapshotEnd-DesktopManagerSnapshot
        CALL    DaFetch
        RET     C
        ENDIF
        LD      A,0FFH
        LD      (DiskFdcCyl),A
        XOR     A
        LD      (DiskSpun),A
        CALL    DaRestoreInput
        RET     C
        LD      HL,(DaDesktopEntry)
        LD      (GEOS_DESKTOP_ENTRY),HL
        LD      A,(DaDesktopActive)
        LD      (GEOS_DESKTOP_ACTIVE),A
        LD      HL,GEOS_DA_SAVE
        LD      DE,MOUSEVECTOR
        LD      BC,10
        LDIR
        LD      HL,(GEOS_DA_ENTRY)
        LD      (GEOS_LAUNCH_ENTRY),HL
        LD      A,(GEOS_DA_TYPE)
        LD      (GEOS_LAUNCH_TYPE),A
        LD      A,(DaLaunchState)
        LD      (GEOS_LAUNCH_STATE),A
        CALL    DaFree
        RET     C
        LD      A,(DaCallerIff)
        OR      A
        CALL    NZ,DaEnableInterrupts
        RET

; HL=source, DE=snapshot offset, BC=count. Bank 0 is selected on return.
DaStash:
        LD      (DaSource),HL
        LD      (DaCount),BC
        LD      HL,(DaBankBase)
        ADD     HL,DE
        LD      (R1L),HL
        LD      HL,(DaSource)
        LD      (R0L),HL
        LD      HL,(DaCount)
        LD      (R2L),HL
        XOR     A
        LD      (R3L),A
        JP      StashRAM

; HL=destination, DE=snapshot offset, BC=count.
DaFetch:
        LD      (DaSource),HL
        LD      (DaCount),BC
        LD      HL,(DaBankBase)
        ADD     HL,DE
        LD      (R1L),HL
        LD      HL,(DaSource)
        LD      (R0L),HL
        LD      HL,(DaCount)
        LD      (R2L),HL
        XOR     A
        LD      (R3L),A
        JP      FetchRAM

; Keep interrupt-owned keyboard and mouse fields coherent while snapshotting.
DaSaveInput:
        LD      A,I
        PUSH    AF
        DI
        LD      HL,KbdSnapshotStart
        LD      DE,DA_KBD_OFF
        LD      BC,KbdSnapshotEnd-KbdSnapshotStart
        CALL    DaStash
        JR      C,DaSaveInputError
        LD      HL,MouseSnapshotStart
        LD      DE,DA_MOUSE_OFF
        LD      BC,MsSnapshotEnd-MouseSnapshotStart
        CALL    DaStash
        JR      C,DaSaveInputError
        POP     AF
        JP      PO,DaSaveInputDone
        EI
DaSaveInputDone:
        OR      A
        RET
DaSaveInputError:
        LD      (DaFailureCode),A
        POP     AF
        JP      PO,DaSaveInputFailed
        EI
DaSaveInputFailed:
        LD      A,(DaFailureCode)
        SCF
        RET

DaRestoreInput:
        LD      A,(DaCallerIff)
        LD      (DaFailureIff),A
        DI
        LD      HL,KbdSnapshotStart
        LD      DE,DA_KBD_OFF
        LD      BC,KbdSnapshotEnd-KbdSnapshotStart
        CALL    DaFetch
        JR      C,DaRestoreInputError
        LD      HL,MouseSnapshotStart
        LD      DE,DA_MOUSE_OFF
        LD      BC,MsSnapshotEnd-MouseSnapshotStart
        CALL    DaFetch
        JR      C,DaRestoreInputError
        LD      A,(DaFailureIff)
        OR      A
        JR      Z,DaRestoreInputDone
        EI
DaRestoreInputDone:
        OR      A
        RET
DaRestoreInputError:
        LD      (DaFailureCode),A
        LD      A,(DaFailureIff)
        OR      A
        JR      Z,DaRestoreInputFailed
        EI
DaRestoreInputFailed:
        LD      A,(DaFailureCode)
        SCF
        RET

DaEnableInterrupts:
        EI
        RET

DaFree:
        LD      HL,(DaBankBase)
        LD      (R1L),HL
        LD      B,DA_PAGES
        CALL    FreeRAM
        RET     C
        XOR     A
        LD      (GEOS_DA_ACTIVE),A
        RET

; A=0 saves the physical display, A=1 restores it. FS_BLOCK is a row buffer.
DaPhysicalScreen:
        LD      (DaScreenOp),A
        XOR     A
        LD      (DaRow),A
        LD      HL,(DaBankBase)
        LD      DE,DA_PHYS_OFF
        ADD     HL,DE
        LD      (DaScreenBank),HL
DaScreenRow:
        LD      A,(DaScreenOp)
        OR      A
        JR      Z,DaReadRow
        CALL    DaRowTransfer
        RET     C
        LD      A,(DaRow)
        OUT     (PORT_GFX_Y),A
        LD      HL,FS_BLOCK
        LD      C,0
DaWriteByte:
        LD      A,C
        OUT     (PORT_GFX_X),A
        LD      A,(HL)
        OUT     (PORT_GFX_DATA),A
        INC     HL
        INC     C
        LD      A,C
        CP      80
        JR      NZ,DaWriteByte
        JR      DaNextRow
DaReadRow:
        LD      A,(DaRow)
        OUT     (PORT_GFX_Y),A
        LD      HL,FS_BLOCK
        LD      C,0
DaReadByte:
        LD      A,C
        OUT     (PORT_GFX_X),A
        IN      A,(PORT_GFX_DATA)
        LD      (HL),A
        INC     HL
        INC     C
        LD      A,C
        CP      80
        JR      NZ,DaReadByte
        CALL    DaRowTransfer
        RET     C
DaNextRow:
        LD      HL,(DaScreenBank)
        LD      DE,80
        ADD     HL,DE
        LD      (DaScreenBank),HL
        LD      A,(DaRow)
        INC     A
        LD      (DaRow),A
        CP      240
        JR      NZ,DaScreenRow
        XOR     A
        RET
DaRowTransfer:
        LD      HL,FS_BLOCK
        LD      (R0L),HL
        LD      HL,(DaScreenBank)
        LD      (R1L),HL
        LD      HL,80
        LD      (R2L),HL
        XOR     A
        LD      (R3L),A
        LD      A,(DaScreenOp)
        OR      A
        JP      Z,StashRAM
        JP      FetchRAM

DaBankBase:    DW 0
DaScreenBank:  DW 0
DaSource:      DW 0
DaCount:       DW 0
DaRow:         DB 0
DaScreenOp:    DB 0
DaLaunchState: DB 0
DaCallerIff:   DB 0
DaFailureCode: DB 0
DaFailureIff:  DB 0
DaDesktopEntry: DW 0
DaDesktopActive: DB 0

; HL = entry: carry set with FS_ERR_RANGE unless inside the application area.
LaunchCheckTarget:
        LD      DE,APP_AREA_BASE
        OR      A
        SBC     HL,DE
        JR      C,LaunchBadTarget
        ADD     HL,DE
        LD      DE,APP_AREA_END+1
        OR      A
        SBC     HL,DE
        JR      NC,LaunchBadTarget
        OR      A
        RET

EnterDesktop:
        LD      HL,(GEOS_DESKTOP_ENTRY)
        LD      A,H
        OR      L
        JR      Z,DesktopUnavailable
        LD      (R7L),HL
        LD      (GEOS_LAUNCH_ENTRY),HL
        XOR     A
        LD      (GEOS_LAUNCH_TYPE),A
        LD      (GEOS_LAUNCH_STATE),A
        OR      A
        JP      (HL)

LaunchBadType:
        LD      A,FS_ERR_BAD_TYPE
        JR      LaunchError
LaunchBadTarget:
        LD      A,FS_ERR_RANGE
LaunchError:
        LD      (GEOS_ERROR_CODE),A
        SCF
        RET
DesktopUnavailable:
        LD      A,FS_ERR_NO_DESKTOP
        JR      LaunchError

LaunchSelectEntry:
        LD      HL,(R9L)
        LD      A,H
        OR      L
        JR      Z,LaunchUseCachedEntry
        LD      DE,FS_ENTRY
        LD      BC,FS_ENTRY_SIZE
        LDIR
        LD      HL,FS_ENTRY
        LD      (R9L),HL
        LD      (R5L),HL
        RET
LaunchUseCachedEntry:
        LD      HL,FS_ENTRY
        LD      (R9L),HL
        LD      (R5L),HL
        RET
