; vi64 - a vi-style screen editor for the Commodore 64, with SLICE and SPLICE
; Copyright (C) 2026  PRD Labs
; SPDX-License-Identifier: GPL-3.0-or-later
; The PRD Labs name and logo are trademarks, not licensed under the GPL
; (an additional term under its section 7(e)): see TRADEMARKS.md.
;
; The ZX81 and ZX80 modules' tables, made by tools/convref.py --asm (do not edit:
; change convref.py and run it again; build.sh checks they agree).
; Numbers are decimal; a 0 means the character is dropped.

;@@ reader
; ZX81 character -> a block graphic (1-15) or PETSCII
zx81_chars
        !byte 32, 2, 1, 3, 8, 10, 9, 11, 166, 168, 166, 34, 92, 36, 58, 63 ; 0-15
        !byte 40, 41, 62, 60, 61, 43, 45, 42, 47, 59, 44, 46, 48, 49, 50, 51 ; 16-31
        !byte 52, 53, 54, 55, 56, 57, 193, 194, 195, 196, 197, 198, 199, 200, 201, 202 ; 32-47
        !byte 203, 204, 205, 206, 207, 208, 209, 210, 211, 212, 213, 214, 215, 216, 217, 218 ; 48-63

; ZX80 character -> a block graphic (1-15) or PETSCII
zx80_chars
        !byte 32, 34, 10, 12, 2, 1, 8, 4, 9, 166, 168, 166, 92, 36, 58, 63 ; 0-15
        !byte 40, 41, 45, 43, 42, 47, 61, 62, 60, 59, 44, 46, 48, 49, 50, 51 ; 16-31
        !byte 52, 53, 54, 55, 56, 57, 193, 194, 195, 196, 197, 198, 199, 200, 201, 202 ; 32-47
        !byte 203, 204, 205, 206, 207, 208, 209, 210, 211, 212, 213, 214, 215, 216, 217, 218 ; 48-63

; block graphic (1 upper right, 2 upper left, 4 lower right, 8 lower left) -> PETSCII
pattern_pet
        !byte 32, 188, 190, 162, 172, 161, 191, 187, 187, 191, 161, 172, 162, 190, 188, 32 ; 0-15

; and 1 if it is reversed
pattern_rvs
        !byte 0, 0, 0, 1, 0, 1, 0, 1, 0, 1, 0, 1, 0, 1, 1, 1 ; 0-15

