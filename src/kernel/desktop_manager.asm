; Resident loader for the paired, fixed-address desktop image.
DesktopManager:
        DI
        LD      SP,GEOS_STACK
        XOR     A
        LD      (GEOS_DESKTOP_ACTIVE),A
        CALL    ClearMouseMode
        CALL    InitMachine
        CALL    OpenDisk
        JR      C,DesktopManagerFailure
        CALL    DesktopReadImage
        JR      C,DesktopManagerFailure
        JP      APP_AREA_BASE

DesktopStartApplication:
        CALL    LdApplic
        LD      (DesktopPendingError),A
        JP      DesktopManager

DesktopManagerFailure:
        LD      (DesktopManagerError),A
        LD      (GEOS_ERROR_CODE),A
        PUSH    AF
        RRCA
        RRCA
        RRCA
        RRCA
        CALL    DesktopHexDigit
        LD      (DesktopRecoveryHex),A
        POP     AF
        CALL    DesktopHexDigit
        LD      (DesktopRecoveryHex+1),A
        CALL    InitGraphics
        CALL    InitMachine
        LD      HL,DesktopRecoveryText
        LD      (R0L),HL
        LD      HL,8
        LD      (R11L),HL
        LD      A,40
        LD      (R1H),A
        CALL    PutString
        LD      HL,DesktopRecoveryKey
        LD      (KEYVECTOR),HL
        LD      A,(DesktopManagerError)
        LD      (GEOS_ERROR_CODE),A
DesktopRecoveryReady:
        EI
        JP      MainLoop

DesktopRecoveryKey:
        LD      A,(KEYDATA)
        AND     0DFH
        CP      'R'
        RET     NZ
        JP      DesktopManager

DesktopHexDigit:
        AND     0FH
        ADD     A,'0'
        CP      '9'+1
        RET     C
        ADD     A,7
        RET

DesktopReadImage:
        LD      HL,FS_BLOCK
        LD      (R4L),HL
        LD      A,FS_DIR_TRACK
        LD      (R1L),A
        LD      A,FS_DIR_FIRST
        LD      (R1H),A
        CALL    ReadBlock
        RET     C
        LD      A,(FS_BLOCK+226)
        OR      A
        JP      Z,DesktopBadImage
        LD      A,(FS_BLOCK+226+OFF_GFILE_TYPE)
        CP      FILETYPE_DESKTOP_SYSTEM
        JP      NZ,DesktopBadImage
        LD      HL,FS_BLOCK+226+OFF_FNAME
        LD      DE,DesktopSystemName
        LD      B,16
DesktopNameCheck:
        LD      A,(DE)
        CP      (HL)
        JP      NZ,DesktopBadImage
        INC     HL
        INC     DE
        DJNZ    DesktopNameCheck
        LD      HL,(FS_BLOCK+226+OFF_DE_TR_SC)
        LD      (DesktopNextBlock),HL
        CALL    DesktopReadBlock
        RET     C
        LD      HL,FS_BLOCK+2
        LD      DE,DesktopMagic
        LD      B,6
DesktopMagicCheck:
        LD      A,(DE)
        CP      (HL)
        JP      NZ,DesktopBadImage
        INC     HL
        INC     DE
        DJNZ    DesktopMagicCheck
        LD      E,(HL)
        INC     HL
        LD      D,(HL)
        INC     HL
        LD      A,D
        OR      E
        JP      Z,DesktopBadImage
        PUSH    HL
        LD      HL,APP_AREA_END+1-APP_AREA_BASE
        OR      A
        SBC     HL,DE
        POP     HL
        JP      C,DesktopBadImage
        LD      (DesktopBytesLeft),DE
        PUSH    HL
        LD      HL,(DesktopBuildLength)
        OR      A
        SBC     HL,DE
        POP     HL
        JP      NZ,DesktopBadImage
        LD      A,(HL)
        INC     HL
        OR      (HL)
        JP      NZ,DesktopBadImage
        INC     HL
        LD      E,(HL)
        INC     HL
        LD      D,(HL)
        INC     HL
        LD      (DesktopExpectedCRC),DE
        PUSH    HL
        LD      HL,(DesktopBuildCRC)
        OR      A
        SBC     HL,DE
        POP     HL
        JP      NZ,DesktopBadImage
        LD      DE,DesktopBuildIdentity
        LD      B,8
