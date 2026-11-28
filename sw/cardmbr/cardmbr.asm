; The first sector of a card in the shared layout. The Mach86 BIOS boots
; \SYS\DOS\BOOT.IMG instead; this runs only if that is missing or in pieces.
        org     7C00h
        xor     ax, ax
        mov     ds, ax
        mov     si, msg
.next:  lodsb
        test    al, al
        jz      .stop
        mov     ah, 0Eh
        mov     bx, 7
        int     10h
        jmp     .next
.stop:  hlt
        jmp     .stop
msg:    db      "No \SYS\DOS\BOOT.IMG in one piece on this card's first partition.", 13, 10, 0
