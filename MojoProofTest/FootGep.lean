import MojoProof.Kernels.CumsumFoot
import MojoProofTest.FootGuard
import MojoProofTest.FootHalf

/-!
# Addresses computed before the bound check (`Kernel.gepOk`)

cumsum's mask-clearing kernel (MojoProof/Kernels/CumsumFoot.lean; `cumText`, its IR text) computes
its store's address `%13 = getelementptr inbounds i64, ptr %4, i64 %12` in the entry block, before
the check `%12 < count` that guards the store, so the address is computed by every thread, and
used only by the block the check takes. The block checker records the obligation that the
`getelementptr` evaluates in the entry block, where no effect has it as its pointer, so
`Kernel.total` refuses it; `Kernel.gepOk` accepts a one-index `getelementptr` in space 0 or 1 on
a footprint buffer's base at a defined word, in any block. The paths are `textPaths`'
(MojoProofTest/FootGuard.lean), from the importer and the block checker, as `mojo_kernel`
derives them.

* The control: the text's paths are the family's (`Kernels.cumsumClear_safe.paths`), and
  `Kernel.footOf` accepts them, with the family's footprint.
* `cumsum_old`: the obligations' check at no buffer parameter, which is the check before
  `Kernel.gepOk` (it then refuses every operand), refuses the family's paths, and at the
  footprint's buffers accepts them: the kernel's one refusal before was this `getelementptr`.

Edits of the text, each a statement added after the bound check (`withLine`), an unused address,
each refused with an accepted neighbour:
* at the count (`%14`, the sign extension of the scalar) or at `%12 + 1` (`add`, no flag):
  accepted, with the same footprint; at `%12 + 1` with `nsw` (`%v`, which may be poison when the
  addition wraps): refused, its index being no defined word (`Kernel.wordW` reads no flag).
* on the `byval` parameter's pointer `%0` itself, not the buffer's base read from it (`ptr %0`):
  refused (`Kernel.bufParam`), its neighbour on `%4` accepted.
* without the store (`noStore`), so that the address is never used: refused, the footprint
  having no buffer whose base it is (no access reads parameter 0); the check at parameter 0's
  buffer accepts it, so the refusal is the missing buffer: no field of `Kernel.Foot.Pre` places
  parameter 0's pointer in a block.

