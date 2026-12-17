module

public import FloatLib.Floats.Formats.BinaryInterchange.Analysis.HalfUlp
public import FloatLib.Floats.Formats.BinaryInterchange.Operations.Compare.Runtime
public import FloatLib.Floats.Formats.BinaryInterchange.Format.Catalog
public import GPUCore.Num.FDPA

/-!
# Numeric rules, operation keys and the ulp metric

The rule language of REDESIGN.md section 7.2 (the design notes) and the ulp metric of its section 7.3, over
FloatLib v4.1.0's `FloatFormat` and its words `Model f`, for every format.

* `NumRule f`: the rule a hardware operation's result obeys in format `f`: exact, correctly
  rounded in a mode, faithful, one of several modes, within `k` ulps of the correctly rounded or
  of the exact value, a relative or absolute bound on a domain, piecewise, flushed to zero, with
  saturation, a minimum or maximum, a member of the FDPA family (`fdpa`, GPUCore/Num/FDPA.lean),
  or unspecified; and (REDESIGN v5 7.2) stochastic with `r` random bits at a
  `BitLayout`, truncated to `F` bits below a `RefExp`, or another rule with a `SpecialTable`.
  Their meaning on a word is `NumRule.Admits` (GPUCore/Num/Profile.lean).
* `ExactVal`, `SpecialTable f`, `BitLayout` and `RefExp`: the parameter types of the last three
  constructors. `ExactVal` is the exact result of an operation (a real, a signed infinity or not
  a number; a reading, v5 7.1 leaves its type open), the key of a `SpecialTable f`, a list of
  exact results and the words of `f` returned at them. `BitLayout.extract` is the random integer
  that the `r` bits `[lo, lo + r)` of an operand give, and `BitLayout.Fits` says that they lie in
  its width. `RefExp.exp` is the reference exponent of a truncation: `⌊log₂ |x|⌋` of the exact
  value itself (`own`) or a fixed one.
* `NaNPolicy` and `ZeroOrder`, the parameters of `NumRule.minmax`, and `minmaxOf`, the word a
  minimum or maximum returns under them. PTX's `min` and `max` are `.minmax .drop .signed`: a NaN
  operand is dropped and the other operand returned, and +0.0 > −0.0. PTX's `.NaN` qualifier is
  `.minmax .propagate .signed`: a NaN operand gives a NaN. The NaN returned is FloatLib's
  canonical NaN of the format (`Model.canonicalNaN?`), `0x7FC00000` at binary32, where PTX
  states the canonical NaN `0x7FFFFFFF`; the tests check only that the result is a NaN. Finite
  values and infinities are ordered by FloatLib's `Model.compare`. Under `.unordered` two zeros
  compare equal and the first operand is returned: a reading, for sources that do not order the
  zeros. AMD's choice by MODE.IEEE is not modeled.
* `FTree fo ι`: the tree language of section 7.4: leaves, two-operand additions under a
  `NumRule fo`, and fused nodes under an `FDPA` over a list of subtrees (its addends; at a leaf,
  an exact product) onto an accumulator. It has no evaluation here.
* `IntRule`: two's-complement wrapping to a width, or saturation to a range (PTX `.satfinite`),
  with `IntRule.fit`, the integer each rule gives for an exact integer result.
* `OpKey`: the key of a numeric row: the ISA, the operation, its shape and types, the target,
  the SASS opcode with its shape suffix, the SKU when rows differ inside one target, the mode
  state and the tool when the lowering decides the numerics. `ModeState` records `.ftz`,
  `.satfinite` and other mode registers by name and value (AMD MODE.denorm, MODE.IEEE,
  FP16_OVFL, SH_MEM_CONFIG[8]); `ToolKey` records a tool, its version and its flags.
* `UlpOfCR f k x w`: the word `w` is within `k` ulps of the correctly rounded value of the real
  `x`, `|w - RN x| ≤ k · ulpAt f (RN x)`, on the domain where both are meaningful: `x` is below
  the overflow threshold (FloatLib's `Model.overflowMidpoint f`, the largest finite value plus
  half an ulp, where nearest-even rounding overflows), and `w` is finite, so not a NaN
  (`UlpOfCR.isNaN_eq_false`). `RN` is FloatLib's `Model.roundAt f`, nearest-even rounding onto
  the grid of `f` without an upper exponent bound; the premise on `x` is the domain on which the
  format's own nearest-even rounding does not overflow. `ulpAt` is FloatLib's `Model.ulpAt f`, the
  spacing of the binade of `|y|` (the subnormal spacing below the normal range). The premises of
  section 7.3's theorems are the fields of `UlpOfCR`.

