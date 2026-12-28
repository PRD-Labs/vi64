; vi64 - a vi-style screen editor for the Commodore 64, with SLICE and SPLICE
; Copyright (C) 2026  PRD Labs
; SPDX-License-Identifier: GPL-3.0-or-later
; The PRD Labs name and logo are trademarks, not licensed under the GPL
; (an additional term under its section 7(e)): see TRADEMARKS.md.
;
; The Spectrum modules' tables, made by tools/convref.py --asm (do not edit:
; change convref.py and run it again; build.sh checks they agree).
; Numbers are decimal; a 0 means the character is dropped.

;@@ reader
; the keywords of the Spectrum: blanks (1 before, 2 after), then the text in ASCII,
; its last character with bit 7 set
spectrum_tokens
        !byte 0, 82, 78, 196    ; 165 RND
        !byte 0, 73, 78, 75, 69, 89, 164 ; 166 INKEY$
        !byte 0, 80, 201        ; 167 PI
        !byte 2, 70, 206        ; 168 FN
        !byte 2, 80, 79, 73, 78, 212 ; 169 POINT
        !byte 2, 83, 67, 82, 69, 69, 78, 164 ; 170 SCREEN$
        !byte 2, 65, 84, 84, 210 ; 171 ATTR
        !byte 2, 65, 212        ; 172 AT
        !byte 2, 84, 65, 194    ; 173 TAB
        !byte 2, 86, 65, 76, 164 ; 174 VAL$
        !byte 2, 67, 79, 68, 197 ; 175 CODE
        !byte 2, 86, 65, 204    ; 176 VAL
        !byte 2, 76, 69, 206    ; 177 LEN
        !byte 2, 83, 73, 206    ; 178 SIN
        !byte 2, 67, 79, 211    ; 179 COS
        !byte 2, 84, 65, 206    ; 180 TAN
        !byte 2, 65, 83, 206    ; 181 ASN
        !byte 2, 65, 67, 211    ; 182 ACS
        !byte 2, 65, 84, 206    ; 183 ATN
        !byte 2, 76, 206        ; 184 LN
        !byte 2, 69, 88, 208    ; 185 EXP
        !byte 2, 73, 78, 212    ; 186 INT
        !byte 2, 83, 81, 210    ; 187 SQR
        !byte 2, 83, 71, 206    ; 188 SGN
        !byte 2, 65, 66, 211    ; 189 ABS
        !byte 2, 80, 69, 69, 203 ; 190 PEEK
        !byte 2, 73, 206        ; 191 IN
        !byte 2, 85, 83, 210    ; 192 USR
        !byte 2, 83, 84, 82, 164 ; 193 STR$
        !byte 2, 67, 72, 82, 164 ; 194 CHR$
        !byte 2, 78, 79, 212    ; 195 NOT
        !byte 2, 66, 73, 206    ; 196 BIN
        !byte 3, 79, 210        ; 197 OR
        !byte 3, 65, 78, 196    ; 198 AND
        !byte 0, 60, 189        ; 199 <=
        !byte 0, 62, 189        ; 200 >=
        !byte 0, 60, 190        ; 201 <>
        !byte 3, 76, 73, 78, 197 ; 202 LINE
        !byte 3, 84, 72, 69, 206 ; 203 THEN
        !byte 3, 84, 207        ; 204 TO
        !byte 3, 83, 84, 69, 208 ; 205 STEP
        !byte 3, 68, 69, 70, 32, 70, 206 ; 206 DEF FN
        !byte 3, 67, 65, 212    ; 207 CAT
        !byte 3, 70, 79, 82, 77, 65, 212 ; 208 FORMAT
        !byte 3, 77, 79, 86, 197 ; 209 MOVE
        !byte 3, 69, 82, 65, 83, 197 ; 210 ERASE
        !byte 1, 79, 80, 69, 78, 32, 163 ; 211 OPEN #
        !byte 1, 67, 76, 79, 83, 69, 32, 163 ; 212 CLOSE #
        !byte 3, 77, 69, 82, 71, 197 ; 213 MERGE
        !byte 3, 86, 69, 82, 73, 70, 217 ; 214 VERIFY
        !byte 3, 66, 69, 69, 208 ; 215 BEEP
        !byte 3, 67, 73, 82, 67, 76, 197 ; 216 CIRCLE
        !byte 3, 73, 78, 203    ; 217 INK
        !byte 3, 80, 65, 80, 69, 210 ; 218 PAPER
        !byte 3, 70, 76, 65, 83, 200 ; 219 FLASH
        !byte 3, 66, 82, 73, 71, 72, 212 ; 220 BRIGHT
        !byte 3, 73, 78, 86, 69, 82, 83, 197 ; 221 INVERSE
        !byte 3, 79, 86, 69, 210 ; 222 OVER
        !byte 3, 79, 85, 212    ; 223 OUT
        !byte 3, 76, 80, 82, 73, 78, 212 ; 224 LPRINT
        !byte 3, 76, 76, 73, 83, 212 ; 225 LLIST
        !byte 3, 83, 84, 79, 208 ; 226 STOP
        !byte 3, 82, 69, 65, 196 ; 227 READ
        !byte 3, 68, 65, 84, 193 ; 228 DATA
        !byte 3, 82, 69, 83, 84, 79, 82, 197 ; 229 RESTORE
        !byte 3, 78, 69, 215    ; 230 NEW
        !byte 3, 66, 79, 82, 68, 69, 210 ; 231 BORDER
        !byte 3, 67, 79, 78, 84, 73, 78, 85, 197 ; 232 CONTINUE
        !byte 3, 68, 73, 205    ; 233 DIM
        !byte 3, 82, 69, 205    ; 234 REM
        !byte 3, 70, 79, 210    ; 235 FOR
        !byte 3, 71, 79, 32, 84, 207 ; 236 GO TO
        !byte 3, 71, 79, 32, 83, 85, 194 ; 237 GO SUB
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
        !byte 3, 82, 65, 78, 68, 79, 77, 73, 90, 197 ; 249 RANDOMIZE
        !byte 3, 73, 198        ; 250 IF
        !byte 3, 67, 76, 211    ; 251 CLS
        !byte 3, 68, 82, 65, 215 ; 252 DRAW
        !byte 3, 67, 76, 69, 65, 210 ; 253 CLEAR
        !byte 3, 82, 69, 84, 85, 82, 206 ; 254 RETURN
        !byte 3, 67, 79, 80, 217 ; 255 COPY

