; Built-in desktop entry point.
;
; Production entry never returns: the desktop owns the GEOS main loop.
; DESKTOP_SELFTEST turns the transfer into a returning initialization check.

DesktopEntry:
        XOR     A
        LD      (GEOS_LAUNCH_STATE),A
        LD      (GEOS_LAUNCH_TYPE),A
        LD      (GEOS_ERROR_CODE),A
        LD      A,1
        LD      (GEOS_DESKTOP_ACTIVE),A
        IFDEF DESKTOP_SELFTEST
        RET
        ELSE
        JP      MainLoop
        ENDIF
