module

import GPUCore.Num.Admit

/-! # `GPUCore/Num/Admit.lean` at two rows, formats and block sizes

B112 (c), round 97. `NumRule.admitsAt_fdpa_iff` at `ampereRow` (bfloat16 inputs, 8 products) and
`hopperRow` (binary16 inputs, 16 products), measured rows; the empty chain admits its accumulator
word and rejects another word, decided (`+0` from `+1` at `ampereRow`); `fdpa hopperRow` admits
no word into binary16, decided through `NumRule.AdmitsAt.rec_fdpa`; at `ampereRow`, NaN is
rejected at every finite accumulator word and in-range blocks of at most 8 bfloat16 pairs,
through `mmaEnvelope.dot_error_admitsAt`. The refinement: `NumRule.AdmitsAt.admitsIf` under
`AdmitsOver` and `Admits`, and `Profile.AdmissibleAt.admissible`. `Profile.admissibleAt_fdpa_iff`
at `ampereRow` and `hopperRow`, a profile of chain words admissible, and a constant profile
rejected, decided. The link: `NumRule.AdmitsAt.dot_error_word` at the A100-class (bfloat16, 8
products) and Hopper (binary16, 16 products) parameters at value exponents (parameter sets, not
rows), and `mmaEnvelope.dot_error_admitsAt` at `ampereRow` (K = 8, bfloat16) and `hopperRow`
(K = 32, binary16). The wrappers at their operands: `specials`, `sat`,
`piecewise` and `ftz` over `fdpa` and `cr` at `ampereRow` and `hopperRow`, the negation of
audit 112 H2's statement among them. `#lint_release GPUCore.Num.Admit`: the release-wide check of
the module.
-/

namespace GPUCore.Tests.Num.Admit

open FloatLib.Floats.Formats.BinaryInterchange FloatLib.Floats.Formats.BinaryInterchange.FloatFormat
open GPUCore GPUCore.Num

/-! ## Exactly the chain's word -/

example (c : Model ampereRow.out) (Bs : List (List (Model bfloat16 × Model bfloat16))) :
    (NumRule.fdpa ampereRow : NumRule ampereRow.out).AdmitsAt c Bs (ampereRow.chainWord c Bs) :=
  NumRule.admitsAt_fdpa_iff.2 rfl

example (c : Model hopperRow.out) (Bs : List (List (Model binary16 × Model binary16))) :
    (NumRule.fdpa hopperRow : NumRule hopperRow.out).AdmitsAt c Bs (hopperRow.chainWord c Bs) :=
  NumRule.admitsAt_fdpa_iff.2 rfl

example : (NumRule.fdpa ampereRow : NumRule ampereRow.out).AdmitsAt (Model.posOne _)
    ([] : List (List (Model bfloat16 × Model bfloat16))) (Model.posOne _) :=
  NumRule.admitsAt_fdpa_iff.2 rfl

example : ¬ (NumRule.fdpa ampereRow : NumRule ampereRow.out).AdmitsAt (Model.posOne _)
    ([] : List (List (Model bfloat16 × Model bfloat16))) (Model.posZero _) :=
  fun h => absurd (NumRule.admitsAt_fdpa_iff.1 h) (by decide)

example (c w : Model binary16) (Bs : List (List (Model binary16 × Model binary16))) :
    ¬ (NumRule.fdpa hopperRow : NumRule binary16).AdmitsAt c Bs w :=
  fun h => absurd (h.rec_fdpa (P := fun g _ _ => hopperRow.out = g) fun _ => rfl) (by decide)

example (c : Model ampereRow.out) (hc : c.isFinite = true)
    (Bs : List (List (Model bfloat16 × Model bfloat16))) (hL : ∀ B ∈ Bs, B.length ≤ ampereRow.L)
    (hout : ampereRow.ChainInRange c.toReal Bs) :
    ¬ (NumRule.fdpa ampereRow : NumRule ampereRow.out).AdmitsAt c Bs (Model.canonicalNaN _) :=
  fun h => absurd (mmaEnvelope.dot_error_admitsAt (K := 8) (mem_mmaEnvelope (by simp) le_rfl)
    rfl rfl h hc hL hout).1 (by decide)

/-! ## The refinement -/

example (c w : Model ampereRow.out) (Bs : List (List (Model bfloat16 × Model bfloat16)))
    (v : ExactVal) (h : (NumRule.fdpa ampereRow : NumRule ampereRow.out).AdmitsAt c Bs w) :
    (NumRule.fdpa ampereRow : NumRule ampereRow.out).AdmitsOver v w :=
  h.admitsIf true v

example (c w : Model hopperRow.out) (Bs : List (List (Model binary16 × Model binary16)))
    (v : ExactVal) (h : (NumRule.fdpa hopperRow : NumRule hopperRow.out).AdmitsAt c Bs w) :
    (NumRule.fdpa hopperRow : NumRule hopperRow.out).Admits v w :=
  h.admitsIf false v

