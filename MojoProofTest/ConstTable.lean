import MojoProofTest.CastSpace
import MojoProofTest.StartDecls
import MojoProofTest.SymStatic

/-!
# Constant spellings against types

A table, generated over two lists, of what the importer and the start do with each constant
spelling the lexer and parser take (`spellings`: decimal and hex integers, `true` and `false`,
`null`, `none`, `undef`, `poison`, `zeroinitializer`, decimal floats, each hex float form, the
named specials, `c"…"` strings, array, vector and struct constants, `splat`, constant
expressions, global and function references, metadata nodes and strings) at a type of each class
(`types`: integers, each float type, `ptr`, a vector, an array, a struct, `label`, `metadata`,
`void`), against what LangRef allows (`lang`, read from "Simple Constants", "Complex Constants",
"Global Variable and Function Addresses", "Undefined Values", "Poison Values", "Constant
Expressions" and "Metadata"). Each cell tries the spelling as a `store`'s value and as a
metadata node's typed operand, each at import (`importBytes`) and at the start (`Func.check` of
the kernel after `parse`), and as a global's initializer at import: `+` if LangRef and all five
accept, `.` if LangRef and all five refuse, `B` if LangRef refuses and one accepts, `r` if
LangRef accepts and one refuses. A global's initializer is not tried at the start in the table:
`Func.check` refuses an initializer by the importer's rule (`Module.initBad`), so it refuses
`@h = internal global half 1` as the importer does (checked below); besides, a valid launch
refuses every global with an initializer other than `undef`, a constant of every type (`shared`:
"initialized global"), so no run at a valid launch reads such a constant.

