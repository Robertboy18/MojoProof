module

public import GPUCoreTest.Lint
import all GPUCoreTest.Lint

/-!
# The order of the goals

Regressions of the shared check `jointGoals` (`jointGoalsIn`) of GPUCore/LintWalk.lean, read by
rule R6 (`aboutWitnessesIn`, `premisesJointly`), continuing GPUCoreTest/LintJoint2.lean (whose
`p12_` fixtures pin audit 150 H5's codomain read at a proof of its domain).

Audit 151 H5: until round 152 a goal that mentions no variable (no witness and no
metavariable), a function type whose codomain depends on a proof of its domain, a proposition
that no goal before it gave, was kept among the goals built and never read again, so the verdict
depended on the order of the goals. With `D R : Prop` and `Tail D R h := R` reducible, the
goals `[(h : D) → Tail D R h, D, ¬ R]` (false: `n (f d)`) were built (the first kept before `D`
came, and `¬ R` matched against no `R`), while `[D, (h : D) → Tail D R h, ¬ R]` were not. Now
such a goal is pending (`lintJointPending`): it stays among the goals built, a fact for every
later goal as at the base, and when the goals are done it is read again through its domain when
a later goal gives that. A conjunction that mentions no variable is now split into its sides, so
the list with `(h : D) → R ∧ h = h` for the first goal (false: `n (f d).1`), built in every order
until round 152, is not built either. The first `#eval` below calls `jointGoals` as its callers
`jointMayBuild` and `jointCtorMayBuild` do (in a new metavariable depth, inside
`withoutModifyingState`, the tables empty, fuel `16`), at no generalized variable
(`gen := fun _ => false`), on the review's list in its six orders (`fdn` .. `dnf`), through the
semireducible `TailD` in three orders, through the conjunction in three, with `D` derived from
`C` and `C → D` in four orders, and with the dependent goal the domain of a later implication
(`((h : D) → Tail D R h) → Q`, `¬ Q`) in three: each is not built (`false`). The controls are
built (`true`): the lists without `¬ R` (`ctl_fd`, `ctl_df`, `ctl_f`), with `¬ R'` for an
unrelated `R'`, without `D` (true at `D := False`: `ctl_fn`, `ctl_nf`), with `C` and `C → D` and
no negation, and with `Q` for `¬ Q`. At the base b3daf54d (scratch/s152/b/verify/h5.lean and
h5b.lean, committed in this repository, run there; their logs logs/s152/b/h5-base.log and
logs/s152/b/h5-tip3.log, its first case, are in the campaign root) `fdn`, `nfd`, `fnd`, `TailD_fdn`,
`TailD_nfd`, the three `and_` lists, `derived_f_c_cd_n`, `derived_f_cd_c_n` and
`derived_n_f_cd_c` were built (`true`), and every other list had the verdict it has here.

A goal pending whose domain nothing gives passes, as at the base: it mentions no witness, so no
assignment of the witnesses enters it, and it holds whenever its domain is false; R6's walk reads
each premise alone too. So `ctl_fn` (`[(h : D) → Tail D R h, ¬ R]`) is built, as
GPUCoreTest/LintJoint2.lean's `q12_nodom` (whose goals mention the witness `X` and are deferred
as any forall whose domain is not given) is accepted.

