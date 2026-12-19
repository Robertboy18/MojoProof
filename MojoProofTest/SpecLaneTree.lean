import MojoProof.Kernels.SpecLaneTree

/-!
# Tests of the lane-tree dot product order (MojoProof/Kernels/SpecLaneTree.lean)

* `lane_order`: at `k = 3` and `K = 10` (8 lanes, one whole chunk, two left over), `laneTree`
  brackets the additions as the IR of fuzz_mha_causal_mha_bmm0_bfloat16_float32_False_30abd867
  does them: the remainder `(0 + p8) + p9` plus the lanes `0 + p_l` halved at the strides 4, 2, 1.
* `lane_sum`: over `ℕ`, with the start value 0 and product `i` the value `i + 1`, it sums to 55,
  the instance of `eval_laneTree`.
* `lane_fold_differ`: in binary32 at `k = 1`, `K = 4` and the products `2^26, 1, -2^26, 1`, the
  lane-tree order (FloatLib's `Model.add`, the start at `+0`) gives `2` and the left fold from
  `+0` gives `1`: the orders differ bit for bit, so the left-fold bmm specs do not apply (B8842).

Tests of one example each, not of a kernel.
-/

namespace MojoProofTest.SpecLaneTree

open MojoProof.Float MojoProof.Sem FloatLib.Numerics FloatLib.Floats.Formats
  FloatLib.Floats.Formats.BinaryInterchange

/-- The bracketing of `laneTree 3 10`, each leaf written as `0` (a start) or its product. -/
theorem lane_order :
    (laneTree 3 10).eval (fun a b => "(" ++ a ++ "+" ++ b ++ ")") (fun o => o.elim "0" toString) =
      "(((0+8)+9)+((((0+0)+(0+4))+((0+2)+(0+6)))+(((0+1)+(0+5))+((0+3)+(0+7)))))" := by
  decide +kernel

/-- Over `ℕ` the order sums the ten values `1, …, 10`. -/
theorem lane_sum : (laneTree 3 10).eval (· + ·) (fun o => o.elim 0 (· + 1)) = 55 := by
  rw [eval_laneTree _ rfl]
  decide

/-- The binary32 products `2^26, 1, -2^26, 1`. -/
def prods : List (Model .binary32) :=
  [Model.ofNatBits 0x4c800000, Model.ofNatBits 0x3f800000, Model.ofNatBits 0xcc800000,
    Model.ofNatBits 0x3f800000]

/-- The lane-tree order gives `2` (`0x40000000`), the left fold from `+0` gives `1`. -/
theorem lane_fold_differ :
    (laneTree 1 4).eval (fun x y => Model.add x y)
        (fun o => o.elim (Model.ofNatBits 0) (prods.getD · (Model.ofNatBits 0))) =
      Model.ofNatBits 0x40000000 ∧
    prods.foldl (fun x y => Model.add x y) (Model.ofNatBits 0) = Model.ofNatBits 0x3f800000 := by
  decide +kernel

end MojoProofTest.SpecLaneTree
