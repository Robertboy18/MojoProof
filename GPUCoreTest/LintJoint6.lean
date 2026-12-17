module

public import GPUCoreTest.LintJoint4
import all GPUCoreTest.Lint

/-!
# A field's dependency in one normal form, and a side in `Type` (BUGS B252)

Regressions of the shared check `jointGoals` (`jointGoalsIn`, `jointFieldsGiven`,
`jointBuiltGiven`) of GPUCore/LintWalk.lean, read by rule R6 through `#lint_strata`, continuing
GPUCoreTest/LintJoint5.lean. A module of their own: each lint reads the module's declarations,
and at the end of LintJoint5 (round 158's first full build, the campaign root's
logs/s158/b/full.log) every lint of these thirteen fixtures ran out of the default heartbeat
limit (200000); alone beside LintJoint4's declarations (job 2, the campaign root's
scratch/s158/b/work/fix19.lean, logs/s158/b/small.log:7 to :47) they print the verdicts below.

Audit 157 M2 and BUGS B252 (the base 1b40fb6c measured with scratch/s158/b/verify/base.lean, the
campaign root's logs/s158/b/base.log). M2: a proof field of a constructor was read with `headBeta`
only before it was decided whether it is matched as a whole against facts, while the final test of
an open data field read the fields beta reduced; so the review's list `[s : S, t : T, k : (∃ u :
Unit, S ∧ ((fun _ : Unit => T) u)) → Q, nq : ¬ Q]`, its redex kept (as the elaborator keeps it in a
hypothesis), was built in all 24 orders, and so were the redex in the first conjunct, in a second
data field's type and a `let` that binds `u` and leaves `T`. Since round 158 one test, on one normal
form (beta and zeta reduced, `jointFieldNormal`), decides both, so these lists are built in no
order. B252: a side in `Type` was not read through a constructor (`jointBuiltGiven` required a
proposition), so `[s : S, k : SigT S → Q, nq : ¬ Q]` (`structure SigT (S : Prop) : Type` with one
field `s : S`) was built in all 6 orders; since round 158 a non-recursive inductive with no index in
`Type` is read the same way. At the outer lint every `p19_` and `p20_` fixture, true of no `X`
(`p19_refuted`, `p20_refuted`), is rejected, and every `q19_` and `q20_` control, whose premises
hold together (`q19_hold`, `q20_hold`), is accepted. Residuals (not pinned): a field that mentions a
data field is matched as a whole, so `[s : S, p : P true, k : (∃ u : Bool, S ∧ P u) → Q, nq : ¬ Q]`
is built; and round 157's `Sig.intro (n : ℕ) (v : Fin n) (s : S)`, a proposition whose data field
`n` another data field's type mentions, stays built (GPUCoreTest/LintJoint5.lean's docstring).

Audit 158 M1 and M2 (the base a7d64588 measured with scratch/s159/b/verify/base.lean,
the campaign root's logs/s159/b/base.log). M1: round 158's `jointFieldNormal` beta reduced and
then zeta reduced once, so a `let` whose body is the function applied, `(let f := fun _ : Unit =>
T; f) u`, became the redex `(fun _ : Unit => T) u` and stayed one: the review's list `[s : S, t :
T, k : (∃ u : Unit, S ∧ ((let f := fun _ : Unit => T; f) u)) → Q, nq : ¬ Q]` was built in all 24
orders. Since round 159 the normal form is a beta-zeta fixpoint (each `let` and each head redex
is reduced, and its result reduced again), so the review's list, the same `let` in the first
conjunct, a `let` nested in the value of the `let` applied and a `let` redex in a second data
field's type are rejected (`p21_`, true of no `X` by `p21_refuted`; each `_k` type as elaborated
keeps its `have`, the campaign root's logs/s159/b/small.log), and the review's list at the witness
type `Empty` and a dependent field that mentions `u` once reduced are accepted (`q21_`,
`q21_hold`). M2: round 158 read a side in `Type` through its constructor one level deep only, so
`[s : S, k : OuterT S → Q, nq : ¬ Q]` with `OuterT S : Type` of one field `p : SigT S` was built
in all 6 orders, and so was a third level. Since round 159 an open data field whose type is such
an inductive is decided by the same search (`jointGivenIn`), at any depth, so two levels, three
levels and two levels through an inductive with two constructors are rejected (`p22_`,
`p22_refuted`), and two levels with no fact and an inner structure with an `Empty` field are
accepted (`q22_`, `q22_hold`).

Audit 159 M1 (the base 7ad91cf3 measured with scratch/s160/b/verify/m1.lean and
m1-cmd.lean, the campaign root's logs/s160/b/base.log). A runtime exception (the heartbeat limit,
the recursion depth) inside the side search is not read as a verdict: `try` does not catch it
(`Core.tryCatch` rethrows it, Lean v4.36.0's src/lean/Lean/CoreM.lean:1013-1021), so it leaves
`jointGivenBy`, `premisesJointly` and rule R6, and `#lint_strata` ends in the command's error, which
fails the build (no verdict, no acceptance). Pinned: `jointGivenBy` at `∃ x : P23Deep k, S` with the
fact `S` (`P23Deep k` the type of an open data field, decided at GPUCore/LintWalk.lean:1173 and
:1178) returns at `k = 3`, and throws a runtime exception at `k = 1000000000` (the recursion depth)
and at `k = 3` with a callback that reaches the heartbeat limit at the side `P23Deep 3`; the lint of
`p23_deep` (`P23Deep 1000000000`) ends in an error, and the lint of `p22_two_skn` under
`maxHeartbeats 200` gives the R6 rejection of the default limits, at which `#lint_strata` runs its
checks whatever the file sets for `maxHeartbeats` (`withDefaultBudgets`, GPUCore/LintLimits.lean).
-/

