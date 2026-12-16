import MojoProof.LLVM.Import
import MojoProofTest.StartLayout

/-!
# Tests of the inline assembly the importer accepts (MojoProof/LLVM/Asm.lean, Expand.lean)

`AsmCall.ofText?` recognizes the two `cp.async` strings of the multistage GEMM kernels and the
mbarrier forms of the sweep's kernels (MojoProofTest/Mbarrier.lean), each with `sideeffect`, and
nothing else: not the strings without `sideeffect`, not one form's template with
the other's constraints, not the two e4m3 conversions of the float8 kernels. `AsmCall.checkCall`
accepts the corpus calls and fails, naming the check, on a result, fast-math flags, an argument
attribute and each wrong operand (a size other than the constant 16, a shared destination given as
a pointer, a source in another address space, a missing or an extra operand). `Module.check`, on
modules written here, accepts both forms and refuses a near miss with the check that fails; the
e4m3 conversions it accepts, as calls of their intrinsics (`Func.expandCvt`,
MojoProofTest/FloatCvt.lean). `cp.async.wait.all` is read at `void ()` and refused at
`void (i32)`; in the sweep's two `mha` files of tests/sweep/483e1348/ that call it, every
`cp.async` declaration is read and the importer's refusal, if any, names no `cp.async` intrinsic
or form.

For Triton's predicated family, the expansion's five refusals: `Asm.clobber?` finds LangRef's
case of an output written before a later instruction reads an input of its register class or tied
to it, early-clobber or not, and not an early-clobber output's untied input, another class or one
instruction; a store's call that names a result is refused at its line by the parser
(tests/triton/vadd_b128.ll with `%bad = ` at line 23) and by the expansion in a module built with
one; the data layouts that do not pack a shape (`PredAsm.packed`: the structs of 32-bit words at
`i32:64`, that of 64-bit words at `i64:128`, no one-lane shape) refuse
tests/triton/vadd_b1024_d16.ll at `i32:64`, while tests/triton/vadd_b128.ll, of one lane, expands
there to accesses of one `i32` at alignment 4 (and is refused by its layout). Every address
operand inside `[ ]` of both families is of constraint `l` (64 bits) for a pointer of space 1, or
`cp.async`'s `r` for its `i32`. Every module whose explicit target triple's architecture no entry
of `Target.all` has is refused (`Module.tripleBad`): vadd_b128.ll, a `cp.async` call and a call
of `llvm.nvvm.read.ptx.sreg.tid.x` with the triple `x86_64-unknown-linux-gnu` or
`nvptx-nvidia-cuda` refused, with `nvptx64-nvidia-cuda` or none accepted, and a module of one
`ret void` with the first refused. Every module whose layout differs from each of NVPTX's
layouts in some field LangRef defines is refused (`Target.layoutBad`, `Target.diff`): vadd_b128.ll
with `p42:32:32` (a 32-bit space no NVPTX layout has), `A5`, `p1:128:128`, `p1:32:32`, `p:32:32`,
`p1:64:128`, `f32:64`, `v64:32` or `i64:128` (`{i8, i64}`'s second field at 16, not 8), and at
fields the semantics does not read: `f128:64`, `f80:128` (a size the table's layouts do not list),
a preferred alignment (`i32:32:128` among them), the stack's, the native widths (with 8, or in
another order: `n64:32:16`), the mangling, the aggregates' preferred alignment; at its
specification, by the parser, vadd_b128.ll with a written address space 0 (`p0:64:64`) or 2^24, a
written stack alignment 0 (`S0`), or a float entry at a size no floating-point type has
(`f24:32`); the `cp.async` form
and a kernel that loads a `ptr addrspace(1)` at such layouts, at LangRef's defaults (written `""`,
`e`, `e-p:64:64` or in full: `i64` aligned to 32) and at `p3:64:64` alone. Accepted: each of the
table's layouts (which parse, and agree with themselves; the first parses to
`Target.nvptxLayout`), with `p42:64:64`, `p1:64:64`, `i32:32:32`, `f128:128`, `a:0:64`,
`p16777215:64:64`, `A0`, `P0`, `G0`, `i24:32`, `n16-n32:64` and others that restate what they
give, and every tests/triton file. A module with no layout line is
read at LangRef's defaults (`Module.layoutText`) and refused, with the empty text's reason and a
note that it has no layout line; the modules written here start with NVPTX's first layout line
(`Target.layoutLine`).

A direct call of an intrinsic the module does not declare is refused with the callee named
(`Module.addedCalleeBad`), also when inline PTX elsewhere would make the expansion add that
declaration (`ex2Direct`), and imports with the declaration. An expansion of
`sqrt.approx.ftz.f32` or of `redux.sync.add.u32` does not reuse a declaration of its intrinsic
with an attribute its own declaration lacks (`Func.extraAttr`: a `noundef` result or parameter),
naming the attribute, and reuses one without.
-/

namespace MojoProofTest.Asm

open MojoProof.LLVM
open MojoProofTest.StartLayout (nvptxLayout)

/-! The strings. -/

#guard AsmCall.all.all fun a => AsmCall.ofText? true a.text.1 a.text.2 == some a
#guard AsmCall.ofText? true "cp.async.cg.shared.global [$0], [$1], $2;" "r,l,n" ==
  some .cpAsyncCg
#guard AsmCall.ofText? true "cp.async.cg.shared.global [$0], [$1], $2, $3;" "r,l,n,r" ==
  some .cpAsyncCgSrc
-- Without `sideeffect`, one template with the other's constraints, the conversions.
#guard AsmCall.ofText? false "cp.async.cg.shared.global [$0], [$1], $2;" "r,l,n" == none
#guard AsmCall.ofText? true "cp.async.cg.shared.global [$0], [$1], $2;" "r,l,n,r" == none
#guard AsmCall.ofText? true "cp.async.cg.shared.global [$0], [$1], $2, $3;" "r,l,n" == none
#guard AsmCall.ofText? true "cvt.rn.f16x2.e4m3x2 $0, $1;" "=r,h" == none
#guard AsmCall.ofText? false "cvt.rn.satfinite.e4m3x2.f32 $0, $1, $2;" "=h,f,f" == none

/-! The call checks. -/

/-- The operand `v` of type `t`, with no attributes. -/
def arg (t : Ty) (v : Value) : TValue × List Attr := (.mk t v, [])

