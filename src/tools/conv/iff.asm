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
; CONV's Amiga IFF FTXT modules: conv.r.iff, conv.w.iff.
;
; IFF FTXT is the Amiga's formatted text: "FORM", its length, "FTXT",
; then chunks, each an ID, a length (big-endian, 32 bits; CONV counts 24),
; the data and a pad byte when the length is odd. The text is in the CHRS
; chunks, read as one stream: 8-bit ISO/ANSI text (Latin-1), LF ending a
; line (CR is no line end there). Reading strips it: ESC and CSI
; sequences (fonts, styles) and string sequences (DCS, OSC, PM, APC, up
; to ST) are skipped, SS2 or SS3 and the character after it give "?",
; other control codes are dropped; Latin-1's pound sign ($a3) is the
; pound sign, its no-break space a blank, its other characters "?". Other
; chunks (FONS, nested FORMs) are skipped. Writing makes one CHRS chunk;
; its length comes before it, so CONV takes two passes, the first to
; measure the text.
;
; Each section below is a module of its own: build.sh assembles the
; "common" section with the "reader" or the "writer" one, after the
; symbols of conv.prg, into conv.r.NAME or conv.w.NAME (see conv.asm).
;======================================================================
;@@ common
ASCII_BACKSLASH = $5c           ; (PETSCII's pound sign in ASCII)
LATIN1_POUND    = $a3
ID_LEN          = 4             ; a chunk's ID
LENGTH_LEN      = 4             ; and its length
;@@ reader
* = READER_AREA
        !byte MODULE_READER, FORMAT_FTXT ; the reader for IFF FTXT,
        !word emit, program_vars_end ; made for this CONV
        jmp iff_reader          ; read all of the source

HEADER_LEN      = 12            ; "FORM", the length, "FTXT"
CHUNK_HEAD_LEN  = 8             ; a chunk's ID and length
FORM_TYPE_AT    = 8             ; where "FTXT" is in the header
LATIN1_SPACE    = $a0           ; the no-break space
LATIN1_FIRST    = $a0           ; Latin-1's characters from here
ASCII_DELETE    = $7f
ASCII_ESC       = $1b
C1_CSI          = $9b           ; control sequences: CSI,
C1_ST           = $9c           ; the string terminator,
C1_DCS          = $90           ; and the strings it ends:
C1_OSC          = $9d           ; DCS, OSC, PM, APC
C1_PM           = $9e
C1_APC          = $9f
C1_SS2          = $8e           ; one character of another set
C1_SS3          = $8f
SEQ_INTERMEDIATE= $20           ; $20-$2f in a sequence: more follows;
SEQ_PARAMETER_END = $40         ; $20-$3f in a CSI sequence
ESC_SEQ_END     = $30           ; (after ESC: $20-$2f)
STATE_TEXT      = 0             ; the text being read is: text,
STATE_ESC       = 1             ; an ESC sequence,
STATE_CSI       = 2             ; a CSI sequence,
STATE_STRING    = 3             ; a string up to ST,
STATE_SS        = 4             ; the character after SS2 or SS3

; Does:  The reader for IFF FTXT: the header must be a FORM of type FTXT;
;        then each chunk in turn, until the file ends: the text of the CHRS
;        chunks goes through ftxt_char, other chunks are skipped (and the
;        pad byte after an odd length). Anything else ends the program.
; Wants: The source open (in_byte).
; Gives: The text emitted as PETSCII.
!zone iff_reader
iff_reader
        lda #STATE_TEXT
        sta rd_state
        ldx #0
        ; the header, byte by byte
.header stx rd_index
        jsr in_byte             ; the next
        bcs .bad                ; too short
        ldx rd_index
        sta rd_head,x
        inx
        cpx #HEADER_LEN
        bne .header             ; more
        ldx #ID_LEN-1
        ; "FORM" and "FTXT"? from their last bytes
.check  lda rd_head,x
        cmp form_id,x
        bne .bad                ; not a FORM
        lda rd_head+FORM_TYPE_AT,x
        cmp ftxt_id,x
        bne .bad                ; not FTXT
        dex
        bpl .check              ; the byte before
        bmi .next_chunk         ; (always taken) the chunks
.bad    jmp not_ftxt            ; (too far for a branch)
        ; one chunk after another until the file ends
.next_chunk
        ldx #0
        ; its ID and length, byte by byte
.chunk_head
        stx rd_index
        jsr in_byte             ; the next
        bcs .done               ; the file ends
        ldx rd_index
        sta rd_head,x
        inx
        cpx #CHUNK_HEAD_LEN
        bne .chunk_head         ; more
        jsr chunk_length        ; rd_left: its length
        lda rd_head+CHUNK_HEAD_LEN-1
        and #1
        sta rd_pad              ; a pad byte after an odd length
        ldx #ID_LEN-1
        ; "CHRS"? from its last byte
.is_text
        lda rd_head,x
        cmp chrs_id,x
        bne .other              ; another chunk
        dex
        bpl .is_text            ; the byte before
        lda #1
        bne .kind               ; (always taken) the text's
.other  lda #0
.kind   sta rd_text
        ; its bytes, one after another
.chunk_byte
        lda rd_left
        ora rd_left+1
        ora rd_left+2
        beq .chunk_end          ; no more
        jsr in_byte             ; the next
        bcs .done               ; the file ends
        sta rd_byte
        jsr count_down          ; one less
        ldx rd_text
        beq .chunk_byte         ; not text: skipped
        lda rd_byte
        jsr ftxt_char           ; text
        jmp .chunk_byte         ; the next
.chunk_end
        lda rd_pad
        beq .next_chunk         ; no pad byte
        jsr in_byte             ; the pad byte, skipped
        bcc .next_chunk         ; (the file may end there too)
.done   rts

; Does:  Says that the source is no IFF FTXT file, and leaves.
; Wants: Nothing.
; Gives: Does not return (conv.tmp is deleted).
!zone not_ftxt
not_ftxt
        ldx #<m_not_ftxt
        ldy #>m_not_ftxt
        jsr print               ; "not an iff ftxt file."
        jmp quit                ; and leave (conv.tmp is deleted)

; Does:  Takes a chunk's length from its head (big-endian); a length of 16
;        MB or more counts as $ffffff (more than any file holds).
; Wants: rd_head = the chunk's head (its ID and length).
; Gives: rd_left (3 bytes).
!zone chunk_length
chunk_length
        lda rd_head+ID_LEN
        bne .huge               ; its highest byte: 16 MB or more
        lda rd_head+ID_LEN+3
        sta rd_left
        lda rd_head+ID_LEN+2
        sta rd_left+1
        lda rd_head+ID_LEN+1
        sta rd_left+2
        rts
.huge   lda #LENGTH_MAX_BYTE
        sta rd_left
        sta rd_left+1
        sta rd_left+2
        rts

; Does:  Counts a byte of the chunk off.
; Wants: rd_left.
; Gives: rd_left minus 1.
!zone count_down
count_down
        lda rd_left
        bne .low                ; no borrow
        lda rd_left+1
        bne .middle             ; a borrow from the middle byte
        dec rd_left+2
.middle dec rd_left+1
.low    dec rd_left
        rts

; Does:  Takes one byte of the text: a character, a line end (LF), or part
;        of a control sequence (ESC, CSI, or a string up to ST), which is
;        skipped; SS2 and SS3 give "?" for the character after them; other
;        controls and CR are dropped; Latin-1's pound sign and no-break
;        space are kept, its other characters are "?".
; Wants: A = the byte; rd_state.
; Gives: What it stands for emitted; rd_state.
!zone ftxt_char
ftxt_char
        ldx rd_state
        beq .text               ; text
        cpx #STATE_ESC
        beq .esc                ; an ESC sequence
        cpx #STATE_CSI
        beq .csi                ; a CSI sequence
        cpx #STATE_STRING
        beq .string             ; a string
        lda #STATE_TEXT         ; the character after SS2 or SS3:
        sta rd_state
        lda #PET_QUESTION       ; one of another set
        jmp emit                ; (and return from there)
.string cmp #C1_ST
        bne .stays              ; not ST: the string goes on
        beq .ends               ; (always taken) ST: it ends
.csi    cmp #SEQ_INTERMEDIATE
        bcc .ends               ; (not part of it)
        cmp #SEQ_PARAMETER_END
        bcc .stays              ; $20-$3f: more follows
        bcs .ends               ; (always taken) its last byte
.esc    cmp #SEQ_INTERMEDIATE
        bcc .ends               ; (not part of it)
        cmp #ESC_SEQ_END
        bcc .stays              ; $20-$2f: more follows
.ends   lda #STATE_TEXT         ; its last byte
        sta rd_state
.stays  rts
.text   cmp #ASCII_LF
        bne .not_lf             ; not a line end
        lda #PET_RETURN
        jmp emit                ; the line ends (and return from there)
.not_lf ldx #STATE_ESC
        cmp #ASCII_ESC
        beq .sequence           ; ESC
        ldx #STATE_CSI
        cmp #C1_CSI
        beq .sequence           ; CSI
        ldx #STATE_SS
        cmp #C1_SS2
        beq .sequence           ; SS2
        cmp #C1_SS3
        beq .sequence           ; SS3
        ldx #STATE_STRING
        cmp #C1_DCS
        beq .sequence           ; DCS
        cmp #C1_OSC
        bcs .high               ; OSC and up
        cmp #ASCII_SPACE
        bcc .dropped            ; other control codes: dropped
        cmp #ASCII_DELETE
        bcs .dropped            ; DEL, $80-$9c: dropped
        tax
        lda ascii_to_pet,x      ; ASCII
        beq .dropped            ; (nothing in PETSCII)
        jmp emit                ; (and return from there)
.high   cmp #LATIN1_FIRST
        bcc .sequence           ; OSC, PM, APC: strings up to ST
        ldx #ASCII_BACKSLASH
        cmp #LATIN1_POUND
        beq .latin1             ; the pound sign
        ldx #ASCII_SPACE
        cmp #LATIN1_SPACE
        beq .latin1             ; the no-break space: a blank
        lda #PET_QUESTION       ; any other: PETSCII lacks it
        jmp emit                ; (and return from there)
.latin1 lda ascii_to_pet,x
        jmp emit                ; (and return from there)
.sequence
        stx rd_state            ; skipped from here
.dropped
        rts

form_id     !raw "FORM"
ftxt_id     !raw "FTXT"
chrs_id     !raw "CHRS"
m_not_ftxt  !pet "not an iff ftxt file.", PET_RETURN, 0
LENGTH_MAX_BYTE = $ff

; the module's variables follow its code and tables (build.sh puts
; module_code_end after them)
rd_state = module_code_end      ; what the text being read is (STATE_...)
rd_head = rd_state+1            ; HEADER_LEN: the header, a chunk's head
rd_index = rd_head+HEADER_LEN   ; where in it
rd_left = rd_index+1            ; 3: the chunk's bytes still to read
rd_pad  = rd_left+3             ; 1: a pad byte follows it
rd_text = rd_pad+1              ; 1: it is a CHRS chunk
rd_byte = rd_text+1             ; the byte read
module_end = rd_byte+1
;@@ writer
* = WRITER_AREA
        !byte MODULE_WRITER, FORMAT_FTXT ; the writer for IFF FTXT,
        !word emit, program_vars_end ; made for this CONV
        jmp iff_writer          ; one character
        jmp iff_start           ; the start of the file (each pass)
        jmp iff_end             ; its end

