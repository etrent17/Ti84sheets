; ==============================================================================
; TI-84 Plus C Silver Edition - 6-Column Spreadsheet Engine (v3)
; Target: Zilog Z80 @ 15 MHz, 320x240 16-bit RGB565 Color LCD
; Assemble: spasm -T sheet6-v3.asm sheet6.8xp
; ==============================================================================
.nolist
#include "ti84pcse.inc"
.list

#define bcall(xxxx)     rst 28h \ .dw xxxx

; --- Grid & Memory Constants ---
NUM_COLS        .equ 6              ; Columns A through F
NUM_ROWS        .equ 20             ; Rows 1 through 20
CELL_SIZE       .equ 32             ; 1B type + 9B TI-Float + 22B raw string
GRID_BYTES      .equ NUM_COLS * NUM_ROWS * CELL_SIZE ; 3,840 bytes

; --- 320x240 Screen Geometry (All 6 Columns Fit Simultaneously) ---
VIS_COLS        .equ 6              ; Columns A..F visible at once
VIS_ROWS        .equ 11             ; 11 visible rows at 16px height
GUTTER_W        .equ 26             ; Row label gutter (0..25)
COL_WIDTH       .equ 49             ; 6 * 49 = 294px (26..319)
HDR_TOP_Y       .equ 24             ; Column header Y
GRID_TOP_Y      .equ 40             ; Cell grid Y start (40 + 11*16 = 216)
ROW_HEIGHT      .equ 16

; --- High-Contrast RGB565 Color Palette (Optimized for Black Small Font) ---
COL_BG          .equ $FFFF          ; Pure white cell background
COL_HEADER_BG   .equ $BDF7          ; Silver-gray column/row headers
COL_BAR_BG      .equ $CE79          ; Light steel formula bar
COL_CURSOR_BG   .equ $07FF          ; Bright cyan active cell highlight

; --- Cell Types ---
TYPE_EMPTY      .equ 0
TYPE_NUM        .equ 1
TYPE_FORMULA    .equ 2
TYPE_TEXT       .equ 3

; --- TI-84 Plus C Silver Edition Program Header ---
.org UserMem - 2
    .db $EF, $69

; ==============================================================================
; ENTRY POINT & MAIN EVENT LOOP
; ==============================================================================
Start:
    bcall(_RunIndicOff)
    res     appAutoScroll, (iy + appFlags)

    call    InitAppVar              ; Load or create 3,840B "SHEETDAT"
    xor     a
    ld      (gridCurCol), a
    ld      (gridCurRow), a
    ld      (scrollRow), a

    call    RecalcAll

MainLoop:
    call    UpdateScroll
    call    DrawUI

KeyWait:
    bcall(_GetKey)
    cp      kQuit
    jp      z, ExitApp
    cp      kClear
    jp      z, ExitApp

    cp      kRight
    jp      z, MoveRight
    cp      kLeft
    jp      z, MoveLeft
    cp      kDown
    jp      z, MoveDown
    cp      kUp
    jp      z, MoveUp

    cp      kEnter
    jp      z, EditCell
    cp      kDel
    jp      z, ClearCell

    ; Direct typing shortcut: printable key opens editor seeded with that char
    call    MapKeyToAscii
    or      a
    jp      z, KeyWait
    ld      (editBuf), a
    ld      a, 1
    ld      (editLen), a
    xor     a
    ld      (editBuf+1), a
    jp      EditCellSeeded

ExitApp:
    call    ResetLCDWindow          ; Restore full 320x240 LCD window for TI-OS
    bcall(_ClrLCDFull)
    bcall(_HomeUp)
    ret

; ==============================================================================
; NAVIGATION & VERTICAL SCROLLING
; ==============================================================================
MoveRight:
    ld      a, (gridCurCol)
    cp      NUM_COLS - 1
    jp      nc, KeyWait
    inc     a
    ld      (gridCurCol), a
    jp      MainLoop

MoveLeft:
    ld      a, (gridCurCol)
    or      a
    jp      z, KeyWait
    dec     a
    ld      (gridCurCol), a
    jp      MainLoop

MoveDown:
    ld      a, (gridCurRow)
    cp      NUM_ROWS - 1
    jp      nc, KeyWait
    inc     a
    ld      (gridCurRow), a
    jp      MainLoop

MoveUp:
    ld      a, (gridCurRow)
    or      a
    jp      z, KeyWait
    dec     a
    ld      (gridCurRow), a
    jp      MainLoop

