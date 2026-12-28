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
; SPELL - check the words of a file against the dictionary, in the file's
; vi64 cache, and put corrections into the cache as vi64 would.
;
; It works on the cache (NAME.vr) that vi64 left, so it checks the text
; as it is in vi64, unsaved edits and all; the corrections show in vi64
; as unsaved edits ([modified]), and :w saves them to the file.
;
; In rounds of letters (a to z, or fewer if memory runs short):
;   1. read every line and collect its different words in a word table
;      (a hash table of entries in the heap);
;   2. read the dictionary's files of those letters, from the REU or
;      from the disk through a window (a buffer the file passes through),
;      and mark each table word the dictionary holds as known;
;   3. find close words for the unknown words: their letters' files are
;      read again and each word in them is compared with the unknown
;      words of that letter (and those that have it as their second
;      letter, so that a swap of the first two letters is found): a word
;      one or two edits away (a letter put in, taken out or changed, or
;      two neighbours swapped; one edit for words of up to 4 letters) is
;      kept as a suggestion, ranked: a swap, then one other edit, then
;      two (up to 4 of each of the first two ranks, so the nearest are
;      never crowded out, and double edits only while a word has fewer
;      than 4 suggestions);
;   4. read the lines again, from the first to the last that holds an
;      unknown word, and stop at each unknown word: skip it, skip it
;      everywhere, add it to the dictionary, change it (to a suggestion
;      or to what is typed), or change it everywhere;
;   5. add the words to be added to their letters' files.
; A changed line is written back to its records: more records come from
; the cache's high-water mark, records no longer needed go onto its
; free stack, and the line index's entry is rewritten if the line comes
; to need more than one record (or no longer does). The header is marked
; unclean before the first change and clean again at the end.
;======================================================================
!to "spell.prg", cbm
* = BASIC_START
        ; a one-line BASIC program, "2026 SYS 2061", that starts us
        !word basic_line_end, 2026 ; link to the next line; line number
        !byte BASIC_TOKEN_SYS
        !pet "2061"             ; the address of main, in decimal
        !byte 0                 ; the end of the line
basic_line_end
        !word 0                 ; no more lines

;---------------------------------------------------------------- layout
HASH_LOW     = $c000            ; the word table's 256 hash chains: first
HASH_HIGH    = $c100            ; entries (low and high bytes)
LINE_TEXT    = $c200            ; the text of the line at hand (256 bytes)
REPLACE_AREA = $c300            ; replacements to make everywhere,
REPLACE_END  = $c500            ; each a length and its text
WINDOW       = $c500            ; the window the dictionary's files pass
WINDOW_END   = IO_START         ; through
WINDOW_SIZE  = WINDOW_END-WINDOW
HEAP_END     = HASH_LOW         ; the word table's entries: up to here

; an entry of the word table
ENTRY_NEXT    = 0               ; the next entry of its hash chain (2; 0: none),
ENTRY_FLAGS   = 2               ; what is known about it (FLAG_...),
ENTRY_FIRST   = 3               ; the first line it is on (2),
ENTRY_LAST    = 5               ; the last line it is on (2),
ENTRY_REPLACE = 7               ; its replacement, for "change all" (2),
ENTRY_LEN     = 9               ; its length,
ENTRY_SUGGEST = 10              ; its suggestions so far (SUGGEST_...),
ENTRY_TEXT    = 11              ; and the word, in small letters
FLAG_KNOWN    = %00000001       ; the dictionary has it (or it was added)
FLAG_IGNORE   = %00000010       ; skipped everywhere
FLAG_ADD      = %00000100       ; to be added to the dictionary
FLAG_CHANGE   = %00001000       ; changed everywhere (ENTRY_REPLACE)
SWAPS_BITS    = %00000111       ; ENTRY_SUGGEST: how many of each rank are kept:
SWAP_ONE      = %00000001       ; swaps (bits 0-2),
ONES_BITS     = %00111000       ; single edits (bits 3-5),
ONES_ONE      = %00001000
TWOS_BITS     = %11000000       ; and double edits (bits 6-7)
TWOS_ONE      = %01000000

; a suggestion (kept after the word table, from sugg_start to sugg_ptr)
SUGG_ENTRY    = 0               ; the unknown word's entry (2),
SUGG_RANK     = 2               ; how close (RANK_...),
SUGG_LEN      = 3               ; the word's length,
SUGG_TEXT     = 4               ; and the word
SUGGEST_MAX   = 4               ; suggestions kept and shown for a word
RANK_SWAP     = 1               ; the nearest: two neighbours swapped,
RANK_ONE      = 2               ; then one other edit,
RANK_TWO      = 3               ; then two edits
MAX_DISTANCE  = 2               ; the most edits a suggestion may be away,
SHORT_WORD    = 4               ; 1 for words of up to 4 letters
TOO_FAR       = 255             ; dist_min: more edits than allowed
UNKNOWN_BATCH = 64              ; unknown words compared with a letter at a time
MASK_BYTES    = 4               ; a word's letters as a set: 26 bits
CLASS_RETURN  = %10000000       ; char_class: the end of a line,
CLASS_BLANK   = %10000001       ; a blank (passed by),
CLASS_JUNK    = %10000010       ; anything that cannot be in a word
                                ; (letters and apostrophes: the character itself)
DICT_CHECK    = 0               ; dict_mode: dictionary words are looked up,
DICT_SUGGEST  = 1               ; or compared with the unknown words

PASS_COLLECT  = 0               ; what the line passes do with each line:
PASS_STEP     = 1               ; collect its words, or stop at unknown ones
PROGRESS_EVERY= %00001111       ; the line count is shown every 16 lines
REC_POOL_FIRST= 2               ; records from here on hold lines and chains
REPLACE_MAX   = 28              ; the longest replacement (after "change to: ")
WORD_MIN      = 2               ; shorter words are not checked
TEXT_ROW      = 2               ; the line at hand: rows 2-7
WORD_ROW      = 9               ; the unknown word
SUGGEST_ROW   = 10              ; its suggestions (rows 10-13)
KEYS_ROW      = 15              ; the keys (rows 15-18)
ASK_ROW       = 20              ; questions and messages
LAST_ROW      = SCREEN_ROWS-1
UNKNOWN_COLUMN= 9               ; after "unknown: "
THREE_QUARTERS_SHIFT = 2        ; a round's letters fill at most 3/4 of the heap

; Does:  SPELL's start (the SYS lands here): asks for the dictionary's
;        place and the file, then checks the file's words, round after
;        round of letters: collect the words, look them up in the
;        dictionary, then step through the unknown ones with the user.
; Wants: To be started from BASIC.
; Gives: Does not return to a caller: it ends through quit, back to BASIC.
!zone main
main    jsr start_up            ; variables, screen, drive
        jsr dict_start          ; the dictionary's routines, the REU
        jsr make_bit_counts     ; (for comparing sets of letters)
        jsr make_char_class     ; (for reading the dictionary)
        ldx #<m_title
        ldy #>m_title
        jsr print               ; what the program does
        jsr ask_dict_place      ; where the dictionary is
        ; ask for the file until its cache can be used (or the user quits)
.ask_file
        ldx #<m_ask
        ldy #>m_ask
        jsr ask_whole_file      ; which file?
        bcc .find_cache         ; a name was typed
        jmp quit                ; the user quits