## Main statements

* `ulpAt_eq_of_bpow_le`: on the binade `[2^(e-1), 2^e)` one ulp is `2 ^ fexpOf f e`.
* `exists_int_mul_bpow_of_le_ulpAt`: a value of the grid is an integer multiple of every power
  of two at or below its ulp.
* `ulpOfCR_le_exact`: `k` ulps from the correctly rounded value is at most `k + 1/2` ulps of the
  correctly rounded value from the exact one, for every `k`, format, real and word.
* `ulpOfCR_of_exact`: the converse for a natural `k`: a finite word below `k + 1/2` ulps of `x`
  from `x`, whose own ulp is at least that of `RN x`, is within `k` ulps of `RN x`, for every
  format, real below the overflow threshold and finite word.
* `ulpAt_roundAt_le_two_mul`: nearest rounding at most doubles the ulp; so
  `ulpOfCR_le_exact_ulpAt`: `k ≥ 0` ulps from the correctly rounded value is at most `2k + 1/2`
  ulps of the exact value with the ulp at the exact value, the legacy metric.
* `ulpOfCR_of_exact_of_lt_minNormal`: the converse needs no spacing premise when the correctly
  rounded value is below the normal range.
* The example at the end: without the spacing premise the converse fails. It is one specific
  counterexample, at binary32 in the binade `[1, 2)`: `x = 1 + 0.55 U` with `U = 2^-23`, whose
  correctly rounded value is `1 + U`, and the word `0x3F7FFFFD`, `1 - 3U/2`, one binade down:
  `|w - x| = 2.05 U < 2.055 U` but `|w - RN x| = 2.5 U > 2 U`.

The file imports only FloatLib and GPUCore/Num/FDPA.lean, as every GPUCore module imports only
Lean core, Mathlib, FloatLib and GPUCore.
-/

@[expose] public section

namespace GPUCore.Num

open FloatLib.Floats.Formats.BinaryInterchange FloatLib.Floats.Formats.Flocq
open FloatLib.Numerics (binaryRadix)
open FloatFormat (binary32)

/-- How a minimum or maximum treats a NaN operand. -/
inductive NaNPolicy where
  /-- A NaN operand is dropped and the other operand returned; two NaNs give a NaN (PTX `min`
  and `max` without `.NaN`). -/
  | drop
  /-- A NaN operand gives a NaN (PTX `min.NaN` and `max.NaN`). -/
  | propagate
  deriving DecidableEq, Repr

/-- How a minimum or maximum orders the two zeros. -/
inductive ZeroOrder where
  /-- +0.0 > −0.0 (PTX `min` and `max`). -/
  | signed
  /-- The two zeros compare equal and the first operand is returned (a reading). -/
  | unordered
  deriving DecidableEq, Repr

/-- When an underflow is detected, before or after rounding (IEEE 754-2019 §7.5). -/
inductive Tininess where
  | beforeRounding
  | afterRounding
  deriving DecidableEq, Repr

/-- The exact result of an operation (REDESIGN v5 7.1's `exact e (args e)`, the first argument of
`NumRule.Admits`): a real, an infinity, or not a number. A reading: v5 leaves its type open. A zero
result has no sign here. -/
inductive ExactVal where
  /-- The real `x`. -/
  | real (x : ℝ)
  /-- An infinity, negative when `neg`. -/
  | inf (neg : Bool)
  /-- Not a number. -/
  | nan

/-- A table of special values (REDESIGN v5 7.2's `SpecialTable f`, the `t` of
`NumRule.specials`): exact results, each with a word of `f` that the operation returns there, as
PTX states for `ex2.approx`, `lg2.approx` and `rsqrt.approx` at the infinities, the zeros and NaN.
Keyed on the exact result, not on the operands: a reading, since `NumRule.Admits` sees only the
exact result (v5 7.1). -/
abbrev SpecialTable (f : FloatFormat) : Type := List (ExactVal × Model f)

