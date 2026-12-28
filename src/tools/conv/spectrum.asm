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
; CONV's Spectrum modules: conv.r.spectrum, conv.w.spectrum (in_option
; and out_option: SPECTRUM_TEXT or SPECTRUM_TASWORD).
;
; The ZX Spectrum's text is ASCII, but $5e is the up-arrow, $60 the pound
; sign and $7f the copyright sign; $80-$8f are block graphics, $90-$a4
; the user's graphics, $a5-$ff keywords; RETURN (13) ends a line. Its
; control codes INK, PAPER, FLASH, BRIGHT, INVERSE and OVER have a number
; after them, AT and TAB two, and 14 comes before a number's 5 bytes.
; Reading: INK is a colour code, INVERSE reverse (PAPER and the others
; are dropped); block graphics are PETSCII's (some reversed), the user's
; "?", a keyword is its letters with the blanks a listing shows. Writing:
; colour codes become INK, reverse INVERSE, what the Spectrum has not "?".
; A Tasword Two file is text in lines of 64 characters without RETURNs
; (320 lines at most): read, each is a line without its blanks at the end
; (blank lines at the end go); written, lines are padded with blanks, and
; a longer one goes on in the next, cut at its last blank.
;
; Each section below is a module of its own: build.sh assembles the
; "common" section with the "reader" or the "writer" one, after the
; symbols of conv.prg, into conv.r.NAME or conv.w.NAME (see conv.asm).
;======================================================================
;@@ common
SP_NUMBER       = $0e           ; a number's 5 bytes follow
SP_INK          = $10           ; INK, PAPER, FLASH, BRIGHT, INVERSE, OVER:
SP_INVERSE      = $14           ; a number follows
SP_OVER         = $15
SP_AT           = $16           ; AT and TAB: two numbers follow
SP_TAB          = $17
SP_POUND        = $60           ; the pound sign
SP_COPYRIGHT    = $7f           ; the copyright sign
SP_GRAPHICS     = $80           ; block graphics: $80 + the quarters set
SP_UDG          = $90           ; the user's graphics
TASWORD_WIDTH   = 64            ; characters on a line of Tasword Two
;@@ reader
* = READER_AREA
        !byte MODULE_READER, FORMAT_SPECTRUM ; the reader for the Spectrum,
        !word emit, program_vars_end ; made for this CONV
        jmp spectrum_reader     ; read all of the source

ZX_INVERSE      = %10000000     ; (rd_inverse when reversed)
SP_FIRST_TOKEN  = $a5           ; the first keyword, RND
SP_COLOURS      = 8             ; INK 0-7 (8 and 9 are not colours)
NUMBER_LEN      = 5
AT_LEN          = 2
PATTERN_ALL     = %00001111     ; a block graphic's quarters
TOKEN_LEAD      = 1             ; a keyword's blanks: one before it,
TOKEN_TRAIL     = 2             ; one after it
PET_POUND       = $5c

token_ptr       = screen_ptr    ; (shared pointer) a keyword

; Does:  The reader for the ZX Spectrum: its text (see text_byte), or a
;        Tasword Two file (see tasword_reader).
; Wants: The source open (in_byte); in_option (0: text, else Tasword).
; Gives: The text emitted as PETSCII.
!zone spectrum_reader
spectrum_reader
        lda #PET_RETURN
        sta rd_last             ; as at the start of a line
        lda #0
        sta rd_inverse
        sta rd_skip
        sta rd_cr
        lda in_option
        beq .next_byte          ; text
        jmp tasword_reader      ; Tasword (and return from there)
        ; one byte after another until the file ends
.next_byte
        jsr in_byte             ; the next byte
        bcs .end_of_file        ; the end of the file
        jsr text_byte           ; pass it on
        jmp .next_byte          ; on to the next
.end_of_file
        jmp reverse_ends        ; reverse ends with the file (and return)

