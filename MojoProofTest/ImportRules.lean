import MojoProofTest.Eval
import MojoProofTest.SymStatic
import MojoProofTest.StartDecls

/-!
# The importer's rules for immediate arguments, `switch` conditions, `llvm.` globals, repeated
`phi` edges, repeated attributes and LLVM 15's function attributes, and the one-lane pointer casts
at run time

Each test is by evaluation, at build time (`#guard_msgs`), on a small module; each result is the
import's verdict (`MojoProofTest.SymStatic.importMsg`: "ok", or the refusal; the source module's
tests take the whole importer's, `MojoProofTest.StartDecls.importMsg`) or a run of a kernel
(`runText`: `Grid.start`, then `Grid.run`, on one block, with a buffer of 64 bytes as `%0`). The
results are for these modules only; the checks themselves are `Module.check`'s for every module.

* Immediate arguments (`Intrinsic.imm`, checked by `Module.check`): with the declaration
  `declare i32 @llvm.ctlz.i32(i32, i1)`, which does not spell `immarg`, the call with the flag
  `i1 %z` is refused, also in a block the entry does not reach, and so are `i1 poison` and
  `i1 undef`; `i1 false` and `i1 true` are accepted, also in the unreachable block. The index of
  `llvm.vector.extract` and the operand of `llvm.nvvm.cp.async.wait.group` given a register are
  refused; `i32 0` to the latter is accepted.
* `switch` conditions (`Func.cfgBad`): `switch float 0.0` and a `<2 x i32>` condition, with no
  cases, are refused; an `i32` condition with no case and with one case is accepted.
* `llvm.` globals (`Module.check`): `@llvm.used = global i32 0` and the declaration
  `@llvm.foo = external global i32` are refused, `@g = global i32 0` is accepted, and a module
  that defines `@llvm.f` and has `@llvm.used` is refused for the definition (the first name of
  the one check).
* Repeated `phi` edges (`Ty.sameConst`, which expands no constant): at `[0 x i8]` and `{}`,
  `undef` and `poison` are two values (refused), `zeroinitializer` and the empty list are one
  (accepted), `undef` and `undef` one, `zeroinitializer` and `undef` two; at `[2 x i8]`,
  `zeroinitializer` and `[i8 0, i8 0]` are one, `[i8 0, i8 1]` another, and a written list of 2
  elements is not a value of `[3 x i8]`; `splat (i32 0)` and `zeroinitializer` at `<2 x i32>`
  are one, `undef` and `poison` two; in a struct, `zeroinitializer` and `{ i32 0, [2 x i8]
  zeroinitializer }` are one, with `[i8 0, i8 1]` two. At `[4 x i8]`, `[2 ^ 20 x i8]` and
  `[1024 x [1024 x i8]]`: `zeroinitializer` on both edges is accepted and `zeroinitializer` with
  `undef` (or `poison`) refused, and at the nested type a written list of one `[1024 x i8]`
  is refused (one element for 1024).
* Repeated attributes (`Parser.attrs`, the parser's one reader of a list of attributes): two
  `range`s on a parameter of a definition, on a function's result (a helper returning -1 under
  `noundef range(i32 0, 1) range(i32 -1, 1)`, which LLVM reads as the last range and so as
  defined) and on a call's argument are refused, each at the second's line, and so are two
  `align`s, two `dereferenceable`s and two `byval`s on a parameter, and a string attribute's key
  and `memory(...)` twice in an attribute group; one `range` at each of the three places, two
  string attributes of two keys, and a repeated bare keyword (`noundef noundef`) are accepted.
  A repeat is refused when it is read: `align 4`, `align 8` and `align 3` on three lines are
  refused at line 2, before the parser reaches `align 3`.
* Function attributes of LLVM 15 (`Attr.placeBad`): `readnone`, `readonly` and `writeonly` in an
  attribute group are refused as unsupported, the message naming each a pre-LLVM-16 spelling of
  `memory(none)`, `memory(read)` and `memory(write)`; on a parameter each is accepted, and so is
  `memory(none)` in a group, while `noundef` in a group is still not well formed.
