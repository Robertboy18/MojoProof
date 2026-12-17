module

public import GPUCoreTest.Lint
import all GPUCoreTest.Lint

/-!
# R3, R5 and R6 at an `@[irreducible]` alias of `Prop`

Regressions of rule R6 of GPUCore/Lint.lean (`hangEvidenceGaps` and `aboutWitnesses`) for
audit 123 M8 (B194), in a module of their own: GPUCoreTest/Lint.lean is near its length bound,
and the `attribute [irreducible] U V` line below holds for every later command of this module.
Until round 124, R6 read a binder as a hypothesis only when `isProp` held of its type, and
`aboutWitnesses` read an existential's domain and a structure premise's field as a proposition
the same way. `isProp` reads the type's sort at the default transparency (`whnfD`), so at an
`@[irreducible]` alias of `Prop` or `Sort 0` it is `false`: R6 read a hypothesis as a parameter
that the conclusion uses, and a domain or a field as data. The five declarations below conclude
with a hang and take a premise of which no proof exists; each is stated while the aliases
`U := Prop` and `V := Sort 0` are transparent:

1. `bad_false (h : F)`, `F : U := False` (round 123's scratch/s123/b/verify/r6-hid.lean);
2. `bad_ex (X) (h : ∃ _ : G, X = X)`, `G : U := ∀ n : ℕ, n = 0` (r6-hid.lean);
3. `bad_def (h : Off 0)`, `Off n : U := n = n + 1`;
4. `bad_sort0 (h : F0)`, `F0 : V := False`;
5. `bad_struct (X) (h : Both X)`, where the structure `Both X : Prop` has the fields `eq : X = X`
   and `bad : F`.

The transparent controls are the five `#lint_strata` checks before the `attribute` line, where R6
rejects each, at the base 98e849c8 as now. After it, R6 accepted each at 98e849c8
(scratch/s124/b/verify/r6-hid.lean and m8-new.lean; logs/s124/b/verify-base.log). Now R6 reads a
binder as a hypothesis unless `isData` holds of it (the sort of its type, in `whnf` at `.all`, is
never zero), and as a parameter unless `isProp` holds of its type; `aboutWitnesses` reads a domain
or a field as a proposition unless it is data. So each of the five is rejected at both points.

The other readers of a binder that asked `isProp` at the default transparency (audit 123 M8's
other sites) are tested the same way, at the same aliases:

* R5 (`derivationGap`): `derive_f (n) (h : F) (_s : StatedF n h) : BogusF n h` read `h` as a
  parameter, an argument of the clause, at the alias, and `provablyEmpty` does not see `F` empty, so
  R5 accepted `stated_f`, which rests on the vacuous derivation `derive_f` (98e849c8,
  scratch/s124/b/verify/w2.lean, logs/s124/b/verify-w2b-base.log); the `#lint_strata stated_f`
  checks before and after the `attribute` line reject it.
* R3's `takesNoPremise`, `introducesHangAt`, `receivesHang` and `separatesAt`, each at one
  declaration (`l_qx`, `intro_g`, `rh_gh`, `sep_g`), give at the aliases the verdict they give
  while the aliases are transparent; at 98e849c8 each gave the other (`aliasVerdicts`).

Each binder is now a hypothesis, a premise, unless it is data (`isData`), so it fails closed.
These are single examples; the rules they test cover every binder of every declaration R3, R5 and
R6 check.
-/

public section

namespace GPUCore.Tests.LintAlias

open GPUCore GPUCore.Tests.Lint GPUCore.Tests.Footprint

/-! ## The aliases and the five declarations -/

set_option linter.defProp false in
/-- An alias of `Prop`, made `@[irreducible]` below. -/
@[expose] def U := Prop

/-- An alias of `Sort 0`, made `@[irreducible]` below. -/
@[expose] def V := Sort 0

set_option linter.defProp false in
/-- `False`, at the alias `U`. -/
@[expose] def F : U := False

set_option linter.defProp false in
/-- A proposition about no witness, false (`0 = 1` fails), at the alias `U`. -/
@[expose] def G : U := ∀ n : ℕ, n = 0

set_option linter.defProp false in
/-- `n = n + 1`, false at every `n`, at the alias `U`. -/
@[expose] def Off (n : ℕ) : U := n = n + 1

set_option linter.defProp false in
/-- `False`, at the alias `V`. -/
@[expose] def F0 : V := False

/-- A proposition about an execution `X`, with a field `bad : F` of which no proof exists. -/
structure Both (X : famSpace.Exec ()) : Prop where
  /-- An equation about `X`. -/
  eq : X = X
  /-- A proof of `F`. -/
  bad : F

/-- A companion of the denied toy clauses that `famSpec` and `famPM` reach (R3 asks one in the
module of each `@[stratum L]` declaration checked below): `l_hangs_early 0`, with no binder. -/
@[stratum L]
theorem l_comp : Hangs (earlyAt (0 : ℕ)) famSpec famPM := l_hangs_early 0

/-- **Mutant 1.** A hang that takes a proof of `F`, used by its conclusion. -/
@[stratum L]
theorem bad_false (h : F) : Hangs (earlyAt h) famSpec famPM := l_hangs_early 0

/-- **Mutant 2.** A hang whose premise is `G` beside an equation about `X`. -/
@[stratum L]
theorem bad_ex (X : famSpace.Exec ()) (h : ∃ _ : G, X = X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM :=
  h.elim fun g _ => absurd (g 1) Nat.one_ne_zero

/-- **Mutant 3.** A hang that takes a proof of `Off 0`, used by its conclusion. -/
@[stratum L]
theorem bad_def (h : Off 0) : Hangs (earlyAt h) famSpec famPM := l_hangs_early 0

/-- **Mutant 4.** A hang that takes a proof of `F0`, used by its conclusion. -/
@[stratum L]
theorem bad_sort0 (h : F0) : Hangs (earlyAt h) famSpec famPM := l_hangs_early 0

/-- **Mutant 5.** A hang whose premise is `Both X`. -/
@[stratum L]
theorem bad_struct (X : famSpace.Exec ()) (h : Both X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM :=
  False.elim h.bad

/-! ## R5 and R3 at the alias (audit 123 M8's other sites) -/

/-- A toy stated entry, of the clause `StatedF`. -/
def statedFE : Entry :=
  { id := "TOY-STATED-F", kind := "mem",
    ev := .stated { doc := doc, sec := "toy", text := "toy" }, status := .active,
    dir := "equal" }

/-- A toy stated clause over `ℕ` and `F`. -/
@[clause statedFE]
def StatedF (_n : ℕ) (_h : F) : Prop := True

/-- A toy entry derived from `statedFE` by `derive_f`. -/
def bogusFE : Entry :=
  { id := "TOY-BOGUS-F", kind := "mem",
    ev := .derived ["GPUCore.Tests.LintAlias.statedFE"] "GPUCore.Tests.LintAlias.derive_f",
    status := .active, dir := "equal" }

/-- A toy derived clause over `ℕ` and `F`: `False`. -/
@[clause bogusFE]
def BogusF (_n : ℕ) (_h : F) : Prop := False

/-- **Mutant.** The derivation of `BogusF` from `StatedF`; it holds vacuously,
since `F` is `False`. -/
@[stratum E]
theorem derive_f (n : ℕ) (h : F) (_s : StatedF n h) : BogusF n h := h

/-- **Mutant.** A theorem advertised as resting on stated text: `BogusF n h`,
`False`. -/
@[stated_text, stratum E]
theorem stated_f (n : ℕ) (h : F) : BogusF n h := derive_f n h trivial

set_option linter.defProp false in
/-- The components of `l_hangs_early_of`'s hang at `X`, and the denied clause, at the alias `U`. -/
@[expose] def GH {L : famSpace.Launch} (X : famSpace.Exec L) : U :=
  X.Maximal ∧ famPM.Fair X ∧ ¬ famSpace.complete X ∧ ¬ famSpace.killed X ∧ ReadBeforeArrive X

/-- A predicate on executions at the alias `U`, an inductive family that holds at one execution. -/
inductive QX : famSpace.Exec () → U where
  /-- `QX` holds at `⟨0, 1, 0, 0⟩`. -/
  | mk : QX ⟨0, 1, 0, 0⟩

/-- A hang at `earlyAt h` that takes the premise `h : QX X` (`takesNoPremise`). -/
theorem l_qx (X : famSpace.Exec ()) (h : QX X) : Hangs (earlyAt h) famSpec famPM :=
  l_hangs_early 0

/-- `l_hangs_early_of` with an extra premise `G` about no witness (`introducesHangAt`). -/
theorem intro_g {Sem : Semantics famSpace} {L : famSpace.Launch} {X : famSpace.Exec L}
    (hX : X ∈ Sem.execs L)
    (h : X.Maximal ∧ famPM.Fair X ∧ ¬ famSpace.complete X ∧ ¬ famSpace.killed X ∧
      ReadBeforeArrive X) (_g : G) :
    Hangs Sem famSpec famPM :=
  l_hangs_early_of hX h

/-- `l_hangs_early_of` with its premise behind `GH` (`receivesHang`). -/
theorem rh_gh {Sem : Semantics famSpace} {L : famSpace.Launch} {X : famSpace.Exec L}
    (hX : X ∈ Sem.execs L) (h : GH X) : Hangs Sem famSpec famPM :=
  l_hangs_early_of hX h

/-- GPUCoreTest/Lint.lean's `lo_sep_ne` with the premise `G` in place of `X ≠ X`
(`separatesAt`). -/
theorem sep_g {S : ExecSpace} {Sem : Semantics S} {Sp : Spec S} (O : CudaObs S)
    {L : S.Launch} (hL : L ∈ Sp.admits) {X : S.Exec L} (hX : X ∈ Sem.execs L)
    (h : X.Maximal ∧ (cudaStated O).Fair X ∧ ¬ S.complete X ∧ ¬ S.killed X) {a : S.Agent}
    (ha : LaunchOrderGuaranteed O L {b | S.started X b} {b | ¬ S.done X b} a)
    (hn : ¬ S.infinite X a ∧ ¬ S.done X a ∧ ¬ S.blocked X a) (_g : G) :
    Hangs Sem Sp (cudaStated O) ∧ ¬ (launchOrder O).Fair X :=
  ⟨⟨L, hL, X, hX, h⟩, launchOrder_not_fair O h.2.2.2 ha hn⟩

open Lean Meta in
/-- The verdicts `takesNoPremise l_qx`, `introducesHangAt ReadBeforeArrive intro_g`,
`receivesHang rh_gh` and `separatesAt LaunchOrderGuaranteed sep_g`, in order. -/
meta def aliasVerdicts : MetaM (List Bool) := do
  let ty n := do return (← getConstInfo n).type
  return [← takesNoPremise (← ty ``l_qx), ← introducesHangAt ``ReadBeforeArrive (← ty ``intro_g),
    ← receivesHang (← ty ``rh_gh), ← separatesAt ``LaunchOrderGuaranteed (← ty ``sep_g)]

/-! ## The transparent controls: R3, R5 and R6 reject each -/

/--
error: R6: GPUCore.Tests.LintAlias.bad_false is @[stratum L], concludes with a hang and takes the hypothesis h : F, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintAlias.bad_ex is @[stratum L], concludes with a hang and takes the hypothesis h : ∃ (_ : G), X = X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintAlias.bad_def is @[stratum L], concludes with a hang and takes the hypothesis h : Off 0, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintAlias.bad_sort0 is @[stratum L], concludes with a hang and takes the hypothesis h : F0, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintAlias.bad_struct is @[stratum L], concludes with a hang and takes the hypothesis h : Both X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
-/
#guard_msgs in
#lint_strata bad_false bad_ex bad_def bad_sort0 bad_struct

/-- error: R5: GPUCore.Tests.LintAlias.stated_f is @[stated_text] and reaches the clause GPUCore.Tests.LintAlias.BogusF, whose derived entry TOY-BOGUS-F is not derived: a hypothesis of its proof GPUCore.Tests.LintAlias.derive_f (its head is GPUCore.Tests.LintAlias.F) is not a clause that holds one of its premises -/
#guard_msgs in
#lint_strata stated_f

-- `l_qx` takes a premise, `intro_g`'s premise `G` is about no witness, `rh_gh` receives its hang
-- and `sep_g`'s premise `G` is about no witness.
/-- info: [false, false, true, false] -/
#guard_msgs in
#eval aliasVerdicts

attribute [irreducible] U V

/-! ## At the irreducible aliases: R3, R5 and R6 reject each -/

-- `isProp` (default transparency) sees no proposition at `F`, `G`, `Off 0` or `F0`; `isData`
-- (the sort at `.all`) sees no datum in a local of any of them.
/-- info: [(false, false), (false, false), (false, false), (false, false)] -/
#guard_msgs in
open Lean Meta in
#eval show MetaM (List (Bool × Bool)) from
  [mkConst ``F, mkConst ``G, mkApp (mkConst ``Off) (mkNatLit 0), mkConst ``F0].mapM fun t =>
    withLocalDeclD `h t fun h => return (← isProp t, ← isData h)

-- The same five verdicts; the delaborator, which does not see that `G` is a proposition either,
-- prints `bad_ex`'s premise with the binder's name.
/--
error: R6: GPUCore.Tests.LintAlias.bad_false is @[stratum L], concludes with a hang and takes the hypothesis h : F, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintAlias.bad_ex is @[stratum L], concludes with a hang and takes the hypothesis h : ∃ x, X = X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintAlias.bad_def is @[stratum L], concludes with a hang and takes the hypothesis h : Off 0, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintAlias.bad_sort0 is @[stratum L], concludes with a hang and takes the hypothesis h : F0, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintAlias.bad_struct is @[stratum L], concludes with a hang and takes the hypothesis h : Both X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
-/
#guard_msgs in
#lint_strata bad_false bad_ex bad_def bad_sort0 bad_struct

-- R5 reads `derive_f`'s binder `h : F` as a hypothesis, not a parameter, and rejects `stated_f`
-- as before the `attribute` line (accepted at 98e849c8).
/-- error: R5: GPUCore.Tests.LintAlias.stated_f is @[stated_text] and reaches the clause GPUCore.Tests.LintAlias.BogusF, whose derived entry TOY-BOGUS-F is not derived: a hypothesis of its proof GPUCore.Tests.LintAlias.derive_f (its head is GPUCore.Tests.LintAlias.F) is not a clause that holds one of its premises -/
#guard_msgs in
#lint_strata stated_f

-- The four verdicts before the `attribute` line (`[true, true, false, true]` at 98e849c8).
/-- info: [false, false, true, false] -/
#guard_msgs in
#eval aliasVerdicts

/-! ## `isData` at `imax`

`Level.isNeverZero (imax l₁ l₂)` is `isNeverZero l₂`: a function type whose codomain is data is
data whatever its domain's sort, and one whose codomain may be a proposition is not. With
`α : Sort u` and `β : Type`, `α → β : Sort (imax u 1)` is never zero, `β → α : Sort (imax 1 u)`
is not; so a local of the first is a datum and one of the second is not (`u = 0` makes it a
proof). -/

/-- info: (true, false) -/
#guard_msgs in
open Lean Meta in
#eval show MetaM (Bool × Bool) from do
  let u := mkLevelParam `u
  withLocalDeclD `α (mkSort u) fun α => withLocalDeclD `β (mkSort Level.one) fun β => do
    let d ← withLocalDeclD `f (← mkArrow α β) isData
    let p ← withLocalDeclD `g (← mkArrow β α) isData
    return (d, p)

end GPUCore.Tests.LintAlias

end
