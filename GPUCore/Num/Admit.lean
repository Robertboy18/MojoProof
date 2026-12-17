module

public import GPUCore.Num.Profile
public import GPUCore.Num.Rows

/-!
# The words an FDPA rule admits at its operands

BUGS.md B112 (c), LANES.md B4 and B5.
`NumRule.AdmitsIf` (GPUCore/Num/Profile.lean) sees an operation's exact result, not its operands,
so it admits every word at an FDPA rule (R-ADMITS-FDPA). This module reads an FDPA rule at its
operands, for every format, input format and FDPA:

* `NumRule.AdmitsAt r c Bs w`: the rule `r` admits the word `w` as the result of the chain from
  the accumulator word `c` over the blocks `Bs` of operand word pairs, accumulated in the order of
  `Bs` (R-ADMITS-FDPA-WORD). It dispatches on the rule (audit GPU-14: it had one constructor, for
  `fdpa`, so a profile with a correctly rounded event was never `AdmissibleAt`). `fdpa p` admits
  there, into `p.out`, exactly `p.chainWord c Bs` (GPUCore/Num/Rows.lean), and into another
  format nothing; `cr m` admits exactly the correctly rounded word of the chain's exact value
  `chainExact c Bs` (the accumulator's value plus every exact product), FloatLib's
  `Model.roundReal f m` (R-ADMITS-CR-WORD); a leaf rule that reads only an exact value
  (`NumRule.ReadsExact`: `exact`, `faithful`, `oneOf`, `ulpOfCR`, `ulpOfExact`, `rel`, `absErr`,
  `stochastic`, `truncTo` and `unspecified`) admits what `NumRule.AdmitsOver` admits at the
  chain's exact value; the wrappers `piecewise`, `sat`, `specials` and `ftz` without an input
  flush decide at the chain's exact value as `NumRule.AdmitsIf` does and pass the operands to the
  rule they wrap (R-ADMITS-CHAIN; audit 112 H2: they admitted what `AdmitsOver` admits, so
  `specials [] (fdpa p)` admitted every word); `minmax` and `ftz` with an input flush admit
  nothing (R-ADMITS-CHAIN states why).
* `Profile.AdmissibleAt Φ key acc blocks rule`: at every event `e`, the rule of its key admits
  its result word `Φ e` from its accumulator word `acc e` over its blocks `blocks e`.

## Readings

* R-ADMITS-FDPA-WORD: an FDPA rule's result at its operands is `FDPA.chainWord`: each block one
  invocation, `FDPA.stepVal` with each of its roundings into `out` the word of FloatLib's
  `Model.roundReal` (IEEE 754-2019 clauses 4.3 and 7.4, overflow results included), each
  invocation accumulating onto the word before it, in the order of the blocks. The operand and
  accumulator words are read by their values (`Model.toReal`), as `FDPA.stepVal` reads them, so at
  an infinite or NaN operand or accumulator the admitted word is the model's and not an IEEE
  special-value result. The other rules are read by R-ADMITS-CR-WORD and R-ADMITS-CHAIN (audit
  GPU-14: until round 111 a rule other than `fdpa` admitted no word under `AdmitsAt`). That a
  device returns this word is an empirical obligation of the device row, which nothing here
  proves (docs/TRUST.md T62).
* R-ADMITS-CR-WORD: a correctly rounded operation at the operands of a chain (a fused
  multiply-add is one block of one pair; a fused dot product one block) rounds their exact value
  once, the accumulator's value plus every exact product (`chainExact`), into the result format in
  its mode, to FloatLib's word `Model.roundReal f m` (IEEE 754-2019 clauses 4.3 and 7.4, overflow
  results included), at the sign `+0` for an exact zero, `roundReal`'s default. The operands are
  read by their values, as R-ADMITS-FDPA-WORD reads them. An operation whose exact value is not a
  sum of products (a division, a square root) is not at the operands of a chain; its admission is
  `NumRule.AdmitsIf` at its exact value, through `Profile.Admissible`.
* R-ADMITS-CHAIN: a leaf rule other than `fdpa` and `cr` admits at the operands of a chain what
  `NumRule.AdmitsOver` admits at the chain's exact value, when it reads only that value
  (`NumRule.ReadsExact`): `exact`, `faithful`, `oneOf`, `ulpOfCR`, `ulpOfExact`, `rel`,
  `absErr`, `stochastic`, `truncTo` and `unspecified`. The wrappers `piecewise`, `sat`,
  `specials` and `ftz` without an input flush decide at the chain's exact value `x` as
  `NumRule.AdmitsIf` decides at `.real x` (the part of `piecewise` holding `x`, or every word
  in none; `sat`'s range; the words `specials` lists at `.real x`; `ftz`'s tininess of `x` in a
  mode and its output flush), and where they keep the wrapped rule's result, the wrapped rule
  admits at the same operands, at every depth, so a `cr` or `fdpa` rule under them admits its
  own word (round 111 read them by `AdmitsOver` at `x`, under which `fdpa p`
  admits every word, so `specials [] (fdpa p)` admitted every word and `sat (fdpa p)` every
  finite one). Two rules admit nothing at a chain's operands, since their result is not a
  function of the chain's exact value: `minmax`, whose result is `minmaxOf` of two operand
  words, its NaN and zero policy included (R-ADMITS-MINMAX), and `ftz` with an input flush, whose
  exact value is that of the flushed operands (R-ADMITS-FTZ), not `chainExact` of the words
  given.

## Main statements

* `NumRule.admitsAt_fdpa_iff`: for every FDPA `p`, input format, accumulator word `c`, blocks `Bs`
  and word `w` of `p.out`, `fdpa p` admits `w` from `c` over `Bs` exactly when
  `w = p.chainWord c Bs`; `NumRule.AdmitsAt.rec_fdpa`: what it admits into any format is that
  word, at `p.out`. `Profile.admissibleAt_fdpa_iff`: a profile whose keys' rule is `fdpa p` is
  `AdmissibleAt` exactly when each event's word is its chain's word.