And one edit of the program, not the text (`fnAt a`: the `getelementptr`'s base typed as a
pointer of space `a`): at space 3 (the shared space) the obligations' check refuses it
(`Kernel.gepSpace`), at space 1 accepts it (`gep_buffer_ok`, which gives the value, is at the
generic space and the buffer's); `Kernel.footOf` refuses both, space 1 at the store's access
(`Kernel.pathAccs`), and accepts space 0, the kernel's own.

And a kernel written by hand, not compiled, of tests/foot/half_copy.nvptx.ll's shape
(MojoProofTest/FootHalf.lean): `cc` (tests/foot/cast_copy.nvptx.ll), thread `i` with `i < %2`
copying the source's cell `i` read through `%8`, the `addrspacecast` of the source's base to the
global space (space 1), in the entry block.
* `Kernel.footOf` accepts it (`mojo_foot`): `Kernel.bufParam` reads `%8` as the source's parameter
  (`Kernel.bufParam_cast`), at the load's access and at the cast's obligation in the entry block,
  which `Kernel.gepOk` accepts as a buffer's base (the check at no buffer parameter refuses it).
* The neighbour: the cast to the shared space (space 3), refused at the load's access
  (`Kernel.pathAccs`).
* The mutant: the cast of the `byval` parameter's pointer `%0`, not the base read from it, so the
  load reads the copy's bytes: refused at the load's access and at the cast's obligation
  (`Kernel.bufParam` reads no `byval` pointer).

The module imports MojoProofTest/FootHalf.lean and sets `mojo_kernel.share` at `ccFam`, so that
`cc`'s return block and its summary, equal to half_copy's and vector_addition's, are those
modules' definitions, not the same values defined again.
-/

namespace MojoProofTest.FootGep

open MojoProof MojoProof.LLVM MojoProof.Sem MojoProof.Sym MojoProof.Kernels MojoProofTest.FootGuard

/-- cumsum's mask-clearing kernel's IR, the file `Kernels.cumsumClear` is imported from. -/
def cumText : String :=
  include_str "../tests/sweep/483e1348/test_cumsum_gpu_cumsum_row_chain_clear_f8baf2a1.nvptx.ll"

/-- The entry block's bound check, after which `withLine` adds a statement. -/
def cmpLine : String := "%15 = icmp slt i64 %12, %14"

#guard (cumText.splitOn cmpLine).length == 2

/-- `cumText` with the statements `s` after the bound check. -/
def withLine (s : String) : String := cumText.replace cmpLine (cmpLine ++ "\n  " ++ s)

/-- `cumText` without its store. -/
def noStore : String := cumText.replace "  store i64 0, ptr %13, align 8\n" ""

#guard (cumText.splitOn "  store i64 0, ptr %13, align 8\n").length == 2

/-- Whether `Kernel.footOf` accepts a text's paths with the family's footprint's buffers and
scalars (`some true`), gives another footprint (`some false`) or none (`none`); `none` also if
`textPaths` gives no paths. -/
def footText (t : String) : Option Bool := do
  let (P, fn, ps) ← textPaths t
  let F ← Kernel.footOf P fn ps
  some (F.bufs == Kernels.cumsumClear_safe.foot.bufs &&
    F.scalars == Kernels.cumsumClear_safe.foot.scalars)

/-- Whether a text imports with paths that the check of each path's obligations accepts at the
footprint's scalar (parameter 1) and the buffers' parameters `bs`. -/
def oblsText (t : String) (bs : List Nat) : Bool :=
  match textPaths t with
  | some (P, fn, ps) => ps.all fun p => Kernel.pathObls P fn (p.length + 1) [1] bs [] p
  | none => false

-- The control: the text's paths are the family's, and `footOf` gives the family's footprint.
#guard match textPaths cumText with
  | some (_, _, ps) => ps == Kernels.cumsumClear_safe.paths
  | none => false
#guard footText cumText == some true

/-- **The check before `Kernel.gepOk` refuses the kernel**: the obligations' check at no buffer
parameter (where `Kernel.gepOk` refuses every operand, so `Kernel.oblOk` is its form before)
refuses a path of the family's paths, and at the footprint's buffers' parameters accepts every
path. By evaluation. -/
theorem cumsum_old :
    Kernels.cumsumClear_safe.paths.all (fun p => Kernel.pathObls Kernels.cumsumClear.prog
      Kernels.cumsumClear.fn_0 (p.length + 1) [1] [] [] p) = false ∧
    Kernels.cumsumClear_safe.paths.all (fun p => Kernel.pathObls Kernels.cumsumClear.prog
      Kernels.cumsumClear.fn_0 (p.length + 1) (Kernels.cumsumClear_safe.foot.scalars.map (·.param))
      (Kernels.cumsumClear_safe.foot.bufs.map (·.param)) [] p) = true := by
  decide +kernel

-- An unused address at a word, accepted; at an index that may be poison, refused.
#guard footText (withLine "%g = getelementptr inbounds i64, ptr %4, i64 %14") == some true
#guard footText (withLine "%v = add i64 %12, 1\n  %g = getelementptr inbounds i64, ptr %4, i64 %v")
  == some true
#guard footText (withLine
  "%v = add nsw i64 %12, 1\n  %g = getelementptr inbounds i64, ptr %4, i64 %v") == none

-- On the buffer's base, accepted; on the `byval` parameter's pointer, refused.
#guard footText (withLine "%g = getelementptr inbounds i8, ptr %4, i64 %12") == some true
#guard footText (withLine "%g = getelementptr inbounds i8, ptr %0, i64 %12") == none

-- Never used, with no buffer of its base: refused; at parameter 0's buffer the check accepts.
#guard footText noStore == none
#guard oblsText noStore [0] && !oblsText noStore []

/-- The kernel with its `getelementptr` (statement 10 of the entry block, label 2) on a base typed
as a pointer of space `a`; every other statement as it is. -/
def fnAt (a : Nat) : Func :=
  { Kernels.cumsumClear.fn_0 with
    blocks := Kernels.cumsumClear.fn_0.blocks.modify 0 fun b =>
      { b with stmts := b.stmts.modify 10 fun s => match s.inst with
        | .gep fl src (.mk (.ptr _) v) ix => { s with inst := .gep fl src (.mk (.ptr a) v) ix }
        | _ => s } }

