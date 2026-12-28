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
;======================================================================
; Shared routines for SLICE and SPLICE (assembled after each program's
; own source, so they follow its code in memory).
;
; File names are typed as in vi64: the drive the program was loaded
; from, "#9 name" for another drive, "3:name" or "//dir/:name" for a
; partition or path. Files are written with "@:" (replace).
;
; Two places: the whole file (file number 0) and its parts (file numbers
; 1 to 99) can be on different drives, partitions or paths. A place is a
; drive number, the logical file of that drive's command channel and a
; prefix (file_place, parts_place). select_file and select_place copy
; one of them into the current place (device, command_file, prefix_len,
; prefix), which every drive routine uses. Each drive gets one command
; channel: logical file 15 for the whole file's drive, 14 for the parts'
; drive when that is another drive.
;
; vi64 caches (NAME.vr, or 10 characters + "~" + hash + ".vr" for long
; names) are checked first: a cache with unsaved edits stops the run
; before anything is written; a clean cache of a file that is replaced
; or deleted is deleted too, so that vi64 builds a fresh one from the new
; text instead of showing the old one.
;
; Shared work bytes (scratch_...) are only used through local names
; that say what they hold in the routine at hand.
;======================================================================

;---------------------------------------------------------------- output
; Does:  Prints a 0-terminated message with CHROUT.
; Wants: X/Y = the text's address (low/high).
; Gives: The text on the screen; string_ptr = the text.
!zone print
print   stx string_ptr
        sty string_ptr+1
        ldy #0
        ; print character by character up to the 0 that ends the message
.next_char
        lda (string_ptr),y
        beq .done               ; the end of the message
        jsr KERNAL_CHROUT       ; ROM: show the character
        iny
        bne .next_char          ; on to the next character
.done   rts

; Does:  Starts a new line on the screen.
; Wants: Nothing.
; Gives: A RETURN printed.
newline lda #PET_RETURN
        jmp KERNAL_CHROUT       ; ROM: print the RETURN (and return from there)

; Does:  Prints one blank.
; Wants: Nothing.
; Gives: A blank printed.
space   lda #PET_SPACE
        jmp KERNAL_CHROUT       ; ROM: print the blank (and return from there)

; Does:  Prints a text that has no 0 at its end (a name, the drive
;        status).
; Wants: A = its length; string_ptr = its address.
; Gives: The text on the screen.
!zone print_bytes
print_bytes
.count = scratch_b              ; how many characters to print
        sta .count
        ldy #0
        ; print character by character until all are printed
.next_char
        cpy .count
        beq .done               ; all printed
        lda (string_ptr),y
        jsr KERNAL_CHROUT       ; ROM: show the character
        iny
        bne .next_char          ; on to the next character
.done   rts

; Does:  Prints the whole file's name.
; Wants: file_name, file_name_len.
; Gives: The name on the screen.
print_file_name
        lda #<file_name
        sta string_ptr
        lda #>file_name
        sta string_ptr+1
        lda file_name_len
        jmp print_bytes         ; print it (and return from there)

; Does:  Prints the name of the file or part being worked on.
; Wants: cur_name, cur_name_len.
; Gives: The name on the screen.
print_cur_name
        lda #<cur_name
        sta string_ptr
        lda #>cur_name
        sta string_ptr+1
        lda cur_name_len
        jmp print_bytes         ; print it (and return from there)

; Does:  Prints the drive's last status message on a line of its own.
; Wants: drive_status, drive_status_len.
; Gives: The message and a RETURN on the screen.
print_drive_status
        lda #<drive_status
        sta string_ptr
        lda #>drive_status
        sta string_ptr+1
        lda drive_status_len
        jsr print_bytes         ; print the message
        jmp newline             ; and end the line (returning from there)

; Does:  Prints a 24-bit number in decimal, without leading zeros,
;        padded with blanks on the left to a width.
; Wants: number = the number (3 bytes; it is used up); A = the least
;        width (0: none).
; Gives: The number on the screen.
!zone print_number
print_number
.width       = print_width
.digit_seen  = scratch_d        ; a digit other than a leading 0 was found
.digit_count = scratch_b        ; digits worked out so far
.digit       = scratch_a        ; the digit being worked out
.remainder   = scratch_word     ; the number minus the power of ten
.entry_size  = 3                ; each power of ten takes 3 bytes
        sta .width
        lda #0
        sta .digit_seen
        sta .digit_count
        ldy #0                  ; start with the largest power of ten
        ; work out one digit for each power of ten, largest first
.next_power
        lda #0
        sta .digit
        ; the digit is how often the power fits: take it away while it does
.subtract
        lda number
        sec
        sbc powers_of_ten,y
        sta .remainder
        lda number+1
        sbc powers_of_ten+1,y
        sta .remainder+1
        lda number+2
        sbc powers_of_ten+2,y
        bcc .digit_found        ; it no longer fits: the digit is complete
        sta number+2
        lda .remainder+1
        sta number+1
        lda .remainder
        sta number
        inc .digit
        bne .subtract           ; try the same power again
.digit_found
        ldx .digit_count
        lda .digit
        ora .digit_seen
        bne .keep_digit         ; not a leading zero: keep the digit
        cpy #.entry_size*(NUMBER_DIGITS-1)
        beq .keep_digit         ; the last digit is shown even when it is 0
        lda #0                  ; a leading zero: mark the place as empty
        beq .store_digit        ; (always taken) store the mark
.keep_digit
        lda #1
        sta .digit_seen
        lda .digit
        ora #PET_ZERO           ; the digit as a character
.store_digit
        sta number_digits,x
        inc .digit_count
        iny                     ; on to the next power of ten
        iny
        iny
        cpy #.entry_size*NUMBER_DIGITS
        bne .next_power         ; more powers of ten to go
        ldx #0
        ; pass over the places marked as leading zeros
.skip_zero
        lda number_digits,x
        bne .first_digit        ; the first digit to print
        inx
        bne .skip_zero          ; look at the next place
.first_digit
        stx .remainder          ; (how many places were passed over)
        lda #NUMBER_DIGITS      ; how many digits will be printed
        sec
        sbc .remainder
        ; print blanks until the number will fill the width asked for
.pad    cmp .width
        bcs .print_digits       ; wide enough: print the digits
        pha
        jsr space               ; one blank more
        pla
        clc
        adc #1
        bne .pad                ; (always taken) check the width again
        ; print the digits one by one
.print_digits
        lda number_digits,x
        jsr KERNAL_CHROUT       ; ROM: show the digit
        inx
        cpx #NUMBER_DIGITS
        bne .print_digits       ; more digits to print
        rts

; The powers of ten from 10,000,000 down to 1 for print_number, three
; bytes each, lowest byte first.
powers_of_ten
        !byte <10000000, >10000000, 10000000 >> 16
        !byte <1000000, >1000000, 1000000 >> 16
        !byte <100000, >100000, 100000 >> 16
        !byte <10000, >10000, 10000 >> 16
        !byte <1000, >1000, 1000 >> 16
        !byte <100, >100, 100 >> 16
        !byte <10, >10, 10 >> 16
        !byte <1, >1, 1 >> 16

; Does:  Prints a number 0 to 255 in decimal.
; Wants: A = the number.
; Gives: It on the screen; number used up.
print_byte_value
        sta number
        lda #0
        sta number+1
        sta number+2
        jmp print_number        ; print it; the 0 just loaded also means "no minimum width"

; Does:  Prints a 3-byte counter in decimal.
; Wants: X/Y = the counter's address (low/high).
; Gives: It on the screen; number used up.
!zone print_counter
print_counter
        stx string_ptr
        sty string_ptr+1
        ldy #2
        ; copy the counter's three bytes into "number", highest first
.copy   lda (string_ptr),y
        sta number,y
        dey
        bpl .copy               ; until all three are copied
        lda #0                  ; no minimum width
        jmp print_number        ; print it (and return from there)

;---------------------------------------------------------------- input
; Does:  Lets the user type a line, with a blinking cursor: DEL deletes the
;        last character, RETURN ends the line and the back-arrow key
;        cancels it (it goes on into read_line_edit with an empty line).
; Wants: X = the most characters.
; Gives: As read_line_edit.
!zone read_line
read_line
        lda #0
        sta input_len           ; nothing typed yet (and on into read_line_edit)

; Does:  As read_line, but the line already holds characters: they are
;        shown first, and can be deleted and added to.
; Wants: X = the most characters; input_buf/input_len = the line so far.
; Gives: Carry clear and input_buf/input_len = the line; carry set if it
;        was cancelled.
read_line_edit
        stx input_max
        ldy #0
        ; show the characters already there, one by one
.show_given
        cpy input_len
        beq .show_cursor        ; all shown
        lda input_buf,y
        jsr KERNAL_CHROUT       ; ROM: show the character
        iny
        bne .show_given         ; the next one
        ; act on one key after another until RETURN or the back-arrow
.show_cursor
        lda #0
        sta CURSOR_BLINK_OFF    ; let the KERNAL blink the cursor
.wait_key                       ; poll the keyboard until a key arrives
        jsr KERNAL_GETIN        ; ROM: take a key from the keyboard buffer
        cmp #0
        beq .wait_key           ; no key yet: keep waiting
        pha
        jsr hide_cursor         ; so that the screen can be changed
        pla
        cmp #PET_RETURN
        beq .finished           ; RETURN ends the line
        cmp #KEY_BACK_ARROW
        beq .cancelled          ; the back-arrow cancels it
        cmp #PET_DEL
        bne .character          ; not DEL: perhaps a character to add
        lda input_len
        beq .show_cursor        ; nothing to delete: wait for the next key
        dec input_len
        lda #PET_DEL
        jsr KERNAL_CHROUT       ; ROM: take the character off the screen too
        jmp .show_cursor        ; wait for the next key
.character
        cmp #PET_SPACE
        bcc .show_cursor        ; a control code: ignore it
        cmp #PET_CONTROLS_HI
        bcc .printable          ; an ordinary character
        cmp #PET_PRINTABLE_HI
        bcc .show_cursor        ; one of the other control codes: ignore it
.printable
        ldx input_len
        cpx input_max
        bcs .show_cursor        ; the line is full: ignore the key
        sta input_buf,x
        inc input_len
        jsr KERNAL_CHROUT       ; ROM: show the character
        jmp .show_cursor        ; wait for the next key
.cancelled
        lda #0                  ; nothing typed counts
        sta input_len
        jsr newline             ; move below the line
        sec                     ; report: cancelled
        rts
.finished
        jsr newline             ; move below the line
        clc                     ; report: a line was typed
        rts

; Does:  Stops the cursor blinking and puts back the character it was
;        covering, so that what is printed next is not mixed up with it.
; Wants: Nothing.
; Gives: CURSOR_BLINK_OFF = 1; the screen as without a cursor.
!zone hide_cursor
hide_cursor
        sei                     ; keep the KERNAL's blinking out while we do this
        lda #1
        sta CURSOR_BLINK_OFF    ; no more blinking
        lda CURSOR_IS_SHOWN
        beq .interrupts_on      ; the cursor is not drawn: nothing to put back
        lda #0
        sta CURSOR_IS_SHOWN
        lda CHAR_UNDER_CURSOR
        ldy CURSOR_COLUMN
        sta (CURSOR_LINE_PTR),y ; the character is back on the screen
.interrupts_on
        cli
        rts

