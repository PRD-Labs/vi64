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
; CONV's ASCII modules: conv.r.ascii reads ASCII, conv.w.ascii writes it.
; The option (from the system asked for) gives the line ends to write
; (EOL_...) and, for Acorn's, where the pound sign is: the BBC Micro has
; it at $60 (and no grave accent), RISC OS is Latin-1 ($a3). PETSCII's
; pound sign is ASCII's backslash otherwise.
;
; Each section below is a module of its own: build.sh assembles the
; "common" section with the "reader" or the "writer" one, after the
; symbols of conv.prg, into conv.r.NAME or conv.w.NAME (see conv.asm).
;======================================================================
;@@ common
ASCII_BACKSLASH = $5c           ; (PETSCII's pound sign in ASCII)
ASCII_GRAVE     = $60           ; the BBC Micro's pound sign
LATIN1_POUND    = $a3
;@@ reader
* = READER_AREA
        !byte MODULE_READER, FORMAT_ASCII ; the reader for ASCII,
        !word emit, program_vars_end ; made for this CONV
        jmp ascii_reader        ; read all of the source

LATIN1_SPACE    = $a0           ; Latin-1's no-break space
ASCII_QUESTION  = $3f

; Does:  The reader for ASCII, through text_in: the BBC Micro's $60 and
;        Latin-1's $a3 are the pound sign (passed on as the backslash,
;        which is PETSCII's pound sign); Latin-1's other characters from
;        $80 up are "?" (its no-break space a blank).
; Wants: The source open (in_byte); in_option (ASCII_BBC, ASCII_LATIN1).
; Gives: The text emitted as PETSCII, to the end of the file.
!zone ascii_reader
ascii_reader
        ; one byte after another until the file ends
.next_byte
        jsr in_byte             ; the next byte
        bcs .done               ; the end of the file
        bit in_option
        bmi .latin1             ; RISC OS
        bvc .text               ; not the BBC Micro
        cmp #ASCII_GRAVE
        bne .text               ; not its pound sign
        lda #ASCII_BACKSLASH    ; the pound sign
        bne .text               ; (always taken)
.latin1 cmp #ASCII_HIGH
        bcc .text               ; ASCII
        ldx #ASCII_BACKSLASH
        cmp #LATIN1_POUND
        beq .changed            ; the pound sign
        ldx #ASCII_SPACE
        cmp #LATIN1_SPACE
        beq .changed            ; the no-break space: a blank
        ldx #ASCII_QUESTION     ; any other: PETSCII lacks it
.changed
        txa
.text   jsr text_in             ; convert it
        jmp .next_byte          ; on to the next
.done   rts

module_end = module_code_end
;@@ writer
* = WRITER_AREA
        !byte MODULE_WRITER, FORMAT_ASCII ; the writer for ASCII,
        !word emit, program_vars_end ; made for this CONV
        jmp ascii_writer        ; one character
        jmp do_nothing          ; the start of the file (each pass)
        jmp do_nothing          ; its end

ASCII_QUESTION  = $3f

; Does:  The writer for ASCII, with the line ends asked for (CR LF, LF or
;        CR); the pound sign where the BBC Micro or Latin-1 has it.
; Wants: A = a PETSCII character; out_option (EOL_BITS, ASCII_BBC,
;        ASCII_LATIN1).
; Gives: Its bytes written (see out_byte).
!zone ascii_writer
ascii_writer
        cmp #PET_RETURN
        bne .character          ; not the end of a line
        lda out_option
        and #EOL_BITS
        cmp #EOL_LF
        beq .lf_alone           ; LF alone
        lda #ASCII_CR
        jsr out_byte            ; CR
        lda out_option
        and #EOL_BITS
        bne .done               ; CR alone
.lf_alone
        lda #ASCII_LF
        jmp out_byte            ; LF (and return from there)
.character
        tax
        lda pet_to_ascii,x
        beq .done               ; nothing in ASCII: dropped
        bit out_option
        bvs .bbc                ; the BBC Micro
        bpl .write              ; plain ASCII
        cmp #ASCII_BACKSLASH
        bne .write              ; RISC OS: not the pound sign
        lda #LATIN1_POUND       ; Latin-1's
        bne .write              ; (always taken)
.bbc    cmp #ASCII_GRAVE
        bne .not_grave          ; not the grave accent
        lda #ASCII_QUESTION     ; the BBC Micro has none
        bne .write              ; (always taken)
.not_grave
        cmp #ASCII_BACKSLASH
        bne .write              ; not the pound sign
        lda #ASCII_GRAVE        ; the BBC Micro's
.write  jmp out_byte            ; the character (and return from there)
.done   rts

module_end = module_code_end
