import MojoProof.Float.ExpSum
import TorchLean.NN.Softmax
import TorchLean.Tensor.Layers.Softmax

/-!
# Softmax kernels in any order against TorchLean's softmax over the reals

A softmax kernel normalizes each fiber (a row) of its input: the row's maximum `m` by a tree of
`maxnum` (a loop, a warp's shuffles, a block's shared-memory rounds), the terms `exp (x j - m)`,
their sum by a tree of `fadd`, and each term divided by the sum, or multiplied by the rounded
reciprocal of the sum. Both trees are the kernel's own, read from its loops; neither needs to be
TorchLean's order. This module states that family against TorchLean's softmax of the real values,
`Tensor.softmax (Tensor.map Model.toReal X) dim`, for every shape, axis and pair of trees, as
corollaries of Float/ExpSum.lean's bounds, with the terms FloatLib's correctly rounded
exponential (`expTerm`).

* `maxWord t x`, `softmaxWord tm ts b x j` and `softmaxRecipWord tm ts b x j`: the row maximum
  along `tm`, and entry `j` of the softmax with the maximum along `tm` and the sum along `ts`, by
  `Model.div` or by `Model.mul` with the rounded reciprocal `Model.div 1 s`.
* `fiberWords X dim c`: the words of the fiber of `X` along `dim` through `c` (TorchLean's
  `Tensor.fiber`).
* `maxWord_eq`: where the differences from it are finite, the maximum along any tree is some
  entry's value (`max_exact`).