UpdateScroll:
    ld      a, (gridCurRow)
    ld      b, a
    ld      a, (scrollRow)
    cp      b
    jr      c, CheckBottomEdge
    ld      a, b
    ld      (scrollRow), a
    ret
CheckBottomEdge:
    add     a, VIS_ROWS - 1
    cp      b
    ret     nc
    ld      a, b
    sub     VIS_ROWS - 1
    ld      (scrollRow), a
    ret

; ==============================================================================
; CELL ADDRESSING: HL = gridBase + ((B * 20) + C) * 32
; Input: B = col (0..5), C = row (0..19)
; ==============================================================================
GetCellPtr:
    ld      l, b
    ld      h, 0
    add     hl, hl                  ; *2
    add     hl, hl                  ; *4
    ld      d, h
    ld      e, l                    ; DE = col * 4
    add     hl, hl                  ; *8
    add     hl, hl                  ; *16
    add     hl, de                  ; HL = col * 20
    ld      e, c
    ld      d, 0
    add     hl, de                  ; HL = (col * 20) + row
    add     hl, hl                  ; *2
    add     hl, hl                  ; *4
    add     hl, hl                  ; *8
    add     hl, hl                  ; *16
    add     hl, hl                  ; *32
    ld      de, (gridBase)
    add     hl, de
    ret

; ==============================================================================
; CELL EDITING & STORAGE
; ==============================================================================
ClearCell:
    ld      a, (gridCurCol)
    ld      b, a
    ld      a, (gridCurRow)
    ld      c, a
    call    GetCellPtr
    xor     a
    ld      b, CELL_SIZE
ClearLoop:
    ld      (hl), a
    inc     hl
    djnz    ClearLoop
    call    RecalcAll
    jp      MainLoop

EditCell:
    ld      a, (gridCurCol)
    ld      b, a
    ld      a, (gridCurRow)
    ld      c, a
    call    GetCellPtr
    ld      de, 10
    add     hl, de
    ld      de, editBuf
    ld      bc, 21
    ldir
    xor     a
    ld      (de), a

    ld      hl, editBuf
    ld      b, 0
MeasureLoop:
    ld      a, (hl)
    or      a
    jr      z, MeasureDone
    inc     hl
    inc     b
    jr      MeasureLoop
MeasureDone:
    ld      a, b
    ld      (editLen), a

EditCellSeeded:
    call    ReadInputLine
    ld      a, (gridCurCol)
    ld      b, a
    ld      a, (gridCurRow)
    ld      c, a
    call    GetCellPtr
    push    hl

    ld      de, 10
    add     hl, de
    ex      de, hl
    ld      hl, editBuf
    ld      bc, 21
    ldir
    xor     a
    ld      (de), a

    pop     hl
    ld      a, (editBuf)
    or      a
    jr      z, StoreEmpty
    cp      '='
    jr      z, StoreFormula
    cp      $22                     ; ASCII '"' (34)
    jr      z, StoreText
    cp      '-'
    jr      z, StoreNumber
    cp      '.'
    jr      z, StoreNumber
    cp      '0'
    jr      c, StoreText
    cp      '9' + 1
    jr      nc, StoreText

StoreNumber:
    ld      (hl), TYPE_NUM
    push    hl
    ld      hl, editBuf
    ld      (exprPtr), hl
    call    EvalUnary
    pop     hl
    inc     hl
    ex      de, hl
    ld      hl, OP1
    ld      bc, 9
    ldir
    call    RecalcAll
    jp      MainLoop

StoreEmpty:
    ld      (hl), TYPE_EMPTY
    call    RecalcAll
    jp      MainLoop

StoreFormula:
    ld      (hl), TYPE_FORMULA
    call    RecalcAll
    jp      MainLoop

StoreText:
    ld      (hl), TYPE_TEXT
    call    RecalcAll
    jp      MainLoop

; ==============================================================================
; KEYPAD INPUT LINE EDITOR
; ==============================================================================
ReadInputLine:
    call    DrawFormulaBarEdit
InputKeyLoop:
    bcall(_GetKey)
    cp      kEnter
    ret     z
    cp      kClear
    jr      z, ClearEditBuf
    cp      kDel
    jr      z, BackspaceEditBuf

    call    MapKeyToAscii
    or      a
    jr      z, InputKeyLoop

    ld      b, a
    ld      a, (editLen)
    cp      20
    jr      nc, InputKeyLoop

    ld      e, a
    ld      d, 0
    ld      hl, editBuf
    add     hl, de
    ld      (hl), b
    inc     hl
    xor     a
    ld      (hl), a
    ld      a, (editLen)
    inc     a
    ld      (editLen), a
    jr      ReadInputLine