* One-lane pointer casts at run time (`bitcast`, `Val.lane0`): `ptr` to `<1 x ptr>` and back, on
  the buffer's generic address and on null, then the store of `extractelement` of the vector's lane
  through the result, or a comparison with null: each kernel stores its word.
* The source module before the expansions (`Module.sourceBad`): a kernel of parameter `i32 %x`
  whose one statement is `llvm.memcpy.p0.p0.i64(ptr %x, ptr null, i64 0, i1 false)`, a call the
  memory expansion drops at its literal length 0, is refused for the call's operand 0, `%x` at
  `ptr`; the same call with `ptr poison` for `%x` imports. With the constant
  `getelementptr ([1 x void], ptr null, i64 1)` as its destination the text is refused by the
  parser (an array of an element with no size, LangRef "Array Type"), and the parsed module of
  the `[1 x i8]` call with its source type set to `[1 x void]` by hand is refused by
  `Module.expand` (`Func.tyBadAt`), the type and the statement named; at `[1 x i8]` it imports
  and expands to a kernel with no statement. A module whose kernel names the defined
  group `#0` and whose called declaration of `llvm.nvvm.barrier.cta.sync.aligned.all(i32)` names
  the undefined group `#1` is refused, the group and the declaration named, with and without an
  inline-PTX warp reduction in the kernel (whose expansion adds a group); the ID the expansion
  would give that group (`Module.freshGroup`) is 2, past the referenced `#1`, and with `#1`
  defined the reduction's module imports.
