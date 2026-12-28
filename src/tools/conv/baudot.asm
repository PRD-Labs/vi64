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
; CONV's Baudot modules (ITA2 or US TTY): conv.r.baudot, conv.w.baudot.
;
; Each section below is a module of its own: build.sh assembles the
; "common" section with the "reader" or the "writer" one, after the
; symbols of conv.prg, into conv.r.NAME or conv.w.NAME (see conv.asm).
;======================================================================
;@@ common
; Baudot: one 5-bit code to a byte
B_NUL           = 0
B_LF            = 2
B_SPACE         = 4
B_CR            = 8
B_FIGS          = 27            ; shift to figures
B_LTRS          = 31            ; shift to letters
B_ASK           = 25            ; "?" (figures): for what Baudot lacks
B_CODE_BITS     = %00011111
B_NEEDS_LETTERS = %01000000     ; in the ASCII -> Baudot tables
B_NEEDS_FIGURES = %10000000
B_SHIFTS        = B_NEEDS_LETTERS|B_NEEDS_FIGURES
;@@ reader
* = READER_AREA
        !byte MODULE_READER, FORMAT_BAUDOT ; the reader for Baudot,
        !word emit, program_vars_end ; made for this CONV
        jmp baudot_reader       ; read all of the source

; Does:  The reader for Baudot (ITA2 or US TTY): the low 5 bits of each
;        byte are a code; LTRS and FIGS shift; LF ends a line (CR only
;        returns the carriage, NUL is nothing).
; Wants: The source open (in_byte); in_option (ITA2 or US TTY).
; Gives: The text emitted as PETSCII, to the end of the file.
!zone baudot_reader
baudot_reader
        lda #B_LTRS             ; letters to start with
        sta in_shift
        ; one byte after another until the file ends
.next_byte
        jsr in_byte             ; the next byte
        bcs .done               ; the end of the file
        and #B_CODE_BITS
        jsr baudot_in           ; convert it
        jmp .next_byte          ; on to the next
.done   rts

; Does:  Takes one Baudot code: a shift, nothing, or a character in the
;        shift in force.
; Wants: A = the code (0 to 31); in_shift.
; Gives: The character emitted (or in_shift changed).
!zone baudot_in
baudot_in
        cmp #B_NUL
        beq .ignore             ; nothing
        cmp #B_CR
        beq .ignore             ; the carriage returns: no character
        cmp #B_LTRS
        beq .shift              ; to letters
        cmp #B_FIGS
        beq .shift              ; to figures
        cmp #B_LF
        bne .not_lf             ; not a line feed
        lda #PET_RETURN
        jmp emit                ; the line ends (and return from there)
.not_lf cmp #B_SPACE
        bne .character          ; not a blank
        lda #PET_SPACE
        jmp emit                ; a blank (and return from there)
.character
        tax
        lda in_shift
        cmp #B_LTRS
        bne .figures            ; in figures
        lda baudot_letters,x
        jmp .have_ascii         ; a letter
.figures
        lda in_option
        bne .us_tty             ; US TTY's figures
        lda baudot_figures_ita2,x
        jmp .have_ascii         ; ITA2's
.us_tty lda baudot_figures_ustty,x
.have_ascii
        beq .ignore             ; nothing (a bell, WRU)
        tax
        lda ascii_to_pet,x
        jmp emit                ; the character (and return from there)
.shift  sta in_shift
.ignore rts

; the module's variables follow its code and tables (build.sh puts
; module_code_end after them)
in_shift = module_code_end      ; B_LTRS or B_FIGS
module_end = in_shift+1
;@@ writer
* = WRITER_AREA
        !byte MODULE_WRITER, FORMAT_BAUDOT ; the writer for Baudot,
        !word emit, program_vars_end ; made for this CONV
        jmp baudot_writer       ; one character
        jmp baudot_start        ; the start of the file (each pass)
        jmp do_nothing          ; its end

; Does:  The start of a Baudot file: LTRS first.
; Wants: Nothing.
; Gives: LTRS written; out_shift = letters.
baudot_start
        lda #B_NEEDS_LETTERS    ; letters to start with
        sta out_shift
        lda #B_LTRS
        jmp out_byte            ; and say so (and return from there)

; Does:  The writer for Baudot: FIGS or LTRS whenever the shift must
;        change; a line ends with CR LF; what Baudot lacks becomes "?".
; Wants: A = a PETSCII character; out_shift; out_option.
; Gives: Its codes written (see out_byte); out_shift.
!zone baudot_writer
baudot_writer
        cmp #PET_RETURN
        bne .character          ; not the end of a line
        lda #B_CR
        jsr out_byte            ; CR
        lda #B_LF
        jmp out_byte            ; LF (and return from there)
.character
        tax
        lda pet_to_ascii,x
        beq .done               ; nothing in ASCII: dropped
        tax
        lda out_option
        bne .us_tty             ; US TTY
        lda ascii_to_baudot_ita2,x
        jmp .have_code          ; ITA2
.us_tty lda ascii_to_baudot_ustty,x
.have_code
        bne .known              ; Baudot has it
        lda #B_ASK|B_NEEDS_FIGURES ; it has not: "?"
.known  sta wr_byte
        and #B_SHIFTS
        beq .send               ; a blank: either shift
        cmp out_shift
        beq .send               ; the shift it needs
        sta out_shift
        cmp #B_NEEDS_LETTERS
        bne .to_figures         ; it needs figures
        lda #B_LTRS
        jsr out_byte            ; shift to letters
        jmp .send               ; then the code
.to_figures
        lda #B_FIGS
        jsr out_byte            ; shift to figures
.send   lda wr_byte
        and #B_CODE_BITS
        jmp out_byte            ; the code (and return from there)
.done   rts

; the module's variables follow its code and tables (build.sh puts
; module_code_end after them)
wr_byte = module_code_end       ; the code being written
out_shift = wr_byte+1           ; B_NEEDS_LETTERS or B_NEEDS_FIGURES
module_end = out_shift+1