* `softmax_real_apply`: over the reals an entry of TorchLean's `Tensor.softmax y dim` at `c` is
  `TorchLean.Roundoff.TransformerBlock.softmax Finset.univ` of the fiber through `c` at the index
  of `c` along `dim` (TorchLean's `softmax_apply`, `Softmax.getScalar_vec_eq_exp_div`).
* `softmaxWord_error`, in every IEEE format, for every `n`, max tree `tm` over any indices (the
  maximum is exact, `max_exact`, so it is some entry's value and need not cover the row), sum
  tree `ts` whose leaves are the indices, each once, budget and words: if every difference
  `x i - m` is finite, `A = expSumErr u η ts.depth (x - m) < 1`, the sum and entry `j` are finite,
  the entry approximates the real softmax with FloatLib's mixed error
  `((1 + u) · ((termErr u (x j - m) + A) / (1 - A)) + u, (1 + u) · (η / (1 - A)) + η)`
  (`softmax_error`).
* `softmaxRecipWord_error`: the same for the entry `e_j · (1 / s)`, with the error of
  `softmaxRecip_error` in `termErr` and `recipErr u A`.
* `softmax_tensor_error` and `softmaxRecip_tensor_error`: the two bounds at every entry `c` of a
  tensor of words `X` of every shape, softmaxed along every axis `dim`, against entry `c` of
  `Tensor.softmax (Tensor.map Model.toReal X) dim`.

What is proved for all programs: every theorem here, for every format, shape, axis, pair of trees
and tensor. That a kernel's run computes `softmaxWord` (or `softmaxRecipWord`) at each fiber is a
premise of a use: no sweep row uses these yet. A kernel whose exponential is PTX's
`ex2.approx.ftz.f32` of a product by `log2 e` (Sem/Ex2.lean's contract) is not `expTerm`; its
terms need the contract's relative error in place of `termErr`. Nothing is claimed when a result
is infinite or a NaN. Nothing here is trusted. The instances are in MojoProofTest/SpecSoftmax.lean.
-/

namespace MojoProof.Float

open FloatLib.Numerics FloatLib.Floats FloatLib.Floats.Formats
  FloatLib.Floats.Formats.BinaryInterchange
open TorchLean TorchLean.Tensor

variable {fmt : FloatFormat}

/-- The maximum of the words `x` along the tree `t` by FloatLib's `Model.maximumNumber` (LLVM's
`maxnum`). -/
def maxWord {ι : Type} (t : ReductionTree ι) (x : ι → Model fmt) : Model fmt :=
  t.eval (fun a b => Model.maximumNumber a b) x

/-- Entry `j` of a softmax of the words `x`: the term `expTerm b x m j`, `m = maxWord tm x`,
divided by `Model.div` by the sum of the terms along `ts` by `Model.add`. -/
def softmaxWord {n : Nat} (tm ts : ReductionTree (Fin n)) (b : Certified.Budget)
    (x : Fin n → Model fmt) (j : Fin n) : Model fmt :=
  Model.div (expTerm b x (maxWord tm x) j)
    (ts.eval (fun a b => Model.add a b) (expTerm b x (maxWord tm x)))

/-- Entry `j` of a softmax of the words `x` by the reciprocal: the term `expTerm b x m j`,
`m = maxWord tm x`, times (`Model.mul`) the rounded reciprocal `Model.div 1 s` of the sum `s` of
the terms along `ts` by `Model.add`. -/
def softmaxRecipWord {n : Nat} (tm ts : ReductionTree (Fin n)) (b : Certified.Budget)
    (x : Fin n → Model fmt) (j : Fin n) : Model fmt :=
  Model.mul (expTerm b x (maxWord tm x) j)
    (Model.div (Model.posOne fmt) (ts.eval (fun a b => Model.add a b) (expTerm b x (maxWord tm x))))

/-- The words of the fiber of `X` along `dim` through `c`, by their index along `dim`. -/
def fiberWords {s : Shape} (X : Tensor (Model fmt) s) (dim : Fin s.rank) (c : s.Coord) :
    Fin (s.axisSize dim) → Model fmt :=
  fun i => (X.fiber dim c).getScalar i

/-- **TorchLean's softmax over the reals, entry by entry.** For every shape `s`, axis `dim`,
real tensor `y` and coordinate `c`: entry `c` of `Tensor.softmax y dim` is
`TorchLean.Roundoff.TransformerBlock.softmax Finset.univ` of the fiber of `y` along `dim` through
`c`, at the index of `c` along `dim`: `exp (y_c) / Σ_i exp (y_i)` over the fiber. -/
theorem softmax_real_apply {s : Shape} (y : Tensor ℝ s) (dim : Fin s.rank) (c : s.Coord) :
    (Tensor.softmax y dim) c =
      Roundoff.TransformerBlock.softmax Finset.univ (fun i => (y.fiber dim c).getScalar i)
        (Shape.Coord.axisEquiv dim (shape := s) c).1 := by
  rw [Tensor.softmax_apply, Option.map_none, Softmax.getScalar_vec_eq_exp_div]
  rfl

/-- The real values of the fiber words of `X` are the fiber of `Tensor.map Model.toReal X`. -/
theorem fiber_map_toReal {s : Shape} (X : Tensor (Model fmt) s) (dim : Fin s.rank)
    (c : s.Coord) (i : Fin (s.axisSize dim)) :
    ((Tensor.map Model.toReal X).fiber dim c).getScalar i = (fiberWords X dim c i).toReal := by
  rw [fiberWords, getScalar_eq_apply, getScalar_eq_apply, fiber_apply, fiber_apply, map_apply]

/-- Where every difference from it is finite, the maximum along any tree has the real value of
some entry (`max_exact`, FloatLib's `Model.isFinite_of_isFinite_sub`). -/
theorem maxWord_eq (hfmt : fmt.isIEEE = true) {n : Nat} (tm : ReductionTree (Fin n))
    (x : Fin n → Model fmt) (hd : ∀ i, (Model.sub (x i) (maxWord tm x)).isFinite = true) :
    ∃ k, (maxWord tm x).toReal = (x k).toReal :=
  let ⟨_, ⟨k, _, hk⟩, _⟩ :=
    max_exact tm x fun i _ => (Model.isFinite_of_isFinite_sub hfmt (hd i)).1
  ⟨k, hk⟩

/-- **A softmax entry along any trees.** In every IEEE format, for every `n`, max tree `tm` over
any of the indices, sum tree `ts` whose leaves are `0, …, n - 1` up to order, budget `b`, words
`x` and index `j`, with `m = maxWord tm x` and `A = expSumErr u η ts.depth (x - m)`: if every
difference `Model.sub (x i) m` is finite, `A < 1`, the sum of the terms along `ts` is finite and
the entry `softmaxWord tm ts b x j` is finite, the entry approximates TorchLean's real softmax
`TorchLean.Roundoff.TransformerBlock.softmax Finset.univ x j` of the real values with FloatLib's
mixed error `((1 + u) · ((termErr u (x j - m) + A) / (1 - A)) + u, (1 + u) · (η / (1 - A)) + η)`:
`softmax_error`, with `m`'s real value an entry's by `max_exact`. -/
theorem softmaxWord_error (hfmt : fmt.isIEEE = true) {n : Nat} (tm ts : ReductionTree (Fin n))
    (ht : ts.leaves.Perm (List.finRange n)) (b : Certified.Budget) (x : Fin n → Model fmt)
    (hd : ∀ i, (Model.sub (x i) (maxWord tm x)).isFinite = true)
    (hA : expSumErr (Model.unitRoundoffAt fmt) (Model.underflowErrorAt fmt) ts.depth
      (fun i => (x i).toReal - (maxWord tm x).toReal) < 1)
    (hs : (ts.eval (fun a b => Model.add a b) (expTerm b x (maxWord tm x))).isFinite = true)
    (j : Fin n) (h : (softmaxWord tm ts b x j).isFinite = true) :
    MixedError (softmaxWord tm ts b x j).toReal
      (Roundoff.TransformerBlock.softmax Finset.univ (fun i => (x i).toReal) j)
      ((1 + Model.unitRoundoffAt fmt) *
        ((termErr (Model.unitRoundoffAt fmt) ((x j).toReal - (maxWord tm x).toReal) +
            expSumErr (Model.unitRoundoffAt fmt) (Model.underflowErrorAt fmt) ts.depth
              (fun i => (x i).toReal - (maxWord tm x).toReal)) /
          (1 - expSumErr (Model.unitRoundoffAt fmt) (Model.underflowErrorAt fmt) ts.depth
            (fun i => (x i).toReal - (maxWord tm x).toReal))) + Model.unitRoundoffAt fmt)
      ((1 + Model.unitRoundoffAt fmt) * (Model.underflowErrorAt fmt /
          (1 - expSumErr (Model.unitRoundoffAt fmt) (Model.underflowErrorAt fmt) ts.depth
            (fun i => (x i).toReal - (maxWord tm x).toReal))) + Model.underflowErrorAt fmt) := by
  obtain ⟨k, hk⟩ := maxWord_eq hfmt tm x hd
  exact softmax_error hfmt ts ht b x (maxWord tm x) hk hd hA hs j h

/-- **A softmax entry by the reciprocal along any trees.** Under `softmaxWord_error`'s premises
on the differences, `A` and the sum, if the entry `softmaxRecipWord tm ts b x j` (the term times
the rounded reciprocal of the sum) is finite, it approximates TorchLean's real softmax
`TorchLean.Roundoff.TransformerBlock.softmax Finset.univ x j` with FloatLib's mixed error
`((1 + u) · (r + q + r · q) + u, (1 + u) · ((1 + q) · η + (1 + r) · η · exp (x j - m) + η²) + η)`,
`r = termErr u (x j - m)` and `q = recipErr u A`: `softmaxRecip_error` with every index kept. -/
theorem softmaxRecipWord_error (hfmt : fmt.isIEEE = true) {n : Nat}
    (tm ts : ReductionTree (Fin n)) (ht : ts.leaves.Perm (List.finRange n))
    (b : Certified.Budget) (x : Fin n → Model fmt)
    (hd : ∀ i, (Model.sub (x i) (maxWord tm x)).isFinite = true)
    (hA : expSumErr (Model.unitRoundoffAt fmt) (Model.underflowErrorAt fmt) ts.depth
      (fun i => (x i).toReal - (maxWord tm x).toReal) < 1)
    (hs : (ts.eval (fun a b => Model.add a b) (expTerm b x (maxWord tm x))).isFinite = true)
    (j : Fin n) (h : (softmaxRecipWord tm ts b x j).isFinite = true) :
    MixedError (softmaxRecipWord tm ts b x j).toReal
      (Roundoff.TransformerBlock.softmax Finset.univ (fun i => (x i).toReal) j)
      ((1 + Model.unitRoundoffAt fmt) *
        (termErr (Model.unitRoundoffAt fmt) ((x j).toReal - (maxWord tm x).toReal) +
          recipErr (Model.unitRoundoffAt fmt) (expSumErr (Model.unitRoundoffAt fmt)
            (Model.underflowErrorAt fmt) ts.depth (fun i => (x i).toReal - (maxWord tm x).toReal)) +
          termErr (Model.unitRoundoffAt fmt) ((x j).toReal - (maxWord tm x).toReal) *
            recipErr (Model.unitRoundoffAt fmt) (expSumErr (Model.unitRoundoffAt fmt)
              (Model.underflowErrorAt fmt) ts.depth
              (fun i => (x i).toReal - (maxWord tm x).toReal))) +
        Model.unitRoundoffAt fmt)
      ((1 + Model.unitRoundoffAt fmt) *
        ((1 + recipErr (Model.unitRoundoffAt fmt) (expSumErr (Model.unitRoundoffAt fmt)
              (Model.underflowErrorAt fmt) ts.depth
              (fun i => (x i).toReal - (maxWord tm x).toReal))) *
            Model.underflowErrorAt fmt +
          (1 + termErr (Model.unitRoundoffAt fmt) ((x j).toReal - (maxWord tm x).toReal)) *
            Model.underflowErrorAt fmt * Real.exp ((x j).toReal - (maxWord tm x).toReal) +
          Model.underflowErrorAt fmt * Model.underflowErrorAt fmt) +
        Model.underflowErrorAt fmt) := by
  obtain ⟨k, hk⟩ := maxWord_eq hfmt tm x hd
  exact softmaxRecip_error hfmt ts ht b x (maxWord tm x) Finset.univ (Finset.mem_univ k) hk
    (fun i _ => hd i) (fun i hi => absurd (Finset.mem_univ i) hi) hA hs j (Finset.mem_univ j) h

/-- **A softmax kernel's entry against TorchLean's softmax.** In every IEEE format, for every
shape `s`, axis `dim`, tensor of words `X`, coordinate `c`, max tree `tm`, sum tree `ts` over the
fiber's indices (each once) and budget `b`, with `x = fiberWords X dim c` the fiber through `c`
and `j` the index of `c` along `dim`: under `softmaxWord_error`'s premises at `x` and `j`, the
entry `softmaxWord tm ts b x j` approximates entry `c` of TorchLean's
`Tensor.softmax (Tensor.map Model.toReal X) dim` with `softmaxWord_error`'s mixed error. -/
theorem softmax_tensor_error (hfmt : fmt.isIEEE = true) {s : Shape} (X : Tensor (Model fmt) s)
    (dim : Fin s.rank) (c : s.Coord) (tm ts : ReductionTree (Fin (s.axisSize dim)))
    (ht : ts.leaves.Perm (List.finRange _)) (b : Certified.Budget)
    (hd : ∀ i, (Model.sub (fiberWords X dim c i) (maxWord tm (fiberWords X dim c))).isFinite = true)
    (hA : expSumErr (Model.unitRoundoffAt fmt) (Model.underflowErrorAt fmt) ts.depth
      (fun i => (fiberWords X dim c i).toReal - (maxWord tm (fiberWords X dim c)).toReal) < 1)
    (hs : (ts.eval (fun a b => Model.add a b)
      (expTerm b (fiberWords X dim c) (maxWord tm (fiberWords X dim c)))).isFinite = true)
    (h : (softmaxWord tm ts b (fiberWords X dim c)
      (Shape.Coord.axisEquiv dim (shape := s) c).1).isFinite = true) :
    MixedError (softmaxWord tm ts b (fiberWords X dim c)
        (Shape.Coord.axisEquiv dim (shape := s) c).1).toReal
      ((Tensor.softmax (Tensor.map Model.toReal X) dim) c)
      ((1 + Model.unitRoundoffAt fmt) *
        ((termErr (Model.unitRoundoffAt fmt)
              ((fiberWords X dim c (Shape.Coord.axisEquiv dim (shape := s) c).1).toReal -
                (maxWord tm (fiberWords X dim c)).toReal) +
            expSumErr (Model.unitRoundoffAt fmt) (Model.underflowErrorAt fmt) ts.depth
              (fun i => (fiberWords X dim c i).toReal -
                (maxWord tm (fiberWords X dim c)).toReal)) /
          (1 - expSumErr (Model.unitRoundoffAt fmt) (Model.underflowErrorAt fmt) ts.depth
            (fun i => (fiberWords X dim c i).toReal -
              (maxWord tm (fiberWords X dim c)).toReal))) + Model.unitRoundoffAt fmt)
      ((1 + Model.unitRoundoffAt fmt) * (Model.underflowErrorAt fmt /
          (1 - expSumErr (Model.unitRoundoffAt fmt) (Model.underflowErrorAt fmt) ts.depth
            (fun i => (fiberWords X dim c i).toReal -
              (maxWord tm (fiberWords X dim c)).toReal))) + Model.underflowErrorAt fmt) := by
  rw [softmax_real_apply]
  simp only [fiber_map_toReal]
  exact softmaxWord_error hfmt tm ts ht b _ hd hA hs _ h

/-- **A reciprocal softmax kernel's entry against TorchLean's softmax.** Under
`softmax_tensor_error`'s premises with the entry `softmaxRecipWord` finite, it approximates entry
`c` of TorchLean's `Tensor.softmax (Tensor.map Model.toReal X) dim` with
`softmaxRecipWord_error`'s mixed error at the fiber through `c`. -/
theorem softmaxRecip_tensor_error (hfmt : fmt.isIEEE = true) {s : Shape}
    (X : Tensor (Model fmt) s) (dim : Fin s.rank) (c : s.Coord)
    (tm ts : ReductionTree (Fin (s.axisSize dim))) (ht : ts.leaves.Perm (List.finRange _))
    (b : Certified.Budget)
    (hd : ∀ i, (Model.sub (fiberWords X dim c i) (maxWord tm (fiberWords X dim c))).isFinite = true)
    (hA : expSumErr (Model.unitRoundoffAt fmt) (Model.underflowErrorAt fmt) ts.depth
      (fun i => (fiberWords X dim c i).toReal - (maxWord tm (fiberWords X dim c)).toReal) < 1)
    (hs : (ts.eval (fun a b => Model.add a b)
      (expTerm b (fiberWords X dim c) (maxWord tm (fiberWords X dim c)))).isFinite = true)
    (h : (softmaxRecipWord tm ts b (fiberWords X dim c)
      (Shape.Coord.axisEquiv dim (shape := s) c).1).isFinite = true) :
    MixedError (softmaxRecipWord tm ts b (fiberWords X dim c)
        (Shape.Coord.axisEquiv dim (shape := s) c).1).toReal
      ((Tensor.softmax (Tensor.map Model.toReal X) dim) c)
      ((1 + Model.unitRoundoffAt fmt) *
        (termErr (Model.unitRoundoffAt fmt)
            ((fiberWords X dim c (Shape.Coord.axisEquiv dim (shape := s) c).1).toReal -
              (maxWord tm (fiberWords X dim c)).toReal) +
          recipErr (Model.unitRoundoffAt fmt) (expSumErr (Model.unitRoundoffAt fmt)
            (Model.underflowErrorAt fmt) ts.depth
            (fun i => (fiberWords X dim c i).toReal - (maxWord tm (fiberWords X dim c)).toReal)) +
          termErr (Model.unitRoundoffAt fmt)
              ((fiberWords X dim c (Shape.Coord.axisEquiv dim (shape := s) c).1).toReal -
                (maxWord tm (fiberWords X dim c)).toReal) *
            recipErr (Model.unitRoundoffAt fmt) (expSumErr (Model.unitRoundoffAt fmt)
              (Model.underflowErrorAt fmt) ts.depth
              (fun i => (fiberWords X dim c i).toReal -
                (maxWord tm (fiberWords X dim c)).toReal))) +
        Model.unitRoundoffAt fmt)
      ((1 + Model.unitRoundoffAt fmt) *
        ((1 + recipErr (Model.unitRoundoffAt fmt) (expSumErr (Model.unitRoundoffAt fmt)
              (Model.underflowErrorAt fmt) ts.depth
              (fun i => (fiberWords X dim c i).toReal -
                (maxWord tm (fiberWords X dim c)).toReal))) *
            Model.underflowErrorAt fmt +
          (1 + termErr (Model.unitRoundoffAt fmt)
              ((fiberWords X dim c (Shape.Coord.axisEquiv dim (shape := s) c).1).toReal -
                (maxWord tm (fiberWords X dim c)).toReal)) *
            Model.underflowErrorAt fmt *
              Real.exp ((fiberWords X dim c (Shape.Coord.axisEquiv dim (shape := s) c).1).toReal -
                (maxWord tm (fiberWords X dim c)).toReal) +
          Model.underflowErrorAt fmt * Model.underflowErrorAt fmt) +
        Model.underflowErrorAt fmt) := by
  rw [softmax_real_apply]
  simp only [fiber_map_toReal]
  exact softmaxRecipWord_error hfmt tm ts ht b _ hd hA hs _ h

end MojoProof.Float
