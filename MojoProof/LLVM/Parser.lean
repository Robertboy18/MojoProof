import MojoProof.LLVM.Lexer
import MojoProof.Sem.Layout
import Std.Data.HashSet
import Std.Data.TreeSet
import Std.Data.HashMap

/-!
# LLVM IR parser

A recursive-descent parser from the tokens of `MojoProof.LLVM.Lexer` to `MojoProof.LLVM.Module`.
It accepts exactly the subset that `MojoProof.LLVM.Syntax` describes and refuses everything else
with an error naming the construct and its line, for example
`line 12: unsupported instruction 'invoke'` or `line 3: unsupported attribute 'inalloca'`.

Unnamed values are numbered as in LLVM (LangRef, "Identifiers"): one counter per function runs
over the parameters, block labels and results in order; an unnamed parameter, an unlabeled block
and an instruction with a result but no name (every instruction but `store` and a `call` of type
`void`) take the next number, and a numbered one moves the counter past its number. A
declaration's parameters are counted so too, and its unnamed ones stay unnamed. Numbered globals
and functions (`@n`; the subset has no unnamed one) share one counter of the module, in the
file's order. A number below its counter is refused, as `llvm-as` 24.0.0git refuses it ("expected
to be numbered '%n' or greater", "global expected to be numbered '@n' or greater"), so no number
is given twice; 15.0.7 refuses too a number above its counter, which 24.0.0git reads with the
numbers skipped. A number is read by its value (`%00` is `%0`, the lexer's `Lexer.numName`) and
only from a name of decimal digits (`Sem.digits`): a quoted name such as `%"1_2"` is a named
value, as LLVM reads it, and a quoted label such as `"1_2":` a named block (`label?`). The names
the parser gives are recorded with the tokens the
text leaves out (`St.implicit`): `%n =` before an unnamed result's instruction, `%n` after an
unnamed parameter's attributes, `n:` before an unlabeled block. The parser records too each token
it reads that the printer writes in another spelling, with the printer's token (`St.spell`): an
`i1` operand `1` or `0`, which the printer writes `true` or `false`, and a `switch` case
`zeroinitializer`, which it writes as the integer 0 (`false` at `i1`). It records last the tokens
it reads and does not keep (`St.drop`): a call's `tail` marker, refused in a function with an
`alloca` or a `byval` parameter, where it would promise that the callee reads no value of the
caller's frame (`definition`); the attribute group `#n` after a call's arguments, refused unless
the module defines it with `nounwind` and `convergent` only (`top`); and a function's
unnamed_addr or local_unnamed_addr keyword (`header`). The semantics reads none of the three
where the checks pass (docs/TRUST.md, T12). `parseTokens` returns the text's tokens with those
respelled, the names put in and the dropped ones left out, the three normalizations of the
fidelity check (`printDiff`), each at a position the parser reports: the printer prints every
name and those spellings, so a printed module has exactly those tokens.
Local names are interned: each function's names, in the order the parser meets them, form its
table `Func.names`, and a local is its index there; a local name outside a function is refused,
and so is one in an aggregate constant or a constant expression.
A name defined twice (`Module.twice`: two functions or globals `@x`, two `#n` or `!n`, two
parameters, labels or results `%x` of a function) is refused, as LLVM refuses it, except a group
`#n`, whose last definition LLVM's parser keeps, and which this library refuses too. A next
unnamed number of 2^32 - 1 (after a `%4294967294`) is refused, as the lexer refuses a written one
(`Lexer.sigName`).

This module is executable code with no theorems. It is checked against the printer, not trusted
alone (docs/TRUST.md, T4): on every corpus file and at every `mojo_import`, printing the parsed
module gives the file's tokens (`printDiff`), and the corpus round trip holds.
-/

namespace MojoProof.LLVM

/-- A token as it is written, for error messages. -/
def Tok.show : Tok → String
  | .loc s => "%" ++ s | .glob s => "@" ++ s | .mdName s => "!" ++ s | .mdId n => s!"!{n}"
  | .mdStr s => s!"!\"{s}\"" | .attrRef n => s!"#{n}" | .int v => toString v
  | .float _ => "float literal" | .str s => s!"\"{s}\"" | .kw s => s | .punct c => c.toString
  | .eof => "end of file"

/-- `n` is an alignment this library admits: a power of two at most `2 ^ 32`. LangRef states the
bound of the `load`'s, the `store`'s and the `alloca`'s alignment ("'load' Instruction" and
"'store' Instruction": "The maximum possible alignment is 1 << 32"; "'alloca' Instruction": "The
alignment may not be greater than 1 << 32") and that a global's "must be a power of 2" ("Global
Variables"); of the `align <n>` parameter attribute ("Parameter Attributes") it states neither,
so there both are this library's reading, the one its other alignments get. The parser's
alignments (`Parser.alignment`) and the shared check of the attribute, at import and at the start
(`Attr.payloadBad`), are this one test. -/
def Attr.alignOk (n : Nat) : Bool := (List.range 33).any (2 ^ · == n)

namespace Parser

/-- Parser state: the tokens, the position, LLVM's counters for unnamed values and for numbered
globals and functions, the current
function's local names (`names`, with the index of each in `index`), if in a function (`inFn`), and
the tokens of the fidelity check's normalizations (`implicit`, `spell`). -/
structure St where
  /-- The state from its tokens, position, counter and local names. -/
  mk ::
  /-- The tokens of the file, the last one `eof`. -/
  toks : Array Token
  /-- The index of the next token. -/
  pos : Nat := 0
  /-- The number LLVM gives the next unnamed value or block of the function. -/
  next : Nat := 0
  /-- The least number the module's next numbered global or function may have: one past the
  greatest one so far. -/
  gnext : Nat := 0
  /-- The current function's local names, in order of first appearance. -/
  names : Array String := #[]
  /-- The index of each name of `names`. -/
  index : Std.HashMap String Nat := {}
  /-- Whether the parser is inside a function body. -/
  inFn : Bool := false
  /-- The names the parser gave to unnamed values and blocks, in order, each as the position of
  the token it is put before and the tokens the text leaves out there (`defineNext`). -/
  implicit : Array (Nat × List Tok) := #[]
  /-- The tokens the parser read that the printer writes in another spelling, in order, each as
  its position and the printer's token for it (`spellAs`): fixed tokens, not ones made from the
  value read, so a value read wrong still prints unlike the text. -/
  spell : Array (Nat × Tok) := #[]
  /-- The positions of the tokens the parser read and does not keep in the module, in order: a
  call's `tail` marker, a call's attribute group `#n` and a function's `unnamed_addr` or
  `local_unnamed_addr` (the third normalization of the fidelity check, `parseTokens`). -/
  drop : Array Nat := #[]
  /-- The position of the current function's first `tail` marker, if it has one (`definition`
  checks the marker's promise). -/
  tailAt : Option Nat := none
  /-- The attribute groups written after a call's arguments, each with its token's position, in
  order (`top` checks each against the module's groups). -/
  callGroups : Array (Nat × Nat) := #[]

/-- The parser monad. -/
abbrev P := StateT St (Except String)

/-- The default parser, which fails with the message "unreachable": the `partial` parsers of this
module need their type to be inhabited, and no parse ever runs this one. -/
instance {α : Type} : Inhabited (P α) := ⟨fun _ => .error "unreachable"⟩

private def peekAt (k : Nat) : P Tok := do
  let s ← get
  return (s.toks[s.pos + k]?.map (·.tok)).getD .eof

private def peek : P Tok := peekAt 0

private def bump : P Unit := modify fun s => { s with pos := s.pos + 1 }

/-- Fail with `msg` at the line of the token at position `pos`. -/
private def failAt {α : Type} (pos : Nat) (msg : String) : P α := do
  let line := ((← get).toks[pos]?.map (·.line)).getD 0
  throw s!"line {line}: {msg}"

private def fail {α : Type} (msg : String) : P α := do failAt (← get).pos msg

/-- Record that the printer writes the next token as `t` (`St.spell`). -/
private def spellAs (t : Tok) : P Unit :=
  modify fun s => { s with spell := s.spell.push (s.pos, t) }

private def unsupported {α : Type} (what : String) : P α := do
  fail s!"unsupported {what} '{(← peek).show}'"

/-- Value `v` is no float literal that is not a value of its float type `t` (`FloatLit.fits`:
LangRef, "Simple Constants"; an `f0x` literal has exactly as many hexadecimal digits as the
type's size needs, 4 for `half` and `bfloat`, 8 for `float`, 16 for `double`; `0xH` is a
`half`'s, `0xR` a `bfloat`'s, plain `0x` a `float`'s or a `double`'s). Another value or type is
not checked here. -/
def litFits : Ty → Value → Bool
  | .fp t, .float l => l.fits t
  | _, _ => true

/-- Value `v`, refused unless it fits type `t` (`litFits`). -/
private def fits (t : Ty) (v : Value) : P Value := do
  unless litFits t v do fail "unsupported f0x float literal with another size than its type, \
    or another float literal that is no value of its type (LangRef, \"Simple Constants\")"
  return v

/-- The indices `idx`, refused where `gepStop` stops their walk from source type `src`: at a
struct whose index is no `i32` constant below its field count, or vector of one such constant, and
at a type that is no array, vector or struct, which LangRef's "getelementptr" never indexes into.
The instruction and the constant expression both read their indices here, refused with
`gepIdxWhy`'s reasons. -/
private def gepIdx (src : Ty) (idx : List TValue) : P (List TValue) := do
  match gepIdxWhy src idx with
  | none => return idx
  | some e => fail e

private def expectP (c : Char) : P Unit := do
  if (← peek) == .punct c then bump else fail s!"expected '{c}', found '{(← peek).show}'"

private def expectKw (k : String) : P Unit := do
  if (← peek) == .kw k then bump else fail s!"expected '{k}', found '{(← peek).show}'"

private def acceptP (c : Char) : P Bool := do
  if (← peek) == .punct c then bump; return true else return false

private def acceptKw (k : String) : P Bool := do
  if (← peek) == .kw k then bump; return true else return false

/-- A keyword that `f` reads as one of a fixed set of choices; refuses others as `what`. -/
private def choice {α : Type} (f : String → Option α) (what : String) : P α := do
  match ← peek with
  | .kw k => match f k with
    | some a => bump; return a
    | none => unsupported what
  | _ => unsupported what

private def nat : P Nat := do
  match ← peek with
  | .int (.ofNat n) => bump; return n
  | _ => fail s!"expected a natural number, found '{(← peek).show}'"

/-- The address space of an `addrspace(n)`, a pointer type's or a global's: a natural number
`spaceOk` admits (below 2^24, LLVM's `LLParser::parseOptionalAddrSpace`; LangRef, "Data Layout":
"The value of <as> must be in the range [1,2^24)"), else refused. -/
private def space : P Nat := do
  let n ← nat
  unless spaceOk n do
    fail s!"address space {n}, not below 2^24, where LangRef (\"Data Layout\") says \"The value \
      of <as> must be in the range [1,2^24)\""
  return n

/-- An alignment of `what`: a power of two at most `2 ^ 32`, or 0 if `zero`. Another number is
refused, naming `what`. LangRef's bounds: "'load' Instruction" and "'store' Instruction": "The
maximum possible alignment is 1 << 32"; "'alloca' Instruction": "The alignment may not be greater
than 1 << 32"; "Global Variables": an explicit alignment "must be a power of 2". That a `load`'s,
a `store`'s, an `alloca`'s and an `atomicrmw`'s alignment is a power of two is this parser's
requirement (LangRef's sections on them state none). Of 0, LangRef's `load` and `store` sections
say only "An omitted align argument means that the operation has the ABI alignment for the
target", and "Global Variables" says "If not present, or if the alignment is set to zero, the
alignment of the global is set by the target to whatever it feels convenient": reading `align 0`
on a `load`, a `store` or an `alloca` as the omitted case, the type's ABI alignment
(`Layout.alignOf`), and a global's alignment 0 as that ABI alignment too, is this semantics'
reading, not LangRef's text. The power of two and the bound are `Attr.alignOk`. -/
private def alignment (what : String) (zero : Bool := false) : P Nat := do
  let n ← nat
  unless (zero && n == 0) || Attr.alignOk n do
    fail s!"alignment {n} of {what} is not a power of two at most 2^32"
  return n

private def int : P Int := do
  match ← peek with
  | .int v => bump; return v
  | _ => fail s!"expected an integer, found '{(← peek).show}'"

private def str : P String := do
  match ← peek with
  | .str s => bump; return s
  | _ => fail s!"expected a string, found '{(← peek).show}'"

/-- The index of local name `n` in the current function's table, added if new. -/
private def intern (n : String) : P Nat := do
  let s ← get
  unless s.inFn do fail s!"local name '%{n}' outside a function"
  match s.index[n]? with
  | some i => return i
  | none =>
    set { s with names := s.names.push n, index := s.index.insert n s.names.size }
    return s.names.size

private def loc : P Nat := do
  match ← peek with
  | .loc s => bump; intern s
  | _ => fail s!"expected a local name, found '{(← peek).show}'"

private def glob : P String := do
  match ← peek with
  | .glob s => bump; return s
  | _ => fail s!"expected a global name, found '{(← peek).show}'"

/-- `(',' p)*`, continuing while the token after the comma satisfies `ok`. -/
private partial def commaMany {α : Type} (ok : Tok → Bool) (p : P α) (acc : Array α := #[]) :
    P (List α) := do
  if (← peek) == .punct ',' && ok (← peekAt 1) then bump; commaMany ok p (acc.push (← p))
  else return acc.toList

/-- `p (',' p)*`, ending before `close`; empty if `close` comes first. -/
private def sepBy {α : Type} (close : Char) (p : P α) : P (List α) := do
  if (← peek) == .punct close then return []
  let x ← p
  return x :: (← commaMany (fun _ => true) p)

/-- Record a defined name, written at the token at position `pos`: a numeric name (decimal digits
only, `Sem.digits`: `%"1_2"` is named, where core's `String.toNat?` would read `12`) moves LLVM's
unnamed-value counter past it, and one below the counter is refused at that token's line (LLVM:
"expected to be numbered '%n' or greater"). Returns its index. -/
private def define (n : String) (pos : Nat) : P Nat := do
  if let some k := Sem.digits n.toList then
    let nx := (← get).next
    if k < nx then failAt pos s!"'%{k}' expected to be numbered '%{nx}' or greater"
    modify fun s => { s with next := k + 1 }
  intern n

/-- The counter's number `n` for the next unnamed parameter, block or result, not yet taken. A
number of 2^32 - 1 or more (the counter after a `%4294967294`) is refused at the line of the token
at position `pos`, as the lexer refuses it written (`Lexer.sigName`): the printer would write it,
and the lexer would not read it back. -/
private def nextNum (pos : Nat) : P Nat := do
  let n := (← get).next
  if !Lexer.idFits (n + 1) then
    failAt pos s!"unsupported: an unnamed value numbered {n}, after '%{n - 1}', which llvm-as \
      reads as no number"
  return n

/-- A name for the next unnamed parameter, block or result: the counter's number `n` (`nextNum`),
defined, and recorded in `St.implicit` with the tokens `form n` that would write it, put before
the token at position `pos`. -/
private def defineNext (pos : Nat) (form : Nat → List Tok) : P Nat := do
  let n ← nextNum pos
  modify fun s => { s with implicit := s.implicit.push (pos, form n) }
  define (toString n) pos

/-- Record the global or function `@n` (`what`) of the module, written at the token at position
`pos`: a numeric name (decimal digits only, `Sem.digits`) moves the module's counter past it, and
one below the counter is refused at that token's line, as `llvm-as` 24.0.0git refuses it ("global
expected to be numbered '@n' or greater", "function ..."). Globals and functions share the
counter (LLVM's `NumberedVals`). -/
private def defineGlob (what n : String) (pos : Nat) : P Unit := do
  if let some k := Sem.digits n.toList then
    let nx := (← get).gnext
    if k < nx then failAt pos s!"{what} '@{k}' expected to be numbered '@{nx}' or greater"
    modify fun s => { s with gnext := k + 1 }

/-! ## Types -/

private def floatTy? : String → Option FloatTy
  | "half" => some .half | "bfloat" => some .bfloat | "float" => some .float
  | "double" => some .double | _ => none

/-- `iN` as a width: a positive number after `i`, its decimal digits only (`Sem.digits`, the
parser's one decimal reader: `i3_2` is no type, where core's `String.toNat?` would read `32`),
whatever its size (`ty` refuses one above `2 ^ 23`). -/
private def intTy? (k : String) : Option Nat :=
  if k.startsWith "i" then (Sem.digits (k.toList.drop 1)).filter (· > 0) else none

/-- Whether a token starts a type. -/
def startsTy : Tok → Bool
  | .kw k => k ∈ ["void", "ptr", "label", "metadata"] || (floatTy? k).isSome || (intTy? k).isSome
  | .punct c => c == '<' || c == '[' || c == '{'
  | _ => false

/-- Types. Refuses packed structs, scalable vectors, typed pointers, named types, arrays and
structs with a `void`, `label` or `metadata` element or field (`Ty.langBad`'s rule) and integer
types wider than `2 ^ 23` (LangRef, "Integer Type": "Any bit width from 1 bit to 2^23 (about 8
million) can be specified"), so no type the parser builds, a vector's element, a `range`'s type and
a parameter's included, has a wider width, and no later check computes a power of a wider one. -/
partial def ty : P Ty := do
  let t ← peek
  match t with
  | .kw "void" => bump; return .void
  | .kw "label" => bump; return .label
  | .kw "metadata" => bump; return .metadata
  | .kw "ptr" =>
    bump
    if ← acceptKw "addrspace" then
      expectP '('; let n ← space; expectP ')'; return .ptr n
    return .ptr 0
  | .kw k =>
    if let some f := floatTy? k then bump; return .fp f
    if let some w := intTy? k then
      unless w ≤ 2 ^ 23 do
        fail s!"invalid type '{k}': its width {w} is above 2^23, where LangRef (\"Integer \
          Type\") says \"Any bit width from 1 bit to 2^23 (about 8 million) can be specified\""
      bump; return .int w
    unsupported "type"
  | .punct '<' =>
    bump
    if (← peek) == .punct '{' then fail "unsupported type 'packed struct'"
    let n ← nat
    unless n < 4294967296 do
      fail s!"a vector of {n} lanes, not below 2^32 (LLVM's assembler: \"size too large for \
        vector\")"
    expectKw "x"; let e ← ty; expectP '>'
    if (Ty.vec n e).noLanes then
      fail "unsupported vector type (no elements, or not integers, floats or pointers)"
    return .vec n e
  | .punct '[' =>
    bump; let n ← nat
    unless n < 18446744073709551616 do
      fail s!"an array of {n} elements, not below 2^64 (LLVM's assembler reads the count as a \
        64-bit integer)"
    expectKw "x"; let e ← ty; expectP ']'
    if e matches .void | .label | .metadata then
      fail "an array of void, label or metadata elements, where LangRef (\"Array Type\") says \
        \"elementtype may be any type with a size\""
    return .arr n e
  | .punct '{' =>
    bump; let fs ← sepBy '}' ty; expectP '}'
    if fs.any (· matches .void | .label | .metadata) then
      fail "a struct with a void, label or metadata field, where LangRef (\"Structure Type\") \
        says \"The elements of a structure may be any type that has a size\""
    return .struct fs
  | _ => unsupported "type"

/-! ## Values -/

private def castOp? : String → Option CastOp
  | "trunc" => some .trunc | "zext" => some .zext | "sext" => some .sext
  | "fptrunc" => some .fptrunc | "fpext" => some .fpext | "fptoui" => some .fptoui
  | "fptosi" => some .fptosi | "uitofp" => some .uitofp | "sitofp" => some .sitofp
  | "ptrtoint" => some .ptrtoint | "inttoptr" => some .inttoptr | "bitcast" => some .bitcast
  | "addrspacecast" => some .addrspacecast | _ => none

/-- `getelementptr` flags in any order. -/
private partial def gepFlags (f : GepFlags := {}) : P GepFlags := do
  if ← acceptKw "inbounds" then gepFlags { f with inbounds := true }
  else if ← acceptKw "nusw" then gepFlags { f with nusw := true }
  else if ← acceptKw "nuw" then gepFlags { f with nuw := true }
  else return f

/-- Constant `v`, refused if it mentions a local: the members of LangRef's aggregate constants
and the operands of its constant expressions are constants. -/
private def constant (v : Value) : P Value := do
  if v.mentions fun _ => true then fail "local name in a constant"
  return v

mutual
  /-- Operands: names, constants and the constant expressions `getelementptr`, `splat` and the
  casts LangRef admits there (`CastOp.const`), whose operands mention no local (`constant`). -/
  partial def value : P Value := do
    match ← peek with
    | .loc s => bump; return .loc (← intern s)
    | .glob s => bump; return .glob s
    | .int v => bump; return .int v
    | .float l => bump; return .float l
    | .kw "true" => bump; return .int 1
    | .kw "false" => bump; return .int 0
    | .kw "null" => bump; return .null
    | .kw "undef" => bump; return .undef
    | .kw "poison" => bump; return .poison
    | .kw "zeroinitializer" => bump; return .zero
    | .punct '<' => bump; let es ← sepBy '>' tvalue; expectP '>'; constant (.vec es)
    | .punct '[' => bump; let es ← sepBy ']' tvalue; expectP ']'; constant (.arr es)
    | .punct '{' => bump; let es ← sepBy '}' tvalue; expectP '}'; constant (.struct es)
    | .kw "splat" => bump; expectP '('; let e ← tvalue; expectP ')'; constant (.splat e)
    | .kw "getelementptr" =>
      bump
      let f ← gepFlags
      expectP '('; let src ← ty; expectP ','; let b ← tvalue
      let idx ← gepIdx src (← if ← acceptP ',' then sepBy ')' tvalue else pure [])
      expectP ')'
      constant (.gep f src b idx)
    | .kw k =>
      if let some op := castOp? k then
        unless op.const do unsupported "constant expression"
        bump; expectP '('; let v ← tvalue; expectKw "to"; let t ← ty; expectP ')'
        return ← constant (.cast op v t)
      unsupported "value"
    | _ => unsupported "value"

  /-- An operand at type `t`: `value`, refused if it is `true` or `false` and `t` is not `i1`
  (LangRef, "Simple Constants": "The two strings 'true' and 'false' are both valid constants of
  the i1 type"), which is checked before `value` reads them as `1` and `0`, and refused unless it
  fits `t` (`fits`). Every operand whose type is written reads its constant here. An `i1` operand
  written `1` or `0` is recorded with the printer's token, `true` or `false` (`spellAs`: the
  printer writes the `i1` constants 1 and 0 so at every operand, `Printer.valueAt`). -/
  partial def valueAt (t : Ty) : P Value := do
    if (← peek) matches .kw "true" | .kw "false" then
      unless t == .int 1 do
        fail s!"the constant '{(← peek).show}' at a type other than i1, where LangRef (\"Simple \
          Constants\") says \"The two strings 'true' and 'false' are both valid constants of the \
          i1 type\""
    if t == .int 1 then
      if (← peek) == .int 1 then spellAs (.kw "true")
      else if (← peek) == .int 0 then spellAs (.kw "false")
    fits t (← value)

  /-- A typed operand `T v`. -/
  partial def tvalue : P TValue := do
    let t ← ty
    return .mk t (← valueAt t)
end

/-! ## Attributes -/

/-- Keywords that start a constant. -/
def valueKws : List String :=
  ["true", "false", "null", "undef", "poison", "zeroinitializer", "splat", "getelementptr"]

/-- Attributes written as a bare keyword. -/
def flagAttrs : List String :=
  ["noundef", "nonnull", "readonly", "readnone", "writeonly", "immarg", "noalias", "nocapture",
   "zeroext", "signext", "inreg", "returned", "nofree", "convergent", "norecurse", "noinline",
   "alwaysinline", "nocallback", "nocreateundeforpoison", "nosync", "nounwind", "speculatable",
   "willreturn", "mustprogress", "noreturn", "cold", "hot", "optnone", "minsize", "optsize"]

/-- Attributes written as a keyword with a parenthesized type. -/
def tyAttrs : List String := ["byval", "byref", "sret", "elementtype"]

/-- Attributes written as a keyword with a parenthesized number. -/
def intAttrs : List String := ["dereferenceable", "dereferenceable_or_null"]

/-- Attributes written as a keyword with parenthesized `,`-separated, `:`-joined keywords. -/
def argsAttrs : List String := ["memory", "captures"]

private partial def kwPath : P (List String) := do
  match ← peek with
  | .kw k => bump; if ← acceptP ':' then return k :: (← kwPath) else return [k]
  | _ => unsupported "attribute argument"

/-- One attribute, or `none` if the next token does not start one. A keyword that is neither a
known attribute nor the start of a type is refused. A string attribute is `"k"="v"`, or a string
alone (LangRef, "Function Attributes": "Function attributes are simple keywords or strings that
follow the specified type", with the example `define void @f() "no-sse" { ... }`; "Parameter
Attributes" likewise), such as `"nvvm.grid_constant"` on a kernel's `byval` parameter, kept as
`.str k ""`; the printer prints that as `"k"` alone, so the fidelity check (`printDiff`) refuses
the spelling `"k"=""`. The semantics gives no string parameter attribute a meaning: `Func.check`
refuses one as an unsupported parameter attribute. -/
def attr? : P (Option Attr) := do
  match ← peek with
  | .str k => bump; return some (.str k (← if ← acceptP '=' then str else pure ""))
  | .kw "align" => bump; return some (.int "align" (← alignment "an align attribute"))
  | .kw "range" =>
    bump; expectP '('; let t ← ty; let lo ← int; expectP ','; let hi ← int; expectP ')'
    return some (.range t lo hi)
  | .kw k =>
    if k ∈ flagAttrs then bump; return some (.flag k)
    if k ∈ tyAttrs then bump; expectP '('; let t ← ty; expectP ')'; return some (.ty k t)
    if k ∈ intAttrs then bump; expectP '('; let n ← nat; expectP ')'; return some (.int k n)
    if k ∈ argsAttrs then
      bump; expectP '('; let xs ← sepBy ')' kwPath; expectP ')'; return some (.args k xs)
    if startsTy (.kw k) || k ∈ valueKws || (castOp? k).isSome then return none
    unsupported "attribute"
  | _ => return none

/-- The kind of attribute `a` if it carries a value: `range`, `align`, a keyword of `tyAttrs`,
`intAttrs` or `argsAttrs`, or a string attribute's key in quotes; `none` for a bare keyword
(`flagAttrs`). -/
def _root_.MojoProof.LLVM.Attr.valueKind? : Attr → Option String
  | .flag _ => none
  | .range .. => some "range"
  | .int k _ | .ty k _ | .args k _ => some k
  | .str k _ => some s!"\"{k}\""

/-- A run of attributes after attributes whose valued kinds (`Attr.valueKind?`) are `seen`: an
attribute of a valued kind already seen is refused at its first token's line as soon as it is
read, before the rest of the run. -/
private partial def attrRun (seen : List String) : P (List Attr) := do
  let p := (← get).pos
  match ← attr? with
  | some a =>
    let seen ← match a.valueKind? with
      | some k =>
        if k ∈ seen then failAt p s!"unsupported repeated attribute '{k}'" else pure (k :: seen)
      | none => pure seen
    return a :: (← attrRun seen)
  | none => return []

/-- A run of attributes: a parameter's, a function's result's, a call's argument's or an attribute
group's (every list of attributes the parser reads). A run in which a kind that carries a value
(`Attr.valueKind?`) occurs twice is refused at the second's line, with the message
`unsupported repeated attribute '<kind>'`, when the second is read (`attrRun`: an error later in
the run is not reached): LLVM's reader (`llvm-as` 24.0.0git) keeps the last
`range` of a run (it reads `range(i64 0, 2) range(i64 -1, 1)` as `range(i64 -1, 1)`), where the
semantics would apply each (`withAttrs`), so this library reads no repeat of a valued kind. A
repeated bare keyword (`noundef noundef`) is kept: the semantics reads two as one (`withAttrs`
tests `noundef` by membership, and a second `nonnull` changes no value). -/
def attrs : P (List Attr) := attrRun []

/-! ## Instructions -/

private def binOp? : String → Option BinOp
  | "add" => some .add | "sub" => some .sub | "mul" => some .mul | "udiv" => some .udiv
  | "sdiv" => some .sdiv | "urem" => some .urem | "srem" => some .srem | "shl" => some .shl
  | "lshr" => some .lshr | "ashr" => some .ashr | "and" => some .and | "or" => some .or
  | "xor" => some .xor | _ => none

private def fbinOp? : String → Option FBinOp
  | "fadd" => some .fadd | "fsub" => some .fsub | "fmul" => some .fmul | "fdiv" => some .fdiv
  | "frem" => some .frem | _ => none

private def icmp? : String → Option ICmp
  | "eq" => some .eq | "ne" => some .ne | "ugt" => some .ugt | "uge" => some .uge
  | "ult" => some .ult | "ule" => some .ule | "sgt" => some .sgt | "sge" => some .sge
  | "slt" => some .slt | "sle" => some .sle | _ => none

private def fcmp? : String → Option FCmp
  | "false" => some .false | "oeq" => some .oeq | "ogt" => some .ogt | "oge" => some .oge
  | "olt" => some .olt | "ole" => some .ole | "one" => some .one | "ord" => some .ord
  | "ueq" => some .ueq | "ugt" => some .ugt | "uge" => some .uge | "ult" => some .ult
  | "ule" => some .ule | "une" => some .une | "uno" => some .uno | "true" => some .true
  | _ => none

private def rmwOp? : String → Option RmwOp
  | "xchg" => some .xchg | "add" => some .add | "sub" => some .sub | "and" => some .and
  | "nand" => some .nand | "or" => some .or | "xor" => some .xor | "max" => some .max
  | "min" => some .min | "umax" => some .umax | "umin" => some .umin | "fadd" => some .fadd
  | "fsub" => some .fsub | "fmax" => some .fmax | "fmin" => some .fmin | _ => none

private def ordering? : String → Option Ordering
  | "monotonic" => some .monotonic | "acquire" => some .acquire | "release" => some .release
  | "acq_rel" => some .acqRel | "seq_cst" => some .seqCst | "unordered" => some .unordered
  | _ => none

/-- Integer flags in any order. -/
private partial def intFlags (f : IntFlags := {}) : P IntFlags := do
  if ← acceptKw "nuw" then intFlags { f with nuw := true }
  else if ← acceptKw "nsw" then intFlags { f with nsw := true }
  else if ← acceptKw "exact" then intFlags { f with exact := true }
  else if ← acceptKw "disjoint" then intFlags { f with disjoint := true }
  else return f

/-- Fast-math flags in any order; `fast` sets all seven. -/
private partial def fastMath (f : FastMath := {}) : P FastMath := do
  match ← peek with
  | .kw "fast" => bump; fastMath ⟨true, true, true, true, true, true, true⟩
  | .kw "nnan" => bump; fastMath { f with nnan := true }
  | .kw "ninf" => bump; fastMath { f with ninf := true }
  | .kw "nsz" => bump; fastMath { f with nsz := true }
  | .kw "arcp" => bump; fastMath { f with arcp := true }
  | .kw "contract" => bump; fastMath { f with contract := true }
  | .kw "afn" => bump; fastMath { f with afn := true }
  | .kw "reassoc" => bump; fastMath { f with reassoc := true }
  | _ => return f

/-- `, align N` if present, an `alignment` of `what`, 0 allowed. -/
private def align? (what : String) : P (Option Nat) := do
  if (← peek) == .punct ',' && (← peekAt 1) == .kw "align" then
    bump; bump; return some (← alignment what true)
  return none

/-- An optional `syncscope("<target-scope>")` (LangRef, "Memory Model for Concurrent
Operations", syncscope): its scope string, or `none` when not written. -/
private def syncscope? : P (Option String) := do
  if ← acceptKw "syncscope" then
    expectP '('; let s ← str; expectP ')'; return some s
  return none

/-- The tail `[syncscope("<target-scope>")] <ordering>, align <alignment>` of an atomic load or
store `what`: its scope, ordering and alignment, which LangRef requires ("align must be explicitly
specified on atomic loads", and on atomic stores). -/
private def atomicTail (what : String) : P (Option String × Ordering × Nat) := do
  let sc ← syncscope?
  let ord ← choice ordering? "ordering"
  let some al ← align? what | fail s!"{what} without an alignment, where LangRef says \"align \
    must be explicitly specified\" on atomic loads and stores"
  if al == 0 then fail s!"{what} of alignment 0, where LangRef requires an explicit alignment"
  return (sc, ord, al)

private def isNat : Tok → Bool
  | .int (.ofNat _) => true
  | _ => false

/-- The indices of `extractvalue` and `insertvalue`: at least one, as LangRef's syntax
`<idx>{, <idx>}*` requires. With none the instruction would be the identity or a replacement of
its operand, which LLVM refuses; refused here, the one place both instructions read them, at the
line of the operand's last token. -/
private def idxList : P (List Nat) := do
  let is ← commaMany isNat nat
  if is.isEmpty then failAt ((← get).pos - 1) "an extractvalue or insertvalue with no index"
  return is

private def label : P Nat := do expectKw "label"; loc

private def callee : P Callee := do
  match ← peek with
  | .glob s => bump; return .fn s
  | .kw "asm" =>
    bump
    let se ← acceptKw "sideeffect"
    let t ← str; expectP ','; let c ← str
    return .asm se t c
  | _ => unsupported "callee"

/-- Calling conventions: a function header's (`header`), and the keywords refused at a call
(`inst`: every call this library reads names none, so it is of the default convention, `ccc`). -/
def cconvKws : List String := ["ptx_kernel", "ptx_device", "amdgpu_kernel", "ccc", "fastcc"]

private def arg : P (TValue × List Attr) := do
  let t ← ty
  let as ← attrs
  return (.mk t (← valueAt t), as)

/-- A non-terminator instruction, after its opcode keyword `op`. -/
partial def inst (op : String) : P Inst := do
  if let some b := binOp? op then
    let f ← intFlags; let t ← ty; let a ← valueAt t; expectP ','; return .bin b f t a (← valueAt t)
  if let some b := fbinOp? op then
    let f ← fastMath; let t ← ty; let a ← valueAt t; expectP ','
    return .fbin b f t a (← valueAt t)
  if let some c := castOp? op then
    -- `nneg` (LangRef, "'zext .. to' Instruction" and "'uitofp .. to' Instruction")
    let c ← if c == .zext || c == .uitofp then do
        if ← acceptKw "nneg" then pure (if c == .zext then .zextNneg else .uitofpNneg) else pure c
      else pure c
    let a ← tvalue; expectKw "to"; return .cast c a (← ty)
  match op with
  | "fneg" => let f ← fastMath; return .fneg f (← tvalue)
  | "icmp" =>
    let p ← choice icmp? "icmp predicate"
    let t ← ty; let a ← valueAt t; expectP ','; return .icmp p t a (← valueAt t)
  | "fcmp" =>
    let f ← fastMath
    let p ← choice fcmp? "fcmp predicate"
    let t ← ty; let a ← valueAt t; expectP ','; return .fcmp f p t a (← valueAt t)
  | "select" =>
    let f ← fastMath
    let c ← tvalue; expectP ','; let a ← tvalue; expectP ','; return .select f c a (← tvalue)
  | "phi" =>
    let t ← ty
    let one : P (Value × Nat) := do
      expectP '['; let v ← valueAt t; expectP ','; let l ← loc; expectP ']'; pure (v, l)
    let x ← one
    return .phi t (x :: (← commaMany (· == .punct '[') one))
  | "alloca" =>
    let t ← ty
    let n ← commaMany startsTy tvalue
    if n.length > 1 then fail "alloca with more than one count"
    return .alloca t n.head? (← align? "alloca")
  -- LangRef, "'load' Instruction", Syntax: `load atomic [volatile] [elementwise] <ty>, ptr
  -- <pointer> [syncscope("<target-scope>")] <ordering>, align <alignment>`; Arguments: "The
  -- release and acq_rel orderings are not valid on load instructions", "align must be explicitly
  -- specified on atomic loads".
  | "load" =>
    if ← acceptKw "atomic" then
      let v ← acceptKw "volatile"
      if (← peek) == .kw "elementwise" then fail "unsupported 'elementwise' on load atomic"
      let t ← ty; expectP ','; let p ← tvalue
      let (sc, ord, al) ← atomicTail "load atomic"
      if let some e := ord.accessBad true then fail e
      return .loadAtomic v t p sc ord al
    let v ← acceptKw "volatile"
    let t ← ty; expectP ','; let p ← tvalue; return .load v t p (← align? "load")
  -- LangRef, "'store' Instruction", Syntax: `store atomic [volatile] [elementwise] <ty> <value>,
  -- ptr <pointer> [syncscope("<target-scope>")] <ordering>, align <alignment>`; Arguments: "The
  -- acquire and acq_rel orderings are not valid on store instructions", "align must be explicitly
  -- specified on atomic stores".
  | "store" =>
    if ← acceptKw "atomic" then
      let v ← acceptKw "volatile"
      if (← peek) == .kw "elementwise" then fail "unsupported 'elementwise' on store atomic"
      let x ← tvalue; expectP ','; let p ← tvalue
      let (sc, ord, al) ← atomicTail "store atomic"
      if let some e := ord.accessBad false then fail e
      return .storeAtomic v x p sc ord al
    let v ← acceptKw "volatile"
    let x ← tvalue; expectP ','; let p ← tvalue; return .store v x p (← align? "store")
  | "getelementptr" =>
    let f ← gepFlags
    let src ← ty; expectP ','; let b ← tvalue
    return .gep f src b (← gepIdx src (← commaMany startsTy tvalue))
  | "extractvalue" => let a ← tvalue; return .extractvalue a (← idxList)
  | "insertvalue" =>
    let a ← tvalue; expectP ','; let e ← tvalue; return .insertvalue a e (← idxList)
  | "extractelement" => let v ← tvalue; expectP ','; return .extractelement v (← tvalue)
  | "insertelement" =>
    let v ← tvalue; expectP ','; let e ← tvalue; expectP ','
    return .insertelement v e (← tvalue)
  | "shufflevector" =>
    let a ← tvalue; expectP ','; let b ← tvalue; expectP ','; return .shufflevector a b (← tvalue)
  | "call" =>
    let f ← fastMath
    if let .kw k := ← peek then
      if k ∈ cconvKws then
        fail s!"unsupported calling convention '{k}' at a call (this library reads only calls \
          that name no convention, of the default one, ccc)"
    let r ← ty; let c ← callee; expectP '('; let as ← sepBy ')' arg; expectP ')'
    if let .attrRef k := ← peek then
      let p := (← get).pos
      bump
      modify fun s => { s with drop := s.drop.push p, callGroups := s.callGroups.push (k, p) }
    return .call f r c as
  | "tail" =>
    let p := (← get).pos - 1
    unless (← peek) == .kw "call" do fail "unsupported 'tail' before an instruction other than \
      'call'"
    bump
    modify fun s => { s with drop := s.drop.push p, tailAt := s.tailAt <|> some p }
    inst "call"
  | "atomicrmw" =>
    let v ← acceptKw "volatile"
    let o ← choice rmwOp? "atomicrmw operation"
    let p ← tvalue; expectP ','; let x ← tvalue
    let sc ← syncscope?
    let ord ← choice ordering? "ordering"
    if ord == .unordered then
      fail "atomicrmw of ordering unordered, where LangRef (\"Atomic Memory Ordering \
        Constraints\") says of unordered \"This ordering cannot be specified for \
        read-modify-write operations\""
    return .atomicrmw v o p x sc ord (← align? "atomicrmw")
  -- LangRef, "'fence' Instruction", Syntax: `fence [syncscope("<target-scope>")] <ordering>`;
  -- Semantics: "They can only be given acquire, release, acq_rel, and seq_cst orderings."
  | "fence" =>
    let sc ← syncscope?
    let ord ← choice ordering? "ordering"
    if ord matches .monotonic | .unordered then
      let o := if ord == .monotonic then "monotonic" else "unordered"
      fail s!"a fence of ordering {o}, where LangRef (\"'fence' Instruction\") says \"They \
        can only be given acquire, release, acq_rel, and seq_cst orderings\""
    return .fence sc ord
  -- at the opcode's line: the opcode is the token before the current one, nothing after it read
  | _ => failAt ((← get).pos - 1) s!"unsupported instruction '{op}'"

/-- Metadata attachments `, !name !n`. -/
private partial def attachments : P (List (String × Nat)) := do
  if (← peek) == .punct ',' then
    if let .mdName k ← peekAt 1 then
      bump; bump
      match ← peek with
      | .mdId n => bump; return (k, n) :: (← attachments)
      | _ => unsupported "metadata attachment"
  return []

/-- A terminator, after its keyword `op`. -/
partial def terminator (op : String) : P Term := do
  match op with
  | "ret" => if ← acceptKw "void" then return .ret none else return .ret (some (← tvalue))
  | "br" =>
    if (← peek) == .kw "label" then return .br (← label)
    let t ← ty
    unless t == .int 1 do fail "expected i1 condition in br"
    let c ← valueAt t; expectP ','; let a ← label; expectP ','; return .condBr c a (← label)
  | "switch" =>
    let t ← ty; let v ← valueAt t; expectP ','; let d ← label; expectP '['
    let rec /-- The cases after `acc`, up to the closing `]`. -/
      cases (acc : Array (Int × Nat)) : P (List (Int × Nat)) := do
      if ← acceptP ']' then return acc.toList
      let ct ← ty
      unless ct == t do fail "switch case type differs from the condition type"
      -- the printer writes a case as its integer: `zeroinitializer` as 0, `false` at `i1`
      if (← peek) == .kw "zeroinitializer" then
        spellAs (if ct == .int 1 then .kw "false" else .int 0)
      let c ← match (← valueAt ct).intConst with
        | some c => pure c
        | none => fail "unsupported switch case value other than an integer constant"
      expectP ','; let l ← label
      cases (acc.push (c, l))
    return .switch t v d (← cases #[])
  | "unreachable" => return .unreachable
  | _ => fail s!"unsupported terminator '{op}'"

private def isTerm (k : String) : Bool := k ∈ ["ret", "br", "switch", "unreachable"]

/-- Whether an instruction has a result: every one but `store` (atomic or not), `fence` and a
`call` of type `void` (LangRef: such an instruction, unnamed, takes the next number). The parser
numbers an unnamed one by it and refuses a named one without a result at its name's line (`block`;
LangRef, "Void Type": "The void type does not represent any value"), and the importer's check of
a module built otherwise counts its slot by it (`Func.numNames`). -/
def hasResult : Inst → Bool
  | .store .. | .storeAtomic .. => false
  | .fence .. => false
  | .call _ .void _ _ => false
  | _ => true

/-- A basic block with label `lbl`. -/
partial def block (lbl : Nat) : P Block := do
  let rec /-- The rest of the block after the statements `acc`: more statements, then its
    terminator. -/
    go (acc : Array Stmt) : P Block := do
    match ← peek with
    | .loc r =>
      let pos := (← get).pos
      bump; expectP '='
      match ← peek with
      | .kw op =>
        bump
        if isTerm op then fail s!"terminator '{op}' cannot have a result"
        let i ← inst op; let md ← attachments
        unless hasResult i do
          failAt pos "a result name on an instruction that has no result, a store or a call of \
            type void (LangRef, \"Void Type\": \"The void type does not represent any value\")"
        go (acc.push { res := some (← define r pos), inst := i, md })
      | _ => unsupported "instruction"
    | .kw op =>
      let pos := (← get).pos
      bump
      if isTerm op then
        let t ← terminator op
        unless (← attachments).isEmpty do unsupported "metadata attachment on a terminator"
        return { label := lbl, stmts := acc, term := t }
      let i ← inst op; let md ← attachments
      let res ← if hasResult i then
          some <$> defineNext pos (fun n => [.loc (toString n), .punct '='])
        else pure none
      go (acc.push { res, inst := i, md })
    | _ => unsupported "instruction"
  go #[]

/-- A block label `n:` (read by its value, `Lexer.sigName`), `name:` or `"name":` if one comes
next (the lexer admits a colon only right after a name character or a string's closing quote, so
`0 :` never reaches here, and reads `-0:` as the bare word `-0`, a named label). A quoted label is
the string's name, refused when `Lexer.quotedBad` refuses it as a quoted name: empty or with a NUL
(`llvm-as` 24.0.0git reads `"":` as the next unnamed block and refuses a NUL), or all digits
(`"5":` is the block named `5` to LLVM, not the numbered `5:`). The caller numbers a label by
`define`'s rule, so `"1_2":` is a named block and moves no counter. A quoted label of name
characters only is recorded with the bare word the printer writes for it (`spellAs`: `"1_2":` is
printed `1_2:`, `Printer.labelName`). -/
private def label? : P (Option String) := do
  if (← peekAt 1) == .punct ':' then
    match ← peek with
    | .int (.ofNat n) => match Lexer.sigName '%' n with
      | .ok l => bump; bump; return some l
      | .error e => fail e
    | .kw k => bump; bump; return some k
    | .str k => match Lexer.quotedBad k with
      | none =>
        if k.toUTF8.data.all Lexer.isNameChar then spellAs (.kw k)
        bump; bump; return some k
      | some e => fail e
    | _ => return none
  return none

/-! ## Functions, globals and metadata -/

/-- Linkage, visibility and similar keywords that precede a function's or global's body. -/
def linkageKws : List String :=
  ["private", "internal", "external", "linkonce_odr", "weak_odr", "available_externally",
   "dso_local", "dso_preemptable", "hidden", "protected", "unnamed_addr", "local_unnamed_addr"]

/-- The kinds of keywords written before a global's type (`fn` false) or a function's calling
convention (`fn` set), in LangRef's order: "Global Variables", `@<GlobalVarName> = [Linkage]
[PreemptionSpecifier] [Visibility] [DLLStorageClass] [ThreadLocal]
[(unnamed_addr|local_unnamed_addr)]`; "Functions", `define [linkage] [PreemptionSpecifier]
[visibility] [DLLStorageClass] [cconv]`, its `(unnamed_addr|local_unnamed_addr)` written after
the parameter list (`header`). The kinds are the linkage types `private`, `internal`,
`external`, `linkonce_odr`, `weak_odr`, `available_externally`, the preemption specifiers
`dso_local`, `dso_preemptable`, the visibility styles `hidden`, `protected`, and, for a global,
`unnamed_addr`, `local_unnamed_addr`: the keywords of `linkageKws`, each in one kind. -/
def linkKinds (fn : Bool) : List (List String) :=
  [["private", "internal", "external", "linkonce_odr", "weak_odr", "available_externally"],
    ["dso_local", "dso_preemptable"], ["hidden", "protected"]] ++
  if fn then [] else [["unnamed_addr", "local_unnamed_addr"]]

/-- Why the keywords `ks` written before a function's (`fn` set) or a global's body, in order, are
not what LangRef allows, or `none`: one in no kind of `linkKinds fn` (a keyword the grammar does
not place there, such as `unnamed_addr` before a function's calling convention, or one this
library does not read, such as the linkage `weak`: this library's restriction), two of one kind,
or two out of LangRef's order (each optional and written once); or `internal` or `private` with
`hidden` or `protected` ("Visibility Styles": "A symbol with internal or private linkage must
have default visibility"). The parser refuses such keywords as it reads them, and the importer
and the start refuse a module holding them (`Module.declLinkBad`, over every function, defined or
declared, and every global) by this one definition. -/
def linkKwsBad (fn : Bool) (ks : List String) : Option String :=
  let kinds := linkKinds fn
  let rs := ks.map fun k => kinds.findIdx (·.contains k)
  let (sec, before) := if fn then ("Functions", "calling convention")
    else ("Global Variables", "type")
  if let some k := ks.find? fun k => !kinds.any (·.contains k) then
    some s!"the keyword {k} among {" ".intercalate ks}, which LangRef's grammar (\"{sec}\") does \
      not place before the {before}, or which this library does not read"
  else if !(rs.zip rs.tail).all fun (a, b) => a < b then
    some s!"the keywords {" ".intercalate ks}, two of one kind or out of order, where LangRef \
      (\"Global Variables\", \"Functions\") writes [Linkage] [PreemptionSpecifier] [Visibility] \
      ... [(unnamed_addr|local_unnamed_addr)], each at most once"
  else if ks.any (["internal", "private"].contains ·) && ks.any (["hidden", "protected"].contains ·)
  then some s!"the keywords {" ".intercalate ks}, where LangRef (\"Visibility Styles\") says \"A \
      symbol with internal or private linkage must have default visibility\""
  else none

private partial def kwsIn (ks : List String) : P (List String) := do
  match ← peek with
  | .kw k => if k ∈ ks then bump; return k :: (← kwsIn ks) else return []
  | _ => return []

/-- A parameter: type, attributes and name with its token's position, if written, else the
position after its attributes. -/
private def param : P (Ty × List Attr × ((String × Nat) ⊕ Nat)) := do
  let t ← ty
  let as ← attrs
  match ← peek with
  | .loc n => let p := (← get).pos; bump; return (t, as, .inl (n, p))
  | _ => return (t, as, .inr (← get).pos)

/-- A function header after `define` or `declare`, in LangRef's order ("Functions": `define
[linkage] [PreemptionSpecifier] [visibility] [DLLStorageClass] [cconv] [ret attrs] <ResultType>
@<FunctionName> ([argument list]) [(unnamed_addr|local_unnamed_addr)] [AddrSpace] [fn Attrs]`):
`linkage cconv retattrs T @f(params) [unnamed_addr] #n`, the keywords before the calling
convention by the function grammar (`linkKwsBad true`), so `define unnamed_addr ptx_kernel void
@k()` is refused. An `unnamed_addr` or `local_unnamed_addr` after the parameters is read and not
kept: it says that the function's address is not significant ("Functions": "If the unnamed_addr
attribute is given, the address is known to not be significant and two identical functions can be
merged"), and the semantics gives a function's name no address (an operand naming a function has
no block, `evalV`), so no run reads it. A numbered name `@n` is counted with the module's globals
and functions (`defineGlob`), and the parameters by the function's counter, a definition's and a
declaration's alike (`define`, `nextNum`: `declare void @f(i64, i64 %0)` is refused, as
`llvm-as` 24.0.0git refuses it, "argument expected to be numbered '%1' or greater"). -/
private def header (isDef : Bool) : P Func := do
  let lk ← kwsIn linkageKws
  if let some r := linkKwsBad true lk then fail s!"not well formed: {r}"
  let cc ← match ← peek with
    | .kw k => if k ∈ cconvKws then do bump; pure (some k) else pure none
    | _ => pure none
  let ra ← attrs
  let r ← ty
  let at_ := (← get).pos
  let n ← glob
  defineGlob "function" n at_
  expectP '('
  modify fun s => { s with next := 0, names := #[], index := {}, inFn := true, tailAt := none }
  let ps ← sepBy ')' param
  expectP ')'
  -- number parameters as LLVM does, advancing the counter; a declaration's unnamed ones stay
  -- unnamed (the printer writes none), a definition's are named
  let ps ← ps.mapM fun (t, as, x) => do
    let x ← match isDef, x with
      | _, .inl (n, at_) => some <$> define n at_
      | true, .inr at_ => some <$> defineNext at_ fun n => [.loc (toString n)]
      | false, .inr at_ => do
        let n ← nextNum at_
        modify fun s => { s with next := n + 1 }
        pure none
    pure { ty := t, attrs := as, name := x }
  let ua := (← get).pos
  if ← acceptKw "unnamed_addr" <||> acceptKw "local_unnamed_addr" then
    modify fun s => { s with drop := s.drop.push ua }
  let g ← match ← peek with
    | .attrRef k => do bump; pure (some k)
    | _ => pure none
  return { linkage := lk, cconv := cc, retAttrs := ra, ret := r, name := n, params := ps,
           group := g, names := #[], blocks := #[] }

/-- Function `f` with the current function's local names; ends the function. -/
private def close (f : Func) : P Func := do
  let s ← get
  set { s with inFn := false }
  return { f with names := s.names }

/-- A function definition after `define`. -/
private partial def definition : P Func := do
  let f ← header true
  expectP '{'
  let rec blocks (acc : Array Block) : P (Array Block) := do
    if ← acceptP '}' then return acc
    let pos := (← get).pos
    let l ← match ← label? with
      | some l => define l pos
      | none => defineNext pos fun n => [.int n, .punct ':']
    blocks (acc.push (← block l))
  let bs ← blocks #[]
  if bs.isEmpty then fail "function definition without blocks"
  -- LangRef, "'call' Instruction": the `tail` marker implies "that the callee does not access
  -- any value derived from the caller's stack frame", whose values are "allocas, va_args, and
  -- byval arguments" and the frame's address; a function with no `alloca` and no `byval`
  -- parameter has none (the subset has no varargs and no intrinsic that gives a frame address),
  -- so the marker promises nothing there, and is refused elsewhere
  if let some p := (← get).tailAt then
    if f.params.any (·.attrs.any (· matches .ty "byval" _)) ||
        bs.any (·.stmts.any (·.inst matches .alloca ..)) then
      failAt p "unsupported tail call in a function with an alloca or a byval parameter (LangRef, \
        \"'call' Instruction\": the marker implies \"that the callee does not access any value \
        derived from the caller's stack frame\", which this library does not check)"
  close { f with blocks := bs }

/-- A global variable after `@name =`. -/
private def global (n : String) : P Global := do
  let lk ← kwsIn linkageKws
  if let some r := linkKwsBad false lk then fail s!"not well formed: {r}"
  let a ← if (← acceptKw "addrspace") then do
      expectP '('; let a ← space; expectP ')'; pure a
    else pure 0
  let c ← if ← acceptKw "constant" then pure true else do expectKw "global"; pure false
  let t ← ty
  let init ← if (← peek) == .punct ',' || (← peek) == .eof || "external" ∈ lk then pure none
    else some <$> valueAt t
  let al ← align? s!"global @{n}"
  return { name := n, linkage := lk, addrSpace := a, isConst := c, ty := t, init, align := al }

/-- Metadata operands. -/
partial def md : P MD := do
  match ← peek with
  | .mdId n => bump; return .ref n
  | .mdStr s => bump; return .str s
  | .punct '!' => bump; expectP '{'; let ops ← sepBy '}' md; expectP '}'; return .node ops
  | t => if startsTy t then return .val (← tvalue) else unsupported "metadata"

/-- A whole module. First, a global name `@__nvvm_reflect` or `@__nvvm_reflect_ocl` anywhere in
the text (a definition's or a declaration's name, a callee, an operand) is refused at the first
line that names it: LLVM 15.0.7's NVVMReflect pass (llvm/lib/Target/NVPTX/NVVMReflect.cpp) replaces
each call of a function of either name by an integer it computes from its string argument, the
module flag "nvvm-reflect-ftz" and the target, whatever the function's body, while LangRef
("Intrinsic Functions") reserves only the prefix `llvm.`, so a module may define the function,
and the semantics would run its body. Each `target datalayout` string is checked as it is read
(`Sem.Layout.parse`, refused at its line), and the last is the module's: LLVM 15's `llvm-as`
refuses an invalid directive followed by a valid one, and keeps the last of two valid ones. An
attribute group with no attributes is refused at its line, as LLVM's parser refuses it
("attribute group has no attributes"). Last, each attribute group written after a call's
arguments is refused unless the module defines it with `nounwind` and `convergent` only, at the
group's token. -/
partial def top : P Module := do
  -- the NVVMReflect pass's names, wherever the text names a global
  let hook := (← get).toks.zipIdx.findSome? fun (t, i) => match t.tok with
    | .glob n => if n == "__nvvm_reflect" || n == "__nvvm_reflect_ocl" then some (n, i) else none
    | _ => none
  if let some (n, p) := hook then
    failAt p s!"unsupported global name '@{n}': LLVM 15.0.7's NVVMReflect pass \
      (llvm/lib/Target/NVPTX/NVVMReflect.cpp) replaces each call of a function of this name by a \
      constant it computes from the argument, the module flag \"nvvm-reflect-ftz\" and the \
      target, whatever the function's body, while LangRef (\"Intrinsic Functions\") reserves \
      only the prefix llvm.; this library refuses the name as a definition, a declaration, a \
      callee and an operand"
  let rec /-- The rest of the file, read into the module `m` so far. -/
    go (m : Module) : P Module := do
    match ← peek with
    | .eof => return m
    | .kw "source_filename" => bump; expectP '='; go { m with sourceFilename := some (← str) }
    | .kw "target" =>
      bump
      if ← acceptKw "datalayout" then
        expectP '='
        let p := (← get).pos
        let l ← str
        -- every directive is checked as it is read, at its line; the last is the module's
        if let .error e := Sem.Layout.parse l then failAt p e
        go { m with datalayout := some l }
      else if ← acceptKw "triple" then expectP '='; go { m with triple := some (← str) }
      else unsupported "target field"
    | .glob n =>
      defineGlob "global" n (← get).pos
      bump; expectP '='; go { m with globals := m.globals.push (← global n) }
    | .kw "define" => bump; go { m with funcs := m.funcs.push (← definition) }
    | .kw "declare" => bump; go { m with funcs := m.funcs.push (← close (← header false)) }
    | .kw "attributes" =>
      let p := (← get).pos
      bump
      let k ← match ← peek with
        | .attrRef k => do bump; pure k
        | _ => unsupported "attribute group"
      expectP '='; expectP '{'
      let as ← attrs
      expectP '}'
      -- LLVM's parser refuses a group with no attributes, at its `attributes` keyword
      if as.isEmpty then failAt p s!"not well formed: attribute group has no attributes (#{k})"
      go { m with attrGroups := m.attrGroups.push (k, as) }
    | .mdName n =>
      bump; expectP '='; expectP '!'; expectP '{'
      let ids ← sepBy '}' do
        match ← peek with
        | .mdId k => bump; pure k
        | _ => unsupported "named metadata operand"
      expectP '}'
      go { m with namedMD := m.namedMD.push (n, ids) }
    | .mdId k =>
      bump; expectP '='
      if (← peek) != .punct '!' then unsupported "metadata node"
      go { m with mds := m.mds.push (k, ← md) }
    | _ => unsupported "top-level entity"
  let m ← go
    { sourceFilename := none, datalayout := none, triple := none, globals := #[], funcs := #[],
      attrGroups := #[], namedMD := #[], mds := #[] }
  -- a call's attribute group: function attributes of the call (LangRef, "Attribute Groups":
  -- "an attribute group is a module-level object"; "'call' Instruction", `[fn attrs]`), each one
  -- that promises nothing the semantics breaks: `nounwind` ("This function attribute indicates
  -- that the function never raises an exception"; no run of the semantics raises one) and
  -- `convergent` (a restriction on transformations, "the call as though we're calling a
  -- convergent function"); every other one is refused
  for (k, p) in (← get).callGroups do
    match m.attrGroups.toList.lookup k with
    | none => failAt p s!"call attribute group #{k}, which the module does not define"
    | some as =>
      if let some a := as.find? (!· matches .flag "nounwind" | .flag "convergent") then
        let n := match a with
          | .flag n | .int n _ | .ty n _ | .args n _ | .str n _ => n
          | .range .. => "range"
        failAt p s!"unsupported call attribute {n} in group #{k} (this library reads only \
          nounwind and convergent at a call)"
  return m

end Parser

/-- The first element of `xs` (in order) equal, by `compare`, to an element before it, or `none`:
one pass that keeps the set of the elements seen (a `Std.TreeSet`, logarithmic per element). The
importer's and the start's checks of repeated names use it (`Module.twice`, `Module.mdBad`,
`Func.loadMdBad`). -/
def firstDup {α : Type} [Ord α] (xs : List α) : Option α :=
  (xs.foldl (init := (({} : Std.TreeSet α), (none : Option α))) fun (seen, r) x =>
    (seen.insert x, r <|> if seen.contains x then some x else none)).2

/-- The names of module `m`'s globals and functions, in the order the printer writes them: the
globals, then the functions. -/
def Module.globNames (m : Module) : List String :=
  m.globals.toList.map (·.name) ++ m.funcs.toList.map (·.name)

/-- A name `m` defines twice (the semantics looks names up and would take the first): a global
or function `@x`, a metadata node `!n`, or, in one function, a parameter, block label or result
`%x`, which LLVM refuses (LangRef, "Identifiers"); an attribute group `#n`, which LLVM's parser
accepts, keeping the last definition (`Module.groupsBad` too); or a named metadata `!name`, whose
repetition LLVM's parser accepts, appending the operands of the later definitions to the first's;
this library refuses each. For a module built otherwise, the importer refuses a global or function
name twice, a numbered local name not above the one before it and a local name twice
(`Module.namesBad`), and it and the start refuse a group, a node or a named metadata
defined twice (`Module.groupsBad`, `Module.mdBad`). -/
def Module.twice (m : Module) : Option String :=
  firstDup (m.globNames.map ("@" ++ ·) ++ m.attrGroups.toList.map (s!"#{·.1}") ++
    m.mds.toList.map (s!"!{·.1}") ++ m.namedMD.toList.map (s!"!{·.1}")) <|>
  m.funcs.findSome? fun f => (firstDup (f.params.filterMap (·.name) ++
    f.blocks.toList.flatMap fun b => b.label :: b.stmts.toList.filterMap (·.res))).map
      fun i => s!"%{f.names.getD i ""} in @{f.name}"

/-- The tokens `toks` with the tokens of `ins` put in, each list before the token at its position
(in the order of `ins`, by position), at that token's line. -/
def splice (toks : Array Token) (ins : Array (Nat × List Tok)) (drop : Array Nat := #[]) :
    Array Token := Id.run do
  let gone : Std.HashSet Nat := Std.HashSet.ofArray drop
  let mut out : Array Token := #[]
  let mut k := 0
  for (t, i) in toks.zipIdx do
    while h : k < ins.size do
      if ins[k].1 == i then
        out := ins[k].2.foldl (fun o x => o.push ⟨x, t.line⟩) out
        k := k + 1
      else break
    unless gone.contains i do out := out.push t
  return out

/-- The tokens `toks` with the token at each position of `sp` replaced by the token given there,
at its line. -/
def respell (toks : Array Token) (sp : Array (Nat × Tok)) : Array Token :=
  sp.foldl (fun ts (i, t) => ts.modify i fun x => { x with tok := t }) toks

/-- Parse a module from its text, with the text's tokens normalized at the positions the parser
reports: each token the printer writes in another spelling replaced by the printer's token
(`St.spell`, `respell`: an `i1` operand `1` or `0` by `true` or `false`, a `switch` case
`zeroinitializer` by `0`, or by `false` at `i1`), then the tokens of the names the parser gives to
unnamed parameters, blocks and results put in where LLVM's printer writes them (`St.implicit`,
`splice`), and the tokens the parser reads and does not keep left out (`St.drop`, `splice`: a
call's `tail` marker, a call's attribute group `#n`, a function's `unnamed_addr` or
`local_unnamed_addr`). Those are the only changes to the tokens: a numbered name is already the
lexer's token by value (`Lexer.numName`), and a minus sign and digits after a sigil (`%-0`) or
before a label's colon (`-0:`) is the lexer's token of the name of those characters, never of a
number, so it needs no change. Errors name the refused construct and its line, but two: a name
defined twice (`Module.twice`, a check of the whole module, which names the name) and trailing
tokens (a guard: `Parser.top` reads to the end of the file, so it leaves none). -/
def parseTokens (s : ByteArray) : Except String (Module × Array Token) := do
  let toks ← lex s
  let (m, st) ← Parser.top.run { toks }
  if st.pos + 1 != toks.size then throw "trailing tokens"
  if let some n := m.twice then throw s!"'{n}' defined twice"
  return (m, splice (respell toks st.spell) st.implicit st.drop)

/-- Parse a module from its text (`parseTokens`). Errors name the refused construct and its
line. -/
def parse (s : ByteArray) : Except String Module := (·.1) <$> parseTokens s

end MojoProof.LLVM
