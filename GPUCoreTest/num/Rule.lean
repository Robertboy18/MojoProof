module

import GPUCore.Num.Rule

/-! # `GPUCore/Num/Rule.lean` at four formats, and `minmaxOf` decided

`ulpOfCR_le_exact` and `ulpOfCR_of_exact` hold for every FloatLib format. The first examples
apply each at binary16, bfloat16, binary32 and binary64, one line each, with `k` and the real `x`
left free; `ulpAt_roundAt_le_two_mul`, `ulpOfCR_le_exact_ulpAt` and
`ulpOfCR_of_exact_of_lt_minNormal` follow at two formats each (the last at binary32 with `k = 2`,
the subnormal case of the A100 sweep's 2.384-ulp word, BUGS.md B12). `minmaxOf` is decided by
`decide` at binary32 and bfloat16: PTX's `max(NaN, 1)` is `1`,
`max.NaN(NaN, 1)` is a NaN, `max` and `min` order +0.0 above −0.0, and a NaN input with PTX's
canonical pattern `0x7FFFFFFF` is dropped too; the last `minmaxOf` example is the mutant check
that `max(NaN, 1)` is not a NaN under `.drop`. `IntRule.fit` wraps and saturates at 32 and 8
bits, and two `OpKey`s that differ only in their SASS shape suffix are different keys. The
parameters of the constructors `stochastic`, `truncTo` and `specials` (REDESIGN v5 7.2): a
`BitLayout` that fits and one that does not, by `decide`, and the random integer it extracts; the
reference exponent of `2 ^ -3` under `RefExp.own` and of every real under `RefExp.fixed`; a
`SpecialTable` with `ex2`'s three special values at binary32; and one rule with each constructor.
-/

namespace GPUCore.Tests.Num.Rule

open FloatLib.Floats.Formats.BinaryInterchange FloatLib.Floats.Formats.BinaryInterchange.FloatFormat
open GPUCore.Num

variable {k : ℚ} {n : ℕ} {x : ℝ}

example {w : Model binary16} (h : UlpOfCR binary16 k x w) :
    |w.toReal - x| ≤ ((k : ℝ) + 1 / 2) * Model.ulpAt binary16 (Model.roundAt binary16 x) :=
  ulpOfCR_le_exact binary16 h
example {w : Model bfloat16} (h : UlpOfCR bfloat16 k x w) :
    |w.toReal - x| ≤ ((k : ℝ) + 1 / 2) * Model.ulpAt bfloat16 (Model.roundAt bfloat16 x) :=
  ulpOfCR_le_exact bfloat16 h
example {w : Model binary32} (h : UlpOfCR binary32 k x w) :
    |w.toReal - x| ≤ ((k : ℝ) + 1 / 2) * Model.ulpAt binary32 (Model.roundAt binary32 x) :=
  ulpOfCR_le_exact binary32 h
example {w : Model binary64} (h : UlpOfCR binary64 k x w) :
    |w.toReal - x| ≤ ((k : ℝ) + 1 / 2) * Model.ulpAt binary64 (Model.roundAt binary64 x) :=
  ulpOfCR_le_exact binary64 h

example {w : Model binary16} (hx : |x| < (Model.overflowMidpoint binary16).toReal)
    (hw : w.isFinite = true)
    (hs : Model.ulpAt binary16 (Model.roundAt binary16 x) ≤ Model.ulpAt binary16 w.toReal)
    (h : |w.toReal - x| < ((n : ℝ) + 1 / 2) * Model.ulpAt binary16 x) : UlpOfCR binary16 n x w :=
  ulpOfCR_of_exact binary16 n hx hw hs h
example {w : Model bfloat16} (hx : |x| < (Model.overflowMidpoint bfloat16).toReal)
    (hw : w.isFinite = true)
    (hs : Model.ulpAt bfloat16 (Model.roundAt bfloat16 x) ≤ Model.ulpAt bfloat16 w.toReal)
    (h : |w.toReal - x| < ((n : ℝ) + 1 / 2) * Model.ulpAt bfloat16 x) : UlpOfCR bfloat16 n x w :=
  ulpOfCR_of_exact bfloat16 n hx hw hs h
example {w : Model binary32} (hx : |x| < (Model.overflowMidpoint binary32).toReal)
    (hw : w.isFinite = true)
    (hs : Model.ulpAt binary32 (Model.roundAt binary32 x) ≤ Model.ulpAt binary32 w.toReal)
    (h : |w.toReal - x| < ((n : ℝ) + 1 / 2) * Model.ulpAt binary32 x) : UlpOfCR binary32 n x w :=
  ulpOfCR_of_exact binary32 n hx hw hs h
example {w : Model binary64} (hx : |x| < (Model.overflowMidpoint binary64).toReal)
    (hw : w.isFinite = true)
    (hs : Model.ulpAt binary64 (Model.roundAt binary64 x) ≤ Model.ulpAt binary64 w.toReal)
    (h : |w.toReal - x| < ((n : ℝ) + 1 / 2) * Model.ulpAt binary64 x) : UlpOfCR binary64 n x w :=
  ulpOfCR_of_exact binary64 n hx hw hs h

example : Model.ulpAt binary16 (Model.roundAt binary16 x) ≤ 2 * Model.ulpAt binary16 x :=
  ulpAt_roundAt_le_two_mul binary16 x
example : Model.ulpAt binary64 (Model.roundAt binary64 x) ≤ 2 * Model.ulpAt binary64 x :=
  ulpAt_roundAt_le_two_mul binary64 x

example (hk : 0 ≤ k) {w : Model binary32} (h : UlpOfCR binary32 k x w) :
    |w.toReal - x| ≤ (2 * (k : ℝ) + 1 / 2) * Model.ulpAt binary32 x :=
  ulpOfCR_le_exact_ulpAt binary32 hk h
example (hk : 0 ≤ k) {w : Model bfloat16} (h : UlpOfCR bfloat16 k x w) :
    |w.toReal - x| ≤ (2 * (k : ℝ) + 1 / 2) * Model.ulpAt bfloat16 x :=
  ulpOfCR_le_exact_ulpAt bfloat16 hk h

example {w : Model binary32} (hx : |x| < (Model.overflowMidpoint binary32).toReal)
    (hw : w.isFinite = true) (hr : |Model.roundAt binary32 x| < Model.minNormalAt binary32)
    (h : |w.toReal - x| < ((2 : ℕ) + 1 / 2) * Model.ulpAt binary32 x) : UlpOfCR binary32 2 x w :=
  ulpOfCR_of_exact_of_lt_minNormal binary32 2 hx hw hr h
example {w : Model binary16} (hx : |x| < (Model.overflowMidpoint binary16).toReal)
    (hw : w.isFinite = true) (hr : |Model.roundAt binary16 x| < Model.minNormalAt binary16)
    (h : |w.toReal - x| < ((n : ℝ) + 1 / 2) * Model.ulpAt binary16 x) : UlpOfCR binary16 n x w :=
  ulpOfCR_of_exact_of_lt_minNormal binary16 n hx hw hr h

example {w : Model binary32} (h : UlpOfCR binary32 k x w) : w.isNaN = false := h.isNaN_eq_false

-- PTX `max(NaN, 1) = 1` and `max.NaN(NaN, 1) = NaN` at binary32 (NaN `0x7FC00000`, one
-- `0x3F800000`).
example : minmaxOf .drop .signed true (Model.ofNatBits 0x7FC00000 : Model binary32)
    (Model.ofNatBits 0x3F800000) = Model.ofNatBits 0x3F800000 := by decide
example : (minmaxOf .propagate .signed true (Model.ofNatBits 0x7FC00000 : Model binary32)
    (Model.ofNatBits 0x3F800000)).isNaN = true := by decide
example : minmaxOf .drop .signed true (Model.ofNatBits 0x7FFFFFFF : Model binary32)
    (Model.ofNatBits 0x3F800000) = Model.ofNatBits 0x3F800000 := by decide
-- +0.0 > −0.0, for `max` and `min`, and `max(1, 2) = 2`.
example : minmaxOf .drop .signed true (Model.ofNatBits 0x80000000 : Model binary32)
    (Model.ofNatBits 0) = Model.ofNatBits 0 := by decide
example : minmaxOf .drop .signed false (Model.ofNatBits 0 : Model binary32)
    (Model.ofNatBits 0x80000000) = Model.ofNatBits 0x80000000 := by decide
example : minmaxOf .drop .signed true (Model.ofNatBits 0x3F800000 : Model binary32)
    (Model.ofNatBits 0x40000000) = Model.ofNatBits 0x40000000 := by decide
-- The same at bfloat16 (NaN `0x7FC0`, one `0x3F80`).
example : minmaxOf .drop .signed true (Model.ofNatBits 0x7FC0 : Model bfloat16)
    (Model.ofNatBits 0x3F80) = Model.ofNatBits 0x3F80 := by decide
example : (minmaxOf .propagate .signed true (Model.ofNatBits 0x7FC0 : Model bfloat16)
    (Model.ofNatBits 0x3F80)).isNaN = true := by decide
-- The mutant: under `.drop`, `max(NaN, 1)` is not a NaN.
example : (minmaxOf .drop .signed true (Model.ofNatBits 0x7FC00000 : Model binary32)
    (Model.ofNatBits 0x3F800000)).isNaN = false := by decide

-- `IntRule.fit`: 32-bit wrapping and `.satfinite`, and 8-bit wrapping.
example : IntRule.fit (.wrap 32) (2 ^ 31) = -2 ^ 31 := by decide
example : IntRule.fit (.satfinite (-2 ^ 31) (2 ^ 31 - 1)) (2 ^ 31) = 2 ^ 31 - 1 := by decide
example : IntRule.fit (.wrap 8) 200 = -56 := by decide

-- Two FP8 `mma.sync` keys that differ only in the SASS shape suffix are different keys.
example :
    ({ isa := "ptx-9.5", op := "mma.sync", kind := "m16n8k32.f32.e4m3.e4m3.f32",
       target := "sm_89", sass := some "QMMA.16816", sku := none,
       mode := ⟨false, false, []⟩, tool := none } : OpKey) ≠
    { isa := "ptx-9.5", op := "mma.sync", kind := "m16n8k32.f32.e4m3.e4m3.f32",
      target := "sm_89", sass := some "QMMA.16832", sku := none,
      mode := ⟨false, false, []⟩, tool := none } := by decide

-- The parameters of `stochastic`, `truncTo` and `specials` (REDESIGN v5 7.2). `stochastic`: 16
-- random bits at bit 16 of a 32-bit operand fit and 17 do not; the 8 bits there of `0xABCD1234`
-- give `0xCD`; a bfloat16 rule with them.
example : (⟨32, 16⟩ : BitLayout).Fits 16 ∧ ¬ (⟨32, 16⟩ : BitLayout).Fits 17 := by decide
example : (⟨32, 16⟩ : BitLayout).extract 8 0xABCD1234 = 0xCD := by decide
example : NumRule bfloat16 := .stochastic 8 ⟨32, 16⟩
-- `truncTo`: the own reference exponent of `2 ^ -3` is `-3`; a fixed one is itself at every `x`.
example : RefExp.own.exp ((2 : ℝ) ^ (-3 : ℤ)) = -3 := by
  rw [RefExp.exp, abs_of_pos (by positivity)]
  exact_mod_cast Int.log_zpow (R := ℝ) (by norm_num : 1 < 2) (-3)
example (e : ℤ) : (RefExp.fixed e).exp x = e := rfl
example : NumRule binary32 := .truncTo 23 .own
-- `specials`: a table at binary32 with `ex2`'s values at −∞ (exact `0`), +∞ and NaN, and a rule
-- that is `faithful` elsewhere.
example : (ExactVal.real 0, Model.posZero binary32) ∈ ([(.real 0, Model.posZero binary32),
    (.inf false, Model.posInf binary32), (.nan, Model.canonicalNaN binary32)] :
    SpecialTable binary32) := List.mem_cons_self ..
example : NumRule binary32 := .specials [(.inf false, Model.posInf binary32)] .faithful

end GPUCore.Tests.Num.Rule
