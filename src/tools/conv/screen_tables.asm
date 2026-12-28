; vi64 - a vi-style screen editor for the Commodore 64, with SLICE and SPLICE
; Copyright (C) 2026  PRD Labs
; SPDX-License-Identifier: GPL-3.0-or-later
; The PRD Labs name and logo are trademarks, not licensed under the GPL
; (an additional term under its section 7(e)): see TRADEMARKS.md.
;
; The screen dump modules' tables, made by tools/convref.py --asm (do not edit:
; change convref.py and run it again; build.sh checks they agree).
; Numbers are decimal; a 0 means the character is dropped.

;@@ reader
; the screens: the C64, the VIC-20, 80 columns (PET, C128)
screen_cols
        !byte 40, 22, 80        ; c64, vic20, 80

; and their rows
screen_rows
        !byte 25, 23, 25        ; c64, vic20, 80

; the bits of colour memory that are the colour (the VDC: a table)
screen_masks
        !byte 15, 7, 15         ; c64, vic20, 80

; the sizes a dump has: the screen, its whole 1K (512, 2K), and colour memory after each
screen_sizes_low
        !byte 232, 0, 208, 232, 0 ; c64
        !byte 250, 0, 244, 250, 0 ; vic20
        !byte 208, 0, 160, 208, 0 ; 80

; and the high bytes
screen_sizes_high
        !byte 3, 4, 7, 7, 8     ; c64
        !byte 1, 2, 3, 3, 4     ; vic20
        !byte 7, 8, 15, 15, 16  ; 80

; the colour of text that has none (VIC-II colours)
screen_defaults
        !byte 14, 6, 1          ; c64, vic20, 80

; the PETSCII codes of the 16 VIC-II colours
pet_colours
        !byte 144, 5, 28, 159, 156, 30, 31, 158, 129, 149, 150, 151, 152, 153, 154, 155 ; 0-15

; the VDC's RGBI colours as VIC-II colours
vdc_to_vic
        !byte 0, 12, 6, 14, 5, 13, 11, 3, 2, 10, 8, 4, 9, 7, 15, 1 ; 0-15

;@@ writer
; the screens: the C64, the VIC-20, 80 columns (PET, C128)
screen_cols
        !byte 40, 22, 80        ; c64, vic20, 80

; and their rows
screen_rows
        !byte 25, 23, 25        ; c64, vic20, 80

; characters on the screen
screen_cells_low
        !byte 232, 250, 208     ; c64, vic20, 80

; and the high bytes
screen_cells_high
        !byte 3, 1, 7           ; c64, vic20, 80

; the screen's address (the load address), high byte
screen_address_high
        !byte 4, 30, 128        ; c64, vic20, 80

; the colour memory of text that has no colour
screen_default_attrs
        !byte 14, 6, 143        ; c64, vic20, 80

; colour memory for each VIC-II colour: the C64's, the VIC-20's, the VDC's
screen_attrs
        !byte 0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15 ; c64
        !byte 0, 1, 2, 3, 4, 5, 6, 7, 2, 2, 2, 0, 0, 5, 6, 1 ; vic20
        !byte 128, 143, 136, 135, 139, 132, 130, 141, 138, 140, 137, 134, 129, 133, 131, 142 ; 80

; the PETSCII codes of the 16 VIC-II colours
pet_colours
        !byte 144, 5, 28, 159, 156, 30, 31, 158, 129, 149, 150, 151, 152, 153, 154, 155 ; 0-15
