import MojoProof.Kernels.SpecPartials
import MojoProof.Kernels.SpecElem
import MojoProof.Kernels.Witness
import MojoProof.Kernels.Vadd

/-!
# Tests of the partial-sum reduction spec (MojoProof/Kernels/SpecPartials.lean)

At one memory (layout `Kernels.vadd.prog.layout`; block 1 the `[2, 2]` `float32` source of two
partials, rows `1, 2` and `3, 4`; block 2 the two cells `4, 6`, its column sums):

* `partCells`: `Spec.partials` at FloatLib's `+` of the words (`Spec.lift2`) from `0` holds there,
  the folds decided by the kernel;
* `partTorch`: so, by `Spec.holds_partialsSum`, for every `[2, 2]` tensor block 1 holds, block 2
  holds TorchLean's sum over the outer axis, `Tensor.reduceOuterAxis Tensor.sum`;
* `partRows`: the mutant that sums each partial's own row instead (`3, 7` in block 2) is refused.

Tests of the spec at hand memories of one shape, not of a kernel.
-/

namespace MojoProofTest.SpecPartials

open MojoProof MojoProof.LLVM MojoProof.Sem MojoProof.Kernels TorchLean
  FloatLib.Floats.Formats.BinaryInterchange

/-- Block 1 the rows `1, 2` and `3, 4`, block 2 the column sums `4, 6`, all `float32` words. -/
def partMem : Mem :=
  Witness.mem Kernels.vadd.prog.layout
    [(4, [1065353216, 1073741824, 1077936128, 1082130432]), (4, [1082130432, 1086324736])]
    [true, false]

/-- The partial-sum spec at FloatLib's `+` from `0` holds at `partMem`. -/
theorem partCells : Spec.partials Kernels.vadd.prog.layout (.fp .float) (.fp .float) 1 2 4 4 2 2
    (Spec.lift2 (Val.float? .float) (Val.ofFloat .float) (· + ·)) (Val.ofFloat .float 0)
    partMem.blocks partMem.blocks = true := by
  decide +kernel

/-- Every `[2, 2]` tensor block 1 holds has TorchLean's sum over its outer axis in block 2. -/
theorem partTorch (x : Tensor (Model FloatTy.float.fmt) [2, 2])
    (hx : Spec.Holds Kernels.vadd.prog.layout (.fp .float) (Val.ofFloat .float) 1 4
      (Shape.size [2, 2]) x partMem.blocks) :
    Spec.Holds Kernels.vadd.prog.layout (.fp .float) (Val.ofFloat .float) 2 4 2
      (Tensor.reduceOuterAxis (fun y => Tensor.sum y) x) partMem.blocks :=
  Spec.holds_partialsSum (Spec.lift2_enc (Val.float?_ofFloat _)) partCells hx

/-- The mutant summing rows, not columns: block 2 holds `3, 7` (`0x40400000`, `0x40e00000`); the
spec refuses it. -/
theorem partRows : Spec.partials Kernels.vadd.prog.layout (.fp .float) (.fp .float) 1 2 4 4 2 2
    (Spec.lift2 (Val.float? .float) (Val.ofFloat .float) (· + ·)) (Val.ofFloat .float 0)
    partMem.blocks (Witness.mem Kernels.vadd.prog.layout
      [(4, [1065353216, 1073741824, 1077936128, 1082130432]), (4, [1077936128, 1088421888])]
      [true, false]).blocks = false := by
  decide +kernel

/-- info: 'MojoProofTest.SpecPartials.partTorch' depends on axioms: [propext, Classical.choice,
Quot.sound] -/
#guard_msgs (whitespace := lax) in
#print axioms partTorch

end MojoProofTest.SpecPartials