example (acc : ℕ → Model ampereRow.out)
    (blocks : ℕ → List (List (Model bfloat16 × Model bfloat16)))
    (exact : ℕ → List (Model bfloat16) → ExactVal) (args : ℕ → List (Model bfloat16)) :
    Profile.Admissible exact (fun e => ampereRow.chainWord (acc e) (blocks e))
      (fun _ => wmmaF16Sm80) args (fun _ => .fdpa ampereRow) :=
  ((Profile.admissibleAt_fdpa_iff fun _ => rfl).2 fun _ => rfl).admissible (fun _ => ⟨_, rfl⟩)
    exact args

example (acc : Fin 4 → Model hopperRow.out)
    (blocks : Fin 4 → List (List (Model binary16 × Model binary16)))
    (exact : Fin 4 → List (Model binary16) → ExactVal) (args : Fin 4 → List (Model binary16)) :
    Profile.Admissible exact (fun e => hopperRow.chainWord (acc e) (blocks e))
      (fun _ => wmmaF16Sm90) args (fun _ => .fdpa hopperRow) :=
  ((Profile.admissibleAt_fdpa_iff fun _ => rfl).2 fun _ => rfl).admissible (fun _ => ⟨_, rfl⟩)
    exact args

/-! ## A profile at one FDPA -/

example (Φ acc : ℕ → Model ampereRow.out)
    (blocks : ℕ → List (List (Model bfloat16 × Model bfloat16))) :
    Profile.AdmissibleAt Φ (fun _ => wmmaBf16Sm80) acc blocks (fun _ => .fdpa ampereRow) ↔
      ∀ e, Φ e = ampereRow.chainWord (acc e) (blocks e) :=
  Profile.admissibleAt_fdpa_iff fun _ => rfl

example (Φ acc : Fin 4 → Model hopperRow.out)
    (blocks : Fin 4 → List (List (Model binary16 × Model binary16))) :
    Profile.AdmissibleAt Φ (fun _ => wmmaF16Sm90) acc blocks (fun _ => .fdpa hopperRow) ↔
      ∀ e, Φ e = hopperRow.chainWord (acc e) (blocks e) :=
  Profile.admissibleAt_fdpa_iff fun _ => rfl

example : ¬ Profile.AdmissibleAt (fun _ : Fin 2 => Model.posZero hopperRow.out)
    (fun _ => wmmaF16Sm90) (fun _ => Model.posOne _)
    (fun _ => ([] : List (List (Model binary16 × Model binary16))))
    (fun _ => .fdpa hopperRow) :=
  fun h => absurd ((Profile.admissibleAt_fdpa_iff fun _ => rfl).1 h 0) (by decide)

/-! ## The other rules (A62-GPU-14)

`cr m` admits FloatLib's correctly rounded word of the chain's exact value
(`NumRule.admitsAt_cr_iff`, `Model.roundReal`) at binary32 from bfloat16 operands and at binary16
from binary16 operands, in two modes; `faithful` admits what `AdmitsOver` admits at the exact
value (`NumRule.admitsAt_of_readsExact_iff`); `minmax` and `ftz` with an input flush admit
nothing; the refinement `NumRule.AdmitsAt.admitsOver` at a `cr` and a `faithful` event. -/

example (c : Model binary32) (Bs : List (List (Model bfloat16 × Model bfloat16))) :
    (NumRule.cr .nearest : NumRule binary32).AdmitsAt c Bs
      (Model.roundReal binary32 .nearest (chainExact c Bs)) :=
  NumRule.admitsAt_cr_iff.2 rfl

example (c : Model binary16) (Bs : List (List (Model binary16 × Model binary16))) :
    (NumRule.cr .towardZero : NumRule binary16).AdmitsAt c Bs
      (Model.roundReal binary16 .towardZero (chainExact c Bs)) :=
  NumRule.admitsAt_cr_iff.2 rfl

example (c w : Model binary32) (Bs : List (List (Model bfloat16 × Model bfloat16)))
    (h : (NumRule.cr .nearest : NumRule binary32).AdmitsAt c Bs w) :
    w = Model.roundReal binary32 .nearest (chainExact c Bs) :=
  NumRule.admitsAt_cr_iff.1 h

example (c w : Model binary16) (Bs : List (List (Model binary16 × Model binary16)))
    (h : (NumRule.cr .up : NumRule binary16).AdmitsAt c Bs w) :
    (NumRule.cr .up : NumRule binary16).AdmitsOver (.real (chainExact c Bs)) w :=
  h.admitsOver

example (c w : Model binary32) (Bs : List (List (Model bfloat16 × Model bfloat16)))
    (h : (NumRule.cr .nearest : NumRule binary32).AdmitsAt c Bs w) :
    (NumRule.cr .nearest : NumRule binary32).AdmitsOver (.real (chainExact c Bs)) w :=
  h.admitsOver