ClearEditBuf:
    xor     a
    ld      (editLen), a
    ld      (editBuf), a
    jr      ReadInputLine

BackspaceEditBuf:
    ld      a, (editLen)
    or      a
    jr      z, InputKeyLoop
    dec     a
    ld      (editLen), a
    ld      e, a
    ld      d, 0
    ld      hl, editBuf
    add     hl, de
    xor     a
    ld      (hl), a
    jr      ReadInputLine

MapKeyToAscii:
    cp      k0
    jr      c, CheckAlphaKeys
    cp      k9 + 1
    jr      nc, CheckAlphaKeys
    sub     k0
    add     a, '0'
    ret

CheckAlphaKeys:
    cp      kCapA
    jr      c, CheckOperators
    cp      kCapZ + 1
    jr      nc, CheckOperators
    sub     kCapA
    add     a, 'A'
    ret

CheckOperators:
    cp      kDecPnt
    jr      z, RetDot
    cp      kChs
    jr      z, RetMinus
    cp      kSub
    jr      z, RetMinus
    cp      kAdd
    jr      z, RetPlus
    cp      kMul
    jr      z, RetMult
    cp      kDiv
    jr      z, RetDiv
    cp      kExpon
    jr      z, RetPow
    cp      kLParen
    jr      z, RetLParen
    cp      kRParen
    jr      z, RetRParen
    cp      kYEqu
    jr      z, RetEqual
    cp      kColon
    jr      z, RetColon
    cp      kQuote
    jr      z, RetQuote
    xor     a
    ret

RetDot:     ld a, '.' \ ret
RetMinus:   ld a, '-' \ ret
RetPlus:    ld a, '+' \ ret
RetMult:    ld a, '*' \ ret
RetDiv:     ld a, '/' \ ret
RetPow:     ld a, '^' \ ret
RetLParen:  ld a, '(' \ ret
RetRParen:  ld a, ')' \ ret
RetEqual:   ld a, '=' \ ret
RetColon:   ld a, ':' \ ret
RetQuote:   ld a, $22 \ ret         ; ASCII '"' (34)

; ==============================================================================
; FULL RECALCULATION SWEEP (2 Passes for Forward Cell References)
; ==============================================================================
RecalcAll:
    ld      a, 2
RecalcPassLoop:
    push    af
    ld      b, 0
RecalcColLoop:
    ld      c, 0
RecalcRowLoop:
    push    bc
    call    GetCellPtr
    ld      a, (hl)
    cp      TYPE_FORMULA
    jr      nz, NextCellRecalc

    push    hl
    ld      de, 11
    add     hl, de
    ld      (exprPtr), hl
    call    EvalExpr
    pop     hl
    inc     hl
    ex      de, hl
    ld      hl, OP1
    ld      bc, 9
    ldir

NextCellRecalc:
    pop     bc
    inc     c
    ld      a, c
    cp      NUM_ROWS
    jr      c, RecalcRowLoop
    inc     b
    ld      a, b
    cp      NUM_COLS
    jr      c, RecalcColLoop
    pop     af
    dec     a
    jr      nz, RecalcPassLoop
    ret

; ==============================================================================
; RECURSIVE DESCENT MATH EXPRESSION EVALUATOR
; ==============================================================================
EvalExpr:
    call    EvalTerm
ExprLoop:
    ld      hl, (exprPtr)
    ld      a, (hl)
    cp      '+'
    jr      z, ExprAdd
    cp      '-'
    jr      z, ExprSub
    ret
ExprAdd:
    inc     hl
    ld      (exprPtr), hl
    bcall(_PushRealO1)
    call    EvalTerm
    bcall(_OP1ToOP2)
    bcall(_PopRealO1)
    bcall(_FPAdd)
    jr      ExprLoop
ExprSub:
    inc     hl
    ld      (exprPtr), hl
    bcall(_PushRealO1)
    call    EvalTerm
    bcall(_OP1ToOP2)
    bcall(_PopRealO1)
    bcall(_FPSub)
    jr      ExprLoop

EvalTerm:
    call    EvalFactor
