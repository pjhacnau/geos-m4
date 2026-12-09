; GEOS filesystem services above the standalone block driver.
;
; The cached BAM uses five bytes per logical track.  A set bit means free,
; matching the image builder. Directory blocks contain a two-byte link and
; eight 30-byte entries at 32-byte intervals.
;
; Service conventions:
;   FindBAMBit: R1L/R1H = track/sector; A=0 free, A=1 used.
;   FreeBlock: R1L/R1H = track/sector; clears the BAM bit.
;   BlkAlloc: R2L = number of blocks (only one is currently supported);
;             returns the allocated block in R1L/R1H.
;   NxtBlkAlloc: continues the scan after R1L/R1H and returns the next block.
;   Get1stDirEntry/GetNextDirEntry: R5 points at FS_ENTRY on success;
;     carry with FS_ERR_FILE_NOT_FOUND at end, FS_ERR_DIR_CYCLE for cycles,
;     or the ReadBlock error.
;   FindFile: R0 points to a 16-byte padded name; R5 points at the entry.
;   ReadFile/WriteFile: R1 = first block, R7 = buffer, R2 = byte count.
;   FollowChain: R1 = first block, R3 = word array for track/sector pairs.
;   DeleteFile: R5 points at a directory entry.

FS_ERR_BAD_BAM       EQU 6
FS_ERR_FULL_DIR      EQU 4
FS_ERR_FILE_NOT_FOUND EQU 5
FS_ERR_EOF           EQU 11

FsInit:
        LD      HL,FsSnapshotStart
        LD      DE,FsSnapshotStart+1
        LD      BC,FsSnapshotEnd-FsSnapshotStart-1
        XOR     A
        LD      (HL),A
        LDIR
        LD      A,1
        LD      (FsScanTrack),A
        LD      A,FS_DIR_TRACK
        LD      (FsDirTrack),A
        LD      A,FS_DIR_FIRST
        LD      (FsDirSector),A
        RET

FsBamAddress:
        LD      A,(R1L)
        OR      A
        JR      Z,FsBadBam
        LD      B,A
        LD      A,(DISK_HDR+HDR_OFF_TRACKS)
        CP      B
        JR      C,FsBadBam
        LD      A,(R1H)
        CP      DISK_SECTORS
        JR      NC,FsBadBam
        LD      A,B
        DEC     A
        LD      C,A
        LD      B,0
        LD      HL,DISK_BAM1
        LD      A,C
        CP      40
        JR      C,FsBamTrack
        SUB     40
        LD      C,A
        LD      HL,DISK_BAM2
FsBamTrack:
        LD      A,C
        ADD     A,A
        ADD     A,A
        ADD     A,C
        LD      E,A
        LD      D,0
        ADD     HL,DE
        LD      A,(R1H)
        SRL     A
        SRL     A
        SRL     A
        LD      E,A
        LD      D,0
        ADD     HL,DE
        LD      A,(R1H)
        AND     7
        LD      C,A
        OR      A
        RET
FsBadBam:
        SCF
        RET

FindBAMBit:
        CALL    FsBamAddress
        RET     C
        LD      A,(HL)
        LD      B,A
        LD      A,C
        OR      A
        JR      Z,FsBitReady
FsBitShift:
        SRL     B
        DEC     A
        JR      NZ,FsBitShift
FsBitReady:
        LD      A,B
        AND     1
        XOR     1
        RET

FreeBlock:
        CALL    FsBamAddress
        JR      C,FsFreeBad
        LD      A,1
        LD      B,A
        LD      A,C
        OR      A
        JR      Z,FsFreeMask
FsFreeShift:
        SLA     B
        DEC     A
        JR      NZ,FsFreeShift
FsFreeMask:
        LD      A,(HL)
        OR      B
        LD      (HL),A
        XOR     A
        RET
FsFreeBad:
        LD      A,FS_ERR_BAD_BAM
        SCF
        RET

BlkAlloc:
        LD      A,(R2L)
        CP      1
        JR      NZ,FsNoBlocks
        LD      A,1
        LD      (FsScanTrack),A
        XOR     A
        LD      (FsScanSector),A
NxtBlkAlloc:
        LD      A,(FsScanTrack)
        LD      (R1L),A
        LD      A,(FsScanSector)
        LD      (R1H),A
        CALL    FindBAMBit
        JR      C,FsNoBlocks
        OR      A
        JR      Z,FsClaimBlock
        CALL    FsAdvance
        JR      NxtBlkAlloc
FsClaimBlock:
        CALL    FsBamAddress
        JR      C,FsNoBlocks
        LD      A,1
        LD      B,A
        LD      A,C
        OR      A
        JR      Z,FsClaimMask
FsClaimShift:
        SLA     B
        DEC     A
        JR      NZ,FsClaimShift
FsClaimMask:
        LD      A,(HL)
        AND     B
        JR      Z,FsNoBlocks
        LD      A,(HL)
        XOR     B
        LD      (HL),A
        CALL    FsAdvance
        XOR     A
        RET
FsNoBlocks:
        LD      A,1
        SCF
        RET

