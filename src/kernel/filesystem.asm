; GEOS filesystem services above the standalone block driver.
;
; The cached BAM uses five bytes per logical track.  A set bit means free,
; matching the image builder.  Directory blocks use the GEOS two-byte next
; block link and eight 32-byte entries.
;
; Service conventions:
;   FindBAMBit: R1L/R1H = track/sector; A=0 free, A=1 used.
;   FreeBlock: R1L/R1H = track/sector; clears the BAM bit.
;   BlkAlloc: R2L = number of blocks (only one is currently supported);
;             returns the allocated block in R1L/R1H.
;   NxtBlkAlloc: continues the scan after R1L/R1H and returns the next block.
;   Get1stDirEntry/GetNextDirEntry: R5 points at FS_ENTRY on success.
;   FindFile: R0 points to a 16-byte padded name; R5 points at the entry.
;   ReadFile/WriteFile: R1 = first block, R7 = buffer, R2 = byte count.
;   FollowChain: R1 = first block, R3 = word array for track/sector pairs.
;   DeleteFile: R5 points at a directory entry.

FS_ERR_BAD_BAM       EQU 6
FS_ERR_FULL_DIR      EQU 4
FS_ERR_FILE_NOT_FOUND EQU 5
FS_ERR_EOF           EQU 11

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
        LD      A,FS_DIR_TRACK
        LD      (FsDirTrack),A
        LD      A,FS_DIR_FIRST
        LD      (FsDirSector),A
        XOR     A
        LD      (FsDirIndex),A
        CALL    FsLoadDir
        JR      C,FsDirFail
        JP      FsFindLiveEntry

GetNextDirEntry:
        LD      A,(FsDirIndex)
        INC     A
        LD      (FsDirIndex),A
        CP      FS_ENTRIES_BLOCK
        JR      C,FsFindLiveEntry
        LD      A,(FS_BLOCK)
        LD      (FsDirTrack),A
        LD      A,(FS_BLOCK+1)
        LD      (FsDirSector),A
        OR      A
        JR      NZ,FsNextDirBlock
        JR      FsDirFail
FsNextDirBlock:
        XOR     A
        LD      (FsDirIndex),A
        CALL    FsLoadDir
        JR      C,FsDirFail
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
        LD      BC,FS_ENTRY_SIZE
        LDIR
        LD      A,(FS_ENTRY)
        OR      A
        JR      Z,FsSkipEntry
        LD      HL,FS_ENTRY
        LD      (R5L),HL
        XOR     A
        RET
FsSkipEntry:
        JP      GetNextDirEntry
FsDirFail:
        LD      A,FS_ERR_FILE_NOT_FOUND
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
        JR      C,FsFileMissing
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
FsFileMissing:
        LD      A,FS_ERR_FILE_NOT_FOUND
        SCF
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
        LD      HL,(R7L)
        LD      DE,(R1L)
        LD      BC,(R2L)
        XOR     A
        LD      (FsRemaining+0),BC
FsReadBlock:
        LD      A,E
        OR      D
        JR      Z,FsReadDone
        LD      (R1L),DE
        LD      IX,FS_BLOCK
        LD      (R4L),IX
        CALL    ReadBlock
        JR      C,FsFileIo
        LD      DE,FS_BLOCK+2
        LD      BC,(FsRemaining)
        LD      A,B
        OR      C
        JR      Z,FsReadDone
        LD      A,B
        OR      A
        JR      NZ,FsReadCopyFull
        LD      A,C
        CP      254
        JR      C,FsReadCopyPartial
FsReadCopyFull:
        LD      BC,254
        JR      FsReadCopy
FsReadCopyPartial:
        LD      B,0
        LD      C,A
FsReadCopy:
        LDIR
        LD      (FsRemaining),BC
        LD      A,(FS_BLOCK)
        LD      E,A
        LD      A,(FS_BLOCK+1)
        LD      D,A
        JR      FsReadBlock
FsReadDone:
        XOR     A
        RET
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

FsScanTrack:  DB 1
FsScanSector: DB 0
FsDirTrack: DB FS_DIR_TRACK
FsDirSector: DB FS_DIR_FIRST
FsDirIndex: DB 0
FsChainCount: DB 0
FsRemaining: DW 0