DesktopIdentityCheck:
        LD      A,(DE)
        CP      (HL)
        JP      NZ,DesktopBadImage
        INC     HL
        INC     DE
        DJNZ    DesktopIdentityCheck
        LD      DE,APP_AREA_BASE
        LD      (DesktopDestination),DE
        LD      DE,0FFFFH
        LD      (DesktopCRC),DE
        LD      BC,234
        CALL    DesktopCopyBlock
DesktopReadMore:
        LD      HL,(DesktopBytesLeft)
        LD      A,H
        OR      L
        JR      Z,DesktopReadDone
        CALL    DesktopReadBlock
        RET     C
        LD      HL,FS_BLOCK+2
        LD      BC,254
        CALL    DesktopCopyBlock
        JR      DesktopReadMore
DesktopReadDone:
        LD      HL,(DesktopNextBlock)
        LD      A,H
        OR      L
        JR      NZ,DesktopBadImage
        LD      HL,(DesktopCRC)
        LD      DE,(DesktopExpectedCRC)
        OR      A
        SBC     HL,DE
        JR      NZ,DesktopBadImage
        XOR     A
        RET

DesktopReadBlock:
        LD      HL,(DesktopNextBlock)
        LD      A,L
        OR      A
        JR      Z,DesktopBadImage
        LD      (R1L),HL
        LD      HL,FS_BLOCK
        LD      (R4L),HL
        CALL    ReadBlock
        RET     C
        LD      HL,(FS_BLOCK)
        LD      (DesktopNextBlock),HL
        OR      A
        RET

; HL = block payload, BC = available bytes. CRC-16/CCITT-FALSE.
DesktopCopyBlock:
        LD      DE,(DesktopDestination)
DesktopCopyLoop:
        LD      A,(DesktopBytesLeft)
        OR      A
        JR      NZ,DesktopCopyByte
        LD      A,(DesktopBytesLeft+1)
        OR      A
        JR      Z,DesktopCopyDone
DesktopCopyByte:
        LD      A,(HL)
        LD      (DE),A
        INC     HL
        INC     DE
        PUSH    HL
        PUSH    DE
        PUSH    BC
        LD      HL,(DesktopCRC)
        XOR     H
        LD      H,A
        LD      B,8
DesktopCrcBit:
        ADD     HL,HL
        JR      NC,DesktopCrcNext
        LD      A,H
        XOR     010H
        LD      H,A
        LD      A,L
        XOR     021H
        LD      L,A
DesktopCrcNext:
        DJNZ    DesktopCrcBit
        LD      (DesktopCRC),HL
        LD      HL,(DesktopBytesLeft)
        DEC     HL
        LD      (DesktopBytesLeft),HL
        POP     BC
        POP     DE
        POP     HL
        DEC     BC
        LD      A,B
        OR      C
        JR      NZ,DesktopCopyLoop
DesktopCopyDone:
        LD      (DesktopDestination),DE
        RET

DesktopBadImage:
        LD      A,FS_ERR_FORMAT
        SCF
        RET

DesktopSystemName: DB "GEOS DESKTOP    "
DesktopMagic: DB "G4DT",1,0
DesktopRecoveryText: DB "DESKTOP ERROR $"
DesktopRecoveryHex: DB "00 - R TO RETRY",0
DesktopBuildIdentity: DB 0,0,0,0,0,0,0,0
DesktopBuildLength: DW 0
DesktopBuildCRC: DW 0
DesktopManagerSnapshot:
DesktopRestoreSelection: DB 0
DesktopSavedName: DS 16
DesktopPendingError: DB 0
DesktopManagerSnapshotEnd:
DesktopManagerError: DB 0
DesktopNextBlock: DW 0
DesktopBytesLeft: DW 0
DesktopDestination: DW 0
DesktopCRC: DW 0
DesktopExpectedCRC: DW 0