/-- Where the random bits of a stochastic rounding come from (REDESIGN v5 7.2's `BitLayout`, the
`layout` of `NumRule.stochastic`; PTX `cvt.rs` takes them from its `rbits` operand, AMD CDNA4's
`CVT_SR_FP8_F32` from its second operand): the bits `[lo, lo + r)` of a `width`-bit operand, for
the rule's `r`. Which bits an instruction uses is the data of its row, not stated here. -/
structure BitLayout where
  /-- The width of the operand that holds the random bits. -/
  width : ℕ
  /-- The position of the lowest random bit. -/
  lo : ℕ
  deriving DecidableEq, Repr

/-- The `r` random bits lie in the operand: `lo + r ≤ width`. -/
def BitLayout.Fits (b : BitLayout) (r : ℕ) : Prop := b.lo + r ≤ b.width

instance (b : BitLayout) (r : ℕ) : Decidable (b.Fits r) :=
  inferInstanceAs (Decidable (b.lo + r ≤ b.width))

/-- The random integer in `[0, 2 ^ r)` that the bits `[lo, lo + r)` of the operand `bits` give. -/
def BitLayout.extract (b : BitLayout) (r bits : ℕ) : ℕ := (bits >>> b.lo) % 2 ^ r

/-- The reference exponent of a truncation (REDESIGN v5 7.2's `RefExp`, the `ref` of
`NumRule.truncTo`). -/
inductive RefExp where
  /-- The exponent `⌊log₂ |x|⌋` of the exact value `x` itself. -/
  | own
  /-- The fixed exponent `e`, set by the operation (a block's shared exponent, for instance). -/
  | fixed (e : ℤ)
  deriving DecidableEq, Repr

/-- The exponent that `ref` gives the exact value `x`: `Int.log 2 |x|` (`⌊log₂ |x|⌋`, and `0` at
`x = 0`) for `own`, `e` for `fixed e`. -/
noncomputable def RefExp.exp : RefExp → ℝ → ℤ
  | .own, x => Int.log 2 |x|
  | .fixed e, _ => e

/-- The rule an operation's result obeys in format `f` (REDESIGN.md section 7.2; `stochastic`,
`truncTo` and `specials` since round 92, after `unspecified`, where v5 7.2 lists them earlier). -/
inductive NumRule (f : FloatFormat) where
  /-- The exact value, which the format represents. -/
  | exact
  /-- The exact value correctly rounded in the mode `m`. -/
  | cr (m : Model.IEEERoundingMode)
  /-- One of the two format values next to the exact value. -/
  | faithful
  /-- The exact value correctly rounded in one of the modes `ms`. -/
  | oneOf (ms : List Model.IEEERoundingMode)
  /-- Within `k` ulps of the correctly rounded value (`UlpOfCR`). -/
  | ulpOfCR (k : ℚ)
  /-- Within `k` ulps of the exact value. -/
  | ulpOfExact (k : ℚ)
  /-- Within relative error `ε` of the exact value on `dom`. -/
  | rel (ε : ℝ) (dom : Set ℝ)
  /-- Within absolute error `δ` of the exact value on `dom`. -/
  | absErr (δ : ℝ) (dom : Set ℝ)
  /-- The rule of the first part whose set holds the exact value. -/
  | piecewise (parts : List (Set ℝ × NumRule f))
  /-- `r` with subnormal inputs (`inp`) or outputs (`out`) flushed to zero, tininess `tiny`. -/
  | ftz (inp out : Bool) (tiny : Tininess) (r : NumRule f)
  /-- `r` with results beyond the finite range saturated to the largest finite magnitude. -/
  | sat (r : NumRule f)
  /-- A minimum or maximum (`minmaxOf`). -/
  | minmax (nan : NaNPolicy) (zeros : ZeroOrder)
  /-- The FDPA family member `p` (GPUCore/Num/FDPA.lean). -/
  | fdpa (p : FDPA)
  /-- No rule is stated. -/
  | unspecified
  /-- Stochastic rounding: one of the two format values next to the exact value, chosen by `r`
  random bits that `layout` takes from an operand (PTX `cvt.rs`, AMD `CVT_SR_FP8_F32`). Its law
  is not stated here; GPUCore/Num/Profile.lean reads it pointwise as `faithful` (v5 7.8:
  stochastic rounding refines faithful). -/
  | stochastic (r : ℕ) (layout : BitLayout)
  /-- The exact value `x` truncated toward zero to a multiple of `2 ^ (ref.exp x - F)`: `F` bits
  below the reference exponent. -/
  | truncTo (F : ℕ) (ref : RefExp)
  /-- `r`, except at the exact results listed in `t`, where the result is a word listed there. -/
  | specials (t : SpecialTable f) (r : NumRule f)