* A caller block the semantics does not place, in which a `memset` wraps. The kernel is imported
  at NVPTX's layout and run at one whose space 3 has 16-bit pointers, so a 16-bit index
  (`atLayout`; a caller block of `2 ^ 32` bytes at NVPTX's 32-bit space 3 is out of reach of an
  evaluation, since the start reads every byte of a caller block, `Mem.namesBelow`). A live
  writable block of space 3 of `2 ^ 16` bytes, and a 2-byte `memset` of 7 from offset
  `2 ^ 16 - 1`: the first byte is at that offset (the loop's index 0 keeps the pointer) and the
  second at offset 0 (`2 ^ 16` reduced at the index width), so the run writes byte 0 of the block,
  which LangRef's call ("fill "len" bytes of memory starting at the destination location") does
  not, and does not fault. In a block of `2 ^ 15` bytes the same `memset` from its last byte
  faults out of bounds (offset `2 ^ 15` reduces to `-2 ^ 15`). docs/TRUST.md T31's claim holds for
  placed blocks and caller blocks of fewer than `2 ^ w` bytes only: a wrap with no fault starts
  from an offset of at least `2 ^ w - 1`. LangRef ("Allocated Objects") makes a size past the
  largest signed integer of the index width, `2 ^ (w - 1) - 1` (32,767 at `w = 16`), undefined
  behavior; every block the semantics places is below `2 ^ (w - 1)` bytes (`Sem.placed`).
-/

namespace MojoProofTest.ImportRules

open MojoProof MojoProof.LLVM MojoProof.Sem MojoProofTest.SymStatic

/-- A function calling `llvm.ctlz.i32` of `%x` with the flag `flag`, declared without `immarg`;
in a block the entry does not reach if `dead`. -/
def ctlzCall (flag : String) (dead : Bool) : String :=
  "define i32 @f(i32 %x, i1 %z) {\nentry:\n" ++
  (if dead then "  ret i32 0\ndead:\n" else "") ++
  s!"  %a = call i32 @llvm.ctlz.i32(i32 %x, i1 {flag})\n  ret i32 %a\n}\n" ++
  "declare i32 @llvm.ctlz.i32(i32, i1)\n"

/-- The calls of `vector.extract` at the index `i64 %i` and of `cp.async.wait.group` at `%n` and
at `i32 0`, each declared without `immarg`. -/
def otherImm : List String :=
  ["declare <2 x i32> @llvm.vector.extract.v2i32.v4i32(<4 x i32>, i64)\n\
    define <2 x i32> @f(<4 x i32> %v, i64 %i) {\n\
      %a = call <2 x i32> @llvm.vector.extract.v2i32.v4i32(<4 x i32> %v, i64 %i)\n\
      ret <2 x i32> %a\n\
    }\n",
   "declare void @llvm.nvvm.cp.async.wait.group(i32)\n\
    define void @f(i32 %n) {\n\
      call void @llvm.nvvm.cp.async.wait.group(i32 %n)\n\
      ret void\n\
    }\n",
   "declare void @llvm.nvvm.cp.async.wait.group(i32)\n\
    define void @f(i32 %n) {\n\
      call void @llvm.nvvm.cp.async.wait.group(i32 0)\n\
      ret void\n\
    }\n"]

/--
info: not well formed: argument 1 (from 0) of the call of '@llvm.ctlz.i32' in '@f' (block '%entry',
statement 0) is %z at type i1, not a constant, where the intrinsic takes a constant whatever its
declaration says (LangRef's Arguments of the intrinsic; a
constant integer, not undef or poison)
not well formed: argument 1 (from 0) of the call of '@llvm.ctlz.i32' in '@f' (block '%dead',
statement 0) is %z at type i1, not a constant, where the intrinsic takes a constant whatever its
declaration says (LangRef's Arguments of the intrinsic; a
constant integer, not undef or poison)
ok
ok
ok
not well formed: argument 1 (from 0) of the call of '@llvm.ctlz.i32' in '@f' (block '%entry',
statement 0) is poison at type i1, not a constant, where the intrinsic takes a constant whatever
its declaration says (LangRef's Arguments of the intrinsic; a constant integer, not undef or poison)
not well formed: argument 1 (from 0) of the call of '@llvm.ctlz.i32' in '@f' (block '%entry',
statement 0) is undef at type i1, not a constant, where the intrinsic takes a constant whatever its
declaration says (LangRef's Arguments of the intrinsic; a
constant integer, not undef or poison)
not well formed: argument 1 (from 0) of the call of '@llvm.vector.extract.v2i32.v4i32' in '@f'
(block '%0', statement 0) is %i at type i64, not a constant, where the intrinsic takes a constant
whatever its declaration says (LangRef's Arguments of the intrinsic; a constant integer, not undef
or poison)
not well formed: argument 0 (from 0) of the call of '@llvm.nvvm.cp.async.wait.group' in '@f'
(block '%0', statement 0) is %n at type i32, not a constant, where the intrinsic takes a constant
whatever its declaration says (the PTX ISA's cp.async.wait.group, section 9.7.10.28.3.3: "Operand
N is an integer constant"; a constant integer, not undef or poison)
ok
-/
#guard_msgs (whitespace := lax) in
#eval show IO Unit from do
  for s in [ctlzCall "%z" false, ctlzCall "%z" true, ctlzCall "false" false,
      ctlzCall "true" false, ctlzCall "true" true, ctlzCall "poison" false,
      ctlzCall "undef" false] ++ otherImm do
    IO.println (importMsg s)

/-- A function whose entry ends in `switch c, label %exit [cases]`. -/
def switchOn (c cases : String) : String :=
  s!"define void @f(<2 x i32> %v, i32 %x) \{\nentry:\n  switch {c}, label %exit [{cases}]\n\
    exit:\n  ret void\n}\n"

/--
info: not well formed: a switch on a condition of type float, which is no integer type (LangRef,
"'switch' Instruction", Arguments: an integer comparison value), in '@f' (block '%entry',
terminator)
not well formed: a switch on a condition of type <2 x i32>, which is no integer type (LangRef,
"'switch' Instruction", Arguments: an integer comparison value), in '@f' (block '%entry',
terminator)
ok
ok
-/
#guard_msgs (whitespace := lax) in
#eval show IO Unit from do
  for s in [switchOn "float 0.0" "", switchOn "<2 x i32> %v" "", switchOn "i32 %x" "",
      switchOn "i32 %x" "\n    i32 0, label %exit\n  "] do
    IO.println (importMsg s)

/--
info: unsupported: the global variable '@llvm.used', a name in the namespace 'llvm.', which LangRef
reserves for LLVM's own variables ("Intrinsic Global Variables": all globals that start with
'llvm.' are reserved for use by LLVM); this library gives none of them a meaning
unsupported: the global variable '@llvm.foo', a name in the namespace 'llvm.', which LangRef
reserves for LLVM's own variables ("Intrinsic Global Variables": all globals that start with
'llvm.' are reserved for use by LLVM); this library gives none of them a meaning
ok
not well formed: a definition of '@llvm.f', a name in the namespace 'llvm.', which LangRef reserves
for intrinsics, whose bodies cannot be defined
-/
#guard_msgs (whitespace := lax) in
#eval show IO Unit from do
  for s in ["@llvm.used = global i32 0\n", "@llvm.foo = external global i32\n",
      "@g = global i32 0\n",
      "define void @llvm.f() {\n  ret void\n}\n@llvm.used = global i32 0\n"] do
    IO.println (importMsg s)

/-- A function with two edges from `%entry` to `%b` (a `switch` case and its default) and one
from `%c`, whose `phi` at type `ty` takes `a` and `b` on the two edges from `%entry`. -/
def phiAt (ty a b : String) : String :=
  "define void @f(i32 %x) {\nentry:\n  switch i32 %x, label %b [\n    i32 0, label %b\n" ++
  s!"    i32 1, label %c\n  ]\nc:\n  br label %b\nb:\n  %r = phi {ty} [ {a}, %entry ], \
    [ {b}, %entry ], [ {a}, %c ]\n  ret void\n}\n"

/-- The rows of the repeated-edge test: the type and the two values. -/
def phiRows : List (String × String × String) :=
  [("[0 x i8]", "undef", "poison"), ("{}", "undef", "poison"),
    ("[0 x i8]", "zeroinitializer", "[]"), ("{}", "zeroinitializer", "{}"),
    ("[0 x i8]", "undef", "undef"), ("[0 x i8]", "zeroinitializer", "undef"),
    ("[2 x i8]", "zeroinitializer", "[i8 0, i8 0]"),
    ("[2 x i8]", "zeroinitializer", "[i8 0, i8 1]"),
    ("[3 x i8]", "zeroinitializer", "[i8 0, i8 0]"),
    ("<2 x i32>", "splat (i32 0)", "zeroinitializer"), ("<2 x i32>", "undef", "poison"),
    ("{ i32, [2 x i8] }", "zeroinitializer", "{ i32 0, [2 x i8] zeroinitializer }"),
    ("{ i32, [2 x i8] }", "zeroinitializer", "{ i32 0, [2 x i8] [i8 0, i8 1] }"),
    ("[4 x i8]", "zeroinitializer", "zeroinitializer"),
    ("[4 x i8]", "zeroinitializer", "undef"),
    ("[1048576 x i8]", "zeroinitializer", "zeroinitializer"),
    ("[1048576 x i8]", "zeroinitializer", "undef"),
    ("[1024 x [1024 x i8]]", "zeroinitializer", "zeroinitializer"),
    ("[1024 x [1024 x i8]]", "zeroinitializer", "poison"),
    ("[1024 x [1024 x i8]]", "zeroinitializer", "[[1024 x i8] zeroinitializer]")]

/--
info: [0 x i8] undef/poison: refused
{} undef/poison: refused
[0 x i8] zeroinitializer/[]: ok
{} zeroinitializer/{}: ok
[0 x i8] undef/undef: ok
[0 x i8] zeroinitializer/undef: refused
[2 x i8] zeroinitializer/[i8 0, i8 0]: ok
[2 x i8] zeroinitializer/[i8 0, i8 1]: refused
[3 x i8] zeroinitializer/[i8 0, i8 0]: refused
<2 x i32> splat (i32 0)/zeroinitializer: ok
<2 x i32> undef/poison: refused
{ i32, [2 x i8] } zeroinitializer/{ i32 0, [2 x i8] zeroinitializer }: ok
{ i32, [2 x i8] } zeroinitializer/{ i32 0, [2 x i8] [i8 0, i8 1] }: refused
[4 x i8] zeroinitializer/zeroinitializer: ok
[4 x i8] zeroinitializer/undef: refused
[1048576 x i8] zeroinitializer/zeroinitializer: ok
[1048576 x i8] zeroinitializer/undef: refused
[1024 x [1024 x i8]] zeroinitializer/zeroinitializer: ok
[1024 x [1024 x i8]] zeroinitializer/poison: refused
[1024 x [1024 x i8]] zeroinitializer/[[1024 x i8] zeroinitializer]: refused
-/
#guard_msgs in
#eval show IO Unit from do
  for (t, a, b) in phiRows do
    let m := importMsg (phiAt t a b)
    let v := if m == "ok" then "ok"
      else if m == "not well formed: two phi pairs for '%entry' with different values, in '@f' \
        (block '%b', statement 0)" then "refused" else m
    IO.println s!"{t} {a}/{b}: {v}"

/-- A kernel running `body`, then storing 7 to the buffer. -/
def castKernel (body : String) : String :=
  "define ptx_kernel void @k(ptr addrspace(1) %0) {\n" ++ body ++
  "  store i32 7, ptr addrspace(1) %0, align 4\n  ret void\n}\n"

/-- The one-lane pointer casts at run time: `ptr` to `<1 x ptr>` and back, on the buffer's generic
address (the store through the round trip's result, and through the vector's lane 0) and on null
(the result compared with null, selecting the buffer), each checked to store 7; returns the
failures. -/
def castTests : Array String :=
  let one (p : Val) : List Val := [p]
  checkWords "wrap and unwrap the buffer" [7] (runText (castKernel
    "  %q = addrspacecast ptr addrspace(1) %0 to ptr\n\
      %v = bitcast ptr %q to <1 x ptr>\n\
      %r = bitcast <1 x ptr> %v to ptr\n\
      store i32 1, ptr %r, align 4\n") 1 one 1) ++
  checkWords "wrap the buffer, extract lane 0" [7] (runText (castKernel
    "  %q = addrspacecast ptr addrspace(1) %0 to ptr\n\
      %v = bitcast ptr %q to <1 x ptr>\n\
      %e = extractelement <1 x ptr> %v, i64 0\n\
      store i32 1, ptr %e, align 4\n") 1 one 1) ++
  checkWords "unwrap an inserted buffer" [7] (runText (castKernel
    "  %q = addrspacecast ptr addrspace(1) %0 to ptr\n\
      %v = insertelement <1 x ptr> poison, ptr %q, i32 0\n\
      %r = bitcast <1 x ptr> %v to ptr\n\
      store i32 1, ptr %r, align 4\n") 1 one 1) ++
  checkWords "wrap and unwrap null" [7] (runText (castKernel
    "  %v = bitcast ptr null to <1 x ptr>\n\
      %r = bitcast <1 x ptr> %v to ptr\n\
      %z = icmp eq ptr %r, null\n\
      %q = addrspacecast ptr addrspace(1) %0 to ptr\n\
      %s = select i1 %z, ptr %q, ptr null\n\
      store i32 1, ptr %s, align 4\n") 1 one 1) ++
  checkWords "unwrap an inserted null" [7] (runText (castKernel
    "  %v = insertelement <1 x ptr> poison, ptr null, i32 0\n\
      %r = bitcast <1 x ptr> %v to ptr\n\
      %z = icmp eq ptr %r, null\n\
      %q = addrspacecast ptr addrspace(1) %0 to ptr\n\
      %s = select i1 %z, ptr %q, ptr null\n\
      store i32 1, ptr %s, align 4\n") 1 one 1)

/-- info: cast failures: #[] -/
#guard_msgs in
#eval IO.println s!"cast failures: {castTests}"

/-! ## Repeated attributes -/

/-- A definition `@f` of the parameter `i64 <xs> %x`, returning. -/
def paramAttrs (xs : String) : String :=
  s!"define void @f(i64 {xs} %x) \{\n  ret void\n}\n"

/-- A helper `@h` of the result attributes `xs`, returning `i32 v`. -/
def retAttrs (xs : String) (v : Int) : String :=
  s!"define {xs} i32 @h() \{\n  ret i32 {v}\n}\n"

/-- A definition `@g` of one `i32` parameter, and `@f` calling it with the argument
`i32 <xs> 0`; the call is at line 5. -/
def argAttrs (xs : String) : String :=
  "define void @g(i32 %a) {\n  ret void\n}\ndefine void @f() {\n" ++
  s!"  call void @g(i32 {xs} 0)\n  ret void\n}\n"

/-- A definition `@f` naming the attribute group `#0`, whose attributes `xs` are at line 5. -/
def groupAttrs (xs : String) : String :=
  s!"define void @f() #0 \{\n  ret void\n}\n\nattributes #0 = \{ {xs} }\n"

/--
info: line 1: unsupported repeated attribute 'range'
line 1: unsupported repeated attribute 'range'
line 5: unsupported repeated attribute 'range'
line 1: unsupported repeated attribute 'align'
line 1: unsupported repeated attribute 'dereferenceable'
line 1: unsupported repeated attribute 'byval'
line 5: unsupported repeated attribute '"a"'
line 5: unsupported repeated attribute 'memory'
ok
ok
ok
ok
ok
-/
#guard_msgs in
#eval for t in [paramAttrs "noundef range(i64 0, 2) range(i64 -1, 1)",
    retAttrs "noundef range(i32 0, 1) range(i32 -1, 1)" (-1),
    argAttrs "range(i32 0, 1) range(i32 -1, 1)",
    "define void @f(ptr align 4 align 8 %p) {\n  ret void\n}\n",
    "define void @f(ptr dereferenceable(4) dereferenceable(8) %p) {\n  ret void\n}\n",
    "define void @f(ptr byval(i32) byval(i32) %p) {\n  ret void\n}\n",
    groupAttrs "\"a\"=\"1\" \"a\"=\"2\"", groupAttrs "memory(none) memory(read)",
    paramAttrs "noundef range(i64 0, 2)", retAttrs "noundef range(i32 0, 1)" 0,
    argAttrs "range(i32 0, 1)", groupAttrs "\"a\"=\"1\" \"b\"=\"1\"",
    paramAttrs "noundef noundef"] do
  IO.println (importMsg t)