/-- The corpus operands of `cpAsyncCg`: `i32 %0, ptr addrspace(1) %1, i32 16`. -/
def ops3 : List (TValue × List Attr) := [arg (.int 32) (.loc 0), arg (.ptr 1) (.loc 1),
  arg (.int 32) (.int 16)]

/-- The corpus operands of `cpAsyncCgSrc`: those of `cpAsyncCg` and `i32 %2`. -/
def ops4 : List (TValue × List Attr) := ops3 ++ [arg (.int 32) (.loc 2)]

/-- `checkCall` as text: `ok` or its error. -/
def checkText (a : AsmCall) (fm : FastMath) (ret : Ty) (args : List (TValue × List Attr)) :
    String :=
  match a.checkCall fm ret args with
  | .ok () => "ok"
  | .error e => e

/--
info: ok
ok
a result
fast-math flags
an argument with attributes
operands other than (i32, ptr addrspace(1), i32 16)
operands other than (i32, ptr addrspace(1), i32 16)
operands other than (i32, ptr addrspace(1), i32 16)
operands other than (i32, ptr addrspace(1), i32 16)
operands other than (i32, ptr addrspace(1), i32 16, i32)
operands other than (i32, ptr addrspace(1), i32 16, i32)
-/
#guard_msgs in
#eval IO.println ("\n".intercalate [
  checkText .cpAsyncCg {} .void ops3,
  checkText .cpAsyncCgSrc {} .void ops4,
  checkText .cpAsyncCg {} (.int 32) ops3,
  checkText .cpAsyncCg { nnan := true } .void ops3,
  checkText .cpAsyncCg {} .void ((ops3.take 2) ++ [(.mk (.int 32) (.int 16), [.flag "noundef"])]),
  -- a size of 8, a pointer destination, a shared source
  checkText .cpAsyncCg {} .void ((ops3.take 2) ++ [arg (.int 32) (.int 8)]),
  checkText .cpAsyncCg {} .void (arg (.ptr 3) (.loc 0) :: ops3.drop 1),
  checkText .cpAsyncCg {} .void
    (ops3.take 1 ++ [arg (.ptr 3) (.loc 1)] ++ ops3.drop 2),
  -- an extra operand, a missing one
  checkText .cpAsyncCg {} .void ops4,
  checkText .cpAsyncCgSrc {} .void ops3,
  checkText .cpAsyncCgSrc {} .void (ops3 ++ [arg (.int 64) (.loc 2)])])

/-! `Module.check` on modules with one call. -/

/-- A module of one function `@f(i32 %0, ptr addrspace(1) %1, i32 %2)` whose body is the line
`call`, then `ret void`, after NVPTX's first layout line (`Target.layoutLine`). -/
def withCall (call : String) : String := Target.nvptx.layoutLine ++
  s!"define void @f(i32 %0, ptr addrspace(1) %1, i32 %2) \{\n  {call}\n  ret void\n}\n"

/-- `importBytes` on `text` (the parse, the expansion of Triton's predicated calls, then
`Module.check`): `accepted` or the error. -/
def importText (text : String) : String :=
  match importBytes text.toUTF8 with
  | .ok _ => "accepted"
  | .error e => e

/--
info: accepted
accepted
unsupported inline asm "cp.async.cg.shared.global [$0], [$1], $2;", "r,l,n" in '@f': operands other
than (i32, ptr addrspace(1), i32 16)
unsupported inline asm "cp.async.cg.shared.global [$0], [$1], $2, $3;", "r,l,n,r" in '@f': a result
unsupported inline asm "cp.async.cg.shared.global [$0], [$1], $2;", "r,l,n" in '@f'
accepted
accepted
-/
#guard_msgs (whitespace := lax) in
#eval IO.println ("\n".intercalate [
  importText (withCall "call void asm sideeffect \"cp.async.cg.shared.global [$0], [$1], $2;\", \
    \"r,l,n\"(i32 %0, ptr addrspace(1) %1, i32 16)"),
  importText (withCall "call void asm sideeffect \"cp.async.cg.shared.global [$0], [$1], $2, \
    $3;\", \"r,l,n,r\"(i32 %0, ptr addrspace(1) %1, i32 16, i32 %2)"),
  importText (withCall "call void asm sideeffect \"cp.async.cg.shared.global [$0], [$1], $2;\", \
    \"r,l,n\"(i32 %0, ptr addrspace(1) %1, i32 8)"),
  importText (withCall "%4 = call i32 asm sideeffect \"cp.async.cg.shared.global [$0], [$1], $2, \
    $3;\", \"r,l,n,r\"(i32 %0, ptr addrspace(1) %1, i32 16, i32 %2)"),
  importText (withCall "call void asm \"cp.async.cg.shared.global [$0], [$1], $2;\", \
    \"r,l,n\"(i32 %0, ptr addrspace(1) %1, i32 16)"),
  importText (withCall "%4 = call i32 asm \"cvt.rn.f16x2.e4m3x2 $0, $1;\", \"=r,h\"(i16 0)"),
  importText (withCall "%4 = call i16 asm \"cvt.rn.satfinite.e4m3x2.f32 $0, $1, $2;\", \
    \"=h,f,f\"(float 0.000000e+00, float 0.000000e+00)")])

/-! The expansion's refusals of Triton's predicated family (MojoProof/LLVM/Expand.lean). An output
written before a later instruction reads an input LLVM may assign the same register
(`Asm.clobber?`): LangRef's case, two instructions where the first writes one output and the second
reads an input, is found; an early-clobber output (`=&`), an input of another register class, a
one-instruction template and the family's tied loads are not; an input tied to the written output
or of a class the table does not know (`m`) is, conservatively. -/

