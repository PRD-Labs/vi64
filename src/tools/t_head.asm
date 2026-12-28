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
; SLICE, SPLICE, SPELL, DICT: companion tools for vi64 - the names of everything
; outside the program (ROM routines, system variables, character codes,
; drive conventions). This file is assembled first, so every name below
; is known before it is used.
;======================================================================

;---------------------------------------------------------------- ROM routines
; Routines in the KERNAL, the C64's operating system in ROM, called
; through its jump table at the top of memory. Every call in the source
; uses these KERNAL_ names, so a ROM call is always recognisable.
KERNAL_SETLFS  = $ffba          ; set logical file, device, secondary address
KERNAL_SETNAM  = $ffbd          ; set the name for the next OPEN
KERNAL_LOAD    = $ffd5          ; load a file into memory
KERNAL_OPEN    = $ffc0          ; open a logical file
KERNAL_CLOSE   = $ffc3          ; close a logical file
KERNAL_CHKIN   = $ffc6          ; take input from a logical file
KERNAL_CHKOUT  = $ffc9          ; send output to a logical file
KERNAL_CLRCHN  = $ffcc          ; back to keyboard input and screen output
KERNAL_CHRIN   = $ffcf          ; read one byte from the input file
KERNAL_CHROUT  = $ffd2          ; write one byte to the output file (screen)
KERNAL_GETIN   = $ffe4          ; take one key from the keyboard buffer
KERNAL_STOP    = $ffe1          ; is the RUN/STOP key held down?
KERNAL_PLOT    = $fff0          ; read or set the cursor's row (X) and column (Y)

;---------------------------------------------------------------- system variables
; Variables the KERNAL keeps in zero page (its own names in brackets).
IO_STATUS         = $90         ; result of the last disk transfer (ST)
LAST_DEVICE       = $ba         ; drive of the last LOAD (FA)
CURSOR_BLINK_OFF  = $cc         ; 0 = the cursor blinks (BLNSW)
CHAR_UNDER_CURSOR = $ce         ; screen code the cursor hides (GDBLN)
CURSOR_IS_SHOWN   = $cf         ; the cursor is drawn right now (BLNON)
CURSOR_LINE_PTR   = $d1         ; start of the cursor's screen line (PNT)
CURSOR_COLUMN     = $d3         ; column of the cursor (PNTR)
KERNAL_MESSAGES   = $9d         ; which messages the KERNAL prints (MSGFLG)
JIFFY_LOW         = $a2         ; the jiffy clock's low byte, 60 a second (TI)
KEYS_WAITING      = $c6         ; keys in the keyboard buffer (NDX)

; bits of IO_STATUS
IO_TIMEOUT_WRITE  = %00000001
IO_TIMEOUT_READ   = %00000010
IO_END_OF_FILE    = %01000000
IO_NO_DEVICE      = %10000000
IO_ERRORS         = IO_TIMEOUT_WRITE | IO_TIMEOUT_READ | IO_NO_DEVICE

;---------------------------------------------------------------- our zero page
; Pointers for indirect addressing must be in zero page. These three
; locations are free while BASIC is not running a statement.
string_ptr      = $22           ; a message being printed or a name being built
data_ptr        = $fb           ; position in the data buffer
data_end        = $fd           ; end of the run of data to write

; SPELL and DICT need more pointers: they use BASIC's floating-point
; work bytes, which BASIC sets up afresh for each calculation, so they
; are free while our SYS runs.
src_ptr         = $57           ; where bytes are copied or compared from
dst_ptr         = $59           ; where bytes are copied to
word_ptr        = $5b           ; a word being looked at
entry_ptr       = $5d           ; an entry of SPELL's word table, or of DICT's list
link_ptr        = $5f           ; the link that leads to an entry
screen_ptr      = $61           ; a place on the screen
heap_ptr        = $63           ; where the next entry of SPELL's word table goes
window_ptr      = $65           ; a place in the dictionary window, or in DICT's text

