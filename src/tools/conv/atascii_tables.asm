; vi64 - a vi-style screen editor for the Commodore 64, with SLICE and SPLICE
; Copyright (C) 2026  PRD Labs
; SPDX-License-Identifier: GPL-3.0-or-later
; The PRD Labs name and logo are trademarks, not licensed under the GPL
; (an additional term under its section 7(e)): see TRADEMARKS.md.
;
; The ATASCII modules' tables, made by tools/convref.py --asm (do not edit:
; change convref.py and run it again; build.sh checks they agree).
; Numbers are decimal; a 0 means the character is dropped.

;@@ reader
; ATASCII (bit 7 cleared) -> ASCII; $7f gives TAB, a graphic "?"
atascii_to_ascii
        !byte 63, 63, 63, 63, 63, 63, 63, 63, 63, 63, 63, 63, 63, 63, 63, 63 ; 0-15
        !byte 63, 63, 63, 63, 63, 63, 63, 63, 63, 63, 63, 0, 0, 0, 0, 0 ; 16-31
        !byte 32, 33, 34, 35, 36, 37, 38, 39, 40, 41, 42, 43, 44, 45, 46, 47 ; 32-47
        !byte 48, 49, 50, 51, 52, 53, 54, 55, 56, 57, 58, 59, 60, 61, 62, 63 ; 48-63
        !byte 64, 65, 66, 67, 68, 69, 70, 71, 72, 73, 74, 75, 76, 77, 78, 79 ; 64-79
        !byte 80, 81, 82, 83, 84, 85, 86, 87, 88, 89, 90, 91, 92, 93, 94, 95 ; 80-95
        !byte 63, 97, 98, 99, 100, 101, 102, 103, 104, 105, 106, 107, 108, 109, 110, 111 ; 96-111
        !byte 112, 113, 114, 115, 116, 117, 118, 119, 120, 121, 122, 63, 124, 0, 0, 9 ; 112-127

;@@ writer
; ASCII -> ATASCII
ascii_to_atascii
        !byte 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0 ; 0-15
        !byte 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0 ; 16-31
        !byte 32, 33, 34, 35, 36, 37, 38, 39, 40, 41, 42, 43, 44, 45, 46, 47 ; 32-47
        !byte 48, 49, 50, 51, 52, 53, 54, 55, 56, 57, 58, 59, 60, 61, 62, 63 ; 48-63
        !byte 64, 65, 66, 67, 68, 69, 70, 71, 72, 73, 74, 75, 76, 77, 78, 79 ; 64-79
        !byte 80, 81, 82, 83, 84, 85, 86, 87, 88, 89, 90, 91, 92, 93, 94, 95 ; 80-95
        !byte 63, 97, 98, 99, 100, 101, 102, 103, 104, 105, 106, 107, 108, 109, 110, 111 ; 96-111
        !byte 112, 113, 114, 115, 116, 117, 118, 119, 120, 121, 122, 63, 124, 63, 63, 0 ; 112-127