public section

namespace GPUCore.Tests.LintJoint6

open GPUCore GPUCore.Tests.Lint GPUCore.Tests.Footprint GPUCore.Tests.LintJoint4

/-- A companion of rule R3 in this module: a hang with no premise. -/
@[stratum L]
theorem l_comp : Hangs (earlyAt (0 : ℕ)) famSpec famPM := l_hangs_early 0

/-- Every `p19_` list is **true of no `X`**: at every `S`, `T`, `Q` and `X`, the
review's list `[S X, T X, (∃ u : Unit, S X ∧ ((fun _ : Unit => T X) u)) → Q X, ¬ Q X]` implies
`False`, by `nq (k ⟨(), s, t⟩)`, and so do the redex in the first conjunct, the redex in a second
data field's type and a `let` that binds `u` and leaves `T X`. -/
theorem p19_refuted (S T Q : famSpace.Exec () → Prop) (X : famSpace.Exec ()) :
    (S X → T X → ((∃ u : Unit, S X ∧ ((fun _ : Unit => T X) u)) → Q X) → ¬ Q X → False) ∧
    (S X → T X → ((∃ u : Unit, ((fun _ : Unit => S X) u) ∧ T X) → Q X) → ¬ Q X → False) ∧
    (S X → T X → ((∃ u : Unit, ∃ _ : (fun _ : Unit => Unit) u, S X ∧ T X) → Q X) → ¬ Q X →
      False) ∧
    (S X → T X → ((∃ u : Unit, S X ∧ (let _y := u; T X)) → Q X) → ¬ Q X → False) :=
  ⟨fun s t k nq => nq (k ⟨(), s, t⟩), fun s t k nq => nq (k ⟨(), s, t⟩),
    fun s t k nq => nq (k ⟨(), (), s, t⟩), fun s t k nq => nq (k ⟨(), s, t⟩)⟩

/-- Every `q19_` control's premises **hold together**: some predicates make them true at every `X`
(the review's list at the witness type `Empty`; the dependent field `(fun b => P X b) u`, beta
reduced and with a `let`, with no fact for it). -/
theorem q19_hold :
    (∃ (S T Q : famSpace.Exec () → Prop), ∀ X : famSpace.Exec (),
      S X ∧ T X ∧ ((∃ u : Empty, S X ∧ ((fun _ : Empty => T X) u)) → Q X) ∧ ¬ Q X) ∧
    (∃ (S Q : famSpace.Exec () → Prop) (P : famSpace.Exec () → Bool → Prop),
      ∀ X : famSpace.Exec (), S X ∧ ((∃ u : Bool, S X ∧ ((fun b => P X b) u)) → Q X) ∧ ¬ Q X) ∧
    (∃ (S Q : famSpace.Exec () → Prop) (P : famSpace.Exec () → Bool → Prop),
      ∀ X : famSpace.Exec (), S X ∧ ((∃ u : Bool, S X ∧ (let y := u; P X y)) → Q X) ∧ ¬ Q X) :=
  ⟨⟨fun _ => True, fun _ => True, fun _ => False,
      fun _ => ⟨trivial, trivial, fun ⟨e, _⟩ => e.elim, id⟩⟩,
    ⟨fun _ => True, fun _ => False, fun _ _ => False, fun _ => ⟨trivial, fun ⟨_, _, h⟩ => h, id⟩⟩,
    ⟨fun _ => True, fun _ => False, fun _ _ => False, fun _ => ⟨trivial, fun ⟨_, _, h⟩ => h, id⟩⟩⟩

