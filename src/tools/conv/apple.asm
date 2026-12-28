; vi64 - a vi-style screen editor for the Commodore 64, with SLICE and SPLICE
; Copyright (C) 2026  PRD Labs
; SPDX-License-Identifier: GPL-3.0-or-later
; The PRD Labs name and logo are trademarks, not licensed under the GPL
; (an additional term under its section 7(e)): see TRADEMARKS.md.
;
; This program is free software: you can redistribute it and/or modify
; it under the terms of the GNU General Public License as published by
; the Free Software Foundation, either version 3 of the License, or
; (at your option) any later version.
;
; This program is distributed in the hope that it will be useful,
; but WITHOUT ANY WARRANTY; without even the implied warranty of
; MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
; GNU General Public License for more details.
;
; You should have received a copy of the GNU General Public License
; along with this program (the file COPYING).  If not, see
; <https://www.gnu.org/licenses/>.
;
;
;======================================================================
; CONV's Apple II modules: conv.r.apple, conv.w.apple.
;
; Each section below is a module of its own: build.sh assembles the
; "common" section with the "reader" or the "writer" one, after the
; symbols of conv.prg, into conv.r.NAME or conv.w.NAME (see conv.asm).
;======================================================================
;@@ common
; Apple II DOS 3.3: bit 7 set on every byte
APPLE_HIGH      = %10000000
;@@ reader
* = READER_AREA
        !byte MODULE_READER, FORMAT_APPLE ; the reader for Apple II,
        !word emit, program_vars_end ; made for this CONV
        jmp apple_reader        ; read all of the source

; Does:  The reader for Apple II text: ASCII with bit 7 set (DOS 3.3) or
;        clear (ProDOS), through text_in.
; Wants: The source open (in_byte).
; Gives: The text emitted as PETSCII, to the end of the file.
!zone apple_reader
apple_reader
        ; one byte after another until the file ends
.next_byte
        jsr in_byte             ; the next byte
        bcs .done               ; the end of the file
        and #ASCII_BITS
        jsr text_in             ; as ASCII
        jmp .next_byte          ; on to the next
.done   rts

module_end = module_code_end
;@@ writer
* = WRITER_AREA
        !byte MODULE_WRITER, FORMAT_APPLE ; the writer for Apple II,
        !word emit, program_vars_end ; made for this CONV
        jmp apple_writer        ; one character
        jmp do_nothing          ; the start of the file (each pass)
        jmp do_nothing          ; its end

; Does:  The writer for Apple II text: ASCII with CR line ends, bit 7 set
;        for DOS 3.3; what ASCII lacks is dropped.
; Wants: A = a PETSCII character; out_option (DOS 3.3 or ProDOS).
; Gives: Its byte written (see out_byte).
!zone apple_writer
apple_writer
        cmp #PET_RETURN
        beq .high_bit           ; CR is CR in ASCII too
        tax
        lda pet_to_ascii,x
        beq .done               ; nothing in ASCII: dropped
.high_bit
        ldx out_option
        bne .write              ; ProDOS: bit 7 clear
        ora #APPLE_HIGH         ; DOS 3.3: bit 7 set
.write  jmp out_byte            ; (and return from there)
.done   rts

module_end = module_code_end