* `NumRule.admitsAt_cr_iff`: for every format, mode `m`, input format, accumulator word `c`,
  blocks `Bs` and word `w`, `cr m` admits `w` from `c` over `Bs` exactly when
  `w = Model.roundReal f m (chainExact c Bs)`; `NumRule.admitsAt_of_readsExact_iff`: a leaf rule
  that reads only an exact value admits there what `AdmitsOver` admits at `chainExact c Bs`;
  `NumRule.not_admitsAt_minmax` and `NumRule.not_admitsAt_ftz_inp`: `minmax` and `ftz` with an
  input flush admit nothing.
* The wrappers: `NumRule.admitsAt_specials_iff`, `NumRule.admitsAt_sat_iff`,
  `NumRule.admitsAt_piecewise_iff` and `NumRule.admitsAt_ftz_iff` state what each admits from
  what the rule it wraps admits at the same operands; `NumRule.admitsAt_specials_nil_iff`: an
  empty `specials` table admits exactly what its rule admits, and
  `NumRule.admitsAt_specials_nil_fdpa_iff`, `NumRule.not_admitsAt_specials_nil_fdpa` and
  `NumRule.admitsAt_sat_fdpa_iff` read them at `fdpa p`. `NumRule.admitsAt_ftz_iff_of_noFlush`
  and its case `NumRule.admitsAt_ftz_false_false_iff`: `ftz` without an input
  flush admits exactly what its rule admits wherever it flushes no output, through
  `NumRule.exists_atMode_of_admitsIf` (a word a rule admits at a real, its rounding in one of its
  tininess modes admits there).
* The refinement: `NumRule.AdmitsAt.admitsOver`, every word `AdmitsAt` admits, `AdmitsOver`
  admits at the chain's exact value, for every rule; its corollary `NumRule.AdmitsAt.admitsIf`,
  every word `fdpa p` admits, `AdmitsIf o` admits at every exact value.
  `Profile.AdmissibleAt.admissible_of_exact`: an `AdmissibleAt` profile is `Profile.Admissible`
  at every exact semantics and operands that give each event whose rule is no `fdpa` rule the
  exact value of its chain; its corollary `Profile.AdmissibleAt.admissible`, at every exact
  semantics and operands when every event's rule is an `fdpa` rule.
* The link: `NumRule.AdmitsAt.dot_error_word` (every `FDPA.Simple` FDPA) and
  `mmaEnvelope.dot_error_admitsAt` (every member of `mmaEnvelope K` with no interleave and the
  addend in its block, at value or operand exponents, the measured fp16, bf16 and tf19 rows among
  them): a word admitted from a finite accumulator word over blocks of at most `L` pairs at which
  no rounding passes the largest finite value of `out` is finite and obeys
  `FDPA.dot_error_word`'s and `mmaEnvelope.dot_error_word`'s bounds.
-/

@[expose] public section

namespace GPUCore.Num

open FloatLib.Floats.Formats.BinaryInterchange

/-- **The exact value of a chain** (R-ADMITS-CR-WORD): for every format `f` and input format
`fi`, the value of the accumulator word `c` plus every exact product (`FDPA.exactProds`) of every
block of `Bs`, the value a correctly rounded operation at these operands rounds once. -/
noncomputable def chainExact {f fi : FloatFormat} (c : Model f)
    (Bs : List (List (Model fi × Model fi))) : ℝ :=
  c.toReal + (Bs.map fun B => (FDPA.exactProds B).sum).sum

/-- **The rules whose outer constructor reads only an exact value**: every rule but `fdpa` and
`cr`, whose words at a chain's operands `NumRule.AdmitsAt` states by its own constructors,
`minmax`, whose result is `minmaxOf` of two operand words, and `ftz` with an input flush
(`inp = true`), whose exact value is that of the flushed operands. It reads the outer constructor
only, so the wrappers `piecewise`, `sat`, `specials` and `ftz` without an input flush satisfy it
whatever they wrap; `NumRule.not_admitsAt` reads it (it was `AdmitsAt.ofExact`'s
premise, so `specials [] (fdpa p)` read a chain by `AdmitsOver` and admitted every word; the
premise is now `NumRule.ReadsExact`). -/
def NumRule.ReadsChain {f : FloatFormat} : NumRule f → Prop
  | .fdpa _ | .cr _ | .minmax _ _ | .ftz true _ _ _ => False
  | _ => True

/-- **The leaf rules that read only an exact value** (R-ADMITS-CHAIN): `exact`,
`faithful`, `oneOf`, `ulpOfCR`, `ulpOfExact`, `rel`, `absErr`, `stochastic`, `truncTo` and
`unspecified`, whose words at a chain's operands are what `NumRule.AdmitsOver` admits at the
chain's exact value. No wrapper (`piecewise`, `sat`, `specials`, `ftz`) is one, since what it
admits depends on what the rule it wraps admits at the same operands, and neither is `fdpa`,
`cr` or `minmax`. -/
def NumRule.ReadsExact {f : FloatFormat} : NumRule f → Prop
  | .exact | .faithful | .oneOf _ | .ulpOfCR _ | .ulpOfExact _ | .rel _ _ | .absErr _ _
  | .stochastic _ _ | .truncTo _ _ | .unspecified => True
  | _ => False

/-- **A leaf rule that reads only an exact value reads a chain by its outer constructor**: for
every format and rule `r` with `r.ReadsExact`, `r.ReadsChain`. -/
theorem NumRule.ReadsExact.readsChain {f : FloatFormat} {r : NumRule f} (h : r.ReadsExact) :
    r.ReadsChain := by
  cases r <;> first | exact trivial | exact h.elim

