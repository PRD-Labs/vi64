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
; CONV's ZX81 and ZX80 modules: conv.r.zx81, conv.w.zx81 (in_option and
; out_option: ZX_ZX81 or ZX_ZX80).
;
; Text in the characters of the ZX81 or the ZX80: capitals, digits, some
; punctuation, block graphics, each also in inverse video (bit 7); NEWLINE
; (118) ends a line, and codes 64-66 (the ZX81) and from 192 or 212 up
; are keywords. Reading: inverse video is RVS ON ... RVS OFF, the block
; graphics are PETSCII's (some reversed), a keyword is its letters with
; the blanks a listing shows, and on the ZX81 the 5 bytes of a number in
; a line of BASIC are skipped. Writing: small letters become capitals,
; what the ZX has not is "?".
;
; Each section below is a module of its own: build.sh assembles the
; "common" section with the "reader" or the "writer" one, after the
; symbols of conv.prg, into conv.r.NAME or conv.w.NAME (see conv.asm).
;======================================================================
;@@ common
ZX_NEWLINE      = 118
ZX_INVERSE      = %10000000     ; inverse video
ZX_CHAR_BITS    = %00111111     ; the character, without it
ZX_TOKEN_BIT    = %01000000     ; set in keywords (and controls)
;@@ reader
* = READER_AREA
        !byte MODULE_READER, FORMAT_ZX81 ; the reader for the ZX81 and ZX80,
        !word emit, program_vars_end ; made for this CONV
        jmp zx81_reader         ; read all of the source

ZX81_NUMBER     = 126           ; the 5 bytes of a number follow
NUMBER_LEN      = 5
PATTERNS        = 16            ; values below this in the tables are block graphics
TOKEN_LEAD      = 1             ; a keyword's blanks: one before it,
TOKEN_TRAIL     = 2             ; one after it
ZX81_FIRST_FUNCTION = 64        ; the ZX81's keywords: RND, INKEY$, PI,
ZX81_FUNCTIONS  = 3
ZX81_FIRST_TOKEN= 192           ; and from 192 up
ZX80_FIRST_TOKEN= 212           ; the ZX80's: from 212 up

token_ptr       = screen_ptr    ; (shared pointer) a keyword

; Does:  The reader for the ZX81's or the ZX80's text (its own character
;        set): NEWLINE ends a line; bit 7 is inverse video (given as RVS ON
;        ... RVS OFF); block graphics are kept as PETSCII's; keywords are
;        given by their letters; a number's 5 bytes (ZX81) are skipped;
;        other controls are dropped.
; Wants: The source open (in_byte); in_option (0: ZX81, else ZX80).
; Gives: The text emitted as PETSCII.
!zone zx81_reader
zx81_reader
        lda #PET_RETURN
        sta rd_last             ; as at the start of a line
        lda #0
        sta rd_skip
        ; one byte after another until the file ends
.next_byte
        jsr in_byte             ; the next byte
        bcs .end_of_file        ; the end of the file
        ldx rd_skip
        beq .byte               ; not one to skip
        dec rd_skip             ; a number's: skipped
        jmp .next_byte          ; on to the next
.byte   cmp #ZX_NEWLINE
        bne .not_newline        ; not the end of a line
        jsr line_ends           ; the line ends
        jmp .next_byte          ; on to the next
.not_newline
        ldx in_option
        bne .not_number         ; the ZX80 has no numbers in its lines
        cmp #ZX81_NUMBER
        bne .not_number         ; not a number
        lda #NUMBER_LEN
        sta rd_skip             ; its 5 bytes are skipped
        jmp .next_byte          ; on to the next
.not_number
        sta rd_byte
        and #ZX_TOKEN_BIT
        bne .token              ; a keyword, or a control
        lda rd_byte
        and #ZX_INVERSE
        sta rd_inverse          ; in inverse video or not
        lda rd_byte
        and #ZX_CHAR_BITS
        tax
        lda zx81_chars,x        ; the ZX81's character
        ldy in_option
        beq .char               ; the ZX81
        lda zx80_chars,x        ; the ZX80's
.char   cmp #PATTERNS
        bcs .petscii            ; a PETSCII character
        jsr put_pattern         ; a block graphic
        jmp .next_byte          ; on to the next
.petscii
        ldx rd_inverse
        jsr put                 ; passed on
        jmp .next_byte          ; on to the next
.token  jsr token_number        ; which keyword?
        bcs .next_byte          ; none: a control, dropped
        ldx #0
        stx rd_inverse          ; (keywords are not in inverse video)
        jsr put_token           ; its letters
        jmp .next_byte          ; on to the next
.end_of_file
        jmp reverse_ends        ; reverse ends with the file (and return)

; Does:  Tells which keyword a byte is, in the ZX81's or the ZX80's table.
; Wants: rd_byte; in_option.
; Gives: Carry clear, A = its number in the table and token_ptr = the
;        table; carry set if it is none.
!zone token_number
token_number
        lda in_option
        bne .zx80               ; the ZX80's keywords
        lda #<zx81_tokens
        sta token_ptr
        lda #>zx81_tokens
        sta token_ptr+1
        lda rd_byte
        cmp #ZX81_FIRST_TOKEN
        bcs .high               ; from 192 up: after RND, INKEY$ and PI
        sec
        sbc #ZX81_FIRST_FUNCTION
        cmp #ZX81_FUNCTIONS
        rts                     ; RND, INKEY$, PI (carry clear), or none (set)