TermLoop:
    ld      hl, (exprPtr)
    ld      a, (hl)
    cp      '*'
    jr      z, TermMul
    cp      '/'
    jr      z, TermDiv
    ret
TermMul:
    inc     hl
    ld      (exprPtr), hl
    bcall(_PushRealO1)
    call    EvalFactor
    bcall(_OP1ToOP2)
    bcall(_PopRealO1)
    bcall(_FPMult)
    jr      TermLoop
TermDiv:
    inc     hl
    ld      (exprPtr), hl
    bcall(_PushRealO1)
    call    EvalFactor
    bcall(_OP1ToOP2)
    bcall(_PopRealO1)
    bcall(_FPDiv)
    jr      TermLoop

EvalFactor:
    call    EvalUnary
FactorLoop:
    ld      hl, (exprPtr)
    ld      a, (hl)
    cp      '^'
    ret     nz
    inc     hl
    ld      (exprPtr), hl
    bcall(_PushRealO1)
    call    EvalUnary
    bcall(_OP1ToOP2)
    bcall(_PopRealO1)
    bcall(_YToX)
    jr      FactorLoop

EvalUnary:
    ld      hl, (exprPtr)
    ld      a, (hl)
    cp      '-'
    jr      nz, EvalPrimary
    inc     hl
    ld      (exprPtr), hl
    call    EvalUnary
    bcall(_InvOP1S)
    ret

EvalPrimary:
    ld      hl, (exprPtr)
    ld      a, (hl)
    cp      '('
    jr      nz, CheckCellOrFunc
    inc     hl
    ld      (exprPtr), hl
    call    EvalExpr
    ld      hl, (exprPtr)
    ld      a, (hl)
    cp      ')'
    ret     nz
    inc     hl
    ld      (exprPtr), hl
    ret

CheckCellOrFunc:
    cp      'A'
    jp      c, ParseFloatLiteral
    cp      'Z' + 1
    jp      nc, ParseFloatLiteral
    cp      'F' + 1
    jp      nc, EvalFunctionCall
    inc     hl
    ld      a, (hl)
    cp      '0'
    jp      c, EvalFunctionCall
    cp      '9' + 1
    jp      c, LoadCellReference
    jp      EvalFunctionCall

LoadCellReference:
    call    ParseCellRefAtExprPtr
    call    GetCellPtr
    ld      a, (hl)
    or      a
    jr      z, CellIsZero
    cp      TYPE_TEXT
    jr      z, CellIsZero
    inc     hl
    ld      de, OP1
    ld      bc, 9
    ldir
    ret
CellIsZero:
    bcall(_OP1Set0)
    ret

ParseCellRefAtExprPtr:
    ld      hl, (exprPtr)
    ld      a, (hl)
    sub     'A'
    ld      b, a
    inc     hl
    ld      a, (hl)
    sub     '0'
    ld      c, a
    inc     hl
    ld      a, (hl)
    cp      '0'
    jr      c, CellRefEnd
    cp      '9' + 1
    jr      nc, CellRefEnd
    sub     '0'
    ld      d, a
    ld      a, c
    add     a, a
    ld      e, a
    add     a, a
    add     a, a
    add     a, e
    add     a, d
    ld      c, a
    inc     hl
CellRefEnd:
    ld      (exprPtr), hl
    dec     c
    ret

EvalFunctionCall:
    ld      hl, (exprPtr)
    ld      a, (hl)
    cp      'S'
    jp      z, FuncStartsWithS
    cp      'A'
    jp      z, FuncAvg
    cp      'M'
    jp      z, FuncStartsWithM
    cp      'C'
    jp      z, FuncCos
    cp      'T'
    jp      z, FuncTan
    cp      'L'
    jp      z, FuncLn
    bcall(_OP1Set0)
    ret

FuncStartsWithS:
    inc     hl
    ld      a, (hl)
    cp      'U'
    jp      z, FuncSum
    cp      'Q'
    jp      z, FuncSqrt
    ld      de, 3
    add     hl, de
    ld      (exprPtr), hl
    call    EvalSingleArgFunc
    bcall(_Sin)
    ret

FuncSqrt:
    ld      de, 4
    add     hl, de
    ld      (exprPtr), hl
    call    EvalSingleArgFunc
    bcall(_SqRoot)
    ret

FuncCos:
    ld      de, 4
    add     hl, de
    ld      (exprPtr), hl
    call    EvalSingleArgFunc
    bcall(_Cos)
    ret