/-- **The words a rule admits at its operands** (readings R-ADMITS-FDPA-WORD, R-ADMITS-CR-WORD
and R-ADMITS-CHAIN): `NumRule.AdmitsAt r c Bs w` says that the rule `r` admits the word `w` as
the result of the chain from the accumulator word `c` over the blocks `Bs` of operand word pairs,
accumulated in the order of `Bs`. It dispatches on the rule: `fdpa p` admits, into `p.out`, the
word `p.chainWord c Bs` (`FDPA.stepVal` per block, each rounding into `out` FloatLib's IEEE
754-2019 `Model.roundReal`, the operand and accumulator words read by their values), and into
another format nothing; `cr m` admits the word `Model.roundReal f m (chainExact c Bs)`; a leaf
rule that reads only an exact value (`NumRule.ReadsExact`) admits what `NumRule.AdmitsOver`
admits at `chainExact c Bs`; the wrappers `piecewise`, `sat`, `specials` and `ftz` without an
input flush decide at `chainExact c Bs` as `NumRule.AdmitsIf` decides at its real, and where they
keep the wrapped rule's result, admit what the wrapped rule admits at the same operands; `minmax` and `ftz` with an input flush admit nothing. That a device returns
these words is the device row's empirical obligation (docs/TRUST.md T62). -/
inductive NumRule.AdmitsAt {fi : FloatFormat} :
    {f : FloatFormat} → NumRule f → Model f → List (List (Model fi × Model fi)) → Model f → Prop
  /-- `fdpa p` admits its chain's word into `p.out`. -/
  | fdpa (p : FDPA) (c : Model p.out) (Bs : List (List (Model fi × Model fi))) :
      NumRule.AdmitsAt (.fdpa p) c Bs (p.chainWord c Bs)
  /-- `cr m` admits the correctly rounded word of the chain's exact value in the mode `m`,
  FloatLib's `Model.roundReal f m` (R-ADMITS-CR-WORD). -/
  | cr {f : FloatFormat} (m : Model.IEEERoundingMode) (c : Model f)
      (Bs : List (List (Model fi × Model fi))) :
      NumRule.AdmitsAt (.cr m) c Bs (Model.roundReal f m (chainExact c Bs))
  /-- A leaf rule that reads only an exact value admits what `NumRule.AdmitsOver` admits at the
  chain's exact value (R-ADMITS-CHAIN). -/
  | ofExact {f : FloatFormat} {r : NumRule f} {c w : Model f}
      {Bs : List (List (Model fi × Model fi))} :
      r.ReadsExact → r.AdmitsOver (.real (chainExact c Bs)) w → NumRule.AdmitsAt r c Bs w
  /-- `piecewise` admits what the rule of the first part holding the chain's exact value admits
  at the same operands (`NumRule.AdmitsIf.piecewisePart`). -/
  | piecewisePart {f : FloatFormat} {pre post : List (Set ℝ × NumRule f)} {s : Set ℝ}
      {r : NumRule f} {c w : Model f} {Bs : List (List (Model fi × Model fi))} :
      (∀ p ∈ pre, chainExact c Bs ∉ p.1) → chainExact c Bs ∈ s → r.AdmitsAt c Bs w →
      NumRule.AdmitsAt (.piecewise (pre ++ (s, r) :: post)) c Bs w
  /-- `piecewise` admits every word when no part holds the chain's exact value (R-ADMITS-PIECE,
  `NumRule.AdmitsIf.piecewiseNone`). -/
  | piecewiseNone {f : FloatFormat} {parts : List (Set ℝ × NumRule f)} {c w : Model f}
      {Bs : List (List (Model fi × Model fi))} :
      (∀ p ∈ parts, chainExact c Bs ∉ p.1) → NumRule.AdmitsAt (.piecewise parts) c Bs w
  /-- `ftz` without an input flush keeps a word that its rule admits at the same operands, in a
  mode `m` of the rule in which the output is not flushed at the chain's exact value and whose
  rounding (`r.atMode m`) admits the word there (R-ADMITS-FTZ, `NumRule.AdmitsIf.ftzKeep`). The
  word is the wrapped rule's, not `r.atMode m`'s (round 114 admitted
  `(r.atMode m).AdmitsAt`, so at binary32 `ftz false false tiny (oneOf [.nearest])` rejected the
  `-0` that `oneOf [.nearest]` admits from `+0` over no block, scratch/s115/b/verify/R114-H4.lean);
  so `ftz false false tiny r` admits exactly what `r` admits
  (`NumRule.admitsAt_ftz_false_false_iff`). -/
  | ftzKeep {f : FloatFormat} {out : Bool} {tiny : Tininess} {r : NumRule f} {c w : Model f}
      {Bs : List (List (Model fi × Model fi))} {m : Model.IEEERoundingMode} :
      m ∈ r.tinyModes → ¬ (out = true ∧ tiny.IsTiny f m (chainExact c Bs)) →
      (r.atMode m).AdmitsOver (.real (chainExact c Bs)) w → r.AdmitsAt c Bs w →
      NumRule.AdmitsAt (.ftz false out tiny r) c Bs w
  /-- `ftz` without an input flush and with an output flush admits the zeros at a chain's exact
  value tiny in a mode `m` (R-ADMITS-FTZ, `NumRule.AdmitsIf.ftzFlush`). -/
  | ftzFlush {f : FloatFormat} {tiny : Tininess} {r : NumRule f} {c w : Model f}
      {Bs : List (List (Model fi × Model fi))} {m : Model.IEEERoundingMode} :
      m ∈ r.tinyModes → tiny.IsTiny f m (chainExact c Bs) → w.isZero = true →
      NumRule.AdmitsAt (.ftz false true tiny r) c Bs w
  /-- `sat` admits its rule's finite words at the same operands when the chain's exact value is
  at most the largest finite magnitude (`NumRule.AdmitsIf.satIn`). -/
  | satIn {f : FloatFormat} {r : NumRule f} {c w : Model f}
      {Bs : List (List (Model fi × Model fi))} :
      |chainExact c Bs| ≤ (Model.maxFinite f false).toReal → r.AdmitsAt c Bs w →
      w.isFinite = true → NumRule.AdmitsAt (.sat r) c Bs w
  /-- `sat` admits the largest finite word of the sign of the chain's exact value beyond the
  largest finite magnitude (`NumRule.AdmitsIf.satOut`). -/
  | satOut {f : FloatFormat} {r : NumRule f} {c : Model f}
      {Bs : List (List (Model fi × Model fi))} {neg : Bool} :
      (Model.maxFinite f false).toReal < |chainExact c Bs| → (neg = true ↔ chainExact c Bs < 0) →
      NumRule.AdmitsAt (.sat r) c Bs (Model.maxFinite f neg)
  /-- `specials t r` admits the words that `t` lists at the chain's exact value
  (`NumRule.AdmitsIf.specialsListed`). -/
  | specialsListed {f : FloatFormat} {t : SpecialTable f} {r : NumRule f} {c w : Model f}
      {Bs : List (List (Model fi × Model fi))} :
      (.real (chainExact c Bs), w) ∈ t → NumRule.AdmitsAt (.specials t r) c Bs w
  /-- `specials t r` admits what `r` admits at the same operands when `t` does not list the
  chain's exact value (`NumRule.AdmitsIf.specialsOf`). -/
  | specialsOf {f : FloatFormat} {t : SpecialTable f} {r : NumRule f} {c w : Model f}
      {Bs : List (List (Model fi × Model fi))} :
      (∀ w' : Model f, (.real (chainExact c Bs), w') ∉ t) → r.AdmitsAt c Bs w →
      NumRule.AdmitsAt (.specials t r) c Bs w