FsAdvance:
        LD      HL,FsScanSector
        INC     (HL)
        LD      A,(HL)
        CP      DISK_SECTORS
        RET     C
        XOR     A
        LD      (HL),A
        LD      HL,FsScanTrack
        INC     (HL)
        LD      A,(HL)
        LD      B,A
        LD      A,(DISK_HDR+HDR_OFF_TRACKS)
        INC     A
        CP      B
        RET     NZ
        LD      A,1
        LD      (FsScanTrack),A
        RET

Get1stDirEntry:
        CALL    FsRequireDisk
        RET     C
        LD      A,FS_DIR_TRACK
        LD      (FsDirTrack),A
        LD      A,FS_DIR_FIRST
        LD      (FsDirSector),A
        LD      HL,(FsDirTrack)
        LD      (FsDirCheckpoint),HL
        LD      HL,1
        LD      (FsDirPower),HL
        DEC     HL
        LD      (FsDirDistance),HL
        XOR     A
        LD      (FsDirIndex),A
        CALL    FsLoadDir
        RET     C
        JP      FsFindLiveEntry

GetNextDirEntry:
        CALL    FsRequireDisk
        RET     C
FsAdvanceDirEntry:
        LD      A,(FsDirIndex)
        INC     A
        LD      (FsDirIndex),A
        CP      FS_ENTRIES_BLOCK
        JR      C,FsFindLiveEntry
        LD      A,(FS_BLOCK)
        LD      (FsDirTrack),A
        OR      A
        JR      Z,FsDirFail
        LD      A,(FS_BLOCK+1)
        LD      (FsDirSector),A
        LD      HL,(FsDirTrack)
        LD      DE,(FsDirCheckpoint)
        OR      A
        SBC     HL,DE
        JR      Z,FsDirCycle
        LD      HL,(FsDirDistance)
        INC     HL
        LD      (FsDirDistance),HL
        LD      DE,(FsDirPower)
        OR      A
        SBC     HL,DE
        JR      NZ,FsNextDirBlock
        LD      HL,(FsDirTrack)
        LD      (FsDirCheckpoint),HL
        LD      HL,(FsDirPower)
        ADD     HL,HL
        LD      (FsDirPower),HL
        LD      HL,0
        LD      (FsDirDistance),HL
FsNextDirBlock:
        XOR     A
        LD      (FsDirIndex),A
        CALL    FsLoadDir
        RET     C
        JP      FsFindLiveEntry

FsFindLiveEntry:
        LD      A,(FsDirIndex)
        CP      FS_ENTRIES_BLOCK
        JR      NC,FsDirFail
        LD      L,A
        LD      H,0
        ADD     HL,HL
        ADD     HL,HL
        ADD     HL,HL
        ADD     HL,HL
        ADD     HL,HL
        LD      DE,FS_BLOCK+2
        ADD     HL,DE
        LD      DE,FS_ENTRY
        LD      BC,30
        LDIR
        XOR     A
        LD      (DE),A
        INC     DE
        LD      (DE),A
        LD      A,(FS_ENTRY)
        OR      A
        JR      Z,FsSkipEntry
        LD      HL,FS_ENTRY
        LD      (R5L),HL
        XOR     A
        RET
FsSkipEntry:
        JP      FsAdvanceDirEntry
FsDirCycle:
        LD      A,FS_ERR_DIR_CYCLE
        SCF
        RET
FsDirFail:
        LD      A,FS_ERR_FILE_NOT_FOUND
        SCF
        RET

FsRequireDisk:
        LD      A,(GEOS_DISK_STATE)
        OR      A
        RET     NZ
        LD      A,(GEOS_DISK_ERROR)
        OR      A
        JR      NZ,FsDiskUnavailable
        LD      A,DERR_DEV_NOTFOUND
FsDiskUnavailable:
        SCF
        RET

FsLoadDir:
        LD      HL,FS_BLOCK
        LD      (R4L),HL
        LD      A,(FsDirTrack)
        LD      (R1L),A
        LD      A,(FsDirSector)
        LD      (R1H),A
        JP      ReadBlock

FindFile:
        CALL    Get1stDirEntry
        RET     C
FsCompareName:
        LD      HL,FS_ENTRY+OFF_FNAME
        LD      DE,(R0L)
        LD      B,16
FsNameLoop:
        LD      A,(DE)
        CP      (HL)
        JR      NZ,FsTryNextFile
        INC     DE
        INC     HL
        DJNZ    FsNameLoop
        LD      HL,FS_ENTRY
        LD      (R5L),HL
        XOR     A
        RET
FsTryNextFile:
        CALL    GetNextDirEntry
        JR      NC,FsCompareName
        RET

FollowChain:
        LD      HL,(R3L)
        LD      DE,(R1L)
        XOR     A
        LD      (FsChainCount),A
FsChainLoop:
        LD      A,E
        OR      D
        JR      Z,FsChainDone
        LD      (HL),E
        INC     HL
        LD      (HL),D
        INC     HL
        INC     A
        LD      (FsChainCount),A
        LD      A,(FsChainCount)
        CP      128
        JR      NC,FsChainOverflow
        LD      HL,FS_BLOCK
        LD      (R4L),HL
        LD      A,E
        LD      (R1L),A
        LD      A,D
        LD      (R1H),A
        CALL    ReadBlock
        JR      C,FsChainIo
        LD      A,(FS_BLOCK)
        LD      E,A
        LD      A,(FS_BLOCK+1)
        LD      D,A
        JR      FsChainLoop
FsChainDone:
        XOR     A
        RET
