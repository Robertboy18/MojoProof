import MojoProof.LLVM.Import
import MojoProof.LLVM.Printer
import MojoProofTest.Eval
import MojoProofTest.Gpu
import MojoProofTest.SymStatic

/-!
# The test runner (`lake test`)

1. SHA-256 against the FIPS 180-4 example vectors.
2. Refusals: inputs outside the subset are refused with the construct named (and the neighbours
   of a refused branch to the entry block, of a refused `phi` in the entry block, of a refused
   `store void`, of the refused parameters, `alloca` and `getelementptr` of types with no size, of
   the refused alignments, and of the refused kernel result, `byref`, `sret`, `memory` and
   `captures` payloads and pairs of function attributes, of the refused operand classes (`add nsw
   float`, `fadd contract i32`, `icmp eq float`, `fcmp oeq i32`) and of the `label` result and
   parameter, without the refused construct, are accepted: `#guard`s). At build
   time (`#guard_msgs`): a type with no size written inside a constant operand is refused, the
   constant `getelementptr (void, ptr null, i64 0)` as a `store`'s value (`unsizedGep`) and
   inside each other constant form and place (`constForms`), each accepted with `[0 x i8]`.
   Also at build time, the import's verdict (`MojoProofTest.SymStatic.importMsg`: the parse,
   then `Module.check`; the message checked): the static check
   refuses a module whose uncalled helper has a `vector.extract` at an index that is not a
   multiple of the result's length, or a `select nnan`, naming the function, block and statement;
   the operand typing refuses a vector constant of another number of elements than its written
   type's, an element written at another type than the constant's element type, a register
   written at another type than its definition's, a call whose result or argument types differ
   from its callee's declaration (an intrinsic, without and with `nocreateundeforpoison`, and a
   defined function, its argument count too) and a `ret` of another type than the function's,
   naming the function, block, statement and operand and both types; each neighbour is accepted,
   as are `vector.extract`'s index written `i64 zeroinitializer` and `select contract` on an
   array, a nested array and a homogeneous struct of floating-point type, while `select contract`
   on `{ float, i32 }` is refused. The operand typing also refuses an `insertvalue` of a value of
   another type than the member its indices reach, a `getelementptr` constant written at another
   type than the one its base and indices give, and a global written at another address space
   than its declaration's; the locals' check (`Func.defBad`) refuses a local no parameter or
   statement defines, a result name on a `store` or a `void` call (in a module built otherwise:
   in text the parser refuses the name first, at its line), and a statement whose written
   types give no result type (an `extractvalue` index past its type, an `extractelement` or
   `shufflevector` of a non-vector, a `getelementptr` base that is no pointer); each with its
   accepted neighbour. The locals' check also refuses a use whose definition does not dominate
   it: a self-use (`%x = add i32 1, %x`), a use before its definition in one block, an `if`
   arm's value used at the join without a `phi`, and a `phi`'s incoming value defined in a block
   that does not dominate the incoming block; a loop header's `phi` reading the loop body's value
   from the back edge, a value of a dominating block and a self-use in a block unreachable from
   the entry are accepted. The parser numbers unnamed values in order (parameters, block labels,
   results) and refuses a number out of sequence; a `void` call takes no number. The operand
   typing refuses an `extractvalue` or `insertvalue` with no index (at the parse),
   `insertelement`'s element at another type than the vector's element type, an index of
   `insertelement` or `extractelement` that is no integer, `shufflevector`'s second vector at
   another type than the first's or a mask that is not a vector of `i32`, a `getelementptr`
   instruction or constant whose vector arguments differ in lane count, a global initializer
   that writes a global at another address space than its declaration's, and a global no global
   or function declares; each with its accepted neighbour (a function's name is a global of
   address space 0).
3. The corpus: for every file in `tests/corpus/MANIFEST.tsv`, the SHA-256 equals the manifest's,
   the file parses, printing it gives the file's tokens (`printDiff`), `parse (print m) = m`, and
   the closure check either accepts it or refuses it with exactly the reason listed in
   `tests/corpus/REFUSALS.tsv` (and every listed file is refused).
4. The evaluator on `vector_addition` and `tiled_matmul` (`MojoProofTest.Eval`).

Exits with status 1 on any failure. With the first argument `gpu`, it is instead the comparison of
a GPU run with the evaluator, `MojoProofTest.Gpu.main` on the other arguments, compiled (the
run of `lean --run tests/gpu/Compare.lean` interprets it).
-/

open MojoProof MojoProof.LLVM
open MojoProofTest.SymStatic (importMsg)

/-- Example vectors of FIPS 180-4 (and the empty message). -/
def shaVectors : List (String × String) :=
  [("", "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855"),
   ("abc", "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"),
   ("abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq",
    "248d6a61d20638b8e5c026930c3e6039a33ce45964ff2167f6ecedd419db06c1")]

/-- A kernel whose loop's back edge is a branch to the entry block `%entry`, which LLVM's verifier
refuses (the entry block has no predecessors) and `Module.check` refuses. -/
def entryBranch : String :=
  "define ptx_kernel void @k(ptr %0) {\nentry:\n  %v = load i32, ptr %0, align 4\n" ++
  "  %c = icmp eq i32 %v, 7\n  br i1 %c, label %done, label %set\nset:\n" ++
  "  store i32 7, ptr %0, align 4\n  br label %entry\ndone:\n  ret void\n}\n"

/-- `entryBranch`'s neighbour without the branch to the entry block: the entry block branches to a
loop header `%head`, the back edge's target, and the importer accepts it. -/
def entryBranchTwin : String :=
  "define ptx_kernel void @k(ptr %0) {\nentry:\n  br label %head\nhead:\n" ++
  "  %v = load i32, ptr %0, align 4\n  %c = icmp eq i32 %v, 7\n" ++
  "  br i1 %c, label %done, label %set\nset:\n  store i32 7, ptr %0, align 4\n" ++
  "  br label %head\ndone:\n  ret void\n}\n"

#guard importBytes (Target.nvptx.layoutLine ++ entryBranchTwin).toUTF8 matches .ok _

/-- A kernel whose entry block starts with a `phi`, which LangRef ("Functions") forbids (the entry
block has no predecessors). The importer's source check refuses it first: the `phi`'s one pair names
`%dead`, which does not branch to the entry block (a pair whose block does branch there is a branch
to the entry block). `Module.check`'s own rule for it is tested at the start, in
`MojoProofTest.StartAttrs`. -/
def entryPhi : String :=
  "define ptx_kernel void @k() {\nentry:\n  %v = phi i32 [0, %dead]\n  ret void\n" ++
  "dead:\n  ret void\n}\n"

/-- `entryPhi`'s neighbour with the `phi` in a loop header `%head` after the entry block, which
the importer accepts. -/
def entryPhiTwin : String :=
  "define ptx_kernel void @k(ptr %0) {\nentry:\n  br label %head\nhead:\n" ++
  "  %i = phi i32 [0, %entry], [%j, %head]\n  store i32 %i, ptr %0, align 4\n" ++
  "  %j = add i32 %i, 1\n  %c = icmp eq i32 %j, 4\n  br i1 %c, label %done, label %head\n" ++
  "done:\n  ret void\n}\n"

#guard importBytes (Target.nvptx.layoutLine ++ entryPhiTwin).toUTF8 matches .ok _

/-- A kernel storing `v` of type `t` through its argument. -/
def storeText (t v : String) : String :=
  s!"define ptx_kernel void @k(ptr %0) \{\n  store {t} {v}, ptr %0, align 1\n  ret void\n}\n"

-- The `i8` neighbour of the refused `store void` kernels is accepted.
#guard importBytes (Target.nvptx.layoutLine ++ storeText "i8" "0").toUTF8 matches .ok _

/-- A kernel with parameters `ps` and body `b` (before its `ret void`). -/
def kernelText (ps b : String) : String :=
  s!"define ptx_kernel void @k({ps}) \{\n{b}  ret void\n}\n"

/-- A kernel `define ptx_kernel void @k() #0 { ret void }` whose attribute group `#0` holds the
attributes `g`. -/
def groupText (g : String) : String :=
  s!"attributes #0 = \{ {g} }\ndefine ptx_kernel void @k() #0 \{\n  ret void\n}\n"

-- The neighbours of the refused types with no size and alignments, with a sized type (`[0 x i8]`)
-- or an alignment LangRef allows (`2 ^ 32`, the largest; 0 on a global, the ABI alignment), are
-- accepted.
#guard importBytes (Target.nvptx.layoutLine ++
  kernelText "ptr byval([0 x i8]) %0" "").toUTF8 matches .ok _
-- The neighbours of the refused `byval` parameters (an `i32` marked byval, a pointer marked byval
-- twice): a pointer marked byval once, with a scalar's or a struct's type, is accepted.
#guard importBytes (Target.nvptx.layoutLine ++
  kernelText "ptr byval(i32) %0" "").toUTF8 matches .ok _
#guard importBytes (Target.nvptx.layoutLine ++
  kernelText "ptr byval({ ptr, i64 }) %0" "").toUTF8 matches .ok _
-- The neighbours of the refused operand classes (the `refusals` list): `add nsw i32`, `fadd
-- contract float`, `fadd <2 x float>`, `icmp eq ptr`, `fcmp oeq float`; and of the `label`
-- result: an `i32` result.
#guard [kernelText "i32 %0" "  %r = add nsw i32 %0, %0\n",
  kernelText "float %0" "  %r = fadd contract float %0, %0\n",
  kernelText "<2 x float> %0" "  %r = fadd <2 x float> %0, %0\n",
  kernelText "ptr %0" "  %r = icmp eq ptr %0, %0\n",
  kernelText "float %0" "  %r = fcmp oeq float %0, %0\n",
  "define i32 @f() {\n  ret i32 0\n}\n"].all
  fun s => importBytes (Target.nvptx.layoutLine ++ s).toUTF8 matches .ok _
-- The neighbours of the refused operand classes at fixed positions (the `refusals` list): a
-- `load`'s and a `store`'s address of type `ptr`, an `alloca`'s count of type `i32`,
-- `atomicrmw add` of an `i32` and `atomicrmw fadd` of a `float` on a `ptr`.
#guard [kernelText "ptr %0" "  %r = load i32, ptr %0, align 4\n",
  kernelText "ptr %0" "  store i32 7, ptr %0, align 4\n",
  kernelText "i32 %0" "  %r = alloca i8, i32 %0, align 1\n",
  kernelText "ptr %0, i32 %1" "  %r = atomicrmw add ptr %0, i32 %1 monotonic, align 4\n",
  kernelText "ptr %0, float %1" "  %r = atomicrmw fadd ptr %0, float %1 monotonic, align 4\n"].all
  fun s => importBytes (Target.nvptx.layoutLine ++ s).toUTF8 matches .ok _
-- The neighbours of the refused attributes on a value of another type (the `refusals` list): a
-- `range` of the parameter's integer type, of a vector of integers' element type, wrapping or
-- the empty `0, 0`, on an `i32` result and at a call's `i32` argument; `immarg` on a parameter of
-- an intrinsic's declaration; `elementtype` on a pointer argument of an intrinsic's call.
#guard [kernelText "i32 range(i32 0, 2) %0" "", kernelText "<2 x i32> range(i32 0, 2) %0" "",
  kernelText "i32 range(i32 -1, 1) %0" "", kernelText "i8 range(i8 0, 0) %0" "",
  kernelText "i8 range(i8 -128, 255) %0" "",
  "define range(i32 0, 2) i32 @f() {\n  ret i32 0\n}\n",
  "define void @h(i32 %0) {\n  ret void\n}\n" ++
    "define ptx_kernel void @k(i32 %0, ptr %1) {\n  call void @h(i32 range(i32 0, 2) 0)\n" ++
    "  ret void\n}\n",
  "declare <2 x i32> @llvm.vector.extract.v2i32.v4i32(<4 x i32>, i64 immarg)\n",
  "declare void @llvm.lifetime.start.p0(ptr)\n" ++
    "define ptx_kernel void @k() {\n  %a = alloca i32, align 4\n" ++
    "  call void @llvm.lifetime.start.p0(ptr elementtype(i32) %a)\n  ret void\n}\n"].all
  fun t => importBytes (Target.nvptx.layoutLine ++ t).toUTF8 matches .ok _
-- The neighbours of the refused attributes of pointers on a value of another type (the
-- `refusals` list): each on a pointer parameter, `align` on a vector of pointers, `noalias` on a
-- pointer result and `nonnull` at a call's pointer argument.
#guard [kernelText ("ptr nonnull align 4 dereferenceable(8) noalias captures(none) readonly %0, " ++
    "ptr dereferenceable_or_null(8) nocapture writeonly %1, ptr readnone %2") "",
  kernelText "<2 x ptr> align 8 %0" "",
  "define noalias ptr @f() {\n  ret ptr null\n}\n",
  "define void @p(ptr %0) {\n  ret void\n}\n" ++
    "define ptx_kernel void @k(i32 %0, ptr %1) {\n  call void @p(ptr nonnull %1)\n" ++
    "  ret void\n}\n"].all
  fun t => importBytes (Target.nvptx.layoutLine ++ t).toUTF8 matches .ok _
#guard importBytes (Target.nvptx.layoutLine ++
  kernelText "ptr %0" "  %p = alloca [0 x i8], align 1\n").toUTF8 matches .ok _