; Does:  Takes one byte of Spectrum text: CR, LF or CR LF end a line; INK
;        gives a colour code, INVERSE reversed text, the other colour
;        controls are dropped with their numbers; AT and the Spectrum's TAB
;        are dropped with their two numbers, a number's 5 bytes are
;        skipped; ASCII's TAB goes to the next tab stop; other controls are
;        dropped; characters go to spectrum_char.
; Wants: A = the byte; rd_skip, rd_cr, rd_inverse.
; Gives: What it stands for emitted; rd_skip, rd_cr, rd_inverse.
!zone text_byte
text_byte
        ldx rd_skip
        beq .byte               ; not one to skip
        dec rd_skip             ; a control's numbers, a number: skipped
        rts
.byte   ldx rd_cr               ; X: a CR was before it
        ldy #0
        sty rd_cr
        cmp #ASCII_CR
        bne .not_cr             ; not a CR
        lda #1
        sta rd_cr               ; (an LF after it is part of the line end)
        jmp new_line            ; the line ends (and return from there)
.not_cr cmp #ASCII_LF
        bne .not_lf             ; not an LF
        txa
        bne .done               ; CR LF: the CR has ended the line
        jmp new_line            ; the line ends (and return from there)
.not_lf cmp #SP_INK
        bcc .not_control        ; below INK
        cmp #SP_OVER+1
        bcs .not_control        ; above OVER
        sta rd_byte             ; INK ... OVER: the number after it
        jsr in_byte             ; the number
        bcs .done               ; none: the file has ended
        ldx rd_byte
        cpx #SP_INVERSE
        beq .inverse            ; INVERSE
        cpx #SP_INK
        bne .done               ; PAPER, FLASH, BRIGHT, OVER: dropped
        cmp #SP_COLOURS
        bcs .done               ; INK 8, INK 9: dropped
        tax
        lda spectrum_pet_colours,x
        jmp emit                ; its colour code (and return from there)
.inverse
        tax
        beq .normal             ; INVERSE 0
        lda #ZX_INVERSE         ; INVERSE 1
.normal sta rd_inverse
        rts
.not_control
        cmp #SP_AT
        beq .two_numbers        ; AT
        cmp #SP_TAB
        bne .not_at             ; not TAB
.two_numbers
        lda #AT_LEN
        sta rd_skip             ; their two numbers are skipped
        rts
.not_at cmp #SP_NUMBER
        bne .not_number         ; not a number
        lda #NUMBER_LEN
        sta rd_skip             ; its 5 bytes are skipped
        rts
.not_number
        cmp #ASCII_TAB
        bne .not_tab            ; not a TAB
        jmp expand_tab          ; blanks to the next tab stop (and return)
.not_tab
        cmp #ASCII_SPACE
        bcc .done               ; other control codes: dropped
        jmp spectrum_char       ; a character (and return from there)
.done   rts

; Does:  Ends a line of Spectrum text: reverse and INVERSE end with it.
; Wants: Nothing.
; Gives: rd_inverse = 0; RETURN emitted (see line_ends).
new_line
        lda #0
        sta rd_inverse
        jmp line_ends           ; (and return from there)

; Does:  Reads a Tasword Two file: lines of 64 characters, each given by
;        tasword_line. Blank lines at the end are dropped.
; Wants: The source open (in_byte).
; Gives: The text emitted as PETSCII.
!zone tasword_reader
tasword_reader
        lda #0
        sta rd_pending
        ; one line after another
.next_line
        ldy #0
        ; its characters, one after another
.read_char
        sty rd_len
        jsr in_byte             ; the next
        bcs .end_of_file        ; the end of the file
        ldy rd_len
        sta rd_line,y
        iny
        cpy #TASWORD_WIDTH
        bne .read_char          ; more on the line
        sty rd_len
        jsr tasword_line        ; pass it on
        jmp .next_line          ; on to the next
.end_of_file
        lda rd_len
        beq .done               ; no more
        jmp tasword_line        ; a last line, shorter (and return from there)
.done   rts                     ; (blank lines at the end are dropped)

; Does:  Passes on a Tasword line without its blanks at the end; a blank
;        line only when one that is not blank follows.
; Wants: rd_line, rd_len (its characters); rd_pending.
; Gives: The line emitted, with any blank lines before it; rd_pending.
!zone tasword_line
tasword_line
        ldy rd_len
        ; from its end back to a character that is not a blank