example (c w : Model binary32) (Bs : List (List (Model bfloat16 × Model bfloat16))) :
    (NumRule.faithful : NumRule binary32).AdmitsAt c Bs w ↔
      (NumRule.faithful : NumRule binary32).AdmitsOver (.real (chainExact c Bs)) w :=
  NumRule.admitsAt_of_readsExact_iff trivial

example (c w : Model binary16) (Bs : List (List (Model binary16 × Model binary16)))
    (h : (NumRule.exact : NumRule binary16).AdmitsOver (.real (chainExact c Bs)) w) :
    (NumRule.exact : NumRule binary16).AdmitsAt c Bs w :=
  (NumRule.admitsAt_of_readsExact_iff (r := NumRule.exact) trivial).2 h

example (c w : Model binary32) (Bs : List (List (Model bfloat16 × Model bfloat16))) :
    ¬ (NumRule.minmax .drop .unordered : NumRule binary32).AdmitsAt c Bs w :=
  NumRule.not_admitsAt_minmax

example (c w : Model binary16) (Bs : List (List (Model binary16 × Model binary16))) :
    ¬ (NumRule.minmax .propagate .signed : NumRule binary16).AdmitsAt c Bs w :=
  NumRule.not_admitsAt_minmax

example (c w : Model binary32) (Bs : List (List (Model bfloat16 × Model bfloat16))) :
    ¬ (NumRule.ftz true true .afterRounding (.cr .nearest) : NumRule binary32).AdmitsAt c Bs w :=
  NumRule.not_admitsAt_ftz_inp

example (c w : Model binary16) (Bs : List (List (Model binary16 × Model binary16))) :
    ¬ (NumRule.ftz true false .beforeRounding .faithful : NumRule binary16).AdmitsAt c Bs w :=
  NumRule.not_admitsAt (fun _ h => by cases h) (fun _ h => by cases h) id

/-! ## The wrappers at their operands

Round 111 read `piecewise`, `sat`, `specials` and `ftz` by `AdmitsOver` at the chain's exact
value, under which `fdpa p` admits every word, so `specials [] (fdpa p)` admitted every word and
`sat (fdpa p)` every finite one (scratch/s113/m/verify/R112-H2.lean,
scratch/s114/b/verify/R112-H2-sat.lean). Each wrapper now passes the operands to the rule it
wraps: `NumRule.admitsAt_specials_nil_iff` at `fdpa ampereRow` and binary16 `cr .up`;
`NumRule.admitsAt_specials_nil_fdpa_iff` at `ampereRow` and `hopperRow`; the negation of
audit 112 H2's statement, and `NumRule.not_admitsAt_specials_nil_fdpa` at `hopperRow`; the
negation of the `sat` shape at every FDPA, `NumRule.admitsAt_sat_fdpa_iff` at `ampereRow` and
`hopperRow`, a word rejected, decided, and `NumRule.admitsAt_sat_iff` beyond the range at binary16;
`NumRule.admitsAt_specials_iff` with a listed word and with an unlisted value;
`NumRule.admitsAt_piecewise_iff` over `fdpa hopperRow`, a word rejected at `ampereRow`, decided,
and with no part; `NumRule.admitsAt_ftz_iff` over `fdpa hopperRow`, over `cr .nearest` kept at
binary32 and flushed at binary16; the refinement `NumRule.AdmitsAt.admitsOver` at `sat` and
`specials`; and `NumRule.ReadsExact.readsChain` at `exact` and `rel`.

Audit 114 H4: round 114's `ftzKeep` admitted the word of the rule's rounding `r.atMode m`, not
of `r`, so at binary32 `ftz false false .beforeRounding (oneOf [.nearest])` rejected the `-0`
that `oneOf [.nearest]` admits from `+0` over no block (scratch/s115/b/verify/R114-H4.lean).
`ftz_noFlush_negZero` and `ftz_noFlush_posZero` admit both zeros there, and
`NumRule.admitsAt_ftz_iff_of_noFlush` (with an output flush, at a value tiny in no mode),
`NumRule.admitsAt_ftz_false_false_iff` and `NumRule.exists_atMode_of_admitsIf` have two instances
each. -/

example (c w : Model ampereRow.out) (Bs : List (List (Model bfloat16 × Model bfloat16))) :
    (NumRule.specials [] (.fdpa ampereRow) : NumRule ampereRow.out).AdmitsAt c Bs w ↔
      (NumRule.fdpa ampereRow : NumRule ampereRow.out).AdmitsAt c Bs w :=
  NumRule.admitsAt_specials_nil_iff

example (c w : Model binary16) (Bs : List (List (Model binary16 × Model binary16))) :
    (NumRule.specials [] (.cr .up) : NumRule binary16).AdmitsAt c Bs w ↔
      w = Model.roundReal binary16 .up (chainExact c Bs) :=
  NumRule.admitsAt_specials_nil_iff.trans NumRule.admitsAt_cr_iff