FuncTan:
    ld      de, 4
    add     hl, de
    ld      (exprPtr), hl
    call    EvalSingleArgFunc
    bcall(_Tan)
    ret

FuncLn:
    ld      de, 3
    add     hl, de
    ld      (exprPtr), hl
    call    EvalSingleArgFunc
    bcall(_LnX)
    ret

EvalSingleArgFunc:
    call    EvalExpr
    ld      hl, (exprPtr)
    ld      a, (hl)
    cp      ')'
    ret     nz
    inc     hl
    ld      (exprPtr), hl
    ret

FuncSum:
    ld      de, 3
    add     hl, de
    ld      (exprPtr), hl
    call    ComputeRangeSumAndCount
    ret

FuncAvg:
    ld      de, 4
    add     hl, de
    ld      (exprPtr), hl
    call    ComputeRangeSumAndCount
    ld      a, (rngCount)
    or      a
    ret     z
    bcall(_PushRealO1)
    ld      a, (rngCount)
    bcall(_SetXXOP1)
    bcall(_OP1ToOP2)
    bcall(_PopRealO1)
    bcall(_FPDiv)
    ret

FuncStartsWithM:
    inc     hl
    ld      a, (hl)
    cp      'I'
    jr      z, FuncMin
    ld      de, 3
    add     hl, de
    ld      (exprPtr), hl
    ld      a, 1
    jr      ComputeRangeMinMax

FuncMin:
    ld      de, 3
    add     hl, de
    ld      (exprPtr), hl
    xor     a

ComputeRangeMinMax:
    push    af
    call    ParseRangeBounds
    bcall(_OP1Set0)
    xor     a
    ld      (rngCount), a

    ld      a, (rngStartCol)
MMColLoop:
    ld      b, a
    ld      a, (rngStartRow)
MMRowLoop:
    ld      c, a
    push    bc
    call    GetCellPtr
    ld      a, (hl)
    or      a
    jr      z, MMSkip
    cp      TYPE_TEXT
    jr      z, MMSkip
    inc     hl
    ld      de, OP2
    ld      bc, 9
    ldir

    ld      a, (rngCount)
    or      a
    jr      nz, MMCompare
    bcall(_OP2ToOP1)
    ld      a, 1
    ld      (rngCount), a
    jr      MMSkip

MMCompare:
    pop     bc
    pop     af
    push    af
    push    bc
    or      a
    jr      nz, DoMaxCheck
    bcall(_CpOP1OP2)
    jr      c, MMSkip
    bcall(_OP2ToOP1)
    jr      MMSkip

DoMaxCheck:
    bcall(_CpOP1OP2)
    jr      nc, MMSkip
    bcall(_OP2ToOP1)

MMSkip:
    pop     bc
    ld      a, (rngEndRow)
    cp      c
    jr      z, MMNextCol
    jr      c, MMNextCol
    ld      a, c
    inc     a
    jp      MMRowLoop
MMNextCol:
    ld      a, (rngEndCol)
    cp      b
    jr      z, MMDone
    jr      c, MMDone
    ld      a, b
    inc     a
    jp      MMColLoop
MMDone:
    pop     af
    ret

; ==============================================================================
; RANGE HELPERS: SUM / COUNT & BOUNDS PARSER
; ==============================================================================
ComputeRangeSumAndCount:
    call    ParseRangeBounds
    bcall(_OP1Set0)
    xor     a
    ld      (rngCount), a

    ld      a, (rngStartCol)
SumColLoop:
    ld      b, a
    ld      a, (rngStartRow)
SumRowLoop:
    ld      c, a
    push    bc
    call    GetCellPtr
    ld      a, (hl)
    or      a
    jr      z, SumSkip
    cp      TYPE_TEXT
    jr      z, SumSkip
    inc     hl
    ld      de, OP2
    ld      bc, 9
    ldir
    bcall(_FPAdd)
    ld      a, (rngCount)
    inc     a
    ld      (rngCount), a
SumSkip:
    pop     bc
    ld      a, (rngEndRow)
    cp      c
    jr      z, SumNextCol
    jr      c, SumNextCol
    ld      a, c
    inc     a
    jp      SumRowLoop
SumNextCol:
    ld      a, (rngEndCol)
    cp      b
    jr      z, SumDone
    jr      c, SumDone
    ld      a, b
    inc     a
    jp      SumColLoop
SumDone:
    ret