#guard Asm.clobber? "mov.u32 $0, $2;\n\tmov.u32 $1, $3;" "=r,=r,r,r" == some (0, 3)
#guard Asm.clobber? "mov.u32 $0, $2;\n\tmov.u32 $1, $3;" "=&r,=r,r,r" == none
#guard Asm.clobber? "mov.u32 $0, $2;\n\tmov.u32 $1, $3;" "=r,=r,r,l" == none
#guard Asm.clobber? "mov.u32 $0, $2;\n\tmov.u32 $1, $3;" "=h,=r,r,c" == some (0, 3)
#guard Asm.clobber? "mov.u32 $0, $2;\n\tmov.u32 $1, $3;" "=f,=r,r,r" == some (0, 3)
#guard Asm.clobber? "mov.u32 $0, $1;" "=r,r" == none
#guard Asm.clobber? "mov.u32 $0, 0x0;\n\tmov.u32 $1, $2;" "=r,=r,0" == some (0, 2)
#guard Asm.clobber? "mov.u32 $0, 0x0;\n\tld.u32 $1, $2;" "=r,=r,m" == some (0, 2)
#guard Asm.clobber? "mov.u32 $0, 0x0;\n\tmov.u32 $1, $2;" "=r,=r,r,~{memory}" == some (0, 2)
-- An input tied to an early-clobber output is in that output's register (LangRef, "Input
-- constraints"): the write of `$0` before the read of `$2` is found; an untied input of the same
-- class is not, the early-clobber output having a register of its own.
#guard Asm.clobber? "mov.u32 $0, 0x0;\n\tmov.u32 $1, $2;" "=&r,=r,0" == some (0, 2)
#guard Asm.clobber? "mov.u32 $0, 0x0;\n\tmov.u32 $1, $2;" "=&r,=r,r" == none
#guard [PredAsm.ld 2 32 .tied, .ld 4 32 .tied, .ld 1 32 .zero, .ld 1 16 .mov, .st 2 64].all
  fun a => Asm.clobber? a.text.1 a.text.2 == none

/-- The text of tests/triton/`name`, with its line `k` (from 1) replaced by `f` of it. -/
def tritonAt (name : String) (k : Nat) (f : String → String) : IO String := do
  let ls := (← IO.FS.readFile ("tests/triton/" ++ name)).splitOn "\n"
  return "\n".intercalate (ls.set (k - 1) (f (ls.getD (k - 1) "")))

/-! A store's call that names a result, though its type is void: the parser refuses it at its line
(here line 23 of tests/triton/vadd_b128.ll), and the expansion refuses a module built with one,
which reaches it without the parser. -/

/--
info: line 23: a result name on an instruction that has no result, a store or a call of type void
(LangRef, "Void Type": "The void type does not represent any value")
-/
#guard_msgs (whitespace := lax) in
#eval show IO Unit from do
  IO.println (importText (← tritonAt "vadd_b128.ll" 23
    (·.replace "  tail call void asm" "  %bad = tail call void asm")))

/-- Module `m` with each call of a predicated store naming the result `%r`. -/
def nameStores (m : Module) (r : Nat) : Module :=
  { m with funcs := m.funcs.map fun f => { f with blocks := f.blocks.map fun b =>
    { b with stmts := b.stmts.map fun st =>
      if st.predAsm?.any (·.1 matches .st ..) then { st with res := some r } else st } } }

/--
info: expanded
unsupported: the predicated inline PTX "@$2 st.global.b32 [ $1 + 0 ], { $0 };" with a result name,
though its result type is void (LangRef, "Void Type")
-/
#guard_msgs (whitespace := lax) in
#eval show IO Unit from do
  let m ← IO.ofExcept (parse (← IO.FS.readBinFile "tests/triton/vadd_b128.ll"))
  for m in [m, nameStores m 100] do
    IO.println (match m.expandAsm with | .ok _ => "expanded" | .error e => e)

/-! The memory type: the PTX access of `n` lanes of `w` bits is their `n * w / 8` bytes back to
back, so the expansion refuses a data layout under which the struct of the lanes has another size
or a lane another offset (`PredAsm.packed`). A scalar `iW` is stored in its `w / 8` bytes at every
layout (`Layout.stored`), so every one-lane shape is packed at `i16:32`, `i32:64` and `i64:128`;
the structs of 32-bit words are not at `i32:64`, nor that of two 64-bit words at `i64:128`. -/

/-- The shapes of the predicated family (`PredAsm.shapes`) that layout `spec` does not pack;
`none` when `spec` does not parse. -/
def unpacked (spec : String) : Option (List (Nat × Nat)) :=
  match MojoProof.Sem.Layout.parse spec with
  | .ok l => some (PredAsm.shapes.filter fun (n, w) => !PredAsm.packed l n w)
  | .error _ => none

#guard PredAsm.shapes == [(1, 16), (1, 32), (1, 64), (2, 32), (2, 64), (4, 32)]
#guard unpacked "" == some []
#guard unpacked "e-p3:32:32-p4:32:32-p5:32:32-p6:32:32-p7:32:32-p101:32:32-i64:64-i128:128-\
  i256:256-v16:16-v32:32-n16:32:64" == some []
#guard unpacked "e-i16:32" == some []
#guard unpacked "e-i32:64" == some [(2, 32), (4, 32)]
#guard unpacked "e-i64:128" == some [(2, 64)]
#guard (MojoProof.Sem.Layout.parse "e-i32:64").toOption.map (·.stored (.int 32)) == some 4

/-- Tests/triton/`name` with `i32:64` added to its data layout. -/
def at32x64 (name : String) : IO String :=
  return (← IO.FS.readFile ("tests/triton/" ++ name)).replace "-i64:64-" "-i32:64-i64:64-"

/--
info: unsupported: the predicated inline PTX "mov.u32 $0, 0x0;\0A\09mov.u32 $1, 0x0;\0A\09mov.u32
$2, 0x0;\0A\09mov.u32 $3, 0x0;\0A\09@$5 ld.global.v4.b32 { $0, $1, $2, $3 }, [ $4 + 0 ];" at a data
layout that does not lay its 4 lanes of i32 out back to back in 16 bytes
refused by its layout
-/
#guard_msgs (whitespace := lax) in
#eval show IO Unit from do
  IO.println (importText (← at32x64 "vadd_b1024_d16.ll"))
  let e := importText (← at32x64 "vadd_b128.ll")
  IO.println (if e.startsWith "unsupported: the data layout is none of the NVPTX backend's" &&
    (e.splitOn "i32 aligned to 64 bits").length > 1 then "refused by its layout" else e)