/-- Audit 157 M2: the review's list, its redex kept by the elaborator, order stkn. -/
@[stratum L] theorem p19_review_stkn (S T Q : famSpace.Exec () → Prop) (X : famSpace.Exec ())
    (_s : S X) (_t : T X) (_k : (∃ u : Unit, S X ∧ ((fun _ : Unit => T X) u)) → Q X) (_nq : ¬ Q X)
    : Hangs (earlyAt (S, T, Q)) famSpec famPM := l_hangs_early 0
/-- Audit 157 M2: the review's list, order kstn. -/
@[stratum L] theorem p19_review_kstn (S T Q : famSpace.Exec () → Prop) (X : famSpace.Exec ())
    (_k : (∃ u : Unit, S X ∧ ((fun _ : Unit => T X) u)) → Q X) (_s : S X) (_t : T X) (_nq : ¬ Q X)
    : Hangs (earlyAt (S, T, Q)) famSpec famPM := l_hangs_early 0
/-- Audit 157 M2: the redex in the first conjunct, order stkn. -/
@[stratum L] theorem p19_first_stkn (S T Q : famSpace.Exec () → Prop) (X : famSpace.Exec ())
    (_s : S X) (_t : T X) (_k : (∃ u : Unit, ((fun _ : Unit => S X) u) ∧ T X) → Q X) (_nq : ¬ Q X)
    : Hangs (earlyAt (S, T, Q)) famSpec famPM := l_hangs_early 0
/-- Audit 157 M2: the redex in a second data field's type, order stkn. -/
@[stratum L] theorem p19_data_stkn (S T Q : famSpace.Exec () → Prop) (X : famSpace.Exec ())
    (_s : S X) (_t : T X) (_k : (∃ u : Unit, ∃ _ : (fun _ : Unit => Unit) u, S X ∧ T X) → Q X)
    (_nq : ¬ Q X)
    : Hangs (earlyAt (S, T, Q)) famSpec famPM := l_hangs_early 0
/-- Audit 157 M2: a `let` that binds `u` and leaves `T X`, order stkn. -/
@[stratum L] theorem p19_let_stkn (S T Q : famSpace.Exec () → Prop) (X : famSpace.Exec ())
    (_s : S X) (_t : T X) (_k : (∃ u : Unit, S X ∧ (let _y := u; T X)) → Q X) (_nq : ¬ Q X)
    : Hangs (earlyAt (S, T, Q)) famSpec famPM := l_hangs_early 0
/-- Control: the review's list at the witness type `Empty` (`k`'s domain not given), order stkn. -/
@[stratum L] theorem q19_empty_stkn (S T Q : famSpace.Exec () → Prop) (X : famSpace.Exec ())
    (_s : S X) (_t : T X) (_k : (∃ u : Empty, S X ∧ ((fun _ : Empty => T X) u)) → Q X)
    (_nq : ¬ Q X)
    : Hangs (earlyAt (S, T, Q)) famSpec famPM := l_hangs_early 0
/-- Control: the dependent field `(fun b => P X b) u`, which mentions `u` once beta reduced, with
no fact for it, order skn. -/
@[stratum L] theorem q19_dep_skn (S Q : famSpace.Exec () → Prop)
    (P : famSpace.Exec () → Bool → Prop) (X : famSpace.Exec ())
    (_s : S X) (_k : (∃ u : Bool, S X ∧ ((fun b => P X b) u)) → Q X) (_nq : ¬ Q X)
    : Hangs (earlyAt (S, Q, P)) famSpec famPM := l_hangs_early 0
/-- Control: the dependent field `let y := u; P X y`, which mentions `u` once unfolded, with no
fact for it, order skn. -/
@[stratum L] theorem q19_letdep_skn (S Q : famSpace.Exec () → Prop)
    (P : famSpace.Exec () → Bool → Prop) (X : famSpace.Exec ())
    (_s : S X) (_k : (∃ u : Bool, S X ∧ (let y := u; P X y)) → Q X) (_nq : ¬ Q X)
    : Hangs (earlyAt (S, Q, P)) famSpec famPM := l_hangs_early 0

/-- A structure in `Type` with one field, a proof (BUGS B252, the row's witness). -/
structure P20Sig (S : Prop) : Type where
  /-- The one field. -/
  s : S

/-- An inductive in `Type` with two constructors, one with a proof field and one with an `Empty`
data field (BUGS B252). -/
inductive P20Ind (S : Prop) : Type
  /-- The constructor with the proof. -/
  | ofProof (s : S)
  /-- The constructor that cannot be built. -/
  | ofEmpty (e : Empty)

/-- A structure in `Type` whose data field's type is `Empty` (BUGS B252's control). -/
structure Q20Sig (S : Prop) : Type where
  /-- A data field of no value. -/
  e : Empty
  /-- A proof. -/
  s : S