ParseRangeBounds:
    call    ParseCellRefAtExprPtr
    ld      a, b
    ld      (rngStartCol), a
    ld      a, c
    ld      (rngStartRow), a

    ld      hl, (exprPtr)
    ld      a, (hl)
    cp      ':'
    jr      nz, ParseRangeEnd
    inc     hl
    ld      (exprPtr), hl

ParseRangeEnd:
    call    ParseCellRefAtExprPtr
    ld      a, b
    ld      (rngEndCol), a
    ld      a, c
    ld      (rngEndRow), a

    ld      hl, (exprPtr)
    ld      a, (hl)
    cp      ')'
    ret     nz
    inc     hl
    ld      (exprPtr), hl
    ret

; ==============================================================================
; ASCII DECIMAL FLOAT PARSER -> OP1
; ==============================================================================
ParseFloatLiteral:
    bcall(_OP1Set0)

ParseIntLoop:
    ld      hl, (exprPtr)
    ld      a, (hl)
    cp      '0'
    jr      c, ParseCheckDot
    cp      '9' + 1
    jr      nc, ParseCheckDot
    sub     '0'
    inc     hl
    ld      (exprPtr), hl
    push    af
    ld      a, 10
    bcall(_SetXXOP2)
    bcall(_FPMult)
    pop     af
    bcall(_SetXXOP2)
    bcall(_FPAdd)
    jr      ParseIntLoop

ParseCheckDot:
    cp      '.'
    ret     nz
    inc     hl
    ld      (exprPtr), hl
    ld      b, 0                    ; B = fractional digit count

ParseFracLoop:
    ld      hl, (exprPtr)
    ld      a, (hl)
    cp      '0'
    jr      c, ParseScaleFrac
    cp      '9' + 1
    jr      nc, ParseScaleFrac
    sub     '0'
    inc     hl
    ld      (exprPtr), hl
    inc     b
    push    bc
    push    af
    ld      a, 10
    bcall(_SetXXOP2)
    bcall(_FPMult)
    pop     af
    bcall(_SetXXOP2)
    bcall(_FPAdd)
    pop     bc
    jr      ParseFracLoop

ParseScaleFrac:
    ld      a, b
    or      a
    ret     z
ParseDivLoop:
    push    bc
    ld      a, 10
    bcall(_SetXXOP2)
    bcall(_FPDiv)
    pop     bc
    djnz    ParseDivLoop
    ret

; ==============================================================================
; APPVAR PERSISTENCE ("SHEETDAT", 3,840 BYTES)
; ==============================================================================
AppVarName:
    .db AppVarObj, "SHEETDAT", 0

InitAppVar:
    ld      hl, AppVarName
    bcall(_Mov9ToOP1)
    bcall(_ChkFindSym)
    jr      c, CreateNewAppVar


AppVarInRAM:
    inc     de                      ; Skip 2-byte AppVar size header
    inc     de
    ld      (gridBase), de
    ret

CreateNewAppVar:
    ld      hl, GRID_BYTES
    bcall(_CreateAppVar)
    inc     de
    inc     de
    ld      (gridBase), de
    ld      h, d
    ld      l, e
    ld      (hl), 0
    inc     de
    ld      bc, GRID_BYTES - 1
    ldir
    ret

; ==============================================================================
; TI-84 PLUS C SE COLOR LCD RENDERING (ILI9335, 320x240 RGB565)
; ==============================================================================
; Write 16-bit value HL to ILI9335 register A (2-byte command on CSE)
WriteLCDReg:
    push    af
    xor     a
    out     ($10), a
    pop     af
    out     ($10), a
    ld      a, h
    out     ($11), a
    ld      a, l
    out     ($11), a
    ret

ResetLCDWindow:
    ld      a, $50
    ld      hl, 0
    call    WriteLCDReg
    ld      a, $51
    ld      hl, 239
    call    WriteLCDReg
    ld      a, $52
    ld      hl, 0
    call    WriteLCDReg
    ld      a, $53
    ld      hl, 319
    call    WriteLCDReg
    ld      a, $20
    ld      hl, 0
    call    WriteLCDReg
    ld      a, $21
    ld      hl, 0
    call    WriteLCDReg
    ret

