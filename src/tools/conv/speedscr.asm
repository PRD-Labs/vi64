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
; CONV's SpeedScript modules: conv.r.speedscr, conv.w.speedscr.
;
; Each section below is a module of its own: build.sh assembles the
; "common" section with the "reader" or the "writer" one, after the
; symbols of conv.prg, into conv.r.NAME or conv.w.NAME (see conv.asm).
;======================================================================
;@@ common
; SpeedScript: text as screen codes, RETURN as screen code 31, format
; commands with bit 7 set; text from $2100 (version 3.2) up to $cf00
SS_LOAD         = $2100
SS_TEXT_END     = $cf00
SS_MAX          = SS_TEXT_END-SS_LOAD-1 ; 44,543 characters
RETCHAR         = 31
SS_FORMAT       = %10000000
SCREEN_CODE_BITS= %01111111
SCREEN_LOW_BITS = %00111111
SCREEN_BIT_6    = %01000000
SCREEN_BIT_5    = %00100000
;@@ reader
* = READER_AREA
        !byte MODULE_READER, FORMAT_SPEEDSCRIPT ; the reader for SpeedScript,
        !word emit, program_vars_end ; made for this CONV
        jmp speedscript_reader  ; read all of the source

; Does:  The reader for SpeedScript: after the load address, screen codes;
;        RETCHAR ends a line; bit 7 marks a format command, given as
;        reversed characters.
; Wants: The source open (in_byte).
; Gives: The text emitted as PETSCII, to the end of the file.
!zone speedscript_reader
speedscript_reader
        jsr in_byte             ; the load address: dropped
        bcs .done               ; (an empty file)
        jsr in_byte             ; (its high byte)
        bcs .done               ; (an empty file)
        ; one byte after another until the file ends
.next_byte
        jsr in_byte             ; the next byte
        bcs .end_of_file        ; the end of the file
        cmp #RETCHAR
        bne .not_return         ; not the end of a line
        jsr reverse_ends        ; a format command ends with the line
        lda #PET_RETURN
        jsr emit                ; the line ends
        jmp .next_byte          ; on to the next
.not_return
        sta rd_byte
        and #SS_FORMAT
        beq .plain              ; text
        lda in_rvs
        bne .convert            ; reversed already
        lda #1
        sta in_rvs
        lda #PET_RVS_ON
        jsr emit                ; a format command starts
        jmp .convert            ; with this character
.plain  jsr reverse_ends        ; a format command ends here
.convert
        lda rd_byte
        and #SCREEN_CODE_BITS
        jsr screen_to_pet       ; the character
        jsr emit                ; passed on
        jmp .next_byte          ; on to the next
.end_of_file
        jmp reverse_ends        ; a format command ends with the file (and return)
.done   rts

; Does:  Turns one of SpeedScript's screen codes into PETSCII (as its
;        INTOAS does).
; Wants: A = the screen code (0-127).
; Gives: A = the PETSCII code.
!zone screen_to_pet
screen_to_pet
.code   = rd_work               ; the screen code
.pet    = rd_work+1             ; the PETSCII being made
        sta .code
        and #SCREEN_LOW_BITS
        sta .pet
        lda .code
        and #SCREEN_BIT_6
        beq .low_half           ; screen codes 0-63
        lda .pet
        ora #PET_HIGH_BIT
        sta .pet
.low_half
        lda .code
        and #SCREEN_BIT_5
        bne .done               ; blanks, digits, punctuation (and their graphics)
        lda .pet
        ora #SCREEN_BIT_6       ; letters (and their graphics)
        sta .pet
.done   lda .pet
        rts

; the module's variables follow its code and tables (build.sh puts
; module_code_end after them)
rd_byte = module_code_end       ; the screen code being read
rd_work = rd_byte+1             ; screen_to_pet's work bytes (local names)
module_end = rd_work+2
;@@ writer
* = WRITER_AREA
        !byte MODULE_WRITER, FORMAT_SPEEDSCRIPT ; the writer for SpeedScript,
        !word emit, program_vars_end ; made for this CONV
        jmp speedscript_writer  ; one character
        jmp speedscript_start   ; the start of the file (each pass)
        jmp do_nothing          ; its end

; Does:  The start of a SpeedScript file: the load address.
; Wants: Nothing.
; Gives: The address written; out_rvs = 0, ss_count = 0.
speedscript_start
        lda #0                  ; no format command, nothing written yet
        sta out_rvs
        sta ss_count
        sta ss_count+1
        lda #<SS_LOAD
        jsr out_byte            ; the load address, low byte
        lda #>SS_LOAD
        jmp out_byte            ; and high byte (and return from there)

; Does:  The writer for SpeedScript: a screen code for each character
;        (RETCHAR for RETURN; reversed ones are format commands).
; Wants: A = a PETSCII character; out_rvs.
; Gives: Its screen code written (see speedscript_out).
!zone speedscript_writer
speedscript_writer
        cmp #PET_RETURN
        bne .not_return         ; not the end of a line
        lda #0
        sta out_rvs             ; a format command ends with the line
        lda #RETCHAR
        jmp speedscript_out     ; (and return from there)
.not_return
        cmp #PET_RVS_ON
        bne .not_rvs_on         ; not RVS ON
        lda #1
        sta out_rvs             ; a format command starts
        rts
.not_rvs_on
        cmp #PET_RVS_OFF
        bne .character          ; not RVS OFF
        lda #0
        sta out_rvs             ; it ends
        rts
.character
        jsr norm_pet            ; the usual code
        cmp #PET_SHIFTED_SPACE
        bne .not_shifted_space  ; not SHIFT+space
        lda #PET_SPACE          ; a blank
.not_shifted_space
        cmp #PET_FIRST_VISIBLE
        bcc .drop               ; a control code
        cmp #PET_CONTROL_RANGE_2
        bcc .visible            ; $20-$7f
        cmp #PET_SHIFTED_RANGE
        bcc .drop               ; $80-$9f: control codes
.visible
        cmp #PET_BACK_ARROW
        bne .screen_code        ; not the back-arrow
        lda #PET_LOW_LINE       ; (in SpeedScript it would be a RETURN)
.screen_code
        sta wr_byte             ; screen code: bit 7 to bit 6, the low 6 bits
        and #PET_HIGH_BIT
        lsr
        sta wr_work
        lda wr_byte
        and #SCREEN_LOW_BITS
        ora wr_work
        ldx out_rvs
        beq speedscript_out     ; text
        ora #SS_FORMAT          ; a format command
        jmp speedscript_out     ; (and return from there)
.drop   rts

; Does:  Writes a screen code, and stops the program if the text has grown
;        too big for SpeedScript (SS_MAX).
; Wants: A = the screen code; ss_count.
; Gives: It written; ss_count one more.
!zone speedscript_out
speedscript_out
        jsr out_byte            ; write it
        inc ss_count
        bne .check              ; no carry into the high byte
        inc ss_count+1
.check  lda #<SS_MAX            ; more than SS_MAX characters?
        cmp ss_count
        lda #>SS_MAX
        sbc ss_count+1
        bcc .too_big            ; yes
        rts
.too_big
        ldx #<m_too_big
        ldy #>m_too_big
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

m_too_big   !pet "too big for speedscript: at most", PET_RETURN
            !pet "44543 characters.", PET_RETURN, 0

; the module's variables follow its code and tables (build.sh puts
; module_code_end after them)
wr_byte = module_code_end       ; the character being written
wr_work = wr_byte+1             ; a work byte
out_rvs = wr_work+1             ; in a format command
ss_count = out_rvs+1            ; characters written
module_end = ss_count+2