;---------------------------------------------------------------- memory
BASIC_START     = $0801         ; where a BASIC program (and our stub) begins
BASIC_TOKEN_SYS = $9e           ; the SYS keyword in a BASIC line
DATA_BUF        = $2300         ; 31.25 KB buffer for the file data (SLICE,
DATA_BUF_END    = $a000         ; SPLICE), up to the BASIC ROM
SCREEN          = $0400         ; the text screen
SCREEN_ROWS     = 25
IO_START        = $d000         ; the I/O chips: SPELL and DICT use RAM up to here
COLOUR_RAM      = $d800         ; colour memory
VIC_MEMORY_SETUP= $d018         ; where the video chip finds screen and characters
VIC_BORDER      = $d020         ; the border's colour
VIC_BACKGROUND  = $d021         ; the background's colour
CIA2_PORT_A     = $dd00         ; bits 0-1: the video chip's 16K bank, inverted
VIC_BANK_BITS   = %00000011     ; %11: bank 0 ($0000-$3fff), %00: bank 3
CPU_PORT        = $01           ; which ROMs are in the memory map:
MEMORY_NORMAL   = %00110111     ; BASIC, KERNAL and I/O (as BASIC runs)
MEMORY_NO_BASIC = %00110110     ; KERNAL and I/O; RAM under BASIC ($a000-$bfff)
MEMORY_NO_ROMS  = %00110101     ; I/O only; RAM under BASIC and the KERNAL

; The dictionary's place (drive and path) is kept in the RAM under the
; KERNAL ROM, which BASIC, SLICE and SPLICE never use and vi64 leaves
; alone above its chain lists (vi64's build checks that it stays below
; DICT_PLACE). It stays there until the C64 is switched off, so SPELL
; and DICT know it whatever drive or path the file to check is on.
DICT_PLACE      = $ff00
; CONV keeps the place of its modules (conv.r.NAME, conv.w.NAME) next to
; it, in the same way.
MODULE_PLACE    = $ff20

; The splash screen (see show_splash): the file SPLASH is loaded at
; SPLASH_LOAD, and its picture is put together in the video chip's bank
; 3, which no tool uses before it begins its work.
SPLASH_LOAD     = $8000         ; the file's bytes (below the BASIC ROM)
SPLASH_SCREEN   = $c000         ; the picture's screen (bank 3 + $0000)
SPLASH_CHARS    = $c800         ; and its characters (bank 3 + $0800)
SPLASH_VIC_SETUP= %00000010     ; VIC_MEMORY_SETUP for those two
SPLASH_SCREEN_PAGES = 4         ; the screen's pages, blanked first
SPLASH_JIFFIES  = 180           ; shown for 3 seconds (or until a key)
; the file's header (tools/mksplash.py describes the format)
SPLASH_MAGIC_LEN= 4             ; "SPL" and the version, 1
SPLASH_BORDER   = 4             ; the border's colour
SPLASH_BACKGROUND = 5           ; the background's colour
SPLASH_COUNT    = 6             ; the number of characters (1-255)
SPLASH_COLUMN   = 7             ; the picture's column,
SPLASH_ROW      = 8             ; row,
SPLASH_WIDTH    = 9             ; width
SPLASH_HEIGHT   = 10            ; and height, in characters
SPLASH_HEADER_LEN = 11          ; then the characters, their colours, the picture

;---------------------------------------------------------------- the REU
REU_REGISTERS   = $df00         ; an REU's registers:
REU_COMMAND     = REU_REGISTERS+1 ; what to do
REU_C64_ADDRESS = REU_REGISTERS+2 ; the C64 address (2 bytes)
REU_EXPANSION_ADDRESS = REU_REGISTERS+4 ; the REU address (3 bytes; the third is the bank)
REU_LENGTH      = REU_REGISTERS+7 ; how many bytes (2 bytes)
REU_ADDRESS_CONTROL = REU_REGISTERS+10 ; which address stays fixed (0: neither)
REU_STASH       = %10010000     ; command: copy C64 memory to the REU, now
REU_FETCH       = %10010001     ; command: copy REU memory to the C64, now
REU_TEST_PATTERN  = %01011010   ; written to an address register and read back:
REU_TEST_PATTERN2 = %10100101   ; only an REU keeps them
REU_BANKS_MAX   = 256           ; an REU has at most 256 banks of 64K (16 MB)
REU_NOT_READ    = $ee           ; a fetch that did nothing leaves this in place