.high   sbc #ZX81_FIRST_TOKEN-ZX81_FUNCTIONS ; (carry is set)
        clc                     ; report: a keyword
        rts
.zx80   lda #<zx80_tokens
        sta token_ptr
        lda #>zx80_tokens
        sta token_ptr+1
        lda rd_byte
        sec
        sbc #ZX80_FIRST_TOKEN
        bcc .none               ; below 212: none
        clc                     ; report: a keyword
        rts
.none   sec                     ; report: none
        rts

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
rd_byte = module_code_end       ; the byte being read
rd_skip = rd_byte+1             ; bytes of a number still to skip
rd_inverse = rd_skip+1          ; not 0: the character is in inverse video
rd_last = rd_inverse+1          ; the last character passed on
rd_blanks = rd_last+1           ; the keyword's blanks (TOKEN_...)
rd_pos  = rd_blanks+1           ; where in the keyword
rd_work = rd_pos+1              ; a work byte
module_end = rd_work+1
;@@ writer
* = WRITER_AREA
        !byte MODULE_WRITER, FORMAT_ZX81 ; the writer for the ZX81 and ZX80,
        !word emit, program_vars_end ; made for this CONV
        jmp zx81_writer         ; one character
        jmp zx81_start          ; the start of the file (each pass)
        jmp do_nothing          ; its end

QUADRANTS       = 8             ; in quadrant_chars
PATTERN_ALL     = %00001111     ; all four quarters
PET_CHECKER     = $a6           ; PETSCII's grey
PET_CHECKER_LOW = $a8           ; and its lower half

; Does:  The start of a ZX81 or ZX80 file: no inverse video.
; Wants: Nothing.
; Gives: out_rvs = 0.
zx81_start
        lda #0
        sta out_rvs
        rts

; Does:  The writer for the ZX81 and the ZX80: writes a PETSCII character
;        as theirs: RETURN is NEWLINE, RVS ON and OFF set bit 7, block
;        graphics and greys as theirs, the rest through ASCII (small
;        letters become capitals); what they lack is "?", controls are
;        dropped.
; Wants: A = the character; out_option (0: ZX81, else ZX80); out_rvs.
; Gives: Its byte written (see out_byte); out_rvs.
!zone zx81_writer
zx81_writer
        cmp #PET_RETURN
        bne .not_return         ; not the end of a line
        lda #0
        sta out_rvs             ; reverse ends with the line
        lda #ZX_NEWLINE
        jmp out_byte            ; NEWLINE (and return from there)
.not_return
        cmp #PET_RVS_ON
        bne .not_rvs_on         ; not RVS ON
        lda #1
        sta out_rvs             ; inverse video from here
        rts
.not_rvs_on
        cmp #PET_RVS_OFF
        bne .character          ; not RVS OFF
        lda #0
        sta out_rvs             ; normal from here
        rts
.character
        jsr norm_pet            ; the usual code
        cmp #PET_SHIFTED_SPACE
        bne .not_shifted_space  ; not SHIFT+space
        lda #PET_SPACE          ; a blank
.not_shifted_space
        ldx #QUADRANTS-1
        ; a block graphic (or the blank)? last first
.quadrant
        cmp quadrant_chars,x
        beq .graphic            ; this one
        dex
        bpl .quadrant           ; the next
        ldx #0
        cmp #PET_CHECKER
        beq .grey               ; grey
        inx
        cmp #PET_CHECKER_LOW
        beq .grey               ; grey below
        tax                     ; any other: as ASCII
        lda pet_to_ascii,x
        beq .done               ; a control code: dropped
        sec
        sbc #ASCII_SPACE
        tax
        lda ascii_to_zx81,x     ; the ZX81's
        ldy out_option
        beq .inverse            ; the ZX81
        lda ascii_to_zx80,x     ; the ZX80's
        jmp .inverse            ; in inverse video?
.grey   lda out_option          ; zx_greys + 2 * the ZX + X
        asl
        stx wr_work
        ora wr_work
        tax
        lda zx_greys,x
.inverse
        ldx out_rvs
        beq .write              ; normal
        ora #ZX_INVERSE         ; inverse video
.write  jmp out_byte            ; (and return from there)
.graphic
        lda quadrant_patterns,x ; its quarters,
        ldx out_rvs
        beq .pattern            ; not reversed
        eor #PATTERN_ALL        ; the others when reversed
.pattern
        tax
        lda pattern_zx81,x      ; the ZX81's
        ldy out_option
        beq .write              ; the ZX81
        lda pattern_zx80,x      ; the ZX80's
        jmp out_byte            ; (and return from there)
.done   rts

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

; the module's variables follow its code and tables (build.sh puts
; module_code_end after them)
out_rvs = module_code_end       ; in inverse video
wr_work = out_rvs+1             ; a work byte
module_end = wr_work+1
