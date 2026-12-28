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
; CONV's geoWrite modules: conv.r.geowrite reads a real document (with
; block reads) or a CVT file; conv.w.geowrite writes a CVT file.
;
; Each section below is a module of its own: build.sh assembles the
; "common" section with the "reader" or the "writer" one, after the
; symbols of conv.prg, into conv.r.NAME or conv.w.NAME (see conv.asm).
;======================================================================
;@@ common
; geoWrite: a VLIR file, page N in record N-1; every page starts with a
; ruler escape (27 bytes) and a font escape (4 bytes)
GEO_PAGES       = 61
GEO_TEXT_MAX    = 6000          ; text bytes on a page we write
GEO_LINES       = 50            ; lines on a page we write (geoWrite
GEO_LINE_CHARS  = 70            ; repaginates anyway)
GEO_HEADER_LEN  = 31            ; ruler and font escape
ESC_GRAPHICS    = $10           ; escapes in the text, and their lengths
ESC_GRAPHICS_LEN= 5
ESC_RULER       = $11
ESC_RULER_LEN   = 27
NEWCARDSET      = $17
NEWCARDSET_LEN  = 4
GEO1_ESC_A      = $08           ; geoWrite 1.x
GEO1_ESC_B      = $18
GEO1_ESC_LEN    = 20
GEO1_PICTURE    = $f5
GEO1_PICTURE_LEN= 11
GEO1_HEADER_LEN = 20            ; geoWrite 1.x pages start with a 0 and this
PAGE_BREAK      = $0c
SKIP_CODES      = 6             ; escapes in the tables skip_codes, skip_lengths
BLOCK_DATA      = 254           ; data bytes in a disk block
BLOCK_LAST      = 255           ; the last byte of a block
CHAIN_MAX       = 40            ; blocks in a page at most (more: damaged)
GEOS_RECORDS    = 127
RECORD_EMPTY    = $ff           ; a record (0, $ff): in use, empty
GEOS_USR        = $83
GEOS_VLIR       = 1
GEOS_APPL_DATA  = 7
GEOS_NAME_LEN   = 16
GEOS_NAME_PAD   = $a0
GEOS_DATE_LEN   = 5
CVT_STRUCTURE_AT= 21            ; in a CVT file's first block: VLIR or not
CVT_SIGNATURE_AT= 30            ; "PRG formatted GEOS file V1.0"
CLASS_AT        = 75            ; the class, in the INFO block's data
CLASS_CHECK_LEN = 13            ; "Write Image V"
CVT_SUFFIX_LEN  = 4             ; ".cvt"
;@@ reader
PET_LETTER_U    = $55           ; "U1": read a block

* = READER_AREA
        !byte MODULE_READER, FORMAT_GEOWRITE ; the reader for geoWrite,
        !word emit, program_vars_end ; made for this CONV
        jmp geowrite_reader     ; read all of the source

; Does:  The reader for geoWrite: a CVT file, or a real document (a GEOS
;        VLIR file, whose data a drive gives as its record index). The
;        text of each page record, from the first, is turned into PETSCII
;        by page_byte. Anything else ends the program with a message.
; Wants: The source open (in_byte).
; Gives: The text emitted as PETSCII.
!zone geowrite_reader
geowrite_reader
        jsr read_block_data     ; the first 254 bytes
        bcs .not_geowrite       ; fewer
        ldx #CVT_SIGNATURE_LEN-1
        ; a CVT file's signature? compare it, last byte first
.signature
        lda BLOCK_BUF+CVT_SIGNATURE_AT,x
        cmp cvt_signature,x
        bne .not_cvt            ; no
        dex
        bpl .signature          ; more to compare
        jmp read_cvt_document   ; a CVT file (and return from there)
.not_cvt
        jsr in_byte             ; a real document's index is all there is
        bcc .not_geowrite       ; more: not a document
        jmp read_real_document  ; (and return from there)
.not_geowrite
        jmp not_geowrite        ; say so, and leave

; Does:  Says that the source is no geoWrite document, and leaves.
; Wants: Nothing.
; Gives: Does not return (conv.tmp is deleted).
not_geowrite
        ldx #<m_not_geowrite
        ldy #>m_not_geowrite
        jsr print               ; "not a geowrite document or cvt file."
        jmp quit                ; and leave