-- The neighbours of the refused kernel result, `byref`, `sret`, payloads and pairs (the
-- `refusals` list): `byref(i32)` on a `ptr` parameter, `sret(i32)` on one of a `void` function,
-- `memory(argmem: read)`, `memory(read, argmem: readwrite)`, `captures(none)`, `captures(ret:
-- address, provenance)` and `noinline` alone.
#guard ["define void @h(ptr byref(i32) %0) {\n  ret void\n}\n",
  "define void @h(ptr sret(i32) %0) {\n  ret void\n}\n",
  groupText "memory(argmem: read)",
  groupText "memory(read, argmem: readwrite)",
  kernelText "ptr captures(none) %0, ptr captures(ret: address, provenance) %1" "",
  groupText "noinline"].all
  fun t => importBytes (Target.nvptx.layoutLine ++ t).toUTF8 matches .ok _
#guard importBytes (Target.nvptx.layoutLine ++
  kernelText "ptr %0" "  store i8 1, ptr %0, align 4294967296\n").toUTF8 matches
  .ok _
#guard importBytes (Target.nvptx.layoutLine ++
  "@g = internal addrspace(3) global i8 undef, align 0\n" ++
  kernelText "ptr %0" "").toUTF8 matches .ok _

/-- A kernel `@k(ptr %out)` storing the constant `c` of type `t` through `%out`. -/
def constStore (t c : String) : String :=
  s!"define ptx_kernel void @k(ptr %out) \{\nentry:\n  store {t} {c}, ptr %out, align 8\n" ++
  "  ret void\n}\n"

/-- The constant `getelementptr` of source type `t` from `null` by `i64 0`. -/
def nullGep (t : String) : String := s!"getelementptr ({t}, ptr null, i64 0)"

/-- A kernel storing a constant `getelementptr` of source type `void`, which has no size
(LangRef, "Void Type"), though both of the `store`'s operands are of type `ptr`; it is
`constStore "ptr" (nullGep "void")`. -/
def unsizedGep : String :=
  "define ptx_kernel void @k(ptr %out) {\nentry:\n" ++
  "  store ptr getelementptr (void, ptr null, i64 0), ptr %out, align 8\n  ret void\n}\n"

#guard unsizedGep = constStore "ptr" (nullGep "void")

/--
info: "operand or result of type void, which has no size, in '@k' (block '%entry',
statement 0)"
-/
#guard_msgs (whitespace := lax) in
#eval importMsg unsizedGep

/-- info: "ok" -/
#guard_msgs in
#eval importMsg (constStore "ptr" (nullGep "[0 x i8]"))

/-- Module texts holding the constant `nullGep t` in each other form the importer's traversal of
constants reaches (`Value.tys`), by name: as the base and, through `ptrtoint`, the index of another
constant `getelementptr`; under a cast; as the element of a vector, an array and a struct constant
and of a `splat`; as a call's argument; as a returned value; through `ptrtoint` and `trunc` as a
conditional branch's condition; and in a global's initializer. -/
def constForms (t : String) : List (String × String) :=
  let g := nullGep t
  [("gep base", constStore "ptr" s!"getelementptr (i8, ptr {g}, i64 1)"),
   ("gep index", constStore "ptr" s!"getelementptr (i8, ptr null, i64 ptrtoint (ptr {g} to i64))"),
   ("cast", constStore "i64" s!"ptrtoint (ptr {g} to i64)"),
   ("vector", constStore "<1 x ptr>" s!"<ptr {g}>"),
   ("array", constStore "[1 x ptr]" s!"[ptr {g}]"),
   ("struct", constStore "{ ptr }" s!"\{ ptr {g} }"),
   ("splat", constStore "<2 x ptr>" s!"splat (ptr {g})"),
   ("call", "define void @h(ptr %p) {\n  ret void\n}\n" ++
     kernelText "ptr %out" s!"  call void @h(ptr {g})\n"),
   ("ret", s!"define ptr @f() \{\n  ret ptr {g}\n}\n"),
   ("br", s!"define void @f() \{\n  br i1 trunc (i64 ptrtoint (ptr {g} to i64) to i1), " ++
     "label %a, label %b\na:\n  ret void\nb:\n  ret void\n}\n"),
   ("global", s!"@q = global ptr {g}\n")]

/--
info: [("gep base", "operand or result of type void, which has no size, in '@k'
  (block '%entry', statement 0)"),
  ("gep index", "operand or result of type void, which has no size, in '@k'
  (block '%entry', statement 0)"),
  ("cast", "operand or result of type void, which has no size, in '@k'
  (block '%entry', statement 0)"),
  ("vector", "operand or result of type void, which has no size, in '@k'
  (block '%entry', statement 0)"),
  ("array", "operand or result of type void, which has no size, in '@k'
  (block '%entry', statement 0)"),
  ("struct", "operand or result of type void, which has no size, in '@k'
  (block '%entry', statement 0)"),
  ("splat", "operand or result of type void, which has no size, in '@k'
  (block '%entry', statement 0)"),
  ("call", "operand or result of type void, which has no size, in '@k'
  (block '%0', statement 0)"),
  ("ret", "terminator operand of type void, which has no size, in '@f' (block '%0')"),
  ("br", "terminator operand of type void, which has no size, in '@f' (block '%0')"),
  ("global", "initializer of global '@q' holds type void, which has no size")]
-/
#guard_msgs (whitespace := lax) in
#eval (constForms "void").map fun (n, s) => (n, importMsg s)

-- With the sized source type `[0 x i8]`, every form is accepted.
#guard (constForms "[0 x i8]").all fun (_, s) => importMsg s == "ok"

/-- A module of the helper `@h(<4 x i32> %0, float %1)`, which nothing calls, whose one block sets
`%3` to `s` and returns, with the declarations `decls`, and the kernel `@k(ptr %0)`, which
returns. -/
def helperText (decls s : String) : String :=
  decls ++ s!"define void @h(<4 x i32> %0, float %1) \{\n  %3 = {s}\n  ret void\n}\n" ++
  "define ptx_kernel void @k(ptr %0) {\n  ret void\n}\n"

/-- The kernel `@k(i32 %0, ptr %1)`, whose one block is `b` then `ret void`, with the declarations
or definitions `decls`. -/
def typedText (decls b : String) : String :=
  decls ++ s!"define ptx_kernel void @k(i32 %0, ptr %1) \{\n{b}  ret void\n}\n"

/-- The declaration of `llvm.vector.extract` of `<2 x i32>` from `<4 x i32>`, its index
`immarg`. -/
def ext24 : String := "declare <2 x i32> @llvm.vector.extract.v2i32.v4i32(<4 x i32>, i64 immarg)\n"

/-- The declaration of `llvm.vector.extract` of `<4 x i32>` from `<8 x i32>`, its index `immarg`,
with the function attribute `nocreateundeforpoison` if `attr`. -/
def ext48 (attr : Bool) : String :=
  "declare <4 x i32> @llvm.vector.extract.v4i32.v8i32(<8 x i32>, i64 immarg)" ++
  (if attr then " #0\nattributes #0 = { nocreateundeforpoison }\n" else "\n")

/-- The defined function `@h(i32 %0)`, which returns. -/
def hDef : String := "define void @h(i32 %0) {\n  ret void\n}\n"

/-- The definition `@g(ptr byval(i32) %0)`, whose one parameter is marked `byval(i32)`. -/
def gDef : String := "define void @g(ptr byval(i32) %0) {\n  ret void\n}\n"

/-- The definition `@p(ptr %0)`, a function whose one parameter is an unmarked pointer. -/
def pDef : String := "define void @p(ptr %0) {\n  ret void\n}\n"

/-- The definition `@q(ptr byref(i32) %0)`, whose one parameter is marked `byref(i32)`. -/
def qDef : String := "define void @q(ptr byref(i32) %0) {\n  ret void\n}\n"

-- The accepted neighbours of the import refusals of `byval` at a call, on a result and in an
-- attribute group (the `refusals` list): a pointer argument marked `byval(i32)` once, at a call
-- of `@g`, whose parameter is marked so too; the unmarked call `@h(i32 0)`; the unmarked pointer
-- argument of `@p`, whose parameter is unmarked; a result marked `noundef`; a group holding the
-- function attribute `nounwind`, named by a kernel.
#guard importBytes (Target.nvptx.layoutLine ++
  typedText gDef "  call void @g(ptr byval(i32) %1)\n").toUTF8 matches .ok _
#guard importBytes (Target.nvptx.layoutLine ++
  typedText hDef "  call void @h(i32 0)\n").toUTF8 matches .ok _
#guard importBytes (Target.nvptx.layoutLine ++
  typedText pDef "  call void @p(ptr %1)\n").toUTF8 matches .ok _
-- The accepted neighbours of the call boundary's and the signature's refusals: `byref(i32)` and
-- `zeroext` on both sides; `nonnull`, an optimization attribute, at the call only; `returned` on
-- the `i32` parameter of an `i32` function and on the `ptr` one of a `ptr` function, and a call
-- of the first; the default before a location in `memory`.
#guard [typedText qDef "  call void @q(ptr byref(i32) %1)\n",
  typedText "define void @z(i8 zeroext %0) {\n  ret void\n}\n" "  call void @z(i8 zeroext 0)\n",
  typedText pDef "  call void @p(ptr nonnull %1)\n",
  typedText "define i32 @h(i32 returned %0) {\n  ret i32 %0\n}\n"
    "  %r = call i32 @h(i32 returned %0)\n",
  "define ptr @h(ptr returned %0) {\n  ret ptr %0\n}\n",
  groupText "memory(write, argmem: read)"].all
  fun t => importBytes (Target.nvptx.layoutLine ++ t).toUTF8 matches .ok _
#guard importBytes (Target.nvptx.layoutLine ++
  "define noundef i32 @f() {\n  ret i32 0\n}\n").toUTF8 matches .ok _
-- The accepted neighbours of the refused kinds of value, signatures, integer flags and fast-math
-- flags (the `refusals` list): a result marked `zeroext`, an `i8` parameter marked `signext`; a
-- declaration's parameter marked `immarg`, and `immarg` with `range`; `or disjoint`,
-- `sdiv exact`, `add nuw nsw`, `shl nsw`, `getelementptr inbounds nuw`; `call fast` of a `float`
-- function.
#guard ["define zeroext i8 @h() {\n  ret i8 0\n}\n", kernelText "i8 signext %0" "",
  "declare void @llvm.nvvm.cp.async.wait.group(i32 immarg)\n",
  "declare void @llvm.nvvm.cp.async.wait.group(i32 immarg range(i32 0, 8))\n",
  kernelText "i32 %0" "  %r = or disjoint i32 %0, 1\n",
  kernelText "i32 %0" "  %r = sdiv exact i32 %0, 1\n",
  kernelText "i32 %0" "  %r = add nuw nsw i32 %0, 1\n",
  kernelText "i32 %0" "  %r = shl nsw i32 %0, 1\n",
  kernelText "ptr %0" "  %r = getelementptr inbounds nuw i8, ptr %0, i64 1\n",
  "define float @g(float %0) {\n  ret float %0\n}\n" ++
    kernelText "ptr %0" "  %x = call fast float @g(float 1.0)\n"].all
  fun t => importBytes (Target.nvptx.layoutLine ++ t).toUTF8 matches .ok _
-- The neighbours of the refused placements (the `refusals` list: `noundef` in a group, `sret` on
-- a result): `noundef` and `sret(i32)` on a kernel's parameter; and of the refused width
-- `i8388609`: a parameter of type `i8388608`, the widest LangRef allows.
#guard [kernelText "i32 noundef %0" "", kernelText "ptr sret(i32) %0" "",
  kernelText "i8388608 %0" ""].all
  fun t => importBytes (Target.nvptx.layoutLine ++ t).toUTF8 matches .ok _
#guard importBytes (Target.nvptx.layoutLine ++
  "attributes #0 = { nounwind }\ndefine ptx_kernel void @k() #0 {\n  ret void\n}\n").toUTF8
  matches .ok _

/-- The declaration of the intrinsic `llvm.nvvm.read.ptx.sreg.tid.x`. -/
def tidX : String := "declare i32 @llvm.nvvm.read.ptx.sreg.tid.x()\n"

-- Import refusals by the static check (`Module.check` runs `Func.staticBadAt` on every defined
-- function, called or not): the uncalled helper's `vector.extract` at index 1 and its
-- `select nnan` on a float; the neighbours, index 2 and `select contract`, are accepted.
/--
info: ["unsupported: @llvm.vector.extract.v2i32.v4i32 at index 1, not a multiple of the result's
  2 lanes with the result inside the source's 4 lanes in '@h' (block '%2', statement 0)", "ok",
  "unsupported: select with the fast-math flags nnan on a floating-point result: only contract,
  on a floating-point result, is admitted in '@h' (block '%2', statement 0)", "ok"]
-/
#guard_msgs (whitespace := lax) in
#eval [helperText ext24 "call <2 x i32> @llvm.vector.extract.v2i32.v4i32(<4 x i32> %0, i64 1)",
  helperText ext24 "call <2 x i32> @llvm.vector.extract.v2i32.v4i32(<4 x i32> %0, i64 2)",
  helperText "" "select nnan i1 true, float %1, float %1",
  helperText "" "select contract i1 true, float %1, float %1"].map importMsg

-- Import refusals by the operand typing (`Func.typeBad`), each followed by its accepted
-- neighbour: a vector constant of one element at type `<2 x i32>`, a `float` element in a
-- constant of `i32` elements, and `%3` (an `add i32`) written at type `float`.
/--
info: ["type mismatch in '@k' (block '%2', statement 0, operand 1): a vector constant of 1
  element, of type <1 x i32>, written at type <2 x i32>", "ok",
  "type mismatch in '@k' (block '%2', statement 0, operand 0): an element written at type float
  in a constant of elements of type i32", "ok",
  "type mismatch in '@k' (block '%2', statement 1, operand 0): %3 of type i32 written at type
  float", "ok"]
-/
#guard_msgs (whitespace := lax) in
#eval [typedText "" "  %3 = select i1 true, <2 x i32> <i32 7>, <2 x i32> zeroinitializer\n",
  typedText "" "  %3 = select i1 true, <2 x i32> <i32 7, i32 8>, <2 x i32> zeroinitializer\n",
  typedText "" "  store <2 x i32> <i32 1, float 2.0>, ptr %1, align 8\n",
  typedText "" "  store <2 x i32> <i32 1, i32 2>, ptr %1, align 8\n",
  typedText "" "  %3 = add i32 %0, 1\n  %4 = fadd float %3, 1.0\n",
  typedText "" "  %3 = add i32 %0, 1\n  %4 = add i32 %3, 1\n"].map importMsg