; Does:  Waits for Y or N (with or without SHIFT), shows the answer and
;        ends the line. The back-arrow key and RUN/STOP count as N.
; Wants: Nothing (the question is on the screen).
; Gives: Carry set for yes, clear for no.
!zone ask_yes_no
ask_yes_no
        lda #0
        sta CURSOR_BLINK_OFF    ; let the KERNAL blink the cursor
        ; take keys until one of them answers the question
.wait_key
        jsr KERNAL_GETIN        ; ROM: take a key from the keyboard buffer
        cmp #PET_LETTER_Y
        beq .answer_yes         ; y
        cmp #PET_SHIFTED_Y
        beq .answer_yes         ; Y
        cmp #PET_LETTER_N
        beq .answer_no          ; n
        cmp #PET_SHIFTED_N
        beq .answer_no          ; N
        cmp #KEY_BACK_ARROW
        beq .answer_no          ; the back-arrow means no
        cmp #KEY_RUN_STOP
        beq .answer_no          ; RUN/STOP means no
        jmp .wait_key           ; any other key, or none: keep waiting
.answer_yes
        jsr hide_cursor         ; clear the cursor before printing
        lda #PET_LETTER_Y
        jsr KERNAL_CHROUT       ; ROM: show the answer
        jsr newline             ; and end the line
        sec                     ; report: yes
        rts
.answer_no
        jsr hide_cursor         ; clear the cursor before printing
        lda #PET_LETTER_N
        jsr KERNAL_CHROUT       ; ROM: show the answer
        jsr newline             ; and end the line
        clc                     ; report: no
        rts

; Does:  Moves past the blanks in the typed line (it stops at the line's
;        end).
; Wants: X = the place in input_buf; input_len.
; Gives: X = the first place that is not a blank (or input_len).
!zone skip_blanks
skip_blanks
        ; look at one character after another until one is not a blank
.next_char
        cpx input_len
        bcs .done               ; the end of the line
        lda input_buf,x
        cmp #PET_SPACE
        bne .done               ; not a blank: stop here
        inx
        bne .next_char          ; check the next character
.done   rts