/-- Every `p20_` list is **true of no `X`** (BUGS B252): `[S X, P20Sig (S X) → Q X, ¬ Q X]` by
`nq (k ⟨s⟩)`, and `[S X, P20Ind (S X) → Q X, ¬ Q X]` by `nq (k (.ofProof s))`. -/
theorem p20_refuted (S Q : famSpace.Exec () → Prop) (X : famSpace.Exec ()) :
    (S X → (P20Sig (S X) → Q X) → ¬ Q X → False) ∧
    (S X → (P20Ind (S X) → Q X) → ¬ Q X → False) :=
  ⟨fun s k nq => nq (k ⟨s⟩), fun s k nq => nq (k (.ofProof s))⟩

/-- Every `q20_` control's premises **hold together**: the structure with an `Empty` field, and
`P20Sig` with no fact `S X`. -/
theorem q20_hold :
    (∃ (S Q : famSpace.Exec () → Prop), ∀ X : famSpace.Exec (),
      S X ∧ (Q20Sig (S X) → Q X) ∧ ¬ Q X) ∧
    (∃ (S Q : famSpace.Exec () → Prop), ∀ X : famSpace.Exec (),
      (P20Sig (S X) → Q X) ∧ ¬ Q X) :=
  ⟨⟨fun _ => True, fun _ => False, fun _ => ⟨trivial, fun q => q.e.elim, id⟩⟩,
    ⟨fun _ => False, fun _ => False, fun _ => ⟨fun p => p.s, id⟩⟩⟩

/-- BUGS B252: the row's witness, a structure in `Type` with one proof field, order skn. -/
@[stratum L] theorem p20_struct_skn (S Q : famSpace.Exec () → Prop) (X : famSpace.Exec ())
    (_s : S X) (_k : P20Sig (S X) → Q X) (_nq : ¬ Q X)
    : Hangs (earlyAt (S, Q)) famSpec famPM := l_hangs_early 0
/-- BUGS B252: the row's witness, order kns. -/
@[stratum L] theorem p20_struct_kns (S Q : famSpace.Exec () → Prop) (X : famSpace.Exec ())
    (_k : P20Sig (S X) → Q X) (_nq : ¬ Q X) (_s : S X)
    : Hangs (earlyAt (S, Q)) famSpec famPM := l_hangs_early 0
/-- BUGS B252: an inductive in `Type` built by its constructor with the proof, order skn. -/
@[stratum L] theorem p20_ind_skn (S Q : famSpace.Exec () → Prop) (X : famSpace.Exec ())
    (_s : S X) (_k : P20Ind (S X) → Q X) (_nq : ¬ Q X)
    : Hangs (earlyAt (S, Q)) famSpec famPM := l_hangs_early 0
/-- Control: a structure in `Type` with an `Empty` data field, order skn. -/
@[stratum L] theorem q20_empty_skn (S Q : famSpace.Exec () → Prop) (X : famSpace.Exec ())
    (_s : S X) (_k : Q20Sig (S X) → Q X) (_nq : ¬ Q X)
    : Hangs (earlyAt (S, Q)) famSpec famPM := l_hangs_early 0
/-- Control: the row's structure with no fact for its field, order kn. -/
@[stratum L] theorem q20_nofact_kn (S Q : famSpace.Exec () → Prop) (X : famSpace.Exec ())
    (_k : P20Sig (S X) → Q X) (_nq : ¬ Q X)
    : Hangs (earlyAt (S, Q)) famSpec famPM := l_hangs_early 0

/-- Every `p21_` list is **true of no `X`**: at every `S`, `T`, `Q` and `X`, the
review's list `[S X, T X, (∃ u : Unit, S X ∧ ((let f := fun _ : Unit => T X; f) u)) → Q X, ¬ Q X]`
implies `False`, by `nq (k ⟨(), s, t⟩)`, and so do the `let` redex in the first conjunct, a `let`
nested in a `let`'s value, and a `let` redex in a second data field's type. -/
theorem p21_refuted (S T Q : famSpace.Exec () → Prop) (X : famSpace.Exec ()) :
    (S X → T X → ((∃ u : Unit, S X ∧ ((let f := fun _ : Unit => T X; f) u)) → Q X) → ¬ Q X →
      False) ∧
    (S X → T X → ((∃ u : Unit, ((let f := fun _ : Unit => S X; f) u) ∧ T X) → Q X) → ¬ Q X →
      False) ∧
    (S X → T X → ((∃ u : Unit, S X ∧
      ((let f := (let g := fun _ : Unit => T X; g); f) u)) → Q X) → ¬ Q X → False) ∧
    (S X → T X → ((∃ u : Unit, ∃ _ : (let f := fun _ : Unit => Unit; f) u, S X ∧ T X) →
      Q X) → ¬ Q X → False) :=
  ⟨fun s t k nq => nq (k ⟨(), s, t⟩), fun s t k nq => nq (k ⟨(), s, t⟩),
    fun s t k nq => nq (k ⟨(), s, t⟩), fun s t k nq => nq (k ⟨(), (), s, t⟩)⟩

