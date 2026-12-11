import MojoProof.LLVM.Syntax

/-!
# LLVM IR lexer

Splits textual LLVM IR (as bytes) into tokens, following the lexical rules of LLVM's `LLLexer`:
local `%name`, global `@name`, metadata `!name`, `!n`, `!"s"`, attribute-group references `#n`,
integers (decimal, and the hexadecimal `u0x…` and `s0x…`, `lexHexInt`), decimal floats (with an
optional sign, `+1.0` and `-1.0`) and hexadecimal (`0x`, `0xH`, `0xR`, `0xK`, `0xL`, `0xM`) float
literals, the
special and bit-pattern float literals `+inf`, `-inf`, `+qnan`, `-qnan` and `f0x…` (`lexSpecial`,
`lexBits`), strings with `\XX` and `\\` escapes (any other `\` kept as itself, as LLVM's lexer
keeps it), keywords and punctuation. Comments are dropped: LangRef
("Identifiers", its lexical example): "Comments are delimited with a ';' and go until the end of
line. Alternatively, comments can start with /* and terminate with */." So `;` to the first LF or
CR byte, as LLVM 15.0.7's `LLLexer::SkipLineComment` ends one at `'\n'` or `'\r'` (so the text
after a lone CR is read, as both `llvm-as` read it), and `/*` to the next `*/` (anywhere between
tokens, such as `/* (inf) */` among a call's arguments; an unterminated one is refused). A line
is counted at each LF byte of the text: between tokens, inside a `/* */` comment and inside a
quoted string or name (`@"a` LF `b"`, `!"a` LF `b"`, whose LF the string keeps), so a CR LF counts
one line and a lone CR none, inside a string too (a CR there is the string's byte), as both
`llvm-as` number the lines of a diagnostic; a token is at the line it starts on. A CR outside a
string or comment is a blank between tokens. Labels follow `LLLexer`'s label tokens (LangRef,
"Identifiers", the named values `[%@][-a-zA-Z$._][-a-zA-Z$._0-9]*`, and "Functions": a basic block
may have a label): a run of name characters `[-a-zA-Z$._0-9]` written right before a colon is a
label, numbered when it is all digits (`21:` is the integer `21` followed by the punctuation `:`)
and else named (`-0:`, `1a:`, `a-b:` and `entry:` are the bare word of the run followed by `:`),
and a string right before a colon is a named label (`"1_2":` is the string `1_2` followed by `:`);
the parser recognizes each. A colon not written right after a name character or a string's closing
quote is refused: LLVM's lexer has no colon token, and reads one only as the end of a label (or of
a metadata field's name, `line:`), so `0 :` and `-0 :` are no labels. A name
token keeps the name as a string, which is all digits exactly for LLVM's numbered values (`%0`,
`@1`): a quoted name that is all digits (`%"0"`, a named value), empty or with a NUL is refused
(`quotedBad`). A numbered value is an
unsigned number, not a spelling (LangRef, "Identifiers": "Unnamed values are represented as an
unsigned numeric value with their prefix"), so `%00` and `%0` are one value: the token keeps the
decimal of the number (`numName`, which the parser's labels `00:` read too). A number of 2^32
or more is refused (`idFits`, the one bound of every numbered ID: `%n`, `@n`, a label `n:`, `#n`
and `!n`), where LLVM reads another number: `llvm-as` 15.0.7 and 24.0.0git read such a `%n`,
`@n`, `n:` or `#n` as the number modulo 2^32 (`%4294967296` as `%0`, `@4294967296` as `@0`, a
label `4294967296:` as `0:` and `#4294967296` as `#0`), and refuse such a `!n` ("expected 32-bit
integer (too large)"). A `%4294967295`, an `@4294967295` and a label `4294967295:` are refused
too (`sigName`): `llvm-as` reads 2^32 - 1 there as no number. A minus sign and digits after a sigil
(`%-0`) is the named value of that name, as LLVM reads it (one value with `%"-0"`), and before a
label's colon (`-0:`) the block of that name: neither is ever read as the unsigned numbered value
or block of its digits.

This module is executable code with no theorems; its correctness is trusted (docs/TRUST.md, T4)
and tested by the corpus round trip and the token comparison (`printDiff`).
-/

namespace MojoProof.LLVM

/-- Tokens. Names are kept without their sigil, and string bodies with their escapes decoded. -/
inductive Tok
  /-- A local name `%s`. -/
  | loc (s : String)
  /-- A global name `@s`. -/
  | glob (s : String)
  /-- A metadata name `!s`. -/
  | mdName (s : String)
  /-- A metadata node number `!n`. -/
  | mdId (n : Nat)
  /-- A metadata string `!"s"`. -/
  | mdStr (s : String)
  /-- An attribute group reference `#n`. -/
  | attrRef (n : Nat)
  /-- An integer literal. -/
  | int (v : Int)
  /-- A floating-point literal. -/
  | float (lit : FloatLit)
  /-- A string literal `"s"`. -/
  | str (s : String)
  /-- A keyword or a bare word: letters, digits, `_`, `.` and `$`, such as `define` or `i32`; or
  a named label's name before its colon, which may hold `-` too (`-0`, `a-b`). -/
  | kw (s : String)
  /-- One of the punctuation characters `= , ( ) [ ] { } < > * : !`. -/
  | punct (c : Char)
  /-- The end of the file. -/
  | eof
  deriving Repr, Inhabited, BEq

/-- A token with the line it starts on (1-based). -/
structure Token where
  /-- The token at its line. -/
  mk ::
  /-- The token. -/
  tok : Tok
  /-- The line it starts on, from 1. -/
  line : Nat
  deriving Repr, Inhabited

namespace Lexer

/-- An ASCII digit `0`-`9`. -/
def isDigit (b : UInt8) : Bool := b ≥ 48 && b ≤ 57
private def isHex (b : UInt8) : Bool := isDigit b || (b ≥ 65 && b ≤ 70) || (b ≥ 97 && b ≤ 102)
/-- An ASCII letter `A`-`Z` or `a`-`z`. -/
def isAlpha (b : UInt8) : Bool := (b ≥ 65 && b ≤ 90) || (b ≥ 97 && b ≤ 122)
/-- Characters of a keyword: letters, digits, `_`, `.`, `$`. -/
def isKwChar (b : UInt8) : Bool := isAlpha b || isDigit b || b == 95 || b == 46 || b == 36
/-- Characters of an unquoted `%`/`@`/`!` name: those of a keyword and `-`. -/
def isNameChar (b : UInt8) : Bool := isKwChar b || b == 45

private def hexVal (b : UInt8) : Nat :=
  if isDigit b then (b - 48).toNat else if b ≥ 97 then (b - 87).toNat else (b - 55).toNat

private def slice (s : ByteArray) (i j : Nat) : Except String String :=
  match String.fromUTF8? (s.extract i j) with
  | some t => .ok t
  | none => .error "invalid UTF-8"

/-- Scan backward from index `i` (exclusive) while `p` holds; returns the start index. -/
private def scanBack (s : ByteArray) (p : UInt8 → Bool) : Nat → Nat
  | 0 => 0
  | k + 1 => if p s[k]! then scanBack s p k else k + 1

/-- Scan while `p` holds; returns the end index. -/
private partial def scan (s : ByteArray) (p : UInt8 → Bool) (i : Nat) : Nat :=
  if h : i < s.size then (if p s[i] then scan s p (i + 1) else i) else i

/-- Decode the body of a string literal starting after the opening quote, as LLVM's lexer does
(`UnEscapeLexed`, in its order): `\\` is `\`, then `\XX`, two hex digits, is the byte `XX`, and any
other `\` is kept as the byte `\` (so `"s\zz"` is the string `s\zz`). Returns the string, the
index after the closing quote and the number `n` plus the number of LF bytes written in the body
(a raw line break inside the quotes, kept in the string; a CR counts none). An error carries its
message and the number `n` plus the LF bytes read before the failing byte (the closing quote of a
body that is not UTF-8, or the end of the file for an unterminated string), so that the lexer
reports the failing byte's line, as LLVM's lexer does. -/
private partial def lexString (s : ByteArray) (i : Nat) (acc : ByteArray) (n : Nat := 0) :
    Except (String × Nat) (String × Nat × Nat) :=
  if h : i < s.size then
    let b := s[i]
    if b == 34 then
      match String.fromUTF8? acc with
      | some t => .ok (t, i + 1, n)
      | none => .error ("string literal is not valid UTF-8", n)
    else if b == 92 then
      if i + 1 < s.size && s[i+1]! == 92 then lexString s (i + 2) (acc.push 92) n
      else if i + 2 < s.size && isHex s[i+1]! && isHex s[i+2]! then
        lexString s (i + 3) (acc.push (hexVal s[i+1]! * 16 + hexVal s[i+2]!).toUInt8) n
      else lexString s (i + 1) (acc.push 92) n
    else lexString s (i + 1) (acc.push b) (if b == 10 then n + 1 else n)
  else .error ("unterminated string literal", n)

private def natOf (s : ByteArray) (i j : Nat) : Nat :=
  (List.range (j - i)).foldl (fun n k => n * 10 + (s[i + k]! - 48).toNat) 0

private def hexOf (s : ByteArray) (i j : Nat) : Nat :=
  (List.range (j - i)).foldl (fun n k => n * 16 + hexVal s[i + k]!) 0

/-- Whether `n` is below 2^32, the bound of every numbered ID: a value, global, block, attribute
group or metadata node (`%n`, `@n`, `n:`, `#n`, `!n`). `llvm-as` 15.0.7 and 24.0.0git read a larger
`%n`, `@n`, `n:` or `#n` as the number modulo 2^32 (they accept `#4294967296` as `#0`), and refuse
a larger `!n` ("expected 32-bit integer (too large)"). This library refuses each, where LLVM would
read another number: in the lexer (`numId`, `numName`, the `!n` token), at the parser's next
unnamed number, and in the module check (`Module.idsBad`; a name of digits, `Module.globNumsBad`
and `Module.namesBad`). -/
def idFits (n : Nat) : Bool := n < 2 ^ 32

/-- The number `n` of a numbered value, global, block or attribute group, refused when it does not
fit 32 bits (`idFits`) with the words `llvm-as` 24.0.0git prints at a label `4294967296:` after an
unnamed entry block ("invalid value number (too large)"; 15.0.7 prints "label expected to be
numbered '1'" there). -/
def numId (n : Nat) : Except String Nat :=
  if idFits n then .ok n else .error s!"invalid value number {n} (too large)"

/-- The name of the numbered value, global or block `n`: the decimal of `n`, the one spelling of
each number (`%00` and `%0` are one value; LangRef, "Identifiers": "Unnamed values are
represented as an unsigned numeric value with their prefix"), which the printer prints back. A
number of 2^32 or more is refused (`numId`). -/
def numName (n : Nat) : Except String String := toString <$> numId n

/-- The name of the numbered value, block, global or function `n` after the sigil `c` (`%n`, a
label `n:` as `%n`, `@n`): `numName n`, refused also at 2^32 - 1, which `llvm-as` 15.0.7 and
24.0.0git read as no number: both refuse a use of `%4294967295` ("use of undefined value
'%4294967295'") and read a block's `4294967295:` and an instruction's `%4294967295 = ...` as the
next unnamed one; 24.0.0git reads a defined `@4294967295` as the next unnamed global or function
and refuses a use of it, and 15.0.7 refuses it (globals and functions are numbered in order). -/
def sigName (c : Char) (n : Nat) : Except String String :=
  if n = 2 ^ 32 - 1 then .error s!"unsupported: '{c}{n}', which llvm-as reads as no number"
  else numName n

/-- Why `n` is no name this library reads, after a sigil or as a label, quoted or not, or `none`:
an empty name, or one that holds a NUL character. `llvm-as` 15.0.7 and 24.0.0git refuse a NUL in
a name (24.0.0git: "NUL character is not allowed in names") and read an empty quoted name (`%""`,
`@""`, a label `"":`) as the next unnamed value, global or block, where this library refuses it
(the printer writes every name as it is, so an empty one as `%""`). The lexer (`quotedBad`, in
`lexName`), the parser's quoted label (`Parser.label?`) and the importer's check of each name a
module built otherwise has (`Module.namesBad`) refuse a name by it. -/
def nameBad (n : String) : Option String :=
  if n.isEmpty || n.contains '\x00' then some "empty name or NUL in a name" else none

/-- Why `n`, the string of a quoted name (`%"…"`, `@"…"`, a label `"…":`), is not one this
library reads, or `none`: `nameBad n` (empty, or with a NUL), or a name of decimal digits only:
`%"0"` is a named value to LLVM, not the unnamed `%0` (LangRef, "Identifiers"), and a token keeps
a name as its string, so the two would be one name here. The lexer (`lexName`) and the parser's
quoted label (`Parser.label?`) refuse a quoted name by it. -/
def quotedBad (n : String) : Option String :=
  nameBad n <|>
    if n.all Char.isDigit then some s!"quoted numeric name \"{n}\" (LLVM tells it from {n})"
    else none

/-- A name after a sigil, as `LLLexer` reads it: quoted (any string), a number `[0-9]+` (an
unnamed value or global, kept as `num` of its value: `sigName` after `%` and `@`),
or a run of name characters not
starting with a digit. Tokens keep the name as a string, so a quoted name that `quotedBad`
refuses (empty, with a NUL, or all digits) is refused: `%"0"` is a named value, not the unnamed
`%0` (LangRef, "Identifiers"). An unquoted name that is a minus sign and digits (`%-0`) is the
named value of that name, as LLVM reads it, never the numbered value of its digits. Returns the
name, the index after it and the number of LF bytes in it (`lexString`'s, 0 when unquoted). An
error carries the number of LF bytes before the failing byte (`lexString`'s; 0 for a name that
`quotedBad` or `num` refuses, which is reported at its sigil's line). -/
private def lexName (num : Nat → Except String String) (s : ByteArray) (i : Nat) :
    Except (String × Nat) (String × Nat × Nat) :=
  if i < s.size && s[i]! == 34 then do
    let (n, j, k) ← lexString s (i + 1) .empty
    if let some e := quotedBad n then throw (e, 0)
    return (n, j, k)
  else if i < s.size && isDigit s[i]! then do
    let j := scan s isDigit i
    return (← (num (natOf s i j)).mapError (·, 0), j, 0)
  else
    let j := scan s isNameChar i
    if j == i then .error ("empty name after sigil", 0) else do
      return (← (slice s i j).mapError (·, 0), j, 0)

/-- The end of a named label at `i`, as `LLLexer` reads one: a run of name characters
(`isNameChar`, `[-a-zA-Z$._0-9]`) from `i` that is followed right away by a colon and is not all
digits (an all-digit run is a numbered label, the integer and the colon); `none` otherwise. -/
private def labelEnd (s : ByteArray) (i : Nat) : Option Nat :=
  let j := scan s isNameChar i
  if i < j && j < s.size && s[j]! == 58 && !(List.range (j - i)).all (fun k => isDigit s[i + k]!)
  then some j else none

/-- A special float literal at `i` (a `+` or `-`, then a word), as LangRef ("Simple Constants")
lists them: "`+inf`, `-inf`: Positive or negative infinity. The sign is required." and
"`+qnan`, `-qnan`: Positive or negative preferred quiet NaN, i.e., the quiet bit is set, and all
other payload bits are 0. The sign is required." Each is lexed to its own token,
`FloatLit.special` with its sign and kind, so the parser decides its meaning at the literal's type
(`FloatLit.fits` admits it at every float type, where a plain `0x` literal is admitted only at
`float` and `double`) and the printer writes the spelling back. The forms with a payload,
"`+nan(0x1)`: qNaN value with a particular payload" and "`+snan(0x1)`: sNaN value with a
particular payload", whose payload depends on the
type, are refused, as is any other word after the sign. -/
private def lexSpecial (s : ByteArray) (i : Nat) : Except String (Tok × Nat) := do
  let neg := s[i]! == 45
  let j := scan s isAlpha (i + 1)
  match ← slice s (i + 1) j with
  | "inf" => return (.float (.special neg false), j)
  | "qnan" => return (.float (.special neg true), j)
  | "nan" | "snan" => throw "a NaN literal with a payload (its bits depend on the type)"
  | w => throw s!"unexpected '{Char.ofNat s[i]!.toNat}{w}'"

/-- A bit-pattern float literal `f0x<digits>` from `i` to `j` (the word's end), as LangRef
("Simple Constants") defines it: "`f0x3c00`: Value of the floating-point number if bitcast to an
integer. The number must have exactly as many hexadecimal digits as is necessary for the size of
the floating-point number." The type is not known when lexing, so the token keeps the number of
digits with the bits (`FloatLit.bits`), and the parser refuses a count other than the size of the
type the literal is used at (`Parser.litFits`): 4 digits for `half` and `bfloat`, 8 for `float`, 16
for `double`. The lexer calls it on a word of at least one digit; `f0x` alone is a keyword. -/
private def lexBits (s : ByteArray) (i j : Nat) : Tok × Nat :=
  (.float (.bits (j - (i + 3)) (hexOf s (i + 3) j)), j)

/-- The integer token of the hexadecimal integer `u0x<digits>` (`signed` false) or `s0x<digits>`
(`signed` true) whose digits give `n`, as LLVM's lexer reads it (LangRef, "Simple Constants":
"`u0x…` and `s0x…`: Unsigned and signed hexadecimal integers"): the number at the width of its
active bits (the bits up to its highest set bit), unsigned for `u0x`, and for `s0x` signed, so
`s0x1`, `s0xF` and `s0x7F` are `-1`, `s0x80` is `-128` and `s0x0` is `0`; the parser then reads the
integer at the operand's type as it reads a decimal one. -/
private def lexHexInt (signed : Bool) (n : Nat) : Tok :=
  .int (if signed && n != 0 then (n : Int) - 2 ^ (Nat.log2 n + 1) else n)

/-- The end of the comment `/* … */` whose `/*` is at `i`, just after its `*/`, and the number of
line breaks in it; `none` when no `*/` follows. -/
private partial def commentEnd (s : ByteArray) (i : Nat) (lines : Nat := 0) : Option (Nat × Nat) :=
  if i + 1 < s.size then
    if s[i]! == 42 && s[i+1]! == 47 then some (i + 2, lines)
    else commentEnd s (i + 1) (if s[i]! == 10 then lines + 1 else lines)
  else none

/-- Lex a number starting at `i` (an optional `-` then digits, a `+` then the digits of a decimal
float, or `0x` hex). LangRef, "Simple Constants": a decimal float's sign is optional; LLVM's lexer
reads `+` only before a decimal float (`[-+]?[0-9]+[.][0-9]*([eE][-+]?[0-9]+)?`), so `+1` is
refused. -/
private def lexNumber (s : ByteArray) (i : Nat) : Except String (Tok × Nat) := do
  let neg := s[i]! == 45
  let plus := s[i]! == 43
  let d := if neg || plus then i + 1 else i
  if !neg && !plus && s[d]! == 48 && d + 1 < s.size && s[d+1]! == 120 then
    -- hexadecimal float: 0x, 0xH, 0xR, 0xK, 0xL, 0xM
    let p := d + 2
    let (pfx, q) :=
      if p < s.size && (s[p]! == 72 || s[p]! == 82 || s[p]! == 75 || s[p]! == 76 || s[p]! == 77)
      then (String.singleton (Char.ofNat s[p]!.toNat), p + 1) else ("", p)
    let e := scan s isHex q
    if e == q then throw "empty hexadecimal literal"
    -- LangRef, "Simple Constants": "float and double use 0x followed by 16 hexadecimal digits",
    -- "bfloat uses 0xR followed by 4", "half uses 0xH followed by 4", "x86_fp80 uses 0xK
    -- followed by 20", "ppc_fp128 uses 0xM followed by 32", "fp128 uses 0xL followed by 32"
    let want := match pfx with | "H" | "R" => 4 | "K" => 20 | "L" | "M" => 32 | _ => 16
    if e - q != want then
      throw s!"hexadecimal float literal 0x{pfx} of {e - q} digits, where LangRef (\"Simple \
        Constants\") gives it {want}"
    return (.float (.hex pfx (hexOf s q e)), e)
  let e := scan s isDigit d
  if e == d then throw "expected digits"
  if e < s.size && s[e]! == 46 then
    let f := scan s isDigit (e + 1)
    let int ← slice s d e
    let frac ← slice s (e + 1) f
    if f < s.size && (s[f]! == 101 || s[f]! == 69) then
      let g := f + 1
      let (eneg, g') :=
        if g < s.size && s[g]! == 45 then (true, g + 1)
        else if g < s.size && s[g]! == 43 then (false, g + 1) else (false, g)
      let h := scan s isDigit g'
      if h == g' then throw "expected exponent digits"
      let ex : Int := natOf s g' h
      return (.float (.dec neg int frac (if eneg then -ex else ex)), h)
    return (.float (.dec neg int frac 0), f)
  if plus then throw "a '+' before an integer, where LLVM's lexer reads '+' only before a decimal \
    float"
  let n : Int := natOf s d e
  return (.int (if neg then -n else n), e)

/-- The name of the metadata name whose bytes, after its `!`, are `s[i:j]`, read from `acc` on:
`\xx`, two hex digits, is the byte `xx` (LangRef, "Named Metadata": "\"\xx\" type escapes are still
valid, which allows any character to be part of a name"), `\\` is `\`, and any other `\` is kept as
the byte `\`, as LLVM's lexer keeps it (`UnEscapeLexed`); so `!ro\6ft` is the name `root` and
`!a\zz` the name `a\zz`. -/
private partial def mdNameOf (s : ByteArray) (i j : Nat) (acc : ByteArray) : Except String String :=
  if i < j then
    if s[i]! == 92 then
      if i + 1 < j && s[i+1]! == 92 then mdNameOf s (i + 2) j (acc.push 92)
      else if i + 2 < j && isHex s[i+1]! && isHex s[i+2]! then
        mdNameOf s (i + 3) j (acc.push (hexVal s[i+1]! * 16 + hexVal s[i+2]!).toUInt8)
      else mdNameOf s (i + 1) j (acc.push 92)
    else mdNameOf s (i + 1) j (acc.push s[i]!)
  else match String.fromUTF8? acc with
    | some t => .ok t
    | none => .error "a metadata name that is not valid UTF-8"

/-- The lexer loop: from byte `i` at line `line`, the tokens after `acc`. An LF counts a line,
between tokens, inside a `/* */` comment and inside a quoted string or name (the token starts at
its first line, the next token at the line after its last LF); a CR, a space or a tab is a blank;
a `;` comment ends at the next LF or CR, which is then read. An error is reported at its line: in a
quoted string or name, the failing byte's (`lexString`); in an unterminated `/*` comment, the
comment's first line. -/
private partial def go (s : ByteArray) (i line : Nat) (acc : Array Token) :
    Except String (Array Token) :=
  if h : i < s.size then
    let b := s[i]
    let err (m : String) : Except String (Array Token) := .error s!"line {line}: {m}"
    let errL (e : String × Nat) : Except String (Array Token) :=
      .error s!"line {line + e.2}: {e.1}"
    let push (t : Tok) (j : Nat) := go s j line (acc.push ⟨t, line⟩)
    let pushL (t : Tok) (j n : Nat) := go s j (line + n) (acc.push ⟨t, line⟩)
    if b == 10 then go s (i + 1) (line + 1) acc
    else if b == 32 || b == 9 || b == 13 then go s (i + 1) line acc
    else if b == 59 then go s (scan s (fun c => c != 10 && c != 13) i) line acc
    else if b == 47 && i + 1 < s.size && s[i+1]! == 42 then
      match commentEnd s (i + 2) with
      | some (j, n) => go s j (line + n) acc
      | none => err "unterminated /* comment"
    else if b == 37 || b == 64 then
      match lexName (sigName (if b == 37 then '%' else '@')) s (i + 1) with
      | .ok (n, j, k) => pushL (if b == 37 then .loc n else .glob n) j k
      | .error e => errL e
    else if b == 33 then
      if i + 1 < s.size && s[i+1]! == 34 then
        match lexString s (i + 2) .empty with
        | .ok (t, j, k) => pushL (.mdStr t) j k
        | .error e => errL e
      else if i + 1 < s.size && isDigit s[i+1]! then
        let j := scan s isDigit (i + 1)
        let n := natOf s (i + 1) j
        if idFits n then push (.mdId n) j
        else err s!"expected 32-bit integer (too large): !{n}"
      else if i + 1 < s.size && (isNameChar s[i+1]! || s[i+1]! == 92) then
        let j := scan s (fun c => isNameChar c || c == 92) (i + 1)
        match mdNameOf s (i + 1) j .empty with
        | .ok n => push (.mdName n) j
        | .error m => err m
      else push (.punct '!') (i + 1)
    else if b == 35 then
      let j := scan s isDigit (i + 1)
      if j == i + 1 then err "expected attribute group number after #"
      else match numId (natOf s (i + 1) j) with
        | .ok n => push (.attrRef n) j
        | .error m => err m
    else if b == 34 then
      match lexString s (i + 1) .empty with
      | .ok (t, j, k) => pushL (.str t) j k
      | .error e => errL e
    else if let some j := labelEnd s i then
      match slice s i j with
      | .ok k => push (.kw k) j
      | .error m => err m
    else if isDigit b || ((b == 45 || b == 43) && i + 1 < s.size && isDigit s[i+1]!) then
      match lexNumber s i with
      | .ok (t, j) => push t j
      | .error m => err m
    else if (b == 43 || b == 45) && i + 1 < s.size && isAlpha s[i+1]! then
      match lexSpecial s i with
      | .ok (t, j) => push t j
      | .error m => err m
    else if isAlpha b || b == 95 || b == 46 || b == 36 then
      let j := scan s isKwChar i
      if b == 102 && i + 3 < j && s[i+1]! == 48 && s[i+2]! == 120 &&
          (List.range (j - (i + 3))).all (fun k => isHex s[i + 3 + k]!) then
        let (t, j) := lexBits s i j
        push t j
      else if (b == 117 || b == 115) && i + 3 < j && s[i+1]! == 48 && s[i+2]! == 120 &&
          (List.range (j - (i + 3))).all (fun k => isHex s[i + 3 + k]!) then
        push (lexHexInt (b == 115) (hexOf s (i + 3) j)) j
      else
      match slice s i j with
      | .ok k => push (.kw k) j
      | .error m => err m
    else if b == 58 && !(0 < i && (isNameChar s[i-1]! || s[i-1]! == 34)) then
      -- the text written: the word before the colon, the blanks between them and the colon
      let blank (c : UInt8) : Bool := c == 32 || c == 9
      let p := scanBack s (fun c => !(blank c || c == 10 || c == 13)) (scanBack s blank i)
      let t := match slice s p (i + 1) with
        | .ok t => t
        | .error _ => ":"
      err s!"a colon not written right after a name, in `{t}`: LLVM's lexer reads a colon only \
        as the end of a label or field name written right before it (`0:`, `entry:`), so this \
        colon ends no label"
    else if "=,()[]{}<>*:".toList.contains (Char.ofNat b.toNat) then
      push (.punct (Char.ofNat b.toNat)) (i + 1)
    else err s!"unexpected character '{Char.ofNat b.toNat}'"
  else .ok (acc.push ⟨.eof, line⟩)

end Lexer

/-- Lex a whole file. Errors carry the line number. -/
def lex (s : ByteArray) : Except String (Array Token) := Lexer.go s 0 1 #[]

end MojoProof.LLVM