/-- **What `fdpa p` admits, into any format**: for every format `f`, FDPA `p`, input format,
accumulator word `c`, blocks `Bs` and word `w` that `fdpa p` admits into `f` from `c` over `Bs`,
and every property `P` of a format, an accumulator word and a result word that holds at `p.out` of
every accumulator word and its chain's word over `Bs`, `P` holds of `f`, `c` and `w`. -/
theorem NumRule.AdmitsAt.rec_fdpa {fi f : FloatFormat} {p : FDPA} {c w : Model f}
    {Bs : List (List (Model fi × Model fi))} (h : (NumRule.fdpa p : NumRule f).AdmitsAt c Bs w)
    {P : (g : FloatFormat) → Model g → Model g → Prop}
    (hP : ∀ c' : Model p.out, P p.out c' (p.chainWord c' Bs)) : P f c w := by
  cases h with
  | fdpa _ c' _ => exact hP c'
  | ofExact hr _ => exact False.elim hr

/-- **`fdpa p` admits exactly its chain's word**: for every FDPA `p`, input format, accumulator
word `c`, blocks `Bs` and word `w` of `p.out`, `fdpa p` admits `w` from `c` over `Bs` exactly
when `w = p.chainWord c Bs`. -/
theorem NumRule.admitsAt_fdpa_iff {fi : FloatFormat} {p : FDPA} {c w : Model p.out}
    {Bs : List (List (Model fi × Model fi))} :
    (NumRule.fdpa p : NumRule p.out).AdmitsAt c Bs w ↔ w = p.chainWord c Bs := by
  refine ⟨fun h => ?_, fun h => by subst h; exact .fdpa p c Bs⟩
  exact h.rec_fdpa (P := fun g c' w' => ∀ hg : g = p.out,
    cast (congrArg Model hg) w' = p.chainWord (cast (congrArg Model hg) c') Bs)
    (fun _ _ => rfl) rfl

/-- **`cr m` admits exactly the correctly rounded word** (R-ADMITS-CR-WORD): for every format
`f`, mode `m`, input format, accumulator word `c`, blocks `Bs` and word `w`, `cr m` admits `w`
from `c` over `Bs` exactly when `w` is FloatLib's `Model.roundReal f m` of the chain's exact
value `chainExact c Bs`. -/
theorem NumRule.admitsAt_cr_iff {fi f : FloatFormat} {m : Model.IEEERoundingMode} {c w : Model f}
    {Bs : List (List (Model fi × Model fi))} :
    (NumRule.cr m : NumRule f).AdmitsAt c Bs w ↔ w = Model.roundReal f m (chainExact c Bs) := by
  refine ⟨fun h => ?_, fun h => by subst h; exact .cr m c Bs⟩
  cases h with
  | cr => rfl
  | ofExact hr _ => exact False.elim hr

/-- **A leaf rule that reads only an exact value admits what `AdmitsOver` admits there**
(R-ADMITS-CHAIN): for every format, rule `r` with `r.ReadsExact`, input format, accumulator word
`c`, blocks `Bs` and word `w`, `r` admits `w` from `c` over `Bs` exactly when `r.AdmitsOver`
admits `w` at the chain's exact value `chainExact c Bs`. Round 114's breaking change: it is not
`NumRule.admitsAt_of_readsChain_iff` (bd1594a7, which had `r.ReadsChain`, true of the wrappers
too) restated. That statement is false of `AdmitsAt` since round 114 (9304eed9), at
`specials [] (fdpa p)` (scratch/s115/b/verify/R114-M2.lean), and this one assumes
the stronger `NumRule.ReadsExact`, of leaf rules only. -/
theorem NumRule.admitsAt_of_readsExact_iff {fi f : FloatFormat} {r : NumRule f} {c w : Model f}
    {Bs : List (List (Model fi × Model fi))} (hr : r.ReadsExact) :
    r.AdmitsAt c Bs w ↔ r.AdmitsOver (.real (chainExact c Bs)) w := by
  refine ⟨fun h => ?_, fun h => .ofExact hr h⟩
  cases h with
  | ofExact _ h => exact h
  | _ => exact False.elim hr

/-- **What `specials t r` admits at a chain's operands** (R-ADMITS-CHAIN): for
every format, table `t`, rule `r`, input format, accumulator word `c`, blocks `Bs` and word `w`,
`specials t r` admits `w` from `c` over `Bs` exactly when `t` lists `w` at the chain's exact
value, or `t` lists nothing there and `r` admits `w` from `c` over `Bs`. -/
theorem NumRule.admitsAt_specials_iff {fi f : FloatFormat} {t : SpecialTable f} {r : NumRule f}
    {c w : Model f} {Bs : List (List (Model fi × Model fi))} :
    (NumRule.specials t r).AdmitsAt c Bs w ↔ (.real (chainExact c Bs), w) ∈ t ∨
      ((∀ w' : Model f, (.real (chainExact c Bs), w') ∉ t) ∧ r.AdmitsAt c Bs w) := by
  refine ⟨fun h => ?_, fun h => h.elim .specialsListed fun h => .specialsOf h.1 h.2⟩
  cases h with
  | specialsListed h => exact .inl h
  | specialsOf hn h => exact .inr ⟨hn, h⟩
  | ofExact hr _ => exact False.elim hr

/-- **An empty `specials` table admits what its rule admits**: for every format,
rule `r`, input format, accumulator word `c`, blocks `Bs` and word `w`, `specials [] r` admits
`w` from `c` over `Bs` exactly when `r` does. -/
theorem NumRule.admitsAt_specials_nil_iff {fi f : FloatFormat} {r : NumRule f} {c w : Model f}
    {Bs : List (List (Model fi × Model fi))} :
    (NumRule.specials [] r).AdmitsAt c Bs w ↔ r.AdmitsAt c Bs w := by
  simp [NumRule.admitsAt_specials_iff]

