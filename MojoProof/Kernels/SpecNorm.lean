import MojoProof.Float.Norm
import TorchLean.NN.Norm.MatrixEntries
import TorchLean.NN.Norm.RMSNorm

/-!
# Layer norm kernels against TorchLean's layer norm of a matrix over the reals

A layer norm kernel normalizes each row of a matrix: the row's mean and variance by Welford's
update along a tree fixed by its loops and warp shuffles, `rsqrt.approx` of the variance plus `ε`,
and each entry centered, scaled, multiplied by its weight and shifted by its bias
(Float/Norm.lean's `lnorm`); an RMS norm kernel divides by `rsqrt.approx` of the mean square plus
`ε` (`rmsnorm`). This module states both families against TorchLean's norms of the real values
over the last axis of a matrix, `Tensor.layerNorm (Tensor.map Model.toReal X) [1] …` and
`Tensor.rmsNorm (Tensor.map Model.toReal X) [1] …`, at every row and column, as corollaries of
Float/Norm.lean's `lnorm_error` and `rmsnorm_error`.

* `layerNorm_real_get2`: over the reals, entry `(i, j)` of TorchLean's `Tensor.layerNorm` of an
  `m × n` matrix over its last axis, `n > 0`, is `TorchLean.Roundoff.TransformerBlock.layerNorm`
  of row `i` at `j` (TorchLean's `Normalization.get2_layerNorm`).
* `lnorm_tensor_error`, in binary32, for every `m`, `n ≤ 2 ^ 24`, tree `t` over a row's indices
  (each once), matrix of words `X`, weights `G`, biases `Bt`, word `ε`, oracle number `k` of
  `rsqrt.approx`, fused or not, row `i` and column `j`: under `lnorm_error`'s premises at row `i`,
  the kernel's entry `lnorm t (row i of X) G Bt ε k fused j` is within `lnorm_error`'s mixed error
  of entry `(i, j)` of TorchLean's layer norm of the real values.
* `rmsNorm_real_get2`: over the reals, entry `(i, j)` of TorchLean's `Tensor.rmsNorm x [1] γ ε`
  of an `m × n` matrix is `x i j / √(𝔼 k, x i k ^ 2 + ε) · γ j` (TorchLean's
  `Normalization.rmsNorm_last`, its closed form at the last axis of a matrix).
* `rmsnorm_tensor_error`, in binary32, for every `m`, `n`, tree `t` over a row's indices (each
  once), matrix of words `X`, weights `G`, words `N` of `n` and `ε`, oracle number `k`, row `i`
  and column `j`: under `rmsnorm_error`'s premises at row `i`, the kernel's entry
  `rmsnorm t (row i of X) G N ε k j` is within `rmsnorm_error`'s mixed error of entry `(i, j)` of
  TorchLean's RMS norm of the real values.

What is proved for all programs: every theorem here, for every size, tree, matrix, weights,
biases and `ε`. That a kernel's run computes `lnorm` or `rmsnorm` at each row is a premise of a
use: no sweep row uses these yet (the norm rows' first checker stop is a segment-checker call
without the `fmul` contract). Nothing is claimed when an output is infinite or a NaN. Nothing
here is trusted. The instances are in MojoProofTest/SpecNorm.lean.
-/

namespace MojoProof.Float

open FloatLib.Numerics FloatLib.Floats FloatLib.Floats.Formats
  FloatLib.Floats.Formats.BinaryInterchange
open TorchLean TorchLean.Tensor
open scoped BigOperators

/-- **TorchLean's layer norm of a matrix over the reals, entry by entry.** For every `m`, `n > 0`,
real matrix `x : Tensor ℝ [m, n]`, weights `γ`, biases `β`, `ε`, row `i` and column `j`: entry
`(i, j)` of `Tensor.layerNorm x [1] γ β ε` (over the last axis) is
`TorchLean.Roundoff.TransformerBlock.layerNorm γ β ε` of row `i` at `j`. -/
theorem layerNorm_real_get2 {m n : ℕ} (hn : 0 < n) (x : Tensor ℝ [m, n]) (γ β : Tensor ℝ [n])
    (ε : ℝ) (i : Fin m) (j : Fin n) :
    Tensor.get2 (Tensor.layerNorm x [⟨1, Nat.one_lt_two⟩] γ β ε) i j =
      Roundoff.TransformerBlock.layerNorm (fun k => Tensor.getScalar γ k)
        (fun k => Tensor.getScalar β k) ε (fun k => Tensor.get2 x i k) j := by
  rw [Normalization.get2_layerNorm hn]
  simp only [Roundoff.TransformerBlock.layerNorm]
  ring

attribute [local irreducible] FloatLib.Floats.Formats.Flocq.bpow in
/-- **A layer norm kernel's entry against TorchLean's layer norm of a matrix.** In binary32, for
every `m`, `n ≤ 2 ^ 24`, tree `t` whose leaves are `0, …, n - 1` up to order, matrix of words
`X : Tensor (Model .binary32) [m, n]`, weights `G`, biases `Bt`, word `ε > 0`, oracle number `k`,
fused or not, row `i` and column `j`, with `x = Tensor.get2 X i` the row's words: under
`lnorm_error`'s premises at `x`, the kernel's entry `lnorm t x (getScalar G) (getScalar Bt) ε k
fused j` is within `lnorm_error`'s mixed error of entry `(i, j)` of TorchLean's
`Tensor.layerNorm (Tensor.map Model.toReal X) [1] (Tensor.map Model.toReal G)
(Tensor.map Model.toReal Bt) ε.toReal`. -/
theorem lnorm_tensor_error {m n : ℕ} (t : ReductionTree (Fin n))
    (ht : t.leaves.Perm (List.finRange n)) (X : Tensor (Model .binary32) [m, n])
    (G Bt : Tensor (Model .binary32) [n]) (i : Fin m) {B : ℝ}
    (hB : ∀ j, |(Tensor.get2 X i j).toReal| ≤ B)
    (hn : n ≤ 2 ^ (FloatFormat.binary32.fracWidth + 1)) {ε : Model .binary32} (k : ℕ)
    (fused : Bool) (h₁ : (welford t (Tensor.get2 X i)).1.isFinite = true)
    (h₂ : (welford t (Tensor.get2 X i)).2.1.isFinite = true)
    (h₃ : (welford t (Tensor.get2 X i)).2.2.isFinite = true)
    (hv : (wvar t (Tensor.get2 X i)).isFinite = true) (hε : 0 < ε.toReal)
    (hs : (Model.add (wvar t (Tensor.get2 X i)) ε).isFinite = true)
    (hz : (Model.add (wvar t (Tensor.get2 X i)) ε).isZero = false)
    (hsub : (Model.add (wvar t (Tensor.get2 X i)) ε).isSubnormal = false)
    (hsg : (Model.add (wvar t (Tensor.get2 X i)) ε).signBit = false)
    (hδ : Model.unitRoundoffAt .binary32 +
        lnDev (Model.unitRoundoffAt .binary32) (Model.underflowErrorAt .binary32) B t.depth
          (TorchLean.var fun j => (Tensor.get2 X i j).toReal) /
          (TorchLean.var (fun j => (Tensor.get2 X i j).toReal) + ε.toReal) < 1)
    (j : Fin n)
    (h : (lnorm t (Tensor.get2 X i) (Tensor.getScalar G) (Tensor.getScalar Bt) ε k fused
      j).isFinite = true) :
    MixedError
      (lnorm t (Tensor.get2 X i) (Tensor.getScalar G) (Tensor.getScalar Bt) ε k fused j).toReal
      (Tensor.get2 (Tensor.layerNorm (Tensor.map Model.toReal X) [⟨1, Nat.one_lt_two⟩]
        (Tensor.map Model.toReal G) (Tensor.map Model.toReal Bt) ε.toReal) i j)
      (Model.unitRoundoffAt .binary32)
      (lnErr (Model.unitRoundoffAt .binary32) (Model.underflowErrorAt .binary32)
        (welfErr (Model.unitRoundoffAt .binary32) (Model.underflowErrorAt .binary32) B
          t.depth).1
        (rsqrtRel (Model.unitRoundoffAt .binary32) (Sem.rsqrtErr : ℝ)
          (lnDev (Model.unitRoundoffAt .binary32) (Model.underflowErrorAt .binary32) B t.depth
            (TorchLean.var fun j => (Tensor.get2 X i j).toReal))
          (TorchLean.var (fun j => (Tensor.get2 X i j).toReal) + ε.toReal))
        (1 / √(TorchLean.var (fun j => (Tensor.get2 X i j).toReal) + ε.toReal))
        (Tensor.getScalar G j).toReal
        ((Tensor.get2 X i j).toReal - 𝔼 l, (Tensor.get2 X i l).toReal)) := by
  have e := layerNorm_real_get2 j.pos (Tensor.map Model.toReal X) (Tensor.map Model.toReal G)
    (Tensor.map Model.toReal Bt) ε.toReal i j
  erw [e]
  simp only [Tensor.get2_map, Tensor.getScalar_map]
  exact lnorm_error t ht _ _ _ hB hn k fused h₁ h₂ h₃ hv hε hs hz hsub hsg hδ j h

/-- **TorchLean's RMS norm of a matrix over the reals, entry by entry.** For every `m`, `n`, real
matrix `x : Tensor ℝ [m, n]`, weights `γ`, `ε`, row `i` and column `j`: entry `(i, j)` of
`Tensor.rmsNorm x [1] γ ε` (over the last axis) is `x i j / √(𝔼 k, x i k ^ 2 + ε) · γ j`
(TorchLean's `Normalization.rmsNorm_last`). -/
theorem rmsNorm_real_get2 {m n : ℕ} (x : Tensor ℝ [m, n]) (γ : Tensor ℝ [n]) (ε : ℝ) (i : Fin m)
    (j : Fin n) :
    Tensor.get2 (Tensor.rmsNorm x [⟨1, Nat.one_lt_two⟩] γ ε) i j =
      Tensor.get2 x i j / √((𝔼 k, Tensor.get2 x i k ^ 2) + ε) * Tensor.getScalar γ j := by
  rw [Normalization.rmsNorm_last Normalization.canBroadcastTo_col, Tensor.get2_mul,
    Tensor.get2_div, Normalization.get2_rowBroadcast, Tensor.getScalar_map,
    Normalization.getScalar_rowSum, Normalization.get2_broadcast_col]
  simp only [Tensor.get2_mul, Fintype.expect_eq_sum_div_card, Fintype.card_fin, sq]

attribute [local irreducible] FloatLib.Floats.Formats.Flocq.bpow in
/-- **An RMS norm kernel's entry against TorchLean's RMS norm of a matrix.** In binary32, for every
`m`, `n`, tree `t` whose leaves are `0, …, n - 1` up to order, matrix of words
`X : Tensor (Model .binary32) [m, n]`, weights `G`, finite word `N` of value `n`, word `ε > 0`,
oracle number `k`, row `i` and column `j`, with `x = Tensor.get2 X i` the row's words: under
`rmsnorm_error`'s premises at `x`, the kernel's entry `rmsnorm t x (getScalar G) N ε k j` is
within `rmsnorm_error`'s mixed error of entry `(i, j)` of TorchLean's
`Tensor.rmsNorm (Tensor.map Model.toReal X) [1] (Tensor.map Model.toReal G) ε.toReal`. -/
theorem rmsnorm_tensor_error {m n : ℕ} (t : ReductionTree (Fin n))
    (ht : t.leaves.Perm (List.finRange n)) (X : Tensor (Model .binary32) [m, n])
    (G : Tensor (Model .binary32) [n]) (i : Fin m) {N ε : Model .binary32}
    (hN : N.isFinite = true) (hNn : N.toReal = n) (k : ℕ) (hε : 0 < ε.toReal)
    (hs : (Model.add (msq t (Tensor.get2 X i) N) ε).isFinite = true)
    (hz : (Model.add (msq t (Tensor.get2 X i) N) ε).isZero = false)
    (hsub : (Model.add (msq t (Tensor.get2 X i) N) ε).isSubnormal = false)
    (hsg : (Model.add (msq t (Tensor.get2 X i) N) ε).signBit = false)
    (hδ : Model.unitRoundoffAt .binary32 + (1 + Model.unitRoundoffAt .binary32) *
        (Model.unitRoundoffAt .binary32 * 𝔼 l, (Tensor.get2 X i l).toReal ^ 2 +
          msqErr (Model.unitRoundoffAt .binary32) (Model.underflowErrorAt .binary32) t.depth
            (fun l => (Tensor.get2 X i l).toReal)) /
          ((𝔼 l, (Tensor.get2 X i l).toReal ^ 2) + ε.toReal) < 1)
    (j : Fin n) (h : (rmsnorm t (Tensor.get2 X i) (Tensor.getScalar G) N ε k j).isFinite = true) :
    MixedError (rmsnorm t (Tensor.get2 X i) (Tensor.getScalar G) N ε k j).toReal
      (Tensor.get2 (Tensor.rmsNorm (Tensor.map Model.toReal X) [⟨1, Nat.one_lt_two⟩]
        (Tensor.map Model.toReal G) ε.toReal) i j)
      ((1 + Model.unitRoundoffAt .binary32) * ((1 + Model.unitRoundoffAt .binary32) *
          rsqrtRel (Model.unitRoundoffAt .binary32) (Sem.rsqrtErr : ℝ)
            ((1 + Model.unitRoundoffAt .binary32) *
              (Model.unitRoundoffAt .binary32 * 𝔼 l, (Tensor.get2 X i l).toReal ^ 2 +
                msqErr (Model.unitRoundoffAt .binary32) (Model.underflowErrorAt .binary32)
                  t.depth (fun l => (Tensor.get2 X i l).toReal)))
            ((𝔼 l, (Tensor.get2 X i l).toReal ^ 2) + ε.toReal) +
          Model.unitRoundoffAt .binary32) + Model.unitRoundoffAt .binary32)
      ((1 + Model.unitRoundoffAt .binary32) * Model.underflowErrorAt .binary32 *
          |(Tensor.getScalar G j).toReal| +
        Model.underflowErrorAt .binary32) := by
  have e := rmsNorm_real_get2 (Tensor.map Model.toReal X) (Tensor.map Model.toReal G) ε.toReal i j
  erw [e]
  simp only [Tensor.get2_map, Tensor.getScalar_map]
  exact rmsnorm_error t ht _ _ hN hNn k hε hs hz hsub hsg hδ j h

end MojoProof.Float
