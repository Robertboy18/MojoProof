module
public import GPUCoreTest.Lint
import all GPUCoreTest.Lint

/-!
# R6's inhabitation checks at a search that runs out of the default budget

Regressions for the first step of `domainShownInhabitedS` (GPUCore/LintWalk.lean).
Until round 169 that step, `provablyInhabited`, read every throw as `false`, so at a domain that
is not a proposition a caught budget error gave `unproved`: `Nonempty (Deep 0)` below runs out of
`synthInstance.maxHeartbeats` at the default (each instance `Nonempty (Deep n)` asks for
`Nonempty (Deep (n + 1))`), and at the base 72dbf676 `provablyInhabited (Deep 0)` was `false`,
`domainShownInhabitedS (Deep 0)` was `unproved` and `blocksGuard 16 (Deep 0 → Empty)` was `false`
(logs/s169/a/verify-base2.log, scratch/s169/a/verify/routea.lean). Now `provablyInhabitedS` reads
an error that `budgetThrow` reads as `unknown`, `domainShownInhabitedS` returns that `unknown`,
`blocksGuardIn` reads a function type whose domain is `unknown` as blocking, and
`aboutWitnessesIn` passes no guard there (fail closed). The Boolean wrappers `provablyInhabited`
and `domainShownInhabited` are `false` at `unknown`, as before. The instance is local to this
file, so no other module's search meets it. `Unit` is the control.

The last guards call `aboutWitnessesIn` itself, unguarded as R6's
`aboutWitnessesAlone` calls it, at the hypothesis `x = 1 → ∃ _ : (D → PtN x), x = x` about the
witness `x` (a guard that can fail, then a witness of a function type into `PtN x`, which has a
value at the index `0` only): at `D := Deep 0` it is `false`, as at `D := Unit`, whose domain is
shown inhabited at once, and as at `D := AtD 0`, which is inhabited (`AtD.z 0`) but has no
instance, so its search fails at once. At 72dbf676 it was `true` at `Deep 0`
(scratch/s170/a/verify/m5c.lean, logs/s170/a/probe2.log): the search that ran out was read as the
one that fails; and until round 171 it was `true` at `AtD 0`, where a search that failed was read
as a domain that may be empty. And at the verdict: R6
(`ruleR6`, each call its own command at the default budgets) rejects `mv_p`, which takes
`ToyExec.write X = 1 → ∃ _ : (Deep 0 → PtN (ToyExec.write X)), X = X`, as it rejects `mv_pu` (the
domain `Unit`) and `mv_pa` (the domain `AtD 0`), whose hypotheses are both `ToyExec.write X ≠ 1`
(the examples below: at `ToyExec.write X = 1` the function applied to `()` or to `AtD.z 0` is a
value of `PtN 1`, which has none). At 72dbf676 R6 accepted `mv_p`, in 120068 thousand heartbeats
(scratch/s170/a/verify/m5d.lean, logs/s170/a/probe3.log; 140320 thousand at the lane), and until
round 171 it accepted `mv_pa` (scratch/s171/a/verify/h6.lean, logs/s171/a/base-h6.log).
-/
namespace GPUCore.Tests.LintBudget2

open GPUCore

/-- A type of the tests' own, inhabited, whose `Nonempty` search below does not end. -/
structure Deep (n : ℕ) : Type where
  /-- Its one field. -/
  v : ℕ

/-- `Nonempty (Deep n)` from `Nonempty (Deep (n + 1))`: a search for `Nonempty (Deep 0)` asks
for `Deep 1`, `Deep 2` and so on until it runs out of `synthInstance.maxHeartbeats`. -/
local instance deepUp {n : ℕ} [Nonempty (Deep (n + 1))] : Nonempty (Deep n) := ⟨⟨0⟩⟩

/-- A family with a value at every index and no instance. -/
inductive AtD : ℕ → Type where
  | z (n : ℕ) : AtD n

/-- A family with a value at the index `0` only. -/
inductive PtN : ℕ → Type where
  | z : PtN 0

