import MojoProof.LLVM.Parser

/-!
# LLVM IR printer

Prints a `MojoProof.LLVM.Module` as textual LLVM IR in LLVM's layout: `i1` constants as `true` and
`false`, every name (an unnamed result, parameter or block, the entry block included, with the
number the parser gave it), numbered names as the decimal of their number, names that are not valid
unquoted identifiers quoted, and strings escaped as LLVM escapes them. A local is printed with its
name in the function's table (`Func.names`); a local the table lacks prints as `%""`, which does not
lex, so `printDiff` reports it. The text is not byte-equal to the compiler's output, but it has the
same tokens (comments and whitespace are not tokens) once the names LLVM leaves out are put in
(`parseTokens`), and `parse (print m) = m`: the test runner checks both on every corpus file, and
`mojo_import` checks the first on every file it imports (`printDiff`).

This module is executable code with no theorems; its correctness is trusted (docs/TRUST.md, T4).
-/

namespace MojoProof.LLVM

namespace Printer

private def hexDigit (n : Nat) : Char :=
  if n < 10 then Char.ofNat (48 + n) else Char.ofNat (55 + n)

/-- A string literal body, escaped: printable ASCII other than `"` and `\` as is, every other byte
as `\XX`. -/
def escape (s : String) : String :=
  s.toUTF8.foldl (init := "") fun acc b =>
    if b ≥ 32 && b < 127 && b != 34 && b != 92 then acc.push (Char.ofNat b.toNat)
    else (acc.push '\\').push (hexDigit (b.toNat / 16)) |>.push (hexDigit (b.toNat % 16))

/-- A quoted string literal. -/
def quote (s : String) : String := "\"" ++ escape s ++ "\""

/-- A name after its sigil, quoted exactly when the unquoted form would not lex back to it
(`LLLexer`'s rule): unquoted when it is all digits (a numbered value) or a run of name characters
`[-a-zA-Z$._0-9]` not starting with a digit (so `-0` prints as `%-0`, the name `%"-0"` reads as),
else quoted. -/
def name (s : String) : String :=
  let bs := s.toUTF8
  let ok := bs.size > 0 &&
    (bs.data.all Lexer.isDigit || (!Lexer.isDigit bs[0]! && bs.data.all Lexer.isNameChar))
  if ok then s else quote s

/-- A metadata name after its `!` (a named metadata or an attachment kind), each byte that would
not lex back as itself escaped as `\XX` (LLVM's `printMetadataIdentifier`): the first byte as is
when it is a letter or one of `-$._`, every later byte as is when it is a name character
`[-a-zA-Z$._0-9]`, every other byte (a leading digit, `\`, a space, ...) as `\XX`, which the
lexer reads back to that byte (LangRef, "Named Metadata": "\"\xx\" type escapes are still
valid"). -/
def mdName (s : String) : String :=
  let bs := s.toUTF8
  (List.range bs.size).foldl (init := "") fun acc i =>
    let b := bs[i]!
    if Lexer.isNameChar b && (0 < i || !Lexer.isDigit b) then acc.push (Char.ofNat b.toNat)
    else (acc.push '\\').push (hexDigit (b.toNat / 16)) |>.push (hexDigit (b.toNat % 16))

/-- A block's label before its colon, unquoted exactly when it lexes back as that label: a
nonempty run of name characters `[-a-zA-Z$._0-9]` (`LLLexer` reads such a run right before a
colon as a label, so `-0:` and `1a:` are the blocks `%-0` and `%"1a"`), else quoted. -/
def labelName (s : String) : String :=
  let bs := s.toUTF8
  if bs.size > 0 && bs.data.all Lexer.isNameChar then s else quote s

/-- Hexadecimal digits of `n`, at least `w` of them. -/
def hex (w n : Nat) : String :=
  let ds := (Nat.toDigits 16 n).map Char.toUpper
  String.ofList (List.replicate (w - ds.length) '0' ++ ds)

/-- A float literal. Decimal exponents get a sign and at least two digits, as LLVM writes them; a
named special is written as it was read (`+inf`, `-qnan`). -/
def floatLit : FloatLit → String
  | .dec neg i f e =>
    let ed := toString e.natAbs
    (if neg then "-" else "") ++ i ++ "." ++ f ++ "e" ++ (if e < 0 then "-" else "+") ++
      (if ed.length < 2 then "0" ++ ed else ed)
  | .hex p bits =>
    let w := match p with | "" => 16 | "K" => 20 | "L" | "M" => 32 | _ => 4
    "0x" ++ p ++ hex w bits
  | .bits n b => "f0x" ++ hex n b
  | .special neg nan => (if neg then "-" else "+") ++ (if nan then "qnan" else "inf")

private def floatTy : FloatTy → String
  | .half => "half" | .bfloat => "bfloat" | .float => "float" | .double => "double"

/-- Types. -/
def ty : Ty → String
  | .void => "void"
  | .int w => s!"i{w}"
  | .fp t => floatTy t
  | .ptr 0 => "ptr"
  | .ptr a => s!"ptr addrspace({a})"
  | .vec n t => s!"<{n} x {ty t}>"
  | .arr n t => s!"[{n} x {ty t}]"
  | .struct [] => "{}"
  | .struct fs => "{ " ++ ", ".intercalate (fs.map ty) ++ " }"
  | .label => "label"
  | .metadata => "metadata"

/-- The keyword of a cast. -/
def castOp : CastOp → String
  | .trunc => "trunc" | .zext => "zext" | .sext => "sext" | .fptrunc => "fptrunc"
  | .fpext => "fpext" | .fptoui => "fptoui" | .fptosi => "fptosi" | .uitofp => "uitofp"
  | .sitofp => "sitofp" | .ptrtoint => "ptrtoint" | .inttoptr => "inttoptr"
  | .bitcast => "bitcast" | .addrspacecast => "addrspacecast" | .zextNneg => "zext nneg"
  | .uitofpNneg => "uitofp nneg"

/-- Keywords followed by a space, for flag sets. -/
private def kws (xs : List (Bool × String)) : String :=
  String.join (xs.filterMap fun (b, k) => if b then some (k ++ " ") else none)

private def gepFlags (f : GepFlags) : String :=
  kws [(f.inbounds, "inbounds"), (f.nusw, "nusw"), (f.nuw, "nuw")]

/-- `true` or `false` for an `i1` constant, as LLVM writes them. -/
private def bool? : Ty → Value → Option String
  | .int 1, .int 1 => some "true"
  | .int 1, .int 0 => some "false"
  | _, _ => none

/-- Local `i` of a function with local names `ns`. -/
private def lname (ns : Array String) (i : Nat) : String := "%" ++ name (ns.getD i "")

mutual
  /-- Operands, in a function with local names `ns`. -/
  def value (ns : Array String) : Value → String
    | .loc i => lname ns i
    | .glob s => "@" ++ name s
    | .int v => toString v
    | .float l => floatLit l
    | .null => "null"
    | .undef => "undef"
    | .poison => "poison"
    | .zero => "zeroinitializer"
    | .vec es => "<" ++ tvalues ns es ++ ">"
    | .arr es => "[" ++ tvalues ns es ++ "]"
    | .struct [] => "{}"
    | .struct es => "{ " ++ tvalues ns es ++ " }"
    | .splat e => "splat (" ++ tvalue ns e ++ ")"
    | .gep f src b idx =>
      "getelementptr " ++ gepFlags f ++ "(" ++ ty src ++ ", " ++ tvalue ns b ++
        (if idx.isEmpty then "" else ", " ++ tvalues ns idx) ++ ")"
    | .cast op v t => castOp op ++ " (" ++ tvalue ns v ++ " to " ++ ty t ++ ")"

  /-- A typed operand. -/
  def tvalue (ns : Array String) : TValue → String
    | .mk t v => ty t ++ " " ++ (bool? t v).getD (value ns v)

  /-- Comma-separated typed operands. -/
  def tvalues (ns : Array String) : List TValue → String
    | [] => ""
    | [e] => tvalue ns e
    | e :: es => tvalue ns e ++ ", " ++ tvalues ns es
end

/-- Attributes; a string attribute of empty value as its key alone (`"nvvm.grid_constant"`, as
the parser reads it). -/
def attr : Attr → String
  | .flag k => k
  | .int "align" n => s!"align {n}"
  | .int k n => s!"{k}({n})"
  | .ty k t => s!"{k}({ty t})"
  | .range t lo hi => s!"range({ty t} {lo}, {hi})"
  | .args k xs => k ++ "(" ++ ", ".intercalate (xs.map (": ".intercalate ·)) ++ ")"
  | .str k "" => quote k
  | .str k v => quote k ++ "=" ++ quote v

/-- The nonempty strings of `xs`, separated by spaces. -/
def words (xs : List String) : String := " ".intercalate (xs.filter (· ≠ ""))

/-- Attributes, separated by spaces. -/
def attrs (as : List Attr) : String := words (as.map attr)

private def binOp : BinOp → String
  | .add => "add" | .sub => "sub" | .mul => "mul" | .udiv => "udiv" | .sdiv => "sdiv"
  | .urem => "urem" | .srem => "srem" | .shl => "shl" | .lshr => "lshr" | .ashr => "ashr"
  | .and => "and" | .or => "or" | .xor => "xor"

private def fbinOp : FBinOp → String
  | .fadd => "fadd" | .fsub => "fsub" | .fmul => "fmul" | .fdiv => "fdiv" | .frem => "frem"

private def icmp : ICmp → String
  | .eq => "eq" | .ne => "ne" | .ugt => "ugt" | .uge => "uge" | .ult => "ult" | .ule => "ule"
  | .sgt => "sgt" | .sge => "sge" | .slt => "slt" | .sle => "sle"

private def fcmp : FCmp → String
  | .false => "false" | .oeq => "oeq" | .ogt => "ogt" | .oge => "oge" | .olt => "olt"
  | .ole => "ole" | .one => "one" | .ord => "ord" | .ueq => "ueq" | .ugt => "ugt"
  | .uge => "uge" | .ult => "ult" | .ule => "ule" | .une => "une" | .uno => "uno"
  | .true => "true"

private def rmwOp : RmwOp → String
  | .xchg => "xchg" | .add => "add" | .sub => "sub" | .and => "and" | .nand => "nand"
  | .or => "or" | .xor => "xor" | .max => "max" | .min => "min" | .umax => "umax"
  | .umin => "umin" | .fadd => "fadd" | .fsub => "fsub" | .fmax => "fmax" | .fmin => "fmin"

private def ordering : Ordering → String
  | .monotonic => "monotonic" | .acquire => "acquire" | .release => "release"
  | .acqRel => "acq_rel" | .seqCst => "seq_cst" | .unordered => "unordered"

private def intFlags (f : IntFlags) : String :=
  kws [(f.nuw, "nuw"), (f.nsw, "nsw"), (f.exact, "exact"), (f.disjoint, "disjoint")]

/-- Fast-math flags: `fast` when all seven are set. -/
private def fastMath (f : FastMath) : String :=
  if f == ⟨true, true, true, true, true, true, true⟩ then "fast "
  else kws [(f.reassoc, "reassoc"), (f.nnan, "nnan"), (f.ninf, "ninf"), (f.nsz, "nsz"),
    (f.arcp, "arcp"), (f.contract, "contract"), (f.afn, "afn")]

/-- A written `syncscope`, with the space before it, or nothing. -/
private def scope : Option String → String
  | some s => s!" syncscope({quote s})"
  | none => ""

private def align : Option Nat → String
  | some n => s!", align {n}"
  | none => ""

private def idx (is : List Nat) : String := String.join (is.map (s!", {·}"))

private def label (ns : Array String) (l : Nat) : String := "label " ++ lname ns l

/-- An operand of type `t`. -/
def valueAt (ns : Array String) (t : Ty) (v : Value) : String := (bool? t v).getD (value ns v)

/-- Instructions, in a function with local names `ns`. -/
def inst (ns : Array String) : Inst → String
  | .bin op f t a b => s!"{binOp op} {intFlags f}{ty t} {valueAt ns t a}, {valueAt ns t b}"
  | .fbin op f t a b => s!"{fbinOp op} {fastMath f}{ty t} {value ns a}, {value ns b}"
  | .fneg f a => s!"fneg {fastMath f}{tvalue ns a}"
  | .icmp p t a b => s!"icmp {icmp p} {ty t} {valueAt ns t a}, {valueAt ns t b}"
  | .fcmp f p t a b => s!"fcmp {fastMath f}{fcmp p} {ty t} {value ns a}, {value ns b}"
  | .cast op a t => s!"{castOp op} {tvalue ns a} to {ty t}"
  | .select f c a b => s!"select {fastMath f}{tvalue ns c}, {tvalue ns a}, {tvalue ns b}"
  | .phi t inc =>
    s!"phi {ty t} " ++
      ", ".intercalate (inc.map fun (v, l) => s!"[ {valueAt ns t v}, {lname ns l} ]")
  | .alloca t n a =>
    s!"alloca {ty t}" ++ (match n with | some n => ", " ++ tvalue ns n | none => "") ++ align a
  | .load v t p a => s!"load {kws [(v, "volatile")]}{ty t}, {tvalue ns p}{align a}"
  | .store v x p a => s!"store {kws [(v, "volatile")]}{tvalue ns x}, {tvalue ns p}{align a}"
  | .gep f src b is => s!"getelementptr {gepFlags f}{ty src}, " ++ tvalues ns (b :: is)
  | .extractvalue a is => s!"extractvalue {tvalue ns a}{idx is}"
  | .insertvalue a e is => s!"insertvalue {tvalue ns a}, {tvalue ns e}{idx is}"
  | .extractelement v i => s!"extractelement {tvalue ns v}, {tvalue ns i}"
  | .insertelement v e i => s!"insertelement {tvalue ns v}, {tvalue ns e}, {tvalue ns i}"
  | .shufflevector a b m => s!"shufflevector {tvalue ns a}, {tvalue ns b}, {tvalue ns m}"
  | .call f r c as =>
    let callee := match c with
      | .fn n => "@" ++ name n
      | .asm se t k => "asm " ++ kws [(se, "sideeffect")] ++ quote t ++ ", " ++ quote k
    s!"call {fastMath f}{ty r} {callee}(" ++
      ", ".intercalate (as.map fun (.mk t v, a) => words [ty t, attrs a, valueAt ns t v]) ++ ")"
  | .atomicrmw v op p x sc o a =>
    s!"atomicrmw {kws [(v, "volatile")]}{rmwOp op} {tvalue ns p}, {tvalue ns x}{scope sc} " ++
      s!"{ordering o}{align a}"
  | .fence sc o => s!"fence{scope sc} {ordering o}"
  | .loadAtomic v t p sc o a =>
    s!"load atomic {kws [(v, "volatile")]}{ty t}, {tvalue ns p}{scope sc} {ordering o}" ++
      align (some a)
  | .storeAtomic v x p sc o a =>
    s!"store atomic {kws [(v, "volatile")]}{tvalue ns x}, {tvalue ns p}{scope sc} {ordering o}" ++
      align (some a)

/-- A statement: result, instruction, metadata attachments. -/
def stmt (ns : Array String) (s : Stmt) : String :=
  (match s.res with | some r => s!"{lname ns r} = " | none => "") ++ inst ns s.inst ++
    String.join (s.md.map fun (k, n) => s!", !{mdName k} !{n}")

/-- Terminators. -/
def term (ns : Array String) : Term → String
  | .ret none => "ret void"
  | .ret (some v) => "ret " ++ tvalue ns v
  | .br l => "br " ++ label ns l
  | .condBr c t f => s!"br i1 {valueAt ns (.int 1) c}, {label ns t}, {label ns f}"
  | .switch t v d cs =>
    s!"switch {ty t} {valueAt ns t v}, {label ns d} [" ++
      String.join (cs.map fun (c, l) => s!"\n    {ty t} {valueAt ns t (.int c)}, {label ns l}") ++
      "\n  ]"
  | .unreachable => "unreachable"

/-- A basic block, with its label (an entry block's numbered label included, which LLVM's printer
leaves out and `parseTokens` puts in). -/
def block (ns : Array String) (b : Block) : String :=
  labelName (ns.getD b.label "") ++ ":\n" ++
    String.join (b.stmts.toList.map fun s => "  " ++ stmt ns s ++ "\n") ++ "  " ++
    term ns b.term ++ "\n"

/-- A function definition or declaration. -/
def func (f : Func) : String :=
  let params := ", ".intercalate <| f.params.map fun p =>
    words [ty p.ty, attrs p.attrs, (p.name.map (lname f.names)).getD ""]
  let head := words (f.linkage ++ f.cconv.toList ++
    [attrs f.retAttrs, ty f.ret, "@" ++ name f.name ++ "(" ++ params ++ ")"] ++
    f.group.toList.map (s!"#{·}"))
  if f.blocks.isEmpty then "declare " ++ head ++ "\n"
  else "define " ++ head ++ " {\n" ++
    "\n".intercalate (f.blocks.toList.map (block f.names)) ++ "}\n"

/-- A global variable. -/
def global (g : Global) : String :=
  "@" ++ name g.name ++ " = " ++ String.join (g.linkage.map (· ++ " ")) ++
    (if g.addrSpace = 0 then "" else s!"addrspace({g.addrSpace}) ") ++
    (if g.isConst then "constant " else "global ") ++ ty g.ty ++
    (match g.init with | some v => " " ++ valueAt #[] g.ty v | none => "") ++ align g.align ++
    "\n"

/-- Metadata operands. -/
def md : MD → String
  | .ref n => s!"!{n}"
  | .str s => "!" ++ quote s
  | .val v => tvalue #[] v
  | .node ops => "!{" ++ ", ".intercalate (ops.map md) ++ "}"

end Printer

open Printer in
/-- Print a module as textual LLVM IR. -/
def print (m : Module) : String :=
  let field (k : String) (v : Option String) := (v.map (s!"{k} = {quote ·}\n")).getD ""
  let hdr := field "source_filename" m.sourceFilename ++ field "target datalayout" m.datalayout ++
    field "target triple" m.triple
  let sec (xs : List String) (sep := "") := if xs.isEmpty then "" else "\n" ++ sep.intercalate xs
  hdr ++ sec (m.globals.toList.map global) ++ sec (m.funcs.toList.map func) "\n" ++
    sec (m.attrGroups.toList.map fun (k, as) => s!"attributes #{k} = \{ {attrs as} }\n") ++
    sec (m.namedMD.toList.map fun (n, ids) =>
      s!"!{mdName n} = !\{" ++ ", ".intercalate (ids.map (s!"!{·}")) ++ "}\n") ++
    sec (m.mds.toList.map fun (k, d) => s!"!{k} = {md d}\n")

/-- The line of `text` at which its tokens and those of `print m` first differ, if they do (line 0
when either does not lex or `text` does not parse, or when `text` ends first). The tokens of
`text` are its normalized ones (`parseTokens`), at the positions the parser reports: each token
the printer writes in another spelling replaced by the printer's token (`Parser.St.spell`: an
`i1` operand `1` or `0` by `true` or `false`, a `switch` case `zeroinitializer` by `0`, or by
`false` at `i1`), and the names the parser gives to unnamed results, parameters and blocks, by
LLVM's counter, put in as the printer writes them (`%n = `, `%n`, `n:`), and each token the
parser reads and does not keep left out (`Parser.St.drop`: a call's `tail` marker, a call's
attribute group `#n`, a function's `unnamed_addr` or `local_unnamed_addr`). Those are the three
normalizations, and the printed tokens are compared as they are: a numbered name is the lexer's
token, which keeps the decimal of the number (`Lexer.numName`: `%00`, `@00` and the label `01:`
are `%0`, `@0` and `1:`), and a minus sign and digits after a sigil or before a label's colon
(`%-0`, `%"-0"`, `-0:`) is the name of those characters, never the number of its digits. Every other token, a numbered name of another number included, must be the
printed one. -/
def printDiff (text : ByteArray) (m : Module) : Option Nat :=
  match parseTokens text, lex (print m).toUTF8 with
  | .ok (_, a), .ok b =>
    (List.range (max a.size b.size)).find? (fun i => a[i]?.map (·.tok) != b[i]?.map (·.tok))
      |>.map fun i => (a[i]?.map (·.line)).getD 0
  | _, _ => some 0

end MojoProof.LLVM