-- The scalar file at `i32:64`: its layout changed, and each expanded access is one `i32` of 4
-- bytes at alignment 4 (`Module.expandAsm`, before the layout check refuses it).
#guard_msgs in
#eval show IO Unit from do
  let t ← at32x64 "vadd_b128.ll"
  if t == (← IO.FS.readFile "tests/triton/vadd_b128.ll") then
    throw (IO.userError "the layout did not change")
  let m ← IO.ofExcept (parse t.toUTF8 >>= Module.expandAsm)
  let accs := m.funcs.toList.flatMap fun f => f.blocks.toList.flatMap fun b => b.stmts.toList.filter
    (·.inst matches .load .. | .store ..)
  unless accs.length == 3 && accs.all (fun st => st.inst matches .load false (.int 32) _ (some 4)
      | .store false ⟨.int 32, _⟩ _ (some 4)) do
    throw (IO.userError s!"accesses {accs.length}")

/-! The address's register: every member's address operand inside `[ ]` (numbered over
`Asm.codes`) is its pointer of address space 1, the argument after its `k` value operands, of
constraint `l` (a 64-bit register, LangRef, "Constraint Codes", NVPTX); `cp.async`'s are its `i32`
destination, of `r` (32 bits), and its pointer of space 1, of `l`; an mbarrier form's one address
is its object's `i32` shared address, of `r`. A layout `Target.layoutBad`
admits gives space 1 64-bit pointers, so each address fits its register at every imported module.
-/

/-- The operand numbers inside `[ ]` of instruction text `s`, in order (PTX ISA 9.5 §6.4.1,
"Addresses as Operands"). -/
def addrs (s : String) : List Nat :=
  ((s.splitOn "[").drop 1).flatMap fun p => Asm.operandsOf ((p.splitOn "]").headD "")

#guard addrs "@$2 st.global.b32 [ $1 + 0 ], { $0 };" == [1]
#guard addrs "mov.u32 $0, 0x0;\n\t@$2 ld.global.b32 { $0 }, [ $1 + 0 ];" == [1]
#guard Asm.codes "=r,l,b,~{memory}" == ["=r", "l", "b"]
#guard PredAsm.all.all fun a =>
  let o := ((Asm.codes a.text.2).filter (·.startsWith "=")).length
  (addrs a.text.1).map (fun i => ((Asm.codes a.text.2)[i]?, i - o)) == [(some "l", a.dims.2.2)]
#guard AsmCall.all.all fun a =>
  (addrs a.text.1).map ((Asm.codes a.text.2)[·]?) ==
    if a == .cpAsyncCg || a == .cpAsyncCgSrc then [some "r", some "l"] else [some "r"]

/-- `Target.layoutBad`'s reason at NVPTX (`Target.nvptx`) and the layout text `spec` (`""` when
it passes or does not parse). -/
def layoutWhy (spec : String) : String :=
  match MojoProof.Sem.Layout.parse spec with
  | .ok l => (Target.nvptx.layoutBad l).getD ""
  | .error _ => ""

/-- Tests/triton/vadd_b128.ll with its data layout (line 3) `layout`. -/
def b128At (layout : String) : IO String :=
  tritonAt "vadd_b128.ll" 3 fun _ => s!"target datalayout = \"{layout}\""

/-- `nvptxLayout` with `spec` put first (after its `e`). -/
def withSpec (spec : String) : String :=
  nvptxLayout.replace "e-p3" s!"e-{spec}-p3"

/-- `nvptxLayout` with `i64:128` for its `i64:64`. -/
def at128 : String := nvptxLayout.replace "i64:64" "i64:128"

#guard nvptxLayout.startsWith "e-p3:32:32-" && (at128.splitOn "i64:128").length == 2

-- The table's layouts parse, each agrees with itself (`Target.diff`) and passes, and none is
-- LangRef's defaults.
#guard Target.all.all fun t => t.layouts.all fun s => match MojoProof.Sem.Layout.parse s with
  | .ok l => Target.diff l l == none && (t.layoutBad l).isNone && Target.diff l {} != none
  | .error _ => false

/-- `e` with the table's layouts written `L0`, `L1` and `L2`. -/
def named (e : String) : String :=
  (Target.nvptx.layouts.zipIdx).foldl (fun e (s, i) => e.replace s s!"L{i}") e

/--
info: unsupported: the data layout is none of the NVPTX backend's, where LangRef ("Data Layout")
says the layout "is required to match what the ultimate code generator expects": it gives pointers
of address space 101 of 32 bits aligned to 32, where it has 64 bits aligned to 64 in "L0"; pointers
of address space 42 of 32 bits aligned to 32, where it has 64 bits aligned to 64 in "L1"; pointers
of address space 101 of 32 bits aligned to 32, where it has 64 bits aligned to 64 in "L2"
-/
#guard_msgs (whitespace := lax) in
#eval show IO Unit from do IO.println (named (importText (← b128At (withSpec "p42:32:32"))))