-- `provablyInhabitedS` and its wrapper at `Deep 0`, at the default budget.
/--
info: "provablyInhabitedS GPUCore.Shown.unknown; provablyInhabited false"
-/
#guard_msgs in
open Lean Elab Term Meta in
#eval show TermElabM String from do
  let ty ← elabType (← `(Deep 0))
  return s!"provablyInhabitedS {repr (← provablyInhabitedS ty)}; provablyInhabited {← provablyInhabited ty}"

-- `domainShownInhabitedS` and its wrapper at `Deep 0`, a domain that is not a proposition.
/--
info: "domainShownInhabitedS GPUCore.Shown.unknown; domainShownInhabited false"
-/
#guard_msgs in
open Lean Elab Term Meta in
#eval show TermElabM String from do
  let ty ← elabType (← `(Deep 0))
  return s!"domainShownInhabitedS {repr (← domainShownInhabitedS ty)}; domainShownInhabited {← domainShownInhabited ty}"

-- `blocksGuard` at a function type from `Deep 0`: blocking, as at a domain shown inhabited.
/--
info: "blocksGuard true"
-/
#guard_msgs in
open Lean Elab Term Meta in
#eval show TermElabM String from do
  let ty ← elabType (← `(Deep 0 → Empty))
  return s!"blocksGuard {← blocksGuard 16 ty}"

-- The control `Unit`, and `Empty`, whose search fails with no throw.
/--
info: "Unit: provablyInhabitedS GPUCore.Shown.proved, domainShownInhabitedS GPUCore.Shown.proved, blocksGuard true; Empty: provablyInhabitedS GPUCore.Shown.unproved, domainShownInhabitedS GPUCore.Shown.unproved, blocksGuard false"
-/
#guard_msgs in
open Lean Elab Term Meta in
#eval show TermElabM String from do
  let u ← elabType (← `(Unit))
  let e ← elabType (← `(Empty))
  let fu ← elabType (← `(Unit → Empty))
  let fe ← elabType (← `(Empty → Empty))
  return s!"Unit: provablyInhabitedS {repr (← provablyInhabitedS u)}, domainShownInhabitedS {repr (← domainShownInhabitedS u)}, blocksGuard {← blocksGuard 16 fu}; Empty: provablyInhabitedS {repr (← provablyInhabitedS e)}, domainShownInhabitedS {repr (← domainShownInhabitedS e)}, blocksGuard {← blocksGuard 16 fe}"

-- Audit 169 M5 (a): `aboutWitnessesIn` at a hypothesis whose witness is a function from `Deep 0`.
/--
info: "x = 1 → ∃ _ : (Deep 0 → PtN x), x = x: false"
-/
#guard_msgs in
open Lean Elab Term Meta in
#eval show TermElabM String from do
  let e ← elabTerm (← `(fun x : ℕ => x = 1 → ∃ _ : (Deep 0 → PtN x), x = x)) none
  synthesizeSyntheticMVarsNoPostponing
  lambdaTelescope (← instantiateMVars e) fun xs b => do
    let r ← aboutWitnessesIn #[xs[0]!.fvarId!] #[] false false 16 b
    return s!"x = 1 → ∃ _ : (Deep 0 → PtN x), x = x: {r}"

-- The controls `Unit`, shown inhabited at once, and `AtD 0`, inhabited but its search fails at once.
/--
info: "Unit: false; AtD 0: false"
-/
#guard_msgs in
open Lean Elab Term Meta in
#eval show TermElabM String from do
  let read (e : Term) : TermElabM Bool := do
    let e ← elabTerm e none
    synthesizeSyntheticMVarsNoPostponing
    lambdaTelescope (← instantiateMVars e) fun xs b =>
      aboutWitnessesIn #[xs[0]!.fvarId!] #[] false false 16 b
  let u ← read (← `(fun x : ℕ => x = 1 → ∃ _ : (Unit → PtN x), x = x))
  let a ← read (← `(fun x : ℕ => x = 1 → ∃ _ : (AtD 0 → PtN x), x = x))
  return s!"Unit: {u}; AtD 0: {a}"

