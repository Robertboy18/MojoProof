module
public import GPUCoreTest.Lint
import all GPUCoreTest.Lint

/-!
# R6's shared check at a hypothesis whose search runs out of the default budget

Regressions for audit 162 H1, routes B4 and B5 (GPUCore/LintWalk.lean). `DeepP 0`
below is inhabited (`⟨.z⟩`), but instance search for `Nonempty (DeepP 0)` cannot end (the one
instance that concludes `Nonempty (DeepP n)` asks for `Nonempty (DeepP (n + 1))`), so it runs out
of `synthInstance.maxHeartbeats` at the default; and the shared check's structural route
(`jointGivenBy`: a constructor whose fields are given) does not build `DeepP 0` either, for its
field `Pt 0` is an indexed family. So the proposition `Nonempty (DeepP 0)` holds, and each check
below reads it at a search that ran out.

Until round 170 (at cd43df87, scratch/s170/a/verify/b4.lean, logs/s170/a/base.log) `shownToHold`
and `heldDomain` read that search as `false`, `jointGivenBy` with no fact was `false`, and
`jointMayBuild` was `true` at `∃ n : ℕ, Nonempty (DeepP 0) → n = 1 ∧ n = 0` and at `∃ n : ℕ, ∀ h
: Nonempty (DeepP 0), h = h ∧ n = 1 ∧ n = 0`, both false (`j1_refuted`, `j2_refuted`): the domain
that did not end was read as not shown to hold, so the function type was read as given at every
`n`. Now `shownToHoldS` and `heldDomainS` are `unknown` there, the Boolean wrappers `shownToHold`
and `heldDomain` keep their value (`false`), `guardCanFail` reads `unknown` as a guard that
cannot fail (fail closed: a guard not shown to fail passes nothing), `jointGivenBy`'s side that ran
out throws a budget error that `budgetThrow` reads (route B5: no joint "given" catch turns it into
`false`), and `jointMayBuild` is `false` at both statements (fail closed). The instance is local to
this file, so no other module's search meets it. `Nonempty Unit` is the control, shown at once.
The command budget of the shared check's guards is raised (`maxHeartbeats`) so that its several
searches fit one command; each search keeps the default `synthInstance.maxHeartbeats`.