-- Import refusals by the operand typing of a call against its callee's declaration, without and
-- with `nocreateundeforpoison`: `vector.extract.v4i32.v8i32` written with the result
-- `<2 x i32>`, then with the argument `<2 x i32>`; the call as declared is accepted.
/--
info: [("without", ["type mismatch in '@k' (block '%2', statement 0): a call of
  @llvm.vector.extract.v4i32.v8i32 whose result is written at type <2 x i32>, declared
  <4 x i32>", "type mismatch in '@k' (block '%2', statement 0): argument 0 of a call of
  @llvm.vector.extract.v4i32.v8i32 written at type <2 x i32>, declared <8 x i32>", "ok"]),
  ("with", ["type mismatch in '@k' (block '%2', statement 0): a call of
  @llvm.vector.extract.v4i32.v8i32 whose result is written at type <2 x i32>, declared
  <4 x i32>", "type mismatch in '@k' (block '%2', statement 0): argument 0 of a call of
  @llvm.vector.extract.v4i32.v8i32 written at type <2 x i32>, declared <8 x i32>", "ok"])]
-/
#guard_msgs (whitespace := lax) in
#eval [false, true].map fun a => (if a then "with" else "without",
  ["<2 x i32> @llvm.vector.extract.v4i32.v8i32(<2 x i32> zeroinitializer, i64 0)",
   "<4 x i32> @llvm.vector.extract.v4i32.v8i32(<2 x i32> zeroinitializer, i64 0)",
   "<4 x i32> @llvm.vector.extract.v4i32.v8i32(<8 x i32> zeroinitializer, i64 4)"].map fun c =>
    importMsg (typedText (ext48 a) s!"  %3 = call {c}\n"))

-- Import refusals by the operand typing of a call of the defined `@h(i32 %0)`: an argument of
-- type `i64`, two arguments, a result of type `i32`; the call `@h(i32 %0)` is accepted. A `ret`
-- of type `i64` in a function of result type `i32` is refused, `ret i32 0` accepted.
/--
info: ["type mismatch in '@k' (block '%2', statement 0): argument 0 of a call of @h written at
  type i64, declared i32", "type mismatch in '@k' (block '%2', statement 0): a call of @h with 2
  arguments, declared with 1 parameter", "type mismatch in '@k' (block '%2', statement 0): a call
  of @h whose result is written at type i32, declared void", "ok", "type mismatch in '@f' (block
  '%0', terminator): ret written at type i64, the function's result type i32", "ok"]
-/
#guard_msgs (whitespace := lax) in
#eval [typedText hDef "  call void @h(i64 0)\n", typedText hDef "  call void @h(i32 0, i32 1)\n",
  typedText hDef "  %3 = call i32 @h(i32 0)\n", typedText hDef "  call void @h(i32 %0)\n",
  "define i32 @f() {\n  ret i64 0\n}\n", "define i32 @f() {\n  ret i32 0\n}\n"].map importMsg

-- Accepted at import: `vector.extract` with the `immarg` index written `i64 zeroinitializer` and
-- `i64 0`, and `select contract` on `[2 x float]`, `{ float, float }` and
-- `[2 x [3 x <2 x half>]]` (LangRef's floating-point types, `Ty.floating`); refused: `select
-- contract` on `{ float, i32 }`, on the array of structs `[2 x { float, float }]` and on the
-- struct of arrays `{ [2 x float], [2 x float] }`, none of them of a floating-point type.
/--
info: ["ok", "ok", "ok", "ok", "ok", "unsupported: select with the fast-math flags contract on a
  non-floating-point result: only contract, on a floating-point result, is admitted in '@k'
  (block '%2', statement 0)", "unsupported: select with the fast-math flags contract on a
  non-floating-point result: only contract, on a floating-point result, is admitted in '@k'
  (block '%2', statement 0)", "unsupported: select with the fast-math flags contract on a
  non-floating-point result: only contract, on a floating-point result, is admitted in '@k'
  (block '%2', statement 0)"]
-/
#guard_msgs (whitespace := lax) in
#eval ["<2 x i32> @llvm.vector.extract.v2i32.v4i32(<4 x i32> zeroinitializer, i64 zeroinitializer)",
  "<2 x i32> @llvm.vector.extract.v2i32.v4i32(<4 x i32> zeroinitializer, i64 0)"].map
    (fun c => importMsg (typedText ext24 s!"  %3 = call {c}\n")) ++
  ["[2 x float] [float 1.0, float 2.0], [2 x float] zeroinitializer",
   "{ float, float } zeroinitializer, { float, float } zeroinitializer",
   "[2 x [3 x <2 x half>]] zeroinitializer, [2 x [3 x <2 x half>]] zeroinitializer",
   "{ float, i32 } zeroinitializer, { float, i32 } zeroinitializer",
   "[2 x { float, float }] zeroinitializer, [2 x { float, float }] zeroinitializer",
   "{ [2 x float], [2 x float] } zeroinitializer, { [2 x float], [2 x float] } zeroinitializer"
  ].map fun a =>
    importMsg (typedText "" s!"  %3 = select contract i1 true, {a}\n")

-- Import refusals by the operand typing (`Func.typeBad`), each followed by its accepted
-- neighbour: an `insertvalue` of a `float` into the `i32` member of `{ i32 }` (the `float` member
-- of `{ float }`); a `getelementptr` constant of type `ptr` (a pointer base, scalar indices)
-- written at type `<2 x ptr>` (at `ptr`, and with a vector index at its vector type
-- `<2 x ptr>`); the global `@g` of address space 3 written at `ptr` (at `ptr addrspace(3)`), and
-- of address space 0 written at `ptr addrspace(3)` (at `ptr`).
/--
info: ["type mismatch in '@k' (block '%2', statement 0): insertvalue of a value written at type
  float into a member of type i32", "ok",
  "type mismatch in '@k' (block '%2', statement 0, operand 0): a getelementptr constant of type
  ptr written at type <2 x ptr>", "ok", "ok",
  "type mismatch in '@k' (block '%2', statement 0, operand 1): the global @g of address space 3
  written at type ptr", "ok",
  "type mismatch in '@k' (block '%2', statement 0, operand 1): the global @g of address space 0
  written at type ptr addrspace(3)", "ok"]
-/
#guard_msgs (whitespace := lax) in
#eval [typedText "" "  %3 = insertvalue { i32 } zeroinitializer, float 1.0, 0\n",
  typedText "" "  %3 = insertvalue { float } zeroinitializer, float 1.0, 0\n",
  typedText "" "  store <2 x ptr> getelementptr (i8, ptr null, i32 0), ptr %1, align 16\n",
  typedText "" "  store ptr getelementptr (i8, ptr null, i32 0), ptr %1, align 8\n",
  typedText "" ("  store <2 x ptr> getelementptr (i8, ptr null, <2 x i32> <i32 0, i32 1>), " ++
    "ptr %1, align 16\n"),
  typedText "@g = internal addrspace(3) global i32 undef, align 4\n"
    "  store i32 1, ptr @g, align 4\n",
  typedText "@g = internal addrspace(3) global i32 undef, align 4\n"
    "  store i32 1, ptr addrspace(3) @g, align 4\n",
  typedText "@g = internal global i32 undef, align 4\n"
    "  store i32 1, ptr addrspace(3) @g, align 4\n",
  typedText "@g = internal global i32 undef, align 4\n"
    "  store i32 1, ptr @g, align 4\n"].map importMsg

-- Import refusals by the locals' check (`Func.defBad`), each followed by its accepted neighbour:
-- `%ghost`, which nothing defines, as a statement's operand (`%0`) and as a `ret`'s (`ret i32 0`);
-- a result name on a `store` and on a call of the `void` `@h` (the store and the call without
-- one), which the parser refuses first, at the name's line; an `extractvalue` at index 1 of
-- `{ i32 }` and at index 2 of `[2 x i32]` (index 0 and 1);
-- an `extractelement` of an `i32` (of a `<2 x i32>`); a `shufflevector` of `i32`s (of
-- `<2 x i32>`s); a `getelementptr` on an `i32` base (on the `ptr` `%1`).
/--
info: ["not well formed: %ghost, which no parameter or statement defines in '@k' (block '%2',
  statement 0)", "ok",
  "not well formed: %ghost, which no parameter or statement defines in '@f' (block '%0',
  terminator)", "ok",
  "line 2: a result name on an instruction that has no result, a store or a call of type void
  (LangRef, \"Void Type\": \"The void type does not represent any value\")", "ok",
  "line 5: a result name on an instruction that has no result, a store or a call of type void
  (LangRef, \"Void Type\": \"The void type does not represent any value\")", "ok",
  "not well formed: extractvalue at indices 1, not within the type { i32 } in '@k' (block '%2',
  statement 0)", "ok",
  "not well formed: extractvalue at indices 2, not within the type [2 x i32] in '@k' (block '%2',
  statement 0)", "ok",
  "not well formed: extractelement of an operand of type i32, no vector in '@k' (block '%2',
  statement 0)", "ok",
  "not well formed: shufflevector of an operand of type i32 with a mask of type <2 x i32>, not
  both vectors in '@k' (block '%2', statement 0)", "ok",
  "not well formed: getelementptr whose base is written at type i32, no pointer or vector of
  pointers in '@k' (block '%2', statement 0)", "ok"]
-/
#guard_msgs (whitespace := lax) in
#eval [typedText "" "  %3 = add i32 %ghost, 1\n", typedText "" "  %3 = add i32 %0, 1\n",
  "define i32 @f() {\n  ret i32 %ghost\n}\n", "define i32 @f() {\n  ret i32 0\n}\n",
  typedText "" "  %bad = store i32 1, ptr %1, align 4\n",
  typedText "" "  store i32 1, ptr %1, align 4\n",
  typedText hDef "  %bad = call void @h(i32 0)\n", typedText hDef "  call void @h(i32 0)\n",
  typedText "" "  %3 = extractvalue { i32 } zeroinitializer, 1\n",
  typedText "" "  %3 = extractvalue { i32 } zeroinitializer, 0\n",
  typedText "" "  %3 = extractvalue [2 x i32] zeroinitializer, 2\n",
  typedText "" "  %3 = extractvalue [2 x i32] zeroinitializer, 1\n",
  typedText "" "  %3 = extractelement i32 %0, i32 0\n",
  typedText "" "  %3 = extractelement <2 x i32> zeroinitializer, i32 0\n",
  typedText "" "  %3 = shufflevector i32 %0, i32 %0, <2 x i32> zeroinitializer\n",
  typedText "" ("  %3 = shufflevector <2 x i32> zeroinitializer, <2 x i32> zeroinitializer, " ++
    "<2 x i32> zeroinitializer\n"),
  typedText "" "  %3 = getelementptr i8, i32 %0, i64 1\n",
  typedText "" "  %3 = getelementptr i8, ptr %1, i64 1\n"].map importMsg

-- A module built otherwise, which the parser does not read, reaches the locals' check with a
-- result name on a `store` or a `void` call (`Stmt.defBad`).
#guard Stmt.defBad {}
    { res := some 0, inst := .store false ⟨.int 32, .int 1⟩ ⟨.ptr 0, .loc 1⟩ (some 4) } ==
  some "a result name on a store, which has no result"
#guard Stmt.defBad {} { res := some 0, inst := .call {} .void (.fn "h") [] } ==
  some "a result name on a call of result type void, which has no result"
#guard Stmt.defBad {} { res := none, inst := .call {} .void (.fn "h") [] } == none

/-- The function `@f(i1 %c)`: block `%entry` sets `%a` and branches on `%c` to `%then` or
`%else`, which run `t` and `e` and branch to `%join`, which runs `j` and returns the `i32` `r`. -/
def diamond (t e j r : String) : String :=
  "define i32 @f(i1 %c) {\nentry:\n  %a = add i32 1, 2\n  br i1 %c, label %then, label %else\n" ++
  s!"then:\n{t}  br label %join\nelse:\n{e}  br label %join\njoin:\n{j}  ret i32 {r}\n}\n"

/-- The loop of `@f(i32 %n)`: the header `%loop`'s `phi` reads `%j`, which the loop's own block
defines after it, from the back edge, and `%exit` returns `%j`. -/
def loopText : String :=
  "define i32 @f(i32 %n) {\nentry:\n  br label %loop\nloop:\n" ++
  "  %i = phi i32 [ 0, %entry ], [ %j, %loop ]\n  %j = add i32 %i, 1\n" ++
  "  %c = icmp slt i32 %j, %n\n  br i1 %c, label %loop, label %exit\nexit:\n  ret i32 %j\n}\n"

-- Import refusals by the dominance check (`Func.defBad` with `Func.dominance`), each followed by
-- its accepted neighbour: `%x = add i32 1, %x` (LangRef's example of a use its definition does
-- not dominate; `%x = add i32 1, %0`); `%b` used by the statement before the one that defines it
-- (the two swapped); the arm `%then`'s `%v` used at the join, which `%then` does not dominate
-- (the entry's `%a`, used in the arm and at the join); a `phi` whose incoming value from `%else`
-- is `%then`'s `%v` (from `%else`, the entry's `%a`). Accepted: a loop header's `phi` of a value
-- the loop's block defines after it, from the back edge (`loopText`), and a block the entry does
-- not reach whose `%x = add i32 1, %x` is not refused (LLVM's verifier counts every use there as
-- dominated).
/--
info: ["not well formed: %x, whose definition does not dominate this use in '@k' (block '%2',
  statement 0)", "ok",
  "not well formed: %b, whose definition does not dominate this use in '@k' (block '%2', statement
  0)", "ok",
  "not well formed: %v, whose definition does not dominate this use in '@f' (block '%join',
  terminator)", "ok",
  "not well formed: %v, whose definition does not dominate the incoming block '%else' in '@f'
  (block '%join', statement 0)", "ok", "ok", "ok"]
-/
#guard_msgs (whitespace := lax) in
#eval [typedText "" "  %x = add i32 1, %x\n", typedText "" "  %x = add i32 1, %0\n",
  typedText "" "  %a = add i32 %b, 1\n  %b = add i32 %0, 1\n",
  typedText "" "  %b = add i32 %0, 1\n  %a = add i32 %b, 1\n",
  diamond "  %v = add i32 1, 2\n" "" "" "%v", diamond "  %v = add i32 %a, 1\n" "" "" "%a",
  diamond "  %v = add i32 1, 2\n" "" "  %r = phi i32 [ %v, %then ], [ %v, %else ]\n" "%r",
  diamond "  %v = add i32 1, 2\n" "" "  %r = phi i32 [ %v, %then ], [ %a, %else ]\n" "%r",
  loopText,
  "define void @f() {\nentry:\n  ret void\ndead:\n  %x = add i32 1, %x\n  br label %dead\n}\n"
  ].map importMsg

-- The numbering of unnamed values (LangRef, "Identifiers"): the unnamed `add` is `%0`, which
-- the `ret` reads (accepted); a `%0` after it, below the counter, is refused, as LLVM's parser
-- refuses it; an unlabeled block after a terminator takes the next number (`%0` after the
-- labeled entry) and is accepted.
/--
info: ["ok", "line 4: '%0' expected to be numbered '%1' or greater", "ok"]
-/
#guard_msgs (whitespace := lax) in
#eval ["define i32 @f() {\nentry:\n  add i32 1, 2\n  ret i32 %0\n}\n",
  "define i32 @f() {\nentry:\n  add i32 1, 2\n  %0 = add i32 3, 4\n  ret i32 %0\n}\n",
  "define void @f() {\nentry:\n  br label %0\n\n  ret void\n}\n"].map importMsg

-- The parse's result names, per function, block and statement: a `call void` keeps no result,
-- and the unnamed `add` after it is `%0`.
/-- info: [[], [[none, some "0"]]] -/
#guard_msgs in
#eval match parse ("declare void @g()\ndefine i32 @f() {\nentry:\n  call void @g()\n" ++
    "  add i32 1, 2\n  ret i32 %0\n}\n").toUTF8 with
  | .ok (m : Module) => m.funcs.toList.map fun (f : Func) =>
    f.blocks.toList.map fun (b : Block) => b.stmts.toList.map fun (s : Stmt) =>
      s.res.map (f.names.getD · "")
  | .error e => [[[some e]]]

-- Import refusals by the operand rules of the aggregate and vector instructions, each followed by
-- its accepted neighbour: `extractvalue` and `insertvalue` with no index (refused by the parser,
-- at the operand's line; with index 0 of `{ i32 }`); an `insertelement` of an `i64` into
-- `<1 x i32>` (of an `i32`), and at a `float` index; an `extractelement` at a `float` index (at
-- an `i32`); a `shufflevector` whose second vector is `<2 x float>` beside `<2 x i32>` (both
-- `<2 x i32>`), and one with the mask `<2 x i64>`.
/--
info: ["line 2: an extractvalue or insertvalue with no index", "ok",
  "line 2: an extractvalue or insertvalue with no index", "ok",
  "type mismatch in '@k' (block '%2', statement 0): insertelement of a value written at type i64
  into a vector of type <1 x i32>", "ok",
  "type mismatch in '@k' (block '%2', statement 0): insertelement at an index written at type
  float, no integer",
  "type mismatch in '@k' (block '%2', statement 0): extractelement at an index written at type
  float, no integer", "ok",
  "type mismatch in '@k' (block '%2', statement 0): shufflevector of a second vector written at
  type <2 x float>, the first written at type <2 x i32>", "ok",
  "type mismatch in '@k' (block '%2', statement 0): shufflevector with a mask written at type
  <2 x i64>, no vector of i32"]
-/
#guard_msgs (whitespace := lax) in
#eval [typedText "" "  %3 = extractvalue i32 7\n",
  typedText "" "  %3 = extractvalue { i32 } zeroinitializer, 0\n",
  typedText "" "  %3 = insertvalue i32 0, i32 7\n",
  typedText "" "  %3 = insertvalue { i32 } zeroinitializer, i32 7, 0\n",
  typedText "" "  %3 = insertelement <1 x i32> zeroinitializer, i64 4294967296, i32 0\n",
  typedText "" "  %3 = insertelement <1 x i32> zeroinitializer, i32 7, i32 0\n",
  typedText "" "  %3 = insertelement <1 x i32> zeroinitializer, i32 7, float 0.0\n",
  typedText "" "  %3 = extractelement <2 x i32> zeroinitializer, float 0.0\n",
  typedText "" "  %3 = extractelement <2 x i32> zeroinitializer, i32 1\n",
  typedText "" ("  %3 = shufflevector <2 x i32> zeroinitializer, <2 x float> zeroinitializer, " ++
    "<2 x i32> zeroinitializer\n"),
  typedText "" ("  %3 = shufflevector <2 x i32> zeroinitializer, <2 x i32> zeroinitializer, " ++
    "<2 x i32> <i32 0, i32 3>\n"),
  typedText "" ("  %3 = shufflevector <2 x i32> zeroinitializer, <2 x i32> zeroinitializer, " ++
    "<2 x i64> zeroinitializer\n")].map importMsg

-- Import refusals of vector `getelementptr`s whose vector arguments have different lane counts,
-- as an instruction and as a constant: a `<2 x ptr>` base with a `<3 x i32>` index (with a
-- `<2 x i32>` index, and a scalar base with a vector index, accepted).
/--
info: ["not well formed: getelementptr whose vector arguments have different lane counts (2, 3) in
  '@k' (block '%2', statement 0)", "ok", "ok",
  "type mismatch in '@k' (block '%2', statement 0, operand 0): a getelementptr constant whose
  vector arguments have different lane counts (2, 3)", "ok"]
-/
#guard_msgs (whitespace := lax) in
#eval [("<2 x ptr> zeroinitializer", "<3 x i32>"), ("<2 x ptr> zeroinitializer", "<2 x i32>"),
  ("ptr %1", "<2 x i32>")].map (fun ((b, i) : String × String) =>
    typedText "" s!"  %3 = getelementptr i8, {b}, {i} zeroinitializer\n") ++
  ["<3 x i32>", "<2 x i32>"].map (fun i =>
    typedText "" s!"  store <2 x ptr> getelementptr (i8, <2 x ptr> zeroinitializer, \
      {i} zeroinitializer), ptr %1, align 16\n") |>.map importMsg

-- Import refusals of global references: the initializer `ptr @g` of a global of address space 3
-- (at `ptr addrspace(3)` accepted), and `ret ptr @missing`, which no global or function declares
-- (`ret ptr @g` of a declared global of address space 0 accepted); a function's name is a pointer
-- of address space 0 in an initializer (`ptr @f` accepted, `ptr addrspace(3) @f` refused).
/--
info: ["type mismatch in the initializer of global '@p': the global @g of address space 3 written
  at type ptr", "ok",
  "type mismatch in '@f' (block '%0', terminator, operand 0): @missing, which no global or
  function of the module declares", "ok", "ok",
  "type mismatch in the initializer of global '@p': the global @f of address space 0 written at
  type ptr addrspace(3)"]
-/
#guard_msgs (whitespace := lax) in
#eval ["@g = addrspace(3) global i32 0\n@p = global ptr @g\n",
  "@g = addrspace(3) global i32 0\n@p = addrspace(3) global ptr addrspace(3) @g\n",
  "define ptr @f() {\n  ret ptr @missing\n}\n",
  "@g = global i32 0\ndefine ptr @f() {\n  ret ptr @g\n}\n",
  "@p = global ptr @f\ndefine void @f() {\n  ret void\n}\n",
  "@p = global ptr addrspace(3) @f\ndefine void @f() {\n  ret void\n}\n"].map importMsg

/-- The function `@f(i32 %x)`: the entry's `switch` has two edges to `%b` (its default and case
0) and one to `%c`, which branches to `%b`; `%b`'s `phi` has the pairs `ps` and is returned. -/
def switchPhi (ps : String) : String :=
  "define i32 @f(i32 %x) {\nentry:\n  switch i32 %x, label %b [\n    i32 0, label %b\n" ++
  s!"    i32 1, label %c\n  ]\nc:\n  br label %b\nb:\n  %r = phi i32 {ps}\n  ret i32 %r\n}\n"

-- Import refusals by the control-flow check (`Func.cfgBad`), with their accepted neighbours: a
-- `phi` pair for `%bogus`, which labels no block, and a branch to `%nowhere`; at `diamond`'s join,
-- a `phi` with no pair for the predecessor `%else`, and one with a pair for `%entry` too, which
-- does not branch to the join (one pair per predecessor accepted); `switchPhi`'s two edges from
-- `%entry` to `%b`, which need two pairs for `%entry` of one value (accepted), not one and not two
-- of different values; and a loop header's `phi` of the back edge (`loopText`, accepted).
/--
info: ["not well formed: a phi pair for '%bogus', which is no block, in '@f' (block '%join',
  statement 0)",
  "not well formed: a branch to '%nowhere', which is no block, in '@f' (block '%entry',
  terminator)",
  "not well formed: no phi pair for the predecessor '%else', in '@f' (block '%join', statement 0)",
  "not well formed: a phi pair for '%entry', which does not branch to this block, in '@f' (block
  '%join', statement 0)", "ok", "ok",
  "not well formed: 1 phi pair for '%entry', which branches to this block 2 times, in '@f' (block
  '%b', statement 0)",
  "not well formed: two phi pairs for '%entry' with different values, in '@f' (block '%b',
  statement 0)", "ok"]
-/
#guard_msgs (whitespace := lax) in
#eval [diamond "" "" "  %r = phi i32 [ 1, %then ], [ 2, %bogus ]\n" "%r",
  "define void @f() {\nentry:\n  br label %nowhere\n}\n",
  diamond "" "" "  %r = phi i32 [ 1, %then ]\n" "%r",
  diamond "" "" "  %r = phi i32 [ 1, %then ], [ 2, %else ], [ 3, %entry ]\n" "%r",
  diamond "" "" "  %r = phi i32 [ 1, %then ], [ 2, %else ]\n" "%r",
  switchPhi "[ 1, %entry ], [ 1, %entry ], [ 2, %c ]", switchPhi "[ 1, %entry ], [ 2, %c ]",
  switchPhi "[ 1, %entry ], [ 2, %entry ], [ 2, %c ]", loopText].map importMsg

-- Import refusals of `shufflevector` masks (`maskWhy`), with their accepted neighbours: the
-- parameter `%0` as the mask of the helper `@h`; the element 2 and the element -1 of a mask on
-- `<1 x i32>` inputs, whose two inputs have the lanes 0 and 1 (the element 1, a `poison` and an
-- `undef` element, and the mask `undef`, accepted).
/--
info: ["type mismatch in '@h' (block '%2', statement 0): shufflevector with the mask %0, a
  register, no constant",
  "type mismatch in '@k' (block '%2', statement 0): shufflevector with the mask element 2, no lane
  of the two inputs' 2",
  "type mismatch in '@k' (block '%2', statement 0): shufflevector with the mask element -1, no lane
  of the two inputs' 2", "ok", "ok", "ok"]
-/
#guard_msgs (whitespace := lax) in
#eval helperText "" "shufflevector <4 x i32> %0, <4 x i32> %0, <4 x i32> %0" ::
  ["<1 x i32> <i32 2>", "<1 x i32> <i32 -1>", "<1 x i32> <i32 1>",
    "<2 x i32> <i32 poison, i32 undef>", "<1 x i32> undef"].map (fun m =>
    typedText "" s!"  %3 = shufflevector <1 x i32> zeroinitializer, <1 x i32> zeroinitializer, \
      {m}\n") |>.map importMsg

-- Import refusals of `getelementptr` indices, with their accepted neighbours: an index of type
-- `<1 x float>`, as an instruction, and one of type `float` in a constant; a struct step at the
-- vector `<i32 0, i32 1>`, whose lanes name different fields (refused by the parser; the vectors
-- `splat (i32 1)` and `<i32 1, i32 1>`, of one field in every lane, accepted).
/--
info: ["not well formed: getelementptr with an index written at type <1 x float>, no integer or
  vector of integers in '@k' (block '%2', statement 0)",
  "type mismatch in '@k' (block '%2', statement 0, operand 0): a getelementptr constant with an
  index written at type float, no integer or vector of integers",
  "line 3: unsupported getelementptr struct index other than an i32 constant below the struct's
  field count (or a vector of one such constant)", "ok", "ok"]
-/
#guard_msgs (whitespace := lax) in
#eval [typedText "" "  %3 = getelementptr i8, ptr %1, <1 x float> zeroinitializer\n",
  typedText "" "  store ptr getelementptr (i8, ptr null, float 0.0), ptr %1, align 8\n"] ++
  ["<i32 0, i32 1>", "splat (i32 1)", "<i32 1, i32 1>"].map (fun i =>
    typedText "" s!"  %3 = getelementptr \{ i32, i32 }, ptr %1, i64 0, <2 x i32> {i}\n")
  |>.map importMsg

-- Import refusals of casts (`castWhy`) and intrinsic addresses (`Module.spaces`), with their
-- accepted neighbours: the cast constant `bitcast (i8 1 to i32)`, whose sizes differ, in a
-- statement and in a global's initializer (`bitcast (float 1.0 to i32)` accepted); the
-- instructions `trunc i32 %0 to i64`, which widens, and `bitcast i32 %0 to ptr` (`zext` to `i64`
-- and `bitcast` to `float` accepted); the intrinsic `@llvm.nvvm.read.ptx.sreg.tid.x` as a stored
-- value and as an initializer (a defined function's address, `@h`, accepted).
/--
info: ["type mismatch in '@k' (block '%2', statement 0, operand 0): a cast constant: bitcast of an
  operand written at type i8 to type i32, which LangRef does not allow",
  "not well formed: the initializer of global '@p' is or holds a cast constant: bitcast of an
  operand written at type i8 to type i32, which LangRef does not allow", "ok",
  "type mismatch in '@k' (block '%2', statement 0): trunc of an operand written at type i32 to
  type i64, which LangRef does not allow",
  "type mismatch in '@k' (block '%2', statement 0): bitcast of an operand written at type i32 to
  type ptr, which LangRef does not allow", "ok", "ok",
  "type mismatch in '@k' (block '%2', statement 0, operand 0): the intrinsic
  @llvm.nvvm.read.ptx.sreg.tid.x as a value, whose address LangRef forbids taking (an intrinsic is
  only a call's callee)",
  "type mismatch in the initializer of global '@p': the intrinsic @llvm.nvvm.read.ptx.sreg.tid.x
  as a value, whose address LangRef forbids taking (an intrinsic is only a call's callee)", "ok"]
-/
#guard_msgs (whitespace := lax) in
#eval [typedText "" "  store i32 bitcast (i8 1 to i32), ptr %1, align 4\n",
  "@p = global i32 bitcast (i8 1 to i32)\n",
  typedText "" "  store i32 bitcast (float 1.0 to i32), ptr %1, align 4\n",
  typedText "" "  %3 = trunc i32 %0 to i64\n", typedText "" "  %3 = bitcast i32 %0 to ptr\n",
  typedText "" "  %3 = zext i32 %0 to i64\n", typedText "" "  %3 = bitcast i32 %0 to float\n",
  typedText tidX "  store ptr @llvm.nvvm.read.ptx.sreg.tid.x, ptr %1, align 8\n",
  "@p = global ptr @llvm.nvvm.read.ptx.sreg.tid.x\n" ++ tidX,
  typedText hDef "  store ptr @h, ptr %1, align 8\n"].map importMsg

-- Import refusals of a `getelementptr` index after the walk reaches a type that is no array,
-- vector or struct (`gepStop`; LangRef, "getelementptr": the types indexed into after the first
-- are arrays, vectors and structs, never pointers): an instruction whose vector index
-- names the `i8` field of `{ i8 }` and whose last index is into that `i8`; the same after the
-- struct step `i32 0`; the same in a constant expression; an index into the `ptr` element of
-- `[2 x ptr]`. Accepted: a struct step then an array step, and a struct step at a vector of one
-- constant with nothing after it.
/--
info: ["line 3: getelementptr index into a type that is no array, vector or struct",
  "line 3: getelementptr index into a type that is no array, vector or struct",
  "line 2: getelementptr index into a type that is no array, vector or struct",
  "line 3: getelementptr index into a type that is no array, vector or struct", "ok", "ok"]
-/
#guard_msgs (whitespace := lax) in
#eval ["{ i8 }, ptr poison, i32 0, <1 x i32> zeroinitializer, i32 0",
    "{ i8 }, ptr %1, i32 0, i32 0, i32 0"].map
    (fun g => typedText "" s!"  %3 = getelementptr {g}\n") ++
  [typedText "" ("  store ptr getelementptr ({ i8 }, ptr null, i32 0, i32 0, i32 0), ptr %1, " ++
    "align 8\n")] ++
  ["[2 x ptr], ptr %1, i64 0, i64 1, i64 0", "{ [4 x i32] }, ptr %1, i64 0, i32 0, i64 3",
    "{ i8 }, ptr poison, i32 0, <1 x i32> zeroinitializer"].map
    (fun g => typedText "" s!"  %3 = getelementptr {g}\n") |>.map importMsg

-- The semantics' check of a function (`Func.check`, `Func.gepsOk`) refuses the index into `i8`
-- put after `{ i8 }`'s struct step in the parsed kernel, whose own `getelementptr` it accepts.
/--
info: "getelementptr in @k with a struct index that is not an i32 constant below the struct's field
  count (or a vector of one such constant), or an index into a type that is no array, vector or
  struct"
-/
#guard_msgs (whitespace := lax) in
#eval match parse (typedText "" "  %3 = getelementptr { i8 }, ptr %1, i32 0, i32 0\n").toUTF8 with
  | .ok md => match md.funcs.toList with
    | [fn] =>
      let edit (st : Stmt) : Stmt := match st.inst with
        | .gep fl src p idx =>
          { st with inst := .gep fl src p (idx ++ [(⟨.int 32, .int 0⟩ : TValue)]) }
        | _ => st
      let bad : Func :=
        { fn with blocks := fn.blocks.map fun (b : Block) => { b with stmts := b.stmts.map edit } }
      match fn.check md, bad.check md with
      | .ok (), .error (.unsupported e) => e
      | _, _ => "not refused, or its twin refused"
    | _ => "not one function"
  | .error e => e

-- Import refusal of a function with blocks named in the namespace `llvm.` (`Module.check`;
-- LangRef, "Intrinsic Functions": "you cannot define the body of intrinsic functions"): a
-- body of `@llvm.nvvm.read.ptx.sreg.tid.x`, which returns 7, called by the kernel.
-- Accepted: the declared intrinsic called, and the defined `@h` called.
/--
info: ["not well formed: a definition of '@llvm.nvvm.read.ptx.sreg.tid.x', a name in the namespace
  'llvm.', which LangRef reserves for intrinsics, whose bodies cannot be defined", "ok", "ok"]
-/
#guard_msgs (whitespace := lax) in
#eval [typedText "define i32 @llvm.nvvm.read.ptx.sreg.tid.x() {\n  ret i32 7\n}\n"
    "  %3 = call i32 @llvm.nvvm.read.ptx.sreg.tid.x()\n  store i32 %3, ptr %1, align 4\n",
  typedText tidX
    "  %3 = call i32 @llvm.nvvm.read.ptx.sreg.tid.x()\n  store i32 %3, ptr %1, align 4\n",
  typedText hDef "  call void @h(i32 %0)\n"].map importMsg

/-- The function `@f(i8 %x)`, whose entry's `switch` on `%x` goes to `%b` at the case `k`, to
`%c` at the case `k'`, and to `%a` otherwise; each returns its own number. -/
def switch8 (k k' : String) : String :=
  s!"define i32 @f(i8 %x) \{\nentry:\n  switch i8 %x, label %a [\n    i8 {k}, label %b\n" ++
  s!"    i8 {k'}, label %c\n  ]\na:\n  ret i32 0\nb:\n  ret i32 1\nc:\n  ret i32 2\n}\n"

-- Import refusals by the control-flow check (`Func.cfgBad`) of `switch` cases and `phi`
-- placement: the cases `i8 -1` and `i8 255`, one value at `i8` (LangRef, "'switch'
-- Instruction": "The table is not allowed to contain duplicate constant entries"), and the case
-- `i8 1` twice; a `phi` after an `add` at `diamond`'s join, and one in a block the entry
-- does not reach (LangRef, "'phi' Instruction": "PHI instructions must be first in a basic
-- block"). Accepted: the cases `i8 -1` and `i8 127`, and the `add` after the `phi`.
/--
info: ["not well formed: two switch cases of value 255 at i8, in '@f' (block '%entry', terminator)",
  "not well formed: two switch cases of value 1 at i8, in '@f' (block '%entry', terminator)", "ok",
  "not well formed: a phi after a statement that is no phi, in '@f' (block '%join', statement 1)",
  "not well formed: a phi after a statement that is no phi, in '@f' (block '%u', statement 1)", "ok"]
-/
#guard_msgs (whitespace := lax) in
#eval [switch8 "-1" "255", switch8 "1" "1", switch8 "-1" "127",
  diamond "" "" "  %s = add i32 1, 2\n  %r = phi i32 [ 1, %then ], [ 2, %else ]\n" "%r",
  "define i32 @f() {\nentry:\n  ret i32 0\nu:\n  %a = add i32 1, 2\n  %p = phi i32 [ 0, %u ]\n" ++
    "  br label %u\n}\n",
  diamond "" "" "  %r = phi i32 [ 1, %then ], [ 2, %else ]\n  %s = add i32 %r, 2\n" "%s"].map
    importMsg

-- The two pairs for `%entry` of `switchPhi`'s `phi` are compared as values at the `phi`'s type
-- (`Ty.sameConst`): accepted, `0` and `zeroinitializer` (LangRef, "Complex
-- Constants": `zeroinitializer` is the zero of every type), `-1` and `4294967295` (one `i32`), and
-- one register twice; refused, `0` and `1`, and `undef` and `poison` (two constants).
/--
info: ["ok", "ok", "ok",
  "not well formed: two phi pairs for '%entry' with different values, in '@f' (block '%b', statement
  0)",
  "not well formed: two phi pairs for '%entry' with different values, in '@f' (block '%b', statement
  0)"]
-/
#guard_msgs (whitespace := lax) in
#eval [switchPhi "[ 0, %entry ], [ zeroinitializer, %entry ], [ 1, %c ]",
  switchPhi "[ -1, %entry ], [ 4294967295, %entry ], [ 1, %c ]",
  switchPhi "[ %x, %entry ], [ %x, %entry ], [ 1, %c ]",
  switchPhi "[ 0, %entry ], [ 1, %entry ], [ 2, %c ]",
  switchPhi "[ undef, %entry ], [ poison, %entry ], [ 2, %c ]"].map importMsg

-- `shufflevector` masks and one-lane pointer casts LangRef admits: the mask `splat (i32
-- 1)` and the element `i32 zeroinitializer` (`maskWhy` reads both by `Value.intConst`), on
-- `<1 x i32>` inputs, and `splat (i32 poison)` and `<i32 zeroinitializer>`, accepted, and `splat
-- (i32 2)`, out of range, refused; `bitcast` from `<1 x ptr>` to `ptr` and back (`castWhy`, as an
-- instruction and as a constant) accepted, and to `<2 x ptr>` (another size) and to `<1 x ptr
-- addrspace(3)>` (another address space) refused.
/--
info: ["ok", "ok",
  "type mismatch in '@k' (block '%2', statement 0): shufflevector with the mask element 2, no lane
  of the two inputs' 2", "ok", "ok", "ok",
  "type mismatch in '@k' (block '%2', statement 0): bitcast of an operand written at type ptr to
  type <2 x ptr>, which LangRef does not allow",
  "type mismatch in '@k' (block '%2', statement 0): bitcast of an operand written at type ptr to
  type <1 x ptr addrspace(3)>, which LangRef does not allow", "ok"]
-/
#guard_msgs (whitespace := lax) in
#eval (["<2 x i32> splat (i32 1)", "<2 x i32> <i32 zeroinitializer, i32 1>",
    "<1 x i32> splat (i32 2)", "<1 x i32> <i32 zeroinitializer>",
    "<1 x i32> splat (i32 poison)"].map
    (fun m => typedText "" s!"  %3 = shufflevector <1 x i32> zeroinitializer, <1 x i32> \
      zeroinitializer, {m}\n") ++
  [typedText "" ("  %3 = insertelement <1 x ptr> poison, ptr %1, i32 0\n" ++
      "  %4 = bitcast <1 x ptr> %3 to ptr\n  %5 = bitcast ptr %4 to <1 x ptr>\n"),
    typedText "" "  %3 = bitcast ptr %1 to <2 x ptr>\n",
    typedText "" "  %3 = bitcast ptr %1 to <1 x ptr addrspace(3)>\n",
    typedText "" "  store <1 x ptr> bitcast (ptr null to <1 x ptr>), ptr %1, align 8\n"]).map
    importMsg

-- Names as LLVM's lexer reads them (these replace the earlier refusals of a minus sign before a
-- number): `%"-0"` and `%-0` are one name, "-0", in both orders of definition and use; the block
-- `-0:` is the block named "-0", which `br label %-0` reaches and `br label %0` does not (no block
-- is `%0`); `-0 :` and `12 :`, a colon not written right after the name, are refused (LLVM's
-- lexer reads no colon alone), each message quoting the text written; `0:` after a named entry,
-- reached by `br label %0`, the global `@-1` and the local `%-a` are accepted.
/--
info: ["ok", "ok", "ok",
  "not well formed: a branch to '%0', which is no block, in '@f' (block '%entry', terminator)",
  "line 4: a colon not written right after a name, in `-0 :`: LLVM's lexer reads a colon only as
  the end of a label or field name written right before it (`0:`, `entry:`), so this colon ends no
  label",
  "line 4: a colon not written right after a name, in `12 :`: LLVM's lexer reads a colon only as
  the end of a label or field name written right before it (`0:`, `entry:`), so this colon ends no
  label", "ok", "ok", "ok"]
-/
#guard_msgs (whitespace := lax) in
#eval ["define i32 @f() {\n  %\"-0\" = add i32 1, 2\n  ret i32 %-0\n}\n",
  "define i32 @f() {\n  %-0 = add i32 1, 2\n  ret i32 %\"-0\"\n}\n",
  "define i32 @f() {\nentry:\n  br label %-0\n-0:\n  ret i32 0\n}\n",
  "define i32 @f() {\nentry:\n  br label %0\n-0:\n  ret i32 0\n}\n",
  "define i32 @f() {\nentry:\n  br label %-0\n-0 :\n  ret i32 0\n}\n",
  "define i32 @f() {\nentry:\n  br label %12\n12 :\n  ret i32 0\n}\n",
  "define i32 @f() {\nentry:\n  br label %0\n0:\n  ret i32 0\n}\n", "@-1 = global i32 0\n",
  "define i32 @f() {\n  %-a = add i32 1, 2\n  ret i32 %-a\n}\n"].map importMsg

/-- The kernel whose entry block `%entry` returns and whose block `%dead`, which no branch
reaches, calls `ctlz.i32` with the arguments `args`, its declaration's parameters written `ps`. -/
def ctlzDead (args ps : String) : String :=
  "define ptx_kernel void @k(i32 %x) {\nentry:\n  ret void\ndead:\n" ++
    s!"  %a = call i32 @llvm.ctlz.i32({args})\n  ret void\n}\n" ++
    s!"declare i32 @llvm.ctlz.i32({ps})\n"

-- The immediate positions of a call are those of the recognizer's table (`Intrinsic.imm`: the
-- flag of `ctlz`) and those its declaration marks `immarg`, in every block: the register `%x` at
-- the value parameter, declared `immarg`, in the unreachable block `%dead` is refused, with the
-- rule quoted from LangRef; `immarg` written on a call's argument is refused (LangRef: valid on
-- declarations only); the constant `3` at the parameter declared `immarg` is accepted.
/--
info: ["not well formed: argument 0 (from 0) of the call of '@llvm.ctlz.i32' in '@k' (block
  '%dead', statement 0) is %x at type i32, not a constant, where the declaration marks the
  parameter immarg (LangRef, \"Parameter Attributes\": \"This indicates the parameter is required
  to be an immediate value. This must be a trivial immediate integer or floating-point constant.
  Undef or constant expressions are not valid.\")",
  "not well formed: argument 0 (from 0) of the call in '@k' (block '%dead', statement 0) is
  marked immarg, an attribute LangRef (\"Parameter Attributes\", \"Function Attributes\") allows
  only on a parameter, not on a call's argument",
  "ok"]
-/
#guard_msgs (whitespace := lax) in
#eval [ctlzDead "i32 %x, i1 false" "i32 immarg, i1 immarg",
  ctlzDead "i32 immarg 1, i1 false" "i32, i1 immarg",
  ctlzDead "i32 3, i1 false" "i32 immarg, i1 immarg"].map importMsg

-- The candidates of `i32 @llvm.ctlz.i32(i32, i1)` that take a constant and bear its name give
-- the flag, position 1, read through the seven members of `Intrinsic.candidates_imm`
-- (`Intrinsic.immMembers`, the list `Func.immPos` reads)
example : (((Intrinsic.candidates "llvm.ctlz.i32" (.int 32) [.int 32, .int 1]).filter
    (!·.imm.isEmpty)).filter (·.name == some "llvm.ctlz.i32")).flatMap Intrinsic.imm = [1] := by
  rw [Intrinsic.candidates_imm]; rfl

-- `immarg` on a parameter of a defined function is refused at import, with LangRef's rule quoted
-- (valid on intrinsic declarations only); on a declared intrinsic's parameter it is accepted (the
-- third text above)
#guard (importMsg "define ptx_kernel void @k(ptr addrspace(1) %0) {\n  ret void\n}\n\
    define void @h(i32 %y, i32 immarg %x) {\n  ret void\n}\n").startsWith "not well formed: \
    '@h' has its parameter at position 1 (from 0) marked immarg, where LangRef"

/-- A `splat` of the `float` literal `1.` followed by 1,000 zeros (the value 1.0, a decimal
literal whose decoding, `Sem.floatLit`, costs time with its digits) and the vector of `n` written
elements `f0x3F800000` (1.0 too, bits that decode at no cost) are one constant of type
`<n x float>` (`Ty.sameConst`), in both orders. -/
def splatLong (n : Nat) : Bool :=
  let long : TValue := ⟨.fp .float, .float (.dec false "1" (String.ofList (List.replicate 1000
    '0')) 0)⟩
  let v : Value := .vec (List.replicate n ⟨.fp .float, .float (.bits 8 0x3F800000)⟩)
  (Ty.vec n (.fp .float)).sameConst (.splat long) v && (Ty.vec n (.fp .float)).sameConst v
    (.splat long)

-- The uniform element is decoded once, not once per written element (`Ty.normConst`), so the
-- comparison at 2^20 lanes decodes the 1,001-digit literal once and compares bits per lane: it
-- holds at 2^10 and at 2^20 lanes
#guard splatLong (2 ^ 10) && splatLong (2 ^ 20)

/-- A `splat` of the integer `-1` and the vector of `n` written elements `2 ^ w - 1` are one
constant of type `<n x iw>` (`Ty.sameConst`, which reduces both at width `w` in each of the `n`
comparisons). -/
def splatWide (w n : Nat) : Bool :=
  (Ty.vec n (.int w)).sameConst (.splat ⟨.int w, .int (-1)⟩)
    (.vec (List.replicate n ⟨.int w, .int (2 ^ w - 1)⟩))

-- The uniform integer element is reduced at its width in each comparison, so the time grows with
-- the lanes times the width: at `i4096`, 1,024 lanes took 2 ms and 4,096 lanes 7 ms, and at
-- `i65536`, 256 lanes 2 ms and 1,024 lanes 6 ms (`lake env lean`, one run each)
#guard splatWide 4096 (2 ^ 10) && splatWide 4096 (2 ^ 12)

/-- Text `src` parses to a module whose print has `src`'s tokens (`printDiff` finds no line) and
parses back to the same module. -/
def roundTrips (src : String) : Bool :=
  match parse src.toUTF8 with
  | .ok m => printDiff src.toUTF8 m == none && match parse (print m).toUTF8 with
    | .ok m' => m == m'
    | .error _ => false
  | .error _ => false

-- The printer quotes a name exactly when its unquoted form would not lex back to it
-- (`Printer.name`, `Printer.labelName`): `%"-0"` prints as `%-0`, the block `-0:` as `-0:`, the
-- block `1a:` as `1a:` and its use as `%"1a"`, `@"a b"` quoted; each prints to its tokens and
-- parses back to its module.
#guard ["define i32 @f() {\n  %\"-0\" = add i32 1, 2\n  ret i32 %\"-0\"\n}\n",
  "define i32 @f() {\nentry:\n  br label %-0\n-0:\n  ret i32 0\n}\n",
  "define i32 @f() {\nentry:\n  br label %\"1a\"\n1a:\n  ret i32 0\n}\n",
  "@-1 = global i32 0\n@\"a b\" = global i32 0\n"].all roundTrips