example (c w : Model ampereRow.out) (Bs : List (List (Model bfloat16 × Model bfloat16))) :
    (NumRule.specials [] (.fdpa ampereRow) : NumRule ampereRow.out).AdmitsAt c Bs w ↔
      w = ampereRow.chainWord c Bs :=
  NumRule.admitsAt_specials_nil_fdpa_iff

example (c w : Model hopperRow.out) (Bs : List (List (Model binary16 × Model binary16))) :
    (NumRule.specials [] (.fdpa hopperRow) : NumRule hopperRow.out).AdmitsAt c Bs w ↔
      w = hopperRow.chainWord c Bs :=
  NumRule.admitsAt_specials_nil_fdpa_iff

/-- The negation of audit 112 H2's statement (scratch/s113/m/verify/R112-H2.lean): at
`ampereRow`, the accumulator `+1`, no block and the word `+0`, `specials [] (fdpa ampereRow)`
rejects the word, as `fdpa ampereRow` does. -/
example : ¬ ∀ {fi : FloatFormat} (p : FDPA) (c : Model p.out)
    (Bs : List (List (Model fi × Model fi))) (w : Model p.out), w ≠ p.chainWord c Bs →
      (NumRule.specials [] (.fdpa p) : NumRule p.out).AdmitsAt c Bs w ∧
        ¬ (NumRule.fdpa p : NumRule p.out).AdmitsAt c Bs w := fun h =>
  have hw : Model.posZero ampereRow.out ≠ ampereRow.chainWord (Model.posOne _)
      ([] : List (List (Model bfloat16 × Model bfloat16))) := by decide
  NumRule.not_admitsAt_specials_nil_fdpa hw (h ampereRow _ _ _ hw)

example (c w : Model hopperRow.out) (Bs : List (List (Model binary16 × Model binary16)))
    (hw : w ≠ hopperRow.chainWord c Bs) :
    ¬ ((NumRule.specials [] (.fdpa hopperRow) : NumRule hopperRow.out).AdmitsAt c Bs w ∧
      ¬ (NumRule.fdpa hopperRow : NumRule hopperRow.out).AdmitsAt c Bs w) :=
  NumRule.not_admitsAt_specials_nil_fdpa hw

/-- The negation of the `sat` shape of audit 112 H2 (scratch/s114/b/verify/R112-H2-sat.lean) at
every FDPA: in range, `sat (fdpa p)` rejects every word other than the chain's word. -/
example {fi : FloatFormat} (p : FDPA) (c w : Model p.out) (Bs : List (List (Model fi × Model fi)))
    (hw : w ≠ p.chainWord c Bs) (hx : |chainExact c Bs| ≤ (Model.maxFinite p.out false).toReal) :
    ¬ (NumRule.sat (.fdpa p) : NumRule p.out).AdmitsAt c Bs w :=
  fun h => hw ((NumRule.admitsAt_sat_fdpa_iff hx).1 h).1

example (c w : Model ampereRow.out) (Bs : List (List (Model bfloat16 × Model bfloat16)))
    (hx : |chainExact c Bs| ≤ (Model.maxFinite ampereRow.out false).toReal) :
    (NumRule.sat (.fdpa ampereRow) : NumRule ampereRow.out).AdmitsAt c Bs w ↔
      w = ampereRow.chainWord c Bs ∧ w.isFinite = true :=
  NumRule.admitsAt_sat_fdpa_iff hx

example (c w : Model hopperRow.out) (Bs : List (List (Model binary16 × Model binary16)))
    (hx : |chainExact c Bs| ≤ (Model.maxFinite hopperRow.out false).toReal) :
    (NumRule.sat (.fdpa hopperRow) : NumRule hopperRow.out).AdmitsAt c Bs w ↔
      w = hopperRow.chainWord c Bs ∧ w.isFinite = true :=
  NumRule.admitsAt_sat_fdpa_iff hx

/-- `sat (fdpa ampereRow)` rejects `+0` from the accumulator `+1` over no block, decided: in range
the chain's word is `+1`, and beyond it the word would be a largest finite word. -/
example : ¬ (NumRule.sat (.fdpa ampereRow) : NumRule ampereRow.out).AdmitsAt (Model.posOne _)
    ([] : List (List (Model bfloat16 × Model bfloat16))) (Model.posZero _) := fun h =>
  (NumRule.admitsAt_sat_iff.1 h).elim
    (fun h => absurd (NumRule.admitsAt_fdpa_iff.1 h.2.1) (by decide))
    fun ⟨_, neg, _, h⟩ => by cases neg <;> exact absurd h (by decide)