-- tests/triton/vadd_b128.ll at a layout none of NVPTX's has, refused with `layoutWhy`'s reason:
-- a 32-bit space 42, `alloca` in space 5, 128- or 32-bit global pointers, 32-bit generic ones,
-- global ones aligned to 128, `float` aligned to 64 bits, 64-bit vectors aligned to 32 (also
-- preferring 64, the table's preference), `i64` aligned to 128; at the fields the semantics does
-- not read (`Target.diff`): `fp128` aligned to 64 bits (a width the table's layouts leave at
-- LangRef's default), `i32`, `double`, 128-bit vectors or global pointers preferring 128 bits or
-- more, the stack aligned to 32 bits, the native widths with 8, the mangling `e`, aggregates
-- preferring 32 bits, the global pointers indexed by 32 bits, the globals in space 1, space 1
-- non-integral; at `p42:64:64` and `p1:64:64`, which restate what the layout gives, as do
-- `i32:32:32`, `i64:64:64`, `f128:128`, `v128:128:128`, `p:64:64:64` and `a:0:64`, and
-- `v256:256` (the natural alignment of a size the table's layouts do not list), at the largest
-- address space LangRef admits (`p16777215:64:64`), at `A0`, `P0` and `G0` (no range stated), at
-- LangRef's default float entries `f16:16`, `f32:32` and `f64:64:64`, and at `i24:32` and
-- `v24:32` (the alignment the integer lookup and the vectors' natural alignment give that size),
-- at `p1:64:64:64:64` (the index width the size), and at each of the table's layouts accepted
#guard_msgs in
#eval show IO Unit from do
  let bad := ["p42:32:32", "A5", "p1:128:128", "p1:32:32", "p:32:32", "p1:64:128", "f32:64",
    "v64:32", "v64:32:64", "f128:64", "i32:32:128", "f64:64:128", "v128:128:256",
    "p1:64:64:128", "S32", "n8:16:32:64", "m:e", "a:0:32", "p1:64:64:64:32", "G1",
    "ni:1"].map withSpec
  let same := ["p42:64:64", "p1:64:64", "i32:32:32", "i64:64:64", "f128:128", "v128:128:128",
    "p:64:64:64", "a:0:64", "v256:256", "p16777215:64:64", "A0", "P0", "G0", "f16:16",
    "f32:32", "f64:64:64", "i24:32", "v24:32", "p1:64:64:64:64"].map withSpec
  for (layout, ok) in (bad ++ [at128]).map (·, false) ++
      (same ++ Target.nvptx.layouts).map (·, true) do
    let t ← b128At layout
    let why := layoutWhy layout
    unless (why == "") == ok && importText t == (if ok then "accepted" else why) do
      throw (IO.userError s!"{layout}: {importText t}")

-- the reasons at `f128:64` and at `i32:32:128`, a field the semantics does not read
/--
info: unsupported: the data layout is none of the NVPTX backend's, where LangRef ("Data Layout")
says the layout "is required to match what the ultimate code generator expects": it gives pointers
of address space 101 of 32 bits aligned to 32, where it has 64 bits aligned to 64 in "L0"; f128
aligned to 64 bits, where it has 128 bits in "L1"; pointers of address space 101 of 32 bits aligned
to 32, where it has 64 bits aligned to 64 in "L2"
unsupported: the data layout is none of the NVPTX backend's, where LangRef ("Data Layout") says the
layout "is required to match what the ultimate code generator expects": it gives pointers of address
space 101 of 32 bits aligned to 32, where it has 64 bits aligned to 64 in "L0"; i32 preferring 128
bits, where it has 32 bits in "L1"; pointers of address space 101 of 32 bits aligned to 32, where it
has 64 bits aligned to 64 in "L2"
-/
#guard_msgs (whitespace := lax) in
#eval IO.println ("\n".intercalate (["f128:64", "i32:32:128"].map (named ∘ layoutWhy ∘ withSpec)))

-- refused as LangRef's "Data Layout" states, at the specification: a written address space 0
-- (`p0:64:64`: space 0 is the one written by omitting its number) and one of 2^24, a written
-- stack alignment 0 (`S0`: the unspecified alignment is written by omitting `S`; LLVM's parser
-- refuses a zero alignment), and a float entry at a size no floating-point type has (`f24:32`);
-- and by the target check, an `f80` entry (a floating-point type's size the table's layouts do
-- not list, for which LangRef states no alignment)
/--
info: line 3: a written datalayout address space 0, where LangRef ("Data Layout") says "The address
space, <as>, is optional, and if not specified, denotes the default address space 0. The value of
<as> must be in the range [1,2^24)", in datalayout specification 'p0:64:64'
line 3: a datalayout address space not below 2^24, where LangRef ("Data Layout") says "The value of
<as> must be in the range [1,2^24)", in datalayout specification 'p16777216:64:64'
line 3: a written datalayout stack alignment 0, where LangRef ("Data Layout") says of S<size> "If
omitted, the natural stack alignment defaults to 'unspecified'" (LLVM's parser refuses a written
zero alignment), in datalayout specification 'S0'
line 3: a datalayout float size that is no floating-point type's (16, 32, 64, 80 or 128 bits),
where LangRef ("Data Layout") says of f<size> "Only values of <size> that are supported by the
target will work" and its floating-point types are half and bfloat (16 bits), float (32), double
(64), x86_fp80 (80), fp128 and ppc_fp128 (128), in datalayout specification 'f24:32'
unsupported: the data layout is none of the NVPTX backend's, where LangRef ("Data Layout") says the
layout "is required to match what the ultimate code generator expects": it gives pointers of address
space 101 of 32 bits aligned to 32, where it has 64 bits aligned to 64 in "L0"; f80 aligned to 128
bits, where it has no entry in "L1"; pointers of address space 101 of 32 bits aligned to 32, where
it has 64 bits aligned to 64 in "L2"
-/
#guard_msgs (whitespace := lax) in
#eval show IO Unit from do
  for spec in ["p0:64:64", "p16777216:64:64", "S0", "f24:32", "f80:128"] do
    IO.println (named (importText (← b128At (withSpec spec))))
-- and at the end of the layout, as LangRef's defaults list it; with `S` omitted, the stack's
-- alignment is 0, unspecified
#guard (MojoProof.Sem.Layout.parse (nvptxLayout ++ "-S0")).toOption.isNone &&
  (MojoProof.Sem.Layout.parse nvptxLayout).toOption.map (·.stack) == some 0

-- The native widths in the order written (this library's policy; LangRef calls them a set): the
-- table's `n16:32:64` as `n64:32:16` is refused by the target check; as `n16-n32:64`, which
-- `Layout.parse` reads as LLVM's parser does (a later `n` appends its widths), the same widths in
-- the same order, accepted.
/--
info: unsupported: the data layout is none of the NVPTX backend's, where LangRef ("Data Layout")
says the layout "is required to match what the ultimate code generator expects": it gives pointers
of address space 101 of 32 bits aligned to 32, where it has 64 bits aligned to 64 in "L0"; the
native integer widths [64, 32, 16], where it has [16, 32, 64] in "L1"; pointers of address space
101 of 32 bits aligned to 32, where it has 64 bits aligned to 64 in "L2"
accepted
accepted
-/
#guard_msgs (whitespace := lax) in
#eval show IO Unit from do
  for n in ["n64:32:16", "n16:32:64", "n16-n32:64"] do
    IO.println (named (importText (← b128At (nvptxLayout.replace "n16:32:64" n))))
#guard ["n16-n32:64", "n16:32-n64"].all fun n =>
  (MojoProof.Sem.Layout.parse (nvptxLayout.replace "n16:32:64" n)).toOption.map (·.natives) ==
    some [16, 32, 64]

-- `Target.nvptxLayout` is the parse of NVPTX's first layout, and `Target.layoutLine` its line
#guard (MojoProof.Sem.Layout.parse (Target.nvptx.layouts.headD "")).toOption ==
  some Target.nvptxLayout
#guard match parse (Target.nvptx.layoutLine ++ "define void @f() {\n  ret void\n}\n").toUTF8 with
  | .ok m => m.datalayout == Target.nvptx.layouts.head?
  | .error _ => false

-- `{i8, i64}`'s second field: at 8 at the table's layouts, at 16 at `i64:128` (refused above) and
-- at 4 at LangRef's defaults (refused below)
#guard ((nvptxLayout :: at128 :: "" :: Target.nvptx.layouts).map fun s =>
  (MojoProof.Sem.Layout.parse s).toOption.map (·.fieldOffset 0 [.int 8, .int 64] 1)) ==
  [some 8, some 16, some 4, some 8, some 8, some 8]

/-- The `cp.async` call of the corpus (`cpAsyncCg`) in a module of its own (`withCall`). -/
def cpAsync : String :=
  withCall "call void asm sideeffect \"cp.async.cg.shared.global [$0], [$1], $2;\", \
    \"r,l,n\"(i32 %0, ptr addrspace(1) %1, i32 16)"

/-- `cpAsync` with the line `target datalayout = "spec"` for its layout line. -/
def cpAsyncAt (spec : String) : String :=
  cpAsync.replace Target.nvptx.layoutLine s!"target datalayout = \"{spec}\"\n"

-- the `cp.async` form at layouts none of NVPTX's has, refused with the reason; at the 64-bit
-- default layout (its space 3 of 64 bits: the `i32` destination is read at its own width) and at
-- the short-pointer one (of 32 bits) accepted
#guard ["e-p1:128:128", "e-p1:32:32", "e-p:32:32", "e-p1:64:128", "e-p3:64:64", withSpec "A5",
    at128].all fun spec => layoutWhy spec != "" && importText (cpAsyncAt spec) == layoutWhy spec
#guard Target.nvptx.layouts.all fun spec => importText (cpAsyncAt spec) == "accepted"
#guard (MojoProof.Sem.Layout.parse (Target.nvptx.layouts.getD 0 "")).toOption.map (·.ptr 3) ==
  some (64, 64)

/-! The target: every module whose explicit triple's architecture no entry of `Target.all` has is
refused (`Module.tripleBad`; LangRef, "Target Triple"), with inline assembly, an intrinsic or
neither; one with no triple, as Triton writes, or with Mojo's `nvptx64-nvidia-cuda` passes. -/

/-- The module of no definition with the triple `t`. -/
def tripleMod (t : String) : Module := { (default : Module) with triple := some t }

#guard ["nvptx64-nvidia-cuda", "nvptx64-nvidia-nvcl", "nvptx64"].all fun t =>
  (tripleMod t).tripleBad.isNone
#guard ["x86_64-unknown-linux-gnu", "nvptx-nvidia-cuda", "nvptx64x-nvidia-cuda",
  "amdgcn-amd-amdhsa", ""].all fun t => (tripleMod t).tripleBad.isSome
#guard (default : Module).tripleBad.isNone

/-- Tests/triton/vadd_b128.ll with the line `target triple = "t"` after its data layout. -/
def b128Triple (t : String) : IO String :=
  tritonAt "vadd_b128.ll" 3 (· ++ s!"\ntarget triple = \"{t}\"")

/-- `text` with the line `target triple = "t"` first. -/
def withTriple (t text : String) : String := s!"target triple = \"{t}\"\n" ++ text

/-- A module whose one function reads `%tid.x` (`llvm.nvvm.read.ptx.sreg.tid.x`), with no inline
assembly, after NVPTX's first layout line. -/
def tidX : String :=
  Target.nvptx.layoutLine ++ "declare i32 @llvm.nvvm.read.ptx.sreg.tid.x()\n\n" ++
    "define void @f() {\n  %t = call i32 @llvm.nvvm.read.ptx.sreg.tid.x()\n  ret void\n}\n"

/--
info: unsupported: the target triple "x86_64-unknown-linux-gnu", whose architecture is none of
nvptx64, amdgpu9.42, the architectures of the backends this library reads (LangRef, "Target Triple": the triple
"is passed along to the backend so that it generates code for the proper architecture")
unsupported: the target triple "nvptx-nvidia-cuda", whose architecture is none of nvptx64,
amdgpu9.42, the architectures of the backends this library reads (LangRef, "Target Triple": the triple "is passed
along to the backend so that it generates code for the proper architecture")
accepted
accepted
-/
#guard_msgs (whitespace := lax) in
#eval show IO Unit from do
  for t in ["x86_64-unknown-linux-gnu", "nvptx-nvidia-cuda", "nvptx64-nvidia-cuda"] do
    IO.println (importText (← b128Triple t))
  IO.println (importText (← IO.FS.readFile "tests/triton/vadd_b128.ll"))

-- `cp.async`, the `%tid.x` read and a module of one `ret void`: refused under the two triples,
-- accepted under `nvptx64-nvidia-cuda` and with no triple (the `ret void` module, of no NVIDIA
-- operation, is refused by its triple too). Each after NVPTX's first layout line.
#guard [cpAsync, tidX, Target.nvptx.layoutLine ++ "define void @f() {\n  ret void\n}\n"].all
  fun text => importText text == "accepted" &&
    importText (withTriple "nvptx64-nvidia-cuda" text) == "accepted"
#guard [cpAsync, tidX, Target.nvptx.layoutLine ++ "define void @f() {\n  ret void\n}\n"].all
  fun text => ["x86_64-unknown-linux-gnu", "nvptx-nvidia-cuda"].all fun t =>
    importText (withTriple t text) == (tripleMod t).tripleBad.getD ""

/-! The data layout, at every module (`Target.layoutBad`, in `Module.check`): a kernel with no
inline assembly that loads a `ptr addrspace(1)`, under `nvptx64-nvidia-cuda`, is refused at a
layout that reads a pointer, type or `alloca` otherwise than each of NVPTX's: pointers of space 1
of 128 bits (a 16-byte pointer load, `Layout.storeSize`) or 32, of space 0 of 32 (`p:32:32` sets
every unlisted space), of space 3 of 128 bits, a space the kernel does not use (the layout is
checked whole), `p3:32:32` or `p3:64:64` alone and LangRef's defaults, written `""`, `e` or
`e-p:64:64` (each with `i64` aligned to 32 bits); accepted at each of the table's layouts and the
short-pointer one with `p42:64:64`. With no layout line it is read at LangRef's defaults
(`Module.layoutText`) and refused, the message saying the module has no layout line. -/

/-- A kernel with no inline assembly that loads a `ptr addrspace(1)` from its parameter, under
the triple `nvptx64-nvidia-cuda`, with the line `target datalayout = "d"` first when `dl` is
`some d`. -/
def ptrLoad (dl : Option String) : String :=
  (match dl with | some d => s!"target datalayout = \"{d}\"\n" | none => "") ++
    "target triple = \"nvptx64-nvidia-cuda\"\n\ndefine ptx_kernel void @k(ptr %slot) {\n  \
    %p = load ptr addrspace(1), ptr %slot, align 8\n  ret void\n}\n"

#guard ["e-p1:128:128", "e-p:32:32", "e-p1:32:32", "e-p3:128:128", "e-p3:32:32", "e-p3:64:64", "",
    "e", "e-p:64:64", "e-p5:64:64-p3:32:32", "e-p1:16:16", "e-p7:48:64", "e-p3:32:64",
    "e-p:64:128"].all fun d => layoutWhy d != "" && importText (ptrLoad (some d)) == layoutWhy d
#guard (some (withSpec "p42:64:64") :: Target.nvptx.layouts.map some).all fun dl =>
  importText (ptrLoad dl) == "accepted"

-- LangRef's defaults, refused: each table layout aligns `i64` to 64 bits, they to 32
/--
info: unsupported: the data layout is none of the NVPTX backend's, where LangRef ("Data Layout")
says the layout "is required to match what the ultimate code generator expects": it gives pointers
of address space 6 of 64 bits aligned to 64, where it has 32 bits aligned to 32 in "L0"; pointers
of address space 101 of 64 bits aligned to 64, where it has 32 bits aligned to 32 in "L1"; i64
aligned to 32 bits, where it has 64 bits in "L2"
-/
#guard_msgs (whitespace := lax) in
#eval IO.println (named (importText (ptrLoad (some "e"))))

-- the refused layout `e-p1:128:128` parses (the refusal is the module check's, not the parser's),
-- and gives a pointer of space 1 128 bits, a 16-byte load (`Layout.storeSize`)
#guard (MojoProof.Sem.Layout.parse "e-p1:128:128").toOption.map (·.storeSize (.ptr 1)) == some 16

/-- LangRef's default specifications, written out ("Data Layout": "LLVM starts with a default set
of specifications"), but `S0`, the unspecified stack alignment, which is written by omitting `S`
(a written `S0` is refused). -/
def defaults : String :=
  "e-p:64:64:64-i8:8:8-i16:16:16-i32:32:32-i64:32:64-f16:16:16-f32:32:32-f64:64:64-\
    f128:128:128-v64:64:64-v128:128:128-a:0:64"

#guard (do pure (Target.diff (← (MojoProof.Sem.Layout.parse defaults).toOption)
  (← (MojoProof.Sem.Layout.parse "").toOption))) == some none

