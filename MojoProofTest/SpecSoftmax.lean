import MojoProof.Kernels.SpecSoftmax
import MojoProofTest.FloatStats
import MojoProofTest.SpecReduce

/-!
# Instances of the softmax family against TorchLean (MojoProof/Kernels/SpecSoftmax.lean)

Tests of one example each, not of a kernel, in binary32 with the word `one` of `1` and the
halving tree `pairs` over four indices (MojoProofTest/FloatStats.lean):

* `softmaxWord_ones`: the instance of `softmaxWord_error` at four words of `1`, the maximum and
  the sum both along `pairs`, stated by `theorem name := e`: the differences, the sum and entry 0
  are finite (by evaluation) and `A < 1` (FloatStats' `errA_lt`), so entry 0 is within the stated
  mixed error of TorchLean's real softmax entry `1 / 4`.
* `softmaxWord_ones_finite`: every entry of that softmax is finite.
* `grid_fiber`: every row of the `2 × 4` tensor `grid` of words of `1` (`ones` of
  MojoProofTest/SpecReduce.lean) is `ones`.
* `grid_softmax`: the instance of `softmax_tensor_error` at `grid` along its last axis, at every
  coordinate `c`, stated by `theorem name := e`: entry `c` of the kernel's softmax of the row
  through `c` (maximum and sum along `pairs`) is within the stated mixed error of entry `c` of
  TorchLean's `Tensor.softmax (Tensor.map Model.toReal grid) 1`.
* `softmaxRecipWord_ones_finite` and `grid_softmaxRecip`: the same for the softmax by the rounded
  reciprocal of the sum, `softmaxRecip_tensor_error`.
-/

namespace MojoProofTest.SpecSoftmax

open MojoProof.Float FloatLib.Numerics FloatLib.Floats.Formats
  FloatLib.Floats.Formats.BinaryInterchange TorchLean TorchLean.Tensor
open MojoProofTest.FloatTree (one)
open MojoProofTest.FloatStats (ones pairs leaves_halveFin errA_lt)
open MojoProofTest.SpecReduce renaming ones → grid

-- `bpow` is irreducible here, as in MojoProofTest/FloatStats.lean: a premise about
-- `unitRoundoffAt` and `underflowErrorAt` in weak head normal form would unfold the powers.
attribute [local irreducible] FloatLib.Floats.Formats.Flocq.bpow in
/-- **The instance of `softmaxWord_error`**, a test of one example: four words of `1`, the
maximum and the sum along `pairs`; entry 0 approximates TorchLean's real softmax entry. -/
theorem softmaxWord_ones := softmaxWord_error rfl pairs pairs (leaves_halveFin 2) {} ones
  (by decide +kernel) errA_lt (by decide +kernel) 0 (by decide +kernel)

/-- Every row of `grid` is `ones`. -/
theorem grid_fiber (c : Shape.Coord [2, 4]) : fiberWords grid ⟨1, by decide⟩ c = ones := by
  funext i
  rw [fiberWords, getScalar_eq_apply, fiber_apply, grid, get_ofCoordFn]

/-- Every entry of the softmax of `ones` along `pairs` is finite (by evaluation). -/
theorem softmaxWord_ones_finite : ∀ j, (softmaxWord pairs pairs {} ones j).isFinite = true := by
  decide +kernel

attribute [local irreducible] FloatLib.Floats.Formats.Flocq.bpow in
/-- **The instance of `softmax_tensor_error`**, a test of one example: at every coordinate `c` of
`grid`, the softmax of the row through `c` along `pairs` approximates entry `c` of TorchLean's
softmax of the real values of `grid` along its last axis. -/
theorem grid_softmax := fun c : Shape.Coord [2, 4] =>
  softmax_tensor_error rfl grid ⟨1, by decide⟩ c pairs pairs (leaves_halveFin 2) {}
    (by rw [grid_fiber]; decide +kernel) (by rw [grid_fiber]; exact errA_lt)
    (by rw [grid_fiber]; decide +kernel)
    (by rw [grid_fiber]; exact softmaxWord_ones_finite _)

/-- Every entry of the softmax of `ones` by the reciprocal along `pairs` is finite (by
evaluation). -/
theorem softmaxRecipWord_ones_finite :
    ∀ j, (softmaxRecipWord pairs pairs {} ones j).isFinite = true := by
  decide +kernel

attribute [local irreducible] FloatLib.Floats.Formats.Flocq.bpow in
/-- **The instance of `softmaxRecip_tensor_error`**, a test of one example: at every coordinate `c`
of `grid`, the softmax by the reciprocal of the row through `c` along `pairs` approximates entry
`c` of TorchLean's softmax of the real values of `grid` along its last axis. -/
theorem grid_softmaxRecip := fun c : Shape.Coord [2, 4] =>
  softmaxRecip_tensor_error rfl grid ⟨1, by decide⟩ c pairs pairs (leaves_halveFin 2) {}
    (by rw [grid_fiber]; decide +kernel) (by rw [grid_fiber]; exact errA_lt)
    (by rw [grid_fiber]; decide +kernel)
    (by rw [grid_fiber]; exact softmaxRecipWord_ones_finite _)

end MojoProofTest.SpecSoftmax
