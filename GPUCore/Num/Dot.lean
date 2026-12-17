module

public import GPUCore.Num.Order

/-!
# Inner products over the trees of GPUCore/Num/Order.lean: Jeannerod and Rump's `n · u`

The inner-product part of GPUCore/Num/Order.lean, moved here in round 102 without a
change of statement or name, with two theorems added in the same shift (B134 (b)), for every
format, every leaf type and every size. The leaves are
rounded products: a leaf valuation `v` within `u' · |p i| + η` of exact values `p` (the products
`p i = x i * y i`), summed by the trees `FTree fo ι` of GPUCore/Num/Rule.lean.

* `NumRule.errLe_cr_nearest_div`: every word meeting `cr .nearest` at a real `x` is within
  `u / (1 + u) · |x| + η` of `x`, with FloatLib's `unitRoundoffAt fo` and `underflowErrorAt fo`.
* `FTree.abs_sub_dot_le_chain` (Jeannerod and Rump's `n · u` for a chain; attribution unchecked
  against the paper): for every rule within `u' · |x| + η` (`NumRule.ErrLe`) with
  `(1 + u) · u' ≤ u` (`u, u', η ≥ 0`) that is nearest among its values (`NumRule.NearestLe`), every
  value `y` of a chain of `n` leaves within `u' · |p i| + η` of `p` satisfies
  `|y - Σ p| ≤ n · u · Σ |p| + (2n - 1) (1 + u') ^ (n - 1) · η`.
  `OrderSet.chainPerm_abs_sub_dot_le` is its nearest-even corollary at `u' = u / (1 + u)`, every
  chain in any order.
* `FTree.Yields.abs_sub_dot_le_tree`: the same at every two-operand tree whose additions are under
  such a rule, with `3 ^ D (1 + u') ^ D · η` at every `D` at or above its depth.
  `OrderSet.abs_sub_dot_le_tree` is its nearest-even corollary at every tree of every order set.
* `FTree.Yields.abs_sub_dot_le_tree_of_mul_le` (new in round 102, B134 (b)): the same at every
  tree of `n` leaves with `n · u ≤ 1`, with the smaller underflow term `(2n - 1) (1 + u') ^ D · η`
  (`2n - 1 ≤ 3 ^ D` at every tree); `OrderSet.abs_sub_dot_le_tree_of_mul_le` is its nearest-even
  corollary. Since round 102 both order-set corollaries are projections of one private helper,
  `OrderSet.dot_cr`, which holds their shared proof. The exact-leaf term `(n - 1) (1 + u) ^ D` is
  false for rounded leaves, each of which pays its own `η`
  (`GPUCore.Tests.Num.Order.not_dot_le_pred_b16`, binary16, two leaves).
* B134 (a), the `n · u` bound under `NumRule.ErrLe` at `u` itself (`u' = u`) with
  `NumRule.NearestLe` and `NumRule.KeepsPow2`, is false, for chains and trees: nearest-even
  binary16 and bfloat16 have all three properties at `u / (1 + u)`, and two leaves within
  `u / (1 + u)` of their exact values add to more than `2 · u · Σ |p| + 2 ^ 16 · η` from `Σ p`
  (`GPUCore.Tests.Num.Order.not_dot_le_errLe_b16`, `not_dot_le_errLe_bf16`). The bounds of this
  file take the leaves and the rule at `u'` with `(1 + u) · u' ≤ u`.
* `NumRule.KeepsPow2`: the rule leaves every power of two in range unchanged
  (`NumRule.keepsPow2_of_grid`, `NumRule.keepsPow2_cr`); with `NumRule.NearestLe` it gives
  `|fl(t) - t| ≤ |t| - ufp(t)` (`NumRule.abs_sub_le_sub_ufp`). The `n · u` proofs do not use it.

The helpers `abs_sum_map_le`, `chain_append_singleton`, `yields_chain_met` and
`yields_met_of_two_le` stay in GPUCore/Num/Order.lean, which uses them too; they are public since
round 102, private before. The file imports only
GPUCore/Num/Order.lean.
-/

@[expose] public section

namespace GPUCore.Num

open FloatLib.Floats.Formats.BinaryInterchange FloatLib.Floats.Formats.Flocq
open FloatLib.Numerics (binaryRadix)

variable {fo : FloatFormat} {ι : Type}

/-- **Nearest-even rounding errs by at most `u / (1 + u)` times the value, plus `η`**: for every
format, every word meeting `cr .nearest` at a real `x` is within
`u / (1 + u) · |x| + η` of `x`, with FloatLib's `unitRoundoffAt fo` and `underflowErrorAt fo`. In
the normal range this is `Model.one_add_mul_abs_roundAt_sub_le`; below it half an ulp is `η`
(`Model.halfUlpAt_eq_of_abs_lt_minNormalAt`). -/
theorem NumRule.errLe_cr_nearest_div :
    (NumRule.cr .nearest : NumRule fo).ErrLe
      (Model.unitRoundoffAt fo / (1 + Model.unitRoundoffAt fo)) (Model.underflowErrorAt fo) := by
  intro x w hw
  rw [hw.2]
  have hu := Model.unitRoundoffAt_pos fo
  have hη := Model.underflowErrorAt_pos fo
  have h0 : 0 ≤ Model.unitRoundoffAt fo / (1 + Model.unitRoundoffAt fo) * |x| := by positivity
  by_cases hn : Model.minNormalAt fo ≤ |x|
  · have h := Model.one_add_mul_abs_roundAt_sub_le fo hn
    have h1 : |Model.roundAt fo x .nearest - x| ≤
        Model.unitRoundoffAt fo / (1 + Model.unitRoundoffAt fo) * |x| := by
      rw [div_mul_eq_mul_div, le_div_iff₀ (by linarith)]
      linarith [h]
    linarith
  · have h := Model.abs_roundAt_sub_le fo x
    rw [Model.halfUlpAt_eq_of_abs_lt_minNormalAt fo (not_le.1 hn)] at h
    linarith

