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
; CONV's screen dump modules: conv.r.screen, conv.w.screen.
;
; A dump is a screen's memory saved to a file: its screen codes, row
; after row, and colour memory after them if that was saved too. The
; screens: the C64's (40 x 25, at $0400), the VIC-20's (22 x 23, at
; $1e00) and one of 80 columns (80 x 25): the PET's (at $8000) or the
; C128's VDC, whose attribute memory has the RGBI colour, reverse (bit 6)
; and the other character set (bit 7).
;
; Reading: a file 2 bytes longer than one of the sizes a dump has (the
; screen, its whole 1K, either with colour memory after it) starts with
; a load address. Colour memory is there if the file has room for it.
; Rows lose their blanks at the end, blank rows at the bottom go;
; reversed characters are given as RVS ON ... RVS OFF, and a colour that
; changes (on a character that is not a blank) as its colour code.
; Writing: the text is printed on an empty screen as the C64 prints it:
; RETURN goes to the next row (unless the row before has just filled
; up), and the RVS and colour codes, the cursor keys, HOME and CLR work.
; The file is a PRG file with the screen's address, the screen codes and
; then, if asked for, colour memory. Text that goes past the bottom of
; the screen is too long for it.
;
; Each section below is a module of its own: build.sh assembles the
; "common" section with the "reader" or the "writer" one, after the
; symbols of conv.prg, into conv.r.NAME or conv.w.NAME (see conv.asm).
;======================================================================
;@@ common
SCREEN_CODE_BITS= %01111111     ; a screen code without its reverse bit
SCREEN_LOW_BITS = %00111111
SCREEN_BIT_6    = %01000000
SCREEN_BIT_5    = %00100000
VDC_REVERSE     = %01000000     ; the VDC's attribute: reversed
DUMP_SIZES      = 5             ; screen, its 1K, both with colours; two 1Ks
SIZE_SCREEN     = 0             ; (where each is in its machine's five)
SIZE_REGION     = 1
SIZE_SCREEN_COLOURS = 2
SIZE_REGION_COLOURS = 3
LOAD_ADDRESS_LEN= 2
COLOURS         = 16
;@@ reader
* = READER_AREA
        !byte MODULE_READER, FORMAT_SCREEN ; the reader for screen dumps,
        !word emit, program_vars_end ; made for this CONV
        jmp screen_reader       ; read all of the source

cell_ptr        = screen_ptr    ; (shared pointer) the row's screen codes
colour_ptr      = heap_ptr      ; (shared pointer) the row's colour memory

; Does:  The reader for screen dumps (C64, VIC-20, PET or C128 80
;        columns): with its first byte the whole dump is in the input
;        buffer. Each row is a line, without the blanks at its end; blank
;        rows count only if text follows; reversed characters are given
;        with RVS ON and RVS OFF, and colours (if the dump has colour
;        memory) with colour codes when they change.
; Wants: The source open (in_byte); in_option (the screen).
; Gives: The text emitted as PETSCII.
!zone screen_reader
screen_reader
        jsr in_byte             ; the first byte, and the rest with it
        bcc .read               ; there is one
        rts                     ; an empty file: no text
.read   jsr dump_layout         ; where the screen and colour memory are
        lda #0
        sta rd_row
        sta rd_pending
        ; one row after another
.next_row
        jsr row_end             ; up to its last character that is not a blank
        lda rd_end
        bne .text               ; it has some
        inc rd_pending          ; a blank row counts only if text follows
        jmp .row_done           ; on to the next
.text   jsr pending_rows        ; the blank rows before it
        ldy #0
        ; one character after another, to the row's last
.next_char
        sty rd_col
        jsr cell_code           ; its screen code (bit 7: reversed)
        sta rd_code
        jsr colour_change       ; its colour, if it is another
        lda rd_code
        and #SCREEN_REVERSE
        beq .normal             ; not reversed
        lda in_rvs
        bne .put                ; reversed already
        lda #1
        sta in_rvs
        lda #PET_RVS_ON
        jsr emit                ; reversed from here
        jmp .put                ; then the character
.normal jsr reverse_ends        ; reversed up to here
.put    lda rd_code
        and #SCREEN_CODE_BITS
        jsr screen_to_pet       ; the character
        jsr emit                ; passed on
        ldy rd_col
        iny
        cpy rd_end
        bne .next_char          ; more on the row
        jsr reverse_ends        ; reverse ends with the row
        lda #PET_RETURN
        jsr emit                ; and so does the line
.row_done
        clc                     ; the next row's screen codes
        lda cell_ptr
        adc rd_cols
        sta cell_ptr
        bcc .colour_row         ; no carry into the high byte
        inc cell_ptr+1
.colour_row
        clc                     ; and colour memory
        lda colour_ptr
        adc rd_cols
        sta colour_ptr
        bcc .count_row          ; no carry into the high byte
        inc colour_ptr+1
.count_row
        inc rd_row
        lda rd_row
        cmp rd_rows
        bne .next_row           ; more rows
        rts                     ; (blank rows at the bottom are dropped)

; Does:  Emits a RETURN for each blank row counted.
; Wants: rd_pending.
; Gives: rd_pending = 0.
!zone pending_rows
pending_rows
        ; one after another
.next_row
        lda rd_pending
        beq .done               ; none (left)
        lda #PET_RETURN
        jsr emit                ; an empty line
        dec rd_pending
        jmp .next_row           ; the next
.done   rts

; Does:  Works out the screen's size, and from the size of the dump where
;        its screen codes and colour memory are (after a load address or
;        not; with colour memory or not). A dump shorter than the screen
;        gets blanks after it.
; Wants: in_option; the dump in the input buffer (in_end).
; Gives: rd_machine, rd_cols, rd_rows; cell_ptr; colour_ptr and
;        rd_colours (0: no colour memory).
!zone dump_layout
dump_layout
.size   = rd_work               ; 2: the bytes after a load address
        lda in_option
        and #SCREEN_MACHINE
        sta rd_machine
        tax
        lda screen_cols,x
        sta rd_cols
        lda screen_rows,x
        sta rd_rows
        lda screen_defaults,x
        sta rd_current          ; text that has no colour has this one
        lda rd_machine          ; the machine's sizes: X = machine * 5
        asl
        asl
        adc rd_machine
        sta rd_sizes
        lda #<IN_BUF            ; the dump starts with the buffer,
        sta cell_ptr
        lda #>IN_BUF
        sta cell_ptr+1
        sec                     ; and is as long as the data in it
        lda in_end
        sbc #<IN_BUF
        sta rd_body
        lda in_end+1
        sbc #>IN_BUF
        sta rd_body+1
        lda in_eof
        beq .colours            ; more than the buffer holds: no load address
        sec                     ; 2 bytes fewer: one of the sizes?
        lda rd_body
        sbc #LOAD_ADDRESS_LEN
        sta .size
        lda rd_body+1
        sbc #0
        sta .size+1
        ldx rd_sizes
        ldy #DUMP_SIZES
        ; compare with each of the machine's sizes
.compare
        lda screen_sizes_low,x
        cmp .size
        bne .next_size          ; another size
        lda screen_sizes_high,x
        cmp .size+1
        beq .load_address       ; this one
.next_size
        inx
        dey
        bne .compare            ; more sizes
        beq .colours            ; (always taken) no load address
.load_address
        lda .size               ; the dump is after it
        sta rd_body
        lda .size+1
        sta rd_body+1
        lda #<IN_BUF+LOAD_ADDRESS_LEN
        sta cell_ptr
        lda #>IN_BUF+LOAD_ADDRESS_LEN
        sta cell_ptr+1
        ; colour memory: after the screen's whole 1K (or 512, 2K) if there
        ; is room for it there, else after the screen if there is room
.colours
        lda #1
        sta rd_colours
        ldx rd_sizes
        lda rd_body
        cmp screen_sizes_low+SIZE_REGION_COLOURS,x
        lda rd_body+1
        sbc screen_sizes_high+SIZE_REGION_COLOURS,x
        bcc .no_region          ; not after the 1K
        ldy #SIZE_REGION
        jmp colour_after        ; after the 1K (and return from there)
.no_region
        lda rd_body
        cmp screen_sizes_low+SIZE_SCREEN_COLOURS,x
        lda rd_body+1
        sbc screen_sizes_high+SIZE_SCREEN_COLOURS,x
        bcc .no_colours         ; not after the screen
        ldy #SIZE_SCREEN
        jmp colour_after        ; after the screen (and return from there)
.no_colours
        lda #0
        sta rd_colours          ; no colour memory
        lda rd_body
        cmp screen_sizes_low+SIZE_SCREEN,x
        lda rd_body+1
        sbc screen_sizes_high+SIZE_SCREEN,x
        bcs .done               ; the whole screen is there
        jmp fill_screen         ; blanks after the dump (and return from there)
.done   rts

; Does:  Sets colour_ptr a number of bytes after the start of the screen
;        codes.
; Wants: Y = which of the sizes (SIZE_...); cell_ptr; rd_sizes.
; Gives: colour_ptr.
colour_after
        tya
        clc
        adc rd_sizes
        tax
        clc
        lda cell_ptr
        adc screen_sizes_low,x
        sta colour_ptr
        lda cell_ptr+1
        adc screen_sizes_high,x
        sta colour_ptr+1
        rts

; Does:  Puts blanks after a dump that is shorter than the screen, up to
;        its end (the input buffer has room for them).
; Wants: cell_ptr, rd_body (the dump's screen codes), the screen's size.
; Gives: The rest of the screen blank; colour_ptr used.
!zone fill_screen
fill_screen
.left   = rd_work               ; 2: blanks still to put there
        clc                     ; (colour_ptr is not used: no colours)
        lda cell_ptr
        adc rd_body
        sta colour_ptr
        lda cell_ptr+1
        adc rd_body+1
        sta colour_ptr+1
        ldx rd_sizes
        sec
        lda screen_sizes_low+SIZE_SCREEN,x
        sbc rd_body
        sta .left
        lda screen_sizes_high+SIZE_SCREEN,x
        sbc rd_body+1
        sta .left+1
        ldy #0
        ; one blank after another
.blank  lda #SCREEN_SPACE
        sta (colour_ptr),y
        inc colour_ptr
        bne .count              ; still within the same 256 bytes
        inc colour_ptr+1
.count  lda .left
        bne .low_byte           ; no borrow from the high byte
        dec .left+1
.low_byte
        dec .left
        lda .left
        ora .left+1
        bne .blank              ; more to put
        rts

; Does:  Finds the row's last character that is not a blank.
; Wants: cell_ptr = the row; rd_cols.
; Gives: rd_end = the characters up to it (0 when it is all blanks); Z
;        set if so.
!zone row_end
row_end ldy rd_cols
        ; from the end of the row back to a character that is not a blank
.back   tya
        beq .done               ; the start of the row: all blanks
        dey
        jsr cell_code           ; this character
        cmp #SCREEN_SPACE
        beq .back               ; a blank: further back
        iny                     ; the end is after it
.done   sty rd_end
        rts

; Does:  Gives the screen code of a character in the row, with bit 7 set
;        if it is reversed (on the VDC also by its attribute).
; Wants: Y = the column; cell_ptr, colour_ptr; rd_machine, rd_colours.
; Gives: A = the code. Y is kept.
!zone cell_code
cell_code
        lda rd_machine
        cmp #SCREEN_80
        bne .code               ; not the VDC
        lda rd_colours
        beq .code               ; no attributes
        lda (colour_ptr),y
        and #VDC_REVERSE
        beq .code               ; not reversed by its attribute
        lda (cell_ptr),y
        eor #SCREEN_REVERSE     ; reversed
        rts
.code   lda (cell_ptr),y
        rts

; Does:  Emits the colour code of a character, if there is colour memory,
;        it is not a blank and its colour is not the one before.
; Wants: rd_code, rd_col; colour_ptr, rd_colours; rd_current.
; Gives: The colour code emitted if need be; rd_current.
!zone colour_change
colour_change
        lda rd_colours
        beq .done               ; no colour memory
        lda rd_code
        cmp #SCREEN_SPACE
        beq .done               ; a blank: its colour does not show
        ldy rd_col
        lda (colour_ptr),y
        ldx rd_machine
        and screen_masks,x      ; the colour
        cpx #SCREEN_80
        bne .colour             ; a VIC-II colour
        tax
        lda vdc_to_vic,x        ; the VDC's: as the VIC-II's
.colour cmp rd_current
        beq .done               ; the same as before
        sta rd_current
        tax
        lda pet_colours,x
        jmp emit                ; its code (and return from there)
.done   rts

; Does:  Turns a screen code into PETSCII (as SpeedScript's INTOAS does).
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
rd_machine = module_code_end    ; the screen (SCREEN_...)
rd_cols = rd_machine+1          ; its columns,
rd_rows = rd_cols+1             ; rows
rd_sizes = rd_rows+1            ; and where its sizes are in screen_sizes_...
rd_body = rd_sizes+1            ; 2: the dump's size after a load address
rd_colours = rd_body+2          ; 1 if colour memory is there
rd_row  = rd_colours+1          ; the row being read
rd_col  = rd_row+1              ; the column
rd_end  = rd_col+1              ; the end of the row's text
rd_code = rd_end+1              ; the character's screen code
rd_current = rd_code+1          ; the colour given last (VIC-II colours)
rd_pending = rd_current+1       ; blank rows not given yet
rd_work = rd_pending+1          ; 2 work bytes (local names)
module_end = rd_work+2
;@@ writer
* = WRITER_AREA
        !byte MODULE_WRITER, FORMAT_SCREEN ; the writer for screen dumps,
        !word emit, program_vars_end ; made for this CONV
        jmp screen_writer       ; one character
        jmp screen_start        ; the start of the file (each pass)
        jmp screen_end          ; its end

; The screen being printed on is kept at the top of the output buffer,
; which is written only at the end (at most 4002 bytes, from its start).
DUMP_BUF_SIZE   = 4096
SCREEN_BUF      = OUT_BUF_END-DUMP_BUF_SIZE ; the screen codes
COLOUR_OFFSET   = 2048          ; and colour memory after them
COLOUR_BUF      = SCREEN_BUF+COLOUR_OFFSET
SCREEN_ADDRESS_LOW = 0          ; each screen's address is a multiple of 256
PET_SHIFT_RETURN= $8d
PET_CURSOR_RIGHT= $1d
PET_CURSOR_LEFT = $9d

row_ptr         = word_ptr      ; (shared pointer) the row's screen codes
attr_ptr        = window_ptr    ; (shared pointer) the row's colour memory

; Does:  The start of a dump: an empty screen, its text colour the usual
;        one.
; Wants: out_option (the screen, colours or not).
; Gives: wr_machine, wr_cols, wr_rows, wr_default; the screen cleared,
;        the cursor at HOME.
screen_start
        lda out_option
        and #SCREEN_MACHINE
        sta wr_machine
        tax
        lda screen_cols,x
        sta wr_cols
        lda screen_rows,x
        sta wr_rows
        lda screen_default_attrs,x
        sta wr_default
        sta wr_attr
        lda #0
        sta out_rvs
        jmp clear_screen        ; (and return from there)

; Does:  The writer for screen dumps: prints a PETSCII character on the
;        screen, as the C64 does: RETURN (and SHIFT+RETURN), RVS ON and
;        OFF, the colours, the cursor keys, HOME and CLR; other controls do
;        nothing. Text that runs below the screen ends the program.
; Wants: A = the character; the cursor (wr_row, wr_col, row_ptr).
; Gives: The screen changed; the cursor moved.
!zone screen_writer
screen_writer
        cmp #PET_RETURN
        beq .return             ; the end of a line
        cmp #PET_SHIFT_RETURN
        beq .return             ; (SHIFT+RETURN too)
        cmp #PET_RVS_ON
        bne .not_rvs_on         ; not RVS ON
        lda #1
        sta out_rvs             ; reversed from here
        rts
.not_rvs_on
        cmp #PET_RVS_OFF
        bne .not_rvs_off        ; not RVS OFF
        lda #0
        sta out_rvs             ; normal from here
        rts
.not_rvs_off
        ldx #COLOURS-1
        ; a colour code? last first
.colour cmp pet_colours,x
        beq .set_colour         ; this colour
        dex
        bpl .colour             ; the next
        ldx #0                  ; (for the cursor keys: the row above has not
        cmp #KEY_CURSOR_DOWN    ; just filled up after them)
        beq .cursor_down        ; down
        cmp #KEY_CURSOR_UP
        beq .cursor_up          ; up
        cmp #PET_CURSOR_RIGHT
        beq .cursor_right       ; right
        cmp #PET_CURSOR_LEFT
        beq .cursor_left        ; left
        cmp #KEY_HOME
        bne .not_home           ; not HOME
        jmp home                ; HOME (and return from there)
.not_home
        cmp #PET_CLEAR
        bne .character          ; not CLR
        jmp clear_screen        ; CLR (and return from there)
.return lda #0
        sta out_rvs             ; reverse ends with the line
        lda wr_wrapped
        beq .next_row           ; the row has not just filled up
        lda #0                  ; it has: this RETURN only ends it
        sta wr_wrapped
        rts
.next_row
        lda #0
        sta wr_col
        jmp row_down            ; the next row (and return from there)
.set_colour
        stx wr_work             ; colour memory for colour X:
        lda wr_machine          ; screen_attrs + machine * 16 + X
        asl
        asl
        asl
        asl
        ora wr_work
        tax
        lda screen_attrs,x
        sta wr_attr
        rts
.cursor_down
        stx wr_wrapped
        jmp row_down            ; (and return from there)
.cursor_up
        stx wr_wrapped
        lda wr_row
        beq .done               ; the top row
        dec wr_row
        jmp set_row             ; the row above (and return from there)
.cursor_right
        stx wr_wrapped
        inc wr_col
        lda wr_col
        cmp wr_cols
        bne .done               ; still on the row
        stx wr_col
        jmp row_down            ; the next row (and return from there)
.cursor_left
        stx wr_wrapped
        lda wr_col
        beq .row_above          ; the first column
        dec wr_col
        rts
.row_above
        lda wr_row
        beq .done               ; the top row: nowhere to go
        dec wr_row
        ldx wr_cols
        dex
        stx wr_col              ; the last column of the row above
        jmp set_row             ; (and return from there)
.character
        jsr norm_pet            ; the usual code
        cmp #PET_FIRST_VISIBLE
        bcc .done               ; another control code: nothing
        cmp #PET_CONTROL_RANGE_2
        bcc .visible            ; $20-$7f
        cmp #PET_SHIFTED_RANGE
        bcc .done               ; $80-$9f: other control codes
.visible
        ldx wr_row
        cpx wr_rows
        bcs .too_long           ; below the screen
        jsr pet_to_screen       ; its screen code
        ldx out_rvs
        beq .put                ; not reversed
        ora #SCREEN_REVERSE
.put    ldy wr_col
        sta (row_ptr),y
        lda wr_attr
        sta (attr_ptr),y        ; in its colour
        lda #0
        sta wr_wrapped
        iny
        sty wr_col
        cpy wr_cols
        bne .done               ; still on the row
        sta wr_col              ; the row is full: on to the next
        lda #1
        sta wr_wrapped          ; (a RETURN now only ends this one)
        jmp row_down            ; (and return from there)
.done   rts
.too_long
        ldx #<m_too_long
        ldy #>m_too_long
        jsr print               ; say so
        jmp quit                ; and leave (conv.tmp is deleted)

; Does:  Moves the cursor down a row (it can be one below the screen,
;        where nothing can be printed).
; Wants: wr_row, wr_rows.
; Gives: wr_row, row_ptr, attr_ptr.
!zone row_down
row_down
        lda wr_row
        cmp wr_rows
        bcs .done               ; below the screen already
        inc wr_row
        jmp set_row             ; (and return from there)
.done   rts

; Does:  Puts blanks all over the screen in the usual colour; then HOME
;        (it goes on into home).
; Wants: wr_default; the screen's size.
; Gives: The screen cleared; the cursor at HOME.
!zone clear_screen
clear_screen
.left   = wr_count              ; 2: characters still to clear
        lda #<SCREEN_BUF
        sta row_ptr
        lda #>SCREEN_BUF
        sta row_ptr+1
        lda #<COLOUR_BUF
        sta attr_ptr
        lda #>COLOUR_BUF
        sta attr_ptr+1
        ldx wr_machine
        lda screen_cells_low,x
        sta .left
        lda screen_cells_high,x
        sta .left+1
        ldy #0
        ; one character after another
.blank  lda #SCREEN_SPACE
        sta (row_ptr),y
        lda wr_default
        sta (attr_ptr),y
        inc row_ptr
        inc attr_ptr            ; (both move within the same 256 bytes)
        bne .count              ; still within the same 256 bytes
        inc row_ptr+1
        inc attr_ptr+1
.count  lda .left
        bne .low_byte           ; no borrow from the high byte
        dec .left+1
.low_byte
        dec .left
        lda .left
        ora .left+1
        bne .blank              ; more to clear
        ; then HOME

; Does:  Puts the cursor at HOME (it goes on into set_row).
; Wants: Nothing.
; Gives: wr_row = wr_col = 0, wr_wrapped = 0; row_ptr, attr_ptr.
home    lda #0
        sta wr_row
        sta wr_col
        sta wr_wrapped
        ; and the row's place in the screen

; Does:  Works out where the cursor's row is in the screen and in colour
;        memory.
; Wants: wr_row, wr_cols.
; Gives: row_ptr, attr_ptr.
set_row lda #<SCREEN_BUF
        sta row_ptr
        lda #>SCREEN_BUF
        sta row_ptr+1
        ldx wr_row
        ; add a row's width for each row above it
.add_row
        cpx #0
        beq .rows_added         ; all of them
        clc
        lda row_ptr
        adc wr_cols
        sta row_ptr
        bcc .next_row           ; no carry into the high byte
        inc row_ptr+1
.next_row
        dex
        jmp .add_row            ; the next
.rows_added
        lda row_ptr             ; colour memory: as far into its buffer
        sta attr_ptr
        clc
        lda row_ptr+1
        adc #>COLOUR_OFFSET
        sta attr_ptr+1
        rts

; Does:  The end of a dump: writes the load address, the screen codes
;        and, if asked for, colour memory.
; Wants: wr_machine; out_option; the screen in SCREEN_BUF.
; Gives: The dump written.
!zone screen_end
screen_end
        lda #SCREEN_ADDRESS_LOW
        jsr out_byte            ; the load address,
        ldx wr_machine
        lda screen_address_high,x
        jsr out_byte            ; its high byte
        lda #<SCREEN_BUF
        ldx #>SCREEN_BUF
        jsr out_cells           ; the screen codes
        lda out_option
        and #SCREEN_COLOURS
        beq .done               ; no colour memory
        lda #<COLOUR_BUF
        ldx #>COLOUR_BUF
        jmp out_cells           ; colour memory (and return from there)
.done   rts

; Does:  Writes a screen's worth of bytes.
; Wants: A/X = their address (low/high); wr_machine.
; Gives: The bytes written (see out_byte).
!zone out_cells
out_cells
.left   = wr_count              ; 2: bytes still to write
        sta row_ptr
        stx row_ptr+1
        ldx wr_machine
        lda screen_cells_low,x
        sta .left
        lda screen_cells_high,x
        sta .left+1
        ; one byte after another
.next_byte
        ldy #0
        lda (row_ptr),y
        jsr out_byte            ; write it
        inc row_ptr
        bne .count              ; still within the same 256 bytes
        inc row_ptr+1
.count  lda .left
        bne .low_byte           ; no borrow from the high byte
        dec .left+1
.low_byte
        dec .left
        lda .left
        ora .left+1
        bne .next_byte          ; more to write
        rts

; Does:  Turns a PETSCII code into its screen code (as SpeedScript's ASTOIN
;        does): bit 7 to bit 6, and the low 6 bits.
; Wants: A = a code from norm_pet ($20-$7f, $a0-$fe).
; Gives: A = the screen code.
!zone pet_to_screen
pet_to_screen
        sta wr_work
        and #PET_HIGH_BIT
        lsr
        sta wr_work+1
        lda wr_work
        and #SCREEN_LOW_BITS
        ora wr_work+1
        rts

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

m_too_long  !pet "too long for one screen.", PET_RETURN, 0

; the module's variables follow its code and tables (build.sh puts
; module_code_end after them)
wr_machine = module_code_end    ; the screen (SCREEN_...)
wr_cols = wr_machine+1          ; its columns
wr_rows = wr_cols+1             ; and rows
wr_row  = wr_rows+1             ; where the next character goes: the row
wr_col  = wr_row+1              ; and column
wr_wrapped = wr_col+1           ; 1 if the row above has just filled up
wr_attr = wr_wrapped+1          ; colour memory for the characters printed
wr_default = wr_attr+1          ; and for blanks
out_rvs = wr_default+1          ; reversed
wr_count = out_rvs+1            ; 2: a count (local names)
wr_work = wr_count+2            ; 2 work bytes
module_end = wr_work+2
