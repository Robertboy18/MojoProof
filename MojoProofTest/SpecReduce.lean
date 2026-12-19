import MojoProof.Kernels.SpecReduce
import MojoProofTest.FloatTree

/-!
# Instances of the row reductions against TorchLean (MojoProof/Kernels/SpecReduce.lean)

Tests of one example each, not of a kernel, in binary32 with the word `one` of `1`
(MojoProofTest/FloatTree.lean):

* `block_covers`: the order of a block of 32 threads summing up to 256 entries, TorchLean's
  `split 256 (stride 32 leftFold halving) leftFold` (each thread's strided loop, then the halving
  rounds over the threads), covers 256 entries, as its outer left fold covers the blocks
  (TorchLean's `ReduceOrder.covers_split_iff`, `ReduceOrder.covers_leftFold`).
* `block_ones`: the instance of `fold_sum_error` at that order over 64 words of `1`, stated by
  `theorem name := e`: the sum is finite (by evaluation), so it is within
  `((1 + u) ^ depthBound - 1) · Σ |1|` of `Σ 1`.
* `ones_max`: the instance of `reduce_max_eq` at the rows of a `2 × 4` tensor of words of `1`,
  maximized along the left chain over a row's four entries (a loop): at every row the maximum is
  TorchLean's real maximum of the row.
* `rowOf_ones`: every row of `ones` is four words of `1`.
* `ones_tree`: the instance of `tree_sum_error` at the rows of `ones`, added along the left chain
  over a row's four entries, stated by `theorem name := e`: the sum is finite (by evaluation), so
  at every row it is within `((1 + u) ^ depth - 1) · A` of TorchLean's real sum of the row.
* `ones_sum`: the instance of `reduce_sum_error` at the rows of `ones` in TorchLean's left fold,
  stated by `theorem name := e`.
* `ones_outer`: the instance of `outer_sum_error` at the columns of `ones` (two words of `1` each),
  stated by `theorem name := e`.
-/

namespace MojoProofTest.SpecReduce

open MojoProof.Float FloatLib.Numerics FloatLib.Floats.Formats
  FloatLib.Floats.Formats.BinaryInterchange TorchLean TorchLean.Tensor
open MojoProofTest.FloatTree (one)

/-- The block order `split 256 (stride 32 leftFold halving) leftFold` covers 256 entries. -/
theorem block_covers :
    (ReduceOrder.split 256 (.stride 32 .leftFold .halving) .leftFold).Covers 256 :=
  ReduceOrder.covers_split_iff.2 (ReduceOrder.covers_leftFold _)

/-- **The instance of `fold_sum_error` at a block order**, a test of one example: the sum of 64
words of `1` in the order `split 256 (stride 32 leftFold halving) leftFold` is finite (by
evaluation), so each word is finite and the sum is within the order's depth bound of `64`. -/
theorem block_ones := fold_sum_error rfl (ReduceOrder.split 256 (.stride 32 .leftFold .halving)
  .leftFold) (n := 64)
  (ReduceOrder.covers_split_iff.2 (ReduceOrder.covers_leftFold _)) (fun _ => one)
  (by decide +kernel)

/-- The `2 × 4` tensor of words of `1`. -/
def ones : Tensor (Model .binary32) [2, 4] := Tensor.ofCoordFn fun _ => one

/-- **The instance of `reduce_max_eq` at a loop**, a test of one example: at every row `o` of the
`2 × 4` tensor of words of `1`, the left chain of `Model.maximumNumber` over the row's four
entries has TorchLean's real maximum of the row as its real value. -/
theorem ones_max (o : (Shape.reduce [2, 4] [⟨1, by decide⟩] false).Coord) :
    ((ReductionTree.leftChain 0 [1, 2, 3] : ReductionTree (Fin 4)).eval
        (fun a b => Model.maximumNumber a b) (rowOf ones [⟨1, by decide⟩] false o)).toReal =
      (reduce .max (Tensor.map Model.toReal ones) [⟨1, by decide⟩] false
        (fun _ => by decide)) o :=
  (reduce_max_eq ones [⟨1, by decide⟩] false (by decide) o
    (ReductionTree.leftChain 0 [1, 2, 3] : ReductionTree (Fin 4)) (by decide)
    fun i => by rw [rowOf, ones, get_ofCoordFn]; decide +kernel).2

/-- Every row of `ones` is four words of `1`. -/
theorem rowOf_ones (o : (Shape.reduce [2, 4] [⟨1, by decide⟩] false).Coord) :
    rowOf ones [⟨1, by decide⟩] false o = fun _ => one := by
  funext i
  rw [rowOf, ones, get_ofCoordFn]

/-- **The instance of `tree_sum_error` at a loop**, a test of one example: at every row `o` of
`ones`, the left chain of `Model.add` over the row's four words of `1` is within its depth's bound
of TorchLean's real sum of the row. -/
theorem ones_tree := fun o : (Shape.reduce [2, 4] [⟨1, by decide⟩] false).Coord =>
  tree_sum_error rfl ones [⟨1, by decide⟩] false o
    (ReductionTree.leftChain 0 [1, 2, 3] : ReductionTree (Fin 4)) (by decide)
    (by rw [rowOf_ones]; decide +kernel)

/-- **The instance of `reduce_sum_error` at TorchLean's left fold**, a test of one example: at
every row `o` of `ones`, TorchLean's ordered sum of the row's words in the left fold is within
`((1 + u) ^ 4 - 1) · A` of its real sum. -/
theorem ones_sum := fun o : (Shape.reduce [2, 4] [⟨1, by decide⟩] false).Coord =>
  reduce_sum_error rfl .leftFold ones [⟨1, by decide⟩] false o (ReduceOrder.covers_leftFold _)
    (by rw [reduce_sum_apply_eq_fold]; simp only [ones, get_ofCoordFn]; decide +kernel)

/-- **The instance of `outer_sum_error`**, a test of one example: at every column `c` of `ones`,
TorchLean's `Tensor.reduceOuterAxis Tensor.sum` of the column's two words of `1` is within
`((1 + u) ^ 2 - 1) · A` of its real sum. -/
theorem ones_outer := fun c : Shape.Coord [4] =>
  outer_sum_error rfl ones c
    (by simp only [reduceOuterAxis_apply, Tensor.sum_eq_foldl, foldl_ofFn, ones, get_ofCoordFn]
        decide +kernel)

end MojoProofTest.SpecReduce