-- With no layout line: read at LangRef's defaults (`Module.layoutText`, the empty text), which
-- align `i64` to 32 bits and put `{i8, i64}`'s second field at 4, and refused with the empty
-- text's reason and a note that the module has no layout line; the defaults written out (as
-- LangRef lists them, but `S0`) are refused with the same reason and no note. With a line, its
-- text.
#guard (parse (ptrLoad none).toUTF8).toOption.map (·.layoutText) == some ""
#guard (parse (ptrLoad (some "e-p3:32:32")).toUTF8).toOption.map (·.layoutText) ==
  some "e-p3:32:32"
#guard (MojoProof.Sem.Layout.parse "").toOption.map (fun l =>
  (l.intAlign 64, l.fieldOffset 0 [.int 8, .int 64] 1)) == some (32, 4)
/--
info: unsupported: the data layout is none of the NVPTX backend's, where LangRef ("Data Layout")
says the layout "is required to match what the ultimate code generator expects": it gives pointers
of address space 6 of 64 bits aligned to 64, where it has 32 bits aligned to 32 in "L0"; pointers of
address space 101 of 64 bits aligned to 64, where it has 32 bits aligned to 32 in "L1"; i64 aligned
to 32 bits, where it has 64 bits in "L2"; the module has no target datalayout line, and LangRef
("Data Layout") says "If you don't specify the string, the default specifications will be used"
-/
#guard_msgs (whitespace := lax) in
#eval IO.println (named (importText (ptrLoad none)))
#guard (importText (ptrLoad none)).startsWith (layoutWhy "" ++ "; the module has no")
#guard importText (ptrLoad (some defaults)) == layoutWhy "" && layoutWhy defaults == layoutWhy ""