/-- Every `q21_` control's premises **hold together**: the review's list at the
witness type `Empty`, and the dependent field `(let f := fun b => P X b; f) u`, which mentions `u`
once reduced, with no fact for it. -/
theorem q21_hold :
    (∃ (S T Q : famSpace.Exec () → Prop), ∀ X : famSpace.Exec (),
      S X ∧ T X ∧ ((∃ u : Empty, S X ∧ ((let f := fun _ : Empty => T X; f) u)) → Q X) ∧ ¬ Q X) ∧
    (∃ (S Q : famSpace.Exec () → Prop) (P : famSpace.Exec () → Bool → Prop),
      ∀ X : famSpace.Exec (),
        S X ∧ ((∃ u : Bool, S X ∧ ((let f := fun b => P X b; f) u)) → Q X) ∧ ¬ Q X) :=
  ⟨⟨fun _ => True, fun _ => True, fun _ => False,
      fun _ => ⟨trivial, trivial, fun ⟨e, _⟩ => e.elim, id⟩⟩,
    ⟨fun _ => True, fun _ => False, fun _ _ => False, fun _ => ⟨trivial, fun ⟨_, _, h⟩ => h, id⟩⟩⟩

/-- Audit 158 M1: the review's list, a `let` whose body is the function applied, order stkn. -/
@[stratum L] theorem p21_review_stkn (S T Q : famSpace.Exec () → Prop) (X : famSpace.Exec ())
    (_s : S X) (_t : T X) (_k : (∃ u : Unit, S X ∧ ((let f := fun _ : Unit => T X; f) u)) → Q X)
    (_nq : ¬ Q X)
    : Hangs (earlyAt (S, T, Q)) famSpec famPM := l_hangs_early 0
/-- Audit 158 M1: the review's list, order kstn. -/
@[stratum L] theorem p21_review_kstn (S T Q : famSpace.Exec () → Prop) (X : famSpace.Exec ())
    (_k : (∃ u : Unit, S X ∧ ((let f := fun _ : Unit => T X; f) u)) → Q X) (_s : S X) (_t : T X)
    (_nq : ¬ Q X)
    : Hangs (earlyAt (S, T, Q)) famSpec famPM := l_hangs_early 0
/-- Audit 158 M1: the `let` redex in the first conjunct, order stkn. -/
@[stratum L] theorem p21_first_stkn (S T Q : famSpace.Exec () → Prop) (X : famSpace.Exec ())
    (_s : S X) (_t : T X) (_k : (∃ u : Unit, ((let f := fun _ : Unit => S X; f) u) ∧ T X) → Q X)
    (_nq : ¬ Q X)
    : Hangs (earlyAt (S, T, Q)) famSpec famPM := l_hangs_early 0
/-- Audit 158 M1: a `let` nested in the value of the `let` applied, order stkn. -/
@[stratum L] theorem p21_nested_stkn (S T Q : famSpace.Exec () → Prop) (X : famSpace.Exec ())
    (_s : S X) (_t : T X)
    (_k : (∃ u : Unit, S X ∧ ((let f := (let g := fun _ : Unit => T X; g); f) u)) → Q X)
    (_nq : ¬ Q X)
    : Hangs (earlyAt (S, T, Q)) famSpec famPM := l_hangs_early 0
/-- Audit 158 M1: a `let` redex in a second data field's type, order stkn. -/
@[stratum L] theorem p21_data_stkn (S T Q : famSpace.Exec () → Prop) (X : famSpace.Exec ())
    (_s : S X) (_t : T X)
    (_k : (∃ u : Unit, ∃ _ : (let f := fun _ : Unit => Unit; f) u, S X ∧ T X) → Q X)
    (_nq : ¬ Q X)
    : Hangs (earlyAt (S, T, Q)) famSpec famPM := l_hangs_early 0