FsChainOverflow:
        LD      A,FS_ERR_EOF
        SCF
        RET
FsChainIo:
        SCF
        RET

ReadFile:
        XOR     A
        LD      (FsReadLimited),A
        JP      FsReadFile

; FsReadFile follows the GEOS two-byte block chain. R2=$FFFF means read
; through the end of the chain; other lengths must be satisfied exactly.
FsReadFile:
        LD      HL,(R7L)
        LD      (FsReadDest),HL
        LD      HL,(R1L)
        LD      (FsReadTS),HL
        LD      HL,(R2L)
        LD      (FsRemaining),HL
        LD      A,H
        CP      0FFH
        JR      NZ,FsReadFinite
        LD      A,L
        CP      0FFH
        JR      NZ,FsReadFinite
        LD      A,1
        LD      (FsReadUnlimited),A
        JR      FsReadStart
FsReadFinite:
        XOR     A
        LD      (FsReadUnlimited),A
        LD      A,H
        OR      L
        JP      Z,FsReadSuccess
FsReadStart:
        LD      A,(FsReadLimited)
        OR      A
        JR      NZ,FsReadLoop
        LD      HL,0
        LD      (FsReadLimit),HL
FsReadLoop:
        LD      HL,(FsReadTS)
        LD      A,H
        OR      L
        JP      Z,FsReadEndChain
        LD      (R1L),HL
        LD      HL,FS_BLOCK
        LD      (R4L),HL
        CALL    ReadBlock
        JP      C,FsReadError
        LD      A,(FsReadUnlimited)
        OR      A
        JR      NZ,FsReadFullBlock
        LD      BC,(FsRemaining)
        LD      A,B
        OR      A
        JR      NZ,FsReadFullBlock
        LD      A,C
        CP      254
        JR      NC,FsReadFullBlock
        LD      B,0
        LD      C,A
        JR      FsReadCopyBlock
FsReadFullBlock:
        LD      BC,254
FsReadCopyBlock:
        LD      (FsCopyCount),BC
        LD      HL,(FsReadDest)
        LD      DE,(FsCopyCount)
        ADD     HL,DE
        JR      C,FsReadRange
        LD      A,(FsReadLimited)
        OR      A
        JR      Z,FsReadCopy
        LD      DE,(FsReadLimit)
        OR      A
        SBC     HL,DE
        JR      C,FsReadCopy
        JR      Z,FsReadCopy
        JR      FsReadRange
FsReadCopy:
        LD      HL,FS_BLOCK+2
        LD      DE,(FsReadDest)
        LD      BC,(FsCopyCount)
        LDIR
        LD      (FsReadDest),DE
        LD      A,(FsReadUnlimited)
        OR      A
        JR      NZ,FsReadNext
        LD      HL,(FsRemaining)
        LD      DE,(FsCopyCount)
        OR      A
        SBC     HL,DE
        LD      (FsRemaining),HL
        JP      Z,FsReadSuccess
FsReadNext:
        LD      HL,(FS_BLOCK)
        LD      (FsReadTS),HL
        LD      A,H
        OR      L
        JP      NZ,FsReadLoop
        LD      A,(FsReadUnlimited)
        OR      A
        JR      NZ,FsReadSuccess
        LD      A,FS_ERR_EOF
        JR      FsReadError
FsReadEndChain:
        LD      A,(FsReadUnlimited)
        OR      A
        JR      NZ,FsReadSuccess
        LD      HL,(FsRemaining)
        LD      A,H
        OR      L
        JR      Z,FsReadSuccess
        LD      A,FS_ERR_EOF
        JR      FsReadError
FsReadRange:
        LD      A,FS_ERR_RANGE
FsReadError:
        LD      (GEOS_ERROR_CODE),A
        SCF
        RET
FsReadSuccess:
        XOR     A
        RET

; GetFile: R6 points to a 16-byte padded GEOS filename. Finds the entry,
; reads its header, and loads the first sequential/VLIR record.
GetFile:
        LD      HL,(R6L)
        LD      (R0L),HL
        CALL    FindFile
        RET     C
        LD      HL,FS_ENTRY
        LD      (R9L),HL
        JP      LdFile

; LdFile: R9 points to a 32-byte directory entry (zero selects FS_ENTRY).
; R7 optionally overrides the file-header load address. FILE_HEADER and
; FS_ENTRY retain the loaded header and directory entry on return.
LdFile:
        LD      HL,(R9L)
        LD      A,H
        OR      L
        JR      NZ,FsLoadCopyEntry
        LD      HL,FS_ENTRY
        JR      FsLoadEntryReady
FsLoadCopyEntry:
        LD      DE,FS_ENTRY
        LD      BC,FS_ENTRY_SIZE
        LDIR
        LD      HL,FS_ENTRY
FsLoadEntryReady:
        LD      (R9L),HL
        LD      (R5L),HL

        LD      A,(FS_ENTRY+OFF_GHDR_PTR)
        LD      (R1L),A
        LD      A,(FS_ENTRY+OFF_GHDR_PTR+1)
        LD      (R1H),A
        LD      HL,FS_HEADER
        LD      (R4L),HL
        CALL    ReadBlock
        RET     C

        LD      A,(FS_HEADER+OFF_GHSTR_TYPE)
        CP      FS_STRUCT_SEQ
        JR      Z,FsLoadSequential
        CP      FS_STRUCT_VLIR
        JP      NZ,FsLoadBadFormat
        XOR     A
        LD      (R8L),A
        CALL    ReadRecord
        RET
