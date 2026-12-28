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
; CONV's CP/M modules: conv.r.cpm, conv.w.cpm.
;
; Each section below is a module of its own: build.sh assembles the
; "common" section with the "reader" or the "writer" one, after the
; symbols of conv.prg, into conv.r.NAME or conv.w.NAME (see conv.asm).
;======================================================================
;@@ common
; CP/M: ^Z ends the text, and pads the last 128-byte record
CPM_EOF         = $1a
CPM_RECORD      = 128
;@@ reader
* = READER_AREA
        !byte MODULE_READER, FORMAT_CPM ; the reader for CP/M,
        !word emit, program_vars_end ; made for this CONV
        jmp cpm_reader          ; read all of the source

; Does:  The reader for CP/M text: ASCII (bit 7 cleared: WordStar sets it
;        on some characters) up to the first ^Z, through text_in.
; Wants: The source open (in_byte).
; Gives: The text emitted as PETSCII, up to ^Z or the end of the file.
!zone cpm_reader
cpm_reader
        ; one byte after another until the file or the text ends
.next_byte
        jsr in_byte             ; the next byte
        bcs .done               ; the end of the file
        cmp #CPM_EOF
        beq .done               ; ^Z: the end of the text (the rest is padding)
        and #ASCII_BITS
        jsr text_in             ; as ASCII
        jmp .next_byte          ; on to the next
.done   rts

module_end = module_code_end
;@@ writer
* = WRITER_AREA
        !byte MODULE_WRITER, FORMAT_CPM ; the writer for CP/M,
        !word emit, program_vars_end ; made for this CONV
        jmp cpm_writer          ; one character
        jmp do_nothing          ; the start of the file (each pass)
        jmp cpm_end             ; its end

; Does:  The writer for CP/M text: ASCII with CR LF line ends.
; Wants: A = a PETSCII character.
; Gives: Its bytes written (see out_byte).
!zone cpm_writer
cpm_writer
        cmp #PET_RETURN
        bne .character          ; not the end of a line
        lda #ASCII_CR
        jsr out_byte            ; CR
        lda #ASCII_LF
        jmp out_byte            ; LF (and return from there)
.character
        tax
        lda pet_to_ascii,x
        beq .done               ; nothing in ASCII: dropped
        jmp out_byte            ; the character (and return from there)
.done   rts

; Does:  The end of a CP/M file: ^Z, then ^Z to the end of its 128-byte
;        record.
; Wants: total_bytes.
; Gives: The padding written.
!zone cpm_end
cpm_end
        ; ^Z, then ^Z until the file is whole records
.next_eof
        lda #CPM_EOF
        jsr out_byte            ; one ^Z
        lda total_bytes
        and #CPM_RECORD-1
        bne .next_eof           ; not at a record's end yet
        rts

module_end = module_code_end