; block graphic (1 upper right, 2 upper left, 4 lower right, 8 lower left) -> PETSCII
pattern_pet
        !byte 32, 188, 190, 162, 172, 161, 191, 187, 187, 191, 161, 172, 162, 190, 188, 32 ; 0-15

; and 1 if it is reversed
pattern_rvs
        !byte 0, 0, 0, 1, 0, 1, 0, 1, 0, 1, 0, 1, 0, 1, 1, 1 ; 0-15

; the Spectrum's 8 colours (INK) as PETSCII colour codes
spectrum_pet_colours
        !byte 144, 31, 28, 156, 30, 159, 158, 5 ; 0-7

;@@ writer
; PETSCII's block graphics
quadrant_chars
        !byte 190, 188, 187, 172, 161, 162, 191 ; 0-6

; and their quarters
quadrant_patterns
        !byte 2, 1, 8, 4, 10, 12, 6 ; 0-6

; the PETSCII codes of the 16 VIC-II colours
pet_colours
        !byte 144, 5, 28, 159, 156, 30, 31, 158, 129, 149, 150, 151, 152, 153, 154, 155 ; 0-15

; each of them as the Spectrum's INK colour
pet_colour_ink
        !byte 0, 7, 2, 5, 3, 4, 1, 6, 2, 2, 2, 0, 0, 4, 1, 7 ; 0-15
