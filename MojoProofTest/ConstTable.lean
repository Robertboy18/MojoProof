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
LangRef accepts and one refuses. A global's initializer is not tried at the start: `Func.check`
reads an initializer's types (`Module.tyBad`), not its constants, so it accepts
`@h = internal global half 1` (checked below), and the launch refuses every global with an
initializer other than `undef`, a constant of every type (`shared`: "initialized global"),
so no run reads such a constant.

The table has no `B` (checked below); its `r` cells are this library's restrictions, each refused
with a named reason, and listed by `disagreements`: the `u0x`/`s0x` hex integers, a float with a
leading `+`, a C99 hex float (`0x1.8p1`), a NaN with a payload (`+nan(0x1)`), a `c"…"` string and
the constant expression `add`. LangRef's text is read where LLVM's assembler is wider: a legacy
`0x` float is a `float` or `double` ("Simple Constants"), `0xH` is `half` and `0xR` is `bfloat`,
where `llvm-as` (LLVM 15 and 24) also converts them at the other 16-bit types; `zext` is no
constant expression in LangRef (LLVM 24 refuses it too). An integer spelling wider than its type
(`i8 256`) is accepted and truncated, as `llvm-as` does; LangRef says nothing on it. One
restriction outside the table: a `switch` case is read as an integer, so `i1 true` there is
refused where `i1 1` is accepted.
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
rrrr........... u0x1
rrrr........... s0x1
+.............. true
+.............. false
........+...... null
............... none
++++++++++++... undef
++++++++++++... poison
++++++++++++... zeroinitializer
....++++....... 1.0
....rrrr....... +1.0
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
info: ["r u0x1 @ i1: [no, no, no, no, no]", "r u0x1 @ i8: [no, no, no, no, no]",
  "r u0x1 @ i32: [no, no, no, no, no]", "r u0x1 @ i64: [no, no, no, no, no]",
  "r s0x1 @ i1: [no, no, no, no, no]", "r s0x1 @ i8: [no, no, no, no, no]",
  "r s0x1 @ i32: [no, no, no, no, no]", "r s0x1 @ i64: [no, no, no, no, no]",
  "r +1.0 @ half: [no, no, no, no, no]", "r +1.0 @ bfloat: [no, no, no, no, no]",
  "r +1.0 @ float: [no, no, no, no, no]", "r +1.0 @ double: [no, no, no, no, no]",
  "r 0x1.8p1 @ half: [no, no, no, no, no]", "r 0x1.8p1 @ bfloat: [no, no, no, no, no]",
  "r 0x1.8p1 @ float: [no, no, no, no, no]", "r 0x1.8p1 @ double: [no, no, no, no, no]",
  "r +nan(0x1) @ half: [no, no, no, no, no]", "r +nan(0x1) @ bfloat: [no, no, no, no, no]",
  "r +nan(0x1) @ float: [no, no, no, no, no]", "r +nan(0x1) @ double: [no, no, no, no, no]",
  "r c\"ab\" @ [2 x i8]: [no, no, no, no, no]", "r add (i8 1, i8 2) @ i8: [no, no, no, no, no]"]
-/
#guard_msgs (whitespace := lax) in
#eval disagreements

-- A global's initializer at the start: `Func.check` accepts `half 1`, which the import refuses.
/--
info: ["ok",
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

-- The restriction outside the table: a `switch` case `i1 true` refused, `i1 1` accepted.
/-- info: ["line 3: expected an integer, found 'true'", "ok"] -/
#guard_msgs in
#eval ["i1 true", "i1 1"].map fun c => importMsg (switchText c)

end MojoProofTest.ConstTable