; Does:  Reads the next 254 bytes of the source into BLOCK_BUF.
; Wants: The source open (in_byte).
; Gives: BLOCK_BUF; carry set if the file ends first.
!zone read_block_data
read_block_data
        lda #0
        sta block_byte
        ; one byte after another
.next_byte
        jsr in_byte             ; the next byte
        bcs .done               ; the file has ended
        ldx block_byte
        sta BLOCK_BUF,x
        inx
        stx block_byte
        cpx #BLOCK_DATA
        bne .next_byte          ; more to read
        clc                     ; report: read
.done   rts

; Does:  Reads a CVT file: the directory entry (with the signature) is in
;        BLOCK_BUF; then come the INFO block (it must be a geoWrite
;        document's), the record table and the records, each padded to
;        whole blocks.
; Wants: BLOCK_BUF = the first block; the source open.
; Gives: The pages' text emitted as PETSCII.
!zone read_cvt_document
read_cvt_document
        lda BLOCK_BUF+CVT_STRUCTURE_AT
        cmp #GEOS_VLIR
        bne .not_geowrite       ; not a VLIR file
        jsr read_block_data     ; the INFO block
        bcs .not_geowrite       ; missing
        ldx #CLASS_CHECK_LEN-1
        ; its class must be "Write Image V": compare, last byte first
.class_byte
        lda BLOCK_BUF+CLASS_AT,x
        cmp geos_class,x
        bne .not_geowrite       ; another class
        dex
        bpl .class_byte         ; more to compare
        jsr read_block_data     ; the record table
        bcs .not_geowrite       ; missing
        jsr keep_table          ; keep it
        lda #0
        sta in_page
        ; read the pages until the first record that is not one
.next_page
        lda in_page
        cmp #GEO_PAGES
        beq .done               ; all pages read
        asl
        tax
        lda TABLE_BUF,x         ; its blocks
        beq .done               ; none: the pages have ended
        sta blocks_left
        lda TABLE_BUF+1,x       ; and its last block's last byte
        sta last_used
        jsr page_starts         ; a page begins
        ; read its blocks one after another
.next_block
        lda #BLOCK_DATA         ; a block's data bytes
        sta block_used
        lda blocks_left
        cmp #1
        bne .read_block         ; not the last block: all of it is data
        ldx last_used           ; the last: up to its last byte
        dex
        stx block_used
.read_block
        lda #0
        sta block_byte
        ; its bytes one after another; past the data they are padding
.next_byte
        jsr in_byte             ; the next byte
        bcs .done               ; the file has ended: so has the document
        ldx block_byte
        cpx block_used
        bcs .padding            ; past the data
        jsr page_byte           ; part of the page
.padding
        inc block_byte
        lda block_byte
        cmp #BLOCK_DATA
        bne .next_byte          ; more of the block
        dec blocks_left
        bne .next_block         ; more blocks
        inc in_page
        jmp .next_page          ; on to the next page
.done   rts
.not_geowrite
        jmp not_geowrite        ; say so, and leave

; Does:  Copies BLOCK_BUF's 254 bytes to TABLE_BUF.
; Wants: BLOCK_BUF.
; Gives: TABLE_BUF.
!zone keep_table
keep_table
        ldx #BLOCK_DATA-1
        ; copy it, last byte first
.copy_byte
        lda BLOCK_BUF,x
        sta TABLE_BUF,x
        dex
        cpx #BLOCK_LAST
        bne .copy_byte          ; down to byte 0
        rts

; Does:  Reads a real document: BLOCK_BUF holds its record index (track
;        and sector of each record). Each page record is a chain of
;        blocks, read with "U1" through a buffer channel from the source's
;        partition.
; Wants: BLOCK_BUF = the record index; the source's place.
; Gives: The pages' text emitted as PETSCII.
!zone read_real_document
read_real_document
        jsr keep_table          ; keep the index
        lda #LF_SRC
        jsr KERNAL_CLOSE        ; ROM: the file itself is not needed now
        jsr find_partition      ; which partition the blocks are in
        jsr dos_text_clear      ; build "#"
        lda #PET_HASH
        jsr dos_text_add        ; "#": a buffer channel
        lda #LF_BLOCK
        jsr open_file           ; open it
        bcc .open               ; open
        jmp quit                ; not open (the reason is printed): leave
.open   lda #0
        sta in_page
        ; read the pages until the first record that is not one
.next_page
        lda in_page
        cmp #GEO_PAGES
        beq .done               ; all pages read
        asl
        tax
        lda TABLE_BUF,x         ; its first block's track
        beq .done               ; none: the pages have ended
        sta chain_track
        lda TABLE_BUF+1,x       ; and sector
        sta chain_sector
        jsr page_starts         ; a page begins
        lda #0
        sta chain_blocks
        ; read its blocks one after another
.next_block
        inc chain_blocks
        lda chain_blocks
        cmp #CHAIN_MAX+1
        bcs .damaged            ; too many: the chain goes round in a loop
        jsr read_block          ; read the block
        lda in_page             ; the first page's first block: does it start
        bne .checked            ; like a geoWrite page (a ruler, or 0 for
        lda chain_blocks        ; geoWrite 1)?
        cmp #1
        bne .checked            ; not that block
        lda BLOCK_BUF+2
        beq .checked            ; geoWrite 1
        cmp #ESC_RULER
        beq .checked            ; geoWrite 2
        jmp not_geowrite        ; not a document: say so, and leave
.checked
        lda #BLOCK_LAST         ; the block's data: up to its last byte, or
        ldx BLOCK_BUF           ; in the chain's last block up to the byte
        bne .have_last          ; its link gives
        lda BLOCK_BUF+1
.have_last
        sta block_used
        lda #2                  ; the data starts after the link
        sta block_byte
        ; its bytes one after another
.next_byte
        lda block_used
        cmp block_byte
        bcc .block_done         ; past the last
        ldx block_byte
        lda BLOCK_BUF,x
        jsr page_byte           ; part of the page
        inc block_byte
        bne .next_byte          ; on to the next (none after byte 255)
.block_done
        lda BLOCK_BUF
        beq .page_done          ; the last block of the chain
        sta chain_track         ; on to the next block
        lda BLOCK_BUF+1
        sta chain_sector
        jmp .next_block         ; read it
.page_done
        inc in_page
        jmp .next_page          ; on to the next page
.done   rts
.damaged
        ldx #<m_damaged
        ldy #>m_damaged
        jsr print               ; say so
        jmp quit                ; and leave

; Does:  Works out the partition a block read goes to: the number at the
;        start of the source's prefix ("3:", "3//dir/:"), or 0 (the
;        current one).
; Wants: in_place's prefix.
; Gives: partition.
!zone find_partition
find_partition
.digit  = rd_work               ; the digit being added
        lda #0
        sta partition
        ldy #0
        ; read its digits
