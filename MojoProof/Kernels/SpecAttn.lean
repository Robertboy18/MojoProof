import MojoProof.Kernels.SpecSoftmax
import MojoProof.Sem.Dot

/-!
# Attention kernels: the softmax-weighted sum of values against TorchLean's real attention

An attention kernel, for each query, turns its scores (one word per key) into weights by a softmax
along the kernel's trees (MojoProof/Kernels/SpecSoftmax.lean's `softmaxWord`) and adds the values
weighted by them, a contracted dot-product loop over the keys in index order (Sem/Dot.lean's
`dotLoop`). TorchLean's real attention `TorchLean.Roundoff.TransformerBlock.attention τ s q k v c`
is `Σ_{j ∈ s} softmax s (τ · q · k j) j · v j c` (`attention_eq_sum`). This module bounds the
kernel's output entry against that sum over the reals at the kernel's own score words.

* `attnOut c o p v`: the dot-product loop from `+0` over the pairs `(p j, v j)` in index order
  (`contract` flag `c`, oracle numbers `o`).
* `attnOut_error`, in every IEEE format, for every `n`, words `p` and `v` and reals `π`: if each
  `p j` approximates `π j` with FloatLib's mixed error `(r j, a j)` and the output is finite, the
  output is within `dotLoopBound n (Σ |p j · v j|) + Σ (r j · |π j| + a j) · |v j|` of
  `Σ π j · v j` (`Sem.dotLoop_error_zero`).
* `softmaxRel` and `softmaxAbs`: the mixed error of `softmaxWord_error`.
* `attnWord tm ts b c o S V` and `attnWord_error`: the output with the weights
  `softmaxWord tm ts b S`, for every pair of trees, budget, score words `S` and value words `V`:
  under `softmaxWord_error`'s premises at `S` and every weight finite, the output is within
  `dotLoopBound n (Σ |p j · v j|) + Σ (softmaxRel j · |σ j| + softmaxAbs) · |v j|` of
  `Σ σ j · v j`, with `σ` TorchLean's real softmax of the scores' real values.
* `attention_eq_sum`: TorchLean's real attention over all keys is the softmax-weighted sum of the
  values at the real scores `τ · Σ_i q i · k j i`.
* `attnScore_error`: `attnWord_error` against TorchLean's real attention
  `Roundoff.TransformerBlock.attention τ univ q k v col` of real queries `q` and keys `k`, when
  every score word is within `t` of its real score `τ · Σ_i q i · k j i`, the value words are
  column `col` of `v` and within `W` in magnitude: the scores' error adds
  `2 · (exp t - 1) / (exp t + 1) · W` (TorchLean's
  `Roundoff.TransformerBlock.sum_abs_softmax_sub_le`).
* `attnDot_error`: the same when every score word is the dot-product loop `attnOut` over the
  query words `Q` (scaled in advance) and the key words `K j`, against TorchLean's real
  attention at scale `1` of the queries' and keys' real values: `t` is any bound of the loops'
  `dotLoopBound fmt d (Σ_i |Q i · K j i|)` (`attnOut_error` at exact weights).

What is proved for all programs: every theorem here, for every format, size, pair of trees,
budget, scores, queries, keys and values. A kernel that multiplies the scores by a scale after
the dot products adds one rounding per score, not composed here. That a kernel's run computes
`attnWord` is a premise of a use: no sweep row uses these yet. Nothing is claimed when a result
is infinite or a NaN. Nothing here is trusted. The instances are in MojoProofTest/SpecAttn.lean.
-/

namespace MojoProof.Float

open FloatLib.Numerics FloatLib.Floats FloatLib.Floats.Formats
  FloatLib.Floats.Formats.BinaryInterchange
open TorchLean

variable {fmt : FloatFormat}

/-- An output entry of an attention kernel: the contracted dot-product loop (`contract` flag `c`,
oracle numbers `o`) from `+0` over the pairs `(p j, v j)` of weights and values in index order. -/
def attnOut (c : Bool) (o : Nat → Nat × Nat) {n : Nat} (p v : Fin n → Model fmt) : Model fmt :=
  Sem.dotLoop c o (Model.zero fmt false) ((List.finRange n).map fun j => (p j, v j))