-- The repeat is refused when it is read: `align 3` after it, which the parser refuses too, is not
-- reached.
/-- info: line 2: unsupported repeated attribute 'align' -/
#guard_msgs in
#eval IO.println
  (importMsg "define void @f(ptr align 4\n    align 8\n    align 3 %p) {\n  ret void\n}\n")

/-! ## Function attributes of LLVM 15 -/

/--
info: unsupported: the attribute group #0 holds readnone, an attribute LangRef ("Parameter
Attributes", "Function Attributes") allows only on a parameter or a call's argument, not on a
function (on a function, a pre-LLVM-16 spelling of memory(none), which this library reads instead),
where this library reads a group as attributes of the functions that name it ("Function
Attributes": "Function attributes are set to communicate additional information about a function")
-/
#guard_msgs (whitespace := lax) in
#eval IO.println (importMsg (groupAttrs "readnone"))

-- `readonly` and `writeonly` are refused the same way, as `memory(read)` and `memory(write)`; at a
-- parameter all three are accepted, and `noundef` in a group is still not well formed.
#guard [("readonly", "memory(read)"), ("writeonly", "memory(write)")].all fun (a, m) =>
  importMsg (groupAttrs a) == s!"unsupported: the attribute group #0 holds {a}, an attribute \
    LangRef (\"Parameter Attributes\", \"Function Attributes\") allows only on a parameter or a \
    call's argument, not on a function (on a function, a pre-LLVM-16 spelling of {m}, which this \
    library reads instead), where this library reads a group as attributes of the functions that \
    name it (\"Function Attributes\": \"Function attributes are set to communicate additional \
    information about a function\")"
#guard ["readnone", "readonly", "writeonly"].all fun a =>
  importMsg s!"define void @f(ptr {a} %p) \{\n  ret void\n}\n" == "ok"
#guard importMsg (groupAttrs "memory(none)") == "ok"
#guard (importMsg (groupAttrs "noundef")).startsWith
  "not well formed: the attribute group #0 holds noundef, an attribute LangRef"
#guard ((importMsg (groupAttrs "noundef")).splitOn "pre-LLVM-16").length == 1

/-! ## The source module before the expansions -/

/-- A kernel of parameter `i32 %x` whose one statement is a `memcpy` of literal length 0 to
`dst`. -/
def zeroCpy (dst : String) : String :=
  "define ptx_kernel void @k(i32 %x) {\n\
    call void @llvm.memcpy.p0.p0.i64(ptr " ++ dst ++ ", ptr null, i64 0, i1 false)\n\
    ret void\n}\n\
  declare void @llvm.memcpy.p0.p0.i64(ptr, ptr, i64, i1 immarg)\n"

-- `%x`, an `i32`, at a `ptr` operand of the call: refused, the operand named; `ptr poison`
-- imports (the call is a no-op).
#guard let e := StartDecls.importMsg (zeroCpy "%x")
  (e.splitOn "type mismatch in '@k'").length == 2 &&
    (e.splitOn "statement 0, operand 0").length == 2 && (e.splitOn "%x").length > 1
#guard StartDecls.importMsg (zeroCpy "poison") == "ok"

-- A constant `getelementptr` of source type `[1 x void]` at the call's operand: refused by the
-- parser (an array of an element with no size, "Array Type"); `[1 x i8]` imports (the call is a
-- no-op); and `Ty.langBad` refuses an array and a struct of an element with no size.
#guard let e := StartDecls.importMsg (zeroCpy "getelementptr ([1 x void], ptr null, i64 1)")
  (e.splitOn "an array of void, label or metadata elements").length == 2 &&
    (e.splitOn "elementtype may be any type with a size").length == 2
#guard StartDecls.importMsg (zeroCpy "getelementptr ([1 x i8], ptr null, i64 1)") == "ok"
#guard (Ty.arr 1 .void).langBad && (Ty.struct [.int 8, .label]).langBad &&
  (Ty.arr 2 (.arr 1 .metadata)).langBad && !(Ty.arr 1 (.int 8)).langBad &&
  !(Ty.struct [.int 8, .arr 0 (.int 32)]).langBad

/-- Module `m` with each constant `getelementptr` at a call's argument given the source type
`t`, a hand-built module (the parser refuses `[1 x void]` in the text). -/
def gepSrc (t : Ty) (m : Module) : Module :=
  { m with funcs := m.funcs.map fun f => { f with blocks := f.blocks.map fun b =>
    { b with stmts := b.stmts.map fun st => match st.inst with
      | .call fm r c args => { st with inst := .call fm r c (args.map fun
          | (.mk ty (.gep g _ bv ix), attrs) => (.mk ty (.gep g t bv ix), attrs)
          | a => a) }
      | _ => st } } }

-- On the parsed module with the source type set to `[1 x void]` by hand, `Module.expand` refuses
-- the call before the expansion drops it (`Module.sourceBad`, `Func.tyBadAt`), naming the type
-- and the statement; at `[1 x i8]` it expands to a module with no call.
#guard match parse (Target.nvptx.layoutLine ++
    zeroCpy "getelementptr ([1 x i8], ptr null, i64 1)").toUTF8 with
  | .ok m => (match (gepSrc (.arr 1 .void) m).expand with
      | .error e => (e.splitOn "of type [1 x void], which has no size").length == 2 &&
        (e.splitOn "statement 0").length == 2
      | .ok _ => false) &&
    (match (gepSrc (.arr 1 (.int 8)) m).expand with
      | .ok e => e.funcs.all (·.blocks.all (·.stmts.isEmpty))
      | .error _ => false)
  | .error _ => false