.next_char
        cpy in_place+PLACE_PREFIX_LEN
        beq .done               ; the end of the prefix
        lda in_place+PLACE_PREFIX,y
        sec
        sbc #PET_ZERO
        cmp #DIGITS_IN_BASE
        bcs .done               ; not a digit: the number has ended
        sta .digit
        lda partition           ; partition = partition * 10 + digit
        asl
        asl
        adc partition
        asl
        adc .digit
        sta partition
        iny
        bne .next_char          ; on to the next character
.done   rts

; Does:  Reads a block of the source's partition into BLOCK_BUF: "U1:6
;        partition track sector", then 256 bytes from the buffer channel.
;        A drive error ends the program, with its message.
; Wants: chain_track, chain_sector; partition; the buffer channel open.
; Gives: BLOCK_BUF = the block (its link first).
!zone read_block
read_block
.place  = rd_work               ; the byte of the block being read
        jsr dos_text_clear      ; build "U1:6 0 18 1"
        lda #PET_LETTER_U
        jsr dos_text_add        ; "U",
        lda #PET_ONE
        jsr dos_text_add        ; "1",
        lda #PET_COLON
        jsr dos_text_add        ; ":",
        lda #LF_BLOCK
        jsr dos_text_add_number ; the channel,
        lda #PET_SPACE
        jsr dos_text_add        ; " ",
        lda partition
        jsr dos_text_add_number ; the partition (0: the current one),
        lda #PET_SPACE
        jsr dos_text_add        ; " ",
        lda chain_track
        jsr dos_text_add_number ; the track,
        lda #PET_SPACE
        jsr dos_text_add        ; " ",
        lda chain_sector
        jsr dos_text_add_number ; the sector
        jsr send_command        ; read the block
        bcs .no_drive           ; the drive did not answer
        cmp #DOS_FIRST_ERROR
        bcs .error              ; the drive could not read it
        ldx #LF_BLOCK
        jsr KERNAL_CHKIN        ; ROM: read from the buffer
        bcs .no_drive           ; not possible
        lda #0
        sta IO_STATUS           ; (the KERNAL reads nothing while it is set)
        sta .place
        ; take its 256 bytes one after another
