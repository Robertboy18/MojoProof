import MojoProof.Kernels.SpecNorm
import MojoProofTest.FloatNorm

/-!
# Instances of the layer norm family against TorchLean (MojoProof/Kernels/SpecNorm.lean)

Tests of one example each, not of a kernel, in binary32 with the inputs `xs` of `1, 2, 3, 4`
(MojoProofTest/FloatStats.lean), weights `1`, biases `0` and `ε = 2.75` (`eps`,
MojoProofTest/FloatNorm.lean), along the halving tree `pairs`:

* `rows`, `wts` and `bias`: the `2 × 4` matrix of words whose every row is `xs`, and the weight
  and bias vectors; `rows_get2`, `wts_get` and `bias_get` read them back.
* `rows_lnorm`: the instance of `lnorm_tensor_error` at `rows`, at every row `i`, fused or not,
  column 0, under the oracle number of the word `0.5`, stated by `theorem name := e`: its
  finiteness premises by evaluation and its premise on the operand's error by `lndev_num`, so the
  kernel's entry is within the stated mixed error of entry `(i, 0)` of TorchLean's
  `Tensor.layerNorm` of the real values of `rows` over the last axis.
* `rows_rmsnorm`: the instance of `rmsnorm_tensor_error` at `rows`, at every row `i`, weights `1`,
  the divisor word `4`, `ε = 8.5` (`eps'`), column 0, under the oracle number of the word `0.25`,
  stated by `theorem name := e`: the kernel's entry is within the stated mixed error of entry
  `(i, 0)` of TorchLean's `Tensor.rmsNorm` of the real values of `rows` over the last axis.
-/

namespace MojoProofTest.SpecNorm

open MojoProof.Float FloatLib.Numerics FloatLib.Floats FloatLib.Floats.Formats
  FloatLib.Floats.Formats.BinaryInterchange TorchLean TorchLean.Tensor
open MojoProofTest.FloatStats (xs ones pairs iota_bound var_iota msq_iota nat32 nat32_toReal
  leaves_halveFin)
open MojoProofTest.FloatNorm (zeros eps eps')

/-- The `2 × 4` matrix of binary32 words whose every row is `xs`. -/
def rows : Tensor (Model .binary32) [2, 4] :=
  Tensor.stackLeading fun _ => Tensor.stackLeading fun j => Tensor.scalar (xs j)

/-- The weights, four words of `1`. -/
def wts : Tensor (Model .binary32) [4] := Tensor.stackLeading fun j => Tensor.scalar (ones j)

/-- The biases, four words `+0`. -/
def bias : Tensor (Model .binary32) [4] := Tensor.stackLeading fun j => Tensor.scalar (zeros j)

/-- Every row of `rows` is `xs`. -/
theorem rows_get2 (i : Fin 2) : Tensor.get2 rows i = xs :=
  funext fun j => get2_stackLeading (fun _ j => xs j) i j

/-- The entries of `wts` are `ones`. -/
theorem wts_get : Tensor.getScalar wts = ones := by
  funext j
  simp [wts]

/-- The entries of `bias` are `zeros`. -/
theorem bias_get : Tensor.getScalar bias = zeros := by
  funext j
  simp [bias]

/-- The real value of `eps` is `2.75`. -/
theorem eps_toReal : eps.toReal = ((11 / 4 : ℚ) : ℝ) :=
  Model.Algebraic.toReal_of_toRat?_eq_some (by decide +kernel)

/-- The real value of `eps'` is `8.5`. -/
theorem eps'_toReal : eps'.toReal = ((17 / 2 : ℚ) : ℝ) :=
  Model.Algebraic.toReal_of_toRat?_eq_some (by decide +kernel)

/-- The depth of `pairs` is `2`. -/
theorem pairs_depth : pairs.depth = 2 := by
  rw [ReductionTree.depth_map, depth_halve]

attribute [local irreducible] FloatLib.Floats.Formats.Flocq.bpow in
/-- **The instance of `lnorm_tensor_error` at `rows`**, a test of one example: at every row `i`,
fused or not, the kernel's entry at column 0 under the oracle number of the word `0.5`
approximates entry `(i, 0)` of TorchLean's layer norm of the real values of `rows`. -/
theorem rows_lnorm := fun (i : Fin 2) (fused : Bool) =>
  lnorm_tensor_error pairs (leaves_halveFin 2) rows wts bias i (B := ((4 : ℕ) : ℝ))
    (fun j => by rw [rows_get2]; exact iota_bound (by norm_num) (by decide +kernel) j)
    (show 4 ≤ 2 ^ 24 by norm_num) (ε := eps) 0x3f000000 fused
    (by rw [rows_get2]; decide +kernel) (by rw [rows_get2]; decide +kernel)
    (by rw [rows_get2]; decide +kernel) (by rw [rows_get2]; decide +kernel)
    (by rw [eps_toReal]; norm_num) (by rw [rows_get2]; decide +kernel)
    (by rw [rows_get2]; decide +kernel) (by rw [rows_get2]; decide +kernel)
    (by rw [rows_get2]; decide +kernel)
    (by
      rw [rows_get2, var_iota (by norm_num) (by norm_num) (by decide +kernel), pairs_depth,
        eps_toReal]
      lndev_num)
    0 (by rw [rows_get2, wts_get, bias_get]; cases fused <;> decide +kernel)

attribute [local irreducible] FloatLib.Floats.Formats.Flocq.bpow in
/-- **The instance of `rmsnorm_tensor_error` at `rows`**, a test of one example: at every row `i`,
the kernel's entry at column 0 with the divisor word `4`, `ε = 8.5` and the oracle number of the
word `0.25` approximates entry `(i, 0)` of TorchLean's RMS norm of the real values of `rows`. -/
theorem rows_rmsnorm := fun (i : Fin 2) =>
  rmsnorm_tensor_error pairs (leaves_halveFin 2) rows wts i (N := nat32 4) (ε := eps')
    (by decide +kernel) (nat32_toReal (by norm_num) (by decide +kernel)) 0x3e800000
    (by rw [eps'_toReal]; norm_num) (by rw [rows_get2]; decide +kernel)
    (by rw [rows_get2]; decide +kernel) (by rw [rows_get2]; decide +kernel)
    (by rw [rows_get2]; decide +kernel)
    (by
      rw [rows_get2]
      simp only [msqErr, Finset.expect_add_distrib, ← Finset.mul_expect, Fintype.expect_const,
        msq_iota (n := 4) (by norm_num) (by norm_num) (by decide +kernel), pairs_depth,
        eps'_toReal, Nat.cast_ofNat]
      lndev_num)
    0 (by rw [rows_get2, wts_get]; decide +kernel)

end MojoProofTest.SpecNorm