; Fill rectangle using (drawX), (drawY), (drawW), (drawH), (drawColor)
FillRect:
    ld      a, (drawY)
    ld      l, a
    ld      h, 0
    ld      a, $50                  ; Y start
    call    WriteLCDReg
    ld      a, $20                  ; Y cursor
    call    WriteLCDReg

    ld      a, (drawY)
    ld      b, a
    ld      a, (drawH)
    add     a, b
    dec     a
    ld      l, a
    ld      h, 0
    ld      a, $51                  ; Y end
    call    WriteLCDReg

    ld      hl, (drawX)
    ld      a, $52                  ; X start
    call    WriteLCDReg
    ld      a, $21                  ; X cursor
    call    WriteLCDReg

    ld      de, (drawW)
    add     hl, de
    dec     hl
    ld      a, $53                  ; X end
    call    WriteLCDReg

    xor     a
    out     ($10), a
    ld      a, $22                  ; GRAM write
    out     ($10), a

    ld      de, (drawColor)
    ld      a, (drawH)
    ld      c, a
FillRowLoop:
    ld      hl, (drawW)
FillColLoop:
    ld      a, d
    out     ($11), a
    ld      a, e
    out     ($11), a
    dec     hl
    ld      a, h
    or      l
    jr      nz, FillColLoop
    dec     c
    jr      nz, FillRowLoop

    jp      ResetLCDWindow

; Format active cell coordinate ("A1:") into fmtBuf
FormatCurCoord:
    ld      hl, fmtBuf
    ld      a, (gridCurCol)
    add     a, 'A'
    ld      (hl), a
    inc     hl
    ld      a, (gridCurRow)
    inc     a
    call    WriteDecByte
    ld      (hl), ':'
    inc     hl
    ld      (hl), ' '
    inc     hl
    ld      (hl), 0
    ret

; Write 1..20 in A as ASCII decimal at (HL), advancing HL
WriteDecByte:
    cp      10
    jr      c, WriteOnesDigit
    ld      b, '0'
TensLoop:
    sub     10
    inc     b
    cp      10
    jr      nc, TensLoop
    ld      (hl), b
    inc     hl
WriteOnesDigit:
    add     a, '0'
    ld      (hl), a
    inc     hl
    ret

DrawFormulaBarEdit:
    ld      hl, 0
    ld      (drawX), hl
    xor     a
    ld      (drawY), a
    ld      hl, 320
    ld      (drawW), hl
    ld      a, HDR_TOP_Y
    ld      (drawH), a
    ld      hl, COL_BAR_BG
    ld      (drawColor), hl
    call    FillRect

    call    FormatCurCoord
    ld      hl, 4
    ld      (penCol), hl
    ld      a, 6
    ld      (penRow), a
    ld      hl, fmtBuf
    bcall(_VPutS)
    ld      hl, editBuf
    bcall(_VPutS)
    ld      a, '_'
    bcall(_VPutMap)
    ret

DrawUI:
    ; 1. Formula bar with active cell's raw string
    ld      hl, 0
    ld      (drawX), hl
    xor     a
    ld      (drawY), a
    ld      hl, 320
    ld      (drawW), hl
    ld      a, HDR_TOP_Y
    ld      (drawH), a
    ld      hl, COL_BAR_BG
    ld      (drawColor), hl
    call    FillRect

    call    FormatCurCoord
    ld      hl, 4
    ld      (penCol), hl
    ld      a, 6
    ld      (penRow), a
    ld      hl, fmtBuf
    bcall(_VPutS)

    ld      a, (gridCurCol)
    ld      b, a
    ld      a, (gridCurRow)
    ld      c, a
    call    GetCellPtr
    ld      de, 10
    add     hl, de
    bcall(_VPutS)

    ; 2. Column headers (A..F)
    ld      hl, 0
    ld      (drawX), hl
    ld      a, HDR_TOP_Y
    ld      (drawY), a
    ld      hl, 320
    ld      (drawW), hl
    ld      a, ROW_HEIGHT
    ld      (drawH), a
    ld      hl, COL_HEADER_BG
    ld      (drawColor), hl
    call    FillRect

    ld      b, 0
    ld      hl, GUTTER_W + 20
DrawHdrLoop:
    push    bc
    push    hl
    ld      (penCol), hl
    ld      a, HDR_TOP_Y + 4
    ld      (penRow), a
    ld      a, b
    add     a, 'A'
    bcall(_VPutMap)
    pop     hl
    ld      de, COL_WIDTH
    add     hl, de
    pop     bc
    inc     b
    ld      a, b
    cp      VIS_COLS
    jr      c, DrawHdrLoop

    ; 3. Visible rows (gutter + 6 cells per row)
    xor     a
    ld      (uiVisRow), a
