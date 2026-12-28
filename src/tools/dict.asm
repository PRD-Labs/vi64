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
; DICT - browse the dictionary one letter at a time, and add, change and
; remove words.
;
; A letter's file is read into memory (from the REU if it holds it): its
; words lie one after another in the text area, each ending with a
; RETURN, and the list holds a pointer to each word, in order. Reading
; puts the words in order, in small letters, without doubles (SPELL adds
; words at a file's end, out of order). Adding a word puts it at the end
; of the text area and its pointer into the list; removing one takes its
; pointer out. A changed letter is written to "dict.tmp" next to it, which
; then replaces it (and goes to the REU's copy too); it is written when
; another letter is chosen and when the program ends.
;======================================================================
!to "dict.prg", cbm
* = BASIC_START
        ; a one-line BASIC program, "2026 SYS 2061", that starts us
        !word basic_line_end, 2026 ; link to the next line; line number
        !byte BASIC_TOKEN_SYS
        !pet "2061"             ; the address of main, in decimal
        !byte 0                 ; the end of the line
basic_line_end
        !word 0                 ; no more lines

;---------------------------------------------------------------- layout
PTR_AREA     = $b000            ; the list: a pointer to each word, in order,
PTR_END      = IO_START         ; up to here
MAX_WORDS    = (PTR_END-PTR_AREA)/ENTRY_SIZE ; 4096 words to a letter
TEXT_END     = PTR_AREA         ; the words: from text_start up to here
MESSAGE_ROW  = 1                ; messages and questions
LIST_ROW     = 2                ; the words: rows 2-22
LIST_ROWS    = 21
HELP_ROW     = 23               ; the keys: rows 23-24
FIND_ROWS_UP = 10               ; a word found is shown this far down the list
INPUT_ROW_MAX= 24               ; the longest answer on the message row

; Does:  DICT's start (the SYS lands here): asks for the dictionary's
;        place, then shows a letter's words to browse and edit, a letter at
;        a time, acting on each key.
; Wants: To be started from BASIC.
; Gives: Does not return to a caller: it ends through quit, back to BASIC.
!zone main
main    jsr start_up            ; variables, screen, drive
        jsr dict_start          ; the dictionary's routines, the REU
        ldx #<m_title
        ldy #>m_title
        jsr print               ; what the program does
        jsr ask_dict_place      ; where the dictionary is
        jsr use_dict_place      ; talk to its drive
        bcc .dictionary         ; it answers
        jmp quit                ; it does not (the message is printed)
.dictionary
        jsr read_letter_files   ; which letters it has
        bcc .letters_known      ; read
        jmp quit                ; the directory cannot be read (the reason is printed)
.letters_known
        jsr reu_cache_start     ; the REU's copy of the dictionary
        jsr check_cached_letters ; (letters changed since are read again)
        ; ask for a letter until one can be shown (or the user quits)
.ask_letter
        ldx #<m_which_letter
        ldy #>m_which_letter
        jsr print               ; "letter: "
        ldx #1
        jsr read_line           ; one character
        bcc .typed              ; typed
        jmp quit                ; cancelled: leave
.typed  lda input_len
        bne .take               ; something was typed
        jmp quit                ; an empty line: leave
.take   lda input_buf
        jsr fold_letter         ; a letter?
        bcs .ask_letter         ; no: ask again
        sec
        sbc #PET_LETTER_A
        sta letter_no
        jsr load_letter         ; read its words
        bcs .ask_letter         ; they cannot be shown: ask again
        jsr draw_screen         ; show them
        ; act on one key after another until the user quits
.next_key
        jsr wait_key            ; the next key
        jsr do_key              ; act on it
        jmp .next_key           ; and wait for the next

; Does:  Acts on a key: calls its routine from the table (other keys do
;        nothing).
; Wants: A = the key.
; Gives: Whatever the routine does.
!zone do_key
do_key  ldx #0
        ; find the key in the table of keys
.find_key
        cmp key_codes,x
        beq .found              ; this one
        inx
        cpx #KEY_COUNT
        bne .find_key           ; try the next
        rts                     ; not a key we know
.found  lda key_actions_high,x  ; its routine's address less one, on the
        pha                     ; stack: rts goes there, and its own rts
        lda key_actions_low,x   ; comes back to do_key's caller
        pha
        rts                     ; call it

; The keys, and the routine for each (the address less one, for rts).
KEY_COUNT = 13
key_codes
        !byte KEY_CURSOR_DOWN, KEY_CURSOR_UP, PET_PLUS, PET_MINUS, KEY_HOME
        !byte PET_SLASH, PET_LETTER_A, PET_LETTER_C, PET_LETTER_D, PET_LETTER_L
        !byte PET_LETTER_Q, KEY_BACK_ARROW, KEY_RUN_STOP
key_actions_low
        !byte <(key_down-1), <(key_up-1), <(key_page_down-1), <(key_page_up-1), <(key_home-1)
        !byte <(key_find-1), <(key_add-1), <(key_change-1), <(key_delete-1), <(key_letter-1)
        !byte <(key_quit-1), <(key_quit-1), <(key_quit-1)
key_actions_high
        !byte >(key_down-1), >(key_up-1), >(key_page_down-1), >(key_page_up-1), >(key_home-1)
        !byte >(key_find-1), >(key_add-1), >(key_change-1), >(key_delete-1), >(key_letter-1)
        !byte >(key_quit-1), >(key_quit-1), >(key_quit-1)

; Does:  Tidies up before going back to BASIC (called by quit): BASIC's ROM
;        back.
; Wants: Nothing.
; Gives: As dict_end.
cleanup jmp dict_end            ; (returning from there)

; Does:  Waits for a key.
; Wants: Nothing.
; Gives: A = the key.
!zone wait_key
wait_key
        ; poll the keyboard until a key arrives
.wait   jsr KERNAL_GETIN        ; ROM: take a key from the keyboard buffer
        cmp #0
        beq .wait               ; no key yet
        rts

;---------------------------------------------------------------- keys
; Each routine returns to the key loop.

; Does:  The cursor-down key: the cursor to the next word. (Each key's
;        routine returns to the key loop.)
; Wants: cursor, word_count.
; Gives: cursor one on; the list shown.
!zone key_down
key_down
        lda cursor              ; is there a word after it?
        clc
        adc #1
        tax
        lda cursor+1
        adc #0
        cpx word_count
        sbc word_count+1
        bcs .done               ; no
        inc cursor              ; yes: there
        bne .moved              ; no carry into the high byte
        inc cursor+1
.moved  jsr show_cursor_moved   ; show it
.done   rts                     ; (the next key)

; Does:  The cursor-up key: the cursor to the word before.
; Wants: cursor.
; Gives: cursor one back; the list shown.
!zone key_up
key_up  lda cursor
        ora cursor+1
        beq .done               ; the first word: none before it
        lda cursor
        bne .low_byte           ; no borrow from the high byte
        dec cursor+1
.low_byte
        dec cursor
        jsr show_cursor_moved   ; show it
.done   rts                     ; (the next key)

; Does:  The + key: a page on (the cursor and the top).
; Wants: cursor, top, word_count.
; Gives: cursor and top moved; the list shown.
!zone key_page_down
key_page_down
        clc                     ; the cursor and the top a page on
        lda cursor
        adc #LIST_ROWS
        sta cursor
        bcc .top                ; no carry into the high byte
        inc cursor+1
.top    clc
        lda top
        adc #LIST_ROWS
        sta top
        bcc .clamp              ; no carry into the high byte
        inc top+1
.clamp  jsr clamp_cursor        ; (not past the last word)
        jsr show_cursor_moved   ; show it
        rts                     ; (the next key)

; Does:  The - key: a page back (or to the first word).
; Wants: cursor, top.
; Gives: cursor and top moved; the list shown.
!zone key_page_up
key_page_up
        sec                     ; the cursor a page back, or to the first
        lda cursor
        sbc #LIST_ROWS
        tax
        lda cursor+1
        sbc #0
        bcs .cursor_set         ; not before the first
        lda #0
        tax
.cursor_set
        stx cursor
        sta cursor+1
        sec                     ; the top a page back, or to the first
        lda top
        sbc #LIST_ROWS
        tax
        lda top+1
        sbc #0
        bcs .top_set            ; not before the first
        lda #0
        tax
.top_set
        stx top
        sta top+1
        jsr show_cursor_moved   ; show it
        rts                     ; (the next key)

; Does:  The HOME key: the first word.
; Wants: Nothing.
; Gives: cursor = top = 0; the list shown.
key_home
        lda #0
        sta cursor
        sta cursor+1
        sta top
        sta top+1
        jsr show_cursor_moved   ; show it
        rts                     ; (the next key)

; Does:  The / key: finds the first word that starts with what is typed
;        (or comes after it), in its letter (switching letters if need be).
; Wants: The list.
; Gives: The cursor on it; a message if it is not a word or the letter
;        cannot be shown.
!zone key_find
key_find
        ldx #<m_find
        ldy #>m_find
        jsr ask_on_message_row  ; "find: "
        bcs .done               ; cancelled
        jsr typed_word          ; a word (or the start of one)?
        bcs .not_word           ; no
        jsr switch_to_word_letter ; its letter
        bcs .failed             ; it cannot be shown
        jsr find_word           ; where it is, or would be
        lda search_pos
        sta cursor
        lda search_pos+1
        sta cursor+1
        jsr clamp_cursor        ; (not past the last word)
        sec                     ; shown a little way down the list
        lda cursor
        sbc #FIND_ROWS_UP
        sta top
        lda cursor+1
        sbc #0
        sta top+1
        bcs .shown              ; not before the first
        lda #0
        sta top
        sta top+1
.shown  jsr draw_screen         ; show it
.done   rts                     ; (the next key)
.failed jmp show_failure        ; the screen, and why (returning from there)
.not_word
        jmp word_refused        ; say what a word is (and on to the next key)

; Does:  The a key: adds a typed word (to its letter) and shows it.
; Wants: The list.
; Gives: As add_word; a message if it is not a word.
!zone key_add
key_add ldx #<m_add
        ldy #>m_add
        jsr ask_on_message_row  ; "add: "
        bcs .done               ; cancelled
        jsr typed_word          ; a word?
        bcs .not_word           ; no
        jsr add_word            ; add it, and show it
.done   rts                     ; (the next key)
.not_word
        jmp word_refused        ; say what a word is (and on to the next key)

; Does:  The c key: changes the word at the cursor (offered as it is):
;        the old word goes, the new one is added.
; Wants: The list; cursor.
; Gives: The list changed and shown.
!zone key_change
key_change
        lda word_count
        ora word_count+1
        beq .done               ; no words
        lda list_loaded
        beq .done               ; nothing shown
        jsr cursor_word         ; the word at the cursor:
        ldy #0
        ; offered as it is, character by character
.copy   lda (word_ptr),y
        cmp #PET_RETURN
        beq .copied             ; all of it
        sta input_buf,y
        iny
        bne .copy               ; the next (always taken)
.copied sty input_len
        jsr clear_message_row   ; on the message row
        ldx #<m_change_to
        ldy #>m_change_to
        jsr print               ; "change to: "
        ldx #INPUT_ROW_MAX
        jsr read_line_edit      ; let the user change it
        bcs .redraw             ; cancelled
        jsr typed_word          ; a word?
        bcs .not_word           ; no
        jsr cursor_word         ; the same as before?
        jsr compare_word        ; compared with the new one
        beq .redraw             ; yes: nothing to do
        jsr remove_at_cursor    ; no: the old one goes,
        jsr add_word            ; and the new one comes (and is shown)
.done   rts                     ; (the next key)
.redraw jsr draw_screen         ; show the list again
        rts                     ; (the next key)
.not_word
        jmp word_refused        ; say what a word is (and on to the next key)

; Does:  The d key: removes the word at the cursor, after asking.
; Wants: The list; cursor.
; Gives: The list changed and shown (if the answer is yes).
!zone key_delete
key_delete
        lda word_count
        ora word_count+1
        beq .done               ; no words
        lda list_loaded
        beq .done               ; nothing shown
        jsr clear_message_row   ; on the message row
        ldx #<m_delete
        ldy #>m_delete
        jsr print               ; "remove "
        jsr cursor_word         ; the word
        jsr print_word          ; printed
        ldx #<m_yes_no
        ldy #>m_yes_no
        jsr print               ; " (y/n)? "
        jsr ask_yes_no          ; sure?
        bcc .redraw             ; no
        jsr remove_at_cursor    ; yes: it goes
        jsr clamp_cursor        ; (the cursor on a word that is left)
.redraw jsr draw_screen         ; show the list again
.done   rts                     ; (the next key)

; Does:  The l key: shows another letter (the one shown is written first
;        if it was changed).
; Wants: The list.
; Gives: The other letter's words shown.
!zone key_letter
key_letter
        ldx #<m_which_letter
        ldy #>m_which_letter
        jsr ask_on_message_row  ; "letter: "
        bcs .done               ; cancelled
        lda input_buf
        jsr fold_letter         ; a letter?
        bcs .redraw             ; no
        sec
        sbc #PET_LETTER_A
        jsr switch_letter       ; read its words
        bcs .failed             ; they cannot be shown
.redraw jmp draw_screen         ; show them (returning from there)
.failed jmp show_failure        ; the screen, and why (returning from there)
.done   rts                     ; (the next key)

; Does:  The q, back-arrow and RUN/STOP keys: writes the letter if it was
;        changed, and leaves. If it cannot be written, the program goes on
;        (the message says why), and quitting again leaves without writing
;        it.
; Wants: quit_tried; list_changed.
; Gives: Does not return, unless the letter could not be written (then
;        quit_tried = 1).
!zone key_quit
key_quit
        lda quit_tried
        bne .leave              ; the second time: leave as it is
        jsr save_letter         ; write it, if changed
        bcs .stay               ; it could not be written
.leave  lda #PET_CLEAR
        jsr KERNAL_CHROUT       ; ROM: a clear screen for BASIC
        jmp quit                ; and leave
.stay   lda #1                  ; the next quit leaves without writing
        sta quit_tried
        ldx #<m_not_written
        ldy #>m_not_written
        jmp print               ; say so (returning from there)

;---------------------------------------------------------------- the list
; Does:  Reads a letter's words into the text area and makes the list.
; Wants: letter_no; the dictionary's place.
; Gives: Carry clear and the list (word_count; top = cursor = 0); carry
;        set, after a message, if they cannot be read or are too many to
;        show.
!zone load_letter
load_letter
        lda #0
        sta list_loaded
        sta list_changed
        sta word_count
        sta word_count+1
        sta top
        sta top+1
        sta cursor
        sta cursor+1
        lda #<text_start
        sta text_end
        lda #>text_start
        sta text_end+1
        jsr clear_message_row   ; (messages of the drive go here)
        lda #1                  ; (a failure now is the drive's)
        sta failure_kind
        jsr letter_open         ; get the words ready
        bcc .read               ; ready
        rts                     ; not possible (the message is printed)
        ; read them into the text area, part after part
.read   lda text_end
        sta dst_ptr
        lda text_end+1
        sta dst_ptr+1
        sec                     ; room: up to TEXT_END, less a byte for a last RETURN
        lda #<(TEXT_END-1)
        sbc text_end
        sta read_max
        lda #>(TEXT_END-1)
        sbc text_end+1
        sta read_max+1
        ora read_max
        beq .too_big            ; no room left
        jsr letter_read         ; read what fits
        lda read_count
        ora read_count+1
        beq .all_read           ; nothing more
        clc
        lda text_end
        adc read_count
        sta text_end
        lda text_end+1
        adc read_count+1
        sta text_end+1
        jmp .read               ; the next part
.too_big
        jsr letter_close        ; done with the file
        jmp .too_many           ; too many words
.all_read
        jsr letter_close        ; done with the file
        lda text_end            ; does the last word end with a RETURN?
        cmp #<text_start
        bne .check_last         ; there are words
        lda text_end+1
        cmp #>text_start
        beq .listed             ; none at all
.check_last
        lda text_end
        sec
        sbc #1
        sta word_ptr
        lda text_end+1
        sbc #0
        sta word_ptr+1
        ldy #0
        lda (word_ptr),y
        cmp #PET_RETURN
        beq .make_list          ; yes
        lda #PET_RETURN         ; no: it gets one
        ldy #1
        sta (word_ptr),y
        inc text_end
        bne .make_list          ; no carry into the high byte
        inc text_end+1
.make_list
        jsr build_list          ; the list of words, in order
        bcs .too_many           ; too many
.listed lda #1
        sta list_loaded
        clc                     ; report: shown
        rts
.too_many
        lda #0                  ; the failure: too many words
        sta failure_kind
        jsr clear_message_row   ; on the message row
        ldx #<m_too_many
        ldy #>m_too_many
        jsr print               ; "too many words to show"
        sec                     ; report: not shown
        rts

; Does:  Makes the list from the words in the text area: each line is a
;        word. Letters become small letters; empty lines, lines longer than
;        WORD_MAX and doubles are dropped; the words go into the list in
;        order. Any of these marks the letter changed (it is written back
;        tidy).
; Wants: text_start to text_end.
; Gives: PTR_AREA = the words' addresses, word_count; carry set if there
;        are more than MAX_WORDS.
!zone build_list
build_list
        lda #<text_start
        sta window_ptr
        lda #>text_start
        sta window_ptr+1
        ; one line after another
.next_line
        lda window_ptr          ; at the end of the text?
        cmp text_end
        lda window_ptr+1
        sbc text_end+1
        bcc .line               ; no
        clc                     ; report: listed
        rts
.line   ldy #0
        ; find the line's RETURN, folding letters to small ones on the way
.scan   lda (window_ptr),y
        cmp #PET_RETURN
        beq .line_end           ; the end of the line
        jsr fold_letter         ; a capital?
        bcs .not_capital        ; not a letter
        cmp (window_ptr),y
        beq .not_capital        ; a small letter already
        sta (window_ptr),y      ; it becomes a small one
        jsr mark_changed        ; (the letter is written back)
.not_capital
        cpy #WORD_MAX
        bcs .long               ; longer than a word can be
        lda (window_ptr),y      ; (kept for the comparisons)
        sta word_buf,y
        iny
        bne .scan               ; the next (always taken)
.long   tya                     ; on to the character at Y
        clc
        adc window_ptr
        sta window_ptr
        bcc .skip_rest          ; no carry into the high byte
        inc window_ptr+1
        ; pass the rest of the line, byte by byte, up to its RETURN (the
        ; text area ends with one)
.skip_rest
        ldy #0
        lda (window_ptr),y
        cmp #PET_RETURN
        beq .long_end           ; its end
        inc window_ptr
        bne .skip_rest          ; no carry into the high byte
        inc window_ptr+1
        bne .skip_rest          ; (always taken) the next
.long_end
        jsr mark_changed        ; dropped: the letter is written back
        ldy #0
        jmp .next_from_y        ; the next line
.line_end
        sty word_len
        cpy #0
        bne .listing            ; a word
        jsr mark_changed        ; an empty line: dropped
        jmp .next_from_y        ; the next line
.listing
        jsr find_word           ; where does it go?
        bcc .new                ; it is not in the list yet
        jsr mark_changed        ; a double: dropped
        jmp .next_from_line     ; the next line
.new    lda search_pos          ; at the end of the list?
        cmp word_count
        bne .out_of_order       ; no
        lda search_pos+1
        cmp word_count+1
        beq .in_order           ; yes: in order
.out_of_order
        jsr mark_changed        ; no: the file was out of order
.in_order
        lda word_count          ; is there room for it?
        cmp #<MAX_WORDS
        lda word_count+1
        sbc #>MAX_WORDS
        bcc .room               ; yes
        rts                     ; no: report too many (the carry is set)
.room   lda window_ptr          ; its pointer goes into the list
        sta dst_ptr
        lda window_ptr+1
        sta dst_ptr+1
        jsr insert_pointer      ; at search_pos
.next_from_line
        ldy word_len
.next_from_y
        iny                     ; past the RETURN
        tya
        clc
        adc window_ptr
        sta window_ptr
        bcc .next_line_far      ; no carry into the high byte
        inc window_ptr+1
.next_line_far
        jmp .next_line          ; the next line

; Does:  Notes that the letter has changes not yet written.
; Wants: Nothing.
; Gives: list_changed = 1.
mark_changed
        lda #1
        sta list_changed
        rts

; Does:  Finds where a word is, or would go, in the list (a binary
;        search; the last word is tried first, as words read in order go
;        after it).
; Wants: word_buf/word_len; the list.
; Gives: search_pos = its place; carry set if it is there, clear if not.
!zone find_word
find_word
.low  = scratch_word            ; the search's range: from here,
.high = scratch_long            ; up to (not with) here
        lda #0
        sta .low
        sta .low+1
        lda word_count
        sta .high
        lda word_count+1
        sta .high+1
        ora word_count
        beq .narrowed           ; no words: it goes first
        lda word_count          ; the last word first
        sec
        sbc #1
        sta search_pos
        lda word_count+1
        sbc #0
        sta search_pos+1
        jsr word_at_search      ; (its address)
        jsr compare_word        ; is the word after it?
        bcs .halve              ; no: search
        lda word_count          ; yes: it goes at the end
        sta .low
        lda word_count+1
        sta .low+1
        jmp .narrowed           ; found its place
        ; halve the range until it is empty
.halve  lda .low
        cmp .high
        bne .middle             ; not empty yet
        lda .low+1
        cmp .high+1
        beq .narrowed           ; empty: .low is the place
.middle clc                     ; the middle: (low + high) / 2
        lda .low
        adc .high
        sta search_pos
        lda .low+1
        adc .high+1
        ror
        sta search_pos+1
        ror search_pos
        jsr word_at_search      ; the word there
        jsr compare_word        ; before ours?
        bcs .upper_half         ; no: ours is in the lower half (or there)
        clc                     ; yes: ours is after it
        lda search_pos
        adc #1
        sta .low
        lda search_pos+1
        adc #0
        sta .low+1
        jmp .halve              ; go on
.upper_half
        lda search_pos          ; ours is there or before it
        sta .high
        lda search_pos+1
        sta .high+1
        jmp .halve              ; go on
.narrowed
        lda .low
        sta search_pos
        lda .low+1
        sta search_pos+1
        cmp word_count+1        ; past the last word?
        bne .compare            ; the high bytes differ
        lda search_pos
        cmp word_count
        beq .not_there          ; past it: not there
.compare
        jsr word_at_search      ; the word at the place
        jsr compare_word        ; is it ours?
        beq .there              ; yes
.not_there
        clc                     ; report: not there
        rts
.there  sec                     ; report: there
        rts

; Does:  Finds the address of the word at search_pos.
; Wants: search_pos.
; Gives: As word_at.
word_at_search
        lda search_pos
        ldx search_pos+1
        jmp word_at             ; (returning from there)

; Does:  Finds the address of the word at the cursor (it goes on into
;        word_at).
; Wants: cursor.
; Gives: As word_at.
cursor_word
        lda cursor
        ldx cursor+1            ; (and on into word_at)

; Does:  Finds a word's address in the list.
; Wants: A/X = the word's number (low/high).
; Gives: word_ptr = the word's address; entry_ptr = its place in the
;        list (PTR_AREA + 2 * the number).
word_at asl                     ; PTR_AREA + 2 * the number
        sta entry_ptr
        txa
        rol
        sta entry_ptr+1
        clc
        lda entry_ptr
        adc #<PTR_AREA
        sta entry_ptr
        lda entry_ptr+1
        adc #>PTR_AREA
        sta entry_ptr+1
        ldy #0
        lda (entry_ptr),y
        sta word_ptr
        iny
        lda (entry_ptr),y
        sta word_ptr+1
        rts

; Does:  Compares a word of the list with another, as cmp would.
; Wants: word_ptr = the list's word (ending with a RETURN);
;        word_buf/word_len = the other.
; Gives: Zero set if they are the same; carry clear if the list's word
;        comes first.
!zone compare_word
compare_word
.other = scratch_e              ; word_buf's character (a RETURN after its end)
        ldy #0
        ; compare character by character
.next   lda #PET_RETURN         ; word_buf's character, or a RETURN
        cpy word_len
        bcs .other_set          ; past its end
        lda word_buf,y
.other_set
        sta .other
        lda (word_ptr),y
        cmp .other
        bne .done               ; they differ here: that decides
        cmp #PET_RETURN
        beq .done               ; both ended: the same (zero and carry set)
        iny
        bne .next               ; the next (always taken)
.done   rts

; Does:  Puts a word's pointer into the list (the pointers from there on
;        move up one place).
; Wants: dst_ptr = the pointer (the word's address); search_pos = its
;        place.
; Gives: The list one longer (word_count).
!zone insert_pointer
insert_pointer
.count = scratch_long2          ; bytes to move
        lda search_pos
        ldx search_pos+1
        jsr word_at             ; entry_ptr = its place
        sec                     ; the bytes from there to the list's end:
        lda word_count          ; 2 * (word_count - search_pos)
        sbc search_pos
        sta .count
        lda word_count+1
        sbc search_pos+1
        sta .count+1
        asl .count
        rol .count+1
        clc                     ; the list's end
        lda entry_ptr
        adc .count
        sta src_ptr
        lda entry_ptr+1
        adc .count+1
        sta src_ptr+1
        ; move them up two bytes, the last first
.move   lda .count
        ora .count+1
        beq .moved              ; all moved
        lda src_ptr
        bne .back_low           ; no borrow from the high byte
        dec src_ptr+1
.back_low
        dec src_ptr
        ldy #0
        lda (src_ptr),y
        ldy #ENTRY_SIZE
        sta (src_ptr),y
        lda .count
        bne .count_low          ; no borrow from the high byte
        dec .count+1
.count_low
        dec .count
        jmp .move               ; the next byte
.moved  ldy #0                  ; the new pointer in its place
        lda dst_ptr
        sta (entry_ptr),y
        iny
        lda dst_ptr+1
        sta (entry_ptr),y
        inc word_count          ; one word more
        bne .done               ; no carry into the high byte
        inc word_count+1
.done   rts

; Does:  Takes the word at the cursor out of the list (the pointers after
;        it move down one place). The letter is changed.
; Wants: cursor; the list.
; Gives: word_count one less; list_changed = 1.
!zone remove_at_cursor
remove_at_cursor
.count = scratch_long2          ; bytes to move
        jsr mark_changed        ; the letter is changed
        jsr cursor_word         ; entry_ptr = its place
        sec                     ; the bytes after it: 2 * (word_count - cursor - 1)
        lda word_count
        sbc cursor
        sta .count
        lda word_count+1
        sbc cursor+1
        sta .count+1
        lda .count
        bne .low_byte           ; no borrow from the high byte
        dec .count+1
.low_byte
        dec .count
        asl .count
        rol .count+1
        ; move them down two bytes, the first first
.move   lda .count
        ora .count+1
        beq .moved              ; all moved
        ldy #ENTRY_SIZE
        lda (entry_ptr),y
        ldy #0
        sta (entry_ptr),y
        inc entry_ptr
        bne .count_down         ; no carry into the high byte
        inc entry_ptr+1
.count_down
        lda .count
        bne .count_low          ; no borrow from the high byte
        dec .count+1
.count_low
        dec .count
        jmp .move               ; the next byte
.moved  lda word_count          ; one word fewer
        bne .low_count          ; no borrow from the high byte
        dec word_count+1
.low_count
        dec word_count
        rts

; Does:  Keeps the cursor on a word (the last, if it was past it), and the
;        top of the list where the cursor can be seen.
; Wants: cursor, top, word_count.
; Gives: cursor, top.
!zone clamp_cursor
clamp_cursor
        lda word_count
        ora word_count+1
        bne .has_words          ; there are words
        sta cursor              ; none: everything at 0
        sta cursor+1
        sta top
        sta top+1
        rts
.has_words
        lda cursor              ; past the last word?
        cmp word_count
        lda cursor+1
        sbc word_count+1
        bcc .in_list            ; no
        lda word_count          ; yes: on the last
        sec
        sbc #1
        sta cursor
        lda word_count+1
        sbc #0
        sta cursor+1
.in_list
        lda cursor              ; above the top?
        cmp top
        lda cursor+1
        sbc top+1
        bcs .below_top          ; no
        lda cursor              ; yes: the top is the cursor's word
        sta top
        lda cursor+1
        sta top+1
        rts
.below_top
        sec                     ; below the last row? (cursor - top >= LIST_ROWS)
        lda cursor
        sbc top
        tax
        lda cursor+1
        sbc top+1
        bne .scroll             ; far below
        cpx #LIST_ROWS
        bcc .done               ; on the screen
.scroll sec                     ; the cursor on the last row
        lda cursor
        sbc #LIST_ROWS-1
        sta top
        lda cursor+1
        sbc #0
        sta top+1
.done   rts

; Does:  Adds a word to its letter (choosing that letter first if it is
;        another), and shows it at the cursor ("already there" if it is).
; Wants: word_buf/word_len.
; Gives: The list changed and shown; a message if it cannot be added.
!zone add_word
add_word
        jsr switch_to_word_letter ; its letter
        bcc .shown              ; shown
        jmp show_failure        ; it cannot be: the screen, and why (returning)
.shown
        jsr find_word           ; where it goes
        bcc .new                ; not there yet
        ldx #<m_already
        ldy #>m_already
        jmp .show               ; "already there": show it
.new    jsr make_room           ; room for it?
        bcs .no_room            ; none
        lda text_end            ; its text goes at the end of the text area
        sta dst_ptr
        lda text_end+1
        sta dst_ptr+1
        ldy #0
        ; copy it character by character
.copy   lda word_buf,y
        sta (dst_ptr),y
        iny
        cpy word_len
        bne .copy               ; more
        lda #PET_RETURN         ; and a RETURN after it
        sta (dst_ptr),y
        iny
        tya
        clc
        adc text_end
        sta text_end
        bcc .text_done          ; no carry into the high byte
        inc text_end+1
.text_done
        jsr insert_pointer      ; its pointer into the list
        jsr mark_changed        ; the letter is changed
        ldx #<m_added
        ldy #>m_added
.show   stx message_ptr         ; (the message to show)
        sty message_ptr+1
        lda search_pos          ; the cursor on it
        sta cursor
        lda search_pos+1
        sta cursor+1
        jsr clamp_cursor        ; (and in view)
        jsr draw_screen         ; show it
        jsr clear_message_row   ; and the message
        ldx message_ptr
        ldy message_ptr+1
        jmp print               ; (returning from there)
.no_room
        jsr clear_message_row   ; on the message row
        ldx #<m_too_many
        ldy #>m_too_many
        jmp print               ; "too many words" (returning from there)
.done   rts

; Does:  Makes sure there is room for one more word (a pointer, and its
;        text and RETURN). If the text area is full of removed words'
;        text, the letter is written and read again, which leaves only its
;        words.
; Wants: word_len; word_count; text_end.
; Gives: Carry clear if there is room; carry set if there is none even
;        so.
!zone make_room
make_room
        lda word_count          ; room for a pointer?
        cmp #<MAX_WORDS
        lda word_count+1
        sbc #>MAX_WORDS
        bcs .done               ; no (the carry is set)
        jsr text_fits           ; and for the text?
        bcc .done               ; yes
        jsr save_letter         ; no: write the letter,
        bcs .done               ; (not possible)
        jsr load_letter         ; and read it again, tidy
        bcs .done               ; (not possible)
        jsr find_word           ; (the place again)
        jsr text_fits           ; room now?
.done   rts

; Does:  Tells whether a word and its RETURN fit in the text area.
; Wants: word_len; text_end.
; Gives: Carry clear if it fits, set if not.
!zone text_fits
text_fits
        sec                     ; text_end + word_len + 1 <= TEXT_END?
        lda text_end
        adc word_len            ; (the carry adds the RETURN)
        tax
        lda text_end+1
        adc #0
        cpx #<(TEXT_END+1)
        sbc #>(TEXT_END+1)
        rts                     ; carry clear: it fits

; Does:  Shows the letter a word starts with, if it is not the one shown
;        (it goes on into switch_letter).
; Wants: word_buf.
; Gives: As switch_letter.
switch_to_word_letter
        lda word_buf
        sec
        sbc #PET_LETTER_A       ; (and on into switch_letter)

; Does:  Shows a letter: the letter shown is written first, if it was
;        changed.
; Wants: A = the letter (0 = a); letter_no, list_loaded.
; Gives: Carry clear and the letter's list; carry set, after a message, if
;        that is not possible.
!zone switch_letter
switch_letter
        cmp letter_no
        bne .other              ; another letter
        ldx list_loaded
        beq .other              ; this one, but not shown: read it
        clc                     ; report: shown already
        rts
.other  pha
        jsr save_letter         ; write the one shown, if changed
        pla
        bcs .done               ; not possible: stay with it
        sta letter_no
        ldx #WORD_MAX
        ; keep the word typed (reading the letter uses word_buf), byte by byte
.keep   lda word_buf,x
        sta kept_word,x
        dex
        bpl .keep               ; until all of it is kept
        lda word_len
        sta kept_len
        jsr load_letter         ; read the other one
        php                     ; (how that went)
        ldx #WORD_MAX
        ; and put the word back, byte by byte
.restore
        lda kept_word,x
        sta word_buf,x
        dex
        bpl .restore            ; until all of it is back
        lda kept_len
        sta word_len
        plp                     ; report: how reading went
.done   rts

;---------------------------------------------------------------- writing
; Does:  Writes the letter shown, if it was changed: to "dict.tmp" next to
;        it, which then replaces it (no words: its file is deleted). The
;        REU's copy is made on the way.
; Wants: list_loaded, list_changed; the list; the dictionary's place.
; Gives: Carry clear (list_changed = 0) when written or nothing to do;
;        carry set, after a message, if it could not be written (the
;        letter's file is then as it was).
!zone save_letter
save_letter
        lda list_loaded
        beq .nothing            ; nothing shown
        lda list_changed
        bne .write              ; changed: write it
.nothing
        clc                     ; report: nothing to do
        rts
.write  jsr clear_message_row   ; "writing s..."
        ldx #<m_writing
        ldy #>m_writing
        jsr print               ; (and the letter)
        jsr print_letter        ; the letter
        jsr newline             ; (drive messages go below)
        jsr select_dict         ; in the dictionary's place
        lda word_count
        ora word_count+1
        bne .words              ; it has words
        jsr delete_letter_file  ; none: its file goes
        ldx letter_no
        lda #0
        sta letter_exists,x
        sta letter_source
        jsr start_caching       ; (the REU notes an empty letter)
        jmp .written            ; done
.words  lda #<s_temp_name       ; a "dict.tmp" left from before goes
        ldx #>s_temp_name
        jsr delete_named        ; (whether or not there is one)
        jsr dos_text_clear      ; "dict.tmp,s,w" in the place
        jsr dos_text_add_prefix ; the place,
        ldx #<s_temp_name
        ldy #>s_temp_name
        jsr dos_text_add_string ; "dict.tmp",
        ldx #<s_seq_write
        ldy #>s_seq_write
        jsr dos_text_add_string ; ",s,w"
        lda #LF_DST
        jsr open_file           ; open it
        bcc .opened             ; open
        rts                     ; not possible (the message is printed)
.opened lda #SOURCE_NONE        ; the words also go to the REU (if any)
        sta letter_source
        jsr start_caching       ; start the copy
        lda #0
        sta stage_len
        sta search_pos
        sta search_pos+1
        ldx #LF_DST
        jsr KERNAL_CHKOUT       ; ROM: write to the file
        ; write one word after another
.next_word
        lda search_pos          ; all written?
        cmp word_count
        lda search_pos+1
        sbc word_count+1
        bcs .all_written        ; yes
        jsr word_at_search      ; the word
        ldy #0
        ; write it character by character, its RETURN too
.next_char
        lda (word_ptr),y
        jsr put_byte            ; to the file (and the REU)
        lda (word_ptr),y
        cmp #PET_RETURN
        beq .word_done          ; that was its RETURN
        iny
        bne .next_char          ; the next (always taken)
.word_done
        inc search_pos
        bne .next_word          ; no carry into the high byte
        inc search_pos+1
        jmp .next_word          ; the next word
.all_written
        jsr KERNAL_CLRCHN       ; ROM: back to keyboard and screen
        lda #LF_DST
        jsr KERNAL_CLOSE        ; ROM: close the file
        jsr check_write_ok      ; did the drive take all of it?
        bcc .flush              ; yes
        lda #<s_temp_name       ; no: the part written goes
        ldx #>s_temp_name
        jsr delete_named        ; (whether or not it was there)
        lda #0                  ; (and the REU's copy is not kept)
        sta caching
        sec                     ; report: not written
        rts
.flush  lda caching
        beq .replace            ; no copy in the REU
        lda stage_len           ; the last bytes to the REU
        beq .replace            ; none left over
        jsr stage_to_reu        ; copy them
.replace
        jsr delete_letter_file  ; the old file goes,
        jsr dos_text_clear      ; and "dict.tmp" takes its name:
        lda #DOS_RENAME
        jsr dos_text_add        ; "R",
        jsr dos_text_add_prefix_colon ; the place,
        jsr add_letter_name     ; the letter,
        lda #PET_EQUALS
        jsr dos_text_add        ; "=",
        jsr dos_text_add_prefix ; the place,
        ldx #<s_temp_name
        ldy #>s_temp_name
        jsr dos_text_add_string ; "dict.tmp"
        jsr send_command        ; rename it
        bcs .rename_failed      ; the drive did not answer
        cmp #DOS_FIRST_ERROR
        bcc .renamed            ; renamed
        jsr print_drive_status  ; the drive refused: say why
.rename_failed
        lda #0                  ; (the REU's copy is not kept)
        sta caching
        sec                     ; report: not written
        rts
.renamed
        ldx letter_no
        lda #1
        sta letter_exists,x
.written
        jsr letter_close        ; the REU's copy is noted
        lda #0
        sta list_changed
        jsr clear_message_row   ; the message has done its job
        clc                     ; report: written
        rts

; Does:  Writes a byte to the file (CHKOUT is set), and gathers it for the
;        REU: every 256 bytes go there together.
; Wants: A = the byte; stage_buf/stage_len; caching.
; Gives: The byte written. X is changed; Y is kept.
!zone put_byte
put_byte
        jsr KERNAL_CHROUT       ; ROM: to the file
        ldx stage_len
        sta stage_buf,x
        inc stage_len
        bne .done               ; not 256 yet
        lda caching
        beq .done               ; no copy in the REU
        lda #0                  ; 256 bytes: to the REU
        sty .saved_y
        jsr stage_to_reu        ; copy them
        ldy .saved_y
.done   rts
.saved_y = scratch_f            ; (Y is kept for the caller)

; Does:  Copies the gathered bytes to the REU.
; Wants: A = how many (0 means 256); stage_buf.
; Gives: As cache_chunk.
!zone stage_to_reu
stage_to_reu
        sta read_count
        lda #0
        sta read_count+1
        lda read_count
        bne .count_set          ; fewer than 256
        inc read_count+1        ; 256
.count_set
        lda #<stage_buf
        sta dst_ptr
        lda #>stage_buf
        sta dst_ptr+1
        jmp cache_chunk         ; copy them (returning from there)

; Does:  Deletes the letter's file (its status does not matter: it may not
;        be there).
; Wants: letter_no; the dictionary's place current.
; Gives: A = the drive's status number.
delete_letter_file
        jsr dos_text_clear      ; "S", the place, the letter
        lda #DOS_SCRATCH
        jsr dos_text_add        ; "S",
        jsr dos_text_add_prefix_colon ; the place,
        jsr add_letter_name     ; the letter
        jmp send_command        ; delete it (returning from there)

; Does:  Deletes a file in the current place (its status does not
;        matter).
; Wants: A/X = the address of its name (low/high), ending with a 0.
; Gives: A = the drive's status number.
delete_named
        pha
        txa
        pha
        jsr dos_text_clear      ; "S", the place, the name
        lda #DOS_SCRATCH
        jsr dos_text_add        ; "S",
        jsr dos_text_add_prefix_colon ; the place,
        pla
        tay
        pla
        tax
        jsr dos_text_add_string ; the name
        jmp send_command        ; delete it (returning from there)

;---------------------------------------------------------------- the screen
; Does:  Shows the whole screen: the letter, the list, the keys.
; Wants: The list; letter_no.
; Gives: The screen drawn.
!zone draw_screen
draw_screen
        lda #PET_CLEAR
        jsr KERNAL_CHROUT       ; ROM: clear the screen
        jsr draw_status         ; the letter and its words
        jsr draw_list           ; the list
        ldx #HELP_ROW
        ldy #0
        jsr cursor_to           ; the keys below
        ldx #<m_keys
        ldy #>m_keys
        jmp print               ; (returning from there)

; Does:  Shows row 0: "dict  s  1234 words" (and "changed").
; Wants: letter_no, word_count, list_changed.
; Gives: The row drawn.
!zone draw_status
draw_status
        lda #0
        tax
        jsr clear_rows          ; row 0 blank
        ldx #0
        ldy #0
        jsr cursor_to           ; at its start
        ldx #<m_head
        ldy #>m_head
        jsr print               ; "dict  "
        jsr print_letter        ; the letter
        jsr space               ; two blanks
        jsr space               ; (one, then the second)
        lda word_count          ; the number of words
        sta number
        lda word_count+1
        sta number+1
        lda #0
        sta number+2
        jsr print_number        ; printed
        ldx #<m_words
        ldy #>m_words
        jsr print               ; " words"
        lda list_changed
        beq .done               ; not changed
        ldx #<m_changed
        ldy #>m_changed
        jmp print               ; "  (changed)" (returning from there)
.done   rts

; Does:  Shows rows 2-22: the words from the top on, the one at the cursor
;        reversed.
; Wants: top, cursor, word_count; the list.
; Gives: The rows drawn.
!zone draw_list
draw_list
.shown = scratch_word           ; the word on the row
        lda top
        sta .shown
        lda top+1
        sta .shown+1
        lda #LIST_ROW
        sta list_row
        ; one row after another
.next_row
        lda list_row
        tax
        jsr clear_rows          ; blank it
        lda .shown              ; a word for this row?
        cmp word_count
        lda .shown+1
        sbc word_count+1
        bcs .row_done           ; no: past the last
        lda list_loaded
        beq .row_done           ; nothing to show
        lda list_row
        jsr screen_row          ; where the row starts
        lda .shown
        ldx .shown+1
        jsr word_at             ; the word
        lda #0                  ; reversed at the cursor
        sta reverse_on
        lda .shown
        cmp cursor
        bne .shown_normal       ; not the cursor's word
        lda .shown+1
        cmp cursor+1
        bne .shown_normal       ; not the cursor's word
        lda #SCREEN_REVERSE
        sta reverse_on
        lda #SCREEN_SPACE|SCREEN_REVERSE ; the whole row reversed
        ldy #SCREEN_WIDTH-1
        ; fill the row with reversed blanks, from its end
.fill   sta (screen_ptr),y
        dey
        bpl .fill               ; the column before
.shown_normal
        lda word_ptr
        sta src_ptr
        lda word_ptr+1
        sta src_ptr+1
        jsr word_length         ; X = its length
        jsr show_bytes          ; shown
        inc .shown
        bne .row_done           ; no carry into the high byte
        inc .shown+1
.row_done
        inc list_row
        lda list_row
        cmp #LIST_ROW+LIST_ROWS
        bne .next_row           ; more rows
        rts

; Does:  Tells the length of a word of the list (up to its RETURN).
; Wants: word_ptr = the word.
; Gives: X = its length.
!zone word_length
word_length
        ldy #0
        ; count up to the RETURN
.next   lda (word_ptr),y
        cmp #PET_RETURN
        beq .done               ; its end
        iny
        bne .next               ; the next (always taken)
.done   tya
        tax
        rts

; Does:  Prints a word of the list.
; Wants: word_ptr = the word.
; Gives: It on the screen.
!zone print_word
print_word
        ldy #0
        ; print it character by character
.next   lda (word_ptr),y
        cmp #PET_RETURN
        beq .done               ; its end
        jsr KERNAL_CHROUT       ; ROM: show the character
        iny
        bne .next               ; the next (always taken)
.done   rts

; Does:  Prints the letter shown.
; Wants: letter_no.
; Gives: It on the screen.
print_letter
        lda letter_no
        clc
        adc #PET_LETTER_A
        jmp KERNAL_CHROUT       ; ROM: the letter (and return from there)

; Does:  After the cursor moved: the top follows it, and the list and the
;        status are shown again.
; Wants: cursor, top.
; Gives: The screen up to date.
show_cursor_moved
        jsr clamp_cursor        ; the top follows the cursor
        jsr draw_status         ; (the status may have changed)
        jmp draw_list           ; the list (returning from there)

; Does:  Clears the message row and puts the cursor at its start.
; Wants: Nothing.
; Gives: The row clear; the cursor there.
clear_message_row
        lda #MESSAGE_ROW
        tax
        jsr clear_rows          ; blank it
        ldx #MESSAGE_ROW
        ldy #0
        jmp cursor_to           ; at its start (returning from there)

; Does:  Asks on the message row: a prompt, then a line typed by the user.
; Wants: X/Y = the prompt (low/high).
; Gives: Carry clear and the line in input_buf/input_len; carry set if
;        cancelled or empty (and the screen is shown again).
!zone ask_on_message_row
ask_on_message_row
        stx message_ptr
        sty message_ptr+1
        jsr clear_message_row   ; on the message row
        ldx message_ptr
        ldy message_ptr+1
        jsr print               ; the prompt
        ldx #INPUT_ROW_MAX
        jsr read_line           ; the answer
        bcs .cancelled          ; cancelled
        lda input_len
        beq .cancelled          ; nothing typed
        clc                     ; report: answered
        rts
.cancelled
        jsr draw_screen         ; the screen as it was
        sec                     ; report: cancelled
        rts

; Does:  After a typed word was refused: shows the list again, and says
;        what a word is.
; Wants: Nothing.
; Gives: The screen drawn and the message.
word_refused
        jsr draw_screen         ; the screen as it was
        jsr clear_message_row   ; and on the message row
        ldx #<m_not_a_word
        ldy #>m_not_a_word
        jmp print               ; what a word is (returning from there)

; Does:  After a letter could not be shown (or written): shows the screen,
;        and why: the drive's message, "device not present", or that it
;        has too many words.
; Wants: failure_kind (0: too many words); drive_status.
; Gives: The screen drawn and the message.
!zone show_failure
show_failure
        jsr draw_screen         ; the screen
        jsr clear_message_row   ; and on the message row
        lda failure_kind
        beq .too_many           ; too many words
        lda drive_status_len
        beq .no_message         ; no drive message
        jmp print_drive_status  ; the drive's message (returning from there)
.no_message
        ldx #<m_no_device
        ldy #>m_no_device
        jmp print               ; no drive (returning from there)
.too_many
        ldx #<m_too_many
        ldy #>m_too_many
        jmp print               ; (returning from there)

;---------------------------------------------------------------- texts
m_title     !pet "dict: browse the dictionary, a letter", PET_RETURN
            !pet "at a time; add, change, remove words.", PET_RETURN
            !pet "@cmd: disk command. @$: directory.", PET_RETURN, 0
m_which_letter
            !pet "letter: ", 0
m_head      !pet "dict  ", 0
m_words     !pet " words", 0
m_changed   !pet "  (changed)", 0
m_keys      !pet "crsr + - home  / find  a add  c change", PET_RETURN
            !pet "d remove  l letter  q quit (saves)", 0
m_find      !pet "find: ", 0
m_add       !pet "add: ", 0
m_change_to !pet "change to: ", 0
m_delete    !pet "remove ", 0
m_yes_no    !pet " (y/n)? ", 0
m_already   !pet "already there.", 0
m_added     !pet "added.", 0
m_too_many  !pet "too many words to show.", 0
m_writing   !pet "writing ", 0
m_not_written
            !pet "not written: q again quits anyway.", 0
s_temp_name !pet "dict.tmp", 0

;---------------------------------------------------------------- variables
; DICT's own variables follow the dictionary routines' (dict_start clears
; them all, up to program_vars_end).
dict_own_vars   = dict_vars_end
word_count      = dict_own_vars ; 2: words in the list
text_end        = word_count+2  ; 2: where the text area's words end
top             = text_end+2    ; 2: the word on the list's first row
cursor          = top+2         ; 2: the word at the cursor
search_pos      = cursor+2      ; 2: where find_word found a word's place
list_loaded     = search_pos+2  ; the letter's words are shown
list_changed    = list_loaded+1 ; the letter has changes not yet written
list_row        = list_changed+1 ; the row being shown
failure_kind    = list_row+1    ; why a letter was not shown: 0 too many words, 1 the drive
quit_tried      = failure_kind+1 ; quitting failed once: the next quit leaves
kept_len        = quit_tried+1  ; the word typed, kept while a letter is read:
kept_word       = kept_len+1    ; WORD_MAX+1
stage_len       = kept_word+WORD_MAX+1 ; bytes gathered for the REU
stage_buf       = stage_len+1   ; STAGE_SIZE: the bytes gathered
dict_own_end    = stage_buf+STAGE_SIZE
program_vars_end= dict_own_end
text_start      = (dict_own_end+255) & $ff00 ; the text area: from the next page