-- Triton's syntax: a `tail` call with a call attribute group, `zext nneg` and `uitofp nneg`,
-- `local_unnamed_addr`, an unnamed entry block and a parameter marked `nofree readnone
-- captures(none)` print to their tokens (the parser leaves `tail`, the call's `#n` and
-- `local_unnamed_addr` out of the tokens it compares, `Parser.splice`) and parse back.
#guard roundTrips "define void @f(i32 %0, ptr nofree readnone captures(none) %1) \
  local_unnamed_addr #0 {\n  %3 = tail call i32 @llvm.nvvm.read.ptx.sreg.tid.x() #0\n  \
  %4 = zext nneg i32 %3 to i64\n  %5 = uitofp nneg i32 %0 to float\n  ret void\n}\n\
  declare i32 @llvm.nvvm.read.ptx.sreg.tid.x()\nattributes #0 = { nounwind }\n"

/-- Inputs outside the subset, with a fragment the refusal must contain; `main` reads each through
`atNvptx`. -/
def refusals : List (String × String) :=
  [("define void @f() {\n  invoke void @g()\n  ret void\n}", "unsupported instruction 'invoke'"),
   ("@g = global <{ i32 }> zeroinitializer", "unsupported type 'packed struct'"),
   ("@g = global <2 x { i32 }> zeroinitializer", "unsupported vector type"),
   ("@g = global <2 x <2 x i8>> zeroinitializer", "unsupported vector type"),
   ("@g = global <0 x i32> zeroinitializer", "unsupported vector type"),
   ("define void @f() {\n  %1 = load atomic i32, ptr null release, align 4\n  ret void\n}",
    "load atomic of ordering release or acq_rel"),
   ("define void @f() {\n  store atomic i32 0, ptr null acquire, align 4\n  ret void\n}",
    "store atomic of ordering acquire or acq_rel"),
   ("define void @f() {\n  %1 = load atomic i32, ptr null monotonic\n  ret void\n}",
    "load atomic without an alignment"),
   ("define void @f() {\n  %1 = load atomic elementwise <2 x i32>, ptr null monotonic, \
     align 8\n  ret void\n}", "unsupported 'elementwise' on load atomic"),
   ("declare void @f(ptr inalloca(i32))", "unsupported attribute 'inalloca'"),
   ("define void @f() {\n  call void @g() #3\n  ret void\n}\ndeclare void @g()",
    "call attribute group #3, which the module does not define"),
   ("define void @f() {\n  call void @g() #0\n  ret void\n}\ndeclare void @g()\n\
     attributes #0 = { nounwind readnone }",
    "unsupported call attribute readnone in group #0"),
   ("define void @f() {\n  call void @g()\n  ret void\n}", "call to undeclared function '@g'"),
   ("declare float @llvm.sqrt.f32(float)", "unsupported intrinsic '@llvm.sqrt.f32'"),
   ("declare i32 @llvm.smax.i64(i64, i64)", "unsupported intrinsic '@llvm.smax.i64'"),
   ("declare float @llvm.smax.f32(float, float)", "unsupported intrinsic '@llvm.smax.f32'"),
   ("define void @f() {\n  call void asm sideeffect \"exit;\", \"\"()\n  ret void\n}",
    "unsupported inline asm \"exit;\""),
   ("target datalayout = \"E-i64:64\"", "unsupported datalayout specification 'E'"),
   ("target datalayout = \"e-p:64:64:64:32\"",
    "unsupported: the data layout is none of the NVPTX backend's"),
   ("target datalayout = \"e-a:64\"", "unsupported datalayout specification 'a:64'"),
   ("define void @f(i32 %0, i32 %\"0\") {\n  ret void\n}", "quoted numeric name \"0\""),
   ("declare void @\"1\"()", "quoted numeric name \"1\""),
   ("define void @f() {\n\"\":\n  ret void\n}", "empty name or NUL in a name"),
   ("define void @f() {\n\"5\":\n  ret void\n}", "quoted numeric name \"5\""),
   ("define void @f() {\n  br label %1, !llvm.loop !0\n1:\n  ret void\n}\n!0 = !{}",
    "unsupported metadata attachment on a terminator"),
   ("define void @f(i32 %a, i32 %a) {\n  ret void\n}", "'%a in @f' defined twice"),
   ("define void @f(i32 %0) {\n0:\n  ret void\n}",
    "'%0' expected to be numbered '%1' or greater"),
   ("declare void @f()\ndeclare void @f()", "'@f' defined twice"),
   ("@f = external addrspace(3) global i32\ndeclare void @f()", "'@f' defined twice"),
   ("!0 = !{}\n!0 = !{}", "'!0' defined twice"),
   ("!a = !{}\n!a = !{}", "'!a' defined twice"),
   ("!root = !{!0}\n!0 = !{!1}", "the metadata node !0 refers to !1, which no metadata node"),
   ("!root = !{!3}", "the named metadata !root lists !3, which no metadata node defines"),
   ("define void @f(ptr %p) {\n  store i32 0, ptr %p, align 4, !invariant.load !0\n  ret void\n}\n\
     !0 = !{}", "carries !invariant.load !0 on an instruction other than a load"),
   ("target datalayout = \"e--i32:32\"\ntarget datalayout = \"e\"",
    "line 1: an empty datalayout specification"),
   ("@g = global i32 +1", "a '+' before an integer"),
   ("@g = global ptr %x", "local name '%x' outside a function"),
   ("@g = global float fpext (half 0xH7E00 to float)",
    "unsupported constant expression 'fpext'"),
   ("define void @f(i8 %0, ptr %1) {\n  store i8 %0, ptr getelementptr (i8, ptr %1, i8 %0)\n" ++
    "  ret void\n}", "local name in a constant"),
   ("define void @f(i8 %0, ptr %1) {\n  store <1 x i8> <i8 %0>, ptr %1\n  ret void\n}",
    "local name in a constant"),
   (entryBranch, "branch from '%set' to the entry block '%entry' in '@k'"),
   (entryPhi, "a phi pair for '%dead', which does not branch to this block, in '@k'"),
   (storeText "void" "poison", "store of type void, which has no size, in '@k'"),
   (storeText "void" "undef", "store of type void, which has no size, in '@k'"),
   ("define ptx_kernel void @k(ptr %0) {\n  %v = load void, ptr %0, align 1\n  ret void\n}\n",
    "load of type void, which has no size, in '@k'"),
   ("define void @f(i32 %0) {\n  switch i32 %0, label %2 [\n    i32 0, label %1\n  ]\n2:\n" ++
    "  ret void\n}", "branch from '%1' to the entry block '%1' in '@f'"),
   (kernelText "ptr byval([0 x void]) %0" "",
    "an array of void, label or metadata elements"),
   (kernelText "ptr sret({ i32, void }) %0" "",
    "a struct with a void, label or metadata field"),
   (kernelText "void %0" "",
    "'@k' has its parameter at position 0 (from 0) of type void, which has no size"),
   (kernelText "i32 byval(i32) %0" "",
    "parameter 0 (from 0) of '@k' is of type i32 and marked byval"),
   (kernelText "ptr byval(float) byval({ ptr, i64 }) %0" "",
    "unsupported repeated attribute 'byval'"),
   (typedText hDef "  call void @h(i32 byval(i32) 0)\n",
    "argument 0 (from 0) of the call in '@k' (block '%2', statement 0) is of type i32 and marked \
      byval"),
   ("define byval(i32) i32 @f() {\n  ret i32 0\n}\n",
    "the result of '@f' is marked byval"),
   ("declare byval(i32) i32 @llvm.nvvm.read.ptx.sreg.tid.x()\n",
    "the result of '@llvm.nvvm.read.ptx.sreg.tid.x' is marked byval"),
   (typedText gDef "  call void @g(ptr byval(i64) %1)\n",
    "the call in '@k' (block '%2', statement 0) has its argument 0 (from 0) with the ABI \
      attributes byval(i64), and parameter 0 of '@g' with byval(i32)"),
   (typedText pDef "  call void @p(ptr byval(i32) %1)\n",
    "the call in '@k' (block '%2', statement 0) has its argument 0 (from 0) with the ABI \
      attributes byval(i32), and parameter 0 of '@p' with none"),
   (typedText gDef "  call void @g(ptr byval(i32) byval(i32) %1)\n",
    "unsupported repeated attribute 'byval'"),
   (typedText gDef "  call void @g(ptr %1)\n",
    "the call in '@k' (block '%2', statement 0) has its argument 0 (from 0) with the ABI \
      attributes none, and parameter 0 of '@g' with byval(i32)"),
   -- The call boundary (`Func.callBad`): an `sret` argument at a call of result `i32`; `byref`
   -- at the call only and at the callee only; `zeroext` at the callee only; an ABI attribute on
   -- the callee's result, which no call the parser reads can match.
   (typedText "define i32 @h(ptr %0) {\n  ret i32 0\n}\n" "  %r = call i32 @h(ptr sret(i32) %1)\n",
    "the call in '@k' (block '%2', statement 0) has its argument at position 0 (from 0) marked \
      sret with a result of type i32"),
   (typedText pDef "  call void @p(ptr byref(i32) %1)\n",
    "the call in '@k' (block '%2', statement 0) has its argument 0 (from 0) with the ABI \
      attributes byref(i32), and parameter 0 of '@p' with none"),
   (typedText qDef "  call void @q(ptr %1)\n",
    "the call in '@k' (block '%2', statement 0) has its argument 0 (from 0) with the ABI \
      attributes none, and parameter 0 of '@q' with byref(i32)"),
   (typedText "define void @z(i8 zeroext %0) {\n  ret void\n}\n" "  call void @z(i8 0)\n",
    "the call in '@k' (block '%2', statement 0) has its argument 0 (from 0) with the ABI \
      attributes none, and parameter 0 of '@z' with zeroext"),
   (typedText "define zeroext i8 @z() {\n  ret i8 0\n}\n" "  %r = call i8 @z()\n",
    "the call in '@k' (block '%2', statement 0) calls '@z', whose result has the ABI attributes \
      zeroext"),
   -- The whole signature (`Attr.sigBad`): two `sret` parameters; `byval` with `sret` on one;
   -- `returned` with a `void` result; two `returned`; `returned` at `i64` with an `i32` result.
   ("define void @h(ptr sret(i32) %0, ptr sret(i32) %1) {\n  ret void\n}\n",
    "'@h' has its parameter at position 1 (from 0) marked sret after position 0"),
   ("define void @h(ptr byval(i32) sret(i32) %0) {\n  ret void\n}\n",
    "'@h' has its parameter at position 0 (from 0) marked byval(i32) sret(i32), where this \
      library admits at most one of byval, byref, sret, inreg on one parameter"),
   ("define void @h(i32 returned %0) {\n  ret void\n}\n",
    "'@h' has its parameter at position 0 (from 0) marked returned with a result of type void"),
   ("define i32 @h(i32 returned %0, i32 returned %1) {\n  ret i32 %0\n}\n",
    "'@h' has its parameter at position 1 (from 0) marked returned after position 0"),
   ("define i32 @h(i64 returned %0) {\n  ret i32 0\n}\n",
    "'@h' has its parameter at position 0 (from 0) marked returned with a result of type i32"),
   -- Calling conventions (`Func.convBad`): an intrinsic declared `ptx_kernel` and called; a call
   -- written `ptx_kernel` (the parser's refusal); a call of a `ptx_kernel` definition.
   ("declare ptx_kernel i32 @llvm.nvvm.read.ptx.sreg.tid.x()\n" ++
      kernelText "ptr %0" "  %t = call i32 @llvm.nvvm.read.ptx.sreg.tid.x()\n",
    "the declaration of '@llvm.nvvm.read.ptx.sreg.tid.x' has the calling convention ptx_kernel"),
   (typedText hDef "  call ptx_kernel void @h(i32 0)\n",
    "unsupported calling convention 'ptx_kernel' at a call"),
   ("define ptx_kernel void @j() {\n  ret void\n}\n" ++ kernelText "ptr %0" "  call void @j()\n",
    "calls '@j', which has the calling convention ptx_kernel"),
   -- Payloads (`Attr.memoryOk`, `Attr.capturesOk`): the default after a location; `ret:` twice.
   (groupText "memory(argmem: read, write)", "memory(argmem: read, write), where LangRef"),
   (kernelText "ptr captures(ret: address, ret: provenance) %0" "",
    "captures(ret: address, ret: provenance), where LangRef"),
   ("attributes #0 = { byval(i32) }\ndefine ptx_kernel void @k() #0 {\n  ret void\n}\n",
    "the attribute group #0 holds byval(i32), an attribute LangRef (\"Parameter Attributes\", \
      \"Function Attributes\") allows only on a parameter or a call's argument, not on a \
      function"),
   (kernelText "ptr %0" "  %p = alloca [0 x void], align 1\n",
    "an array of void, label or metadata elements"),
   (kernelText "ptr %0" "  %p = alloca { i32, void }, align 4\n",
    "a struct with a void, label or metadata field"),
   (kernelText "ptr %0" "  %p = getelementptr [0 x void], ptr %0, i64 0\n",
    "an array of void, label or metadata elements"),
   (kernelText "ptr %0" "  %v = extractvalue { i32, [0 x void] } undef, 0\n",
    "an array of void, label or metadata elements"),
   ("@g = internal addrspace(3) global [0 x void] undef, align 1\n" ++ kernelText "ptr %0" "",
    "an array of void, label or metadata elements"),
   (kernelText "ptr %0" "  store i8 1, ptr %0, align 8589934592\n",
    "alignment 8589934592 of store is not a power of two at most 2^32"),
   (kernelText "ptr %0" "  store i8 1, ptr %0, align 3\n",
    "alignment 3 of store is not a power of two at most 2^32"),
   (kernelText "ptr %0" "  %v = load i8, ptr %0, align 3\n",
    "alignment 3 of load is not a power of two at most 2^32"),
   (kernelText "ptr %0" "  %p = alloca i8, align 3\n",
    "alignment 3 of alloca is not a power of two at most 2^32"),
   (kernelText "ptr %0" "  %v = atomicrmw add ptr %0, i32 1 monotonic, align 3\n",
    "alignment 3 of atomicrmw is not a power of two at most 2^32"),
   (kernelText "ptr align 3 %0" "",
    "alignment 3 of an align attribute is not a power of two at most 2^32"),
   ("@g = internal addrspace(3) global i8 undef, align 3\n" ++ kernelText "ptr %0" "",
    "alignment 3 of global @g is not a power of two at most 2^32"),
   (kernelText "ptr addrspace(3) byval(i32) %0" "",
    "unsupported: parameter 0 (from 0) of '@k' is of type ptr addrspace(3) and marked byval: \
      this library's restriction"),
   (kernelText "float range(i32 0, 2) %0" "",
    "parameter 0 (from 0) of '@k' is marked range(i32 0, 2) on a value of type float, where \
      LangRef (\"Parameter Attributes\", range) says \"This attribute may only be applied"),
   (kernelText "i32 range(i64 0, 2) %0" "",
    "parameter 0 (from 0) of '@k' is marked range(i64 0, 2) on a value of type i32, where \
      LangRef (\"Parameter Attributes\", range) says \"The type must match"),
   (kernelText "<2 x float> range(i32 0, 2) %0" "",
    "parameter 0 (from 0) of '@k' is marked range(i32 0, 2) on a value of type <2 x float>"),
   (kernelText "i32 range(i32 1, 1) %0" "",
    "parameter 0 (from 0) of '@k' is marked range(i32 1, 1), whose bounds are not two i32 \
      constants that differ as words of width 32 or are both 0"),
   (kernelText "i8 range(i8 -128, 128) %0" "",
    "parameter 0 (from 0) of '@k' is marked range(i8 -128, 128), whose bounds are not two i8 \
      constants that differ as words of width 8 or are both 0"),
   (kernelText "i8 range(i8 -129, 1) %0" "",
    "parameter 0 (from 0) of '@k' is marked range(i8 -129, 1), whose bounds are not two i8 \
      constants"),
   (kernelText "i8 range(i8 0, 300) %0" "",
    "parameter 0 (from 0) of '@k' is marked range(i8 0, 300), whose bounds are not two i8 \
      constants"),
   ("define range(i32 0, 2) float @f() {\n  ret float 0.0\n}\n",
    "the result of '@f' is marked range(i32 0, 2) on a value of type float"),
   (typedText hDef "  call void @h(i32 range(i64 0, 2) 0)\n",
    "argument 0 (from 0) of the call in '@k' (block '%2', statement 0) is marked range(i64 0, 2) \
      on a value of type i32"),
   ("attributes #0 = { immarg }\ndefine ptx_kernel void @k() #0 {\n  ret void\n}\n",
    "the attribute group #0 holds immarg, an attribute LangRef (\"Parameter Attributes\", \
      \"Function Attributes\") allows only on a parameter, not on a function"),
   ("attributes #0 = { noundef }\ndefine ptx_kernel void @k() #0 {\n  ret void\n}\n",
    "the attribute group #0 holds noundef, an attribute LangRef (\"Parameter Attributes\", \
      \"Function Attributes\") allows only on a parameter, a function's result or a call's \
      argument, not on a function"),
   ("define sret(i32) ptr @f() {\n  ret ptr null\n}\n",
    "the result of '@f' is marked sret(i32), an attribute LangRef (\"Parameter Attributes\", \
      \"Function Attributes\") allows only on a parameter or a call's argument, not on a \
      function's result"),
   ("define ptx_kernel nonnull void @k() {\n  ret void\n}\n",
    "the result of '@k' is marked nonnull on a value of type void, an attribute of pointers"),
   (kernelText "i8388609 %0" "",
    "invalid type 'i8388609': its width 8388609 is above 2^23"),
   ("attributes #0 = { range(i32 0, 2) }\ndefine ptx_kernel void @k() #0 {\n  ret void\n}\n",
    "the attribute group #0 holds range(i32 0, 2), an attribute LangRef"),
   ("declare immarg i32 @llvm.nvvm.read.ptx.sreg.tid.x()\n",
    "the result of '@llvm.nvvm.read.ptx.sreg.tid.x' is marked immarg"),
   (kernelText "ptr elementtype(i32) %0" "",
    "parameter 0 (from 0) of '@k' is marked elementtype(i32), an attribute LangRef (\"Parameter \
      Attributes\", \"Function Attributes\") allows only on a call's argument, not on a \
      parameter"),
   ("define elementtype(i32) ptr @f() {\n  ret ptr null\n}\n",
    "the result of '@f' is marked elementtype"),
   (typedText pDef "  call void @p(ptr elementtype(i32) %1)\n",
    "argument 0 (from 0) of the call in '@k' (block '%2', statement 0) is of type ptr and marked \
      elementtype"),
   (typedText hDef "  call void @h(i32 elementtype(i32) 0)\n",
    "argument 0 (from 0) of the call in '@k' (block '%2', statement 0) is of type i32 and marked \
      elementtype"),
   (kernelText "i32 nonnull %0" "",
    "parameter 0 (from 0) of '@k' is marked nonnull on a value of type i32, an attribute of \
      pointers"),
   (kernelText "i32 align 4 %0" "",
    "parameter 0 (from 0) of '@k' is marked align 4 on a value of type i32"),
   (kernelText "i64 dereferenceable(8) %0" "",
    "parameter 0 (from 0) of '@k' is marked dereferenceable(8) on a value of type i64"),
   (kernelText "i64 dereferenceable_or_null(8) %0" "",
    "parameter 0 (from 0) of '@k' is marked dereferenceable_or_null(8) on a value of type i64"),
   (kernelText "float noalias %0" "",
    "parameter 0 (from 0) of '@k' is marked noalias on a value of type float"),
   (kernelText "<2 x i32> captures(none) %0" "",
    "parameter 0 (from 0) of '@k' is marked captures(none) on a value of type <2 x i32>"),
   (kernelText "i32 nocapture %0" "",
    "parameter 0 (from 0) of '@k' is marked nocapture on a value of type i32"),
   (kernelText "i32 readonly %0" "",
    "parameter 0 (from 0) of '@k' is marked readonly on a value of type i32"),
   ("define nonnull i32 @f() {\n  ret i32 0\n}\n",
    "the result of '@f' is marked nonnull on a value of type i32"),
   (typedText hDef "  call void @h(i32 noalias 0)\n",
    "argument 0 (from 0) of the call in '@k' (block '%2', statement 0) is marked noalias on a \
      value of type i32"),
   -- a kernel returning a value; `byref` and `sret` on a value that is not `ptr`; `sret` on a
   -- parameter of a function returning `i32`
   ("define ptx_kernel i32 @k() {\n  ret i32 1\n}\n",
    "the definition of '@k', a ptx_kernel whose result is of type i32, not void"),
   (kernelText "i32 byref(i32) %0" "",
    "parameter 0 (from 0) of '@k' is marked byref(i32) on a value of type i32, an attribute of \
      one pointer"),
   (kernelText "<2 x ptr> byref(i32) %0" "",
    "parameter 0 (from 0) of '@k' is marked byref(i32) on a value of type <2 x ptr>, an \
      attribute of one pointer"),
   (kernelText "i32 sret(i32) %0" "",
    "parameter 0 (from 0) of '@k' is marked sret(i32) on a value of type i32, an attribute of \
      one pointer"),
   ("define i32 @h(ptr sret(i32) %0) {\n  ret i32 0\n}\n",
    "'@h' has its parameter at position 0 (from 0) marked sret with a result of type i32"),
   -- payloads: `memory` and `captures` items LangRef does not list, `memory()` and a location
   -- given twice; pairs of function attributes LangRef forbids together
   (groupText "memory(bogus)",
    "the attribute group #0 holds memory(bogus), where LangRef"),
   (groupText "memory()",
    "the attribute group #0 holds memory(), where LangRef"),
   (groupText "memory(argmem: read, argmem: write)",
    "the attribute group #0 holds memory(argmem: read, argmem: write), where LangRef"),
   (kernelText "ptr captures(bogus) %0" "",
    "parameter 0 (from 0) of '@k' is marked captures(bogus), where LangRef"),
   (groupText "noinline alwaysinline",
    "the attribute group #0 holds noinline together with alwaysinline"),
   (groupText "minsize optnone",
    "the attribute group #0 holds minsize together with optnone"),
   (groupText "optsize optnone",
    "the attribute group #0 holds optsize together with optnone"),
   -- The kind of value (`Attr.tyBad`): `zeroext` on a `float` parameter, `noundef` on a `void`
   -- result; `nofree` on an `i32` parameter (`Attr.ptrBad`). The signature on a result
   -- (`Attr.sigBad`): `zeroext` with `signext`. `immarg` with another attribute than `range` on
   -- a declaration's parameter (`Attr.sigBad`).
   (kernelText "float zeroext %0" "",
    "parameter 0 (from 0) of '@k' is marked zeroext on a value of type float, an attribute of \
      integers"),
   ("define noundef void @h() {\n  ret void\n}\n",
    "the result of '@h' is marked noundef on a value of type void, which has no value"),
   (kernelText "i32 nofree %0" "",
    "parameter 0 (from 0) of '@k' is marked nofree on a value of type i32, an attribute of \
      pointers"),
   ("define zeroext signext i8 @h() {\n  ret i8 0\n}\n",
    "'@h' has its result marked zeroext signext, where this library admits at most one of \
      zeroext, signext on one result"),
   ("declare void @llvm.nvvm.cp.async.wait.group(i32 immarg zeroext)\n",
    "'@llvm.nvvm.cp.async.wait.group' has its parameter at position 0 (from 0) marked immarg \
      zeroext, where this library admits immarg with no other attribute but range"),
   -- Integer flags an operator's syntax does not admit (`BinOp.flagsBad`): `disjoint` on `xor`,
   -- `nuw` on `and`, `nsw` on `udiv`, `exact` on `add`; flags the parser reads on no cast (`nneg`
   -- on `zext` and `uitofp` only), no `icmp` and no `phi`.
   (kernelText "i32 %0" "  %r = xor disjoint i32 %0, 1\n",
    "xor with the flags disjoint, where LangRef's syntax of xor admits no flag"),
   (kernelText "i32 %0" "  %r = and nuw i32 %0, 1\n",
    "and with the flags nuw, where LangRef's syntax of and admits no flag"),
   (kernelText "i32 %0" "  %r = udiv nsw i32 %0, 1\n",
    "udiv with the flags nsw, where LangRef's syntax of udiv admits exact"),
   (kernelText "i32 %0" "  %r = add exact i32 %0, 1\n",
    "add with the flags exact, where LangRef's syntax of add admits nuw and nsw"),
   (kernelText "i32 %0" "  %r = trunc nuw i32 %0 to i8\n", "unsupported type 'nuw'"),
   (kernelText "i32 %0" "  %r = sext nneg i32 %0 to i64\n", "unsupported type 'nneg'"),
   (kernelText "i32 %0" "  %r = icmp samesign ult i32 %0, 1\n",
    "unsupported icmp predicate 'samesign'"),
   (kernelText "i1 %0" "  br label %3\n3:\n  %4 = phi fast float [ 1.0, %2 ]\n",
    "unsupported type 'fast'"),
   -- Fast-math flags on a call whose result is no floating-point type (`FastMath.resultBad`).
   (tidX ++ kernelText "ptr %0" "  %x = call nnan i32 @llvm.nvvm.read.ptx.sreg.tid.x()\n",
    "call with the fast-math flags nnan on a non-floating-point result, where LangRef \
      (\"'call' Instruction\") says \"Fast-math flags are only valid for calls that return \
      supported floating-point types\""),
   -- An operand type outside its opcode's class (`Inst.classBad`, LangRef's Arguments of each
   -- instruction): an integer operation on `float`, a floating-point one on `i32`, `icmp` of
   -- `float`, `fcmp` of `i32`.
   (kernelText "float %0" "  %r = add nsw float %0, %0\n",
    "integer operation on operands that are no integer or vector of integers, where LangRef"),
   (kernelText "i32 %0" "  %r = fadd contract i32 %0, %0\n",
    "floating-point operation on operands that are no floating-point type or vector of one"),
   (kernelText "float %0" "  %r = icmp eq float %0, %0\n",
    "icmp of operands that are no integer, pointer or vector of either, where LangRef"),
   (kernelText "i32 %0" "  %r = fcmp oeq i32 %0, %0\n",
    "fcmp of operands that are no floating-point type or vector of one, where LangRef"),
   -- An operand at a position LangRef fixes, of another class (`Inst.operandBad`): a `load`'s and
   -- a `store`'s address of type `i32`, an `alloca`'s count of type `float`, an `atomicrmw` on an
   -- `i32` address, `atomicrmw add` of a `float` and `atomicrmw fadd` of an `i32`.
   (kernelText "i32 %0" "  %r = load i32, i32 %0, align 4\n",
    "load from an address that is no pointer, where LangRef's syntax of load reads"),
   (kernelText "i32 %0" "  store i32 7, i32 %0, align 4\n",
    "store to an address that is no pointer, where LangRef's syntax of store reads"),
   (kernelText "float %0" "  %r = alloca i8, float %0, align 1\n",
    "alloca with a count that is no integer, where LangRef"),
   (kernelText "i32 %0" "  %r = atomicrmw add i32 %0, i32 %0 monotonic, align 4\n",
    "atomicrmw on an address that is no pointer, where LangRef"),
   (kernelText "ptr %0, float %1" "  %r = atomicrmw add ptr %0, float %1 monotonic, align 4\n",
    "atomicrmw of an operand whose type its operation does not take, where LangRef"),
   (kernelText "ptr %0, i32 %1" "  %r = atomicrmw fadd ptr %0, i32 %1 monotonic, align 4\n",
    "atomicrmw of an operand whose type its operation does not take, where LangRef"),
   -- A result or a parameter of type `label` (`Attr.sigBad`; LangRef, "Function Type").
   ("define noundef label @bad() {\n  unreachable\n}\n",
    "'@bad' has its result of type label, which is not void and has no size"),
   ("define label @bad() {\n  unreachable\n}\n",
    "'@bad' has its result of type label, which is not void and has no size"),
   ("define void @bad(label %0) {\n  ret void\n}\n",
    "of type label, which has no size"),
   -- A register at `ctlz`'s flag, its declaration written without `immarg` (`Func.immAt`).
   (kernelText "i32 %x, i1 %f" "  %a = call i32 @llvm.ctlz.i32(i32 %x, i1 %f)\n" ++
      "declare i32 @llvm.ctlz.i32(i32, i1)\n",
    "is %f at type i1, not a constant, where the intrinsic takes a constant whatever its \
      declaration says"),
   -- An inline-asm operand with an ABI attribute (`AsmCall.checkCall`: no attribute at all).
   (kernelText "i32 %0, ptr addrspace(1) %1" "  call void asm sideeffect \
      \"cp.async.cg.shared.global [$0], [$1], $2;\", \"r,l,n\"(i32 inreg %0, \
      ptr addrspace(1) %1, i32 16)\n",
    "\"r,l,n\" in '@k': an argument with attributes")]