R6 admits no variable-free list: a hypothesis that mentions no witness is no evidence of a hang
(`p13_free`, and `q13_free`, satisfiable, rejected for the same reason, at the base too). The
`p13_` fixtures are the review's list at the witness `X` (`(h : A X) → Tail (A X) (R X) h`,
`A X`, `¬ R X`), each goal mentioning `X`, read by the forall branch that defers a goal whose
domain is not given: in three orders (`p13_tail`, `p13_tailr`, `p13_tailn`), through `TailD`
(`p13_taild`), through a conjunction (`p13_and`), with the domain derived after the dependent
premise (`p13_derived`), and under an existential in both orders (`p13_ex`, `p13_exr`); no choice
of the predicates and `X` satisfies them (`p13_refuted`), and `#lint_strata` rejects each, at the
base too. The controls `q13_` (satisfiable, `q13_hold`): without the negation (`q13_non`), with
the negation at another predicate (`q13_other`, and under an existential, `q13_ex`), without the
domain (`q13_nod`, true at `A R := False`), and with the later implication's codomain held
(`q13_impl`); all five are accepted, at the base too. Not pinned here, a false accept until
round 153 (BUGS R148-H5's open part, "a non-derived deferred forall is no fact for a later
implication"): `(_f : (h : A X) → Tail (A X) (R X) h) (_fq : ((h : A X) → Tail (A X) (R X) h) →
Q X) (_nq : ¬ Q X)`, false (`nq (fq f)`), was accepted at round 152's base and tip (h5b.lean's
`p13_impl`); since round 153 it is rejected, at both spellings of `F`, and
GPUCoreTest/LintJoint4.lean pins it (`p14_dfin`, `p14_nfin` and their orders). -/

public section

namespace GPUCore.Tests.LintJoint3

open GPUCore GPUCore.Tests.Lint GPUCore.Tests.Footprint

/-- A reducible tail: `Tail D R h` is `R`, for every proof `h` of `D`. -/
abbrev Tail (D R : Prop) (_ : D) : Prop := R

/-- A semireducible tail: `TailD D R h` is `R`, for every proof `h` of `D`. -/
def TailD (D R : Prop) (_ : D) : Prop := R

/-- A companion of rule R3 in this module: a hang with no premise. -/
@[stratum L]
theorem l_comp : Hangs (earlyAt (0 : ℕ)) famSpec famPM := l_hangs_early 0

-- the shared check's verdict on each variable-free list (`gen := fun _ => false`)
/--
info: fdn: false
---
info: dfn: false
---
info: nfd: false
---
info: ndf: false
---
info: fnd: false
---
info: dnf: false
---
info: TailD_fdn: false
---
info: TailD_dfn: false
---
info: TailD_nfd: false
---
info: and_fdn: false
---
info: and_dfn: false
---
info: and_nfd: false
---
info: derived_f_c_cd_n: false
---
info: derived_f_cd_c_n: false
---
info: derived_c_cd_f_n: false
---
info: derived_n_f_cd_c: false
---
info: impl_f_fq_nq: false
---
info: impl_fq_f_nq: false
---
info: impl_nq_fq_f: false
---
info: ctl_fd: true
---
info: ctl_df: true
---
info: ctl_fdn': true
---
info: ctl_dfn': true
---
info: ctl_n'fd: true
---
info: ctl_fn: true
---
info: ctl_nf: true
---
info: ctl_f: true
---
info: ctl_f_c_cd: true
---
info: ctl_f_fq_q: true
-/
#guard_msgs in
open Lean Meta in
#eval show MetaM Unit from do
  withLocalDeclD `D (.sort 0) fun D => withLocalDeclD `R (.sort 0) fun R =>
  withLocalDeclD `R' (.sort 0) fun R' => withLocalDeclD `C (.sort 0) fun C =>
  withLocalDeclD `Q (.sort 0) fun Q => do
    let f := Expr.forallE `h D (mkApp3 (mkConst ``Tail) D R (.bvar 0)) .default
    let fd := Expr.forallE `h D (mkApp3 (mkConst ``TailD) D R (.bvar 0)) .default
    let fa := Expr.forallE `h D
      (mkAnd R (mkApp3 (mkConst ``Eq [Level.zero]) D (.bvar 0) (.bvar 0))) .default
    let n := mkNot R
    let n' := mkNot R'
    let cd := Expr.forallE `c C D .default
    let fq := Expr.forallE `f f Q .default
    let nq := mkNot Q
    let lists : List (String × List Expr) := [
      ("fdn", [f, D, n]), ("dfn", [D, f, n]), ("nfd", [n, f, D]), ("ndf", [n, D, f]),
      ("fnd", [f, n, D]), ("dnf", [D, n, f]),
      ("TailD_fdn", [fd, D, n]), ("TailD_dfn", [D, fd, n]), ("TailD_nfd", [n, fd, D]),
      ("and_fdn", [fa, D, n]), ("and_dfn", [D, fa, n]), ("and_nfd", [n, fa, D]),
      ("derived_f_c_cd_n", [f, C, cd, n]), ("derived_f_cd_c_n", [f, cd, C, n]),
      ("derived_c_cd_f_n", [C, cd, f, n]), ("derived_n_f_cd_c", [n, f, cd, C]),
      ("impl_f_fq_nq", [f, fq, nq]), ("impl_fq_f_nq", [fq, f, nq]), ("impl_nq_fq_f", [nq, fq, f]),
      ("ctl_fd", [f, D]), ("ctl_df", [D, f]), ("ctl_fdn'", [f, D, n']), ("ctl_dfn'", [D, f, n']),
      ("ctl_n'fd", [n', f, D]), ("ctl_fn", [f, n]), ("ctl_nf", [n, f]), ("ctl_f", [f]),
      ("ctl_f_c_cd", [f, C, cd]), ("ctl_f_fq_q", [f, fq, Q])]
    for (s, gs) in lists do
      let v ← withoutModifyingState <| withNewMCtxDepth <| jointGoals (fun _ => false) 16 #[] #[] gs
      logInfo m!"{s}: {v}"

/-- The review's list at the witness: `f : (h : A X) → Tail (A X) (R X) h`, `d : A X`,
`n : ¬ R X`. -/
@[stratum L] theorem p13_tail (A R : famSpace.Exec () → Prop) (X : famSpace.Exec ())
    (_f : (h : A X) → Tail (A X) (R X) h) (_d : A X) (_n : ¬ R X) :
    Hangs (earlyAt (A, R)) famSpec famPM := l_hangs_early 0
/-- The review's list at the witness, the domain first. -/
@[stratum L] theorem p13_tailr (A R : famSpace.Exec () → Prop) (X : famSpace.Exec ()) (_d : A X)
    (_f : (h : A X) → Tail (A X) (R X) h) (_n : ¬ R X) :
    Hangs (earlyAt (A, R)) famSpec famPM := l_hangs_early 0
/-- The review's list at the witness, the negation first. -/
@[stratum L] theorem p13_tailn (A R : famSpace.Exec () → Prop) (X : famSpace.Exec ()) (_n : ¬ R X)
    (_f : (h : A X) → Tail (A X) (R X) h) (_d : A X) :
    Hangs (earlyAt (A, R)) famSpec famPM := l_hangs_early 0
/-- The review's list at the witness through the semireducible `TailD`. -/
@[stratum L] theorem p13_taild (A R : famSpace.Exec () → Prop) (X : famSpace.Exec ())
    (_f : (h : A X) → TailD (A X) (R X) h) (_d : A X) (_n : ¬ R X) :
    Hangs (earlyAt (A, R)) famSpec famPM := l_hangs_early 0
/-- The proof used through a conjunction: `f : (h : A X) → R X ∧ h = h`. -/
@[stratum L] theorem p13_and (A R : famSpace.Exec () → Prop) (X : famSpace.Exec ())
    (_f : (h : A X) → R X ∧ h = h) (_d : A X) (_n : ¬ R X) :
    Hangs (earlyAt (A, R)) famSpec famPM := l_hangs_early 0
/-- The domain derived after the dependent premise: `c : C X`, `cd : C X → A X`. -/
@[stratum L] theorem p13_derived (A C R : famSpace.Exec () → Prop) (X : famSpace.Exec ())
    (_f : (h : A X) → Tail (A X) (R X) h) (_c : C X) (_cd : C X → A X) (_n : ¬ R X) :
    Hangs (earlyAt (A, C, R)) famSpec famPM := l_hangs_early 0
/-- The review's list under an existential. -/
@[stratum L] theorem p13_ex (A : famSpace.Exec () → ℕ → Prop) (R : famSpace.Exec () → Prop)
    (X : famSpace.Exec ()) (_h : ∃ m : ℕ, ((h : A X m) → Tail (A X m) (R X) h) ∧ A X m ∧ ¬ R X) :
    Hangs (earlyAt (A, R)) famSpec famPM := l_hangs_early 0
/-- The review's list under an existential, the conjuncts reversed. -/
@[stratum L] theorem p13_exr (A : famSpace.Exec () → ℕ → Prop) (R : famSpace.Exec () → Prop)
    (X : famSpace.Exec ()) (_h : ∃ m : ℕ, ¬ R X ∧ A X m ∧ ((h : A X m) → Tail (A X m) (R X) h)) :
    Hangs (earlyAt (A, R)) famSpec famPM := l_hangs_early 0
/-- The review's variable-free list as bare hypotheses (`D R : Prop`; `x : X = X` names the
witness). -/
@[stratum L] theorem p13_free (D R : Prop) (X : famSpace.Exec ()) (_f : (h : D) → Tail D R h)
    (_d : D) (_n : ¬ R) (_x : X = X) : Hangs (earlyAt (D, R)) famSpec famPM := l_hangs_early 0
/-- Control: the review's list at the witness without the negation. -/
@[stratum L] theorem q13_non (A R : famSpace.Exec () → Prop) (X : famSpace.Exec ())
    (_f : (h : A X) → Tail (A X) (R X) h) (_d : A X) :
    Hangs (earlyAt (A, R)) famSpec famPM := l_hangs_early 0
/-- Control: the review's list at the witness, the negation at another predicate: `n : ¬ R' X`. -/
@[stratum L] theorem q13_other (A R R' : famSpace.Exec () → Prop) (X : famSpace.Exec ())
    (_f : (h : A X) → Tail (A X) (R X) h) (_d : A X) (_n : ¬ R' X) :
    Hangs (earlyAt (A, R, R')) famSpec famPM := l_hangs_early 0
/-- Control: the review's list at the witness without the domain (true at `A R := False`). -/
@[stratum L] theorem q13_nod (A R : famSpace.Exec () → Prop) (X : famSpace.Exec ())
    (_f : (h : A X) → Tail (A X) (R X) h) (_n : ¬ R X) :
    Hangs (earlyAt (A, R)) famSpec famPM := l_hangs_early 0
/-- Control: the dependent premise the domain of a later implication whose codomain holds:
`fq : ((h : A X) → Tail (A X) (R X) h) → Q X`, `q : Q X`. -/
@[stratum L] theorem q13_impl (A R Q : famSpace.Exec () → Prop) (X : famSpace.Exec ())
    (_f : (h : A X) → Tail (A X) (R X) h) (_fq : ((h : A X) → Tail (A X) (R X) h) → Q X)
    (_q : Q X) :
    Hangs (earlyAt (A, R, Q)) famSpec famPM := l_hangs_early 0
/-- Control: under an existential, the negation at another predicate. -/
@[stratum L] theorem q13_ex (A : famSpace.Exec () → ℕ → Prop) (R R' : famSpace.Exec () → Prop)
    (X : famSpace.Exec ()) (_h : ∃ m : ℕ, ((h : A X m) → Tail (A X m) (R X) h) ∧ A X m ∧ ¬ R' X) :
    Hangs (earlyAt (A, R, R')) famSpec famPM := l_hangs_early 0
/-- Control: the variable-free list without the negation, as bare hypotheses (satisfiable, at
`D R := True`; rejected, as at the base: a hypothesis that mentions no witness is no evidence of a
hang). -/
@[stratum L] theorem q13_free (D R : Prop) (X : famSpace.Exec ()) (_f : (h : D) → Tail D R h)
    (_d : D) (_x : X = X) : Hangs (earlyAt (D, R)) famSpec famPM := l_hangs_early 0

/-- Each `p13_` premise list is false at every choice of the predicates, `X` and `D R`: apply the
negation to the dependent premise at the supplied proof (`n (f d)`), through the conjunction
(`n (f d).1`), or through the derived domain (`n (f (cd c))`). -/
theorem p13_refuted (A C R : famSpace.Exec () → Prop) (A' : famSpace.Exec () → ℕ → Prop)
    (D R₀ : Prop) (X : famSpace.Exec ()) :
    (((h : A X) → Tail (A X) (R X) h) → A X → ¬ R X → False) ∧
    (A X → ((h : A X) → Tail (A X) (R X) h) → ¬ R X → False) ∧
    (¬ R X → ((h : A X) → Tail (A X) (R X) h) → A X → False) ∧
    (((h : A X) → TailD (A X) (R X) h) → A X → ¬ R X → False) ∧
    (((h : A X) → R X ∧ h = h) → A X → ¬ R X → False) ∧
    (((h : A X) → Tail (A X) (R X) h) → C X → (C X → A X) → ¬ R X → False) ∧
    ((∃ m : ℕ, ((h : A' X m) → Tail (A' X m) (R X) h) ∧ A' X m ∧ ¬ R X) → False) ∧
    ((∃ m : ℕ, ¬ R X ∧ A' X m ∧ ((h : A' X m) → Tail (A' X m) (R X) h)) → False) ∧
    (((h : D) → Tail D R₀ h) → D → ¬ R₀ → X = X → False) :=
  ⟨fun f d n => n (f d), fun d f n => n (f d), fun n f d => n (f d), fun f d n => n (f d),
    fun f d n => n (f d).1, fun f c cd n => n (f (cd c)), fun ⟨_, f, d, n⟩ => n (f d),
    fun ⟨_, n, d, f⟩ => n (f d), fun f d n _ => n (f d)⟩

/-- The `q13_` premise lists hold at every `X` at chosen predicates: `A R := True` for `q13_non`;
`A R := True`, `R' := False` for `q13_other` and `q13_ex` (`A' X m := True`, `m := 0`);
`A R := False` for `q13_nod`; `A R Q := True` for `q13_impl`; `D R := True` for `q13_free`. -/
theorem q13_hold :
    (∃ (A R : famSpace.Exec () → Prop), ∀ X : famSpace.Exec (),
      ((h : A X) → Tail (A X) (R X) h) ∧ A X) ∧
    (∃ (A R R' : famSpace.Exec () → Prop), ∀ X : famSpace.Exec (),
      ((h : A X) → Tail (A X) (R X) h) ∧ A X ∧ ¬ R' X) ∧
    (∃ (A R : famSpace.Exec () → Prop), ∀ X : famSpace.Exec (),
      ((h : A X) → Tail (A X) (R X) h) ∧ ¬ R X) ∧
    (∃ (A R Q : famSpace.Exec () → Prop), ∀ X : famSpace.Exec (),
      ((h : A X) → Tail (A X) (R X) h) ∧ (((h : A X) → Tail (A X) (R X) h) → Q X) ∧ Q X) ∧
    (∃ (A' : famSpace.Exec () → ℕ → Prop) (R R' : famSpace.Exec () → Prop),
      ∀ X : famSpace.Exec (), ∃ m : ℕ, ((h : A' X m) → Tail (A' X m) (R X) h) ∧ A' X m ∧ ¬ R' X) ∧
    (∃ D R : Prop, ((h : D) → Tail D R h) ∧ D) :=
  ⟨⟨fun _ => True, fun _ => True, fun _ => ⟨fun _ => trivial, trivial⟩⟩,
    ⟨fun _ => True, fun _ => True, fun _ => False, fun _ => ⟨fun _ => trivial, trivial, id⟩⟩,
    ⟨fun _ => False, fun _ => False, fun _ => ⟨fun h => h.elim, id⟩⟩,
    ⟨fun _ => True, fun _ => True, fun _ => True, fun _ =>
      ⟨fun _ => trivial, fun _ => trivial, trivial⟩⟩,
    ⟨fun _ _ => True, fun _ => True, fun _ => False, fun _ => ⟨0, fun _ => trivial, trivial, id⟩⟩,
    ⟨True, True, fun _ => trivial, trivial⟩⟩

-- R6's verdict on each audit 151 H5 fixture (each error cut before the premise's text)
/--
info: R6: GPUCore.Tests.LintJoint3.p13_tail is @[stratum L], concludes with a hang and takes the hypotheses _f
---
info: R6: GPUCore.Tests.LintJoint3.p13_tailr is @[stratum L], concludes with a hang and takes the hypotheses _d
---
info: R6: GPUCore.Tests.LintJoint3.p13_tailn is @[stratum L], concludes with a hang and takes the hypotheses _n
---
info: R6: GPUCore.Tests.LintJoint3.p13_taild is @[stratum L], concludes with a hang and takes the hypotheses _f
---
info: R6: GPUCore.Tests.LintJoint3.p13_and is @[stratum L], concludes with a hang and takes the hypotheses _f
---
info: R6: GPUCore.Tests.LintJoint3.p13_derived is @[stratum L], concludes with a hang and takes the hypotheses _f
---
info: R6: GPUCore.Tests.LintJoint3.p13_ex is @[stratum L], concludes with a hang and takes the hypothesis _h
---
info: R6: GPUCore.Tests.LintJoint3.p13_exr is @[stratum L], concludes with a hang and takes the hypothesis _h
---
info: R6: GPUCore.Tests.LintJoint3.p13_free is @[stratum L], concludes with a hang and takes the hypothesis _f
---
info: R6: GPUCore.Tests.LintJoint3.p13_free is @[stratum L], concludes with a hang and takes the hypothesis _d
---
info: R6: GPUCore.Tests.LintJoint3.p13_free is @[stratum L], concludes with a hang and takes the hypothesis _n
---
info: GPUCore.Tests.LintJoint3.q13_non: no violation
---
info: GPUCore.Tests.LintJoint3.q13_other: no violation
---
info: GPUCore.Tests.LintJoint3.q13_nod: no violation
---
info: GPUCore.Tests.LintJoint3.q13_impl: no violation
---
info: GPUCore.Tests.LintJoint3.q13_ex: no violation
---
info: R6: GPUCore.Tests.LintJoint3.q13_free is @[stratum L], concludes with a hang and takes the hypothesis _f
---
info: R6: GPUCore.Tests.LintJoint3.q13_free is @[stratum L], concludes with a hang and takes the hypothesis _d
-/
#guard_msgs in
#eval show Lean.Elab.Command.CommandElabM Unit from do
  for n in [``p13_tail, ``p13_tailr, ``p13_tailn, ``p13_taild, ``p13_and, ``p13_derived,
      ``p13_ex, ``p13_exr, ``p13_free, ``q13_non, ``q13_other, ``q13_nod, ``q13_impl, ``q13_ex,
      ``q13_free] do
    let saved := (← get).messages
    modify fun s => { s with messages := {} }
    Lean.Elab.Command.elabCommand (← `(#lint_strata $(Lean.mkIdent n)))
    let msgs := (← get).messages.toList
    modify fun s => { s with messages := saved }
    let errs ← (msgs.filter (·.severity == .error)).mapM fun m => m.data.toString
    if errs.isEmpty then Lean.logInfo m!"{n}: no violation"
    for e in errs do Lean.logInfo m!"{(e.splitOn " : ").head!}"

end GPUCore.Tests.LintJoint3

end