.back   tya
        beq .blank_line         ; the start: all blanks
        lda rd_line-1,y
        cmp #ASCII_SPACE
        bne .text               ; not a blank: the text ends here
        dey
        jmp .back               ; further back
.blank_line
        inc rd_pending          ; a blank line counts if text follows
        rts
.text   sty rd_len
        ; the blank lines before it
.pending
        lda rd_pending
        beq .chars              ; none (left)
        jsr line_ends           ; an empty line
        dec rd_pending
        jmp .pending            ; the next
.chars  ldy #0
        ; its characters, one after another
.next_char
        sty rd_index
        lda rd_line,y
        cmp #ASCII_SPACE
        bcc .skip               ; a control code: dropped
        jsr spectrum_char       ; a character
.skip   ldy rd_index
        iny
        cpy rd_len
        bne .next_char          ; more
        jmp line_ends           ; the line ends (and return from there)

; Does:  Passes on one of the Spectrum's characters: ASCII, the pound sign,
;        "?" for the copyright sign and the user's graphics, the block
;        graphics, and keywords with their letters.
; Wants: A = the character (from $20 up); rd_inverse (not 0: reversed).
; Gives: It emitted as PETSCII.
!zone spectrum_char
spectrum_char
        cmp #SP_GRAPHICS
        bcs .high               ; from $80 up
        cmp #SP_POUND
        bne .not_pound          ; not the pound sign
        lda #PET_POUND
        bne .put                ; (always taken)
.not_pound
        cmp #SP_COPYRIGHT
        bne .ascii              ; not the copyright sign
        lda #PET_QUESTION       ; PETSCII has none
        bne .put                ; (always taken)
.ascii  tax
        lda ascii_to_pet,x      ; the rest as ASCII
.put    ldx rd_inverse
        jmp put                 ; (and return from there)
.high   cmp #SP_UDG
        bcs .not_graphic        ; from $90 up
        and #PATTERN_ALL
        jmp put_pattern         ; a block graphic (and return from there)
.not_graphic
        cmp #SP_FIRST_TOKEN
        bcs .token              ; a keyword
        lda #PET_QUESTION       ; one of the user's graphics
        ldx rd_inverse
        jmp put                 ; (and return from there)
.token  sbc #SP_FIRST_TOKEN     ; (carry is set) its number
        ldx #<spectrum_tokens
        stx token_ptr
        ldx #>spectrum_tokens
        stx token_ptr+1
        jmp put_token           ; its letters (and return from there)

; Does:  Passes on a PETSCII character, reversed or not (RVS ON and RVS OFF
;        as needed).
; Wants: A = the character; X = 0 for normal, else reversed; in_rvs.
; Gives: It emitted; rd_last = it.
!zone put
put     sta rd_last
        txa
        beq .normal             ; not reversed
        lda in_rvs
        bne .emit               ; reversed already
        lda #1
        sta in_rvs
        lda #PET_RVS_ON
        jsr emit                ; reversed from here
        jmp .emit               ; then the character
.normal jsr reverse_ends        ; reversed up to here
.emit   lda rd_last
        jmp emit                ; (and return from there)

; Does:  Passes on a block graphic: PETSCII has seven of them, the others
;        are those reversed.
; Wants: A = the pattern (0-15); rd_inverse (not 0: reversed).
; Gives: It emitted (see put).
!zone put_pattern
put_pattern
        tax
        lda rd_inverse
        ldy pattern_rvs,x
        beq .same               ; PETSCII has it
        eor #ZX_INVERSE         ; one of them reversed
.same   sta rd_work
        lda pattern_pet,x
        ldx rd_work
        jmp put                 ; (and return from there)

; Does:  Passes on a keyword's letters, with the blanks a listing has
;        around it: one before it unless a blank or the start of a line is
;        there, one after it.
; Wants: A = its number in the table at token_ptr (0 for its first);
;        rd_inverse (not 0: reversed); rd_last.
; Gives: It emitted (see put).
!zone put_token
put_token
        tax
        ; skip the keywords before it