/-- Text `s` with NVPTX's first layout line in front (`Target.nvptx.layoutLine`, which ends in a
space and no line break, so `s`'s lines keep their numbers) when `s` has no `target datalayout`
line of its own, and `s` itself otherwise: a refusal's text is then refused at the check its
fragment names, not at the layout check (`Module.layoutBad`, which refuses a module with no layout
line). -/
def atNvptx (s : String) : String :=
  if (s.splitOn "target datalayout").length > 1 then s else Target.nvptx.layoutLine ++ s

-- `atNvptx` changes the text: as it is, a text of no layout line that parses is refused at the
-- layout check, read at LangRef's defaults, and every refusal's text is refused.
#guard (match importBytes "define void @f() {\n  ret void\n}\n".toUTF8 with
    | .ok _ => "accepted" | .error e => e) ==
  s!"unsupported: the data layout is none of the NVPTX backend's, where LangRef (\"Data Layout\") \
    says the layout \"is required to match what the ultimate code generator expects\": it gives \
    pointers of address space 6 of 64 bits aligned to 64, where it has 32 bits aligned to 32 in \
    \"{Target.nvptx.layouts.getD 0 ""}\"; pointers of address space 101 of 64 bits aligned to 64, \
    where it has 32 bits aligned to 32 in \"{Target.nvptx.layouts.getD 1 ""}\"; i64 aligned to 32 \
    bits, where it has 64 bits in \"{Target.nvptx.layouts.getD 2 ""}\"; the module has no target \
    datalayout line, and LangRef (\"Data Layout\") says \"If you don't specify the string, the \
    default specifications will be used\""