;---------------------------------------------------------------- characters
PET_RETURN      = 13
PET_DEL         = $14           ; the DEL key / delete one character
PET_LOWER_CASE  = $0e           ; switch the screen to lower/upper case
PET_CLEAR       = $93           ; clear the screen
PET_SPACE       = $20
PET_QUOTE       = $22
PET_HASH        = $23
PET_DOLLAR      = $24
PET_STAR        = $2a
PET_COMMA       = $2c
PET_DOT         = $2e
PET_ZERO        = $30
PET_COLON       = $3a
PET_EQUALS      = $3d
PET_QUESTION    = $3f
PET_AT          = $40
PET_LETTER_A    = $41           ; letters as they appear in lower case mode
PET_LETTER_E    = $45
PET_LETTER_L    = $4c
PET_LETTER_N    = $4e
PET_LETTER_P    = $50
PET_LETTER_Q    = $51
PET_LETTER_R    = $52
PET_LETTER_S    = $53
PET_LETTER_V    = $56
PET_LETTER_Y    = $59
PET_SHIFTED_N   = $ce           ; the same letters typed with SHIFT
PET_SHIFTED_Y   = $d9
PET_TILDE       = $7e           ; shown as the pi sign on the C64
PET_CONTROLS_HI = $80           ; codes $80-$9f are control codes, not
PET_PRINTABLE_HI= $a0           ; characters; printable again from $a0
KEY_RUN_STOP    = 3             ; what GETIN gives for RUN/STOP
KEY_BACK_ARROW  = $5f           ; the back-arrow key: cancel
DIGITS_IN_BASE  = 10
PET_EXCLAMATION = $21           ; SHIFT+1 (SHIFT+2 to 4 follow it)
PET_APOSTROPHE  = $27
PET_PLUS        = $2b
PET_MINUS       = $2d
PET_SLASH       = $2f
PET_ONE         = $31
PET_NINE        = $39
PET_LETTER_C    = $43
PET_LETTER_D    = $44
PET_LETTER_I    = $49
PET_LETTER_T    = $54
PET_LETTER_Z    = $5a
PET_ALT_UPPER_A = $61           ; capitals as some files hold them ($61-$7a)
PET_ALT_UPPER_Z = $7a
PET_SHIFTED_A   = $c1           ; capitals as typed with SHIFT ($c1-$da)
PET_SHIFTED_Z   = $da
ALT_UPPER_OFFSET= PET_ALT_UPPER_A-PET_LETTER_A ; take these away to get the
SHIFTED_OFFSET  = PET_SHIFTED_A-PET_LETTER_A ; small letter
LETTERS         = 26            ; a to z
KEY_CURSOR_DOWN = $11
KEY_CURSOR_UP   = $91
KEY_HOME        = $13

; PETSCII code ranges and how each is shown with screen codes (as vi64
; shows them)
PET_FIRST_VISIBLE   = $20       ; $00-$1f: control codes, shown reversed
PET_LETTER_RANGE    = $40       ; $40-$5f: screen code = code - $40
PET_GRAPHIC_RANGE   = $60       ; $60-$7f: screen code = code - $20
PET_CONTROL_RANGE_2 = $80       ; $80-$9f: control codes, shown reversed (code + $40)
PET_SHIFTED_RANGE   = $a0       ; $a0-$bf: screen code = code - $40
PET_HIGH_RANGE      = $c0       ; $c0-$fe: screen code = code - $80
PET_PI              = $ff       ; the pi sign,
SCREEN_PI           = $5e       ; shown with this screen code
SCREEN_SPACE        = $20
SCREEN_REVERSE      = %10000000 ; this bit shows a character reversed

;---------------------------------------------------------------- drives
DRIVE_FIRST     = 8             ; disk drives use device numbers 8 to 30
DRIVE_LAST      = 30
DOS_FIRST_ERROR = 20            ; status numbers below 20 are not errors
DOS_POSITION    = PET_LETTER_P  ; "P": go to a record of a REL file
DOS_SCRATCH     = PET_LETTER_S  ; "S": delete a file
DOS_RENAME      = PET_LETTER_R  ; "R": rename a file
DOS_REPLACE     = PET_AT        ; "@:" before a name: replace the file
DOS_DIRECTORY   = PET_DOLLAR    ; "$": the directory
DOS_WILDCARD    = PET_STAR
DOS_CHANNEL_OFS = 96            ; "P" names the channel as 96 + secondary address
NO_COLON        = $ff           ; "no ':' seen" while parsing a name

SA_LOAD_HERE = 0                ; LOAD to the address in X/Y, not the file's
LOAD_NOT_VERIFY = 0             ; LOAD loads (1 would compare)
LOAD_NOT_FOUND = 4              ; LOAD's error: no such file (5: no drive)

LF_SRC  = 2                     ; logical files; each uses its own number
LF_DST  = 3                     ; as the secondary address, except the
LF_REL  = 4                     ; directory, which must use 0
LF_DIR  = 5
LF_CMD  = 15                    ; command channel of the whole file's drive
LF_CMD2 = 14                    ; command channel of the parts' drive, if another
SA_DIRECTORY = 0
SA_COMMAND   = 15

