import MojoProof.Kernels.FootSext

/-!
# Tests of the bound of a signed guard by a product of sign-extended words

MojoProof/Kernels/FootSext.lean at `i32` factors sign-extended to `i64`, the `conv2d` shape:
instances of `Kernel.sext_mul_lt` at chosen words, not a count over kernels.

* `neg_lt`: two negative factors, `-3` and `-5`, whose signed product 15 is above `g = 14`:
  14 is below the unsigned product.
* `pos_lt`: two nonnegative factors, 3 and 5, and `g = 14`.
* `mixed_ge`: the guard is false at factors of opposite signs, `-3` and 5, for `g = 0` (the case
  the theorem's proof refutes).
-/

open MojoProof.Sym

namespace MojoProofTest.FootSext

/-- Two negative factors: `14 <s sext (-3) * sext (-5)` gives 14 below the unsigned product. -/
theorem neg_lt : (14#64).toNat < (BitVec.ofInt 32 (-3)).toNat * (BitVec.ofInt 32 (-5)).toNat :=
  Kernel.sext_mul_lt (by decide) (by decide) (by decide)

/-- Two nonnegative factors: `14 <s sext 3 * sext 5` gives `14 < 15`. -/
theorem pos_lt : (14#64).toNat < (3#32).toNat * (5#32).toNat :=
  Kernel.sext_mul_lt (by decide) (by decide) (by decide)

/-- Factors of opposite signs: the guard `0 <s sext (-3) * sext 5` is false. -/
theorem mixed_ge : (0#64).slt ((BitVec.ofInt 32 (-3)).signExtend 64 * (5#32).signExtend 64) = false := by
  decide

end MojoProofTest.FootSext