/-- **An empty `specials` table over `fdpa p` admits exactly the chain's word**:
for every FDPA `p`, input format, accumulator word `c`, blocks `Bs` and word `w` of `p.out`,
`specials [] (fdpa p)` admits `w` from `c` over `Bs` exactly when `w = p.chainWord c Bs`, as
`fdpa p` does (`NumRule.admitsAt_fdpa_iff`). -/
theorem NumRule.admitsAt_specials_nil_fdpa_iff {fi : FloatFormat} {p : FDPA} {c w : Model p.out}
    {Bs : List (List (Model fi × Model fi))} :
    (NumRule.specials [] (.fdpa p) : NumRule p.out).AdmitsAt c Bs w ↔ w = p.chainWord c Bs :=
  NumRule.admitsAt_specials_nil_iff.trans NumRule.admitsAt_fdpa_iff

/-- **The negation of audit 112 H2's witness**: for every FDPA `p`, input format, accumulator
word `c`, blocks `Bs` and word `w` of `p.out` other than `p.chainWord c Bs`, it is not the case
that `specials [] (fdpa p)` admits `w` from `c` over `Bs` while `fdpa p` does not. -/
theorem NumRule.not_admitsAt_specials_nil_fdpa {fi : FloatFormat} {p : FDPA} {c w : Model p.out}
    {Bs : List (List (Model fi × Model fi))} (_hw : w ≠ p.chainWord c Bs) :
    ¬ ((NumRule.specials [] (.fdpa p) : NumRule p.out).AdmitsAt c Bs w ∧
      ¬ (NumRule.fdpa p : NumRule p.out).AdmitsAt c Bs w) :=
  fun h => h.2 (NumRule.admitsAt_specials_nil_iff.1 h.1)

/-- **What `sat r` admits at a chain's operands** (R-ADMITS-CHAIN): for every
format, rule `r`, input format, accumulator word `c`, blocks `Bs` and word `w`, `sat r` admits
`w` from `c` over `Bs` exactly when the chain's exact value is at most the largest finite
magnitude and `w` is a finite word that `r` admits from `c` over `Bs`, or it is beyond it and `w`
is the largest finite word of its sign. -/
theorem NumRule.admitsAt_sat_iff {fi f : FloatFormat} {r : NumRule f} {c w : Model f}
    {Bs : List (List (Model fi × Model fi))} :
    (NumRule.sat r).AdmitsAt c Bs w ↔
      (|chainExact c Bs| ≤ (Model.maxFinite f false).toReal ∧ r.AdmitsAt c Bs w ∧
        w.isFinite = true) ∨
      ((Model.maxFinite f false).toReal < |chainExact c Bs| ∧
        ∃ neg : Bool, (neg = true ↔ chainExact c Bs < 0) ∧ w = Model.maxFinite f neg) := by
  refine ⟨fun h => ?_, fun h => ?_⟩
  · cases h with
    | satIn hx h hw => exact .inl ⟨hx, h, hw⟩
    | satOut hx hn => exact .inr ⟨hx, _, hn, rfl⟩
    | ofExact hr _ => exact False.elim hr
  · rcases h with ⟨hx, h, hw⟩ | ⟨hx, neg, hn, rfl⟩
    · exact .satIn hx h hw
    · exact .satOut hx hn

/-- **`sat (fdpa p)` admits the chain's word in range**: for every FDPA `p`,
input format, accumulator word `c`, blocks `Bs` and word `w` of `p.out`, when the chain's exact
value is at most the largest finite magnitude, `sat (fdpa p)` admits `w` from `c` over `Bs`
exactly when `w` is the chain's word and finite. -/
theorem NumRule.admitsAt_sat_fdpa_iff {fi : FloatFormat} {p : FDPA} {c w : Model p.out}
    {Bs : List (List (Model fi × Model fi))}
    (hx : |chainExact c Bs| ≤ (Model.maxFinite p.out false).toReal) :
    (NumRule.sat (.fdpa p) : NumRule p.out).AdmitsAt c Bs w ↔
      w = p.chainWord c Bs ∧ w.isFinite = true := by
  rw [NumRule.admitsAt_sat_iff, NumRule.admitsAt_fdpa_iff]
  exact ⟨fun h => h.elim (fun h => ⟨h.2.1, h.2.2⟩) fun h => absurd hx (not_le.mpr h.1),
    fun h => .inl ⟨hx, h⟩⟩

/-- **What `piecewise parts` admits at a chain's operands** (R-ADMITS-CHAIN, R-ADMITS-PIECE): for every format, parts, input format, accumulator word `c`, blocks `Bs` and word
`w`, `piecewise parts` admits `w` from `c` over `Bs` exactly when the rule of a part holding the
chain's exact value, after parts that do not, admits `w` from `c` over `Bs`, or no part holds
it. -/
theorem NumRule.admitsAt_piecewise_iff {fi f : FloatFormat} {parts : List (Set ℝ × NumRule f)}
    {c w : Model f} {Bs : List (List (Model fi × Model fi))} :
    (NumRule.piecewise parts).AdmitsAt c Bs w ↔
      (∃ pre s r post, parts = pre ++ (s, r) :: post ∧ (∀ p ∈ pre, chainExact c Bs ∉ p.1) ∧
        chainExact c Bs ∈ s ∧ r.AdmitsAt c Bs w) ∨
      (∀ p ∈ parts, chainExact c Bs ∉ p.1) := by
  refine ⟨fun h => ?_, fun h => ?_⟩
  · cases h with
    | piecewisePart hp hs h => exact .inl ⟨_, _, _, _, rfl, hp, hs, h⟩
    | piecewiseNone hn => exact .inr hn
    | ofExact hr _ => exact False.elim hr
  · rcases h with ⟨pre, s, r, post, rfl, hp, hs, h⟩ | hn
    · exact .piecewisePart hp hs h
    · exact .piecewiseNone hn