.next_byte
        jsr KERNAL_CHRIN        ; ROM: one byte of the block
        ldx .place
        sta BLOCK_BUF,x
        inc .place
        bne .next_byte          ; more to read
        jmp KERNAL_CLRCHN       ; ROM: back to the keyboard (and return)
.error  ldx #<m_block_error
        ldy #>m_block_error
        jsr print               ; "cannot read a block:"
        jsr print_drive_status  ; what the drive says, on a line of its own
        jmp quit                ; and leave
.no_drive
        ldx #<m_no_device
        ldy #>m_no_device
        jsr print               ; the drive is gone
        jmp quit                ; leave

; Does:  Adds a number to dos_text, in decimal, without leading zeros.
; Wants: A = the number (0 to 255).
; Gives: The digits added.
!zone dos_text_add_number
dos_text_add_number
.value  = rd_work+1             ; what is left of the number
.power  = rd_work+2             ; 0: hundreds, 1: tens
.digit  = rd_work+3             ; the digit being worked out
.started= rd_work+4             ; a digit has been added
        sta .value
        lda #0
        sta .power
        sta .started
        ; the hundreds, then the tens
.next_power
        lda #0
        sta .digit
        ldx .power
        ; take the power away as often as it goes
.take_power
        lda .value
        cmp tens_powers,x
        bcc .have_digit         ; it goes no more
        sbc tens_powers,x
        sta .value
        inc .digit
        bne .take_power         ; (always taken) once more
.have_digit
        lda .digit
        ora .started
        beq .digit_done         ; a leading zero: left out
        lda .digit
        ora #PET_ZERO
        jsr dos_text_add        ; the digit
        lda #1
        sta .started
.digit_done
        inc .power
        lda .power
        cmp #2
        bne .next_power         ; the tens
        lda .value
        ora #PET_ZERO
        jmp dos_text_add        ; the ones (and return from there)

tens_powers
        !byte 100, 10           ; the powers of ten before the ones

; Does:  Notes that a page record begins.
; Wants: Nothing.
; Gives: page_first = 1, skip_count = 0.
page_starts
        lda #1
        sta page_first          ; its first byte is next
        lda #0
        sta skip_count          ; no escape is being skipped
        rts

; Does:  Takes one byte of a page record's data: escapes are skipped (a
;        ruler, a font, a picture; and geoWrite 1's page header and
;        escapes), RETURN ends a line, a page break ends one that has text,
;        TAB goes to the next tab stop, and ASCII is turned into PETSCII.
; Wants: A = the byte; page_first, skip_count.
; Gives: What it stands for emitted.
!zone page_byte
page_byte
        ldx skip_count
        beq .not_skipping       ; no escape being skipped
        dec skip_count          ; part of one
        rts
.not_skipping
        ldx page_first
        beq .look               ; not the page's first byte
        ldx #0
        stx page_first
        cmp #0
        bne .look               ; a geoWrite 2 page
        lda #GEO1_HEADER_LEN-1  ; geoWrite 1: skip the page header
        sta skip_count
        rts
.look   ldx #SKIP_CODES-1
        ; is it an escape? look for it in the table, last first
