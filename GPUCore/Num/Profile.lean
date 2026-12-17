module

public import GPUCore.Num.Rule
public import FloatLib.Floats.Formats.BinaryInterchange.Rounding.Comparison.Underflow
public import FloatLib.Floats.Formats.BinaryInterchange.Algebraic.Rounding.DirectedProof

/-!
# What a numeric rule admits, admissible profiles and determinism sites

REDESIGN v5 section 7.1 (the version adopted), over FloatLib v4.1.0's words `Model f`,
for every format:

* `NumRule.AdmitsIf o r v w`: the rule `r` (GPUCore/Num/Rule.lean) admits the word `w` as the
  result of an operation whose exact result is `v`, with a rounding rule's overflow results
  exactly when `o = true`; `NumRule.Admits` is `AdmitsIf false` (no overflow results, v5 7.1's
  `Admits` read strictly) and `NumRule.AdmitsOver` is `AdmitsIf true`. At a real exact value
  `x`, a rule other than
  `piecewise`, `ftz`, `sat`, `specials`, `fdpa` and `unspecified` (`NumRule.IsLeaf`) admits the
  words that meet its clause (`NumRule.Meets`): `exact`, the value `x`; `cr m`, `x`
  rounded in the mode `m` (FloatLib's `Model.roundAt`); `faithful`, `x` rounded down or up;
  `oneOf ms`, `x` rounded in one of the modes `ms`; `truncTo F ref`, `x` truncated toward zero to
  a multiple of `2 ^ (ref.exp x - F)` (`alignAt .towardZero`, GPUCore/Num/FDPA.lean); `ulpOfCR k`,
  `UlpOfCR`; `ulpOfExact k`, within `k · ulpAt f x` of `x`; `rel ε dom` and `absErr δ dom`, within
  `ε · |x|` or `δ` of `x` when `x ∈ dom`. Under `AdmitsOver` a rounding rule (`cr`,
  `faithful`, `oneOf`, `stochastic`: those with `NumRule.modes`) also admits, for each of its
  modes `m` in which `x` overflows, the overflow result of IEEE 754-2019 §7.4 in `m`
  (`NumRule.Overflow`), at every depth of `piecewise`, `ftz`, `sat` and `specials`. Nothing else
  is admitted at a real: where no word meets a leaf rule's clause (and, under `AdmitsOver`, none
  of its modes overflows), as for `.oneOf []` everywhere or `.exact` at a value no word has, the
  rule admits no word. At an infinite exact value a leaf rule admits the infinity of
  that sign, or in a format without infinities the format's native overflow value; at a NaN
  exact value every NaN, so nothing in a format without NaNs. `piecewise` admits what the rule
  of the first part holding `x` admits; `ftz` with an output flush admits, for each mode of its
  rule, the zeros where `x` is tiny in that mode and otherwise what its rule admits in that mode;
  `sat` admits its rule's finite words up to the largest finite magnitude and the largest finite
  word of the sign beyond it and at an infinity; `specials t r` admits the words that `t` lists
  at `v`, and at an exact result that `t` does not list, what `r` admits.
* `NumRule.Applies r v`: some word is admitted at `v` under `AdmitsOver`, the domain obligation
  of the rule.
* `Profile.Admissible exact Φ key args rule`: at every float event `e`, the rule of its key
  admits its result word `Φ e` at the exact result `exact e (args e)` of its operands under
  `AdmitsOver`, v5 7.1's `∀ e, (rule (key e)).Admits (exact e (args e)) (Φ e)` with overflow
  results (R-PROFILE-OVER).
* `DetSite key Φ args k`: DET-SITE at the key `k`, v5 7.1's measured clause per key: two events
  of key `k` with the same operand words have the same result word.

## Readings

* R-ADMITS-OVER: `NumRule.Admits` admits no overflow result: a leaf rule's words at a real are
  the finite words its clause allows (`NumRule.Admits.meets`, the statement of 2ac1ebe3), so a
  rounding rule admits no word where every one of its modes overflows
  (`NumRule.exists_admits_iff_of_modes`). `NumRule.AdmitsOver` adds, for a rounding rule whose
  rounding in a mode `m` (FloatLib's `Model.roundAt`, which has no upper exponent bound) exceeds
  the largest finite magnitude, the overflow result of §7.4 in `m`, FloatLib's
  `Model.directedOverflow`: the format's native overflow value (`Model.nativeOverflow`: the
  infinity of the sign in an IEEE format, the NaN in a format with NaNs and no infinities, the
  largest finite word of the sign in an all-finite format) when `m` carries the magnitude up, and
  the largest finite word of the sign otherwise. Under both, the other leaf rules admit only the
  finite words their clauses allow, so `exact`, `minmax` and `ulpOfCR` (whose clause needs `x`
  below the overflow threshold) admit nothing beyond the finite range, while `rel` and `absErr`
  admit every word at a real outside their domain (their clause is then `True`). Saturation is
  stated through `sat`, other behaviors through `specials`.
* R-PROFILE-OVER: `Profile.Admissible` and `NumRule.Applies` read admission with overflow results
  (`NumRule.AdmitsOver`): a device returns §7.4's overflow result, so a profile of device results
  that overflow is admissible, and a rounding rule applies at every real
  (`NumRule.applies_of_modes`). Under `NumRule.Admits` no assignment would be admissible at an
  overflowing event, so an admissibility premise there would be false.
