import MojoProof.Kernels.SpecScan
import MojoProof.Kernels.SpecElem
import MojoProof.Kernels.Witness
import MojoProof.Kernels.Vadd

/-!
# Tests of the serial scan spec (MojoProof/Kernels/SpecScan.lean)

At one memory (layout `Kernels.vadd.prog.layout`; block 1 the `float32` source `1, 2, 3, 4`;
block 2 the cells `1, 3, 6, 10`, its prefix sums; block 3 `10, 9, 7, 4`, its suffix sums; block 4
`0, 1, 3, 6`, its exclusive prefix sums; block 5 `9, 7, 4, 0`, its exclusive suffix sums):

* `scanCells`: `Spec.scanAt` inclusive in index order at FloatLib's `+` of the words
  (`Spec.lift2`) from `0` holds there, the folds decided by the kernel;
* `scanTorch`: so, by `Spec.holds_cumsum`, for every `[4]` tensor block 1 holds, block 2 holds
  TorchLean's `Tensor.cumsum` of it;
* `scanRev`: the reversed scan (`pos k = 3 - k`, prefix sums from the last cell) refuses that
  memory, and `scanExcl`: the exclusive scan (`off = 0`) refuses it too;
* `revTorch`: the reversed scan holds at block 3, so by `Spec.holds_cumsumMapRev` (`u = h = id`)
  block 3 holds TorchLean's `Tensor.flip` of the `Tensor.cumsum` of the reversal;
* `exclTorch`: the exclusive scan holds at block 4, so by `Spec.holds_cumsumMapExcl` its cell
  `i + 1` reads entry `i` of the `Tensor.cumsum`;
* `exclRevTorch`: the exclusive reversed scan holds at block 5, so by
  `Spec.holds_cumsumMapExclRev` its cell `i` reads entry `i + 1` of the reversed cumulative sum.

Tests of the spec at hand memories of one shape, not of a kernel.
-/

namespace MojoProofTest.SpecScan

open MojoProof MojoProof.LLVM MojoProof.Sem MojoProof.Kernels TorchLean
  FloatLib.Floats.Formats.BinaryInterchange

/-- Block 1 the cells `1, 2, 3, 4`, block 2 their prefix sums `1, 3, 6, 10`, block 3 their
suffix sums `10, 9, 7, 4`, block 4 their exclusive prefix sums `0, 1, 3, 6`, block 5 their
exclusive suffix sums `9, 7, 4, 0`, all `float32` words. -/
def scanMem : Mem :=
  Witness.mem Kernels.vadd.prog.layout
    [(4, [1065353216, 1073741824, 1077936128, 1082130432]),
     (4, [1065353216, 1077936128, 1086324736, 1092616192]),
     (4, [1092616192, 1091567616, 1088421888, 1082130432]),
     (4, [0, 1065353216, 1077936128, 1086324736]),
     (4, [1091567616, 1088421888, 1082130432, 0])]
    [true, false, false, false, false]

/-- The inclusive scan in index order at FloatLib's `+` from `0` holds at `scanMem`. -/
theorem scanCells : Spec.scanAt Kernels.vadd.prog.layout (.fp .float) (.fp .float) 1 2 4 4 id 4 1
    (Spec.lift2 (Val.float? .float) (Val.ofFloat .float) (· + ·)) some (Val.ofFloat .float 0)
    scanMem.blocks scanMem.blocks = true := by
  decide +kernel

/-- Every `[4]` tensor block 1 holds has TorchLean's cumulative sum in block 2. -/
theorem scanTorch (x : Tensor (Model FloatTy.float.fmt) [4])
    (hx : Spec.Holds Kernels.vadd.prog.layout (.fp .float) (Val.ofFloat .float) 1 4
      (Shape.size [4]) x scanMem.blocks) :
    Spec.Holds Kernels.vadd.prog.layout (.fp .float) (Val.ofFloat .float) 2 4 4
      (Tensor.cumsum x ⟨0, Nat.zero_lt_one⟩) scanMem.blocks :=
  Spec.holds_cumsum (Spec.lift2_enc (Val.float?_ofFloat _)) scanCells hx

/-- The reversed scan refuses `scanMem` (it needs `10, 9, 7, 4`). -/
theorem scanRev : Spec.scanAt Kernels.vadd.prog.layout (.fp .float) (.fp .float) 1 2 4 4
    (fun k => 4 - 1 - k) 4 1
    (Spec.lift2 (Val.float? .float) (Val.ofFloat .float) (· + ·)) some (Val.ofFloat .float 0)
    scanMem.blocks scanMem.blocks = false := by
  decide +kernel