/-- A summation tree over leaves `ι` (REDESIGN.md section 7.4): a leaf, a two-operand addition
whose result obeys the rule `r` in the format `fo`, or a fused node: the FDPA `p` over the
subtrees `terms`, its addends (at a leaf, an exact product), onto the accumulator `acc`. -/
inductive FTree (fo : FloatFormat) (ι : Type) where
  | leaf (i : ι)
  | add (r : NumRule fo) (l r' : FTree fo ι)
  | fused (p : FDPA) (terms : List (FTree fo ι)) (acc : FTree fo ι)

/-- The word that a minimum (`isMax = false`) or maximum (`isMax = true`) under `nan` and
`zeros` returns, in every format. A NaN result is the format's canonical NaN. -/
def minmaxOf {f : FloatFormat} (nan : NaNPolicy) (zeros : ZeroOrder) (isMax : Bool)
    (x y : Model f) : Model f :=
  let nanWord := (Model.canonicalNaN? f).getD x
  if x.isNaN && y.isNaN then nanWord
  else if x.isNaN then
    match nan with
    | .drop => y
    | .propagate => nanWord
  else if y.isNaN then
    match nan with
    | .drop => x
    | .propagate => nanWord
  else
    match Model.compare x y with
    | some .lt => if isMax then y else x
    | some .gt => if isMax then x else y
    | _ =>
      match zeros with
      | .signed =>
        if x.isZero && y.isZero then
          Model.zero f (if isMax then x.signBit && y.signBit else x.signBit || y.signBit)
        else x
      | .unordered => x

/-- The rule of an integer result. -/
inductive IntRule where
  /-- Two's-complement wrapping to `bits` bits (PTX `.s32` accumulation without `.satfinite`,
  `dp4a`, AMD `V_MFMA_I32_*_I8`). -/
  | wrap (bits : ℕ)
  /-- Saturation to `[lo, hi]` (PTX `.satfinite`: MIN_INT32 to MAX_INT32). -/
  | satfinite (lo hi : ℤ)
  deriving DecidableEq, Repr

/-- The integer that the rule gives for the exact integer result `v`. -/
def IntRule.fit : IntRule → ℤ → ℤ
  | .wrap bits, v => Int.bmod v (2 ^ bits)
  | .satfinite lo hi, v => max lo (min hi v)

/-- The mode state that decides an operation's numerics. -/
structure ModeState where
  /-- The `.ftz` qualifier. -/
  ftz : Bool
  /-- The `.satfinite` qualifier. -/
  satfinite : Bool
  /-- Other mode registers, by name and value: AMD MODE.denorm, MODE.IEEE, FP16_OVFL and
  SH_MEM_CONFIG[8]. -/
  registers : List (String × ℕ)
  deriving DecidableEq, Repr

/-- The tool that lowers an operation, when the lowering decides the numerics. -/
structure ToolKey where
  /-- The tool: ptxas, a JIT. -/
  tool : String
  /-- Its version. -/
  version : String
  /-- Its flags. -/
  flags : List String
  deriving DecidableEq, Repr

/-- The key of a numeric row (REDESIGN.md section 7.2). -/
structure OpKey where
  /-- The ISA and its version: "ptx-9.5", "amdgcn-gfx942", "spirv-1.6". -/
  isa : String
  /-- The operation: "mma.sync", "wgmma.mma_async", "tcgen05.mma", "ex2.approx". -/
  op : String
  /-- The shape and types: "m16n8k32.f32.e4m3.e4m3.f32". -/
  kind : String
  /-- The target: "sm_89", "sm_90a", "sm_100a", "sm_120", "gfx942". -/
  target : String
  /-- The SASS opcode with its shape suffix: "QMMA.16816", "QMMA.16832", "HMMA.16816". -/
  sass : Option String
  /-- The SKU, when rows differ inside one target (A100 and A30 are both sm_80). -/
  sku : Option String
  /-- The mode state. -/
  mode : ModeState
  /-- The tool, when the lowering decides the numerics. -/
  tool : Option ToolKey
  deriving DecidableEq, Repr