/-- `NumRule.admitsAt_sat_iff` at binary16 `cr .nearest`: beyond the largest finite magnitude at
a nonnegative chain, `sat` admits only the positive largest finite word. -/
example (c w : Model binary16) (Bs : List (List (Model binary16 × Model binary16)))
    (hx : (Model.maxFinite binary16 false).toReal < |chainExact c Bs|) (hn : 0 ≤ chainExact c Bs)
    (h : (NumRule.sat (.cr .nearest) : NumRule binary16).AdmitsAt c Bs w) :
    w = Model.maxFinite binary16 false :=
  (NumRule.admitsAt_sat_iff.1 h).elim (fun h => absurd h.1 (not_le.mpr hx))
    fun ⟨_, neg, hneg, hw⟩ => by
      cases neg
      · exact hw
      · exact absurd (hneg.1 rfl) (not_lt.mpr hn)

example (c w : Model ampereRow.out) (Bs : List (List (Model bfloat16 × Model bfloat16))) :
    (NumRule.specials [(.real (chainExact c Bs), w)] (.fdpa ampereRow) :
      NumRule ampereRow.out).AdmitsAt c Bs w :=
  NumRule.admitsAt_specials_iff.2 (.inl (List.mem_singleton_self _))

example (c w w' : Model hopperRow.out) (Bs : List (List (Model binary16 × Model binary16)))
    (v : ExactVal) (hv : v ≠ .real (chainExact c Bs)) :
    (NumRule.specials [(v, w')] (.fdpa hopperRow) : NumRule hopperRow.out).AdmitsAt c Bs w ↔
      w = hopperRow.chainWord c Bs := by
  rw [NumRule.admitsAt_specials_iff, NumRule.admitsAt_fdpa_iff]
  simp [hv.symm]

example (c : Model hopperRow.out) (Bs : List (List (Model binary16 × Model binary16))) :
    (NumRule.piecewise [(Set.univ, .fdpa hopperRow)] : NumRule hopperRow.out).AdmitsAt c Bs
      (hopperRow.chainWord c Bs) :=
  NumRule.admitsAt_piecewise_iff.2 (.inl ⟨[], _, _, [], rfl, by simp, Set.mem_univ _,
    NumRule.admitsAt_fdpa_iff.2 rfl⟩)

/-- `piecewise [(univ, fdpa ampereRow)]` rejects `+0` from the accumulator `+1` over no block,
decided: its one part holds every value, and `fdpa ampereRow`'s word is `+1`. -/
example : ¬ (NumRule.piecewise [(Set.univ, .fdpa ampereRow)] : NumRule ampereRow.out).AdmitsAt
    (Model.posOne _) ([] : List (List (Model bfloat16 × Model bfloat16))) (Model.posZero _) :=
  fun h => (NumRule.admitsAt_piecewise_iff.1 h).elim
    (fun ⟨pre, s, r, post, heq, _, _, h⟩ => by
      rcases pre with _ | ⟨q, pre⟩
      · simp only [List.nil_append, List.cons.injEq, Prod.mk.injEq] at heq
        obtain ⟨⟨-, rfl⟩, -⟩ := heq
        exact absurd (NumRule.admitsAt_fdpa_iff.1 h) (by decide)
      · simp at heq)
    fun hn => hn _ (List.mem_singleton_self _) (Set.mem_univ _)

example (c w : Model binary32) (Bs : List (List (Model bfloat16 × Model bfloat16))) :
    (NumRule.piecewise [] : NumRule binary32).AdmitsAt c Bs w :=
  NumRule.admitsAt_piecewise_iff.2 (.inr (by simp))

example (c : Model hopperRow.out) (Bs : List (List (Model binary16 × Model binary16)))
    (tiny : Tininess) :
    (NumRule.ftz false false tiny (.fdpa hopperRow) : NumRule hopperRow.out).AdmitsAt c Bs
      (hopperRow.chainWord c Bs) :=
  NumRule.admitsAt_ftz_iff.2 (.inl ⟨(NumRule.admitsAt_fdpa_iff (p := hopperRow)).2 rfl, .nearest,
    List.mem_singleton_self _, fun h => Bool.false_ne_true h.1, .fdpa⟩)

example (c : Model binary32) (Bs : List (List (Model bfloat16 × Model bfloat16)))
    (ht : ¬ Tininess.IsTiny binary32 .beforeRounding .nearest (chainExact c Bs)) :
    (NumRule.ftz false true .beforeRounding (.cr .nearest) : NumRule binary32).AdmitsAt c Bs
      (Model.roundReal binary32 .nearest (chainExact c Bs)) :=
  have h := (NumRule.admitsAt_cr_iff (m := .nearest) (c := c) (Bs := Bs)).2 rfl
  NumRule.admitsAt_ftz_iff.2 (.inl ⟨h, .nearest, List.mem_singleton_self _, fun h => ht h.2,
    h.admitsOver⟩)

example (c : Model binary16) (Bs : List (List (Model binary16 × Model binary16)))
    (ht : Tininess.IsTiny binary16 .beforeRounding .nearest (chainExact c Bs)) :
    (NumRule.ftz false true .beforeRounding (.cr .nearest) : NumRule binary16).AdmitsAt c Bs
      (Model.posZero binary16) :=
  NumRule.admitsAt_ftz_iff.2 (.inr ⟨rfl, .nearest, List.mem_singleton_self _, ht, by decide⟩)

example (c w : Model ampereRow.out) (Bs : List (List (Model bfloat16 × Model bfloat16)))
    (h : (NumRule.sat (.fdpa ampereRow) : NumRule ampereRow.out).AdmitsAt c Bs w) :
    (NumRule.sat (.fdpa ampereRow) : NumRule ampereRow.out).AdmitsOver
      (.real (chainExact c Bs)) w :=
  h.admitsOver

example (c w : Model binary16) (Bs : List (List (Model binary16 × Model binary16)))
    (h : (NumRule.specials [] (.cr .up) : NumRule binary16).AdmitsAt c Bs w) :
    (NumRule.specials [] (.cr .up) : NumRule binary16).AdmitsOver (.real (chainExact c Bs)) w :=
  h.admitsOver

example : (NumRule.exact : NumRule binary16).ReadsChain := NumRule.ReadsExact.readsChain trivial

example (ε : ℝ) (dom : Set ℝ) : (NumRule.rel ε dom : NumRule binary32).ReadsChain :=
  NumRule.ReadsExact.readsChain trivial

/-! ## A mixed trace: one `cr` event and one `fdpa` event (A62-GPU-14)

Two events (`Bool`): `false` at an `fdpa` key (an `HMMA` opcode), `true` at a `tcgen05` key (no
SASS opcode) read here as nearest-even `cr`; the profile returns the chain's word at the first
and the correctly rounded word at the second, at `ampereRow` (bfloat16 operands into binary32)
and `hopperRow` (binary16 operands into binary32). It is `Profile.AdmissibleAt`, and, with the
exact semantics that gives the `cr` event its chain's exact value,
`Profile.AdmissibleAt.admissible_of_exact` makes it `Profile.Admissible`. -/

/-- The rules of the mixed trace: `fdpa p` at a key with a SASS opcode, nearest-even `cr`
elsewhere. -/
def mixedRule (p : FDPA) (k : OpKey) : NumRule p.out :=
  match k.sass with
  | some _ => .fdpa p
  | none => .cr .nearest

example (acc : Bool → Model ampereRow.out)
    (blocks : Bool → List (List (Model bfloat16 × Model bfloat16))) :
    Profile.AdmissibleAt
      (fun e => match e with
        | false => ampereRow.chainWord (acc false) (blocks false)
        | true => Model.roundReal _ .nearest (chainExact (acc true) (blocks true)))
      (fun e => match e with | false => wmmaBf16Sm80 | true => tc05Bf16) acc blocks
      (mixedRule ampereRow) := fun e => match e with
  | false => .fdpa ampereRow (acc false) (blocks false)
  | true => .cr .nearest (acc true) (blocks true)

example (acc : Bool → Model hopperRow.out)
    (blocks : Bool → List (List (Model binary16 × Model binary16))) :
    Profile.AdmissibleAt
      (fun e => match e with
        | false => hopperRow.chainWord (acc false) (blocks false)
        | true => Model.roundReal _ .nearest (chainExact (acc true) (blocks true)))
      (fun e => match e with | false => wmmaF16Sm90 | true => tc05F16) acc blocks
      (mixedRule hopperRow) := fun e => match e with
  | false => .fdpa hopperRow (acc false) (blocks false)
  | true => .cr .nearest (acc true) (blocks true)

example (Φ acc : Bool → Model ampereRow.out) (key : Bool → OpKey)
    (blocks : Bool → List (List (Model bfloat16 × Model bfloat16)))
    (h : Profile.AdmissibleAt Φ key acc blocks (mixedRule ampereRow)) :
    Profile.Admissible (fun e (_ : List Unit) => .real (chainExact (acc e) (blocks e))) Φ key
      (fun _ => []) (mixedRule ampereRow) :=
  h.admissible_of_exact _ _ fun _ _ => rfl

example (Φ acc : Bool → Model hopperRow.out) (key : Bool → OpKey)
    (blocks : Bool → List (List (Model binary16 × Model binary16)))
    (h : Profile.AdmissibleAt Φ key acc blocks (mixedRule hopperRow)) :
    Profile.Admissible (fun e (_ : List Unit) => .real (chainExact (acc e) (blocks e))) Φ key
      (fun _ => []) (mixedRule hopperRow) :=
  h.admissible_of_exact _ _ fun _ _ => rfl

/-! ## The link -/

example (c : Model binary32) (hc : c.isFinite = true)
    (Bs : List (List (Model bfloat16 × Model bfloat16)))
    (hL : ∀ B ∈ Bs, B.length ≤ (tcRow 24 8 (.floorSubC (-132) (-126))).L)
    (hout : (tcRow 24 8 (.floorSubC (-132) (-126))).ChainInRange c.toReal Bs) (w : Model binary32)
    (h : (NumRule.fdpa (tcRow 24 8 (.floorSubC (-132) (-126))) :
      NumRule (tcRow 24 8 (.floorSubC (-132) (-126))).out).AdmitsAt c Bs w) :=
  h.dot_error_word (mmaEnvelope.simple_atValues (K := 8)
    ⟨⟨by decide, le_rfl, by simp [tcRow, AlignRule.cap], rfl, rfl, rfl, rfl⟩, rfl⟩ rfl rfl)
    hc hL hout

example (c : Model binary32) (hc : c.isFinite = true)
    (Bs : List (List (Model binary16 × Model binary16)))
    (hL : ∀ B ∈ Bs, B.length ≤ (tcRow 25 16 (.floorSubC (-133) (-126))).L)
    (hout : (tcRow 25 16 (.floorSubC (-133) (-126))).ChainInRange c.toReal Bs) (w : Model binary32)
    (h : (NumRule.fdpa (tcRow 25 16 (.floorSubC (-133) (-126))) :
      NumRule (tcRow 25 16 (.floorSubC (-133) (-126))).out).AdmitsAt c Bs w) :=
  h.dot_error_word (mmaEnvelope.simple_atValues (K := 16)
    ⟨⟨by decide, le_rfl, by simp [tcRow, AlignRule.cap], rfl, rfl, rfl, rfl⟩, rfl⟩ rfl rfl)
    hc hL hout

example (c : Model ampereRow.out) (hc : c.isFinite = true)
    (Bs : List (List (Model bfloat16 × Model bfloat16))) (hL : ∀ B ∈ Bs, B.length ≤ ampereRow.L)
    (hout : ampereRow.ChainInRange c.toReal Bs) (w : Model ampereRow.out)
    (h : (NumRule.fdpa ampereRow : NumRule ampereRow.out).AdmitsAt c Bs w) :=
  mmaEnvelope.dot_error_admitsAt (K := 8) (mem_mmaEnvelope (by simp) le_rfl) rfl rfl h hc hL hout

example (c : Model hopperRow.out) (hc : c.isFinite = true)
    (Bs : List (List (Model binary16 × Model binary16))) (hL : ∀ B ∈ Bs, B.length ≤ hopperRow.L)
    (hout : hopperRow.ChainInRange c.toReal Bs) (w : Model hopperRow.out)
    (h : (NumRule.fdpa hopperRow : NumRule hopperRow.out).AdmitsAt c Bs w) :=
  mmaEnvelope.dot_error_admitsAt (K := 32) (mem_mmaEnvelope (by simp) (by decide)) rfl rfl h hc hL
    hout

/-! ## Second instances of the rules that admit nothing -/

/-- `NumRule.not_admitsAt_ftz_inp` at binary16, flushing inputs and outputs, over `exact`. -/
example (c w : Model binary16) (Bs : List (List (Model binary16 × Model binary16))) :
    ¬ (NumRule.ftz true true .afterRounding .exact : NumRule binary16).AdmitsAt c Bs w :=
  NumRule.not_admitsAt_ftz_inp

/-- `NumRule.not_admitsAt` at a binary32 `minmax` rule. -/
example (c w : Model binary32) (Bs : List (List (Model bfloat16 × Model bfloat16))) :
    ¬ (NumRule.minmax .drop .signed : NumRule binary32).AdmitsAt c Bs w :=
  NumRule.not_admitsAt (fun _ h => by cases h) (fun _ h => by cases h) id

/-- The chain's exact value from binary32 `+0` over no block is `0`. -/
theorem ftz_noFlush_chain_zero :
    chainExact (Model.posZero binary32)
      ([] : List (List (Model binary32 × Model binary32))) = 0 := by
  simp [chainExact]

/-- **Audit 114 H4's `-0`** (one example): at binary32, from the accumulator `+0` over no block,
`ftz false false .beforeRounding (oneOf [.nearest])` admits `-0`, as `oneOf [.nearest]` does. -/
theorem ftz_noFlush_negZero :
    (NumRule.ftz false false .beforeRounding (.oneOf [.nearest]) : NumRule binary32).AdmitsAt
      (Model.posZero binary32) ([] : List (List (Model binary32 × Model binary32)))
      (Model.negZero binary32) :=
  NumRule.admitsAt_ftz_false_false_iff.2 (.ofExact trivial (.leaf trivial
    ⟨Model.isFinite_negZero _ (by decide), .nearest, List.mem_singleton_self _,
      by rw [ftz_noFlush_chain_zero, Model.toReal_negZero _ (by decide), Model.roundAt_zero]⟩))

/-- **Audit 114 H4's `+0`** (one example): there `ftz false false .beforeRounding
(oneOf [.nearest])` admits `+0` too. -/
theorem ftz_noFlush_posZero :
    (NumRule.ftz false false .beforeRounding (.oneOf [.nearest]) : NumRule binary32).AdmitsAt
      (Model.posZero binary32) ([] : List (List (Model binary32 × Model binary32)))
      (Model.posZero binary32) :=
  NumRule.admitsAt_ftz_false_false_iff.2 (.ofExact trivial (.leaf trivial
    ⟨Model.isFinite_posZero _, .nearest, List.mem_singleton_self _,
      by rw [ftz_noFlush_chain_zero, Model.toReal_posZero, Model.roundAt_zero]⟩))

/-- `NumRule.admitsAt_ftz_false_false_iff` at `fdpa hopperRow`: flushing nothing admits exactly
the chain's word. -/
example (c w : Model hopperRow.out) (Bs : List (List (Model binary16 × Model binary16)))
    (tiny : Tininess) :
    (NumRule.ftz false false tiny (.fdpa hopperRow) : NumRule hopperRow.out).AdmitsAt c Bs w ↔
      w = hopperRow.chainWord c Bs :=
  NumRule.admitsAt_ftz_false_false_iff.trans NumRule.admitsAt_fdpa_iff

/-- `NumRule.admitsAt_ftz_false_false_iff` at binary16 `faithful`. -/
example (c w : Model binary16) (Bs : List (List (Model binary16 × Model binary16)))
    (tiny : Tininess) :
    (NumRule.ftz false false tiny .faithful : NumRule binary16).AdmitsAt c Bs w ↔
      (NumRule.faithful : NumRule binary16).AdmitsAt c Bs w :=
  NumRule.admitsAt_ftz_false_false_iff

/-- `NumRule.admitsAt_ftz_iff_of_noFlush` at binary32 `cr .nearest` with an output flush, where the
chain's exact value is not tiny before rounding: the word is the correctly rounded one. -/
example (c w : Model binary32) (Bs : List (List (Model bfloat16 × Model bfloat16)))
    (ht : ¬ Tininess.IsTiny binary32 .beforeRounding .nearest (chainExact c Bs)) :
    (NumRule.ftz false true .beforeRounding (.cr .nearest) : NumRule binary32).AdmitsAt c Bs w ↔
      w = Model.roundReal binary32 .nearest (chainExact c Bs) :=
  (NumRule.admitsAt_ftz_iff_of_noFlush fun m hm h => by
    obtain rfl := List.mem_singleton.1 hm; exact ht h.2).trans NumRule.admitsAt_cr_iff

/-- `NumRule.admitsAt_ftz_iff_of_noFlush` at `fdpa hopperRow` with an output flush, where the
chain's exact value is not tiny after rounding: the word is the chain's. -/
example (c w : Model hopperRow.out) (Bs : List (List (Model binary16 × Model binary16)))
    (ht : ¬ Tininess.IsTiny hopperRow.out .afterRounding .nearest (chainExact c Bs)) :
    (NumRule.ftz false true .afterRounding (.fdpa hopperRow) : NumRule hopperRow.out).AdmitsAt c Bs
      w ↔ w = hopperRow.chainWord c Bs :=
  (NumRule.admitsAt_ftz_iff_of_noFlush fun m hm h => by
    obtain rfl := List.mem_singleton.1 hm; exact ht h.2).trans NumRule.admitsAt_fdpa_iff

/-- `NumRule.exists_atMode_of_admitsIf` at binary16 `faithful`, a rule with two modes. -/
example (x : ℝ) (w : Model binary16)
    (h : (NumRule.faithful : NumRule binary16).AdmitsOver (.real x) w) :
    ∃ m ∈ (NumRule.faithful : NumRule binary16).tinyModes,
      ((NumRule.faithful : NumRule binary16).atMode m).AdmitsOver (.real x) w :=
  NumRule.exists_atMode_of_admitsIf h

/-- `NumRule.exists_atMode_of_admitsIf` at binary32 `exact`, a rule without modes. -/
example (x : ℝ) (w : Model binary32)
    (h : (NumRule.exact : NumRule binary32).Admits (.real x) w) :
    ∃ m ∈ (NumRule.exact : NumRule binary32).tinyModes,
      ((NumRule.exact : NumRule binary32).atMode m).Admits (.real x) w :=
  NumRule.exists_atMode_of_admitsIf h

/-! ## The release-wide check of the module

GPUCoreTest/Release.lean's `#lint_release GPUCore` checks the module with the rest of
the release scope; this checks it alone. No declaration of the module has a stratum or
`@[stated_text]`, and no theorem of it reaches a clause, so none is checked. -/

/-- info: lint_release: 1 module (GPUCore.Num.Admit), 70 declarations, 0 checked, no violation -/
#guard_msgs in
#lint_release GPUCore.Num.Admit

end GPUCore.Tests.Num.Admit