open GPUCore.Tests.Lint GPUCore.Tests.Footprint in
/-- A hang that takes a guarded hypothesis whose witness is a function from `Deep 0` into `PtN`. -/
@[stratum L]
theorem mv_p (X : famSpace.Exec ())
    (_h : ToyExec.write X = 1 → ∃ _ : (Deep 0 → PtN (ToyExec.write X)), X = X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM :=
  l_hangs_early 0

open GPUCore.Tests.Lint GPUCore.Tests.Footprint in
/-- `mv_p` at the domain `Unit`, shown inhabited at once. -/
@[stratum L]
theorem mv_pu (X : famSpace.Exec ())
    (_h : ToyExec.write X = 1 → ∃ _ : (Unit → PtN (ToyExec.write X)), X = X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM :=
  l_hangs_early 0

open GPUCore.Tests.Lint GPUCore.Tests.Footprint in
/-- `mv_p` at the domain `AtD 0`, inhabited (`AtD.z 0`) but its search fails at once. -/
@[stratum L]
theorem mv_pa (X : famSpace.Exec ())
    (_h : ToyExec.write X = 1 → ∃ _ : (AtD 0 → PtN (ToyExec.write X)), X = X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM :=
  l_hangs_early 0

-- `mv_pu`'s hypothesis is `ToyExec.write X ≠ 1`, at every `X`.
open GPUCore.Tests.Lint GPUCore.Tests.Footprint in
example (X : famSpace.Exec ()) :
    (ToyExec.write X = 1 → ∃ _ : (Unit → PtN (ToyExec.write X)), X = X) ↔
      ToyExec.write X ≠ 1 := by
  constructor
  · intro h hw
    obtain ⟨f, _⟩ := h hw
    have p := f ()
    rw [hw] at p
    cases p
  · intro hne hw
    exact absurd hw hne

-- And so is `mv_pa`'s.
open GPUCore.Tests.Lint GPUCore.Tests.Footprint in
example (X : famSpace.Exec ()) :
    (ToyExec.write X = 1 → ∃ _ : (AtD 0 → PtN (ToyExec.write X)), X = X) ↔
      ToyExec.write X ≠ 1 := by
  constructor
  · intro h hw
    obtain ⟨f, _⟩ := h hw
    have p := f (AtD.z 0)
    rw [hw] at p
    cases p
  · intro hne hw
    exact absurd hw hne

-- Audit 169 M5 (b): R6's verdict at `mv_p`, at the default budgets: rejected.
/--
info: "mv_p: 1 R6 violation(s)"
-/
#guard_msgs in
open Lean Elab Term Meta in
#eval show TermElabM String from do
  let v ← ruleR6 ``mv_p (← getConstInfo ``mv_p) (stratumOf? (← getEnv) ``mv_p)
  return s!"mv_p: {v.size} R6 violation(s)"

-- The control `mv_pu`: rejected.
/--
info: "mv_pu: 1 R6 violation(s)"
-/
#guard_msgs in
open Lean Elab Term Meta in
#eval show TermElabM String from do
  let v ← ruleR6 ``mv_pu (← getConstInfo ``mv_pu) (stratumOf? (← getEnv) ``mv_pu)
  return s!"mv_pu: {v.size} R6 violation(s)"

-- `mv_pa`, whose hypothesis is `mv_pu`'s (the examples above): rejected, as `mv_pu` is.
/--
info: "mv_pa: 1 R6 violation(s)"
-/
#guard_msgs in
open Lean Elab Term Meta in
#eval show TermElabM String from do
  let v ← ruleR6 ``mv_pa (← getConstInfo ``mv_pa) (stratumOf? (← getEnv) ``mv_pa)
  return s!"mv_pa: {v.size} R6 violation(s)"

end GPUCore.Tests.LintBudget2