; the keywords of the ZX81: blanks (1 before, 2 after), then the text in ASCII,
; its last character with bit 7 set
zx81_tokens
        !byte 0, 82, 78, 196    ; 64 RND
        !byte 0, 73, 78, 75, 69, 89, 164 ; 65 INKEY$
        !byte 0, 80, 201        ; 66 PI
        !byte 0, 162            ; 192 "
        !byte 2, 65, 212        ; 193 AT
        !byte 2, 84, 65, 194    ; 194 TAB
        !byte 0, 191            ; 195 ?
        !byte 2, 67, 79, 68, 197 ; 196 CODE
        !byte 2, 86, 65, 204    ; 197 VAL
        !byte 2, 76, 69, 206    ; 198 LEN
        !byte 2, 83, 73, 206    ; 199 SIN
        !byte 2, 67, 79, 211    ; 200 COS
        !byte 2, 84, 65, 206    ; 201 TAN
        !byte 2, 65, 83, 206    ; 202 ASN
        !byte 2, 65, 67, 211    ; 203 ACS
        !byte 2, 65, 84, 206    ; 204 ATN
        !byte 2, 76, 206        ; 205 LN
        !byte 2, 69, 88, 208    ; 206 EXP
        !byte 2, 73, 78, 212    ; 207 INT
        !byte 2, 83, 81, 210    ; 208 SQR
        !byte 2, 83, 71, 206    ; 209 SGN
        !byte 2, 65, 66, 211    ; 210 ABS
        !byte 2, 80, 69, 69, 203 ; 211 PEEK
        !byte 2, 85, 83, 210    ; 212 USR
        !byte 2, 83, 84, 82, 164 ; 213 STR$
        !byte 2, 67, 72, 82, 164 ; 214 CHR$
        !byte 2, 78, 79, 212    ; 215 NOT
        !byte 0, 42, 170        ; 216 **
        !byte 3, 79, 210        ; 217 OR
        !byte 3, 65, 78, 196    ; 218 AND
        !byte 0, 60, 189        ; 219 <=
        !byte 0, 62, 189        ; 220 >=
        !byte 0, 60, 190        ; 221 <>
        !byte 3, 84, 72, 69, 206 ; 222 THEN
        !byte 3, 84, 207        ; 223 TO
        !byte 3, 83, 84, 69, 208 ; 224 STEP
        !byte 3, 76, 80, 82, 73, 78, 212 ; 225 LPRINT
        !byte 3, 76, 76, 73, 83, 212 ; 226 LLIST
        !byte 3, 83, 84, 79, 208 ; 227 STOP
        !byte 3, 83, 76, 79, 215 ; 228 SLOW
        !byte 3, 70, 65, 83, 212 ; 229 FAST
        !byte 3, 78, 69, 215    ; 230 NEW
        !byte 3, 83, 67, 82, 79, 76, 204 ; 231 SCROLL
        !byte 3, 67, 79, 78, 212 ; 232 CONT
        !byte 3, 68, 73, 205    ; 233 DIM
        !byte 3, 82, 69, 205    ; 234 REM
        !byte 3, 70, 79, 210    ; 235 FOR
        !byte 3, 71, 79, 84, 207 ; 236 GOTO
        !byte 3, 71, 79, 83, 85, 194 ; 237 GOSUB
        !byte 3, 73, 78, 80, 85, 212 ; 238 INPUT
        !byte 3, 76, 79, 65, 196 ; 239 LOAD
        !byte 3, 76, 73, 83, 212 ; 240 LIST
        !byte 3, 76, 69, 212    ; 241 LET
        !byte 3, 80, 65, 85, 83, 197 ; 242 PAUSE
        !byte 3, 78, 69, 88, 212 ; 243 NEXT
        !byte 3, 80, 79, 75, 197 ; 244 POKE
        !byte 3, 80, 82, 73, 78, 212 ; 245 PRINT
        !byte 3, 80, 76, 79, 212 ; 246 PLOT
        !byte 3, 82, 85, 206    ; 247 RUN
        !byte 3, 83, 65, 86, 197 ; 248 SAVE
        !byte 3, 82, 65, 78, 196 ; 249 RAND
        !byte 3, 73, 198        ; 250 IF
        !byte 3, 67, 76, 211    ; 251 CLS
        !byte 3, 85, 78, 80, 76, 79, 212 ; 252 UNPLOT
        !byte 3, 67, 76, 69, 65, 210 ; 253 CLEAR
        !byte 3, 82, 69, 84, 85, 82, 206 ; 254 RETURN
        !byte 3, 67, 79, 80, 217 ; 255 COPY

