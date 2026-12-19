import MojoProof.Kernels.SpecPad
import MojoProof.Kernels.Vadd
import MojoProof.Kernels.Witness

/-!
# Tests of the pad spec (MojoProof/Kernels/SpecPad.lean)

At two memories (layout `Kernels.vadd.prog.layout`, all cells `bfloat16` words) of the `[2, 2]`
source `1, 2 | 3, 4` (block 2) padded by one row before (`low` `[1, 0]`), one column after
(`high` `[0, 1]`) and one column between columns (`interior` `[0, 1]`) into the `[3, 4]`
destination (block 1): `pPre` before the run (the destination all `+0.0`) and `pPost` after it
(the destination `0 0 0 0 | 1 0 2 0 | 3 0 4 0`):

* `padCells`: `Spec.padAt` holds from `pPre` to `pPost`, decided by the kernel;
* `padNoInterior`: the mutant without the interior column (`interior` `[0, 0]`, a `[3, 3]`
  destination) is refused;
* `padTorch`: so, by `Spec.holds_pad`, for every `[2, 2]` tensor block 2 holds in `pPre`, block 1
  of `pPost` holds TorchLean's `Tensor.pad` of it at `+0.0`; the premise on the destination is
  `Spec.holds_fill` of `pPre`'s zeros (`padZero`, `padFill`);
* `padInput`: block 2 of `pPre` holds some `[2, 2]` tensor (`Spec.holds_exists`), so `padTorch`'s
  premise is met.

Tests of the spec at hand memories of one shape, not of a kernel.
-/

namespace MojoProofTest.SpecPad

open MojoProof MojoProof.LLVM MojoProof.Sem MojoProof.Kernels TorchLean FloatLib
  FloatLib.Floats.Formats.BinaryInterchange

/-- The padding of the module docstring: one row before, one column after, one column between
columns. -/
def pLow : Fin (Shape.rank [2, 2]) → Nat := fun d => [1, 0].getD d.val 0

/-- One column: the padding after (`high`) and between columns (`interior`). -/
def pCol : Fin (Shape.rank [2, 2]) → Nat := fun d => [0, 1].getD d.val 0

/-- The padded shape is `[3, 4]`. -/
theorem padShape : Shape.pad [2, 2] pLow pCol pCol = [3, 4] := by
  decide +kernel

/-- Before the run: the destination all `+0.0`, the source `1, 2 | 3, 4`. -/
def pPre : Mem :=
  Witness.mem Kernels.vadd.prog.layout
    [(2, List.replicate 12 0), (2, [16256, 16384, 16448, 16512])]

/-- After the run: the destination `0 0 0 0 | 1 0 2 0 | 3 0 4 0`. -/
def pPost : Mem :=
  Witness.mem Kernels.vadd.prog.layout
    [(2, [0, 0, 0, 0, 16256, 0, 16384, 0, 16448, 0, 16512, 0]), (2, [16256, 16384, 16448, 16512])]

/-- The pad spec holds from `pPre` to `pPost`. -/
theorem padCells : Spec.padAt 2 1 2 12 [2, 2] pLow pCol pCol pPre.blocks pPost.blocks = true := by
  decide +kernel

/-- Without the interior column the spec is refused. -/
theorem padNoInterior : Spec.padAt 2 1 2 9 [2, 2] pLow pCol (fun _ => 0) pPre.blocks
    pPost.blocks = false := by
  decide +kernel

/-- Two zero bytes decode at `bfloat` to FloatLib's `+0.0` (bits 0). -/
theorem padZero : Kernels.vadd.prog.layout.decode (.fp .bfloat) (leBytes 2 0) =
    some (Val.ofFloat .bfloat (Model.ofNatBits 0)) := by
  decide +kernel

/-- The destination of `pPre` is all zero bytes. -/
theorem padFill : Spec.fill 1 2 12 (leBytes 2 0) pPre.blocks = true := by
  decide +kernel

/-- Every `[2, 2]` tensor block 2 holds before the run is padded into block 1 after it. -/
theorem padTorch (x : Tensor (Model FloatTy.bfloat.fmt) [2, 2])
    (hx : Spec.Holds Kernels.vadd.prog.layout (.fp .bfloat) (Val.ofFloat .bfloat) 2 2 4 x
      pPre.blocks) :
    Spec.Holds Kernels.vadd.prog.layout (.fp .bfloat) (Val.ofFloat .bfloat) 1 2 12
      (Tensor.pad x pLow pCol pCol (Model.ofNatBits 0)) pPost.blocks :=
  Spec.holds_pad padCells hx (Spec.holds_fill padFill padZero)

/-- Block 2 of `pPre` holds some `[2, 2]` tensor. -/
theorem padInput : ∃ x : Tensor (Model FloatTy.bfloat.fmt) [2, 2],
    Spec.Holds Kernels.vadd.prog.layout (.fp .bfloat) (Val.ofFloat .bfloat) 2 2 4 x pPre.blocks :=
  Spec.holds_exists (Layout.onto_float _ _) (by decide +kernel)

/-- info: 'MojoProofTest.SpecPad.padTorch' depends on axioms: [propext, Classical.choice,
Quot.sound] -/
#guard_msgs (whitespace := lax) in
#print axioms padTorch

end MojoProofTest.SpecPad