FsLoadSequential:
        LD      A,(FS_ENTRY+OFF_DE_TR_SC)
        LD      (FsReadTS),A
        LD      A,(FS_ENTRY+OFF_DE_TR_SC+1)
        LD      (FsReadTS+1),A
FsLoadTarget:
        LD      HL,(R7L)
        LD      A,H
        OR      L
        JR      NZ,FsLoadCheckTarget
        LD      HL,(FS_HEADER+OFF_GHST_ADDR)
        LD      (R7L),HL
FsLoadCheckTarget:
        LD      HL,(R7L)
        LD      DE,APP_AREA_BASE
        OR      A
        SBC     HL,DE
        JR      C,FsLoadBadRange
        LD      HL,(R7L)
        LD      DE,APP_AREA_END+1
        OR      A
        SBC     HL,DE
        JR      NC,FsLoadBadRange
        LD      HL,APP_AREA_END+1
        LD      (FsReadLimit),HL
        LD      A,1
        LD      (FsReadLimited),A
        LD      HL,0FFFFH
        LD      (R2L),HL
        LD      HL,(FsReadTS)
        LD      (R1L),HL
        JP      FsReadFile

; ReadRecord: load a VLIR record selected by R8L.  FS_ENTRY and FILE_HEADER
; must describe the open VLIR file (GetFile/LdFile establish both).  R7
; optionally supplies the destination; zero uses the file-header start.
ReadRecord:
        LD      A,(FS_HEADER+OFF_GHSTR_TYPE)
        CP      FS_STRUCT_VLIR
        JR      NZ,FsLoadBadFormat
        LD      A,(R8L)
        CP      127
        JR      NC,FsLoadRecordRange
        LD      A,(FS_ENTRY+OFF_DE_TR_SC)
        LD      (R1L),A
        LD      A,(FS_ENTRY+OFF_DE_TR_SC+1)
        LD      (R1H),A
        LD      HL,FS_BLOCK
        LD      (R4L),HL
        CALL    ReadBlock
        RET     C
        LD      A,(R8L)
        ADD     A,A
        LD      E,A
        LD      D,0
        LD      HL,FS_BLOCK+2
        ADD     HL,DE
        LD      A,(HL)
        LD      (FsReadTS),A
        INC     HL
        LD      A,(HL)
        LD      (FsReadTS+1),A
        LD      A,(FsReadTS)
        LD      B,A
        LD      A,(FsReadTS+1)
        OR      B
        JR      Z,FsLoadNoRecord
        JP      FsLoadTarget

FsLoadNoRecord:
        LD      A,FS_ERR_OUT_RECORDS
        JR      FsLoadError
FsLoadRecordRange:
        LD      A,FS_ERR_INV_RECORD
        JR      FsLoadError
FsLoadBadFormat:
        LD      A,FS_ERR_FORMAT
        JR      FsLoadError
FsLoadBadRange:
        LD      A,FS_ERR_RANGE
FsLoadError:
        LD      (GEOS_ERROR_CODE),A
        SCF
        RET

        IFDEF GEOS_FILE_SELFTEST