/-- Control: the review's list at the witness type `Empty` (`k`'s domain not given), order stkn. -/
@[stratum L] theorem q21_empty_stkn (S T Q : famSpace.Exec () → Prop) (X : famSpace.Exec ())
    (_s : S X) (_t : T X) (_k : (∃ u : Empty, S X ∧ ((let f := fun _ : Empty => T X; f) u)) → Q X)
    (_nq : ¬ Q X)
    : Hangs (earlyAt (S, T, Q)) famSpec famPM := l_hangs_early 0
/-- Control: the dependent field `(let f := fun b => P X b; f) u`, which mentions `u` once reduced,
with no fact for it, order skn. -/
@[stratum L] theorem q21_dep_skn (S Q : famSpace.Exec () → Prop)
    (P : famSpace.Exec () → Bool → Prop) (X : famSpace.Exec ())
    (_s : S X) (_k : (∃ u : Bool, S X ∧ ((let f := fun b => P X b; f) u)) → Q X) (_nq : ¬ Q X)
    : Hangs (earlyAt (S, Q, P)) famSpec famPM := l_hangs_early 0

/-- Two levels: a structure in `Type` whose one field has type `P20Sig S`. -/
structure P22Outer (S : Prop) : Type where
  /-- The one field, of a structure in `Type`. -/
  p : P20Sig S

/-- Three levels: a structure in `Type` whose one field has type `P22Outer S`. -/
structure P22Outer3 (S : Prop) : Type where
  /-- The one field, two levels deep. -/
  o : P22Outer S

/-- Two levels through an inductive with two constructors: one field of type
`P20Ind S`. -/
structure P22OuterInd (S : Prop) : Type where
  /-- The one field, of an inductive in `Type`. -/
  i : P20Ind S

