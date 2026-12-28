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
; CONV's ATASCII modules (the Atari 8-bit's): conv.r.atascii, conv.w.atascii.
;
; Each section below is a module of its own: build.sh assembles the
; "common" section with the "reader" or the "writer" one, after the
; symbols of conv.prg, into conv.r.NAME or conv.w.NAME (see conv.asm).
;======================================================================
;@@ common
; ATASCII: the Atari 8-bit's
A_EOL           = $9b           ; end of line
A_INVERSE       = %10000000     ; inverse video
A_DELETE_LINE   = $9c           ; controls in a text file: dropped
A_INSERT_LINE   = $9d
A_CLEAR_TAB     = $9e
A_SET_TAB       = $9f
A_BELL          = $fd
A_DELETE_CHAR   = $fe
A_INSERT_CHAR   = $ff
A_CONTROLS      = 7             ; in the table atascii_controls
;@@ reader
* = READER_AREA
        !byte MODULE_READER, FORMAT_ATASCII ; the reader for ATASCII,
        !word emit, program_vars_end ; made for this CONV
        jmp atascii_reader      ; read all of the source

; Does:  The reader for ATASCII: EOL ends a line, $7f is a TAB, bit 7 is
;        inverse video (given as RVS ON ... RVS OFF), graphics are "?",
;        controls are dropped.
; Wants: The source open (in_byte).
; Gives: The text emitted as PETSCII, to the end of the file.
!zone atascii_reader
atascii_reader
.char   = rd_work               ; the character in ASCII
        ; one byte after another until the file ends
.next_byte
        jsr in_byte             ; the next byte
        bcs .end_of_file        ; the end of the file
        cmp #A_EOL
        bne .not_eol            ; not the end of a line
        jsr reverse_ends        ; inverse video ends with the line
        lda #PET_RETURN
        jsr emit                ; the line ends
        jmp .next_byte          ; on to the next
.not_eol
        sta rd_byte
        ldx #A_CONTROLS-1
        ; a control (to clear a line, set a tab, ring the bell)? last first
.control
        cmp atascii_controls,x
        beq .next_byte          ; yes: dropped
        dex
        bpl .control            ; the next in the table
        and #ASCII_BITS
        tax
        lda atascii_to_ascii,x
        beq .next_byte          ; escape, cursor and screen codes: dropped
        sta .char
        lda rd_byte
        and #A_INVERSE
        beq .normal             ; normal video
        lda in_rvs
        bne .put                ; reversed already
        lda #1
        sta in_rvs
        lda #PET_RVS_ON
        jsr emit                ; reversed from here
        jmp .put                ; then the character
.normal jsr reverse_ends        ; reversed up to here
.put    lda .char
        cmp #ASCII_TAB
        bne .character          ; not a TAB
        jsr expand_tab          ; blanks to the next tab stop
        jmp .next_byte          ; on to the next
.character
        tax
        lda ascii_to_pet,x
        jsr emit                ; the character
        jmp .next_byte          ; on to the next
.end_of_file
        jmp reverse_ends        ; inverse video ends with the file (and return)

; ATASCII's controls that a text file may hold, which are dropped.
atascii_controls
        !byte A_DELETE_LINE, A_INSERT_LINE, A_CLEAR_TAB, A_SET_TAB
        !byte A_BELL, A_DELETE_CHAR, A_INSERT_CHAR

; the module's variables follow its code and tables (build.sh puts
; module_code_end after them)
rd_byte = module_code_end       ; the byte being read
rd_work = rd_byte+1             ; a work byte (local names)
module_end = rd_work+1
;@@ writer
* = WRITER_AREA
        !byte MODULE_WRITER, FORMAT_ATASCII ; the writer for ATASCII,
        !word emit, program_vars_end ; made for this CONV
        jmp atascii_writer      ; one character
        jmp atascii_start       ; the start of the file (each pass)
        jmp do_nothing          ; its end

; Does:  The start of an ATASCII file: normal video.
; Wants: Nothing.
; Gives: out_rvs = 0.
atascii_start
        lda #0
        sta out_rvs
        rts

; Does:  The writer for ATASCII: EOL for RETURN, bit 7 for reversed
;        characters (RVS ON and OFF), "?" for what ATASCII lacks.
; Wants: A = a PETSCII character; out_rvs.
; Gives: Its byte written (see out_byte); out_rvs.
!zone atascii_writer
atascii_writer
        cmp #PET_RETURN
        bne .not_return         ; not the end of a line
        lda #0
        sta out_rvs             ; reverse ends with the line
        lda #A_EOL
        jmp out_byte            ; EOL (and return from there)
.not_return
        cmp #PET_RVS_ON
        bne .not_rvs_on         ; not RVS ON
        lda #1
        sta out_rvs             ; reversed from here
        rts
.not_rvs_on
        cmp #PET_RVS_OFF
        bne .character          ; not RVS OFF
        lda #0
        sta out_rvs             ; normal from here
        rts
.character
        tax
        lda pet_to_ascii,x
        beq .done               ; nothing in ASCII: dropped
        tax
        lda ascii_to_atascii,x
        ldx out_rvs
        beq .write              ; normal video
        ora #A_INVERSE          ; inverse video
.write  jmp out_byte            ; (and return from there)
.done   rts

; the module's variables follow its code and tables (build.sh puts
; module_code_end after them)
out_rvs = module_code_end       ; reversed: inverse video
module_end = out_rvs+1