/-- `w` is within `k` ulps of the correctly rounded value of `x`, on the domain of `RN` and
`toReal`: `x` below the overflow threshold and `w` finite (so not a NaN). -/
structure UlpOfCR (f : FloatFormat) (k : ℚ) (x : ℝ) (w : Model f) : Prop where
  /-- `x` is below the threshold where nearest-even rounding overflows. -/
  noOverflow : |x| < (Model.overflowMidpoint f).toReal
  /-- `w` is finite. -/
  finite : w.isFinite = true
  /-- `|w - RN x| ≤ k · ulpAt f (RN x)`. -/
  close : |w.toReal - Model.roundAt f x| ≤ (k : ℝ) * Model.ulpAt f (Model.roundAt f x)

variable (f : FloatFormat)

/-- A word within `k` ulps of a correctly rounded value is not a NaN. -/
theorem UlpOfCR.isNaN_eq_false {f : FloatFormat} {k : ℚ} {x : ℝ} {w : Model f}
    (h : UlpOfCR f k x w) : w.isNaN = false :=
  Model.isNaN_eq_false_of_isFinite_eq_true w h.finite

/-- On the binade `[2^(e-1), 2^e)` one ulp is `2 ^ fexpOf f e`, in every format. -/
theorem ulpAt_eq_of_bpow_le {x : ℝ} {e : ℤ} (hlo : bpow binaryRadix (e - 1) ≤ |x|)
    (hhi : |x| < bpow binaryRadix e) :
    Model.ulpAt f x = bpow binaryRadix (Model.fexpOf f e) := by
  have hx : x ≠ 0 := abs_pos.mp ((bpow.pos _ _).trans_le hlo)
  rw [Model.ulpAt, ulp.of_ne_zero _ _ _ hx, cexp, magnitude_eq_of_bpow_bounds _ _ _ hlo hhi]

/-- A value of the grid of `f` is an integer multiple of every power of two at or below its ulp,
in every format. -/
theorem exists_int_mul_bpow_of_le_ulpAt {v : ℝ}
    (hv : GenericRepresentable binaryRadix (Model.fexpOf f) v) {e : ℤ}
    (he : bpow binaryRadix e ≤ Model.ulpAt f v) : ∃ m : ℤ, v = m * bpow binaryRadix e := by
  by_cases hv0 : v = 0
  · exact ⟨0, by simp [hv0]⟩
  · rw [Model.ulpAt, ulp.of_ne_zero _ _ _ hv0, bpow_le_bpow_iff] at he
    exact exists_int_mul_bpow_of_le_cexp hv he

/-- The correctly rounded value is on the grid. -/
private theorem genericRepresentable_roundAt (x : ℝ) :
    GenericRepresentable binaryRadix (Model.fexpOf f) (Model.roundAt f x) :=
  genericRepresentable_round (β := binaryRadix) (fexp := Model.fexpOf f) nearestEven x

/-- `k` ulps from the correctly rounded value is at most `k + 1/2` ulps of the correctly rounded
value from the exact value, for every format, `k`, real and word. -/
theorem ulpOfCR_le_exact {k : ℚ} {x : ℝ} {w : Model f} (h : UlpOfCR f k x w) :
    |w.toReal - x| ≤ ((k : ℝ) + 1 / 2) * Model.ulpAt f (Model.roundAt f x) := by
  have h1 : |Model.roundAt f x - x| ≤ Model.ulpAt f x / 2 := Model.abs_roundAt_sub_le f x
  have h2 : Model.ulpAt f x / 2 ≤ Model.ulpAt f (Model.roundAt f x) / 2 :=
    Model.halfUlpAt_le_halfUlpAt_roundAt f x
  have h3 := abs_sub_le w.toReal (Model.roundAt f x) x
  linarith only [h.close, h1, h2, h3]

