module

public import GPUCore.Num.Order
public import GPUCore.Num.Rows
public import Mathlib.Analysis.Real.Sqrt

/-!
# The finite word of an FDPA chain on a grid in range, and the RMSNorm family over an order set

Two results of audit 98 (F1 and F2) over GPUCore/Num/Order.lean, GPUCore/Num/Rows.lean and the
rules of GPUCore/Num/Profile.lean, for every format, every leaf type and every size.

* `FDPA.chain_of_cert` (REDESIGN.md section 7.5's conditions (i) to (iii) at fused
  nodes): for every FDPA, whatever its addend timing and interleave, every input format,
  accumulator value `c` and blocks `Bs`, under a spread certificate of `c` and the read products
  with grid `2 ^ q` at or above the least subnormal of `out`, `M < 2 ^ p · 2 ^ q`, `M` at most
  the largest finite value of `out` (the no-overflow premise), and every fused block's alignment
  step dividing `2 ^ q` at its exact accumulator (`FDPA.StepsDivide`: one block per invocation
  without interleave, two with `interleave = some .alternate`, from `c` with the addend in the
  block and from `0` with a late addend), the chain's value is `c + Σ ab` over every block and
  no rounding of any invocation passes the largest finite value: `FDPA.ChainInRange` and
  `FDPA.ChainInRangeAlt`, the premises of `FDPA.chainWord_of_inRange` and
  `FDPA.chainWord_of_inRange_alternate`. `FDPA.word_of_cert`: so from a finite accumulator word
  `c`, the chain's word `FDPA.chainWord c Bs` is finite and its value is `c + Σ ab`.
  `FDPA.chainInRange_of_cert` and `FDPA.chainWord_of_cert` are their instances with
  the addend in the block and no interleave, where `FDPA.StepsDivide` is `FDPA.ChainDivides`
  (`FDPA.stepsDivide_of_chainDivides`). `FDPA.chainInRange_of_grid` (round 99's private
  statement, restored for audit 100 F4) is that case from the grid premises themselves (every
  value an integer multiple of `2 ^ q`, `|c| + Σ |ab| ≤ M`) in place of a certificate.
* `NumRule.exists_meets_of_modes` (`NumRule.exists_meets_cr`, `NumRule.exists_meets_faithful`):
  every rule with a rounding mode has a finite word at every real at most the largest finite
  value of the format, in every format; so each word premise of `Rms.post_near` and
  `OrderSet.rms_family` is met when the exact value of its step is in range.
* `Rms.compErr`, `Rms.denomErr`, `Rms.rsqrtErr`, `Rms.rmsErr`: the relative errors of the steps of
  RMSNorm after the sum, carried to the output; `Rms.DivNear ed δd lo hi A dv` (a division
  within `ed · |a / b| + δd` of `a / b` for `lo ≤ |b| ≤ hi`, `|a| ≤ A`) and
  `Rms.RsqrtNear er lo rs` (an inverse square root within `er · (1 / √a)` for `a ≥ lo`). These,
  and the proofs of the steps (private here), were those of the TxVerify adapter's
  RmsFamily.lean (`comp`, here `compErr`, `near_comp`,
  `denom_near`, `rsqrt_near`, `out_near`, `rms_near`, `le_of_rel`, `DivNear`, `RsqrtNear`),
  restated here without importing the adapter, which built on Lean v4.35 and FloatLib v3.0.0
  (GPUCore then: v4.36 and v4.1.0); the adapter is deleted.
* `Rms.post_near`: **RmsNorm after the reduction**, proved once: for every reduction result `T'`
  within `εT · T + δT` of the exact sum `T ≥ 0` and with `|T'| ≤ A`; every division `dv` and
  inverse square root `rs` meeting `DivNear ed δd lo hi A` and `RsqrtNear er lr`; every format
  and rule of the add of `eps`, of the two multiplies and of the output, each meeting
  `NumRule.ErrLe` (GPUCore/Num/Order.lean); every divisor `n > 0` in `[lo, hi]`, every `eps > 0`
  with `denomErr < 1` and `lr ≤ (1 - denomErr) · eps`; every `x`, `w` and every word of each
  step meeting its rule at the exact result of the step before, the output word is within
  `rmsErr · |y| + ((1 + uo) ((1 + um) (ηm |w|) + ηm) + ηo)` of
  `y = x · (1 / √(T / n + eps)) · w`.
* `OrderSet.rms_family`: **the RMSNorm family over every tree of every order set**:
  `Rms.post_near` at `OrderSet.abs_sub_sum_le_of_nonneg`'s bound, for every format and rule of
  the accumulation whose words err by `u · |x| + η`, every order set `O` of at least one leaf,
  every tree of `O`, every leaf valuation nonnegative and at most `B` on the leaves (the
  squares) and every value the tree yields: `εT = (1 + u) ^ O.depth - 1`,
  `δT = (n - 1) (1 + u) ^ O.depth · η` over the `n` leaves of `O`, and `A` at least
  `(1 + u) ^ O.depth · (n · B + (n - 1) · η)`.