.find_escape
        cmp skip_codes,x
        beq .escape             ; this one
        dex
        bpl .find_escape        ; the next in the table
        cmp #ASCII_CR
        beq .return             ; RETURN
        cmp #PAGE_BREAK
        beq .page_break         ; a page break
        cmp #ASCII_TAB
        beq .tab                ; a TAB
        cmp #ASCII_SPACE
        bcc .drop               ; another control code: dropped
        cmp #ASCII_DEL
        bcs .drop               ; not ASCII: dropped
        tax
        lda ascii_to_pet,x
        jmp emit                ; the character (and return from there)
.escape lda skip_lengths,x      ; skip the rest of the escape
        sta skip_count
.drop   rts                     ; (nothing more to do)
.return lda #PET_RETURN
        jmp emit                ; the line ends (and return from there)
.page_break
        lda in_column
        beq .drop               ; at the start of a line: nothing
        lda #PET_RETURN
        jmp emit                ; the line ends (and return from there)
.tab    jmp expand_tab          ; blanks to the next tab stop (and return)

; Escapes in a page, and how many bytes follow each.
skip_codes
        !byte ESC_RULER, NEWCARDSET, ESC_GRAPHICS, GEO1_ESC_A, GEO1_ESC_B, GEO1_PICTURE
skip_lengths
        !byte ESC_RULER_LEN-1, NEWCARDSET_LEN-1, ESC_GRAPHICS_LEN-1
        !byte GEO1_ESC_LEN-1, GEO1_ESC_LEN-1, GEO1_PICTURE_LEN-1

; GEOS's texts are ASCII
cvt_signature
        !raw "PRG formatted GEOS file V1.0"
cvt_signature_end
CVT_SIGNATURE_LEN = cvt_signature_end-cvt_signature
geos_class
        !raw "Write Image V"    ; a geoWrite document's class starts so

m_not_geowrite
            !pet "not a geowrite document or cvt file.", PET_RETURN, 0
m_damaged   !pet "the document's blocks are damaged.", PET_RETURN, 0
m_block_error
            !pet "cannot read a block:", PET_RETURN, 0

; the module's variables follow its code and tables (build.sh puts
; module_code_end after them)
BLOCK_BUF = module_code_end     ; a disk block
TABLE_BUF = BLOCK_BUF+256       ; the record table (or index)
partition = TABLE_BUF+256       ; the partition of a real document's blocks
last_used = partition+1         ; CVT: the last byte of a record's last block
blocks_left = last_used+1       ; CVT: blocks of the record left
block_used = blocks_left+1      ; data bytes in this block (CVT: how many; real: the last)
block_byte = block_used+1       ; the byte of the block at hand
chain_track = block_byte+1      ; a real document: the next block's track
chain_sector = chain_track+1    ; and sector
chain_blocks = chain_sector+1   ; blocks of the page read (a guard against loops)
in_page = chain_blocks+1        ; the page being read
skip_count = in_page+1          ; bytes of an escape still to skip
page_first = skip_count+1       ; the next byte is a page's first
rd_work = page_first+1          ; work bytes of a routine (local names)
module_end = rd_work+5
;@@ writer
* = WRITER_AREA
        !byte MODULE_WRITER, FORMAT_GEOWRITE ; the writer for geoWrite,
        !word emit, program_vars_end ; made for this CONV
        jmp geowrite_writer     ; one character
        jmp geowrite_start      ; the start of the file (each pass)
        jmp geowrite_end        ; its end

; Does:  The start of a CVT file of a geoWrite document. The first pass
;        only measures the pages (page_sizes, page_count); the second
;        writes the CVT file's first three blocks (the directory entry and
;        signature, the INFO block, the record table), then the pages, each
;        padded to whole blocks.
; Wants: counting; in the second pass, page_sizes and page_count;
;        out_name.
; Gives: The head written (second pass); the page state reset.
!zone geowrite_start
geowrite_start
        lda #0                  ; no page yet, at a block's start
        sta page_index
        sta page_open
        sta block_pos
        lda counting
        beq .write_head         ; the second pass
        rts                     ; the first: nothing to write yet
