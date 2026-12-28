; vi64 - a vi-style screen editor for the Commodore 64, with SLICE and SPLICE
; Copyright (C) 2026  PRD Labs
; SPDX-License-Identifier: GPL-3.0-or-later
; The PRD Labs name and logo are trademarks, not licensed under the GPL
; (an additional term under its section 7(e)): see TRADEMARKS.md.
;
; The Baudot modules' tables, made by tools/convref.py --asm (do not edit:
; change convref.py and run it again; build.sh checks they agree).
; Numbers are decimal; a 0 means the character is dropped.

;@@ reader
; Baudot code -> ASCII, letters shift
baudot_letters
        !byte 0, 69, 0, 65, 0, 83, 73, 85, 0, 68, 82, 74, 78, 70, 67, 75 ; 0-15
        !byte 84, 90, 76, 87, 72, 89, 80, 81, 79, 66, 71, 0, 77, 88, 86, 0 ; 16-31

; Baudot code -> ASCII, figures shift, ITA2
baudot_figures_ita2
        !byte 0, 51, 0, 45, 0, 39, 56, 55, 0, 0, 52, 0, 44, 33, 58, 40 ; 0-15
        !byte 53, 43, 41, 50, 35, 54, 48, 49, 57, 63, 38, 0, 46, 47, 59, 0 ; 16-31

; Baudot code -> ASCII, figures shift, US TTY
baudot_figures_ustty
        !byte 0, 51, 0, 45, 0, 0, 56, 55, 0, 36, 52, 39, 44, 33, 58, 40 ; 0-15
        !byte 53, 34, 41, 50, 35, 54, 48, 49, 57, 63, 38, 0, 46, 47, 59, 0 ; 16-31

;@@ writer
; ASCII -> Baudot code + 64 (letters) or + 128 (figures), ITA2
ascii_to_baudot_ita2
        !byte 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0 ; 0-15
        !byte 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0 ; 16-31
        !byte 4, 141, 0, 148, 0, 0, 154, 133, 143, 146, 0, 145, 140, 131, 156, 157 ; 32-47
        !byte 150, 151, 147, 129, 138, 144, 149, 135, 134, 152, 142, 158, 0, 0, 0, 153 ; 48-63
        !byte 0, 67, 89, 78, 73, 65, 77, 90, 84, 70, 75, 79, 82, 92, 76, 88 ; 64-79
        !byte 86, 87, 74, 69, 80, 71, 94, 83, 93, 85, 81, 0, 0, 0, 0, 0 ; 80-95
        !byte 0, 67, 89, 78, 73, 65, 77, 90, 84, 70, 75, 79, 82, 92, 76, 88 ; 96-111
        !byte 86, 87, 74, 69, 80, 71, 94, 83, 93, 85, 81, 0, 0, 0, 0, 0 ; 112-127

; ASCII -> Baudot code + 64 (letters) or + 128 (figures), US TTY
ascii_to_baudot_ustty
        !byte 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0 ; 0-15
        !byte 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0 ; 16-31
        !byte 4, 141, 145, 148, 137, 0, 154, 139, 143, 146, 0, 0, 140, 131, 156, 157 ; 32-47
        !byte 150, 151, 147, 129, 138, 144, 149, 135, 134, 152, 142, 158, 0, 0, 0, 153 ; 48-63
        !byte 0, 67, 89, 78, 73, 65, 77, 90, 84, 70, 75, 79, 82, 92, 76, 88 ; 64-79
        !byte 86, 87, 74, 69, 80, 71, 94, 83, 93, 85, 81, 0, 0, 0, 0, 0 ; 80-95
        !byte 0, 67, 89, 78, 73, 65, 77, 90, 84, 70, 75, 79, 82, 92, 76, 88 ; 96-111
        !byte 86, 87, 74, 69, 80, 71, 94, 83, 93, 85, 81, 0, 0, 0, 0, 0 ; 112-127