/-- One step of the `n · u` chain bound for rounded leaves, over the reals: the running error
`a' - S` within `m · u · A + C · η` over `m ≥ 1` leaves with `|S| ≤ A`, the next leaf `x` within
`u' · |X| + η` of its exact value `X`, the addition's error within `u' · |a' + x| + η`, and, unless
`m = 1`, within `|x|`, with `(1 + u) · u' ≤ u`. -/
private theorem dot_step {u u' η m C A S a' x X y : ℝ} (hu : 0 ≤ u) (hu' : 0 ≤ u')
    (huu : (1 + u) * u' ≤ u) (hη : 0 ≤ η) (hm : 1 ≤ m) (hC : 0 ≤ C) (hSA : |S| ≤ A)
    (he : |a' - S| ≤ m * u * A + C * η) (hx : |x - X| ≤ u' * |X| + η)
    (hδ : |y - (a' + x)| ≤ u' * |a' + x| + η) (hn : m = 1 ∨ |y - (a' + x)| ≤ |x|) :
    |y - (S + X)| ≤ (m + 1) * u * (A + |X|) + ((1 + u') * C + 2 + u') * η := by
  have htri : |y - (S + X)| ≤ |a' - S| + |x - X| + |y - (a' + x)| := by
    have h1 := abs_add_le (a' - S) (x - X)
    have h2 := abs_add_le (a' - S + (x - X)) (y - (a' + x))
    rw [show a' - S + (x - X) + (y - (a' + x)) = y - (S + X) by ring] at h2
    linarith
  have hP := abs_nonneg X
  have hE := abs_nonneg (a' - S)
  have he0 := abs_nonneg (x - X)
  have hA : 0 ≤ A := (abs_nonneg S).trans hSA
  have huu' : u' ≤ u := by nlinarith [mul_nonneg hu hu']
  have hCη : 0 ≤ C * η := mul_nonneg hC hη
  have hu'Cη : 0 ≤ u' * (C * η) := mul_nonneg hu' hCη
  have hu'η : 0 ≤ u' * η := mul_nonneg hu' hη
  have hsq : u' * u' ≤ u * u' := mul_le_mul_of_nonneg_right huu' hu'
  by_cases hc : m ≠ 1 ∧ |X| * (1 + 2 * u' - (m + 1) * u) ≤ u * A
  · have hd := hn.resolve_left hc.1
    have hxle : |x| ≤ |X| + |x - X| := by
      have := abs_add_le X (x - X)
      rwa [show X + (x - X) = x by ring] at this
    have h2 := hc.2
    nlinarith
  · have hmain : A * (m * u * u' + u' - u) ≤ |X| * ((m + 1) * u - 2 * u' - u' ^ 2) := by
      by_cases hm1 : m = 1
      · subst hm1
        have k1 : A * (1 * u * u' + u' - u) ≤ 0 :=
          mul_nonpos_of_nonneg_of_nonpos hA (by linarith)
        have k2 : 0 ≤ |X| * ((1 + 1) * u - 2 * u' - u' ^ 2) :=
          mul_nonneg hP (by nlinarith [sq_nonneg u'])
        linarith
      · have hlt : u * A < |X| * (1 + 2 * u' - (m + 1) * u) := by
          by_contra h
          exact hc ⟨hm1, not_lt.1 h⟩
        have k1 : A * (m * u * u' + u' - u) ≤ A * ((m - 1) * u * u') :=
          mul_le_mul_of_nonneg_left (by linarith) hA
        have k2 : (m - 1) * u' * (u * A) ≤ (m - 1) * u' * (|X| * (1 + 2 * u' - (m + 1) * u)) :=
          mul_le_mul_of_nonneg_left hlt.le (mul_nonneg (by linarith) hu')
        have f1 : (m + 1) * (u * u') ≤ (m + 1) * (u - u') :=
          mul_le_mul_of_nonneg_left (by linarith) (by linarith)
        have f2 : (m ^ 2 + m) * (u' * u') ≤ (m ^ 2 + m) * (u * u') :=
          mul_le_mul_of_nonneg_left hsq (by positivity)
        have f3 : 0 ≤ (m ^ 2 - m + 1) * (u' * u') :=
          mul_nonneg (by nlinarith [sq_nonneg (m - 1)]) (mul_self_nonneg u')
        have k3 : (m - 1) * u' * (1 + 2 * u' - (m + 1) * u) ≤ (m + 1) * u - 2 * u' - u' ^ 2 := by
          linarith
        have k4 := mul_le_mul_of_nonneg_left k3 hP
        linarith
    have habs : |a' + x| ≤ A + |a' - S| + |X| + |x - X| := by
      have h1 := abs_add_le (S + X) (a' - S + (x - X))
      have h2 := abs_add_le S X
      have h3 := abs_add_le (a' - S) (x - X)
      rw [show S + X + (a' - S + (x - X)) = a' + x by ring] at h1
      linarith
    have hd : |y - (a' + x)| ≤ u' * (A + |a' - S| + |X| + |x - X|) + η :=
      hδ.trans (by gcongr)
    have h1 : |a' - S| * (1 + u') ≤ (m * u * A + C * η) * (1 + u') :=
      mul_le_mul_of_nonneg_right he (by linarith)
    have h2 : |x - X| * (1 + u') ≤ (u' * |X| + η) * (1 + u') :=
      mul_le_mul_of_nonneg_right hx (by linarith)
    nlinarith

/-- **Jeannerod and Rump's `n · u` for a chain of rounded leaves** (an inner product evaluated
left to right; attribution unchecked against the paper): for every format, every rule `r` whose
words err by at most `u' · |x| + η` (`NumRule.ErrLe`) with `(1 + u) · u' ≤ u` (`u, u', η ≥ 0`;
nearest-even meets it at `u' = u / (1 + u)`, `NumRule.errLe_cr_nearest_div`) and are nearest among
its values (`NumRule.NearestLe`), every leaf valuation `v` within `u' · |p i| + η` of exact values
`p` (the rounded products of `p i = x i * y i`), every leaf `a`, leaf list `bs` and value `y` that
the chain `FTree.chain r a bs` yields, with `n = bs.length + 1` leaves,
`|y - Σ p| ≤ n · u · Σ |p| + (2n - 1) (1 + u') ^ (n - 1) · η`. Each step adds a leaf `x` of exact
value `X` to a running value `a'` over `m` leaves of absolute sum `A`: when
`|X| (1 + 2u' - (m + 1) u) ≤ u A` the addition errs by at most `|x|`, since `a'` is a value of `r`
(`m ≥ 2`); otherwise, and at `m = 1`, by `ErrLe`. -/
theorem FTree.abs_sub_dot_le_chain {r : NumRule fo} {u u' η : ℝ} (hu : 0 ≤ u) (hu' : 0 ≤ u')
    (huu : (1 + u) * u' ≤ u) (hη : 0 ≤ η) (hr : r.ErrLe u' η) (hn : r.NearestLe)
    (v p : ι → ℝ) (hv : ∀ i, |v i - p i| ≤ u' * |p i| + η) (a : ι) (bs : List ι) {y : ℝ}
    (hy : (FTree.chain r a bs).Yields v y) :
    |y - ((a :: bs).map p).sum| ≤
      ((bs.length : ℝ) + 1) * u * ((a :: bs).map fun i => |p i|).sum +
        (2 * (bs.length : ℝ) + 1) * (1 + u') ^ bs.length * η := by
  have huu' : u' ≤ u := by nlinarith [mul_nonneg hu hu']
  induction bs using List.reverseRecOn generalizing y with
  | nil =>
    simp only [FTree.chain, List.foldl_nil] at hy
    cases hy
    have h1 := hv a
    have h2 : u' * |p a| ≤ u * |p a| := mul_le_mul_of_nonneg_right huu' (abs_nonneg _)
    simp only [List.map_cons, List.map_nil, List.sum_cons, List.sum_nil, add_zero,
      List.length_nil, Nat.cast_zero, zero_add, one_mul, mul_zero, pow_zero, mul_one]
    linarith
  | append_singleton bs b ih =>
    rw [chain_append_singleton] at hy
    cases hy with
    | @add _ _ _ a' b' w ha' hb' hw =>
    cases hb'
    have hlen : ((bs ++ [b]).length : ℝ) = (bs.length : ℝ) + 1 := by simp
    have hsum : ((a :: (bs ++ [b])).map p).sum = ((a :: bs).map p).sum + p b := by
      simp [List.sum_append, add_assoc]
    have habs : ((a :: (bs ++ [b])).map fun i => |p i|).sum =
        ((a :: bs).map fun i => |p i|).sum + |p b| := by
      simp [List.sum_append, add_assoc]
    rw [hlen, hsum, habs, List.length_append, List.length_singleton, pow_succ]
    have hL := Nat.cast_nonneg (α := ℝ) bs.length
    have hpow : 1 ≤ (1 + u') ^ bs.length := one_le_pow₀ (by linarith)
    have hstep := dot_step hu hu' huu hη (m := (bs.length : ℝ) + 1) (by linarith)
      (C := (2 * (bs.length : ℝ) + 1) * (1 + u') ^ bs.length) (by positivity)
      (abs_sum_map_le _ _) (ih ha') (hv b) (hr _ _ hw) (by
        by_cases hb : bs = []
        · exact Or.inl (by simp [hb])
        · obtain ⟨x', w', hw', rfl⟩ := yields_chain_met ha' hb
          exact Or.inr (by simpa using hn _ _ w w' hw hw'))
    refine hstep.trans (add_le_add le_rfl (mul_le_mul_of_nonneg_right ?_ hη))
    nlinarith [mul_le_mul_of_nonneg_left hpow hu']

/-- **The `n · u` chain corollary** (Jeannerod and Rump's inner-product bound, left to right in
any order; attribution unchecked against the paper): for every format, every leaf list `xs`,
every leaf valuation `v` within `u / (1 + u) · |p i| + η` of exact values `p` (for example words
meeting `cr .nearest` at the products, `NumRule.errLe_cr_nearest_div`) and every chain of `xs` in
any order under nearest-even additions, the error is at most
`n · u · Σ |p| + (2n - 1) (1 + u / (1 + u)) ^ (n - 1) · η` with `n = xs.length` and FloatLib's
`unitRoundoffAt fo` and `underflowErrorAt fo` (`FTree.abs_sub_dot_le_chain`). -/
theorem OrderSet.chainPerm_abs_sub_dot_le (xs : List ι) (v p : ι → ℝ)
    (hv : ∀ i, |v i - p i| ≤ Model.unitRoundoffAt fo / (1 + Model.unitRoundoffAt fo) * |p i| +
      Model.underflowErrorAt fo) {t : FTree fo ι}
    (ht : t ∈ (chainPerm (.cr .nearest) xs).trees) {y : ℝ} (hy : t.Yields v y) :
    |y - (xs.map p).sum| ≤
      (xs.length : ℝ) * Model.unitRoundoffAt fo * (xs.map fun i => |p i|).sum +
        (2 * (xs.length : ℝ) - 1) *
          (1 + Model.unitRoundoffAt fo / (1 + Model.unitRoundoffAt fo)) ^ (xs.length - 1) *
            Model.underflowErrorAt fo := by
  obtain ⟨a, bs, hp, rfl⟩ := ht
  have hu := Model.unitRoundoffAt_pos fo
  have h := FTree.abs_sub_dot_le_chain hu.le (by positivity)
    (by rw [mul_div_cancel₀ _ (by linarith)]) (Model.underflowErrorAt_pos fo).le
    NumRule.errLe_cr_nearest_div NumRule.nearestLe_cr_nearest v p hv a bs hy
  rw [← (hp.map p).sum_eq, ← (hp.map fun i => |p i|).sum_eq, ← hp.length_eq]
  simp only [List.length_cons, Nat.cast_add, Nat.cast_one, Nat.add_sub_cancel]
  rw [show 2 * ((bs.length : ℝ) + 1) - 1 = 2 * (bs.length : ℝ) + 1 by ring]
  exact h

/-! ### The `n · u` bound for rounded leaves at every tree -/

/-- A two-operand tree of fewer than two leaves is a leaf: it has one leaf `i` and yields only
`v i`. -/
private theorem yields_leaf_of_lt_two {P : NumRule fo → Prop} {v : ι → ℝ} {t : FTree fo ι}
    {y : ℝ} (hy : t.Yields v y) (ht : t.AddsBy P) (h2 : ¬ 2 ≤ t.leaves.length) :
    ∃ i, t.leaves = [i] ∧ y = v i := by
  cases hy with
  | fused => cases ht
  | leaf i => exact ⟨i, rfl, rfl⟩
  | add w hl hr hw =>
    cases ht with
    | add _ hAl hAr =>
      have := hAl.depth_lt
      have := hAr.depth_lt
      simp only [FTree.leaves, List.length_append] at h2
      omega

/-- `dot_step` with the underflow coefficient `3 (1 + u') K` at `K ≥ 1`. -/
private theorem dot_leaf {u u' η m K A S a' x X y : ℝ} (hu : 0 ≤ u) (hu' : 0 ≤ u')
    (huu : (1 + u) * u' ≤ u) (hη : 0 ≤ η) (hm : 1 ≤ m) (hK : 1 ≤ K) (hSA : |S| ≤ A)
    (he : |a' - S| ≤ m * u * A + K * η) (hx : |x - X| ≤ u' * |X| + η)
    (hδ : |y - (a' + x)| ≤ u' * |a' + x| + η) (hn : m = 1 ∨ |y - (a' + x)| ≤ |x|) :
    |y - (S + X)| ≤ (m + 1) * u * (A + |X|) + 3 * (1 + u') * K * η := by
  refine (dot_step hu hu' huu hη hm (by linarith) hSA he hx hδ hn).trans (add_le_add le_rfl ?_)
  have h1 : 0 ≤ (K - 1) * η := mul_nonneg (by linarith) hη
  have h2 : 0 ≤ u' * ((K - 1) * η) := mul_nonneg hu' h1
  have h3 : 0 ≤ u' * η := mul_nonneg hu' hη
  linarith

/-- One node of the `n · u` tree bound for rounded leaves whose two subtrees have two leaves or
more, over the reals: the subtrees' errors within `Nl · u · Al + K · η` and `Nr · u · Ar + K · η`
(`K ≥ 1`), and the addition's error within `u' · |a + b| + η` with `(1 + u) · u' ≤ u`, within
`|b|` and within `|a|` (each subtree's value is a value of the rule). When `(Nl - Nr) · u > 1`
the left subtree pays the right one's value `|b|` (and the mirror case); otherwise `ErrLe` gives
the bound, since then `u' (1 + Nl · u) ≤ Nr · u` and `u' (1 + Nr · u) ≤ Nl · u`. -/
private theorem dot_node {u u' η Nl Nr K Al Ar Sl Sr a b y : ℝ} (hu : 0 ≤ u) (hu' : 0 ≤ u')
    (huu : (1 + u) * u' ≤ u) (hη : 0 ≤ η) (hK : 1 ≤ K) (hNl : 2 ≤ Nl) (hNr : 2 ≤ Nr)
    (hSl : |Sl| ≤ Al) (hSr : |Sr| ≤ Ar)
    (el : |a - Sl| ≤ Nl * u * Al + K * η) (er : |b - Sr| ≤ Nr * u * Ar + K * η)
    (hE : |y - (a + b)| ≤ u' * |a + b| + η) (hNa : |y - (a + b)| ≤ |b|)
    (hNb : |y - (a + b)| ≤ |a|) :
    |y - (Sl + Sr)| ≤ (Nl + Nr) * u * (Al + Ar) + 3 * (1 + u') * K * η := by
  have htri : |y - (Sl + Sr)| ≤ |a - Sl| + |b - Sr| + |y - (a + b)| := by
    have h1 := abs_add_le (a - Sl + (b - Sr)) (y - (a + b))
    have h2 := abs_add_le (a - Sl) (b - Sr)
    rw [show a - Sl + (b - Sr) + (y - (a + b)) = y - (Sl + Sr) by ring] at h1
    linarith
  have hAl : 0 ≤ Al := (abs_nonneg Sl).trans hSl
  have hAr : 0 ≤ Ar := (abs_nonneg Sr).trans hSr
  have hKη : 0 ≤ (K - 1) * η := mul_nonneg (by linarith) hη
  have hu'Kη : 0 ≤ u' * (K * η) := mul_nonneg hu' (mul_nonneg (by linarith) hη)
  have hal : |a| ≤ Al + |a - Sl| := by
    have := abs_add_le Sl (a - Sl)
    rw [show Sl + (a - Sl) = a by ring] at this
    linarith
  have hbr : |b| ≤ Ar + |b - Sr| := by
    have := abs_add_le Sr (b - Sr)
    rw [show Sr + (b - Sr) = b by ring] at this
    linarith
  by_cases hlr : 1 < (Nl - Nr) * u
  · have hm : Ar * (1 - (Nl - Nr) * u) ≤ 0 := mul_nonpos_of_nonneg_of_nonpos hAr (by linarith)
    have hA : 0 ≤ Nr * u * Al := mul_nonneg (mul_nonneg (by linarith) hu) hAl
    linarith
  by_cases hrl : 1 < (Nr - Nl) * u
  · have hm : Al * (1 - (Nr - Nl) * u) ≤ 0 := mul_nonpos_of_nonneg_of_nonpos hAl (by linarith)
    have hA : 0 ≤ Nl * u * Ar := mul_nonneg (mul_nonneg (by linarith) hu) hAr
    linarith
  have fl : u' * (1 + Nl * u) ≤ Nr * u := by
    have h1 : u' * (1 + Nl * u) ≤ u' * (2 + Nr * u) :=
      mul_le_mul_of_nonneg_left (by linarith) hu'
    have h2 : u' * (2 + Nr * u) ≤ u' * (Nr + Nr * u) :=
      mul_le_mul_of_nonneg_left (by linarith) hu'
    have h3 : Nr * ((1 + u) * u') ≤ Nr * u := mul_le_mul_of_nonneg_left huu (by linarith)
    linarith
  have fr : u' * (1 + Nr * u) ≤ Nl * u := by
    have h1 : u' * (1 + Nr * u) ≤ u' * (2 + Nl * u) :=
      mul_le_mul_of_nonneg_left (by linarith) hu'
    have h2 : u' * (2 + Nl * u) ≤ u' * (Nl + Nl * u) :=
      mul_le_mul_of_nonneg_left (by linarith) hu'
    have h3 : Nl * ((1 + u) * u') ≤ Nl * u := mul_le_mul_of_nonneg_left huu (by linarith)
    linarith
  have hab : |a + b| ≤ Al + |a - Sl| + Ar + |b - Sr| := (abs_add_le a b).trans (by linarith)
  have hd : |y - (a + b)| ≤ u' * (Al + |a - Sl| + Ar + |b - Sr|) + η := hE.trans (by gcongr)
  have h1 : |a - Sl| * (1 + u') ≤ (Nl * u * Al + K * η) * (1 + u') :=
    mul_le_mul_of_nonneg_right el (by linarith)
  have h2 : |b - Sr| * (1 + u') ≤ (Nr * u * Ar + K * η) * (1 + u') :=
    mul_le_mul_of_nonneg_right er (by linarith)
  have g1 := mul_le_mul_of_nonneg_right fl hAl
  have g2 := mul_le_mul_of_nonneg_right fr hAr
  linarith

/-- **Jeannerod and Rump's `n · u` for every tree of rounded leaves** (an inner product summed in
any order; attribution unchecked against the paper): for every format, every rule `r` whose
words err by at most `u' · |x| + η` (`NumRule.ErrLe`) with `(1 + u) · u' ≤ u` (`u, u', η ≥ 0`;
nearest-even meets it at `u' = u / (1 + u)`, `NumRule.errLe_cr_nearest_div`) and are nearest among
its values (`NumRule.NearestLe`), every leaf valuation `v` within `u' · |p i| + η` of exact values
`p` (the rounded products of `p i = x i * y i`), every two-operand tree each of whose additions
is under `r`, every value `y` it yields and every `D` at or above its depth, with `n` leaves,
`|y - Σ p| ≤ n · u · Σ |p| + 3 ^ D (1 + u') ^ D · η`. At a node with a single leaf on one side
the chain step applies (the other side's value is a value of `r` when it has two leaves or more);
at a node of two subtrees of `Nl, Nr ≥ 2` leaves, `ErrLe` gives the bound when
`|Nl - Nr| · u ≤ 1`, and otherwise the error is at most the value of the subtree of fewer leaves.
The underflow term is coarser than the chain's `(2n - 1) (1 + u') ^ (n - 1) · η`
(`FTree.abs_sub_dot_le_chain`). -/
theorem FTree.Yields.abs_sub_dot_le_tree {r : NumRule fo} {u u' η : ℝ} (hu : 0 ≤ u)
    (hu' : 0 ≤ u') (huu : (1 + u) * u' ≤ u) (hη : 0 ≤ η) (hr : r.ErrLe u' η) (hn : r.NearestLe)
    {v p : ι → ℝ} (hv : ∀ i, |v i - p i| ≤ u' * |p i| + η) {t : FTree fo ι} {y : ℝ}
    (hy : t.Yields v y) (ht : t.AddsBy (· = r)) {D : ℕ} (hD : t.depth ≤ D) :
    |y - (t.leaves.map p).sum| ≤
      (t.leaves.length : ℝ) * u * (t.leaves.map fun i => |p i|).sum +
        3 ^ D * (1 + u') ^ D * η := by
  have huu' : u' ≤ u := by nlinarith [mul_nonneg hu hu']
  induction hy generalizing D with
  | fused => cases ht
  | leaf i =>
    have h1 := hv i
    have h2 : u' * |p i| ≤ u * |p i| := mul_le_mul_of_nonneg_right huu' (abs_nonneg _)
    have h3 : (1 : ℝ) ≤ 3 ^ D * (1 + u') ^ D :=
      one_le_mul_of_one_le_of_one_le (one_le_pow₀ (by norm_num)) (one_le_pow₀ (by linarith))
    have h4 := mul_le_mul_of_nonneg_right h3 hη
    simp only [FTree.leaves, List.map_cons, List.map_nil, List.sum_cons, List.sum_nil, add_zero,
      List.length_singleton, Nat.cast_one, one_mul]
    linarith
  | @add r' l r'' a b w hl hr' hw ihl ihr =>
    cases ht with | add hP hAl hAr => ?_
    obtain rfl : r' = r := hP
    simp only [FTree.depth] at hD
    obtain ⟨D', rfl⟩ : ∃ D', D = D' + 1 := ⟨D - 1, by omega⟩
    have el := ihl hAl (D := D') (by omega)
    have er := ihr hAr (D := D') (by omega)
    have hK : (1 : ℝ) ≤ 3 ^ D' * (1 + u') ^ D' :=
      one_le_mul_of_one_le_of_one_le (one_le_pow₀ (by norm_num)) (one_le_pow₀ (by linarith))
    have hE := hr _ _ hw
    have hpow : (3 : ℝ) ^ (D' + 1) * (1 + u') ^ (D' + 1) =
        3 * (1 + u') * (3 ^ D' * (1 + u') ^ D') := by ring
    have hNa : 2 ≤ l.leaves.length → |w.toReal - (a + b)| ≤ |b| := fun h2 => by
      obtain ⟨x', w', hw', rfl⟩ := yields_met_of_two_le hl hAl h2
      simpa using hn _ _ w w' hw hw'
    have hNb : 2 ≤ r''.leaves.length → |w.toReal - (a + b)| ≤ |a| := fun h2 => by
      obtain ⟨x', w', hw', rfl⟩ := yields_met_of_two_le hr' hAr h2
      simpa using hn _ _ w w' hw hw'
    have nl := hAl.depth_lt
    have nr := hAr.depth_lt
    simp only [FTree.leaves, List.map_append, List.sum_append, List.length_append, Nat.cast_add]
    rw [hpow]
    by_cases hl2 : 2 ≤ l.leaves.length
    · by_cases hr2 : 2 ≤ r''.leaves.length
      · exact dot_node hu hu' huu hη hK (by exact_mod_cast hl2) (by exact_mod_cast hr2)
          (abs_sum_map_le _ _) (abs_sum_map_le _ _) el er hE (hNa hl2) (hNb hr2)
      · obtain ⟨j, hj, rfl⟩ := yields_leaf_of_lt_two hr' hAr hr2
        rw [hj]
        simp only [List.map_cons, List.map_nil, List.sum_cons, List.sum_nil, add_zero,
          List.length_singleton, Nat.cast_one]
        exact dot_leaf hu hu' huu hη (by exact_mod_cast (by omega : 1 ≤ l.leaves.length)) hK
          (abs_sum_map_le _ _) el (hv j) hE (Or.inr (hNa hl2))
    · obtain ⟨i, hi, rfl⟩ := yields_leaf_of_lt_two hl hAl hl2
      rw [hi]
      simp only [List.map_cons, List.map_nil, List.sum_cons, List.sum_nil, add_zero,
        List.length_singleton, Nat.cast_one]
      have hδ : |w.toReal - (b + v i)| ≤ u' * |b + v i| + η := by rw [add_comm b]; exact hE
      have h := dot_leaf hu hu' huu hη (m := (r''.leaves.length : ℝ))
        (by exact_mod_cast (by omega : 1 ≤ r''.leaves.length)) hK (abs_sum_map_le _ _) er (hv i)
        hδ (by
          by_cases hr2 : 2 ≤ r''.leaves.length
          · exact Or.inr (by rw [add_comm b]; exact hNb hr2)
          · exact Or.inl (by exact_mod_cast (by omega : r''.leaves.length = 1)))
      convert h using 1
      · rw [add_comm (p i)]
      · ring

/-! ### The underflow term `(2n - 1) (1 + u') ^ D` at every tree of `n · u ≤ 1` (B134 (b)) -/

/-- The node of `FTree.Yields.abs_sub_dot_le_tree_of_mul_le` whose two subtrees have two leaves or
more, over the reals: the subtrees' errors within `Nl · u · Al + Kl · η` and `Nr · u · Ar + Kr · η`
(`Kl, Kr ≥ 0`), the addition's error within `u' · |a + b| + η` with `(1 + u) · u' ≤ u`, and
`|Nl - Nr| · u ≤ 1`, so that `u' (1 + Nl · u) ≤ Nr · u` and `u' (1 + Nr · u) ≤ Nl · u`: the
underflow coefficients add, times `1 + u'`, plus one. -/
private theorem dot_node_errLe {u u' η Nl Nr Kl Kr Al Ar Sl Sr a b y : ℝ}
    (hu' : 0 ≤ u') (huu : (1 + u) * u' ≤ u) (hNl : 2 ≤ Nl) (hNr : 2 ≤ Nr)
    (hlr : (Nl - Nr) * u ≤ 1) (hrl : (Nr - Nl) * u ≤ 1) (hSl : |Sl| ≤ Al) (hSr : |Sr| ≤ Ar)
    (el : |a - Sl| ≤ Nl * u * Al + Kl * η) (er : |b - Sr| ≤ Nr * u * Ar + Kr * η)
    (hE : |y - (a + b)| ≤ u' * |a + b| + η) :
    |y - (Sl + Sr)| ≤ (Nl + Nr) * u * (Al + Ar) + ((1 + u') * (Kl + Kr) + 1) * η := by
  have htri : |y - (Sl + Sr)| ≤ |a - Sl| + |b - Sr| + |y - (a + b)| := by
    have h1 := abs_add_le (a - Sl + (b - Sr)) (y - (a + b))
    have h2 := abs_add_le (a - Sl) (b - Sr)
    rw [show a - Sl + (b - Sr) + (y - (a + b)) = y - (Sl + Sr) by ring] at h1
    linarith
  have hAl : 0 ≤ Al := (abs_nonneg Sl).trans hSl
  have hAr : 0 ≤ Ar := (abs_nonneg Sr).trans hSr
  have hal : |a| ≤ Al + |a - Sl| := by
    have := abs_add_le Sl (a - Sl)
    rw [show Sl + (a - Sl) = a by ring] at this
    linarith
  have hbr : |b| ≤ Ar + |b - Sr| := by
    have := abs_add_le Sr (b - Sr)
    rw [show Sr + (b - Sr) = b by ring] at this
    linarith
  have fl : u' * (1 + Nl * u) ≤ Nr * u := by
    have h1 : u' * (1 + Nl * u) ≤ u' * (2 + Nr * u) :=
      mul_le_mul_of_nonneg_left (by linarith) hu'
    have h2 : u' * (2 + Nr * u) ≤ u' * (Nr + Nr * u) :=
      mul_le_mul_of_nonneg_left (by linarith) hu'
    have h3 : Nr * ((1 + u) * u') ≤ Nr * u := mul_le_mul_of_nonneg_left huu (by linarith)
    linarith
  have fr : u' * (1 + Nr * u) ≤ Nl * u := by
    have h1 : u' * (1 + Nr * u) ≤ u' * (2 + Nl * u) :=
      mul_le_mul_of_nonneg_left (by linarith) hu'
    have h2 : u' * (2 + Nl * u) ≤ u' * (Nl + Nl * u) :=
      mul_le_mul_of_nonneg_left (by linarith) hu'
    have h3 : Nl * ((1 + u) * u') ≤ Nl * u := mul_le_mul_of_nonneg_left huu (by linarith)
    linarith
  have hab : |a + b| ≤ Al + |a - Sl| + Ar + |b - Sr| := (abs_add_le a b).trans (by linarith)
  have hd : |y - (a + b)| ≤ u' * (Al + |a - Sl| + Ar + |b - Sr|) + η := hE.trans (by gcongr)
  have h1 : |a - Sl| * (1 + u') ≤ (Nl * u * Al + Kl * η) * (1 + u') :=
    mul_le_mul_of_nonneg_right el (by linarith)
  have h2 : |b - Sr| * (1 + u') ≤ (Nr * u * Ar + Kr * η) * (1 + u') :=
    mul_le_mul_of_nonneg_right er (by linarith)
  have g1 := mul_le_mul_of_nonneg_right fl hAl
  have g2 := mul_le_mul_of_nonneg_right fr hAr
  linarith

/-- **The `n · u` tree bound for rounded leaves with the underflow term `(2n - 1) (1 + u') ^ D`**
(B134 (b); Jeannerod and Rump's `n · u`, attribution unchecked against the paper): for every
format, every rule `r` whose words err by at most `u' · |x| + η` (`NumRule.ErrLe`) with
`(1 + u) · u' ≤ u` (`u, u', η ≥ 0`) and are nearest among its values (`NumRule.NearestLe`), every
leaf valuation `v` within `u' · |p i| + η` of exact values `p`, every two-operand tree each of
whose additions is under `r`, with `n` leaves and `n · u ≤ 1`, every value `y` it yields and every
`D` at or above its depth, `|y - Σ p| ≤ n · u · Σ |p| + (2n - 1) (1 + u') ^ D · η`. Under
`n · u ≤ 1` no node has subtrees whose leaf counts differ by more than `1 / u`, so `ErrLe` bounds
every node of two subtrees of two leaves or more and no subtree's error is paid twice; a node
with a single leaf on one side is the chain step. Beside `FTree.Yields.abs_sub_dot_le_tree`
(`3 ^ D (1 + u') ^ D`, no premise on `n`): `2n - 1 ≤ 3 ^ D` at every depth `D ≥ log₂ n`. -/
theorem FTree.Yields.abs_sub_dot_le_tree_of_mul_le {r : NumRule fo} {u u' η : ℝ} (hu : 0 ≤ u)
    (hu' : 0 ≤ u') (huu : (1 + u) * u' ≤ u) (hη : 0 ≤ η) (hr : r.ErrLe u' η) (hn : r.NearestLe)
    {v p : ι → ℝ} (hv : ∀ i, |v i - p i| ≤ u' * |p i| + η) {t : FTree fo ι} {y : ℝ}
    (hy : t.Yields v y) (ht : t.AddsBy (· = r)) (hnu : (t.leaves.length : ℝ) * u ≤ 1) {D : ℕ}
    (hD : t.depth ≤ D) :
    |y - (t.leaves.map p).sum| ≤
      (t.leaves.length : ℝ) * u * (t.leaves.map fun i => |p i|).sum +
        (2 * (t.leaves.length : ℝ) - 1) * (1 + u') ^ D * η := by
  have huu' : u' ≤ u := by nlinarith [mul_nonneg hu hu']
  induction hy generalizing D with
  | fused => cases ht
  | leaf i =>
    have h1 := hv i
    have h2 : u' * |p i| ≤ u * |p i| := mul_le_mul_of_nonneg_right huu' (abs_nonneg _)
    have h3 : (1 : ℝ) ≤ (1 + u') ^ D := one_le_pow₀ (by linarith)
    have h4 := mul_le_mul_of_nonneg_right h3 hη
    simp only [FTree.leaves, List.map_cons, List.map_nil, List.sum_cons, List.sum_nil, add_zero,
      List.length_singleton, Nat.cast_one, one_mul]
    linarith
  | @add r' l r'' a b w hl hr' hw ihl ihr =>
    cases ht with | add hP hAl hAr => ?_
    obtain rfl : r' = r := hP
    simp only [FTree.depth] at hD
    obtain ⟨D', rfl⟩ : ∃ D', D = D' + 1 := ⟨D - 1, by omega⟩
    simp only [FTree.leaves, List.length_append, Nat.cast_add] at hnu
    have hlu0 := mul_nonneg (Nat.cast_nonneg (α := ℝ) l.leaves.length) hu
    have hru0 := mul_nonneg (Nat.cast_nonneg (α := ℝ) r''.leaves.length) hu
    have el := ihl hAl (by linarith) (D := D') (by omega)
    have er := ihr hAr (by linarith) (D := D') (by omega)
    have hE := hr _ _ hw
    have hNa : 2 ≤ l.leaves.length → |w.toReal - (a + b)| ≤ |b| := fun h2 => by
      obtain ⟨x', w', hw', rfl⟩ := yields_met_of_two_le hl hAl h2
      simpa using hn _ _ w w' hw hw'
    have hNb : 2 ≤ r''.leaves.length → |w.toReal - (a + b)| ≤ |a| := fun h2 => by
      obtain ⟨x', w', hw', rfl⟩ := yields_met_of_two_le hr' hAr h2
      simpa using hn _ _ w w' hw hw'
    have nl := hAl.depth_lt
    have nr := hAr.depth_lt
    have hl1 : (1 : ℝ) ≤ l.leaves.length := by exact_mod_cast (by omega : 1 ≤ l.leaves.length)
    have hr1 : (1 : ℝ) ≤ r''.leaves.length := by exact_mod_cast (by omega : 1 ≤ r''.leaves.length)
    have hP0 : 0 ≤ (1 + u') ^ D' := pow_nonneg (by linarith) _
    have hp1 : 1 ≤ (1 + u') * (1 + u') ^ D' := by
      rw [← pow_succ']; exact one_le_pow₀ (by linarith)
    have hp2 : 1 + u' ≤ (1 + u') * (1 + u') ^ D' :=
      le_mul_of_one_le_right (by linarith) (one_le_pow₀ (by linarith))
    have hCl : 0 ≤ (2 * (l.leaves.length : ℝ) - 1) * (1 + u') ^ D' :=
      mul_nonneg (by linarith) hP0
    have hCr : 0 ≤ (2 * (r''.leaves.length : ℝ) - 1) * (1 + u') ^ D' :=
      mul_nonneg (by linarith) hP0
    simp only [FTree.leaves, List.map_append, List.sum_append, List.length_append, Nat.cast_add]
    rw [pow_succ']
    by_cases hl2 : 2 ≤ l.leaves.length
    · by_cases hr2 : 2 ≤ r''.leaves.length
      · have h := dot_node_errLe hu' huu (by exact_mod_cast hl2) (by exact_mod_cast hr2)
          (by linarith) (by linarith) (abs_sum_map_le _ _) (abs_sum_map_le _ _) el er hE
        have hc : (1 + u') * ((2 * (l.leaves.length : ℝ) - 1) * (1 + u') ^ D' +
            (2 * (r''.leaves.length : ℝ) - 1) * (1 + u') ^ D') + 1 ≤
            (2 * ((l.leaves.length : ℝ) + r''.leaves.length) - 1) *
              ((1 + u') * (1 + u') ^ D') := by
          linarith
        linarith [mul_le_mul_of_nonneg_right hc hη]
      · obtain ⟨j, hj, rfl⟩ := yields_leaf_of_lt_two hr' hAr hr2
        rw [hj]
        simp only [List.map_cons, List.map_nil, List.sum_cons, List.sum_nil, add_zero,
          List.length_singleton, Nat.cast_one]
        have h := dot_step hu hu' huu hη hl1 hCl (abs_sum_map_le _ _) el (hv j) hE
          (Or.inr (hNa hl2))
        have hc : (1 + u') * ((2 * (l.leaves.length : ℝ) - 1) * (1 + u') ^ D') + 2 + u' ≤
            (2 * ((l.leaves.length : ℝ) + 1) - 1) * ((1 + u') * (1 + u') ^ D') := by
          linarith
        linarith [mul_le_mul_of_nonneg_right hc hη]
    · obtain ⟨i, hi, rfl⟩ := yields_leaf_of_lt_two hl hAl hl2
      rw [hi]
      simp only [List.map_cons, List.map_nil, List.sum_cons, List.sum_nil, add_zero,
        List.length_singleton, Nat.cast_one]
      have hδ : |w.toReal - (b + v i)| ≤ u' * |b + v i| + η := by rw [add_comm b]; exact hE
      have h := dot_step hu hu' huu hη hr1 hCr (abs_sum_map_le _ _) er (hv i) hδ (by
        by_cases hr2 : 2 ≤ r''.leaves.length
        · exact Or.inr (by rw [add_comm b]; exact hNb hr2)
        · exact Or.inl (by exact_mod_cast (by omega : r''.leaves.length = 1)))
      have hc : (1 + u') * ((2 * (r''.leaves.length : ℝ) - 1) * (1 + u') ^ D') + 2 + u' ≤
          (2 * (1 + (r''.leaves.length : ℝ)) - 1) * ((1 + u') * (1 + u') ^ D') := by
        linarith
      rw [add_comm (p i)]
      linarith [mul_le_mul_of_nonneg_right hc hη]

/-! ### Both tree bounds over an order set, at nearest-even -/

/-- The two tree bounds of a nearest-even tree of an order set, the shared proof of
`OrderSet.abs_sub_dot_le_tree` and `OrderSet.abs_sub_dot_le_tree_of_mul_le`: FloatLib's
`unitRoundoffAt fo` and `underflowErrorAt fo` with `u' = u / (1 + u)` meet the rule premises of
`FTree.Yields.abs_sub_dot_le_tree` and `FTree.Yields.abs_sub_dot_le_tree_of_mul_le`
(`NumRule.errLe_cr_nearest_div`, `NumRule.nearestLe_cr_nearest`), and a tree of `O` has `O`'s
leaves in some order (`OrderSet.once`). -/
private theorem OrderSet.dot_cr (O : OrderSet fo ι) (v p : ι → ℝ)
    (hv : ∀ i, |v i - p i| ≤ Model.unitRoundoffAt fo / (1 + Model.unitRoundoffAt fo) * |p i| +
      Model.underflowErrorAt fo) {t : FTree fo ι} (ht : t ∈ O.trees)
    (hr : t.AddsBy (· = .cr .nearest)) {y : ℝ} (hy : t.Yields v y) :
    |y - (O.leaves.map p).sum| ≤
        (O.leaves.length : ℝ) * Model.unitRoundoffAt fo * (O.leaves.map fun i => |p i|).sum +
          3 ^ O.depth * (1 + Model.unitRoundoffAt fo / (1 + Model.unitRoundoffAt fo)) ^ O.depth *
            Model.underflowErrorAt fo ∧
      ((O.leaves.length : ℝ) * Model.unitRoundoffAt fo ≤ 1 →
        |y - (O.leaves.map p).sum| ≤
          (O.leaves.length : ℝ) * Model.unitRoundoffAt fo * (O.leaves.map fun i => |p i|).sum +
            (2 * (O.leaves.length : ℝ) - 1) *
              (1 + Model.unitRoundoffAt fo / (1 + Model.unitRoundoffAt fo)) ^ O.depth *
                Model.underflowErrorAt fo) := by
  have hu := Model.unitRoundoffAt_pos fo
  have huu : (1 + Model.unitRoundoffAt fo) *
      (Model.unitRoundoffAt fo / (1 + Model.unitRoundoffAt fo)) ≤ Model.unitRoundoffAt fo := by
    rw [mul_div_cancel₀ _ (by linarith)]
  have hp := O.once t ht
  rw [← (hp.map p).sum_eq, ← (hp.map fun i => |p i|).sum_eq, ← hp.length_eq]
  exact ⟨hy.abs_sub_dot_le_tree hu.le (by positivity) huu (Model.underflowErrorAt_pos fo).le
      NumRule.errLe_cr_nearest_div NumRule.nearestLe_cr_nearest hv hr (O.depth_le t ht),
    fun hnu => hy.abs_sub_dot_le_tree_of_mul_le hu.le (by positivity) huu
      (Model.underflowErrorAt_pos fo).le NumRule.errLe_cr_nearest_div NumRule.nearestLe_cr_nearest
      hv hr hnu (O.depth_le t ht)⟩

/-- **The `n · u` tree bound over an order set** (Jeannerod and Rump's inner-product bound in any
order; attribution unchecked against the paper): for every format, every order set `O`, every
leaf valuation `v` within `u / (1 + u) · |p i| + η` of exact values `p` (for example words meeting
`cr .nearest` at the products, `NumRule.errLe_cr_nearest_div`) and every tree of `O` whose
additions are nearest-even, the error is at most
`n · u · Σ |p| + 3 ^ O.depth (1 + u / (1 + u)) ^ O.depth · η` over the `n` leaves of `O`, with
FloatLib's `unitRoundoffAt fo` and `underflowErrorAt fo` (`FTree.Yields.abs_sub_dot_le_tree`). -/
theorem OrderSet.abs_sub_dot_le_tree (O : OrderSet fo ι) (v p : ι → ℝ)
    (hv : ∀ i, |v i - p i| ≤ Model.unitRoundoffAt fo / (1 + Model.unitRoundoffAt fo) * |p i| +
      Model.underflowErrorAt fo) {t : FTree fo ι}
    (ht : t ∈ O.trees) (hr : t.AddsBy (· = .cr .nearest)) {y : ℝ} (hy : t.Yields v y) :
    |y - (O.leaves.map p).sum| ≤
      (O.leaves.length : ℝ) * Model.unitRoundoffAt fo * (O.leaves.map fun i => |p i|).sum +
        3 ^ O.depth * (1 + Model.unitRoundoffAt fo / (1 + Model.unitRoundoffAt fo)) ^ O.depth *
          Model.underflowErrorAt fo :=
  (O.dot_cr v p hv ht hr hy).1

/-- **The `(2n - 1)` tree bound over an order set** (B134 (b)): for every format, every order set
`O` of `n` leaves with `n · u ≤ 1` at FloatLib's `unitRoundoffAt fo`, every leaf valuation `v`
within `u / (1 + u) · |p i| + η` of exact values `p` (for example words meeting `cr .nearest` at
the products, `NumRule.errLe_cr_nearest_div`) and every tree of `O` whose additions are
nearest-even, the error is at most
`n · u · Σ |p| + (2n - 1) (1 + u / (1 + u)) ^ O.depth · η`, with FloatLib's `underflowErrorAt fo`
(`FTree.Yields.abs_sub_dot_le_tree_of_mul_le`). -/
theorem OrderSet.abs_sub_dot_le_tree_of_mul_le (O : OrderSet fo ι) (v p : ι → ℝ)
    (hv : ∀ i, |v i - p i| ≤ Model.unitRoundoffAt fo / (1 + Model.unitRoundoffAt fo) * |p i| +
      Model.underflowErrorAt fo) (hnu : (O.leaves.length : ℝ) * Model.unitRoundoffAt fo ≤ 1)
    {t : FTree fo ι} (ht : t ∈ O.trees) (hr : t.AddsBy (· = .cr .nearest)) {y : ℝ}
    (hy : t.Yields v y) :
    |y - (O.leaves.map p).sum| ≤
      (O.leaves.length : ℝ) * Model.unitRoundoffAt fo * (O.leaves.map fun i => |p i|).sum +
        (2 * (O.leaves.length : ℝ) - 1) *
          (1 + Model.unitRoundoffAt fo / (1 + Model.unitRoundoffAt fo)) ^ O.depth *
            Model.underflowErrorAt fo :=
  (O.dot_cr v p hv ht hr hy).2 hnu

/-- `r` leaves every power of two in range unchanged: for every `e` at or above the least
subnormal exponent, at every real `x` with `|x| = 2 ^ e` at most the largest finite value, some
word meets `r`, and its value is `x`. Jeannerod and Rump's `n·u` inner-product bound uses this
property of round-to-nearest besides its being nearest (attribution unchecked against the paper):
with `NumRule.NearestLe` it gives `|fl(t) - t| ≤ |t| - ufp(t)` (`NumRule.abs_sub_le_sub_ufp`). -/
def NumRule.KeepsPow2 (r : NumRule fo) : Prop :=
  ∀ (x : ℝ) (e : ℤ), |x| = 2 ^ e → fo.minSubnormalExponent ≤ e →
    |x| ≤ (Model.posMaxFinite fo).toReal → ∃ w : Model fo, r.Meets x w ∧ w.toReal = x

/-- A rule that fixes the grid and has a finite word at every value in range leaves every power
of two in range unchanged, in every format: `2 ^ e` and `-2 ^ e` are values of the format at every
`e` at or above the least subnormal exponent (`Model.genericFormat_bpow`). -/
theorem NumRule.keepsPow2_of_grid {r : NumRule fo} (hf : r.FixesGrid) (hm : r.MeetsGrid) :
    r.KeepsPow2 := by
  intro x e hx he hb
  have hg : GenericRepresentable binaryRadix (Model.fexpOf fo) x := by
    have h2 := Model.genericFormat_bpow fo he
    rw [bpow_binaryRadix] at h2
    rcases (abs_eq (by positivity : (0 : ℝ) ≤ 2 ^ e)).1 hx with h | h
    · rw [h]; exact h2
    · rw [h]; exact genericRepresentable_neg _ h2
  obtain ⟨w, -, hw⟩ := hm x hg hb
  exact ⟨w, hw, hf x w hg hw⟩

/-- **Correct rounding in every mode leaves every power of two in range unchanged**, in every
format, round-to-nearest-even among them. -/
theorem NumRule.keepsPow2_cr (m : Model.IEEERoundingMode) :
    (NumRule.cr m : NumRule fo).KeepsPow2 :=
  NumRule.keepsPow2_of_grid (NumRule.fixesGrid_cr m) (NumRule.meetsGrid_cr m)

/-- **A nearest rule that keeps the powers of two errs by at most `|t| - ufp(t)`**: for every
format, every rule nearest among its values (`NumRule.NearestLe`) that leaves every power of two
in range unchanged (`NumRule.KeepsPow2`), every nonzero real `t` whose unit in the first place
`ufp(t) = 2 ^ Int.log 2 |t|` is at or above the least subnormal and at most the largest finite
value, and every word `w` meeting the rule at `t`, `|w - t| ≤ |t| - ufp(t)`: the word of value
`ufp(t)` with the sign of `t` meets the rule and lies at that distance from `t`. -/
theorem NumRule.abs_sub_le_sub_ufp {r : NumRule fo} (hn : r.NearestLe) (hk : r.KeepsPow2)
    {t : ℝ} {w : Model fo} (hw : r.Meets t w) (ht : t ≠ 0)
    (he : fo.minSubnormalExponent ≤ Int.log 2 |t|)
    (hb : (2 : ℝ) ^ Int.log 2 |t| ≤ (Model.posMaxFinite fo).toReal) :
    |w.toReal - t| ≤ |t| - 2 ^ Int.log 2 |t| := by
  have hl : (2 : ℝ) ^ Int.log 2 |t| ≤ |t| := by
    have := Int.zpow_log_le_self (R := ℝ) (b := 2) (by norm_num) (abs_pos.mpr ht)
    push_cast at this
    exact this
  generalize Int.log 2 |t| = e at he hb hl ⊢
  have hp : (0 : ℝ) < 2 ^ e := by positivity
  rcases lt_or_gt_of_ne ht with hneg | hpos
  · have hx : |(-2 ^ e : ℝ)| = 2 ^ e := by rw [abs_neg, abs_of_pos hp]
    obtain ⟨w', hw', hv⟩ := hk _ e hx he (by rw [hx]; exact hb)
    have h := hn _ _ _ _ hw hw'
    rw [hv] at h
    have ht' := abs_of_neg hneg
    rw [abs_of_nonneg (by linarith : (0 : ℝ) ≤ -2 ^ e - t)] at h
    linarith
  · have hx : |(2 ^ e : ℝ)| = 2 ^ e := abs_of_pos hp
    obtain ⟨w', hw', hv⟩ := hk _ e hx he (by rw [hx]; exact hb)
    have h := hn _ _ _ _ hw hw'
    rw [hv] at h
    have ht' := abs_of_pos hpos
    rw [abs_of_nonpos (by linarith : (2 : ℝ) ^ e - t ≤ 0)] at h
    linarith

end GPUCore.Num
