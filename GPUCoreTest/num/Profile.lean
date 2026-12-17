module

import GPUCore.Num.Profile
import FloatLib.Floats.Formats.BinaryInterchange.DirectedSemantics.Positive

/-! # `GPUCore/Num/Profile.lean` at two formats, and small profiles

`NumRule.Admits.meets` (the statement of 2ac1ebe3), `NumRule.Admits.clause`,
`NumRule.AdmitsOver.meets`, `NumRule.AdmitsIf.meets`, `NumRule.AdmitsIf.over`,
`NumRule.AdmitsOver.admits_of_le`, `NumRule.AdmitsOver.meets_of_le`,
`NumRule.AdmitsOver.meets_of_exists`, `NumRule.meets_iff_of_modes`,
`NumRule.exists_admits_iff_of_modes`, `applies_of_modes`, `admits_stochastic_iff`,
`Profile.exists_admissible_iff` and `detSite_iff_exists` hold for every format; the first
examples apply each at binary32 and bfloat16, one line each, with the exact value, the word, the
events and the operand words left free.

Review 92 F1, tininess after rounding in the rule's mode, at binary32 with `m = 2^-126` the
smallest normal magnitude and `q = 2^-149` the subnormal spacing: `x₁ = m - q/4` is tiny under
`.down` and not under `.up` or nearest-even, `x₂ = m - 3q/4` is tiny under all three (`.up`
rounds it with an unbounded exponent range to `m - q/2`, IEEE 754-2019 §7.5). So
`ftz false true .afterRounding (cr .down)` flushes at `x₁`, the `cr .up` and `cr .nearest` ones do
not admit `+0` there, all three flush at `x₂`, and the `faithful` one at `x₁` admits `+0` (its
`.down` mode) and every word `cr .up` admits (its `.up` mode). Nearest-even keeps the answers of
rounding on the subnormal grid at both points.

Review 92 F6, applicability apart from admission: `.oneOf []` applies nowhere; `.exact` admits no
word at `1 + 2^-24`, which no binary32 word has as its value; `cr .nearest` applies at every real
at both formats; with overflow results (`AdmitsOver`) the overflow results `+∞` (binary32,
`cr .nearest` at `2^128`, where `Admits` admits no word), `−maxFinite` (binary32, `cr .up` at
`-2^128`) and `+maxFinite` (bfloat16, `cr .towardZero` at `2^128`); a profile of real exact
results under `faithful` has an admissible assignment.

Review 93 F1, at `X = 2^128 - 2^103` in binary32, which rounds down to a finite word and up past
the largest finite magnitude: `faithful` admits a word there, every word it admits (`Admits`) is
finite with the downward rounding's value, so not `+∞`, and with overflow results it admits `+∞`
as well. `Admits` at a real (strict, `AdmitsIf false`) applies at binary32's `1` and bfloat16's
`0` (`NumRule.exists_admits_iff_of_modes`).

Review 92 F7: `specials [(.real 0, +0)] r` admits `+0` and not `−0` at `.real 0`, while
`cr .nearest` admits both zeros there.

Earlier instances: `sat` admits the largest negative finite word at −∞, `specials` with a table
that lists only NaN leaves the real `1` to its rule, and a table entry is admitted.
`Profile.Admissible`: every profile is admissible under `unspecified`, and a one-event profile
with a NaN result is admissible under a table that lists it. `DetSite`: a constant result is a
determinism site, and the mutant, two events with no operands and the results +0 and −0 (by
`decide` at binary32), is not.

`fuseRound_admits` in binary32 and binary16, and at `2^17` in binary16, where `fuseRound` returns
`+∞`.