* `Rms.exists_words`: under `Rms.post_near`'s premises with `lr > 0`, every rule with a rounding
  mode at the add, the multiplies and the output, `|x| ≤ X` and `|w| ≤ W`, if the steps' exact
  values, bounded in the inputs alone (`(1 + ed) (A / n) + δd + eps`, `X (1 + er) / √lr` and the
  next two through the multiplies' error), are within their formats' largest finite values,
  words `s`, `m1`, `m2`, `o` meeting the four rules exist.
* `FTree.AddsBy.exists_yields`: every tree whose additions err by `u · |x| + η` and have a
  rounding mode yields a value when `(1 + u) ^ D · (Σ |v| + (n - 1) · η)` is at most the largest
  finite value (no grid, no certificate).
* `OrderSet.rms_family_exists`: **the RMSNorm family over every tree of every order set, with
  its words**: under `OrderSet.rms_family`'s premises, rules with a rounding mode at every step,
  `A` at most the accumulation format's largest finite value and `Rms.exists_words`' step
  bounds, a reduction value and the four words exist, and every output word they give meets
  `OrderSet.rms_family`'s bound.
* `Rms.post_near_read`, `OrderSet.rms_family_read`: `Rms.post_near` and `OrderSet.rms_family`
  with the division's and the inverse square root's results read through a rule of any format
  meeting `NumRule.ErrLe` (`ud, ηd` and `ur, ηr`), at `ed' = compErr ud ed`,
  `δd' = (1 + ud) δd + ηd` and `er' = compErr ur er + ηr · √S` with `S` a bound of the add's word.
* `Rms.exists_words_read`, `OrderSet.rms_family_read_exists`: their words exist, as
  `Rms.exists_words` and `OrderSet.rms_family_exists`, with rules with a rounding mode at the two
  reads and the reads' step bounds.
* `Rms.read_near_real`, `Rms.exists_words_round`, `OrderSet.rms_family_round_exists`: the same
  with each read a rounding parameter, a relation `R v y` from the exact value `v` to a real `y`
  within `u · |v| + η` of it, with a result at every `v` in range. A rule's word of a format and
  its value gives the `_read` forms (`Rms.read_near`, `Rms.exists_words_read`,
  `OrderSet.rms_family_read_exists`); the exact value itself (`y = v`, constants `0`) gives
  `Rms.exists_words` and `OrderSet.rms_family_exists`, the latter's bound the general one at `compErr 0 ed = ed`,
  `(1 + 0) δd + 0 = δd` and `compErr 0 er + 0 · √S = er`.

The steps after the sum go through `NumRule.ErrLe` and words, not real step functions.
`NumRule.ErrLe u η` (GPUCore/Num/Order.lean) is a hypothesis at every real: every word `w`
meeting the rule's clause at `x` (`NumRule.Meets`) has `|w.toReal - x| ≤ u · |x| + η`, with no
requirement that `w` be finite. That global hypothesis is what removes the bound theorems' range
premises at the add and the multiplies (the adapter's `RoundsWithin u η K` holds only on
`|z| ≤ K`): `Rms.post_near`, `OrderSet.rms_family` and their `_read` forms are inequalities
between the real projections `toReal` of the words, and they do not say that the words are
finite. Whether a word meeting a rule is finite depends on the rule: `NumRule.Meets`
(GPUCore/Num/Profile.lean) asks for a finite word under `exact`, `cr m`, `faithful`, `oneOf ms`,
`stochastic`, `truncTo`, `ulpOfCR`, `ulpOfExact` and `minmax`; under `rel ε dom` and
`absErr δ dom` only at exact values in `dom`; and under `piecewise`, `ftz`, `sat`, `specials`,
`fdpa` and `unspecified` it is `True`, so it asks nothing. `cr m` and `faithful` have their
`ErrLe` constants in every format (`NumRule.errLe_cr`, `NumRule.errLe_faithful`). The existence
theorems (`Rms.exists_words`, `OrderSet.rms_family_exists`, `Rms.exists_words_read`,
`OrderSet.rms_family_read_exists`) take rules with a rounding mode at every step, whose clause
asks for a finite word (`NumRule.meets_iff_of_modes`), so the words they give are finite. The
division and the inverse square root are not
`NumRule` operations: they are the real functions `dv` and `rs`, with their errors as the
parameters of `DivNear` and `RsqrtNear`. As with `OrderSet.abs_sub_sum_le`, the bound is on
every output word the steps produce from every value the tree yields; it does not say that one
exists. Existence is `OrderSet.rms_family_exists`, below. The adapter's range form
(`rms_family_range`, its range premises replaced by bounds on the inputs) has no counterpart
here because the bound needs no range premise; its existence part is
`OrderSet.rms_family_exists`. The reads through a rounding (the adapter's `rms_family_read`)
are `Rms.post_near_read` and `OrderSet.rms_family_read`, words of any rule meeting
`NumRule.ErrLe` in place of the adapter's `divNear_round` and `rsqrtNear_round`; the existence
of their words (the adapter's `rms_family_read_range`) is `Rms.exists_words_read` and
`OrderSet.rms_family_read_exists`.
-/

@[expose] public section

namespace GPUCore.Num

open FloatLib.Floats.Formats.BinaryInterchange FloatLib.Floats.Formats.Flocq

variable {fo : FloatFormat} {ι : Type}

/-! ## The finite word of an FDPA chain on a grid in range -/

namespace FDPA

/-- `alignDivides` at every fused block of one invocation of `p` from the exact accumulator value
`c` over the pairs `ps` (R-ORDER-FUSED, REDESIGN.md section 7.5's condition (ii) at either addend
timing and with or without interleave): each block's alignment step divides `2 ^ q` at the
block's exact accumulator. The invocation's blocks start from `c` with the addend in the block
and from `0` with a late addend (`FDPA.stepVal`). Without interleave there is one block, over
`ps`; with `interleave = some .alternate` there are two: over the pairs at even positions of `ps`
(`evenOddSplit`) from that start, then over the pairs at odd positions from that start plus the
first block's read products. With the addend in the block and no interleave it is one block
condition of `FDPA.ChainDivides`. -/
def StepDivides (p : FDPA) {fi : FloatFormat} (q : ℤ) (c : ℝ)
    (ps : List (Model fi × Model fi)) : Prop :=
  let a : ℝ := match p.addend with
    | .inBlock => c
    | .late => 0
  match p.interleave with
  | none => ∀ e ∈ p.blockRefExp a ps, e - p.F ≤ q
  | some .alternate => (∀ e ∈ p.blockRefExp a (evenOddSplit ps).1, e - p.F ≤ q) ∧
      ∀ e ∈ p.blockRefExp (a + ((evenOddSplit ps).1.map fun r => p.inVal r.1 * p.inVal r.2).sum)
        (evenOddSplit ps).2, e - p.F ≤ q

/-- `FDPA.StepDivides` at every invocation of a chain of `p` from the accumulator value `c` over
the blocks `Bs`, each at the exact accumulator so far: `c` plus the read products of the earlier
blocks. -/
def StepsDivide (p : FDPA) {fi : FloatFormat} (q : ℤ) :
    ℝ → List (List (Model fi × Model fi)) → Prop
  | _, [] => True
  | c, B :: Bs => p.StepDivides q c B ∧
      p.StepsDivide q (c + (B.map fun r => p.inVal r.1 * p.inVal r.2).sum) Bs

/-- **`FDPA.ChainDivides` is `FDPA.StepsDivide` with the addend in the block and no
interleave**: for every such FDPA, every input format, grid exponent `q`, accumulator value `c`
and blocks `Bs`. -/
theorem stepsDivide_of_chainDivides (p : FDPA) (hadd : p.addend = .inBlock)
    (hint : p.interleave = none) {fi : FloatFormat} {q : ℤ} :
    ∀ {c : ℝ} {Bs : List (List (Model fi × Model fi))}, p.ChainDivides q c Bs →
      p.StepsDivide q c Bs
  | _, [], _ => by simp only [StepsDivide]
  | _, _ :: _, h => ⟨by simpa only [StepDivides, hadd, hint] using h.1,
      stepsDivide_of_chainDivides p hadd hint h.2⟩

/-- One invocation of an FDPA on a grid in range: its value is `c` plus the read products, which
is on the grid and at most `|c| + Σ |ab|` in absolute value, and no rounding of it passes the
largest finite value of `out`. -/
private theorem step_of_grid (p : FDPA) {fi : FloatFormat} {q : ℤ} {M : ℝ}
    (hq : p.out.minSubnormalExponent ≤ q) (hM : M < 2 ^ (p.out.fracWidth + 1) * 2 ^ q)
    (hfin : M ≤ (Model.posMaxFinite p.out).toReal) (c : ℝ) (ps : List (Model fi × Model fi))
    (hg : ∀ x ∈ c :: ps.map (fun r => p.inVal r.1 * p.inVal r.2), ∃ k : ℤ, x = k * 2 ^ q)
    (hb : |c| + (ps.map fun r => |p.inVal r.1 * p.inVal r.2|).sum ≤ M)
    (hd : p.StepDivides q c ps) :
    p.stepVal c ps = c + (ps.map fun r => p.inVal r.1 * p.inVal r.2).sum ∧
      (∃ k : ℤ, c + (ps.map fun r => p.inVal r.1 * p.inVal r.2).sum = k * 2 ^ q) ∧
      |c + (ps.map fun r => p.inVal r.1 * p.inVal r.2).sum| ≤
        |c| + (ps.map fun r => |p.inVal r.1 * p.inVal r.2|).sum ∧
      (p.interleave = none → p.StepInRange c ps) ∧
      (p.interleave = some .alternate → p.AltInRange c ps) := by
  have hgrid : ∀ l : List ℝ, (∀ x ∈ l, ∃ k : ℤ, x = k * 2 ^ q) →
      ∃ k : ℤ, l.sum = k * 2 ^ q := fun l => by
    induction l with
    | nil => exact fun _ => ⟨0, by simp⟩
    | cons a l ih =>
      intro h
      obtain ⟨k₁, h₁⟩ := h a List.mem_cons_self
      obtain ⟨k₂, h₂⟩ := ih fun x hx => h x (List.mem_cons_of_mem _ hx)
      exact ⟨k₁ + k₂, by rw [List.sum_cons, h₁, h₂]; push_cast; ring⟩
  have habs : ∀ l : List (Model fi × Model fi),
      |(l.map fun r => p.inVal r.1 * p.inVal r.2).sum| ≤
        (l.map fun r => |p.inVal r.1 * p.inVal r.2|).sum := fun l => by
    induction l with
    | nil => simp
    | cons a l ih =>
      simp only [List.map_cons, List.sum_cons]
      exact (abs_add_le _ _).trans (add_le_add le_rfl ih)
  have hnn : ∀ l : List (Model fi × Model fi),
      0 ≤ (l.map fun r => |p.inVal r.1 * p.inVal r.2|).sum := fun l =>
    List.sum_nonneg fun x hx => by
      obtain ⟨r, -, rfl⟩ := List.mem_map.1 hx
      exact abs_nonneg _
  have hsplit : ∀ (g : Model fi × Model fi → ℝ) (l : List (Model fi × Model fi)),
      ((evenOddSplit l).1.map g).sum + ((evenOddSplit l).2.map g).sum = (l.map g).sum := by
    intro g l
    induction l with
    | nil => simp [evenOddSplit]
    | cons y ys ih =>
      simp only [evenOddSplit, List.map_cons, List.sum_cons]
      linarith
  have hmem : ∀ (l : List (Model fi × Model fi)) (x : Model fi × Model fi),
      x ∈ (evenOddSplit l).1 ∨ x ∈ (evenOddSplit l).2 → x ∈ l := by
    intro l
    induction l with
    | nil => simp [evenOddSplit]
    | cons y ys ih =>
      intro x hx
      simp only [evenOddSplit, List.mem_cons] at hx ⊢
      rcases hx with (h | h) | h
      · exact Or.inl h
      · exact Or.inr (ih x (Or.inr h))
      · exact Or.inr (ih x (Or.inl h))
  have blk : ∀ (a : ℝ) (l : List (Model fi × Model fi)), (∃ k : ℤ, a = k * 2 ^ q) →
      (∀ r ∈ l, ∃ k : ℤ, p.inVal r.1 * p.inVal r.2 = k * 2 ^ q) →
      |a| + (l.map fun r => |p.inVal r.1 * p.inVal r.2|).sum ≤ M →
      (∀ e ∈ p.blockRefExp a l, e - p.F ≤ q) →
      p.blockVal a l = a + (l.map fun r => p.inVal r.1 * p.inVal r.2).sum ∧
        |p.blockVal a l| ≤ (Model.posMaxFinite p.out).toReal := by
    intro a l ha hl hal hdl
    have hv : p.blockVal a l = a + (l.map fun r => p.inVal r.1 * p.inVal r.2).sum :=
      p.blockVal_eq_of_cert a l ⟨q, M, fun x hx => by
        rcases List.mem_cons.1 hx with rfl | hx
        · exact ha
        · obtain ⟨r, hr, rfl⟩ := List.mem_map.1 hx
          exact hl r hr, by
        simp only [List.map_cons, List.sum_cons, List.map_map, Function.comp_def]
        linarith⟩ hdl hq hM
    refine ⟨hv, ?_⟩
    rw [hv]
    exact ((abs_add_le _ _).trans (add_le_add le_rfl (habs l))).trans (hal.trans hfin)
  have hc : ∃ k : ℤ, c = k * 2 ^ q := hg c List.mem_cons_self
  have hps : ∀ r ∈ ps, ∃ k : ℤ, p.inVal r.1 * p.inVal r.2 = k * 2 ^ q := fun r hr =>
    hg _ (List.mem_cons_of_mem _ (List.mem_map_of_mem hr))
  have h0 : ∃ k : ℤ, (0 : ℝ) = k * 2 ^ q := ⟨0, by simp⟩
  have hsum : ∃ k : ℤ, c + (ps.map fun r => p.inVal r.1 * p.inVal r.2).sum = k * 2 ^ q := by
    obtain ⟨k, hk⟩ := hgrid _ hg
    exact ⟨k, by rw [← hk, List.sum_cons]⟩
  have htot : |c + (ps.map fun r => p.inVal r.1 * p.inVal r.2).sum| ≤
      |c| + (ps.map fun r => |p.inVal r.1 * p.inVal r.2|).sum :=
    (abs_add_le _ _).trans (add_le_add le_rfl (habs ps))
  have hS : |c + (ps.map fun r => p.inVal r.1 * p.inVal r.2).sum| ≤
      (Model.posMaxFinite p.out).toReal := htot.trans (hb.trans hfin)
  have hrnd : ∀ (y : ℝ) (m : Model.IEEERoundingMode),
      y = c + (ps.map fun r => p.inVal r.1 * p.inVal r.2).sum →
        Model.roundAt p.out y m = c + (ps.map fun r => p.inVal r.1 * p.inVal r.2).sum := by
    intro y m hy
    rw [hy]
    obtain ⟨k, hk⟩ := hsum
    have hq0 : (0 : ℝ) < 2 ^ q := zpow_pos (by norm_num) q
    have hs := (htot.trans hb).trans_lt hM
    rw [hk, abs_mul, abs_of_pos hq0] at hs
    rw [hk]
    exact Model.roundAt_of_genericFormat p.out
      (genericRepresentable_int_mul_zpow (lt_of_mul_lt_mul_right hs hq0.le) hq) m
  have hB1 : ∀ r ∈ (evenOddSplit ps).1, ∃ k : ℤ, p.inVal r.1 * p.inVal r.2 = k * 2 ^ q :=
    fun r hr => hps r (hmem ps r (Or.inl hr))
  have hB2 : ∀ r ∈ (evenOddSplit ps).2, ∃ k : ℤ, p.inVal r.1 * p.inVal r.2 = k * 2 ^ q :=
    fun r hr => hps r (hmem ps r (Or.inr hr))
  have hs12 := hsplit (fun r => p.inVal r.1 * p.inVal r.2) ps
  have ha12 := hsplit (fun r => |p.inVal r.1 * p.inVal r.2|) ps
  have hn1 := hnn (evenOddSplit ps).1
  have hn2 := hnn (evenOddSplit ps).2
  have hl1 := habs (evenOddSplit ps).1
  have hc1 : ∀ a : ℝ, (∃ k : ℤ, a = k * 2 ^ q) → ∃ k : ℤ,
      a + ((evenOddSplit ps).1.map fun r => p.inVal r.1 * p.inVal r.2).sum = k * 2 ^ q := by
    intro a ⟨k, hk⟩
    obtain ⟨k', hk'⟩ := hgrid _ fun x hx => by
      obtain ⟨r, hr, rfl⟩ := List.mem_map.1 hx
      exact hB1 r hr
    exact ⟨k + k', by rw [hk, hk']; push_cast; ring⟩
  have hab := abs_add_le c ((evenOddSplit ps).1.map fun r => p.inVal r.1 * p.inVal r.2).sum
  have hc0 := abs_nonneg c
  cases ha : p.addend <;> rcases hi : p.interleave with _ | ⟨⟩ <;>
    simp only [StepDivides, ha, hi] at hd
  · -- the addend in the block, no interleave
    obtain ⟨hv, -⟩ := blk c ps hc hps hb hd
    have hstep : p.stepVal c ps = c + (ps.map fun r => p.inVal r.1 * p.inVal r.2).sum := by
      simp only [stepVal, ha, hi]
      exact hv
    refine ⟨hstep, hsum, htot, fun _ => ⟨by rw [hstep]; exact hS, fun h => ?_⟩, fun h => ?_⟩
    · exact absurd (ha.symm.trans h) (by simp)
    · exact absurd h (by simp)
  · -- the addend in the block, interleaved
    obtain ⟨hv1, hr1⟩ := blk c _ hc hB1 (by linarith) hd.1
    obtain ⟨hv2, -⟩ := blk _ _ (hc1 c hc) hB2 (by linarith) hd.2
    have hstep : p.stepVal c ps = c + (ps.map fun r => p.inVal r.1 * p.inVal r.2).sum := by
      simp only [stepVal, ha, hi]
      rw [hv1, hv2]
      linarith
    refine ⟨hstep, hsum, htot, fun h => ?_, fun _ => ⟨by rw [hstep]; exact hS, fun _ => hr1,
      fun h => ?_⟩⟩
    · exact absurd h (by simp)
    · exact absurd (ha.symm.trans h) (by simp)
  · -- a late addend, no interleave
    obtain ⟨hv, hr⟩ := blk 0 ps h0 hps (by rw [abs_zero]; linarith) hd
    have hstep : p.stepVal c ps = c + (ps.map fun r => p.inVal r.1 * p.inVal r.2).sum := by
      simp only [stepVal, ha, hi]
      rw [hv]
      exact hrnd _ _ (by ring)
    refine ⟨hstep, hsum, htot, fun _ => ⟨by rw [hstep]; exact hS, fun _ => hr⟩, fun h => ?_⟩
    exact absurd h (by simp)
  · -- a late addend, interleaved
    obtain ⟨hv1, hr1⟩ := blk 0 _ h0 hB1 (by rw [abs_zero]; linarith) hd.1
    obtain ⟨hv2, hr2⟩ := blk _ _ (hc1 0 h0) hB2 (by rw [zero_add]; linarith) hd.2
    have hstep : p.stepVal c ps = c + (ps.map fun r => p.inVal r.1 * p.inVal r.2).sum := by
      simp only [stepVal, ha, hi]
      rw [hv1, hv2]
      exact hrnd _ _ (by linarith)
    refine ⟨hstep, hsum, htot, fun h => ?_, fun _ => ⟨by rw [hstep]; exact hS, fun h => ?_,
      fun _ => ⟨hr1, by rw [hv1]; exact hr2⟩⟩⟩
    · exact absurd h (by simp)
    · exact absurd (ha.symm.trans h) (by simp)

/-- A chain of an FDPA on a grid in range: its value is `c` plus all the read products, and no
rounding of any invocation passes the largest finite value of `out`. -/
private theorem chain_of_grid (p : FDPA) {fi : FloatFormat} {q : ℤ} {M : ℝ}
    (hq : p.out.minSubnormalExponent ≤ q) (hM : M < 2 ^ (p.out.fracWidth + 1) * 2 ^ q)
    (hfin : M ≤ (Model.posMaxFinite p.out).toReal) :
    ∀ (c : ℝ) (Bs : List (List (Model fi × Model fi))),
      (∀ x ∈ c :: Bs.flatten.map (fun r => p.inVal r.1 * p.inVal r.2), ∃ k : ℤ, x = k * 2 ^ q) →
      |c| + (Bs.flatten.map fun r => |p.inVal r.1 * p.inVal r.2|).sum ≤ M →
      p.StepsDivide q c Bs →
      p.chainVal c Bs = c + (Bs.flatten.map fun r => p.inVal r.1 * p.inVal r.2).sum ∧
        (p.interleave = none → p.ChainInRange c Bs) ∧
        (p.interleave = some .alternate → p.ChainInRangeAlt c Bs)
  | c, [], _, _, _ => by
    simp only [chainVal, ChainInRange, ChainInRangeAlt, List.flatten_nil, List.map_nil,
      List.sum_nil, add_zero]
    exact ⟨trivial, fun _ => trivial, fun _ => trivial⟩
  | c, B :: Bs, hg, hb, hd => by
    have hBs0 : 0 ≤ (Bs.flatten.map fun r => |p.inVal r.1 * p.inVal r.2|).sum :=
      List.sum_nonneg fun x hx => by
        obtain ⟨r, -, rfl⟩ := List.mem_map.1 hx
        exact abs_nonneg _
    simp only [List.flatten_cons, List.map_append, List.sum_append] at hg hb
    have hgB : ∀ x ∈ c :: B.map (fun r => p.inVal r.1 * p.inVal r.2), ∃ k : ℤ, x = k * 2 ^ q :=
      fun x hx => hg x (by
        rcases List.mem_cons.1 hx with rfl | hx
        · exact List.mem_cons_self
        · exact List.mem_cons_of_mem _ (List.mem_append_left _ hx))
    obtain ⟨hstep, ⟨k, hk⟩, htot, hn, halt⟩ :=
      step_of_grid p hq hM hfin c B hgB (by linarith) hd.1
    obtain ⟨hv, hn', halt'⟩ := chain_of_grid p hq hM hfin _ Bs (fun x hx => by
      rcases List.mem_cons.1 hx with rfl | hx
      · exact ⟨k, hk⟩
      · exact hg x (List.mem_cons_of_mem _ (List.mem_append_right _ hx))) (by linarith) hd.2
    refine ⟨?_, fun h => ⟨hn h, ?_⟩, fun h => ⟨halt h, ?_⟩⟩
    · show p.chainVal (p.stepVal c B) Bs = _
      rw [hstep, hv, List.flatten_cons, List.map_append, List.sum_append]
      ring
    · rw [hstep]
      exact hn' h
    · rw [hstep]
      exact halt' h

/-- **No rounding of an FDPA chain passes the largest finite value on a grid in range, from the
grid premises** (round 99's statement, restored in round 101 for audit 100 F4): for every FDPA
whose addend is in the block and which does not interleave, every input format, grid exponent
`q` at or above the least subnormal exponent of `out` and bound `M < 2 ^ p · 2 ^ q`
(`p = out.fracWidth + 1`) at most the largest finite value of `out`, and every accumulator value
`c` and blocks `Bs` such that `c` and all the read products are integer multiples of `2 ^ q`,
`|c| + Σ |ab| ≤ M` and every block's alignment step divides `2 ^ q` (`FDPA.ChainDivides`),
`FDPA.ChainInRange c Bs`. It is `chain_of_grid` at `FDPA.stepsDivide_of_chainDivides`. -/
theorem chainInRange_of_grid (p : FDPA) (hadd : p.addend = .inBlock)
    (hint : p.interleave = none) {fi : FloatFormat} {q : ℤ} {M : ℝ}
    (hq : p.out.minSubnormalExponent ≤ q) (hM : M < 2 ^ (p.out.fracWidth + 1) * 2 ^ q)
    (hfin : M ≤ (Model.posMaxFinite p.out).toReal) :
    ∀ (c : ℝ) (Bs : List (List (Model fi × Model fi))),
      (∀ x ∈ c :: Bs.flatten.map (fun r => p.inVal r.1 * p.inVal r.2), ∃ k : ℤ, x = k * 2 ^ q) →
      |c| + (Bs.flatten.map fun r => |p.inVal r.1 * p.inVal r.2|).sum ≤ M →
      p.ChainDivides q c Bs → p.ChainInRange c Bs :=
  fun c Bs hg hb hd =>
    (chain_of_grid p hq hM hfin c Bs hg hb (p.stepsDivide_of_chainDivides hadd hint hd)).2.1 hint

/-- **An FDPA chain is exact and in range on a grid** (REDESIGN.md section 7.5's
conditions (i) to (iii) along `FDPA.chainVal`): for every FDPA, whatever its addend timing
(`addend`), interleave (`interleave`), alignment rule and rounding (`alignRef`, `alignRnd`),
exponent source, output format and rounding (`out`, `outRnd`), input flush (`ftzInputs`) and sizes
(`L`, `F`), every input format, accumulator value `c` and blocks `Bs`, if `c` and the read products
of all the blocks have a spread certificate whose grid `2 ^ q` is at or above the least subnormal of
`out`, whose bound is `M < 2 ^ p · 2 ^ q` (`p = out.fracWidth + 1`) and at most the largest finite
value of `out`, and every fused block's alignment step divides `2 ^ q` at its exact accumulator
(`FDPA.StepsDivide`), then the chain returns `c` plus the sum of all the read products, and no
rounding of any invocation passes the largest finite value of `out`: `FDPA.ChainInRange` without
interleave and `FDPA.ChainInRangeAlt` with `interleave = some .alternate`, the premises of
`FDPA.chainWord_of_inRange` and `FDPA.chainWord_of_inRange_alternate`. `FDPA.stepVal` does not read
`group` or `scale` (BUGS.md B112), so neither is a premise. -/
theorem chain_of_cert (p : FDPA) {fi : FloatFormat} (c : ℝ)
    (Bs : List (List (Model fi × Model fi)))
    (cert : SpreadCert (c :: Bs.flatten.map fun r => p.inVal r.1 * p.inVal r.2))
    (hdiv : p.StepsDivide cert.q c Bs) (hq : p.out.minSubnormalExponent ≤ cert.q)
    (hM : cert.M < 2 ^ (p.out.fracWidth + 1) * 2 ^ cert.q)
    (hfin : cert.M ≤ (Model.posMaxFinite p.out).toReal) :
    p.chainVal c Bs = c + (Bs.flatten.map fun r => p.inVal r.1 * p.inVal r.2).sum ∧
      (p.interleave = none → p.ChainInRange c Bs) ∧
      (p.interleave = some .alternate → p.ChainInRangeAlt c Bs) :=
  chain_of_grid p hq hM hfin c Bs cert.grid
    (by simpa [List.map_map, Function.comp_def] using cert.bound) hdiv

/-- **The finite word of every FDPA chain on a grid in range** (REDESIGN.md
section 7.5's corollary on words): for every FDPA, whatever its addend timing, interleave,
alignment rule and rounding, exponent source, output format and rounding, input flush and sizes,
every input format, every finite accumulator word `c` and blocks `Bs`, under the premises of
`FDPA.chain_of_cert` at `c`'s value (a spread certificate of `c` and the read products with grid
`2 ^ q` at or above the least subnormal of `out`, `M < 2 ^ p · 2 ^ q`, `FDPA.StepsDivide`) and
the no-overflow premise `M` at most the largest finite value of `out`, the chain's word
`FDPA.chainWord c Bs` is finite and its value is `c` plus the sum of all the read products. -/
theorem word_of_cert (p : FDPA) {fi : FloatFormat} (c : Model p.out) (hc : c.isFinite = true)
    (Bs : List (List (Model fi × Model fi)))
    (cert : SpreadCert (c.toReal :: Bs.flatten.map fun r => p.inVal r.1 * p.inVal r.2))
    (hdiv : p.StepsDivide cert.q c.toReal Bs) (hq : p.out.minSubnormalExponent ≤ cert.q)
    (hM : cert.M < 2 ^ (p.out.fracWidth + 1) * 2 ^ cert.q)
    (hfin : cert.M ≤ (Model.posMaxFinite p.out).toReal) :
    (p.chainWord c Bs).isFinite = true ∧
      (p.chainWord c Bs).toReal =
        c.toReal + (Bs.flatten.map fun r => p.inVal r.1 * p.inVal r.2).sum := by
  obtain ⟨hv, hn, halt⟩ := p.chain_of_cert _ Bs cert hdiv hq hM hfin
  match hi : p.interleave with
  | none =>
    obtain ⟨hf, hw⟩ := p.chainWord_of_inRange hi c hc Bs (hn hi)
    exact ⟨hf, hw.trans hv⟩
  | some .alternate =>
    obtain ⟨hf, hw⟩ := p.chainWord_of_inRange_alternate hi c hc Bs (halt hi)
    exact ⟨hf, hw.trans hv⟩

/-- **No rounding of an FDPA chain passes the largest finite value on a grid in range**
(REDESIGN.md section 7.5's condition (iii) along `FDPA.chainVal`): for every FDPA
whose addend is in the block and which does not interleave, every input format, accumulator value
`c` and blocks `Bs`, under the premises of `FDPA.chainVal_eq_of_cert` and a certificate bound
`M` at most the largest finite value of `out`, `FDPA.ChainInRange c Bs`. It is
`FDPA.chain_of_cert` at `FDPA.stepsDivide_of_chainDivides`. -/
theorem chainInRange_of_cert (p : FDPA) (hadd : p.addend = .inBlock)
    (hint : p.interleave = none) {fi : FloatFormat} (c : ℝ)
    (Bs : List (List (Model fi × Model fi)))
    (cert : SpreadCert (c :: Bs.flatten.map fun r => p.inVal r.1 * p.inVal r.2))
    (hdiv : p.ChainDivides cert.q c Bs) (hq : p.out.minSubnormalExponent ≤ cert.q)
    (hM : cert.M < 2 ^ (p.out.fracWidth + 1) * 2 ^ cert.q)
    (hfin : cert.M ≤ (Model.posMaxFinite p.out).toReal) : p.ChainInRange c Bs :=
  (p.chain_of_cert c Bs cert (p.stepsDivide_of_chainDivides hadd hint hdiv) hq hM hfin).2.1 hint

/-- **The finite word of an FDPA chain on a grid in range**: for every FDPA whose
addend is in the block and which does not interleave, every input format, every finite
accumulator word `c` and blocks `Bs`, under the premises of `FDPA.chainVal_eq_of_cert` at `c`'s
value and a certificate bound `M` at most the largest finite value of `out`, the chain's word
`FDPA.chainWord c Bs` is finite and its value is `c` plus the sum of all the read products. It
is `FDPA.word_of_cert` at `FDPA.stepsDivide_of_chainDivides`; `FDPA.word_of_cert` has every
addend timing and interleave. -/
theorem chainWord_of_cert (p : FDPA) (hadd : p.addend = .inBlock)
    (hint : p.interleave = none) {fi : FloatFormat} (c : Model p.out) (hc : c.isFinite = true)
    (Bs : List (List (Model fi × Model fi)))
    (cert : SpreadCert (c.toReal :: Bs.flatten.map fun r => p.inVal r.1 * p.inVal r.2))
    (hdiv : p.ChainDivides cert.q c.toReal Bs) (hq : p.out.minSubnormalExponent ≤ cert.q)
    (hM : cert.M < 2 ^ (p.out.fracWidth + 1) * 2 ^ cert.q)
    (hfin : cert.M ≤ (Model.posMaxFinite p.out).toReal) :
    (p.chainWord c Bs).isFinite = true ∧
      (p.chainWord c Bs).toReal =
        c.toReal + (Bs.flatten.map fun r => p.inVal r.1 * p.inVal r.2).sum :=
  p.word_of_cert c hc Bs cert (p.stepsDivide_of_chainDivides hadd hint hdiv) hq hM hfin

end FDPA

/-! ## A rounding rule has a finite word at every real in range -/

/-- **A rounding rule with a mode has a finite word at every real in range**: for every format
and every rule whose modes are a nonempty list `m :: ms` (`cr m`, `faithful`, `stochastic` and
`oneOf (m :: ms)`), at every real `x` with `|x|` at most the largest finite value, FloatLib's
`Model.roundReal` in `m` at `x` is a finite word meeting the rule's clause at `x`: the rounding
is monotone (`Model.roundAt_mono`) and fixes the largest finite value and its negation. It
extends `NumRule.meetsGrid_of_modes` (GPUCore/Num/Order.lean) from the values of the format to
every real in range. -/
theorem NumRule.exists_meets_of_modes {r : NumRule fo} {m : Model.IEEERoundingMode}
    {ms : List Model.IEEERoundingMode} (hr : r.modes = some (m :: ms)) {x : ℝ}
    (hx : |x| ≤ (Model.posMaxFinite fo).toReal) :
    ∃ w : Model fo, w.isFinite = true ∧ r.Meets x w := by
  by_cases h0 : x = 0
  · subst h0
    exact ⟨Model.posZero fo, Model.isFinite_posZero fo,
      (NumRule.meets_iff_of_modes hr).2 ⟨Model.isFinite_posZero fo, m, by simp, by simp⟩⟩
  · have hP := Model.toReal_genericFormat_of_isFinite (Model.posMaxFinite fo)
      (Model.isFinite_posMaxFinite fo)
    have hup : Model.roundAt fo x m ≤ (Model.posMaxFinite fo).toReal := by
      have h := Model.roundAt_mono fo (abs_le.1 hx).2 m
      rwa [Model.roundAt_of_genericFormat fo hP m] at h
    have hlo : -(Model.posMaxFinite fo).toReal ≤ Model.roundAt fo x m := by
      have h := Model.roundAt_mono fo (abs_le.1 hx).1 m
      rwa [Model.roundAt_neg fo _ m, Model.roundAt_of_genericFormat fo hP m.negate] at h
    obtain ⟨hf, hv⟩ := (Model.roundReal_roundsTo (fmt := fo) m h0).finite (abs_le.2 ⟨hlo, hup⟩)
    exact ⟨_, hf, (NumRule.meets_iff_of_modes hr).2 ⟨hf, m, by simp, hv⟩⟩

/-- Correct rounding in every mode has a finite word at every real in range, in every format. -/
theorem NumRule.exists_meets_cr (m : Model.IEEERoundingMode) {x : ℝ}
    (hx : |x| ≤ (Model.posMaxFinite fo).toReal) :
    ∃ w : Model fo, w.isFinite = true ∧ (NumRule.cr m).Meets x w :=
  NumRule.exists_meets_of_modes rfl hx

/-- A faithful rounding has a finite word at every real in range, in every format. -/
theorem NumRule.exists_meets_faithful {x : ℝ} (hx : |x| ≤ (Model.posMaxFinite fo).toReal) :
    ∃ w : Model fo, w.isFinite = true ∧ (NumRule.faithful : NumRule fo).Meets x w :=
  NumRule.exists_meets_of_modes rfl hx

/-! ## The steps of RMSNorm after the sum -/

namespace Rms

/-- The relative error of a step of relative error `u` on a value of relative error `ε`:
`(1 + u) (1 + ε) - 1`. -/
def compErr (u ε : ℝ) : ℝ := (1 + u) * (1 + ε) - 1

private theorem comp_nonneg {u ε : ℝ} (hu : 0 ≤ u) (hε : 0 ≤ ε) : 0 ≤ compErr u ε := by
  unfold compErr; nlinarith

/-- Errors compose: `z` within `u |y| + η` of `y`, and `y` within `ε |x| + α` of `x`, give `z`
within `compErr u ε · |x| + ((1 + u) α + η)` of `x`. -/
private theorem near_comp {x y z u ε α η : ℝ} (hu : 0 ≤ u) (hzy : |z - y| ≤ u * |y| + η)
    (hyx : |y - x| ≤ ε * |x| + α) : |z - x| ≤ compErr u ε * |x| + ((1 + u) * α + η) := by
  have hy : |y| ≤ (1 + ε) * |x| + α := by
    have := abs_sub_abs_le_abs_sub y x; linarith
  have htri := abs_sub_le z y x
  have := mul_le_mul_of_nonneg_left hy hu
  unfold compErr; nlinarith

private theorem near_mul {x y ε α : ℝ} (w : ℝ) (h : |y - x| ≤ ε * |x| + α) :
    |y * w - x * w| ≤ ε * |x * w| + α * |w| := by
  rw [← sub_mul, abs_mul, abs_mul]
  have := mul_le_mul_of_nonneg_right h (abs_nonneg w)
  linarith

private theorem near_mul_left {x y ε α : ℝ} (w : ℝ) (h : |y - x| ≤ ε * |x| + α) :
    |w * y - w * x| ≤ ε * |w * x| + α * |w| := by
  rw [← mul_sub, abs_mul, abs_mul]
  have := mul_le_mul_of_nonneg_left h (abs_nonneg w)
  linarith

/-- The relative error of the denominator `T / n + eps` from a sum within `εT · T + δT`, a
division of error `ed · |·| + δd` and an add of error `ua · |·| + ηa`. -/
noncomputable def denomErr (εT δT ed δd ua ηa n eps : ℝ) : ℝ :=
  compErr ua (compErr ed εT + ((1 + ed) * (δT / n) + δd) / eps) + ηa / eps

private theorem denom_near {T T' q s' n eps εT δT ed δd ua ηa : ℝ} (hT : 0 ≤ T) (hn : 0 < n)
    (heps : 0 < eps) (hεT : 0 ≤ εT) (hδT : 0 ≤ δT) (hed : 0 ≤ ed) (hδd : 0 ≤ δd)
    (hua : 0 ≤ ua) (hηa : 0 ≤ ηa) (h1 : |T' - T| ≤ εT * T + δT)
    (h2 : |q - T' / n| ≤ ed * |T' / n| + δd) (h3 : |s' - (q + eps)| ≤ ua * |q + eps| + ηa) :
    |s' - (T / n + eps)| ≤ denomErr εT δT ed δd ua ηa n eps * (T / n + eps) := by
  unfold denomErr
  have hn0 : n ≠ 0 := hn.ne'
  have hTn : 0 ≤ T / n := div_nonneg hT hn.le
  have hs0 : 0 < T / n + eps := by linarith
  have a1 : |T' / n - T / n| ≤ εT * |T / n| + δT / n := by
    rw [abs_of_nonneg hTn, ← sub_div, abs_div, abs_of_pos hn, div_le_iff₀ hn]
    calc |T' - T| ≤ εT * T + δT := h1
      _ = (εT * (T / n) + δT / n) * n := by
        rw [add_mul, mul_assoc, div_mul_cancel₀ T hn0, div_mul_cancel₀ δT hn0]
  have a2 := near_comp hed h2 a1
  rw [abs_of_nonneg hTn] at a2
  have hα0 : 0 ≤ (1 + ed) * (δT / n) + δd :=
    add_nonneg (mul_nonneg (by linarith) (div_nonneg hδT hn.le)) hδd
  have hc := comp_nonneg hed hεT
  have a3 : |(q + eps) - (T / n + eps)| ≤
      (compErr ed εT + ((1 + ed) * (δT / n) + δd) / eps) * |T / n + eps| + 0 := by
    rw [show q + eps - (T / n + eps) = q - T / n by ring, abs_of_pos hs0, add_zero]
    have e1 : compErr ed εT * (T / n) ≤ compErr ed εT * (T / n + eps) :=
      mul_le_mul_of_nonneg_left (by linarith) hc
    have e2 : (1 + ed) * (δT / n) + δd ≤
        ((1 + ed) * (δT / n) + δd) / eps * (T / n + eps) := by
      rw [div_mul_eq_mul_div, le_div_iff₀ heps]; nlinarith [mul_nonneg hα0 hTn]
    linarith
  have a4 := near_comp hua h3 a3
  rw [abs_of_pos hs0] at a4
  have e3 : ηa ≤ ηa / eps * (T / n + eps) := by
    rw [div_mul_eq_mul_div, le_div_iff₀ heps]; nlinarith [mul_nonneg hηa hTn]
  linarith

/-- The relative error of an inverse square root of relative error `er` on an argument of
relative error `εs`. -/
noncomputable def rsqrtErr (er εs : ℝ) : ℝ :=
  er * (1 + εs / ((1 - εs) * (2 - εs))) + εs / ((1 - εs) * (2 - εs))

private theorem rsqrt_near {s s' r εs er : ℝ} (hs : 0 < s) (hεs0 : 0 ≤ εs) (hεs : εs < 1)
    (her : 0 ≤ er) (h1 : |s' - s| ≤ εs * s)
    (h2 : |r - 1 / Real.sqrt s'| ≤ er * (1 / Real.sqrt s')) :
    |r - 1 / Real.sqrt s| ≤ rsqrtErr er εs * (1 / Real.sqrt s) := by
  have h1e : 0 < 1 - εs := by linarith
  have h2e : 0 < 2 - εs := by linarith
  have hs' : (1 - εs) * s ≤ s' := by have := (abs_le.mp h1).1; linarith
  have hs'0 : 0 < s' := lt_of_lt_of_le (mul_pos h1e hs) hs'
  have ha0 : 0 < Real.sqrt s' := Real.sqrt_pos.mpr hs'0
  have hb0 : 0 < Real.sqrt s := Real.sqrt_pos.mpr hs
  have ha2 : Real.sqrt s' ^ 2 = s' := Real.sq_sqrt hs'0.le
  have hb2 : Real.sqrt s ^ 2 = s := Real.sq_sqrt hs.le
  have hab : (1 - εs) * Real.sqrt s ≤ Real.sqrt s' := by
    rw [Real.le_sqrt (mul_nonneg h1e.le hb0.le) hs'0.le, mul_pow, hb2]
    nlinarith [mul_nonneg (mul_nonneg h1e.le hεs0) hs.le]
  set a := Real.sqrt s'
  set b := Real.sqrt s
  have ha1 : a ≠ 0 := ha0.ne'
  have hb1 : b ≠ 0 := hb0.ne'
  have hab0 : 0 < a * b * (a + b) := mul_pos (mul_pos ha0 hb0) (add_pos ha0 hb0)
  set ρ := εs / ((1 - εs) * (2 - εs)) with hρ
  have hkey : |1 / a - 1 / b| ≤ ρ * (1 / b) := by
    have hdiff : 1 / a - 1 / b = (s - s') / (a * b * (a + b)) := by
      rw [← ha2, ← hb2]
      field_simp
      ring
    rw [hdiff, abs_div, abs_of_pos hab0, div_le_iff₀ hab0]
    have e1 : |s - s'| ≤ εs * b ^ 2 := by rw [abs_sub_comm, hb2]; exact h1
    have e2 : ρ * (1 / b) * (a * b * (a + b)) = εs * (a * (a + b)) / ((1 - εs) * (2 - εs)) := by
      rw [hρ]
      field_simp
    rw [e2, le_div_iff₀ (mul_pos h1e h2e)]
    have hab2 : (2 - εs) * b ≤ a + b := by linarith
    have e3 := mul_le_mul hab hab2 (mul_nonneg h2e.le hb0.le) ha0.le
    have k1 := mul_le_mul_of_nonneg_right e1 (mul_pos h1e h2e).le
    have k2 := mul_le_mul_of_nonneg_left e3 hεs0
    nlinarith
  have h1a : 1 / a ≤ 1 / b + ρ * (1 / b) := by
    have := (abs_le.mp hkey).2; linarith
  have htri := abs_sub_le r (1 / a) (1 / b)
  unfold rsqrtErr
  rw [← hρ]
  nlinarith [mul_le_mul_of_nonneg_left h1a her]

private theorem out_near {x w ρ r m1 m2 o εr um ηm uo ηo : ℝ} (hum : 0 ≤ um) (huo : 0 ≤ uo)
    (hr : |r - ρ| ≤ εr * |ρ|) (h5 : |m1 - x * r| ≤ um * |x * r| + ηm)
    (h6 : |m2 - m1 * w| ≤ um * |m1 * w| + ηm) (h7 : |o - m2| ≤ uo * |m2| + ηo) :
    |o - x * ρ * w| ≤ compErr uo (compErr um (compErr um εr)) * |x * ρ * w| +
      ((1 + uo) * ((1 + um) * (ηm * |w|) + ηm) + ηo) := by
  have b1 := near_mul_left x (show |r - ρ| ≤ εr * |ρ| + 0 by linarith)
  have b2 := near_comp hum h5 b1
  have b3 := near_mul w b2
  have b4 := near_comp hum h6 b3
  have b5 := near_comp huo h7 b4
  refine b5.trans (le_of_eq ?_)
  ring

/-- The relative error of RMSNorm's output:
`compErr uo (compErr um (compErr um (rsqrtErr er denomErr)))` (the output rounding, the two
multiplies, the inverse square root, the denominator). -/
noncomputable def rmsErr (εT δT ed δd ua ηa n eps er um uo : ℝ) : ℝ :=
  compErr uo (compErr um (compErr um (rsqrtErr er (denomErr εT δT ed δd ua ηa n eps))))

private theorem rms_near {T T' q s' r m1 m2 o x w n eps εT δT ed δd ua ηa er um ηm uo ηo : ℝ}
    (hT : 0 ≤ T) (hn : 0 < n) (heps : 0 < eps) (hεT : 0 ≤ εT) (hδT : 0 ≤ δT) (hed : 0 ≤ ed)
    (hδd : 0 ≤ δd) (hua : 0 ≤ ua) (hηa : 0 ≤ ηa) (her : 0 ≤ er) (hum : 0 ≤ um) (huo : 0 ≤ uo)
    (hεs : denomErr εT δT ed δd ua ηa n eps < 1)
    (h1 : |T' - T| ≤ εT * T + δT) (h2 : |q - T' / n| ≤ ed * |T' / n| + δd)
    (h3 : |s' - (q + eps)| ≤ ua * |q + eps| + ηa)
    (h4 : |r - 1 / Real.sqrt s'| ≤ er * (1 / Real.sqrt s'))
    (h5 : |m1 - x * r| ≤ um * |x * r| + ηm) (h6 : |m2 - m1 * w| ≤ um * |m1 * w| + ηm)
    (h7 : |o - m2| ≤ uo * |m2| + ηo) :
    |o - x * (1 / Real.sqrt (T / n + eps)) * w| ≤
      rmsErr εT δT ed δd ua ηa n eps er um uo * |x * (1 / Real.sqrt (T / n + eps)) * w| +
        ((1 + uo) * ((1 + um) * (ηm * |w|) + ηm) + ηo) := by
  have hs0 : 0 < T / n + eps := by have := div_nonneg hT hn.le; linarith
  have hd := denom_near hT hn heps hεT hδT hed hδd hua hηa h1 h2 h3
  have hd0 : 0 ≤ denomErr εT δT ed δd ua ηa n eps :=
    add_nonneg (comp_nonneg hua (add_nonneg (comp_nonneg hed hεT)
      (div_nonneg (add_nonneg (mul_nonneg (by linarith) (div_nonneg hδT hn.le)) hδd)
        heps.le))) (div_nonneg hηa heps.le)
  have hrs := rsqrt_near hs0 hd0 hεs her hd h4
  have hρ : 0 < 1 / Real.sqrt (T / n + eps) := one_div_pos.mpr (Real.sqrt_pos.mpr hs0)
  exact out_near hum huo (by rw [abs_of_pos hρ]; exact hrs) h5 h6 h7

private theorem le_of_rel {s' S D a e c : ℝ} (hd : |s' - S| ≤ D * S) (hD : D ≤ a) (hS : e ≤ S)
    (ha : a ≤ 1) (he : 0 ≤ e) (hc : c ≤ (1 - a) * e) : c ≤ s' := by
  have h0 := (abs_le.mp hd).1
  have k1 := mul_le_mul_of_nonneg_right hD (he.trans hS)
  have k2 := mul_le_mul_of_nonneg_left hS (sub_nonneg.mpr ha)
  linarith

/-- An approximate division `dv` within `ed · |a / b| + δd` of `a / b`, for every `b` with
`lo ≤ |b| ≤ hi` and every `a` with `|a| ≤ A`. -/
def DivNear (ed δd lo hi A : ℝ) (dv : ℝ → ℝ → ℝ) : Prop :=
  ∀ a b : ℝ, lo ≤ |b| → |b| ≤ hi → |a| ≤ A → |dv a b - a / b| ≤ ed * |a / b| + δd

/-- An approximate inverse square root `rs` within `er · (1 / √a)` of `1 / √a`, for every
`a ≥ lo`. -/
def RsqrtNear (er lo : ℝ) (rs : ℝ → ℝ) : Prop :=
  ∀ a : ℝ, lo ≤ a → |rs a - 1 / Real.sqrt a| ≤ er * (1 / Real.sqrt a)

/-- **RmsNorm after the reduction**: for every reduction result `T'` within `εT · T + δT` of the
exact sum `T ≥ 0` (`εT, δT ≥ 0`) with `|T'| ≤ A`; every division `dv` meeting
`DivNear ed δd lo hi A` and divisor `n > 0` with `lo ≤ n ≤ hi`; every format and rule `re` of
the add of `eps > 0`, `rm` of the two multiplies and `ro` of the output, with
`NumRule.ErrLe` constants `(ua, ηa)`, `(um, ηm)` and `(uo, ηo)`; every inverse square root `rs`
meeting `RsqrtNear er lr` with `denomErr < 1` and `lr ≤ (1 - denomErr) · eps`; every `x` and `w`;
and every word `s` meeting `re` at `dv T' n + eps`, `m1` meeting `rm` at `x · rs s`, `m2`
meeting `rm` at `m1 · w` and `o` meeting `ro` at `m2`: the output `o` is within
`rmsErr · |y| + ((1 + uo) ((1 + um) (ηm |w|) + ηm) + ηo)` of
`y = x · (1 / √(T / n + eps)) · w`. -/
theorem post_near {fa fm fout : FloatFormat} {re : NumRule fa} {rm : NumRule fm}
    {ro : NumRule fout} {ua ηa um ηm uo ηo : ℝ} (hre : re.ErrLe ua ηa) (hrm : rm.ErrLe um ηm)
    (hro : ro.ErrLe uo ηo) {dv : ℝ → ℝ → ℝ} {rs : ℝ → ℝ}
    {T T' εT δT ed δd lo hi A er lr n eps x w : ℝ} (hT : 0 ≤ T)
    (hεT : 0 ≤ εT) (hδT : 0 ≤ δT) (hed : 0 ≤ ed) (hδd : 0 ≤ δd) (hua : 0 ≤ ua) (hηa : 0 ≤ ηa)
    (her : 0 ≤ er) (hum : 0 ≤ um) (huo : 0 ≤ uo) (hn : 0 < n) (heps : 0 < eps)
    (hdv : DivNear ed δd lo hi A dv) (hrs : RsqrtNear er lr rs) (hlo : lo ≤ n) (hhi : n ≤ hi)
    (hD : denomErr εT δT ed δd ua ηa n eps < 1)
    (hlr : lr ≤ (1 - denomErr εT δT ed δd ua ηa n eps) * eps)
    (h1 : |T' - T| ≤ εT * T + δT) (hA : |T'| ≤ A) {s : Model fa} {m1 m2 : Model fm}
    {o : Model fout} (hs : re.Meets (dv T' n + eps) s) (hm1 : rm.Meets (x * rs s.toReal) m1)
    (hm2 : rm.Meets (m1.toReal * w) m2) (ho : ro.Meets m2.toReal o) :
    |o.toReal - x * (1 / Real.sqrt (T / n + eps)) * w| ≤
      rmsErr εT δT ed δd ua ηa n eps er um uo * |x * (1 / Real.sqrt (T / n + eps)) * w| +
        ((1 + uo) * ((1 + um) * (ηm * |w|) + ηm) + ηo) := by
  have h2 : |dv T' n - T' / n| ≤ ed * |T' / n| + δd :=
    hdv T' n (by rw [abs_of_pos hn]; exact hlo) (by rw [abs_of_pos hn]; exact hhi) hA
  have h3 := hre _ s hs
  have hd := denom_near hT hn heps hεT hδT hed hδd hua hηa h1 h2 h3
  have hS : eps ≤ T / n + eps := by have := div_nonneg hT hn.le; linarith
  have hls : lr ≤ s.toReal := le_of_rel hd le_rfl hS hD.le heps.le hlr
  exact rms_near hT hn heps hεT hδT hed hδd hua hηa her hum huo hD h1 h2 h3 (hrs _ hls)
    (hrm _ _ hm1) (hrm _ _ hm2) (hro _ _ ho)

/-- **The two reads as a division and an inverse square root, at reads to reals**: `Rms.read_near`
with the reads' results any reals, `q` within `ud · |dv T' n| + ηd` of `dv T' n` and `r` within
`ur · |rs s| + ηr` of `rs s`: a rule's word of a format (`Rms.read_near`), or no read at all
(`q = dv T' n` and `r = rs s`, at `ud = ηd = ur = ηr = 0`). -/
theorem read_near_real {fa : FloatFormat} {re : NumRule fa} {ud ηd ua ηa ur ηr : ℝ}
    (hre : re.ErrLe ua ηa) {dv : ℝ → ℝ → ℝ} {rs : ℝ → ℝ} {T' ed δd lo hi A er lr n eps S : ℝ}
    (hed : 0 ≤ ed) (hδd : 0 ≤ δd) (hud : 0 ≤ ud) (hηd : 0 ≤ ηd) (hua : 0 ≤ ua) (her : 0 ≤ er)
    (hur : 0 ≤ ur) (hηr : 0 ≤ ηr) (hn : 0 < n) (heps : 0 < eps) (hlr0 : 0 < lr)
    (hdv : DivNear ed δd lo hi A dv) (hrs : RsqrtNear er lr rs) (hlo : lo ≤ n) (hhi : n ≤ hi)
    (hS : (1 + ua) * ((1 + compErr ud ed) * (A / n) + ((1 + ud) * δd + ηd) + eps) + ηa ≤ S)
    (hA : |T'| ≤ A) {q : ℝ} {s : Model fa} {r : ℝ} (hq : |q - dv T' n| ≤ ud * |dv T' n| + ηd)
    (hs : re.Meets (q + eps) s) (hr : |r - rs s.toReal| ≤ ur * |rs s.toReal| + ηr) :
    DivNear (compErr ud ed) ((1 + ud) * δd + ηd) lo hi A
        (fun a b => if a = T' ∧ b = n then q else dv a b) ∧
      RsqrtNear (compErr ur er + ηr * Real.sqrt S) lr
        (fun a => if a = s.toReal then r else rs a) := by
  have hce : ed ≤ compErr ud ed := by unfold compErr; nlinarith [mul_nonneg hud hed]
  have hcr : er ≤ compErr ur er + ηr * Real.sqrt S := by
    have := mul_nonneg hηr (Real.sqrt_nonneg S); unfold compErr; nlinarith [mul_nonneg hur her]
  have h2 : |q - T' / n| ≤ compErr ud ed * |T' / n| + ((1 + ud) * δd + ηd) :=
    near_comp hud hq
      (hdv T' n (by rw [abs_of_pos hn]; exact hlo) (by rw [abs_of_pos hn]; exact hhi) hA)
  refine ⟨fun a b hb1 hb2 ha => ?_, fun a ha => ?_⟩
  · dsimp only
    split_ifs with h
    · obtain ⟨rfl, rfl⟩ := h
      exact h2
    · have e1 := hdv a b hb1 hb2 ha
      have e2 := mul_le_mul_of_nonneg_right hce (abs_nonneg (a / b))
      nlinarith [mul_nonneg hud hδd]
  · dsimp only
    split_ifs with h
    · subst h
      have hs0 : 0 < s.toReal := lt_of_lt_of_le hlr0 ha
      have hTn : |T' / n| ≤ A / n := by
        rw [abs_div, abs_of_pos hn]; exact div_le_div_of_nonneg_right hA hn.le
      have hqb : |q + eps| ≤
          (1 + compErr ud ed) * (A / n) + ((1 + ud) * δd + ηd) + eps := by
        have e1 := abs_sub_abs_le_abs_sub q (T' / n)
        have e2 := mul_le_mul_of_nonneg_left hTn
          (by linarith [comp_nonneg hud hed] : (0 : ℝ) ≤ 1 + compErr ud ed)
        have e3 := abs_add_le q eps
        rw [abs_of_pos heps] at e3
        linarith
      have hsS : s.toReal ≤ S := by
        have e0 := hre _ s hs
        have e1 := abs_sub_abs_le_abs_sub s.toReal (q + eps)
        have e2 := mul_le_mul_of_nonneg_left hqb hua
        have e3 := le_abs_self s.toReal
        linarith
      have hρ : 0 < 1 / Real.sqrt s.toReal := one_div_pos.mpr (Real.sqrt_pos.mpr hs0)
      have e2 := near_comp hur hr
        (show |rs s.toReal - 1 / Real.sqrt s.toReal| ≤ er * |1 / Real.sqrt s.toReal| + 0 by
          rw [abs_of_pos hρ]; linarith [hrs _ ha])
      rw [abs_of_pos hρ] at e2
      have e3 : ηr ≤ ηr * Real.sqrt S * (1 / Real.sqrt s.toReal) := by
        rw [mul_one_div, le_div_iff₀ (Real.sqrt_pos.mpr hs0)]
        exact mul_le_mul_of_nonneg_left (Real.sqrt_le_sqrt hsS) hηr
      linarith
    · have e1 := hrs a ha
      have e2 := mul_le_mul_of_nonneg_right hcr (one_div_nonneg.2 (Real.sqrt_nonneg a))
      linarith

/-- **The two reads as a division and an inverse square root**: under `Rms.post_near_read`'s
premises on the division `dv`, the inverse square root `rs` and the reads `rd` and `rr`, with
`|T'| ≤ A` and words `q`, `s` and `r` meeting `rd` at `dv T' n`, `re` at `q + eps` and `rr` at
`rs s`, the division `dv` with the value `q` at `(T', n)` meets `DivNear` at `compErr ud ed` and
`(1 + ud) δd + ηd`, and the inverse square root `rs` with the value `r` at `s` meets `RsqrtNear` at
`compErr ur er + ηr · √S`. So `Rms.post_near_read` is `Rms.post_near` and
`OrderSet.rms_family_read` is `OrderSet.rms_family` at those two. -/
theorem read_near {fd fa fr : FloatFormat} {rd : NumRule fd} {re : NumRule fa}
    {rr : NumRule fr} {ud ηd ua ηa ur ηr : ℝ} (hrd : rd.ErrLe ud ηd) (hre : re.ErrLe ua ηa)
    (hrr : rr.ErrLe ur ηr) {dv : ℝ → ℝ → ℝ} {rs : ℝ → ℝ} {T' ed δd lo hi A er lr n eps S : ℝ}
    (hed : 0 ≤ ed) (hδd : 0 ≤ δd) (hud : 0 ≤ ud) (hηd : 0 ≤ ηd) (hua : 0 ≤ ua) (her : 0 ≤ er)
    (hur : 0 ≤ ur) (hηr : 0 ≤ ηr) (hn : 0 < n) (heps : 0 < eps) (hlr0 : 0 < lr)
    (hdv : DivNear ed δd lo hi A dv) (hrs : RsqrtNear er lr rs) (hlo : lo ≤ n) (hhi : n ≤ hi)
    (hS : (1 + ua) * ((1 + compErr ud ed) * (A / n) + ((1 + ud) * δd + ηd) + eps) + ηa ≤ S)
    (hA : |T'| ≤ A) {q : Model fd} {s : Model fa} {r : Model fr} (hq : rd.Meets (dv T' n) q)
    (hs : re.Meets (q.toReal + eps) s) (hr : rr.Meets (rs s.toReal) r) :
    DivNear (compErr ud ed) ((1 + ud) * δd + ηd) lo hi A
        (fun a b => if a = T' ∧ b = n then q.toReal else dv a b) ∧
      RsqrtNear (compErr ur er + ηr * Real.sqrt S) lr
        (fun a => if a = s.toReal then r.toReal else rs a) :=
  read_near_real hre hed hδd hud hηd hua her hur hηr hn heps hlr0 hdv hrs hlo hhi hS hA
    (hrd _ q hq) hs (hrr _ r hr)

/-- **RMSNorm after the reduction, with both reads rounded** (the adapter's `rms_family_read`
step): `Rms.post_near` with the division's result read through a rule `rd` of a format `fd`
(`NumRule.ErrLe ud ηd`) into a word `q`, the add of `eps` at `q`, and the inverse square root's
result read through a rule `rr` of a format `fr` (`NumRule.ErrLe ur ηr`) into a word `r`, the
first multiply at `r`; with `lr > 0`, at the read constants `ed' = compErr ud ed`,
`δd' = (1 + ud) δd + ηd` and `er' = compErr ur er + ηr · √S`, for every
`S ≥ (1 + ua) ((1 + ed') (A / n) + δd' + eps) + ηa` (a bound of the add's word `s`). -/
theorem post_near_read {fd fa fr fm fout : FloatFormat} {rd : NumRule fd} {re : NumRule fa}
    {rr : NumRule fr} {rm : NumRule fm} {ro : NumRule fout} {ud ηd ua ηa ur ηr um ηm uo ηo : ℝ}
    (hrd : rd.ErrLe ud ηd) (hre : re.ErrLe ua ηa) (hrr : rr.ErrLe ur ηr) (hrm : rm.ErrLe um ηm)
    (hro : ro.ErrLe uo ηo) {dv : ℝ → ℝ → ℝ} {rs : ℝ → ℝ}
    {T T' εT δT ed δd lo hi A er lr n eps S x w : ℝ} (hT : 0 ≤ T)
    (hεT : 0 ≤ εT) (hδT : 0 ≤ δT) (hed : 0 ≤ ed) (hδd : 0 ≤ δd) (hud : 0 ≤ ud) (hηd : 0 ≤ ηd)
    (hua : 0 ≤ ua) (hηa : 0 ≤ ηa) (her : 0 ≤ er) (hur : 0 ≤ ur) (hηr : 0 ≤ ηr) (hum : 0 ≤ um)
    (huo : 0 ≤ uo) (hn : 0 < n) (heps : 0 < eps) (hlr0 : 0 < lr)
    (hdv : DivNear ed δd lo hi A dv) (hrs : RsqrtNear er lr rs) (hlo : lo ≤ n) (hhi : n ≤ hi)
    (hD : denomErr εT δT (compErr ud ed) ((1 + ud) * δd + ηd) ua ηa n eps < 1)
    (hlr : lr ≤ (1 - denomErr εT δT (compErr ud ed) ((1 + ud) * δd + ηd) ua ηa n eps) * eps)
    (hS : (1 + ua) * ((1 + compErr ud ed) * (A / n) + ((1 + ud) * δd + ηd) + eps) + ηa ≤ S)
    (h1 : |T' - T| ≤ εT * T + δT) (hA : |T'| ≤ A) {q : Model fd} {s : Model fa} {r : Model fr}
    {m1 m2 : Model fm} {o : Model fout} (hq : rd.Meets (dv T' n) q)
    (hs : re.Meets (q.toReal + eps) s) (hr : rr.Meets (rs s.toReal) r)
    (hm1 : rm.Meets (x * r.toReal) m1) (hm2 : rm.Meets (m1.toReal * w) m2)
    (ho : ro.Meets m2.toReal o) :
    |o.toReal - x * (1 / Real.sqrt (T / n + eps)) * w| ≤
      rmsErr εT δT (compErr ud ed) ((1 + ud) * δd + ηd) ua ηa n eps
          (compErr ur er + ηr * Real.sqrt S) um uo * |x * (1 / Real.sqrt (T / n + eps)) * w| +
        ((1 + uo) * ((1 + um) * (ηm * |w|) + ηm) + ηo) := by
  have hR := read_near hrd hre hrr hed hδd hud hηd hua her hur hηr hn heps hlr0 hdv hrs hlo hhi
    hS hA hq hs hr
  exact post_near hre hrm hro hT hεT hδT (comp_nonneg hud hed)
    (add_nonneg (mul_nonneg (by linarith) hδd) hηd) hua hηa
    (add_nonneg (comp_nonneg hur her) (mul_nonneg hηr (Real.sqrt_nonneg _))) hum huo hn heps hR.1
    hR.2 hlo hhi hD hlr h1 hA (by simpa using hs) (by simpa using hm1) hm2 ho

/-- **RMSNorm's step words exist, with each read a rounding parameter**: `Rms.exists_words_read`
with the two reads any relations `Rd` and `Rr` from the exact value to a real within
`ud · |·| + ηd` (`hRd`) and `ur · |·| + ηr` (`hRr`) of it, each with a result at every exact
value in its range (`hfd`: `|dv T' n| ≤ (1 + ed) (A / n) + δd`; `hfr`: `|rs s| ≤ (1 + er) / √lr`):
a rule's word of a format and its value (`Rms.exists_words_read`), or the exact value itself
(no read, `Rms.exists_words`). There are reads `q` and `r` and words `s`, `m1`, `m2` and `o`,
each at the exact result of the step before. -/
theorem exists_words_round {fa fm fout : FloatFormat} {re : NumRule fa} {rm : NumRule fm}
    {ro : NumRule fout} {ud ηd ua ηa ur ηr um ηm : ℝ} {Rd Rr : ℝ → ℝ → Prop}
    (hRd : ∀ v y, Rd v y → |y - v| ≤ ud * |v| + ηd) (hre : re.ErrLe ua ηa)
    (hRr : ∀ v y, Rr v y → |y - v| ≤ ur * |v| + ηr) (hrm : rm.ErrLe um ηm)
    {ma mm mo : Model.IEEERoundingMode} {msa msm mso : List Model.IEEERoundingMode}
    (hre' : re.modes = some (ma :: msa)) (hrm' : rm.modes = some (mm :: msm))
    (hro' : ro.modes = some (mo :: mso))
    {dv : ℝ → ℝ → ℝ} {rs : ℝ → ℝ} {T T' εT δT ed δd lo hi A er lr n eps S x w X W : ℝ}
    (hT : 0 ≤ T) (hεT : 0 ≤ εT) (hδT : 0 ≤ δT) (hed : 0 ≤ ed) (hδd : 0 ≤ δd) (hud : 0 ≤ ud)
    (hηd : 0 ≤ ηd) (hua : 0 ≤ ua) (hηa : 0 ≤ ηa) (her : 0 ≤ er) (hur : 0 ≤ ur) (hηr : 0 ≤ ηr)
    (hum : 0 ≤ um) (hn : 0 < n) (heps : 0 < eps) (hlr0 : 0 < lr)
    (hdv : DivNear ed δd lo hi A dv) (hrs : RsqrtNear er lr rs) (hlo : lo ≤ n) (hhi : n ≤ hi)
    (hD : denomErr εT δT (compErr ud ed) ((1 + ud) * δd + ηd) ua ηa n eps < 1)
    (hlr : lr ≤ (1 - denomErr εT δT (compErr ud ed) ((1 + ud) * δd + ηd) ua ηa n eps) * eps)
    (hS : (1 + ua) * ((1 + compErr ud ed) * (A / n) + ((1 + ud) * δd + ηd) + eps) + ηa ≤ S)
    (h1 : |T' - T| ≤ εT * T + δT) (hA : |T'| ≤ A) (hx : |x| ≤ X) (hw : |w| ≤ W)
    (hfd : ∀ v, |v| ≤ (1 + ed) * (A / n) + δd → ∃ y, Rd v y)
    (hfa : (1 + compErr ud ed) * (A / n) + ((1 + ud) * δd + ηd) + eps ≤
      (Model.posMaxFinite fa).toReal)
    (hfr : ∀ v, |v| ≤ (1 + er) / Real.sqrt lr → ∃ y, Rr v y)
    (hfm1 : X * ((1 + (compErr ur er + ηr * Real.sqrt S)) / Real.sqrt lr) ≤
      (Model.posMaxFinite fm).toReal)
    (hfm2 : ((1 + um) * (X * ((1 + (compErr ur er + ηr * Real.sqrt S)) / Real.sqrt lr)) + ηm) *
      W ≤ (Model.posMaxFinite fm).toReal)
    (hfo : (1 + um) * (((1 + um) * (X * ((1 + (compErr ur er + ηr * Real.sqrt S)) /
      Real.sqrt lr)) + ηm) * W) + ηm ≤ (Model.posMaxFinite fout).toReal) :
    ∃ (q : ℝ) (s : Model fa) (r : ℝ) (m1 m2 : Model fm) (o : Model fout),
      Rd (dv T' n) q ∧ re.Meets (q + eps) s ∧ Rr (rs s.toReal) r ∧
      rm.Meets (x * r) m1 ∧ rm.Meets (m1.toReal * w) m2 ∧ ro.Meets m2.toReal o := by
  have hc0 : 0 ≤ compErr ud ed := comp_nonneg hud hed
  have hδ0 : 0 ≤ (1 + ud) * δd + ηd := add_nonneg (mul_nonneg (by linarith) hδd) hηd
  have h2 : |dv T' n - T' / n| ≤ ed * |T' / n| + δd :=
    hdv T' n (by rw [abs_of_pos hn]; exact hlo) (by rw [abs_of_pos hn]; exact hhi) hA
  have hTn : |T' / n| ≤ A / n := by
    rw [abs_div, abs_of_pos hn]; exact div_le_div_of_nonneg_right hA hn.le
  have hdq : |dv T' n| ≤ (1 + ed) * (A / n) + δd := by
    have e1 := abs_sub_abs_le_abs_sub (dv T' n) (T' / n)
    have e2 := mul_le_mul_of_nonneg_left hTn (show (0 : ℝ) ≤ 1 + ed by linarith)
    linarith
  obtain ⟨q, hq⟩ := hfd _ hdq
  have h2' := near_comp hud (hRd _ q hq) h2
  have hqb : |q + eps| ≤ (1 + compErr ud ed) * (A / n) + ((1 + ud) * δd + ηd) + eps := by
    have e1 := abs_sub_abs_le_abs_sub q (T' / n)
    have e2 := mul_le_mul_of_nonneg_left hTn (by linarith : (0 : ℝ) ≤ 1 + compErr ud ed)
    have e3 := abs_add_le q eps
    rw [abs_of_pos heps] at e3
    linarith
  obtain ⟨s, -, hs⟩ := NumRule.exists_meets_of_modes hre' (hqb.trans hfa)
  have h3 := hre _ s hs
  have hd := denom_near hT hn heps hεT hδT hc0 hδ0 hua hηa h1 h2' h3
  have hS0 : eps ≤ T / n + eps := by have := div_nonneg hT hn.le; linarith
  have hls : lr ≤ s.toReal := le_of_rel hd le_rfl hS0 hD.le heps.le hlr
  have hs0 : 0 < s.toReal := lt_of_lt_of_le hlr0 hls
  have hsS : s.toReal ≤ S := by
    have e1 := abs_sub_abs_le_abs_sub s.toReal (q + eps)
    have e2 := mul_le_mul_of_nonneg_left hqb hua
    have e3 := le_abs_self s.toReal
    linarith
  have hinv : 1 / Real.sqrt s.toReal ≤ 1 / Real.sqrt lr :=
    one_div_le_one_div_of_le (Real.sqrt_pos.2 hlr0) (Real.sqrt_le_sqrt hls)
  have hrsb := hrs _ hls
  have hρ : 0 < 1 / Real.sqrt s.toReal := one_div_pos.mpr (Real.sqrt_pos.mpr hs0)
  have hR : |rs s.toReal| ≤ (1 + er) / Real.sqrt lr := by
    have e1 := abs_sub_abs_le_abs_sub (rs s.toReal) (1 / Real.sqrt s.toReal)
    rw [abs_of_pos hρ] at e1
    have e2 := mul_le_mul_of_nonneg_left hinv (show (0 : ℝ) ≤ 1 + er by linarith)
    rw [div_eq_mul_one_div (1 + er)]
    linarith
  obtain ⟨r, hr⟩ := hfr _ hR
  have h4 : |r - 1 / Real.sqrt s.toReal| ≤
      (compErr ur er + ηr * Real.sqrt S) * (1 / Real.sqrt s.toReal) := by
    have e2 := near_comp hur (hRr _ r hr)
      (show |rs s.toReal - 1 / Real.sqrt s.toReal| ≤ er * |1 / Real.sqrt s.toReal| + 0 by
        rw [abs_of_pos hρ]; linarith)
    rw [abs_of_pos hρ] at e2
    have e3 : ηr ≤ ηr * Real.sqrt S * (1 / Real.sqrt s.toReal) := by
      rw [mul_one_div, le_div_iff₀ (Real.sqrt_pos.mpr hs0)]
      exact mul_le_mul_of_nonneg_left (Real.sqrt_le_sqrt hsS) hηr
    linarith
  have he0 : 0 ≤ compErr ur er + ηr * Real.sqrt S :=
    add_nonneg (comp_nonneg hur her) (mul_nonneg hηr (Real.sqrt_nonneg _))
  have hR' : |r| ≤ (1 + (compErr ur er + ηr * Real.sqrt S)) / Real.sqrt lr := by
    have e1 := abs_sub_abs_le_abs_sub r (1 / Real.sqrt s.toReal)
    rw [abs_of_pos hρ] at e1
    have e2 := mul_le_mul_of_nonneg_left hinv
      (show (0 : ℝ) ≤ 1 + (compErr ur er + ηr * Real.sqrt S) by linarith)
    rw [div_eq_mul_one_div (1 + (compErr ur er + ηr * Real.sqrt S))]
    linarith
  have hK1 : |x * r| ≤ X * ((1 + (compErr ur er + ηr * Real.sqrt S)) / Real.sqrt lr) := by
    rw [abs_mul]
    exact mul_le_mul hx hR' (abs_nonneg _) ((abs_nonneg x).trans hx)
  obtain ⟨m1, -, hm1⟩ := NumRule.exists_meets_of_modes hrm' (hK1.trans hfm1)
  have hM1 : |m1.toReal| ≤
      (1 + um) * (X * ((1 + (compErr ur er + ηr * Real.sqrt S)) / Real.sqrt lr)) + ηm := by
    have e1 := hrm _ _ hm1
    have e2 := abs_sub_abs_le_abs_sub m1.toReal (x * r)
    have e3 := mul_le_mul_of_nonneg_left hK1 (show (0 : ℝ) ≤ 1 + um by linarith)
    linarith
  have hK2 : |m1.toReal * w| ≤
      ((1 + um) * (X * ((1 + (compErr ur er + ηr * Real.sqrt S)) / Real.sqrt lr)) + ηm) * W := by
    rw [abs_mul]
    exact mul_le_mul hM1 hw (abs_nonneg _) ((abs_nonneg _).trans hM1)
  obtain ⟨m2, -, hm2⟩ := NumRule.exists_meets_of_modes hrm' (hK2.trans hfm2)
  have hM2 : |m2.toReal| ≤ (1 + um) * (((1 + um) * (X * ((1 + (compErr ur er + ηr *
      Real.sqrt S)) / Real.sqrt lr)) + ηm) * W) + ηm := by
    have e1 := hrm _ _ hm2
    have e2 := abs_sub_abs_le_abs_sub m2.toReal (m1.toReal * w)
    have e3 := mul_le_mul_of_nonneg_left hK2 (show (0 : ℝ) ≤ 1 + um by linarith)
    linarith
  obtain ⟨o, -, ho⟩ := NumRule.exists_meets_of_modes hro' (hM2.trans hfo)
  exact ⟨q, s, r, m1, m2, o, hq, hs, hr, hm1, hm2, ho⟩

/-- **RMSNorm's step words exist on inputs in range**: under `Rms.post_near`'s
premises on the reduction result `T'`, the division and the inverse square root (with `lr > 0`),
for every rule of the add, of the multiplies and of the output that has a rounding mode (`cr` in
every mode, `faithful`, `stochastic`, `oneOf (m :: ms)`), every `x` and `w` with `|x| ≤ X` and
`|w| ≤ W`, if the bounds of the steps' exact values in the inputs alone are within the formats'
largest finite values (`hfa`: `|dv T' n + eps| ≤ (1 + ed) (A / n) + δd + eps`; `hfm1`:
`|x · rs s| ≤ X (1 + er) / √lr`; `hfm2` and `hfo`, the next two steps through `rm`'s error),
there are words `s`, `m1`, `m2` and `o` meeting the four rules, each at the exact result of the
step before (`NumRule.exists_meets_of_modes` at each step; `s ≥ lr` as in `Rms.post_near`). -/
theorem exists_words {fa fm fout : FloatFormat} {re : NumRule fa} {rm : NumRule fm}
    {ro : NumRule fout} {ua ηa um ηm : ℝ} (hre : re.ErrLe ua ηa) (hrm : rm.ErrLe um ηm)
    {ma mm mo : Model.IEEERoundingMode} {msa msm mso : List Model.IEEERoundingMode}
    (hre' : re.modes = some (ma :: msa)) (hrm' : rm.modes = some (mm :: msm))
    (hro' : ro.modes = some (mo :: mso)) {dv : ℝ → ℝ → ℝ} {rs : ℝ → ℝ}
    {T T' εT δT ed δd lo hi A er lr n eps x w X W : ℝ} (hT : 0 ≤ T)
    (hεT : 0 ≤ εT) (hδT : 0 ≤ δT) (hed : 0 ≤ ed) (hδd : 0 ≤ δd) (hua : 0 ≤ ua) (hηa : 0 ≤ ηa)
    (her : 0 ≤ er) (hum : 0 ≤ um) (hn : 0 < n) (heps : 0 < eps) (hlr0 : 0 < lr)
    (hdv : DivNear ed δd lo hi A dv) (hrs : RsqrtNear er lr rs) (hlo : lo ≤ n) (hhi : n ≤ hi)
    (hD : denomErr εT δT ed δd ua ηa n eps < 1)
    (hlr : lr ≤ (1 - denomErr εT δT ed δd ua ηa n eps) * eps)
    (h1 : |T' - T| ≤ εT * T + δT) (hA : |T'| ≤ A) (hx : |x| ≤ X) (hw : |w| ≤ W)
    (hfa : (1 + ed) * (A / n) + δd + eps ≤ (Model.posMaxFinite fa).toReal)
    (hfm1 : X * ((1 + er) / Real.sqrt lr) ≤ (Model.posMaxFinite fm).toReal)
    (hfm2 : ((1 + um) * (X * ((1 + er) / Real.sqrt lr)) + ηm) * W ≤
      (Model.posMaxFinite fm).toReal)
    (hfo : (1 + um) * (((1 + um) * (X * ((1 + er) / Real.sqrt lr)) + ηm) * W) + ηm ≤
      (Model.posMaxFinite fout).toReal) :
    ∃ (s : Model fa) (m1 m2 : Model fm) (o : Model fout), re.Meets (dv T' n + eps) s ∧
      rm.Meets (x * rs s.toReal) m1 ∧ rm.Meets (m1.toReal * w) m2 ∧ ro.Meets m2.toReal o := by
  have e1 : compErr 0 ed = ed := by unfold compErr; ring
  have e2 : (1 + 0) * δd + 0 = δd := by ring
  have e3 : ∀ S : ℝ, compErr 0 er + 0 * Real.sqrt S = er := fun _ => by unfold compErr; ring
  obtain ⟨q, s, r, m1, m2, o, hq, hs, hr, hm1, hm2, ho⟩ := exists_words_round (ud := 0)
    (ηd := 0) (ur := 0) (ηr := 0) (Rd := fun v y => y = v) (Rr := fun v y => y = v)
    (by rintro v y rfl; simp) hre (by rintro v y rfl; simp) hrm hre' hrm' hro' hT hεT hδT hed
    hδd le_rfl le_rfl hua hηa her le_rfl le_rfl hum hn heps hlr0 hdv hrs hlo hhi
    (by rw [e1, e2]; exact hD) (by rw [e1, e2]; exact hlr) le_rfl h1 hA hx hw
    (fun v _ => ⟨v, rfl⟩) (by rw [e1, e2]; exact hfa) (fun v _ => ⟨v, rfl⟩)
    (by rw [e3]; exact hfm1) (by rw [e3]; exact hfm2) (by rw [e3]; exact hfo)
  subst hq hr
  exact ⟨s, m1, m2, o, hs, hm1, hm2, ho⟩

/-- **RMSNorm's step words exist with both reads rounded** (the adapter's
`rms_family_read_range`, its existence part): under `Rms.post_near_read`'s premises, every rule
with a rounding mode at the two reads, the add, the multiplies and the output, `|x| ≤ X` and
`|w| ≤ W`, if the steps' exact values, bounded in the inputs alone, are within their formats'
largest finite values (`hfd`: `|dv T' n| ≤ (1 + ed) (A / n) + δd`; `hfa`: the add at
`ed' = compErr ud ed`, `δd' = (1 + ud) δd + ηd`; `hfr`: `|rs s| ≤ (1 + er) / √lr`; `hfm1`,
`hfm2`, `hfo`: those of `Rms.exists_words` at `er' = compErr ur er + ηr · √S`), there are words
`q`, `s`, `r`, `m1`, `m2` and `o` meeting the six rules, each at the exact result of the step
before. -/
theorem exists_words_read {fd fa fr fm fout : FloatFormat} {rd : NumRule fd} {re : NumRule fa}
    {rr : NumRule fr} {rm : NumRule fm} {ro : NumRule fout} {ud ηd ua ηa ur ηr um ηm : ℝ}
    (hrd : rd.ErrLe ud ηd) (hre : re.ErrLe ua ηa) (hrr : rr.ErrLe ur ηr) (hrm : rm.ErrLe um ηm)
    {md ma mr mm mo : Model.IEEERoundingMode}
    {msd msa msr msm mso : List Model.IEEERoundingMode} (hrd' : rd.modes = some (md :: msd))
    (hre' : re.modes = some (ma :: msa)) (hrr' : rr.modes = some (mr :: msr))
    (hrm' : rm.modes = some (mm :: msm)) (hro' : ro.modes = some (mo :: mso))
    {dv : ℝ → ℝ → ℝ} {rs : ℝ → ℝ} {T T' εT δT ed δd lo hi A er lr n eps S x w X W : ℝ}
    (hT : 0 ≤ T) (hεT : 0 ≤ εT) (hδT : 0 ≤ δT) (hed : 0 ≤ ed) (hδd : 0 ≤ δd) (hud : 0 ≤ ud)
    (hηd : 0 ≤ ηd) (hua : 0 ≤ ua) (hηa : 0 ≤ ηa) (her : 0 ≤ er) (hur : 0 ≤ ur) (hηr : 0 ≤ ηr)
    (hum : 0 ≤ um) (hn : 0 < n) (heps : 0 < eps) (hlr0 : 0 < lr)
    (hdv : DivNear ed δd lo hi A dv) (hrs : RsqrtNear er lr rs) (hlo : lo ≤ n) (hhi : n ≤ hi)
    (hD : denomErr εT δT (compErr ud ed) ((1 + ud) * δd + ηd) ua ηa n eps < 1)
    (hlr : lr ≤ (1 - denomErr εT δT (compErr ud ed) ((1 + ud) * δd + ηd) ua ηa n eps) * eps)
    (hS : (1 + ua) * ((1 + compErr ud ed) * (A / n) + ((1 + ud) * δd + ηd) + eps) + ηa ≤ S)
    (h1 : |T' - T| ≤ εT * T + δT) (hA : |T'| ≤ A) (hx : |x| ≤ X) (hw : |w| ≤ W)
    (hfd : (1 + ed) * (A / n) + δd ≤ (Model.posMaxFinite fd).toReal)
    (hfa : (1 + compErr ud ed) * (A / n) + ((1 + ud) * δd + ηd) + eps ≤
      (Model.posMaxFinite fa).toReal)
    (hfr : (1 + er) / Real.sqrt lr ≤ (Model.posMaxFinite fr).toReal)
    (hfm1 : X * ((1 + (compErr ur er + ηr * Real.sqrt S)) / Real.sqrt lr) ≤
      (Model.posMaxFinite fm).toReal)
    (hfm2 : ((1 + um) * (X * ((1 + (compErr ur er + ηr * Real.sqrt S)) / Real.sqrt lr)) + ηm) *
      W ≤ (Model.posMaxFinite fm).toReal)
    (hfo : (1 + um) * (((1 + um) * (X * ((1 + (compErr ur er + ηr * Real.sqrt S)) /
      Real.sqrt lr)) + ηm) * W) + ηm ≤ (Model.posMaxFinite fout).toReal) :
    ∃ (q : Model fd) (s : Model fa) (r : Model fr) (m1 m2 : Model fm) (o : Model fout),
      rd.Meets (dv T' n) q ∧ re.Meets (q.toReal + eps) s ∧ rr.Meets (rs s.toReal) r ∧
      rm.Meets (x * r.toReal) m1 ∧ rm.Meets (m1.toReal * w) m2 ∧ ro.Meets m2.toReal o := by
  obtain ⟨_, s, _, m1, m2, o, ⟨q, hq, rfl⟩, hs, ⟨r, hr, rfl⟩, hm1, hm2, ho⟩ :=
    exists_words_round (Rd := fun v y => ∃ q : Model fd, rd.Meets v q ∧ q.toReal = y)
      (Rr := fun v y => ∃ r : Model fr, rr.Meets v r ∧ r.toReal = y)
      (by rintro v y ⟨q, hq, rfl⟩; exact hrd v q hq) hre
      (by rintro v y ⟨r, hr, rfl⟩; exact hrr v r hr) hrm hre' hrm' hro' hT hεT hδT hed hδd hud
      hηd hua hηa her hur hηr hum hn heps hlr0 hdv hrs hlo hhi hD hlr hS h1 hA hx hw
      (fun v hv => by
        obtain ⟨q, -, hq⟩ := NumRule.exists_meets_of_modes hrd' (hv.trans hfd)
        exact ⟨_, q, hq, rfl⟩) hfa
      (fun v hv => by
        obtain ⟨r, -, hr⟩ := NumRule.exists_meets_of_modes hrr' (hv.trans hfr)
        exact ⟨_, r, hr, rfl⟩) hfm1 hfm2 hfo
  exact ⟨q, s, r, m1, m2, o, hq, hs, hr, hm1, hm2, ho⟩

end Rms

/-! ## A tree whose partial sums stay in range yields a value -/

private theorem yields_aux {P u η Al Ar Nl Nr : ℝ} (hu : 0 ≤ u) (hη : 0 ≤ η) (hP : 1 ≤ P)
    (hAl : 0 ≤ Al) (hAr : 0 ≤ Ar) (hNl : 1 ≤ Nl) (hNr : 1 ≤ Nr) :
    P * (Al + (Nl - 1) * η) ≤ P * (1 + u) * (Al + Ar + (Nl + Nr - 1) * η) ∧
      P * (Ar + (Nr - 1) * η) ≤ P * (1 + u) * (Al + Ar + (Nl + Nr - 1) * η) := by
  have hQ : 0 ≤ Al + Ar + (Nl + Nr - 1) * η := by nlinarith
  have h1 := mul_nonneg (mul_nonneg (by linarith : (0 : ℝ) ≤ P) hu) hQ
  have h2 : 0 ≤ P * (Ar + Nr * η) := mul_nonneg (by linarith) (by nlinarith)
  have h3 : 0 ≤ P * (Al + Nl * η) := mul_nonneg (by linarith) (by nlinarith)
  constructor <;> nlinarith

private theorem yields_add_aux {P u η Al Ar Nl Nr a b sl sr : ℝ} (hu : 0 ≤ u) (hη : 0 ≤ η)
    (hP : 1 ≤ P) (hAl : 0 ≤ Al) (hAr : 0 ≤ Ar) (hsl : |sl| ≤ Al) (hsr : |sr| ≤ Ar)
    (el : |a - sl| ≤ (P - 1) * Al + (Nl - 1) * P * η)
    (er : |b - sr| ≤ (P - 1) * Ar + (Nr - 1) * P * η) (hNl : 1 ≤ Nl) (hNr : 1 ≤ Nr) :
    |a + b| ≤ P * (1 + u) * (Al + Ar + (Nl + Nr - 1) * η) := by
  have ha : |a| ≤ |sl| + |a - sl| := by have := abs_sub_abs_le_abs_sub a sl; linarith
  have hb : |b| ≤ |sr| + |b - sr| := by have := abs_sub_abs_le_abs_sub b sr; linarith
  have hab := abs_add_le a b
  have hQ : 0 ≤ Al + Ar + (Nl + Nr - 1) * η := by nlinarith
  have h1 := mul_nonneg (mul_nonneg (by linarith : (0 : ℝ) ≤ P) hu) hQ
  have h2 : 0 ≤ P * η := mul_nonneg (by linarith) hη
  nlinarith

/-- **A tree whose partial sums stay in range yields a value**: for every format,
every tree whose additions err by at most `u · |x| + η` (`u, η ≥ 0`) and have a rounding mode
(`cr` in every mode, `faithful`, `stochastic`, `oneOf (m :: ms)`), every leaf valuation `v` and
every `D` at or above the tree's depth, with `n` leaves, if
`(1 + u) ^ D · (Σ |v| + (n - 1) · η)` is at most the largest finite value of the format, the tree
yields a value. By induction: each addition's exact operand sum is within that bound
(`FTree.Yields.abs_sub_sum_le` on the operands), so `NumRule.exists_meets_of_modes` gives its
word. No grid and no exactness certificate is needed. -/
theorem FTree.AddsBy.exists_yields {u η : ℝ} (hu : 0 ≤ u) (hη : 0 ≤ η) {v : ι → ℝ}
    {t : FTree fo ι} (hr : t.AddsBy fun r => r.ErrLe u η ∧ ∃ m ms, r.modes = some (m :: ms))
    {D : ℕ} (hD : t.depth ≤ D)
    (hfin : (1 + u) ^ D * ((t.leaves.map fun i => |v i|).sum + ((t.leaves.length : ℝ) - 1) * η) ≤
      (Model.posMaxFinite fo).toReal) :
    ∃ y, t.Yields v y := by
  have key : ∀ l : List ι, |(l.map v).sum| ≤ (l.map fun i => |v i|).sum := by
    intro l
    induction l with
    | nil => simp
    | cons i l ih =>
      simp only [List.map_cons, List.sum_cons]
      exact (abs_add_le _ _).trans (add_le_add le_rfl ih)
  induction hr generalizing D with
  | leaf i => exact ⟨v i, .leaf i⟩
  | @add r l r' hP hAl hAr ihl ihr =>
    simp only [FTree.depth] at hD
    obtain ⟨D', rfl⟩ : ∃ D', D = D' + 1 := ⟨D - 1, by omega⟩
    have nl := hAl.depth_lt
    have nr := hAr.depth_lt
    have hNl : (1 : ℝ) ≤ l.leaves.length := by exact_mod_cast (show 1 ≤ l.leaves.length by omega)
    have hNr : (1 : ℝ) ≤ r'.leaves.length := by
      exact_mod_cast (show 1 ≤ r'.leaves.length by omega)
    simp only [FTree.leaves, List.map_append, List.sum_append, List.length_append,
      Nat.cast_add] at hfin
    rw [pow_succ] at hfin
    have hsl := key l.leaves
    have hsr := key r'.leaves
    have hP1 : 1 ≤ (1 + u) ^ D' := one_le_pow₀ (by linarith)
    obtain ⟨hb1, hb2⟩ := yields_aux hu hη hP1 ((abs_nonneg _).trans hsl)
      ((abs_nonneg _).trans hsr) hNl hNr
    obtain ⟨a, ha⟩ := ihl (D := D') (by omega) (by linarith)
    obtain ⟨b, hb⟩ := ihr (D := D') (by omega) (by linarith)
    have el := ha.abs_sub_sum_le hu hη (hAl.mono fun _ h => h.1) (D := D') (by omega)
    have er := hb.abs_sub_sum_le hu hη (hAr.mono fun _ h => h.1) (D := D') (by omega)
    obtain ⟨m, ms, hm⟩ := hP.2
    have hab := yields_add_aux hu hη hP1 ((abs_nonneg _).trans hsl) ((abs_nonneg _).trans hsr)
      hsl hsr el er hNl hNr
    obtain ⟨w, -, hw⟩ := NumRule.exists_meets_of_modes hm (by linarith)
    exact ⟨w.toReal, .add w ha hb hw⟩

/-! ## The RMSNorm family over an order set -/

/-- **The RMSNorm family over every tree of every order set**: for every
accumulation format `fo` and order set `O` of `n ≥ 1` leaves, every tree of `O` whose additions
err by at most `u · |x| + η` (`u, η ≥ 0`), every leaf valuation `sq` nonnegative and at most `B`
on the leaves of `O` (the squares of the row) and every value `T'` the tree yields; and every
division, add, inverse square root, multiply and output step of `Rms.post_near` (any formats and
rules through `NumRule.ErrLe`, any divisor `d` and `eps`), with
`(1 + u) ^ O.depth · (n · B + (n - 1) · η) ≤ A`: the output word `o` is within
`rmsErr εT δT … · |y| + ((1 + uo) ((1 + um) (ηm |w|) + ηm) + ηo)` of
`y = x · (1 / √(Σ sq / d + eps)) · w`, with `εT = (1 + u) ^ O.depth - 1` and
`δT = (n - 1) (1 + u) ^ O.depth · η`. It is `Rms.post_near` at
`OrderSet.abs_sub_sum_le_of_nonneg`. -/
theorem OrderSet.rms_family (O : OrderSet fo ι) {t : FTree fo ι} (ht : t ∈ O.trees) {u η : ℝ}
    (hu : 0 ≤ u) (hη : 0 ≤ η) (hr : t.AddsBy fun r => r.ErrLe u η) (hlen : 0 < O.leaves.length)
    {fa fm fout : FloatFormat} {re : NumRule fa} {rm : NumRule fm} {ro : NumRule fout}
    {ua ηa um ηm uo ηo : ℝ} (hre : re.ErrLe ua ηa) (hrm : rm.ErrLe um ηm) (hro : ro.ErrLe uo ηo)
    {dv : ℝ → ℝ → ℝ} {rs : ℝ → ℝ} {B ed δd lo hi A er lr d eps x w T' : ℝ}
    (hed : 0 ≤ ed) (hδd : 0 ≤ δd) (hua : 0 ≤ ua) (hηa : 0 ≤ ηa) (her : 0 ≤ er) (hum : 0 ≤ um)
    (huo : 0 ≤ uo) (hd : 0 < d) (heps : 0 < eps) (hdv : Rms.DivNear ed δd lo hi A dv)
    (hrs : Rms.RsqrtNear er lr rs) (hlo : lo ≤ d) (hhi : d ≤ hi)
    (sq : ι → ℝ) (hsq : ∀ i ∈ O.leaves, 0 ≤ sq i) (hB : ∀ i ∈ O.leaves, sq i ≤ B)
    (hA : (1 + u) ^ O.depth * ((O.leaves.length : ℝ) * B + ((O.leaves.length : ℝ) - 1) * η) ≤ A)
    (hD : Rms.denomErr ((1 + u) ^ O.depth - 1)
      (((O.leaves.length : ℝ) - 1) * (1 + u) ^ O.depth * η) ed δd ua ηa d eps < 1)
    (hlr : lr ≤ (1 - Rms.denomErr ((1 + u) ^ O.depth - 1)
      (((O.leaves.length : ℝ) - 1) * (1 + u) ^ O.depth * η) ed δd ua ηa d eps) * eps)
    (hT' : t.Yields sq T') {s : Model fa} {m1 m2 : Model fm} {o : Model fout}
    (hs : re.Meets (dv T' d + eps) s) (hm1 : rm.Meets (x * rs s.toReal) m1)
    (hm2 : rm.Meets (m1.toReal * w) m2) (ho : ro.Meets m2.toReal o) :
    |o.toReal - x * (1 / Real.sqrt ((O.leaves.map sq).sum / d + eps)) * w| ≤
      Rms.rmsErr ((1 + u) ^ O.depth - 1) (((O.leaves.length : ℝ) - 1) * (1 + u) ^ O.depth * η)
          ed δd ua ηa d eps er um uo *
          |x * (1 / Real.sqrt ((O.leaves.map sq).sum / d + eps)) * w| +
        ((1 + uo) * ((1 + um) * (ηm * |w|) + ηm) + ηo) := by
  obtain ⟨h1, hA', hT0⟩ := O.abs_sub_sum_le_of_nonneg hu hη sq hsq hB ht hr hT'
  have hp : 1 ≤ (1 + u) ^ O.depth := one_le_pow₀ (by linarith)
  have hn1 : (1 : ℝ) ≤ O.leaves.length := by exact_mod_cast hlen
  exact Rms.post_near hre hrm hro hT0 (by linarith)
    (mul_nonneg (mul_nonneg (by linarith) (by linarith)) hη) hed hδd hua hηa her hum huo hd heps
    hdv hrs hlo hhi hD hlr h1 (hA'.trans hA) hs hm1 hm2 ho

/-- **The RMSNorm family over an order set, with both reads rounded** (the adapter's
`rms_family_read`): `OrderSet.rms_family` with the division's result read through a rule `rd`
(`NumRule.ErrLe ud ηd`, any format) and the inverse square root's through a rule `rr`
(`NumRule.ErrLe ur ηr`, any format), at `Rms.post_near_read`'s constants
`ed' = compErr ud ed`, `δd' = (1 + ud) δd + ηd`, `er' = compErr ur er + ηr · √S`, for every
`S ≥ (1 + ua) ((1 + ed') (A / d) + δd' + eps) + ηa`, with `lr > 0`. It is
`Rms.post_near_read` at `OrderSet.abs_sub_sum_le_of_nonneg`. -/
theorem OrderSet.rms_family_read (O : OrderSet fo ι) {t : FTree fo ι} (ht : t ∈ O.trees)
    {u η : ℝ} (hu : 0 ≤ u) (hη : 0 ≤ η) (hr : t.AddsBy fun r => r.ErrLe u η)
    (hlen : 0 < O.leaves.length) {fd fa fr fm fout : FloatFormat} {rd : NumRule fd}
    {re : NumRule fa} {rr : NumRule fr} {rm : NumRule fm} {ro : NumRule fout}
    {ud ηd ua ηa ur ηr um ηm uo ηo : ℝ} (hrd : rd.ErrLe ud ηd) (hre : re.ErrLe ua ηa)
    (hrr : rr.ErrLe ur ηr) (hrm : rm.ErrLe um ηm) (hro : ro.ErrLe uo ηo)
    {dv : ℝ → ℝ → ℝ} {rs : ℝ → ℝ} {B ed δd lo hi A er lr d eps S x w T' : ℝ}
    (hed : 0 ≤ ed) (hδd : 0 ≤ δd) (hud : 0 ≤ ud) (hηd : 0 ≤ ηd) (hua : 0 ≤ ua) (hηa : 0 ≤ ηa)
    (her : 0 ≤ er) (hur : 0 ≤ ur) (hηr : 0 ≤ ηr) (hum : 0 ≤ um) (huo : 0 ≤ uo) (hd : 0 < d)
    (heps : 0 < eps) (hlr0 : 0 < lr) (hdv : Rms.DivNear ed δd lo hi A dv)
    (hrs : Rms.RsqrtNear er lr rs) (hlo : lo ≤ d) (hhi : d ≤ hi)
    (sq : ι → ℝ) (hsq : ∀ i ∈ O.leaves, 0 ≤ sq i) (hB : ∀ i ∈ O.leaves, sq i ≤ B)
    (hA : (1 + u) ^ O.depth * ((O.leaves.length : ℝ) * B + ((O.leaves.length : ℝ) - 1) * η) ≤ A)
    (hD : Rms.denomErr ((1 + u) ^ O.depth - 1)
      (((O.leaves.length : ℝ) - 1) * (1 + u) ^ O.depth * η) (Rms.compErr ud ed)
      ((1 + ud) * δd + ηd) ua ηa d eps < 1)
    (hlr : lr ≤ (1 - Rms.denomErr ((1 + u) ^ O.depth - 1)
      (((O.leaves.length : ℝ) - 1) * (1 + u) ^ O.depth * η) (Rms.compErr ud ed)
      ((1 + ud) * δd + ηd) ua ηa d eps) * eps)
    (hS : (1 + ua) * ((1 + Rms.compErr ud ed) * (A / d) + ((1 + ud) * δd + ηd) + eps) + ηa ≤ S)
    (hT' : t.Yields sq T') {q : Model fd} {s : Model fa} {r : Model fr} {m1 m2 : Model fm}
    {o : Model fout} (hq : rd.Meets (dv T' d) q) (hs : re.Meets (q.toReal + eps) s)
    (hr' : rr.Meets (rs s.toReal) r) (hm1 : rm.Meets (x * r.toReal) m1)
    (hm2 : rm.Meets (m1.toReal * w) m2) (ho : ro.Meets m2.toReal o) :
    |o.toReal - x * (1 / Real.sqrt ((O.leaves.map sq).sum / d + eps)) * w| ≤
      Rms.rmsErr ((1 + u) ^ O.depth - 1) (((O.leaves.length : ℝ) - 1) * (1 + u) ^ O.depth * η)
          (Rms.compErr ud ed) ((1 + ud) * δd + ηd) ua ηa d eps
          (Rms.compErr ur er + ηr * Real.sqrt S) um uo *
          |x * (1 / Real.sqrt ((O.leaves.map sq).sum / d + eps)) * w| +
        ((1 + uo) * ((1 + um) * (ηm * |w|) + ηm) + ηo) := by
  have hR := Rms.read_near hrd hre hrr hed hδd hud hηd hua her hur hηr hd heps hlr0 hdv hrs hlo
    hhi hS ((O.abs_sub_sum_le_of_nonneg hu hη sq hsq hB ht hr hT').2.1.trans hA) hq hs hr'
  exact O.rms_family ht hu hη hr hlen hre hrm hro (Rms.comp_nonneg hud hed)
    (add_nonneg (mul_nonneg (by linarith) hδd) hηd) hua hηa
    (add_nonneg (Rms.comp_nonneg hur her) (mul_nonneg hηr (Real.sqrt_nonneg _))) hum huo hd heps
    hR.1 hR.2 hlo hhi sq hsq hB hA hD hlr hT' (by simpa using hs) (by simpa using hm1) hm2 ho

/-- **A tree of an order set yields a value when its partial sums stay in range**: for every
tree of `O` (at least one leaf) whose additions err by at most `u · |x| + η` and have a rounding
mode, and every leaf valuation `sq` with `0 ≤ sq i ≤ B` on the leaves, if
`(1 + u) ^ O.depth · (n · B + (n - 1) · η) ≤ A` and `A` is at most the largest finite value of
`fo`, the tree yields a value (`FTree.AddsBy.exists_yields`): the reduction step of
`OrderSet.rms_family_exists` and `OrderSet.rms_family_read_exists`. -/
theorem OrderSet.exists_yields_sq (O : OrderSet fo ι) {t : FTree fo ι} (ht : t ∈ O.trees)
    {u η B A : ℝ} (hu : 0 ≤ u) (hη : 0 ≤ η)
    (hr : t.AddsBy fun r => r.ErrLe u η ∧ ∃ m ms, r.modes = some (m :: ms))
    (hlen : 0 < O.leaves.length) (sq : ι → ℝ) (hsq : ∀ i ∈ O.leaves, 0 ≤ sq i)
    (hB : ∀ i ∈ O.leaves, sq i ≤ B)
    (hA : (1 + u) ^ O.depth * ((O.leaves.length : ℝ) * B + ((O.leaves.length : ℝ) - 1) * η) ≤ A)
    (hAfin : A ≤ (Model.posMaxFinite fo).toReal) : ∃ T', t.Yields sq T' := by
  have hp := O.once t ht
  have habs : (O.leaves.map fun i => |sq i|) = O.leaves.map sq :=
    List.map_congr_left fun i hi => abs_of_nonneg (hsq i hi)
  have hS : (O.leaves.map sq).sum ≤ (O.leaves.length : ℝ) * B := by
    have := List.sum_le_length_nsmul (O.leaves.map sq) B fun x hx => by
      obtain ⟨i, hi, rfl⟩ := List.mem_map.1 hx
      exact hB i hi
    simpa using this
  have hP : 1 ≤ (1 + u) ^ O.depth := one_le_pow₀ (by linarith)
  have hn1 : (1 : ℝ) ≤ O.leaves.length := by exact_mod_cast hlen
  exact hr.exists_yields hu hη (O.depth_le t ht) (by
    rw [(hp.map fun i => |sq i|).sum_eq, hp.length_eq, habs]
    have := mul_le_mul_of_nonneg_left hS (show (0 : ℝ) ≤ (1 + u) ^ O.depth by linarith)
    nlinarith)

/-- **The RMSNorm family over an order set, with its words, each read a rounding parameter**:
`OrderSet.rms_family_read_exists` with the division's and the inverse square root's results read
through any relations `Rd` and `Rr` to reals within `ud · |·| + ηd` and `ur · |·| + ηr` of the
exact value, with a result at every exact value in range (`hfd`, `hfr`, as in
`Rms.exists_words_round`). A rule's word of a format and its value gives
`OrderSet.rms_family_read_exists`; the exact value itself (`y = v`, at `ud = ηd = ur = ηr = 0`)
gives `OrderSet.rms_family_exists`. The reduction value and the reads and words exist, and every
output word they give is within the bound (`Rms.read_near_real` and `OrderSet.rms_family`). -/
theorem OrderSet.rms_family_round_exists (O : OrderSet fo ι) {t : FTree fo ι}
    (ht : t ∈ O.trees) {u η : ℝ} (hu : 0 ≤ u) (hη : 0 ≤ η)
    (hr : t.AddsBy fun r => r.ErrLe u η ∧ ∃ m ms, r.modes = some (m :: ms))
    (hlen : 0 < O.leaves.length) {fa fm fout : FloatFormat}
    {re : NumRule fa} {rm : NumRule fm} {ro : NumRule fout}
    {ud ηd ua ηa ur ηr um ηm uo ηo : ℝ} {Rd Rr : ℝ → ℝ → Prop}
    (hRd : ∀ v y, Rd v y → |y - v| ≤ ud * |v| + ηd) (hre : re.ErrLe ua ηa)
    (hRr : ∀ v y, Rr v y → |y - v| ≤ ur * |v| + ηr) (hrm : rm.ErrLe um ηm) (hro : ro.ErrLe uo ηo)
    {ma mm mo : Model.IEEERoundingMode} {msa msm mso : List Model.IEEERoundingMode}
    (hre' : re.modes = some (ma :: msa)) (hrm' : rm.modes = some (mm :: msm))
    (hro' : ro.modes = some (mo :: mso))
    {dv : ℝ → ℝ → ℝ} {rs : ℝ → ℝ} {B ed δd lo hi A er lr d eps S x w X W : ℝ}
    (hed : 0 ≤ ed) (hδd : 0 ≤ δd) (hud : 0 ≤ ud) (hηd : 0 ≤ ηd) (hua : 0 ≤ ua) (hηa : 0 ≤ ηa)
    (her : 0 ≤ er) (hur : 0 ≤ ur) (hηr : 0 ≤ ηr) (hum : 0 ≤ um) (huo : 0 ≤ uo) (hd : 0 < d)
    (heps : 0 < eps) (hlr0 : 0 < lr) (hdv : Rms.DivNear ed δd lo hi A dv)
    (hrs : Rms.RsqrtNear er lr rs) (hlo : lo ≤ d) (hhi : d ≤ hi)
    (sq : ι → ℝ) (hsq : ∀ i ∈ O.leaves, 0 ≤ sq i) (hB : ∀ i ∈ O.leaves, sq i ≤ B)
    (hA : (1 + u) ^ O.depth * ((O.leaves.length : ℝ) * B + ((O.leaves.length : ℝ) - 1) * η) ≤ A)
    (hAfin : A ≤ (Model.posMaxFinite fo).toReal)
    (hD : Rms.denomErr ((1 + u) ^ O.depth - 1)
      (((O.leaves.length : ℝ) - 1) * (1 + u) ^ O.depth * η) (Rms.compErr ud ed)
      ((1 + ud) * δd + ηd) ua ηa d eps < 1)
    (hlr : lr ≤ (1 - Rms.denomErr ((1 + u) ^ O.depth - 1)
      (((O.leaves.length : ℝ) - 1) * (1 + u) ^ O.depth * η) (Rms.compErr ud ed)
      ((1 + ud) * δd + ηd) ua ηa d eps) * eps)
    (hS : (1 + ua) * ((1 + Rms.compErr ud ed) * (A / d) + ((1 + ud) * δd + ηd) + eps) + ηa ≤ S)
    (hx : |x| ≤ X) (hw : |w| ≤ W)
    (hfd : ∀ v, |v| ≤ (1 + ed) * (A / d) + δd → ∃ y, Rd v y)
    (hfa : (1 + Rms.compErr ud ed) * (A / d) + ((1 + ud) * δd + ηd) + eps ≤
      (Model.posMaxFinite fa).toReal)
    (hfr : ∀ v, |v| ≤ (1 + er) / Real.sqrt lr → ∃ y, Rr v y)
    (hfm1 : X * ((1 + (Rms.compErr ur er + ηr * Real.sqrt S)) / Real.sqrt lr) ≤
      (Model.posMaxFinite fm).toReal)
    (hfm2 : ((1 + um) * (X * ((1 + (Rms.compErr ur er + ηr * Real.sqrt S)) / Real.sqrt lr)) +
      ηm) * W ≤ (Model.posMaxFinite fm).toReal)
    (hfo : (1 + um) * (((1 + um) * (X * ((1 + (Rms.compErr ur er + ηr * Real.sqrt S)) /
      Real.sqrt lr)) + ηm) * W) + ηm ≤ (Model.posMaxFinite fout).toReal) :
    (∃ (T' q : ℝ) (s : Model fa) (r : ℝ) (m1 m2 : Model fm) (o : Model fout),
      t.Yields sq T' ∧ Rd (dv T' d) q ∧ re.Meets (q + eps) s ∧ Rr (rs s.toReal) r ∧
      rm.Meets (x * r) m1 ∧ rm.Meets (m1.toReal * w) m2 ∧ ro.Meets m2.toReal o) ∧
    ∀ (T' q : ℝ) (s : Model fa) (r : ℝ) (m1 m2 : Model fm) (o : Model fout),
      t.Yields sq T' → Rd (dv T' d) q → re.Meets (q + eps) s → Rr (rs s.toReal) r →
      rm.Meets (x * r) m1 → rm.Meets (m1.toReal * w) m2 → ro.Meets m2.toReal o →
      |o.toReal - x * (1 / Real.sqrt ((O.leaves.map sq).sum / d + eps)) * w| ≤
        Rms.rmsErr ((1 + u) ^ O.depth - 1) (((O.leaves.length : ℝ) - 1) * (1 + u) ^ O.depth * η)
            (Rms.compErr ud ed) ((1 + ud) * δd + ηd) ua ηa d eps
            (Rms.compErr ur er + ηr * Real.sqrt S) um uo *
            |x * (1 / Real.sqrt ((O.leaves.map sq).sum / d + eps)) * w| +
          ((1 + uo) * ((1 + um) * (ηm * |w|) + ηm) + ηo) := by
  have hE : t.AddsBy fun r => r.ErrLe u η := hr.mono fun _ h => h.1
  have hP : 1 ≤ (1 + u) ^ O.depth := one_le_pow₀ (by linarith)
  have hn1 : (1 : ℝ) ≤ O.leaves.length := by exact_mod_cast hlen
  refine ⟨?_, fun T' q s r m1 m2 o hT' hq hs hr' hm1 hm2 ho => ?_⟩
  · obtain ⟨T', hT'⟩ := O.exists_yields_sq ht hu hη hr hlen sq hsq hB hA hAfin
    obtain ⟨h1, hA', hT0⟩ := O.abs_sub_sum_le_of_nonneg hu hη sq hsq hB ht hE hT'
    obtain ⟨q, s, r, m1, m2, o, hq, hs, hr', hm1, hm2, ho⟩ := Rms.exists_words_round hRd hre hRr
      hrm hre' hrm' hro' hT0 (by linarith)
      (mul_nonneg (mul_nonneg (by linarith) (by linarith)) hη) hed hδd hud hηd hua hηa her hur
      hηr hum hd heps hlr0 hdv hrs hlo hhi hD hlr hS h1 (hA'.trans hA) hx hw hfd hfa hfr hfm1
      hfm2 hfo
    exact ⟨T', q, s, r, m1, m2, o, hT', hq, hs, hr', hm1, hm2, ho⟩
  · have hR := Rms.read_near_real hre hed hδd hud hηd hua her hur hηr hd heps hlr0 hdv hrs hlo
      hhi hS ((O.abs_sub_sum_le_of_nonneg hu hη sq hsq hB ht hE hT').2.1.trans hA) (hRd _ _ hq)
      hs (hRr _ _ hr')
    exact O.rms_family ht hu hη hE hlen hre hrm hro (Rms.comp_nonneg hud hed)
      (add_nonneg (mul_nonneg (by linarith) hδd) hηd) hua hηa
      (add_nonneg (Rms.comp_nonneg hur her) (mul_nonneg hηr (Real.sqrt_nonneg _))) hum huo hd
      heps hR.1 hR.2 hlo hhi sq hsq hB hA hD hlr hT' (by simpa using hs) (by simpa using hm1) hm2
      ho

/-- **The RMSNorm family over an order set, with its words**: for every
accumulation format `fo` and order set `O` of at least one leaf, every tree of `O` whose
additions err by at most `u · |x| + η` and have a rounding mode (`cr` in every mode, `faithful`,
`stochastic`, `oneOf (m :: ms)`), every leaf valuation `sq` with `0 ≤ sq i ≤ B` on the leaves
and `A` at least `(1 + u) ^ O.depth · (n · B + (n - 1) · η)` and at most the largest finite value
of `fo`; every format and rule with a rounding mode of the add, of the multiplies and of the
output, `DivNear` and `RsqrtNear` (`lr > 0`), divisor `d` and `eps` as in `OrderSet.rms_family`;
every `|x| ≤ X`, `|w| ≤ W` with the step bounds of `Rms.exists_words` within the formats'
largest finite values: the tree yields a value `T'` (`FTree.AddsBy.exists_yields`, no
certificate) and there are words `s`, `m1`, `m2`, `o` meeting the four rules at it
(`Rms.exists_words`); and every such `o` meets `OrderSet.rms_family`'s bound. -/
theorem OrderSet.rms_family_exists (O : OrderSet fo ι) {t : FTree fo ι} (ht : t ∈ O.trees)
    {u η : ℝ} (hu : 0 ≤ u) (hη : 0 ≤ η)
    (hr : t.AddsBy fun r => r.ErrLe u η ∧ ∃ m ms, r.modes = some (m :: ms))
    (hlen : 0 < O.leaves.length)
    {fa fm fout : FloatFormat} {re : NumRule fa} {rm : NumRule fm} {ro : NumRule fout}
    {ua ηa um ηm uo ηo : ℝ} (hre : re.ErrLe ua ηa) (hrm : rm.ErrLe um ηm) (hro : ro.ErrLe uo ηo)
    {ma mm mo : Model.IEEERoundingMode} {msa msm mso : List Model.IEEERoundingMode}
    (hre' : re.modes = some (ma :: msa)) (hrm' : rm.modes = some (mm :: msm))
    (hro' : ro.modes = some (mo :: mso))
    {dv : ℝ → ℝ → ℝ} {rs : ℝ → ℝ} {B ed δd lo hi A er lr d eps x w X W : ℝ}
    (hed : 0 ≤ ed) (hδd : 0 ≤ δd) (hua : 0 ≤ ua) (hηa : 0 ≤ ηa) (her : 0 ≤ er) (hum : 0 ≤ um)
    (huo : 0 ≤ uo) (hd : 0 < d) (heps : 0 < eps) (hlr0 : 0 < lr)
    (hdv : Rms.DivNear ed δd lo hi A dv) (hrs : Rms.RsqrtNear er lr rs) (hlo : lo ≤ d)
    (hhi : d ≤ hi) (sq : ι → ℝ) (hsq : ∀ i ∈ O.leaves, 0 ≤ sq i) (hB : ∀ i ∈ O.leaves, sq i ≤ B)
    (hA : (1 + u) ^ O.depth * ((O.leaves.length : ℝ) * B + ((O.leaves.length : ℝ) - 1) * η) ≤ A)
    (hAfin : A ≤ (Model.posMaxFinite fo).toReal)
    (hD : Rms.denomErr ((1 + u) ^ O.depth - 1)
      (((O.leaves.length : ℝ) - 1) * (1 + u) ^ O.depth * η) ed δd ua ηa d eps < 1)
    (hlr : lr ≤ (1 - Rms.denomErr ((1 + u) ^ O.depth - 1)
      (((O.leaves.length : ℝ) - 1) * (1 + u) ^ O.depth * η) ed δd ua ηa d eps) * eps)
    (hx : |x| ≤ X) (hw : |w| ≤ W)
    (hfa : (1 + ed) * (A / d) + δd + eps ≤ (Model.posMaxFinite fa).toReal)
    (hfm1 : X * ((1 + er) / Real.sqrt lr) ≤ (Model.posMaxFinite fm).toReal)
    (hfm2 : ((1 + um) * (X * ((1 + er) / Real.sqrt lr)) + ηm) * W ≤
      (Model.posMaxFinite fm).toReal)
    (hfo : (1 + um) * (((1 + um) * (X * ((1 + er) / Real.sqrt lr)) + ηm) * W) + ηm ≤
      (Model.posMaxFinite fout).toReal) :
    (∃ (T' : ℝ) (s : Model fa) (m1 m2 : Model fm) (o : Model fout), t.Yields sq T' ∧
      re.Meets (dv T' d + eps) s ∧ rm.Meets (x * rs s.toReal) m1 ∧
      rm.Meets (m1.toReal * w) m2 ∧ ro.Meets m2.toReal o) ∧
    ∀ (T' : ℝ) (s : Model fa) (m1 m2 : Model fm) (o : Model fout), t.Yields sq T' →
      re.Meets (dv T' d + eps) s → rm.Meets (x * rs s.toReal) m1 →
      rm.Meets (m1.toReal * w) m2 → ro.Meets m2.toReal o →
      |o.toReal - x * (1 / Real.sqrt ((O.leaves.map sq).sum / d + eps)) * w| ≤
        Rms.rmsErr ((1 + u) ^ O.depth - 1) (((O.leaves.length : ℝ) - 1) * (1 + u) ^ O.depth * η)
            ed δd ua ηa d eps er um uo *
            |x * (1 / Real.sqrt ((O.leaves.map sq).sum / d + eps)) * w| +
          ((1 + uo) * ((1 + um) * (ηm * |w|) + ηm) + ηo) := by
  have e1 : Rms.compErr 0 ed = ed := by unfold Rms.compErr; ring
  have e2 : (1 + 0) * δd + 0 = δd := by ring
  have e3 : ∀ S : ℝ, Rms.compErr 0 er + 0 * Real.sqrt S = er := fun _ => by
    unfold Rms.compErr; ring
  obtain ⟨hex, hbd⟩ := O.rms_family_round_exists (ud := 0) (ηd := 0) (ur := 0) (ηr := 0)
    (Rd := fun v y => y = v) (Rr := fun v y => y = v) ht hu hη hr hlen
    (by rintro v y rfl; simp) hre (by rintro v y rfl; simp) hrm hro hre' hrm' hro' hed hδd le_rfl
    le_rfl hua hηa her le_rfl le_rfl hum huo hd heps hlr0 hdv hrs hlo hhi sq hsq hB hA hAfin
    (by rw [e1, e2]; exact hD) (by rw [e1, e2]; exact hlr) le_rfl hx hw (fun v _ => ⟨v, rfl⟩)
    (by rw [e1, e2]; exact hfa) (fun v _ => ⟨v, rfl⟩) (by rw [e3]; exact hfm1)
    (by rw [e3]; exact hfm2) (by rw [e3]; exact hfo)
  rw [e1, e2, e3] at hbd
  refine ⟨?_, fun T' s m1 m2 o hT' hs hm1 hm2 ho =>
    hbd T' (dv T' d) s (rs s.toReal) m1 m2 o hT' rfl hs rfl hm1 hm2 ho⟩
  obtain ⟨T', q, s, r, m1, m2, o, hT', hq, hs, hr', hm1, hm2, ho⟩ := hex
  subst hq hr'
  exact ⟨T', s, m1, m2, o, hT', hs, hm1, hm2, ho⟩

/-- **The RMSNorm family over an order set, with both reads rounded and its words** (the
adapter's `rms_family_read_range` over `OrderSet`): under `OrderSet.rms_family_read`'s premises,
rules with a rounding mode at every step (the tree's additions, the two reads, the add, the
multiplies, the output), `A` at most the accumulation format's largest finite value and
`Rms.exists_words_read`'s step bounds, a reduction value and the six words exist, and every
output word they give meets `OrderSet.rms_family_read`'s bound. -/
theorem OrderSet.rms_family_read_exists (O : OrderSet fo ι) {t : FTree fo ι}
    (ht : t ∈ O.trees) {u η : ℝ} (hu : 0 ≤ u) (hη : 0 ≤ η)
    (hr : t.AddsBy fun r => r.ErrLe u η ∧ ∃ m ms, r.modes = some (m :: ms))
    (hlen : 0 < O.leaves.length) {fd fa fr fm fout : FloatFormat} {rd : NumRule fd}
    {re : NumRule fa} {rr : NumRule fr} {rm : NumRule fm} {ro : NumRule fout}
    {ud ηd ua ηa ur ηr um ηm uo ηo : ℝ} (hrd : rd.ErrLe ud ηd) (hre : re.ErrLe ua ηa)
    (hrr : rr.ErrLe ur ηr) (hrm : rm.ErrLe um ηm) (hro : ro.ErrLe uo ηo)
    {md ma mr mm mo : Model.IEEERoundingMode}
    {msd msa msr msm mso : List Model.IEEERoundingMode} (hrd' : rd.modes = some (md :: msd))
    (hre' : re.modes = some (ma :: msa)) (hrr' : rr.modes = some (mr :: msr))
    (hrm' : rm.modes = some (mm :: msm)) (hro' : ro.modes = some (mo :: mso))
    {dv : ℝ → ℝ → ℝ} {rs : ℝ → ℝ} {B ed δd lo hi A er lr d eps S x w X W : ℝ}
    (hed : 0 ≤ ed) (hδd : 0 ≤ δd) (hud : 0 ≤ ud) (hηd : 0 ≤ ηd) (hua : 0 ≤ ua) (hηa : 0 ≤ ηa)
    (her : 0 ≤ er) (hur : 0 ≤ ur) (hηr : 0 ≤ ηr) (hum : 0 ≤ um) (huo : 0 ≤ uo) (hd : 0 < d)
    (heps : 0 < eps) (hlr0 : 0 < lr) (hdv : Rms.DivNear ed δd lo hi A dv)
    (hrs : Rms.RsqrtNear er lr rs) (hlo : lo ≤ d) (hhi : d ≤ hi)
    (sq : ι → ℝ) (hsq : ∀ i ∈ O.leaves, 0 ≤ sq i) (hB : ∀ i ∈ O.leaves, sq i ≤ B)
    (hA : (1 + u) ^ O.depth * ((O.leaves.length : ℝ) * B + ((O.leaves.length : ℝ) - 1) * η) ≤ A)
    (hAfin : A ≤ (Model.posMaxFinite fo).toReal)
    (hD : Rms.denomErr ((1 + u) ^ O.depth - 1)
      (((O.leaves.length : ℝ) - 1) * (1 + u) ^ O.depth * η) (Rms.compErr ud ed)
      ((1 + ud) * δd + ηd) ua ηa d eps < 1)
    (hlr : lr ≤ (1 - Rms.denomErr ((1 + u) ^ O.depth - 1)
      (((O.leaves.length : ℝ) - 1) * (1 + u) ^ O.depth * η) (Rms.compErr ud ed)
      ((1 + ud) * δd + ηd) ua ηa d eps) * eps)
    (hS : (1 + ua) * ((1 + Rms.compErr ud ed) * (A / d) + ((1 + ud) * δd + ηd) + eps) + ηa ≤ S)
    (hx : |x| ≤ X) (hw : |w| ≤ W)
    (hfd : (1 + ed) * (A / d) + δd ≤ (Model.posMaxFinite fd).toReal)
    (hfa : (1 + Rms.compErr ud ed) * (A / d) + ((1 + ud) * δd + ηd) + eps ≤
      (Model.posMaxFinite fa).toReal)
    (hfr : (1 + er) / Real.sqrt lr ≤ (Model.posMaxFinite fr).toReal)
    (hfm1 : X * ((1 + (Rms.compErr ur er + ηr * Real.sqrt S)) / Real.sqrt lr) ≤
      (Model.posMaxFinite fm).toReal)
    (hfm2 : ((1 + um) * (X * ((1 + (Rms.compErr ur er + ηr * Real.sqrt S)) / Real.sqrt lr)) +
      ηm) * W ≤ (Model.posMaxFinite fm).toReal)
    (hfo : (1 + um) * (((1 + um) * (X * ((1 + (Rms.compErr ur er + ηr * Real.sqrt S)) /
      Real.sqrt lr)) + ηm) * W) + ηm ≤ (Model.posMaxFinite fout).toReal) :
    (∃ (T' : ℝ) (q : Model fd) (s : Model fa) (r : Model fr) (m1 m2 : Model fm)
        (o : Model fout), t.Yields sq T' ∧ rd.Meets (dv T' d) q ∧ re.Meets (q.toReal + eps) s ∧
      rr.Meets (rs s.toReal) r ∧ rm.Meets (x * r.toReal) m1 ∧ rm.Meets (m1.toReal * w) m2 ∧
      ro.Meets m2.toReal o) ∧
    ∀ (T' : ℝ) (q : Model fd) (s : Model fa) (r : Model fr) (m1 m2 : Model fm) (o : Model fout),
      t.Yields sq T' → rd.Meets (dv T' d) q → re.Meets (q.toReal + eps) s →
      rr.Meets (rs s.toReal) r → rm.Meets (x * r.toReal) m1 → rm.Meets (m1.toReal * w) m2 →
      ro.Meets m2.toReal o →
      |o.toReal - x * (1 / Real.sqrt ((O.leaves.map sq).sum / d + eps)) * w| ≤
        Rms.rmsErr ((1 + u) ^ O.depth - 1) (((O.leaves.length : ℝ) - 1) * (1 + u) ^ O.depth * η)
            (Rms.compErr ud ed) ((1 + ud) * δd + ηd) ua ηa d eps
            (Rms.compErr ur er + ηr * Real.sqrt S) um uo *
            |x * (1 / Real.sqrt ((O.leaves.map sq).sum / d + eps)) * w| +
          ((1 + uo) * ((1 + um) * (ηm * |w|) + ηm) + ηo) := by
  obtain ⟨hex, hbd⟩ := O.rms_family_round_exists
    (Rd := fun v y => ∃ q : Model fd, rd.Meets v q ∧ q.toReal = y)
    (Rr := fun v y => ∃ r : Model fr, rr.Meets v r ∧ r.toReal = y) ht hu hη hr hlen
    (by rintro v y ⟨q, hq, rfl⟩; exact hrd v q hq) hre
    (by rintro v y ⟨r, hr, rfl⟩; exact hrr v r hr) hrm hro hre' hrm' hro' hed hδd hud hηd hua
    hηa her hur hηr hum huo hd heps hlr0 hdv hrs hlo hhi sq hsq hB hA hAfin hD hlr hS hx hw
    (fun v hv => by
      obtain ⟨q, -, hq⟩ := NumRule.exists_meets_of_modes hrd' (hv.trans hfd)
      exact ⟨_, q, hq, rfl⟩) hfa
    (fun v hv => by
      obtain ⟨r, -, hr⟩ := NumRule.exists_meets_of_modes hrr' (hv.trans hfr)
      exact ⟨_, r, hr, rfl⟩) hfm1 hfm2 hfo
  refine ⟨?_, fun T' q s r m1 m2 o hT' hq hs hr' hm1 hm2 ho =>
    hbd T' q.toReal s r.toReal m1 m2 o hT' ⟨q, hq, rfl⟩ hs ⟨r, hr', rfl⟩ hm1 hm2 ho⟩
  obtain ⟨T', _, s, _, m1, m2, o, hT', ⟨q, hq, rfl⟩, hs, ⟨r, hr', rfl⟩, hm1, hm2, ho⟩ := hex
  exact ⟨T', q, s, r, m1, m2, o, hT', hq, hs, hr', hm1, hm2, ho⟩

end GPUCore.Num