* R-ADMITS-INF: at an infinite exact value in a format without infinities a leaf rule admits the
  format's native overflow value (FloatLib's `InfinityPolicy.native`, which OCP OFP8 rev. 1.0
  §5.2.1 Table 3 requires for a non-saturating conversion of an infinity); at a NaN exact value
  in a format without NaNs it admits nothing (FloatLib's conversions reject a NaN there).
* R-ADMITS-STOCH: `stochastic r layout` is read pointwise as `faithful` (v5 7.8: stochastic
  rounding refines faithful; `admits_stochastic_iff`). Its law, with El Arar et al.'s limited-bit
  bias through FloatLib's `bits_bias_bounds`, is a separate class of theorem and is not stated.
* R-ADMITS-MINMAX: `minmax` admits the exact value. Its NaN and zero policy is `minmaxOf` on the
  operand words, which the profile's `exact` applies to `args`; `Admits` sees only the result.
* R-ADMITS-FTZ: the input flush of `ftz` is the profile's: its `exact` is computed from the
  flushed operands. The output flush admits both zeros at a tiny exact value. Tininess
  (`Tininess.IsTiny`) is IEEE 754-2019 §7.5's: before rounding, `|x|` below the smallest normal
  magnitude; after rounding, in the mode `m` of the result, FloatLib's
  `AlgebraicRounding.TinyAfterRounding` at the magnitude rounding of `m` for the sign of `x`,
  the rounding of `|x|` to the format's precision with an unbounded exponent range below the
  smallest normal magnitude, stated by its boundaries (the smallest normal magnitude when the
  magnitude is truncated, the value of that grid before it when it is rounded up, their
  midpoint to nearest), the predicate of FloatLib's underflow flags
  (`ComparisonRounding.outcome_underflow_iff`). FloatLib's `Model.roundAt` is not that rounding:
  its grid has the subnormal spacing below the smallest normal magnitude. A rule with modes
  (`NumRule.modes`) decides keep or flush in each mode, its result in mode `m` being that of
  `cr m` (`NumRule.atMode`); a rule without modes reads its after-rounding tininess with
  nearest-even rounding (`NumRule.tinyModes`), so `ftz … (sat r)` does not see `r`'s mode:
  write `sat (ftz … r)`.
* R-ADMITS-SAT: `sat`'s boundary is the largest finite magnitude `Model.maxFinite f false`; a NaN
  exact result is left to its rule.
* R-ADMITS-PIECE: `piecewise` admits every word at an infinite or NaN exact value, whose parts
  are sets of reals, and at a real in no part.
* R-ADMITS-FDPA: `fdpa p` admits every word. Its meaning is `FDPA.stepVal` and the tree
  language `FTree` over the operands (GPUCore/Num/FDPA.lean), which `Admits` does not see. At its
  operands an FDPA rule admits exactly its chain's word under `NumRule.AdmitsAt`
  (R-ADMITS-FDPA-WORD, GPUCore/Num/Admit.lean), which refines `AdmitsIf`.
* R-ADMITS-ZERO: an exact result has no signed zero (`ExactVal.real 0` stands for both), so no
  rule can tell an exact `+0` from an exact `−0`, and the leaf rules, whose clauses read only a
  word's value, admit both zeros wherever they admit one (at `x = 0` and where `x` rounds to
  zero). A table can still select one zero word: `specials [(.real 0, Model.posZero f)] r` admits
  `+0` and not `−0` at `.real 0` (GPUCoreTest/num/Profile.lean).