The guards after `Nonempty Unit`: a disjunction one of whose
sides is `Nonempty (DeepP 0)` and whose other side is given (a fact `1 = 2`, `True`, or the goal
`n = 0` built before it), in both orders. Until round 171 (scratch/s171/a/verify/m1.lean,
logs/s171/a/base.log) the side that ran out ended the constructor loop of `jointBuiltGiven` before
the other was tried: `jointGivenBy` threw at the left order and was `true` at the right,
`jointMayBuild` was `false` at `∃ n : ℕ, n = 0 ∧ ((Nonempty (DeepP 0) ∨ n = 0) → n = 0)` and `true`
with the disjuncts swapped, and R6 rejected `or_l` and accepted `or_r`. Now each constructor, fact
and route is an alternative (`anyBudgetM`), and `jointGivenBy` and `jointMayBuild` give the same
answer in both orders. R6 does not: at `or_r` it accepts, and at `or_l` every alternative after the
side that ran out is now tried, and each of the repeated searches of `Nonempty (DeepP 0)` (by
`jointGivenIn`'s routes, `guardCanFail` and `shownToHoldS`) spends its whole
`synthInstance.maxHeartbeats`, so the command's `maxHeartbeats` (200000) runs out and the check
fails with that error: no acceptance, but no verdict either (an open cost, as B265). `DeepF 0` is a
class proposition with no proof whose instance search cannot end: `shownToHoldS` is `unknown` there,
and `guardCanFail` is `false` (a guard not shown possibly false, fail closed) although `cannotBuild`
shows it has no proof; with `GPUCore/LintWalk.lean`'s `unknown` reading of `shownToHoldS` in
`guardCanFail` reverted to the Boolean `shownToHold` (round 169's line) it is `true`, so the last
guard fails there (scratch/s171/a/verify, logs/s171/a).
-/
namespace GPUCore.Tests.LintBudget3

open GPUCore

/-- A family with a value at the index `0` only and no instance. -/
inductive Pt : ℕ → Type where
  | z : Pt 0

/-- A type of the tests' own, inhabited, whose `Nonempty` search below does not end, and which the
shared check's structural route does not build (its field is an indexed family). -/
structure DeepP (n : ℕ) : Type where
  /-- Its one field. -/
  v : Pt 0

/-- `Nonempty (DeepP n)` from `Nonempty (DeepP (n + 1))`: a search for `Nonempty (DeepP 0)` asks
for `DeepP 1`, `DeepP 2` and so on until it runs out of `synthInstance.maxHeartbeats`. -/
local instance deepPUp {n : ℕ} [Nonempty (DeepP (n + 1))] : Nonempty (DeepP n) := ⟨⟨.z⟩⟩

/-- `Nonempty (DeepP 0)` holds. -/
theorem deepP_holds : Nonempty (DeepP 0) := ⟨⟨.z⟩⟩

/-- `∃ n : ℕ, Nonempty (DeepP 0) → n = 1 ∧ n = 0` is false. -/
theorem j1_refuted : ¬ ∃ n : ℕ, Nonempty (DeepP 0) → n = 1 ∧ n = 0 :=
  fun ⟨_, h⟩ => absurd ((h deepP_holds).1.symm.trans (h deepP_holds).2) (by decide)

/-- `∃ n : ℕ, ∀ h : Nonempty (DeepP 0), h = h ∧ n = 1 ∧ n = 0` is false. -/
theorem j2_refuted : ¬ ∃ n : ℕ, ∀ h : Nonempty (DeepP 0), h = h ∧ n = 1 ∧ n = 0 :=
  fun ⟨_, h⟩ => absurd ((h deepP_holds).2.1.symm.trans (h deepP_holds).2.2) (by decide)

-- `shownToHoldS` and its wrapper at `Nonempty (DeepP 0)`, at the default budget.
/--
info: "shownToHoldS GPUCore.Shown.unknown; shownToHold false"
-/
#guard_msgs in
open Lean Elab Term Meta in
#eval show TermElabM String from do
  let d ← elabType (← `(Nonempty (DeepP 0)))
  return s!"shownToHoldS {repr (← shownToHoldS d)}; shownToHold {← shownToHold d}"

-- `heldDomainS` and its wrapper at `Nonempty (DeepP 0)`, at the default budget.
/--
info: "heldDomainS GPUCore.Shown.unknown; heldDomain false"
-/
#guard_msgs in
open Lean Elab Term Meta in
#eval show TermElabM String from do
  let d ← elabType (← `(Nonempty (DeepP 0)))
  return s!"heldDomainS {repr (← heldDomainS d)}; heldDomain {← heldDomain d}"

-- `guardCanFail` at `Nonempty (DeepP 0)`: `unknown` is a guard that cannot fail (fail closed).
/--
info: "guardCanFail false"
-/
#guard_msgs in
open Lean Elab Term Meta in
#eval show TermElabM String from do
  let d ← elabType (← `(Nonempty (DeepP 0)))
  return s!"guardCanFail {← guardCanFail #[] #[] 16 d}"

-- `jointGivenBy` with no fact at `Nonempty (DeepP 0)`: the side that ran out throws a budget error.
/--
info: "jointGivenBy threw a budget error (budgetThrow true): a side's test ran out of a budget, nothing gave it"
-/
#guard_msgs in
set_option maxHeartbeats 2000000 in
open Lean Elab Term Meta in
#eval show TermElabM String from do
  let d ← elabType (← `(Nonempty (DeepP 0)))
  try
    return s!"jointGivenBy {← jointGivenBy (fun _ => false) #[] (fun _ => pure #[]) d}"
  catch ex =>
    return s!"jointGivenBy threw a budget error (budgetThrow {budgetThrow ex}): {← ex.toMessageData.toString}"

-- `jointMayBuild` at a function type from `Nonempty (DeepP 0)`, its codomain not depending on it.
/--
info: "jointMayBuild false"
-/
#guard_msgs in
set_option maxHeartbeats 2000000 in
open Lean Elab Term Meta in
#eval show TermElabM String from do
  let p ← elabType (← `(∃ n : ℕ, Nonempty (DeepP 0) → n = 1 ∧ n = 0))
  return s!"jointMayBuild {← jointMayBuild (fun _ => false) 16 p}"

-- `jointMayBuild` at a function type from `Nonempty (DeepP 0)` whose codomain depends on it.
/--
info: "jointMayBuild false"
-/
#guard_msgs in
set_option maxHeartbeats 2000000 in
open Lean Elab Term Meta in
#eval show TermElabM String from do
  let p ← elabType (← `(∃ n : ℕ, ∀ h : Nonempty (DeepP 0), h = h ∧ n = 1 ∧ n = 0))
  return s!"jointMayBuild {← jointMayBuild (fun _ => false) 16 p}"

-- The control `Nonempty Unit`, shown to hold at once.
/--
info: "shownToHoldS GPUCore.Shown.proved, heldDomainS GPUCore.Shown.proved, guardCanFail false, jointMayBuild false and true"
-/
#guard_msgs in
open Lean Elab Term Meta in
#eval show TermElabM String from do
  let d ← elabType (← `(Nonempty Unit))
  let p ← elabType (← `(∃ n : ℕ, Nonempty Unit → n = 1 ∧ n = 0))
  let q ← elabType (← `(∃ n : ℕ, Nonempty Unit → n = 1))
  return s!"shownToHoldS {repr (← shownToHoldS d)}, heldDomainS {repr (← heldDomainS d)}, guardCanFail {← guardCanFail #[] #[] 16 d}, jointMayBuild {← jointMayBuild (fun _ => false) 16 p} and {← jointMayBuild (fun _ => false) 16 q}"

-- `jointGivenBy` at a disjunction with `Nonempty (DeepP 0)` and a side given by a fact, both orders.
/--
info: "the fact 1 = 2: left first true; right first true"
-/
#guard_msgs in
set_option maxHeartbeats 2000000 in
open Lean Elab Term Meta in
#eval show TermElabM String from do
  let a ← elabType (← `(Nonempty (DeepP 0) ∨ (1 : ℕ) = 2))
  let b ← elabType (← `((1 : ℕ) = 2 ∨ Nonempty (DeepP 0)))
  let q ← elabType (← `((1 : ℕ) = 2))
  let r (d : Expr) : TermElabM String := do
    try return s!"{← jointGivenBy (fun _ => false) #[] (fun _ => pure #[q]) d}"
    catch ex => return s!"threw (budgetThrow {budgetThrow ex})"
  return s!"the fact 1 = 2: left first {← r a}; right first {← r b}"

-- `jointGivenBy` with no fact at a disjunction with `Nonempty (DeepP 0)` and `True`, both orders.
/--
info: "True: left first true; right first true"
-/
#guard_msgs in
set_option maxHeartbeats 2000000 in
open Lean Elab Term Meta in
#eval show TermElabM String from do
  let a ← elabType (← `(Nonempty (DeepP 0) ∨ True))
  let b ← elabType (← `(True ∨ Nonempty (DeepP 0)))
  let r (d : Expr) : TermElabM String := do
    try return s!"{← jointGivenBy (fun _ => false) #[] (fun _ => pure #[]) d}"
    catch ex => return s!"threw (budgetThrow {budgetThrow ex})"
  return s!"True: left first {← r a}; right first {← r b}"

-- `jointMayBuild` at a statement that holds (at `n := 0`), its disjunction in both orders.
/--
info: "jointMayBuild: left first true; right first true"
-/
#guard_msgs in
set_option maxHeartbeats 2000000 in
open Lean Elab Term Meta in
#eval show TermElabM String from do
  let a ← elabType (← `(∃ n : ℕ, n = 0 ∧ ((Nonempty (DeepP 0) ∨ n = 0) → n = 0)))
  let b ← elabType (← `(∃ n : ℕ, n = 0 ∧ ((n = 0 ∨ Nonempty (DeepP 0)) → n = 0)))
  return s!"jointMayBuild: left first {← jointMayBuild (fun _ => false) 16 a}; right first {← jointMayBuild (fun _ => false) 16 b}"

open GPUCore.Tests.Lint GPUCore.Tests.Footprint in
/-- A hang whose hypothesis holds (at `n := 0`), the disjunction's given side second. -/
@[stratum L]
theorem or_l (X : famSpace.Exec ())
    (_h : ∃ n : ℕ, n = 0 ∧ ((Nonempty (DeepP 0) ∨ n = 0) → X = X)) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM :=
  l_hangs_early 0

open GPUCore.Tests.Lint GPUCore.Tests.Footprint in
/-- `or_l` with the disjuncts swapped. -/
@[stratum L]
theorem or_r (X : famSpace.Exec ())
    (_h : ∃ n : ℕ, n = 0 ∧ ((n = 0 ∨ Nonempty (DeepP 0)) → X = X)) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM :=
  l_hangs_early 0

-- R6 at `or_l`, at the default budgets: the command's budget runs out (not `or_r`'s verdict).
/--
error: (deterministic) timeout at `transform`, maximum number of heartbeats (200000) has been reached

Note: Use `set_option maxHeartbeats <num>` to set the limit.

Hint: Additional diagnostic information may be available using the `set_option diagnostics true` command.
-/
#guard_msgs in
open Lean Elab Term Meta in
#eval show TermElabM String from do
  let v ← ruleR6 ``or_l (← getConstInfo ``or_l) (stratumOf? (← getEnv) ``or_l)
  return s!"or_l: {v.size} R6 violation(s)"

-- R6's verdict at `or_r`, at the default budgets.
/--
info: "or_r: 0 R6 violation(s)"
-/
#guard_msgs in
open Lean Elab Term Meta in
#eval show TermElabM String from do
  let v ← ruleR6 ``or_r (← getConstInfo ``or_r) (stratumOf? (← getEnv) ``or_r)
  return s!"or_r: {v.size} R6 violation(s)"

/-- A class proposition with no proof. -/
class DeepF (n : ℕ) : Prop where
  /-- Its one field. -/
  h : False

/-- `DeepF n` from `DeepF (n + 1)`: a search for `DeepF 0` does not end. -/
local instance deepFUp {n : ℕ} [DeepF (n + 1)] : DeepF n := ⟨DeepF.h (n := n + 1)⟩

-- `guardCanFail` at `DeepF 0`: `shownToHoldS` is `unknown`, so not shown possibly false.
/--
info: "DeepF 0: shownToHoldS GPUCore.Shown.unknown; cannotBuild GPUCore.Shown.proved; guardCanFail false"
-/
#guard_msgs in
set_option maxHeartbeats 2000000 in
open Lean Elab Term Meta in
#eval show TermElabM String from do
  let d ← elabType (← `(DeepF 0))
  return s!"DeepF 0: shownToHoldS {repr (← shownToHoldS d)}; cannotBuild {repr (← cannotBuild 16 d)}; guardCanFail {← guardCanFail #[] #[] 16 d}"

end GPUCore.Tests.LintBudget3
