module

public import GPUCoreTest.Lint
import all GPUCoreTest.Lint

/-!
# A mark survives a split; a codomain read at a proof

Regressions of the shared check `jointGoalsIn` of GPUCore/LintWalk.lean (its helper `jointMark`),
read by rule R6 (`aboutWitnessesIn`), continuing GPUCoreTest/LintJoint.lean (whose `p10_`
fixtures pin audit 148 H5's derived codomains).

Audit 149 H4: round 149 marked the codomain of an implication read through its domain
`lintJointDerived`, so a derived goal that stays deferred is a fact for a later negation or
implication (`jointFacts`), but when the search split a goal (a one-constructor structure into
its fields, an indexed family's constructor, each constructor of a choice) each part kept only
the mark `lintJointObligation`, not `lintJointDerived`. With `a : A X`,
`b : A X → (B X → Q X) ∧ True`, `k : (B X → Q X) → R X` and `n : ¬ R X` (false: `n (k (b a).1)`)
the field `B X → Q X` of the derived conjunction was deferred and no fact, so `k` was deferred
(its domain not shown to hold, and its codomain `R X` no `False`), and so was `n`, all passing.
Now each part the search makes of a goal carries every mark of the goal (`jointMark`), so `k` is
read through the derived field to `R X`, and `n` through that to `False`. The `p11_` fixtures are
the review's premise list (`p11_and`), its reverse (`p11_andr`), under an existential and its
reverse (`p11_ex`, `p11_exr`), the derived goal a structure other than `And` (`p11_st`, `PairJ`),
an `Exists` (`p11_exists`), a choice with both constructors the derived field (`p11_or`) or two
derived fields each read through to `R X` (`p11_orc`), an indexed family at its constructor
(`p11_ind`, `WrapI`), a nested conjunction with the field at depth one (`p11_nest`) or two
(`p11_deep`), the field used by a negation directly (`p11_neg`) or under the guard `A X`
(`p11_negg`), and through a chain of two implications (`p11_chain`); no choice of the predicates
and `X` satisfies them (`p11_refuted`). The controls `q11_` (satisfiable, `q11_hold`): the
review's list without the negation (`q11_non`), with the negation at another predicate
(`q11_other`, and under an existential, `q11_ex`), without the fact `a` (`q11_noa`), a split
structure whose field is used consistently (`q11_st`), and a choice whose other constructor is
consistent (`q11_or`); all six are accepted. At the base 0d1ae7b8 `#lint_strata` accepted every
`p11_` fixture but `p11_neg` and `p11_negg` (rejected there too: the field's negation is read
directly), and accepted every `q11_` control. The base verdicts: the witness
scratch/s150/b/verify/h4.lean (this module's fixtures, in the namespace `S150B`, named `h_` and
`k_`), committed in this repository, run at 0d1ae7b8 and at the fix; only its logs,
logs/s150/b/h4-base2.log and logs/s150/b/h4-tip1.log, are in the campaign root.

Audit 150 H5: until round 151 the search declined a codomain that depends on a proof of its
domain (`through` read a dependent codomain for an obligation only). With `a : A X`,
`b : (h : A X) → (B X → Q X) ∧ (h = h)`, `k : (B X → Q X) → R X` and `n : ¬ R X` (false:
`n (k (b a).1)`) `b` was declined, and `k` and `n` were deferred, all passing. Now a codomain
whose domain is a proposition (`isProposition`) is read at a new local of the domain once the
domain is shown to hold or is given (every two proofs of a proposition are definitionally
equal), whatever the goal, every mark kept. The `p12_` fixtures are the review's list
(`p12_dep`), its reverse (`p12_depr`), the proof in the left field (`p12_depl`) or under a local
predicate (`p12_dept`, `T X h`), the derived field and the later implication both taking a proof
(`p12_depk`), the domain derived from a premise (`p12_derived`, `a' : C X`, `c : C X → A X`),
under an existential and its reverse (`p12_depex`, `p12_depexr`), and the field's negation read
directly (`p12_depneg`); no choice of the predicates and `X` satisfies them (`p12_refuted`). The
controls `q12_` (satisfiable, `q12_hold`): the review's list without `a` (`q12_nodom`: a dependent
domain that no premise supplies is deferred, as a domain that the codomain does not depend on is;
true at `A := False`), with `m : R X` for `n` (`q12_dep`), with the negation at another predicate
(`q12_other`, and under an existential, `q12_ex`), and `p12_depk`'s pair used consistently
(`q12_depk`); all five are accepted. At the base ebc492d9 `#lint_strata` accepted `p12_dep`,
`p12_depr`, `p12_depl`, `p12_dept`, `p12_depk` and `p12_derived`, rejected the other three
`p12_` fixtures, and accepted every `q12_` control but `q12_ex` (a conservative rejection there).
A data domain (`Unit`, `ℕ`) is not read so: a premise `(u : Unit) → (B X → Q X) ∧ (u = u)` is
rejected alone, as at the base. The base verdicts: the witness scratch/s151/b/verify/h5.lean
(this module's fixtures and data-domain cases, in the namespace `S151B`, named `h_` and `k_`),
committed in this repository, run at ebc492d9 and at the fix; only its logs,
logs/s151/b/h5-base3.log and logs/s151/b/h5-tip1.log, are in the campaign root. -/

public section

namespace GPUCore.Tests.LintJoint2

open GPUCore GPUCore.Tests.Lint GPUCore.Tests.Footprint

/-- A two-field proposition structure other than `And`. -/
structure PairJ (a b : Prop) : Prop where
  /-- The left field. -/
  l : a
  /-- The right field. -/
  r : b

set_option inductive.autoPromoteIndices false in
/-- An indexed family with one constructor at index `0`, its one field the parameter. -/
inductive WrapI (a : Prop) : ℕ → Prop
  | mk : a → WrapI a 0

/-- A companion of rule R3 in this module: a hang with no premise. -/
@[stratum L]
theorem l_comp : Hangs (earlyAt (0 : ℕ)) famSpec famPM := l_hangs_early 0

/-- The review's premise list. -/
@[stratum L] theorem p11_and (A B Q R : famSpace.Exec () → Prop) (X : famSpace.Exec ()) (_a : A X)
    (_b : A X → (B X → Q X) ∧ True) (_k : (B X → Q X) → R X) (_n : ¬ R X) :
    Hangs (earlyAt (A, B, Q, R)) famSpec famPM := l_hangs_early 0
/-- The review's premise list, the hypotheses reversed. -/
@[stratum L] theorem p11_andr (A B Q R : famSpace.Exec () → Prop) (X : famSpace.Exec ())
    (_n : ¬ R X) (_k : (B X → Q X) → R X) (_b : A X → (B X → Q X) ∧ True) (_a : A X) :
    Hangs (earlyAt (A, B, Q, R)) famSpec famPM := l_hangs_early 0
/-- The review's premise list under an existential. -/
@[stratum L] theorem p11_ex (A : famSpace.Exec () → ℕ → Prop) (B Q R : famSpace.Exec () → Prop)
    (X : famSpace.Exec ())
    (_h : ∃ n : ℕ, A X n ∧ (A X n → (B X → Q X) ∧ True) ∧ ((B X → Q X) → R X) ∧ ¬ R X) :
    Hangs (earlyAt (A, B, Q, R)) famSpec famPM := l_hangs_early 0
/-- The review's premise list under an existential, the conjuncts reversed. -/
@[stratum L] theorem p11_exr (A : famSpace.Exec () → ℕ → Prop) (B Q R : famSpace.Exec () → Prop)
    (X : famSpace.Exec ())
    (_h : ∃ n : ℕ, ¬ R X ∧ ((B X → Q X) → R X) ∧ (A X n → (B X → Q X) ∧ True) ∧ A X n) :
    Hangs (earlyAt (A, B, Q, R)) famSpec famPM := l_hangs_early 0
/-- The derived goal a one-constructor structure other than `And`: `PairJ (B X → Q X) True`. -/
@[stratum L] theorem p11_st (A B Q R : famSpace.Exec () → Prop) (X : famSpace.Exec ()) (_a : A X)
    (_b : A X → PairJ (B X → Q X) True) (_k : (B X → Q X) → R X) (_n : ¬ R X) :
    Hangs (earlyAt (A, B, Q, R)) famSpec famPM := l_hangs_early 0
/-- The derived goal an `Exists`: `∃ _ : B X → Q X, True`. -/
@[stratum L] theorem p11_exists (A B Q R : famSpace.Exec () → Prop) (X : famSpace.Exec ())
    (_a : A X) (_b : A X → ∃ _ : B X → Q X, True) (_k : (B X → Q X) → R X) (_n : ¬ R X) :
    Hangs (earlyAt (A, B, Q, R)) famSpec famPM := l_hangs_early 0
/-- The derived goal a choice, both constructors the derived field: `(B X → Q X) ∨ (B X → Q X)`. -/
@[stratum L] theorem p11_or (A B Q R : famSpace.Exec () → Prop) (X : famSpace.Exec ()) (_a : A X)
    (_b : A X → (B X → Q X) ∨ (B X → Q X)) (_k : (B X → Q X) → R X) (_n : ¬ R X) :
    Hangs (earlyAt (A, B, Q, R)) famSpec famPM := l_hangs_early 0
/-- The derived goal a choice of two derived fields, each read through to `R X`:
`(B X → Q X) ∨ (C X → D X)`, `k : (B X → Q X) → R X`, `e : (C X → D X) → R X`, `n : ¬ R X`. -/
@[stratum L] theorem p11_orc (A B C D Q R : famSpace.Exec () → Prop) (X : famSpace.Exec ())
    (_a : A X) (_b : A X → (B X → Q X) ∨ (C X → D X)) (_k : (B X → Q X) → R X)
    (_e : (C X → D X) → R X) (_n : ¬ R X) :
    Hangs (earlyAt (A, B, C, D, Q, R)) famSpec famPM := l_hangs_early 0
/-- The derived goal an indexed family at its constructor: `WrapI (B X → Q X) 0`. -/
@[stratum L] theorem p11_ind (A B Q R : famSpace.Exec () → Prop) (X : famSpace.Exec ()) (_a : A X)
    (_b : A X → WrapI (B X → Q X) 0) (_k : (B X → Q X) → R X) (_n : ¬ R X) :
    Hangs (earlyAt (A, B, Q, R)) famSpec famPM := l_hangs_early 0
/-- A nested conjunction, the derived field at depth one: `(B X → Q X) ∧ (C X ∧ True)`. -/
@[stratum L] theorem p11_nest (A B C Q R : famSpace.Exec () → Prop) (X : famSpace.Exec ())
    (_a : A X) (_b : A X → (B X → Q X) ∧ (C X ∧ True)) (_k : (B X → Q X) → R X) (_n : ¬ R X) :
    Hangs (earlyAt (A, B, C, Q, R)) famSpec famPM := l_hangs_early 0
/-- A nested conjunction, the derived field at depth two: `C X ∧ ((B X → Q X) ∧ True)`. -/
@[stratum L] theorem p11_deep (A B C Q R : famSpace.Exec () → Prop) (X : famSpace.Exec ())
    (_a : A X) (_b : A X → C X ∧ ((B X → Q X) ∧ True)) (_k : (B X → Q X) → R X) (_n : ¬ R X) :
    Hangs (earlyAt (A, B, C, Q, R)) famSpec famPM := l_hangs_early 0
/-- The derived field used by a negation directly: `n : ¬ (B X → Q X)` (rejected at the base). -/
@[stratum L] theorem p11_neg (A B Q : famSpace.Exec () → Prop) (X : famSpace.Exec ()) (_a : A X)
    (_b : A X → (B X → Q X) ∧ True) (_n : ¬ (B X → Q X)) :
    Hangs (earlyAt (A, B, Q)) famSpec famPM := l_hangs_early 0
/-- The derived field used by a guarded negation: `n : A X → ¬ (B X → Q X)` (rejected at the
base). -/
@[stratum L] theorem p11_negg (A B Q : famSpace.Exec () → Prop) (X : famSpace.Exec ()) (_a : A X)
    (_b : A X → (B X → Q X) ∧ True) (_n : A X → ¬ (B X → Q X)) :
    Hangs (earlyAt (A, B, Q)) famSpec famPM := l_hangs_early 0
/-- The derived field through a chain of two implications: `k : (B X → Q X) → C X`,
`e : C X → R X`, `n : ¬ R X`. -/
@[stratum L] theorem p11_chain (A B C Q R : famSpace.Exec () → Prop) (X : famSpace.Exec ())
    (_a : A X) (_b : A X → (B X → Q X) ∧ True) (_k : (B X → Q X) → C X) (_e : C X → R X)
    (_n : ¬ R X) :
    Hangs (earlyAt (A, B, C, Q, R)) famSpec famPM := l_hangs_early 0
/-- Control: the review's list without the negation `n`. -/
@[stratum L] theorem q11_non (A B Q R : famSpace.Exec () → Prop) (X : famSpace.Exec ()) (_a : A X)
    (_b : A X → (B X → Q X) ∧ True) (_k : (B X → Q X) → R X) :
    Hangs (earlyAt (A, B, Q, R)) famSpec famPM := l_hangs_early 0
/-- Control: the review's list with `¬ R' X` for `¬ R X`. -/
@[stratum L] theorem q11_other (A B Q R R' : famSpace.Exec () → Prop) (X : famSpace.Exec ())
    (_a : A X) (_b : A X → (B X → Q X) ∧ True) (_k : (B X → Q X) → R X) (_n : ¬ R' X) :
    Hangs (earlyAt (A, B, Q, R, R')) famSpec famPM := l_hangs_early 0
/-- Control: the review's list without the fact `a : A X` (true at `A := False`). -/
@[stratum L] theorem q11_noa (A B Q R : famSpace.Exec () → Prop) (X : famSpace.Exec ())
    (_b : A X → (B X → Q X) ∧ True) (_k : (B X → Q X) → R X) (_n : ¬ R X) :
    Hangs (earlyAt (A, B, Q, R)) famSpec famPM := l_hangs_early 0
/-- Control: a derived structure split, its field used consistently: `m : R X` for `n : ¬ R X`. -/
@[stratum L] theorem q11_st (A B Q R : famSpace.Exec () → Prop) (X : famSpace.Exec ()) (_a : A X)
    (_b : A X → PairJ (B X → Q X) True) (_k : (B X → Q X) → R X) (_m : R X) :
    Hangs (earlyAt (A, B, Q, R)) famSpec famPM := l_hangs_early 0
/-- Control: a choice whose other constructor is consistent: `(B X → Q X) ∨ C X`, `n : ¬ R X`. -/
@[stratum L] theorem q11_or (A B C Q R : famSpace.Exec () → Prop) (X : famSpace.Exec ()) (_a : A X)
    (_b : A X → (B X → Q X) ∨ C X) (_k : (B X → Q X) → R X) (_n : ¬ R X) :
    Hangs (earlyAt (A, B, C, Q, R)) famSpec famPM := l_hangs_early 0
/-- Control: the negation at another predicate, under an existential:
`∃ n, A X n ∧ (A X n → (B X → Q X) ∧ True) ∧ ((B X → Q X) → R X) ∧ ¬ R' X`. -/
@[stratum L] theorem q11_ex (A : famSpace.Exec () → ℕ → Prop) (B Q R R' : famSpace.Exec () → Prop)
    (X : famSpace.Exec ())
    (_h : ∃ n : ℕ, A X n ∧ (A X n → (B X → Q X) ∧ True) ∧ ((B X → Q X) → R X) ∧ ¬ R' X) :
    Hangs (earlyAt (A, B, Q, R, R')) famSpec famPM := l_hangs_early 0

/-- Each `p11_` premise list is false at every choice of the predicates and `X`: apply the
negation to the later implication's value at the derived field (`n (k (b a).1)`, through each
constructor of a choice, or through the chain `n (e (k (b a).1))`), or to the field itself
(`n (b a).1`, `n a (b a).1`). -/
theorem p11_refuted (A B C D Q R : famSpace.Exec () → Prop) (A' : famSpace.Exec () → ℕ → Prop)
    (X : famSpace.Exec ()) :
    (A X → (A X → (B X → Q X) ∧ True) → ((B X → Q X) → R X) → ¬ R X → False) ∧
    (¬ R X → ((B X → Q X) → R X) → (A X → (B X → Q X) ∧ True) → A X → False) ∧
    ((∃ n : ℕ, A' X n ∧ (A' X n → (B X → Q X) ∧ True) ∧ ((B X → Q X) → R X) ∧ ¬ R X) → False) ∧
    ((∃ n : ℕ, ¬ R X ∧ ((B X → Q X) → R X) ∧ (A' X n → (B X → Q X) ∧ True) ∧ A' X n) → False) ∧
    (A X → (A X → PairJ (B X → Q X) True) → ((B X → Q X) → R X) → ¬ R X → False) ∧
    (A X → (A X → ∃ _ : B X → Q X, True) → ((B X → Q X) → R X) → ¬ R X → False) ∧
    (A X → (A X → (B X → Q X) ∨ (B X → Q X)) → ((B X → Q X) → R X) → ¬ R X → False) ∧
    (A X → (A X → (B X → Q X) ∨ (C X → D X)) → ((B X → Q X) → R X) → ((C X → D X) → R X) →
      ¬ R X → False) ∧
    (A X → (A X → WrapI (B X → Q X) 0) → ((B X → Q X) → R X) → ¬ R X → False) ∧
    (A X → (A X → (B X → Q X) ∧ (C X ∧ True)) → ((B X → Q X) → R X) → ¬ R X → False) ∧
    (A X → (A X → C X ∧ ((B X → Q X) ∧ True)) → ((B X → Q X) → R X) → ¬ R X → False) ∧
    (A X → (A X → (B X → Q X) ∧ True) → ¬ (B X → Q X) → False) ∧
    (A X → (A X → (B X → Q X) ∧ True) → (A X → ¬ (B X → Q X)) → False) ∧
    (A X → (A X → (B X → Q X) ∧ True) → ((B X → Q X) → C X) → (C X → R X) → ¬ R X → False) :=
  ⟨fun a b k n => n (k (b a).1), fun n k b a => n (k (b a).1),
    fun ⟨_, a, b, k, n⟩ => n (k (b a).1), fun ⟨_, n, k, b, a⟩ => n (k (b a).1),
    fun a b k n => n (k (b a).l),
    fun a b k n => (b a).elim fun f _ => n (k f),
    fun a b k n => (b a).elim (fun f => n (k f)) (fun f => n (k f)),
    fun a b k e n => (b a).elim (fun f => n (k f)) (fun g => n (e g)),
    fun a b k n => match b a with | .mk f => n (k f),
    fun a b k n => n (k (b a).1), fun a b k n => n (k (b a).2.1),
    fun a b n => n (b a).1, fun a b n => n a (b a).1,
    fun a b k e n => n (e (k (b a).1))⟩

/-- The `q11_` premise lists hold at every `X` at chosen predicates: `A B Q R := True`,
`R' := False` for `q11_non`, `q11_other`, `q11_st` and `q11_ex` (`A' X n := True`, `n := 0`);
`A Q R := False`, `B := True` for `q11_noa`; `A B C := True`, `Q R := False` for `q11_or` (its
right constructor). -/
theorem q11_hold : (∃ (A B Q R R' : famSpace.Exec () → Prop) (A' : famSpace.Exec () → ℕ → Prop),
    ∀ X : famSpace.Exec (),
    (A X ∧ (A X → (B X → Q X) ∧ True) ∧ ((B X → Q X) → R X)) ∧
    (A X ∧ (A X → (B X → Q X) ∧ True) ∧ ((B X → Q X) → R X) ∧ ¬ R' X) ∧
    (A X ∧ (A X → PairJ (B X → Q X) True) ∧ ((B X → Q X) → R X) ∧ R X) ∧
    (∃ n : ℕ, A' X n ∧ (A' X n → (B X → Q X) ∧ True) ∧ ((B X → Q X) → R X) ∧ ¬ R' X)) ∧
    (∃ (A B Q R : famSpace.Exec () → Prop), ∀ X : famSpace.Exec (),
      (A X → (B X → Q X) ∧ True) ∧ ((B X → Q X) → R X) ∧ ¬ R X) ∧
    (∃ (A B C Q R : famSpace.Exec () → Prop), ∀ X : famSpace.Exec (),
      A X ∧ (A X → (B X → Q X) ∨ C X) ∧ ((B X → Q X) → R X) ∧ ¬ R X) :=
  ⟨⟨fun _ => True, fun _ => True, fun _ => True, fun _ => True, fun _ => False,
      fun _ _ => True, fun _ =>
      ⟨⟨trivial, fun _ => ⟨fun _ => trivial, trivial⟩, fun _ => trivial⟩,
        ⟨trivial, fun _ => ⟨fun _ => trivial, trivial⟩, fun _ => trivial, id⟩,
        ⟨trivial, fun _ => ⟨fun _ => trivial, trivial⟩, fun _ => trivial, trivial⟩,
        ⟨0, trivial, fun _ => ⟨fun _ => trivial, trivial⟩, fun _ => trivial, id⟩⟩⟩,
    ⟨fun _ => False, fun _ => True, fun _ => False, fun _ => False, fun _ =>
      ⟨fun a => a.elim, fun f => f trivial, id⟩⟩,
    ⟨fun _ => True, fun _ => True, fun _ => True, fun _ => False, fun _ => False, fun _ =>
      ⟨trivial, fun _ => .inr trivial, fun f => f trivial, id⟩⟩⟩

-- R6's verdict on each audit 149 H4 fixture (each error cut before the premise's text)
/--
info: R6: GPUCore.Tests.LintJoint2.p11_and is @[stratum L], concludes with a hang and takes the hypotheses _a
---
info: R6: GPUCore.Tests.LintJoint2.p11_andr is @[stratum L], concludes with a hang and takes the hypotheses _n
---
info: R6: GPUCore.Tests.LintJoint2.p11_ex is @[stratum L], concludes with a hang and takes the hypothesis _h
---
info: R6: GPUCore.Tests.LintJoint2.p11_exr is @[stratum L], concludes with a hang and takes the hypothesis _h
---
info: R6: GPUCore.Tests.LintJoint2.p11_st is @[stratum L], concludes with a hang and takes the hypotheses _a
---
info: R6: GPUCore.Tests.LintJoint2.p11_exists is @[stratum L], concludes with a hang and takes the hypotheses _a
---
info: R6: GPUCore.Tests.LintJoint2.p11_or is @[stratum L], concludes with a hang and takes the hypotheses _a
---
info: R6: GPUCore.Tests.LintJoint2.p11_orc is @[stratum L], concludes with a hang and takes the hypotheses _a
---
info: R6: GPUCore.Tests.LintJoint2.p11_ind is @[stratum L], concludes with a hang and takes the hypotheses _a
---
info: R6: GPUCore.Tests.LintJoint2.p11_nest is @[stratum L], concludes with a hang and takes the hypotheses _a
---
info: R6: GPUCore.Tests.LintJoint2.p11_deep is @[stratum L], concludes with a hang and takes the hypotheses _a
---
info: R6: GPUCore.Tests.LintJoint2.p11_neg is @[stratum L], concludes with a hang and takes the hypothesis _n
---
info: R6: GPUCore.Tests.LintJoint2.p11_negg is @[stratum L], concludes with a hang and takes the hypotheses _a
---
info: R6: GPUCore.Tests.LintJoint2.p11_chain is @[stratum L], concludes with a hang and takes the hypotheses _a
---
info: GPUCore.Tests.LintJoint2.q11_non: no violation
---
info: GPUCore.Tests.LintJoint2.q11_other: no violation
---
info: GPUCore.Tests.LintJoint2.q11_noa: no violation
---
info: GPUCore.Tests.LintJoint2.q11_st: no violation
---
info: GPUCore.Tests.LintJoint2.q11_or: no violation
---
info: GPUCore.Tests.LintJoint2.q11_ex: no violation
-/
#guard_msgs in
#eval show Lean.Elab.Command.CommandElabM Unit from do
  for n in [``p11_and, ``p11_andr, ``p11_ex, ``p11_exr, ``p11_st, ``p11_exists, ``p11_or,
      ``p11_orc, ``p11_ind, ``p11_nest, ``p11_deep, ``p11_neg, ``p11_negg, ``p11_chain, ``q11_non,
      ``q11_other, ``q11_noa, ``q11_st, ``q11_or, ``q11_ex] do
    let saved := (← get).messages
    modify fun s => { s with messages := {} }
    Lean.Elab.Command.elabCommand (← `(#lint_strata $(Lean.mkIdent n)))
    let msgs := (← get).messages.toList
    modify fun s => { s with messages := saved }
    let errs ← (msgs.filter (·.severity == .error)).mapM fun m => m.data.toString
    if errs.isEmpty then Lean.logInfo m!"{n}: no violation"
    for e in errs do Lean.logInfo m!"{(e.splitOn " : ").head!}"

/-- The review's premise list: `b`'s codomain depends on the proof `h` of `A X`. -/
@[stratum L] theorem p12_dep (A B Q R : famSpace.Exec () → Prop) (X : famSpace.Exec ()) (_a : A X)
    (_b : (h : A X) → (B X → Q X) ∧ (h = h)) (_k : (B X → Q X) → R X) (_n : ¬ R X) :
    Hangs (earlyAt (A, B, Q, R)) famSpec famPM := l_hangs_early 0
/-- The review's premise list, the hypotheses reversed. -/
@[stratum L] theorem p12_depr (A B Q R : famSpace.Exec () → Prop) (X : famSpace.Exec ())
    (_n : ¬ R X) (_k : (B X → Q X) → R X) (_b : (h : A X) → (B X → Q X) ∧ (h = h)) (_a : A X) :
    Hangs (earlyAt (A, B, Q, R)) famSpec famPM := l_hangs_early 0
/-- The proof used in the left field: `(h = h) ∧ (B X → Q X)`. -/
@[stratum L] theorem p12_depl (A B Q R : famSpace.Exec () → Prop) (X : famSpace.Exec ())
    (_a : A X) (_b : (h : A X) → (h = h) ∧ (B X → Q X)) (_k : (B X → Q X) → R X) (_n : ¬ R X) :
    Hangs (earlyAt (A, B, Q, R)) famSpec famPM := l_hangs_early 0
/-- The proof used through a local predicate of it: `(B X → Q X) ∧ T X h`. -/
@[stratum L] theorem p12_dept (A B Q R : famSpace.Exec () → Prop) (T : ∀ X, A X → Prop)
    (X : famSpace.Exec ()) (_a : A X) (_b : (h : A X) → (B X → Q X) ∧ T X h)
    (_k : (B X → Q X) → R X) (_n : ¬ R X) :
    Hangs (earlyAt (A, B, Q, R, T)) famSpec famPM := l_hangs_early 0
/-- The derived field itself mentions the proof, and so does the later implication's domain:
`b : (h : A X) → (T X h → Q X) ∧ True`, `k : (h : A X) → (T X h → Q X) → R X`. -/
@[stratum L] theorem p12_depk (A Q R : famSpace.Exec () → Prop) (T : ∀ X, A X → Prop)
    (X : famSpace.Exec ()) (_a : A X) (_b : (h : A X) → (T X h → Q X) ∧ True)
    (_k : (h : A X) → (T X h → Q X) → R X) (_n : ¬ R X) :
    Hangs (earlyAt (A, Q, R, T)) famSpec famPM := l_hangs_early 0
/-- The domain held by a premise that is itself derived: `a' : C X`, `c : C X → A X`. -/
@[stratum L] theorem p12_derived (A B C Q R : famSpace.Exec () → Prop) (X : famSpace.Exec ())
    (_a' : C X) (_c : C X → A X) (_b : (h : A X) → (B X → Q X) ∧ (h = h))
    (_k : (B X → Q X) → R X) (_n : ¬ R X) :
    Hangs (earlyAt (A, B, C, Q, R)) famSpec famPM := l_hangs_early 0
/-- The review's premise list under an existential (rejected at the base). -/
@[stratum L] theorem p12_depex (A : famSpace.Exec () → ℕ → Prop) (B Q R : famSpace.Exec () → Prop)
    (X : famSpace.Exec ())
    (_h : ∃ n : ℕ, A X n ∧ ((h : A X n) → (B X → Q X) ∧ (h = h)) ∧ ((B X → Q X) → R X) ∧ ¬ R X) :
    Hangs (earlyAt (A, B, Q, R)) famSpec famPM := l_hangs_early 0
/-- The review's premise list under an existential, the conjuncts reversed (rejected at the
base). -/
@[stratum L] theorem p12_depexr (A : famSpace.Exec () → ℕ → Prop)
    (B Q R : famSpace.Exec () → Prop) (X : famSpace.Exec ())
    (_h : ∃ n : ℕ, ¬ R X ∧ ((B X → Q X) → R X) ∧ ((h : A X n) → (B X → Q X) ∧ (h = h)) ∧ A X n) :
    Hangs (earlyAt (A, B, Q, R)) famSpec famPM := l_hangs_early 0
/-- The field's negation read directly: `n : ¬ (B X → Q X)` (rejected at the base). -/
@[stratum L] theorem p12_depneg (A B Q : famSpace.Exec () → Prop) (X : famSpace.Exec ())
    (_a : A X) (_b : (h : A X) → (B X → Q X) ∧ (h = h)) (_n : ¬ (B X → Q X)) :
    Hangs (earlyAt (A, B, Q)) famSpec famPM := l_hangs_early 0
/-- Control: the review's list without `a` (a dependent domain that no premise supplies; true at
`A := False`). -/
@[stratum L] theorem q12_nodom (A B Q R : famSpace.Exec () → Prop) (X : famSpace.Exec ())
    (_b : (h : A X) → (B X → Q X) ∧ (h = h)) (_k : (B X → Q X) → R X) (_n : ¬ R X) :
    Hangs (earlyAt (A, B, Q, R)) famSpec famPM := l_hangs_early 0
/-- Control: the domain supplied, the field used consistently: `m : R X` for `n : ¬ R X`. -/
@[stratum L] theorem q12_dep (A B Q R : famSpace.Exec () → Prop) (X : famSpace.Exec ()) (_a : A X)
    (_b : (h : A X) → (B X → Q X) ∧ (h = h)) (_k : (B X → Q X) → R X) (_m : R X) :
    Hangs (earlyAt (A, B, Q, R)) famSpec famPM := l_hangs_early 0
/-- Control: the domain supplied, the negation at another predicate: `n : ¬ R' X`. -/
@[stratum L] theorem q12_other (A B Q R R' : famSpace.Exec () → Prop) (X : famSpace.Exec ())
    (_a : A X) (_b : (h : A X) → (B X → Q X) ∧ (h = h)) (_k : (B X → Q X) → R X)
    (_n : ¬ R' X) :
    Hangs (earlyAt (A, B, Q, R, R')) famSpec famPM := l_hangs_early 0
/-- Control: the proof through a local predicate, the dependent implication used consistently:
`b : (h : A X) → (T X h → Q X) ∧ True`, `k : (h : A X) → (T X h → Q X) → R X`, `m : R X`. -/
@[stratum L] theorem q12_depk (A Q R : famSpace.Exec () → Prop) (T : ∀ X, A X → Prop)
    (X : famSpace.Exec ()) (_a : A X) (_b : (h : A X) → (T X h → Q X) ∧ True)
    (_k : (h : A X) → (T X h → Q X) → R X) (_m : R X) :
    Hangs (earlyAt (A, Q, R, T)) famSpec famPM := l_hangs_early 0
/-- Control: under an existential, the negation at another predicate (rejected at the base). -/
@[stratum L] theorem q12_ex (A : famSpace.Exec () → ℕ → Prop) (B Q R R' : famSpace.Exec () → Prop)
    (X : famSpace.Exec ())
    (_h : ∃ n : ℕ, A X n ∧ ((h : A X n) → (B X → Q X) ∧ (h = h)) ∧ ((B X → Q X) → R X) ∧ ¬ R' X) :
    Hangs (earlyAt (A, B, Q, R, R')) famSpec famPM := l_hangs_early 0

/-- Each `p12_` premise list is false at every choice of the predicates and `X`: apply the
negation to the later implication's value at the field of `b` at the supplied proof
(`n (k (b a).1)`, `n (k a (b a).1)` when `k` takes a proof too, `n (k (b (c a')).1)` through the
derived domain), or to the field itself (`n (b a).1`). -/
theorem p12_refuted (A B C Q R : famSpace.Exec () → Prop) (A' : famSpace.Exec () → ℕ → Prop)
    (T : ∀ X, A X → Prop) (X : famSpace.Exec ()) :
    (A X → ((h : A X) → (B X → Q X) ∧ (h = h)) → ((B X → Q X) → R X) → ¬ R X → False) ∧
    (¬ R X → ((B X → Q X) → R X) → ((h : A X) → (B X → Q X) ∧ (h = h)) → A X → False) ∧
    (A X → ((h : A X) → (h = h) ∧ (B X → Q X)) → ((B X → Q X) → R X) → ¬ R X → False) ∧
    (A X → ((h : A X) → (B X → Q X) ∧ T X h) → ((B X → Q X) → R X) → ¬ R X → False) ∧
    (A X → ((h : A X) → (T X h → Q X) ∧ True) → ((h : A X) → (T X h → Q X) → R X) → ¬ R X →
      False) ∧
    (C X → (C X → A X) → ((h : A X) → (B X → Q X) ∧ (h = h)) → ((B X → Q X) → R X) → ¬ R X →
      False) ∧
    ((∃ n : ℕ, A' X n ∧ ((h : A' X n) → (B X → Q X) ∧ (h = h)) ∧ ((B X → Q X) → R X) ∧
      ¬ R X) → False) ∧
    ((∃ n : ℕ, ¬ R X ∧ ((B X → Q X) → R X) ∧ ((h : A' X n) → (B X → Q X) ∧ (h = h)) ∧
      A' X n) → False) ∧
    (A X → ((h : A X) → (B X → Q X) ∧ (h = h)) → ¬ (B X → Q X) → False) :=
  ⟨fun a b k n => n (k (b a).1), fun n k b a => n (k (b a).1),
    fun a b k n => n (k (b a).2), fun a b k n => n (k (b a).1),
    fun a b k n => n (k a (b a).1), fun a' c b k n => n (k (b (c a')).1),
    fun ⟨_, a, b, k, n⟩ => n (k (b a).1), fun ⟨_, n, k, b, a⟩ => n (k (b a).1),
    fun a b n => n (b a).1⟩

/-- The `q12_` premise lists hold at every `X` at chosen predicates: `A Q R := False`,
`B := True` for `q12_nodom`; `A B Q R T := True`, `R' := False` for the others (`A' X n := True`,
`n := 0`). -/
theorem q12_hold :
    (∃ (A B Q R : famSpace.Exec () → Prop), ∀ X : famSpace.Exec (),
      ((h : A X) → (B X → Q X) ∧ (h = h)) ∧ ((B X → Q X) → R X) ∧ ¬ R X) ∧
    (∃ (A B Q R R' : famSpace.Exec () → Prop) (A' : famSpace.Exec () → ℕ → Prop)
      (T : ∀ X, A X → Prop), ∀ X : famSpace.Exec (),
      (A X ∧ ((h : A X) → (B X → Q X) ∧ (h = h)) ∧ ((B X → Q X) → R X) ∧ R X) ∧
      (A X ∧ ((h : A X) → (B X → Q X) ∧ (h = h)) ∧ ((B X → Q X) → R X) ∧ ¬ R' X) ∧
      (A X ∧ ((h : A X) → (T X h → Q X) ∧ True) ∧ ((h : A X) → (T X h → Q X) → R X) ∧ R X) ∧
      (∃ n : ℕ, A' X n ∧ ((h : A' X n) → (B X → Q X) ∧ (h = h)) ∧ ((B X → Q X) → R X) ∧
        ¬ R' X)) :=
  ⟨⟨fun _ => False, fun _ => True, fun _ => False, fun _ => False, fun _ =>
      ⟨fun a => a.elim, fun f => f trivial, id⟩⟩,
    ⟨fun _ => True, fun _ => True, fun _ => True, fun _ => True, fun _ => False,
      fun _ _ => True, fun _ _ => True, fun _ =>
      ⟨⟨trivial, fun _ => ⟨fun _ => trivial, rfl⟩, fun _ => trivial, trivial⟩,
        ⟨trivial, fun _ => ⟨fun _ => trivial, rfl⟩, fun _ => trivial, id⟩,
        ⟨trivial, fun _ => ⟨fun _ => trivial, trivial⟩, fun _ _ => trivial, trivial⟩,
        ⟨0, trivial, fun _ => ⟨fun _ => trivial, rfl⟩, fun _ => trivial, id⟩⟩⟩⟩

-- R6's verdict on each audit 150 H5 fixture (each error cut before the premise's text)
/--
info: R6: GPUCore.Tests.LintJoint2.p12_dep is @[stratum L], concludes with a hang and takes the hypotheses _a
---
info: R6: GPUCore.Tests.LintJoint2.p12_depr is @[stratum L], concludes with a hang and takes the hypotheses _n
---
info: R6: GPUCore.Tests.LintJoint2.p12_depl is @[stratum L], concludes with a hang and takes the hypotheses _a
---
info: R6: GPUCore.Tests.LintJoint2.p12_dept is @[stratum L], concludes with a hang and takes the hypotheses _a
---
info: R6: GPUCore.Tests.LintJoint2.p12_depk is @[stratum L], concludes with a hang and takes the hypotheses _a
---
info: R6: GPUCore.Tests.LintJoint2.p12_derived is @[stratum L], concludes with a hang and takes the hypotheses _a'
---
info: R6: GPUCore.Tests.LintJoint2.p12_depex is @[stratum L], concludes with a hang and takes the hypothesis _h
---
info: R6: GPUCore.Tests.LintJoint2.p12_depexr is @[stratum L], concludes with a hang and takes the hypothesis _h
---
info: R6: GPUCore.Tests.LintJoint2.p12_depneg is @[stratum L], concludes with a hang and takes the hypothesis _n
---
info: GPUCore.Tests.LintJoint2.q12_nodom: no violation
---
info: GPUCore.Tests.LintJoint2.q12_dep: no violation
---
info: GPUCore.Tests.LintJoint2.q12_other: no violation
---
info: GPUCore.Tests.LintJoint2.q12_depk: no violation
---
info: GPUCore.Tests.LintJoint2.q12_ex: no violation
-/
#guard_msgs in
#eval show Lean.Elab.Command.CommandElabM Unit from do
  for n in [``p12_dep, ``p12_depr, ``p12_depl, ``p12_dept, ``p12_depk, ``p12_derived,
      ``p12_depex, ``p12_depexr, ``p12_depneg, ``q12_nodom, ``q12_dep, ``q12_other, ``q12_depk,
      ``q12_ex] do
    let saved := (← get).messages
    modify fun s => { s with messages := {} }
    Lean.Elab.Command.elabCommand (← `(#lint_strata $(Lean.mkIdent n)))
    let msgs := (← get).messages.toList
    modify fun s => { s with messages := saved }
    let errs ← (msgs.filter (·.severity == .error)).mapM fun m => m.data.toString
    if errs.isEmpty then Lean.logInfo m!"{n}: no violation"
    for e in errs do Lean.logInfo m!"{(e.splitOn " : ").head!}"

end GPUCore.Tests.LintJoint2

end