* R-PROFILE-FORMAT: a profile has one result format `f`, as v5's `Φ : E → Word`. A semantics with
  a result format per key (GPUCore's `NumRules`) has one profile per format, over the events of
  the keys of that format; `Profile.AdmissibleFmt` states them at once, a format per event (audit
  GPU-05's rest), and `Profile.Admissible` is its case of one format
  (`Profile.admissible_iff_admissibleFmt`). Operand words are of any type `W`.
* R-DETSITE-USE: v5 7.1 lets only bitwise, recomputation and determinism theorems use `DetSite`;
  this file does not check its users.

## Main statements

* `NumRule.AdmitsIf.meets`: every word a leaf rule admits at a real meets its clause or, when
  overflow results are admitted, is the overflow result of one of its modes, for every flag,
  format, leaf rule, real and word; its corollaries `NumRule.Admits.clause` (every word
  `Admits` admits meets the clause), `NumRule.Admits.meets` (the statement of 2ac1ebe3: where
  some word meets the clause, every admitted word does) and `NumRule.AdmitsOver.meets` (a word
  `AdmitsOver` admits meets the clause or is an overflow result).
* `NumRule.AdmitsIf.over`: `AdmitsOver` admits every word `AdmitsIf o` admits, so every word
  `Admits` admits; `NumRule.AdmitsOver.admits_of_le`: where no mode of a leaf rule overflows,
  `AdmitsOver` admits only what `Admits` admits.
* `NumRule.AdmitsOver.meets_of_le` and `NumRule.AdmitsOver.meets_of_exists` (D40):
  R13's `NumRule.Admits.meets_of_le` and `NumRule.Admits.meets_of_exists`, word for word but
  for `Admits` read as `AdmitsOver`, the admission with overflow results that R13's `Admits` was:
  where no mode of a leaf rule overflows, every word `AdmitsOver` admits meets the clause; and for
  a leaf rule with at most one mode, where some word meets the clause, every word `AdmitsOver`
  admits does.
* `NumRule.meets_iff_of_modes`: a rounding rule's clause is a finite word with the value of a
  rounding in one of its modes.
* `NumRule.exists_admits_iff_of_modes`: a rounding rule admits a word at a real under `Admits`
  exactly when its rounding there in one of its modes is at most the largest finite magnitude;
  `NumRule.applies_of_modes`: a rule with a nonempty list of modes applies (`AdmitsOver`) at every
  real, for every format (so `cr m`, `faithful`, `stochastic` and `oneOf (m :: ms)` do).
* `Profile.exists_admissible_iff`: a profile has an admissible result assignment exactly when
  every event's rule applies at its exact result, for every type of events and operand words and
  every format.
* `admits_stochastic_iff`: a stochastic rule admits exactly what `faithful` admits, at every
  number of random bits, layout, exact result and word.
* `detSite_iff_exists`: DET-SITE at `k` holds exactly when the result words of the events of key
  `k` are a function of their operand words, for every type of events and operand words.
* `fuseRound_admits`: for every IEEE format `fc` and rational `s`, `fuseRule fc` (toward-zero
  rounding below `2 ^ (emax + 1)`, the overflow of rounding away from zero from there on) admits
  `fuseRound fc s` (GPUCore/Num/FDPA.lean, the fused adder's rounding) at `s` under
  `AdmitsOver`.

Instances are in GPUCoreTest/num/Profile.lean. The file imports GPUCore/Num/Rule.lean and two
FloatLib modules: the underflow and overflow boundaries
(`Rounding/Comparison/Underflow.lean`) and the rounding of a real into a word
(`Algebraic/Rounding/DirectedProof.lean`, `Model.roundReal_roundsTo`).
-/

@[expose] public section

namespace GPUCore.Num

open FloatLib.Floats.Formats.BinaryInterchange

variable {f : FloatFormat}

/-- The rules that `NumRule.AdmitsIf` reads through `NumRule.Meets` at a real exact value: every
constructor except `piecewise`, `ftz`, `sat`, `specials`, `fdpa` and `unspecified`. -/
def NumRule.IsLeaf : NumRule f → Prop
  | .piecewise _ | .ftz _ _ _ _ | .sat _ | .specials _ _ | .fdpa _ | .unspecified => False
  | _ => True

/-- `r.Meets x w`: the word `w` meets the clause that the leaf rule `r` puts on its result at the
exact real `x`; `True` for the other rules, whose meaning `NumRule.AdmitsIf` states. -/
noncomputable def NumRule.Meets : NumRule f → ℝ → Model f → Prop
  | .exact, x, w => w.isFinite = true ∧ w.toReal = x
  | .cr m, x, w => w.isFinite = true ∧ w.toReal = Model.roundAt f x m
  | .faithful, x, w => w.isFinite = true ∧
      (w.toReal = Model.roundAt f x .down ∨ w.toReal = Model.roundAt f x .up)
  | .oneOf ms, x, w => w.isFinite = true ∧ ∃ m ∈ ms, w.toReal = Model.roundAt f x m
  | .stochastic _ _, x, w => w.isFinite = true ∧
      (w.toReal = Model.roundAt f x .down ∨ w.toReal = Model.roundAt f x .up)
  | .truncTo F ref, x, w => w.isFinite = true ∧
      w.toReal = alignAt .towardZero (ref.exp x - F) x
  | .ulpOfCR k, x, w => UlpOfCR f k x w
  | .ulpOfExact k, x, w => w.isFinite = true ∧ |w.toReal - x| ≤ (k : ℝ) * Model.ulpAt f x
  | .rel ε dom, x, w => x ∈ dom → w.isFinite = true ∧ |w.toReal - x| ≤ ε * |x|
  | .absErr δ dom, x, w => x ∈ dom → w.isFinite = true ∧ |w.toReal - x| ≤ δ
  | .minmax _ _, x, w => w.isFinite = true ∧ w.toReal = x
  | _, _, _ => True

/-- The rounding modes of a rounding rule: `[m]` for `cr m`, rounding down and up for `faithful`
and `stochastic` (R-ADMITS-STOCH), `ms` for `oneOf ms`; `none` for the other rules. -/
def NumRule.modes : NumRule f → Option (List Model.IEEERoundingMode)
  | .cr m => some [m]
  | .faithful => some [.down, .up]
  | .oneOf ms => some ms
  | .stochastic _ _ => some [.down, .up]
  | _ => none

/-- The modes in which `ftz` decides tininess after rounding and keep or flush: the rule's modes,
and nearest-even for a rule without modes (R-ADMITS-FTZ). -/
def NumRule.tinyModes (r : NumRule f) : List Model.IEEERoundingMode :=
  r.modes.getD [.nearest]

/-- The rule `r` in the mode `m`: `cr m` for a rule with modes, `r` itself otherwise. -/
def NumRule.atMode (r : NumRule f) (m : Model.IEEERoundingMode) : NumRule f :=
  match r.modes with
  | some _ => .cr m
  | none => r

/-- `r.Overflow x w`: in one of the modes `m` of the rounding rule `r`, the rounding of `x`
(`Model.roundAt`, without an upper exponent bound) exceeds the largest finite magnitude, and `w` is
the overflow result of IEEE 754-2019 §7.4 in `m` for the sign of `x` (R-ADMITS-OVER). -/
noncomputable def NumRule.Overflow (r : NumRule f) (x : ℝ) (w : Model f) : Prop :=
  ∃ m ∈ r.modes.getD [], (Model.maxFinite f false).toReal < |Model.roundAt f x m| ∧
    w = Model.directedOverflow f (decide (x < 0)) (m.overflowRoundsMagnitudeUp (decide (x < 0)))

/-- **A rounding rule's clause is a rounding in one of its modes**: for every format and rule `r`
with modes `ms`, a word meets `r`'s clause at `x` exactly when it is finite and its value is `x`
rounded in some mode of `ms`. -/
theorem NumRule.meets_iff_of_modes {r : NumRule f} {ms : List Model.IEEERoundingMode}
    (hr : r.modes = some ms) {x : ℝ} {w : Model f} :
    r.Meets x w ↔ w.isFinite = true ∧ ∃ m ∈ ms, w.toReal = Model.roundAt f x m := by
  cases r <;> simp only [NumRule.modes, reduceCtorEq, Option.some.injEq] at hr <;> subst hr <;>
    simp [NumRule.Meets]

/-- The exact real `x` is tiny in `f` (IEEE 754-2019 §7.5) for a result in the mode `m`: below
the smallest normal magnitude before rounding; after rounding, FloatLib's `TinyAfterRounding` at
the magnitude rounding of `m` for the sign of `x`, the rounding with an unbounded exponent range
(R-ADMITS-FTZ). -/
noncomputable def Tininess.IsTiny (f : FloatFormat) :
    Tininess → Model.IEEERoundingMode → ℝ → Prop
  | .beforeRounding, _, x => |x| < Model.minNormalAt f
  | .afterRounding, m, x => Model.AlgebraicRounding.TinyAfterRounding f
      (m.magnitudeRounding (decide (x < 0))) |x|

/-- **The words a rule admits, with or without overflow results** (REDESIGN v5 7.1's `Admits`,
indexed): `NumRule.AdmitsIf o r v w` says that the rule `r` admits the word `w` as the result of
an operation whose exact result is `v`, a rounding rule's overflow results included exactly when
`o = true` (R-ADMITS-OVER). `NumRule.Admits` is `AdmitsIf false`, `NumRule.AdmitsOver` is
`AdmitsIf true`. The module docstring states each case and its readings. -/
inductive NumRule.AdmitsIf : Bool → NumRule f → ExactVal → Model f → Prop
  /-- A leaf rule admits a word that meets its clause. -/
  | leaf {o : Bool} {r : NumRule f} {x : ℝ} {w : Model f} :
      r.IsLeaf → r.Meets x w → NumRule.AdmitsIf o r (.real x) w
  /-- With overflow results, a rounding rule admits the overflow result of a mode in which `x`
  overflows (R-ADMITS-OVER). -/
  | leafOver {r : NumRule f} {x : ℝ} {w : Model f} :
      r.Overflow x w → NumRule.AdmitsIf true r (.real x) w
  /-- A leaf rule admits the infinity of the sign of an infinite exact value. -/
  | leafInf {o : Bool} {r : NumRule f} {neg : Bool} {w : Model f} :
      r.IsLeaf → Model.infinity? f neg = some w → NumRule.AdmitsIf o r (.inf neg) w
  /-- In a format without infinities a leaf rule admits the format's native overflow value at an
  infinite exact value (R-ADMITS-INF). -/
  | leafInfNative {o : Bool} {r : NumRule f} {neg : Bool} :
      r.IsLeaf → Model.infinity? f neg = none →
      NumRule.AdmitsIf o r (.inf neg) (Model.nativeOverflow f neg)
  /-- A leaf rule admits every NaN at a NaN exact value (R-ADMITS-INF). -/
  | leafNaN {o : Bool} {r : NumRule f} {w : Model f} :
      r.IsLeaf → w.isNaN = true → NumRule.AdmitsIf o r .nan w
  /-- `piecewise` admits what the rule of the first part holding `x` admits. -/
  | piecewisePart {o : Bool} {pre post : List (Set ℝ × NumRule f)} {s : Set ℝ} {r : NumRule f}
      {x : ℝ} {w : Model f} : (∀ p ∈ pre, x ∉ p.1) → x ∈ s → NumRule.AdmitsIf o r (.real x) w →
      NumRule.AdmitsIf o (.piecewise (pre ++ (s, r) :: post)) (.real x) w
  /-- `piecewise` admits every word at a real in no part (R-ADMITS-PIECE). -/
  | piecewiseNone {o : Bool} {parts : List (Set ℝ × NumRule f)} {x : ℝ} {w : Model f} :
      (∀ p ∈ parts, x ∉ p.1) → NumRule.AdmitsIf o (.piecewise parts) (.real x) w
  /-- `piecewise` admits every word at an infinite or NaN exact value (R-ADMITS-PIECE). -/
  | piecewiseSpecial {o : Bool} {parts : List (Set ℝ × NumRule f)} {v : ExactVal}
      {w : Model f} :
      (∀ x : ℝ, v ≠ .real x) → NumRule.AdmitsIf o (.piecewise parts) v w
  /-- `ftz` admits what its rule admits in a mode `m` unless the output is flushed at an `x` tiny
  in `m` (R-ADMITS-FTZ). -/
  | ftzKeep {o : Bool} {inp out : Bool} {tiny : Tininess} {r : NumRule f} {x : ℝ} {w : Model f}
      {m : Model.IEEERoundingMode} : m ∈ r.tinyModes → ¬ (out = true ∧ tiny.IsTiny f m x) →
      NumRule.AdmitsIf o (r.atMode m) (.real x) w →
      NumRule.AdmitsIf o (.ftz inp out tiny r) (.real x) w
  /-- `ftz` with an output flush admits the zeros at an `x` tiny in a mode `m` (R-ADMITS-FTZ). -/
  | ftzFlush {o : Bool} {inp : Bool} {tiny : Tininess} {r : NumRule f} {x : ℝ} {w : Model f}
      {m : Model.IEEERoundingMode} : m ∈ r.tinyModes → tiny.IsTiny f m x → w.isZero = true →
      NumRule.AdmitsIf o (.ftz inp true tiny r) (.real x) w
  /-- `ftz` admits what its rule admits at an infinite or NaN exact value. -/
  | ftzSpecial {o : Bool} {inp out : Bool} {tiny : Tininess} {r : NumRule f} {v : ExactVal}
      {w : Model f} : (∀ x : ℝ, v ≠ .real x) → NumRule.AdmitsIf o r v w →
      NumRule.AdmitsIf o (.ftz inp out tiny r) v w
  /-- `sat` admits its rule's finite words up to the largest finite magnitude. -/
  | satIn {o : Bool} {r : NumRule f} {x : ℝ} {w : Model f} :
      |x| ≤ (Model.maxFinite f false).toReal → NumRule.AdmitsIf o r (.real x) w →
      w.isFinite = true → NumRule.AdmitsIf o (.sat r) (.real x) w
  /-- `sat` admits the largest finite word of the sign of `x` beyond the largest finite
  magnitude. -/
  | satOut {o : Bool} {r : NumRule f} {x : ℝ} {neg : Bool} :
      (Model.maxFinite f false).toReal < |x| → (neg = true ↔ x < 0) →
      NumRule.AdmitsIf o (.sat r) (.real x) (Model.maxFinite f neg)
  /-- `sat` admits the largest finite word of the sign of an infinite exact value. -/
  | satInf {o : Bool} {r : NumRule f} {neg : Bool} :
      NumRule.AdmitsIf o (.sat r) (.inf neg) (Model.maxFinite f neg)
  /-- `sat` admits what its rule admits at a NaN exact value (R-ADMITS-SAT). -/
  | satNaN {o : Bool} {r : NumRule f} {w : Model f} :
      NumRule.AdmitsIf o r .nan w → NumRule.AdmitsIf o (.sat r) .nan w
  /-- `specials t r` admits the words that `t` lists at `v`. -/
  | specialsListed {o : Bool} {t : SpecialTable f} {r : NumRule f} {v : ExactVal}
      {w : Model f} : (v, w) ∈ t → NumRule.AdmitsIf o (.specials t r) v w
  /-- `specials t r` admits what `r` admits at an exact result that `t` does not list. -/
  | specialsOf {o : Bool} {t : SpecialTable f} {r : NumRule f} {v : ExactVal} {w : Model f} :
      (∀ w' : Model f, (v, w') ∉ t) → NumRule.AdmitsIf o r v w →
      NumRule.AdmitsIf o (.specials t r) v w
  /-- `fdpa p` admits every word (R-ADMITS-FDPA; at its operands, `NumRule.AdmitsAt`). -/
  | fdpa {o : Bool} {p : FDPA} {v : ExactVal} {w : Model f} : NumRule.AdmitsIf o (.fdpa p) v w
  /-- `unspecified` admits every word. -/
  | unspecified {o : Bool} {v : ExactVal} {w : Model f} : NumRule.AdmitsIf o .unspecified v w

/-- **The words a rule admits** (REDESIGN v5 7.1's `Admits`), without overflow results: at a real
a leaf rule admits only words that meet its clause (`NumRule.Admits.clause`). -/
abbrev NumRule.Admits : NumRule f → ExactVal → Model f → Prop := NumRule.AdmitsIf false

/-- **The words a rule admits with overflow results** (R-ADMITS-OVER): `NumRule.Admits` and,
for a rounding rule at a real that overflows in one of its modes, the overflow result of
IEEE 754-2019 §7.4 in that mode, at every depth of `piecewise`, `ftz`, `sat` and `specials`. -/
abbrev NumRule.AdmitsOver : NumRule f → ExactVal → Model f → Prop := NumRule.AdmitsIf true

/-- `r.Applies v`: the rule `r` admits some word at the exact result `v`, overflow results
included (`NumRule.AdmitsOver`, R-PROFILE-OVER), the domain obligation of `r` at `v`. -/
def NumRule.Applies (r : NumRule f) (v : ExactVal) : Prop :=
  ∃ w : Model f, r.AdmitsOver v w

/-- **Every admitted word of a leaf rule at a real meets its clause or is an admitted overflow
result**: for every flag `o`, format, leaf rule `r`, real exact value `x` and word `w` that `r`
admits there under `o`, `w` meets `r`'s clause at `x`, or overflow results are admitted
(`o = true`) and `w` is the overflow result of a mode of `r` in which `x` overflows. -/
theorem NumRule.AdmitsIf.meets {o : Bool} {r : NumRule f} {x : ℝ} {w : Model f}
    (h : r.AdmitsIf o (.real x) w) (hr : r.IsLeaf) :
    r.Meets x w ∨ (o = true ∧ r.Overflow x w) := by
  cases h
  case leaf hc => exact .inl hc
  case leafOver ho => exact .inr ⟨rfl, ho⟩
  all_goals exact (hr : False).elim

/-- **Every word a leaf rule admits at a real meets its clause** (no overflow results): for every
format, leaf rule `r`, real exact value `x` and word `w` that `r` admits there, `w` meets `r`'s
clause at `x`. -/
theorem NumRule.Admits.clause {r : NumRule f} {x : ℝ} {w : Model f}
    (h : r.Admits (.real x) w) (hr : r.IsLeaf) : r.Meets x w :=
  (NumRule.AdmitsIf.meets h hr).resolve_right fun h => Bool.false_ne_true h.1

/-- **Where a leaf rule's clause can be met, every admitted word meets it** (the statement of
2ac1ebe3): for every format, a leaf rule `r`, a real exact value `x` and a word `w` that `r`
admits there, if some word meets `r`'s clause at `x` then `w` does. The premise is not needed
(`NumRule.Admits.clause`): where no word meets the clause, none is admitted (R92-F6). -/
theorem NumRule.Admits.meets {r : NumRule f} {x : ℝ} {w : Model f}
    (h : r.Admits (.real x) w) (hr : r.IsLeaf) (hx : ∃ w' : Model f, r.Meets x w') :
    r.Meets x w :=
  hx.elim fun _ _ => h.clause hr

/-- **Every word a leaf rule admits at a real with overflow results meets its clause or
overflows**: for every format, leaf rule `r`, real exact value `x` and word `w` that `r` admits
there under `AdmitsOver`, `w` meets `r`'s clause at `x` or is the overflow result of a mode of
`r` in which `x` overflows (R-ADMITS-OVER). -/
theorem NumRule.AdmitsOver.meets {r : NumRule f} {x : ℝ} {w : Model f}
    (h : r.AdmitsOver (.real x) w) (hr : r.IsLeaf) : r.Meets x w ∨ r.Overflow x w :=
  (NumRule.AdmitsIf.meets h hr).imp_right And.right

/-- **Admission with overflow results includes admission**: for every flag `o`, format, rule `r`,
exact result `v` and word `w` that `r` admits at `v` under `o`, `r` admits `w` there under
`AdmitsOver`; at `o = false`, every word `NumRule.Admits` admits. -/
theorem NumRule.AdmitsIf.over {o : Bool} {r : NumRule f} {v : ExactVal} {w : Model f}
    (h : r.AdmitsIf o v w) : r.AdmitsOver v w := by
  induction h with
  | leaf hl hc => exact .leaf hl hc
  | leafOver ho => exact .leafOver ho
  | leafInf hl hi => exact .leafInf hl hi
  | leafInfNative hl hi => exact .leafInfNative hl hi
  | leafNaN hl hn => exact .leafNaN hl hn
  | piecewisePart hpre hs _ ih => exact .piecewisePart hpre hs ih
  | piecewiseNone hn => exact .piecewiseNone hn
  | piecewiseSpecial hn => exact .piecewiseSpecial hn
  | ftzKeep hm ht _ ih => exact .ftzKeep hm ht ih
  | ftzFlush hm ht hz => exact .ftzFlush hm ht hz
  | ftzSpecial hn _ ih => exact .ftzSpecial hn ih
  | satIn hx _ hw ih => exact .satIn hx ih hw
  | satOut hx hn => exact .satOut hx hn
  | satInf => exact .satInf
  | satNaN _ ih => exact .satNaN ih
  | specialsListed ht => exact .specialsListed ht
  | specialsOf ht _ ih => exact .specialsOf ht ih
  | fdpa => exact .fdpa
  | unspecified => exact .unspecified

/-- **Where no mode overflows, admission with overflow results is admission**: for every format,
leaf rule `r` and real `x` whose rounding in every mode of `r` is at most the largest finite
magnitude (vacuous for a rule without modes), every word that `r` admits at `x` under
`AdmitsOver`, `r` admits under `Admits`. -/
theorem NumRule.AdmitsOver.admits_of_le {r : NumRule f} {x : ℝ} {w : Model f}
    (h : r.AdmitsOver (.real x) w) (hr : r.IsLeaf)
    (hx : ∀ m ∈ r.modes.getD [], |Model.roundAt f x m| ≤ (Model.maxFinite f false).toReal) :
    r.Admits (.real x) w := by
  rcases NumRule.AdmitsIf.meets h hr with hm | ⟨-, m, hm, ho, -⟩
  · exact .leaf hr hm
  · exact absurd (hx m hm) (not_le.mpr ho)

/-- **Where no mode overflows, every word admitted with overflow results meets the clause**
(R13's `NumRule.Admits.meets_of_le` with `Admits` read as `AdmitsOver`): for every
format, leaf rule `r`, real `x` whose rounding in every mode of `r` is at most the largest finite
magnitude and word `w` that `r` admits at `x` under `AdmitsOver`, `w` meets `r`'s clause at
`x`. -/
theorem NumRule.AdmitsOver.meets_of_le {r : NumRule f} {x : ℝ} {w : Model f}
    (h : r.AdmitsOver (.real x) w) (hr : r.IsLeaf)
    (hx : ∀ m ∈ r.modes.getD [], |Model.roundAt f x m| ≤ (Model.maxFinite f false).toReal) :
    r.Meets x w :=
  (h.admits_of_le hr hx).clause hr

/-- **Where the clause can be met, a rule with at most one mode admits with overflow results
only words meeting it** (R13's `NumRule.Admits.meets_of_exists` with `Admits` read as
`AdmitsOver`): for every format, leaf rule `r` with at most one mode, real `x` at
which some word meets `r`'s clause and word `w` that `r` admits at `x` under `AdmitsOver`, `w`
meets the clause. The met clause is a finite word, so the one mode does not overflow at `x`
(`NumRule.AdmitsOver.meets_of_le`). -/
theorem NumRule.AdmitsOver.meets_of_exists {r : NumRule f} {x : ℝ} {w : Model f}
    (h : r.AdmitsOver (.real x) w) (hr : r.IsLeaf)
    (h1 : ∀ m ∈ r.modes.getD [], ∀ m' ∈ r.modes.getD [], m = m')
    (hx : ∃ w' : Model f, r.Meets x w') : r.Meets x w := by
  obtain ⟨w', hw'⟩ := hx
  refine h.meets_of_le hr fun m hm => ?_
  cases hms : r.modes with
  | none => simp [hms] at hm
  | some ms =>
    obtain ⟨hf, m', hm', hv⟩ := (NumRule.meets_iff_of_modes hms).1 hw'
    rw [hms, Option.getD_some] at h1 hm
    rw [h1 m hm m' hm', ← hv]
    exact Model.abs_toReal_le_posMaxFinite_of_isFinite w' hf

/-- **Where a rounding rule admits a word without overflow results**: for every format, rule `r`
with modes `ms` and real `x`, `r` admits some word at `x` under `NumRule.Admits` exactly when the
rounding of `x` in some mode of `ms` is at most the largest finite magnitude (then the rounding,
FloatLib's `Model.roundReal`, is admitted). So `cr m` admits no word where `x` overflows in `m`,
and `NumRule.Applies` (`AdmitsOver`) is the weaker obligation (`NumRule.applies_of_modes`). -/
theorem NumRule.exists_admits_iff_of_modes {r : NumRule f} {ms : List Model.IEEERoundingMode}
    (hr : r.modes = some ms) (x : ℝ) :
    (∃ w, r.Admits (.real x) w) ↔
      ∃ m ∈ ms, |Model.roundAt f x m| ≤ (Model.maxFinite f false).toReal := by
  have hl : r.IsLeaf := by cases r <;> simp_all [NumRule.modes, NumRule.IsLeaf]
  constructor
  · rintro ⟨w, h⟩
    obtain ⟨hf, m, hm, hv⟩ := (NumRule.meets_iff_of_modes hr).1 (h.clause hl)
    exact ⟨m, hm, by rw [← hv]; exact Model.abs_toReal_le_posMaxFinite_of_isFinite w hf⟩
  · rintro ⟨m, hm, ho⟩
    by_cases hx : x = 0
    · subst hx
      exact ⟨Model.posZero f, .leaf hl ((NumRule.meets_iff_of_modes hr).2
        ⟨Model.isFinite_posZero f, m, hm, by simp⟩)⟩
    · obtain ⟨hf, hv⟩ := (Model.roundReal_roundsTo (fmt := f) m hx).finite ho
      exact ⟨_, .leaf hl ((NumRule.meets_iff_of_modes hr).2 ⟨hf, m, hm, hv⟩)⟩

/-- **A rule with a mode applies at every real**: for every format, rule `r` whose modes are a
nonempty list `m :: ms` (so `cr m`, `faithful`, `stochastic` and `oneOf (m :: ms)`, by `rfl`) and
real `x`, `r` admits a word at `x` under `AdmitsOver`: the rounding of `x` in a mode in which it
is at most the largest finite magnitude (`NumRule.exists_admits_iff_of_modes`), the overflow
result of `m` where there is none. -/
theorem NumRule.applies_of_modes {r : NumRule f} {m : Model.IEEERoundingMode}
    {ms : List Model.IEEERoundingMode} (hr : r.modes = some (m :: ms)) (x : ℝ) :
    r.Applies (.real x) := by
  by_cases ho : ∃ m' ∈ m :: ms, |Model.roundAt f x m'| ≤ (Model.maxFinite f false).toReal
  · obtain ⟨w, h⟩ := (NumRule.exists_admits_iff_of_modes hr x).2 ho
    exact ⟨w, h.over⟩
  · exact ⟨_, .leafOver ⟨m, by simp [hr], lt_of_not_ge fun h => ho ⟨m, by simp, h⟩, rfl⟩⟩

/-- **Stochastic rounding refines faithful rounding** (REDESIGN v5 7.8; R-ADMITS-STOCH): a
stochastic rule with any number `r` of random bits at any layout admits exactly the words that
`faithful` admits, at every exact result, in every format. -/
theorem admits_stochastic_iff {r : ℕ} {b : BitLayout} {v : ExactVal} {w : Model f} :
    (NumRule.stochastic r b : NumRule f).Admits v w ↔ NumRule.faithful.Admits v w := by
  constructor <;> intro h <;> cases h <;>
    first
    | exact .leaf trivial ‹_›
    | exact .leafInf trivial ‹_›
    | exact .leafInfNative trivial ‹_›
    | exact .leafNaN trivial ‹_›

/-- **An admissible profile** (REDESIGN v5 7.1): at every float event `e`, the rule of its key
`key e` admits its result word `Φ e` at the exact result `exact e (args e)` of its operand words
`args e`, overflow results included (`NumRule.AdmitsOver`; R-PROFILE-FORMAT, R-PROFILE-OVER). -/
def Profile.Admissible {E W : Type*} (exact : E → List W → ExactVal) (Φ : E → Model f)
    (key : E → OpKey) (args : E → List W) (rule : OpKey → NumRule f) : Prop :=
  ∀ e, (rule (key e)).AdmitsOver (exact e (args e)) (Φ e)

/-- **An admissible profile, one format per event** (REDESIGN v5 7.1, with 7.2's rules indexed by
the format; audit GPU-05's rest): at every float event `e`, whose result is in the format `fmt e`,
the rule `rule e` of that format admits its result word `Φ e`, a word of `fmt e`, at the exact
result `exact e (args e)` of its operand words `args e`, overflow results included
(`NumRule.AdmitsOver`). `Profile.Admissible` is the case of one format, each event's rule its
key's (`Profile.admissible_iff_admissibleFmt`); GPUCore's `NumRules` gives each key a format, so a
machine execution's decoded profile is of this form (GPUCore/MachineAdmission.lean
`Exec.admittedBy_iff_admissibleFmt`). R-PROFILE-FORMAT's one profile per format is this profile
restricted to the events of one format. -/
def Profile.AdmissibleFmt {E W : Type*} (fmt : E → FloatFormat) (exact : E → List W → ExactVal)
    (Φ : (e : E) → Model (fmt e)) (args : E → List W) (rule : (e : E) → NumRule (fmt e)) : Prop :=
  ∀ e, (rule e).AdmitsOver (exact e (args e)) (Φ e)

/-- **One format is the case of a format per event** (for every type of events and operand words,
format, exact semantics, profile, keys, operands and rules): `Profile.Admissible exact Φ key args
rule` holds exactly when the profile is admissible with every event's format `f` and every event's
rule its key's (`Profile.AdmissibleFmt`). -/
theorem Profile.admissible_iff_admissibleFmt {E W : Type*} (exact : E → List W → ExactVal)
    (Φ : E → Model f) (key : E → OpKey) (args : E → List W) (rule : OpKey → NumRule f) :
    Profile.Admissible exact Φ key args rule ↔
      Profile.AdmissibleFmt (fun _ => f) exact Φ args (fun e => rule (key e)) :=
  Iff.rfl

/-- **A profile has an admissible result assignment exactly when every rule applies**: for every
type of events and operand words, format, exact semantics, keys, operands and rules, some
assignment `Φ` of result words is admissible exactly when the rule of every event's key applies
at the event's exact result (so, by `NumRule.applies_of_modes`, whenever every key's rule is a
rounding rule with a mode). -/
theorem Profile.exists_admissible_iff {E W : Type*} {exact : E → List W → ExactVal}
    {key : E → OpKey} {args : E → List W} {rule : OpKey → NumRule f} :
    (∃ Φ : E → Model f, Profile.Admissible exact Φ key args rule) ↔
      ∀ e, (rule (key e)).Applies (exact e (args e)) :=
  ⟨fun ⟨Φ, h⟩ e => ⟨Φ e, h e⟩, fun h => ⟨fun e => (h e).choose, fun e => (h e).choose_spec⟩⟩

/-- The rule of an aligning adder's rounding into the format `fc` (`fuseRound`,
GPUCore/Num/FDPA.lean): toward-zero rounding (`cr .towardZero`) below `2 ^ (emax + 1)`,
`emax = fc.maxNormalExponent`, and from there on the IEEE 754-2019 §7.4 overflow result of
rounding away from zero (`cr .away`), the infinity of the sign of the exact value. Between the
largest finite magnitude `M` and `2 ^ (emax + 1)` toward-zero rounding is `±M` itself
(`fuseRound_toReal_of_isFinite`), so no `sat` is needed; `specials` lists finitely many exact
results and cannot state the overflow range. -/
def fuseRule (fc : FloatFormat) : NumRule fc :=
  .piecewise [({x | |x| < 2 ^ (fc.maxNormalExponent + 1)}, .cr .towardZero),
    (Set.univ, .cr .away)]

/-- **`fuseRound` obeys `fuseRule`**: for every IEEE format `fc` and every rational `s`,
`fuseRule fc` admits the word `fuseRound fc s` at the exact result `s` with overflow results
(`NumRule.AdmitsOver`): below `2 ^ (emax + 1)` as a finite word with the toward-zero rounding's
value, from there on as the infinity that rounding away from zero overflows to. -/
theorem fuseRound_admits {fc : FloatFormat} (hfc : fc.isIEEE = true) (s : ℚ) :
    (fuseRule fc).AdmitsOver (.real s) (fuseRound fc s) := by
  by_cases h2 : |(s : ℝ)| < 2 ^ (fc.maxNormalExponent + 1)
  · have hf := isFinite_fuseRound fc h2
    exact NumRule.AdmitsIf.piecewisePart (pre := []) (post := [(Set.univ, .cr .away)])
      (by simp) h2 (.leaf trivial ⟨hf, fuseRound_toReal_of_isFinite hfc hf⟩)
  · have hs := le_of_not_gt h2
    rw [fuseRound_eq_nativeOverflow hfc hs]
    refine NumRule.AdmitsIf.piecewisePart
      (pre := [({x | |x| < 2 ^ (fc.maxNormalExponent + 1)}, .cr .towardZero)]) (post := [])
      (by simpa using h2) (Set.mem_univ _) (.leafOver ⟨.away, by simp [NumRule.modes], ?_, ?_⟩)
    · have hM : (Model.posMaxFinite fc).toReal < |(s : ℝ)| := by
        have := toReal_posMaxFinite_lt_overflowLimit fc
        rw [toReal_overflowLimit_of_isIEEE hfc] at this
        exact this.trans_le hs
      have ht : 0 < |(s : ℝ)| := (Model.toReal_posMaxFinite_pos fc).trans hM
      have := (Model.AlgebraicRounding.posMaxFinite_lt_abs_roundAt_iff (fmt := fc)
        .away (decide ((s : ℝ) < 0)) ht).mpr hM
      have he : (if decide ((s : ℝ) < 0) then -|(s : ℝ)| else |(s : ℝ)|) = (s : ℝ) := by
        rcases lt_or_ge (s : ℝ) 0 with h | h
        · simp [h, abs_of_neg h]
        · simp [not_lt.mpr h, abs_of_nonneg h]
      rw [he] at this
      exact this
    · simp [Model.directedOverflow, Model.IEEERoundingMode.overflowRoundsMagnitudeUp,
        Model.IEEERoundingMode.roundsAwayFromZero]

/-- **DET-SITE** (REDESIGN v5 7.1, a measured clause per key): at the key `k`, two events with the
same operand words have the same result word, so a site returns a function of its operand bits
(`detSite_iff_exists`). Only bitwise, recomputation and determinism theorems may use it
(R-DETSITE-USE). -/
def DetSite {E W : Type*} (key : E → OpKey) (Φ : E → Model f) (args : E → List W)
    (k : OpKey) : Prop :=
  ∀ e e', key e = k → key e' = k → args e = args e' → Φ e = Φ e'

/-- **DET-SITE is a function of the operands**: for every type of events and of operand words
and every format, DET-SITE at `k` holds exactly when some function `g` of the operand words gives
the result word of every event of key `k`. -/
theorem detSite_iff_exists {E W : Type*} {key : E → OpKey} {Φ : E → Model f}
    {args : E → List W} {k : OpKey} :
    DetSite key Φ args k ↔ ∃ g : List W → Model f, ∀ e, key e = k → Φ e = g (args e) := by
  classical
  constructor
  · intro h
    refine ⟨fun as => if hx : ∃ e, key e = k ∧ args e = as then Φ hx.choose
      else Model.posZero f, fun e he => ?_⟩
    have hx : ∃ e', key e' = k ∧ args e' = args e := ⟨e, he, rfl⟩
    dsimp only
    split
    · rename_i hx'
      exact h e _ he hx'.choose_spec.1 hx'.choose_spec.2.symm
    · exact absurd hx ‹_›
  · rintro ⟨g, hg⟩ e e' he he' ha
    rw [hg e he, hg e' he', ha]

end GPUCore.Num
