import MojoProof.Kernels.SpecFold
import MojoProof.Kernels.SpecElem
import MojoProof.Kernels.Witness
import MojoProof.Kernels.Vadd

/-!
# Tests of the fixed-order reduction spec (MojoProof/Kernels/SpecFold.lean)

At one memory (layout `Kernels.vadd.prog.layout`; block 1 the `float32` words of `1.0`, `2.0`,
`3.0`, `4.0`, block 2 one cell of `10.0`):

* `sumCells`: `Spec.fold` at FloatLib's `+` of the words (`Spec.lift2`) from `0` holds there, the
  fold decided by the kernel;
* `sumTorch`: so, by `Spec.holds_fold` and `Tensor.sum_eq_foldl`, for every `[4]` tensor block 1
  holds, block 2's cell reads TorchLean's `Tensor.sum` of it;
* `sumShort`: the spec is refused when the destination holds `9.0`;
* `revCells`, `revTorch`: the reversed spec `Spec.foldRev` holds there too (the sum is exact), so
  block 2's cell reads TorchLean's `Tensor.sum (Tensor.flip x [0])` (`Spec.holds_foldRev`);
* `orderFold`, `orderRev`: at block 1 `2^24` and three `1.0`s and block 2 `2^24` the index-order
  spec holds (each `1.0` is lost to rounding) and the reversed one is refused (it sums to
  `2^24 + 4`), so the two specs tell the orders apart;
* `widenCells`, `widenTorch`, `widenShort`: the widening sum (cumsum_serial_total's `half`
  cells `fpext`ed and added in `float`, `Spec.liftAcc`): at block 1 the `half` words of `2^11` and
  three `1.0`s and block 2 the `float` word of `2^11 + 3` the spec holds, so block 2's cell reads
  TorchLean's `Tensor.foldl (fun s a => s + Model.cast half float a) 0 x` (`Spec.holds_fold`,
  the accumulator form TorchLean's own docs give for a widened sum); at block 2 `2^11` (the sum
  accumulated in `half`, where each `1.0` rounds away) it is refused.

Tests of the specs at three memories, not of a kernel.
-/

namespace MojoProofTest.SpecFold

open MojoProof MojoProof.LLVM MojoProof.Sem MojoProof.Kernels TorchLean
  FloatLib.Floats.Formats.BinaryInterchange

/-- Block 1 the `float32` words of `1.0`, `2.0`, `3.0`, `4.0`, block 2 the word of `10.0`. -/
def foldMem : Mem :=
  Witness.mem Kernels.vadd.prog.layout
    [(4, [1065353216, 1073741824, 1077936128, 1082130432]), (4, [1092616192])] [true, false]

/-- The fold of `+` from `0` over block 1's 4 cells is block 2's cell. -/
theorem sumCells : Spec.fold Kernels.vadd.prog.layout (.fp .float) (.fp .float) 1 2 4 4 4
    (Spec.lift2 (Val.float? .float) (Val.ofFloat .float) (· + ·)) (Val.ofFloat .float 0)
    foldMem.blocks foldMem.blocks = true := by
  decide +kernel

/-- Every `[4]` tensor block 1 holds has its TorchLean `Tensor.sum` in block 2's cell. -/
theorem sumTorch (x : Tensor (Model FloatTy.float.fmt) [4])
    (hx : Spec.Holds Kernels.vadd.prog.layout (.fp .float) (Val.ofFloat .float) 1 4
      (Shape.size [4]) x foldMem.blocks) :
    (Spec.cell foldMem.blocks 2 4 0).bind (Kernels.vadd.prog.layout.decode (.fp .float)) =
      some (Val.ofFloat .float (Tensor.sum x)) := by
  rw [Tensor.sum_eq_foldl]
  exact Spec.holds_fold (Spec.lift2_enc (Val.float?_ofFloat _)) sumCells hx

/-- The spec is refused when the destination holds `9.0` (`0x41100000`). -/
theorem sumShort : Spec.fold Kernels.vadd.prog.layout (.fp .float) (.fp .float) 1 2 4 4 4
    (Spec.lift2 (Val.float? .float) (Val.ofFloat .float) (· + ·)) (Val.ofFloat .float 0)
    foldMem.blocks (Witness.mem Kernels.vadd.prog.layout
      [(4, [1065353216, 1073741824, 1077936128, 1082130432]), (4, [1091567616])]
      [true, false]).blocks = false := by
  decide +kernel

/-- The reversed fold of `+` from `0` over block 1's 4 cells is block 2's cell (`1.0 + 2.0 + 3.0 +
4.0` is exact in either order). -/
theorem revCells : Spec.foldRev Kernels.vadd.prog.layout (.fp .float) (.fp .float) 1 2 4 4 4
    (Spec.lift2 (Val.float? .float) (Val.ofFloat .float) (· + ·)) (Val.ofFloat .float 0)
    foldMem.blocks foldMem.blocks = true := by
  decide +kernel