`Profile.AdmissibleFmt`, a format per event (audit GPU-05's rest): the two events of
`Bool`, `true` at binary32 and `false` at bfloat16 (`twoFmt`), each returning `+0` at the exact
result `0`, are admissible under `exact`, and the mutant returning the canonical NaN at bfloat16 is
not; `Profile.admissible_iff_admissibleFmt` at binary32 and at bfloat16.
-/

namespace GPUCore.Tests.Num.Profile

open FloatLib.Floats.Formats.BinaryInterchange FloatLib.Floats.Formats.BinaryInterchange.FloatFormat
open GPUCore.Num

variable {x : ℝ} {v : ExactVal}

-- The statement of 2ac1ebe3, `NumRule.Admits.meets`, and its premise-free form.
example {w : Model binary32} (h : (NumRule.faithful : NumRule binary32).Admits (.real x) w)
    (hx : ∃ w', (NumRule.faithful : NumRule binary32).Meets x w') :
    NumRule.faithful.Meets x w := h.meets trivial hx
example {w : Model bfloat16} (h : (NumRule.cr .nearest : NumRule bfloat16).Admits (.real x) w)
    (hx : ∃ w', (NumRule.cr .nearest : NumRule bfloat16).Meets x w') :
    w.isFinite = true ∧ w.toReal = Model.roundAt bfloat16 x .nearest := h.meets trivial hx
example {w : Model binary32} (h : (NumRule.exact : NumRule binary32).Admits (.real x) w) :
    w.isFinite = true ∧ w.toReal = x := h.clause trivial
example {w : Model bfloat16} (h : (NumRule.cr .up : NumRule bfloat16).Admits (.real x) w) :
    w.isFinite = true ∧ w.toReal = Model.roundAt bfloat16 x .up := h.clause trivial
-- With overflow results: the inversion, the inclusion and the return to `Admits`.
example {o : Bool} {w : Model binary32}
    (h : (NumRule.oneOf [.up, .down] : NumRule binary32).AdmitsIf o (.real x) w) :
    NumRule.Meets (.oneOf [.up, .down]) x w ∨
      (o = true ∧ NumRule.Overflow (.oneOf [.up, .down]) x w) :=
  NumRule.AdmitsIf.meets h trivial
example {o : Bool} {w : Model bfloat16}
    (h : (NumRule.cr .towardZero : NumRule bfloat16).AdmitsIf o (.real x) w) :
    NumRule.Meets (.cr .towardZero) x w ∨ (o = true ∧ NumRule.Overflow (.cr .towardZero) x w) :=
  NumRule.AdmitsIf.meets h trivial
example {w : Model binary32} (h : (NumRule.faithful : NumRule binary32).AdmitsOver (.real x) w) :
    NumRule.faithful.Meets x w ∨ NumRule.faithful.Overflow x w := h.meets trivial
example {w : Model bfloat16} (h : (NumRule.exact : NumRule bfloat16).AdmitsOver (.real x) w) :
    NumRule.exact.Meets x w ∨ NumRule.exact.Overflow x w := h.meets trivial
example {w : Model binary32} (h : (NumRule.sat .faithful : NumRule binary32).Admits v w) :
    (NumRule.sat .faithful : NumRule binary32).AdmitsOver v w := h.over
example {w : Model bfloat16}
    (h : (NumRule.ftz true true .beforeRounding (.cr .nearest) : NumRule bfloat16).Admits v w) :
    (NumRule.ftz true true .beforeRounding (.cr .nearest) : NumRule bfloat16).AdmitsOver v w :=
  h.over
example {w : Model binary32} (h : (NumRule.cr .nearest : NumRule binary32).AdmitsOver (.real x) w)
    (hx : |Model.roundAt binary32 x .nearest| ≤ (Model.maxFinite binary32 false).toReal) :
    (NumRule.cr .nearest : NumRule binary32).Admits (.real x) w :=
  h.admits_of_le trivial (by simpa [NumRule.modes] using hx)
example {w : Model bfloat16} (h : (NumRule.faithful : NumRule bfloat16).AdmitsOver (.real x) w)
    (hd : |Model.roundAt bfloat16 x .down| ≤ (Model.maxFinite bfloat16 false).toReal)
    (hu : |Model.roundAt bfloat16 x .up| ≤ (Model.maxFinite bfloat16 false).toReal) :
    (NumRule.faithful : NumRule bfloat16).Admits (.real x) w :=
  h.admits_of_le trivial (by simp [NumRule.modes, hd, hu])
-- Audit 94 F4: R13's `meets_of_le` and `meets_of_exists`, admission with overflow results.
example {w : Model binary32} (h : (NumRule.cr .nearest : NumRule binary32).AdmitsOver (.real x) w)
    (hx : |Model.roundAt binary32 x .nearest| ≤ (Model.maxFinite binary32 false).toReal) :
    (NumRule.cr .nearest : NumRule binary32).Meets x w :=
  h.meets_of_le trivial (by simpa [NumRule.modes] using hx)
example {w : Model bfloat16} (h : (NumRule.faithful : NumRule bfloat16).AdmitsOver (.real x) w)
    (hd : |Model.roundAt bfloat16 x .down| ≤ (Model.maxFinite bfloat16 false).toReal)
    (hu : |Model.roundAt bfloat16 x .up| ≤ (Model.maxFinite bfloat16 false).toReal) :
    NumRule.faithful.Meets x w :=
  h.meets_of_le trivial (by simp [NumRule.modes, hd, hu])
example {w : Model binary32} (h : (NumRule.cr .up : NumRule binary32).AdmitsOver (.real x) w)
    (hx : ∃ w', (NumRule.cr .up : NumRule binary32).Meets x w') :
    NumRule.Meets (.cr .up) x w :=
  h.meets_of_exists trivial (by simp [NumRule.modes]) hx
example {w : Model bfloat16} (h : (NumRule.exact : NumRule bfloat16).AdmitsOver (.real x) w)
    (hx : ∃ w', (NumRule.exact : NumRule bfloat16).Meets x w') :
    w.isFinite = true ∧ w.toReal = x :=
  h.meets_of_exists trivial (by simp [NumRule.modes]) hx
example {w : Model binary32} : (NumRule.cr .up : NumRule binary32).Meets x w ↔
    w.isFinite = true ∧ ∃ m ∈ [Model.IEEERoundingMode.up], w.toReal = Model.roundAt binary32 x m :=
  NumRule.meets_iff_of_modes rfl
example {w : Model bfloat16} : (NumRule.oneOf [.towardZero, .up] : NumRule bfloat16).Meets x w ↔
    w.isFinite = true ∧ ∃ m ∈ [Model.IEEERoundingMode.towardZero, .up],
      w.toReal = Model.roundAt bfloat16 x m :=
  NumRule.meets_iff_of_modes rfl

example : (NumRule.cr .nearest : NumRule binary32).Applies (.real x) :=
  NumRule.applies_of_modes rfl x
example : (NumRule.cr .nearest : NumRule bfloat16).Applies (.real x) :=
  NumRule.applies_of_modes rfl x
example : (NumRule.faithful : NumRule binary32).Applies (.real x) := NumRule.applies_of_modes rfl x
example : (NumRule.oneOf [.towardZero, .up] : NumRule bfloat16).Applies (.real x) :=
  NumRule.applies_of_modes rfl x
example : (∃ w, (NumRule.cr .nearest : NumRule binary32).Admits (.real x) w) ↔
    ∃ m ∈ [Model.IEEERoundingMode.nearest],
      |Model.roundAt binary32 x m| ≤ (Model.maxFinite binary32 false).toReal :=
  NumRule.exists_admits_iff_of_modes rfl x
example : (∃ w, (NumRule.faithful : NumRule bfloat16).Admits (.real x) w) ↔
    ∃ m ∈ [Model.IEEERoundingMode.down, .up],
      |Model.roundAt bfloat16 x m| ≤ (Model.maxFinite bfloat16 false).toReal :=
  NumRule.exists_admits_iff_of_modes rfl x

example {w : Model binary32} : (NumRule.stochastic 13 ⟨32, 0⟩ : NumRule binary32).Admits v w ↔
    NumRule.faithful.Admits v w := admits_stochastic_iff
example {w : Model bfloat16} : (NumRule.stochastic 8 ⟨32, 16⟩ : NumRule bfloat16).Admits v w ↔
    NumRule.faithful.Admits v w := admits_stochastic_iff

example {E W : Type} {key : E → OpKey} {Φ : E → Model binary32} {args : E → List W} {k : OpKey} :
    DetSite key Φ args k ↔ ∃ g : List W → Model binary32, ∀ e, key e = k → Φ e = g (args e) :=
  detSite_iff_exists
example {E W : Type} {key : E → OpKey} {Φ : E → Model bfloat16} {args : E → List W} {k : OpKey} :
    DetSite key Φ args k ↔ ∃ g : List W → Model bfloat16, ∀ e, key e = k → Φ e = g (args e) :=
  detSite_iff_exists

example {E W : Type} {exact : E → List W → ExactVal} {key : E → OpKey} {args : E → List W}
    {rule : OpKey → NumRule binary32} :
    (∃ Φ : E → Model binary32, Profile.Admissible exact Φ key args rule) ↔
      ∀ e, (rule (key e)).Applies (exact e (args e)) := Profile.exists_admissible_iff
example {E W : Type} {exact : E → List W → ExactVal} {key : E → OpKey} {args : E → List W}
    {rule : OpKey → NumRule bfloat16} :
    (∃ Φ : E → Model bfloat16, Profile.Admissible exact Φ key args rule) ↔
      ∀ e, (rule (key e)).Applies (exact e (args e)) := Profile.exists_admissible_iff

/-! ## binary32's and bfloat16's boundaries -/

theorem b32_minNormal : (Model.minNormalDyadic binary32).toReal = 2 ^ (-126 : ℤ) := by
  norm_num [Model.minNormalDyadic, FloatLib.Numerics.Dyadic.toReal,
    FloatLib.Numerics.Dyadic.signedSignificand, Model.pow2_eq_two_pow,
    show binary32.fracWidth = 23 from rfl, show binary32.minSubnormalExponent = -149 from by decide]

theorem b32_underflowPredecessor :
    (Model.underflowPredecessor binary32).toReal = 2 ^ (-126 : ℤ) - 2 ^ (-150 : ℤ) := by
  norm_num [Model.underflowPredecessor, FloatLib.Numerics.Dyadic.toReal,
    FloatLib.Numerics.Dyadic.signedSignificand, Model.pow2_eq_two_pow,
    show binary32.fracWidth = 23 from rfl, show binary32.minSubnormalExponent = -149 from by decide]

theorem b32_underflowMidpoint :
    (Model.underflowMidpoint binary32).toReal = 2 ^ (-126 : ℤ) - 2 ^ (-151 : ℤ) := by
  norm_num [Model.underflowMidpoint, FloatLib.Numerics.Dyadic.toReal,
    FloatLib.Numerics.Dyadic.signedSignificand, Model.pow2_eq_two_pow,
    show binary32.fracWidth = 23 from rfl, show binary32.minSubnormalExponent = -149 from by decide]

theorem b32_posMax : (Model.posMaxFinite binary32).toReal = 2 ^ 128 - 2 ^ 104 := by
  rw [Model.toReal_posMaxFinite]
  norm_num [Model.pow2_eq_two_pow, Model.bpow, FloatLib.Floats.Formats.Flocq.bpow_binaryRadix,
    show binary32.fracWidth = 23 from rfl,
    show binary32.maxFiniteFracField = 2 ^ 23 - 1 from by decide,
    show binary32.maxNormalExponent = 127 from by decide]

theorem b32_overflowLimit : (Model.overflowLimit binary32).toReal = 2 ^ 128 := by
  norm_num [Model.overflowLimit, Model.maxFiniteDyadic, FloatLib.Numerics.Dyadic.toReal,
    FloatLib.Numerics.Dyadic.signedSignificand, Model.pow2_eq_two_pow,
    show binary32.fracWidth = 23 from rfl,
    show binary32.maxFiniteFracField = 2 ^ 23 - 1 from by decide,
    show binary32.maxNormalExponent = 127 from by decide]

theorem b32_overflowMidpoint : (Model.overflowMidpoint binary32).toReal = 2 ^ 128 - 2 ^ 103 := by
  norm_num [Model.overflowMidpoint, Model.maxFiniteDyadic, FloatLib.Numerics.Dyadic.toReal,
    FloatLib.Numerics.Dyadic.signedSignificand, Model.pow2_eq_two_pow,
    show binary32.fracWidth = 23 from rfl,
    show binary32.maxFiniteFracField = 2 ^ 23 - 1 from by decide,
    show binary32.maxNormalExponent = 127 from by decide]

theorem bf16_overflowLimit : (Model.overflowLimit bfloat16).toReal = 2 ^ 128 := by
  norm_num [Model.overflowLimit, Model.maxFiniteDyadic, FloatLib.Numerics.Dyadic.toReal,
    FloatLib.Numerics.Dyadic.signedSignificand, Model.pow2_eq_two_pow,
    show bfloat16.fracWidth = 7 from rfl,
    show bfloat16.maxFiniteFracField = 2 ^ 7 - 1 from by decide,
    show bfloat16.maxNormalExponent = 127 from by decide]

/-- At a positive `x`, tininess after rounding in the mode `m` is FloatLib's at `m`'s rounding of
a positive magnitude. -/
theorem isTiny_pos {f : FloatFormat} {m : Model.IEEERoundingMode} (hx : 0 < x) :
    Tininess.afterRounding.IsTiny f m x ↔
      Model.AlgebraicRounding.TinyAfterRounding f (m.magnitudeRounding false) x := by
  simp [Tininess.IsTiny, abs_of_pos hx, not_lt.mpr hx.le]

/-- At binary32 every mode rounds an `x` with `2^-149 ≤ x ≤ 1` into `[2^-149, 1]`. -/
theorem roundAt_mem {m : Model.IEEERoundingMode} (h1 : 2 ^ (-149 : ℤ) ≤ x) (h2 : x ≤ 1) :
    2 ^ (-149 : ℤ) ≤ Model.roundAt binary32 x m ∧ Model.roundAt binary32 x m ≤ 1 := by
  have hg : FloatLib.Floats.Formats.Flocq.GenericRepresentable FloatLib.Numerics.binaryRadix
      (Model.fexpOf binary32) (2 ^ (-149 : ℤ)) :=
    (FloatLib.Floats.Formats.Flocq.genericRepresentable_flt_iff binary32.minSubnormalExponent
      (binary32.fracWidth + 1) (by positivity) _).2
      ⟨by positivity, ⟨1, -149⟩, by simp [FloatLib.Floats.Formats.Flocq.toReal,
        FloatLib.Floats.Formats.Flocq.bpow_binaryRadix], by decide, by decide⟩
  constructor
  · calc (2 : ℝ) ^ (-149 : ℤ) = Model.roundAt binary32 (2 ^ (-149 : ℤ)) m :=
          (Model.roundAt_of_genericFormat binary32 hg m).symm
      _ ≤ _ := Model.roundAt_mono binary32 h1 m
  · calc Model.roundAt binary32 x m ≤ Model.roundAt binary32 1 m := Model.roundAt_mono binary32 h2 m
      _ = 1 := Model.roundAt_one binary32 m

/-- At binary32 `cr m` admits no `+0` at an `x` with `2^-149 ≤ x ≤ 1`. -/
theorem cr_not_admits_posZero {m : Model.IEEERoundingMode} (h1 : 2 ^ (-149 : ℤ) ≤ x)
    (h2 : x ≤ 1) :
    ¬ (NumRule.cr m : NumRule binary32).Admits (.real x) (Model.posZero binary32) := by
  intro h
  obtain ⟨hlo, -⟩ := roundAt_mem (m := m) h1 h2
  obtain ⟨-, h⟩ := h.clause trivial
  simp only [Model.toReal_posZero] at h
  linarith [h ▸ hlo, show (0 : ℝ) < 2 ^ (-149 : ℤ) by positivity]

/-! ## Review 92 F1: tininess after rounding in the rule's mode, binary32 -/

local notation "x₁" => ((2 : ℝ) ^ (-126 : ℤ) - 2 ^ (-151 : ℤ))
local notation "x₂" => ((2 : ℝ) ^ (-126 : ℤ) - 3 * 2 ^ (-151 : ℤ))

theorem tiny_down_x₁ : Tininess.afterRounding.IsTiny binary32 .down x₁ :=
  (isTiny_pos (by norm_num)).2 (by
    simp only [Model.IEEERoundingMode.magnitudeRounding, Model.AlgebraicRounding.TinyAfterRounding,
      Bool.false_eq_true, ↓reduceIte, b32_minNormal]; norm_num)
theorem not_tiny_up_x₁ : ¬ Tininess.afterRounding.IsTiny binary32 .up x₁ := by
  rw [isTiny_pos (by norm_num)]
  simp only [Model.IEEERoundingMode.magnitudeRounding, Model.AlgebraicRounding.TinyAfterRounding,
    Bool.false_eq_true, ↓reduceIte, b32_underflowPredecessor]; norm_num
theorem not_tiny_nearest_x₁ : ¬ Tininess.afterRounding.IsTiny binary32 .nearest x₁ := by
  rw [isTiny_pos (by norm_num)]
  simp only [Model.IEEERoundingMode.magnitudeRounding, Model.AlgebraicRounding.TinyAfterRounding,
    b32_underflowMidpoint]; norm_num
theorem tiny_x₂ {m : Model.IEEERoundingMode} (hm : m = .down ∨ m = .up ∨ m = .nearest) :
    Tininess.afterRounding.IsTiny binary32 m x₂ := by
  rw [isTiny_pos (by norm_num)]
  rcases hm with rfl | rfl | rfl <;>
    simp only [Model.IEEERoundingMode.magnitudeRounding, Model.AlgebraicRounding.TinyAfterRounding,
      Bool.false_eq_true, ↓reduceIte, b32_minNormal, b32_underflowPredecessor,
      b32_underflowMidpoint] <;> norm_num

example : (NumRule.ftz false true .afterRounding (.cr .down) : NumRule binary32).Admits (.real x₁)
    (Model.posZero binary32) :=
  .ftzFlush (m := .down) (by simp [NumRule.tinyModes, NumRule.modes]) tiny_down_x₁ (by simp)
example : ¬ (NumRule.ftz false true .afterRounding (.cr .up) : NumRule binary32).Admits (.real x₁)
    (Model.posZero binary32) := by
  intro h
  cases h with
  | leaf hl _ => exact (hl : False).elim
  | ftzSpecial h _ => exact h _ rfl
  | ftzKeep hm _ h =>
    simp only [NumRule.tinyModes, NumRule.modes, Option.getD_some, List.mem_singleton] at hm
    subst hm
    exact cr_not_admits_posZero (by norm_num) (by norm_num) h
  | ftzFlush hm ht _ =>
    simp only [NumRule.tinyModes, NumRule.modes, Option.getD_some, List.mem_singleton] at hm
    subst hm
    exact not_tiny_up_x₁ ht
example : ¬ (NumRule.ftz false true .afterRounding (.cr .nearest) : NumRule binary32).Admits
    (.real x₁) (Model.posZero binary32) := by
  intro h
  cases h with
  | leaf hl _ => exact (hl : False).elim
  | ftzSpecial h _ => exact h _ rfl
  | ftzKeep hm _ h =>
    simp only [NumRule.tinyModes, NumRule.modes, Option.getD_some, List.mem_singleton] at hm
    subst hm
    exact cr_not_admits_posZero (by norm_num) (by norm_num) h
  | ftzFlush hm ht _ =>
    simp only [NumRule.tinyModes, NumRule.modes, Option.getD_some, List.mem_singleton] at hm
    subst hm
    exact not_tiny_nearest_x₁ ht
example {m : Model.IEEERoundingMode} (hm : m = .down ∨ m = .up ∨ m = .nearest) :
    (NumRule.ftz false true .afterRounding (.cr m) : NumRule binary32).Admits (.real x₂)
      (Model.posZero binary32) :=
  .ftzFlush (m := m) (by simp [NumRule.tinyModes, NumRule.modes]) (tiny_x₂ hm) (by simp)
example : (NumRule.ftz false true .afterRounding .faithful : NumRule binary32).Admits (.real x₁)
    (Model.posZero binary32) :=
  .ftzFlush (m := .down) (by simp [NumRule.tinyModes, NumRule.modes]) tiny_down_x₁ (by simp)
example {w : Model binary32} (h : (NumRule.cr .up : NumRule binary32).Admits (.real x₁) w) :
    (NumRule.ftz false true .afterRounding .faithful : NumRule binary32).Admits (.real x₁) w :=
  .ftzKeep (m := .up) (by simp [NumRule.tinyModes, NumRule.modes]) (fun h' => not_tiny_up_x₁ h'.2) h

/-! ## Review 92 F6: applicability apart from admission -/

example : ¬ (NumRule.oneOf [] : NumRule binary32).Applies (.real x) := by
  rintro ⟨w, h⟩
  rcases h.meets trivial with h | h <;> simp [NumRule.Meets, NumRule.Overflow, NumRule.modes] at h

/-- No binary32 word has the value `1 + 2^-24`: a finite word is `M · 2^E` with `|M| < 2^24`. -/
theorem toReal_ne_one_add {w : Model binary32} (hw : w.isFinite = true) :
    w.toReal ≠ 1 + 2 ^ (-24 : ℤ) := by
  intro h
  obtain ⟨-, ⟨M, E⟩, hx, hM, -⟩ :=
    (FloatLib.Floats.Formats.Flocq.genericRepresentable_flt_iff binary32.minSubnormalExponent
      (binary32.fracWidth + 1) (by positivity) _).1 (Model.toReal_genericFormat_of_isFinite w hw)
  have hM' : M.natAbs < 16777216 := hM
  rw [h] at hx
  simp only [FloatLib.Floats.Formats.Flocq.toReal,
    FloatLib.Floats.Formats.Flocq.bpow_binaryRadix] at hx
  have key : (M : ℝ) * 2 ^ (E + 24) = 2 ^ 24 + 1 := by
    rw [zpow_add₀ two_ne_zero, ← mul_assoc, ← hx]; norm_num
  obtain ⟨k, hk | hk⟩ := Int.eq_nat_or_neg (E + 24)
  · rw [hk, zpow_natCast] at key
    have hk' : M * 2 ^ k = 2 ^ 24 + 1 := by exact_mod_cast key
    rcases k with _ | k
    · simp only [pow_zero, mul_one] at hk'
      omega
    · rw [pow_succ, ← mul_assoc] at hk'
      generalize M * 2 ^ k = N at hk'
      omega
  · rw [hk, zpow_neg, zpow_natCast] at key
    have hk' : M = 2 ^ k * (2 ^ 24 + 1) := by
      field_simp at key
      exact_mod_cast key
    have h1 : (1 : ℤ) ≤ 2 ^ k := one_le_pow₀ (by norm_num)
    generalize (2 : ℤ) ^ k = t at hk' h1
    omega

example : ¬ (NumRule.exact : NumRule binary32).Applies (.real (1 + 2 ^ (-24 : ℤ))) := by
  rintro ⟨w, h⟩
  rcases h.meets trivial with ⟨hw, h⟩ | h
  · exact toReal_ne_one_add hw h
  · simp [NumRule.Overflow, NumRule.modes] at h

/-- At binary32 `2^128` overflows under nearest-even. -/
theorem b32_overflow_nearest :
    (Model.maxFinite binary32 false).toReal < |Model.roundAt binary32 (2 ^ 128) .nearest| := by
  have ht : (0 : ℝ) < 2 ^ 128 := by positivity
  have h := Model.AlgebraicRounding.posMaxFinite_lt_abs_roundAt_iff (fmt := binary32) .nearest
    false ht
  simp only [Bool.false_eq_true, ↓reduceIte] at h
  refine h.2 ?_
  simp only [Model.IEEERoundingMode.magnitudeRounding, Model.AlgebraicRounding.Overflows,
    b32_overflowMidpoint]
  left; norm_num

example : (NumRule.cr .nearest : NumRule binary32).AdmitsOver (.real (2 ^ 128))
    (Model.posInf binary32) :=
  .leafOver ⟨.nearest, by simp [NumRule.modes], b32_overflow_nearest,
    by rw [decide_eq_false (by norm_num : ¬ (2 : ℝ) ^ 128 < 0)]; rfl⟩
example : ¬ ∃ w, (NumRule.cr .nearest : NumRule binary32).Admits (.real (2 ^ 128)) w := by
  rw [NumRule.exists_admits_iff_of_modes rfl]
  rintro ⟨m, hm, hle⟩
  simp only [List.mem_singleton] at hm
  subst hm
  exact absurd hle (not_le.mpr b32_overflow_nearest)
example : (NumRule.cr .up : NumRule binary32).AdmitsOver (.real (-2 ^ 128))
    (Model.maxFinite binary32 true) := by
  have ht : (0 : ℝ) < 2 ^ 128 := by positivity
  have h := Model.AlgebraicRounding.posMaxFinite_lt_abs_roundAt_iff (fmt := binary32) .up true ht
  simp only [↓reduceIte] at h
  refine .leafOver ⟨.up, by simp [NumRule.modes], h.2 ?_, ?_⟩
  · simp only [Model.IEEERoundingMode.magnitudeRounding, ↓reduceIte,
      Model.AlgebraicRounding.Overflows, b32_overflowLimit, le_refl]
  · rw [decide_eq_true (by norm_num : (-2 ^ 128 : ℝ) < 0)]; rfl
example : (NumRule.cr .towardZero : NumRule bfloat16).AdmitsOver (.real (2 ^ 128))
    (Model.maxFinite bfloat16 false) := by
  have ht : (0 : ℝ) < 2 ^ 128 := by positivity
  have h := Model.AlgebraicRounding.posMaxFinite_lt_abs_roundAt_iff (fmt := bfloat16) .towardZero
    false ht
  simp only [Bool.false_eq_true, ↓reduceIte] at h
  refine .leafOver ⟨.towardZero, by simp [NumRule.modes], h.2 ?_, ?_⟩
  · simp only [Model.IEEERoundingMode.magnitudeRounding, Model.AlgebraicRounding.Overflows,
      bf16_overflowLimit, le_refl]
  · rw [decide_eq_false (by norm_num : ¬ (2 : ℝ) ^ 128 < 0)]; rfl

example {E W : Type} (val : E → List W → ℝ) (key : E → OpKey) (args : E → List W) :
    ∃ Φ : E → Model binary32,
      Profile.Admissible (fun e as => .real (val e as)) Φ key args (fun _ => .faithful) :=
  Profile.exists_admissible_iff.2 fun _ => NumRule.applies_of_modes rfl _

/-! ## Review 93 F1: `faithful` at `2^128 - 2^103`, binary32 -/

local notation "X" => ((2 : ℝ) ^ 128 - 2 ^ 103)

/-- At binary32 `X` rounds up past the largest finite magnitude. -/
theorem b32_X_up : (Model.maxFinite binary32 false).toReal < |Model.roundAt binary32 X .up| := by
  have ht : (0 : ℝ) < X := by norm_num
  have hu := Model.AlgebraicRounding.posMaxFinite_lt_abs_roundAt_iff (fmt := binary32) .up false ht
  simp only [Bool.false_eq_true, ↓reduceIte, Model.IEEERoundingMode.magnitudeRounding,
    Model.AlgebraicRounding.Overflows, b32_posMax] at hu
  have hmax : (Model.maxFinite binary32 false).toReal = 2 ^ 128 - 2 ^ 104 := b32_posMax
  rw [hmax]
  exact hu.2 (by norm_num)

/-- At binary32 `X` rounds down to a finite word. -/
theorem b32_X_down :
    ∃ w : Model binary32, w.isFinite = true ∧ w.toReal = Model.roundAt binary32 X .down := by
  have ht : (0 : ℝ) < X := by norm_num
  have hd := Model.AlgebraicRounding.posMaxFinite_lt_abs_roundAt_iff (fmt := binary32) .down
    false ht
  simp only [Bool.false_eq_true, ↓reduceIte, Model.IEEERoundingMode.magnitudeRounding,
    Model.AlgebraicRounding.Overflows, b32_posMax, b32_overflowLimit] at hd
  exact ⟨_, (Model.roundReal_roundsTo (fmt := binary32) .down ht.ne').finite
    (not_lt.1 fun h => by rw [b32_posMax] at h; linarith [hd.1 h])⟩

-- `Admits` admits a word at `X`, and only finite words with the downward rounding's value.
example : ∃ w : Model binary32, NumRule.faithful.Admits (.real X) w :=
  b32_X_down.imp fun _ h => .leaf trivial ⟨h.1, .inl h.2⟩
example {w : Model binary32} (h : NumRule.faithful.Admits (.real X) w) :
    w.isFinite = true ∧ w.toReal = Model.roundAt binary32 X .down := by
  obtain ⟨hf, hv | hv⟩ := h.clause trivial
  · exact ⟨hf, hv⟩
  · have hle := Model.abs_toReal_le_posMaxFinite_of_isFinite w hf
    rw [hv] at hle
    exact absurd hle (not_le.mpr b32_X_up)
-- So `+∞` is not admitted, and with overflow results it is.
example : ¬ (NumRule.faithful : NumRule binary32).Admits (.real X) (Model.posInf binary32) :=
  fun h => absurd (h.clause trivial).1 (by decide)
example : (NumRule.faithful : NumRule binary32).AdmitsOver (.real X) (Model.posInf binary32) :=
  .leafOver ⟨.up, by simp [NumRule.modes], b32_X_up,
    by rw [decide_eq_false (by norm_num : ¬ X < 0)]; rfl⟩
-- `Admits` applies at binary32's `1` and bfloat16's `0`.
example : ∃ w, (NumRule.cr .nearest : NumRule binary32).Admits (.real 1) w := by
  refine (NumRule.exists_admits_iff_of_modes rfl 1).2 ⟨.nearest, by simp, ?_⟩
  have hmax : (Model.maxFinite binary32 false).toReal = 2 ^ 128 - 2 ^ 104 := b32_posMax
  rw [Model.roundAt_one, hmax]
  norm_num
example : ∃ w, (NumRule.faithful : NumRule bfloat16).Admits (.real 0) w := by
  refine (NumRule.exists_admits_iff_of_modes rfl 0).2 ⟨.down, by simp, ?_⟩
  have h := Model.abs_toReal_le_posMaxFinite_of_isFinite (Model.posZero bfloat16)
    (Model.isFinite_posZero _)
  rw [Model.toReal_posZero, abs_zero] at h
  rw [show Model.roundAt bfloat16 0 .down = 0 by simp, abs_zero]
  exact h

/-! ## Review 92 F7: an exact zero has no sign; a table selects one -/

example (r : NumRule binary32) : (NumRule.specials [(.real 0, Model.posZero binary32)] r).Admits
    (.real 0) (Model.posZero binary32) := .specialsListed (by simp)
example (r : NumRule binary32) : ¬ (NumRule.specials [(.real 0, Model.posZero binary32)] r).Admits
    (.real 0) (Model.negZero binary32) := by
  intro h
  cases h with
  | leaf hl _ => exact (hl : False).elim
  | specialsListed h =>
    simp only [List.mem_singleton, Prod.mk.injEq, true_and] at h
    exact absurd h (by decide)
  | specialsOf h _ => exact h _ (List.mem_singleton_self _)
example : (NumRule.cr .nearest : NumRule binary32).Admits (.real 0) (Model.negZero binary32) ∧
    (NumRule.cr .nearest : NumRule binary32).Admits (.real 0) (Model.posZero binary32) :=
  ⟨.leaf trivial ⟨by simp, by simp⟩, .leaf trivial ⟨by simp, by simp⟩⟩

/-! ## `sat`, `specials`, `Profile.Admissible` and `DetSite` -/

-- `sat` at −∞; `specials` off its table and on it.
example : (NumRule.sat .faithful : NumRule binary32).Admits (.inf true)
    (Model.maxFinite binary32 true) := .satInf
example {w : Model binary32} : (NumRule.specials [(.nan, Model.canonicalNaN binary32)]
    .unspecified : NumRule binary32).Admits (.real 1) w := .specialsOf (fun _ h => by simp at h)
    .unspecified
example : (NumRule.specials [(.nan, Model.canonicalNaN binary32)] .faithful :
    NumRule binary32).Admits .nan (Model.canonicalNaN binary32) := .specialsListed (by simp)

-- `Profile.Admissible`.
example {E W : Type} (exact : E → List W → ExactVal) (Φ : E → Model binary32) (key : E → OpKey)
    (args : E → List W) : Profile.Admissible exact Φ key args (fun _ => .unspecified) :=
  fun _ => .unspecified
example (k : OpKey) : Profile.Admissible (fun (_ : Unit) (_ : List (Model bfloat16)) => .nan)
    (fun _ => Model.canonicalNaN bfloat16) (fun _ => k) (fun _ => [])
    (fun _ => .specials [(.nan, Model.canonicalNaN bfloat16)] .faithful) :=
  fun _ => .specialsListed (by simp)

-- `DetSite`, and the mutant.
example (k : OpKey) : DetSite (fun _ : Bool => k) (fun _ => Model.posZero binary32)
    (fun _ => ([] : List (Model binary32))) k := fun _ _ _ _ _ => rfl
example (k : OpKey) : ¬ DetSite (fun _ : Bool => k)
    (fun b => if b then Model.posZero binary32 else Model.negZero binary32)
    (fun _ => ([] : List (Model binary32))) k :=
  fun h => absurd (h true false rfl rfl rfl) (by decide)

-- `fuseRound_admits` in binary32 and in binary16, and at `2^17` in binary16, where `fuseRound`
-- returns `+∞`.
example (s : ℚ) := fuseRound_admits (fc := binary32) (by decide) s
example (s : ℚ) := fuseRound_admits (fc := binary16) (by decide) s
example : (fuseRule binary16).AdmitsOver (.real ((2 ^ 17 : ℚ) : ℝ)) (fuseRound binary16 (2 ^ 17)) :=
  fuseRound_admits (by decide) _

/-- The format of event `b` of a two-format profile: binary32 for `true`, bfloat16 for `false`. -/
def twoFmt (b : Bool) : FloatFormat := cond b binary32 bfloat16

/-- `Profile.AdmissibleFmt` at two formats (audit GPU-05's rest): the events `true` at binary32 and
`false` at bfloat16, each returning its format's `+0` at the exact result `0`, are admissible
under `exact`. -/
example : Profile.AdmissibleFmt twoFmt (fun (_ : Bool) (_ : List Unit) => .real 0)
    (fun b => Model.posZero (twoFmt b)) (fun _ => []) (fun _ => .exact) :=
  fun _ => .leaf trivial ⟨Model.isFinite_posZero _, Model.toReal_posZero _⟩

/-- The mutant at two formats: the event `false` returns bfloat16's canonical NaN at the exact
result `0`, which `exact` does not admit. -/
example : ¬ Profile.AdmissibleFmt twoFmt (fun (_ : Bool) (_ : List Unit) => .real 0)
    (fun b => match b with
      | true => Model.posZero binary32
      | false => Model.canonicalNaN bfloat16) (fun _ => []) (fun _ => .exact) := fun h => by
  have h₀ := h false
  cases h₀ with
  | leaf _ h => exact absurd h.1 (by decide)
  | leafOver h =>
    obtain ⟨m, hm, -⟩ := h
    simp [NumRule.modes] at hm

/-- `Profile.admissible_iff_admissibleFmt` at binary32 (every key): the one-format profile of `+0`
at the exact result `0` under `exact`. -/
example (k : OpKey) :
    Profile.Admissible (fun (_ : Unit) (_ : List Unit) => .real 0)
        (fun _ => Model.posZero binary32) (fun _ => k) (fun _ => []) (fun _ => .exact) ↔
      Profile.AdmissibleFmt (fun _ => binary32) (fun (_ : Unit) (_ : List Unit) => .real 0)
        (fun _ => Model.posZero binary32) (fun _ => []) (fun _ => .exact) :=
  Profile.admissible_iff_admissibleFmt _ _ _ _ _

/-- `Profile.admissible_iff_admissibleFmt` at bfloat16 (every key): the one-format profile of the
canonical NaN at the exact result NaN under the table that lists it. -/
example (k : OpKey) :
    Profile.Admissible (fun (_ : Unit) (_ : List (Model bfloat16)) => .nan)
        (fun _ => Model.canonicalNaN bfloat16) (fun _ => k) (fun _ => [])
        (fun _ => .specials [(.nan, Model.canonicalNaN bfloat16)] .faithful) ↔
      Profile.AdmissibleFmt (fun _ => bfloat16) (fun (_ : Unit) (_ : List (Model bfloat16)) => .nan)
        (fun _ => Model.canonicalNaN bfloat16) (fun _ => [])
        (fun _ => .specials [(.nan, Model.canonicalNaN bfloat16)] .faithful) :=
  Profile.admissible_iff_admissibleFmt _ _ _ _ _

end GPUCore.Tests.Num.Profile
