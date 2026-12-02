# TI-84 Plus C Silver Edition — 6-Column Spreadsheet (`sheet6`)

A lightweight Z80 assembly spreadsheet engine for the TI-84 Plus C Silver Edition (320×240 color LCD).

* **Grid Size:** 6 columns (`A`–`F`) × 20 rows (`1`–`20`)
* **Storage:** Automatically saves to a 3,840-byte RAM AppVar named `SHEETDAT` *(keep `SHEETDAT` unarchived in RAM)*
* **Recalculation:** 2-pass formula evaluator supporting forward cell references
* **Requires:** TI Connect CE, [spasm-ng](https://github.com/alberthdev/spasm-ng), `ti84pcse.inc`

## Keybindings

### Grid Navigation Mode

| Calculator Key | Key Code | Action |
| ----- | ----- | ----- |
| **Arrow keys** | `kUp`, `kDown`, `kLeft`, `kRight` | Move active cell across columns `A`–`F` and rows `1`–`20` |
| **ENTER** | `kEnter` | Edit the active cell (loads existing contents) |
| **DEL** | `kDel` | Clear the active cell and recalculate |
| **Any printable key** | *(see below)* | Open editor immediately seeded with that character |
| **CLEAR** or **2nd + MODE** | `kClear`, `kQuit` | Restore LCD window and exit to TI-OS |

### Cell Edit Mode

| Calculator Key | Key Code | Action |
| ----- | ----- | ----- |
| **ENTER** | `kEnter` | Save cell, run 2-pass recalculation, return to grid |
| **DEL** | `kDel` | Backspace one character |
| **CLEAR** | `kClear` | Clear the entire input buffer |
| **Printable keys** | *(see below)* | Append character (20-character max) |

### Printable Character Mappings

| Calculator Key | Key Code | Output |
| ----- | ----- | ----- |
| **0** – **9** | `k0` – `k9` | `0` – `9` |
| **ALPHA + A–Z** | `kCapA` – `kCapZ` | `A` – `Z` |
| **Y=** | `kYEqu` | `=` (starts a formula) |
| **ALPHA + .** | `kColon` | `:` (range separator, e.g., `=SUM(A1:A5)`) |
| **ALPHA + +** | `kQuote` | `"` (forces text entry) |
| **.** | `kDecPnt` | `.` |
| **(-)** or **−** | `kChs`, `kSub` | `-` |
| **+**, **×**, **÷**, **^** | `kAdd`, `kMul`, `kDiv`, `kExpon` | `+`, `*`, `/`, `^` |
| **(** , **)** | `kLParen`, `kRParen` | `(`, `)` |

## Cell Types & Formulas

* **Numbers:** Start with `0`–`9`, `.`, or `-` (e.g., `42`, `-3.14`).
* **Text:** Start with `"` or any non-numeric character other than `=` (displayed truncated to 7 characters in the grid).
* **Formulas:** Start with `=` (press **Y=**).
  * **Operators:** `+`, `-`, `*`, `/`, `^`, unary `-`, and parentheses `(...)`
  * **Cell References:** `A1` through `F20`
  * **Range Functions:** `=SUM(A1:A5)`, `=AVG(A1:A5)`, `=MIN(A1:A5)`, `=MAX(A1:A5)`
  * **Math Functions:** `=SIN(x)`, `=COS(x)`, `=TAN(x)`, `=SQRT(x)`, `=LN(x)`

## Building from Source

### Prerequisites & Modified Include Library

Building this project requires `spasm` and a **modified** copy of `ti84pcse.inc` in the project directory.

1. Download the original `ti84pcse.inc` from Brandon Wilson's [Linky repository](https://github.com/brandonlw/Linky/blob/master/ti84pcse.inc).
2. `spasm` rejects bare `equ` directives without a leading dot (`.equ`). Modify lines **2674–2677** in `ti84pcse.inc` (and any other bare `equ` lines) from:

```asm
; Original (lines 2674–2677):
E_LinkIOChkSum		equ 34
E_LinkIOTimeOut		equ 35
E_LinkIOBusy		equ 36
E_LinkIOVer		equ 37
```

to:

```asm
; Modified for spasm:
E_LinkIOChkSum		.equ 34
E_LinkIOTimeOut		.equ 35
E_LinkIOBusy		.equ 36
E_LinkIOVer		.equ 37
```

You can also apply this fix automatically across the entire include file with `sed`:

```bash
sed -i -E 's/^[[:space:]]*([A-Za-z_][A-Za-z0-9_]*[[:space:]]+)equ([[:space:]]+)/\1.equ\2/i' ti84pcse.inc
```

### Assemble

Once `ti84pcse.inc` is patched, assemble with:

```bash
spasm -T sheet6.asm sheet6.8xp
```