/-- The converse of `ulpOfCR_le_exact` for a natural `k`: a finite word less than `k + 1/2` ulps
of `x` from `x`, whose own ulp is at least that of `RN x`, is within `k` ulps of `RN x`, for every
format, real below the overflow threshold and finite word. Both values are then integer multiples
of the ulp of `RN x`, and their distance is less than `k + 1` of it. -/
theorem ulpOfCR_of_exact (k : ℕ) {x : ℝ} {w : Model f}
    (hx : |x| < (Model.overflowMidpoint f).toReal) (hw : w.isFinite = true)
    (hs : Model.ulpAt f (Model.roundAt f x) ≤ Model.ulpAt f w.toReal)
    (h : |w.toReal - x| < ((k : ℝ) + 1 / 2) * Model.ulpAt f x) : UlpOfCR f k x w := by
  refine ⟨hx, hw, ?_⟩
  obtain ⟨e, -, hU⟩ := Model.exists_ulpAt_eq_bpow f (Model.roundAt f x)
  obtain ⟨a, ha⟩ := exists_int_mul_bpow_of_le_ulpAt f
    (Model.toReal_genericFormat_of_isFinite w hw) (hU ▸ hs)
  obtain ⟨b, hb⟩ := exists_int_mul_bpow_of_le_ulpAt f (genericRepresentable_roundAt f x) hU.ge
  obtain ⟨c, hc⟩ : ∃ c : ℤ, c = a - b := ⟨_, rfl⟩
  have hU0 : 0 < bpow binaryRadix e := bpow.pos _ _
  have h1 : |Model.roundAt f x - x| ≤ Model.ulpAt f x / 2 := Model.abs_roundAt_sub_le f x
  have h2 : Model.ulpAt f x / 2 ≤ Model.ulpAt f (Model.roundAt f x) / 2 :=
    Model.halfUlpAt_le_halfUlpAt_roundAt f x
  have h3 := abs_sub_le w.toReal x (Model.roundAt f x)
  have h4 : |x - Model.roundAt f x| = |Model.roundAt f x - x| := abs_sub_comm _ _
  have hk0 : (0 : ℝ) ≤ k := Nat.cast_nonneg k
  have hux : 0 ≤ Model.ulpAt f x := ulp.nonneg _ _ _
  have hdiff : w.toReal - Model.roundAt f x = (c : ℝ) * bpow binaryRadix e := by
    rw [ha, hb, hc]; push_cast; ring
  have hlt : |(c : ℝ)| * bpow binaryRadix e < ((k : ℝ) + 1) * bpow binaryRadix e := by
    have h5 : ((k : ℝ) + 1 / 2) * Model.ulpAt f x + Model.ulpAt f x / 2 ≤
        ((k : ℝ) + 1) * bpow binaryRadix e := by
      rw [← hU]; nlinarith only [h2, hk0, hux]
    rw [← abs_of_pos hU0, ← abs_mul, ← hdiff, abs_of_pos hU0]
    linarith only [h, h1, h3, h4, h5]
  have hm : |(c : ℝ)| < (k : ℝ) + 1 := lt_of_mul_lt_mul_right hlt hU0.le
  have hm' : |c| ≤ (k : ℤ) := by
    have h6 : ((|c| : ℤ) : ℝ) < (((k + 1 : ℕ) : ℤ) : ℝ) := by
      rw [Int.cast_abs]; push_cast; exact hm
    have h7 := Int.cast_lt.mp h6
    omega
  have hm'' : |(c : ℝ)| ≤ (k : ℝ) := by
    rw [← Int.cast_abs]; exact_mod_cast hm'
  rw [hdiff, abs_mul, abs_of_pos hU0, ← hU]
  push_cast
  exact mul_le_mul_of_nonneg_right hm'' (hU ▸ hU0.le)