DrawRowLoop:
    ld      a, (uiVisRow)
    add     a, a
    add     a, a
    add     a, a
    add     a, a                    ; visRow * 16
    add     a, GRID_TOP_Y
    ld      (drawY), a

    ; Row gutter
    ld      hl, 0
    ld      (drawX), hl
    ld      hl, GUTTER_W
    ld      (drawW), hl
    ld      a, ROW_HEIGHT
    ld      (drawH), a
    ld      hl, COL_HEADER_BG
    ld      (drawColor), hl
    call    FillRect

    ld      hl, fmtBuf
    ld      a, (scrollRow)
    ld      b, a
    ld      a, (uiVisRow)
    add     a, b
    inc     a
    call    WriteDecByte
    ld      (hl), 0

    ld      hl, 4
    ld      (penCol), hl
    ld      a, (drawY)
    add     a, 4
    ld      (penRow), a
    ld      hl, fmtBuf
    bcall(_VPutS)

    ; Cells across columns A..F
    xor     a
    ld      (uiCol), a
    ld      hl, GUTTER_W
    ld      (drawX), hl

DrawCellLoop:
    ld      hl, COL_WIDTH
    ld      (drawW), hl
    ld      a, ROW_HEIGHT
    ld      (drawH), a

    ; Highlight active cell
    ld      hl, COL_BG
    ld      a, (uiCol)
    ld      b, a
    ld      a, (gridCurCol)
    cp      b
    jr      nz, UseCellBg
    ld      a, (scrollRow)
    ld      b, a
    ld      a, (uiVisRow)
    add     a, b
    ld      b, a
    ld      a, (gridCurRow)
    cp      b
    jr      nz, UseCellBg
    ld      hl, COL_CURSOR_BG
UseCellBg:
    ld      (drawColor), hl
    call    FillRect

    ; Fetch cell and draw value
    ld      a, (uiCol)
    ld      b, a
    ld      a, (scrollRow)
    ld      c, a
    ld      a, (uiVisRow)
    add     a, c
    ld      c, a
    call    GetCellPtr

    ld      a, (hl)
    or      a
    jr      z, NextDrawCell

    push    hl
    ld      hl, (drawX)
    inc     hl
    inc     hl
    ld      (penCol), hl
    ld      a, (drawY)
    add     a, 4
    ld      (penRow), a
    pop     hl

    ld      a, (hl)
    cp      TYPE_TEXT
    jr      z, DrawTextCell

    ; Numeric or formula result: format 9B float via _FormReal
    inc     hl
    ld      de, OP1
    ld      bc, 9
    ldir
    ld      a, 7                    ; Max 7 chars to fit 49px column
    bcall(_FormReal)
    ld      hl, OP3
    bcall(_VPutS)
    jr      NextDrawCell

DrawTextCell:
    ld      de, 10
    add     hl, de
    ld      de, fmtBuf
    ld      bc, 7                   ; Truncate text to 7 chars for cell width
    ldir
    xor     a
    ld      (de), a
    ld      hl, fmtBuf
    bcall(_VPutS)

NextDrawCell:
    ld      hl, (drawX)
    ld      de, COL_WIDTH
    add     hl, de
    ld      (drawX), hl

    ld      a, (uiCol)
    inc     a
    ld      (uiCol), a
    cp      VIS_COLS
    jp      c, DrawCellLoop

    ld      a, (uiVisRow)
    inc     a
    ld      (uiVisRow), a
    cp      VIS_ROWS
    jp      c, DrawRowLoop
    ret

; ==============================================================================
; PROGRAM-LOCAL RAM WORKSPACE (Safe on TI-84 Plus C SE)
; ==============================================================================
gridCurCol:         .db 0
gridCurRow:         .db 0
scrollRow:      .db 0
editLen:        .db 0
gridBase:       .dw 0
exprPtr:        .dw 0
rngStartCol:    .db 0
rngStartRow:    .db 0
rngEndCol:      .db 0
rngEndRow:      .db 0
rngCount:       .db 0
editBuf:        .fill 24, 0
fmtBuf:         .fill 24, 0
drawX:          .dw 0
drawY:          .db 0
drawW:          .dw 0
drawH:          .db 0
drawColor:      .dw 0
uiVisRow:       .db 0
uiCol:          .db 0
