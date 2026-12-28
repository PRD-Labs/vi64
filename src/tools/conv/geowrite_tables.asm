; vi64 - a vi-style screen editor for the Commodore 64, with SLICE and SPLICE
; Copyright (C) 2026  PRD Labs
; SPDX-License-Identifier: GPL-3.0-or-later
; The PRD Labs name and logo are trademarks, not licensed under the GPL
; (an additional term under its section 7(e)): see TRADEMARKS.md.
;
; The geoWrite writer's tables, made by tools/convref.py --asm (do not edit:
; change convref.py and run it again; build.sh checks they agree).
; Numbers are decimal; a 0 means the character is dropped.

;@@ reader
;@@ writer
; the start of every page: ruler (regular page, no tabs) and font (BSW 9)
geo_page_header
        !byte 17, 0, 0, 223, 1, 223, 1, 223, 1, 223, 1, 223, 1, 223, 1, 223 ; 0-15
        !byte 1, 223, 1, 223, 1, 0, 0, 0, 0, 0, 0, 23, 9, 0, 0 ; 16-30

; the INFO block: icon, class "Write Image V2.0", parent geoWrite, page settings
geo_info_block
        !byte 3, 21, 191, 255, 255, 192, 128, 0, 96, 128, 0, 80, 128, 0, 72, 128 ; bytes 2-17 of the sector
        !byte 0, 124, 128, 0, 4, 191, 255, 244, 128, 0, 4, 191, 255, 244, 128, 0 ; bytes 18-33 of the sector
        !byte 4, 191, 252, 4, 128, 0, 4, 191, 255, 244, 128, 0, 4, 191, 255, 244 ; bytes 34-49 of the sector
        !byte 128, 0, 4, 191, 254, 4, 128, 0, 4, 128, 0, 4, 255, 255, 252, 0 ; bytes 50-65 of the sector
        !byte 0, 0, 131, 7, 1, 0, 0, 255, 255, 0, 0, 87, 114, 105, 116, 101 ; bytes 66-81 of the sector
        !byte 32, 73, 109, 97, 103, 101, 32, 86, 50, 46, 48, 0, 0, 0, 0, 0 ; bytes 82-97 of the sector
        !byte 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0 ; bytes 98-113 of the sector
        !byte 0, 0, 0, 103, 101, 111, 87, 114, 105, 116, 101, 32, 32, 32, 32, 86 ; bytes 114-129 of the sector
        !byte 50, 46, 49, 0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0, 240, 2 ; bytes 130-145 of the sector
        !byte 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 77, 97 ; bytes 146-161 of the sector
        !byte 100, 101, 32, 98, 121, 32, 67, 79, 78, 86, 44, 32, 112, 97, 114, 116 ; bytes 162-177 of the sector
        !byte 32, 111, 102, 32, 118, 105, 54, 52, 46, 0, 0, 0, 0, 0, 0, 0 ; bytes 178-193 of the sector
        !byte 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0 ; bytes 194-209 of the sector
        !byte 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0 ; bytes 210-225 of the sector
        !byte 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0 ; bytes 226-241 of the sector
        !byte 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0 ; bytes 242-255 of the sector