FORM_EXTRA      = 12            ; the FORM's length: "FTXT", the CHRS chunk's
                                ; ID and length, the text, the pad byte

; Does:  The start of an FTXT file: in the first pass nothing; in the
;        second, the header, with the text's length measured in the first:
;        "FORM", its length, "FTXT", "CHRS", the text's length.
; Wants: counting; wr_count (the text's length, from the first pass).
; Gives: The header written; wr_count = 0 again.
!zone iff_start
iff_start
        lda counting
        bne .measure            ; the first pass: only measuring
        ldx #0
        jsr out_id              ; "FORM"
        lda wr_count            ; its length: the text's, the pad, 12
        and #1
        clc
        adc #FORM_EXTRA
        adc wr_count
        sta wr_length
        lda wr_count+1
        adc #0
        sta wr_length+1
        lda wr_count+2
        adc #0
        sta wr_length+2
        jsr out_length          ; written
        ldx #ftxt_id-form_id
        jsr out_id              ; "FTXT"
        ldx #chrs_id-form_id
        jsr out_id              ; "CHRS"
        lda wr_count
        sta wr_length
        lda wr_count+1
        sta wr_length+1
        lda wr_count+2
        sta wr_length+2
        jsr out_length          ; the text's length
.measure
        lda #0                  ; counted again
        sta wr_count
        sta wr_count+1
        sta wr_count+2
        rts

; Does:  Writes a 4-byte ID ("FORM", "FTXT", "CHRS").
; Wants: X = its place after form_id.
; Gives: It written.
!zone out_id
out_id  lda #ID_LEN
        sta wr_left
        ; byte by byte
.next_byte
        lda form_id,x
        stx wr_index
        jsr out_byte            ; written
        ldx wr_index
        inx
        dec wr_left
        bne .next_byte          ; more
        rts

; Does:  Writes a length as a big-endian 32-bit number (its high byte 0).
; Wants: wr_length (3 bytes).
; Gives: It written.
out_length
        lda #0
        jsr out_byte            ; the highest byte
        lda wr_length+2
        jsr out_byte            ; the next
        lda wr_length+1
        jsr out_byte            ; the next
        lda wr_length
        jmp out_byte            ; the lowest (and return from there)

; Does:  The writer for IFF FTXT: writes a PETSCII character as Latin-1
;        text, counting it: RETURN is LF, the pound sign Latin-1's.
; Wants: A = the character.
; Gives: Its byte written (see out_byte); wr_count one more.
!zone iff_writer
iff_writer
        cmp #PET_RETURN
        bne .character          ; not the end of a line
        lda #ASCII_LF
        bne .write              ; (always taken)
.character
        tax
        lda pet_to_ascii,x
        beq .done               ; nothing in ASCII: dropped
        cmp #ASCII_BACKSLASH
        bne .write              ; not the pound sign
        lda #LATIN1_POUND       ; Latin-1's
.write  inc wr_count            ; one more
        bne .counted            ; no carry
        inc wr_count+1
        bne .counted            ; no carry
        inc wr_count+2
.counted
        jmp out_byte            ; (and return from there)
.done   rts

; Does:  The end of an FTXT file: a pad byte if the text's length is odd.
; Wants: wr_count.
; Gives: The pad byte written, if need be.
!zone iff_end
iff_end lda wr_count
        and #1
        beq .done               ; even
        lda #0
        jmp out_byte            ; the pad byte (and return from there)
.done   rts

form_id     !raw "FORM"
ftxt_id     !raw "FTXT"
chrs_id     !raw "CHRS"

; the module's variables follow its code and tables (build.sh puts
; module_code_end after them)
wr_count = module_code_end      ; 3: the text's bytes
wr_length = wr_count+3          ; 3: a length to write
wr_left = wr_length+3           ; an ID's bytes still to write
wr_index = wr_left+1            ; where in it
module_end = wr_index+1