-- A module of no triple is read as `Target.all`'s first, NVPTX; one of `nvptx64-…` as NVPTX; one
-- of another architecture as none.
#guard ((default : Module).target?.map (·.name), (tripleMod "nvptx64-nvidia-cuda").target?.map
  (·.name), (tripleMod "nvptx-nvidia-cuda").target?.map (·.name)) == (some "NVPTX", some "NVPTX",
  none)

-- every corpus and Triton NVPTX file's layout is the short-pointer one (the `_gfx942` files are
-- AMDGPU's: MojoProofTest/TritonAmd.lean)
#guard_msgs in
#eval show IO Unit from do
  for f in ← System.FilePath.readDir "tests/triton" do
    if f.fileName.endsWith ".ll" && !f.fileName.endsWith "_gfx942.ll" then
      let t ← IO.FS.readFile f.path
      unless (t.splitOn s!"target datalayout = \"{nvptxLayout}\"\n").length == 2 do
        throw (IO.userError s!"{f.fileName}: another layout")

/-! `cp.async.wait.all` (`Intrinsic.cpAsyncWait true`): read at its LLVM signature, `void ()`, and
refused at another; the sweep's two `mha` files of tests/sweep/483e1348/ that call it, which the
importer refused at its declaration (roadmap/kernels/sweep.tsv, reason `unsupported intrinsic
'@llvm.nvvm.cp.async.wait.all'`), have each of their `cp.async` declarations read, and whatever
the importer refuses in them now names no `cp.async` intrinsic or form. -/

