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
; CONV's EBCDIC modules (code page 037): conv.r.ebcdic, conv.w.ebcdic.
;
; Each section below is a module of its own: build.sh assembles the
; "common" section with the "reader" or the "writer" one, after the
; symbols of conv.prg, into conv.r.NAME or conv.w.NAME (see conv.asm).
;======================================================================
;@@ common
; EBCDIC
E_NL            = $15           ; new line
E_SPACE         = $40
E_RECORD        = 80            ; a card's characters
;@@ reader
* = READER_AREA
        !byte MODULE_READER, FORMAT_EBCDIC ; the reader for EBCDIC,
        !word emit, program_vars_end ; made for this CONV
        jmp ebcdic_reader       ; read all of the source

; Does:  The reader for EBCDIC: lines (NL, LF, CR or CR LF end them), or
;        80-byte cards (see ebcdic_cards).
; Wants: The source open (in_byte); in_option (0: lines, else cards).
; Gives: The text emitted as PETSCII, to the end of the file.
!zone ebcdic_reader
ebcdic_reader
        lda in_option
        bne ebcdic_cards        ; cards
        ; one byte after another until the file ends
.next_byte
        jsr in_byte             ; the next byte
        bcs .done               ; the end of the file
        tax
        lda ebcdic_to_ascii,x
        jsr text_in             ; as ASCII
        jmp .next_byte          ; on to the next
.done   rts

; Does:  Reads EBCDIC cards: each 80 bytes is a line without the blanks at
;        its end.
; Wants: The source open (in_byte).
; Gives: The text emitted as PETSCII, to the end of the file.
!zone ebcdic_cards
ebcdic_cards
        lda #0                  ; no card begun, no blanks held back
        sta record_pos
        sta blanks
        ; one byte after another until the file ends
.next_byte
        jsr in_byte             ; the next byte
        bcs .end_of_file        ; the end of the file
        tax
        lda ebcdic_to_ascii,x
        cmp #ASCII_SPACE
        beq .blank              ; a blank: held back
        bcc .counted            ; a control code: dropped
        sta rd_byte
        ; the blanks held back go first, one by one
.held_blank
        lda blanks
        beq .character          ; none (left)
        lda #PET_SPACE
        jsr emit                ; one blank
        dec blanks
        jmp .held_blank         ; the next
.character
        ldx rd_byte
        lda ascii_to_pet,x
        jsr emit                ; the character
        jmp .counted            ; one byte of the card more
.blank  inc blanks
.counted
        inc record_pos
        lda record_pos
        cmp #E_RECORD
        bne .next_byte          ; the card goes on
        lda #PET_RETURN
        jsr emit                ; the card is a line
        lda #0
        sta record_pos
        sta blanks              ; its blanks at the end are dropped
        jmp .next_byte          ; on to the next card
.end_of_file
        lda record_pos
        beq .done               ; the last card was whole
        lda #PET_RETURN
        jmp emit                ; a short last card is a line too (and return)
.done   rts

; the module's variables follow its code and tables (build.sh puts
; module_code_end after them)
rd_byte = module_code_end       ; the character being read
blanks = rd_byte+1              ; cards: blanks held back
record_pos = blanks+1           ; cards: bytes of the card read
module_end = record_pos+1
;@@ writer
* = WRITER_AREA
        !byte MODULE_WRITER, FORMAT_EBCDIC ; the writer for EBCDIC,
        !word emit, program_vars_end ; made for this CONV
        jmp ebcdic_writer       ; one character
        jmp ebcdic_start        ; the start of the file (each pass)
        jmp ebcdic_end          ; its end

; Does:  The writer for EBCDIC: lines ending with NL, or 80-byte cards (a
;        line is padded with blanks; a longer one goes on in the next
;        card).
; Wants: A = a PETSCII character; out_option (0: lines, else cards);
;        out_column.
; Gives: Its bytes written (see out_byte).
!zone ebcdic_writer
ebcdic_writer
        ldx out_option
        bne .cards              ; cards
        cmp #PET_RETURN
        bne .line_character     ; not the end of a line
        lda #E_NL
        jmp out_byte            ; NL (and return from there)
.line_character
        tax
        lda pet_to_ascii,x
        beq .done               ; nothing in ASCII: dropped
        tax
        lda ascii_to_ebcdic,x
        jmp out_byte            ; the character (and return from there)
.cards  cmp #PET_RETURN
        bne .card_character     ; not the end of a line
        jmp pad_card            ; the rest of the card (and return)
.card_character
        tax
        lda pet_to_ascii,x
        beq .done               ; nothing in ASCII: dropped
        tax
        lda out_column
        cmp #E_RECORD
        bne .room               ; the card has room
        lda #0                  ; full: the line goes on in the next card
        sta out_column
.room   inc out_column
        lda ascii_to_ebcdic,x
        jmp out_byte            ; the character (and return from there)
.done   rts

; Does:  The start of an EBCDIC file: a card begins.
; Wants: Nothing.
; Gives: out_column = 0.
ebcdic_start
        lda #0
        sta out_column
        rts

; Does:  Fills the card being written with blanks.
; Wants: out_column.
; Gives: The blanks written; out_column = 0 for the next card.
!zone pad_card
pad_card
        ; one blank after another up to the card's end
.next_blank
        lda out_column
        cmp #E_RECORD
        beq .full               ; the card is full
        lda #E_SPACE
        jsr out_byte            ; a blank
        inc out_column
        jmp .next_blank         ; the next
.full   lda #0                  ; a new card
        sta out_column
        rts

; Does:  The end of an EBCDIC file: the last card is padded.
; Wants: out_option, out_column.
; Gives: The card complete.
!zone ebcdic_end
ebcdic_end
        lda out_option
        beq .done               ; lines: nothing to add
        lda out_column
        beq .done               ; the last card is complete
        jmp pad_card            ; fill it (and return from there)
.done   rts

; the module's variables follow its code and tables (build.sh puts
; module_code_end after them)
out_column = module_code_end    ; cards: characters of the card written
module_end = out_column+1