.skip_token
        cpx #0
        beq .found              ; there
        ldy #0
        ; up to the character with bit 7 set
.skip_char
        iny
        lda (token_ptr),y
        bpl .skip_char          ; not the last
        iny
        tya                     ; the next keyword starts after it
        clc
        adc token_ptr
        sta token_ptr
        bcc .next_token         ; no carry into the high byte
        inc token_ptr+1
.next_token
        dex
        jmp .skip_token         ; on to the next
.found  ldy #0
        lda (token_ptr),y
        sta rd_blanks           ; the blanks it has around it
        and #TOKEN_LEAD
        beq .text               ; none before it
        lda rd_last
        cmp #PET_SPACE
        beq .text               ; a blank is there already
        cmp #PET_RETURN
        beq .text               ; the start of a line
        lda #PET_SPACE
        ldx rd_inverse
        jsr put                 ; a blank before it
.text   ldy #1
        ; its characters, one after another
.next_char
        sty rd_pos
        lda (token_ptr),y
        and #ASCII_BITS
        tax
        lda ascii_to_pet,x
        ldx rd_inverse
        jsr put                 ; one character
        ldy rd_pos
        lda (token_ptr),y
        bmi .last               ; that was the last
        iny
        jmp .next_char          ; the next
.last   lda rd_blanks
        and #TOKEN_TRAIL
        beq .done               ; no blank after it
        lda #PET_SPACE
        ldx rd_inverse
        jmp put                 ; a blank after it (and return from there)
.done   rts

; Does:  Ends a line: reverse ends, RETURN.
; Wants: Nothing.
; Gives: RVS OFF if need be, then RETURN, emitted; rd_last = RETURN.
line_ends
        jsr reverse_ends        ; reverse ends with it
        lda #PET_RETURN
        sta rd_last
        jmp emit                ; (and return from there)

; the module's variables follow its code and tables (build.sh puts
; module_code_end after them)
rd_byte = module_code_end       ; the control being read
rd_skip = rd_byte+1             ; bytes still to skip
rd_cr   = rd_skip+1             ; 1: the byte before was a CR
rd_inverse = rd_cr+1            ; not 0: INVERSE 1
rd_last = rd_inverse+1          ; the last character passed on
rd_blanks = rd_last+1           ; the keyword's blanks (TOKEN_...)
rd_pos  = rd_blanks+1           ; where in the keyword
rd_pending = rd_pos+1           ; blank Tasword lines not passed on yet
rd_len  = rd_pending+1          ; the Tasword line's length
rd_index = rd_len+1             ; where in it
rd_work = rd_index+1            ; a work byte
rd_line = rd_work+1             ; TASWORD_WIDTH: the Tasword line
module_end = rd_line+TASWORD_WIDTH
;@@ writer
* = WRITER_AREA
        !byte MODULE_WRITER, FORMAT_SPECTRUM ; the writer for the Spectrum,
        !word emit, program_vars_end ; made for this CONV
        jmp spectrum_writer     ; one character
        jmp spectrum_start      ; the start of the file (each pass)
        jmp spectrum_end        ; its end

QUADRANTS       = 7             ; in quadrant_chars
COLOURS         = 16
TASWORD_LINES   = 320           ; at most
ASCII_POUND     = $5c           ; where ASCII has the backslash: the pound sign
ASCII_GRAVE     = $60           ; the Spectrum has no grave accent

; Does:  The start of a Spectrum file: no INVERSE, no Tasword lines yet.
; Wants: Nothing.
; Gives: out_rvs, wr_len, wr_lines = 0.
spectrum_start
        lda #0
        sta out_rvs
        sta wr_len
        sta wr_lines
        sta wr_lines+1
        rts

; Does:  The end of a Spectrum file: Tasword's last line, if it has no
;        RETURN.
; Wants: out_option; wr_len.
; Gives: The line written, if there is one.
!zone spectrum_end
spectrum_end
        lda out_option
        beq .done               ; text: nothing more
        lda wr_len
        beq .done               ; no line is open
        jmp end_line            ; the last line (and return from there)
.done   rts