.write_head
        jsr make_geos_name      ; the document's name, in ASCII
        jsr count_doc_blocks    ; its size in blocks
        ; the first block: bytes 2-31 of the directory entry,
        lda #GEOS_USR
        jsr out_byte            ; a USR file,
        lda #0
        jsr out_byte            ; its first block (Convert finds one)
        lda #0
        jsr out_byte            ; (track and sector)
        ldx #<geo_name
        ldy #>geo_name
        lda #GEOS_NAME_LEN
        jsr out_bytes           ; its name,
        lda #0
        jsr out_byte            ; its INFO block (Convert finds one)
        lda #0
        jsr out_byte            ; (track and sector)
        lda #GEOS_VLIR
        jsr out_byte            ; a VLIR file,
        lda #GEOS_APPL_DATA
        jsr out_byte            ; an application's document,
        ldx #<geos_date
        ldy #>geos_date
        lda #GEOS_DATE_LEN
        jsr out_bytes           ; its date,
        lda doc_blocks
        jsr out_byte            ; its size in blocks;
        lda doc_blocks+1
        jsr out_byte            ; (high byte)
        ldx #<cvt_signature
        ldy #>cvt_signature
        lda #CVT_SIGNATURE_LEN
        jsr out_bytes           ; then the signature,
        lda #BLOCK_DATA-CVT_SIGNATURE_AT-CVT_SIGNATURE_LEN
        jsr out_zeros           ; and zeros to the block's end
        ldx #<geo_info_block
        ldy #>geo_info_block
        lda #BLOCK_DATA
        jsr out_bytes           ; the second block: the INFO block
        lda #0                  ; the third: the record table
        sta page_index
        ; each record: the pages' blocks and last bytes, then empty ones
.next_record
        lda page_index
        cmp page_count
        bcs .empty_record       ; past the pages
        tax
        jsr page_blocks         ; its blocks and last byte
        sty wr_work
        jsr out_byte            ; the blocks
        lda wr_work
        jsr out_byte            ; the last byte
        jmp .record_done        ; next
.empty_record
        lda #0
        jsr out_byte            ; in use but empty: 0, $ff
        lda #RECORD_EMPTY
        jsr out_byte            ; (the $ff)
.record_done
        inc page_index
        lda page_index
        cmp #GEOS_RECORDS
        bne .next_record        ; more records
        lda #0                  ; the pages follow, from the first
        sta page_index
        rts

; Does:  Works out the blocks a page takes in the CVT file, and its last
;        block's last byte (bytes used + 1, as a block's link holds it).
; Wants: X = the page; page_sizes.
; Gives: A = the blocks, Y = the last byte.
!zone page_blocks
page_blocks
        txa
        asl
        tax
        lda page_sizes,x
        sta size_left
        lda page_sizes+1,x
        sta size_left+1
        lda #0
        sta blocks_counted
        ; count the blocks it fills
.next_block
        inc blocks_counted
        lda size_left+1
        bne .full_block         ; 256 bytes or more left
        lda size_left
        cmp #BLOCK_DATA+1
        bcc .last_block         ; it fits in this block
.full_block
        lda size_left           ; a whole block of it
        sec
        sbc #BLOCK_DATA
        sta size_left
        lda size_left+1
        sbc #0
        sta size_left+1
        jmp .next_block         ; and the next
.last_block
        ldy size_left
        iny                     ; the last byte: bytes used + 1
        lda blocks_counted
        rts

; Does:  Works out the document's size: 2 blocks (the index and the INFO
;        block) and the pages'.
; Wants: page_count, page_sizes.
; Gives: doc_blocks.
!zone count_doc_blocks
count_doc_blocks
.page   = wr_work               ; the page being counted
        lda #2
        sta doc_blocks
        lda #0
        sta doc_blocks+1
        sta .page
        ; add each page's blocks
.next_page
        ldx .page
        cpx page_count
        beq .done               ; all counted
        jsr page_blocks         ; its blocks
        clc
        adc doc_blocks
        sta doc_blocks
        bcc .counted            ; no carry into the high byte
        inc doc_blocks+1
.counted
        inc .page
        jmp .next_page          ; the next page
.done   rts

; Does:  Makes the document's name for GEOS: the target's name in ASCII,
;        without ".cvt" at its end, padded with $a0 to 16 characters.
; Wants: out_name, out_name_len.
; Gives: geo_name, geo_name_len.
!zone make_geos_name
make_geos_name
        lda #0
        sta geo_name_len
        ldy #0
        ; convert the name's characters one by one