/-- The exclusive scan refuses `scanMem` (it needs `0, 1, 3, 6`). -/
theorem scanExcl : Spec.scanAt Kernels.vadd.prog.layout (.fp .float) (.fp .float) 1 2 4 4 id 4 0
    (Spec.lift2 (Val.float? .float) (Val.ofFloat .float) (· + ·)) some (Val.ofFloat .float 0)
    scanMem.blocks scanMem.blocks = false := by
  decide +kernel

/-- Every `[4]` tensor block 1 holds has TorchLean's reversed cumulative sum in block 3: the
reversed scan of FloatLib's `+` from `0`, decided at `scanMem`. -/
theorem revTorch (x : Tensor (Model FloatTy.float.fmt) [4])
    (hx : Spec.Holds Kernels.vadd.prog.layout (.fp .float) (Val.ofFloat .float) 1 4
      (Shape.size [4]) x scanMem.blocks) :
    Spec.Holds Kernels.vadd.prog.layout (.fp .float) (Val.ofFloat .float) 3 4 4
      (Tensor.flip (Tensor.map id (Tensor.cumsum (Tensor.map id (Tensor.flip x
        [⟨0, Nat.zero_lt_one⟩])) ⟨0, Nat.zero_lt_one⟩)) [⟨0, Nat.zero_lt_one⟩]) scanMem.blocks :=
  Spec.holds_cumsumMapRev (u := id) (h := id) (Spec.lift2_enc (Val.float?_ofFloat _))
    (fun _ => rfl) (by decide +kernel) hx

/-- Every `[4]` tensor block 1 holds has its exclusive cumulative sum in block 4: cell 0 reads
`0`, cell `i + 1` entry `i` of TorchLean's `Tensor.cumsum`. -/
theorem exclTorch (x : Tensor (Model FloatTy.float.fmt) [4])
    (hx : Spec.Holds Kernels.vadd.prog.layout (.fp .float) (Val.ofFloat .float) 1 4
      (Shape.size [4]) x scanMem.blocks) (i : Fin 4) (hi : (i : Nat) + 1 < 4) :
    (Spec.cell scanMem.blocks 4 4 (i + 1)).bind
        (Kernels.vadd.prog.layout.decode (.fp .float)) =
      some (Val.ofFloat .float (Tensor.map id (Tensor.cumsum (Tensor.map id x)
        ⟨0, Nat.zero_lt_one⟩) (i, PUnit.unit))) :=
  (Spec.holds_cumsumMapExcl (u := id) (h := id) (Spec.lift2_enc (Val.float?_ofFloat _))
    (fun _ => rfl) (by decide +kernel) hx).2 i hi

/-- Every `[4]` tensor block 1 holds has its exclusive reversed cumulative sum in block 5: cell
`3` reads `0`, cell `i` entry `i + 1` of `Tensor.flip` of the `Tensor.cumsum` of the reversal. -/
theorem exclRevTorch (x : Tensor (Model FloatTy.float.fmt) [4])
    (hx : Spec.Holds Kernels.vadd.prog.layout (.fp .float) (Val.ofFloat .float) 1 4
      (Shape.size [4]) x scanMem.blocks) (i : Nat) (hi : i + 1 < 4) :
    (Spec.cell scanMem.blocks 5 4 i).bind (Kernels.vadd.prog.layout.decode (.fp .float)) =
      some (Val.ofFloat .float (Tensor.flip (Tensor.map id (Tensor.cumsum (Tensor.map id
        (Tensor.flip x [⟨0, Nat.zero_lt_one⟩])) ⟨0, Nat.zero_lt_one⟩)) [⟨0, Nat.zero_lt_one⟩]
          (⟨i + 1, hi⟩, PUnit.unit))) :=
  (Spec.holds_cumsumMapExclRev (u := id) (h := id) (Spec.lift2_enc (Val.float?_ofFloat _))
    (fun _ => rfl) (by decide +kernel) hx).2 i hi

/-- info: 'MojoProofTest.SpecScan.scanTorch' depends on axioms: [propext, Classical.choice,
Quot.sound] -/
#guard_msgs (whitespace := lax) in
#print axioms scanTorch

end MojoProofTest.SpecScan
