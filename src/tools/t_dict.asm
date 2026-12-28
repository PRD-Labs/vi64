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
; Shared routines for SPELL and DICT: the dictionary (assembled after
; each program's own source and before t_common.asm).
;
; The dictionary is a folder (or a disk, or a partition) of SEQ files
; named A to Z, one word to a line, in small letters. Its place is a
; drive and a prefix ("#10 //dict/:"); it is kept in the RAM under the
; KERNAL ROM (DICT_PLACE), so it is known to both programs until the
; C64 is switched off. In the programs it is the second place of
; t_common (parts_place): select_dict makes it the current place.
;
; With an REU, the letters read from the disk are kept in it (the
; dictionary cache), so the next run reads them from the REU:
;   bank 0, bytes REU_SENTINEL: two bytes that say the cache is there.
;                vi64 clears them whenever it sets the REU up for its
;                own use (they are the tag of its read slot 0), so a
;                cache that vi64 has written over is never trusted.
;   bank 0, page 1: the cache's directory (reu_dir): the dictionary's
;                place, and where each letter is and how long it is.
;   from bank 0, page 2: the letters, one after another.
; A letter whose file has another size in the directory listing than
; its copy (changed by another program) is read from the disk again.
;======================================================================

;---------------------------------------------------------------- layout
; The dictionary's place in the RAM under the KERNAL (DICT_PLACE)
PLACE_MAGIC_LEN = 4             ; "vdic" first, then
PB_DEVICE       = PLACE_MAGIC_LEN ; the drive,
PB_PREFIX_LEN   = PB_DEVICE+1   ; the prefix's length,
PB_PREFIX       = PB_PREFIX_LEN+1 ; the prefix (PREFIX_MAX),
PB_CHECK        = PB_PREFIX+PREFIX_MAX ; and the sum of the bytes before
PB_SIZE         = PB_CHECK+1

; The REU's dictionary cache (see above)
REU_SENTINEL    = 45            ; in bank 0: vi64's read slot 0's tag
SENTINEL_LEN    = 2
REU_DIR_PAGE    = 1             ; the directory: bank 0, page 1
REU_FIRST_PAGE  = 2             ; the letters: from bank 0, page 2
RDIR_MAGIC      = 0             ; directory: "dic1",
RDIR_MAGIC_LEN  = 4
RDIR_END        = RDIR_MAGIC+RDIR_MAGIC_LEN ; the REU's end (3 bytes),
RDIR_NEXT       = RDIR_END+3    ; where the next letter goes (3 bytes),
RDIR_DEVICE     = RDIR_NEXT+3   ; the dictionary's drive,
RDIR_PREFIX_LEN = RDIR_DEVICE+1 ; its prefix's length,
RDIR_PREFIX     = RDIR_PREFIX_LEN+1 ; and its prefix (PREFIX_MAX),
RDIR_LETTERS    = RDIR_PREFIX+PREFIX_MAX ; then one entry for each letter:
LETTER_VALID    = 0             ; 1: the letter is in the REU,
LETTER_START    = 1             ; where (3 bytes),
LETTER_LENGTH   = 4             ; and how many bytes (3 bytes; 0: no file)
LETTER_ENTRY    = 7             ; bytes in an entry
RDIR_SIZE       = RDIR_LETTERS+LETTERS*LETTER_ENTRY ; 218 bytes
REU_BANKS_USED  = 255           ; (the end is kept in 3 bytes: at most 255 banks)
BLOCK_DATA      = 254           ; data bytes in a disk block

; Where a letter's words come from (letter_source)
SOURCE_NONE     = 0             ; no file: no words
SOURCE_REU      = 1             ; the REU's copy
SOURCE_DISK     = 2             ; its file

WORD_MAX        = 31            ; longer words are not checked or kept
DICT_INPUT_MAX  = 27            ; the longest place typed after "dictionary: "
STAGE_SIZE      = 256           ; bytes gathered before they go to the REU together

;---------------------------------------------------------------- start / end
; Does:  Gets the dictionary routines going (after start_up): their
;        variables and the program's own (up to program_vars_end) 0, the
;        RAM under the BASIC ROM in use, an REU looked for, and the
;        dictionary's place taken from the RAM under the KERNAL.
; Wants: start_up done.
; Gives: BASIC's ROM switched out; reu_present; dict_known and the place
;        (see place_load).
!zone dict_start
dict_start
        lda #<dict_vars         ; clear the variables, from their start
        sta dst_ptr
        lda #>dict_vars
        sta dst_ptr+1
        ldy #0
        ; clear one byte after another up to the program's last variable
.clear_byte
        tya
        sta (dst_ptr),y
        inc dst_ptr
        bne .check_end          ; still within the same 256 bytes
        inc dst_ptr+1
.check_end
        lda dst_ptr
        cmp #<program_vars_end
        bne .clear_byte         ; not at the end yet
        lda dst_ptr+1
        cmp #>program_vars_end
        bne .clear_byte         ; not at the end yet
        lda #MEMORY_NO_BASIC    ; the RAM under BASIC is ours until we quit
        sta CPU_PORT
        lda device              ; the drive the program came from
        sta start_device
        jsr reu_look            ; is there an REU?
        jmp place_load          ; the dictionary's place (returning from there)

; Does:  Before going back to BASIC: BASIC's ROM back in place.
; Wants: Nothing.
; Gives: CPU_PORT = MEMORY_NORMAL.
dict_end
        lda #MEMORY_NORMAL
        sta CPU_PORT
        rts

;---------------------------------------------------------------- the place
; Does:  Takes the dictionary's place from the RAM under the KERNAL
;        (DICT_PLACE), where an earlier run kept it.
; Wants: Nothing.
; Gives: dict_known = 1 and dict_device, dict_prefix_len, dict_prefix if
;        it is there (its magic and sum are right), else dict_known = 0.
!zone place_load
place_load
.sum = scratch_e                ; the sum of the bytes so far
        sei                     ; no interrupts while the KERNAL is away
        lda #MEMORY_NO_ROMS
        sta CPU_PORT
        ldx #PB_SIZE-1
        ; copy the block, byte by byte
.copy   lda DICT_PLACE,x
        sta place_block,x
        dex
        bpl .copy               ; until all of it is copied
        lda #MEMORY_NO_BASIC    ; the KERNAL back
        sta CPU_PORT
        cli
        ldx #PLACE_MAGIC_LEN-1
        ; it must start with "vdic": compare byte by byte
.check_magic
        lda place_block,x
        cmp place_magic,x
        bne .unknown            ; it does not: no place kept
        dex
        bpl .check_magic        ; more bytes to compare
        jsr place_sum           ; and the sum must be right
        cmp place_block+PB_CHECK
        bne .unknown            ; it is not: no place kept
        lda place_block+PB_PREFIX_LEN
        cmp #PREFIX_MAX+1
        bcs .unknown            ; a prefix too long: no place kept
        lda place_block+PB_DEVICE
        sta dict_device
        lda place_block+PB_PREFIX_LEN
        sta dict_prefix_len
        ldx #PREFIX_MAX-1
        ; copy the prefix, byte by byte
.copy_prefix
        lda place_block+PB_PREFIX,x
        sta dict_prefix,x
        dex
        bpl .copy_prefix        ; until all of it is copied
        lda #1
        sta dict_known
.unknown
        rts

; Does:  Keeps the dictionary's place in the RAM under the KERNAL
;        (DICT_PLACE), with a magic and a sum, for the next run of SPELL
;        or DICT.
; Wants: dict_device, dict_prefix_len, dict_prefix.
; Gives: The block written.
!zone place_save
place_save
        ldx #PLACE_MAGIC_LEN-1
        ; the magic first, byte by byte
.copy_magic
        lda place_magic,x
        sta place_block,x
        dex
        bpl .copy_magic         ; until all of it is copied
        lda dict_device
        sta place_block+PB_DEVICE
        lda dict_prefix_len
        sta place_block+PB_PREFIX_LEN
        ldx #PREFIX_MAX-1
        ; then the prefix, byte by byte
.copy_prefix
        lda dict_prefix,x
        sta place_block+PB_PREFIX,x
        dex
        bpl .copy_prefix        ; until all of it is copied
        jsr place_sum           ; and the sum
        sta place_block+PB_CHECK
        sei                     ; no interrupts while the KERNAL is away
        lda #MEMORY_NO_ROMS
        sta CPU_PORT
        ldx #PB_SIZE-1
        ; copy the block into place, byte by byte
.copy   lda place_block,x
        sta DICT_PLACE,x
        dex
        bpl .copy               ; until all of it is copied
        lda #MEMORY_NO_BASIC    ; the KERNAL back
        sta CPU_PORT
        cli
        rts

; Does:  Works out the sum of the bytes of place_block before its check
;        byte (the carries are dropped).
; Wants: place_block.
; Gives: A = the sum.
!zone place_sum
place_sum
        lda #0
        ldx #PB_CHECK-1
        clc
        ; add one byte after another (the carries are dropped)
.add    adc place_block,x
        dex
        bpl .add                ; until all are added
        rts

; Does:  Asks for the dictionary's place: the one kept is offered, and
;        RETURN takes it ("#10 //dict/:", "3:", "#9" ...). An empty line
;        means the drive the program was loaded from. A disk command is
;        carried out and it asks again. The back-arrow quits the program.
; Wants: dict_known and the place kept; device.
; Gives: dict_device, dict_prefix_len, dict_prefix (and kept, see
;        place_save).
!zone ask_dict_place
ask_dict_place
.digit = scratch_e
        ; ask until a place (not a name) is typed
.ask_again
        lda #0
        sta input_len
        lda dict_known
        beq .prompt             ; nothing kept: nothing to offer
        lda #PET_HASH           ; offer "#", the drive,
        jsr input_add           ; the "#"
        lda dict_device
        ldx #PET_ZERO-1         ; its tens digit, counted as a character
        sec
        ; take 10 away until it no longer fits, counting the tens
.tens   inx
        sbc #DIGITS_IN_BASE
        bcs .tens               ; 10 fitted once more
        adc #DIGITS_IN_BASE+PET_ZERO ; what is left is the units digit
        sta .digit
        txa
        cmp #PET_ZERO
        beq .units              ; no tens digit (drive 8 or 9)
        jsr input_add           ; the tens
.units  lda .digit
        jsr input_add           ; the units
        lda dict_prefix_len
        beq .prompt             ; no prefix
        lda #PET_SPACE          ; a blank, and the prefix
        jsr input_add           ; and the units
        ldx #0
        ; add the prefix, character by character
.add_prefix
        lda dict_prefix,x
        jsr input_add           ; the blank
        inx
        cpx dict_prefix_len
        bne .add_prefix         ; more to add
.prompt ldx #<m_dictionary
        ldy #>m_dictionary
        jsr print               ; "dictionary: "
        ldx #DICT_INPUT_MAX
        jsr read_line_edit      ; let the user change it, or take it
        bcc .parse              ; typed
        jmp quit                ; cancelled: leave the program
.parse  lda start_device        ; a disk command goes to the drive of the
        ldx dict_known          ; place offered (or the program's),
        beq .command_drive      ; (none offered)
        lda dict_device
.command_drive
        sta device              ; unless "#n" is typed
        jsr disk_command        ; a disk command?
        bcc .not_command        ; no
        jmp .ask_again          ; yes: done; ask again
.not_command
        jsr complete_place      ; (a place typed without its ':')
        lda start_device        ; the program's drive, unless "#n" is typed
        sta device
        lda #FILE_NAME_MAX
        sta name_max
        lda #1                  ; a prefix without a name is fine here
        sta name_optional
        jsr parse_file_spec     ; take the answer apart
        ldy #0                  ; (without disturbing its result)
        sty name_optional
        bcc .parsed             ; a good entry
        jmp .ask_again          ; a bad one: ask again
.parsed cmp #0
        beq .take               ; an empty line: the program's drive
        lda parts_name_len
        beq .take               ; no name: a place
        ldx #<m_place_only
        ldy #>m_place_only
        jsr print               ; say what is wanted
        jmp .ask_again          ; and ask again
.take   lda device
        sta dict_device
        lda prefix_len
        sta dict_prefix_len
        ldx #PREFIX_MAX-1
        ; keep the prefix, byte by byte
.copy_prefix
        lda prefix,x
        sta dict_prefix,x
        dex
        bpl .copy_prefix        ; until all of it is kept
        lda #1
        sta dict_known
        lda start_device        ; names typed later default to the program's drive
        sta device
        jmp place_save          ; and keep it in the RAM under the KERNAL (returning)

; Does:  Gives a place typed without the ":" that ends it one, since here
;        a name means nothing: "3//path/dict/" and "3//path/dict" become
;        "3//path/dict/:", "3" becomes "3:" (after "#n" too). A line with
;        a ":" already, or a word without "/" (most likely a slip), is
;        left as it is. Blanks at the end are dropped.
; Wants: input_buf/input_len = the line.
; Gives: input_buf/input_len.
!zone complete_place
complete_place
.start = scratch_e              ; where the place starts in the line
        ldx input_len
        ; drop blanks at the end of the line
.trim   cpx #0
        beq .done               ; nothing left
        lda input_buf-1,x
        cmp #PET_SPACE
        bne .trimmed            ; the last character is not a blank
        dex
        bne .trim               ; the one before (always taken)
.trimmed
        stx input_len
        ldx #0
        ; a ':' anywhere: it is complete
.find_colon
        lda input_buf,x
        cmp #PET_COLON
        beq .done               ; it has one
        inx
        cpx input_len
        bne .find_colon         ; the next character
        ldx #0
        jsr skip_blanks         ; blanks before it
        cpx input_len
        beq .done               ; an empty line
        lda input_buf,x
        cmp #PET_HASH
        bne .place              ; no drive number
        inx
        ; pass the drive number's digits
.drive_digit
        cpx input_len
        beq .done               ; "#9" alone: a drive, complete
        lda input_buf,x
        jsr is_digit            ; a digit?
        bcs .drive_end          ; no: the number has ended
        inx
        bne .drive_digit        ; the next (always taken)
.drive_end
        jsr skip_blanks         ; blanks after it
        cpx input_len
        beq .done               ; "#9" alone: a drive, complete
.place  stx .start
        ; does the rest have a '/' (a path), or only digits (a partition)?
.look   lda input_buf,x
        cmp #PET_SLASH
        beq .path               ; a path
        jsr is_digit            ; a digit?
        bcs .done               ; no: a name; left as it is
        inx
        cpx input_len
        bne .look               ; the next character
        beq .add_colon          ; (always taken) only digits: a partition
.path   ldx input_len           ; a path: it ends with '/'
        lda input_buf-1,x
        cmp #PET_SLASH
        beq .add_colon          ; it does
        lda #PET_SLASH          ; it gets one
        jsr input_add           ; (added)
.add_colon
        lda #PET_COLON          ; and the ':'
        jmp input_add           ; (returning from there)
.done   rts

; Does:  Adds a character to the typed line (for a line offered to the
;        user).
; Wants: A = the character.
; Gives: input_buf/input_len with it added. Y is changed.
input_add
        ldy input_len
        sta input_buf,y
        inc input_len
        rts

; Does:  Makes the dictionary's place the second place (parts_place),
;        with a command channel: the whole file's (15) if it is on the
;        same drive, else its own (14).
; Wants: dict_device, dict_prefix_len, dict_prefix; file_place.
; Gives: Carry clear and parts_place set; carry set, after a message, if
;        no drive answers.
!zone use_dict_place
use_dict_place
        lda dict_device
        sta device
        lda dict_prefix_len
        sta prefix_len
        ldx #PREFIX_MAX-1
        ; copy the prefix, byte by byte
.copy_prefix
        lda dict_prefix,x
        sta prefix,x
        dex
        bpl .copy_prefix        ; until all of it is copied
        lda dict_device
        cmp file_place+PLACE_DEVICE
        bne .own_channel        ; another drive than the file's
        lda #LF_CMD             ; the file's drive: share its channel
        sta command_file
        bne .keep               ; (always taken) keep the place
.own_channel
        lda #LF_CMD2
        sta command_file
        jsr open_command_channel ; talk to the dictionary's drive
        bcs .done               ; no drive: give up (the message is printed)
.keep   ldx #1
        jsr save_place          ; this is the dictionary's place
        clc                     ; report: ready
.done   rts

; Does:  Makes the dictionary's place the current place.
; Wants: parts_place (see use_dict_place).
; Gives: As select_place.
select_dict
        ldx #1
        jmp select_place        ; (returning from there)

;---------------------------------------------------------------- letters on disk
; Does:  Reads the dictionary's directory: which letters have a file (A
;        to Z, SEQ), and their sizes in blocks.
; Wants: The dictionary's place current.
; Gives: letter_exists, letter_blocks_low, letter_blocks_high; carry set,
;        after the drive's message, if the directory cannot be read.
!zone read_letter_files
read_letter_files
.link_low       = scratch_word  ; first byte of a line's link
.header_skipped = scratch_e     ; the first line (the disk's name) is passed
        ldx #LETTERS-1
        lda #0
        ; forget what was known, letter by letter
.forget sta letter_exists,x
        sta letter_blocks_low,x
        sta letter_blocks_high,x
        dex
        bpl .forget             ; the letter before
        jsr select_dict         ; look in the dictionary's place
        jsr dos_text_clear      ; "$", the place, "?": names of one character
        lda #DOS_DIRECTORY
        jsr dos_text_add        ; "$"
        jsr dos_text_add_prefix_colon ; where to look
        lda #PET_QUESTION
        jsr dos_text_add        ; any one character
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
        ; read the listing line by line: a link (0 after the last line),
        ; the size in blocks, and the text, which ends with a 0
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
        jsr note_letter_file    ; is it a letter's file?
        lda IO_STATUS
        beq .next_line          ; more lines to read
.listing_done
        jsr KERNAL_CLRCHN       ; ROM: back to the keyboard
        lda #LF_DIR
        jsr KERNAL_CLOSE        ; ROM: close the directory
        jsr read_drive_status   ; did the listing work? (a path not found ...)
        bcs .done               ; the drive did not answer
        cmp #DOS_FIRST_ERROR
        bcc .done               ; yes
        jsr print_drive_status  ; no: say why
        sec                     ; report: not read
        rts
.done   clc                     ; report: read
        rts

; Does:  Looks at one directory line ('"a"  seq'): if it is a letter's
;        file, notes it with its size.
; Wants: dir_line/dir_line_len; entry_blocks = the line's size.
; Gives: letter_exists and the letter's blocks set.
!zone note_letter_file
note_letter_file
        ldx #0
        ; find the quote that opens the name
.find_quote
        cpx dir_line_len
        beq .done               ; no name on this line
        lda dir_line,x
        inx
        cmp #PET_QUOTE
        bne .find_quote         ; not yet
        lda dir_line+1,x        ; the name must be one character long
        cmp #PET_QUOTE
        bne .done               ; it is not
        lda dir_line,x          ; a small letter?
        sec
        sbc #PET_LETTER_A
        cmp #LETTERS
        bcs .done               ; no
        tay                     ; (the letter's number)
        inx                     ; past the name and its quote
        inx
        ; pass blanks, and a "*" (a file that was never closed), to the type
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
        bne .done               ; not SEQ
        lda dir_line+1,x
        cmp #PET_LETTER_E
        bne .done               ; not SEQ
        lda #1                  ; the letter has a file,
        sta letter_exists,y
        lda entry_blocks        ; of this size
        sta letter_blocks_low,y
        lda entry_blocks+1
        sta letter_blocks_high,y
.done   rts

; Does:  Adds the name of a letter's file ("a" to "z") to dos_text.
; Wants: letter_no (0 to 25).
; Gives: The name added.
add_letter_name
        lda letter_no
        clc
        adc #PET_LETTER_A
        jmp dos_text_add        ; (returning from there)

;---------------------------------------------------------------- the REU
; Does:  Looks for an REU: only an REU keeps what is written to its
;        address registers.
; Wants: Nothing.
; Gives: reu_present = 1 if there is one, else 0.
!zone reu_look
reu_look
        ldx #REU_TEST_PATTERN
        ldy #REU_TEST_PATTERN2
        jsr .registers_keep     ; does it keep these?
        bne .none               ; no: no REU
        ldx #REU_TEST_PATTERN2
        ldy #REU_TEST_PATTERN
        jsr .registers_keep     ; and these?
        bne .none               ; no: no REU
        lda #1
        sta reu_present
.none   rts
; Write X and Y to the REU's C64 address register and read them back:
; the result is zero if both were kept.
.registers_keep
        stx REU_C64_ADDRESS
        sty REU_C64_ADDRESS+1
        cpx REU_C64_ADDRESS
        bne .kept_done          ; the first changed
        cpy REU_C64_ADDRESS+1   ; did the second?
.kept_done
        rts

; Does:  Copies bytes between the C64 and the REU.
; Wants: A = REU_STASH or REU_FETCH; dma_c64, dma_reu (3 bytes),
;        dma_length.
; Gives: The bytes moved when it returns. X is changed.
!zone reu_transfer
reu_transfer
        ldx dma_c64
        stx REU_C64_ADDRESS
        ldx dma_c64+1
        stx REU_C64_ADDRESS+1
        ldx dma_reu
        stx REU_EXPANSION_ADDRESS
        ldx dma_reu+1
        stx REU_EXPANSION_ADDRESS+1
        ldx dma_reu+2
        stx REU_EXPANSION_ADDRESS+2
        ldx dma_length
        stx REU_LENGTH
        ldx dma_length+1
        stx REU_LENGTH+1
        ldx #0
        stx REU_ADDRESS_CONTROL ; both addresses count up
        sta REU_COMMAND         ; go
        rts

; Does:  Counts the REU's 64K banks (at most REU_BANKS_USED). Each bank's
;        byte 0 is written: only for a cache set up afresh.
; Wants: An REU.
; Gives: reu_banks.
!zone reu_count_banks
reu_count_banks
        lda #0                  ; transfers of one byte: dma_byte, to and
        sta dma_reu             ; from byte 0 of a bank
        sta dma_reu+1
        sta dma_length+1
        lda #1
        sta dma_length
        lda #<dma_byte
        sta dma_c64
        lda #>dma_byte
        sta dma_c64+1
        ldy #REU_BANKS_MAX-1
        ; Write each bank's number into its byte 0, the highest bank first.
        ; Banks that are not there wrap round to banks that are, so the
        ; lower banks, written later, overwrite those numbers.
.write_bank_no
        sty dma_byte
        sty dma_reu+2
        lda #REU_STASH
        jsr reu_transfer        ; write the bank's number
        dey
        cpy #REU_BANKS_MAX-1
        bne .write_bank_no      ; on to the bank below (until bank 0 is done)
        ldy #0
        ; Read the numbers back from bank 0 up: the first bank that does not
        ; hold its own number is not there, and its number is the size.
.read_bank_no
        lda #REU_NOT_READ
        sta dma_byte
        sty dma_reu+2
        lda #REU_FETCH
        jsr reu_transfer        ; read the bank's byte 0
        cpy dma_byte
        bne .size_found         ; not its number: the REU has Y banks
        iny
        cpy #REU_BANKS_USED
        bne .read_bank_no       ; on to the next bank
.size_found
        sty reu_banks
        rts

; Does:  Gets the REU's dictionary cache ready for the dictionary's place.
;        A cache of this place that vi64 has not written over is kept;
;        otherwise an empty one is set up.
; Wants: reu_present; the dictionary's place.
; Gives: reu_cache_on = 1 if it can be used; reu_dir = its directory.
!zone reu_cache_start
reu_cache_start
        lda #0
        sta reu_cache_on
        lda reu_present
        bne .look               ; there is an REU
        rts                     ; none: no cache
.look   jsr dma_bank0_page      ; its directory: bank 0, page 1
        lda #REU_DIR_PAGE
        sta dma_reu+1
        lda #REU_FETCH
        jsr reu_transfer        ; read it
        lda #<REU_SENTINEL      ; and the sentinel
        sta dma_reu
        lda #0
        sta dma_reu+1
        lda #SENTINEL_LEN
        sta dma_length
        lda #0
        sta dma_length+1
        lda #<dma_byte
        sta dma_c64
        lda #>dma_byte
        sta dma_c64+1
        lda #REU_FETCH
        jsr reu_transfer        ; read it
        ldx #SENTINEL_LEN-1
        ; the sentinel must be there: compare byte by byte
.check_sentinel
        lda dma_byte,x
        cmp reu_sentinel,x
        bne .afresh             ; it is not: vi64 used the REU
        dex
        bpl .check_sentinel     ; more bytes to compare
        ldx #RDIR_MAGIC_LEN-1
        ; the directory must start with "dic1": compare byte by byte
.check_magic
        lda reu_dir+RDIR_MAGIC,x
        cmp reu_dir_magic,x
        bne .afresh             ; it does not: no cache
        dex
        bpl .check_magic        ; more bytes to compare
        lda reu_dir+RDIR_DEVICE ; the cache must be of this place
        cmp dict_device
        bne .afresh             ; another drive
        lda reu_dir+RDIR_PREFIX_LEN
        cmp dict_prefix_len
        bne .afresh             ; another prefix
        tax
        beq .kept               ; no prefix at all
        dex
        ; compare the prefixes, last character first
.check_prefix
        lda reu_dir+RDIR_PREFIX,x
        cmp dict_prefix,x
        bne .afresh             ; another prefix
        dex
        bpl .check_prefix       ; more characters to compare
.kept   lda #1                  ; the cache is good
        sta reu_cache_on
        rts
.afresh jsr reu_count_banks     ; a cache set up afresh: how big is the REU?
        lda reu_banks
        bne .set_up             ; it has banks
        rts                     ; none that answer: no cache
.set_up ldx #0
        txa
        ; an empty directory, byte by byte
.clear  sta reu_dir,x
        inx
        bne .clear              ; until the page is clear
        ldx #RDIR_MAGIC_LEN-1
        ; the magic, byte by byte
.copy_magic
        lda reu_dir_magic,x
        sta reu_dir+RDIR_MAGIC,x
        dex
        bpl .copy_magic         ; until all of it is copied
        lda reu_banks           ; the end: banks * 64K
        sta reu_dir+RDIR_END+2
        lda #REU_FIRST_PAGE     ; the letters start at page 2
        sta reu_dir+RDIR_NEXT+1
        lda dict_device         ; the place
        sta reu_dir+RDIR_DEVICE
        lda dict_prefix_len
        sta reu_dir+RDIR_PREFIX_LEN
        ldx #PREFIX_MAX-1
        ; copy the prefix, byte by byte
.copy_prefix
        lda dict_prefix,x
        sta reu_dir+RDIR_PREFIX,x
        dex
        bpl .copy_prefix        ; until all of it is copied
        jsr reu_dir_save        ; write the directory
        ldx #SENTINEL_LEN-1
        ; and then the sentinel, byte by byte
.copy_sentinel
        lda reu_sentinel,x
        sta dma_byte,x
        dex
        bpl .copy_sentinel      ; until all of it is copied
        lda #<REU_SENTINEL
        sta dma_reu
        lda #0
        sta dma_reu+1
        sta dma_reu+2
        sta dma_length+1
        lda #SENTINEL_LEN
        sta dma_length
        lda #<dma_byte
        sta dma_c64
        lda #>dma_byte
        sta dma_c64+1
        lda #REU_STASH
        jsr reu_transfer        ; write it
        lda #1                  ; the cache can be used
        sta reu_cache_on
        rts

; Does:  Writes the cache's directory to the REU (bank 0, page 1).
; Wants: reu_dir.
; Gives: The directory in the REU.
reu_dir_save
        jsr dma_bank0_page      ; bank 0, page 1, from reu_dir
        lda #REU_DIR_PAGE
        sta dma_reu+1
        lda #REU_STASH
        jmp reu_transfer        ; write it (returning from there)

; Does:  Sets up a transfer of a whole page between reu_dir and bank 0.
; Wants: Nothing (the caller sets dma_reu+1, the page).
; Gives: dma_c64 = reu_dir, dma_reu = bank 0, dma_length = 256.
dma_bank0_page
        lda #<reu_dir
        sta dma_c64
        lda #>reu_dir
        sta dma_c64+1
        lda #0
        sta dma_reu
        sta dma_reu+2
        sta dma_length
        lda #1                  ; 256 bytes
        sta dma_length+1
        rts

; Does:  Finds a letter's entry in the cache's directory.
; Wants: letter_no.
; Gives: X = RDIR_LETTERS + 7 * letter_no (its place in reu_dir).
!zone letter_entry
letter_entry
        lda letter_no           ; RDIR_LETTERS + 7 * letter: 8 times it,
        asl
        asl
        asl
        sec                     ; less once
        sbc letter_no
        clc
        adc #RDIR_LETTERS
        tax
        rts

; Does:  Notes that the REU no longer holds a letter (its copy is out of
;        date), and writes the directory.
; Wants: letter_no; reu_cache_on.
; Gives: The letter's entry not valid.
forget_letter
        lda reu_cache_on
        beq .done               ; no cache
        jsr letter_entry        ; its entry
        lda #0
        sta reu_dir+LETTER_VALID,x
        jmp reu_dir_save        ; write the directory (returning from there)
.done   rts

; Does:  After read_letter_files: forgets the REU's copy of any letter
;        whose file has changed size (or come or gone) since it was
;        copied: a copy of S bytes is right if the file has blocks B with
;        (B-1)*254 < S <= B*254.
; Wants: reu_cache_on, reu_dir; letter_exists and the letters' blocks.
; Gives: reu_dir up to date (written if it changed).
!zone check_cached_letters
check_cached_letters
.size        = scratch_long     ; the letter's bytes
.limit       = scratch_long2    ; the most bytes its blocks hold
.work        = scratch_long3    ; blocks * 2, then size + 253
.dir_changed = scratch_e        ; an entry was forgotten
        lda reu_cache_on
        bne .start              ; there is a cache
        rts                     ; none: nothing to check
.start  lda #0
        sta letter_no
        sta .dir_changed
        ; look at each letter's entry
.next_letter
        jsr letter_entry        ; its entry
        lda reu_dir+LETTER_VALID,x
        bne .in_reu             ; in the REU: check it
        jmp .letter_done        ; not in the REU
.in_reu ldy letter_no
        lda reu_dir+LETTER_LENGTH,x ; its length
        sta .size
        lda reu_dir+LETTER_LENGTH+1,x
        sta .size+1
        lda reu_dir+LETTER_LENGTH+2,x
        sta .size+2
        ora .size+1
        ora .size
        bne .has_words          ; it has words
        lda letter_exists,y     ; none: right only if there is no file
        bne .stale_far          ; there is one now
        jmp .letter_done        ; there is none: right
.stale_far
        jmp .stale              ; (too far away for a branch)
.has_words
        lda letter_exists,y
        beq .stale              ; the file is gone
        lda letter_blocks_low,y ; blocks * 2
        asl
        sta .work
        lda letter_blocks_high,y
        rol
        sta .work+1
        lda #0
        rol
        sta .work+2
        sec                     ; limit = blocks * 256 - blocks * 2
        lda #0
        sbc .work
        sta .limit
        lda letter_blocks_low,y
        sbc .work+1
        sta .limit+1
        lda letter_blocks_high,y
        sbc .work+2
        sta .limit+2
        lda .limit              ; size <= limit?
        cmp .size
        lda .limit+1
        sbc .size+1
        lda .limit+2
        sbc .size+2
        bcc .stale              ; no: the file is smaller than its copy
        clc                     ; size + 253 >= limit (no block too many)?
        lda .size
        adc #BLOCK_DATA-1
        sta .work
        lda .size+1
        adc #0
        sta .work+1
        lda .size+2
        adc #0
        sta .work+2
        lda .work
        cmp .limit
        lda .work+1
        sbc .limit+1
        lda .work+2
        sbc .limit+2
        bcs .letter_done        ; yes: the copy fits the file
.stale  jsr letter_entry        ; forget the copy
        lda #0
        sta reu_dir+LETTER_VALID,x
        lda #1
        sta .dir_changed
.letter_done
        inc letter_no
        lda letter_no
        cmp #LETTERS
        beq .all_checked        ; that was z
        jmp .next_letter        ; more letters
.all_checked
        lda .dir_changed
        beq .done               ; nothing forgotten
        jmp reu_dir_save        ; write the directory (returning from there)
.done   rts

;---------------------------------------------------------------- reading a letter
; Does:  Gets ready to read the words of a letter: from the REU if it
;        holds them, else from the letter's file (copied to the REU on the
;        way, if there is room).
; Wants: letter_no; the dictionary's place current; letter_exists.
; Gives: letter_source (SOURCE_REU, SOURCE_DISK or SOURCE_NONE); carry
;        set, after the drive's message, if the file cannot be opened.
!zone letter_open
letter_open
        lda #SOURCE_NONE
        sta letter_source
        lda #0
        sta caching
        sta letter_ended
        lda reu_cache_on
        beq .from_disk          ; no cache: the disk
        jsr letter_entry        ; its entry
        lda reu_dir+LETTER_VALID,x
        beq .from_disk          ; not in the REU: the disk
        lda reu_dir+LETTER_START,x ; in the REU: from here,
        sta letter_pos
        lda reu_dir+LETTER_START+1,x
        sta letter_pos+1
        lda reu_dir+LETTER_START+2,x
        sta letter_pos+2
        lda reu_dir+LETTER_LENGTH,x ; this many bytes
        sta letter_left
        lda reu_dir+LETTER_LENGTH+1,x
        sta letter_left+1
        lda reu_dir+LETTER_LENGTH+2,x
        sta letter_left+2
        lda #SOURCE_REU
        sta letter_source
        clc                     ; report: ready
        rts
.from_disk
        ldy letter_no
        lda letter_exists,y
        bne .open               ; there is a file
        jsr start_caching       ; none: the REU notes an empty letter
        clc                     ; report: ready (no words)
        rts
.open   jsr select_dict         ; open "a,s,r" in the dictionary's place
        jsr dos_text_clear      ; the name to open:
        jsr dos_text_add_prefix ; the place,
        jsr add_letter_name     ; the letter,
        ldx #<s_seq_read
        ldy #>s_seq_read
        jsr dos_text_add_string ; ",s,r"
        lda #LF_SRC
        jsr open_file           ; open it
        bcc .opened             ; it is open
        rts                     ; it is not (the reason is printed)
.opened lda #SOURCE_DISK
        sta letter_source
        jsr start_caching       ; copy it to the REU on the way
        clc                     ; report: ready
        rts

; Does:  Starts copying a letter to the REU (if there is a cache), at the
;        cache's next free place: cache_chunk copies each part,
;        letter_close notes the letter in the cache's directory.
; Wants: letter_no; reu_cache_on, reu_dir.
; Gives: caching = 1, cache_start = cache_pos = the place.
!zone start_caching
start_caching
        lda reu_cache_on
        beq .no_cache           ; no cache
        lda reu_dir+RDIR_NEXT
        sta cache_start
        sta cache_pos
        lda reu_dir+RDIR_NEXT+1
        sta cache_start+1
        sta cache_pos+1
        lda reu_dir+RDIR_NEXT+2
        sta cache_start+2
        sta cache_pos+2
        lda #1
        sta caching
.no_cache
        rts

; Does:  Reads the next bytes of the letter's words, from the REU or its
;        file (copying them to the REU on the way). A read error ends the
;        program with the drive's message.
; Wants: The letter open (letter_open); dst_ptr = where they go (kept);
;        read_max = the most bytes.
; Gives: read_count = how many came; 0 at the end of the letter.
!zone letter_read
letter_read
        lda #0
        sta read_count
        sta read_count+1
        lda letter_source
        cmp #SOURCE_REU
        beq .from_reu           ; the REU holds it
        cmp #SOURCE_DISK
        bne .no_words           ; no words at all
        jmp .from_disk          ; its file
.no_words
        rts
.from_reu
        lda letter_left+2       ; read_max, or what is left if less
        bne .max_fits           ; much is left
        lda letter_left+1
        cmp read_max+1
        bne .compare_done       ; the high bytes decide
        lda letter_left
        cmp read_max
.compare_done
        bcs .max_fits           ; more is left than read_max
        lda letter_left
        sta read_count
        lda letter_left+1
        sta read_count+1
        jmp .count_set          ; the rest
.max_fits
        lda read_max
        sta read_count
        lda read_max+1
        sta read_count+1
.count_set
        lda read_count
        ora read_count+1
        beq .done               ; nothing left
        lda dst_ptr             ; fetch them
        sta dma_c64
        lda dst_ptr+1
        sta dma_c64+1
        ldx #2
        ; the REU address: letter_pos, byte by byte
.copy_pos
        lda letter_pos,x
        sta dma_reu,x
        dex
        bpl .copy_pos           ; until all three are copied
        lda read_count
        sta dma_length
        lda read_count+1
        sta dma_length+1
        lda #REU_FETCH
        jsr reu_transfer        ; fetch them
        clc                     ; on past them
        lda letter_pos
        adc read_count
        sta letter_pos
        lda letter_pos+1
        adc read_count+1
        sta letter_pos+1
        bcc .less_left          ; no carry into the bank
        inc letter_pos+2
.less_left
        sec                     ; and that many fewer left
        lda letter_left
        sbc read_count
        sta letter_left
        lda letter_left+1
        sbc read_count+1
        sta letter_left+1
        bcs .done               ; no borrow from the top byte
        dec letter_left+2
.done   rts                     ; (every way out of the routine ends here)
.from_disk
        lda letter_ended
        bne .done               ; the file has ended
        ldx #LF_SRC
        jsr KERNAL_CHKIN        ; ROM: read from the letter's file
        bcs .failed             ; not possible
        lda #0
        sta IO_STATUS
        lda dst_ptr             ; (word_ptr moves; dst_ptr is kept)
        sta word_ptr
        lda dst_ptr+1
        sta word_ptr+1
        ; read byte after byte until read_max are in or the file ends
.read_byte
        jsr KERNAL_CHRIN        ; ROM: one byte of the file
        ldy #0
        sta (word_ptr),y
        inc word_ptr
        bne .counted_ptr        ; still within the same 256 bytes
        inc word_ptr+1
.counted_ptr
        inc read_count
        bne .check_status       ; no carry into the high byte
        inc read_count+1
.check_status
        lda IO_STATUS
        bne .status_set         ; the end of the file, or an error
        lda read_count
        cmp read_max
        bne .read_byte          ; room for more
        lda read_count+1
        cmp read_max+1
        bne .read_byte          ; room for more
        beq .chunk_read         ; (always taken) as many as asked for
.status_set
        and #IO_ERRORS
        bne .failed             ; a time-out, or no drive: a read error
        lda #1                  ; the end of the file: its last byte is in
        sta letter_ended
.chunk_read
        jsr KERNAL_CLRCHN       ; ROM: back to the keyboard
        jsr check_stop_key      ; has RUN/STOP been pressed?
        lda caching
        beq .disk_done          ; not copied to the REU
        jsr cache_chunk         ; copy the bytes to the REU too
.disk_done
        rts
.failed jsr KERNAL_CLRCHN       ; ROM: back to the keyboard
        jsr select_dict         ; (the drive whose status to read)
        jmp report_read_error   ; say so, and quit

; Does:  Copies the bytes just read to the REU at cache_pos, if they fit;
;        if they do not, the letter is not copied after all, and the cache
;        is emptied when the letter is closed, to make room for the next
;        ones.
; Wants: dst_ptr, read_count; cache_pos, reu_dir.
; Gives: cache_pos moved on, or caching = 0 and a full cache noted.
!zone cache_chunk
cache_chunk
        clc                     ; would they reach the REU's last bank?
        lda cache_pos
        adc read_count
        lda cache_pos+1
        adc read_count+1
        lda cache_pos+2
        adc #0
        cmp reu_dir+RDIR_END+2
        bcc .fits               ; no
        lda #0                  ; yes: this letter is not copied
        sta caching
        lda #1                  ; and the cache starts again later
        sta cache_full
        rts
.fits   lda read_count
        ora read_count+1
        beq .done               ; nothing to copy
        lda dst_ptr
        sta dma_c64
        lda dst_ptr+1
        sta dma_c64+1
        ldx #2
        ; the REU address: cache_pos, byte by byte
.copy_pos
        lda cache_pos,x
        sta dma_reu,x
        dex
        bpl .copy_pos           ; until all three are copied
        lda read_count
        sta dma_length
        lda read_count+1
        sta dma_length+1
        lda #REU_STASH
        jsr reu_transfer        ; copy them
        clc                     ; on past them
        lda cache_pos
        adc read_count
        sta cache_pos
        lda cache_pos+1
        adc read_count+1
        sta cache_pos+1
        bcc .done               ; no carry into the bank
        inc cache_pos+2
.done   rts

; Does:  Ends the reading of a letter: closes its file. If all of it was
;        copied to the REU, the cache's directory says so. If the REU ran
;        out of room, the cache is emptied (every letter is read from the
;        disk again, and copied, the next time).
; Wants: letter_source, letter_ended, caching.
; Gives: The file closed; reu_dir up to date.
!zone letter_close
letter_close
        lda letter_source
        cmp #SOURCE_DISK
        bne .closed             ; no file was open
        lda #LF_SRC
        jsr KERNAL_CLOSE        ; ROM: close it
        lda letter_ended
        bne .closed             ; it was read to its end
        lda #0                  ; not to its end: the copy is not whole
        sta caching
.closed lda #SOURCE_NONE
        sta letter_source
        lda cache_full
        bne .empty_cache        ; the REU ran out of room
        lda caching
        beq .done               ; nothing to note
        lda #0
        sta caching
        jsr letter_entry        ; the letter's entry:
        lda #1
        sta reu_dir+LETTER_VALID,x ; in the REU,
        lda cache_start         ; from here,
        sta reu_dir+LETTER_START,x
        lda cache_start+1
        sta reu_dir+LETTER_START+1,x
        lda cache_start+2
        sta reu_dir+LETTER_START+2,x
        sec                     ; this many bytes
        lda cache_pos
        sbc cache_start
        sta reu_dir+LETTER_LENGTH,x
        lda cache_pos+1
        sbc cache_start+1
        sta reu_dir+LETTER_LENGTH+1,x
        lda cache_pos+2
        sbc cache_start+2
        sta reu_dir+LETTER_LENGTH+2,x
        lda cache_pos           ; the next letter goes after it
        sta reu_dir+RDIR_NEXT
        lda cache_pos+1
        sta reu_dir+RDIR_NEXT+1
        lda cache_pos+2
        sta reu_dir+RDIR_NEXT+2
        jmp reu_dir_save        ; write the directory (returning from there)
.empty_cache
        lda #0
        sta cache_full
        sta caching
        jsr empty_cache         ; no letter is in the REU any more
.done   rts

; Does:  Empties the REU's dictionary cache: no letter in it, the next one
;        goes to the start (bank 0, page 2).
; Wants: reu_dir.
; Gives: reu_dir emptied (and written).
!zone empty_cache
empty_cache
        lda #0
        sta letter_no
        ; forget each letter's copy
.next_letter
        jsr letter_entry        ; its entry
        lda #0
        sta reu_dir+LETTER_VALID,x
        inc letter_no
        lda letter_no
        cmp #LETTERS
        bne .next_letter        ; more letters
        lda #0
        sta reu_dir+RDIR_NEXT
        sta reu_dir+RDIR_NEXT+2
        lda #REU_FIRST_PAGE
        sta reu_dir+RDIR_NEXT+1
        jmp reu_dir_save        ; write the directory (returning from there)

;---------------------------------------------------------------- characters
; Does:  Tells whether a character is a letter (small, or a capital of
;        either kind) and makes it small.
; Wants: A = the character.
; Gives: Carry clear and A = the small letter if it is one; carry set (A
;        kept) if not.
!zone fold_letter
fold_letter
        cmp #PET_LETTER_A
        bcc .not_letter         ; below a
        cmp #PET_LETTER_Z+1
        bcc .small              ; a to z
        cmp #PET_ALT_UPPER_A
        bcc .not_letter         ; between z and the capitals
        cmp #PET_ALT_UPPER_Z+1
        bcc .alt_capital        ; capitals at $61-$7a
        cmp #PET_SHIFTED_A
        bcc .not_letter         ; between them
        cmp #PET_SHIFTED_Z+1
        bcs .not_letter         ; past the shifted capitals
        sbc #SHIFTED_OFFSET-1   ; a shifted capital (the carry is clear: one less)
        clc                     ; report: a letter
        rts
.alt_capital
        sbc #ALT_UPPER_OFFSET-1 ; (the carry is clear: one less)
.small  clc                     ; report: a letter
        rts
.not_letter
        sec                     ; report: not a letter
        rts

; Does:  Tells whether a character is a digit.
; Wants: A = the character.
; Gives: Carry clear if it is 0 to 9, set if not. A is kept.
!zone is_digit
is_digit
        cmp #PET_ZERO
        bcc .not_digit          ; below 0
        cmp #PET_NINE+1
        rts                     ; carry clear: 0 to 9
.not_digit
        sec                     ; report: not a digit
        rts

; Does:  Checks the typed line as a word: letters and apostrophes,
;        starting with a letter, at most WORD_MAX (blanks before it do not
;        count).
; Wants: input_buf/input_len.
; Gives: Carry clear and word_buf/word_len = the word in small letters;
;        carry set if it is not a word (m_not_a_word says what a word is).
!zone typed_word
typed_word
        ldx #0
        jsr skip_blanks         ; blanks before it do not count
        ldy #0
        ; take each character up to the line's end or a blank
.next_char
        cpx input_len
        beq .ended              ; the end of the line
        lda input_buf,x
        cmp #PET_SPACE
        beq .ended              ; a blank ends it
        cpy #WORD_MAX
        bcs .bad                ; too long
        cmp #PET_APOSTROPHE
        beq .keep               ; an apostrophe
        jsr fold_letter         ; a letter?
        bcs .bad                ; no: not a word
.keep   sta word_buf,y
        iny
        inx
        bne .next_char          ; on to the next (always taken)
.ended  sty word_len
        jsr skip_blanks         ; anything after it?
        cpx input_len
        bne .bad                ; yes: more than one word
        cpy #0
        beq .bad                ; nothing typed
        lda word_buf
        cmp #PET_APOSTROPHE
        beq .bad                ; it must start with a letter
        clc                     ; report: a word
        rts
.bad    sec                     ; report: not a word
        rts

;---------------------------------------------------------------- screen
; Does:  Finds where a screen row starts.
; Wants: A = the row.
; Gives: screen_ptr. X is changed.
!zone screen_row
screen_row
        tax
        lda #<SCREEN
        sta screen_ptr
        lda #>SCREEN
        sta screen_ptr+1
        ; add a row's width for each row above it
.next_row
        dex
        bmi .done               ; all rows added
        clc
        lda screen_ptr
        adc #SCREEN_WIDTH
        sta screen_ptr
        bcc .next_row           ; no carry into the high byte
        inc screen_ptr+1
        bne .next_row           ; (always taken) the next row
.done   rts

; Does:  Shows bytes straight on the screen, as screen codes.
; Wants: X = how many; src_ptr = the bytes; screen_ptr = where;
;        reverse_on = SCREEN_REVERSE to show them reversed, else 0.
; Gives: The bytes on the screen.
!zone show_bytes
show_bytes
        stx show_count
        ldy #0
        ; one byte after another
.next_byte
        cpy show_count
        beq .done               ; all shown
        lda (src_ptr),y
        jsr petscii_to_screen   ; its screen code
        ora reverse_on
        sta (screen_ptr),y
        iny
        bne .next_byte          ; the next (always taken)
.done   rts

; Does:  Fills screen rows with blanks.
; Wants: A = the first row, X = the last.
; Gives: The rows blank; screen_ptr changed.
!zone clear_rows
clear_rows
        stx last_row
        sta first_row
        ; one row after another
.next_row
        lda first_row
        jsr screen_row          ; where it starts
        lda #SCREEN_SPACE
        ldy #SCREEN_WIDTH-1
        ; blank its columns, from the last
.blank  sta (screen_ptr),y
        dey
        bpl .blank              ; the column before
        lda first_row
        cmp last_row
        beq .done               ; that was the last row
        inc first_row
        bne .next_row           ; the next row (always taken)
.done   rts

; Does:  Puts the cursor at a place on the screen.
; Wants: X = the row, Y = the column.
; Gives: The cursor there.
cursor_to
        clc                     ; (set, not read)
        jmp KERNAL_PLOT         ; ROM: move the cursor (and return from there)

; Does:  Turns a PETSCII code into the screen code that shows it, as vi64
;        shows it; control codes are shown as reversed characters.
; Wants: A = the PETSCII code.
; Gives: A = the screen code. X and Y are kept.
!zone petscii_to_screen
petscii_to_screen
        cmp #PET_FIRST_VISIBLE
        bcc .control            ; $00-$1f: a control code
        cmp #PET_LETTER_RANGE
        bcc .done               ; $20-$3f: the same code
        cmp #PET_GRAPHIC_RANGE
        bcc .subtract_40        ; $40-$5f
        cmp #PET_CONTROL_RANGE_2
        bcc .subtract_20        ; $60-$7f
        cmp #PET_SHIFTED_RANGE
        bcc .add_40             ; $80-$9f: control codes
        cmp #PET_HIGH_RANGE
        bcc .subtract_40        ; $a0-$bf
        cmp #PET_PI
        bcc .subtract_80        ; $c0-$fe
        lda #SCREEN_PI          ; $ff: the pi sign
.done   rts
.control
        ora #SCREEN_REVERSE     ; shown reversed
        rts
.subtract_40
        sec
        sbc #PET_LETTER_RANGE
        rts
.subtract_20
        sec
        sbc #PET_GRAPHIC_RANGE-PET_LETTER_RANGE
        rts
.add_40 clc                     ; (reversed, like the other control codes)
        adc #PET_LETTER_RANGE
        rts
.subtract_80
        sec
        sbc #PET_CONTROL_RANGE_2
        rts

;---------------------------------------------------------------- texts
place_magic   !pet "vdic"       ; the dictionary's place in RAM starts so
reu_dir_magic !pet "dic1"       ; the REU cache's directory starts so
reu_sentinel  !pet "vd"         ; the REU cache's sentinel
s_seq_append  !pet ",s,a", 0
m_dictionary  !pet "dictionary: ", 0
m_place_only  !pet "a place, not a name: like #9 or", PET_RETURN
              !pet "#10 //dict/: (return: this drive)", PET_RETURN, 0
m_not_a_word  !pet "a word: letters and ' only", PET_RETURN, 0

;---------------------------------------------------------------- variables
; The dictionary routines' variables follow t_common's (dict_start
; clears them); each program's own follow them, from dict_vars_end.
dict_vars       = vars_end
start_device    = dict_vars     ; the drive the program was loaded from
dict_known      = start_device+1 ; the dictionary's place is known:
dict_device     = dict_known+1  ; its drive,
dict_prefix_len = dict_device+1 ; and its prefix
dict_prefix     = dict_prefix_len+1 ; PREFIX_MAX
place_block     = dict_prefix+PREFIX_MAX ; PB_SIZE: the place as kept in RAM
reu_present     = place_block+PB_SIZE ; an REU answers
reu_cache_on    = reu_present+1 ; its dictionary cache can be used
reu_banks       = reu_cache_on+1 ; its 64K banks (counted when the cache is set up)
dma_c64         = reu_banks+1   ; 2: a transfer's C64 address,
dma_reu         = dma_c64+2     ; 3: its REU address,
dma_length      = dma_reu+3     ; 2: and its length
dma_byte        = dma_length+2  ; 2: bytes transferred on their own
letter_exists   = dma_byte+2    ; LETTERS: the letter has a file,
letter_blocks_low = letter_exists+LETTERS ; LETTERS: of this many blocks
letter_blocks_high = letter_blocks_low+LETTERS ; LETTERS: (high bytes)
letter_no       = letter_blocks_high+LETTERS ; the letter being read or written (0 = a)
letter_source   = letter_no+1   ; where its words come from (SOURCE_...)
letter_ended    = letter_source+1 ; its file has been read to its end
letter_pos      = letter_ended+1 ; 3: where its words are in the REU,
letter_left     = letter_pos+3  ; 3: and how many bytes are left
caching         = letter_left+3 ; it is being copied to the REU:
cache_start     = caching+1     ; 3: from here,
cache_pos       = cache_start+3 ; 3: up to here so far
cache_full      = cache_pos+3   ; the REU had no room for it
read_max        = cache_full+1  ; 2: the most bytes letter_read reads
read_count      = read_max+2    ; 2: how many it read
word_len        = read_count+2  ; a word in small letters:
word_buf        = word_len+1    ; WORD_MAX+1
show_count      = word_buf+WORD_MAX+1 ; how many bytes show_bytes shows
reverse_on      = show_count+1  ; SCREEN_REVERSE: show_bytes shows them reversed
first_row       = reverse_on+1  ; the rows clear_rows blanks
last_row        = first_row+1
scratch_e       = last_row+1    ; shared work bytes, used through local names
scratch_f       = scratch_e+1
scratch_long    = scratch_f+1   ; 3
scratch_long2   = scratch_long+3 ; 3
scratch_long3   = scratch_long2+3 ; 3
reu_dir         = scratch_long3+3 ; 256: the REU cache's directory
dict_vars_end   = reu_dir+256