.next_char
        cpy out_name_len
        beq .converted          ; all of them
        ldx out_name,y
        lda pet_to_ascii,x
        beq .skip               ; nothing in ASCII: left out
        ldx geo_name_len
        sta geo_name,x
        inc geo_name_len
.skip   iny
        bne .next_char          ; the next one
.converted
        lda geo_name_len
        cmp #CVT_SUFFIX_LEN+1
        bcc .pad                ; too short to have ".cvt" and a name
        sec
        sbc #CVT_SUFFIX_LEN
        tax                     ; where ".cvt" would start
        ldy #0
        ; compare its last four characters with ".cvt", in either case
.suffix_char
        lda geo_name,x
        ora #ASCII_CASE_BIT
        cmp cvt_suffix,y
        bne .pad                ; not ".cvt"
        inx
        iny
        cpy #CVT_SUFFIX_LEN
        bne .suffix_char        ; more to compare
        lda geo_name_len        ; ".cvt": it goes
        sec
        sbc #CVT_SUFFIX_LEN
        sta geo_name_len
.pad    ldx geo_name_len
        ; pad it to 16 characters
.pad_char
        cpx #GEOS_NAME_LEN
        bcs .done               ; 16 characters
        lda #GEOS_NAME_PAD
        sta geo_name,x
        inx
        bne .pad_char           ; (always taken) the next
.done   rts

; Does:  The writer for geoWrite: puts a PETSCII character into the
;        document's pages (what ASCII lacks is dropped).
; Wants: A = the character.
; Gives: See geo_text and geo_return.
!zone geowrite_writer
geowrite_writer
        cmp #PET_RETURN
        beq geo_return          ; the end of a line
        tax
        lda pet_to_ascii,x
        bne geo_text            ; a character in ASCII
        rts                     ; none: dropped

; Does:  Puts a character of text into the page: a new page when the page
;        is full; every 70 characters count as a line.
; Wants: A = the character in ASCII; the page state.
; Gives: It written (see geo_put).
!zone geo_text
geo_text
        sta wr_byte
        lda page_open
        beq .new_page           ; no page yet
        lda page_lines
        cmp #GEO_LINES
        bcs .next_page          ; the page has its lines
        jsr page_full           ; or its bytes?
        bcc .put                ; no: room on it
.next_page
        jsr geo_close_page      ; end it
.new_page
        jsr geo_new_page        ; and start one
.put    lda wr_byte
        jsr geo_put             ; the character
        inc page_column
        lda page_column
        cmp #GEO_LINE_CHARS
        bne .done               ; the line goes on
        lda #0                  ; a line's worth
        sta page_column
        inc page_lines
.done   rts

; Does:  RETURN: the line ends, and the page with it when it has its
;        lines.
; Wants: The page state.
; Gives: The RETURN written; maybe a new page.
!zone geo_return
geo_return
        lda page_open
        beq .new_page           ; no page yet
        jsr page_full           ; is it full?
        bcc .put                ; no: room on it
        jsr geo_close_page      ; yes: end it
.new_page
        jsr geo_new_page        ; and start one
.put    lda #ASCII_CR
        jsr geo_put             ; the RETURN
        lda #0
        sta page_column
        inc page_lines
        lda page_lines
        cmp #GEO_LINES
        bcc .done               ; room for more lines
        jmp geo_close_page      ; the page has its lines (and return)
.done   rts

; Does:  Tells whether the page has GEO_TEXT_MAX bytes of text.
; Wants: page_len.
; Gives: Carry set if it has, else clear.
page_full
        lda page_len
        cmp #<GEO_TEXT_MAX
        lda page_len+1
        sbc #>GEO_TEXT_MAX
        rts

; Does:  Writes a byte of a page, counting it (it goes on into
;        count_block_pos).
; Wants: A = the byte.
; Gives: It written; page_len one more.
!zone geo_put
geo_put jsr out_byte            ; write it
        inc page_len
        bne count_block_pos     ; no carry into the high byte
        inc page_len+1          ; (and on into count_block_pos)