; Does:  The writer for the Spectrum: writes a PETSCII character as the
;        Spectrum's (Tasword's, if asked): RETURN is CR, RVS ON and OFF are
;        INVERSE 1 and 0, a colour is INK; other controls are dropped.
; Wants: A = the character; out_option (0: text, else Tasword); out_rvs.
; Gives: Its bytes written (see out_byte); out_rvs.
!zone spectrum_writer
spectrum_writer
        ldx out_option
        beq .text               ; text
        jmp tasword_writer      ; Tasword (and return from there)
.text   cmp #PET_RETURN
        bne .not_return         ; not the end of a line
        jsr inverse_off         ; INVERSE ends with the line
        lda #ASCII_CR
        jmp out_byte            ; (and return from there)
.not_return
        cmp #PET_RVS_ON
        bne .not_rvs_on         ; not RVS ON
        lda out_rvs
        bne .done               ; INVERSE 1 already
        lda #1
        sta out_rvs
        lda #SP_INVERSE
        jsr out_byte            ; INVERSE
        lda #1
        jmp out_byte            ; 1 (and return from there)
.not_rvs_on
        cmp #PET_RVS_OFF
        bne .not_rvs_off        ; not RVS OFF
        jmp inverse_off         ; INVERSE 0 (and return from there)
.not_rvs_off
        ldx #COLOURS-1
        ; a colour code? last first
.colour cmp pet_colours,x
        beq .ink                ; this colour
        dex
        bpl .colour             ; the next
        jsr spectrum_byte       ; the character
        bcs .done               ; the Spectrum has none
        jmp out_byte            ; (and return from there)
.ink    stx wr_work
        lda #SP_INK
        jsr out_byte            ; INK
        ldx wr_work
        lda pet_colour_ink,x
        jmp out_byte            ; the colour (and return from there)
.done   rts

; Does:  Writes INVERSE 0, if INVERSE 1 was written.
; Wants: out_rvs.
; Gives: out_rvs = 0.
!zone inverse_off
inverse_off
        lda out_rvs
        beq .done               ; it was not
        lda #0
        sta out_rvs
        lda #SP_INVERSE
        jsr out_byte            ; INVERSE
        lda #0
        jmp out_byte            ; 0 (and return from there)
.done   rts

; Does:  Turns a PETSCII character into the Spectrum's (with a "?" for any
;        it lacks).
; Wants: A = the character.
; Gives: Carry clear and A = the Spectrum's; carry set for a control code.
!zone spectrum_byte
spectrum_byte
        jsr norm_pet            ; the usual code
        ldx #QUADRANTS-1
        ; a block graphic? last first
.quadrant
        cmp quadrant_chars,x
        beq .graphic            ; this one
        dex
        bpl .quadrant           ; the next
        tax
        lda pet_to_ascii,x      ; the others as ASCII
        beq .none               ; a control code
        cmp #ASCII_POUND
        bne .not_pound          ; not the pound sign
        lda #SP_POUND           ; the Spectrum's
        bne .done               ; (always taken)
.not_pound
        cmp #ASCII_GRAVE
        bne .done               ; not the grave accent
        lda #PET_QUESTION       ; (the Spectrum has none; "?" is the same in ASCII)
.done   clc                     ; report: a character
        rts
.graphic
        lda quadrant_patterns,x
        ora #SP_GRAPHICS        ; $80 + its quarters
        clc                     ; report: a character
        rts
.none   sec                     ; report: none
        rts

; Does:  Writes a character to a Tasword Two file: lines of 64 characters,
;        a longer line cut at its last blank (or at 64 if it has none after
;        its first character).
; Wants: A = a PETSCII character; wr_line, wr_len.
; Gives: The line made longer, or written (see write_line).
!zone tasword_writer
tasword_writer
        cmp #PET_RETURN
        bne .character          ; not the end of a line
        jmp end_line            ; the line ends (and return from there)
.character
        jsr spectrum_byte       ; as the Spectrum's
        bcs .done               ; a control code: dropped
        sta wr_byte
        lda wr_len
        cmp #TASWORD_WIDTH
        bne .add                ; there is room on the line
        lda wr_byte
        cmp #ASCII_SPACE
        bne .cut                ; not a blank
        jmp end_line            ; a blank: the line ends there (and return)