; Test fixture is installed by tools/run_file_selftest.py.
FsLoadSelfTest:
        LD      A,0FFH
        LD      (GEOS_FILETEST),A
        LD      HL,FsTestSeqName
        LD      (R6L),HL
        LD      HL,0
        LD      (R7L),HL
        CALL    GetFile
        JP      C,FsTestSeqError
        LD      HL,0400H
        LD      A,(HL)
        CP      025H
        JP      NZ,FsTestDataError
        INC     HL
        LD      A,(HL)
        CP      028H
        JP      NZ,FsTestDataError
        LD      HL,04FEH
        LD      A,(HL)
        CP      01FH
        JP      NZ,FsTestDataError
        INC     HL
        LD      A,(HL)
        CP      022H
        JP      NZ,FsTestDataError
        LD      HL,052BH
        LD      A,(HL)
        CP      0A6H
        JP      NZ,FsTestDataError

        LD      HL,FsTestVlirName
        LD      (R0L),HL
        CALL    FindFile
        JP      C,FsTestFindError
        LD      HL,FS_ENTRY
        LD      (R9L),HL
        LD      HL,0700H
        LD      (R7L),HL
        CALL    LdFile
        JP      C,FsTestLoadError
        LD      HL,0700H
        LD      A,(HL)
        CP      0B0H
        JP      NZ,FsTestDataError
        INC     HL
        LD      A,(HL)
        CP      0B7H
        JP      NZ,FsTestDataError
        LD      HL,07FDH
        LD      A,(HL)
        CP      09BH
        JP      NZ,FsTestDataError
        LD      A,1
        LD      (R8L),A
        LD      HL,0800H
        LD      (R7L),HL
        CALL    ReadRecord
        JP      C,FsTestLoadError
        LD      HL,0800H
        LD      A,(HL)
        CP      03CH
        JP      NZ,FsTestDataError
        INC     HL
        LD      A,(HL)
        CP      043H
        JP      NZ,FsTestDataError
        LD      A,126
        LD      (R8L),A
        CALL    ReadRecord
        JP      NC,FsTestInvalidError
        LD      A,(GEOS_ERROR_CODE)
        CP      FS_ERR_OUT_RECORDS
        JP      NZ,FsTestInvalidError
        LD      A,21
        LD      (FsTestStep),A
        LD      HL,FsTestAppName
        LD      (R0L),HL
        CALL    FindFile
        JP      C,FsTestFindError
        LD      HL,FS_ENTRY
        LD      (R9L),HL
        LD      HL,01234H
        LD      (MOUSEVECTOR),HL
        LD      A,50
        LD      (leftMargin),A
        CALL    LdApplic
        JP      C,FsTestLaunchError
        LD      A,(GEOS_LAUNCHTEST)
        CP      0A1H
        JP      NZ,FsTestLaunchError
        LD      A,(GEOS_LAUNCH_TYPE)
        CP      LAUNCH_APPLICATION
        JP      NZ,FsTestLaunchError
        LD      HL,(MOUSEVECTOR)
        LD      A,H
        OR      L
        JP      NZ,FsTestLaunchError
        LD      A,(leftMargin)
        OR      A
        JP      NZ,FsTestLaunchError
        LD      HL,(GEOS_LAUNCH_ENTRY)
        LD      DE,0C00H
        OR      A
        SBC     HL,DE
        JP      NZ,FsTestLaunchError

        LD      HL,FsTestDeskName
        LD      A,7
        LD      (FsTestStep),A
        LD      (R0L),HL
        CALL    FindFile
        JP      C,FsTestFindError
        LD      HL,FS_ENTRY
        LD      (R9L),HL
        LD      A,1
        LD      (GEOS_DA_ACTIVE),A
        CALL    LdDeskAcc
        JP      NC,FsTestDeskLaunchError
        LD      A,(GEOS_ERROR_CODE)
        CP      FS_ERR_DA_BUSY
        JP      NZ,FsTestDeskLaunchError
        XOR     A
        LD      (GEOS_DA_ACTIVE),A
        LD      (FsTestSavedSP),SP
        LD      SP,05080H
        CALL    LdDeskAcc
        LD      SP,(FsTestSavedSP)
        JP      NC,FsTestDeskLaunchError
        CP      FS_ERR_DA_STACK
        JP      NZ,FsTestDeskLaunchError

        ; A 22-page allocation leaves too little room for the snapshot.
        LD      B,22
        CALL    AllocRAM
        JP      C,FsTestDeskLaunchError
        CALL    LdDeskAcc
        JP      NC,FsTestDeskLaunchError
        CP      RAM_ERR_NOSPACE
        JP      NZ,FsTestDeskLaunchError
        LD      HL,0
        LD      (R1L),HL
        LD      B,22
        CALL    FreeRAM
        JP      C,FsTestDeskLaunchError

        ; Reserve three pages so the snapshot starts at a nonzero bank offset.
        LD      A,10
        LD      (FsTestStep),A
        LD      B,3
        CALL    AllocRAM
        JP      C,FsTestDeskLaunchError
        LD      HL,FsTestBankPattern
        LD      (R0L),HL
        LD      HL,1
        LD      (R2L),HL
        XOR     A
        LD      (R3L),A
        CALL    StashRAM
        JP      C,FsTestDeskLaunchError
        LD      HL,FsTestDaCaller
        LD      DE,0D80H
        LD      BC,FsTestDaCallerEnd-FsTestDaCaller
        LDIR
        LD      A,061H
        LD      (05FFFH),A
        LD      A,062H
        LD      (GFX_BACK),A
        LD      A,063H
        LD      (GFX_BACK+GFX_BUFFER_SIZE-1),A
        LD      A,064H
        LD      (GFX_SHADOW),A
        LD      A,065H
        LD      (GFX_SHADOW+GFX_BUFFER_SIZE-1),A
        LD      A,066H
        LD      (SpriteData),A
        XOR     A
        OUT     (PORT_GFX_X),A
        OUT     (PORT_GFX_Y),A
        LD      A,03AH
        OUT     (PORT_GFX_DATA),A
        LD      A,79
        OUT     (PORT_GFX_X),A
        LD      A,239
        OUT     (PORT_GFX_Y),A
        LD      A,03BH
        OUT     (PORT_GFX_DATA),A
        LD      A,37
        OUT     (PORT_GFX_X),A
        LD      A,119
        OUT     (PORT_GFX_Y),A
        LD      A,069H
        OUT     (PORT_GFX_DATA),A
        LD      HL,320
        LD      (MsPX),HL
        LD      A,120
        LD      (MsPY),A
        CALL    MouseShow
        LD      A,(MsSave)
        LD      (FsTestMsSaved),A
        LD      A,40
        OUT     (PORT_GFX_X),A
        LD      A,120
        OUT     (PORT_GFX_Y),A
        IN      A,(PORT_GFX_DATA)
        LD      (FsTestCursorPixel),A
        LD      HL,01234H
        LD      (MOUSEVECTOR),HL
        CALL    FsTestCaptureProbes

        ; Fail after one data block has overwritten the caller's code.
        LD      A,17
        LD      (FsTestStep),A
        LD      (FS_ENTRY+OFF_DE_TR_SC+1),A
        CALL    0D80H
        JP      NC,FsTestDeskLaunchError
        CP      DERR_INV_TRACK
        JP      NZ,FsTestDeskLaunchError
        LD      A,(GEOS_ERROR_CODE)
        CP      DERR_INV_TRACK
        JP      NZ,FsTestDeskLaunchError
        CALL    FsTestDaCheck
        JP      C,FsTestDeskLaunchError
        LD      A,14
        LD      (FsTestStep),A
        LD      (FS_ENTRY+OFF_DE_TR_SC+1),A
        LD      A,15
        LD      (FS_ENTRY+OFF_GHDR_PTR+1),A
        CALL    0D80H
        JP      NC,FsTestDeskLaunchError
        CP      FS_ERR_RANGE
        JP      NZ,FsTestDeskLaunchError
        CALL    FsTestDaCheck
        JP      C,FsTestDeskLaunchError
        LD      A,13
        LD      (FsTestStep),A
        LD      (FS_ENTRY+OFF_GHDR_PTR+1),A
        CALL    0D80H
        JP      C,FsTestDeskLaunchError
        LD      A,15
        LD      (FsTestStep),A
        CALL    FsTestDaCheck
        JP      C,FsTestDeskLaunchError
        LD      A,16
        LD      (FsTestStep),A
        CALL    MouseHide
        LD      A,40
        OUT     (PORT_GFX_X),A
        LD      A,120
        OUT     (PORT_GFX_Y),A
        IN      A,(PORT_GFX_DATA)
        LD      HL,FsTestMsSaved
        CP      (HL)
        JP      NZ,FsTestDeskLaunchError
        LD      A,17
        LD      (FsTestStep),A
        LD      A,(GEOS_LAUNCHTEST)
        CP      0A2H
        JP      NZ,FsTestDeskLaunchError
        LD      A,(GEOS_LAUNCH_TYPE)
        CP      LAUNCH_APPLICATION
        JP      NZ,FsTestDeskLaunchError
        LD      A,(GEOS_LAUNCH_STATE)
        CP      1
        JP      NZ,FsTestDeskLaunchError
        LD      A,18
        LD      (FsTestStep),A
        LD      A,(GEOS_DA_ACTIVE)
        OR      A
        JP      NZ,FsTestDeskLaunchError
        LD      HL,(MOUSEVECTOR)
        LD      DE,01234H
        OR      A
        SBC     HL,DE
        JP      NZ,FsTestDeskLaunchError
        LD      HL,(GEOS_LAUNCH_ENTRY)
        LD      DE,0C00H
        OR      A
        SBC     HL,DE
        JP      NZ,FsTestDeskLaunchError

        LD      HL,FsTestBankPattern
        LD      (R0L),HL
        LD      HL,0
        LD      (R1L),HL
        LD      HL,1
        LD      (R2L),HL
        XOR     A
        LD      (R3L),A
        CALL    VerifyRAM
        JP      C,FsTestDeskLaunchError
        LD      HL,0
        LD      (R1L),HL
        LD      B,3
        CALL    FreeRAM
        JP      C,FsTestDeskLaunchError
        LD      B,DA_PAGES
        CALL    AllocRAM
        JP      C,FsTestDeskLaunchError
        LD      B,DA_PAGES
        CALL    FreeRAM
        JP      C,FsTestDeskLaunchError

        LD      HL,FsTestAppName
        LD      (R0L),HL
        CALL    FindFile
        JP      C,FsTestFindError
        LD      HL,FS_ENTRY
        LD      (R9L),HL
        CALL    LdDeskAcc
        JP      NC,FsTestInvalidLaunchError
        LD      A,(GEOS_ERROR_CODE)
        CP      FS_ERR_BAD_TYPE
        JP      NZ,FsTestInvalidLaunchError
        LD      A,22
        LD      (FsTestStep),A
        CALL    EnterDesktop
        JP      C,FsTestInvalidLaunchError
        LD      A,(GEOS_DESKTOP_ACTIVE)
        CP      1
        JP      NZ,FsTestInvalidLaunchError
        LD      A,(GEOS_LAUNCH_TYPE)
        OR      A
        JP      NZ,FsTestInvalidLaunchError
        LD      HL,(GEOS_LAUNCH_ENTRY)
        LD      DE,DesktopEntry
        OR      A
        SBC     HL,DE
        JP      NZ,FsTestInvalidLaunchError
        LD      A,23
        LD      (FsTestStep),A
        XOR     A
        LD      (GEOS_DESKTOP_ENTRY),A
        LD      (GEOS_DESKTOP_ENTRY+1),A
        CALL    EnterDesktop
        JP      NC,FsTestInvalidLaunchError
        LD      A,(GEOS_ERROR_CODE)
        CP      FS_ERR_NO_DESKTOP
        JP      NZ,FsTestInvalidLaunchError
        LD      A,24
        LD      (FsTestStep),A
        LD      HL,DesktopEntry
        LD      (GEOS_DESKTOP_ENTRY),HL
        XOR     A
        LD      (GEOS_FILETEST),A
        RET