/-- The kernel with the defined group `#0` calling `@llvm.nvvm.barrier.cta.sync.aligned.all`,
whose declaration names group `#g` (`groups` the module's `attributes` lines), after an inline-PTX
warp reduction of word 0 when `redux`. -/
def danglingGroup (redux : Bool) (g : Nat) (groups : String) : String :=
  "define ptx_kernel void @k(ptr addrspace(1) %0) #0 {\n" ++
  (if redux then "  %a = load i32, ptr addrspace(1) %0, align 4\n\
    %b = call i32 asm sideeffect \"redux.sync.add.u32 $0, $1, $2;\", \"=r,r,i\"(i32 %a, i32 -1)\n\
    store i32 %b, ptr addrspace(1) %0, align 4\n" else "") ++
  "  call void @llvm.nvvm.barrier.cta.sync.aligned.all(i32 0)\n  ret void\n}\n\
  declare void @llvm.nvvm.barrier.cta.sync.aligned.all(i32) #" ++ toString g ++ "\n" ++ groups

/-- The groups of `danglingGroup`: `#0` only. -/
def group0 : String := "attributes #0 = { nounwind }\n"

-- the dangling `#1` is refused, named, with and without the reduction
#guard [false, true].all fun r => StartDecls.importMsg (danglingGroup r 1 group0) ==
  "not well formed: '@llvm.nvvm.barrier.cta.sync.aligned.all' refers to the attribute group #1, \
    which the module does not define, where LangRef (\"Attribute Groups\") reads a reference as \
    the group of that ID"
-- the ID an added group takes is past every defined and every referenced one
#guard match parse (Target.nvptx.layoutLine ++ danglingGroup true 1 group0).toUTF8 with
  | .ok m => m.freshGroup == 2
  | .error _ => false
-- with `#1` defined as `convergent`, the reduction's module imports
#guard StartDecls.importMsg (danglingGroup true 1 (group0 ++ "attributes #1 = { convergent }\n")) ==
  "ok"

/-! ## A wrapped `memset` in a caller block of `2 ^ 16` bytes at a 16-bit index -/

/-- A kernel that sets the 2 bytes from its `ptr addrspace(3)` parameter to 7 by `llvm.memset`. -/
def wrapSet : String :=
  "define ptx_kernel void @k(ptr addrspace(3) %d) {\n\
    call void @llvm.memset.p3.i32(ptr addrspace(3) %d, i8 7, i32 2, i1 false)\n\
    ret void\n}\n\
  declare void @llvm.memset.p3.i32(ptr addrspace(3), i8, i32, i1 immarg)\n"

/-- The layout of the wrap test: 64-bit generic pointers, 16-bit pointers of space 3. -/
def wrapLayout : Program → Program := atLayout "e-p:64:64-p3:16:16"

-- the layout parses (`atLayout` keeps NVPTX's on a parse error), with 16-bit space-3 pointers
#guard (Layout.parse "e-p:64:64-p3:16:16").toOption.map (·.ptr 3) == some (16, 16)

/-- `wrapSet` imported at NVPTX's layout and run at `wrapLayout` on one thread with a live
writable block of space 3 and `size` bytes (block 1, at address 0 of space 3 and generic address
`2 ^ 40`) whose bytes are undefined, its parameter the pointer to offset `size - 1` of it: the
bytes at offsets 0 and `size - 1` after the run (`none` for an undefined one), or the fault. -/
def wrapRun (size : Nat) : Except String (Option Nat × Option Nat) := do
  let prog := wrapLayout (← importBytes (Target.nvptx.layoutLine ++ wrapSet).toUTF8)
  let (m0, b) := ({} : Mem).alloc prog.layout 3 size 4 true false .all 0 (2 ^ 38)
  let (l, L, _, g, ctx) ← startText wrapSet 1 (fun _ => [.ptr ⟨b, size - 1⟩]) (m0 := m0)
    (edit := wrapLayout)
  let g ← (g.run L ctx 1000 10).mapError err
  let byte (o : Nat) : Except String (Option Nat) :=
    match g.mem.load l default 3 (.int 8) ⟨b, o⟩ (some 1) with
    | .ok v => pure v.word?
    | .error e => throw (err e)
  return (← byte 0, ← byte (size - 1))

-- in `2 ^ 16` bytes the second byte wrapped to offset 0: both bytes are 7, and the run did not
-- fault
#guard match wrapRun (2 ^ 16) with
  | .ok (some 7, some 7) => true
  | _ => false
-- in `2 ^ 15` bytes the second byte is out of bounds
#guard match wrapRun (2 ^ 15) with
  | .error e => e == err (.ub "access out of bounds")
  | .ok _ => false

end MojoProofTest.ImportRules