; the keywords of the ZX80: blanks (1 before, 2 after), then the text in ASCII,
; its last character with bit 7 set
zx80_tokens
        !byte 0, 162            ; 212 "
        !byte 3, 84, 72, 69, 206 ; 213 THEN
        !byte 3, 84, 207        ; 214 TO
        !byte 0, 187            ; 215 ;
        !byte 0, 172            ; 216 ,
        !byte 0, 169            ; 217 )
        !byte 0, 168            ; 218 (
        !byte 2, 78, 79, 212    ; 219 NOT
        !byte 0, 173            ; 220 -
        !byte 0, 171            ; 221 +
        !byte 0, 170            ; 222 *
        !byte 0, 175            ; 223 /
        !byte 3, 65, 78, 196    ; 224 AND
        !byte 3, 79, 210        ; 225 OR
        !byte 0, 42, 170        ; 226 **
        !byte 0, 189            ; 227 =
        !byte 0, 190            ; 228 >
        !byte 0, 188            ; 229 <
        !byte 3, 76, 73, 83, 212 ; 230 LIST
        !byte 3, 82, 69, 84, 85, 82, 206 ; 231 RETURN
        !byte 3, 67, 76, 211    ; 232 CLS
        !byte 3, 68, 73, 205    ; 233 DIM
        !byte 3, 83, 65, 86, 197 ; 234 SAVE
        !byte 3, 70, 79, 210    ; 235 FOR
        !byte 3, 71, 79, 32, 84, 207 ; 236 GO TO
        !byte 3, 80, 79, 75, 197 ; 237 POKE
        !byte 3, 73, 78, 80, 85, 212 ; 238 INPUT
        !byte 3, 82, 65, 78, 68, 79, 77, 73, 83, 197 ; 239 RANDOMISE
        !byte 3, 76, 69, 212    ; 240 LET
        !byte 0, 191            ; 241 ?
        !byte 0, 191            ; 242 ?
        !byte 3, 78, 69, 88, 212 ; 243 NEXT
        !byte 3, 80, 82, 73, 78, 212 ; 244 PRINT
        !byte 0, 191            ; 245 ?
        !byte 3, 78, 69, 215    ; 246 NEW
        !byte 3, 82, 85, 206    ; 247 RUN
        !byte 3, 83, 84, 79, 208 ; 248 STOP
        !byte 3, 67, 79, 78, 84, 73, 78, 85, 197 ; 249 CONTINUE
        !byte 3, 73, 198        ; 250 IF
        !byte 3, 71, 79, 32, 83, 85, 194 ; 251 GO SUB
        !byte 3, 76, 79, 65, 196 ; 252 LOAD
        !byte 3, 67, 76, 69, 65, 210 ; 253 CLEAR
        !byte 3, 82, 69, 205    ; 254 REM
        !byte 0, 191            ; 255 ?

;@@ writer
; ASCII ($20-$7f) -> ZX81 character ("?" if it has none)
ascii_to_zx81
        !byte 0, 15, 11, 15, 13, 15, 15, 15, 16, 17, 23, 21, 26, 22, 27, 24 ; 32-47
        !byte 28, 29, 30, 31, 32, 33, 34, 35, 36, 37, 14, 25, 19, 20, 18, 15 ; 48-63
        !byte 15, 38, 39, 40, 41, 42, 43, 44, 45, 46, 47, 48, 49, 50, 51, 52 ; 64-79
        !byte 53, 54, 55, 56, 57, 58, 59, 60, 61, 62, 63, 15, 12, 15, 15, 15 ; 80-95
        !byte 15, 38, 39, 40, 41, 42, 43, 44, 45, 46, 47, 48, 49, 50, 51, 52 ; 96-111
        !byte 53, 54, 55, 56, 57, 58, 59, 60, 61, 62, 63, 15, 15, 15, 15, 15 ; 112-127

; block graphic -> ZX81 character
pattern_zx81
        !byte 0, 2, 1, 3, 135, 133, 134, 132, 4, 6, 5, 7, 131, 129, 130, 128 ; 0-15

; ASCII ($20-$7f) -> ZX80 character ("?" if it has none)
ascii_to_zx80
        !byte 0, 15, 1, 15, 13, 15, 15, 15, 16, 17, 20, 19, 26, 18, 27, 21 ; 32-47
        !byte 28, 29, 30, 31, 32, 33, 34, 35, 36, 37, 14, 25, 24, 22, 23, 15 ; 48-63
        !byte 15, 38, 39, 40, 41, 42, 43, 44, 45, 46, 47, 48, 49, 50, 51, 52 ; 64-79
        !byte 53, 54, 55, 56, 57, 58, 59, 60, 61, 62, 63, 15, 12, 15, 15, 15 ; 80-95
        !byte 15, 38, 39, 40, 41, 42, 43, 44, 45, 46, 47, 48, 49, 50, 51, 52 ; 96-111
        !byte 53, 54, 55, 56, 57, 58, 59, 60, 61, 62, 63, 15, 15, 15, 15, 15 ; 112-127

; block graphic -> ZX80 character
pattern_zx80
        !byte 0, 5, 4, 131, 7, 130, 136, 134, 6, 8, 2, 135, 3, 132, 133, 128 ; 0-15

; PETSCII's block graphics (and the blank)
quadrant_chars
        !byte 32, 190, 188, 187, 172, 161, 162, 191 ; 0-7

; and their quarters
quadrant_patterns
        !byte 0, 2, 1, 8, 4, 10, 12, 6 ; 0-7

; the grey characters, all and lower half: the ZX81's, the ZX80's
zx_greys
        !byte 8, 9, 9, 10       ; 0-3
