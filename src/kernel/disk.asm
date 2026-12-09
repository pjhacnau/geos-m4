; GEOS disk services for the Model 4 floppy controller.
;
; One GEOS block (track T 1..N, sector S 0..35) is one 256-byte LS-DOS
; sector on physical cylinder T-1: S < 18 is side 0 with sector ID S, and
; S >= 18 is side 1 with sector ID S-18 (generated-specs/geos-disk-setup.md).
; Transfers are polled with interrupts disabled; no LS-DOS code is used.
;
; Calling convention (Z80 translation of the 6502 diskdrv interface):
;   in : R1L = track, R1H = sector, R4 = 256-byte buffer
;   out: A = GEOS error code (0 = none), carry set on error
;   clobbers AF, BC, DE, HL; IX/IY preserved.

FDC_CMD_RESTORE   EQU 00BH
FDC_CMD_SEEK      EQU 01BH
FDC_CMD_READ      EQU 080H
FDC_CMD_WRITE     EQU 0A0H
FDC_SELECT_DRIVE0 EQU 081H     ; DDEN + drive 0
FDC_SELECT_SIDE1  EQU 010H

DERR_NO_BLOCKS    EQU 001H
DERR_INV_TRACK    EQU 002H
DERR_BAD_BAM      EQU 006H
DERR_DEV_NOTFOUND EQU 00DH
DERR_INCOMPATIBLE EQU 00EH
DERR_HDR_NOT_THERE EQU 020H
DERR_NO_SYNC      EQU 021H
DERR_CHKSUM       EQU 023H
DERR_WR_VER       EQU 025H
DERR_WR_PROTECT   EQU 026H

DISK_RETRIES      EQU 3
DISK_SECTORS      EQU 36
DISK_DIR_TRACK    EQU 2
DISK_HDR_SECTOR   EQU 0
DISK_BAM1_SECTOR  EQU 1
DISK_BAM2_SECTOR  EQU 2

HDR_OFF_TRACKS    EQU 004H
HDR_OFF_SECTORS   EQU 005H
HDR_OFF_DIRTRK    EQU 006H
HDR_OFF_SIGNATURE EQU 0ADH

; ReadBlock: read block (R1L, R1H) into the buffer at R4.
ReadBlock:
        LD      A,0
        JR      BlockIO

; WriteBlock: write the buffer at R4 to block (R1L, R1H).
WriteBlock:
        LD      A,1

BlockIO:
        LD      (DiskOp),A
        LD      A,I
        PUSH    AF              ; P/V = previous interrupt-enable state
        DI
        CALL    BlockIOBody
        LD      B,A             ; keep result across the EI decision
        POP     AF
        JP      PO,BlockIODone
        EI
BlockIODone:
        LD      A,B
        OR      A
        RET     Z
        SCF
        RET

BlockIOBody:
        LD      A,(R1L)
        OR      A
        JR      Z,BadTrack
        DEC     A               ; physical cylinder
        LD      B,A
        LD      A,(DiskTracks)
        DEC     A
        CP      B
        JR      C,BadTrack
        LD      A,B
        LD      (DiskCyl),A
        LD      A,(R1H)
        CP      DISK_SECTORS
        JR      NC,BadTrack
        LD      B,FDC_SELECT_DRIVE0
        CP      18
        JR      C,SetSide
        SUB     18
        LD      B,FDC_SELECT_DRIVE0 | FDC_SELECT_SIDE1
SetSide:
        LD      (DiskSectorId),A
        LD      A,B
        LD      (DiskSelect),A
        LD      A,DISK_RETRIES
        LD      (DiskTriesLeft),A
TryTransfer:
        CALL    DiskTransfer
        RET     Z
        LD      B,A
        LD      A,(DiskTriesLeft)
        DEC     A
        LD      (DiskTriesLeft),A
        LD      A,B
        RET     Z               ; out of retries: return the last error
        LD      A,0FFH
        LD      (DiskFdcCyl),A  ; force a restore before the retry
        JR      TryTransfer
BadTrack:
        LD      A,DERR_INV_TRACK
        OR      A
        RET

; DiskTransfer: one attempt. Returns A = error code, Z set when A = 0.
DiskTransfer:
        LD      A,(DiskSelect)
        OUT     (PORT_FDC_SELECT),A
        LD      A,(DiskSpun)
        OR      A
        CALL    Z,DiskSpinUp
        LD      A,(DiskFdcCyl)
        INC     A
        JR      NZ,DiskKnownCyl
        LD      A,FDC_CMD_RESTORE
        OUT     (PORT_FDC_COMMAND),A
        CALL    FdcWaitIdle
        JR      C,DiskNotReady
        XOR     A
        LD      (DiskFdcCyl),A
DiskKnownCyl:
        LD      A,(DiskCyl)
        LD      B,A
        LD      A,(DiskFdcCyl)
        CP      B
        JR      Z,DiskAtCyl
        LD      A,B
        OUT     (PORT_FDC_DATA),A
        LD      A,FDC_CMD_SEEK
        OUT     (PORT_FDC_COMMAND),A
        CALL    FdcWaitIdle
        JR      C,DiskNotReady
        LD      A,(DiskCyl)
        LD      (DiskFdcCyl),A