/-- **The weighted sum of values with approximate weights.** In every IEEE format, for every `n`,
contract flag `c`, oracle numbers `o`, weight words `p`, value words `v` and reals `π`: if every
`p j` approximates `π j` with FloatLib's mixed error `(r j, a j)` and the output `attnOut c o p v`
is finite, it is within `dotLoopBound fmt n (Σ_j |p j · v j|) + Σ_j (r j · |π j| + a j) · |v j|`
of `Σ_j π j · v j` (`Sem.dotLoop_error_zero` and the weights' errors). -/
theorem attnOut_error (hfmt : fmt.isIEEE = true) (c : Bool) (o : Nat → Nat × Nat) {n : Nat}
    (p v : Fin n → Model fmt) (π r a : Fin n → ℝ)
    (hp : ∀ j, MixedError (p j).toReal (π j) (r j) (a j)) (h : (attnOut c o p v).isFinite = true) :
    |(attnOut c o p v).toReal - ∑ j, π j * (v j).toReal| ≤
      Sem.dotLoopBound fmt n (∑ j, |(p j).toReal * (v j).toReal|) +
        ∑ j, (r j * |π j| + a j) * |(v j).toReal| := by
  rw [attnOut] at h ⊢
  have e := Sem.dotLoop_error_zero hfmt c o _ h
  simp only [List.map_map, List.length_map, List.length_finRange, Function.comp_def,
    ← Fin.sum_univ_def] at e
  have e2 : |∑ j, (p j).toReal * (v j).toReal - ∑ j, π j * (v j).toReal| ≤
      ∑ j, (r j * |π j| + a j) * |(v j).toReal| := by
    rw [← Finset.sum_sub_distrib]
    refine (Finset.abs_sum_le_sum_abs _ _).trans (Finset.sum_le_sum fun j _ => ?_)
    rw [← sub_mul, abs_mul]
    exact mul_le_mul_of_nonneg_right (hp j).bound (abs_nonneg _)
  exact (abs_sub_le _ _ _).trans (add_le_add e e2)

/-- The relative error of `softmaxWord_error` at entry `j`:
`(1 + u) · ((termErr u (x j - m) + A) / (1 - A)) + u`, `m = maxWord tm x`,
`A = expSumErr u η ts.depth (x - m)`. -/
noncomputable def softmaxRel {n : Nat} (tm ts : ReductionTree (Fin n)) (x : Fin n → Model fmt)
    (j : Fin n) : ℝ :=
  (1 + Model.unitRoundoffAt fmt) *
    ((termErr (Model.unitRoundoffAt fmt) ((x j).toReal - (maxWord tm x).toReal) +
        expSumErr (Model.unitRoundoffAt fmt) (Model.underflowErrorAt fmt) ts.depth
          (fun i => (x i).toReal - (maxWord tm x).toReal)) /
      (1 - expSumErr (Model.unitRoundoffAt fmt) (Model.underflowErrorAt fmt) ts.depth
        (fun i => (x i).toReal - (maxWord tm x).toReal))) + Model.unitRoundoffAt fmt

/-- The absolute error of `softmaxWord_error`: `(1 + u) · (η / (1 - A)) + η`. -/
noncomputable def softmaxAbs {n : Nat} (tm ts : ReductionTree (Fin n)) (x : Fin n → Model fmt) :
    ℝ :=
  (1 + Model.unitRoundoffAt fmt) * (Model.underflowErrorAt fmt /
      (1 - expSumErr (Model.unitRoundoffAt fmt) (Model.underflowErrorAt fmt) ts.depth
        (fun i => (x i).toReal - (maxWord tm x).toReal))) + Model.underflowErrorAt fmt

/-- An output entry of an attention kernel from its score words `S` and value words `V`: the
weights `softmaxWord tm ts b S` (maximum along `tm`, sum along `ts`) and `attnOut c o`. -/
def attnWord {n : Nat} (tm ts : ReductionTree (Fin n)) (b : Certified.Budget) (c : Bool)
    (o : Nat → Nat × Nat) (S V : Fin n → Model fmt) : Model fmt :=
  attnOut c o (softmaxWord tm ts b S) V

/-- **An attention kernel's output entry against the real attention at its scores.** In every
IEEE format, for every `n`, max tree `tm`, sum tree `ts` whose leaves are `0, …, n - 1` up to
order, budget `b`, contract flag `c`, oracle numbers `o`, score words `S` and value words `V`:
under `softmaxWord_error`'s premises at `S`, if every weight `softmaxWord tm ts b S j` and the
output are finite, the output is within
`dotLoopBound fmt n (Σ_j |p j · V j|) + Σ_j (softmaxRel j · |σ j| + softmaxAbs) · |V j|` of
`Σ_j σ j · V j`, with `p` the weights and `σ` TorchLean's real softmax of the scores' real values
(`softmaxWord_error`, `attnOut_error`). -/
theorem attnWord_error (hfmt : fmt.isIEEE = true) {n : Nat} (tm ts : ReductionTree (Fin n))
    (ht : ts.leaves.Perm (List.finRange n)) (b : Certified.Budget) (c : Bool)
    (o : Nat → Nat × Nat) (S V : Fin n → Model fmt)
    (hd : ∀ i, (Model.sub (S i) (maxWord tm S)).isFinite = true)
    (hA : expSumErr (Model.unitRoundoffAt fmt) (Model.underflowErrorAt fmt) ts.depth
      (fun i => (S i).toReal - (maxWord tm S).toReal) < 1)
    (hs : (ts.eval (fun a b => Model.add a b) (expTerm b S (maxWord tm S))).isFinite = true)
    (hp : ∀ j, (softmaxWord tm ts b S j).isFinite = true)
    (h : (attnWord tm ts b c o S V).isFinite = true) :
    |(attnWord tm ts b c o S V).toReal -
        ∑ j, Roundoff.TransformerBlock.softmax Finset.univ (fun i => (S i).toReal) j *
          (V j).toReal| ≤
      Sem.dotLoopBound fmt n (∑ j, |(softmaxWord tm ts b S j).toReal * (V j).toReal|) +
        ∑ j, (softmaxRel tm ts S j *
            |Roundoff.TransformerBlock.softmax Finset.univ (fun i => (S i).toReal) j| +
          softmaxAbs tm ts S) * |(V j).toReal| :=
  attnOut_error hfmt c o _ V _ _ _
    (fun j => softmaxWord_error hfmt tm ts ht b S hd hA hs j (hp j)) h

/-- **TorchLean's real attention over all keys is a softmax-weighted sum.** For every scale `τ`,
query `q`, keys `k`, values `v` and column `c`: TorchLean's
`Roundoff.TransformerBlock.attention τ Finset.univ q k v c` is the sum over the keys `j` of the
real softmax of the scores `τ · Σ_i q i · k j i` at `j` times `v j c`. -/
theorem attention_eq_sum {ι ν κ : Type} [Fintype ι] [Fintype ν] (τ : ℝ) (q : ι → ℝ)
    (k : ν → ι → ℝ) (v : ν → κ → ℝ) (c : κ) :
    Roundoff.TransformerBlock.attention τ Finset.univ q k v c =
      ∑ j, Roundoff.TransformerBlock.softmax Finset.univ (fun j => τ * ∑ i, q i * k j i) j *
        v j c :=
  rfl

/-- **An attention kernel's output entry against TorchLean's real attention.** In every IEEE
format, for every `n > 0`, pair of trees, budget, contract flag, oracle numbers, score words `S`
and value words `V`, under `attnWord_error`'s premises, for every scale `τ`, real query `q`, real
keys `k`, real values `v` and column `col`: if every score word `S j` is within `t` of the real
score `τ · Σ_i q i · k j i`, every `V j` has real value `v j col` and `|V j| ≤ W`, the output is
within `attnWord_error`'s bound plus `2 · (exp t - 1) / (exp t + 1) · W` of TorchLean's
`Roundoff.TransformerBlock.attention τ Finset.univ q k v col` (`attnWord_error`,
`attention_eq_sum` and `Roundoff.TransformerBlock.sum_abs_softmax_sub_le`). -/
theorem attnScore_error (hfmt : fmt.isIEEE = true) {n : Nat} (hn : 0 < n)
    (tm ts : ReductionTree (Fin n)) (ht : ts.leaves.Perm (List.finRange n))
    (b : Certified.Budget) (c : Bool) (o : Nat → Nat × Nat) (S V : Fin n → Model fmt)
    (hd : ∀ i, (Model.sub (S i) (maxWord tm S)).isFinite = true)
    (hA : expSumErr (Model.unitRoundoffAt fmt) (Model.underflowErrorAt fmt) ts.depth
      (fun i => (S i).toReal - (maxWord tm S).toReal) < 1)
    (hs : (ts.eval (fun a b => Model.add a b) (expTerm b S (maxWord tm S))).isFinite = true)
    (hp : ∀ j, (softmaxWord tm ts b S j).isFinite = true)
    (h : (attnWord tm ts b c o S V).isFinite = true) {ι κ : Type} [Fintype ι] (τ : ℝ)
    (q : ι → ℝ) (k : Fin n → ι → ℝ) (v : Fin n → κ → ℝ) (col : κ) {t W : ℝ}
    (hS : ∀ j, |(S j).toReal - τ * ∑ i, q i * k j i| ≤ t) (hVc : ∀ j, (V j).toReal = v j col)
    (hV : ∀ j, |(V j).toReal| ≤ W) :
    |(attnWord tm ts b c o S V).toReal -
        Roundoff.TransformerBlock.attention τ Finset.univ q k v col| ≤
      Sem.dotLoopBound fmt n (∑ j, |(softmaxWord tm ts b S j).toReal * (V j).toReal|) +
        ∑ j, (softmaxRel tm ts S j *
            |Roundoff.TransformerBlock.softmax Finset.univ (fun i => (S i).toReal) j| +
          softmaxAbs tm ts S) * |(V j).toReal| +
        2 * (Real.exp t - 1) / (Real.exp t + 1) * W := by
  have e := attnWord_error hfmt tm ts ht b c o S V hd hA hs hp h
  have l := Roundoff.TransformerBlock.sum_abs_softmax_sub_le
    (s := Finset.univ) ⟨⟨0, hn⟩, Finset.mem_univ _⟩ (x := fun j => τ * ∑ i, q i * k j i)
    (x' := fun j => (S j).toReal) (t := t) fun j _ => hS j
  have hW : 0 ≤ W := (abs_nonneg _).trans (hV ⟨0, hn⟩)
  have d : |∑ j, Roundoff.TransformerBlock.softmax Finset.univ (fun i => (S i).toReal) j *
        (V j).toReal - Roundoff.TransformerBlock.attention τ Finset.univ q k v col| ≤
      2 * (Real.exp t - 1) / (Real.exp t + 1) * W := by
    rw [attention_eq_sum, ← Finset.sum_sub_distrib]
    refine (Finset.abs_sum_le_sum_abs _ _).trans ?_
    calc ∑ j, |Roundoff.TransformerBlock.softmax Finset.univ (fun i => (S i).toReal) j *
            (V j).toReal - Roundoff.TransformerBlock.softmax Finset.univ
              (fun j => τ * ∑ i, q i * k j i) j * v j col|
        = ∑ j, |Roundoff.TransformerBlock.softmax Finset.univ (fun i => (S i).toReal) j -
            Roundoff.TransformerBlock.softmax Finset.univ (fun j => τ * ∑ i, q i * k j i) j| *
              |(V j).toReal| :=
          Finset.sum_congr rfl fun j _ => by rw [← hVc j, ← sub_mul, abs_mul]
      _ ≤ ∑ j, |Roundoff.TransformerBlock.softmax Finset.univ (fun i => (S i).toReal) j -
            Roundoff.TransformerBlock.softmax Finset.univ (fun j => τ * ∑ i, q i * k j i) j| * W :=
          Finset.sum_le_sum fun j _ => mul_le_mul_of_nonneg_left (hV j) (abs_nonneg _)
      _ ≤ 2 * (Real.exp t - 1) / (Real.exp t + 1) * W := by
          rw [← Finset.sum_mul]
          exact mul_le_mul_of_nonneg_right l hW
  exact (abs_sub_le _ _ _).trans (add_le_add e d)

/-- **An attention kernel from query, key and value words against TorchLean's real attention.**
In every IEEE format, for every `n > 0`, `d`, pair of trees, budget, contract flags `c` (output)
and `c'` (scores), oracle numbers `o` and `o'`, query words `Q`, key words `K`, value words `V`
and score words `S`, under `attnWord_error`'s premises at `S`: if every `S j` is the score loop
`attnOut c' o' Q (K j)` (the query scaled in advance), every score is finite, `t` bounds every
loop's `dotLoopBound fmt d (Σ_i |Q i · K j i|)`, every `V j` has real value `v j col` and
`|V j| ≤ W`, the output is within `attnScore_error`'s bound of TorchLean's
`Roundoff.TransformerBlock.attention 1 Finset.univ (Q.toReal) (K.toReal) v col`
(`attnOut_error` at exact weights, `attnScore_error`). -/
theorem attnDot_error (hfmt : fmt.isIEEE = true) {n d : Nat} (hn : 0 < n)
    (tm ts : ReductionTree (Fin n)) (ht : ts.leaves.Perm (List.finRange n))
    (b : Certified.Budget) (c c' : Bool) (o o' : Nat → Nat × Nat) (Q : Fin d → Model fmt)
    (K : Fin n → Fin d → Model fmt) (S V : Fin n → Model fmt)
    (hSK : ∀ j, S j = attnOut c' o' Q (K j))
    (hSf : ∀ j, (S j).isFinite = true)
    (hd : ∀ i, (Model.sub (S i) (maxWord tm S)).isFinite = true)
    (hA : expSumErr (Model.unitRoundoffAt fmt) (Model.underflowErrorAt fmt) ts.depth
      (fun i => (S i).toReal - (maxWord tm S).toReal) < 1)
    (hs : (ts.eval (fun a b => Model.add a b) (expTerm b S (maxWord tm S))).isFinite = true)
    (hp : ∀ j, (softmaxWord tm ts b S j).isFinite = true)
    (h : (attnWord tm ts b c o S V).isFinite = true) {κ : Type} (v : Fin n → κ → ℝ) (col : κ)
    {t W : ℝ} (hT : ∀ j, Sem.dotLoopBound fmt d (∑ i, |(Q i).toReal * (K j i).toReal|) ≤ t)
    (hVc : ∀ j, (V j).toReal = v j col) (hV : ∀ j, |(V j).toReal| ≤ W) :
    |(attnWord tm ts b c o S V).toReal - Roundoff.TransformerBlock.attention 1 Finset.univ
        (fun i => (Q i).toReal) (fun j i => (K j i).toReal) v col| ≤
      Sem.dotLoopBound fmt n (∑ j, |(softmaxWord tm ts b S j).toReal * (V j).toReal|) +
        ∑ j, (softmaxRel tm ts S j *
            |Roundoff.TransformerBlock.softmax Finset.univ (fun i => (S i).toReal) j| +
          softmaxAbs tm ts S) * |(V j).toReal| +
        2 * (Real.exp t - 1) / (Real.exp t + 1) * W := by
  refine attnScore_error hfmt hn tm ts ht b c o S V hd hA hs hp h 1 _ _ v col (fun j => ?_) hVc hV
  have e := attnOut_error hfmt c' o' Q (K j) (fun i => (Q i).toReal) 0 0
    (fun i => MixedError.of_eq rfl) (hSK j ▸ hSf j)
  simp only [Pi.zero_apply, zero_mul, add_zero, Finset.sum_const_zero] at e
  rw [one_mul, hSK j]
  exact e.trans (hT j)

end MojoProof.Float