;---------------------------------------------------------------- vi64's cache
; A vi64 cache is a REL file of 45-byte records; record 1 is its header
; (its layout is vi64's HEADER_ fields).
CACHE_HEADER_REC = 1
CACHE_MAGIC_LEN  = 4            ; header: "vi64" first
CACHE_H_VERSION  = 4            ; header: the cache's layout (vi64's CACHE_VERSION)
CACHE_H_LINES    = 5            ; header: how many lines (2 bytes)
CACHE_H_HIGH_WATER = 7          ; header: the first record never used (2 bytes)
CACHE_H_FREE_COUNT = 9          ; header: records on the free stack (2 bytes)
CACHE_H_INDEX_FIRST = 11        ; header: the line index's first record (2 bytes)
CACHE_H_FREE_FIRST = 13         ; header: the free stack's first record (2 bytes; 0: none)
CACHE_H_CLEAN    = 15           ; header: 1 = vi64 closed the cache cleanly
CACHE_H_MODIFIED = 16           ; header: edits not yet written to the file
CACHE_H_NAME_LEN = 23           ; header: the file name and its length
CACHE_H_NAME     = 24
CACHE_HEADER_KEEP= 40           ; how much of the header we look at
CACHE_HASHED_LEN = 14           ; names this long get a hashed cache name:
CACHE_HASH_KEEP  = 10           ; their first 10 characters, "~", 2 hex digits
CACHE_LAYOUT     = 2            ; the layout SPELL understands (vi64's CACHE_VERSION)

; Every other record holds part of a line, or entries of the line index
; or of the free record stack (vi64's PIECE_ fields):
RECORD_LEN       = 45
PIECE_FLAGS      = 0            ; its flags and how many bytes it holds,
PIECE_PREV       = 1            ; the record before it (2 bytes; 0: none),
PIECE_NEXT       = 3            ; the record after it (2 bytes; 0: none),
PIECE_DATA       = 5            ; and its text or entries
PIECE_TEXT       = RECORD_LEN-PIECE_DATA ; 40 bytes of text
PIECE_LENGTH_BITS= %00111111    ; flags: how many bytes of text (or entries) it holds,
PIECE_CONTINUED  = %01000000    ; not the line's first record,
PIECE_NO_RETURN  = %10000000    ; (first record) no RETURN follows the line;
PIECE_TABLE      = PIECE_CONTINUED|PIECE_NO_RETURN ; both: it holds entries
MAX_PIECES       = 6            ; a line takes at most 6 records:
LINE_MAX         = MAX_PIECES*PIECE_TEXT ; 240 characters
ENTRY_SIZE       = 2            ; an index or free stack entry: a record number
RECORD_ENTRIES   = PIECE_TEXT/ENTRY_SIZE ; 20 entries to a record
LINE_MULTI       = %10000000    ; index entry, high byte: the line has more records
RECORD_NUMBER_BITS = %01111111  ; index entry, high byte: the record number's bits
REC_NUMBER_LIMIT = $80          ; record numbers stay below $8000
FREE_RECS        = 36           ; the free stack takes at most 36 records,
FREE_MAX         = FREE_RECS*RECORD_ENTRIES ; 720 entries
NEVER_WRITTEN    = $ff          ; a record never written starts with this
DOS_RECORD_NOT_PRESENT = 50     ; past the REL file's end (writing extends it)

;---------------------------------------------------------------- limits
PREFIX_MAX  = 24                ; longest drive/partition/path prefix
PARTS_NAME_MAX = 14             ; longest parts name: the parts add two digits
FILE_NAME_MAX = 16              ; longest file name on a CBM drive
MAX_PARTS = 99
FILE_SLOTS = MAX_PARTS + 1      ; file 0 (the whole file) and parts 1..99
INPUT_MAX   = 24                ; longest input (fits after the prompt)
INPUT_MAX_PARTS  = 29           ; after "parts on: "
STATUS_TEXT_MAX = 39            ; longest drive status we keep
DIR_LINE_MAX = 63               ; longest directory line we keep
NUMBER_DIGITS = 8               ; numbers are printed from 8 digits
SCREEN_WIDTH = 40
CHAR_BYTES   = 8                ; a character is 8 rows of 8 dots
COUNT_COLUMN = 18               ; where the line count of a part is printed

; what check_one_cache finds out about a vi64 cache
CACHE_IS_FOREIGN = 0            ; not vi64's cache of that file: left alone
CACHE_IS_CLEAN   = 1            ; all its edits are in the file
CACHE_HAS_EDITS  = 2            ; edits not in the file: do not touch the file