/-- Nearest rounding at most doubles the ulp, in every format: with `2 ^ g` the ulp of `x`, the
real `x`, and so `RN x`, lies in `[-2^(g+p), 2^(g+p)]` (`p` the precision), whose endpoints are on
the grid with ulp `2 ^ (g + 1)`. -/
theorem ulpAt_roundAt_le_two_mul (x : ℝ) :
    Model.ulpAt f (Model.roundAt f x) ≤ 2 * Model.ulpAt f x := by
  obtain ⟨g, hg, hu, hx⟩ : ∃ g : ℤ, f.minSubnormalExponent ≤ g ∧
      Model.ulpAt f x = bpow binaryRadix g ∧
      |x| ≤ bpow binaryRadix (g + ((f.fracWidth : ℤ) + 1)) := by
    by_cases hx0 : x = 0
    · refine ⟨f.minSubnormalExponent, le_rfl, by rw [hx0]; exact Model.ulpAt_zero f, ?_⟩
      rw [hx0, abs_zero]
      exact (bpow.pos _ _).le
    · refine ⟨cexp binaryRadix (Model.fexpOf f) x, ?_, ulp.of_ne_zero _ _ x hx0, ?_⟩
      · simp only [cexp, Model.fexpOf, fltExp]
        exact le_max_right _ _
      · refine (abs_lt_bpow_magnitude binaryRadix x).le.trans ((bpow_le_bpow_iff _ _ _).mpr ?_)
        simp only [cexp, Model.fexpOf, fltExp]
        have := le_max_left (magnitude binaryRadix x - ((f.fracWidth : ℤ) + 1))
          f.minSubnormalExponent
        omega
  have hT : 0 < bpow binaryRadix (g + ((f.fracWidth : ℤ) + 1)) := bpow.pos _ _
  have hfix : Model.roundAt f (bpow binaryRadix (g + ((f.fracWidth : ℤ) + 1))) =
      bpow binaryRadix (g + ((f.fracWidth : ℤ) + 1)) := by
    rw [Model.roundAt_eq_round]
    exact round_preserves_generic _ _ (Model.genericFormat_bpow f (by omega))
  have hR : |Model.roundAt f x| ≤ bpow binaryRadix (g + ((f.fracWidth : ℤ) + 1)) := by
    rw [abs_le] at hx ⊢
    have h1 := Model.roundAt_mono f hx.1
    have h2 := Model.roundAt_mono f hx.2
    rw [Model.roundAt_neg] at h1
    change -Model.roundAt f (bpow binaryRadix (g + ((f.fracWidth : ℤ) + 1))) ≤ _ at h1
    rw [hfix] at h1 h2
    exact ⟨h1, h2⟩
  calc Model.ulpAt f (Model.roundAt f x)
      ≤ Model.ulpAt f (bpow binaryRadix (g + ((f.fracWidth : ℤ) + 1))) :=
        Model.ulpAt_mono f (by rwa [abs_of_pos hT])
    _ = bpow binaryRadix (Model.fexpOf f (g + ((f.fracWidth : ℤ) + 1) + 1)) := by
        apply ulpAt_eq_of_bpow_le f <;> rw [abs_of_pos hT]
        · rw [add_sub_cancel_right]
        · exact (bpow_lt_bpow_iff _ _ _).mpr (by omega)
    _ = bpow binaryRadix (g + 1) := by
        congr 1
        simp only [Model.fexpOf, fltExp]
        rw [max_eq_left (by omega)]
        omega
    _ = 2 * Model.ulpAt f x := by
        rw [hu, bpow_binaryRadix, bpow_binaryRadix, zpow_add_one₀ two_ne_zero]
        ring

/-- The conversion to the legacy exact-value metric: `k ≥ 0` ulps from the correctly rounded
value is at most `2k + 1/2` ulps of the exact value, the ulp taken at the exact value, for every
format, real and word. The factor `2` is the binade that `RN x` can reach above `x`
(`ulpAt_roundAt_le_two_mul`). -/
theorem ulpOfCR_le_exact_ulpAt {k : ℚ} (hk : 0 ≤ k) {x : ℝ} {w : Model f}
    (h : UlpOfCR f k x w) :
    |w.toReal - x| ≤ (2 * (k : ℝ) + 1 / 2) * Model.ulpAt f x := by
  have h1 : |Model.roundAt f x - x| ≤ Model.ulpAt f x / 2 := Model.abs_roundAt_sub_le f x
  have h2 := mul_le_mul_of_nonneg_left (ulpAt_roundAt_le_two_mul f x)
    (show (0 : ℝ) ≤ k by exact_mod_cast hk)
  have h3 := abs_sub_le w.toReal (Model.roundAt f x) x
  linarith only [h.close, h1, h2, h3]

/-- `ulpOfCR_of_exact` without the spacing premise where the correctly rounded value is below the
normal range: its ulp is then the subnormal spacing, the least ulp. For every format, natural
`k`, real below the overflow threshold and finite word. -/
theorem ulpOfCR_of_exact_of_lt_minNormal (k : ℕ) {x : ℝ} {w : Model f}
    (hx : |x| < (Model.overflowMidpoint f).toReal) (hw : w.isFinite = true)
    (hr : |Model.roundAt f x| < Model.minNormalAt f)
    (h : |w.toReal - x| < ((k : ℝ) + 1 / 2) * Model.ulpAt f x) : UlpOfCR f k x w := by
  refine ulpOfCR_of_exact f k hx hw ?_ h
  obtain ⟨e, he, hU⟩ := Model.exists_ulpAt_eq_bpow f w.toReal
  rw [Model.ulpAt_eq_of_abs_lt_minNormalAt f hr, hU]
  exact (bpow_le_bpow_iff _ _ _).mpr he