/-- **What `ftz` without an input flush admits at a chain's operands** (R-ADMITS-CHAIN,
R-ADMITS-FTZ): for every format, output flush `out`, tininess, rule
`r`, input format, accumulator word `c`, blocks `Bs` and word `w`, `ftz false out tiny r` admits
`w` from `c` over `Bs` exactly when `r` admits `w` from `c` over `Bs` and, in a mode `m` of
`r.tinyModes`, the output is not flushed at the chain's exact value and `r.atMode m` admits `w`
there under `AdmitsOver`, or the output is flushed, the chain's exact value is tiny in such a mode
and `w` is a zero. A breaking change of round 115, with the constructor
`NumRule.AdmitsAt.ftzKeep`: round 114's statement had `(r.atMode m).AdmitsAt c Bs w` for the
first two conditions, which held of round 114's constructor, and is false of this one at
binary32, `out = false`, `r = oneOf [.nearest]`, the accumulator `+0`, no block and the word `-0`
(`r` admits it, its rounding `cr .nearest` does not). -/
theorem NumRule.admitsAt_ftz_iff {fi f : FloatFormat} {out : Bool} {tiny : Tininess}
    {r : NumRule f} {c w : Model f} {Bs : List (List (Model fi × Model fi))} :
    (NumRule.ftz false out tiny r).AdmitsAt c Bs w ↔
      (r.AdmitsAt c Bs w ∧ ∃ m ∈ r.tinyModes, ¬ (out = true ∧ tiny.IsTiny f m (chainExact c Bs)) ∧
        (r.atMode m).AdmitsOver (.real (chainExact c Bs)) w) ∨
      (out = true ∧ ∃ m ∈ r.tinyModes, tiny.IsTiny f m (chainExact c Bs) ∧ w.isZero = true) := by
  refine ⟨fun h => ?_, fun h => ?_⟩
  · cases h with
    | ftzKeep hm ht hk h => exact .inl ⟨h, _, hm, ht, hk⟩
    | ftzFlush hm ht hz => exact .inr ⟨rfl, _, hm, ht, hz⟩
    | ofExact hr _ => exact False.elim hr
  · rcases h with ⟨h, m, hm, ht, hk⟩ | ⟨rfl, m, hm, ht, hz⟩
    · exact .ftzKeep hm ht hk h
    · exact .ftzFlush hm ht hz

/-- **A word a rule admits at a real is admitted there by its rounding in one of its tininess
modes** (R-ADMITS-FTZ): for every format, flag `o`, rule `r`, real `x` and word `w` that
`r.AdmitsIf o` admits at `x`, some mode `m` of `r.tinyModes` has `(r.atMode m).AdmitsIf o` admit
`w` at `x`. A rule without modes is its own rounding (`NumRule.atMode`); a rule with modes `ms`
admits a finite word whose value is `x` rounded in a mode of `ms`, which `cr m` admits
(`NumRule.meets_iff_of_modes`), or an overflow result of such a mode, which `cr m` admits too. -/
theorem NumRule.exists_atMode_of_admitsIf {f : FloatFormat} {o : Bool} {r : NumRule f} {x : ℝ}
    {w : Model f} (h : r.AdmitsIf o (.real x) w) :
    ∃ m ∈ r.tinyModes, (r.atMode m).AdmitsIf o (.real x) w := by
  rcases hr : r.modes with _ | ms
  · exact ⟨.nearest, by simp [NumRule.tinyModes, hr], by simpa [NumRule.atMode, hr] using h⟩
  · simp only [NumRule.tinyModes, NumRule.atMode, hr, Option.getD_some]
    cases h with
    | leaf hl hc =>
      obtain ⟨hf, m, hm, hv⟩ := (NumRule.meets_iff_of_modes hr).1 hc
      exact ⟨m, hm, .leaf trivial ((NumRule.meets_iff_of_modes rfl).2
        ⟨hf, m, List.mem_singleton_self _, hv⟩)⟩
    | leafOver ho =>
      obtain ⟨m, hm, hlt, hw⟩ := ho
      rw [hr, Option.getD_some] at hm
      exact ⟨m, hm, .leafOver ⟨m, by simp [NumRule.modes], hlt, hw⟩⟩
    | _ => simp [NumRule.modes] at hr

/-- **The rules that admit nothing at a chain's operands** (R-ADMITS-CHAIN): for every rule `r`
that is no `fdpa` or `cr` rule and whose outer constructor does not read only an exact value
(`NumRule.ReadsChain`: `minmax`, and `ftz` with an input flush), every input format, accumulator
word, blocks and word, `r` does not admit the word. -/
theorem NumRule.not_admitsAt {fi f : FloatFormat} {r : NumRule f} {c w : Model f}
    {Bs : List (List (Model fi × Model fi))} (hp : ∀ p, r ≠ .fdpa p) (hm : ∀ m, r ≠ .cr m)
    (hr : ¬ r.ReadsChain) : ¬ r.AdmitsAt c Bs w := fun h => by
  cases h with
  | fdpa p => exact hp p rfl
  | cr m => exact hm m rfl
  | ofExact h _ => exact hr h.readsChain
  | _ => exact hr trivial

/-- **`minmax` admits nothing at a chain's operands** (R-ADMITS-CHAIN, R-ADMITS-MINMAX): for
every format, NaN policy, zero order, input format, accumulator word, blocks and word. -/
theorem NumRule.not_admitsAt_minmax {fi f : FloatFormat} {nan : NaNPolicy} {zeros : ZeroOrder}
    {c w : Model f} {Bs : List (List (Model fi × Model fi))} :
    ¬ (NumRule.minmax nan zeros : NumRule f).AdmitsAt c Bs w :=
  NumRule.not_admitsAt (fun _ h => by cases h) (fun _ h => by cases h) id

/-- **`ftz` with an input flush admits nothing at a chain's operands** (R-ADMITS-CHAIN,
R-ADMITS-FTZ): for every format, output flush, tininess, rule, input format, accumulator word,
blocks and word. -/
theorem NumRule.not_admitsAt_ftz_inp {fi f : FloatFormat} {out : Bool} {tiny : Tininess}
    {r : NumRule f} {c w : Model f} {Bs : List (List (Model fi × Model fi))} :
    ¬ (NumRule.ftz true out tiny r).AdmitsAt c Bs w :=
  NumRule.not_admitsAt (fun _ h => by cases h) (fun _ h => by cases h) id