DiskAtCyl:
        LD      A,(DiskSectorId)
        OUT     (PORT_FDC_SECTOR),A
        LD      HL,(R4L)
        LD      BC,00000H | PORT_FDC_DATA
        LD      A,(DiskOp)
        OR      A
        JR      NZ,DiskWrite

        LD      A,FDC_CMD_READ
        OUT     (PORT_FDC_COMMAND),A
ReadWait:
        LD      DE,0FFFFH
ReadPoll:
        IN      A,(PORT_FDC_COMMAND)
        BIT     1,A
        JR      NZ,ReadByte
        RRCA
        JR      NC,ReadDone     ; controller idle
        DEC     DE
        LD      A,D
        OR      E
        JR      NZ,ReadPoll
        JR      DiskTimeout
ReadByte:
        INI
        JR      NZ,ReadWait
        JR      ReadDone
ReadDone:
        CALL    FdcWaitIdle
        JR      C,DiskTimeout
        IN      A,(PORT_FDC_COMMAND)
        AND     09CH            ; not ready, not found, CRC, lost data
        JR      FdcStatusToError

DiskWrite:
        LD      A,FDC_CMD_WRITE
        OUT     (PORT_FDC_COMMAND),A
WriteWait:
        LD      DE,0FFFFH
WritePoll:
        IN      A,(PORT_FDC_COMMAND)
        BIT     1,A
        JR      NZ,WriteByte
        RRCA
        JR      NC,WriteDone
        DEC     DE
        LD      A,D
        OR      E
        JR      NZ,WritePoll
        JR      DiskTimeout
WriteByte:
        OUTI
        JR      NZ,WriteWait
WriteDone:
        CALL    FdcWaitIdle
        JR      C,DiskTimeout
        IN      A,(PORT_FDC_COMMAND)
        AND     0FCH            ; also write protect and write fault
        JR      FdcStatusToError

DiskNotReady:
        LD      A,DERR_DEV_NOTFOUND
        OR      A
        RET
DiskTimeout:
        LD      A,DERR_NO_SYNC
        OR      A
        RET

; Map FDC status bits (already masked) to a GEOS disk error; Z when none.
FdcStatusToError:
        RET     Z
        BIT     7,A
        JR      NZ,StatusNotReady
        BIT     6,A
        JR      Z,NotProtected
        LD      A,DERR_WR_PROTECT
        RET
NotProtected:
        BIT     5,A
        JR      Z,NotFault
        LD      A,DERR_WR_VER
        RET
NotFault:
        BIT     4,A
        JR      Z,NotMissing
        LD      A,DERR_HDR_NOT_THERE
        RET
NotMissing:
        LD      A,DERR_CHKSUM
        OR      A
        RET
StatusNotReady:
        LD      A,DERR_DEV_NOTFOUND
        RET

; Wait for the controller to leave BUSY. Carry set on timeout.
FdcWaitIdle:
        LD      DE,0FFFFH
FdcIdleLoop:
        IN      A,(PORT_FDC_COMMAND)
        RRCA
        RET     NC
        DEC     DE
        LD      A,D
        OR      E
        JR      NZ,FdcIdleLoop
        SCF
        RET

; First access after boot: give the drive motor time to reach speed.
DiskSpinUp:
        LD      A,01H
        LD      (DiskSpun),A
        LD      B,2
SpinOuter:
        LD      DE,0
SpinInner:
        DEC     DE
        LD      A,D
        OR      E
        JR      NZ,SpinInner
        DJNZ    SpinOuter
        RET

; GetDirHead: read the directory header and both BAM blocks.
GetDirHead:
        LD      HL,DISK_HDR
        LD      A,DISK_HDR_SECTOR
        CALL    DirBlockRead
        RET     C
        LD      HL,DISK_BAM1
        LD      A,DISK_BAM1_SECTOR
        CALL    DirBlockRead
        RET     C
        LD      HL,DISK_BAM2
        LD      A,DISK_BAM2_SECTOR
        JR      DirBlockRead

; PutDirHead: write the directory header and both BAM blocks.
PutDirHead:
        LD      HL,DISK_HDR
        LD      A,DISK_HDR_SECTOR
        CALL    DirBlockWrite
        RET     C
        LD      HL,DISK_BAM1
        LD      A,DISK_BAM1_SECTOR
        CALL    DirBlockWrite
        RET     C
        LD      HL,DISK_BAM2
        LD      A,DISK_BAM2_SECTOR
        JR      DirBlockWrite

DirBlockRead:
        CALL    SetDirBlock
        JP      ReadBlock
DirBlockWrite:
        CALL    SetDirBlock
        JP      WriteBlock
SetDirBlock:
        LD      (R4L),HL
        LD      (R1H),A
        LD      A,DISK_DIR_TRACK
        LD      (R1L),A
        RET