FsTestSeqError:
        LD      A,1
        JR      FsTestDone
FsTestDataError:
        LD      A,2
        JR      FsTestDone
FsTestFindError:
        LD      A,3
        JR      FsTestDone
FsTestLoadError:
        LD      A,4
        JR      FsTestDone
FsTestInvalidError:
        LD      A,5
        JR      FsTestDone
FsTestLaunchError:
        LD      A,6
        JR      FsTestDone
FsTestDeskLaunchError:
        LD      A,(FsTestStep)
        JR      FsTestDone
FsTestInvalidLaunchError:
        LD      A,(FsTestStep)
FsTestDone:
        LD      (GEOS_FILETEST),A
        RET
FsTestDaCheck:
        LD      A,1
        LD      (FsTestCheck),A
        LD      HL,FsTestDaCaller
        LD      DE,0D80H
        LD      B,FsTestDaCallerEnd-FsTestDaCaller
FsTestDaCodeLoop:
        LD      A,(DE)
        CP      (HL)
        JP      NZ,FsTestDaBad
        INC     HL
        INC     DE
        DJNZ    FsTestDaCodeLoop
        LD      A,(0400H)
        CP      025H
        JP      NZ,FsTestDaBad
        LD      A,2
        LD      (FsTestCheck),A
        LD      A,(05FFFH)
        CP      061H
        JP      NZ,FsTestDaBad
        LD      A,(GFX_BACK)
        CP      062H
        JP      NZ,FsTestDaBad
        LD      A,3
        LD      (FsTestCheck),A
        LD      A,(GFX_BACK+GFX_BUFFER_SIZE-1)
        CP      063H
        JP      NZ,FsTestDaBad
        LD      A,(GFX_SHADOW)
        CP      064H
        JP      NZ,FsTestDaBad
        LD      A,4
        LD      (FsTestCheck),A
        LD      A,(GFX_SHADOW+GFX_BUFFER_SIZE-1)
        CP      065H
        JP      NZ,FsTestDaBad
        LD      A,(SpriteData)
        CP      066H
        JP      NZ,FsTestDaBad
        LD      A,5
        LD      (FsTestCheck),A
        LD      A,(MsSave)
        LD      HL,FsTestMsSaved
        CP      (HL)
        JP      NZ,FsTestDaBad
        LD      A,(MsShown)
        CP      1
        JP      NZ,FsTestDaBad
        LD      A,6
        LD      (FsTestCheck),A
        LD      A,37
        OUT     (PORT_GFX_X),A
        LD      A,119
        OUT     (PORT_GFX_Y),A
        IN      A,(PORT_GFX_DATA)
        CP      069H
        JP      NZ,FsTestDaBad
        LD      A,7
        LD      (FsTestCheck),A
        LD      A,40
        OUT     (PORT_GFX_X),A
        LD      A,120
        OUT     (PORT_GFX_Y),A
        IN      A,(PORT_GFX_DATA)
        LD      HL,FsTestCursorPixel
        CP      (HL)
        JP      NZ,FsTestDaBad
        XOR     A
        OUT     (PORT_GFX_X),A
        OUT     (PORT_GFX_Y),A
        IN      A,(PORT_GFX_DATA)
        CP      03AH
        JP      NZ,FsTestDaBad
        LD      A,79
        OUT     (PORT_GFX_X),A
        LD      A,239
        OUT     (PORT_GFX_Y),A
        IN      A,(PORT_GFX_DATA)
        CP      03BH
        JP      NZ,FsTestDaBad
        LD      A,8
        LD      (FsTestCheck),A
        CALL    FsTestCompareProbes
        RET     C
        LD      A,9
        LD      (FsTestCheck),A
        LD      A,(DiskFdcCyl)
        CP      0FFH
        JP      NZ,FsTestDaBad
        LD      A,(DiskSpun)
        OR      A
        JP      NZ,FsTestDaBad
        XOR     A
        RET