/-- **The refinement**: for every format, input format, rule `r`, accumulator word `c`, blocks
`Bs` and word `w` that `r` admits at its operands, `r.AdmitsOver` admits `w` at the chain's exact
value `chainExact c Bs`: `fdpa p` admits every word there (R-ADMITS-FDPA), `cr m`'s word is in
range the finite rounding and beyond it the overflow result of IEEE 754-2019 §7.4
(`Model.roundReal_roundsTo`), a rule that reads only an exact value admits by definition, and a
wrapper (`piecewise`, `ftz` without an input flush, `sat`, `specials`) admits by the same
decision at the chain's exact value and the refinement of the rule it wraps. -/
theorem NumRule.AdmitsAt.admitsOver {fi f : FloatFormat} {r : NumRule f} {c w : Model f}
    {Bs : List (List (Model fi × Model fi))} (h : r.AdmitsAt c Bs w) :
    r.AdmitsOver (.real (chainExact c Bs)) w := by
  induction h with
  | fdpa => exact .fdpa
  | ofExact _ h => exact h
  | @cr f m c Bs =>
    by_cases hin : |Model.roundAt f (chainExact c Bs) m| ≤ (Model.posMaxFinite f).toReal
    · exact .leaf trivial (roundReal_of_le f m hin)
    · have hlt := not_le.mp hin
      have hx : chainExact c Bs ≠ 0 := by
        intro h0
        rw [h0, Model.roundAt_zero f m, abs_zero] at hlt
        exact absurd hlt (not_lt.mpr (Model.toReal_posMaxFinite_pos f).le)
      exact .leafOver
        ⟨m, by simp [NumRule.modes], hlt, (Model.roundReal_roundsTo m hx).overflow hlt⟩
  | piecewisePart hp hs _ ih => exact .piecewisePart hp hs ih
  | piecewiseNone hn => exact .piecewiseNone hn
  | ftzKeep hm ht hk _ _ => exact .ftzKeep hm ht hk
  | ftzFlush hm ht hz => exact .ftzFlush hm ht hz
  | satIn hx _ hw ih => exact .satIn hx ih hw
  | satOut hx hn => exact .satOut hx hn
  | specialsListed hl => exact .specialsListed hl
  | specialsOf hn _ ih => exact .specialsOf hn ih

/-- **`ftz` without an input flush admits what its rule admits where it flushes no output**
(R-ADMITS-FTZ): for every format, output flush `out`, tininess, rule `r`, input
format, accumulator word `c`, blocks `Bs` and word `w`, if in no mode of `r.tinyModes` the output
is flushed at the chain's exact value (`out = false`, or that value tiny in none of them), then
`ftz false out tiny r` admits `w` from `c` over `Bs` exactly when `r` does. Round 114 admitted
`r.atMode m`'s word there instead, so `oneOf [.nearest]`'s `-0` from `+0` was rejected. -/
theorem NumRule.admitsAt_ftz_iff_of_noFlush {fi f : FloatFormat} {out : Bool} {tiny : Tininess}
    {r : NumRule f} {c w : Model f} {Bs : List (List (Model fi × Model fi))}
    (hn : ∀ m ∈ r.tinyModes, ¬ (out = true ∧ tiny.IsTiny f m (chainExact c Bs))) :
    (NumRule.ftz false out tiny r).AdmitsAt c Bs w ↔ r.AdmitsAt c Bs w := by
  refine ⟨fun h => ?_, fun h => ?_⟩
  · rcases NumRule.admitsAt_ftz_iff.1 h with ⟨h, _⟩ | ⟨ho, m, hm, ht, _⟩
    · exact h
    · exact absurd ⟨ho, ht⟩ (hn m hm)
  · obtain ⟨m, hm, hk⟩ := NumRule.exists_atMode_of_admitsIf h.admitsOver
    exact .ftzKeep hm (hn m hm) hk h

/-- **`ftz` that flushes nothing admits exactly what its rule admits** (R-ADMITS-FTZ): for every format, tininess, rule `r`, input format, accumulator word `c`, blocks `Bs` and
word `w`, `ftz false false tiny r` admits `w` from `c` over `Bs` exactly when `r` does, as
GPUCore/Num/Rule.lean's docstring of `ftz` says; the case `out = false` of
`NumRule.admitsAt_ftz_iff_of_noFlush`. -/
theorem NumRule.admitsAt_ftz_false_false_iff {fi f : FloatFormat} {tiny : Tininess}
    {r : NumRule f} {c w : Model f} {Bs : List (List (Model fi × Model fi))} :
    (NumRule.ftz false false tiny r).AdmitsAt c Bs w ↔ r.AdmitsAt c Bs w :=
  NumRule.admitsAt_ftz_iff_of_noFlush fun _ _ h => Bool.false_ne_true h.1

/-- **The refinement at an FDPA rule**: for every format, FDPA `p`, input format, accumulator
word, blocks and word `w` that `fdpa p` admits at its operands, every flag `o` and every exact
value `v`, `(fdpa p).AdmitsIf o v w` (R-ADMITS-FDPA: `AdmitsIf` admits every word at an FDPA
rule). -/
theorem NumRule.AdmitsAt.admitsIf {fi f : FloatFormat} {p : FDPA} {c w : Model f}
    {Bs : List (List (Model fi × Model fi))} (_h : (NumRule.fdpa p : NumRule f).AdmitsAt c Bs w)
    (o : Bool) (v : ExactVal) : (NumRule.fdpa p : NumRule f).AdmitsIf o v w :=
  .fdpa

/-- **A profile admissible at its operands** (R-ADMITS-FDPA-WORD, R-PROFILE-FORMAT): at every
event `e`, the rule of its key `key e` admits its result word `Φ e` from its accumulator word
`acc e` over its blocks `blocks e` of operand word pairs (`NumRule.AdmitsAt`). -/
def Profile.AdmissibleAt {E : Type*} {f fi : FloatFormat} (Φ : E → Model f) (key : E → OpKey)
    (acc : E → Model f) (blocks : E → List (List (Model fi × Model fi)))
    (rule : OpKey → NumRule f) : Prop :=
  ∀ e, (rule (key e)).AdmitsAt (acc e) (blocks e) (Φ e)