#guard refusals.all fun (src, _) => (importBytes src.toUTF8).toOption.isNone

/-- The tab-separated rows of a file without its header. -/
def rows (path : System.FilePath) : IO (List (List String)) := do
  let ls := (← IO.FS.lines path).toList.filter (· ≠ "")
  return (ls.drop 1).map (·.splitOn "\t")

/-- The test driver `lake test` runs, on the corpus directory `args` names (default
`tests/corpus`): the SHA-256 vectors, the importer's refusals, and for every `MANIFEST.tsv` row its
digest, its parse, print and reparse, and its import or its listed refusal; then the evaluation
tests. Exit code 0 when every check passes, 1 otherwise. With the first argument `gpu`,
`MojoProofTest.Gpu.main` on the other arguments. -/
def main (args : List String) : IO UInt32 := do
  if args.head? == some "gpu" then return ← MojoProofTest.Gpu.main args.tail
  let root : System.FilePath := args.headD "tests/corpus"
  let mut fails : Array String := #[]
  for (msg, d) in shaVectors do
    let h := SHA256.hex msg.toUTF8
    unless h = d do fails := fails.push s!"sha256 \"{msg}\": {h}"
  for (src, frag) in refusals do
    match importBytes (atNvptx src).toUTF8 with
    | .ok _ => fails := fails.push s!"accepted: {src}"
    | .error e =>
      unless (e.splitOn frag).length > 1 do fails := fails.push s!"refusal '{e}' lacks '{frag}'"
  let listed := (← rows (root / "REFUSALS.tsv")).filterMap fun
    | [p, r] => some (p, r)
    | _ => none
  let manifest ← rows (root / "MANIFEST.tsv")
  let mut refused : Array (String × String) := #[]
  let mut ok := 0
  for row in manifest do
    let (p, sha) := (row.headD "", (row.drop 1).headD "")
    let bytes ← IO.FS.readBinFile (root / p)
    let h := SHA256.hex bytes
    unless h = sha do fails := fails.push s!"{p}: sha256 {h}, manifest {sha}"
    match parse bytes with
    | .error e => fails := fails.push s!"{p}: {e}"
    | .ok m =>
      if let some l := printDiff bytes m then
        fails := fails.push s!"{p}: the printed module's tokens differ from the file's at line {l}"
      match parse (print m).toUTF8 with
      | .error e => fails := fails.push s!"{p}: printed text does not parse: {e}"
      | .ok m' => unless m == m' do fails := fails.push s!"{p}: round trip changed the module"
      -- the import of `importBytes`: the expansions (`Module.expand`), then the check
      match m.expand >>= (·.check h) with
      | .ok _ => ok := ok + 1
      | .error e => refused := refused.push (p, e)
  for (p, e) in refused do
    unless listed.contains (p, e) do fails := fails.push s!"{p}: refused but not listed: {e}"
  for (p, r) in listed do
    unless refused.contains (p, r) do fails := fails.push s!"{p}: listed refusal did not occur: {r}"
  fails := fails ++ (← MojoProofTest.evalTests)
  IO.println s!"sha256 vectors: {shaVectors.length}; refusal tests: {refusals.length}"
  IO.println s!"corpus: {manifest.length} files, {ok} imported, {refused.size} refused (listed)"
  for f in fails do IO.eprintln s!"FAIL {f}"
  if fails.isEmpty then IO.println "all tests passed"; return 0
  else IO.eprintln s!"{fails.size} failures"; return 1
