module

public import GPUCoreTest.Lint
import all GPUCoreTest.Lint

/-!
# Definitionally equal premises, a domain split, and a split at no cost

Regressions of the shared check `jointGoals` (`jointGoalsIn`) of GPUCore/LintWalk.lean, read by
rule R6 (`aboutWitnessesIn`, `premisesJointly`), continuing GPUCoreTest/LintJoint3.lean.

Audit 152 H4. `[F, F → Q, ¬ Q]`, which no assignment satisfies, was rejected at the base
(cf435ad8) at `F := (h : D) → Tail D R h` and accepted at `F := D → R`, definitionally equal
(`Tail D R h := R`, reducible): `D → R`, whose domain is not given, was deferred, no fact for the
implication `F → Q`, while its dependent spelling was pending, and a fact. Since round 153 a goal
written as an implication whose domain is a forall that is no negation is matched against the
foralls deferred too (`jointFactsOf`), so the list is not built at either spelling, nor at the two
mixed spellings (`dep_nd`, `nd_dep`), in any of its `6` orders. Separately, the pending function
`(h : D ∧ S) → Tail (D ∧ S) R h` was not read through the separate facts `D` and `S`, so
`[D ∧ S → R, D, S, ¬ R]` was built in all `24` orders at both spellings; `jointGiven` now reads a
conjunction domain through its sides, and it is built in none. The base verdicts were measured
with scratch/s153/b/verify/h4m1.lean (the campaign root's logs/s153/b/h4m1-base.log): `dep` `0`
of `6` built, `nd` `6` of `6`, every conjunction list `24` of `24`, every control built.

At the outer lint, every `p14_` fixture, true of no `X` (`p14_refuted`), is rejected (a fixture of
each shape was accepted at the base, h4m1-base.log's `v14_`), and every `q14_` control, whose
premises hold together (`q14_hold`), is accepted. `r14_neg`, `[¬ A X, ¬ A X → Q X, ¬ Q X]`, is a
residual (R148-H5's), still accepted: a deferred negation is no fact for an implication's domain
that is a negation, since GPUCoreTest/Lint.lean's true `lo_proj` reads its conjunct
`¬ S.killed X` against the field `¬ S.killed X → ThreadFair X ∧ …` of `(cudaStated O).Fair X`, and
reading that field through it rejected `lo_proj` (round 153's first form of `jointFactsOf`, as
round 149's trial); `lo_proj` and `lo_proj_split` are pinned here accepted by R6.

Audit 152 M1. The split of a conjunction that mentions no variable cost a step of fuel, so the
review's variant of GPUCoreTest/LintJoint.lean's `m6_t17`, each `True` as `True ∧ True`
(`m1_p17`), true at every `X` (`m1_hold`), ran out of the outer lint's `16` and was rejected at
the base. It costs nothing now: `m1_p17` is accepted, as is `m1_pe16`, whose `16` conjuncts
`(True ∧ True) ∧ X = X` take the bound's `16` steps, while `m1_pe17`, one step past the bound
(true too: `m1_hold`), is rejected: a fail-closed rejection at the fuel, as for `m6_t17`'s
neighbours.
-/

public section

namespace GPUCore.Tests.LintJoint4

open GPUCore GPUCore.Tests.Lint GPUCore.Tests.Footprint

/-- A reducible tail: `Tail D R h` is `R`, for every proof `h` of `D`. -/
abbrev Tail (D R : Prop) (_ : D) : Prop := R

/-- A companion of rule R3 in this module: a hang with no premise. -/
@[stratum L]
theorem l_comp : Hangs (earlyAt (0 : ℕ)) famSpec famPM := l_hangs_early 0

/-- Every `p14_` list and `r14_neg`'s is **true of no `X`**: at every `A`, `R`, `Q`, `S` and `X`,
each spelling of `[F, F → Q X, ¬ Q X]` (`F` dependent, non-dependent, and the two mixed),
`[(h : A X ∧ S X) → Tail (A X ∧ S X) (R X) h, A X, S X, ¬ R X]`, its non-dependent spelling, and
`[¬ A X, ¬ A X → Q X, ¬ Q X]` imply `False`. -/
theorem p14_refuted (A R Q S : famSpace.Exec () → Prop) (X : famSpace.Exec ()) :
    ((A X → R X) → ((A X → R X) → Q X) → ¬ Q X → False) ∧
    (((h : A X) → Tail (A X) (R X) h) → (((h : A X) → Tail (A X) (R X) h) → Q X) → ¬ Q X →
      False) ∧
    (((h : A X) → Tail (A X) (R X) h) → ((A X → R X) → Q X) → ¬ Q X → False) ∧
    ((A X → R X) → (((h : A X) → Tail (A X) (R X) h) → Q X) → ¬ Q X → False) ∧
    (((h : A X ∧ S X) → Tail (A X ∧ S X) (R X) h) → A X → S X → ¬ R X → False) ∧
    ((A X ∧ S X → R X) → A X → S X → ¬ R X → False) ∧
    (¬ A X → (¬ A X → Q X) → ¬ Q X → False) :=
  ⟨fun f fq nq => nq (fq f), fun f fq nq => nq (fq f), fun f fq nq => nq (fq f),
    fun f fq nq => nq (fq f), fun f d s n => n (f ⟨d, s⟩), fun f d s n => n (f ⟨d, s⟩),
    fun n nq q => q (nq n)⟩

/-- Every `q14_` control's premises **hold together**: for each of `q14_dnon`, `q14_nnon`,
`q14_nother`, `q14_cnon`, `q14_cnos` and `q14_impl` in turn, some predicates make its premises
true at every `X`. -/
theorem q14_hold :
    (∃ (A R Q : famSpace.Exec () → Prop), ∀ X : famSpace.Exec (),
      ((h : A X) → Tail (A X) (R X) h) ∧ (((h : A X) → Tail (A X) (R X) h) → Q X)) ∧
    (∃ (A R Q : famSpace.Exec () → Prop), ∀ X : famSpace.Exec (),
      (A X → R X) ∧ ((A X → R X) → Q X)) ∧
    (∃ (A R Q Q' : famSpace.Exec () → Prop), ∀ X : famSpace.Exec (),
      (A X → R X) ∧ ((A X → R X) → Q X) ∧ ¬ Q' X) ∧
    (∃ (A S R : famSpace.Exec () → Prop), ∀ X : famSpace.Exec (),
      ((h : A X ∧ S X) → Tail (A X ∧ S X) (R X) h) ∧ A X ∧ S X) ∧
    (∃ (A S R : famSpace.Exec () → Prop), ∀ X : famSpace.Exec (),
      ((h : A X ∧ S X) → Tail (A X ∧ S X) (R X) h) ∧ A X ∧ ¬ R X) ∧
    (∃ (A R Q : famSpace.Exec () → Prop), ∀ X : famSpace.Exec (),
      (A X → R X) ∧ ((A X → R X) → Q X) ∧ Q X) :=
  ⟨⟨fun _ => True, fun _ => True, fun _ => True, fun _ => ⟨fun _ => trivial, fun _ => trivial⟩⟩,
    ⟨fun _ => True, fun _ => True, fun _ => True, fun _ => ⟨fun _ => trivial, fun _ => trivial⟩⟩,
    ⟨fun _ => True, fun _ => True, fun _ => True, fun _ => False, fun _ =>
      ⟨fun _ => trivial, fun _ => trivial, id⟩⟩,
    ⟨fun _ => True, fun _ => True, fun _ => True, fun _ => ⟨fun _ => trivial, trivial, trivial⟩⟩,
    ⟨fun _ => True, fun _ => False, fun _ => False, fun _ => ⟨fun h => h.2, trivial, id⟩⟩,
    ⟨fun _ => True, fun _ => True, fun _ => True, fun _ =>
      ⟨fun _ => trivial, fun _ => trivial, trivial⟩⟩⟩

-- the shared check's verdict on each variable-free list in every order (`List.permutations`),
-- `gen := fun _ => false`
/--
info: [F, F → Q, ¬ Q] dep: 6 orders, 0 built
---
info: ctl [F, F → Q] dep: 2 orders, 2 built
---
info: ctl [F, F → Q, ¬ Q'] dep: 6 orders, 6 built
---
info: [F, F → Q, ¬ Q] nd: 6 orders, 0 built
---
info: ctl [F, F → Q] nd: 2 orders, 2 built
---
info: ctl [F, F → Q, ¬ Q'] nd: 6 orders, 6 built
---
info: [F, F → Q, ¬ Q] dep_nd: 6 orders, 0 built
---
info: ctl [F, F → Q] dep_nd: 2 orders, 2 built
---
info: ctl [F, F → Q, ¬ Q'] dep_nd: 6 orders, 6 built
---
info: [F, F → Q, ¬ Q] nd_dep: 6 orders, 0 built
---
info: ctl [F, F → Q] nd_dep: 2 orders, 2 built
---
info: ctl [F, F → Q, ¬ Q'] nd_dep: 6 orders, 6 built
---
info: [D ∧ S → R, D, S, ¬ R] dep: 24 orders, 0 built
---
info: ctl [D ∧ S → R, D, S] dep: 6 orders, 6 built
---
info: ctl [D ∧ S → R, D, S, ¬ R'] dep: 24 orders, 24 built
---
info: ctl [D ∧ S → R, D, ¬ R] dep: 6 orders, 6 built
---
info: [D ∧ S → R, D, S, ¬ R] nd: 24 orders, 0 built
---
info: ctl [D ∧ S → R, D, S] nd: 6 orders, 6 built
---
info: ctl [D ∧ S → R, D, S, ¬ R'] nd: 24 orders, 24 built
---
info: ctl [D ∧ S → R, D, ¬ R] nd: 6 orders, 6 built
-/
#guard_msgs in
open Lean Meta in
#eval show MetaM Unit from do
  withLocalDeclD `D (.sort 0) fun D => withLocalDeclD `R (.sort 0) fun R =>
  withLocalDeclD `R' (.sort 0) fun R' => withLocalDeclD `S (.sort 0) fun S =>
  withLocalDeclD `Q (.sort 0) fun Q => withLocalDeclD `Q' (.sort 0) fun Q' => do
    let fdep := Expr.forallE `h D (mkApp3 (mkConst ``Tail) D R (.bvar 0)) .default
    let fnd := Expr.forallE `h D R .default
    let DS := mkAnd D S
    let cdep := Expr.forallE `h DS (mkApp3 (mkConst ``Tail) DS R (.bvar 0)) .default
    let cnd := Expr.forallE `h DS R .default
    let imp (f : Expr) := Expr.forallE `f f Q .default
    let run (s : String) (gs : List Expr) : MetaM Unit := do
      let vs ← gs.permutations.mapM fun gs =>
        withoutModifyingState <| withNewMCtxDepth <| jointGoals (fun _ => false) 16 #[] #[] gs
      logInfo m!"{s}: {vs.length} orders, {(vs.filter id).length} built"
    for (s, f, g) in [("dep", fdep, fdep), ("nd", fnd, fnd), ("dep_nd", fdep, fnd),
        ("nd_dep", fnd, fdep)] do
      run s!"[F, F → Q, ¬ Q] {s}" [f, imp g, mkNot Q]
      run s!"ctl [F, F → Q] {s}" [f, imp g]
      run s!"ctl [F, F → Q, ¬ Q'] {s}" [f, imp g, mkNot Q']
    for (s, c) in [("dep", cdep), ("nd", cnd)] do
      run s!"[D ∧ S → R, D, S, ¬ R] {s}" [c, D, S, mkNot R]
      run s!"ctl [D ∧ S → R, D, S] {s}" [c, D, S]
      run s!"ctl [D ∧ S → R, D, S, ¬ R'] {s}" [c, D, S, mkNot R']
      run s!"ctl [D ∧ S → R, D, ¬ R] {s}" [c, D, mkNot R]

/-- The review's list at the witness, `F` dependent: `F`, `F → Q X`, `¬ Q X`. -/
@[stratum L] theorem p14_dfin (A R Q : famSpace.Exec () → Prop) (X : famSpace.Exec ())
    (_f : (h : A X) → Tail (A X) (R X) h)
    (_fq : ((h : A X) → Tail (A X) (R X) h) → Q X)
    (_nq : ¬ Q X) :
    Hangs (earlyAt (A, R, Q)) famSpec famPM := l_hangs_early 0
/-- The review's list at the witness, `F` dependent: `F`, `¬ Q X`, `F → Q X`. -/
@[stratum L] theorem p14_dfni (A R Q : famSpace.Exec () → Prop) (X : famSpace.Exec ())
    (_f : (h : A X) → Tail (A X) (R X) h)
    (_nq : ¬ Q X)
    (_fq : ((h : A X) → Tail (A X) (R X) h) → Q X) :
    Hangs (earlyAt (A, R, Q)) famSpec famPM := l_hangs_early 0
/-- The review's list at the witness, `F` dependent: `F → Q X`, `F`, `¬ Q X`. -/
@[stratum L] theorem p14_difn (A R Q : famSpace.Exec () → Prop) (X : famSpace.Exec ())
    (_fq : ((h : A X) → Tail (A X) (R X) h) → Q X)
    (_f : (h : A X) → Tail (A X) (R X) h)
    (_nq : ¬ Q X) :
    Hangs (earlyAt (A, R, Q)) famSpec famPM := l_hangs_early 0
/-- The review's list at the witness, `F` dependent: `F → Q X`, `¬ Q X`, `F`. -/
@[stratum L] theorem p14_dinf (A R Q : famSpace.Exec () → Prop) (X : famSpace.Exec ())
    (_fq : ((h : A X) → Tail (A X) (R X) h) → Q X)
    (_nq : ¬ Q X)
    (_f : (h : A X) → Tail (A X) (R X) h) :
    Hangs (earlyAt (A, R, Q)) famSpec famPM := l_hangs_early 0
/-- The review's list at the witness, `F` dependent: `¬ Q X`, `F`, `F → Q X`. -/
@[stratum L] theorem p14_dnfi (A R Q : famSpace.Exec () → Prop) (X : famSpace.Exec ())
    (_nq : ¬ Q X)
    (_f : (h : A X) → Tail (A X) (R X) h)
    (_fq : ((h : A X) → Tail (A X) (R X) h) → Q X) :
    Hangs (earlyAt (A, R, Q)) famSpec famPM := l_hangs_early 0
/-- The review's list at the witness, `F` dependent: `¬ Q X`, `F → Q X`, `F`. -/
@[stratum L] theorem p14_dnif (A R Q : famSpace.Exec () → Prop) (X : famSpace.Exec ())
    (_nq : ¬ Q X)
    (_fq : ((h : A X) → Tail (A X) (R X) h) → Q X)
    (_f : (h : A X) → Tail (A X) (R X) h) :
    Hangs (earlyAt (A, R, Q)) famSpec famPM := l_hangs_early 0
/-- The review's list at the witness, `F` non-dependent: `F`, `F → Q X`, `¬ Q X`. -/
@[stratum L] theorem p14_nfin (A R Q : famSpace.Exec () → Prop) (X : famSpace.Exec ())
    (_f : A X → R X)
    (_fq : (A X → R X) → Q X)
    (_nq : ¬ Q X) :
    Hangs (earlyAt (A, R, Q)) famSpec famPM := l_hangs_early 0
/-- The review's list at the witness, `F` non-dependent: `F`, `¬ Q X`, `F → Q X`. -/
@[stratum L] theorem p14_nfni (A R Q : famSpace.Exec () → Prop) (X : famSpace.Exec ())
    (_f : A X → R X)
    (_nq : ¬ Q X)
    (_fq : (A X → R X) → Q X) :
    Hangs (earlyAt (A, R, Q)) famSpec famPM := l_hangs_early 0
/-- The review's list at the witness, `F` non-dependent: `F → Q X`, `F`, `¬ Q X`. -/
@[stratum L] theorem p14_nifn (A R Q : famSpace.Exec () → Prop) (X : famSpace.Exec ())
    (_fq : (A X → R X) → Q X)
    (_f : A X → R X)
    (_nq : ¬ Q X) :
    Hangs (earlyAt (A, R, Q)) famSpec famPM := l_hangs_early 0
/-- The review's list at the witness, `F` non-dependent: `F → Q X`, `¬ Q X`, `F`. -/
@[stratum L] theorem p14_ninf (A R Q : famSpace.Exec () → Prop) (X : famSpace.Exec ())
    (_fq : (A X → R X) → Q X)
    (_nq : ¬ Q X)
    (_f : A X → R X) :
    Hangs (earlyAt (A, R, Q)) famSpec famPM := l_hangs_early 0
/-- The review's list at the witness, `F` non-dependent: `¬ Q X`, `F`, `F → Q X`. -/
@[stratum L] theorem p14_nnfi (A R Q : famSpace.Exec () → Prop) (X : famSpace.Exec ())
    (_nq : ¬ Q X)
    (_f : A X → R X)
    (_fq : (A X → R X) → Q X) :
    Hangs (earlyAt (A, R, Q)) famSpec famPM := l_hangs_early 0
/-- The review's list at the witness, `F` non-dependent: `¬ Q X`, `F → Q X`, `F`. -/
@[stratum L] theorem p14_nnif (A R Q : famSpace.Exec () → Prop) (X : famSpace.Exec ())
    (_nq : ¬ Q X)
    (_fq : (A X → R X) → Q X)
    (_f : A X → R X) :
    Hangs (earlyAt (A, R, Q)) famSpec famPM := l_hangs_early 0
/-- The pending function with domain `A X ∧ S X` at the witness, the facts apart:
`f`, `A X`, `S X`, `¬ R X`. -/
@[stratum L] theorem p14_cfdsn (A S R : famSpace.Exec () → Prop) (X : famSpace.Exec ())
    (_f : (h : A X ∧ S X) → Tail (A X ∧ S X) (R X) h) (_d : A X)
    (_s : S X) (_n : ¬ R X) :
    Hangs (earlyAt (A, S, R)) famSpec famPM := l_hangs_early 0
/-- The pending function with domain `A X ∧ S X` at the witness, the facts apart:
`¬ R X`, `S X`, `A X`, `f`. -/
@[stratum L] theorem p14_cnsdf (A S R : famSpace.Exec () → Prop) (X : famSpace.Exec ())
    (_n : ¬ R X) (_s : S X)
    (_d : A X) (_f : (h : A X ∧ S X) → Tail (A X ∧ S X) (R X) h) :
    Hangs (earlyAt (A, S, R)) famSpec famPM := l_hangs_early 0
/-- The pending function with domain `A X ∧ S X` at the witness, the facts apart:
`A X`, `f`, `S X`, `¬ R X`. -/
@[stratum L] theorem p14_cdfsn (A S R : famSpace.Exec () → Prop) (X : famSpace.Exec ())
    (_d : A X) (_f : (h : A X ∧ S X) → Tail (A X ∧ S X) (R X) h)
    (_s : S X) (_n : ¬ R X) :
    Hangs (earlyAt (A, S, R)) famSpec famPM := l_hangs_early 0
/-- The pending function with domain `A X ∧ S X` at the witness, the facts apart:
`S X`, `¬ R X`, `f`, `A X`. -/
@[stratum L] theorem p14_csnfd (A S R : famSpace.Exec () → Prop) (X : famSpace.Exec ())
    (_s : S X) (_n : ¬ R X)
    (_f : (h : A X ∧ S X) → Tail (A X ∧ S X) (R X) h) (_d : A X) :
    Hangs (earlyAt (A, S, R)) famSpec famPM := l_hangs_early 0
/-- The conjunction domain, non-dependent, at the witness: `A X ∧ S X → R X`, `A X`, `S X`,
`¬ R X`. -/
@[stratum L] theorem p14_cnd (A S R : famSpace.Exec () → Prop) (X : famSpace.Exec ())
    (_f : A X ∧ S X → R X) (_d : A X) (_s : S X) (_n : ¬ R X) :
    Hangs (earlyAt (A, S, R)) famSpec famPM := l_hangs_early 0
/-- The fact dependent, the implication's domain non-dependent. -/
@[stratum L] theorem p14_xd (A R Q : famSpace.Exec () → Prop) (X : famSpace.Exec ())
    (_f : (h : A X) → Tail (A X) (R X) h) (_fq : (A X → R X) → Q X) (_nq : ¬ Q X) :
    Hangs (earlyAt (A, R, Q)) famSpec famPM := l_hangs_early 0
/-- The fact non-dependent, the implication's domain dependent. -/
@[stratum L] theorem p14_xn (A R Q : famSpace.Exec () → Prop) (X : famSpace.Exec ())
    (_f : A X → R X) (_fq : ((h : A X) → Tail (A X) (R X) h) → Q X) (_nq : ¬ Q X) :
    Hangs (earlyAt (A, R, Q)) famSpec famPM := l_hangs_early 0
/-- Control: the dependent list without the negation. -/
@[stratum L] theorem q14_dnon (A R Q : famSpace.Exec () → Prop) (X : famSpace.Exec ())
    (_f : (h : A X) → Tail (A X) (R X) h) (_fq : ((h : A X) → Tail (A X) (R X) h) → Q X) :
    Hangs (earlyAt (A, R, Q)) famSpec famPM := l_hangs_early 0
/-- Control: the non-dependent list without the negation. -/
@[stratum L] theorem q14_nnon (A R Q : famSpace.Exec () → Prop) (X : famSpace.Exec ())
    (_f : A X → R X) (_fq : (A X → R X) → Q X) :
    Hangs (earlyAt (A, R, Q)) famSpec famPM := l_hangs_early 0
/-- Control: the non-dependent list, the negation at another predicate `Q'`. -/
@[stratum L] theorem q14_nother (A R Q Q' : famSpace.Exec () → Prop) (X : famSpace.Exec ())
    (_f : A X → R X) (_fq : (A X → R X) → Q X) (_nq : ¬ Q' X) :
    Hangs (earlyAt (A, R, Q, Q')) famSpec famPM := l_hangs_early 0
/-- Control: the conjunction-domain list without the negation. -/
@[stratum L] theorem q14_cnon (A S R : famSpace.Exec () → Prop) (X : famSpace.Exec ())
    (_f : (h : A X ∧ S X) → Tail (A X ∧ S X) (R X) h) (_d : A X) (_s : S X) :
    Hangs (earlyAt (A, S, R)) famSpec famPM := l_hangs_early 0
/-- Control: the conjunction-domain list without `S X` (true at `A := True`, `S R := False`). -/
@[stratum L] theorem q14_cnos (A S R : famSpace.Exec () → Prop) (X : famSpace.Exec ())
    (_f : (h : A X ∧ S X) → Tail (A X ∧ S X) (R X) h) (_d : A X) (_n : ¬ R X) :
    Hangs (earlyAt (A, S, R)) famSpec famPM := l_hangs_early 0
/-- Control: the implication's codomain held, `Q X` for `¬ Q X`. -/
@[stratum L] theorem q14_impl (A R Q : famSpace.Exec () → Prop) (X : famSpace.Exec ())
    (_f : A X → R X) (_fq : (A X → R X) → Q X) (_q : Q X) :
    Hangs (earlyAt (A, R, Q)) famSpec famPM := l_hangs_early 0
/-- A residual (R148-H5's), accepted: `[¬ A X, ¬ A X → Q X, ¬ Q X]`, which no `X` satisfies
(`p14_refuted`), the negation `¬ A X` deferred and no fact for the implication's domain, which is a
negation (`jointFactsOf`: GPUCoreTest/Lint.lean's true `lo_proj` is so read). -/
@[stratum L] theorem r14_neg (A Q : famSpace.Exec () → Prop) (X : famSpace.Exec ())
    (_n : ¬ A X) (_nq : ¬ A X → Q X) (_q : ¬ Q X) :
    Hangs (earlyAt (A, Q)) famSpec famPM := l_hangs_early 0
/-- M1: the review's variant of GPUCoreTest/LintJoint.lean's `m6_t17`, each of its `17` `True`
leaves as `True ∧ True`, then `X = X` (it holds: `m1_hold`). -/
@[stratum L] theorem m1_p17 (X : famSpace.Exec ())
    (_h : (True ∧ True) ∧ (True ∧ True) ∧ (True ∧ True) ∧ (True ∧ True) ∧ (True ∧ True) ∧
      (True ∧ True) ∧ (True ∧ True) ∧ (True ∧ True) ∧ (True ∧ True) ∧ (True ∧ True) ∧
      (True ∧ True) ∧ (True ∧ True) ∧ (True ∧ True) ∧ (True ∧ True) ∧ (True ∧ True) ∧
      (True ∧ True) ∧ (True ∧ True) ∧ X = X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM := l_hangs_early 0
/-- M1: `16` conjuncts `(True ∧ True) ∧ X = X`, the bound with the pairs among the steps. -/
@[stratum L] theorem m1_pe16 (X : famSpace.Exec ())
    (_h : (True ∧ True) ∧ X = X ∧ (True ∧ True) ∧ X = X ∧ (True ∧ True) ∧ X = X ∧ (True ∧
      True) ∧ X = X ∧ (True ∧ True) ∧ X = X ∧ (True ∧ True) ∧ X = X ∧ (True ∧ True) ∧
      X = X ∧ (True ∧ True) ∧ X = X ∧ (True ∧ True) ∧ X = X ∧ (True ∧ True) ∧ X = X ∧
      (True ∧ True) ∧ X = X ∧ (True ∧ True) ∧ X = X ∧ (True ∧ True) ∧ X = X ∧ (True ∧
      True) ∧ X = X ∧ (True ∧ True) ∧ X = X ∧ (True ∧ True) ∧ X = X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM := l_hangs_early 0
/-- M1: `17` conjuncts `(True ∧ True) ∧ X = X`, one step past the bound (it holds: `m1_hold`). -/
@[stratum L] theorem m1_pe17 (X : famSpace.Exec ())
    (_h : (True ∧ True) ∧ X = X ∧ (True ∧ True) ∧ X = X ∧ (True ∧ True) ∧ X = X ∧ (True ∧
      True) ∧ X = X ∧ (True ∧ True) ∧ X = X ∧ (True ∧ True) ∧ X = X ∧ (True ∧ True) ∧
      X = X ∧ (True ∧ True) ∧ X = X ∧ (True ∧ True) ∧ X = X ∧ (True ∧ True) ∧ X = X ∧
      (True ∧ True) ∧ X = X ∧ (True ∧ True) ∧ X = X ∧ (True ∧ True) ∧ X = X ∧ (True ∧
      True) ∧ X = X ∧ (True ∧ True) ∧ X = X ∧ (True ∧ True) ∧ X = X ∧ (True ∧ True) ∧
      X = X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM := l_hangs_early 0

/-- The premises of `m1_p17`, `m1_pe16` and `m1_pe17` **hold at every `X`**: each is a conjunction
of `True ∧ True` and `X = X` conjuncts. -/
theorem m1_hold (X : famSpace.Exec ()) :
    ((True ∧ True) ∧ (True ∧ True) ∧ (True ∧ True) ∧ (True ∧ True) ∧ (True ∧ True) ∧
      (True ∧ True) ∧ (True ∧ True) ∧ (True ∧ True) ∧ (True ∧ True) ∧ (True ∧ True) ∧
      (True ∧ True) ∧ (True ∧ True) ∧ (True ∧ True) ∧ (True ∧ True) ∧ (True ∧ True) ∧
      (True ∧ True) ∧ (True ∧ True) ∧ X = X) ∧
    ((True ∧ True) ∧ X = X ∧ (True ∧ True) ∧ X = X ∧ (True ∧ True) ∧ X = X ∧ (True ∧
      True) ∧ X = X ∧ (True ∧ True) ∧ X = X ∧ (True ∧ True) ∧ X = X ∧ (True ∧ True) ∧
      X = X ∧ (True ∧ True) ∧ X = X ∧ (True ∧ True) ∧ X = X ∧ (True ∧ True) ∧ X = X ∧
      (True ∧ True) ∧ X = X ∧ (True ∧ True) ∧ X = X ∧ (True ∧ True) ∧ X = X ∧ (True ∧
      True) ∧ X = X ∧ (True ∧ True) ∧ X = X ∧ (True ∧ True) ∧ X = X) ∧
    ((True ∧ True) ∧ X = X ∧ (True ∧ True) ∧ X = X ∧ (True ∧ True) ∧ X = X ∧ (True ∧
      True) ∧ X = X ∧ (True ∧ True) ∧ X = X ∧ (True ∧ True) ∧ X = X ∧ (True ∧ True) ∧
      X = X ∧ (True ∧ True) ∧ X = X ∧ (True ∧ True) ∧ X = X ∧ (True ∧ True) ∧ X = X ∧
      (True ∧ True) ∧ X = X ∧ (True ∧ True) ∧ X = X ∧ (True ∧ True) ∧ X = X ∧ (True ∧
      True) ∧ X = X ∧ (True ∧ True) ∧ X = X ∧ (True ∧ True) ∧ X = X ∧ (True ∧ True) ∧
      X = X) := by
  simp

-- R6's verdict on each fixture (each error cut before the premise's text)
/--
info: R6: GPUCore.Tests.LintJoint4.p14_dfin is @[stratum L], concludes with a hang and takes the hypotheses _f
---
info: R6: GPUCore.Tests.LintJoint4.p14_dfni is @[stratum L], concludes with a hang and takes the hypotheses _f
---
info: R6: GPUCore.Tests.LintJoint4.p14_difn is @[stratum L], concludes with a hang and takes the hypotheses _fq
---
info: R6: GPUCore.Tests.LintJoint4.p14_dinf is @[stratum L], concludes with a hang and takes the hypotheses _fq
---
info: R6: GPUCore.Tests.LintJoint4.p14_dnfi is @[stratum L], concludes with a hang and takes the hypotheses _nq
---
info: R6: GPUCore.Tests.LintJoint4.p14_dnif is @[stratum L], concludes with a hang and takes the hypotheses _nq
---
info: R6: GPUCore.Tests.LintJoint4.p14_nfin is @[stratum L], concludes with a hang and takes the hypotheses _f
---
info: R6: GPUCore.Tests.LintJoint4.p14_nfni is @[stratum L], concludes with a hang and takes the hypotheses _f
---
info: R6: GPUCore.Tests.LintJoint4.p14_nifn is @[stratum L], concludes with a hang and takes the hypotheses _fq
---
info: R6: GPUCore.Tests.LintJoint4.p14_ninf is @[stratum L], concludes with a hang and takes the hypotheses _fq
---
info: R6: GPUCore.Tests.LintJoint4.p14_nnfi is @[stratum L], concludes with a hang and takes the hypotheses _nq
---
info: R6: GPUCore.Tests.LintJoint4.p14_nnif is @[stratum L], concludes with a hang and takes the hypotheses _nq
---
info: R6: GPUCore.Tests.LintJoint4.p14_cfdsn is @[stratum L], concludes with a hang and takes the hypotheses _f
---
info: R6: GPUCore.Tests.LintJoint4.p14_cnsdf is @[stratum L], concludes with a hang and takes the hypotheses _n
---
info: R6: GPUCore.Tests.LintJoint4.p14_cdfsn is @[stratum L], concludes with a hang and takes the hypotheses _d
---
info: R6: GPUCore.Tests.LintJoint4.p14_csnfd is @[stratum L], concludes with a hang and takes the hypotheses _s
---
info: R6: GPUCore.Tests.LintJoint4.p14_cnd is @[stratum L], concludes with a hang and takes the hypotheses _f
---
info: R6: GPUCore.Tests.LintJoint4.p14_xd is @[stratum L], concludes with a hang and takes the hypotheses _f
---
info: R6: GPUCore.Tests.LintJoint4.p14_xn is @[stratum L], concludes with a hang and takes the hypotheses _f
---
info: GPUCore.Tests.LintJoint4.q14_dnon: no violation
---
info: GPUCore.Tests.LintJoint4.q14_nnon: no violation
---
info: GPUCore.Tests.LintJoint4.q14_nother: no violation
---
info: GPUCore.Tests.LintJoint4.q14_cnon: no violation
---
info: GPUCore.Tests.LintJoint4.q14_cnos: no violation
---
info: GPUCore.Tests.LintJoint4.q14_impl: no violation
---
info: GPUCore.Tests.LintJoint4.r14_neg: no violation
---
info: GPUCore.Tests.LintJoint4.m1_p17: no violation
---
info: GPUCore.Tests.LintJoint4.m1_pe16: no violation
---
info: R6: GPUCore.Tests.LintJoint4.m1_pe17 is @[stratum L], concludes with a hang and takes the hypothesis _h
---
info: GPUCore.Tests.Lint.lo_proj: no violation
---
info: GPUCore.Tests.Lint.lo_proj_split: no violation
-/
#guard_msgs in
#eval show Lean.Elab.Command.CommandElabM Unit from do
  for n in [``p14_dfin, ``p14_dfni, ``p14_difn, ``p14_dinf, ``p14_dnfi, ``p14_dnif, ``p14_nfin,
      ``p14_nfni, ``p14_nifn, ``p14_ninf, ``p14_nnfi, ``p14_nnif, ``p14_cfdsn, ``p14_cnsdf,
      ``p14_cdfsn, ``p14_csnfd, ``p14_cnd, ``p14_xd, ``p14_xn, ``q14_dnon, ``q14_nnon,
      ``q14_nother, ``q14_cnon, ``q14_cnos, ``q14_impl, ``r14_neg, ``m1_p17, ``m1_pe16,
      ``m1_pe17, ``GPUCore.Tests.Lint.lo_proj, ``GPUCore.Tests.Lint.lo_proj_split] do
    let saved := (← get).messages
    modify fun s => { s with messages := {} }
    Lean.Elab.Command.elabCommand (← `(#lint_strata $(Lean.mkIdent n)))
    let msgs := (← get).messages.toList
    modify fun s => { s with messages := saved }
    let errs ← (msgs.filter (·.severity == .error)).mapM fun m => m.data.toString
    if errs.isEmpty then Lean.logInfo m!"{n}: no violation"
    for e in errs do Lean.logInfo m!"{(e.splitOn " : ").head!}"

end GPUCore.Tests.LintJoint4

end