.cut    ldy #TASWORD_WIDTH-1
        ; back to the line's last blank
.find_blank
        lda wr_line,y
        cmp #ASCII_SPACE
        beq .blank              ; this one
        dey
        bne .find_blank         ; further back (not to the first character)
        jsr end_line            ; none: the line is cut at 64
        jmp .add                ; and this character starts the next
.blank  sty wr_len              ; the line up to the blank
        jsr write_line          ; written
        ldy wr_len
        iny
        ldx #0
        ; the rest moves to the start of the next
.move   cpy #TASWORD_WIDTH
        beq .moved              ; all of it
        lda wr_line,y
        sta wr_line,x
        inx
        iny
        bne .move               ; (always taken) the next
.moved  stx wr_len
.add    ldy wr_len
        lda wr_byte
        sta wr_line,y
        inc wr_len
.done   rts

; Does:  Ends the Tasword line being made: writes it, and starts an empty
;        one.
; Wants: wr_line, wr_len.
; Gives: The line written; wr_len = 0.
end_line
        jsr write_line          ; write it
        lda #0
        sta wr_len              ; the next is empty
        rts

; Does:  Writes the Tasword line being made, padded with blanks to 64.
;        The 321st line ends the program: Tasword holds 320.
; Wants: wr_line, wr_len; wr_lines.
; Gives: 64 bytes written; wr_lines one more.
!zone write_line
write_line
        lda wr_lines
        cmp #<TASWORD_LINES
        bne .count              ; fewer than 320 so far
        lda wr_lines+1
        cmp #>TASWORD_LINES
        beq .too_long           ; 320 already
.count  inc wr_lines
        bne .write              ; no carry into the high byte
        inc wr_lines+1
.write  ldy #0
        ; its characters, then blanks, one after another
.next_char
        sty wr_index
        lda #ASCII_SPACE        ; a blank,
        cpy wr_len
        bcs .put                ; after the text
        lda wr_line,y           ; or the text
.put    jsr out_byte            ; write it
        ldy wr_index
        iny
        cpy #TASWORD_WIDTH
        bne .next_char          ; more
        rts
.too_long
        ldx #<m_too_long
        ldy #>m_too_long
        jsr print               ; say so
        jmp quit                ; and leave (conv.tmp is deleted)

; Does:  Gives a PETSCII character's usual code: $60-$7f are $c0-$df
;        again, $e0-$fe are $a0-$be, and pi ($ff) is $de.
; Wants: A = the character.
; Gives: A = its usual code.
!zone norm_pet
norm_pet
        cmp #PET_GRAPHIC_RANGE
        bcc .same               ; below $60
        cmp #PET_CONTROL_RANGE_2
        bcs .high               ; $80 and up
        adc #PET_HIGH_RANGE-PET_GRAPHIC_RANGE ; $60-$7f: $c0-$df (carry is clear)
        rts
.high   cmp #PET_PI
        beq .pi_sign            ; pi
        cmp #PET_UPPER_GRAPHICS
        bcc .same               ; below $e0
        sbc #PET_UPPER_GRAPHICS-PET_SHIFTED_RANGE ; $e0-$fe: $a0-$be (carry is set)
        rts
.pi_sign
        lda #PET_PI_USUAL
.same   rts

m_too_long  !pet "too long for tasword: at most", PET_RETURN
            !pet "320 lines.", PET_RETURN, 0

; the module's variables follow its code and tables (build.sh puts
; module_code_end after them)
out_rvs = module_code_end       ; INVERSE 1 was written
wr_byte = out_rvs+1             ; the character being written
wr_len  = wr_byte+1             ; the Tasword line's length
wr_lines = wr_len+1             ; 2: Tasword lines written
wr_index = wr_lines+2           ; where in the line
wr_work = wr_index+1            ; a work byte
wr_line = wr_work+1             ; TASWORD_WIDTH: the Tasword line being made
module_end = wr_line+TASWORD_WIDTH