; ChkDkGEOS: validate the cached header. A = 0 for a GEOS disk.
ChkDkGEOS:
        LD      HL,DISK_HDR+HDR_OFF_SIGNATURE
        LD      DE,GeosSignature
        LD      B,GeosSignatureEnd-GeosSignature
SigLoop:
        LD      A,(DE)
        CP      (HL)
        JR      NZ,NotGeosDisk
        INC     HL
        INC     DE
        DJNZ    SigLoop
        LD      A,(DISK_HDR+HDR_OFF_DIRTRK)
        CP      DISK_DIR_TRACK
        JR      NZ,NotGeosDisk
        LD      A,(DISK_HDR+HDR_OFF_SECTORS)
        CP      DISK_SECTORS
        JR      NZ,NotGeosDisk
        LD      A,(DISK_HDR+HDR_OFF_TRACKS)
        CP      3
        JR      C,NotGeosDisk
        LD      B,A
        LD      A,(DiskTracks)
        CP      B
        JR      C,NotGeosDisk   ; header claims more tracks than the drive has
        LD      A,B
        LD      (DiskTracks),A
        XOR     A
        RET
NotGeosDisk:
        LD      A,DERR_INCOMPATIBLE
        SCF
        RET

; OpenDisk: load and validate the GEOS volume; records the result.
OpenDisk:
        XOR     A
        LD      (GEOS_DISK_STATE),A
        LD      A,80
        LD      (DiskTracks),A
        CALL    GetDirHead
        JR      C,OpenDone
        CALL    ChkDkGEOS
        JR      C,OpenDone
        LD      A,01H
        LD      (GEOS_DISK_STATE),A
        XOR     A
OpenDone:
        LD      (GEOS_DISK_ERROR),A
        OR      A
        RET     Z
        SCF
        RET

GeosSignature:
        DB      "GEOS format V1.0"
GeosSignatureEnd:

DiskSnapshotStart:
DiskTracks:
        DB      80              ; physical cylinder limit until OpenDisk
DiskFdcCyl:
        DB      0FFH            ; FDC track register unknown
DiskSpun:
        DB      00H
DiskOp:
        DB      00H
DiskCyl:
        DB      00H
DiskSectorId:
        DB      00H
DiskSelect:
        DB      FDC_SELECT_DRIVE0
DiskTriesLeft:
        DB      00H
DiskSnapshotEnd:

        IFDEF DISK_SELFTEST
; Boot-time round trip used by `make selftest`: results go to
; GEOS_SELFTEST (0 = pass, 1 = data mismatch, 2 = bad LS-DOS GAT,
; 3 = I/O error with the GEOS code in GEOS_SELFTEST+1, 4 = status mapping).
DiskSelfTest:
        LD      HL,SELFTEST_OUT
        LD      (R4L),HL
        LD      A,DISK_DIR_TRACK
        LD      (R1L),A
        LD      A,36-1
        LD      (R1H),A         ; a free block on the GEOS directory track
        LD      HL,SELFTEST_IN
        LD      B,0
        LD      A,05AH
FillPattern:
        LD      (HL),A
        INC     HL
        ADD     A,7
        DJNZ    FillPattern
        LD      HL,SELFTEST_IN
        LD      (R4L),HL
        CALL    WriteBlock
        JR      C,SelfIoError
        LD      HL,SELFTEST_OUT
        LD      (R4L),HL
        CALL    ReadBlock
        JR      C,SelfIoError
        LD      HL,SELFTEST_IN
        LD      DE,SELFTEST_OUT
        LD      B,0
ComparePattern:
        LD      A,(DE)
        CP      (HL)
        JR      NZ,SelfMismatch
        INC     HL
        INC     DE
        DJNZ    ComparePattern
        LD      A,1
        LD      (R1L),A
        XOR     A
        LD      (R1H),A
        CALL    ReadBlock
        JR      C,SelfIoError
        LD      A,(SELFTEST_OUT+2) ; boot sector's LS-DOS directory cylinder
        INC     A               ; GEOS tracks are one-based
        LD      (R1L),A
        CALL    ReadBlock
        JR      C,SelfIoError
        LD      A,(SELFTEST_OUT+0CBH)
        CP      063H            ; GAT DOS version
        LD      A,2
        JR      NZ,SelfDone
        LD      HL,StatusTestCases
        LD      B,5
StatusTestLoop:
        LD      A,(HL)
        OR      A
        CALL    FdcStatusToError
        INC     HL
        CP      (HL)
        LD      A,4
        JR      NZ,SelfDone
        INC     HL
        DJNZ    StatusTestLoop
        XOR     A
        JR      SelfDone
SelfMismatch:
        LD      A,1
        JR      SelfDone
SelfIoError:
        LD      (GEOS_SELFTEST+1),A
        LD      A,3
SelfDone:
        LD      (GEOS_SELFTEST),A
        RET
StatusTestCases:
        DB      080H,DERR_DEV_NOTFOUND
        DB      040H,DERR_WR_PROTECT
        DB      020H,DERR_WR_VER
        DB      010H,DERR_HDR_NOT_THERE
        DB      004H,DERR_CHKSUM
        ENDIF