/-- Without the spacing premise of `ulpOfCR_of_exact` the converse fails. This counterexample is
specific: binary32, the binade `[1, 2)` with `U = ulpAt 1 = 2^-23`, `x = 1 + 0.55 U`, whose
correctly rounded value is `1 + U`, and the word `0x3F7FFFFD`, `1 - 3U/2`, one binade down. Then
`|w - x| = 2.05 U < 2.055 U` but `|w - RN x| = 2.5 U > 2 U`. -/
example : ∃ (x : ℝ) (w : Model binary32), |x| < (Model.overflowMidpoint binary32).toReal ∧
    w.isFinite = true ∧ |w.toReal - x| < 2.055 * Model.ulpAt binary32 x ∧
    ¬ UlpOfCR binary32 2 x w := by
  have hU : ∀ y : ℝ, 1 ≤ |y| → |y| < 2 → Model.ulpAt binary32 y = 1 / 8388608 := by
    intro y hlo hhi
    rw [ulpAt_eq_of_bpow_le binary32 (e := 1) (by norm_num [bpow_binaryRadix]; exact hlo)
      (by norm_num [bpow_binaryRadix]; exact hhi), bpow_binaryRadix,
      show Model.fexpOf binary32 1 = -23 by decide]
    norm_num
  have hwq : Model.toRat? (Model.ofNatBits 0x3F7FFFFD : Model binary32) =
      some (16777213 / 16777216) := by decide +kernel
  refine ⟨1 + 11 / 167772160, Model.ofNatBits 0x3F7FFFFD, ?_,
    Model.Algebraic.isFinite_of_toRat?_eq_some hwq, ?_, ?_⟩
  · rw [← FloatLib.Numerics.Dyadic.cast_toRat,
      show (Model.overflowMidpoint binary32).toRat = 33554431 * 2 ^ 103 by decide +kernel]
    norm_num [abs_of_pos]
  · rw [Model.Algebraic.toReal_of_toRat?_eq_some hwq, hU _ (by norm_num [abs_of_pos])
      (by norm_num [abs_of_pos])]
    norm_num [abs_of_neg]
  · intro h
    have hc := h.close
    have hR : |Model.roundAt binary32 (1 + 11 / 167772160) - (1 + 11 / 167772160)| ≤
        Model.ulpAt binary32 (1 + 11 / 167772160) / 2 := Model.abs_roundAt_sub_le _ _
    have hg := genericRepresentable_roundAt binary32 (1 + 11 / 167772160)
    rw [hU _ (by norm_num [abs_of_pos]) (by norm_num [abs_of_pos]), abs_le] at hR
    generalize Model.roundAt binary32 (1 + 11 / 167772160) = r at hR hc hg
    have hr1 : 1 ≤ |r| := by rw [abs_of_pos (by linarith only [hR.1])]; linarith only [hR.1]
    have hr2 : |r| < 2 := by rw [abs_of_pos (by linarith only [hR.1])]; linarith only [hR.2]
    have hUr := hU r hr1 hr2
    obtain ⟨m, hm⟩ := exists_int_mul_bpow_of_le_ulpAt binary32 hg (e := -23)
      (by rw [hUr, bpow_binaryRadix]; norm_num)
    rw [bpow_binaryRadix] at hm
    have hm1 : (8388608 : ℝ) < m := by
      have h1 : (1 : ℝ) < m * 2 ^ (-23 : ℤ) := by rw [← hm]; linarith only [hR.1]
      norm_num at h1
      linarith only [h1]
    have hm2 : (8388609 : ℝ) ≤ m := by
      have h1 : (8388608 : ℤ) < m := by exact_mod_cast hm1
      exact_mod_cast (show (8388609 : ℤ) ≤ m by omega)
    rw [hUr, Model.Algebraic.toReal_of_toRat?_eq_some hwq, abs_le, hm] at hc
    have hc1 := hc.1
    norm_num at hc1
    linarith only [hc1, hm2]

end GPUCore.Num