FsTestDaBad:
        LD      A,(FsTestCheck)
        LD      (GEOS_ERROR_CODE),A
        SCF
        RET
FsTestCaptureProbes:
        LD      HL,FsTestProbeList
        LD      IX,FsTestProbeExpected
        LD      B,FsTestProbeCount
FsTestCaptureProbeLoop:
        PUSH    BC
        LD      E,(HL)
        INC     HL
        LD      D,(HL)
        INC     HL
        LD      A,(DE)
        LD      (IX+0),A
        INC     IX
        POP     BC
        DJNZ    FsTestCaptureProbeLoop
        RET
FsTestCompareProbes:
        LD      HL,FsTestProbeList
        LD      IX,FsTestProbeExpected
        LD      B,FsTestProbeCount
FsTestCompareProbeLoop:
        PUSH    BC
        LD      E,(HL)
        INC     HL
        LD      D,(HL)
        INC     HL
        LD      A,(DE)
        CP      (IX+0)
        JP      NZ,FsTestCompareProbeBad
        INC     IX
        POP     BC
        DJNZ    FsTestCompareProbeLoop
        OR      A
        RET
FsTestCompareProbeBad:
        POP     BC
        JP      FsTestDaBad
FsTestDaCaller:
        CALL    LdDeskAcc
        RET
FsTestDaCallerEnd:
FsTestBankPattern:
        DB      05AH
FsTestSavedSP:
        DW      0
FsTestMsSaved:
        DB      0
FsTestCursorPixel:
        DB      0
FsTestStep:
        DB      7
FsTestCheck:
        DB      0