; Does:  Counts a byte of the pages in the current block of the CVT file.
; Wants: block_pos.
; Gives: block_pos one more (0 again at a new block).
count_block_pos
        inc block_pos
        lda block_pos
        cmp #BLOCK_DATA
        bne .done               ; the block goes on
        lda #0                  ; a new block
        sta block_pos
.done   rts

; Does:  Starts a page: its ruler and font come first. More than 61 pages:
;        the text is too long for geoWrite, and the program ends.
; Wants: page_index.
; Gives: page_open = 1; the page's head written.
!zone geo_new_page
geo_new_page
        lda page_index
        cmp #GEO_PAGES
        bcc .room               ; another page is allowed
        ldx #<m_too_long
        ldy #>m_too_long
        jsr print               ; say so
        jmp quit                ; and leave (conv.tmp is deleted)
.room   lda #1
        sta page_open
        lda #0
        sta page_len
        sta page_len+1
        sta page_lines
        sta page_column
        sta wr_work
        ; write the header, byte by byte
.header_byte
        ldx wr_work
        lda geo_page_header,x
        jsr out_byte            ; one byte
        jsr count_block_pos     ; of the block
        inc wr_work
        lda wr_work
        cmp #GEO_HEADER_LEN
        bne .header_byte        ; more to write
        rts

; Does:  Ends the page: in the first pass its size is kept; in the second,
;        zeros fill its last block.
; Wants: page_open; counting; page_len.
; Gives: page_open = 0; page_sizes (first pass); page_index one more.
!zone geo_close_page
geo_close_page
        lda page_open
        beq .done               ; no page is open
        lda #0
        sta page_open
        lda counting
        beq .pad                ; the second pass
        lda page_index          ; the first: keep the size
        asl
        tax
        lda page_len
        clc
        adc #GEO_HEADER_LEN     ; the header and the text
        sta page_sizes,x
        lda page_len+1
        adc #0
        sta page_sizes+1,x
        jmp .next               ; on to the next page
        ; zeros up to the block's end
.pad    lda block_pos
        beq .next               ; the block is full
        lda #0
        jsr out_byte            ; a zero
        jsr count_block_pos     ; of the block
        jmp .pad                ; and the next
.next   inc page_index
.done   rts

; Does:  The end of the document: the last page ends (an empty document
;        gets one page). In the first pass, the pages are counted.
; Wants: The page state; counting.
; Gives: page_count (first pass).
!zone geowrite_end
geowrite_end
        jsr geo_close_page      ; the last page ends
        lda page_index
        bne .counted            ; there is a page
        jsr geo_new_page        ; an empty document: one empty page
        jsr geo_close_page      ; (ended at once)
.counted
        lda counting
        beq .done               ; the second pass
        lda page_index
        sta page_count          ; the first: this many pages
.done   rts

; GEOS's texts are ASCII
cvt_signature
        !raw "PRG formatted GEOS file V1.0"
cvt_signature_end
CVT_SIGNATURE_LEN = cvt_signature_end-cvt_signature
cvt_suffix
        !raw ".cvt"
geos_date
        !byte 90, 1, 1, 12, 0   ; 1 January 1990, noon (there is no clock to read)

m_too_long  !pet "too long for geowrite: at most", PET_RETURN
            !pet "61 pages.", PET_RETURN, 0

; the module's variables follow its code and tables (build.sh puts
; module_code_end after them)
wr_byte = module_code_end       ; the character being written
wr_work = wr_byte+1             ; a work byte
page_index = wr_work+1          ; the page being written
page_open = page_index+1        ; a page has been started
page_len = page_open+1          ; its bytes of text
page_lines = page_len+2         ; its lines
page_column = page_lines+1      ; characters on its line
block_pos = page_column+1       ; bytes into the CVT file's block
page_sizes = block_pos+1        ; each page's size (first pass)
page_count = page_sizes+GEO_PAGES*2 ; how many pages the first pass made
size_left = page_count+1        ; page_blocks: bytes of the page left
blocks_counted = size_left+2    ; page_blocks: blocks counted
doc_blocks = blocks_counted+1   ; the document's size in blocks
geo_name_len = doc_blocks+2     ;
geo_name = geo_name_len+1       ; the document's name, in ASCII
module_end = geo_name+GEOS_NAME_LEN