/-- Every `[4]` tensor block 1 holds has its reversal's TorchLean `Tensor.sum` in block 2's
cell. -/
theorem revTorch (x : Tensor (Model FloatTy.float.fmt) [4])
    (hx : Spec.Holds Kernels.vadd.prog.layout (.fp .float) (Val.ofFloat .float) 1 4
      (Shape.size [4]) x foldMem.blocks) :
    (Spec.cell foldMem.blocks 2 4 0).bind (Kernels.vadd.prog.layout.decode (.fp .float)) =
      some (Val.ofFloat .float (Tensor.sum (Tensor.flip x [⟨0, Nat.zero_lt_one⟩]))) := by
  rw [Tensor.sum_eq_foldl]
  exact Spec.holds_foldRev (Spec.lift2_enc (Val.float?_ofFloat _)) revCells hx

/-- Block 1 the `float32` words of `2^24` (`0x4b800000`) and three `1.0`s, block 2 `2^24`. -/
def orderMem : Mem :=
  Witness.mem Kernels.vadd.prog.layout
    [(4, [1266679808, 1065353216, 1065353216, 1065353216]), (4, [1266679808])] [true, false]

/-- In index order each `1.0` added to `2^24` rounds away: the sum is block 2's `2^24`. -/
theorem orderFold : Spec.fold Kernels.vadd.prog.layout (.fp .float) (.fp .float) 1 2 4 4 4
    (Spec.lift2 (Val.float? .float) (Val.ofFloat .float) (· + ·)) (Val.ofFloat .float 0)
    orderMem.blocks orderMem.blocks = true := by
  decide +kernel

/-- In reverse order the `1.0`s add to `3.0` first and `3.0 + 2^24` rounds to `2^24 + 4`: the
reversed spec is refused at block 2's `2^24`. -/
theorem orderRev : Spec.foldRev Kernels.vadd.prog.layout (.fp .float) (.fp .float) 1 2 4 4 4
    (Spec.lift2 (Val.float? .float) (Val.ofFloat .float) (· + ·)) (Val.ofFloat .float 0)
    orderMem.blocks orderMem.blocks = false := by
  decide +kernel

/-- Block 1 the `half` words of `2^11` (`0x6800`) and three `1.0`s (`0x3c00`), block 2 the `float`
word of `2^11 + 3` (`0x45003000`). -/
def widenMem : Mem :=
  Witness.mem Kernels.vadd.prog.layout
    [(2, [26624, 15360, 15360, 15360]), (4, [1157640192])] [true, false]

/-- Each `half` cell widened to `float` and added there in index order: the sum is exact,
block 2's `2^11 + 3`. -/
theorem widenCells : Spec.fold Kernels.vadd.prog.layout (.fp .half) (.fp .float) 1 2 2 4 4
    (Spec.liftAcc (Val.float? .float) (Val.float? .half) (Val.ofFloat .float)
      fun s a => s + Model.cast FloatTy.half.fmt FloatTy.float.fmt a)
    (Val.ofFloat .float 0) widenMem.blocks widenMem.blocks = true := by
  decide +kernel

/-- Every `[4]` `half` tensor block 1 holds has in block 2's cell TorchLean's fold of its entries
widened to `float` and added there. -/
theorem widenTorch (x : Tensor (Model FloatTy.half.fmt) [4])
    (hx : Spec.Holds Kernels.vadd.prog.layout (.fp .half) (Val.ofFloat .half) 1 2
      (Shape.size [4]) x widenMem.blocks) :
    (Spec.cell widenMem.blocks 2 4 0).bind (Kernels.vadd.prog.layout.decode (.fp .float)) =
      some (Val.ofFloat .float (Tensor.foldl
        (fun s a => s + Model.cast FloatTy.half.fmt FloatTy.float.fmt a) 0 x)) :=
  Spec.holds_fold (Spec.liftAcc_enc (Val.float?_ofFloat _) (Val.float?_ofFloat _)) widenCells hx

/-- The widening spec refuses block 2 at `2^11` (`0x45000000`), the sum accumulated in `half`. -/
theorem widenShort : Spec.fold Kernels.vadd.prog.layout (.fp .half) (.fp .float) 1 2 2 4 4
    (Spec.liftAcc (Val.float? .float) (Val.float? .half) (Val.ofFloat .float)
      fun s a => s + Model.cast FloatTy.half.fmt FloatTy.float.fmt a)
    (Val.ofFloat .float 0) widenMem.blocks (Witness.mem Kernels.vadd.prog.layout
      [(2, [26624, 15360, 15360, 15360]), (4, [1157627904])] [true, false]).blocks = false := by
  decide +kernel

/-- info: 'MojoProofTest.SpecFold.sumTorch' depends on axioms: [propext, Classical.choice,
Quot.sound] -/
#guard_msgs (whitespace := lax) in
#print axioms sumTorch

end MojoProofTest.SpecFold
