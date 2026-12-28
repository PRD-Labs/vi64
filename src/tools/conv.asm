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
; CONV - convert a text file from one format to another. The formats are
; asked for by system, PETSCII first, then the others by maker or system
; in alphabetical order (the system answers what a format would ask):
;   p  PETSCII, as vi64 keeps text (a SEQ file)
;   a  Acorn: 1 BBC Micro (ASCII, CR; $60 is the pound sign), 2 RISC OS
;      (ASCII, LF; Latin-1's pound sign, $a3)
;   b  Apple: 1 Apple II DOS 3.3 (CR, bit 7 set), 2 Apple II ProDOS (bit 7
;      clear), 3 Macintosh (ASCII, CR)
;   c  Atari: ATASCII, the 8-bit's (EOL $9b; inverse video is reverse)
;   d  Commodore: 1 SpeedScript (a PRG file of screen codes, at most 44,543
;      characters), 2 geoWrite (read from a real document by block reads or
;      a CVT file; written as a CVT file for Convert 2.5), 3-5 a screen dump
;      of the C64, the VIC-20, or 80 columns (the PET, the C128's VDC), with
;      or without colour memory (a PRG file)
;   e  CP/M (CR LF, ^Z and padding to 128-byte records)
;   f  DEC (ASCII, CR LF)
;   g  IBM: 1 PC (ASCII, CR LF), 2 EBCDIC lines (NL), 3 EBCDIC 80-byte cards
;      (code page 037)
;   h  Sinclair: 1 ZX81, 2 ZX80 (their own characters), 3 Spectrum text,
;      4 a Tasword Two file (lines of 64 characters)
;   i  Teletype: Baudot, 1 ITA2 or 2 US TTY (one 5-bit code to a byte)
;   j  Unix (ASCII, LF)
; ASCII is read with CR, LF, CR LF or LF CR line ends, whichever system.
;
; This is CONV's core. Each format other than PETSCII has two modules,
; files of their own (src/tools/conv/NAME.asm): conv.r.NAME reads it and
; is loaded at READER_AREA, conv.w.NAME writes it and is loaded at
; WRITER_AREA, only when that format is asked for. So the memory goes to
; the buffers, and a new format adds files, not bytes to this program.
; A module starts with a header: "r" or "w", its format, the addresses of
; emit and program_vars_end in the CONV it was assembled with (it is
; assembled with this program's symbols, and uses its routines and
; variables), then jumps: a reader's to read all of the source; a
; writer's to write one character, start the file and end it.
;
; Every conversion goes through PETSCII: the reader for the source's
; format turns its bytes into PETSCII characters (RETURN ends a line) and
; hands each to emit, which passes it to the writer for the target's
; format. tools/convref.py does the same in Python; the tests hold the two
; to the same results, and the character tables (conv_tables.asm and the
; modules' NAME_tables.asm) are made by it.
;
; The result is written to "conv.tmp" next to the target and renamed at
; the end: stopping or an error leaves the target as it was. vi64 caches
; are checked as in SLICE and SPLICE: unsaved edits in the source or the
; target stop the run, and the target's clean cache is deleted with it.
;======================================================================
!to "conv.prg", cbm
* = BASIC_START
        ; a one-line BASIC program, "2026 SYS 2061", that starts us
        !word basic_line_end, 2026 ; link to the next line; line number
        !byte BASIC_TOKEN_SYS
        !pet "2061"             ; the address of main, in decimal
        !byte 0                 ; the end of the line
basic_line_end
        !word 0                 ; no more lines

;---------------------------------------------------------------- layout
; The program and its variables, the two modules, then the buffers up to
; $cfff: the RAM under the BASIC ROM is ours while CONV runs.
READER_AREA     = $2e00         ; the reader module, conv.r.NAME
WRITER_AREA     = $3500         ; the writer module, conv.w.NAME
BUFFERS_START   = $3b00         ; the end of the writer's area
IN_BUF          = BUFFERS_START ; the file being read
IN_BUF_END      = $8200
OUT_BUF         = IN_BUF_END    ; the file being written
OUT_BUF_END     = $d000

; a module's header, and where its jumps are
MODULE_READER   = $52           ; "r"
MODULE_WRITER   = $57           ; "w"
MODULE_HEADER_LEN = 6           ; kind, format, emit, program_vars_end
READER_ENTRY    = READER_AREA+MODULE_HEADER_LEN ; read all of the source
WRITER_CHAR     = WRITER_AREA+MODULE_HEADER_LEN ; write one character
WRITER_START    = WRITER_CHAR+3 ; start the file (each pass)
WRITER_END      = WRITER_CHAR+6 ; end it
LF_LOAD         = 1             ; (LOAD takes a logical file number too)
MODULE_PLACE_LEN= 31            ; "vmod", drive, prefix length and prefix, sum
MODULE_MAGIC_LEN= 4

;---------------------------------------------------------------- formats
FORMAT_PETSCII  = 0             ; the formats, in the order of the keys
FORMAT_ASCII    = 1             ; "pabesgcti"
FORMAT_BAUDOT   = 2
FORMAT_EBCDIC   = 3
FORMAT_SPEEDSCRIPT = 4
FORMAT_GEOWRITE = 5
FORMAT_CPM      = 6             ; "c"
FORMAT_ATASCII  = 7             ; "t"
FORMAT_APPLE    = 8             ; "i"
FORMAT_SCREEN   = 9             ; "d"
FORMAT_ZX81     = 10            ; "z", 1 or 2: the ZX81 or the ZX80
FORMAT_SPECTRUM = 11            ; Spectrum text or Tasword
FORMAT_FTXT     = 12            ; the Amiga's IFF FTXT

; a format's option (from the system and its answer)
EOL_CRLF        = 0             ; ASCII written with CR LF,
EOL_LF          = 1             ; with LF,
EOL_CR          = 2             ; or with CR
EOL_BITS        = %00000011     ; (the bits that say which)
LAST_CR         = 1             ; text_in: a CR ended the line
LAST_LF         = 2             ; or an LF did
ASCII_BBC       = %01000000     ; the BBC Micro's: $60 is the pound sign
ASCII_LATIN1    = %10000000     ; RISC OS's: Latin-1 (the pound sign is $a3)
VARIANT_ITA2    = 0             ; Baudot: ITA2 or US TTY
VARIANT_USTTY   = 1
EBCDIC_LINES    = 0             ; EBCDIC: lines ending with NL,
EBCDIC_RECORDS  = 1             ; or 80-byte records (cards)
APPLE_DOS       = 0             ; Apple II: DOS 3.3 (bit 7 set),
APPLE_PRODOS    = 1             ; or ProDOS (bit 7 clear)
SCREEN_C64      = 0             ; a screen dump: the C64's,
SCREEN_VIC20    = 1             ; the VIC-20's,
SCREEN_80       = 2             ; or 80 columns
SCREEN_MACHINE  = %00000011     ; (the bits that say which)
SCREEN_COLOURS  = %10000000     ; written with colour memory
ZX_ZX81         = 0             ; Sinclair: the ZX81,
ZX_ZX80         = 1             ; or the ZX80;
SPECTRUM_TEXT   = 0             ; Spectrum text,
SPECTRUM_TASWORD= 1             ; or a Tasword Two file

; the menu of formats
SYSTEMS         = 11            ; in the menu
MENU_ROWS       = 19            ; its most rows: the systems, Commodore's six,
                                ; the Amiga's two
MENU_DEPTHS     = 3             ; the systems, a system's list, the Amiga's
MARK_FORMAT     = $23           ; "#": a format
MARK_SYSTEM     = $21           ; "!": a system with more than one
TEXT_COLOUR     = $0286         ; the colour the KERNAL prints in (COLOR)
COLOUR_PAGES    = (COLOUR_RAM-SCREEN)/256 ; from the screen to it
SCREEN_LINE_LINKS = $d9         ; the KERNAL's screen lines (LDTB1): one a row
LINE_OF_ITS_OWN = %10000000     ; set: the row is not joined to the one above
KEY_CURSOR_RIGHT= $1d
KEY_CURSOR_LEFT = $9d
MENU_SMALL_LETTERS = $40        ; the menu's texts: $40-$5f small letters,
MENU_LETTER_BITS = %00111111    ; screen codes $00-$1f;
MENU_CAPITAL_BITS = %01111111   ; $c0-$df capitals, screen codes $40-$5f

LF_BLOCK        = 6             ; the buffer channel for block reads
NOT_FOUND_TENS  = PET_ZERO+6    ; drive status 62: file not found
NOT_FOUND_ONES  = PET_ZERO+2

;---------------------------------------------------------------- characters
PET_RVS_ON      = $12           ; reverse on (SpeedScript's format commands)
PET_RVS_OFF     = $92
PET_SHIFTED_SPACE = $a0
PET_BACK_ARROW  = $5f
PET_LOW_LINE    = $a4           ; the graphic that stands in for "_"
PET_UPPER_GRAPHICS = $e0        ; $e0-$fe: the same characters as $a0-$be
PET_PI_USUAL    = $de           ; pi ($ff) is usually $de
PET_HIGH_BIT    = %10000000
ASCII_TAB       = 9
ASCII_LF        = 10
ASCII_CR        = 13
ASCII_SPACE     = 32
ASCII_DEL       = 127
ASCII_HIGH      = $80           ; from here on: UTF-8 or Latin-1
UTF8_FIRST      = $c0           ; a UTF-8 character's first byte
ASCII_CASE_BIT  = %00100000     ; set: a small letter
TAB_WIDTH       = 8
ASCII_BITS      = %01111111     ; bit 7 cleared (CP/M, Apple II)








; our zero page (BASIC's floating-point work bytes, free during our SYS)
in_pos          = src_ptr       ; (shared pointer) the next byte in the input buffer
out_pos         = dst_ptr       ; (shared pointer) where the next output byte goes
writer_vector   = entry_ptr     ; (shared pointer) the writer for the target's format
table_ptr       = link_ptr      ; (shared pointer) bytes being written, a module
menu_text_ptr   = word_ptr      ; (shared pointer) the menu: a line's text,
menu_row_ptr    = screen_ptr    ; (shared pointer) its row in screen memory,
menu_colour_ptr = heap_ptr      ; (shared pointer) and in colour memory

;---------------------------------------------------------------- main
; Does:  CONV's start (the SYS lands here): asks for a conversion, does
;        it, and asks for the next, until the user quits. The RAM under
;        BASIC is CONV's until then.
; Wants: To be started from BASIC.
; Gives: Does not return to a caller: it ends through quit, back to BASIC.
!zone main
main    jsr start_up            ; variables, screen, drive
        jsr clear_conv_vars     ; and CONV's own variables
        lda #MEMORY_NO_BASIC    ; the RAM under BASIC is ours until we quit
        sta CPU_PORT
        lda #0                  ; no module in memory yet
        sta READER_AREA
        sta WRITER_AREA
        jsr module_place_load   ; where the modules are
        ldx #<m_title
        ldy #>m_title
        jsr print               ; what the program does
        jsr show_drive          ; and which drive it uses
        ; one conversion after another
.next_file
        jsr ask_conversion      ; which file, to what?
        bcs .leave              ; the user quits
        jsr convert_file        ; convert it
        jmp .next_file          ; and ask for the next
.leave  jmp quit                ; back to BASIC

; Does:  Clears CONV's own variables (start_up clears the shared ones).
; Wants: Nothing.
; Gives: conv_vars up to program_vars_end = 0.
!zone clear_conv_vars
clear_conv_vars
        lda #<conv_vars
        sta string_ptr
        lda #>conv_vars
        sta string_ptr+1
        ldy #0
        ; clear one byte after another up to program_vars_end
.clear_byte
        tya
        sta (string_ptr),y
        inc string_ptr
        bne .check_end          ; still within the same 256 bytes
        inc string_ptr+1
.check_end
        lda string_ptr
        cmp #<program_vars_end
        bne .clear_byte         ; not at the end yet
        lda string_ptr+1
        cmp #>program_vars_end
        bne .clear_byte         ; not at the end yet
        rts

;---------------------------------------------------------------- questions
; Does:  Asks for the file to convert and its format, then the file to
;        make and its format (and the question a format may have), with
;        the checks: the source can be read, neither file has a vi64 cache
;        with unsaved edits, a target that is there may be replaced.
; Wants: Nothing.
; Gives: Carry set when the user quits. Else in_place/in_name, in_format,
;        in_option; out_place/out_name (also file 0: file_place,
;        file_name), out_format, out_option; out_exists.
!zone ask_conversion
ask_conversion
        ; ask for the source until it is one that can be read
.ask_source
        ldx #<m_from
        ldy #>m_from
        jsr ask_whole_file      ; which file? (file 0: its place and name)
        bcc .source_named       ; one was named
        rts                     ; the user quits (carry set)
.source_named
        ldx #0
        jsr select_file         ; its name and place are the current ones
        jsr source_exists       ; is it there?
        bcs .ask_source         ; no (the drive's message is shown): ask again
        jsr no_unsaved_edits    ; has vi64 unsaved edits in it?
        bcs .ask_source         ; yes (they are listed): ask again
        ldy #PLACE_SIZE-1
        ; keep its place, byte by byte
.keep_place
        lda file_place,y
        sta in_place,y
        dey
        bpl .keep_place         ; more bytes to copy
        ldy #NAME_SIZE
        ; keep its name and the name's length, byte by byte
.keep_name
        lda file_name_len,y
        sta in_name_len,y
        dey
        bpl .keep_name          ; more bytes to copy
        ldx #0                  ; the source's
        jsr ask_format          ; system and format
        bcs .ask_source         ; the back-arrow: ask for the file again
        sta in_format
        sty in_option
        ; ask for the target until it is one that can be made
.ask_target
        jsr ask_target_file     ; the file to make
        bcs .ask_source         ; the back-arrow or an empty line: start again
        ldx #1                  ; the target's
        jsr ask_format          ; system and format
        bcs .ask_target         ; the back-arrow: ask for the file again
        sta out_format
        sty out_option
        ldy #PLACE_SIZE-1
        ; the target becomes file 0: its place, byte by byte
.target_place
        lda out_place,y
        sta file_place,y
        dey
        bpl .target_place       ; more bytes to copy
        ldy #NAME_SIZE
        ; and its name and the name's length, byte by byte
.target_name
        lda out_name_len,y
        sta file_name_len,y
        dey
        bpl .target_name        ; more bytes to copy
        ldx #0
        jsr select_file         ; its name and place are the current ones
        jsr no_unsaved_edits    ; has vi64 unsaved edits in it?
        bcs .ask_target         ; yes (they are listed): ask again
        jsr target_exists       ; is it there already? replace it?
        bcs .ask_target         ; the user keeps it, or the drive cannot tell
        jsr load_modules        ; the two formats' modules
        bcs .to_source          ; the user gave up: start again
        clc                     ; report: go ahead
        rts
.to_source
        jmp .ask_source         ; (too far for a branch)

; Does:  Asks for a format with a menu: a tree of the systems, "# name" a
;        format, "! Name" a system with more than one, which RETURN (or
;        CRSR RIGHT) opens below it, its lines marked once more ("##",
;        "!!", "###"). CRSR UP and DOWN move the bar in the list opened
;        last, a letter moves it to the next line there that starts with
;        it, RETURN chooses; CRSR LEFT or the back-arrow closes the list
;        opened last or, with none open, goes back to the file's question,
;        as RUN/STOP does. The menu takes MENU_ROWS rows below the cursor;
;        when a format is chosen they hold its path ("! Commodore", "!!
;        Amiga", "### iff ftxt (formatted text)") and the cursor goes on
;        below it. A screen dump to write then asks whether colour memory
;        goes too.
; Wants: X = 0 for the source, 1 for the target.
; Gives: Carry clear, A = the format (FORMAT_...) and Y = its option;
;        carry set for no answer.
!zone ask_format
ask_format
        stx option_side
        jsr hide_cursor         ; no cursor while the menu is up
        ldx #MENU_ROWS
        ; room for the menu: as many RETURNs as it has rows (the screen
        ; scrolls when it must)
.make_room
        lda #PET_RETURN
        jsr KERNAL_CHROUT       ; ROM: a row more
        dex
        bne .make_room          ; more rows
        sec
        jsr KERNAL_PLOT         ; ROM: where is the cursor? (X = its row)
        txa
        sec
        sbc #MENU_ROWS
        sta menu_top            ; the menu's first row
        lda #0
        sta menu_depth          ; the systems' list only,
        sta menu_first          ; from the first node
        sta menu_bar            ; with the bar on its first line
        lda #SYSTEMS
        sta menu_count
        ; show the menu, then take a key
.show   jsr draw_menu           ; the menu as it is now
        ; take keys until one comes
.wait_key
        jsr KERNAL_GETIN        ; ROM: take a key from the keyboard buffer
        cmp #0
        beq .wait_key           ; none yet: keep waiting
        ldx menu_depth          ; (the list opened last)
        cmp #KEY_CURSOR_DOWN
        beq .bar_down           ; the bar down
        cmp #KEY_CURSOR_UP
        beq .bar_up             ; the bar up
        cmp #PET_RETURN
        beq .choose             ; this line
        cmp #KEY_CURSOR_RIGHT
        beq .choose             ; (the same)
        cmp #KEY_CURSOR_LEFT
        beq .back               ; up the tree
        cmp #KEY_BACK_ARROW
        beq .back               ; (the same)
        cmp #KEY_RUN_STOP
        beq .cancel             ; no answer
        jsr menu_letter         ; a letter: the next line that starts with it
        jmp .show               ; (shown again)
.bar_down
        inc menu_bar,x
        lda menu_bar,x
        cmp menu_count,x
        bcc .moved              ; not past the last line
        lda #0                  ; from the last line to the first
        sta menu_bar,x
        beq .moved              ; (always taken)
.bar_up lda menu_bar,x
        bne .above              ; not the first line
        lda menu_count,x        ; from the first line to the last
.above  sec
        sbc #1
        sta menu_bar,x
.moved  jmp .show               ; shown with the bar there
.back   txa
        beq .cancel             ; nothing open: no answer
        dec menu_depth          ; the list closes, the bar on its line
        jmp .show               ; shown so
.cancel jsr clear_menu          ; the menu goes
        sec                     ; report: no answer
        rts
.choose jsr bar_node            ; X = the node under the bar
        lda node_count,x
        beq .format             ; a format
        inc menu_depth          ; a system: its list opens
        ldy menu_depth
        sta menu_count,y
        lda node_value,x
        sta menu_first,y
        lda #0
        sta menu_bar,y          ; with the bar on its first line
        jmp .show               ; shown so
.format stx menu_chosen
        jsr menu_path           ; the menu becomes the path to it
        ldx menu_chosen
        lda node_value,x
        cmp #FORMAT_SCREEN
        bne .answered           ; not a screen dump
        lda option_side
        beq .answered           ; read: with colour memory if it is there
        ldx #<m_colours
        ldy #>m_colours
        jsr print               ; "colour memory too (y/n)? "
        jsr ask_yes_no          ; with colour memory?
        ldx menu_chosen
        lda node_option,x
        bcc .no_colours         ; no
        ora #SCREEN_COLOURS     ; yes
.no_colours
        tay
        lda #FORMAT_SCREEN
        clc                     ; report: answered
        rts
.answered
        ldx menu_chosen
        ldy node_option,x
        lda node_value,x
        clc                     ; report: answered
        rts

; Does:  Finds the node under the bar in the list opened last.
; Wants: menu_depth, menu_first, menu_bar.
; Gives: X = the node. Y = menu_depth.
bar_node
        ldy menu_depth
        lda menu_first,y
        clc
        adc menu_bar,y
        tax
        rts

; Does:  For a key that is not one of the menu's own: if it is a letter,
;        the bar goes to the next line of the list opened last (round to
;        the first) that starts with it; with none, it stays.
; Wants: A = the key; the menu's state.
; Gives: menu_bar of the list opened last.
!zone menu_letter
menu_letter
.key    = menu_work             ; the key (without SHIFT)
.left   = menu_work+1           ; lines still to look at
        and #%01111111          ; SHIFT+letter counts as the letter
        sta .key
        ldy menu_depth
        lda menu_count,y
        sta .left
        lda menu_bar,y
        sta menu_line
        ; one line after another, from the one after the bar
.next_line
        ldy menu_depth
        inc menu_line
        lda menu_line
        cmp menu_count,y
        bcc .look               ; not past the last line
        lda #0                  ; then the first
        sta menu_line
.look   clc
        adc menu_first,y
        tax
        lda node_text_low,x     ; its text
        sta menu_text_ptr
        lda node_text_high,x
        sta menu_text_ptr+1
        ldy #0
        lda (menu_text_ptr),y
        and #%01111111          ; capitals too
        cmp .key
        beq .found              ; it starts with the letter
        dec .left
        bne .next_line          ; more lines to look at
        rts                     ; none: the bar stays
.found  ldy menu_depth
        lda menu_line
        sta menu_bar,y
        rts

; Does:  Shows the menu in its rows: the systems, and inside them each
;        list opened, the bar in the list opened last (it goes on into
;        draw_list for the systems' list).
; Wants: The menu's state (menu_depth, menu_first, menu_count, menu_bar);
;        menu_top.
; Gives: The rows drawn.
draw_menu
        jsr clear_menu          ; blank rows first
        lda #0
        sta menu_drawn          ; the systems' list,
        ; (draw_list follows)

; Does:  Draws a list of the menu and, below its line, each list opened
;        from it (it calls itself for those).
; Wants: menu_drawn = the list's depth; menu_row = where it starts; the
;        menu's state.
; Gives: The lines drawn; menu_row past them; menu_index used.
!zone draw_list
draw_list
        ldx menu_drawn
        lda #0
        sta menu_index,x
        ; one line after another
.next_line
        ldx menu_drawn
        lda menu_index,x
        cmp menu_count,x
        beq .done               ; all drawn
        clc
        adc menu_first,x
        sta menu_node           ; its node
        lda #0
        sta menu_reverse
        lda menu_index,x
        cmp menu_bar,x
        bne .draw               ; not the bar's line, nor an open one
        cpx menu_depth
        bne .draw               ; an open system (the bar is further in)
        lda #SCREEN_REVERSE     ; the bar
        sta menu_reverse
.draw   jsr draw_node           ; the line
        ldx menu_drawn
        cpx menu_depth
        bcs .next               ; the list opened last: nothing is open in it
        lda menu_index,x
        cmp menu_bar,x
        bne .next               ; not the one open
        inc menu_drawn
        jsr draw_list           ; the list opened from it
        dec menu_drawn
.next   ldx menu_drawn
        inc menu_index,x
        jmp .next_line          ; the next line
.done   rts

; Does:  Draws a line of the menu: a node's mark ("#" a format, "!" a
;        system) once for each depth to menu_drawn, a blank, its text; all
;        reversed (and the rest of the row: the bar) if menu_reverse is
;        SCREEN_REVERSE.
; Wants: menu_row, menu_node, menu_drawn, menu_reverse.
; Gives: The line on the screen; menu_row the next row.
!zone draw_node
draw_node
        lda menu_row
        jsr row_address         ; where the row is
        lda #0
        sta menu_column
        ldx menu_node
        lda node_text_low,x
        sta menu_text_ptr
        lda node_text_high,x
        sta menu_text_ptr+1
        lda #MARK_FORMAT
        ldy node_count,x
        beq .marked             ; a format
        lda #MARK_SYSTEM        ; a system
.marked ldx menu_drawn
        ; the mark, once for each depth
.mark   jsr put_char            ; one
        dex
        bpl .mark               ; more
        lda #PET_SPACE
        jsr put_char            ; a blank
        ldy #0
        ; the text, character by character
.next_char
        lda (menu_text_ptr),y
        beq .rest               ; its end
        jsr put_char            ; one character
        iny
        bne .next_char          ; (always taken) the next
.rest   lda menu_reverse
        beq .done               ; not the bar
        ldy menu_column
        lda #SCREEN_SPACE|SCREEN_REVERSE
        ; the bar to the end of the row
.bar    sta (menu_row_ptr),y
        iny
        cpy #SCREEN_WIDTH
        bne .bar                ; more columns
.done   inc menu_row
        rts

; Does:  Puts one of the menu's PETSCII characters ($20-$5f, $c0-$df) on
;        the screen and moves on a column.
; Wants: A = the character; menu_row_ptr, menu_column, menu_reverse.
; Gives: menu_column one more. X and Y are kept.
!zone put_char
put_char
        cmp #PET_HIGH_RANGE
        bcs .capital            ; $c0-$df: capitals, screen codes $40-$5f
        cmp #MENU_SMALL_LETTERS
        bcc .code               ; $20-$3f: the same
        and #MENU_LETTER_BITS   ; $40-$5f: small letters, screen codes $00-$1f
        bpl .code               ; (always taken)
.capital
        and #MENU_CAPITAL_BITS
.code   ora menu_reverse
        sty menu_y
        ldy menu_column
        sta (menu_row_ptr),y
        inc menu_column
        ldy menu_y
        rts

; Does:  Blanks the menu's rows, in the text's colour, each a line of its
;        own (in the KERNAL's table of screen lines); puts the cursor at
;        the first.
; Wants: menu_top; TEXT_COLOUR.
; Gives: The rows blank; menu_row = menu_top.
!zone clear_menu
clear_menu
        lda menu_top
        sta menu_row
        ; one row after another
.next_row
        lda menu_row
        jsr row_address         ; its screen and colour memory
        ldy #SCREEN_WIDTH-1
        ; its columns, from the last
.blank  lda #SCREEN_SPACE
        sta (menu_row_ptr),y
        lda TEXT_COLOUR
        sta (menu_colour_ptr),y
        dey
        bpl .blank              ; the column before
        ldx menu_row
        lda SCREEN_LINE_LINKS,x
        ora #LINE_OF_ITS_OWN
        sta SCREEN_LINE_LINKS,x ; not joined to the row above
        inc menu_row
        lda menu_row
        sec
        sbc menu_top
        cmp #MENU_ROWS
        bne .next_row           ; more rows
        lda menu_top
        sta menu_row
        tax
        ldy #0
        clc                     ; (set, not read)
        jmp KERNAL_PLOT         ; ROM: the cursor there (and return from there)

; Does:  Finds the start of a screen row in screen and colour memory.
; Wants: A = the row.
; Gives: menu_row_ptr, menu_colour_ptr. Y is kept.
!zone row_address
row_address
        tax
        lda #<SCREEN
        sta menu_row_ptr
        lda #>SCREEN
        sta menu_row_ptr+1
        ; add a row's width for each row above it
.next_row
        dex
        bmi .colour             ; all rows added
        clc
        lda menu_row_ptr
        adc #SCREEN_WIDTH
        sta menu_row_ptr
        bcc .next_row           ; no carry into the high byte
        inc menu_row_ptr+1
        bne .next_row           ; (always taken) the next row
.colour lda menu_row_ptr
        sta menu_colour_ptr
        lda menu_row_ptr+1
        clc
        adc #COLOUR_PAGES
        sta menu_colour_ptr+1
        rts

; Does:  Blanks the menu's rows again and prints the path to the format
;        chosen at the first, a line for each list opened ("! Commodore",
;        "!! Amiga", "### iff ftxt (formatted text)", or just "# unix").
;        The cursor goes on below it.
; Wants: The menu's state (the lists opened, the bar).
; Gives: The path on the screen.
!zone menu_path
menu_path
        jsr clear_menu          ; blank, the cursor at the first row
        lda #0
        sta menu_drawn
        ; one list after another
.next_list
        ldx menu_drawn
        lda menu_first,x
        clc
        adc menu_bar,x
        tax                     ; its node on the path
        lda #MARK_FORMAT
        ldy node_count,x
        beq .marked             ; a format
        lda #MARK_SYSTEM        ; a system
.marked ldy menu_drawn
        ; the mark, once for each depth
.mark   jsr KERNAL_CHROUT       ; ROM: one (X and Y are kept)
        dey
        bpl .mark               ; more
        lda #PET_SPACE
        jsr KERNAL_CHROUT       ; ROM: a blank
        lda node_text_low,x
        ldy node_text_high,x
        tax
        jsr print               ; the text
        jsr newline             ; ends the line
        lda menu_drawn
        cmp menu_depth
        beq .done               ; that was the format
        inc menu_drawn
        jmp .next_list          ; the next
.done   rts

; Does:  Asks for the file to make: a name, with a drive and/or a place
;        before it when it is not to go next to the source ("#9 name",
;        "3:name", "//dir/:name"). "@cmd" sends a disk command, as at the
;        other prompts.
; Wants: in_place (the default place).
; Gives: Carry set for the back-arrow or an empty line. Else out_place,
;        out_name; logical file 14 open as the command channel if the
;        target is on another drive.
!zone ask_target_file
ask_target_file
        ; ask until a usable answer comes
.ask_again
        ldx #<m_to
        ldy #>m_to
        jsr print               ; the prompt
        ldx #INPUT_MAX
        jsr read_line           ; let the user type the answer
        bcs .cancel             ; the back-arrow
        lda in_place+PLACE_DEVICE ; the source's drive, unless "#n" is typed
        sta device
        jsr disk_command        ; a disk command?
        bcc .not_command        ; no
        jsr use_source_place    ; yes: done; the source's drive again
        lda #LF_CMD
        sta command_file
        jsr open_command_channel ; (it answered before)
        jmp .ask_again          ; and ask again
.not_command
        lda #FILE_NAME_MAX
        sta name_max
        jsr parse_file_spec     ; take the answer apart
        bcs .ask_again          ; a bad entry: ask again
        cmp #0
        beq .cancel             ; an empty line
        lda parts_name_len
        beq .ask_again          ; a drive without a name: ask again
        lda prefix_len
        ora device_given
        bne .copy_name          ; a drive or a prefix was typed
        ldy #PREFIX_MAX
        ; neither: the source's prefix, its length and characters
.copy_prefix
        lda in_place+PLACE_PREFIX_LEN,y
        sta prefix_len,y
        dey
        bpl .copy_prefix        ; more bytes to copy
.copy_name
        ldy parts_name_len
        sty out_name_len
        dey
        ; copy the name, last character first
.name_char
        lda parts_name,y
        sta out_name,y
        dey
        bpl .name_char          ; more characters to copy
        lda device              ; which command channel?
        cmp in_place+PLACE_DEVICE
        bne .other_drive        ; another drive: it needs its own
        lda #LF_CMD2
        jsr KERNAL_CLOSE        ; ROM: a second channel from before is not needed
        lda #LF_CMD             ; the same drive: share logical file 15
        sta command_file
        bne .keep_place         ; (always taken) keep the place
.other_drive
        lda #LF_CMD2
        sta command_file
        jsr open_command_channel ; talk to the other drive
        bcs .ask_again          ; no such drive: ask again
.keep_place
        ldy #PLACE_SIZE-1
        ; keep the current place as the target's, byte by byte
.copy_place
        lda device,y
        sta out_place,y
        dey
        bpl .copy_place         ; more bytes to copy
        clc                     ; report: a name was given
        rts
.cancel sec                     ; report: none
        rts

; Does:  Makes the source's place the current place.
; Wants: in_place.
; Gives: device, prefix and command_file (PLACE_SIZE bytes).
!zone use_source_place
use_source_place
        ldy #PLACE_SIZE-1
        ; copy it byte by byte
.copy_byte
        lda in_place,y
        sta device,y
        dey
        bpl .copy_byte          ; more bytes to copy
        rts

; Does:  Makes the target's place the current place.
; Wants: out_place.
; Gives: device, prefix and command_file (PLACE_SIZE bytes).
!zone use_target_place
use_target_place
        ldy #PLACE_SIZE-1
        ; copy it byte by byte
.copy_byte
        lda out_place,y
        sta device,y
        dey
        bpl .copy_byte          ; more bytes to copy
        rts

; Does:  Checks that a file is there, in the current place: it is opened
;        and closed again.
; Wants: cur_name; the current place.
; Gives: Carry clear if it is; carry set, after the drive's message, if
;        not.
!zone source_exists
source_exists
        jsr dos_text_clear      ; build prefix + name
        jsr dos_text_add_prefix ; where it is,
        jsr dos_text_add_name   ; its name (any type)
        lda #LF_SRC
        jsr open_file           ; open it (a message if that fails)
        bcs .done               ; not there
        lda #LF_SRC
        jsr KERNAL_CLOSE        ; ROM: close it again
        clc                     ; report: there
.done   rts

; Does:  Checks file 0 for a vi64 cache with unsaved edits; a clean cache
;        is marked for deleting.
; Wants: file 0 (file_place, file_name).
; Gives: Carry set if it has one (it is listed, with advice), or if its
;        directory cannot be read (the reason is printed); else clear.
!zone no_unsaved_edits
no_unsaved_edits
        lda #0
        sta scanning_parts      ; look for file 0
        jsr scan_directory      ; does it have a cache?
        bcs .done               ; the directory cannot be read
        lda #0
        sta first_file          ; file 0 only
        sta last_file
        jsr check_caches        ; with unsaved edits?
.done   rts

; Does:  Checks whether the target is there already; if it is, asks
;        whether to replace it.
; Wants: file 0 = the target; the current place.
; Gives: out_exists; carry set if the user keeps it, or if the drive
;        reports another error (its message is shown).
!zone target_exists
target_exists
        lda #0
        sta out_exists
        jsr dos_text_clear      ; build prefix + name
        jsr dos_text_add_prefix ; where it is,
        jsr dos_text_add_name   ; its name (any type)
        lda #LF_DST
        jsr open_file_quietly   ; can it be opened?
        bcs .not_open           ; no: why not?
        lda #LF_DST
        jsr KERNAL_CLOSE        ; ROM: it is there: close it again
        inc out_exists
        jsr print_file_name     ; "name exists. replace it (y/n)? "
        ldx #<m_exists
        ldy #>m_exists
        jsr print               ; " exists. replace it (y/n)? "
        jsr ask_yes_no          ; replace it?
        bcs .go_ahead           ; yes
        sec                     ; report: keep it
        rts
.not_open
        lda drive_status_len
        beq .no_drive           ; the drive did not answer
        lda drive_status
        cmp #NOT_FOUND_TENS
        bne .error              ; not "62": another error
        lda drive_status+1
        cmp #NOT_FOUND_ONES
        bne .error              ; not "62": another error
.go_ahead
        clc                     ; report: go ahead
        rts
.error  jsr print_drive_status  ; show what the drive says
        sec                     ; report: stop
        rts
.no_drive
        ldx #<m_no_device
        ldy #>m_no_device
        jsr print               ; the drive is gone
        sec                     ; report: stop
        rts

;---------------------------------------------------------------- converting
; Does:  Converts the source into conv.tmp next to the target, then puts
;        it in the target's place: the old target is deleted, with its
;        clean vi64 cache, and conv.tmp renamed. A geoWrite or IFF FTXT
;        target takes two passes: the first measures the pages, which the
;        CVT file lists before them, or the text, whose length comes before
;        it.
; Wants: The conversion asked for (see ask_conversion); the modules.
; Gives: The target made and the totals shown. Errors end the program
;        (see cleanup).
!zone convert_file
convert_file
        ldx #<m_converting
        ldy #>m_converting
        jsr print               ; "converting..."
        lda #1
        sta work_started        ; files are being changed from now on
        jsr use_target_place    ; conv.tmp goes next to the target
        jsr open_temp           ; open it
        lda out_format
        cmp #FORMAT_GEOWRITE
        beq .measure            ; geoWrite
        cmp #FORMAT_FTXT
        bne .last_pass          ; one pass is enough
.measure
        lda #1                  ; a first pass to measure the pages (geoWrite)
                                ; or the text (IFF FTXT)
        sta counting
        jsr convert_pass        ; measure them
        lda #0
        sta counting
.last_pass
        jsr convert_pass        ; convert and write
        jsr flush_output        ; the rest of the buffer
        lda #LF_DST
        jsr KERNAL_CLOSE        ; ROM: close conv.tmp
        lda #0
        sta output_open
        jsr use_target_place    ; from here on everything is in the target's place
        jsr check_write_ok      ; did the drive take all of it?
        bcc .replace            ; yes
        jsr delete_temp         ; no (the reason is printed): drop conv.tmp
        jmp quit                ; and leave; the target is as it was
.replace
        ldx #0
        jsr make_name           ; the target's name
        lda out_exists
        beq .rename             ; there is no old target
        clc
        jsr delete_file         ; delete the old one
.rename jsr dos_text_clear      ; build "R" + prefix (or ":") + name "=conv.tmp"
        lda #DOS_RENAME
        jsr dos_text_add        ; "R",
        jsr dos_text_add_prefix_colon ; the place,
        jsr dos_text_add_name   ; the new name,
        lda #PET_EQUALS
        jsr dos_text_add        ; "=",
        ldx #<s_temp_name
        ldy #>s_temp_name
        jsr dos_text_add_string ; the old name
        jsr send_command        ; rename it
        bcs .rename_failed      ; the drive did not answer
        cmp #DOS_FIRST_ERROR
        bcc .renamed            ; renamed
        jsr print_drive_status  ; the drive refused: show why
.rename_failed
        ldx #<m_in_temp
        ldy #>m_in_temp
        jsr print               ; say where the converted text is
        lda #0                  ; nothing to undo now
        sta work_started
        jmp quit                ; and leave
.renamed
        lda #0                  ; done changing files
        sta work_started
        sta first_file          ; the target's clean vi64 cache goes too
        sta last_file
        jsr delete_clean_caches ; delete it
        ldx #<m_made
        ldy #>m_made
        jsr print               ; "made "
        jsr print_file_name     ; the target's name
        jsr newline             ; end the line
        jsr show_totals         ; "1234 lines, 56789 bytes"
        jmp newline             ; a blank line before the next question (and return)

; Does:  Opens conv.tmp next to the target (the current place): a PRG file
;        for SpeedScript and a screen dump, a SEQ file for the others. An
;        error ends the program.
; Wants: out_format; the target's place current.
; Gives: conv.tmp open as LF_DST; output_open = 1.
!zone open_temp
open_temp
        jsr dos_text_clear      ; build "@" + prefix (or ":") + "conv.tmp,s,w"
        lda #DOS_REPLACE
        jsr dos_text_add        ; "@": replace an old conv.tmp,
        jsr dos_text_add_prefix_colon ; where it goes,
        ldx #<s_temp_name
        ldy #>s_temp_name
        jsr dos_text_add_string ; its name,
        ldx #<s_seq_write
        ldy #>s_seq_write
        lda out_format
        cmp #FORMAT_SPEEDSCRIPT
        beq .prg                ; a PRG file
        cmp #FORMAT_SCREEN
        bne .add_type           ; a SEQ file
.prg    ldx #<s_prg_write
        ldy #>s_prg_write
.add_type
        jsr dos_text_add_string ; its type, for writing
        lda #LF_DST
        jsr open_file           ; open it
        bcc .open               ; open
        jmp quit                ; not open (the reason is printed): leave
.open   lda #1
        sta output_open
        lda #<OUT_BUF           ; the output buffer is empty
        sta out_pos
        lda #>OUT_BUF
        sta out_pos+1
        rts

; Does:  Deletes conv.tmp in the current place.
; Wants: The target's place current.
; Gives: A = the drive's status number.
delete_temp
        jsr dos_text_clear      ; build "S" + prefix (or ":") + "conv.tmp"
        lda #DOS_SCRATCH
        jsr dos_text_add        ; "S",
        jsr dos_text_add_prefix_colon ; the place,
        ldx #<s_temp_name
        ldy #>s_temp_name
        jsr dos_text_add_string ; the name
        jmp send_command        ; send it (and return from there)

; Does:  Called by quit. Puts BASIC's ROM back; after a stop or an error,
;        deletes conv.tmp and says that the target is as it was.
; Wants: output_open, work_started.
; Gives: conv.tmp gone; the message.
!zone cleanup
cleanup lda #MEMORY_NORMAL      ; BASIC's ROM back for BASIC
        sta CPU_PORT
        lda #LF_BLOCK
        jsr KERNAL_CLOSE        ; ROM: the buffer channel, if it is open
        lda output_open
        beq .closed             ; conv.tmp is not open
        lda #LF_DST
        jsr KERNAL_CLOSE        ; ROM: close it
        lda #0
        sta output_open
        jsr use_target_place    ; it is next to the target
        jsr delete_temp         ; delete it
.closed lda work_started
        beq .done               ; nothing was being changed
        jsr print_file_name     ; "name is unchanged."
        ldx #<m_unchanged
        ldy #>m_unchanged
        jsr print               ; " is unchanged."
.done   rts

; Does:  One pass over the source: opens it, lets the reader for its
;        format turn it into PETSCII and the writer for the target's
;        format turn that into the target's bytes, and closes it. The lines
;        and bytes are counted.
; Wants: The modules in place; in_format, out_format and options;
;        counting (1: the first of two passes, nothing written).
; Gives: total_lines, total_bytes.
!zone convert_pass
convert_pass
        lda #0
        ldx #total_bytes+2-total_lines
        ; clear the counters total_lines and total_bytes, byte by byte
.clear_counters
        sta total_lines,x
        dex
        bpl .clear_counters     ; more bytes to clear
        ldx #pass_state_end-pass_state-1
        ; clear the state the core keeps for the readers, byte by byte
.clear_state
        sta pass_state,x
        dex
        bpl .clear_state        ; more bytes to clear
        lda #<petscii_writer    ; the writer every character goes to: built
        sta writer_vector       ; in for PETSCII, else the module's
        lda #>petscii_writer
        sta writer_vector+1
        lda out_format
        beq .writer_known       ; PETSCII
        lda #<WRITER_CHAR
        sta writer_vector
        lda #>WRITER_CHAR
        sta writer_vector+1
.writer_known
        jsr use_source_place    ; the source's drive and place
        jsr open_source         ; open it
        lda out_format
        beq .started            ; PETSCII has no start
        jsr WRITER_START        ; the start of the target's file
.started
        lda in_format
        bne .module_reader      ; a module reads it
        jsr petscii_reader      ; PETSCII: read it here
        jmp .read               ; then end the file
.module_reader
        jsr READER_ENTRY        ; read and convert all of the source
.read   lda out_format
        beq .ended              ; PETSCII has no end
        jsr WRITER_END          ; the end of the target's file
.ended
        lda #LF_SRC
        jsr KERNAL_CLOSE        ; ROM: close the source
        lda #LF_BLOCK
        jsr KERNAL_CLOSE        ; ROM: and the buffer channel, if it was used
        lda line_open
        beq .done               ; the last line ended with a RETURN
        jsr count_line          ; a last line without one counts too
.done   rts

; Does:  Nothing (a writer module's start or end may jump here).
; Wants: Nothing.
; Gives: Nothing.
do_nothing
        rts

; Does:  Opens the source (in the current place) for reading, with any
;        type. An error ends the program.
; Wants: in_name; the source's place current.
; Gives: The file open as LF_SRC; an empty input buffer.
!zone open_source
open_source
        jsr dos_text_clear      ; build prefix + name
        jsr dos_text_add_prefix ; where it is,
        ldy #0
        ; add its name, character by character
.name_char
        cpy in_name_len
        beq .open_it            ; all of it
        lda in_name,y
        jsr dos_text_add        ; one character
        iny
        bne .name_char          ; the next one
.open_it
        lda #LF_SRC
        jsr open_file           ; open it
        bcc .open               ; open
        jmp quit                ; not open (the reason is printed): leave
.open   lda #<IN_BUF            ; nothing read yet
        sta in_pos
        sta in_end
        lda #>IN_BUF
        sta in_pos+1
        sta in_end+1
        lda #0
        sta in_eof
        rts

;---------------------------------------------------------------- reading and writing
; Does:  Gives the next byte of the source, reading more into the input
;        buffer when it is empty.
; Wants: The source open; in_pos, in_end.
; Gives: Carry clear and A = the byte; carry set at the end of the file.
;        Y is changed.
!zone in_byte
in_byte
        lda in_pos
        cmp in_end
        bne .take               ; bytes are left in the buffer
        lda in_pos+1
        cmp in_end+1
        bne .take               ; bytes are left in the buffer
        jsr fill_input          ; read more
        bcs .done               ; the file has ended
.take   ldy #0
        lda (in_pos),y
        inc in_pos
        bne .taken              ; still within the same 256 bytes
        inc in_pos+1
.taken  clc                     ; report: a byte
.done   rts

; Does:  Fills the input buffer from the source. A read error is reported
;        and ends the program. RUN/STOP is checked every 256 bytes.
; Wants: The source open as LF_SRC; in_eof.
; Gives: in_pos = IN_BUF, in_end = where the data ends; carry set if the
;        file has no more data.
!zone fill_input
fill_input
        lda in_eof
        bne .no_more            ; the file's last byte was read before
        lda #<IN_BUF
        sta in_pos
        lda #>IN_BUF
        sta in_pos+1
        ldx #LF_SRC
        jsr KERNAL_CHKIN        ; ROM: read from the source
        bcs .failed             ; not possible
        lda #0
        sta IO_STATUS
        ; read byte after byte until the buffer is full or the file ends
.read_byte
        jsr KERNAL_CHRIN        ; ROM: one byte of the file
        ldy #0
        sta (in_pos),y
        inc in_pos
        bne .check_status       ; still within the same 256 bytes
        inc in_pos+1
        jsr check_stop_key      ; every 256 bytes: has RUN/STOP been pressed?
.check_status
        lda IO_STATUS
        bne .status_set         ; the end of the file, or an error
        lda in_pos+1
        cmp #>IN_BUF_END
        bne .read_byte          ; room for more
        beq .filled             ; (always taken) the buffer is full
.status_set
        and #IO_ERRORS
        bne .failed             ; a time-out, or no drive: a read error
        lda #1                  ; the end of the file: its last byte is in
        sta in_eof
.filled jsr KERNAL_CLRCHN       ; ROM: back to the keyboard
        lda in_pos              ; the data ends here
        sta in_end
        lda in_pos+1
        sta in_end+1
        lda #<IN_BUF            ; and starts at the beginning
        sta in_pos
        lda #>IN_BUF
        sta in_pos+1
        clc                     ; report: read
        rts
.no_more
        sec                     ; report: no more data
        rts
.failed jsr KERNAL_CLRCHN       ; ROM: back to the keyboard
        jmp report_read_error   ; say so, and leave

; Does:  Writes a byte to the target, through the output buffer, and
;        counts it. In the first of two passes nothing is written.
; Wants: A = the byte; out_pos; counting.
; Gives: The byte in the buffer (written when it is full). X and Y may
;        change.
!zone out_byte
out_byte
        ldy counting
        bne .done               ; the first pass: only measuring
        sta (out_pos),y         ; (Y is 0)
        jsr count_byte          ; one byte more
        inc out_pos
        bne .done               ; still within the same 256 bytes
        inc out_pos+1
        lda out_pos+1
        cmp #>OUT_BUF_END
        bne .done               ; room for more
        jmp flush_output        ; the buffer is full: write it (and return)
.done   rts

; Does:  Writes the output buffer to the target and empties it. RUN/STOP
;        is checked every 256 bytes.
; Wants: The target open as LF_DST; OUT_BUF up to out_pos.
; Gives: out_pos = OUT_BUF.
!zone flush_output
flush_output
        lda #<OUT_BUF
        sta data_ptr
        lda #>OUT_BUF
        sta data_ptr+1
        ldx #LF_DST
        jsr KERNAL_CHKOUT       ; ROM: write to the target
        bcs .failed             ; not possible
        ; write byte after byte up to out_pos
.next_byte
        lda data_ptr
        cmp out_pos
        bne .write_byte         ; not there yet
        lda data_ptr+1
        cmp out_pos+1
        beq .written            ; all written
.write_byte
        ldy #0
        lda (data_ptr),y
        jsr KERNAL_CHROUT       ; ROM: write the byte to the file
        inc data_ptr
        bne .next_byte          ; still within the same 256 bytes
        inc data_ptr+1
        jsr check_stop_key      ; every 256 bytes: has RUN/STOP been pressed?
        jmp .next_byte          ; on to the next byte
.written
        jsr KERNAL_CLRCHN       ; ROM: back to keyboard and screen
        lda #<OUT_BUF           ; the buffer is empty again
        sta out_pos
        lda #>OUT_BUF
        sta out_pos+1
        rts
.failed jsr KERNAL_CLRCHN       ; ROM: back to keyboard and screen
        ldx #<m_no_device
        ldy #>m_no_device
        jsr print               ; the drive is gone
        jmp quit                ; leave

; Does:  Writes bytes from memory to the target.
; Wants: A = how many; X/Y = their address (low/high).
; Gives: The bytes written (see out_byte).
!zone out_bytes
out_bytes
        stx table_ptr
        sty table_ptr+1
        sta run_left
        lda #0
        sta run_index
        ; one byte after another
.next_byte
        lda run_left
        beq .done               ; all written
        ldy run_index
        lda (table_ptr),y
        jsr out_byte            ; write it
        inc run_index
        dec run_left
        jmp .next_byte          ; on to the next
.done   rts

; Does:  Writes zeros to the target.
; Wants: A = how many.
; Gives: The zeros written (see out_byte).
!zone out_zeros
out_zeros
        sta run_left
        ; one zero after another
.next_zero
        lda run_left
        beq .done               ; all written
        lda #0
        jsr out_byte            ; one zero
        dec run_left
        jmp .next_zero          ; on to the next
.done   rts

; Does:  Passes a PETSCII character to the writer for the target's format,
;        counting the lines and keeping the column of the line being made.
; Wants: A = the character; writer_vector.
; Gives: What the writer does; in_column, line_open.
!zone emit
emit    cmp #PET_RETURN
        bne .character          ; not the end of a line
        pha
        jsr count_line          ; a line ends
        lda #0
        sta in_column
        sta line_open
        pla
        jmp (writer_vector)     ; write it (and return from there)
.character
        inc in_column
        ldx #1
        stx line_open
        jmp (writer_vector)     ; write it (and return from there)

; Does:  Emits blanks up to the next column that is a multiple of 8 (at
;        least one): a TAB.
; Wants: in_column.
; Gives: The blanks emitted.
!zone expand_tab
expand_tab
        ; one blank after another
.blank  lda #PET_SPACE
        jsr emit                ; one blank
        lda in_column
        and #TAB_WIDTH-1
        bne .blank              ; not at a tab stop yet
        rts


;---------------------------------------------------------------- PETSCII
; Does:  The reader for PETSCII (built in): passes every byte on as it is.
; Wants: The source open.
; Gives: Every byte emitted, to the end of the file.
!zone petscii_reader
petscii_reader
        ; one byte after another until the file ends
.next_byte
        jsr in_byte             ; the next byte
        bcs .done               ; the end of the file
        jsr emit                ; as it is
        jmp .next_byte          ; on to the next
.done   rts

; Does:  The writer for PETSCII (built in): writes the character as it is.
; Wants: A = the character.
; Gives: As out_byte.
petscii_writer
        jmp out_byte            ; as it is (and return from there)


; Does:  Takes one byte of ASCII (for the modules that read ASCII or turn
;        bytes into it: ASCII, EBCDIC, CP/M, Apple II): CR, LF, CR LF and LF
;        CR (the BBC Micro's) each end a line, so CR LF CR LF is two line
;        ends and so is LF CR LF CR; TAB goes on to the next column that is
;        a multiple of 8; from $80 up the bytes are UTF-8 (or Latin-1): a
;        character's first byte ($c0-$ff) gives a "?", the others are
;        dropped. Other bytes are emitted as they are.
; Wants: A = the byte; last_cr (what the last byte was).
; Gives: What it stands for emitted; last_cr.
!zone text_in
text_in cmp #ASCII_CR
        bne .not_cr             ; not a CR
        ldx #LAST_CR            ; (an LF after it is part of the line end)
        ldy #LAST_LF            ; LF CR: the LF has ended the line
        bne .line_end           ; (always taken)
.not_cr cmp #ASCII_LF
        bne .not_lf             ; not an LF
        ldx #LAST_LF            ; (a CR after it is part of the line end)
        ldy #LAST_CR            ; CR LF: the CR has ended the line
.line_end
        cpy last_cr
        beq .second             ; the second of a pair
        stx last_cr
        lda #PET_RETURN
        jmp emit                ; the line ends (and return from there)
.second lda #0                  ; part of the line end before: nothing
        sta last_cr             ; (and the next CR or LF ends a line)
        rts
.not_lf ldx #0
        stx last_cr
        cmp #ASCII_TAB
        bne .not_tab            ; not a TAB
        jmp expand_tab          ; blanks to the next tab stop (and return)
.not_tab
        cmp #UTF8_FIRST
        bcc .below_utf8         ; below $c0
        lda #PET_QUESTION       ; a character PETSCII lacks
        jmp emit                ; (and return from there)
.below_utf8
        cmp #ASCII_HIGH
        bcs .drop               ; $80-$bf: dropped
        tax
        lda ascii_to_pet,x
        beq .drop               ; a control code: dropped
        jmp emit                ; the character (and return from there)
.drop   rts







; Does:  Ends reversed text being read (a SpeedScript format command,
;        ATASCII's inverse video) with RVS OFF, if there is any.
; Wants: in_rvs.
; Gives: in_rvs = 0; RVS OFF emitted if it was on.
!zone reverse_ends
reverse_ends
        lda in_rvs
        beq .done               ; none
        lda #0
        sta in_rvs
        lda #PET_RVS_OFF
        jmp emit                ; it ends (and return from there)
.done   rts












;---------------------------------------------------------------- modules
; Does:  Loads the modules the two formats need (PETSCII needs none).
; Wants: in_format, out_format.
; Gives: Carry clear and the modules in their areas; carry set if one
;        cannot be loaded and the user gives up.
!zone load_modules
load_modules
        lda in_format
        ldx #0                  ; the reader
        jsr load_module         ; load it if needed
        bcs .done               ; the user gave up
        lda out_format
        ldx #1                  ; the writer
        jmp load_module         ; load it if needed (and return from there)
.done   rts

; Does:  Loads the module for a format, unless it is in memory already.
;        When it cannot be loaded, says so and asks where the modules are,
;        until one loads or the user gives up.
; Wants: A = the format; X = 0 for its reader, 1 for its writer; the
;        modules' place.
; Gives: Carry clear and the module in its area; carry set if the user
;        gives up.
!zone load_module
load_module
        sta mod_format
        stx mod_kind
        cmp #FORMAT_PETSCII
        beq .loaded             ; PETSCII is built in
        jsr module_in_memory    ; there already?
        bcc .loaded             ; yes
        ; load it, asking where the modules are until it loads
.try_load
        jsr load_module_file    ; load it
        bcc .check              ; loaded
        jsr ask_module_place    ; not found: where are they?
        bcc .try_load           ; there: try again
        rts                     ; the user gives up (carry set)
.check  jsr module_in_memory    ; is it one of ours?
        bcc .loaded             ; yes
        lda #0                  ; no: it must not be taken for one
        tay
        sta (table_ptr),y
        jsr print_module_name   ; "conv.r.ascii is not for this conv."
        ldx #<m_not_ours
        ldy #>m_not_ours
        jsr print               ; say so
        jsr ask_module_place    ; where are the right ones?
        bcc .try_load           ; there: try again
        rts                     ; the user gives up (carry set)
.loaded clc                     ; report: in memory
        rts

; Does:  Tells whether a module is in its area, made for this CONV.
; Wants: mod_kind, mod_format.
; Gives: Carry clear if it is; table_ptr = the area.
!zone module_in_memory
module_in_memory
        lda #<READER_AREA       ; the area, and the header it must have
        sta table_ptr
        lda #>READER_AREA
        sta table_ptr+1
        lda #MODULE_READER
        ldx mod_kind
        beq .have_area          ; a reader
        lda #<WRITER_AREA
        sta table_ptr
        lda #>WRITER_AREA
        sta table_ptr+1
        lda #MODULE_WRITER
.have_area
        sta mod_header          ; "r" or "w",
        lda mod_format
        sta mod_header+1        ; the format,
        lda #<emit              ; and this CONV's addresses
        sta mod_header+2
        lda #>emit
        sta mod_header+3
        lda #<program_vars_end
        sta mod_header+4
        lda #>program_vars_end
        sta mod_header+5
        ldy #MODULE_HEADER_LEN-1
        ; compare the header, last byte first
.compare
        lda (table_ptr),y
        cmp mod_header,y
        bne .not_there          ; different
        dey
        bpl .compare            ; more to compare
        clc                     ; report: there
        rts
.not_there
        sec                     ; report: not there
        rts

; Does:  LOADs a module's file (the modules' prefix + "conv.r.NAME" or
;        "conv.w.NAME") from the modules' drive into its area.
; Wants: mod_kind, mod_format; mod_device, mod_prefix.
; Gives: Carry clear when loaded; carry set, after saying so, if it
;        cannot be.
!zone load_module_file
load_module_file
        jsr dos_text_clear      ; build prefix + name
        ldy #0
        ; the prefix, character by character
.prefix_char
        cpy mod_prefix_len
        beq .add_name           ; all of it
        lda mod_prefix,y
        jsr dos_text_add        ; one character
        iny
        bne .prefix_char        ; the next one
.add_name
        jsr module_name_text    ; "conv.r.ascii"
        lda #LF_LOAD
        ldx mod_device
        ldy #0                  ; load to the address given
        jsr KERNAL_SETLFS       ; ROM: the drive
        lda dos_text_len
        ldx #<dos_text
        ldy #>dos_text
        jsr KERNAL_SETNAM       ; ROM: the name
        jsr module_in_memory    ; (where it goes: table_ptr)
        lda #0                  ; load, not verify
        ldx table_ptr
        ldy table_ptr+1
        jsr KERNAL_LOAD         ; ROM: load it
        bcs .failed             ; not loaded
        rts                     ; loaded (carry clear)
.failed jsr print_module_name   ; "conv.r.ascii not found on drive 8."
        ldx #<m_not_found_on
        ldy #>m_not_found_on
        jsr print               ; " not found on drive "
        lda mod_device
        jsr print_number_a      ; the drive
        ldx #<m_period
        ldy #>m_period
        jsr print               ; "."
        sec                     ; report: not loaded
        rts

; Does:  Adds a module's name to dos_text ("conv.r.ascii").
; Wants: mod_kind, mod_format.
; Gives: The name added.
!zone module_name_text
module_name_text
        ldx #<s_module
        ldy #>s_module
        jsr dos_text_add_string ; "conv."
        lda #MODULE_READER
        ldx mod_kind
        beq .add_kind           ; a reader: "r"
        lda #MODULE_WRITER      ; a writer: "w"
.add_kind
        jsr dos_text_add        ; the kind,
        lda #PET_DOT
        jsr dos_text_add        ; ".",
        ldx mod_format
        lda format_names_low,x
        ldy format_names_high,x
        tax
        jmp dos_text_add_string ; the format's name (and return from there)

; Does:  Prints a module's name.
; Wants: mod_kind, mod_format.
; Gives: The name on the screen; dos_text used.
!zone print_module_name
print_module_name
        jsr dos_text_clear      ; build it
        jsr module_name_text    ; in the text for the drive
        ldx #0
        ; print it character by character
.next_char
        cpx dos_text_len
        beq .done               ; all of it
        lda dos_text,x
        jsr KERNAL_CHROUT       ; ROM: one character
        inx
        bne .next_char          ; the next one
.done   rts

; Does:  Prints a number 0 to 255 in decimal.
; Wants: A = the number.
; Gives: It on the screen; number used up.
print_number_a
        sta number
        lda #0                  ; (as wide as it is)
        sta number+1
        sta number+2
        jmp print_number        ; print it (and return from there)

; Does:  Asks where the modules are: a drive and/or a place ("#9",
;        "//tools/:", "#9 3:"). The answer is kept under the KERNAL until
;        the C64 is switched off, so the next run of CONV finds the modules
;        there.
; Wants: Nothing.
; Gives: Carry clear and mod_device, mod_prefix set (and kept); carry set
;        for the back-arrow or an empty line.
!zone ask_module_place
ask_module_place
        ; ask until a place is given
.ask_again
        ldx #<m_modules_on
        ldy #>m_modules_on
        jsr print               ; the prompt
        ldx #INPUT_MAX
        jsr read_line           ; let the user type the answer
        bcs .cancel             ; the back-arrow
        lda mod_device          ; the modules' drive, unless "#n" is typed
        sta device
        lda #FILE_NAME_MAX
        sta name_max
        lda #1
        sta name_optional       ; a place alone is the answer
        jsr parse_file_spec     ; take the answer apart
        ldx #0
        stx name_optional
        bcs .ask_again          ; a bad entry: ask again
        cmp #0
        beq .cancel             ; an empty line
        lda parts_name_len
        beq .take_place         ; a place, no name: right
        ldx #<m_place_only
        ldy #>m_place_only
        jsr print               ; a name: say what is wanted
        jmp .ask_again          ; and ask again
.take_place
        lda device
        sta mod_device
        ldy #PREFIX_MAX
        ; take the prefix, its length and characters
.copy_prefix
        lda prefix_len,y
        sta mod_prefix_len,y
        dey
        bpl .copy_prefix        ; more bytes to copy
        jsr use_target_place    ; the current place as it was
        jsr module_place_save   ; keep the answer
        clc                     ; report: a place
        rts
.cancel jsr use_target_place    ; the current place as it was
        sec                     ; report: none
        rts

; Does:  Takes the modules' place from the RAM under the KERNAL
;        (MODULE_PLACE) if it is there (its magic and sum are right);
;        otherwise the drive CONV came from, in its current folder or
;        partition.
; Wants: device.
; Gives: mod_device, mod_prefix, mod_prefix_len.
!zone module_place_load
module_place_load
        sei                     ; no interrupts while the KERNAL is away
        lda #MEMORY_NO_ROMS
        sta CPU_PORT
        ldx #MODULE_PLACE_LEN-1
        ; copy the block, byte by byte
.copy_byte
        lda MODULE_PLACE,x
        sta mod_block,x
        dex
        bpl .copy_byte          ; until all of it is copied
        lda #MEMORY_NO_BASIC    ; the KERNAL back
        sta CPU_PORT
        cli
        jsr module_place_sum    ; is the sum right?
        cmp mod_block+MODULE_PLACE_LEN-1
        bne .unknown            ; no
        ldx #MODULE_MAGIC_LEN-1
        ; and the magic? compare it, last byte first
.check_magic
        lda mod_block,x
        cmp module_magic,x
        bne .unknown            ; no
        dex
        bpl .check_magic        ; more to compare
        ldx #PREFIX_MAX+1
        ; it is: take the drive, the prefix's length and the prefix
.take_place
        lda mod_block+MODULE_MAGIC_LEN,x
        sta mod_device,x
        dex
        bpl .take_place         ; more bytes to copy
        rts
.unknown
        lda device              ; the drive CONV came from,
        sta mod_device
        lda #0                  ; as it is now
        sta mod_prefix_len
        rts

; Does:  Keeps the modules' place in the RAM under the KERNAL, with a magic
;        and a sum.
; Wants: mod_device, mod_prefix, mod_prefix_len.
; Gives: The block written.
!zone module_place_save
module_place_save
        ldx #MODULE_MAGIC_LEN-1
        ; the magic, byte by byte
.magic_byte
        lda module_magic,x
        sta mod_block,x
        dex
        bpl .magic_byte         ; more to copy
        ldx #PREFIX_MAX+1
        ; the drive, the prefix's length and the prefix
.place_byte
        lda mod_device,x
        sta mod_block+MODULE_MAGIC_LEN,x
        dex
        bpl .place_byte         ; more to copy
        jsr module_place_sum    ; and the sum
        sta mod_block+MODULE_PLACE_LEN-1
        sei                     ; no interrupts while the KERNAL is away
        lda #MEMORY_NO_ROMS
        sta CPU_PORT
        ldx #MODULE_PLACE_LEN-1
        ; copy the block, byte by byte
.copy_byte
        lda mod_block,x
        sta MODULE_PLACE,x
        dex
        bpl .copy_byte          ; until all of it is copied
        lda #MEMORY_NO_BASIC    ; the KERNAL back
        sta CPU_PORT
        cli
        rts

; Does:  Works out the sum of the modules' place block's bytes before the
;        last.
; Wants: mod_block.
; Gives: A = the sum.
!zone module_place_sum
module_place_sum
        lda #0
        ldx #MODULE_PLACE_LEN-2
        clc
        ; add them up
.add_byte
        adc mod_block,x
        dex
        bpl .add_byte           ; more to add
        rts

module_magic
        !pet "vmod"             ; the modules' place starts so

; The modules' file names, after "conv.r." or "conv.w.", in the order of
; FORMAT_... (PETSCII has none).
format_names_low
        !byte <s_none, <s_ascii, <s_baudot, <s_ebcdic, <s_speedscr
        !byte <s_geowrite, <s_cpm, <s_atascii, <s_apple, <s_screen
        !byte <s_zx81, <s_spectrum, <s_iff
format_names_high
        !byte >s_none, >s_ascii, >s_baudot, >s_ebcdic, >s_speedscr
        !byte >s_geowrite, >s_cpm, >s_atascii, >s_apple, >s_screen
        !byte >s_zx81, >s_spectrum, >s_iff
s_none      !byte 0
s_ascii     !pet "ascii", 0
s_baudot    !pet "baudot", 0
s_ebcdic    !pet "ebcdic", 0
s_speedscr  !pet "speedscr", 0
s_geowrite  !pet "geowrite", 0
s_cpm       !pet "cpm", 0
s_atascii   !pet "atascii", 0
s_apple     !pet "apple", 0
s_screen    !pet "screen", 0
s_zx81      !pet "zx81", 0
s_spectrum  !pet "spectrum", 0
s_iff       !pet "iff", 0
s_module    !pet "conv.", 0

;---------------------------------------------------------------- texts
s_temp_name !pet "conv.tmp", 0
s_prg_write !pet ",p,w", 0
m_title     !pet "conv: convert a text file.", PET_RETURN
            !pet "geowrite is written as a cvt file:", PET_RETURN
            !pet "convert 2.5 makes it a document.", PET_RETURN
            !pet "#9 name: drive 9. _ or return: quit.", PET_RETURN
            !pet "@cmd: disk command. @$: directory.", PET_RETURN
            !pet "formats: cursor keys and return.", PET_RETURN, PET_RETURN, 0
m_from      !pet "from file: ", 0
m_colours   !pet "colour memory too (y/n)? ", 0
m_to        !pet "to file: ", 0
; The menu, a tree of nodes. The systems are nodes 0-10, PETSCII first,
; then by maker or system; each system's list of formats follows as nodes
; of their own. A node has its text, its count (0 for a format, else the
; lines of its list), its value (a format, FORMAT_...; or the first node
; of its list) and, for a format, its option.
; 0 PETSCII, 1 Acorn, 2 Apple, 3 Atari, 4 Commodore, 5 CP/M, 6 DEC, 7 IBM,
; 8 Sinclair, 9 Teletype, 10 Unix; Acorn's 11-12 (BBC Micro, RISC OS);
; Apple's 13-15 (DOS 3.3, ProDOS, Mac); Commodore's 16-21 (SpeedScript,
; geoWrite, three screens, Amiga); IBM's 22-24 (PC, EBCDIC lines, cards);
; Sinclair's 25-28 (ZX81, ZX80, Spectrum, Tasword); Teletype's 29-30
; (ITA2, US TTY); the Amiga's 31-32 (plain text, IFF FTXT).
node_text_low
        !byte <t_petscii, <t_acorn, <t_apple, <t_atari, <t_commodore, <t_cpm
        !byte <t_dec, <t_ibm, <t_sinclair, <t_teletype, <t_unix
        !byte <t_bbc, <t_riscos, <t_dos33, <t_prodos, <t_mac
        !byte <t_speedscript, <t_geowrite, <t_c64, <t_vic20, <t_80, <t_amiga
        !byte <t_pc, <t_lines, <t_cards, <t_zx81, <t_zx80, <t_spectrum
        !byte <t_tasword, <t_ita2, <t_ustty, <t_amiga_text, <t_ftxt
node_text_high
        !byte >t_petscii, >t_acorn, >t_apple, >t_atari, >t_commodore, >t_cpm
        !byte >t_dec, >t_ibm, >t_sinclair, >t_teletype, >t_unix
        !byte >t_bbc, >t_riscos, >t_dos33, >t_prodos, >t_mac
        !byte >t_speedscript, >t_geowrite, >t_c64, >t_vic20, >t_80, >t_amiga
        !byte >t_pc, >t_lines, >t_cards, >t_zx81, >t_zx80, >t_spectrum
        !byte >t_tasword, >t_ita2, >t_ustty, >t_amiga_text, >t_ftxt
node_count
        !byte 0, 2, 3, 0, 6, 0, 0, 3, 4, 2, 0
        !byte 0, 0, 0, 0, 0
        !byte 0, 0, 0, 0, 0, 2
        !byte 0, 0, 0, 0, 0, 0
        !byte 0, 0, 0, 0, 0
node_value
        !byte FORMAT_PETSCII, 11, 13, FORMAT_ATASCII, 16, FORMAT_CPM
        !byte FORMAT_ASCII, 22, 25, 29, FORMAT_ASCII
        !byte FORMAT_ASCII, FORMAT_ASCII, FORMAT_APPLE, FORMAT_APPLE, FORMAT_ASCII
        !byte FORMAT_SPEEDSCRIPT, FORMAT_GEOWRITE, FORMAT_SCREEN, FORMAT_SCREEN
        !byte FORMAT_SCREEN, 31
        !byte FORMAT_ASCII, FORMAT_EBCDIC, FORMAT_EBCDIC, FORMAT_ZX81, FORMAT_ZX81
        !byte FORMAT_SPECTRUM, FORMAT_SPECTRUM, FORMAT_BAUDOT, FORMAT_BAUDOT
        !byte FORMAT_ASCII, FORMAT_FTXT
node_option
        !byte 0, 0, 0, 0, 0, 0
        !byte EOL_CRLF, 0, 0, 0, EOL_LF
        !byte EOL_CR|ASCII_BBC, EOL_LF|ASCII_LATIN1, APPLE_DOS, APPLE_PRODOS, EOL_CR
        !byte 0, 0, SCREEN_C64, SCREEN_VIC20
        !byte SCREEN_80, 0
        !byte EOL_CRLF, EBCDIC_LINES, EBCDIC_RECORDS, ZX_ZX81, ZX_ZX80
        !byte SPECTRUM_TEXT, SPECTRUM_TASWORD, VARIANT_ITA2, VARIANT_USTTY
        !byte EOL_LF|ASCII_LATIN1, 0
; the menu's texts (a system's name in capitals, a format's not)
t_petscii   !pet "petscii (cbm ascii)", 0
t_acorn     !pet "Acorn", 0
t_bbc       !pet "bbc micro (beeb)", 0
t_riscos    !pet "risc os (arthur)", 0
t_apple     !pet "Apple", 0
t_dos33     !pet "apple ii dos 3.3", 0
t_prodos    !pet "apple ii prodos (prodos 8)", 0
t_mac       !pet "macintosh (mac)", 0
t_atari     !pet "atari (atascii)", 0
t_commodore !pet "Commodore", 0
t_speedscript
            !pet "speedscript", 0
t_geowrite  !pet "geowrite", 0
t_c64       !pet "c64 screen (commodore 64)", 0
t_vic20     !pet "vic-20 screen (vc-20, vic-1001)", 0
t_80        !pet "80 column screen (pet, c128 vdc)", 0
t_cpm       !pet "cp/m", 0
t_dec       !pet "dec (digital)", 0
t_ibm       !pet "IBM", 0
t_pc        !pet "pc (ms-dos, pc-dos)", 0
t_lines     !pet "ebcdic lines (cp037)", 0
t_cards     !pet "ebcdic cards (punched cards)", 0
t_sinclair  !pet "Sinclair", 0
t_zx81      !pet "zx81 (timex sinclair 1000)", 0
t_zx80      !pet "zx80", 0
t_spectrum  !pet "spectrum (zx spectrum)", 0
t_tasword   !pet "tasword (tasword two)", 0
t_teletype  !pet "Teletype", 0
t_ita2      !pet "ita2 (baudot-murray)", 0
t_ustty     !pet "us tty", 0
t_unix      !pet "unix", 0
t_amiga     !pet "Amiga", 0
t_amiga_text
            !pet "plain text (latin-1)", 0
t_ftxt      !pet "iff ftxt (formatted text)", 0
m_exists    !pet " exists.", PET_RETURN, "replace it (y/n)? ", 0
m_not_ours  !pet " is not for this conv.", PET_RETURN, 0
m_not_found_on
            !pet " not found on drive ", 0
m_period    !pet ".", PET_RETURN, 0
m_modules_on
            !pet "conv's modules are on: ", 0
m_place_only
            !pet "a drive or place, such as #9 //tools/:", PET_RETURN, 0
m_converting
            !pet "converting...", PET_RETURN, 0
m_made      !pet "made ", 0
m_unchanged !pet " is unchanged.", PET_RETURN, 0
m_in_temp   !pet "the converted text is in conv.tmp", PET_RETURN, 0

;---------------------------------------------------------------- variables
; CONV's variables follow the shared ones (main clears them).
conv_vars     = vars_end
in_format     = conv_vars       ; the source's format (FORMAT_...)
out_format    = in_format+1     ; the target's format
in_option     = out_format+1    ; the answer to the source format's question
out_option    = in_option+1     ; the answer to the target format's question
in_place      = out_option+1    ; PLACE_SIZE: where the source is
in_name_len   = in_place+PLACE_SIZE
in_name       = in_name_len+1   ; NAME_SIZE: its name
out_place     = in_name+NAME_SIZE ; PLACE_SIZE: where the target goes
out_name_len  = out_place+PLACE_SIZE
out_name      = out_name_len+1  ; NAME_SIZE: its name
out_exists    = out_name+NAME_SIZE ; the target is there already
in_end        = out_exists+1    ; 2: where the data in the input buffer ends
in_eof        = in_end+2        ; the source has no more data than the buffer's
counting      = in_eof+1        ; the first of two passes: nothing is written
run_left      = counting+1      ; bytes out_bytes still has to write
run_index     = run_left+1      ; the next of them
mod_format    = run_index+1     ; the module being loaded: its format,
mod_kind      = mod_format+1    ; 0: reader, 1: writer
mod_header    = mod_kind+1      ; MODULE_HEADER_LEN: the header it must have
mod_device    = mod_header+MODULE_HEADER_LEN ; where the modules are: the drive,
mod_prefix_len= mod_device+1    ; the prefix's length
mod_prefix    = mod_prefix_len+1 ; PREFIX_MAX: and the prefix
mod_block     = mod_prefix+PREFIX_MAX ; MODULE_PLACE_LEN: the place as it is kept
; the state the core keeps for the readers, cleared before each pass
pass_state    = mod_block+MODULE_PLACE_LEN
line_open     = pass_state      ; the line being made has text, no RETURN yet
in_column     = line_open+1     ; characters on the line being made
last_cr       = in_column+1     ; text_in: the last input byte was a CR or LF
                                ; that ended a line (LAST_...), else 0
in_rvs        = last_cr+1       ; reversed text is being read (reverse_ends)
pass_state_end= in_rvs+1
option_side   = pass_state_end  ; ask_format: 0 for the source, 1 for the target
menu_top      = option_side+1   ; the menu's first row on the screen
menu_depth    = menu_top+1      ; lists opened (0: the systems' only)
menu_first    = menu_depth+1    ; MENU_DEPTHS: each list's first node,
menu_count    = menu_first+MENU_DEPTHS ; its lines,
menu_bar      = menu_count+MENU_DEPTHS ; the line of its bar (or open node),
menu_index    = menu_bar+MENU_DEPTHS ; and the line being drawn
menu_drawn    = menu_index+MENU_DEPTHS ; the depth being drawn
menu_node     = menu_drawn+1    ; the node being drawn
menu_chosen   = menu_node+1     ; the format chosen (a node)
menu_row      = menu_chosen+1   ; the row being drawn
menu_column   = menu_row+1      ; and its column
menu_reverse  = menu_column+1   ; SCREEN_REVERSE for the bar's line, or 0
menu_line     = menu_reverse+1  ; a line of the list
menu_y        = menu_line+1     ; (put_char keeps Y here)
menu_work     = menu_y+1        ; 2 work bytes (local names)
program_vars_end = menu_work+2