.find_cache
        jsr open_cache          ; its vi64 cache, and its header
        bcs .ask_file           ; none that can be used: ask again
        jsr rel_close           ; (closed while the dictionary's directory is read)
        jsr use_dict_place      ; talk to the dictionary's drive
        bcc .dictionary         ; it answers
        jmp quit                ; it does not (the message is printed)
.dictionary
        jsr read_letter_files   ; which letters it has
        bcc .letters_known      ; read
        jmp quit                ; the directory cannot be read (the reason is printed)
.letters_known
        jsr reu_cache_start     ; the REU's copy of the dictionary
        jsr check_cached_letters ; (letters changed since are read again)
        lda #0                  ; the first round starts at a
        sta range_lo
        ; one round of letters after another, until z is done or the user quits
.next_round
        lda #LETTERS-1          ; as far as memory allows
        sta range_hi
        ; collect the words of the round's letters; if they do not fit,
        ; the round is made smaller and the lines are read again
.collect
        jsr table_clear         ; an empty word table
        jsr pass_collect        ; collect the words
        bcs .collect            ; too many: fewer letters, again
        jsr pass_check          ; which does the dictionary have?
        jsr find_unknown        ; which lines hold unknown words?
        jsr pass_suggest        ; close words for them
        lda unknown_count
        ora unknown_count+1
        beq .round_done         ; none: nothing to step through
        jsr pass_step           ; stop at each one
        jsr finish_cache        ; the header clean again (until the next change)
.round_done
        jsr rel_close           ; (the cache's file is not needed now)
        jsr save_added          ; add the words to be added
        lda quit_requested
        bne .finish             ; the user is done
        lda range_hi
        cmp #LETTERS-1
        beq .finish             ; z is done
        clc
        adc #1
        sta range_lo            ; the next round starts after this one
        jmp .next_round         ; go on
.finish jsr finish_cache        ; the cache's header clean again
        jsr show_summary        ; what was done
        jmp quit                ; and back to BASIC

; Does:  Tidies up before going back to BASIC (called by quit, however the
;        program ends): the dictionary's files are closed (so that the
;        cache's file can be opened on the same drive), a cache marked
;        unclean is marked clean again if it was written without a fault,
;        and BASIC's ROM goes back in place.
; Wants: header_unclean, write_failed.
; Gives: Files closed; the cache's header clean; BASIC's ROM in.
cleanup jsr KERNAL_CLRCHN       ; ROM: back to keyboard and screen
        lda #LF_SRC
        jsr KERNAL_CLOSE        ; ROM: a letter being read
        lda #LF_DST
        jsr KERNAL_CLOSE        ; ROM: a letter being added to
        jsr finish_cache        ; the header clean again
        jmp dict_end            ; BASIC's ROM back (returning from there)

;---------------------------------------------------------------- the cache
; Does:  Opens the cache of the file named and reads its header. Its
;        layout must be vi64's, it must be the cache of this file, and vi64
;        must have closed it cleanly.
; Wants: file_name and the file's place.
; Gives: Carry clear, the cache open and header_rec, high_water,
;        free_count and the rest read; carry set, after a message, if the
;        cache cannot be used.
!zone open_cache
open_cache
        jsr rel_open            ; open it
        bcc .opened             ; open
        lda drive_status_len
        beq .no_drive           ; the drive did not answer
        lda drive_status        ; "62, file not found"?
        cmp #NOT_FOUND_TENS
        bne .drive_error        ; no: another error
        lda drive_status+1
        cmp #NOT_FOUND_UNITS
        bne .drive_error        ; no: another error
        jsr print_cur_name      ; "notes has no vi64 cache: open it in
        ldx #<m_no_cache        ; vi64 first"
        ldy #>m_no_cache
        jsr print               ; and what is wrong
        sec                     ; report: no cache
        rts
.drive_error
        jsr print_drive_status  ; the drive's message
        sec                     ; report: no cache
        rts
.no_drive
        ldx #<m_no_device
        ldy #>m_no_device
        jsr print               ; no drive
        sec                     ; report: no cache
        rts
.opened lda #<CACHE_HEADER_REC  ; its header
        sta rec_no
        lda #>CACHE_HEADER_REC
        sta rec_no+1
        jsr rec_read            ; read it
        ldx #RECORD_LEN-1
        ; keep it, byte by byte
.keep   lda rec_buf,x
        sta header_rec,x
        dex
        bpl .keep               ; until all of it is kept
        ldx #CACHE_MAGIC_LEN-1  ; it must start with "vi64"
        ; compare the magic byte by byte
.check_magic
        lda header_rec,x
        cmp vi64_magic,x
        bne .foreign            ; it does not: not a vi64 cache
        dex
        bpl .check_magic        ; more bytes to compare
        lda header_rec+CACHE_H_VERSION
        cmp #CACHE_LAYOUT
        bne .other_layout       ; another vi64's cache
        lda header_rec+CACHE_H_NAME_LEN ; it must be the cache of this file
        cmp cur_name_len
        bne .foreign            ; the name has another length
        tax
        dex
        ; compare the name, last character first
.check_name
        lda header_rec+CACHE_H_NAME,x
        cmp cur_name,x
        bne .foreign            ; another name
        dex
        bpl .check_name         ; more characters to compare
        lda header_rec+CACHE_H_CLEAN
        beq .unclean            ; vi64 did not close it cleanly
        lda header_rec+CACHE_H_LINES ; the cache's figures
        sta cache_lines
        lda header_rec+CACHE_H_LINES+1
        sta cache_lines+1
        lda header_rec+CACHE_H_HIGH_WATER
        sta high_water
        lda header_rec+CACHE_H_HIGH_WATER+1
        sta high_water+1
        lda header_rec+CACHE_H_FREE_COUNT
        sta free_count
        lda header_rec+CACHE_H_FREE_COUNT+1
        sta free_count+1
        lda header_rec+CACHE_H_FREE_FIRST
        sta free_first
        lda header_rec+CACHE_H_FREE_FIRST+1
        sta free_first+1
        clc                     ; report: ready
        rts
.foreign
        ldx #<m_foreign
        ldy #>m_foreign
        bne .refuse             ; (always taken) "... is not a vi64 cache"
.other_layout
        ldx #<m_other_layout
        ldy #>m_other_layout
        bne .refuse             ; (always taken) "... made by another vi64"
.unclean
        ldx #<m_unclean
        ldy #>m_unclean
.refuse stx message_ptr
        sty message_ptr+1
        jsr rel_close           ; leave it alone
        jsr print_cur_name      ; the file's name
        ldx message_ptr
        ldy message_ptr+1
        jsr print               ; and what is wrong
        sec                     ; report: not usable
        rts

; Does:  Opens the file's vi64 cache as logical file LF_REL, in the file's
;        place (by its place and name alone: the drive takes the record
;        length it was made with).
; Wants: file_name and the file's place.
; Gives: Carry clear and rel_is_open = 1; carry set if it cannot be
;        opened (drive_status says why; its length is 0 if no drive
;        answered).
!zone rel_open
rel_open
        ldx #0
        jsr select_file         ; the file's name and place
        jsr make_cache_name     ; its cache's name
        jsr dos_text_clear      ; open the cache by its place and name alone:
        jsr dos_text_add_prefix ; the drive takes the record length it was
        jsr dos_text_add_cache_name ; made with
        lda #LF_REL
        jsr open_file_quietly   ; open it
        bcs .done               ; not open
        lda #1
        sta rel_is_open
        clc                     ; report: open
.done   rts

; Does:  Closes the cache's file, if it is open.
; Wants: rel_is_open.
; Gives: rel_is_open = 0.
!zone rel_close
rel_close
        lda rel_is_open
        beq .done               ; it is not open
        lda #0
        sta rel_is_open
        lda #LF_REL
        jmp KERNAL_CLOSE        ; ROM: close it (and return from there)
.done   rts

; Does:  Opens the cache again after a pause in which it was closed; a
;        fault ends the program (the message is printed).
; Wants: rel_is_open.
; Gives: The cache open.
!zone rel_reopen
rel_reopen
        lda rel_is_open
        bne .done               ; it is open
        jsr rel_open            ; open it
        bcc .done               ; open
        jsr print_drive_status  ; the drive's message
        jmp quit                ; and leave
.done   rts

; Does:  Points the cache's channel at the first byte of a record.
; Wants: rec_no = the record; the cache open.
; Gives: A = the drive's status number.
!zone rec_position
rec_position
.first_byte = 1
        ldx #0
        jsr select_place        ; (on the file's drive)
        jsr dos_text_clear      ; "P", channel, record (two bytes), byte
        lda #DOS_POSITION
        jsr dos_text_add        ; "P",
        lda #DOS_CHANNEL_OFS+LF_REL
        jsr dos_text_add        ; the channel,
        lda rec_no
        jsr dos_text_add        ; the record number (low byte),
        lda rec_no+1
        jsr dos_text_add        ; (high byte),
        lda #.first_byte
        jsr dos_text_add        ; the byte within the record
        ldx command_file
        jsr KERNAL_CHKOUT       ; ROM: write to the command channel
        ldx #0
        ; send the command character by character
.next_char
        cpx dos_text_len
        beq .sent               ; all sent
        lda dos_text,x
        jsr KERNAL_CHROUT       ; ROM: send one character
        inx
        bne .next_char          ; on to the next one
.sent   jmp KERNAL_CLRCHN       ; ROM: the drive does it now (and return from there)

; Does:  Reads a record of the cache (RECORD_LEN bytes: the drive leaves
;        out 0 bytes at a record's end; they are filled in).
; Wants: rec_no = the record.
; Gives: rec_buf = the record.
!zone rec_read
rec_read
        jsr rec_position        ; go to the record
        ldx #LF_REL
        jsr KERNAL_CHKIN        ; ROM: read from the cache
        lda #0
        sta IO_STATUS
        ldy #0
        ; read the record byte by byte until it ends
.next_byte
        jsr KERNAL_CHRIN        ; ROM: one byte of the record
        sta rec_buf,y
        iny
        cpy #RECORD_LEN
        beq .done               ; a whole record read
        lda IO_STATUS
        beq .next_byte          ; the record goes on
        lda #0
        ; fill the rest of the record with 0 bytes
.fill   sta rec_buf,y
        iny
        cpy #RECORD_LEN
        bne .fill               ; more bytes to fill
.done   jmp KERNAL_CLRCHN       ; ROM: back to the keyboard (and return from there)

; Does:  Writes a record of the cache and asks the drive how it went: 00
;        and 50 (the file was extended) are fine; any other answer ends the
;        program with the drive's message (the header stays unclean, so
;        vi64 says so).
; Wants: rec_no = the record; rec_buf, write_len = how many bytes.
; Gives: The record written.
!zone rec_write
rec_write
        jsr rec_position        ; go to the record
        ldx #LF_REL
        jsr KERNAL_CHKOUT       ; ROM: write to the cache
        ldy #0
        ; write the bytes one by one
.next_byte
        lda rec_buf,y
        jsr KERNAL_CHROUT       ; ROM: one byte of the record
        iny
        cpy write_len
        bne .next_byte          ; more bytes to write
        jsr KERNAL_CLRCHN       ; ROM: the record is written now
        jsr read_drive_status   ; how did it go?
        bcs .failed             ; no answer
        cmp #DOS_FIRST_ERROR
        bcc .done               ; fine
        cmp #DOS_RECORD_NOT_PRESENT
        beq .done               ; fine: the file grew
        jsr print_drive_status  ; the drive refuses: say why
.failed lda #1                  ; the cache is not as it should be
        sta write_failed
        ldx #<m_write_failed
        ldy #>m_write_failed
        jsr print               ; say so
        jmp quit                ; and leave
.done   rts

; Does:  Writes the cache's header with the figures of now, marked unclean
;        while changes are being made (header_unclean), clean after.
; Wants: header_rec; high_water, free_count, free_first and the rest;
;        header_unclean.
; Gives: The header record written.
!zone write_header
write_header
        lda high_water
        sta header_rec+CACHE_H_HIGH_WATER
        lda high_water+1
        sta header_rec+CACHE_H_HIGH_WATER+1
        lda free_count
        sta header_rec+CACHE_H_FREE_COUNT
        lda free_count+1
        sta header_rec+CACHE_H_FREE_COUNT+1
        lda free_first
        sta header_rec+CACHE_H_FREE_FIRST
        lda free_first+1
        sta header_rec+CACHE_H_FREE_FIRST+1
        lda #1                  ; the text has changes not in the file
        sta header_rec+CACHE_H_MODIFIED
        lda header_unclean      ; clean unless changes are being made
        eor #1
        sta header_rec+CACHE_H_CLEAN
        ldx #RECORD_LEN-1
        ; copy it to the record buffer, byte by byte
.copy   lda header_rec,x
        sta rec_buf,x
        dex
        bpl .copy               ; until all of it is copied
        lda #<CACHE_HEADER_REC
        sta rec_no
        lda #>CACHE_HEADER_REC
        sta rec_no+1
        lda #RECORD_LEN
        sta write_len
        jmp rec_write           ; write it (returning from there)

; Does:  Before the first change: makes the header say the cache is being
;        changed (if the C64 stops now, vi64 says the cache is unclean).
; Wants: header_unclean.
; Gives: header_unclean = 1, the header written.
!zone mark_unclean
mark_unclean
        lda header_unclean
        bne .done               ; it says so already
        lda #1
        sta header_unclean
        jmp write_header        ; write it (returning from there)
.done   rts

; Does:  After the last change: makes the header say the cache is clean
;        again (unless a write failed: then it stays unclean), and closes
;        the cache.
; Wants: header_unclean, write_failed.
; Gives: header_unclean = 0; the cache closed.
!zone finish_cache
finish_cache
        lda header_unclean
        beq .done               ; no changes were made
        lda write_failed
        bne .done               ; a write failed: leave it unclean
        lda #0
        sta header_unclean
        jsr rel_reopen          ; (the cache's file is needed)
        jsr write_header        ; write it clean
        jmp rel_close           ; and close the file (returning from there)
.done   rts

; Does:  Checks that a record can hold a line or a chain (from record 2 up
;        to below the high-water mark); if not, the cache is damaged and
;        the program ends with a message.
; Wants: rec_no; high_water.
; Gives: Nothing if it is fine; else it does not return.
!zone check_rec_no
check_rec_no
        lda rec_no+1
        bne .above_pool         ; 256 or more: above the header
        lda rec_no
        cmp #REC_POOL_FIRST
        bcc .damaged            ; the header or record 0
.above_pool
        lda rec_no              ; below the high-water mark?
        cmp high_water
        lda rec_no+1
        sbc high_water+1
        bcs .damaged            ; no: never written
        rts
.damaged
        jmp cache_damaged       ; say so and leave

; Does:  Says that the cache is not as vi64 leaves it, and leaves.
; Wants: Nothing.
; Gives: Does not return.
cache_damaged
        jsr KERNAL_CLRCHN       ; ROM: back to keyboard and screen
        ldx #<m_damaged
        ldy #>m_damaged
        jsr print               ; "the cache is damaged ..."
        jmp quit                ; and leave

;---------------------------------------------------------------- lines
; Does:  Goes through a run of lines in order, reading each from its
;        records into LINE_TEXT and handing it to collect_line or step_line
;        (pass_mode). The line index is followed record by record from its
;        first; lines before from_line are passed by without being read. A
;        handler that returns with carry set ends the pass early.
; Wants: from_line, to_line (counted from 0); pass_mode; the cache's
;        header.
; Gives: Carry set if a handler ended it early, else clear.
!zone pass_lines
pass_lines
        jsr rel_reopen          ; the cache's file is needed
        lda header_rec+CACHE_H_INDEX_FIRST ; the index's first record
        sta index_rec_no
        lda header_rec+CACHE_H_INDEX_FIRST+1
        sta index_rec_no+1
        lda #0                  ; from line 0
        sta line_no
        sta line_no+1
        ; one index record after another
.next_index_record
        lda index_rec_no
        ora index_rec_no+1
        bne .read_index         ; there is one
        jmp .index_ended        ; none: the index ends
.read_index
        lda index_rec_no
        sta rec_no
        lda index_rec_no+1
        sta rec_no+1
        jsr check_rec_no        ; a record that can be in the index?
        jsr rec_read            ; read it
        ldx #RECORD_LEN-1
        ; keep it, byte by byte
.keep   lda rec_buf,x
        sta index_rec,x
        dex
        bpl .keep               ; until all of it is kept
        lda index_rec+PIECE_FLAGS ; it must hold entries
        and #255-PIECE_LENGTH_BITS
        cmp #PIECE_TABLE
        bne .damaged            ; it does not
        lda index_rec+PIECE_FLAGS
        and #PIECE_LENGTH_BITS
        cmp #RECORD_ENTRIES+1
        bcs .damaged            ; more than a record holds
        sta index_count
        lda #0
        sta index_pos
        ; each line of this index record
.next_entry
        lda index_pos
        cmp index_count
        beq .record_done        ; all its lines
        lda to_line             ; past to_line?
        cmp line_no
        lda to_line+1
        sbc line_no+1
        bcs .not_past           ; not yet
        jmp .done               ; past it: the pass is over
.not_past
        lda line_no             ; before from_line?
        cmp from_line
        lda line_no+1
        sbc from_line+1
        bcc .line_done          ; yes: pass it by
        jsr read_text_line      ; read the line
        lda pass_mode
        bne .step               ; stepping through unknown words
        jsr collect_line        ; collecting: its words go into the table
        jmp .handled            ; on
.step   jsr step_line           ; stop at its unknown words
.handled
        bcs .done               ; the pass ends early
.line_done
        inc line_no
        bne .entry_done         ; no carry into the high byte
        inc line_no+1
.entry_done
        inc index_pos
        jmp .next_entry         ; the next line
.record_done
        lda index_rec+PIECE_NEXT ; on to the index's next record
        sta index_rec_no
        lda index_rec+PIECE_NEXT+1
        sta index_rec_no+1
        jmp .next_index_record  ; read it
.index_ended
        lda line_no             ; the index must hold every line
        cmp cache_lines
        bne .damaged            ; it does not
        lda line_no+1
        cmp cache_lines+1
        bne .damaged            ; it does not
.done   rts
.damaged
        jmp cache_damaged       ; say so and leave

; Does:  Reads a line from its chain of records: its text into LINE_TEXT,
;        its length, whether a RETURN follows it, its records and how many,
;        and whether the index entry says it has more than one.
; Wants: index_rec, index_pos = the line's index entry.
; Gives: LINE_TEXT, line_len, the line's flags, line_chain, line_pieces,
;        line_multi.
!zone read_text_line
read_text_line
        lda index_pos           ; the entry: 2 bytes at PIECE_DATA + 2 * index_pos
        asl
        tax
        lda index_rec+PIECE_DATA,x
        sta rec_no
        lda index_rec+PIECE_DATA+1,x
        and #LINE_MULTI
        sta line_multi
        lda index_rec+PIECE_DATA+1,x
        and #RECORD_NUMBER_BITS
        sta rec_no+1
        lda #0
        sta line_len
        sta line_pieces
        sta line_no_return
        ; read one record of the chain after another
.next_piece
        jsr check_rec_no        ; a record that can hold a line?
        jsr rec_read            ; read it
        lda line_pieces         ; note it in the chain
        asl
        tax
        lda rec_no
        sta line_chain,x
        lda rec_no+1
        sta line_chain+1,x
        lda rec_buf+PIECE_FLAGS
        and #PIECE_CONTINUED|PIECE_NO_RETURN
        cmp #PIECE_TABLE
        beq .damaged            ; it holds entries, not text
        ldx line_pieces
        bne .later_piece        ; not the line's first record
        and #PIECE_CONTINUED
        bne .damaged            ; a first record that continues a line
        lda rec_buf+PIECE_FLAGS
        and #PIECE_NO_RETURN
        sta line_no_return      ; does a RETURN follow the line?
        jmp .text               ; on to its text
.later_piece
        and #PIECE_CONTINUED
        beq .damaged            ; a later record that does not continue it
.text   lda rec_buf+PIECE_FLAGS ; how many bytes of text it holds
        and #PIECE_LENGTH_BITS
        cmp #PIECE_TEXT+1
        bcs .damaged            ; more than a record holds
        sta piece_len
        ldx #0
        ldy line_len
        ; copy the text after the text so far, byte by byte
.copy   cpx piece_len
        beq .copied             ; all of it
        lda rec_buf+PIECE_DATA,x
        sta LINE_TEXT,y
        inx
        iny
        bne .copy               ; the next (always taken)
.copied sty line_len
        inc line_pieces
        lda rec_buf+PIECE_NEXT  ; the line's next record
        sta rec_no
        lda rec_buf+PIECE_NEXT+1
        and #RECORD_NUMBER_BITS
        sta rec_no+1
        ora rec_no
        beq .done               ; none: the line is complete
        lda line_pieces
        cmp #MAX_PIECES
        bne .next_piece         ; there may be more: read it
.damaged
        jmp cache_damaged       ; too many records: say so and leave
.done   rts

;---------------------------------------------------------------- words in a line
; Does:  Finds the next word to check in the line: a run of letters,
;        digits and apostrophes, without the apostrophes at its ends. Words
;        with digits, of one letter, longer than WORD_MAX, or starting
;        outside the round's letters are passed by.
; Wants: LINE_TEXT, line_len; scan_pos = where to look from; the round's
;        letters (range_lo, range_hi).
; Gives: Carry clear and word_start, word_end (just after it),
;        word_buf/word_len = it in small letters, scan_pos past it; carry
;        set if there is none.
!zone next_word
next_word
        ; pass characters that cannot be in a word
.skip   ldx scan_pos
        cpx line_len
        bcc .look               ; more text
        sec                     ; report: no more words
        rts
.look   lda LINE_TEXT,x
        jsr word_char           ; can it be in a word?
        bcc .start              ; yes: a word starts
        inc scan_pos
        bne .skip               ; the next (always taken)
.start  stx word_start
        lda #0
        sta has_digit
        ; go to the end of the run
.run    cpx line_len
        beq .run_end            ; the line ends
        lda LINE_TEXT,x
        jsr word_char           ; still in the word?
        bcs .run_end            ; no
        jsr is_digit            ; a digit?
        bcs .not_digit          ; no
        lda #1
        sta has_digit
.not_digit
        inx
        bne .run                ; the next (always taken)
.run_end
        stx scan_pos            ; the next search starts here
        stx word_end
        ; drop apostrophes at its start
.trim_start
        ldx word_start
        cpx word_end
        beq .skip               ; nothing left: look further
        lda LINE_TEXT,x
        cmp #PET_APOSTROPHE
        bne .trim_end           ; it starts with a letter
        inc word_start
        bne .trim_start         ; look again (always taken)
        ; and at its end
.trim_end
        ldx word_end
        lda LINE_TEXT-1,x
        cmp #PET_APOSTROPHE
        bne .trimmed            ; it ends with a letter
        dec word_end
        bne .trim_end           ; look again (always taken)
.trimmed
        lda has_digit
        bne .skip               ; it has digits: not checked
        lda word_end            ; its length
        sec
        sbc word_start
        cmp #WORD_MIN
        bcc .skip               ; one letter: not checked
        cmp #WORD_MAX+1
        bcs .skip               ; too long: not checked
        sta word_len
        ldx word_start
        ldy #0
        ; copy it in small letters
.fold   lda LINE_TEXT,x
        jsr fold_letter         ; a letter in small letters (an apostrophe stays)
        sta word_buf,y
        inx
        iny
        cpy word_len
        bne .fold               ; more of it
        lda word_buf            ; in the round's letters?
        sec
        sbc #PET_LETTER_A
        cmp range_lo
        bcc .skip_far           ; before them
        cmp range_hi
        beq .found              ; the last of them
        bcs .skip_far           ; after them
.found  sta word_letter
        clc                     ; report: a word
        rts
.skip_far
        jmp .skip               ; look further (too far away for a branch)

; Does:  Tells whether a character can be part of a word (a letter, a
;        digit or an apostrophe).
; Wants: A = the character.
; Gives: Carry clear if it can, set if not. A is kept.
!zone word_char
word_char
        pha
        jsr fold_letter         ; a letter?
        pla
        bcc .yes                ; yes
        cmp #PET_APOSTROPHE
        beq .yes                ; an apostrophe
        jmp is_digit            ; a digit? (returning from there)
.yes    clc                     ; report: it can
        rts

; Does:  Collects the words of the line at hand into the word table; every
;        16 lines shows how far it is and checks RUN/STOP.
; Wants: The line (LINE_TEXT, line_len); line_no.
; Gives: Carry set if the table overflowed and the round was made smaller
;        (the lines must be read again), else clear.
!zone collect_line
collect_line
        lda #0
        sta scan_pos
        lda line_no             ; every 16 lines: show how far it is
        and #PROGRESS_EVERY
        bne .next_word          ; not now
        jsr show_progress       ; "line 128"
        jsr check_stop_key      ; RUN/STOP?
        ; one word after another
.next_word
        jsr next_word           ; the next word
        bcc .word               ; there is one
        clc                     ; report: done with the line
        rts
.word   jsr table_find          ; in the table already?
        bcs .new                ; no
        ldy #ENTRY_LAST         ; yes: it is on this line too
        lda line_no
        sta (entry_ptr),y
        iny
        lda line_no+1
        sta (entry_ptr),y
        jmp .next_word          ; the next
.new    jsr table_add           ; add it
        bcc .next_word          ; added: the next
        jsr shrink_round        ; no room: fewer letters?
        bcc .not_checked        ; no fewer possible
        lda #1                  ; yes: the lines must be read again
        sta overflowed
        sec                     ; report: stop this pass
        rts
.not_checked
        inc unchecked           ; this word is not checked
        bne .next_word          ; no carry into the high byte
        inc unchecked+1
        jmp .next_word          ; the next

; Does:  The word table is full: makes the round's letters fewer, so that
;        their words fill at most 3/4 of the heap (by what they have used
;        so far), but keeps at least range_lo.
; Wants: The letters' byte counts so far; range_lo, range_hi.
; Gives: Carry set if the round was made smaller (range_hi), clear if it
;        could not be.
!zone shrink_round
shrink_round
.sum   = scratch_word           ; the bytes of the letters so far
.limit = scratch_long           ; 3/4 of the heap
        sec                     ; the heap's size
        lda #<HEAP_END
        sbc #<heap_start
        sta .limit
        lda #>HEAP_END
        sbc #>heap_start
        sta .limit+1
        lsr .limit+1            ; a quarter of it
        ror .limit
        lsr .limit+1
        ror .limit
        sec                     ; three quarters: the size less a quarter
        lda #<HEAP_END
        sbc #<heap_start
        sbc .limit
        sta .limit
        lda #>HEAP_END
        sbc #>heap_start
        sbc .limit+1
        sta .limit+1
        lda #0
        sta .sum
        sta .sum+1
        ldx range_lo
        ; add the letters' bytes, from range_lo up, while they stay within the limit
.next_letter
        clc
        lda .sum
        adc letter_bytes_low,x
        sta .sum
        lda .sum+1
        adc letter_bytes_high,x
        sta .sum+1
        lda .limit              ; still within the limit?
        cmp .sum
        lda .limit+1
        sbc .sum+1
        bcc .over               ; no: the letter before is the last
        cpx range_hi
        beq .keep_all           ; all the round's letters fit
        inx
        bne .next_letter        ; the next letter (always taken)
.over   cpx range_lo
        beq .first              ; even the first is over: keep it alone
        dex                     ; the one before is the last
.first  cpx range_hi
        beq .keep_all           ; no change: the round cannot shrink
        stx range_hi
        sec                     ; report: smaller
        rts
.keep_all
        clc                     ; report: not smaller
        rts

;---------------------------------------------------------------- the word table
; Does:  Empties the word table: no entries, every hash chain empty.
; Wants: Nothing.
; Gives: heap_ptr = heap_start; HASH_LOW/HASH_HIGH cleared.
!zone table_clear
table_clear
        lda #<heap_start
        sta heap_ptr
        lda #>heap_start
        sta heap_ptr+1
        ldx #0
        txa
        ; empty each hash chain
.clear  sta HASH_LOW,x
        sta HASH_HIGH,x
        inx
        bne .clear              ; the next
        ldx #LETTERS-1
        ; no bytes used by any letter yet
.letters
        sta letter_bytes_low,x
        sta letter_bytes_high,x
        dex
        bpl .letters            ; the letter before
        sta unchecked
        sta unchecked+1
        lda #<REPLACE_AREA      ; no replacements kept
        sta replace_ptr
        lda #>REPLACE_AREA
        sta replace_ptr+1
        rts

; Does:  Looks a word up in the word table.
; Wants: word_buf/word_len = the word.
; Gives: Carry clear and entry_ptr = its entry if it is there, carry set
;        if not; word_hash set either way.
!zone table_find
table_find
        lda #0
        ldx #0
        ; mix every character into the hash: rotate it left, then mix
.hash   asl
        adc #0
        eor word_buf,x
        inx
        cpx word_len
        bne .hash               ; more characters
        sta word_hash
        tax
        lda HASH_LOW,x          ; the chain's first entry
        sta entry_ptr
        lda HASH_HIGH,x
        sta entry_ptr+1
        ; look at each entry of the chain
.next_entry
        lda entry_ptr
        ora entry_ptr+1
        bne .compare            ; there is one
        sec                     ; report: not there
        rts
.compare
        ldy #ENTRY_LEN
        lda (entry_ptr),y
        cmp word_len
        bne .other              ; another length
        ldx #0
        ldy #ENTRY_TEXT
        ; compare the words, character by character
.same   lda (entry_ptr),y
        cmp word_buf,x
        bne .other              ; another word
        iny
        inx
        cpx word_len
        bne .same               ; more characters
        clc                     ; report: found
        rts
.other  ldy #ENTRY_NEXT         ; on to the next entry
        lda (entry_ptr),y
        tax
        iny
        lda (entry_ptr),y
        stx entry_ptr
        sta entry_ptr+1
        jmp .next_entry         ; look at it

; Does:  Adds a word to the word table as a new entry: on the line at
;        hand, nothing known about it yet.
; Wants: word_buf/word_len, just looked for by table_find (word_hash
;        set); line_no.
; Gives: Carry clear and the entry added (heap_ptr past it); carry set if
;        there is no room for it. entry_ptr is changed.
!zone table_add
table_add
        clc                     ; where it would end
        lda heap_ptr
        adc #ENTRY_TEXT
        sta entry_ptr
        lda heap_ptr+1
        adc #0
        sta entry_ptr+1
        clc
        lda entry_ptr
        adc word_len
        sta entry_ptr
        bcc .end_known          ; no carry into the high byte
        inc entry_ptr+1
.end_known
        lda #<HEAP_END          ; does it end by HEAP_END?
        cmp entry_ptr
        lda #>HEAP_END
        sbc entry_ptr+1
        bcs .fits               ; yes
        sec                     ; no: report no room
        rts
.fits   ldx word_hash           ; it goes first in its chain
        ldy #ENTRY_NEXT
        lda HASH_LOW,x
        sta (heap_ptr),y
        iny
        lda HASH_HIGH,x
        sta (heap_ptr),y
        lda heap_ptr
        sta HASH_LOW,x
        lda heap_ptr+1
        sta HASH_HIGH,x
        ldy #ENTRY_FLAGS        ; nothing known yet
        lda #0
        sta (heap_ptr),y
        ldy #ENTRY_REPLACE
        sta (heap_ptr),y
        iny
        sta (heap_ptr),y
        ldy #ENTRY_FIRST        ; first and last seen on this line
        lda line_no
        sta (heap_ptr),y
        ldy #ENTRY_LAST
        sta (heap_ptr),y
        ldy #ENTRY_FIRST+1
        lda line_no+1
        sta (heap_ptr),y
        ldy #ENTRY_LAST+1
        sta (heap_ptr),y
        ldy #ENTRY_LEN
        lda word_len
        sta (heap_ptr),y
        ldx #0
        ldy #ENTRY_TEXT
        ; copy the word, character by character
.copy   lda word_buf,x
        sta (heap_ptr),y
        iny
        inx
        cpx word_len
        bne .copy               ; more characters
        ldx word_letter         ; the letter uses these bytes now
        tya                     ; (Y = the entry's size)
        clc
        adc letter_bytes_low,x
        sta letter_bytes_low,x
        bcc .counted            ; no carry into the high byte
        inc letter_bytes_high,x
.counted
        lda entry_ptr           ; the heap goes on after it
        sta heap_ptr
        lda entry_ptr+1
        sta heap_ptr+1
        clc                     ; report: added
        rts

; Does:  Finds the first entry of the word table (entries lie one after
;        another, from heap_start up to heap_ptr).
; Wants: heap_ptr.
; Gives: entry_ptr = it; carry set if there is none.
first_entry
        lda #<heap_start
        sta entry_ptr
        lda #>heap_start
        sta entry_ptr+1
        jmp entry_in_heap       ; is there one? (returning from there)

; Does:  Finds the entry after an entry (it goes on into entry_in_heap).
; Wants: entry_ptr = the entry.
; Gives: entry_ptr = the next; carry set if there is none.
!zone next_entry
next_entry
        ldy #ENTRY_LEN          ; its size: ENTRY_TEXT + its length
        lda (entry_ptr),y
        clc
        adc #ENTRY_TEXT
        adc entry_ptr
        sta entry_ptr
        bcc entry_in_heap       ; no carry into the high byte
        inc entry_ptr+1         ; (and on into entry_in_heap)

; Does:  Tells whether entry_ptr is below heap_ptr (an entry).
; Wants: entry_ptr, heap_ptr.
; Gives: Carry clear if it is, set if not.
entry_in_heap
        lda entry_ptr
        cmp heap_ptr
        lda entry_ptr+1
        sbc heap_ptr+1
        bcc .yes                ; below: an entry
        sec                     ; report: none
        rts
.yes    clc                     ; report: an entry
        rts

;---------------------------------------------------------------- the dictionary
; Does:  Reads the dictionary's files of the round's letters that have
;        words in the table, and marks each word the dictionary holds as
;        known. (The cache is closed first: a drive may not keep a REL file
;        and a SEQ file open at the same time.)
; Wants: The word table; range_lo, range_hi; the dictionary's place.
; Gives: The known words marked (ENTRY_FLAGS).
!zone pass_check
pass_check
        jsr rel_close           ; (a drive may not keep a REL file and a
                                ; SEQ file open at the same time)
        lda #DICT_CHECK         ; the words are looked up
        sta dict_mode
        lda range_lo
        sta letter_no
        ; one letter after another
.next_letter
        ldx letter_no
        lda letter_bytes_low,x
        ora letter_bytes_high,x
        beq .letter_done        ; no words of this letter: nothing to look up
        jsr show_checking       ; "checking s"
        jsr stream_letter       ; look up its words
.letter_done
        lda letter_no
        cmp range_hi
        beq .done               ; that was the round's last letter
        inc letter_no
        bne .next_letter        ; the next (always taken)
.done   rts

; Does:  Lets the words of a letter's dictionary file pass through the
;        window; each goes to dict_line_end (which looks it up, or compares
;        it with the unknown words, as dict_mode says). A file that cannot
;        be opened ends the program (the message is printed).
; Wants: letter_no; dict_mode.
; Gives: The letter read to its end and closed.
!zone stream_letter
stream_letter
        jsr letter_open         ; get its words ready
        bcc .opened             ; ready
        jmp quit                ; the file cannot be opened (the message is printed)
.opened lda #0                  ; no word started yet
        sta word_len
        sta junk_line
        ; let the letter's words pass through the window, window by window
.next_window
        lda #<WINDOW
        sta dst_ptr
        lda #>WINDOW
        sta dst_ptr+1
        lda #<WINDOW_SIZE
        sta read_max
        lda #>WINDOW_SIZE
        sta read_max+1
        jsr letter_read         ; fill the window
        lda read_count
        ora read_count+1
        beq .letter_end         ; nothing more
        jsr check_window        ; look at the words in it
        jmp .next_window        ; the next window
.letter_end
        jsr dict_line_end       ; a last word without a RETURN
        jmp letter_close        ; done with the letter (returning from there)

; Does:  Goes through the bytes in the window, one after another: each line
;        of a letter's file is a word, built up in word_buf (a line can run
;        on from one window to the next). Blanks are passed by; a line with
;        anything but letters and apostrophes, or too long, is not a word.
;        (char_class tells at once what each byte is; the window is gone
;        through a page at a time.)
; Wants: WINDOW, read_count = the bytes there; word_buf/word_len,
;        junk_line (the line so far).
; Gives: Each complete line handed to dict_line_end.
!zone check_window
check_window
        lda #<WINDOW
        sta window_ptr
        lda #>WINDOW
        sta window_ptr+1
        lda read_count
        sta window_left
        lda read_count+1
        sta window_left+1
        ; a page (or what is left of one) at a time
.next_page
        lda window_left+1
        bne .full_page          ; a page or more is left
        lda window_left
        bne .page_set           ; part of a page is left
        rts                     ; nothing is left
.full_page
        lda #0                  ; a whole page (256, counted as 0)
.page_set
        sta window_in_page
        ldy #0
        ; one byte after another within the page
.next_byte
        lda (window_ptr),y
        tax
        lda char_class,x        ; what it is
        bmi .special            ; the end of a line, a blank, or junk
        ldx junk_line
        bne .byte_done          ; this line is not a word: pass it by
        ldx word_len
        cpx #WORD_MAX
        bcs .junk               ; too long: not a word we keep
        sta word_buf,x          ; a letter (small) or an apostrophe
        inc word_len
.byte_done                      ; (every byte ends here: on to the next)
        iny
        cpy window_in_page
        bne .next_byte          ; more in this page
        inc window_ptr+1        ; the next page
        lda window_in_page
        bne .all_done           ; that was the last, part of a page
        dec window_left+1       ; a whole page fewer
        jmp .next_page          ; the next page
.all_done
        rts
.special
        cmp #CLASS_RETURN
        bne .not_return         ; not the end of a line
        sty window_y            ; the end of a line:
        jsr dict_line_end       ; look the word up
        ldy window_y
        jmp .byte_done          ; on
.not_return
        cmp #CLASS_BLANK
        beq .byte_done          ; a blank: pass it by
.junk   lda #1                  ; the line is not a word
        sta junk_line
        bne .byte_done          ; (always taken) on

; Does:  Fills char_class: for each byte, what it is in a dictionary's
;        file: a letter (as a small letter) or an apostrophe (as itself),
;        or CLASS_RETURN, CLASS_BLANK or CLASS_JUNK.
; Wants: Nothing.
; Gives: char_class (256 bytes).
!zone make_char_class
make_char_class
        ldx #0
        ; work out each byte value's class
.next   txa
        cmp #PET_APOSTROPHE
        beq .class_set          ; an apostrophe: itself
        jsr fold_letter         ; a letter?
        bcc .class_set          ; yes: the small letter
        lda #CLASS_RETURN
        cpx #PET_RETURN
        beq .class_set          ; the end of a line
        lda #CLASS_BLANK
        cpx #PET_SPACE
        beq .class_set          ; a blank
        lda #CLASS_JUNK         ; anything else
.class_set
        sta char_class,x
        inx
        bne .next               ; the next value
        rts

; Does:  At the end of a line of the dictionary: if it held a word, marks
;        the word known in the table (if the table has it), or (finding
;        suggestions) compares it with the unknown words; then starts a new
;        line.
; Wants: word_buf/word_len, junk_line; dict_mode.
; Gives: The word handled; word_len = junk_line = 0.
!zone dict_line_end
dict_line_end
        lda junk_line
        bne .new_line           ; not a word
        lda word_len
        beq .new_line           ; an empty line
        lda dict_mode
        bne .suggest            ; finding suggestions
        jsr table_find          ; in the table?
        bcs .new_line           ; no: not needed
        ldy #ENTRY_FLAGS        ; yes: known
        lda (entry_ptr),y
        ora #FLAG_KNOWN
        sta (entry_ptr),y
        jmp .new_line           ; on
.suggest
        jsr compare_batch       ; close to an unknown word?
.new_line
        lda #0
        sta word_len
        sta junk_line
        rts

;---------------------------------------------------------------- suggestions
; Does:  Finds close words for the round's unknown words. For each letter,
;        the unknown words that start with it, or have it as their second
;        letter, are compared, UNKNOWN_BATCH at a time, with every word of
;        its file. The suggestions go after the word table in the heap
;        (sugg_start up to sugg_ptr); if the heap fills, sugg_full is set
;        and no more are kept.
; Wants: The word table with the unknown words; range_lo, range_hi.
; Gives: The suggestions; sugg_start, sugg_ptr, sugg_full.
!zone pass_suggest
pass_suggest
        lda heap_ptr            ; the suggestions go after the word table
        sta sugg_start
        sta sugg_ptr
        lda heap_ptr+1
        sta sugg_start+1
        sta sugg_ptr+1
        lda #0
        sta sugg_full
        lda add_all
        bne .done               ; every word is added: there are no stops
        lda unknown_count
        ora unknown_count+1
        beq .done               ; nothing unknown
        jsr rel_close           ; (the cache's file is not needed now)
        lda #DICT_SUGGEST       ; the words are compared
        sta dict_mode
        lda #0
        sta letter_no
        ; one letter after another
.next_letter
        lda #0                  ; its unknown words, from the first entry on
        sta batch_resume
        sta batch_resume+1
        ; one batch of them after another
.next_batch
        jsr collect_batch       ; the next batch
        lda batch_count
        beq .letter_done        ; none (left)
        jsr show_suggesting     ; "close words s"
        jsr stream_letter       ; compare them with the letter's words
        lda batch_more
        bne .next_batch         ; more unknown words for this letter
.letter_done
        inc letter_no
        lda letter_no
        cmp #LETTERS
        bne .next_letter        ; the next letter
        lda #DICT_CHECK         ; (looking up again)
        sta dict_mode
.done   rts

; Does:  Collects up to UNKNOWN_BATCH unknown entries that start with a
;        letter, or have it as their second letter, with their sets of
;        letters.
; Wants: letter_no; batch_resume = the entry to go on from (0: from the
;        first).
; Gives: batch_list = their addresses, batch_count = how many (and their
;        lengths and sets); batch_more = 1 if more are left, batch_resume
;        then the entry to go on from.
!zone collect_batch
collect_batch
        lda #0
        sta batch_count
        sta batch_more
        lda batch_resume
        ora batch_resume+1
        bne .resume             ; go on where the last batch stopped
        jsr first_entry         ; from the first entry
        bcc .look               ; there is one
        rts                     ; there is none
.resume lda batch_resume
        sta entry_ptr
        lda batch_resume+1
        sta entry_ptr+1
        ; look at each entry from here on
.look   ldy #ENTRY_FLAGS
        lda (entry_ptr),y
        and #FLAG_KNOWN
        bne .next               ; known: no suggestions needed
        ldy #ENTRY_TEXT         ; does it start with the letter?
        lda (entry_ptr),y
        sec
        sbc #PET_LETTER_A
        cmp letter_no
        beq .take               ; yes
        iny                     ; is it its second? (an apostrophe never
        lda (entry_ptr),y       ; is; the same letter twice was taken first)
        sec
        sbc #PET_LETTER_A
        cmp letter_no
        bne .next               ; no
.take   lda batch_count
        cmp #UNKNOWN_BATCH
        bcc .room               ; room in the batch
        lda entry_ptr           ; full: the next batch starts here
        sta batch_resume
        lda entry_ptr+1
        sta batch_resume+1
        lda #1
        sta batch_more
        rts
.room   asl
        tax
        lda entry_ptr
        sta batch_list,x
        lda entry_ptr+1
        sta batch_list+1,x
        clc                     ; its set of letters
        lda entry_ptr
        adc #ENTRY_TEXT
        sta src_ptr
        lda entry_ptr+1
        adc #0
        sta src_ptr+1
        ldy #ENTRY_LEN
        lda (entry_ptr),y
        jsr make_mask           ; worked out,
        ldx batch_count         ; its length,
        ldy #ENTRY_LEN
        lda (entry_ptr),y
        sta batch_len,x
        ldy #1                  ; and how many edits it may be from a
        cmp #SHORT_WORD+1       ; suggestion: 1 for a short word,
        bcc .limit_set          ; (short)
        iny                     ; 2 for a longer one
.limit_set
        tya
        sta batch_limit,x
        lda batch_count         ; the set is kept at batch_masks + 4 * its place
        asl
        asl
        tax
        ldy #0
        ; copy it byte by byte
.copy_mask
        lda mask_out,y
        sta batch_masks,x
        inx
        iny
        cpy #MASK_BYTES
        bne .copy_mask          ; the next byte
        inc batch_count
.next   jsr next_entry          ; the next entry
        bcs .all_looked_at      ; there is none
        jmp .look               ; look at it
.all_looked_at
        rts

; Does:  Compares a dictionary word with the batch's unknown words: it
;        becomes a suggestion for each one it is close to. Its set of
;        letters is made the first time it is needed.
; Wants: word_buf/word_len = the dictionary's word; the batch.
; Gives: Suggestions added (see add_suggestion).
!zone compare_batch
compare_batch
        lda #0
        sta batch_pos
        sta mask_made
        ; each unknown word of the batch
.next   ldx batch_pos
        cpx batch_count
        beq .done               ; all compared
        lda batch_len,x         ; the lengths may differ by no more than
        sec                     ; its edits
        sbc word_len
        bcs .positive           ; (made positive)
        eor #ALL_ONES
        adc #1
.positive
        cmp batch_limit,x
        beq .letters            ; just within
        bcs .skip               ; too far apart
.letters
        lda batch_limit,x
        sta dist_left
        lda mask_made
        bne .mask_ready         ; the dictionary word's set is made
        jsr word_set            ; make it
.mask_ready
        jsr letters_differ      ; each has more letters the other lacks?
        bcs .skip               ; yes: too far apart
        lda batch_pos           ; its entry,
        asl
        tax
        lda batch_list,x
        sta entry_ptr
        clc
        adc #ENTRY_TEXT         ; and its text
        sta unknown_ptr
        lda batch_list+1,x
        sta entry_ptr+1
        adc #0
        sta unknown_ptr+1
        ldx batch_pos
        lda batch_len,x
        sta sugg_len
        ldy #0                  ; both from their first character
        ldx #0
        jsr dist_min            ; how many edits apart?
        cmp #TOO_FAR
        beq .skip               ; too many
        cmp #0
        beq .skip               ; none (cannot be: the word is unknown)
        jsr add_suggestion      ; close: keep it
.skip   inc batch_pos
        bne .next               ; the next (always taken)
.done   rts

; Does:  Makes the dictionary's word's set of letters, and the letters it
;        lacks.
; Wants: word_buf/word_len.
; Gives: word_mask, word_mask_not.
!zone word_set
word_set
        lda #<word_buf
        sta src_ptr
        lda #>word_buf
        sta src_ptr+1
        lda word_len
        jsr make_mask           ; worked out
        ldy #MASK_BYTES-1
        ; kept, and the letters it lacks too, byte by byte
.keep   lda mask_out,y
        sta word_mask,y
        eor #ALL_ONES
        sta word_mask_not,y
        dey
        bpl .keep               ; the byte before
        lda #1
        sta mask_made
        rts

; Does:  Tells whether an unknown word of the batch and the dictionary's
;        word could be dist_left edits apart, by the letters they have: an
;        edit adds at most one letter to those one word has and the other
;        lacks, so neither may have more such letters than dist_left. (The
;        bytes are counted one by one, not in a loop: this is done for
;        very many pairs.)
; Wants: batch_pos = the unknown word; batch_masks; word_mask,
;        word_mask_not; dist_left; bit_counts.
; Gives: Carry set if they cannot be that close, else clear.
!zone letters_differ
letters_differ
.only = scratch_e               ; letters only one of them has
        lda batch_pos           ; its set: at batch_masks + 4 * batch_pos
        asl
        asl
        tax
        lda batch_masks,x       ; the unknown word's letters the other lacks:
        and word_mask_not       ; a byte (eight letters) at a time
        tay
        lda bit_counts,y        ; (how many)
        sta .only
        lda batch_masks+1,x
        and word_mask_not+1
        tay
        lda bit_counts,y
        clc
        adc .only
        sta .only
        lda batch_masks+2,x
        and word_mask_not+2
        tay
        lda bit_counts,y
        clc
        adc .only
        sta .only
        lda batch_masks+3,x
        and word_mask_not+3
        tay
        lda bit_counts,y
        clc
        adc .only
        cmp dist_left
        beq .other_way          ; just within
        bcs .too_many           ; more than dist_left
.other_way
        lda batch_masks,x       ; the dictionary word's letters the other lacks
        eor #ALL_ONES
        and word_mask
        tay
        lda bit_counts,y        ; (how many)
        sta .only
        lda batch_masks+1,x
        eor #ALL_ONES
        and word_mask+1
        tay
        lda bit_counts,y
        clc
        adc .only
        sta .only
        lda batch_masks+2,x
        eor #ALL_ONES
        and word_mask+2
        tay
        lda bit_counts,y
        clc
        adc .only
        sta .only
        lda batch_masks+3,x
        eor #ALL_ONES
        and word_mask+3
        tay
        lda bit_counts,y
        clc
        adc .only
        cmp dist_left
        beq .close_enough       ; just within
        bcs .too_many           ; more than dist_left
.close_enough
        clc                     ; report: they may be close
        rts
.too_many
        sec                     ; report: they cannot be
        rts

; Does:  Makes the set of letters of some characters: a bit for each
;        letter, bit L of byte L/8 (apostrophes do not count).
; Wants: A = how many characters; src_ptr = them (small letters).
; Gives: mask_out (MASK_BYTES bytes).
!zone make_mask
make_mask
        sta .length
        lda #0
        ldx #MASK_BYTES-1
        ; an empty set, byte by byte
.clear  sta mask_out,x
        dex
        bpl .clear              ; the byte before
        ldy #0
        ; add each character's letter
.next   cpy .length
        beq .done               ; all added
        lda (src_ptr),y
        iny
        sec
        sbc #PET_LETTER_A       ; its letter's number
        cmp #LETTERS
        bcs .next               ; not a letter (an apostrophe)
        tax
        lda letter_bit,x        ; its bit,
        sta .bit
        lda letter_byte,x       ; in its byte
        tax
        lda mask_out,x
        ora .bit
        sta mask_out,x
        jmp .next               ; the next character
.done   rts
.length = scratch_long          ; the characters
.bit    = scratch_long+1        ; a letter's bit

; Each letter's bit and byte in a set of letters: bit L mod 8 of byte L/8.
letter_bit
        !byte %00000001, %00000010, %00000100, %00001000 ; a-d
        !byte %00010000, %00100000, %01000000, %10000000 ; e-h
        !byte %00000001, %00000010, %00000100, %00001000 ; i-l
        !byte %00010000, %00100000, %01000000, %10000000 ; m-p
        !byte %00000001, %00000010, %00000100, %00001000 ; q-t
        !byte %00010000, %00100000, %01000000, %10000000 ; u-x
        !byte %00000001, %00000010 ; y-z
letter_byte
        !byte 0, 0, 0, 0, 0, 0, 0, 0 ; a-h: byte 0
        !byte 1, 1, 1, 1, 1, 1, 1, 1 ; i-p: byte 1
        !byte 2, 2, 2, 2, 2, 2, 2, 2 ; q-x: byte 2
        !byte 3, 3              ; y-z: byte 3

; Does:  Fills bit_counts: for each byte value, how many of its bits are
;        set (each is the count of the value shifted right once, plus the
;        bit shifted out).
; Wants: Nothing.
; Gives: bit_counts (256 bytes).
!zone make_bit_counts
make_bit_counts
        ldx #0
        stx bit_counts          ; 0 has none
        inx
        ; work out the count for 1 to 255
.next   txa
        lsr                     ; half of it (and its low bit in the carry)
        tay
        lda bit_counts,y        ; its count,
        adc #0                  ; and the low bit
        sta bit_counts,x
        inx
        bne .next               ; the next value
        rts

; Does:  Works out the fewest edits (a letter put in, taken out or
;        changed, or two neighbours swapped) that turn the unknown word,
;        from a character on, into the dictionary's word, from a character
;        on, if that is at most dist_left. Where the words differ it tries
;        each edit and calls itself for the rest with one edit fewer (so at
;        most two deep); each depth keeps its places and its best so far in
;        dist_y, dist_x and dist_best (at dist_left after its edit).
; Wants: Y = the place in the unknown word (unknown_ptr, sugg_len); X =
;        the place in the dictionary's word (word_buf, word_len);
;        dist_left.
; Gives: A = the number of edits, or TOO_FAR; dist_left kept.
!zone dist_min
dist_min
        ; pass the characters both have
.same   cpy sugg_len
        beq .unknown_ended      ; the unknown word ends
        cpx word_len
        beq .word_ended         ; the dictionary's word ends
        lda (unknown_ptr),y
        cmp word_buf,x
        bne .differ             ; they differ here
        iny
        inx
        bne .same               ; the next (always taken)
.unknown_ended
        stx dist_here           ; the rest of the dictionary's word is put in:
        lda word_len            ; word_len - X edits
        sec
        sbc dist_here
        jmp .rest               ; within the edits left?
.word_ended
        sty dist_here           ; the rest of the unknown word goes:
        lda sugg_len            ; sugg_len - Y edits
        sec
        sbc dist_here
.rest   cmp dist_left
        beq .done               ; just within (A = the edits)
        bcc .done               ; within (A = the edits)
.too_far                        ; (every way out that fails ends here)
        lda #TOO_FAR
.done   rts                     ; (every way out of the routine ends here)
.differ lda dist_left
        beq .too_far            ; no edits left
        stx dist_here           ; the rests may differ in length by no
        lda word_len            ; more than the edits left: what is left
        sec                     ; of the dictionary's word,
        sbc dist_here
        sta dist_rest
        sty dist_here           ; less what is left of the unknown word
        lda sugg_len
        sec
        sbc dist_here
        sec
        sbc dist_rest
        bcs .positive           ; (made positive)
        eor #ALL_ONES
        adc #1
.positive
        cmp dist_left
        beq .try                ; just within
        bcs .too_far            ; more than the edits left
.try    stx dist_here           ; (the dictionary word's place)
        dec dist_left           ; one edit used
        ldx dist_left           ; this depth's places and best
        tya
        sta dist_y,x
        lda dist_here
        sta dist_x,x
        lda #TOO_FAR
        sta dist_best,x
        jsr .places             ; a character changed: both go on
        iny
        inx
        jsr dist_min            ; the rest
        jsr .keep_best          ; the best so far?
        bcc .finish             ; 1: nothing does better
        jsr .places             ; a character too many: the unknown word goes on
        iny
        jsr dist_min            ; the rest
        jsr .keep_best          ; the best so far?
        bcc .finish             ; 1: nothing does better
        jsr .places             ; a character missing: the dictionary's word goes on
        inx
        jsr dist_min            ; the rest
        jsr .keep_best          ; the best so far?
        bcc .finish             ; 1: nothing does better
        jsr .places             ; two neighbours swapped?
        iny
        cpy sugg_len
        bcs .finish             ; the unknown word has no second character
        inx
        cpx word_len
        bcs .finish             ; nor has the dictionary's word
        lda (unknown_ptr),y     ; the unknown word's second is the other's first?
        cmp word_buf-1,x
        bne .finish             ; no
        dey                     ; and its first the other's second?
        lda (unknown_ptr),y
        cmp word_buf,x
        bne .finish             ; no
        iny                     ; yes: both go on past the two
        iny
        inx
        jsr dist_min            ; the rest
        jsr .keep_best          ; the best so far
.finish ldx dist_left           ; this depth's best
        lda dist_best,x
        inc dist_left           ; (the edits left as they were)
        rts
; Y and X = this depth's places.
.places ldx dist_left
        lda dist_y,x
        tay
        lda dist_x,x
        tax
        rts
; The rest took A edits (or TOO_FAR): with this one, the best so far?
; Returns with carry clear if the best is 1 (nothing does better).
.keep_best
        ldx dist_left
        cmp #TOO_FAR
        beq .compare_best       ; the rest is too far
        clc                     ; this edit and the rest's
        adc #1
        cmp dist_best,x
        bcs .compare_best       ; not better
        sta dist_best,x
.compare_best
        lda dist_best,x
        cmp #MAX_DISTANCE       ; (carry clear: 1)
        rts

; Does:  Keeps the dictionary's word as a suggestion for an unknown word,
;        ranked: a swap of two neighbours first, then one other edit, then
;        two. A word keeps up to SUGGEST_MAX swaps and SUGGEST_MAX single
;        edits (so the nearest are never crowded out, whatever order they
;        come in), and double edits only while it has fewer than
;        SUGGEST_MAX suggestions in all.
; Wants: A = the edits (1 or 2); entry_ptr (unknown_ptr) = the unknown
;        word's entry; word_buf/word_len; sugg_ptr.
; Gives: The suggestion's record at sugg_ptr (moved on), the entry's
;        counts; sugg_full = 1 if the heap is full.
!zone add_suggestion
add_suggestion
.count = scratch_e              ; the word's counts (ENTRY_SUGGEST)
.sum   = scratch_f              ; how many it has in all
        cmp #1
        bne .two_edits          ; 2 edits away
        jsr is_swap             ; a swap?
        lda #RANK_SWAP
        bcc .ranked             ; yes
        lda #RANK_ONE           ; no: another single edit
        bne .ranked             ; (always taken)
.two_edits
        lda #RANK_TWO
.ranked sta sugg_rank
        ldy #ENTRY_SUGGEST
        lda (entry_ptr),y
        sta .count
        and #SWAPS_BITS         ; in all: the swaps,
        sta .sum
        lda .count              ; the single edits,
        and #ONES_BITS
        lsr
        lsr
        lsr
        clc
        adc .sum
        sta .sum
        lda .count              ; and the double edits
        rol
        rol
        rol
        and #%00000011          ; (bits 6-7 to 0-1)
        clc
        adc .sum
        sta .sum
        lda sugg_rank
        cmp #RANK_ONE
        beq .one                ; a single edit
        bcs .two                ; a double edit
        lda .count              ; a swap: fewer than SUGGEST_MAX swaps?
        and #SWAPS_BITS
        cmp #SUGGEST_MAX
        bcs .done               ; no: not kept
        lda #SWAP_ONE           ; yes: one more
        bne .room               ; (always taken)
.one    lda .count              ; fewer than SUGGEST_MAX single edits?
        and #ONES_BITS
        cmp #SUGGEST_MAX*ONES_ONE
        bcs .done               ; no: not kept
        lda #ONES_ONE           ; yes: one more
        bne .room               ; (always taken)
.two    lda .sum                ; fewer than SUGGEST_MAX in all?
        cmp #SUGGEST_MAX
        bcs .done               ; no: not kept
        lda #TWOS_ONE           ; yes: one more
.room   sta .add                ; (to be added to the counts)
        clc                     ; does it fit before HEAP_END?
        lda sugg_ptr
        adc #SUGG_TEXT
        tax
        lda sugg_ptr+1
        adc #0
        tay
        txa
        clc
        adc word_len
        tax
        tya
        adc #0
        cpx #<(HEAP_END+1)
        sbc #>(HEAP_END+1)
        bcc .fits               ; yes
        lda #1                  ; no: no more suggestions are kept
        sta sugg_full
.done   rts
.fits   lda .count              ; one more of its rank
        clc
        adc .add
        ldy #ENTRY_SUGGEST
        sta (entry_ptr),y
        lda sugg_ptr            ; the record: at sugg_ptr
        sta dst_ptr
        lda sugg_ptr+1
        sta dst_ptr+1
        ldy #SUGG_ENTRY         ; the entry,
        lda entry_ptr
        sta (dst_ptr),y
        iny
        lda entry_ptr+1
        sta (dst_ptr),y
        ldy #SUGG_RANK          ; the rank,
        lda sugg_rank
        sta (dst_ptr),y
        ldy #SUGG_LEN           ; the length,
        lda word_len
        sta (dst_ptr),y
        ldx #0
        ldy #SUGG_TEXT
        ; and the word, character by character
.copy   lda word_buf,x
        sta (dst_ptr),y
        iny
        inx
        cpx word_len
        bne .copy               ; more
        tya                     ; the next one goes after it
        clc
        adc sugg_ptr
        sta sugg_ptr
        bcc .stored             ; no carry into the high byte
        inc sugg_ptr+1
.stored rts
.add = sugg_add                 ; the count added for this rank

; Does:  Tells whether the unknown word and the dictionary's word differ
;        only by two neighbours swapped.
; Wants: unknown_ptr, sugg_len; word_buf, word_len.
; Gives: Carry clear if they do, set if not.
!zone is_swap
is_swap
        lda sugg_len
        cmp word_len
        bne .not_swap           ; different lengths
        ldy #0
        ; find where they first differ
.same   lda (unknown_ptr),y
        cmp word_buf,y
        bne .differ             ; here
        iny
        cpy sugg_len
        bne .same               ; the next
        beq .not_swap           ; (always taken: the same word, which cannot be)
.differ iny                     ; is there a character after it?
        cpy sugg_len
        bcs .not_swap           ; no
        lda (unknown_ptr),y     ; the unknown word's second is the other's first?
        cmp word_buf-1,y
        bne .not_swap           ; no
        dey                     ; and its first the other's second?
        lda (unknown_ptr),y
        cmp word_buf+1,y
        bne .not_swap           ; no
        iny                     ; past the two
        iny
        ; the rest must be the same
.rest   cpy sugg_len
        beq .swap               ; it is
        lda (unknown_ptr),y
        cmp word_buf,y
        bne .not_swap           ; it is not
        iny
        bne .rest               ; the next (always taken)
.swap   clc                     ; report: a swap
        rts
.not_swap
        sec                     ; report: not a swap
        rts

; Does:  Gathers the suggestions for the word at hand: up to SUGGEST_MAX,
;        the nearest first, without doubles (a dictionary may hold a word
;        twice).
; Wants: entry_ptr = the word's entry; the suggestions (sugg_start to
;        sugg_ptr).
; Gives: sugg_shown = their records' addresses, sugg_count = how many.
!zone find_suggestions
find_suggestions
        lda #0
        sta sugg_count
        lda #RANK_SWAP          ; the nearest first
        sta sugg_want
        ; one look through the suggestions for each rank
.next_distance
        lda sugg_start
        sta src_ptr
        lda sugg_start+1
        sta src_ptr+1
        ; look at each record
.next_record
        lda src_ptr             ; past the last?
        cmp sugg_ptr
        lda src_ptr+1
        sbc sugg_ptr+1
        bcs .distance_done      ; yes
        ldy #SUGG_ENTRY         ; this word's?
        lda (src_ptr),y
        cmp entry_ptr
        bne .skip               ; no
        iny
        lda (src_ptr),y
        cmp entry_ptr+1
        bne .skip               ; no
        ldy #SUGG_RANK          ; this rank?
        lda (src_ptr),y
        cmp sugg_want
        bne .skip               ; no
        jsr shown_already       ; a double?
        bcc .skip               ; yes
        lda sugg_count          ; no: it is shown
        asl
        tax
        lda src_ptr
        sta sugg_shown,x
        lda src_ptr+1
        sta sugg_shown+1,x
        inc sugg_count
        lda sugg_count
        cmp #SUGGEST_MAX
        beq .done               ; enough
.skip   ldy #SUGG_LEN           ; on past it
        lda (src_ptr),y
        clc
        adc #SUGG_TEXT
        adc src_ptr
        sta src_ptr
        bcc .next_record        ; no carry into the high byte
        inc src_ptr+1
        bne .next_record        ; (always taken) the next
.distance_done
        inc sugg_want
        lda sugg_want
        cmp #RANK_TWO+1
        bne .next_distance      ; the next rank
.done   rts

; Does:  Tells whether a suggestion's word is one of those gathered
;        already.
; Wants: src_ptr = its record; sugg_shown, sugg_count.
; Gives: Carry clear if it is, set if not.
!zone shown_already
shown_already
        lda #0
        sta sugg_check
        ; compare it with each one shown
.next_shown
        lda sugg_check
        cmp sugg_count
        bcs .done               ; none is the same (the carry is set)
        asl
        tax
        lda sugg_shown,x
        sta dst_ptr
        lda sugg_shown+1,x
        sta dst_ptr+1
        ldy #SUGG_LEN           ; the same length,
        lda (src_ptr),y
        cmp (dst_ptr),y
        bne .other              ; no
        clc
        adc #SUGG_TEXT
        sta sugg_end
        ldy #SUGG_TEXT
        ; and the same characters?
.same   cpy sugg_end
        beq .found              ; all the same
        lda (src_ptr),y
        cmp (dst_ptr),y
        bne .other              ; no
        iny
        bne .same               ; the next (always taken)
.found  clc                     ; report: shown already
        rts
.other  inc sugg_check
        bne .next_shown         ; the next one shown (always taken)
.done   rts

; Does:  Copies a suggestion into the typed line, with capitals as the
;        word it replaces has them: all capitals if the word has only
;        capitals, else a capital first if the word starts with one.
; Wants: A = the suggestion (0 to 3); sugg_shown; the word at hand.
; Gives: input_buf/input_len.
!zone suggestion_to_input
suggestion_to_input
        asl
        tax
        lda sugg_shown,x
        sta src_ptr
        lda sugg_shown+1,x
        sta src_ptr+1
        ldy #SUGG_LEN
        lda (src_ptr),y
        sta input_len
        ldx #0
        ldy #SUGG_TEXT
        ; copy it, character by character
.copy   lda (src_ptr),y
        sta input_buf,x
        iny
        inx
        cpx input_len
        bne .copy               ; more
        ldx word_start          ; does the word start with a capital?
        lda LINE_TEXT,x
        jsr is_capital          ; (a capital?)
        bcs .done               ; no: the suggestion stays small
        ; has it a small letter after that?
.next_char
        inx
        cpx word_end
        beq .all_capitals       ; no: all capitals
        lda LINE_TEXT,x
        cmp #PET_LETTER_A
        bcc .next_char          ; not a letter
        cmp #PET_LETTER_Z+1
        bcs .next_char          ; not a small letter
        ldx #0                  ; yes: only the first becomes a capital
        jmp capital_at          ; (returning from there)
.all_capitals
        ldx #0
        ; every letter of the suggestion becomes a capital
.capitals
        jsr capital_at          ; this one
        inx
        cpx input_len
        bne .capitals           ; the next
.done   rts

; Does:  Makes a small letter in the typed line a capital (as typed with
;        SHIFT).
; Wants: X = its place in input_buf.
; Gives: input_buf changed (nothing if it is not a small letter). X is
;        kept.
!zone capital_at
capital_at
        lda input_buf,x
        cmp #PET_LETTER_A
        bcc .done               ; not a letter
        cmp #PET_LETTER_Z+1
        bcs .done               ; not a small letter
        adc #SHIFTED_OFFSET     ; (the carry is clear)
        sta input_buf,x
.done   rts

; Does:  Tells whether a character is a capital letter (as typed with
;        SHIFT, or as some files hold them, at $61-$7a).
; Wants: A = the character.
; Gives: Carry clear if it is, set if not.
!zone is_capital
is_capital
        cmp #PET_SHIFTED_A
        bcc .other_kind         ; below the shifted capitals
        cmp #PET_SHIFTED_Z+1
        rts                     ; carry clear: a shifted capital
.other_kind
        cmp #PET_ALT_UPPER_A
        bcc .not_capital        ; below them too
        cmp #PET_ALT_UPPER_Z+1
        rts                     ; carry clear: a capital at $61-$7a
.not_capital
        sec                     ; report: not a capital
        rts

; Does:  Counts the table's unknown words and finds the lines from the
;        first to the last that hold one. After "add every word", unknown
;        words are added at once instead.
; Wants: The word table, its known marks; add_all.
; Gives: unknown_count; from_line, to_line.
!zone find_unknown
find_unknown
        lda #0
        sta unknown_count
        sta unknown_count+1
        lda #ALL_ONES           ; no line yet: from_line as high as can be,
        sta from_line
        sta from_line+1
        lda #0                  ; to_line as low
        sta to_line
        sta to_line+1
        jsr first_entry         ; from the first entry
        bcs .done               ; there is none
        ; look at each entry
.next_entry
        ldy #ENTRY_FLAGS
        lda (entry_ptr),y
        and #FLAG_KNOWN
        bne .entry_done         ; known
        lda add_all
        beq .unknown            ; an unknown word
        jsr add_entry           ; "add every word": add it now
        jmp .entry_done         ; on
.unknown
        inc unknown_count
        bne .first              ; no carry into the high byte
        inc unknown_count+1
.first  ldy #ENTRY_FIRST        ; before from_line?
        lda (entry_ptr),y
        cmp from_line
        iny
        lda (entry_ptr),y
        sbc from_line+1
        bcs .last               ; no
        lda (entry_ptr),y       ; yes: from there
        sta from_line+1
        dey
        lda (entry_ptr),y
        sta from_line
.last   ldy #ENTRY_LAST         ; after to_line?
        lda to_line
        cmp (entry_ptr),y
        iny
        lda to_line+1
        sbc (entry_ptr),y
        bcs .entry_done         ; no
        lda (entry_ptr),y       ; yes: up to there
        sta to_line+1
        dey
        lda (entry_ptr),y
        sta to_line
.entry_done
        jsr next_entry          ; the next entry
        bcc .next_entry         ; there is one
.done   rts

; Does:  Marks a table entry known and to be added, and counts it.
; Wants: entry_ptr = the entry.
; Gives: Its flags set; added one more.
!zone add_entry
add_entry
        ldy #ENTRY_FLAGS
        lda (entry_ptr),y
        ora #FLAG_KNOWN|FLAG_ADD
        sta (entry_ptr),y
        inc added
        bne .counted            ; no carry into the high byte
        inc added+1
.counted
        rts

; Does:  Adds the words marked to be added (in this round's table) to their
;        letters' files: each letter's file is opened for appending (or
;        made), and the REU's copy of it is forgotten.
; Wants: The word table; range_lo, range_hi; the dictionary's place.
; Gives: The words in the files. A fault ends the program.
!zone save_added
save_added
        lda range_lo
        sta letter_no
        ; one letter after another
.next_letter
        lda #0
        sta letter_open_out     ; its file is not open yet
        jsr first_entry         ; look at every entry
        bcs .letter_done        ; there are none
        ; look at each entry: one of this letter's to be added?
.next_entry
        ldy #ENTRY_FLAGS
        lda (entry_ptr),y
        and #FLAG_ADD
        beq .entry_done         ; not to be added
        ldy #ENTRY_TEXT         ; of this letter?
        lda (entry_ptr),y
        sec
        sbc #PET_LETTER_A
        cmp letter_no
        bne .entry_done         ; no
        lda letter_open_out
        bne .write              ; the file is open
        jsr open_letter_out     ; open it
        lda #1
        sta letter_open_out
.write  ldx #LF_DST
        jsr KERNAL_CHKOUT       ; ROM: write to the letter's file
        ldy #ENTRY_LEN
        lda (entry_ptr),y
        clc
        adc #ENTRY_TEXT
        sta .end
        ldy #ENTRY_TEXT
        ; write the word, character by character
.write_char
        lda (entry_ptr),y
        jsr KERNAL_CHROUT       ; ROM: one character
        iny
        cpy .end
        bne .write_char         ; more
        lda #PET_RETURN
        jsr KERNAL_CHROUT       ; ROM: one word to a line
        jsr KERNAL_CLRCHN       ; ROM: back to keyboard and screen
        ldy #ENTRY_FLAGS        ; it is in the file now
        lda (entry_ptr),y
        and #255-FLAG_ADD
        sta (entry_ptr),y
.entry_done
        jsr next_entry          ; the next entry
        bcc .next_entry         ; there is one
.letter_done
        lda letter_open_out
        beq .closed             ; no file was opened
        jsr close_letter_out    ; close it, and check it
.closed lda letter_no
        cmp range_hi
        beq .done               ; that was the round's last letter
        inc letter_no
        bne .next_letter        ; the next (always taken)
.done   rts
.end = scratch_e                ; where the word ends in its entry

; Does:  Opens a letter's file to add words at its end ("a,s,a"), or makes
;        it ("a,s,w") if there is none. A fault ends the program.
; Wants: letter_no; letter_exists.
; Gives: The file open as LF_DST.
!zone open_letter_out
open_letter_out
        jsr select_dict         ; in the dictionary's place
        jsr dos_text_clear      ; open the letter's file:
        jsr dos_text_add_prefix ; the place,
        jsr add_letter_name     ; the letter,
        ldx letter_no
        lda letter_exists,x
        beq .make               ; no file yet: make one
        ldx #<s_seq_append
        ldy #>s_seq_append
        bne .mode               ; (always taken) ",s,a"
.make   ldx #<s_seq_write
        ldy #>s_seq_write
.mode   jsr dos_text_add_string ; ",s,a" or ",s,w"
        lda #LF_DST
        jsr open_file           ; open it
        bcc .done               ; open
        jmp quit                ; not possible (the message is printed)
.done   rts

; Does:  Closes the letter's file after adding to it, and checks that the
;        drive took it all; the letter has a file now, and the REU's copy
;        of it is out of date. A fault ends the program.
; Wants: letter_no.
; Gives: letter_exists set; the REU's copy forgotten.
!zone close_letter_out
close_letter_out
        lda #LF_DST
        jsr KERNAL_CLOSE        ; ROM: close it
        jsr select_dict         ; (the dictionary's drive)
        jsr check_write_ok      ; all of it written?
        bcc .written            ; yes
        jmp quit                ; no: leave (the message is printed)
.written
        ldx letter_no
        lda #1
        sta letter_exists,x
        jmp forget_letter       ; the REU's copy is out of date (returning from there)

;---------------------------------------------------------------- stepping through
; Does:  Goes through the lines that hold unknown words, stopping at each
;        (see step_line).
; Wants: from_line, to_line (see find_unknown).
; Gives: As pass_lines: carry set if the user quit.
!zone pass_step
pass_step
        lda #PASS_STEP
        sta pass_mode
        jsr pass_lines          ; from from_line to to_line
        lda #PASS_COLLECT
        sta pass_mode
        rts

; Does:  Goes through every line and collects the round's words, showing
;        "reading notes: line 128" as it goes.
; Wants: The round's letters; an empty word table.
; Gives: Carry set if the table overflowed and the round was made
;        smaller, else clear.
!zone pass_collect
pass_collect
        jsr show_reading        ; "reading notes:"
        lda #0                  ; every line
        sta from_line
        sta from_line+1
        lda #ALL_ONES
        sta to_line
        sta to_line+1
        lda #PASS_COLLECT
        sta pass_mode
        lda #0
        sta overflowed
        jsr pass_lines          ; read them
        lda overflowed
        bne .again              ; the round was made smaller
        clc                     ; words that did not fit are counted
        lda unchecked_total
        adc unchecked
        sta unchecked_total
        lda unchecked_total+1
        adc unchecked+1
        sta unchecked_total+1
        clc                     ; report: collected
        rts
.again  sec                     ; report: read the lines again
        rts

; Does:  Stops at each unknown word of the line at hand, shows it in its
;        place with suggestions, and does what the user says (add, change,
;        change everywhere, skip, add all, quit).
; Wants: The line (LINE_TEXT, line_len); the word table and the
;        suggestions.
; Gives: The line changed and written if the user changed a word; carry
;        set if the user quits (RUN/STOP counts as q).
!zone step_line
step_line
        lda #0
        sta scan_pos
        jsr KERNAL_STOP         ; ROM: is RUN/STOP down?
        bne .next_word          ; no
        jmp .quit               ; yes: as if q was pressed
        ; one word after another
.next_word
        jsr next_word           ; the next word
        bcc .word               ; there is one
        clc                     ; report: done with the line
        rts
.word   jsr table_find          ; its entry
        bcs .next_word          ; none (a word that did not fit): not checked
        ldy #ENTRY_FLAGS
        lda (entry_ptr),y
        and #FLAG_KNOWN|FLAG_IGNORE
        bne .next_word          ; known, or skipped everywhere
        lda (entry_ptr),y
        and #FLAG_CHANGE
        beq .ask                ; not to be changed everywhere: ask
        jsr change_everywhere   ; change it as it was changed before
        bcc .next_word          ; done
        ; show the word and wait for a key
.ask    jsr show_stop           ; the line, the word, the keys
        ; take keys until one of them does something
.key    jsr wait_key            ; the next key
        cmp #PET_RETURN
        beq .skip               ; RETURN: skip it here
        cmp #PET_SPACE
        beq .skip               ; space: the same
        cmp #PET_LETTER_S
        beq .skip_all           ; s: skip it everywhere
        cmp #PET_LETTER_A
        beq .add                ; a: add it to the dictionary
        cmp #PET_SHIFTED_A
        beq .add_all            ; A: add every unknown word
        cmp #PET_LETTER_C
        beq .change             ; c: change it here
        cmp #PET_LETTER_R
        beq .change_all         ; r: change it everywhere
        cmp #PET_LETTER_Q
        beq .quit               ; q: stop checking
        cmp #KEY_BACK_ARROW
        beq .quit               ; the back-arrow: the same
        cmp #KEY_RUN_STOP
        bne .numbers            ; not RUN/STOP: perhaps a suggestion's number
.quit   lda #1                  ; (q, the back-arrow and RUN/STOP)
        sta quit_requested
        sec                     ; report: stop
        rts
.numbers
        pha
        sec                     ; 1 to 4: a suggestion here?
        sbc #PET_ONE
        cmp sugg_count
        bcc .suggestion         ; yes
        pla
        sec                     ; SHIFT+1 to 4: a suggestion everywhere?
        sbc #PET_EXCLAMATION
        cmp sugg_count
        bcc .suggestion_all     ; yes
        bcs .key                ; (always taken) another key: wait again
.suggestion
        tax                     ; (drop the key)
        pla
        txa
        jsr suggestion_to_input ; the suggestion is the replacement
        jsr change_word         ; change it in the line, and write the line
        bcs .ask_again          ; it does not fit
        jmp .moved_on           ; on
.suggestion_all
        jsr suggestion_to_input ; the suggestion is the replacement
        jsr change_word         ; change it in the line, and write the line
        bcs .ask_again          ; it does not fit
        jsr keep_replacement    ; and change it everywhere from now on
        jmp .moved_on           ; on
.skip   inc skipped             ; (skipping it everywhere ends here too)
        bne .moved_on           ; no carry into the high byte
        inc skipped+1
        jmp .moved_on           ; on
.skip_all
        ldy #ENTRY_FLAGS        ; skipped everywhere from now on
        lda (entry_ptr),y
        ora #FLAG_IGNORE
        sta (entry_ptr),y
        jmp .skip               ; and skipped here
.add    jsr add_entry           ; known, and to be added
        jmp .moved_on           ; on
.add_all
        jsr ask_add_all         ; sure?
        bcc .ask_again          ; no: wait for another key
        lda #1                  ; every unknown word is added from now on
        sta add_all
        jsr find_unknown        ; (those in the table at once)
        jmp .moved_on           ; on
.change jsr ask_replacement     ; change it to what?
        bcs .ask_again          ; cancelled
        jsr change_word         ; change it in the line, and write the line
        bcs .ask_again          ; it does not fit
        jmp .moved_on           ; on
.change_all
        jsr ask_replacement     ; change it to what?
        bcs .ask_again          ; cancelled
        jsr change_word         ; change it in the line, and write the line
        bcs .ask_again          ; it does not fit
        jsr keep_replacement    ; and change it everywhere from now on
        jmp .moved_on           ; on
.ask_again
        jmp .key                ; wait for another key (too far for a branch)
.moved_on
        jsr show_looking        ; "looking..."
        jmp .next_word          ; the next word

; Does:  Waits for a key (the cursor stays hidden).
; Wants: Nothing.
; Gives: A = the key.
!zone wait_key
wait_key
        ; poll the keyboard until a key arrives
.wait   jsr KERNAL_GETIN        ; ROM: take a key from the keyboard buffer
        cmp #0
        beq .wait               ; no key yet
        rts

; Does:  Asks "add every unknown word from here on (y/n)?".
; Wants: Nothing.
; Gives: Carry set for yes, clear for no.
ask_add_all
        jsr ask_row             ; on the question row
        ldx #<m_add_all
        ldy #>m_add_all
        jsr print               ; the question
        jmp ask_yes_no          ; the answer (returning from there)

; Does:  Asks what to change the word to, offering the word as it stands.
; Wants: word_start, word_end in LINE_TEXT.
; Gives: Carry clear and the answer in input_buf/input_len; carry set if
;        cancelled.
!zone ask_replacement
ask_replacement
        jsr ask_row             ; on the question row
        ldx #<m_change_to
        ldy #>m_change_to
        jsr print               ; "change to: "
        ldx word_start          ; offer the word as it is in the text
        ldy #0
        ; copy it character by character
.copy   lda LINE_TEXT,x
        sta input_buf,y
        inx
        iny
        cpx word_end
        bne .copy               ; more
        sty input_len
        ldx #REPLACE_MAX
        jmp read_line_edit      ; let the user change it (returning from there)

; Does:  Clears the rows from the question row down and puts the cursor
;        there.
; Wants: Nothing.
; Gives: The rows clear; the cursor on ASK_ROW.
ask_row lda #ASK_ROW
        ldx #LAST_ROW
        jsr clear_rows          ; clear them
        ldx #ASK_ROW
        ldy #0
        jmp cursor_to           ; the cursor there (returning from there)

; Does:  Changes the word in the line to the text typed, and writes the
;        line to the cache.
; Wants: word_start, word_end in LINE_TEXT; input_buf/input_len.
; Gives: Carry clear and the line written, scan_pos past the new text;
;        carry set, after a message, if the line would be longer than a
;        line can be.
!zone change_word
change_word
.old_len = scratch_e            ; the word's length
.new_len = scratch_f            ; the line's new length
        lda word_end
        sec
        sbc word_start
        sta .old_len
        lda line_len            ; the new length: line - word + replacement
        sec
        sbc .old_len
        clc
        adc input_len
        bcs .too_long           ; past 255
        cmp #LINE_MAX+1
        bcs .too_long           ; past 240
        sta .new_len
        lda input_len
        cmp .old_len
        beq .copy_in            ; the same length: nothing moves
        bcc .move_left          ; shorter: the rest moves left
        ; longer: the rest moves right, from its end
        ldx line_len
        ldy .new_len
        ; move one byte after another, the last first
.move_right
        cpx word_end
        beq .copy_in            ; all moved
        dex
        dey
        lda LINE_TEXT,x
        sta LINE_TEXT,y
        jmp .move_right         ; the byte before
.move_left
        ldx word_end
        lda word_start
        clc
        adc input_len
        tay
        ; move one byte after another, the first first
.next_left
        cpx line_len
        beq .copy_in            ; all moved
        lda LINE_TEXT,x
        sta LINE_TEXT,y
        inx
        iny
        bne .next_left          ; the next (always taken)
.copy_in
        ldx #0
        ldy word_start
        ; copy the replacement in, character by character
.copy   cpx input_len
        beq .copied             ; all of it
        lda input_buf,x
        sta LINE_TEXT,y
        inx
        iny
        bne .copy               ; the next (always taken)
.copied sty scan_pos            ; the search goes on after it
        sty word_end
        lda .new_len
        sta line_len
        jsr write_line          ; write the line to the cache
        inc changed
        bne .done               ; no carry into the high byte
        inc changed+1
.done   clc                     ; report: changed
        rts
.too_long
        jsr ask_row             ; on the question row
        ldx #<m_too_long
        ldy #>m_too_long
        jsr print               ; "the line would be too long"
        sec                     ; report: not changed
        rts

; Does:  Keeps the replacement just made for the word's entry, so that it
;        is changed everywhere from now on. If there is no room left for
;        it, it is changed here only (and a message says so).
; Wants: input_buf/input_len; entry_ptr; replace_ptr.
; Gives: The entry's replacement set; replace_ptr moved on.
!zone keep_replacement
keep_replacement
.end = scratch_word             ; where it would end
        sec                     ; 1 + its length from replace_ptr on
        lda replace_ptr
        adc input_len
        sta .end
        lda replace_ptr+1
        adc #0
        sta .end+1
        lda #<REPLACE_END       ; does it end by REPLACE_END?
        cmp .end
        lda #>REPLACE_END
        sbc .end+1
        bcs .fits               ; yes
        jsr ask_row             ; no: on the question row
        ldx #<m_no_room
        ldy #>m_no_room
        jmp print               ; "changed here only" (returning from there)
.fits   ldy #ENTRY_REPLACE      ; the entry points at it
        lda replace_ptr
        sta (entry_ptr),y
        sta dst_ptr
        iny
        lda replace_ptr+1
        sta (entry_ptr),y
        sta dst_ptr+1
        ldy #ENTRY_FLAGS        ; and is changed everywhere
        lda (entry_ptr),y
        ora #FLAG_CHANGE
        sta (entry_ptr),y
        ldy #0
        lda input_len           ; its length,
        sta (dst_ptr),y
        ldx #0
        ; then its text, character by character
.copy   cpx input_len
        beq .copied             ; all of it
        lda input_buf,x
        iny
        sta (dst_ptr),y
        inx
        bne .copy               ; the next (always taken)
.copied lda .end                ; the next one goes after it
        sta replace_ptr
        lda .end+1
        sta replace_ptr+1
        rts

; Does:  Changes the word at hand the same way as before, without asking
;        (it was changed everywhere).
; Wants: entry_ptr = its entry (with its replacement).
; Gives: As change_word; carry set if it does not fit (then the user is
;        asked about it as about any unknown word).
!zone change_everywhere
change_everywhere
        ldy #ENTRY_REPLACE      ; its replacement
        lda (entry_ptr),y
        sta src_ptr
        iny
        lda (entry_ptr),y
        sta src_ptr+1
        ldy #0
        lda (src_ptr),y         ; its length,
        sta input_len
        tax
        beq .copied             ; (none: the word goes)
        ; its text, character by character
.copy   iny
        lda (src_ptr),y
        sta input_buf-1,y
        dex
        bne .copy               ; more
.copied jmp change_word         ; change it (returning from there)

;---------------------------------------------------------------- writing a line
; Does:  Writes the line at hand to its records: as many as it needs now.
;        More come from the high-water mark; records no longer needed go
;        onto the free stack; the index entry is rewritten if the line
;        comes to need more than one record (or no longer does).
; Wants: LINE_TEXT, line_len, the line's flags, line_chain, line_pieces,
;        line_multi, index_rec/index_pos.
; Gives: The records and the header written (marked unclean first).
!zone write_line
write_line
.needed = scratch_e             ; records the line needs now
        jsr mark_unclean        ; the cache is being changed
        lda line_len            ; how many records: length / PIECE_TEXT,
        ldx #0                  ; rounded up, and at least 1
        ; count the records, taking PIECE_TEXT away for each
.count  inx
        sec
        sbc #PIECE_TEXT
        beq .counted            ; it fills the last record exactly
        bcs .count              ; more text: another record
.counted
        stx .needed
        lda #0
        sta header_due
        ; take records until there are enough
.take   lda line_pieces
        cmp .needed
        bcs .enough             ; enough
        jsr new_record          ; a record from the high-water mark
        lda line_pieces
        asl
        tax
        lda rec_no
        sta line_chain,x
        lda rec_no+1
        sta line_chain+1,x
        inc line_pieces
        lda #1                  ; the header must say so before it is used
        sta header_due
        bne .take               ; the next (always taken)
.enough lda header_due
        beq .write              ; no new records
        jsr write_header        ; the new high-water mark first
.write  lda #0
        sta piece_no
        sta text_pos
        ; build and write one record after another
.next_piece
        lda line_len            ; its text: what is left, at most PIECE_TEXT
        sec
        sbc text_pos
        cmp #PIECE_TEXT+1
        bcc .length_set         ; the rest fits
        lda #PIECE_TEXT         ; it does not: PIECE_TEXT of it
.length_set
        sta piece_len
        sta rec_buf+PIECE_FLAGS
        ldx piece_no
        beq .first_piece        ; the line's first record
        ora #PIECE_CONTINUED    ; a later one: it continues the line
        sta rec_buf+PIECE_FLAGS
        jmp .links              ; on to the links
.first_piece
        ora line_no_return      ; does a RETURN follow the line?
        sta rec_buf+PIECE_FLAGS
.links  lda #0                  ; the records before and after it (0: none)
        sta rec_buf+PIECE_PREV
        sta rec_buf+PIECE_PREV+1
        sta rec_buf+PIECE_NEXT
        sta rec_buf+PIECE_NEXT+1
        lda piece_no
        beq .no_prev            ; the first has none before it
        asl
        tax
        lda line_chain-2,x
        sta rec_buf+PIECE_PREV
        lda line_chain-1,x
        sta rec_buf+PIECE_PREV+1
.no_prev
        ldx piece_no
        inx
        cpx .needed
        beq .no_next            ; the last has none after it
        txa
        asl
        tax
        lda line_chain,x
        sta rec_buf+PIECE_NEXT
        lda line_chain+1,x
        sta rec_buf+PIECE_NEXT+1
.no_next
        ldx #0
        ldy text_pos
        ; copy its text, byte by byte
.copy   cpx piece_len
        beq .copied             ; all of it
        lda LINE_TEXT,y
        sta rec_buf+PIECE_DATA,x
        inx
        iny
        bne .copy               ; the next (always taken)
.copied lda piece_no            ; its record
        asl
        tax
        lda line_chain,x
        sta rec_no
        lda line_chain+1,x
        sta rec_no+1
        lda piece_len           ; its size: the flags, links and text
        clc
        adc #PIECE_DATA
        sta write_len
        jsr rec_write           ; write it
        lda text_pos            ; on to the next record's text
        clc
        adc #PIECE_TEXT
        sta text_pos
        inc piece_no
        lda piece_no
        cmp .needed
        beq .all_written        ; that was the last
        jmp .next_piece         ; more records to write
.all_written
        lda #0                  ; does the index entry need changing?
        ldx .needed
        dex
        beq .one                ; one record: not LINE_MULTI
        lda #LINE_MULTI
.one    cmp line_multi
        beq .give_back          ; no
        sta line_multi
        jsr rewrite_index_entry ; yes: rewrite it
        ; give back the records the line no longer needs, from its last
.give_back
        lda line_pieces
        cmp .needed
        beq .done               ; none left over
        dec line_pieces
        lda line_pieces
        asl
        tax
        lda line_chain,x
        sta rec_no
        lda line_chain+1,x
        sta rec_no+1
        lda #0
        sta line_chain,x
        sta line_chain+1,x
        jsr free_push           ; onto the free stack
        lda #1
        sta header_due
        bne .give_back          ; the next (always taken)
.done   lda header_due
        beq .finished           ; the header is up to date
        jmp write_header        ; write it (returning from there)
.finished
        rts

; Does:  Rewrites the line's index entry with line_multi, and writes the
;        index record.
; Wants: index_rec, index_pos, index_rec_no; line_multi.
; Gives: The record written.
!zone rewrite_index_entry
rewrite_index_entry
        lda index_pos           ; the entry's high byte
        asl
        tax
        lda index_rec+PIECE_DATA+1,x
        and #RECORD_NUMBER_BITS
        ora line_multi
        sta index_rec+PIECE_DATA+1,x
        ldx #RECORD_LEN-1
        ; copy the record to the record buffer, byte by byte
.copy   lda index_rec,x
        sta rec_buf,x
        dex
        bpl .copy               ; until all of it is copied
        lda index_rec_no
        sta rec_no
        lda index_rec_no+1
        sta rec_no+1
        lda #RECORD_LEN
        sta write_len
        jmp rec_write           ; write it (returning from there)

; Does:  Takes a new record from the high-water mark. If there are no
;        record numbers left, the program ends with a message.
; Wants: high_water.
; Gives: rec_no = the record; high_water one more.
!zone new_record
new_record
        lda high_water+1
        cmp #REC_NUMBER_LIMIT
        bcs .full               ; no record numbers left
        lda high_water
        sta rec_no
        lda high_water+1
        sta rec_no+1
        inc high_water
        bne .done               ; no carry into the high byte
        inc high_water+1
.done   rts
.full   ldx #<m_cache_full
        ldy #>m_cache_full
        jsr print               ; "the cache is full"
        jmp quit                ; and leave

; Does:  Puts a record onto the free stack, so that vi64 uses it again (it
;        is dropped if the stack is full or cannot be followed). The
;        stack's records are full but for the last; a new last record comes
;        from the high-water mark.
; Wants: rec_no = the record; the free stack's chain (loaded the first
;        time).
; Gives: free_count one more (the caller writes the header).
!zone free_push
free_push
        lda rec_no              ; (kept while the chain is followed)
        sta freed_rec
        lda rec_no+1
        sta freed_rec+1
        lda free_loaded
        bne .loaded             ; the chain is known
        jsr load_free_chain     ; follow it
.loaded lda free_broken
        bne .drop               ; it cannot be followed: drop the record
        lda free_count          ; is the stack full?
        cmp #<FREE_MAX
        lda free_count+1
        sbc #>FREE_MAX
        bcc .room               ; no
.drop   rts                     ; yes: drop the record (it is not used again)
.room   lda free_last
        ora free_last+1
        beq .new_last           ; no records yet: a first one
        lda free_last_count
        cmp #RECORD_ENTRIES
        bcs .new_last           ; the last is full: a new one
        lda free_last           ; room in the last: read it
        sta rec_no
        lda free_last+1
        sta rec_no+1
        jsr rec_read            ; read it
        lda free_last_count     ; the entry goes after the others
        asl
        tax
        lda freed_rec
        sta rec_buf+PIECE_DATA,x
        lda freed_rec+1
        sta rec_buf+PIECE_DATA+1,x
        inc free_last_count
        lda free_last_count
        ora #PIECE_TABLE
        sta rec_buf+PIECE_FLAGS
        lda free_last_count     ; its size: up to the last entry
        asl
        adc #PIECE_DATA
        sta write_len
        jsr rec_write           ; write it
        jmp .counted            ; one more on the stack
.new_last
        lda free_chain_len
        cmp #FREE_RECS
        bcs .drop_new           ; the chain is as long as it can be
        lda high_water+1
        cmp #REC_NUMBER_LIMIT
        bcc .take_record        ; record numbers are left
.drop_new
        rts                     ; none: drop the record (it is not used again)
.take_record
        jsr new_record          ; a record for the new last
        lda #PIECE_TABLE+1      ; holding one entry,
        sta rec_buf+PIECE_FLAGS
        lda free_last           ; after the old last,
        sta rec_buf+PIECE_PREV
        lda free_last+1
        sta rec_buf+PIECE_PREV+1
        lda #0                  ; the chain's end,
        sta rec_buf+PIECE_NEXT
        sta rec_buf+PIECE_NEXT+1
        lda freed_rec           ; the record given back
        sta rec_buf+PIECE_DATA
        lda freed_rec+1
        sta rec_buf+PIECE_DATA+1
        lda #PIECE_DATA+ENTRY_SIZE
        sta write_len
        lda rec_no              ; (the new last record)
        sta new_last
        lda rec_no+1
        sta new_last+1
        jsr rec_write           ; write it
        lda free_last
        ora free_last+1
        bne .link               ; there is an old last: link it
        lda new_last            ; none: the chain starts with it
        sta free_first
        lda new_last+1
        sta free_first+1
        jmp .linked             ; on
.link   lda free_last           ; the old last now has one after it
        sta rec_no
        lda free_last+1
        sta rec_no+1
        jsr rec_read            ; read it
        lda new_last
        sta rec_buf+PIECE_NEXT
        lda new_last+1
        sta rec_buf+PIECE_NEXT+1
        lda #PIECE_DATA+RECORD_ENTRIES*ENTRY_SIZE ; (it is full)
        sta write_len
        jsr rec_write           ; write it
.linked lda new_last            ; the new last
        sta free_last
        lda new_last+1
        sta free_last+1
        lda #1
        sta free_last_count
        inc free_chain_len
.counted
        inc free_count          ; one more on the stack
        bne .done               ; no carry into the high byte
        inc free_count+1
.done   rts

; Does:  Follows the free stack's chain from its first record: its length,
;        its last record and how many entries that holds.
; Wants: free_first, free_count.
; Gives: free_loaded = 1; free_chain_len, free_last, free_last_count;
;        free_broken = 1 if it is not as vi64 leaves it (records are then
;        not given back).
!zone load_free_chain
load_free_chain
.total = scratch_word           ; the entries counted
        lda #1
        sta free_loaded
        lda #0
        sta free_chain_len
        sta free_last
        sta free_last+1
        sta free_last_count
        sta .total
        sta .total+1
        lda free_first
        sta rec_no
        lda free_first+1
        sta rec_no+1
        ; one record of the chain after another
.next_record
        lda rec_no
        ora rec_no+1
        beq .ended              ; the chain ends
        lda free_chain_len
        cmp #FREE_RECS
        bcs .broken             ; too long
        lda rec_no+1            ; a record that can be in the chain?
        bne .above_pool         ; 256 or more: above the header
        lda rec_no
        cmp #REC_POOL_FIRST
        bcc .broken             ; the header or record 0
.above_pool
        lda rec_no
        cmp high_water
        lda rec_no+1
        sbc high_water+1
        bcs .broken             ; never written
        jsr rec_read            ; read it
        lda rec_buf+PIECE_FLAGS ; it must hold entries
        and #255-PIECE_LENGTH_BITS
        cmp #PIECE_TABLE
        bne .broken             ; it does not
        lda rec_buf+PIECE_FLAGS
        and #PIECE_LENGTH_BITS
        cmp #RECORD_ENTRIES+1
        bcs .broken             ; more than a record holds
        sta free_last_count
        clc
        adc .total
        sta .total
        bcc .noted              ; no carry into the high byte
        inc .total+1
.noted  lda rec_no              ; it is the last so far
        sta free_last
        lda rec_no+1
        sta free_last+1
        inc free_chain_len
        lda rec_buf+PIECE_NEXT  ; on to the next
        sta rec_no
        lda rec_buf+PIECE_NEXT+1
        sta rec_no+1
        jmp .next_record        ; read it
.ended  lda .total              ; it must hold free_count entries
        cmp free_count
        bne .broken             ; it does not
        lda .total+1
        cmp free_count+1
        bne .broken             ; it does not
        rts
.broken lda #1
        sta free_broken
        rts

;---------------------------------------------------------------- the screen
; Does:  Shows "reading notes: line" for the collecting pass, and notes
;        where the line numbers go.
; Wants: file_name.
; Gives: progress_row, progress_column.
!zone show_reading
show_reading
        jsr newline             ; a line of its own
        ldx #<m_reading
        ldy #>m_reading
        jsr print               ; "reading "
        jsr print_file_name     ; the file's name
        ldx #<m_line
        ldy #>m_line
        jsr print               ; ": line "
        sec
        jsr KERNAL_PLOT         ; ROM: where is the cursor? (the numbers go there)
        stx progress_row
        sty progress_column
        rts

; Does:  Shows the line number where show_reading left room for it.
; Wants: line_no; progress_row, progress_column.
; Gives: The number on the screen.
show_progress
        ldx progress_row
        ldy progress_column
        jsr cursor_to           ; there
        jsr line_number         ; the number
        lda #0
        jmp print_number        ; print it (returning from there)

; Does:  Works out the line number to show (lines are counted from 1 on
;        the screen).
; Wants: line_no.
; Gives: number = line_no + 1 (3 bytes).
!zone line_number
line_number
        clc
        lda line_no
        adc #1
        sta number
        lda line_no+1
        adc #0
        sta number+1
        lda #0
        sta number+2
        rts

; Does:  Shows "close words s" while a letter is read for suggestions.
; Wants: letter_no.
; Gives: The text on the screen.
show_suggesting
        jsr newline             ; a line of its own
        ldx #<m_close_words
        ldy #>m_close_words
        jsr print               ; "close words "
        lda letter_no
        clc
        adc #PET_LETTER_A
        jmp KERNAL_CHROUT       ; ROM: the letter (and return from there)

; Does:  Shows "checking s" while the dictionary's letter is read.
; Wants: letter_no.
; Gives: The text on the screen.
show_checking
        jsr newline             ; a line of its own
        ldx #<m_checking
        ldy #>m_checking
        jsr print               ; "checking "
        lda letter_no
        clc
        adc #PET_LETTER_A
        jmp KERNAL_CHROUT       ; ROM: the letter (and return from there)

; Does:  Shows the line at hand with the unknown word reversed, the word,
;        its line number and the keys, on a clear screen.
; Wants: The line (LINE_TEXT, line_len); word_start, word_end; line_no;
;        file_name.
; Gives: The screen drawn.
!zone show_stop
show_stop
        lda #PET_CLEAR
        jsr KERNAL_CHROUT       ; ROM: clear the screen
        ldx #<m_spell_head
        ldy #>m_spell_head
        jsr print               ; "spell "
        jsr print_file_name     ; the file's name
        ldx #<m_line_of
        ldy #>m_line_of
        jsr print               ; "  line "
        jsr line_number         ; its number
        lda #0
        jsr print_number        ; printed
        ldx #<m_of
        ldy #>m_of
        jsr print               ; " of "
        lda cache_lines
        sta number
        lda cache_lines+1
        sta number+1
        lda #0
        sta number+2
        jsr print_number        ; how many lines
        lda #TEXT_ROW           ; the line, wrapped over rows 2-7
        jsr screen_row          ; where row 2 starts
        lda #<LINE_TEXT
        sta src_ptr
        lda #>LINE_TEXT
        sta src_ptr+1
        lda #0
        sta reverse_on
        ldx line_len
        jsr show_bytes          ; shown
        clc                     ; the word in it, reversed
        lda screen_ptr
        adc word_start
        sta screen_ptr
        bcc .no_carry           ; no carry into the high byte
        inc screen_ptr+1
.no_carry
        lda word_start          ; (LINE_TEXT starts a page: its low byte is 0)
        sta src_ptr
        lda word_end
        sec
        sbc word_start
        tax
        lda #SCREEN_REVERSE
        sta reverse_on
        jsr show_bytes          ; shown reversed
        ldx #WORD_ROW
        ldy #0
        jsr cursor_to           ; the word on its own row
        ldx #<m_unknown
        ldy #>m_unknown
        jsr print               ; "unknown: "
        lda #WORD_ROW
        jsr screen_row          ; where its row starts
        lda screen_ptr
        clc
        adc #UNKNOWN_COLUMN
        sta screen_ptr
        bcc .column_set         ; no carry into the high byte
        inc screen_ptr+1
.column_set
        ldx word_end            ; (the word as it is in the text)
        txa
        sec
        sbc word_start
        tax
        lda #0
        sta reverse_on
        jsr show_bytes          ; the word
        jsr show_suggestions    ; the close words below it
        ldx #KEYS_ROW
        ldy #0
        jsr cursor_to           ; the keys below
        ldx #<m_keys
        ldy #>m_keys
        jmp print               ; (returning from there)

; Does:  Shows the suggestions for the word at hand on rows 10-13,
;        numbered 1 to 4 (or, if there are none, says so; nothing if none
;        were kept because the heap was full).
; Wants: entry_ptr; the suggestions.
; Gives: sugg_shown, sugg_count (see find_suggestions).
!zone show_suggestions
show_suggestions
        jsr find_suggestions    ; which?
        lda sugg_count
        bne .list               ; some
        lda sugg_full
        bne .done               ; none kept (the heap was full): say nothing
        ldx #SUGGEST_ROW
        ldy #0
        jsr cursor_to           ; on the first row
        ldx #<m_no_close
        ldy #>m_no_close
        jmp print               ; "no close words" (returning from there)
.list   lda #0
        sta sugg_check
        ; one suggestion to a row
.next   lda sugg_check
        cmp sugg_count
        beq .done               ; all shown
        clc
        adc #SUGGEST_ROW
        tax
        ldy #0
        jsr cursor_to           ; its row
        lda sugg_check
        clc
        adc #PET_ONE
        jsr KERNAL_CHROUT       ; ROM: its number
        jsr space               ; a blank
        lda sugg_check          ; the word
        asl
        tax
        lda sugg_shown,x
        sta src_ptr
        lda sugg_shown+1,x
        sta src_ptr+1
        ldy #SUGG_LEN
        lda (src_ptr),y
        clc
        adc #SUGG_TEXT
        sta sugg_end
        ldy #SUGG_TEXT
        ; print it character by character (letters and apostrophes)
.char   cpy sugg_end
        beq .shown              ; all of it
        lda (src_ptr),y
        jsr KERNAL_CHROUT       ; ROM: one character
        iny
        bne .char               ; the next (always taken)
.shown  inc sugg_check
        bne .next               ; the next suggestion (always taken)
.done   rts

; Does:  Shows "looking..." on the question row while the next word is
;        looked for.
; Wants: Nothing.
; Gives: The text on the screen.
show_looking
        jsr ask_row             ; the question row, cleared
        ldx #<m_looking
        ldy #>m_looking
        jmp print               ; (returning from there)

; Does:  Shows what was done: lines, unknown words, changes, words added.
; Wants: cache_lines and the counters.
; Gives: The summary on a clear screen.
!zone show_summary
show_summary
        lda #PET_CLEAR
        jsr KERNAL_CHROUT       ; ROM: clear the screen
        jsr print_file_name     ; "notes: 340 lines"
        ldx #<m_colon
        ldy #>m_colon
        jsr print               ; ": "
        lda cache_lines
        sta number
        lda cache_lines+1
        sta number+1
        lda #0
        sta number+2
        jsr print_number        ; the lines
        ldx #<m_lines_line
        ldy #>m_lines_line
        jsr print               ; " lines"
        ldx #<changed           ; "3 changed, 5 added, 2 skipped"
        ldy #>changed
        jsr print_count         ; words changed
        ldx #<m_changed
        ldy #>m_changed
        jsr print               ; " changed, "
        ldx #<added
        ldy #>added
        jsr print_count         ; words added
        ldx #<m_added
        ldy #>m_added
        jsr print               ; " added, "
        ldx #<skipped
        ldy #>skipped
        jsr print_count         ; words skipped
        ldx #<m_skipped
        ldy #>m_skipped
        jsr print               ; " skipped"
        lda unchecked_total
        ora unchecked_total+1
        beq .all_checked        ; every word was checked
        ldx #<unchecked_total
        ldy #>unchecked_total
        jsr print_count         ; "12 words not checked: too many"
        ldx #<m_unchecked
        ldy #>m_unchecked
        jsr print               ; "... not checked"
.all_checked
        lda changed
        ora changed+1
        beq .done               ; nothing changed
        ldx #<m_saved_how
        ldy #>m_saved_how
        jsr print               ; how to keep the changes
.done   rts

; Does:  Prints a 2-byte counter in decimal.
; Wants: X/Y = the counter's address (low/high).
; Gives: It on the screen; number used up.
!zone print_count
print_count
        stx string_ptr
        sty string_ptr+1
        ldy #0
        lda (string_ptr),y
        sta number
        iny
        lda (string_ptr),y
        sta number+1
        lda #0
        sta number+2
        jmp print_number        ; print it (returning from there)

;---------------------------------------------------------------- texts
m_title     !pet "spell: check the words of a file in its", PET_RETURN
            !pet "vi64 cache against the dictionary.", PET_RETURN
            !pet "@cmd: disk command. @$: directory.", PET_RETURN, 0
m_ask       !pet "file to check: ", 0
m_no_cache  !pet " has no vi64 cache:", PET_RETURN
            !pet "open it in vi64 first.", PET_RETURN, 0
m_foreign   !pet ": this is not its vi64 cache.", PET_RETURN, 0
m_other_layout
            !pet ": its cache is from another", PET_RETURN
            !pet "version of vi64.", PET_RETURN, 0
m_unclean   !pet ": vi64 did not close its cache", PET_RETURN
            !pet "cleanly: open it in vi64 and :q.", PET_RETURN, 0
m_damaged   !pet PET_RETURN, "the cache is damaged: open the file in", PET_RETURN
            !pet "vi64 (:e! there builds it again).", PET_RETURN, 0
m_write_failed
            !pet "the cache could not be written.", PET_RETURN, 0
m_cache_full
            !pet PET_RETURN, "the cache is full.", PET_RETURN, 0
m_reading   !pet "reading ", 0
m_line      !pet ": line ", 0
m_checking  !pet "checking ", 0
m_spell_head
            !pet "spell ", 0
m_line_of   !pet "  line ", 0
m_of        !pet " of ", 0
m_unknown   !pet "unknown: ", 0
m_keys      !pet "return skip        s skip everywhere", PET_RETURN
            !pet "a add to dict      ", PET_SHIFTED_A, " add every word", PET_RETURN
            !pet "c change           r change everywhere", PET_RETURN
            !pet "1-4 use it (shift: everywhere)  q quit", 0
m_no_close  !pet "no close words in the dictionary.", 0
m_close_words
            !pet "close words ", 0
m_add_all   !pet "add every unknown word (y/n)? ", 0
m_change_to !pet "change to: ", 0
m_too_long  !pet "the line would be too long.", 0
m_no_room   !pet "no room to remember it: changed here.", 0
m_looking   !pet "looking...", 0
m_colon     !pet ": ", 0
m_lines_line !pet " lines", PET_RETURN, 0
m_changed   !pet " changed, ", 0
m_added     !pet " added, ", 0
m_skipped   !pet " skipped", PET_RETURN, 0
m_unchecked !pet " words not checked:", PET_RETURN
            !pet "too many different ones.", PET_RETURN, 0
m_saved_how !pet "the changes are in vi64's cache:", PET_RETURN
            !pet "open the file in vi64; :w saves them.", PET_RETURN, 0

;---------------------------------------------------------------- variables
; SPELL's own variables follow the dictionary routines' (dict_start clears
; them all, up to program_vars_end).
NOT_FOUND_TENS  = PET_ZERO+6    ; "62, file not found": its two digits
NOT_FOUND_UNITS = PET_ZERO+2
ALL_ONES        = %11111111
spell_vars      = dict_vars_end
header_rec      = spell_vars    ; RECORD_LEN: the cache's header,
index_rec       = header_rec+RECORD_LEN ; RECORD_LEN: the index record at hand,
rec_buf         = index_rec+RECORD_LEN ; RECORD_LEN: a record read or written
rec_no          = rec_buf+RECORD_LEN ; 2: the record to read or write
write_len       = rec_no+2      ; how many of rec_buf's bytes are written
cache_lines     = write_len+1   ; 2: the cache's lines
high_water      = cache_lines+2 ; 2: its first record never used
free_count      = high_water+2  ; 2: records on its free stack
free_first      = free_count+2  ; 2: the free stack's first record (0: none)
header_unclean  = free_first+2  ; the header says the cache is being changed
write_failed    = header_unclean+1 ; a write to the cache failed
rel_is_open     = write_failed+1 ; the cache's file is open
header_due      = rel_is_open+1 ; the header must be written again
free_loaded     = header_due+1  ; the free stack's chain has been followed:
free_broken     = free_loaded+1 ; it could not be (nothing is given back),
free_last       = free_broken+1 ; 2: its last record,
free_last_count = free_last+2   ; the entries that holds,
free_chain_len  = free_last_count+1 ; and its records
freed_rec       = free_chain_len+1 ; 2: the record being given back
new_last        = freed_rec+2   ; 2: a new last record of the free stack
index_rec_no    = new_last+2    ; 2: the index record at hand,
index_count     = index_rec_no+2 ; the lines it holds,
index_pos       = index_count+1 ; and the entry of the line at hand
line_no         = index_pos+1   ; 2: the line at hand (from 0)
from_line       = line_no+2     ; 2: a pass's first line,
to_line         = from_line+2   ; 2: and its last
line_len        = to_line+2     ; the line at hand: its length,
line_pieces     = line_len+1    ; its records,
line_no_return  = line_pieces+1 ; PIECE_NO_RETURN if no RETURN follows it,
line_multi      = line_no_return+1 ; LINE_MULTI if its index entry has it,
line_chain      = line_multi+1  ; MAX_PIECES*2: and its records' numbers
piece_len       = line_chain+MAX_PIECES*2 ; text bytes in a record
piece_no        = piece_len+1   ; the record being written
text_pos        = piece_no+1    ; where its text starts in the line
pass_mode       = text_pos+1    ; PASS_COLLECT or PASS_STEP
overflowed      = pass_mode+1   ; the word table was full: the round is smaller
range_lo        = overflowed+1  ; the round's letters: the first,
range_hi        = range_lo+1    ; and the last (0 = a)
letter_bytes_low= range_hi+1    ; LETTERS: the bytes each letter's entries use
letter_bytes_high = letter_bytes_low+LETTERS ; LETTERS: (high bytes)
word_hash       = letter_bytes_high+LETTERS ; the word's hash chain
word_letter     = word_hash+1   ; its first letter (0 = a)
word_start      = word_letter+1 ; where it starts in the line,
word_end        = word_start+1  ; and where it ends (just after it)
scan_pos        = word_end+1    ; where the search for the next word goes on
has_digit       = scan_pos+1    ; the run of characters has a digit
junk_line       = has_digit+1   ; this line of the dictionary is not a word
unknown_count   = junk_line+1   ; 2: unknown words in the round
unchecked       = unknown_count+2 ; 2: words not checked (no room) this round,
unchecked_total = unchecked+2   ; 2: in all
replace_ptr     = unchecked_total+2 ; 2: where the next replacement goes
changed         = replace_ptr+2 ; 2: words changed
added           = changed+2     ; 2: words added to the dictionary
skipped         = added+2       ; 2: unknown words skipped
quit_requested  = skipped+2     ; the user is done
add_all         = quit_requested+1 ; every unknown word is added
letter_open_out = add_all+1     ; a letter's file is open for adding
progress_row    = letter_open_out+1 ; where the line count is shown
progress_column = progress_row+1
dict_mode       = progress_column+1 ; DICT_CHECK or DICT_SUGGEST
sugg_start      = dict_mode+1   ; 2: the suggestions: from here,
sugg_ptr        = sugg_start+2  ; 2: up to here
sugg_full       = sugg_ptr+2    ; the heap was full: some were not kept
sugg_rank       = sugg_full+1   ; the rank of the one being kept,
sugg_add        = sugg_rank+1   ; and what it adds to its word's counts
sugg_len        = sugg_add+1    ; the length of the unknown word compared
batch_list      = sugg_len+1    ; UNKNOWN_BATCH*2: unknown words compared now,
batch_count     = batch_list+UNKNOWN_BATCH*2 ; how many,
batch_more      = batch_count+1 ; more are left for this letter,
batch_resume    = batch_more+1  ; 2: the entry the next batch starts from,
batch_pos       = batch_resume+2 ; and the one being compared
batch_len       = batch_pos+1   ; UNKNOWN_BATCH: each one's length,
batch_limit     = batch_len+UNKNOWN_BATCH ; UNKNOWN_BATCH: and its edits allowed
mask_made       = batch_limit+UNKNOWN_BATCH ; the dictionary word's set is made
dist_left       = mask_made+1   ; dist_min: the edits still allowed,
dist_here       = dist_left+1   ; a place,
dist_rest       = dist_here+1   ; what is left of the dictionary's word,
dist_y          = dist_rest+1   ; MAX_DISTANCE: each depth's place in the unknown word,
dist_x          = dist_y+MAX_DISTANCE ; MAX_DISTANCE: in the dictionary's word,
dist_best       = dist_x+MAX_DISTANCE ; MAX_DISTANCE: and its best so far
sugg_count      = dist_best+MAX_DISTANCE ; the suggestions shown:
sugg_shown      = sugg_count+1  ; SUGGEST_MAX*2: their records
sugg_want       = sugg_shown+SUGGEST_MAX*2 ; the rank looked for
sugg_check      = sugg_want+1   ; the one being compared or shown
sugg_end        = sugg_check+1  ; where a record's word ends
unknown_ptr     = link_ptr      ; (shared pointer) the unknown word compared
mask_out        = sugg_end+1    ; MASK_BYTES: make_mask's set of letters
word_mask       = mask_out+MASK_BYTES ; MASK_BYTES: the dictionary word's letters,
word_mask_not   = word_mask+MASK_BYTES ; MASK_BYTES: and those it lacks
batch_masks     = word_mask_not+MASK_BYTES ; UNKNOWN_BATCH*MASK_BYTES: the batch's
bit_counts      = batch_masks+UNKNOWN_BATCH*MASK_BYTES ; 256: bits set in each value
char_class      = bit_counts+256 ; 256: what each byte is in a dictionary's file
window_left     = char_class+256 ; 2: bytes of the window still to look at,
window_in_page  = window_left+2 ; in this page (0: all 256),
window_y        = window_in_page+1 ; and the place in it (kept while a word is used)
spell_vars_end  = window_y+1
program_vars_end= spell_vars_end
heap_start      = (spell_vars_end+255) & $ff00 ; the word table: from the next page