FsTestProbeCount EQU 31
FsTestProbeList:
        DW      KbdQueHead,KbdQueue,KbdCaps,KbdRepKey
        DW      MsOwner,MsAccDX,MouseBtnState,MsPress,MsPX,MsPY
        DW      MsShown,MsSave
        DW      baselineOffset,currentMode,leftMargin,rightMargin,StringFaultVec
        DW      DISK_HDR,DISK_BAM1,DISK_BAM2,DiskOp
        DW      FS_BLOCK,FS_HEADER,FS_ENTRY,FS_CHAIN,FsScanTrack,FsDirSector
        DW      FsRemaining,FsReadDest,FsReadUnlimited,SpriteData
FsTestProbeExpected:
        DS      FsTestProbeCount
FsTestSeqName:
        DB      "SEQTEST         "
FsTestVlirName:
        DB      "VLIRTEST        "
FsTestAppName:
        DB      "APPTEST         "
FsTestDeskName:
        DB      "DACTEST         "
        ENDIF

FsFileIo:
        SCF
        RET

WriteFile:
        LD      HL,(R7L)
        LD      DE,(R1L)
        LD      BC,(R2L)
FsWriteBlock:
        LD      A,E
        OR      D
        JR      Z,FsWriteDone
        LD      (R1L),DE
        LD      IX,FS_BLOCK
        LD      (R4L),IX
        CALL    ReadBlock
        JR      C,FsFileIo
        LD      DE,FS_BLOCK+2
        LD      BC,(R2L)
        LD      A,B
        OR      A
        JR      NZ,FsWriteCopyFull
        LD      A,C
        CP      254
        JR      C,FsWriteCopyPartial
FsWriteCopyFull:
        LD      BC,254
        JR      FsWriteCopy
FsWriteCopyPartial:
        LD      B,0
        LD      C,A
FsWriteCopy:
        LDIR
        LD      (R2L),BC
        LD      DE,(R1L)
        LD      (R4L),IX
        CALL    WriteBlock
        JR      C,FsFileIo
        LD      A,(FS_BLOCK)
        LD      E,A
        LD      A,(FS_BLOCK+1)
        LD      D,A
        JR      FsWriteBlock
FsWriteDone:
        XOR     A
        RET

DeleteFile:
        LD      HL,(R5L)
        LD      DE,OFF_GFILE_TYPE
        ADD     HL,DE
        LD      A,(HL)
        CP      FILETYPE_DESKTOP_SYSTEM
        JR      NZ,FsDeleteAllowed
        LD      A,FS_ERR_BAD_TYPE
        LD      (GEOS_ERROR_CODE),A
        SCF
        RET
FsDeleteAllowed:
        LD      HL,(R5L)
        LD      DE,OFF_GHDR_PTR
        ADD     HL,DE
        LD      A,(HL)
        LD      E,A
        INC     HL
        LD      A,(HL)
        LD      D,A
        CALL    FsFreeChainDE
        LD      HL,(R5L)
        LD      DE,OFF_DE_TR_SC
        ADD     HL,DE
        LD      A,(HL)
        LD      E,A
        INC     HL
        LD      A,(HL)
        LD      D,A
        CALL    FsFreeChainDE
        LD      HL,(R5L)
        XOR     A
        LD      (HL),A
        CALL    FsStoreCurrentDir
        RET

FsStoreCurrentDir:
        LD      A,(FsDirIndex)
        LD      L,A
        LD      H,0
        ADD     HL,HL
        ADD     HL,HL
        ADD     HL,HL
        ADD     HL,HL
        ADD     HL,HL
        LD      DE,FS_BLOCK+2
        ADD     HL,DE
        LD      DE,FS_ENTRY
        LD      BC,FS_ENTRY_SIZE
        LDIR
        LD      HL,FS_BLOCK
        LD      (R4L),HL
        LD      A,(FsDirTrack)
        LD      (R1L),A
        LD      A,(FsDirSector)
        LD      (R1H),A
        JP      WriteBlock

FsFreeChainDE:
        LD      A,E
        OR      D
        RET     Z
        LD      (R1L),DE
        LD      HL,FS_BLOCK
        LD      (R4L),HL
        CALL    ReadBlock
        RET     C
        PUSH    DE
        CALL    FreeBlock
        POP     DE
        LD      A,(FS_BLOCK)
        LD      E,A
        LD      A,(FS_BLOCK+1)
        LD      D,A
        JR      FsFreeChainDE

FsSnapshotStart  EQU GEOS_FS_STATE
FsScanTrack      EQU GEOS_FS_STATE
FsScanSector     EQU FsScanTrack+1
FsDirTrack       EQU FsScanTrack+2
FsDirSector      EQU FsScanTrack+3
FsDirIndex       EQU FsScanTrack+4
FsChainCount     EQU FsScanTrack+5
FsRemaining      EQU FsScanTrack+6
FsReadTS         EQU FsScanTrack+8
FsReadDest       EQU FsScanTrack+10
FsReadLimit      EQU FsScanTrack+12
FsCopyCount      EQU FsScanTrack+14
FsReadUnlimited  EQU FsScanTrack+16
FsReadLimited    EQU FsScanTrack+17
FsDirCheckpoint  EQU FsScanTrack+18
FsDirPower       EQU FsScanTrack+20
FsDirDistance    EQU FsScanTrack+22
FsSnapshotEnd    EQU FsScanTrack+24
        IF FsSnapshotEnd > KEYDATA
        ERROR   filesystem state overlaps keyboard data
        ENDIF
