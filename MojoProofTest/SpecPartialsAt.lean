import MojoProof.Kernels.SpecPartialsAt
import MojoProof.Kernels.SpecElem
import MojoProof.Kernels.Witness
import MojoProof.Kernels.Vadd
import MojoProofTest.SpecGemm

/-!
# Tests of the strided partial-sum spec (MojoProof/Kernels/SpecPartialsAt.lean)

At one memory (layout `Kernels.vadd.prog.layout`; block 1 the `[2, 3]` `float32` source of two
partials, rows `1, 2, 3` and `4, 5, 6`; block 2 two `bfloat16` cells `5, 7`, the first two column
sums narrowed):

* `pAtCells`: `Spec.partialsAt` at row stride `3`, count `2`, FloatLib's `+` of the words
  (`Spec.lift2`) from `0` and the narrowing to `bfloat16` (`Spec.lift` of `Model.cast`) holds
  there, the folds decided by the kernel;
* `pAtTorch`: so, by `Spec.holds_partialsMap`, for every `[2, 3]` tensor block 1 holds, block 2
  holds the first two entries of TorchLean's sum over the outer axis, narrowed;
* `pAtStride`: the mutant at row stride `2` (the sums `4, 6` of cells `0, 2` and `1, 3`) is refused
  at the same memory.

Tests of the spec at a hand memory of one shape, not of a kernel.
-/

namespace MojoProofTest.SpecPartialsAt

open MojoProof MojoProof.LLVM MojoProof.Sem MojoProof.Kernels TorchLean FloatLib
  FloatLib.Floats.Formats.BinaryInterchange
open MojoProofTest.SpecGemm (gFin)

/-- Block 1 the `float32` rows `1, 2, 3` and `4, 5, 6`, block 2 the `bfloat16` cells `5, 7`. -/
def pAtMem : Mem :=
  Witness.mem Kernels.vadd.prog.layout
    [(4, [1065353216, 1073741824, 1077936128, 1082130432, 1084227584, 1086324736]),
      (2, [16544, 16608])]
    [true, false]

/-- The strided spec at stride `3`, count `2` holds at `pAtMem`. -/
theorem pAtCells : Spec.partialsAt Kernels.vadd.prog.layout (.fp .float) (.fp .bfloat) 1 2 4 2 2 3
    2 (Spec.lift2 (Val.float? .float) (Val.ofFloat .float) (· + ·)) gFin (Val.ofFloat .float 0)
    pAtMem.blocks pAtMem.blocks = true := by
  decide +kernel

/-- Every `[2, 3]` tensor block 1 holds has the first two entries of its narrowed sum over the
outer axis in block 2. -/
theorem pAtTorch (x : Tensor (Model FloatTy.float.fmt) [2, 3])
    (hx : Spec.Holds Kernels.vadd.prog.layout (.fp .float) (Val.ofFloat .float) 1 4
      (Shape.size [2, 3]) x pAtMem.blocks) :
    Spec.Holds Kernels.vadd.prog.layout (.fp .bfloat) (Val.ofFloat .bfloat) 2 2 2
      (Tensor.map (Model.cast FloatTy.float.fmt FloatTy.bfloat.fmt)
        (Tensor.reduceOuterAxis (fun y => Tensor.sum y) x)) pAtMem.blocks :=
  Spec.holds_partialsMap (Spec.lift2_enc (Val.float?_ofFloat _))
    (Spec.lift_enc (Val.float?_ofFloat _)) pAtCells hx

/-- At row stride `2` the spec is refused. -/
theorem pAtStride : Spec.partialsAt Kernels.vadd.prog.layout (.fp .float) (.fp .bfloat) 1 2 4 2 2
    2 2 (Spec.lift2 (Val.float? .float) (Val.ofFloat .float) (· + ·)) gFin
    (Val.ofFloat .float 0) pAtMem.blocks pAtMem.blocks = false := by
  decide +kernel

/-- info: 'MojoProofTest.SpecPartialsAt.pAtTorch' depends on axioms: [propext, Classical.choice,
Quot.sound] -/
#guard_msgs (whitespace := lax) in
#print axioms pAtTorch

end MojoProofTest.SpecPartialsAt