/-- **A base of the shared space is refused, of the global space accepted**: at the family's
paths, the obligations' check at the scalar's and the buffer's parameters refuses `fnAt 3`
(`Kernel.gepSpace`) and accepts `fnAt 1`; `Kernel.footOf` refuses `fnAt 3` and accepts `fnAt 0`
(the kernel's own type), with the family's footprint's buffers. By evaluation. -/
theorem gep_space :
    Kernel.gepSpace (fnAt 3) 2 10 = false ∧ Kernel.gepSpace (fnAt 1) 2 10 = true ∧
    Kernels.cumsumClear_safe.paths.all (fun p => Kernel.pathObls Kernels.cumsumClear.prog
      (fnAt 3) (p.length + 1) [1] [0] [] p) = false ∧
    Kernels.cumsumClear_safe.paths.all (fun p => Kernel.pathObls Kernels.cumsumClear.prog
      (fnAt 1) (p.length + 1) [1] [0] [] p) = true ∧
    (Kernel.footOf Kernels.cumsumClear.prog (fnAt 3) Kernels.cumsumClear_safe.paths).isNone ∧
    (Kernel.footOf Kernels.cumsumClear.prog (fnAt 0) Kernels.cumsumClear_safe.paths).map
      (·.bufs) = some Kernels.cumsumClear_safe.foot.bufs := by
  decide +kernel

-- `footOf` refuses `fnAt 1` at its accesses: the store's address is typed in space 1, the
-- buffer's field in the generic space.
#guard (Kernels.cumsumClear_safe.paths.mapM fun p =>
  Kernel.pathAccs Kernels.cumsumClear.prog (fnAt 1) (p.length + 1) [] [] [] p).isNone
#guard (Kernels.cumsumClear_safe.paths.mapM fun p =>
  Kernel.pathAccs Kernels.cumsumClear.prog (fnAt 0) (p.length + 1) [] [] [] p).isSome

set_option mojo_import.root "tests/foot" in
mojo_import "cast_copy.nvptx.ll" as cc

set_option mojo_kernel.share true in
mojo_foot ccFam := cc.prog cc.fn_0

-- `Kernel.footOf` accepts `cc` (`mojo_foot`): the source read through the cast `%8`, the
-- destination written through its base.
#guard ccFam.foot.bufs.map (fun e => (e.param, e.extent, e.reads, e.writes)) ==
  [(0, .mul (.word 2) (.const 4), true, false), (1, .mul (.word 2) (.const 4), false, true)]
#guard ccFam.foot.scalars == [{ param := 2, width := 32, bound := 2 ^ 31 }]

/-- The text `cc` is imported from. -/
def ccText : String := include_str "../tests/foot/cast_copy.nvptx.ll"

/-- The cast of the source's base. -/
def ccCast : String := "%8 = addrspacecast ptr %5 to ptr addrspace(1)"

#guard (ccText.splitOn ccCast).length == 2

/-- Whether a text imports with paths whose accesses `Kernel.pathAccs` reads, whose obligations
the check accepts at the scalar's parameter 2 and the buffers' parameters `bs`, and whose
footprint `Kernel.footOf` gives with `ccFam.foot`'s buffers and scalars. -/
def ccText? (t : String) (bs : List Nat) : Option (Bool × Bool × Bool) := do
  let (P, fn, ps) ← textPaths t
  some ((ps.mapM fun p => Kernel.pathAccs P fn (p.length + 1) [] [] [] p).isSome,
    ps.all (fun p => Kernel.pathObls P fn (p.length + 1) [2] bs [] p),
    (Kernel.footOf P fn ps).map (fun F : Kernel.Foot => (F.bufs, F.scalars)) ==
      some (ccFam.foot.bufs, ccFam.foot.scalars))

-- The control: the text's paths are `ccFam.paths`, accepted; the cast's obligation is accepted at
-- the buffers' parameters and refused at none.
#guard (textPaths ccText).map (·.2.2) == some ccFam.paths
#guard ccText? ccText [0, 1] == some (true, true, true)
#guard ccText? ccText [] == some (true, false, true)

-- The neighbour, a cast to the shared space: refused at the load's access and at the cast's
-- obligation (`Kernel.spaceCast`: a buffer's block, of the global space, has no pointer in the
-- shared space, `Mem.castSpace`).
#guard ccText? ((ccText.replace ccCast "%8 = addrspacecast ptr %5 to ptr addrspace(3)").replace
  "ptr addrspace(1)" "ptr addrspace(3)") [0, 1] == some (false, false, false)

-- The mutant, a cast of the `byval` parameter's pointer: refused at the load's access and at the
-- cast's obligation.
#guard ccText? (ccText.replace ccCast "%8 = addrspacecast ptr %0 to ptr addrspace(1)") [0, 1] ==
  some (false, false, false)

end MojoProofTest.FootGep