; Does:  Splits the typed line into [#drive] [prefix:]name. The name is
;        empty for "#9" alone, and for a prefix alone when name_optional
;        is set.
; Wants: input_buf/input_len = the line; name_optional.
; Gives: Carry set for a bad entry (the reason is printed). Else A = 0 for
;        an empty line, or A = 1 and: device = the drive if one was typed
;        (device_given set), prefix/prefix_len = the prefix up to and with
;        its ":", parts_name/parts_name_len = the name.
!zone parse_file_spec
parse_file_spec
.drive        = scratch_word    ; the drive number being read
.drive_digits = scratch_b
.digit        = scratch_a
.max_digits   = 2               ; drive numbers have one or two digits
.name_start   = scratch_word    ; where the prefix or name begins
.colon_at     = scratch_word+1  ; where the last ':' is
        lda #0
        sta device_given
        sta prefix_len
        ldx #0
        jsr skip_blanks         ; skip blanks at the start
        cpx input_len
        bne .not_empty          ; something was typed
        lda #0                  ; report: an empty line
        clc
        rts
.not_empty
        lda input_buf,x
        cmp #PET_HASH
        bne .name               ; no "#": no drive number
        inx
        lda #0
        sta .drive
        sta .drive_digits
        ; read the digits of the drive number
.drive_digit
        cpx input_len
        beq .drive_end          ; the end of the line
        lda input_buf,x
        sec
        sbc #PET_ZERO
        cmp #DIGITS_IN_BASE
        bcs .drive_end          ; not a digit: the number has ended
        ldy .drive_digits
        cpy #.max_digits
        bcs .bad_drive          ; a third digit: there is no such drive
        sta .digit
        lda .drive              ; drive = drive * 10 + digit
        asl
        asl
        adc .drive
        asl
        adc .digit
        sta .drive
        inc .drive_digits
        inx
        bne .drive_digit        ; on to the next character
.drive_end
        lda .drive_digits
        beq .bad_drive          ; "#" without a number
        lda .drive
        cmp #DRIVE_FIRST
        bcc .bad_drive          ; below 8: not a disk drive
        cmp #DRIVE_LAST+1
        bcs .bad_drive          ; above 30: not a disk drive
        sta device
        sta device_given
        jsr skip_blanks         ; skip blanks after the number
        cpx input_len
        bne .name               ; a name follows
        lda #0                  ; "#9" alone: a drive but no name
        sta parts_name_len
        lda #1                  ; report: something was typed
        clc
        rts
.bad_drive
        ldx #<m_bad_drive
        ldy #>m_bad_drive
        jsr print               ; say which drive numbers there are
        sec                     ; report: a bad entry
        rts
.name   stx .name_start
        lda #NO_COLON
        sta .colon_at
        ; find the last ':' - everything up to it is the prefix
.find_colon
        cpx input_len
        beq .colon_found        ; the end of the line
        lda input_buf,x
        cmp #PET_COLON
        bne .next_char          ; not a ':'
        stx .colon_at
.next_char
        inx
        bne .find_colon         ; look at the next character
.colon_found
        lda #0
        sta prefix_len
        ldx .name_start
        lda .colon_at
        cmp #NO_COLON
        beq .no_prefix          ; no ':', so no prefix
        inc .colon_at           ; the prefix ends just after the ':'
        ; copy the prefix, its ':' included
.copy_prefix
        cpx .colon_at
        beq .no_prefix          ; the whole prefix is copied
        ldy prefix_len
        cpy #PREFIX_MAX
        bcs .bad_name           ; the prefix is too long
        lda input_buf,x
        sta prefix,y
        inc prefix_len
        inx
        bne .copy_prefix        ; next character of the prefix
.no_prefix
        lda #0
        sta parts_name_len
        ; copy the name, checking each character: , * ? = and quotes
        ; mean something to the drive, so a name cannot contain them
.copy_name
        cpx input_len
        beq .name_done          ; the end of the line
        lda input_buf,x
        cmp #PET_COMMA
        beq .bad_name           ; a comma
        cmp #PET_STAR
        beq .bad_name           ; a star
        cmp #PET_QUESTION
        beq .bad_name           ; a question mark
        cmp #PET_EQUALS
        beq .bad_name           ; an equals sign
        cmp #PET_QUOTE
        beq .bad_name           ; a quote
        ldy parts_name_len
        cpy name_max
        bcs .bad_name           ; the name is too long
        sta parts_name,y
        inc parts_name_len
        inx
        bne .copy_name          ; next character of the name
.name_done
        lda parts_name_len
        ora name_optional
        beq .bad_name           ; there is no name, and one is needed
        lda #1                  ; report: something was typed
        clc
        rts
.bad_name
        ldx #<m_bad_name
        ldy #>m_bad_name
        jsr print               ; say what a name may contain
        sec                     ; report: a bad entry
        rts

;---------------------------------------------------------------- disk commands
; Does:  At a prompt: is the typed line a disk command? As at vi64's file
;        prompt, "@cmd" sends cmd to the drive, exactly as typed, and shows
;        its answer ("@cd//letters", "@cp3", "@md:dict"); "@" alone shows
;        its status; and, as with the DOS wedge, "@$" lists its directory
;        ("@$*.vr"). The drive is the one in use, or one typed first ("#9
;        @cd//dict"), which is then the one in use. Blanks around the "@"
;        do not count.
; Wants: input_buf/input_len = the line; device.
; Gives: Carry set if the line was a command (the prompt is then asked
;        again); device changed if a drive was typed.
!zone disk_command
disk_command
.drive        = scratch_word    ; the drive the command goes to
.drive_digits = scratch_b
.digit        = scratch_a
.max_digits   = 2               ; drive numbers have one or two digits
        lda device
        sta .drive
        ldx #0
        jsr skip_blanks         ; blanks before it do not count
        cpx input_len
        beq .not_command        ; an empty line
        lda input_buf,x
        cmp #PET_HASH
        bne .at_sign            ; no drive number first
        inx
        lda #0
        sta .drive
        sta .drive_digits
        ; read the digits of the drive number
.drive_digit
        cpx input_len
        beq .drive_end          ; the end of the line
        lda input_buf,x
        sec
        sbc #PET_ZERO
        cmp #DIGITS_IN_BASE
        bcs .drive_end          ; not a digit: the number has ended
        ldy .drive_digits
        cpy #.max_digits
        bcs .not_command        ; a third digit: not a drive (parse_file_spec says so)
        sta .digit
        lda .drive              ; drive = drive * 10 + digit
        asl
        asl
        adc .drive
        asl
        adc .digit
        sta .drive
        inc .drive_digits
        inx
        bne .drive_digit        ; on to the next character (always taken)
.drive_end
        lda .drive_digits
        beq .not_command        ; "#" without a number
        lda .drive
        cmp #DRIVE_FIRST
        bcc .not_command        ; not a disk drive (parse_file_spec says so)
        cmp #DRIVE_LAST+1
        bcs .not_command        ; not a disk drive
        jsr skip_blanks         ; blanks after the number
        cpx input_len
        beq .not_command        ; "#9" alone: a drive for the next name
.at_sign
        lda input_buf,x
        cmp #PET_AT
        beq .command            ; a command
.not_command
        clc                     ; report: not a command
        rts
.command
        inx                     ; past the "@"
        jsr skip_blanks         ; and blanks after it
        stx .command_at
        lda .drive              ; that drive is the one in use now
        sta device
        cmp shown_device
        beq .same_drive         ; the one shown
        sta shown_device
        jsr show_drive          ; show the new one
.same_drive
        lda #LF_CMD             ; talk to it on the command channel
        sta command_file
        jsr open_command_channel ; (closed first, if open on another drive)
        bcs .done               ; no drive answers (the message is printed)
        ldx .command_at
        cpx input_len
        beq .status             ; "@" alone: the status
        lda input_buf,x
        cmp #DOS_DIRECTORY
        beq .listing            ; "@$": the directory
        jsr dos_text_clear      ; the command, the rest of the line as typed
        ldy .command_at
        ; copy it character by character
.copy   cpy input_len
        beq .send               ; all of it
        lda input_buf,y
        jsr dos_text_add        ; (Y is kept)
        iny
        bne .copy               ; the next (always taken)
.send   jsr send_command        ; send it, and read the answer
        bcs .no_answer          ; no answer
        jsr print_drive_status  ; the drive's answer
        sec                     ; report: a command
        rts
.status jsr read_drive_status   ; the drive's status
        bcs .no_answer          ; no answer
        jsr print_drive_status  ; shown
        sec                     ; report: a command
        rts
.listing
        jsr list_directory      ; list it
.done   sec                     ; report: a command
        rts
.no_answer
        ldx #<m_no_device
        ldy #>m_no_device
        jsr print               ; no drive answers
        sec                     ; report: a command
        rts
.command_at = scratch_c         ; where the command starts in the line

; Does:  Lists the directory of the current drive: each line shows the
;        size in blocks and the rest, as BASIC's LIST shows it; RUN/STOP
;        stops it. A drive error is shown after it.
; Wants: X = where the name starts in input_buf ("$", or "$" and a pattern
;        or path, sent as it is); device.
; Gives: The listing on the screen.
!zone list_directory
list_directory
.link_low = scratch_word        ; first byte of a line's link
        jsr dos_text_clear      ; the name: the rest of the line
        txa
        tay
        ; copy it character by character
.copy   cpy input_len
        beq .copied             ; all of it
        lda input_buf,y
        jsr dos_text_add        ; (Y is kept)
        iny
        bne .copy               ; the next (always taken)
.copied lda #LF_DIR
        jsr open_file           ; open the listing
        bcc .opened             ; open
        rts                     ; not possible (the reason is printed)
.opened ldx #LF_DIR
        jsr KERNAL_CHKIN        ; ROM: read from the listing
        lda #0
        sta IO_STATUS
        jsr KERNAL_CHRIN        ; ROM: skip the listing's load address
        jsr KERNAL_CHRIN        ; ROM: (its second byte)
        ; one line after another: a link (0 after the last line), the size
        ; in blocks, and the text, which ends with a 0
.next_line
        jsr KERNAL_CHRIN        ; ROM: the link
        sta .link_low
        jsr KERNAL_CHRIN        ; ROM: (its second byte)
        ora .link_low
        beq .listed             ; a 0 link: no more lines
        lda IO_STATUS
        bne .listed             ; the listing ended early, or failed
        jsr KERNAL_CHRIN        ; ROM: the size in blocks
        sta number
        jsr KERNAL_CHRIN        ; ROM: (its second byte)
        sta number+1
        lda #0
        sta number+2
        jsr KERNAL_CLRCHN       ; ROM: to the screen
        lda #0                  ; no minimum width
        jsr print_number        ; the size
        jsr space               ; a blank
        ldx #LF_DIR
        jsr KERNAL_CHKIN        ; ROM: read from the listing again
        ; the text, character by character, up to its 0
.next_char
        jsr KERNAL_CHRIN        ; ROM: a character
        tay
        beq .line_end           ; the 0 at the end of the line
        jsr KERNAL_CLRCHN       ; ROM: to the screen
        tya
        jsr KERNAL_CHROUT       ; ROM: show it
        ldx #LF_DIR
        jsr KERNAL_CHKIN        ; ROM: read from the listing again
        lda IO_STATUS
        beq .next_char          ; more of the line
        bne .listed             ; (always taken) the listing ended or failed
.line_end
        jsr KERNAL_CLRCHN       ; ROM: to the screen
        jsr newline             ; the line ends
        jsr KERNAL_STOP         ; ROM: is RUN/STOP down?
        beq .listed             ; yes: no more
        ldx #LF_DIR
        jsr KERNAL_CHKIN        ; ROM: read from the listing again
        lda IO_STATUS
        beq .next_line          ; more lines
.listed jsr KERNAL_CLRCHN       ; ROM: back to keyboard and screen
        lda #LF_DIR
        jsr KERNAL_CLOSE        ; ROM: close the listing
        jsr read_drive_status   ; how did it go?
        bcs .done               ; no answer
        cmp #DOS_FIRST_ERROR
        bcc .done               ; fine
        jmp print_drive_status  ; an error: show it (returning from there)
.done   rts

;---------------------------------------------------------------- names and commands
; The text sent to the drive (a file name for OPEN, or a command) is
; built in dos_text, piece by piece.

; Does:  Starts a new text for the drive (a name or a command) in
;        dos_text.
; Wants: Nothing.
; Gives: dos_text_len = 0.
dos_text_clear
        lda #0
        sta dos_text_len
        rts

; Does:  Adds a character to dos_text.
; Wants: A = the character.
; Gives: dos_text_len one more. X is changed; A and Y are kept.
dos_text_add
        ldx dos_text_len
        sta dos_text,x
        inc dos_text_len
        rts

; Does:  Adds a 0-terminated string to dos_text.
; Wants: X/Y = its address (low/high).
; Gives: The string added; string_ptr changed.
!zone dos_text_add_string
dos_text_add_string
        stx string_ptr
        sty string_ptr+1
        ldy #0
        ; add one character after another up to the 0 that ends the string
.next_char
        lda (string_ptr),y
        beq .done               ; the end of the string
        jsr dos_text_add        ; add the character
        iny
        bne .next_char          ; on to the next one
.done   rts

; Does:  Adds the prefix as it was typed (it may be empty) to dos_text.
; Wants: prefix, prefix_len.
; Gives: The prefix added.
!zone dos_text_add_prefix
dos_text_add_prefix
        ldy #0
        ; copy it character by character
.next_char
        cpy prefix_len
        beq .done               ; all copied
        lda prefix,y
        jsr dos_text_add        ; add the character
        iny
        bne .next_char          ; on to the next one
.done   rts

; Does:  Adds the prefix to dos_text, or a ":" when there is none: after
;        "@", "$", "S" or "R" the drive wants a ":" before the name.
; Wants: prefix, prefix_len.
; Gives: The prefix or ":" added.
dos_text_add_prefix_colon
        lda prefix_len
        bne dos_text_add_prefix ; there is a prefix: it already ends with ':'
        lda #PET_COLON
        jmp dos_text_add        ; add a ':' alone (and return from there)

; Does:  Adds the name of the file or part being worked on to dos_text.
; Wants: cur_name, cur_name_len.
; Gives: The name added.
!zone dos_text_add_name
dos_text_add_name
        ldy #0
        ; copy it character by character
.next_char
        cpy cur_name_len
        beq .done               ; all copied
        lda cur_name,y
        jsr dos_text_add        ; add the character
        iny
        bne .next_char          ; on to the next one
.done   rts

; Does:  Adds the vi64 cache's name to dos_text.
; Wants: cache_name, cache_name_len.
; Gives: The name added.
!zone dos_text_add_cache_name
dos_text_add_cache_name
        ldy #0
        ; copy it character by character
.next_char
        cpy cache_name_len
        beq .done               ; all copied
        lda cache_name,y
        jsr dos_text_add        ; add the character
        iny
        bne .next_char          ; on to the next one
.done   rts

; Does:  Makes the name of a file: the whole file's name, or the parts'
;        name followed by two digits (01 to 99).
; Wants: X = 0 for the whole file, 1 to 99 for a part; file_name,
;        parts_name and their lengths.
; Gives: cur_name, cur_name_len.
!zone make_name
make_name
        txa
        bne .part               ; a part
        tay
        ; the whole file: copy its name character by character
.copy_file_name
        cpy file_name_len
        beq .file_name_done     ; all copied
        lda file_name,y
        sta cur_name,y
        iny
        bne .copy_file_name     ; next character
.file_name_done
        sty cur_name_len
        rts
.part   ldy #0
        ; a part: copy the parts' name character by character
.copy_parts_name
        cpy parts_name_len
        beq .parts_name_done    ; all copied
        lda parts_name,y
        sta cur_name,y
        iny
        bne .copy_parts_name    ; next character
.parts_name_done
        sty cur_name_len
        txa
        beq .done               ; no number to add (cannot happen for a part)
        ldy #PET_ZERO-1         ; the tens digit, counted as a character
        sec
        ; take 10 away until it no longer fits, counting the tens
.count_tens
        iny
        sbc #DIGITS_IN_BASE
        bcs .count_tens         ; 10 fitted once more
        adc #DIGITS_IN_BASE+PET_ZERO ; what is left is the units digit, as a character
        pha
        tya                     ; the tens digit
        ldy cur_name_len
        sta cur_name,y
        pla                     ; the units digit
        sta cur_name+1,y
        iny
        iny
        sty cur_name_len
.done   rts

; Does:  Makes vi64's cache name for a name: the name and ".vr"; for names
;        of 14 characters or more, the first 10 characters, "~", two hex
;        digits of a hash of the whole name, and ".vr" (vi64 names its
;        caches exactly this way).
; Wants: cur_name, cur_name_len.
; Gives: cache_name, cache_name_len.
!zone make_cache_name
make_cache_name
.hash = scratch_word
        lda cur_name_len
        cmp #CACHE_HASHED_LEN
        bcs .long_name          ; a long name: hashed
        ldx #0
        ; a short name: copy it whole, character by character
.copy_short
        cpx cur_name_len
        beq .add_suffix         ; all copied: add ".vr"
        lda cur_name,x
        sta cache_name,x
        inx
        bne .copy_short         ; next character
.long_name
        lda #0                  ; the hash of the whole name, made as vi64 makes it
        sta .hash
        ldx #0
        ; for each character: rotate the hash left and mix the character in
.hash_char
        lda .hash
        asl
        adc #0
        eor cur_name,x
        sta .hash
        inx
        cpx cur_name_len
        bne .hash_char          ; more characters to mix in
        ldx #0
        ; copy the first 10 characters, one by one
.copy_start
        lda cur_name,x
        sta cache_name,x
        inx
        cpx #CACHE_HASH_KEEP
        bne .copy_start         ; more characters to copy
        lda #PET_TILDE
        sta cache_name,x
        inx
        lda .hash               ; the first hex digit of the hash
        lsr
        lsr
        lsr
        lsr
        jsr hex_digit           ; as a character
        sta cache_name,x
        inx
        lda .hash               ; and the second
        and #%00001111
        jsr hex_digit           ; as a character
        sta cache_name,x
        inx
.add_suffix
        lda #PET_DOT            ; ".vr"
        sta cache_name,x
        lda #PET_LETTER_V
        sta cache_name+1,x
        lda #PET_LETTER_R
        sta cache_name+2,x
        inx
        inx
        inx
        stx cache_name_len
        rts

; Does:  Turns a number into a hex digit character.
; Wants: A = 0 to 15.
; Gives: A = "0" to "9", then "a" to "f" (PETSCII).
!zone hex_digit
hex_digit
        cmp #DIGITS_IN_BASE
        bcc .decimal            ; 0 to 9
        adc #PET_LETTER_A-DIGITS_IN_BASE-1 ; 10 to 15 become A to F (the carry adds the 1)
        rts
.decimal
        ora #PET_ZERO           ; 0 to 9 become "0" to "9"
        rts

;---------------------------------------------------------------- places
; Does:  Makes the name of a file and makes its place the current place
;        (it goes on into select_place).
; Wants: X = 0 for the whole file, 1 to 99 for a part.
; Gives: cur_name (see make_name); the current place (see select_place).
select_file
        jsr make_name           ; the name; then on into select_place

; Does:  Makes a file's place (its drive, prefix and command channel) the
;        current place: the whole file's place, or the parts'.
; Wants: X = 0 for the whole file's place, else the parts'.
; Gives: device, prefix, prefix_len, command_file (PLACE_SIZE bytes).
!zone select_place
select_place
        ldy #PLACE_SIZE-1
        txa
        bne .copy_parts_place   ; a part
        ; copy the whole file's place, byte by byte
.copy_file_place
        lda file_place,y
        sta device,y
        dey
        bpl .copy_file_place    ; until all bytes are copied
        rts
        ; copy the parts' place, byte by byte
.copy_parts_place
        lda parts_place,y
        sta device,y
        dey
        bpl .copy_parts_place   ; until all bytes are copied
        rts

; Does:  Keeps the current place as the whole file's place or as the
;        parts' place.
; Wants: X = 0 for the whole file's place, else the parts'; the current
;        place.
; Gives: file_place or parts_place.
!zone save_place
save_place
        ldy #PLACE_SIZE-1
        txa
        bne .copy_parts_place   ; it is the parts' place
        ; copy it to the whole file's place, byte by byte
.copy_file_place
        lda device,y
        sta file_place,y
        dey
        bpl .copy_file_place    ; until all bytes are copied
        rts
        ; copy it to the parts' place, byte by byte
.copy_parts_place
        lda device,y
        sta parts_place,y
        dey
        bpl .copy_parts_place   ; until all bytes are copied
        rts

;---------------------------------------------------------------- drive
; Does:  Opens a file on the current drive, printing the drive's message
;        (or "device not present") if it fails; the file is then closed.
; Wants: A = the logical file (also the secondary address, but the
;        directory uses 0); dos_text = the name; device.
; Gives: Carry clear if open; carry set on any error.
!zone open_file
open_file
        jsr open_file_quietly   ; try to open it
        bcc .done               ; it is open
        lda drive_status_len
        beq .no_answer          ; the drive did not answer at all
        jsr print_drive_status  ; show the drive's error message
        sec                     ; report: not open
        rts
.no_answer
        ldx #<m_no_device
        ldy #>m_no_device
        jsr print               ; say that there is no such drive
        sec                     ; report: not open
.done   rts

; Does:  As open_file, without printing anything.
; Wants: As open_file.
; Gives: Carry clear if open; carry set on an error (the file closed),
;        with drive_status_len = 0 if the drive did not answer.
!zone open_file_quietly
open_file_quietly
        sta open_file_no
        ldy open_file_no
        cpy #LF_DIR
        bne .secondary_set      ; not the directory: the number is the secondary address
        ldy #SA_DIRECTORY
.secondary_set
        sty open_secondary
        lda dos_text_len
        ldx #<dos_text
        ldy #>dos_text
        jsr KERNAL_SETNAM       ; ROM: the name to open with
        lda open_file_no
        ldx device
        ldy open_secondary
        jsr KERNAL_SETLFS       ; ROM: file number, drive and secondary address
        jsr KERNAL_OPEN         ; ROM: open the file
        bcs .no_answer          ; the KERNAL refused (no such drive, too many files)
        jsr read_drive_status   ; ask the drive how it went
        bcs .no_answer          ; the drive did not answer
        cmp #DOS_FIRST_ERROR
        bcs .failed             ; the drive reports an error
        clc                     ; report: open
        rts
.no_answer
        lda #0                  ; there is no drive message to show
        sta drive_status_len
.failed lda open_file_no
        jsr KERNAL_CLOSE        ; ROM: close the file again
        sec                     ; report: not open
        rts

; Does:  (Re)opens the command channel of the current drive.
; Wants: command_file = its logical file; device.
; Gives: Carry clear if a drive answered (its status read); carry set,
;        after a message, if none did.
!zone open_command_channel
open_command_channel
        lda command_file
        jsr KERNAL_CLOSE        ; ROM: close it first, in case it is open
        lda #0
        jsr KERNAL_SETNAM       ; ROM: the command channel is opened without a name
        lda command_file
        ldx device
        ldy #SA_COMMAND
        jsr KERNAL_SETLFS       ; ROM: the command channel of this drive
        jsr KERNAL_OPEN         ; ROM: open it
        bcs .failed             ; the KERNAL refused
        jsr read_drive_status   ; is a drive there?
        bcs .failed             ; no answer
        clc                     ; report: open
        rts
.failed lda command_file
        jsr KERNAL_CLOSE        ; ROM: do not leave it half open
        ldx #<m_no_device
        ldy #>m_no_device
        jsr print               ; say that there is no such drive
        sec                     ; report: no drive
        rts

; Does:  Reads the drive's status message from its command channel.
; Wants: command_file open.
; Gives: drive_status/drive_status_len = the message; A = its number (0:
;        OK, 20 and above: an error), carry clear; carry set if the drive
;        did not answer.
!zone read_drive_status
read_drive_status
.tens       = scratch_word      ; the first digit times 2, then times 10
.number_len = 2                 ; the message starts with a two-digit number
        lda #0
        sta drive_status_len
        ldx command_file
        jsr KERNAL_CHKIN        ; ROM: read from the command channel
        bcs .no_answer          ; the channel is not open, or no drive
        lda #0
        sta IO_STATUS
        ; read the message up to its RETURN, keeping what fits
.next_char
        jsr KERNAL_CHRIN        ; ROM: read one character
        cmp #PET_RETURN
        beq .message_read       ; the end of the message
        ldx drive_status_len
        cpx #STATUS_TEXT_MAX
        bcs .check_status       ; no room left: drop the character
        sta drive_status,x
        inc drive_status_len
.check_status
        lda IO_STATUS
        beq .next_char          ; no end and no error yet: read on
.message_read
        jsr KERNAL_CLRCHN       ; ROM: back to the keyboard
        lda IO_STATUS
        and #IO_ERRORS
        bne .silent             ; the drive did not answer
        lda drive_status_len
        cmp #.number_len
        bcc .silent             ; too short to hold a status number
        lda drive_status        ; the number: first digit * 10 + second digit
        sec
        sbc #PET_ZERO
        asl
        sta .tens
        asl
        asl
        adc .tens
        sta .tens
        lda drive_status+1
        sec
        sbc #PET_ZERO
        clc
        adc .tens
        clc                     ; report: the drive answered
        rts
.no_answer
        jsr KERNAL_CLRCHN       ; ROM: back to the keyboard
.silent lda #0                  ; there is no message to show
        sta drive_status_len
        sec                     ; report: no answer
        rts

; Does:  Sends dos_text to the current drive as a command, then reads its
;        answer.
; Wants: dos_text/dos_text_len; command_file open.
; Gives: As read_drive_status: A = the status number.
!zone send_command
send_command
        ldx command_file
        jsr KERNAL_CHKOUT       ; ROM: write to the command channel
        bcs .sent               ; not possible: just read the status
        ldx #0
        ; send the command character by character
.next_char
        cpx dos_text_len
        beq .sent               ; all sent
        lda dos_text,x
        jsr KERNAL_CHROUT       ; ROM: send one character
        inx
        bne .next_char          ; on to the next one
.sent   jsr KERNAL_CLRCHN       ; ROM: done writing; the drive carries out the command now
        jmp read_drive_status   ; and says how it went (returning from there)

; Does:  Deletes (scratches) a file in the current place: the file named
;        in cur_name, or its vi64 cache named in cache_name.
; Wants: Carry clear for the file, set for the cache; prefix.
; Gives: A = the drive's status number.
!zone delete_file
delete_file
        php                     ; keep the choice for later
        jsr dos_text_clear      ; build "S" + prefix (or ":") + name
        lda #DOS_SCRATCH
        jsr dos_text_add        ; the delete command
        jsr dos_text_add_prefix_colon ; where the file is
        plp
        bcs .cache              ; the cache was asked for
        jsr dos_text_add_name   ; the file's name
        jmp send_command        ; send it (and return from there)
.cache  jsr dos_text_add_cache_name ; the cache's name
        jmp send_command        ; send it (and return from there)

; Does:  Closes every file these programs may have open (closing one that
;        is not open does no harm). The command channels go last: closing
;        a drive's command channel closes all its other channels too.
; Wants: Nothing.
; Gives: All files closed; input and output back to keyboard and screen.
close_all_files
        jsr KERNAL_CLRCHN       ; ROM: back to keyboard and screen
        lda #LF_SRC
        jsr KERNAL_CLOSE        ; ROM: the file being read
        lda #LF_DST
        jsr KERNAL_CLOSE        ; ROM: the file being written
        lda #LF_REL
        jsr KERNAL_CLOSE        ; ROM: a vi64 cache being looked at
        lda #LF_DIR
        jsr KERNAL_CLOSE        ; ROM: the directory
        lda #LF_CMD2
        jsr KERNAL_CLOSE        ; ROM: the parts' drive's command channel
        lda #LF_CMD
        jmp KERNAL_CLOSE        ; ROM: the file's drive's command channel (and return)

;---------------------------------------------------------------- directory
; Does:  Looks in a directory for the files this run is about. In the
;        whole file's place: does the file exist as a SEQ file, and has it
;        a vi64 cache? In the parts' place: the same for each part 01 to
;        99. Only names that start like ours are listed: "$" + prefix +
;        the first 10 characters of the name + "*" (the cache name of a
;        long name starts with those same 10 characters).
; Wants: scanning_parts (0: the whole file's place, 1: the parts'); the
;        current place; the names.
; Gives: seq_exists, cache_exists (by file number), file_blocks; carry set
;        if the directory cannot be read (the reason is printed).
!zone scan_directory
scan_directory
.header_skipped = scratch_d     ; the first line (the disk's name) is passed
.link_low       = scratch_word  ; first byte of a line's link
.pattern_len    = scratch_c     ; how many name characters go in the pattern
        lda #0
        ldx scanning_parts
        bne .forget_parts       ; looking for the parts
        sta seq_exists          ; the whole file: forget what was known
        sta cache_exists
        sta cache_to_delete
        sta file_blocks
        sta file_blocks+1
        jsr select_place        ; look in the whole file's place
        lda #<file_name         ; for the whole file's name
        sta string_ptr
        lda #>file_name
        sta string_ptr+1
        lda file_name_len
        bne .pattern            ; (always taken: a name is never empty)
.forget_parts
        ldx #MAX_PARTS
        ; forget what was known about each part, from 99 down to 1
.forget_part
        sta seq_exists,x
        sta cache_exists,x
        sta cache_to_delete,x
        dex
        bne .forget_part        ; more parts to forget
        inx                     ; part 1: stands for all the parts
        jsr select_place        ; look in the parts' place
        lda #<parts_name        ; for the parts' name
        sta string_ptr
        lda #>parts_name
        sta string_ptr+1
        lda parts_name_len
.pattern
        cmp #CACHE_HASH_KEEP
        bcc .short_name         ; shorter than 10: all of it goes in
        lda #CACHE_HASH_KEEP    ; otherwise its first 10 characters
.short_name
        sta .pattern_len
        jsr dos_text_clear      ; build the directory pattern
        lda #DOS_DIRECTORY
        jsr dos_text_add        ; "$"
        jsr dos_text_add_prefix_colon ; where to look
        ldy #0
        ; add the start of the name, character by character
.add_name_char
        cpy .pattern_len
        beq .add_wildcard       ; all added
        lda (string_ptr),y
        jsr dos_text_add        ; add the character
        iny
        bne .add_name_char      ; next character
.add_wildcard
        lda #DOS_WILDCARD
        jsr dos_text_add        ; "*": any name that starts this way
        lda #LF_DIR
        jsr open_file           ; open the directory listing
        bcc .read_listing       ; it is open
        rts                     ; it is not: report that (the reason is printed)
.read_listing
        ldx #LF_DIR
        jsr KERNAL_CHKIN        ; ROM: read from the directory
        lda #0
        sta IO_STATUS
        sta .header_skipped
        jsr KERNAL_CHRIN        ; ROM: skip the listing's load address
        jsr KERNAL_CHRIN        ; ROM: (its second byte)
        ; read the listing line by line. A line is: a link (two bytes,
        ; both 0 after the last line), the size in blocks (two bytes),
        ; and the text, which ends with a 0
.next_line
        jsr KERNAL_CHRIN        ; ROM: the link
        sta .link_low
        jsr KERNAL_CHRIN        ; ROM: (its second byte)
        ora .link_low
        beq .listing_done       ; a 0 link: no more lines
        lda IO_STATUS
        bne .listing_done       ; the listing ended early, or failed
        jsr KERNAL_CHRIN        ; ROM: the size in blocks
        sta entry_blocks
        jsr KERNAL_CHRIN        ; ROM: (its second byte)
        sta entry_blocks+1
        lda #0
        sta dir_line_len
        ; keep the line's text (as much as fits), up to the 0 that ends it
.next_char
        jsr KERNAL_CHRIN        ; ROM: a character of the line
        tay
        beq .end_of_line        ; the 0 at the end of the line
        ldx dir_line_len
        cpx #DIR_LINE_MAX
        bcs .check_status       ; no room: drop the character
        sta dir_line,x
        inc dir_line_len
.check_status
        lda IO_STATUS
        beq .next_char          ; more of the line to read
        bne .listing_done       ; (always taken) the listing ended or failed
.end_of_line
        lda .header_skipped
        bne .look_at_line       ; a file's line
        inc .header_skipped     ; the first line names the disk: pass it by
        bne .next_line          ; (always taken) on to the next line
.look_at_line
        jsr check_dir_entry     ; is it one of our files?
        lda IO_STATUS
        beq .next_line          ; more lines to read
.listing_done
        jsr KERNAL_CLRCHN       ; ROM: back to the keyboard
        lda #LF_DIR
        jsr KERNAL_CLOSE        ; ROM: close the directory
        clc                     ; report: read
        rts

; Does:  Looks at one directory line ("name" type): takes out the name,
;        and if the type is SEQ or REL, sees whether it is one of our
;        files.
; Wants: dir_line/dir_line_len; scanning_parts.
; Gives: entry_name/entry_name_len; seq_exists, cache_exists updated.
!zone check_dir_entry
check_dir_entry
        ldx #0
        ; find the quote that opens the name
.find_quote
        cpx dir_line_len
        beq .done               ; no name on this line
        lda dir_line,x
        inx
        cmp #PET_QUOTE
        bne .find_quote         ; not yet
        lda #0
        sta entry_name_len
        ; copy the name up to the closing quote
.copy_name
        cpx dir_line_len
        beq .done               ; the line ended inside the name
        lda dir_line,x
        inx
        cmp #PET_QUOTE
        beq .find_type          ; the end of the name
        ldy entry_name_len
        cpy #FILE_NAME_MAX
        bcs .copy_name          ; longer than a name can be: skip the rest
        sta entry_name,y
        inc entry_name_len
        bne .copy_name          ; (always taken) next character
        ; pass blanks, and a "*" (a file that was never closed), to reach the type
.find_type
        cpx dir_line_len
        beq .done               ; no type on this line
        lda dir_line,x
        cmp #PET_SPACE
        beq .pass               ; a blank: pass it
        cmp #PET_STAR
        bne .type_found         ; neither: the type starts here
.pass   inx
        bne .find_type          ; look at the next character
.type_found
        lda dir_line,x
        cmp #PET_LETTER_S
        bne .rel                ; not S: perhaps REL
        lda dir_line+1,x
        cmp #PET_LETTER_E
        bne .done               ; not SEQ
        lda dir_line+2,x
        cmp #PET_LETTER_Q
        bne .done               ; not SEQ
        jmp note_seq_file       ; a SEQ file: is it ours? (returns from there)
.rel    cmp #PET_LETTER_R
        bne .done               ; neither SEQ nor REL: not of interest
        lda dir_line+1,x
        cmp #PET_LETTER_E
        bne .done               ; not REL
        lda dir_line+2,x
        cmp #PET_LETTER_L
        bne .done               ; not REL
        jmp note_rel_file       ; a REL file: is it one of our caches? (returns from there)
.done   rts

; Does:  For a SEQ file in the directory: looking in the whole file's
;        place, is it the whole file? In the parts' place, is it the
;        parts' name followed by 01 to 99?
; Wants: entry_name/entry_name_len; scanning_parts; the names.
; Gives: seq_exists (by file number) updated.
!zone note_seq_file
note_seq_file
.tens   = scratch_word          ; the first digit times 10
.digits = 2                     ; a part number has two digits
        lda scanning_parts
        bne .parts              ; looking for parts
        lda entry_name_len
        cmp file_name_len
        bne .done               ; a different length: not our file
        ldy #0
        ; compare the names character by character
.compare_file
        lda entry_name,y
        cmp file_name,y
        bne .done               ; different: not our file
        iny
        cpy file_name_len
        bne .compare_file       ; more characters to compare
        lda #1                  ; it is our file
        sta seq_exists
        lda entry_blocks        ; and this is its size
        sta file_blocks
        lda entry_blocks+1
        sta file_blocks+1
        rts
.parts  ldy #0
        ; does it start with the parts' name? compare character by character
.compare_parts
        cpy parts_name_len
        beq .check_number       ; all of the parts' name matches
        cpy entry_name_len
        beq .done               ; the name is shorter: not a part
        lda entry_name,y
        cmp parts_name,y
        bne .done               ; different: not a part
        iny
        bne .compare_parts      ; next character
.check_number
        lda entry_name_len
        sec
        sbc #.digits
        cmp parts_name_len
        bne .done               ; not exactly two characters more: not a part
        lda entry_name,y        ; the first digit
        sec
        sbc #PET_ZERO
        cmp #DIGITS_IN_BASE
        bcs .done               ; not a digit
        sta .tens               ; times 10
        asl
        asl
        adc .tens
        asl
        sta .tens
        lda entry_name+1,y      ; the second digit
        sec
        sbc #PET_ZERO
        cmp #DIGITS_IN_BASE
        bcs .done               ; not a digit
        adc .tens
        beq .done               ; "00" is not a part
        tax
        lda #1                  ; part X exists
        sta seq_exists,x
.done   rts

; Does:  For a REL file in the directory: is it vi64's cache of the whole
;        file (when looking in its place) or of one of the parts (in the
;        parts' place)?
; Wants: entry_name/entry_name_len; scanning_parts; the names.
; Gives: cache_exists (by file number) updated.
!zone note_rel_file
note_rel_file
        ldx scanning_parts      ; file 0, or the parts from 1 on
        ; make each candidate's cache name and compare it with the entry
.next_file
        stx rel_file_no
        jsr make_name           ; the candidate's name
        jsr make_cache_name     ; and its cache's name
        lda cache_name_len
        cmp entry_name_len
        bne .not_this_one       ; a different length
        ldy #0
        ; compare the names character by character
.compare
        lda cache_name,y
        cmp entry_name,y
        bne .not_this_one       ; different
        iny
        cpy cache_name_len
        bne .compare            ; more characters to compare
        ldx rel_file_no
        lda #1                  ; this file has a cache
        sta cache_exists,x
        rts
.not_this_one
        lda scanning_parts
        beq .done               ; the whole file was the only candidate
        ldx rel_file_no
        inx
        cpx #FILE_SLOTS
        bne .next_file          ; try the next part
.done   rts

;---------------------------------------------------------------- caches
; Does:  Looks at the vi64 cache of a file (the directory showed one):
;        opens it and reads its header.
; Wants: X = the file (0 or a part).
; Gives: A = CACHE_IS_FOREIGN if it is not vi64's cache of that file,
;        CACHE_IS_CLEAN if all its edits are in the file, or
;        CACHE_HAS_EDITS (edits not written, or vi64 did not close it).
!zone check_one_cache
check_one_cache
.bytes_read = scratch_b
.magic_len  = 4                 ; "vi64" starts the header
.first_byte = 1                 ; read the record from its first byte
        jsr select_file         ; the file's name and place
        jsr make_cache_name     ; its cache's name
        jsr dos_text_clear      ; open the cache by its place and name alone
        jsr dos_text_add_prefix ; (place,
        jsr dos_text_add_cache_name ; name): the drive uses the record length
        lda #LF_REL             ; it was made with, so any REL file opens and
        jsr open_file_quietly   ; its header tells whether it is a cache
        bcc .opened             ; it is open
        jmp .foreign            ; it cannot be opened: not a cache we know
.opened
        jsr dos_text_clear      ; go to record 1, the header:
        lda #DOS_POSITION       ; "P", channel, record (two bytes), byte
        jsr dos_text_add        ; "P",
        lda #DOS_CHANNEL_OFS+LF_REL
        jsr dos_text_add        ; the channel,
        lda #<CACHE_HEADER_REC
        jsr dos_text_add        ; the record number (low byte),
        lda #>CACHE_HEADER_REC
        jsr dos_text_add        ; (high byte),
        lda #.first_byte
        jsr dos_text_add        ; the byte within the record
        jsr send_command        ; send it
        ldx #CACHE_HEADER_KEEP-1
        lda #0
        ; clear our copy of the header (the drive leaves out 0 bytes at its end)
.clear  sta cache_header,x
        dex
        bpl .clear              ; until all of it is clear
        ldx #LF_REL
        jsr KERNAL_CHKIN        ; ROM: read from the cache
        bcs .close              ; not possible: just close it
        lda #0
        sta IO_STATUS
        sta .bytes_read
        ; read the record to its end, keeping its start
.read_byte
        jsr KERNAL_CHRIN        ; ROM: one byte of the header
        ldx .bytes_read
        cpx #CACHE_HEADER_KEEP
        bcs .check_end          ; past what we keep: drop it
        sta cache_header,x
        inc .bytes_read
.check_end
        lda IO_STATUS
        beq .read_byte          ; not the end of the record yet
        jsr KERNAL_CLRCHN       ; ROM: back to the keyboard
        jsr read_drive_status   ; read the drive's status, which clears any error
.close  jsr KERNAL_CLRCHN       ; ROM: back to the keyboard
        lda #LF_REL
        jsr KERNAL_CLOSE        ; ROM: close the cache
        ldx #.magic_len-1
        ; it must start with "vi64": compare byte by byte
.check_magic
        lda cache_header,x
        cmp vi64_magic,x
        bne .foreign            ; it does not: not a vi64 cache
        dex
        bpl .check_magic        ; more bytes to compare
        lda cache_header+CACHE_H_NAME_LEN ; it must be the cache of this very file
        cmp cur_name_len
        bne .foreign            ; the name has another length
        tax
        dex
        ; compare the name, last character first
.check_name
        lda cache_header+CACHE_H_NAME,x
        cmp cur_name,x
        bne .foreign            ; another name
        dex
        bpl .check_name         ; more characters to compare
        lda cache_header+CACHE_H_MODIFIED
        bne .has_edits          ; edits that are not in the file
        lda cache_header+CACHE_H_CLEAN
        beq .has_edits          ; vi64 did not close it cleanly: assume edits
        lda #CACHE_IS_CLEAN
        rts
.has_edits
        lda #CACHE_HAS_EDITS
        rts
.foreign
        lda #CACHE_IS_FOREIGN
        rts

; Does:  Checks the caches of a range of files; clean ones are marked to
;        be deleted. Those holding edits are listed, with advice.
; Wants: first_file, last_file; cache_exists.
; Gives: cache_to_delete; carry set if any of them holds edits that are
;        not in its file.
!zone check_caches
check_caches
.found_edits = scratch_d
        lda #0
        sta .found_edits
        ldx first_file
        ; look at each file in the range
.next_file
        stx file_no
        lda cache_exists,x
        beq .file_done          ; no cache to check
        jsr check_one_cache     ; what kind of cache is it?
        ldx file_no
        cmp #CACHE_IS_CLEAN
        bne .not_clean          ; not a clean cache
        sta cache_to_delete,x   ; clean: delete it when its file changes
.not_clean
        cmp #CACHE_HAS_EDITS
        bne .file_done          ; no unsaved edits
        lda .found_edits
        bne .list_file          ; the heading is printed already
        inc .found_edits
        ldx #<m_unsaved
        ldy #>m_unsaved
        jsr print               ; the heading
.list_file
        jsr space               ; indent the name
        jsr space               ; (two blanks)
        ldx file_no
        jsr make_name           ; the file's name
        jsr print_cur_name      ; listed
        jsr newline             ; one name to a line
.file_done
        ldx file_no
        cpx last_file
        beq .all_checked        ; that was the last one
        inx
        bne .next_file          ; on to the next file
.all_checked
        lda .found_edits
        beq .no_edits           ; nothing unsaved anywhere
        ldx #<m_unsaved_advice
        ldy #>m_unsaved_advice
        jsr print               ; what to do about it
        sec                     ; report: stop here
        rts
.no_edits
        clc                     ; report: go ahead
        rts

; Does:  Deletes the clean caches marked to be deleted, for a range of
;        files.
; Wants: first_file, last_file; cache_to_delete.
; Gives: A = how many were deleted.
!zone delete_clean_caches
delete_clean_caches
.deleted = scratch_c
        lda #0
        sta .deleted
        ldx first_file
        ; look at each file in the range
.next_file
        stx file_no
        lda cache_to_delete,x
        beq .file_done          ; nothing to delete for this file
        jsr select_file         ; the file's name and place
        jsr make_cache_name     ; its cache's name
        sec
        jsr delete_file         ; delete the cache
        inc .deleted
.file_done
        ldx file_no
        cpx last_file
        beq .all_done           ; that was the last one
        inx
        bne .next_file          ; on to the next file
.all_done
        lda .deleted
        rts

;---------------------------------------------------------------- data
; Does:  Fills the data buffer from the file being read. RUN/STOP is
;        checked every 256 bytes.
; Wants: The file open as LF_SRC.
; Gives: data_ptr = DATA_BUF, buffer_end = where the data ends,
;        end_of_file = 1 once the file's last byte is in; carry set on a
;        read error.
!zone fill_buffer
fill_buffer
        lda #<DATA_BUF
        sta data_ptr
        lda #>DATA_BUF
        sta data_ptr+1
        ldx #LF_SRC
        jsr KERNAL_CHKIN        ; ROM: read from the file
        bcs .failed             ; not possible
        lda #0
        sta IO_STATUS
        ; read byte after byte until the buffer is full or the file ends
.read_byte
        jsr KERNAL_CHRIN        ; ROM: one byte of the file
        ldy #0
        sta (data_ptr),y
        inc data_ptr
        bne .check_status       ; still within the same 256 bytes
        inc data_ptr+1
        jsr check_stop_key      ; every 256 bytes: has RUN/STOP been pressed?
.check_status
        lda IO_STATUS
        bne .status_set         ; the end of the file, or an error
        lda data_ptr+1
        cmp #>DATA_BUF_END
        bne .read_byte          ; room for more
        beq .filled             ; (always taken) the buffer is full
.status_set
        and #IO_ERRORS
        bne .failed             ; a time-out, or no drive: a read error
        lda #1                  ; the end of the file: its last byte is in
        sta end_of_file
.filled jsr KERNAL_CLRCHN       ; ROM: back to the keyboard
        lda data_ptr            ; the data ends here
        sta buffer_end
        lda data_ptr+1
        sta buffer_end+1
        lda #<DATA_BUF          ; work starts at the beginning
        sta data_ptr
        lda #>DATA_BUF
        sta data_ptr+1
        clc                     ; report: read
        rts
.failed jsr KERNAL_CLRCHN       ; ROM: back to the keyboard
        sec                     ; report: a read error
        rts

; Does:  Writes a run of data to the file being written, counting its
;        bytes and lines. RUN/STOP is checked every 256 bytes.
; Wants: data_ptr, data_end = the run; the file open as LF_DST.
; Gives: The bytes written; total_bytes, part_lines, total_lines counted;
;        data_ptr = data_end.
!zone write_run
write_run
        ldx #LF_DST
        jsr KERNAL_CHKOUT       ; ROM: write to the output file
        bcs .done               ; not possible
        ; write byte after byte until data_end is reached
.next_byte
        lda data_ptr
        cmp data_end
        bne .write_byte         ; not there yet
        lda data_ptr+1
        cmp data_end+1
        beq .done               ; the whole run is written
.write_byte
        ldy #0
        lda (data_ptr),y
        sta last_byte
        jsr KERNAL_CHROUT       ; ROM: write the byte to the file
        lda last_byte
        cmp #PET_RETURN
        bne .count              ; not the end of a line
        jsr count_line          ; a line ends here
.count  jsr count_byte          ; one byte more written
        inc data_ptr
        bne .next_byte          ; still within the same 256 bytes
        inc data_ptr+1
        jsr check_stop_key      ; every 256 bytes: has RUN/STOP been pressed?
        jmp .next_byte          ; on to the next byte
.done   jmp KERNAL_CLRCHN       ; ROM: back to keyboard and screen (and return)

; Does:  Counts one line more, in this part and in total.
; Wants: Nothing.
; Gives: part_lines and total_lines (3 bytes each) one more.
!zone count_line
count_line
        inc part_lines
        bne .total              ; no carry into the next byte
        inc part_lines+1
        bne .total              ; no carry into the third byte
        inc part_lines+2
.total  inc total_lines
        bne .done               ; no carry into the next byte
        inc total_lines+1
        bne .done               ; no carry into the third byte
        inc total_lines+2
.done   rts

; Does:  Counts one byte more written.
; Wants: Nothing.
; Gives: total_bytes (3 bytes) one more.
!zone count_byte
count_byte
        inc total_bytes
        bne .done               ; no carry into the next byte
        inc total_bytes+1
        bne .done               ; no carry into the third byte
        inc total_bytes+2
.done   rts

; Does:  Shows the line count of the part just done: "name01   500 lines".
;        A last line without a RETURN counts as a line too.
; Wants: cur_name; part_lines; last_byte (the part's last byte).
; Gives: The line on the screen.
!zone show_part_lines
show_part_lines
.count_width = 6                ; the count is right-aligned in 6 places
        jsr print_cur_name      ; the part's name
        lda #COUNT_COLUMN       ; blanks up to the count's column
        sec
        sbc cur_name_len
        tax
        ; print the blanks one by one
.pad    jsr space               ; one blank
        dex
        bne .pad                ; more blanks to print
        lda last_byte
        cmp #PET_RETURN
        beq .show_count         ; the part ends with a RETURN
        jsr count_line          ; a last line without a RETURN counts too,
        lda #PET_RETURN         ; but only once
        sta last_byte
.show_count
        lda part_lines
        sta number
        lda part_lines+1
        sta number+1
        lda part_lines+2
        sta number+2
        lda #.count_width
        jsr print_number        ; the count
        ldx #<m_lines
        ldy #>m_lines
        jsr print               ; " lines"
        jmp newline             ; end the line (and return from there)

; Does:  Shows the totals: "1234 lines, 56789 bytes".
; Wants: total_lines, total_bytes (3 bytes each).
; Gives: The line on the screen.
show_totals
        ldx #<total_lines
        ldy #>total_lines
        jsr print_counter       ; the lines
        ldx #<m_lines_comma
        ldy #>m_lines_comma
        jsr print               ; " lines, "
        ldx #<total_bytes
        ldy #>total_bytes
        jsr print_counter       ; the bytes
        ldx #<m_bytes
        ldy #>m_bytes
        jmp print               ; " bytes" (and return from there)

; Does:  Asks for the whole file (a disk command at the prompt is carried
;        out, and it asks again), checks the drive and opens its command
;        channel.
; Wants: X/Y = the prompt (low/high).
; Gives: Carry clear and file_name, file_name_len, file_place, the
;        drive's command channel (logical file 15) open; carry set to quit
;        (an empty line, or the back-arrow).
!zone ask_whole_file
ask_whole_file
        stx message_ptr
        sty message_ptr+1
        ; ask until a usable answer comes
.ask_again
        ldx message_ptr
        ldy message_ptr+1
        jsr print               ; the prompt
        ldx #INPUT_MAX
        jsr read_line           ; let the user type the answer
        bcs .quit               ; cancelled
        jsr disk_command        ; a disk command?
        bcs .ask_again          ; yes: done; ask again
        lda #FILE_NAME_MAX
        sta name_max
        jsr parse_file_spec     ; take the answer apart
        bcs .ask_again          ; a bad entry: ask again
        cmp #0
        beq .quit               ; an empty line: quit
        lda device
        cmp shown_device
        beq .same_drive         ; the drive did not change
        sta shown_device
        jsr show_drive          ; show the new drive
.same_drive
        ldy parts_name_len
        beq .ask_again          ; "#9" alone: ask for a name on that drive
        sty file_name_len
        dey
        ; copy the name to file_name, last character first
.copy_name
        lda parts_name,y
        sta file_name,y
        dey
        bpl .copy_name          ; more characters to copy
        lda #LF_CMD2            ; a parts drive from an earlier answer
        jsr KERNAL_CLOSE        ; ROM: is no longer needed
        lda #LF_CMD
        sta command_file
        jsr open_command_channel ; talk to the drive
        bcs .ask_again          ; no such drive: ask again
        ldx #0
        jsr save_place          ; this is the whole file's place
        clc                     ; report: a file was named
        rts
.quit   sec                     ; report: quit
        rts

; Does:  Asks where the parts are: RETURN for next to the file, or a drive
;        and/or a place, with a name for the parts if it is not the file's
;        ("#9", "3:", "#9 3:", "//dir/:", "#9 notes"). The back-arrow quits
;        the program.
; Wants: file_place, file_name.
; Gives: parts_name, parts_name_len, parts_place; logical file 14 open as
;        the command channel if the parts are on another drive.
!zone ask_parts_place
ask_parts_place
        ; ask until a usable answer comes
.ask_again
        ldx #<m_parts_on
        ldy #>m_parts_on
        jsr print               ; the prompt
        ldx #INPUT_MAX_PARTS
        jsr read_line           ; let the user type the answer
        bcc .parse              ; typed
        jmp quit                ; cancelled: leave the program
.parse  lda file_place+PLACE_DEVICE ; the whole file's drive, unless "#n" is typed
        sta device
        jsr disk_command        ; a disk command?
        bcc .not_command        ; no
        ldx #0                  ; yes: done; the whole file's place again
        jsr select_place        ; (its command channel, for what follows)
        lda #LF_CMD             ; (open on its drive again)
        sta command_file
        jsr open_command_channel ; (the file's drive answered before)
        jmp .ask_again          ; and ask again
.not_command
        lda #PARTS_NAME_MAX
        sta name_max
        lda #1                  ; a prefix without a name is fine here
        sta name_optional
        jsr parse_file_spec     ; take the answer apart
        ldy #0                  ; (without disturbing its result)
        sty name_optional
        bcs .ask_again          ; a bad entry: ask again
        cmp #0
        bne .use_prefix         ; something was typed
        sta parts_name_len      ; an empty line: everything as for the file
.use_prefix
        lda prefix_len
        ora device_given
        bne .use_name           ; a drive or a prefix was typed
        ldy #PREFIX_MAX         ; neither: the whole file's prefix applies
        ; copy its length and characters
.copy_prefix
        lda file_place+PLACE_PREFIX_LEN,y
        sta prefix_len,y
        dey
        bpl .copy_prefix        ; more bytes to copy
.use_name
        lda parts_name_len
        bne .channel            ; a name was typed
        lda file_name_len       ; no name: the parts take the file's name
        cmp #PARTS_NAME_MAX+1
        bcc .name_fits          ; short enough for two digits more
        ldx #<m_need_name
        ldy #>m_need_name
        jsr print               ; ask for a shorter name
        jmp .ask_again          ; and ask again
.name_fits
        sta parts_name_len
        tay
        dey
        ; copy the file's name, last character first
.copy_name
        lda file_name,y
        sta parts_name,y
        dey
        bpl .copy_name          ; more characters to copy
.channel
        lda device              ; which command channel?
        cmp file_place+PLACE_DEVICE
        bne .other_drive        ; another drive: it needs its own
        lda #LF_CMD2            ; the same drive: share logical file 15
        jsr KERNAL_CLOSE        ; ROM: a second channel from before is not needed
        lda #LF_CMD
        sta command_file
        bne .save               ; (always taken) keep the place
.other_drive
        lda #LF_CMD2
        sta command_file
        jsr open_command_channel ; talk to the other drive
        bcs .ask_again_far      ; no such drive: ask again
.save   ldx #1
        jsr save_place          ; this is the parts' place
        jsr check_not_own_part  ; would the file be one of its own parts?
        bcs .ask_again_far      ; it would: ask again
        clc                     ; report: done
        rts
.ask_again_far
        jmp .ask_again          ; ask again (too far away for a branch)

; Does:  Tells whether the whole file would be one of its own parts: both
;        in the same place (same drive, same prefix), and the file's name
;        is the parts' name followed by 01 to 99. If so, says so.
; Wants: file_place, parts_place, file_name, parts_name.
; Gives: Carry set (after a message) if it would be, else clear.
!zone check_not_own_part
check_not_own_part
.tens   = scratch_word          ; the first digit
.digits = 2                     ; a part number has two digits
        lda file_place+PLACE_DEVICE
        cmp parts_place+PLACE_DEVICE
        bne .not_own            ; different drives
        lda file_place+PLACE_PREFIX_LEN
        cmp parts_place+PLACE_PREFIX_LEN
        bne .not_own            ; different prefixes
        tay
        beq .compare_names      ; no prefixes at all
        dey
        ; compare the prefixes, last character first
.compare_prefix
        lda file_place+PLACE_PREFIX,y
        cmp parts_place+PLACE_PREFIX,y
        bne .not_own            ; different prefixes
        dey
        bpl .compare_prefix     ; more characters to compare
.compare_names
        lda file_name_len
        sec
        sbc #.digits
        cmp parts_name_len
        bne .not_own            ; not two characters longer than the parts' name
        ldy #0
        ; compare the start of the file's name with the parts' name
.compare_char
        cpy parts_name_len
        beq .check_number       ; all of the parts' name matches
        lda file_name,y
        cmp parts_name,y
        bne .not_own            ; different
        iny
        bne .compare_char       ; next character
.check_number
        lda file_name,y         ; the first digit
        sec
        sbc #PET_ZERO
        cmp #DIGITS_IN_BASE
        bcs .not_own            ; not a digit
        sta .tens
        lda file_name+1,y       ; the second digit
        sec
        sbc #PET_ZERO
        cmp #DIGITS_IN_BASE
        bcs .not_own            ; not a digit
        ora .tens
        beq .not_own            ; "00" is not a part
        ldx #<m_own_part
        ldy #>m_own_part
        jsr print               ; say why the answer cannot be used
        sec                     ; report: it would be one of its parts
        rts
.not_own
        clc                     ; report: fine
        rts

; Does:  Shows which drive is in use: "drive 8".
; Wants: device.
; Gives: The line on the screen.
show_drive
        ldx #<m_drive
        ldy #>m_drive
        jsr print               ; "drive "
        lda device
        jsr print_byte_value    ; its number
        jmp newline             ; end the line (and return from there)

;---------------------------------------------------------------- start / exit
; Does:  Gets a tool going: all variables 0, the stack position remembered
;        for quit, lower case on a clear screen, the drive it was loaded
;        from (drive 8 if not a disk drive), then the splash screen (see
;        show_splash).
; Wants: To be called first, from the tool's start (with BASIC's stack).
; Gives: device, shown_device, basic_stack; a clear screen.
!zone start_up
start_up
        lda #<common_end        ; clear the variables, from their start
        sta string_ptr
        lda #>common_end
        sta string_ptr+1
        ldy #0
        ; clear one byte after another up to vars_end
.clear_byte
        tya
        sta (string_ptr),y
        inc string_ptr
        bne .check_end          ; still within the same 256 bytes
        inc string_ptr+1
.check_end
        lda string_ptr
        cmp #<vars_end
        bne .clear_byte         ; not at the end yet
        lda string_ptr+1
        cmp #>vars_end
        bne .clear_byte         ; not at the end yet
        tsx                     ; remember the stack as it was when BASIC
        inx                     ; called the program (above start_up's
        inx                     ; return address), for quit
        stx basic_stack
        lda #PET_LOWER_CASE
        jsr KERNAL_CHROUT       ; ROM: switch to lower/upper case
        lda #PET_CLEAR
        jsr KERNAL_CHROUT       ; ROM: clear the screen
        lda LAST_DEVICE         ; the drive of the last LOAD
        cmp #DRIVE_FIRST
        bcs .is_drive           ; a disk drive
        lda #DRIVE_FIRST        ; loaded from tape or so: use drive 8
.is_drive
        sta device
        sta shown_device
        jmp show_splash         ; the splash screen, if there is one (and return from there)

;---------------------------------------------------------------- splash screen
; Does:  Shows the splash screen, if the file SPLASH is on the drive the
;        tool was loaded from: a picture made of characters of its own,
;        shown for three seconds or until a key is pressed (the key is
;        dropped). Without the file, or if it is not a SPLASH file, the
;        tool simply starts (the drive's "file not found" is read, so
;        that its light stops blinking). The file is data only
;        (tools/mksplash.py makes it and describes it); it is loaded at
;        SPLASH_LOAD. Its characters go to SPLASH_CHARS, the picture to
;        SPLASH_SCREEN (the rest of that screen shows character 0) and
;        the characters' colours to colour memory, under the blank text
;        screen. Afterwards the video chip, the colours and the screen are
;        as they were.
; Wants: device; nothing yet in $8000-$9fff, $c000-$cfff (as at the
;        start).
; Gives: A clear screen; the command channel open if SPLASH was missing.
!zone show_splash
show_splash
.data       = src_ptr           ; (shared pointer) the next byte of the file
.place      = dst_ptr           ; (shared pointer) where characters go
.colour     = heap_ptr          ; (shared pointer) where their colours go
.palette    = word_ptr          ; (shared pointer) the characters' colours
.left       = scratch_word      ; characters, then rows, still to do
.column     = scratch_word+1    ; the column in a row; the clock at the start
        lda KERNAL_MESSAGES
        pha                     ; (kept on the stack)
        lda #0
        sta KERNAL_MESSAGES     ; no "searching for" or "loading"
        lda #splash_name_end-splash_name
        ldx #<splash_name
        ldy #>splash_name
        jsr KERNAL_SETNAM       ; ROM: the file SPLASH,
        lda #0
        ldx device
        ldy #SA_LOAD_HERE
        jsr KERNAL_SETLFS       ; ROM: on the tool's drive, to our address
        lda #LOAD_NOT_VERIFY
        ldx #<SPLASH_LOAD
        ldy #>SPLASH_LOAD
        jsr KERNAL_LOAD         ; ROM: load it
        stx splash_end          ; where it ends
        sty splash_end+1
        tax                     ; (the error, if any)
        pla
        sta KERNAL_MESSAGES     ; the messages as they were
        bcc .check_magic_start  ; loaded
        cpx #LOAD_NOT_FOUND
        bne .done               ; no drive: nothing more to do
        lda #LF_CMD             ; no such file: read the drive's message,
        sta command_file        ; so that its light stops blinking
        jmp open_command_channel ; (and return from there)
.check_magic_start
        ldx #SPLASH_MAGIC_LEN-1
        ; the file must start with SPLASH's mark, compared from its end
.check_magic
        lda SPLASH_LOAD,x
        cmp splash_magic,x
        bne .done               ; not a SPLASH file: no splash screen
        dex
        bpl .check_magic        ; the byte before
        lda SPLASH_LOAD+SPLASH_COUNT
        beq .done               ; no characters
        lda SPLASH_LOAD+SPLASH_WIDTH
        beq .done               ; no width
        clc
        adc SPLASH_LOAD+SPLASH_COLUMN
        bcs .done               ; far too wide
        cmp #SCREEN_WIDTH+1
        bcs .done               ; wider than the screen
        lda SPLASH_LOAD+SPLASH_HEIGHT
        beq .done               ; no height
        clc
        adc SPLASH_LOAD+SPLASH_ROW
        bcs .done               ; far too high
        cmp #SCREEN_ROWS+1
        bcc .copy_chars         ; it fits on the screen
.done   rts
        ; the characters, to SPLASH_CHARS
.copy_chars
        lda #<(SPLASH_LOAD+SPLASH_HEADER_LEN)
        sta .data
        lda #>(SPLASH_LOAD+SPLASH_HEADER_LEN)
        sta .data+1
        lda #<SPLASH_CHARS
        sta .place
        lda #>SPLASH_CHARS
        sta .place+1
        lda SPLASH_LOAD+SPLASH_COUNT
        sta .left
        ; copy one character after another
.copy_char
        ldy #CHAR_BYTES-1
        ; its bytes, the last first
.copy_char_byte
        lda (.data),y
        sta (.place),y
        dey
        bpl .copy_char_byte     ; the byte before
        lda #CHAR_BYTES
        ldx #.place
        jsr add_to_pointer      ; the next character's place
        lda #CHAR_BYTES
        ldx #.data
        jsr add_to_pointer      ; and its bytes
        dec .left
        bne .copy_char          ; more characters
        lda .data               ; their colours come next,
        sta .palette
        lda .data+1
        sta .palette+1
        lda SPLASH_LOAD+SPLASH_COUNT
        ldx #.data
        jsr add_to_pointer      ; then the picture
        lda #0
        tax
        ; the screen shows character 0 everywhere first
.blank_screen
        sta SPLASH_SCREEN,x
        sta SPLASH_SCREEN+256,x
        sta SPLASH_SCREEN+512,x
        sta SPLASH_SCREEN+(SPLASH_SCREEN_PAGES-1)*256,x
        inx
        bne .blank_screen       ; until each page is done
        lda #<SPLASH_SCREEN
        sta .place
        lda #>SPLASH_SCREEN
        sta .place+1
        lda SPLASH_LOAD+SPLASH_COLUMN
        ldx #.place
        jsr add_to_pointer      ; to the picture's column
        ldy SPLASH_LOAD+SPLASH_ROW
        beq .rows               ; it starts on the top row
        ; and down a row at a time to its top
.down_a_row
        lda #SCREEN_WIDTH
        jsr add_to_pointer      ; (X is still .place) one row down
        dey
        bne .down_a_row         ; more rows down
.rows   lda SPLASH_LOAD+SPLASH_HEIGHT
        sta .left
        ; the picture, a row at a time
.picture_row
        lda .place              ; the same place in colour memory
        sta .colour
        lda .place+1
        clc
        adc #>(COLOUR_RAM-SPLASH_SCREEN)
        sta .colour+1
        ldy #0
        ; each character of the row, and its colour
.picture_char
        lda (.data),y
        sta (.place),y
        sty .column
        tay
        lda (.palette),y        ; (the character's colour)
        ldy .column
        sta (.colour),y
        iny
        cpy SPLASH_LOAD+SPLASH_WIDTH
        bne .picture_char       ; more in the row
        tya
        ldx #.data
        jsr add_to_pointer      ; past the row in the file
        lda #SCREEN_WIDTH
        ldx #.place
        jsr add_to_pointer      ; and one row down
        dec .left
        bne .picture_row        ; more rows
        lda .data               ; the file must end there
        cmp splash_end
        bne .wrong_length       ; it does not: no splash screen
        lda .data+1
        cmp splash_end+1
        beq .show               ; it does
.wrong_length
        rts
        ; show it
.show   lda VIC_MEMORY_SETUP
        sta splash_vic_setup    ; (the video chip as it was)
        lda VIC_BORDER
        sta splash_border
        lda VIC_BACKGROUND
        sta splash_background
        lda SPLASH_LOAD+SPLASH_BORDER
        sta VIC_BORDER
        lda SPLASH_LOAD+SPLASH_BACKGROUND
        sta VIC_BACKGROUND
        lda CIA2_PORT_A
        and #255-VIC_BANK_BITS
        sta CIA2_PORT_A         ; the video chip looks at bank 3,
        lda #SPLASH_VIC_SETUP
        sta VIC_MEMORY_SETUP    ; at the picture
        lda JIFFY_LOW
        sta .column             ; (the time now)
        ; wait until the time is up or a key is pressed
.wait   lda KEYS_WAITING
        bne .key                ; a key: enough
        lda JIFFY_LOW
        sec
        sbc .column
        cmp #SPLASH_JIFFIES
        bcc .wait               ; not long enough yet
        bcs .over               ; (always taken) time is up
.key    lda #0
        sta KEYS_WAITING        ; the keys are not meant for the tool
.over   lda CIA2_PORT_A
        ora #VIC_BANK_BITS
        sta CIA2_PORT_A         ; back to bank 0,
        lda splash_vic_setup
        sta VIC_MEMORY_SETUP    ; the text screen
        lda splash_border
        sta VIC_BORDER          ; and its colours
        lda splash_background
        sta VIC_BACKGROUND
        lda #PET_CLEAR
        jmp KERNAL_CHROUT       ; ROM: clear it again, colour memory too (and return from there)

; Does:  Adds a number to a pointer in zero page.
; Wants: A = the number; X = the pointer's zero page address.
; Gives: The pointer moved on. X is kept.
!zone add_to_pointer
add_to_pointer
        clc
        adc 0,x
        sta 0,x
        bcc .done               ; no carry
        inc 1,x
.done   rts

; Does:  Leaves the program from wherever it is: the program's own
;        cleanup, every file closed, then back to BASIC.
; Wants: basic_stack (from start_up).
; Gives: Does not return to its caller: it returns to BASIC.
quit    jsr cleanup             ; the program's own tidying (see its source)
        jsr close_all_files     ; close everything
        ldx basic_stack         ; drop whatever is on the stack
        txs
        rts                     ; back to BASIC

; Does:  Checks the RUN/STOP key (every 256 bytes read or written); if it
;        is down, says "stopped." and quits.
; Wants: Nothing.
; Gives: Nothing if the key is not down; else it does not return.
!zone check_stop_key
check_stop_key
        jsr KERNAL_STOP         ; ROM: is RUN/STOP down?
        bne .not_pressed        ; no: carry on
        jsr KERNAL_CLRCHN       ; ROM: back to keyboard and screen
        ldx #<m_stopped
        ldy #>m_stopped
        jsr print               ; "stopped."
        jmp quit                ; and leave
.not_pressed
        rts

; Does:  Reports a read error with the drive's message, and quits.
; Wants: The drive's command channel open.
; Gives: Does not return.
!zone report_read_error
report_read_error
        ldx #<m_read_error
        ldy #>m_read_error
        jsr print               ; "read error: "
        jsr read_drive_status   ; what the drive says
        bcs .leave              ; it says nothing
        jsr print_drive_status  ; show it
.leave  jmp quit                ; and leave

; Does:  After closing a file that was written: asks the drive whether it
;        accepted all of it.
; Wants: The drive's command channel open.
; Gives: Carry clear if so; carry set, after a message, if not (a full
;        disk, or no drive).
!zone check_write_ok
check_write_ok
        jsr read_drive_status   ; ask the drive
        bcs .no_answer          ; no answer
        cmp #DOS_FIRST_ERROR
        bcc .done               ; no error
        jsr print_drive_status  ; show the error
        sec                     ; report: failed
.done   rts
.no_answer
        ldx #<m_no_device
        ldy #>m_no_device
        jsr print               ; the drive is gone
        sec                     ; report: failed
        rts

;---------------------------------------------------------------- texts
s_seq_read  !pet ",s,r", 0
s_seq_write !pet ",s,w", 0
m_drive     !pet "drive ", 0
m_parts_on  !pet "parts on: ", 0
m_need_name !pet "parts need a shorter name: type one,", PET_RETURN
            !pet "like notes, #9 notes or 3:notes.", PET_RETURN, 0
m_own_part  !pet "the file would be one of its parts.", PET_RETURN, 0
m_no_device !pet "device not present", PET_RETURN, 0
m_bad_drive !pet "drive numbers are 8 to 30", PET_RETURN, 0
m_bad_name  !pet "names: 1-16 characters (parts: 1-14),", PET_RETURN
            !pet "no , * ? = ", PET_QUOTE, PET_RETURN, 0
m_unsaved   !pet "vi64 has unsaved edits in:", PET_RETURN, 0
m_unsaved_advice
            !pet "open each in vi64: :w keeps the edits,", PET_RETURN
            !pet ":e! drops them. then try again.", PET_RETURN, 0
m_lines     !pet " lines", 0
m_lines_comma
            !pet " lines, ", 0
m_bytes     !pet " bytes", PET_RETURN, 0
m_stopped   !pet PET_RETURN, "stopped.", PET_RETURN, 0
m_read_error
            !pet "read error: ", 0
vi64_magic  !pet "vi64"         ; how every vi64 cache header starts
splash_name !pet "splash"       ; the splash screen's file
splash_name_end
splash_magic !pet "spl"         ; how a SPLASH file starts: "SPL" (as PETSCII
            !byte 1             ; letters) and the version

common_end
;---------------------------------------------------------------- variables
; The variables follow the program (start_up clears them).
INPUT_SIZE    = 40
NAME_SIZE     = FILE_NAME_MAX
CUR_NAME_SIZE = FILE_NAME_MAX+1
DOS_TEXT_SIZE = 64
STATUS_SIZE   = STATUS_TEXT_MAX+1
DIR_LINE_SIZE = DIR_LINE_MAX+1

basic_stack   = common_end      ; the stack as BASIC left it (for quit)
device        = basic_stack+1   ; the current place: drive,
command_file  = device+1        ; the logical file of its command channel,
prefix_len    = command_file+1  ; and the prefix
prefix        = prefix_len+1    ; PREFIX_MAX
PLACE_SIZE    = 3+PREFIX_MAX    ; a place copies these four variables:
PLACE_DEVICE  = device-device   ; where each of them is within a place
PLACE_PREFIX_LEN = prefix_len-device
PLACE_PREFIX  = prefix-device
file_place    = prefix+PREFIX_MAX ; PLACE_SIZE: the whole file's place
parts_place   = file_place+PLACE_SIZE ; PLACE_SIZE: the parts' place
shown_device  = parts_place+PLACE_SIZE ; the drive last shown on the screen
input_max     = shown_device+1  ; the most characters read_line takes
input_len     = input_max+1
input_buf     = input_len+1     ; INPUT_SIZE: the typed line
file_name_len = input_buf+INPUT_SIZE
file_name     = file_name_len+1 ; NAME_SIZE: the whole file's name
parts_name_len= file_name+NAME_SIZE
parts_name    = parts_name_len+1 ; NAME_SIZE: the parts' name (also the name parse_file_spec found)
cur_name_len  = parts_name+NAME_SIZE
cur_name      = cur_name_len+1  ; CUR_NAME_SIZE: the name of the file at hand
cache_name_len= cur_name+CUR_NAME_SIZE
cache_name    = cache_name_len+1 ; CUR_NAME_SIZE: its vi64 cache's name
dos_text_len  = cache_name+CUR_NAME_SIZE
dos_text      = dos_text_len+1  ; DOS_TEXT_SIZE: a name or command for the drive
drive_status_len = dos_text+DOS_TEXT_SIZE
drive_status  = drive_status_len+1 ; STATUS_SIZE: the drive's last message
dir_line_len  = drive_status+STATUS_SIZE
dir_line      = dir_line_len+1  ; DIR_LINE_SIZE: a line of a directory listing
entry_name_len= dir_line+DIR_LINE_SIZE
entry_name    = entry_name_len+1 ; NAME_SIZE: the name in that line
entry_blocks  = entry_name+NAME_SIZE ; 2: its size in blocks
file_blocks   = entry_blocks+2  ; 2: the whole file's size in blocks
cache_header  = file_blocks+2   ; CACHE_HEADER_KEEP: the start of a cache's header
seq_exists    = cache_header+CACHE_HEADER_KEEP ; FILE_SLOTS: file X exists (0 = the whole file)
cache_exists  = seq_exists+FILE_SLOTS ; FILE_SLOTS: file X has a REL file named as its cache
cache_to_delete = cache_exists+FILE_SLOTS ; FILE_SLOTS: file X has a clean vi64 cache to delete
number_digits = cache_to_delete+FILE_SLOTS ; NUMBER_DIGITS: digits of a number to print
number        = number_digits+NUMBER_DIGITS ; 3: a number to print or read
scratch_word  = number+3        ; 2: shared work bytes, used through local names
scratch_a     = scratch_word+2
scratch_b     = scratch_a+1
scratch_c     = scratch_b+1
list_column   = scratch_c+1     ; where on the line list_old_parts is
print_width   = list_column+1   ; the width print_number pads to
scratch_d     = print_width+1
open_file_no  = scratch_d+1     ; the logical file being opened
open_secondary= open_file_no+1  ; and its secondary address
rel_file_no   = open_secondary+1 ; the file whose cache name is being compared
file_no       = rel_file_no+1   ; the file a loop over files is at
first_file    = file_no+1       ; the range of files to check or clean up
last_file     = first_file+1
end_of_file   = last_file+1     ; the file being read has no more data
last_byte     = end_of_file+1   ; the last byte written
buffer_end    = last_byte+1     ; 2: where the data in the buffer ends
message_ptr   = buffer_end+2    ; 2: a message to print again
part_lines    = message_ptr+2   ; 3: lines in this part
total_lines   = part_lines+3    ; 3: lines in all
total_bytes   = total_lines+3   ; 3: bytes in all
counted_lines = total_bytes+3   ; 3: lines counted before slicing
lines_in_99_parts = counted_lines+3 ; 3: 99 times lines_per_part
part_count    = lines_in_99_parts+3 ; parts made or found
current_part  = part_count+1    ; the part being joined
lines_per_part= current_part+1  ; 2: lines per part, as typed
lines_so_far  = lines_per_part+2 ; 2: lines in the part being written
output_open   = lines_so_far+2  ; a file is open for writing
work_started  = output_open+1   ; files are being changed (for the message on a stop)
name_max      = work_started+1  ; the longest name parse_file_spec accepts
name_optional = name_max+1      ; parse_file_spec accepts a prefix alone
device_given  = name_optional+1 ; parse_file_spec found "#drive"
scanning_parts= device_given+1  ; scan_directory looks for the parts (else the file)
splash_end    = scanning_parts+1 ; 2: where the SPLASH file ends in memory
splash_vic_setup = splash_end+2 ; the video chip's set-up before the splash screen,
splash_border = splash_vic_setup+1 ; the border's colour
splash_background = splash_border+1 ; and the background's
vars_end      = splash_background+1