The table has no `B` (checked below); its `r` cells are this library's restrictions, each refused
with a named reason, and listed by `disagreements`: a C99 hex float (`0x1.8p1`), a NaN with a
payload (`+nan(0x1)`), a `c"…"` string and the constant expression `add`. The `u0x`/`s0x` hex
integers and a float with a leading `+` are read, as `llvm-as` reads them. LangRef's text is
read where LLVM's assembler is wider: a legacy
`0x` float is a `float` or `double` ("Simple Constants"), `0xH` is `half` and `0xR` is `bfloat`,
where `llvm-as` (LLVM 15 and 24) also converts them at the other 16-bit types; `zext` is no
constant expression in LangRef (LLVM 24 refuses it too). An integer spelling wider than its type
(`i8 256`) is accepted and truncated, as `llvm-as` does; LangRef says nothing on it. A `switch`
case is read as an operand at the condition's type, so `i1 true` there is accepted as `i1 1` is,
and `i1 zeroinitializer` as `i1 0` (`Value.intConst`). `mojo_import`'s round trip (`printDiff`)
compares the text's tokens respelled where the parser reports that the printer writes another
spelling (`Parser.St.spell`: a case `zeroinitializer` as `0`, or `false` at `i1`; an `i1` operand
`1` or `0` as `true` or `false`), so `i8 zeroinitializer`, which prints `i8 0`, passes it, and so
do `br i1 1`, `store i1 1` and a global `i1 1`; a token at no such position keeps its spelling, so a
`zeroinitializer` in a `phi`'s brackets that the module prints as `0` is found, in a block named
`switch` too (`roundTripMsg`, `roundTripOf`). A string literal's `\` that starts no escape is the
byte `\`, as LLVM's lexer keeps it (`!"s\zz"` is `s\zz`, at import, at the start and through the
round trip).
-/

namespace MojoProofTest.ConstTable

open MojoProof MojoProof.LLVM MojoProof.Sem
open MojoProofTest.CastSpace (spaceKernel)
open MojoProofTest.StartDecls (importMsg)
open MojoProofTest.SymStatic (parsedFnMsg)

/-- The constant spellings the table tries. -/
def spellings : List String :=
  ["1", "-1", "0", "u0x1", "s0x1", "true", "false", "null", "none", "undef", "poison",
   "zeroinitializer", "1.0", "+1.0", "-0.0", "1.0e1", "1e1", "0x1.8p1", "0x3FF0000000000000",
   "0xH3C00", "0xR3F80", "0xK3FFF8000000000000000", "f0x3C00", "f0x3C", "f0x3F800000",
   "f0x3FF0000000000000", "+inf", "-qnan", "+nan(0x1)", "c\"ab\"", "c\"abc\"", "[i8 1, i8 2]",
   "[i8 1]", "[i32 1, i32 2]", "<i8 1, i8 2>", "<i8 1, i8 2, i8 3>", "splat (i8 1)", "{ i8 1 }",
   "{ i8 1, i8 2 }", "trunc (i32 257 to i8)", "zext (i8 1 to i32)", "add (i8 1, i8 2)",
   "ptrtoint (ptr @g to i64)", "inttoptr (i64 0 to ptr)", "bitcast (i32 1 to float)",
   "getelementptr (i8, ptr @g, i64 1)", "@g", "@k", "!0", "!\"s\""]

/-- The types the table tries, one or more of each class. -/
def types : List String :=
  ["i1", "i8", "i32", "i64", "half", "bfloat", "float", "double", "ptr", "<2 x i8>", "[2 x i8]",
   "{ i8 }", "label", "metadata", "void"]

/-- The integer types of `types`. -/
def intTys : List String := ["i1", "i8", "i32", "i64"]

/-- The float types of `types`. -/
def floatTys : List String := ["half", "bfloat", "float", "double"]

/-- Whether LangRef gives spelling `sp` a value of type `ty` as an operand: a `store`'s value, a
global's initializer or a metadata node's typed operand. `label`, `metadata` and `void` values are
no such operand. -/
def lang (sp ty : String) : Bool :=
  let value := !(["label", "metadata", "void"].contains ty)
  value && match sp with
  | "1" | "-1" | "0" | "u0x1" | "s0x1" => intTys.contains ty
  | "true" | "false" => ty == "i1"
  | "null" | "@g" | "@k" | "inttoptr (i64 0 to ptr)" | "getelementptr (i8, ptr @g, i64 1)" =>
    ty == "ptr"
  | "undef" | "poison" | "zeroinitializer" => true
  | "1.0" | "+1.0" | "-0.0" | "1.0e1" | "0x1.8p1" | "+inf" | "-qnan" | "+nan(0x1)" =>
    floatTys.contains ty
  | "0x3FF0000000000000" => ty == "float" || ty == "double"
  | "0xH3C00" => ty == "half"
  | "0xR3F80" => ty == "bfloat"
  | "f0x3C00" => ty == "half" || ty == "bfloat"
  | "f0x3F800000" => ty == "float"
  | "f0x3FF0000000000000" => ty == "double"
  | "c\"ab\"" | "[i8 1, i8 2]" => ty == "[2 x i8]"
  | "<i8 1, i8 2>" | "splat (i8 1)" => ty == "<2 x i8>"
  | "{ i8 1 }" => ty == "{ i8 }"
  | "trunc (i32 257 to i8)" | "add (i8 1, i8 2)" => ty == "i8"
  | "ptrtoint (ptr @g to i64)" => ty == "i64"
  | "bitcast (i32 1 to float)" => ty == "float"
  | _ => false

/-- The module text holding `body` in a kernel, with the global `@g`, the node `!0 = !{}` and
the lines `more`. -/
def text (body more : String) : String :=
  "@g = internal global i8 0, align 1\n" ++ spaceKernel body ++ "!0 = !{}\n" ++ more

/-- The module `text` with the global `@h` initialized by spelling `sp` at type `ty`. -/
def globalText (sp ty : String) : String := s!"@h = internal global {ty} {sp}\n" ++ text "" ""

/-- Whether the importer and the start accept spelling `sp` at type `ty`: as a `store`'s value
at import and at the start, as the initializer of a global `@h` at import, and as a metadata
node's typed operand at import and at the start. -/
def got (sp ty : String) : List Bool :=
  let st := text s!"  store {ty} {sp}, ptr addrspace(1) %0, align 8\n" ""
  let nd := text "" s!"!1 = !\{{ty} {sp}}\n"
  [importMsg st == "ok", parsedFnMsg st "k" == "ok", importMsg (globalText sp ty) == "ok",
   importMsg nd == "ok", parsedFnMsg nd "k" == "ok"]

/-- The cell of spelling `sp` at type `ty`: `+`, `.`, `B` or `r` (the module doc). -/
def cell (sp ty : String) : Char :=
  let g := got sp ty
  if lang sp ty then (if g.all id then '+' else 'r') else (if g.any id then 'B' else '.')

/-- The cells that are not `+` or `.`, each with the five answers. -/
def disagreements : List String :=
  spellings.flatMap fun sp => types.filterMap fun ty =>
    let c := cell sp ty
    if c == 'B' || c == 'r' then
      some s!"{c} {sp} @ {ty}: {(got sp ty).map fun b => if b then "ok" else "no"}"
    else none

-- No cell has the importer or the start accepting a spelling LangRef refuses.
#guard disagreements.all fun d => d.startsWith "r"

/--
info: ++++........... 1
++++........... -1
++++........... 0
++++........... u0x1
++++........... s0x1
+.............. true
+.............. false
........+...... null
............... none
++++++++++++... undef
++++++++++++... poison
++++++++++++... zeroinitializer
....++++....... 1.0
....++++....... +1.0
....++++....... -0.0
....++++....... 1.0e1
............... 1e1
....rrrr....... 0x1.8p1
......++....... 0x3FF0000000000000
....+.......... 0xH3C00
.....+......... 0xR3F80
............... 0xK3FFF8000000000000000
....++......... f0x3C00
............... f0x3C
......+........ f0x3F800000
.......+....... f0x3FF0000000000000
....++++....... +inf
....++++....... -qnan
....rrrr....... +nan(0x1)
..........r.... c"ab"
............... c"abc"
..........+.... [i8 1, i8 2]
............... [i8 1]
............... [i32 1, i32 2]
.........+..... <i8 1, i8 2>
............... <i8 1, i8 2, i8 3>
.........+..... splat (i8 1)
...........+... { i8 1 }
............... { i8 1, i8 2 }
.+............. trunc (i32 257 to i8)
............... zext (i8 1 to i32)
.r............. add (i8 1, i8 2)
...+........... ptrtoint (ptr @g to i64)
........+...... inttoptr (i64 0 to ptr)
......+........ bitcast (i32 1 to float)
........+...... getelementptr (i8, ptr @g, i64 1)
........+...... @g
........+...... @k
............... !0
............... !"s"
-/
#guard_msgs in
#eval do
  for sp in spellings do IO.println s!"{String.ofList (types.map (cell sp))} {sp}"

/--
info: ["r 0x1.8p1 @ half: [no, no, no, no, no]", "r 0x1.8p1 @ bfloat: [no, no, no, no, no]",
  "r 0x1.8p1 @ float: [no, no, no, no, no]", "r 0x1.8p1 @ double: [no, no, no, no, no]",
  "r +nan(0x1) @ half: [no, no, no, no, no]", "r +nan(0x1) @ bfloat: [no, no, no, no, no]",
  "r +nan(0x1) @ float: [no, no, no, no, no]", "r +nan(0x1) @ double: [no, no, no, no, no]",
  "r c\"ab\" @ [2 x i8]: [no, no, no, no, no]", "r add (i8 1, i8 2) @ i8: [no, no, no, no, no]"]
-/
#guard_msgs (whitespace := lax) in
#eval disagreements

-- A global's initializer at the start: `Func.check` refuses `half 1`, as the import does.
/--
info: ["unsupported: type mismatch in the initializer of global '@h': the integer constant 1
  written at type half",
  "type mismatch in the initializer of global '@h': the integer constant 1 written at type half"]
-/
#guard_msgs (whitespace := lax) in
#eval [parsedFnMsg (globalText "1" "half") "k", importMsg (globalText "1" "half")]

/-- A kernel whose `switch` on `i1 %c` has the case `case`. -/
def switchText (case : String) : String :=
  "define ptx_kernel void @k(ptr addrspace(1) %0) {\n" ++
  "  %c = icmp eq ptr addrspace(1) %0, null\n" ++
  "  switch i1 %c, label %a [ " ++ case ++ ", label %b ]\n" ++
  "a:\n  ret void\nb:\n  ret void\n}\n"

-- A `switch` case at the condition's type (LangRef, "'switch' Instruction": "an array of pairs of
-- comparison value constants and 'label's"): `i1 true`, `i1 1` and `i1 zeroinitializer` (the zero
-- of `i1`, "Complex Constants", read by `Value.intConst`) accepted; `i1 undef`, no integer
-- constant, refused, named. `i1 zeroinitializer` is the case 0: its function prints as `i1 0`'s.
/-- info: ["ok", "ok", "ok",
  "line 3: unsupported switch case value other than an integer constant"] -/
#guard_msgs (whitespace := lax) in
#eval ["i1 true", "i1 1", "i1 zeroinitializer", "i1 undef"].map fun c => importMsg (switchText c)
#guard (parse (switchText "i1 zeroinitializer").toUTF8).toOption.map
    (·.funcs.toList.map Printer.func) ==
  (parse (switchText "i1 0").toUTF8).toOption.map (·.funcs.toList.map Printer.func)
#guard (parse (switchText "i1 zeroinitializer").toUTF8).toOption.map
    (·.funcs.toList.map Printer.func) !=
  (parse (switchText "i1 1").toUTF8).toOption.map (·.funcs.toList.map Printer.func)

/-- `mojo_import`'s steps on text `s` (Quote.lean: `importBytes`, then the round trip `printDiff`
of the text against the imported module): `ok`, the line at which the tokens first differ, or the
importer's reason. -/
def roundTripMsg (s : String) : String :=
  match importBytes (Target.nvptx.layoutLine ++ s).toUTF8 with
  | .ok p => match printDiff (Target.nvptx.layoutLine ++ s).toUTF8 p.module with
    | none => "ok"
    | some l => s!"line {l}"
  | .error e => e

/-- A kernel whose `switch` on its `i8` parameter `%x` has the case `case`. -/
def switchI8Text (case : String) : String :=
  "define ptx_kernel void @k(ptr addrspace(1) %0, i8 %x) {\n" ++
  "  switch i8 %x, label %a [ " ++ case ++ ", label %b ]\n" ++
  "a:\n  ret void\nb:\n  ret void\n}\n"

-- The command takes what the importer takes: the round trip respells a case value at the
-- position the parser reports (`Parser.St.spell`), so `i8 zeroinitializer` (printed `i8 0`),
-- `i1 zeroinitializer` and `i1 1` (printed `i1 false` and `i1 true`) pass it, as `i8 0`, `i8 -1`,
-- `i1 true` and `i1 false` do; a case changed after the import (`i8 1` for `i8 zeroinitializer`) is
-- still found at its line, and a `zeroinitializer` outside a case list keeps its token.
#guard ["i1 true", "i1 false", "i1 1", "i1 0", "i1 zeroinitializer"].all fun c =>
  roundTripMsg (switchText c) == "ok"
#guard ["i8 0", "i8 -1", "i8 zeroinitializer"].all fun c => roundTripMsg (switchI8Text c) == "ok"
#guard (match importBytes (Target.nvptx.layoutLine ++
    switchI8Text "i8 zeroinitializer").toUTF8 with
  | .ok p => printDiff (Target.nvptx.layoutLine ++ switchI8Text "i8 1").toUTF8 p.module == some 2
  | .error _ => false)
#guard (parseTokens
    (spaceKernel "  store i8 zeroinitializer, ptr addrspace(1) %0, align 1\n").toUTF8).toOption.map
  (·.2.any (·.tok == .kw "zeroinitializer")) == some true

/-- The round trip (`printDiff`) of text `s` against the module imported from text `t`: `ok`, the
line at which their tokens first differ, or the importer's reason for `t`. -/
def roundTripOf (s t : String) : String :=
  match importBytes (Target.nvptx.layoutLine ++ t).toUTF8 with
  | .ok p => match printDiff (Target.nvptx.layoutLine ++ s).toUTF8 p.module with
    | none => "ok"
    | some l => s!"line {l}"
  | .error e => e

/-- A kernel whose block `lbl`, reached from `%entry`, holds `%v = phi ty [ v, %entry ]` (line
5). -/
def phiText (lbl ty v : String) : String :=
  "define ptx_kernel void @k(ptr addrspace(1) %0) {\nentry:\n  br label %" ++ lbl ++ "\n" ++ lbl ++
    ":\n  %v = phi " ++ ty ++ " [ " ++ v ++ ", %entry ]\n  ret void\n}\n"

-- The round trip normalizes the positions the parser reports, and no token for being near one:
-- a block may be named `switch` (LangRef, "Identifiers": a label is a name; the lexer reads
-- `switch:` as the label `switch`, `Parser.label?`), and its `phi`'s brackets are no case list,
-- so a `phi i8 [ zeroinitializer, %entry ]` against a module that prints `phi i8 [ 0, %entry ]` is
-- found at the phi's line, as in a block named `b`, at `i1` too; `phi i1 [ 1, %entry ]` passes in
-- both blocks (the printer writes `true`, the parser reports the `i1` operand).
#guard ["switch", "b"].all fun l =>
  roundTripOf (phiText l "i8" "zeroinitializer") (phiText l "i8" "0") == "line 5" &&
  roundTripOf (phiText l "i1" "zeroinitializer") (phiText l "i1" "0") == "line 5" &&
  roundTripOf (phiText l "i1" "false") (phiText l "i1" "zeroinitializer") == "line 5" &&
  roundTripMsg (phiText l "i1" "1") == "ok" &&
  roundTripMsg (phiText l "i8" "zeroinitializer") == "ok"

/-- A kernel whose `switch` on `i64` has the condition `ptrtoint (ptr getelementptr ([1 x i8], ptr
null, i32 0) to i64)`, whose brackets come before the case list, and the case `case`. -/
def switchExprText (case : String) : String :=
  "define ptx_kernel void @k(ptr addrspace(1) %0) {\n" ++
  "  switch i64 ptrtoint (ptr getelementptr ([1 x i8], ptr null, i32 0) to i64), label %a [ " ++
  case ++ ", label %b ]\na:\n  ret void\nb:\n  ret void\n}\n"

-- LangRef, "'switch' Instruction", Syntax: the case list follows the default destination. The
-- parser reports the case where it reads it, after a condition with brackets of its own: `i64
-- zeroinitializer` passes the round trip, as `i64 0` does, and a case changed after the import is
-- found at its line.
#guard roundTripMsg (switchExprText "i64 zeroinitializer") == "ok"
#guard roundTripMsg (switchExprText "i64 0") == "ok"
#guard roundTripOf (switchExprText "i64 1") (switchExprText "i64 zeroinitializer") == "line 2"

-- LangRef, "Simple Constants": `true` and `false` are constants of `i1`, which the printer writes
-- for `i1 1` and `i1 0` at every operand (`Printer.valueAt`); the parser reports each `i1` operand
-- written `1` or `0`, so a `br` condition, a `store`'s value, a `switch` condition and a global's
-- initializer written so pass the round trip, as their `true` and `false` spellings do; the other
-- `1`s of a text (an address space, the block's implicit label `1:`, an alignment) keep their
-- tokens.
#guard [("entry:\n  br i1 1, label %a, label %b\n", ""),
    ("", "  switch i1 1, label %a [ i1 0, label %b ]\n"),
    ("entry:\n  br i1 false, label %a, label %b\n", "")].all fun (b, sw) =>
  roundTripMsg ("define ptx_kernel void @k(ptr addrspace(1) %0) {\n" ++ b ++ sw ++
    "a:\n  ret void\nb:\n  ret void\n}\n") == "ok"
#guard ["1", "0", "true"].all fun v =>
  roundTripMsg (spaceKernel s!"  store i1 {v}, ptr addrspace(1) %0, align 1\n") == "ok"
#guard ["1", "true", "0", "false"].all fun v => roundTripMsg (globalText v "i1") == "ok"
#guard (parseTokens
    (spaceKernel "  store i1 1, ptr addrspace(1) %0, align 1\n").toUTF8).toOption.map
    (·.2.toList.filterMap fun t => match t.tok with
      | .int v => some (toString v) | .kw "true" => some "true" | _ => none) ==
  some ["1", "1", "true", "1", "1"]

-- A string literal's `\` that starts no escape is the byte `\`, as LLVM's lexer keeps it
-- (`UnEscapeLexed`, in its order: `\\`, then `\xx`, then the bare `\`): `!"s\zz"` is the
-- string `s\zz`, which passes at import, at the start and the round trip, and prints as
-- `!"s\5Czz"`; `!"a\"` ends at its first `"`, as LLVM's lexer ends it, and is `a\`; `!"\5C"` and
-- `!"\\"` are `\`.
#guard (lex "!\"s\\zz\" !\"a\\\" !\"\\5C\" !\"\\\\\"".toUTF8).toOption.map
    (·.toList.filterMap fun t => match t.tok with | .mdStr s => some s | _ => none) ==
  some ["s\\zz", "a\\", "\\", "\\"]
#guard importMsg (spaceKernel "" ++ "!a = !{!0}\n!0 = !{!\"s\\zz\"}\n") == "ok"
#guard parsedFnMsg (spaceKernel "" ++ "!a = !{!0}\n!0 = !{!\"s\\zz\"}\n") "k" == "ok"
#guard roundTripMsg (spaceKernel "" ++ "!a = !{!0}\n!0 = !{!\"s\\zz\"}\n") == "ok"
#guard (parse (spaceKernel "" ++ "!a = !{!0}\n!0 = !{!\"s\\zz\"}\n").toUTF8).toOption.map
  (·.mds.toList.map fun (_, d) => Printer.md d) == some ["!{!\"s\\5Czz\"}"]

end MojoProofTest.ConstTable