#guard Intrinsic.ofDecl "llvm.nvvm.cp.async.wait.all" .void [] == some (.cpAsyncWait true)
#guard Intrinsic.ofDecl "llvm.nvvm.cp.async.wait.all" .void [.int 32] == none
#guard Intrinsic.ofDecl "llvm.nvvm.cp.async.wait.group" .void [.int 32] == some (.cpAsyncWait false)

/-- `withCall call` with the declaration line `decl` after it. -/
def waitAllMod (call decl : String) : String := withCall call ++ decl ++ "\n"

/--
info: accepted
unsupported intrinsic '@llvm.nvvm.cp.async.wait.all' (declared, not defined)
-/
#guard_msgs in
#eval show IO Unit from do
  IO.println (importText (waitAllMod "call void @llvm.nvvm.cp.async.wait.all()"
    "declare void @llvm.nvvm.cp.async.wait.all()"))
  IO.println (importText (waitAllMod "call void @llvm.nvvm.cp.async.wait.all(i32 0)"
    "declare void @llvm.nvvm.cp.async.wait.all(i32)"))

/--
info: commit.group read, wait.all read; refusal names cp.async: false
commit.group read, wait.all read; refusal names cp.async: false
-/
#guard_msgs in
#eval show IO Unit from do
  for f in ["repro_decode_hang_mha_decoding_depth128_bfloat16_bfloat16_16x128x32_False_nqh32_nk_\
      b313d167349a0d4a.nvptx.ll", "test_mha_fallback_pdl_wait_mha_decoding_depth128_float32_\
      float32_16x128x16_False_nqh8_nkvh8_a5578f354308bdc2.nvptx.ll"] do
    let b ← IO.FS.readBinFile ("tests/sweep/483e1348/" ++ f)
    let m ← IO.ofExcept (parse b)
    let ds := m.funcs.toList.filter fun g =>
      g.blocks.isEmpty && g.name.startsWith "llvm.nvvm.cp.async"
    let read := ds.map fun g =>
      let ok := (Intrinsic.ofDecl g.name g.ret (g.params.map (·.ty))).isSome
      s!"{g.name.replace "llvm.nvvm.cp.async." ""} {if ok then "read" else "refused"}"
    let named := match importBytes b with
      | .ok _ => false
      | .error e => (e.splitOn "cp.async").length > 1
    IO.println s!"{", ".intercalate read}; refusal names cp.async: {named}"

/-! The closure check reads the parsed module (`Module.addedCalleeBad`), and an inline-PTX
expansion reuses a declaration only when it has no attribute the added one lacks
(`Func.extraAttr`). -/

/-- A kernel that loads a float from `%0`, computes `call` of it into `%b` and stores `%b` back,
with the text `rest` after it. -/
def floatKernel (call rest : String) : String :=
  Target.nvptx.layoutLine ++ "define ptx_kernel void @k(ptr addrspace(1) %0) {\n\
    %a = load float, ptr addrspace(1) %0, align 4\n\
    %b = " ++ call ++ "\n\
    store float %b, ptr addrspace(1) %0, align 4\n\
    ret void\n}\n" ++ rest

/-- `floatKernel` calling `@llvm.nvvm.ex2.approx.ftz.f32` directly, then, when `asm` holds, a
function `@f` that computes the same instruction as inline PTX, then `decl`. -/
def ex2Direct (asm : Bool) (decl : String) : String :=
  floatKernel "call float @llvm.nvvm.ex2.approx.ftz.f32(float %a)" <|
    (if asm then "define float @f(float %x) {\n\
      %y = call float asm \"ex2.approx.ftz.f32 $0, $1;\", \"=f,f\"(float %x)\n\
      ret float %y\n}\n" else "") ++ decl

-- the review's module: the inline PTX of `@f` would add the declaration the direct call lacks
#guard importText (ex2Direct true "") ==
  "call to undeclared function '@llvm.nvvm.ex2.approx.ftz.f32' in '@k'"
-- without the inline PTX, the same reason (`Module.check`)
#guard importText (ex2Direct false "") ==
  "call to undeclared function '@llvm.nvvm.ex2.approx.ftz.f32' in '@k'"
-- with the declaration, both calls import
#guard importText (ex2Direct true "declare float @llvm.nvvm.ex2.approx.ftz.f32(float)\n") ==
  "accepted"

/-- `floatKernel` computing `sqrt.approx.ftz.f32` as inline PTX, then `decl`. -/
def sqrtAsm (decl : String) : String :=
  floatKernel "call float asm \"sqrt.approx.ftz.f32 $0, $1;\", \"=f,f\"(float %a)" decl

-- a declaration of the intrinsic with a `noundef` result is not reused, and the module is
-- refused naming the attribute; with none it is reused, and with no declaration one is added
#guard ((importText (sqrtAsm "declare noundef float @llvm.nvvm.sqrt.approx.ftz.f(float)\n")).splitOn
  "@llvm.nvvm.sqrt.approx.ftz.f has the attribute noundef, which the call written for the inline \
    PTX would read").length == 2
#guard importText (sqrtAsm "declare float @llvm.nvvm.sqrt.approx.ftz.f(float)\n") == "accepted"
#guard importText (sqrtAsm "") == "accepted"

/-- A kernel that reduces the word at `%0` over the warp by the inline PTX
`redux.sync.add.u32` and stores the sum back, then `decl`. -/
def reduxAsm (decl : String) : String :=
  Target.nvptx.layoutLine ++ "define ptx_kernel void @k(ptr addrspace(1) %0) {\n\
    %a = load i32, ptr addrspace(1) %0, align 4\n\
    %b = call i32 asm sideeffect \"redux.sync.add.u32 $0, $1, $2;\", \"=r,r,i\"(i32 %a, i32 -1)\n\
    store i32 %b, ptr addrspace(1) %0, align 4\n\
    ret void\n}\n" ++ decl

-- a reduction's declaration with a `noundef` parameter is refused, naming it; one whose group
-- holds `convergent` alone is reused
#guard ((importText (reduxAsm "declare i32 @llvm.nvvm.redux.sync.add(i32 noundef, i32) #0\n\
    attributes #0 = { convergent }\n")).splitOn
  "@llvm.nvvm.redux.sync.add has the attribute noundef").length == 2
#guard importText (reduxAsm "declare i32 @llvm.nvvm.redux.sync.add(i32, i32) #0\n\
    attributes #0 = { convergent }\n") == "accepted"

end MojoProofTest.Asm