/-- Two levels whose inner structure cannot be built (audit 158 M2's control): one field of type
`Q20Sig S`, which has an `Empty` field. -/
structure Q22Outer (S : Prop) : Type where
  /-- The one field, of no value. -/
  q : Q20Sig S

/-- Every `p22_` list is **true of no `X`**: `[S X, P22Outer (S X) → Q X, ¬ Q X]`
by `nq (k ⟨⟨s⟩⟩)`, three levels by `nq (k ⟨⟨⟨s⟩⟩⟩)`, and `P22OuterInd` by `nq (k ⟨.ofProof s⟩)`. -/
theorem p22_refuted (S Q : famSpace.Exec () → Prop) (X : famSpace.Exec ()) :
    (S X → (P22Outer (S X) → Q X) → ¬ Q X → False) ∧
    (S X → (P22Outer3 (S X) → Q X) → ¬ Q X → False) ∧
    (S X → (P22OuterInd (S X) → Q X) → ¬ Q X → False) :=
  ⟨fun s k nq => nq (k ⟨⟨s⟩⟩), fun s k nq => nq (k ⟨⟨⟨s⟩⟩⟩), fun s k nq => nq (k ⟨.ofProof s⟩)⟩

/-- Every `q22_` control's premises **hold together**: `P22Outer` with no fact `S X`, and
`Q22Outer`, whose inner structure has an `Empty` field. -/
theorem q22_hold :
    (∃ (S Q : famSpace.Exec () → Prop), ∀ X : famSpace.Exec (),
      (P22Outer (S X) → Q X) ∧ ¬ Q X) ∧
    (∃ (S Q : famSpace.Exec () → Prop), ∀ X : famSpace.Exec (),
      S X ∧ (Q22Outer (S X) → Q X) ∧ ¬ Q X) :=
  ⟨⟨fun _ => False, fun _ => False, fun _ => ⟨fun o => o.p.s, id⟩⟩,
    ⟨fun _ => True, fun _ => False, fun _ => ⟨trivial, fun o => o.q.e.elim, id⟩⟩⟩

/-- Audit 158 M2: two levels, order skn. -/
@[stratum L] theorem p22_two_skn (S Q : famSpace.Exec () → Prop) (X : famSpace.Exec ())
    (_s : S X) (_k : P22Outer (S X) → Q X) (_nq : ¬ Q X)
    : Hangs (earlyAt (S, Q)) famSpec famPM := l_hangs_early 0
/-- Audit 158 M2: two levels, order kns. -/
@[stratum L] theorem p22_two_kns (S Q : famSpace.Exec () → Prop) (X : famSpace.Exec ())
    (_k : P22Outer (S X) → Q X) (_nq : ¬ Q X) (_s : S X)
    : Hangs (earlyAt (S, Q)) famSpec famPM := l_hangs_early 0
/-- Audit 158 M2: three levels, order skn. -/
@[stratum L] theorem p22_three_skn (S Q : famSpace.Exec () → Prop) (X : famSpace.Exec ())
    (_s : S X) (_k : P22Outer3 (S X) → Q X) (_nq : ¬ Q X)
    : Hangs (earlyAt (S, Q)) famSpec famPM := l_hangs_early 0
/-- Audit 158 M2: two levels through an inductive with two constructors, order skn. -/
@[stratum L] theorem p22_ind_skn (S Q : famSpace.Exec () → Prop) (X : famSpace.Exec ())
    (_s : S X) (_k : P22OuterInd (S X) → Q X) (_nq : ¬ Q X)
    : Hangs (earlyAt (S, Q)) famSpec famPM := l_hangs_early 0
/-- Control: two levels with no fact for the inner field, order kn. -/
@[stratum L] theorem q22_nofact_kn (S Q : famSpace.Exec () → Prop) (X : famSpace.Exec ())
    (_k : P22Outer (S X) → Q X) (_nq : ¬ Q X)
    : Hangs (earlyAt (S, Q)) famSpec famPM := l_hangs_early 0
/-- Control: two levels whose inner structure has an `Empty` field, order skn. -/
@[stratum L] theorem q22_empty_skn (S Q : famSpace.Exec () → Prop) (X : famSpace.Exec ())
    (_s : S X) (_k : Q22Outer (S X) → Q X) (_nq : ¬ Q X)
    : Hangs (earlyAt (S, Q)) famSpec famPM := l_hangs_early 0

/--
info: R6: GPUCore.Tests.LintJoint6.p19_review_stkn is @[stratum L], concludes with a hang and takes the hypotheses _s
---
info: R6: GPUCore.Tests.LintJoint6.p19_review_kstn is @[stratum L], concludes with a hang and takes the hypotheses _k
---
info: R6: GPUCore.Tests.LintJoint6.p19_first_stkn is @[stratum L], concludes with a hang and takes the hypotheses _s
---
info: R6: GPUCore.Tests.LintJoint6.p19_data_stkn is @[stratum L], concludes with a hang and takes the hypotheses _s
---
info: R6: GPUCore.Tests.LintJoint6.p19_let_stkn is @[stratum L], concludes with a hang and takes the hypotheses _s
---
info: GPUCore.Tests.LintJoint6.q19_empty_stkn: no violation
---
info: GPUCore.Tests.LintJoint6.q19_dep_skn: no violation
---
info: GPUCore.Tests.LintJoint6.q19_letdep_skn: no violation
---
info: R6: GPUCore.Tests.LintJoint6.p20_struct_skn is @[stratum L], concludes with a hang and takes the hypotheses _s
---
info: R6: GPUCore.Tests.LintJoint6.p20_struct_kns is @[stratum L], concludes with a hang and takes the hypotheses _k
---
info: R6: GPUCore.Tests.LintJoint6.p20_ind_skn is @[stratum L], concludes with a hang and takes the hypotheses _s
---
info: GPUCore.Tests.LintJoint6.q20_empty_skn: no violation
---
info: GPUCore.Tests.LintJoint6.q20_nofact_kn: no violation
---
info: R6: GPUCore.Tests.LintJoint6.p21_review_stkn is @[stratum L], concludes with a hang and takes the hypotheses _s
---
info: R6: GPUCore.Tests.LintJoint6.p21_review_kstn is @[stratum L], concludes with a hang and takes the hypotheses _k
---
info: R6: GPUCore.Tests.LintJoint6.p21_first_stkn is @[stratum L], concludes with a hang and takes the hypotheses _s
---
info: R6: GPUCore.Tests.LintJoint6.p21_nested_stkn is @[stratum L], concludes with a hang and takes the hypotheses _s
---
info: R6: GPUCore.Tests.LintJoint6.p21_data_stkn is @[stratum L], concludes with a hang and takes the hypotheses _s
---
info: GPUCore.Tests.LintJoint6.q21_empty_stkn: no violation
---
info: GPUCore.Tests.LintJoint6.q21_dep_skn: no violation
---
info: R6: GPUCore.Tests.LintJoint6.p22_two_skn is @[stratum L], concludes with a hang and takes the hypotheses _s
---
info: R6: GPUCore.Tests.LintJoint6.p22_two_kns is @[stratum L], concludes with a hang and takes the hypotheses _k
---
info: R6: GPUCore.Tests.LintJoint6.p22_three_skn is @[stratum L], concludes with a hang and takes the hypotheses _s
---
info: R6: GPUCore.Tests.LintJoint6.p22_ind_skn is @[stratum L], concludes with a hang and takes the hypotheses _s
---
info: GPUCore.Tests.LintJoint6.q22_nofact_kn: no violation
---
info: GPUCore.Tests.LintJoint6.q22_empty_skn: no violation
-/
#guard_msgs in
#eval show Lean.Elab.Command.CommandElabM Unit from do
  for n in [``p19_review_stkn, ``p19_review_kstn, ``p19_first_stkn, ``p19_data_stkn,
      ``p19_let_stkn, ``q19_empty_stkn, ``q19_dep_skn, ``q19_letdep_skn, ``p20_struct_skn,
      ``p20_struct_kns, ``p20_ind_skn, ``q20_empty_skn, ``q20_nofact_kn, ``p21_review_stkn,
      ``p21_review_kstn, ``p21_first_stkn, ``p21_nested_stkn, ``p21_data_stkn, ``q21_empty_stkn,
      ``q21_dep_skn, ``p22_two_skn, ``p22_two_kns, ``p22_three_skn, ``p22_ind_skn, ``q22_nofact_kn,
      ``q22_empty_skn] do
    let saved := (← get).messages
    modify fun s => { s with messages := {} }
    Lean.Elab.Command.elabCommand (← `(#lint_strata $(Lean.mkIdent n)))
    let msgs := (← get).messages.toList
    modify fun s => { s with messages := saved }
    let errs ← (msgs.filter (·.severity == .error)).mapM fun m => m.data.toString
    if errs.isEmpty then Lean.logInfo m!"{n}: no violation"
    for e in errs do Lean.logInfo m!"{(e.splitOn " : ").head!}"

/-- `P23Deep n` is `Unit`, after `n` unfoldings. -/
def P23Deep : Nat → Type
  | 0 => Unit
  | n + 1 => P23Deep n

/--
info: jointGivenBy at ∃ x : P23Deep 3, S with the fact S: returned true
---
info: jointGivenBy at ∃ x : P23Deep 1000000000, S with the fact S: threw (isRuntime true, isMaxHeartbeat false, isMaxRecDepth true)
---
info: jointGivenBy at ∃ x : P23Deep 3, S with the fact S, the heartbeat limit reached at the side P23Deep 3: threw (isRuntime true, isMaxHeartbeat true, isMaxRecDepth false)
-/
#guard_msgs in
set_option maxHeartbeats 2000 in
open Lean Meta in
#eval show MetaM Unit from do
  withLocalDeclD `S (.sort 0) fun S => do
    for (k, burn) in [(3, false), (1000000000, false), (3, true)] do
      let d ← mkAppM ``Exists #[.lam `x (mkApp (mkConst ``P23Deep) (mkRawNatLit k)) S .default]
      let facts (e : Expr) : MetaM (Array Expr) := do
        if burn && e.getAppFn.isConstOf ``P23Deep then
          IO.addHeartbeats 100000000000
          Core.checkMaxHeartbeats "P23Deep"
        return #[S]
      let r ← tryCatchRuntimeEx
        (do return s!"returned {← jointGivenBy (fun _ => false) #[] facts d}")
        (fun ex => return s!"threw (isRuntime {ex.isRuntime}, isMaxHeartbeat \
          {ex.isMaxHeartbeat}, isMaxRecDepth {ex.isMaxRecDepth})")
      let how := if burn then ", the heartbeat limit reached at the side P23Deep 3" else ""
      logInfo m!"jointGivenBy at ∃ x : P23Deep {k}, S with the fact S{how}: {r}"

/--
error: R6: GPUCore.Tests.LintJoint6.p22_two_skn is @[stratum L], concludes with a hang and takes the hypotheses _s : S X, _k : ∀ (a : P22Outer (S X)), Q X, _nq : ¬Q X, each a property of the launches and executions it takes, which one choice of them is not shown to satisfy together (R6 reads them as one conjunction), so they are no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
-/
#guard_msgs in
set_option maxHeartbeats 200 in
#lint_strata p22_two_skn

/-- Audit 159 M1: `p22_two_skn`'s shape with the data field `P23Deep 1000000000`, whose `whnf`
nests one level per unfolding. Declared last: each lint of this module reads it as a companion. -/
@[stratum L] theorem p23_deep (S Q : famSpace.Exec () → Prop) (X : famSpace.Exec ())
    (_s : S X) (_k : (∃ _ : P23Deep 1000000000, S X) → Q X) (_nq : ¬ Q X)
    : Hangs (earlyAt (S, Q)) famSpec famPM := l_hangs_early 0

/--
error: maximum recursion depth has been reached
use `set_option maxRecDepth <num>` to increase limit
use `set_option diagnostics true` to get diagnostic information
-/
#guard_msgs in
#lint_strata p23_deep

end GPUCore.Tests.LintJoint6

end