/-- **A profile at one FDPA is admissible at its operands exactly when it returns the chains'
words**: for every type of events, FDPA `p`, input format, profile `Φ` into `p.out`, keys,
accumulator words, blocks and rules whose rule at every event's key is `fdpa p`,
`Profile.AdmissibleAt` holds exactly when every event's word is `p.chainWord` of its accumulator
word over its blocks. -/
theorem Profile.admissibleAt_fdpa_iff {E : Type*} {p : FDPA} {fi : FloatFormat}
    {Φ : E → Model p.out} {key : E → OpKey} {acc : E → Model p.out}
    {blocks : E → List (List (Model fi × Model fi))} {rule : OpKey → NumRule p.out}
    (hr : ∀ e, rule (key e) = .fdpa p) :
    Profile.AdmissibleAt Φ key acc blocks rule ↔ ∀ e, Φ e = p.chainWord (acc e) (blocks e) := by
  simp only [Profile.AdmissibleAt, hr, NumRule.admitsAt_fdpa_iff]

/-- **An admissible profile at its operands is admissible at its chains' exact values**: for every
type of events and operand words, format, input format, profile `Φ`, keys, accumulator words,
blocks and rules at which `Φ` is `Profile.AdmissibleAt`, and every exact semantics and operands
that give each event whose rule is no `fdpa` rule the exact value of its chain
(`chainExact (acc e) (blocks e)`), `Φ` is `Profile.Admissible` (`NumRule.AdmitsAt.admitsOver`;
an `fdpa` rule's event at every exact value, R-ADMITS-FDPA). -/
theorem Profile.AdmissibleAt.admissible_of_exact {E W : Type*} {f fi : FloatFormat}
    {Φ : E → Model f} {key : E → OpKey} {acc : E → Model f}
    {blocks : E → List (List (Model fi × Model fi))} {rule : OpKey → NumRule f}
    (h : Profile.AdmissibleAt Φ key acc blocks rule) (exact : E → List W → ExactVal)
    (args : E → List W)
    (hx : ∀ e, (∀ p, rule (key e) ≠ .fdpa p) →
      exact e (args e) = .real (chainExact (acc e) (blocks e))) :
    Profile.Admissible exact Φ key args rule := fun e => by
  by_cases hp : ∃ p, rule (key e) = .fdpa p
  · obtain ⟨p, hp⟩ := hp
    rw [hp]
    exact .fdpa
  · rw [hx e fun p h => hp ⟨p, h⟩]
    exact (h e).admitsOver

/-- **An admissible profile at its operands over FDPA rules is admissible**: for every type of
events and operand words, format, input format, profile `Φ`, keys, accumulator words, blocks and
rules at which `Φ` is `Profile.AdmissibleAt` and every event's rule is an `fdpa` rule, `Φ` is
`Profile.Admissible` at every exact semantics and operands. -/
theorem Profile.AdmissibleAt.admissible {E W : Type*} {f fi : FloatFormat} {Φ : E → Model f}
    {key : E → OpKey} {acc : E → Model f} {blocks : E → List (List (Model fi × Model fi))}
    {rule : OpKey → NumRule f} (h : Profile.AdmissibleAt Φ key acc blocks rule)
    (hr : ∀ e, ∃ p, rule (key e) = .fdpa p) (exact : E → List W → ExactVal) (args : E → List W) :
    Profile.Admissible exact Φ key args rule :=
  h.admissible_of_exact exact args fun e hp => absurd (hr e) fun ⟨p, h⟩ => hp p h

/-- **The chain bound on admitted words**: for every `FDPA.Simple` FDPA `p`, every input format,
every finite accumulator word `c`, every list of blocks of at most `L` pairs at which no rounding
of any invocation passes the largest finite value of `out`, and every word `w` that `fdpa p`
admits from `c` over them, `w` is finite and obeys `FDPA.dot_error_word`'s bound. -/
theorem NumRule.AdmitsAt.dot_error_word {fi : FloatFormat} {p : FDPA} {c w : Model p.out}
    {Bs : List (List (Model fi × Model fi))} (h : (NumRule.fdpa p : NumRule p.out).AdmitsAt c Bs w)
    (hp : p.Simple) (hc : c.isFinite = true) (hL : ∀ B ∈ Bs, B.length ≤ p.L)
    (hout : p.ChainInRange c.toReal Bs) :
    w.isFinite = true ∧
      |w.toReal - (c.toReal + (Bs.map fun B => (FDPA.exactProds B).sum).sum)| ≤
        ((1 + p.rate) ^ Bs.length - 1) *
          (|c.toReal| + (Bs.map fun B => ((FDPA.exactProds B).map (|·|)).sum).sum +
            p.slack / p.rate) :=
  NumRule.admitsAt_fdpa_iff.1 h ▸ p.dot_error_word hp c hc Bs hL hout

/-- **The chain bound on admitted words over `mmaEnvelope K`**: for every member `p`, at value or
operand exponents, with no interleave and the addend in its block, every input format, every
finite accumulator word `c`, every list of blocks of at most `L` pairs at which no rounding passes
binary32's largest finite value, and every word `w` that `fdpa p` admits from `c` over them, `w`
is finite and obeys `mmaEnvelope.dot_error_word`'s bound. -/
theorem mmaEnvelope.dot_error_admitsAt {K : ℕ} {fi : FloatFormat} {p : FDPA} {c w : Model p.out}
    {Bs : List (List (Model fi × Model fi))} (hp : p ∈ mmaEnvelope K) (hi : p.interleave = none)
    (ha : p.addend = .inBlock) (h : (NumRule.fdpa p : NumRule p.out).AdmitsAt c Bs w)
    (hc : c.isFinite = true) (hL : ∀ B ∈ Bs, B.length ≤ p.L)
    (hout : p.ChainInRange c.toReal Bs) :
    w.isFinite = true ∧
      |w.toReal - (c.toReal + (Bs.map fun B => (FDPA.exactProds B).sum).sum)| ≤
        ((1 + p.rate) ^ Bs.length - 1) *
          (|c.toReal| + 2 ^ p.out.minNormalExponent +
            (Bs.map fun B => (B.map fun q => opWeight q.1 * opWeight q.2).sum).sum +
              p.slack / p.rate) :=
  NumRule.admitsAt_fdpa_iff.1 h ▸ mmaEnvelope.dot_error_word hp hi ha c hc Bs hL hout

end GPUCore.Num
