module

public import GPUCore.Progress
public meta import GPUCore.Footprint
public meta import GPUCore.Evidence
public meta import GPUCore.LintLimits
public meta import Lean.Elab.Command

/-! # How the strata linter reads binders, domains and hidden constants

Readers of one type or expression that the rules of GPUCore/Lint.lean use, and that keep no
linter state, in a module of their own (moved from GPUCore/Lint.lean in round 125, which keeps
that module under its length bound; their names are unchanged; since round 165 the evidence checks
`kernelAcceptsSafe` and `trustedEvidence` and the reading `budgetThrow` are in
GPUCore/LintLimits.lean):

* `provablyEmpty`: a binder's type is shown empty (instance search for `IsEmpty`, or simp), by a
  checked proof whose axioms are checked;
* `isData`: a term is shown to be no proof (the sort of its type, in `whnf` at `.all`, is never
  zero);
* `provablyInhabited`: a type is shown inhabited (instance search for `Nonempty`, with no local
  instance and an instance whose axioms are checked);
* `projConstrained` and `leftAbstract`: a projection is constrained by the rest of its structure (a
  proof field, or a field tied to it), and a type is left abstract by the statement
  (a local, or an unconstrained projection of a local structure, as `S.Agent`);
* `modulesImporting`: the modules that import a constant's module;
* `isProposition`: a type is shown a proposition (its sort, in `whnf` at `.all`, is always zero);
* `holdsSort` and `mayBePredicate`: a value of a type may be, return or hold a type or a
  proposition, so a constant whose value is not visible may hide a predicate (  audit 125 M2);
* `reachesAnyIn`: an expression reaches one of some constants, through every definition of some
  modules, failing closed at a hidden predicate;
* `aboutWitnessesIn` and `aboutWitnessesOf` (`aboutWitnesses` and `aboutWitnessesAlone` in
  GPUCore/LintJointly.lean since round 163): a premise of a hang statement is a property of its
  witnesses alone, every type it reads that is not shown a proposition shown inhabited, left
  abstract or a structure each of whose fields is such, a hypothesis a guard only in a proposition,
  an impossible conclusion accepted only under a guard that can fail, and a guard passing a type
  that is not a proposition only when the type does not block one (audit 124 H3 to audit 137 H4);
* `shownToHoldS` and `shownToHold`: a hypothesis shown to hold, so a guard that cannot fail
 , as a `Shown` and as `proved`;
* `dropFixedArgs`: an expression with the arguments that a later argument's type fixes dropped, so
  that a witness met only in the type of an input (`X` at `p.n`, `p : PickN X`) is not mentioned
 ;
* `provablyEmptyS`, `provablyInhabitedS` and `domainShownInhabitedS`: `provablyEmpty`,
  `provablyInhabited` and `domainShownInhabited` as a `Shown`, `unknown` when a step throws at a
  resource limit and its `catch` catches the error (each route of `provablyEmptyS`, the search of
  `provablyInhabitedS`, and both steps of `domainShownInhabitedS`, whose first step is
  `provablyInhabitedS`; a `catch` here is `MetaM`'s, `Core.tryCatch`, Lean v4.36 CoreM.lean:1013,
  which rethrows an interrupt and a raw runtime `maxHeartbeats` or `maxRecDepth` exception at :1017;
  such an exception escapes every check of this module and fails the lint command);
* `domainShownInhabited`, `blocksGuard` and `blocksGuardIn`: a data type that no guard passes, a
  function type whose domain is not shown empty, a type shown to have no value or an inductive type
  each of whose constructors has a field that is such or cannot be built, an indexed family's
  constructors read at its indices and one that is not shown to fit failing closed (  audit 133 M2);
* `Shown`, `Shown.anyM` and `Shown.allM`: the three-valued result of a search that can run out
  (`proved`, `unproved`, `unknown`); `anyBudgetM`: a search over alternatives, one
  that runs out of a budget leaving the next, its error rethrown when none succeeds;
* `ctorHead?`, `resolveIn`, `apartAll` and `apart`: equations between terms that have no solution,
  read together (constructors disjoint and injective), and two terms that are apart
 ;
* `atCtor` and `atCtorHere`: a constructor of an indexed family read at the family's indices
  (excluded when its indices and the family's have no solution together, read at its remaining
  fields when it unifies);
* `cannotBuild`, `cannotBuildIn`, `fieldsCannotBuild`, `ctorCannotBuild` and `ctorCannotBuildIn`: a
  type shown to have no value by its constructors (none, or each with a field shown to have no
  value or shown empty, an indexed family's at its indices, a recursive type's occurrences on the
  path read as having none), and a constructor that cannot be built, `unknown` when the fuel runs
  out or a step throws;
* `heldDomainS`, `heldDomain`, `jointMVars`, `jointValue`, `jointAbstract`, `jointFacts`,
  `jointGivenBy` (with its private worker `jointGivenIn`), `jointGiven`, `jointRigidHead?`,
  `jointLaterPasses`, `jointSides`, `jointGoalsIn`, `jointGoals`, `jointMayBuild` and
  `jointCtorMayBuild` (`premisesJointly` and `aboutWitnessesAll` in GPUCore/LintJointly.lean since
  round 163): one choice of the witnesses builds every goal of a premise together, a type of several
  constructors read as a choice, an indexed family's constructor's fields goals under the same
  assignment, an implication read through a domain shown to hold or given, any other deferred and
  read again under the final assignment, each witness generalized once and substituted into every
  index that mentions it, keeping its invariant (audit 138 H3 to audit 145 H5); R6 asks it of every
  indexed family it reads, of the fields of every constructor it reads, and of the premises of one
  statement together.

None decides whether a premise can hold (STATE D75).
-/

public meta section

namespace GPUCore

open Lean Meta

/-- The result of a search that can run out (rule R6): `proved` when it showed its
claim, `unproved` when it ended without showing it (which does not show the claim false: a local,
a stuck index or a hidden constant ends a search unproved), and `unknown` when its fuel ran out or
a step threw. Each caller reads `unknown` as the answer that rejects more (fail closed). -/
inductive Shown where
  /-- The search showed its claim. -/
  | proved
  /-- The search ended without showing its claim. -/
  | unproved
  /-- The fuel of the search ran out, or a step threw. -/
  | unknown
  deriving Inhabited, BEq, Repr

/-- `proved` when `f` gives `proved` at one of `xs` (the first ends the search), else `unknown`
when it gives `unknown` at one, else `unproved` (so `unproved` at no element). -/
def Shown.anyM {α : Type} (xs : List α) (f : α → MetaM Shown) : MetaM Shown := do
  let mut r := Shown.unproved
  for x in xs do
    match ← f x with
    | .proved => return .proved
    | .unknown => r := .unknown
    | .unproved => pure ()
  return r

/-- `unproved` when `f` gives `unproved` at one of `xs` (the first ends the search), else
`unknown` when it gives `unknown` at one, else `proved` (so `proved` at no element). -/
def Shown.allM {α : Type} (xs : List α) (f : α → MetaM Shown) : MetaM Shown := do
  let mut r := Shown.proved
  for x in xs do
    match ← f x with
    | .unproved => return .unproved
    | .unknown => r := .unknown
    | .proved => pure ()
  return r

/-- A search over alternatives (rule R6: constructors, disjuncts, facts): `true` when `f` gives
`true` at one of `xs` (the first ends the search, its state kept); an alternative at which `f`
throws an error that `budgetThrow` reads is `unknown`, its state restored, and the next are still
tried; when none gives `true`, the first such error is rethrown, so the caller's catch decides (fail
closed), else `false`. Any other throw ends the search, as in `List.anyM`. -/
def anyBudgetM {α : Type} (xs : List α) (f : α → MetaM Bool) : MetaM Bool := do
  let mut err : Option Exception := none
  for x in xs do
    let s ← saveState
    try
      if ← f x then return true
    catch ex =>
      unless budgetThrow ex do throw ex
      s.restore
      if err.isNone then err := some ex
  if let some ex := err then throw ex
  return false

/-- Whether the type `ty` of a binder is **provably empty** (rules R3, R5 and R6; B146, B147, and
round 116's STATE Next 5), each `true` resting on evidence that is checked here (B208, and audit 131 M2): either instance search finds an instance of `IsEmpty ty`, which
`Meta.check` type-checks, whose type is `IsEmpty ty` (`isDefEq` at reducible transparency) and which
is trusted evidence (`trustedEvidence`: no axiom beyond `propext`, `Classical.choice` and
`Quot.sound`); or the simp set of the environment (its simp lemmas and its simprocs except Mathlib's
`ExistsAndEq.existsAndEq`, at most 1000 steps) rewrites `Nonempty ty` to `False` with a proof
(`Simp.Result.getProof`) that has no metavariable, that `Meta.check` type-checks, whose type is
`Nonempty ty = False` (`isDefEq` at reducible transparency) and which is trusted evidence. So it
accepts exactly the types of which one of these two checked proofs is found, and `false` otherwise,
a caught error included (a raw runtime exception is not caught: see below). Mathlib's instances find
`Empty`, `PEmpty`, `Fin 0`, a product, sum or sigma type with an empty part and a subtype of an
empty type or of `False`, and a module's own instances find its types; simp also finds a subtype
whose predicate it refutes, such as `{n : ℕ // n < 0}` (it rewrites `Nonempty` of it to `∃ n, n < 0`
and that to `False`), and a product with such a part (GPUCoreTest/LintEmpty.lean). A statement
that takes a binder of such a type holds vacuously, so it is no derivation and no evidence of a
hang. Audit 130 M3: until round 131 simp's `False` was trusted without its proof, and the simproc
`existsAndEq` panicked in GPUCoreTest/LintEmpty.lean's runs (`findEq.go`: "path is empty, but `P`
is not an equality: q = p", 114 lines at the base 5ee8bdaf), after which it returns a default value
in place of the expression it should have built; it is left out, which is sound, as a simp call with
fewer simprocs only proves less, and each proof that remains is checked. A residual (STATE D75):
emptiness is not decidable, so a type that is empty but of which neither proof is found is not
provably empty. Audit 131 M2: until round 132 the evidence's type was checked and its dependencies
were not, so a simproc that rewrote `Nonempty Nat` to `False` by a well-typed `sorryAx` term, an
instance of `IsEmpty Nat` whose value is such a term, and one whose value names a fresh `axiom` each
made `Nat` provably empty (scratch/s132/b/verify/m2-*.lean); the proof is transient, so no later
axiom audit of a declaration sees it. Now each is `false` (GPUCoreTest/LintEmpty.lean). As a
`Shown`: `proved` when one of the two routes proves it, else `unknown` when a route's `catch` caught
an error `budgetThrow` reads, and `unproved` otherwise (another caught error too, as until shift
163, when every caught error was `false`). **Which exceptions the catch sees**: each route's `catch`
is `MetaM`'s `try … catch`, that is `Core.tryCatch` (Lean v4.36 CoreM.lean:1013), which rethrows an
interrupt and a runtime exception (`Exception.isRuntime`: a message whose kind, with `nested` tag
prefixes stripped, is `runtime.maxHeartbeats` or `runtime.maxRecDepth`; CoreM.lean:1004 and :1017)
without running the handler. So a route catches, and reads as `unknown`, a budget error that is not
itself a runtime exception: the "failed to synthesize" error that instance search makes of a runtime
exception inside the search (`SynthInstance.main`, Meta/SynthInstance.lean:691-696), the kernel's
check at a resource limit (`kernelAcceptsSafe`, tagged `budgetTag`) and simp's 1000 steps
(`tagSimpSteps`, tagged `budgetTag`). A raw heartbeat or depth exception from any other step
(`getLevel`, `check`, `inferType` and `isDefEq` on the evidence, and simp itself, which rethrows its
runtime exception tagged `nested.runtime.maxHeartbeats`, still a runtime exception once `nested` is
stripped: Meta/Tactic/Simp/Main.lean:722-731, Meta/Tactic/Util.lean:55) is not caught: it escapes
`provablyEmptyS`, every caller's `catch` (each a `MetaM` one too) and the lint command, which logs
it as an error (`elabCommand`'s `withLogging`), so the command fails and checks no later declaration
of its list (`elabLintStrata` catches nothing). Neither `unknown` nor `unproved` is returned then,
and the other route does not run (scratch/s168/a/verify/m4.lean: at a lowered
`Core.Context.maxHeartbeats` both fixtures' calls escape with a runtime exception, simp's tagged
`nested.runtime.maxHeartbeats`). The routes are independent for a caught error only: it ends its own
route, so simp runs after the instance route's caught budget error, as when the instance route found
an instance whose kernel check ran out (until round 167 that error ended the search, `unknown` where
simp's checked proof gives `proved`). GPUCoreTest/LintBudget.lean's guards show the caught case
only (instance search at a lowered `synthInstance.maxHeartbeats`, the kernel's check at a lowered
limit, simp's steps); none is evidence that a raw runtime exception, a global timeout, is recovered
from, and it is not. -/
def provablyEmptyS (ty : Expr) : MetaM Shown := do
  let route (x : MetaM Bool) : MetaM Shown := do
    try return if ← x then .proved else .unproved
    catch ex => return if budgetThrow ex then .unknown else .unproved
  let byInstance ← route do
    let empty := mkApp (mkConst ``IsEmpty [← getLevel ty]) ty
    let some inst ← synthInstance? empty | return false
    let inst ← instantiateMVars inst
    if inst.hasMVar then return false
    check inst
    return (← withReducible (isDefEq (← inferType inst) empty)) && (← trustedEvidence inst)
  if byInstance == .proved then return .proved
  let bySimp ← route do
    let ne := mkApp (mkConst ``Nonempty [← getLevel ty]) ty
    let ctx ← Simp.mkContext (config := { maxSteps := 1000 })
      (simpTheorems := #[← getSimpTheorems]) (congrTheorems := ← getSimpCongrTheorems)
    let procs := (← Simp.getSimprocs).erase `ExistsAndEq.existsAndEq
    let (r, _) ← tagSimpSteps (simp ne ctx (simprocs := #[procs]))
    unless r.expr.consumeMData.isConstOf ``False do return false
    let pf ← instantiateMVars (← r.getProof)
    if pf.hasMVar then return false
    check pf
    return (← withReducible (isDefEq (← inferType pf) (← mkEq ne (mkConst ``False)))) &&
      (← trustedEvidence pf)
  return if bySimp == .proved then .proved
    else if byInstance == .unknown || bySimp == .unknown then .unknown else .unproved

/-- `provablyEmptyS ty` is `proved`: `true` exactly when one of its two routes proves `ty` empty,
also when the instance route's caught budget error came before simp's proof (`{n : ℕ // n < 0}` with
a local instance whose kernel check runs out at `maxHeartbeats 1`: GPUCoreTest/LintBudget.lean;
`Fin 0` at `synthInstance.maxHeartbeats 1` is no such case, its instance route proves it with no
throw and simp does not: scratch/s169/a/verify/m4b.lean), and `false` when it is `unknown` (a
route's caught budget error and no proof) or `unproved`. This wrapper catches nothing itself: a raw
runtime heartbeat or depth exception, which `provablyEmptyS`'s `catch` (`Core.tryCatch`) rethrows,
escapes it too and fails the lint command; it is never `false`. Each caller reads `true` as a reason
to accept (fail closed: `false` at `unknown` grants nothing), as `jointLaterPasses` (a goal passes)
and `aboutWitnessesIn` (a function type from an empty type is about the witnesses) do; a caller that
rejects on `true` reads `provablyEmptyS` itself, as `jointSides` does. -/
def provablyEmpty (ty : Expr) : MetaM Bool :=
  return (← provablyEmptyS ty) == .proved

/-- Whether the term `e` is **data**, provably no proof (rules R3, R5 and R6): the type of its type (`inferType`, twice), put in `whnf` at transparency `.all`, is
a sort `Sort l` whose level `l`, its metavariables instantiated, is never zero (`Level.isNeverZero`:
`Type u`, `Sort (u + 1)`, `Sort (max 1 u)` and `Sort (imax u 1)` are, `Sort 0`, `Sort u`, `Sort (max
u v)` and `Sort (imax 1 u)` are not, for an `imax` is never zero exactly when its right operand is,
the codomain's sort of a function type; GPUCoreTest/LintAlias.lean); otherwise, and when a step
throws, `false` (fail closed). Then `e`'s type is a type outside `Prop` at every value of its
universe parameters, metavariables and locals, whatever definitions `whnf` at `.all` unfolds: `whnf`
is definitional, and definitionally equal types have one sort. Audit 122 H1: `isProof` reads the
sort at the default transparency (`isProp`'s `whnfD`), so a proof whose type is a proposition at an
`@[irreducible]` alias of `Prop` was no proof to it. -/
def isData (e : Expr) : MetaM Bool := do
  try
    let .sort l ← withTransparency .all (whnf (← inferType (← inferType e))) | return false
    return (← instantiateLevelMVars l).isNeverZero
  catch _ => return false

/-- Whether the type `ty` is **shown a proposition** (rule R6): its sort
(`inferType`), put in `whnf` at transparency `.all`, is `Sort l` with `l`, its metavariables
instantiated, always zero (`Level.isAlwaysZero`), so `ty : Prop` whatever definitions `whnf` at
`.all` unfolds (an `@[irreducible]` alias of `Prop` included). `false` at `Sort u`, at a type of
data and when a step throws (fail closed: `false` does not mean `ty` is data). -/
def isProposition (ty : Expr) : MetaM Bool := do
  try
    let .sort l ← withTransparency .all (whnf (← inferType ty)) | return false
    return (← instantiateLevelMVars l).isAlwaysZero
  catch _ => return false

/-- Whether the type `ty` is **shown inhabited** (rules R3 and R6): instance search
(`synthInstance?`, at its own transparency, which unfolds instances and reducible definitions only)
finds `Nonempty ty`, with an instance that uses no local instance (no binder of the statement being
read, so a binder `[Nonempty Empty]` shows nothing) and that is trusted evidence (`trustedEvidence`,
audit 131 M2: an instance `Nonempty Empty` whose value is a `sorryAx` term or names a fresh `axiom`
shows nothing either). It finds `ℕ`, `Bool`, `Fin (n + 1)` and `ℕ × Bool`, and not `Empty`, `Fin 0`,
`{n : ℕ // n < 0}`, an inductive type with no constructor, an `@[irreducible]` alias of `ℕ`, a type
whose definition an importing module cannot see (an `axiomInfo`) or the executions `famSpace.Exec
()` of a toy execution space (GPUCoreTest/LintEmpty.lean). As a `Shown`: `proved` when such an
instance is found, `unknown` when a step throws an error that `budgetThrow` reads (instance search
out of `synthInstance.maxHeartbeats`, reported as "failed to synthesize", or the kernel's check of
the instance stopped at its limit, `trustedEvidence`), and `unproved` when the search fails or
throws any other error. Its `catch` is `MetaM`'s (`Core.tryCatch`), which rethrows a raw runtime
heartbeat or depth exception; that escapes. Instance search is sound, so `proved` means the type has
a value; neither `unproved` nor `unknown` means it has none. -/
def provablyInhabitedS (ty : Expr) : MetaM Shown := do
  try
    let some inst ← synthInstance? (mkApp (mkConst ``Nonempty [← getLevel ty]) ty) | return .unproved
    let inst ← instantiateMVars inst
    return if !(← getLocalInstances).any (fun li => inst.containsFVar li.fvar.fvarId!) &&
      (← trustedEvidence inst) then .proved else .unproved
  catch ex => return if budgetThrow ex then .unknown else .unproved

/-- `provablyInhabitedS ty` is `proved`: `false` when it is `unknown` or `unproved` (fail closed for
a caller that accepts on `true`; `false` does not mean the type has no value). -/
def provablyInhabited (ty : Expr) : MetaM Bool :=
  return (← provablyInhabitedS ty) == .proved

/-- Whether the projection of the field `i` of the value `s` is **constrained** by the type of `s`
(rules R3 and R6): that type, in `whnf` at `.all`, is an inductive type with one
constructor, and at its parameters one of the constructor's fields is a proof (its type is a
proposition: `property` of a subtype `{f // ∀ x, f x}`, `snd` of `(f : α → Prop) ×' ∀ x, f x`, a
field `h : ∀ x, f x` of a structure), or a field other than `i` has a type that mentions the field
`i` and that, under its binders (`forallTelescopeReducing` at `.all`), does not conclude with a type
the caller can always give a value: a sort, a type shown inhabited (`provablyInhabited`), an
inductive type with no index and a constructor that has no field past the parameters (an
enumeration, as `MemKind`, or `Option α`), or another field of the structure, which the caller
chooses (fields of the type `∀ x, PLift (f x)` or `α → Empty` constrain). Such a field ties the
projection's value to the rest of `s`, so the caller cannot choose it freely: `s.val X` at `s : {f
// ∀ x, f x}` holds at every `s` and `X` (`s.property X`). A structure of plain data (one field `f :
α → Prop`) is not constrained, and nor is `ExecSpace`: its fields are data, and each that mentions
another concludes with a sort (`device : Agent → Prop`), an inhabited type (`countedSteps`), an
enumeration (`memKind`) or another field (`wordClass`). Audit 140 M5: the constraint is followed
through the fields, a closure, not one step: the fields tied to `i` start as `i` alone, and a field
whose type mentions a tied field is tied too when its conclusion is free (above), the sibling field
that heads its conclusion included (a value of `F f`, `F` a field, ties `F`, so a field that takes a
value of `F g` as an argument is read), and it constrains `i` (the answer is `true`) when its
conclusion is not free. So with the fields `f : E → Prop`, `F : (E → Prop) → Type`, `v : F f` and
`certify : ∀ g, F g → PLift (∀ x, g x)`, `s.f` is constrained (`v` ties `F`, `certify` mentions `F`
and concludes with `PLift (∀ x, g x)`; `(s.certify s.f s.v).down X` proves `s.f X`), and so it is
with the consumer two fields away (`w : G f v`, `certify : ∀ g a, G g a → PLift (∀ x, g x)`); until
round 141 a field whose type mentions `i` and concludes with a sibling field was read as free and
the closure stopped there. Without `certify` (`f`, `F` and `v` alone) `s.f` is not constrained (`F
:= fun _ => Unit` lets the caller choose `f`). The closure reads only the fields' types: a tie
through a field that takes a tied value under a binder is always followed, so a reading the caller
could still choose freely is read as constrained (fail closed). `true` when the type of `s` is no
such inductive type, when `i` is past its fields, or when a step throws (fail closed). -/
def projConstrained (i : Nat) (s : Expr) : MetaM Bool := do
  try
    let st ← withTransparency .all (whnf (← inferType s))
    let .const k ls := st.getAppFn | return true
    let some (.inductInfo v) := (← getEnv).find? k | return true
    let [c] := v.ctors | return true
    let some (.ctorInfo cv) := (← getEnv).find? c | return true
    let ty ← instantiateForall (cv.type.instantiateLevelParams cv.levelParams ls)
      (st.getAppArgs.extract 0 v.numParams)
    withTransparency .all <| forallTelescopeReducing ty fun fs _ => do
      let some fi := fs[i]? | return true
      -- whether the caller can always give a value of the type `b` (a field's conclusion)
      let free (b : Expr) : MetaM Bool := do
        let b ← whnf b
        if b.isSort || fs.contains b.getAppFn then return true
        if ← provablyInhabited b then return true
        let .const bk _ := b.getAppFn | return false
        let some (.inductInfo bv) := (← getEnv).find? bk | return false
        unless bv.numIndices == 0 do return false
        bv.ctors.anyM fun bc => do
          let some (.ctorInfo bcv) := (← getEnv).find? bc | return false
          return bcv.numFields == 0
      for f in fs do
        if ← isProp (← inferType f) then return true
      -- audit 140 M5: the fields tied to the field `i`, a closure over the fields
      let mut tied : Array Expr := #[fi]
      let mut grew := true
      while grew do
        grew := false
        for j in [0:fs.size] do
          if tied.contains fs[j]! then continue
          let ft ← inferType fs[j]!
          unless tied.any fun t => ft.containsFVar t.fvarId! do continue
          -- `none` when the conclusion is not free, else the sibling field at its head, if any
          let r ← forallTelescopeReducing ft fun _ b => do
            unless ← free b do return none
            let h := (← whnf b).getAppFn
            return some (if fs.contains h then some h else none)
          let some h := r | return true
          tied := tied.push fs[j]!
          if let some h := h then
            unless tied.contains h do tied := tied.push h
          grew := true
      return false
  catch _ => return true

/-- Whether the type `ty` is **left abstract** by the statement being read (rules R3 and R6): its `whnf`, at transparency `.all`, is headed by a local or a metavariable (a type
that the statement or a constructor binds, as `α` at `α : Type`), or by a projection of a structure
that is itself such or a projection of one (as `S.Agent`, `S.Launch` and `S.Exec L` at a local `S :
ExecSpace`), unless the projection is constrained by the rest of its structure (`projConstrained`,
audit 139 H2: `s.val X` at `s : {f // ∀ x, f x}`, which `s.property X` proves, is not left
abstract; until round 140 every projection of a local was). Such a type is empty at some instances
of the statement and not at others, so a premise `∃ a : S.Agent, P a` holds at no instance only when
its body does not, and a constraint that makes it empty is a binder R6 reads itself. A constant
whose value is hidden from the reader (an `axiomInfo`) or that `whnf` does not unfold, as `HE` of
GPUCoreTest/LintHiddenDefs.lean, an `@[irreducible]` alias at `.all` aside, is not abstract, and
neither is an application of a type former (`Fin n`, `α × β`, a subtype), whatever its arguments
(fail closed). `false` when a step throws. A local bound inside the premise is not left abstract by
the statement, so `aboutWitnessesOf` never asks this of a type that mentions one: one bound by a
universal or a function type is chosen by the premise's user (`p.T` at `p : Pick X`
bound by `(p : Pick X) → p.T` is headed by a projection of a local, and the caller picks `p :=
⟨Empty⟩`), and one bound by an existential or as a field of a structure may be tied by the rest of
the premise to an input or to a constant (`q.T` in `∀ p : Pick X, ∃ q : Pick X, q = p
∧ ∃ _ : q.T, X = X`). -/
partial def leftAbstract (ty : Expr) : MetaM Bool := do
  try
    let w ← withTransparency .all (whnf ty)
    match w.getAppFn with
    | .fvar _ | .mvar _ => return true
    | .proj _ i s => if ← projConstrained i s then return false else leftAbstract s
    | _ => return false
  catch _ => return false

/-- The modules of `env` that import the module of the constant `c`, that module included, as a
mask over `env.header.moduleData` (rules R3 and R7): only their constants and those of the current
module can mention `c`. Every module is in it when `c` is not imported. -/
def modulesImporting (env : Environment) (c : Name) : Array Bool := Id.run do
  let ms := env.header.moduleData
  let some p := env.getModuleIdxFor? c | return Array.replicate ms.size true
  let mut reach := (Array.replicate ms.size false).set! p.toNat true
  let mut changed := true
  while changed do
    changed := false
    for i in [0:ms.size] do
      if reach[i]! then continue
      let imports := ms[i]!.imports.any fun imp =>
        (env.getModuleIdx? imp.module).any fun j => reach[j.toNat]!
      if imports then
        reach := reach.set! i true
        changed := true
  return reach

/-- Whether a value of the type `ty` **may hold a type or a proposition** (`mayBePredicate`), with `fuel` levels of constructor fields left: under its binders
(`forallTelescopeReducing` at transparency `.all`), its conclusion `b`, in `whnf` at `.all`, is a
sort (a type or a proposition, as `Type` and `Prop`), or not a proposition (`b`'s sort, in `whnf` at
`.all`, is not always zero, `Level.isAlwaysZero`) and either not an application of an inductive type
(a local, a constant whose value is hidden, a stuck projection: fail closed) or one of which a
constructor, at `b`'s parameters, has a field whose type may hold one, transitively. Each inductive
type, as its full type `b`, is read once (`seen`), and at `fuel` `0` a new one may hold one (fail
closed), as a check that throws does. So `Type`, `Prop`, `List Prop` (`cons`'s field `head : Prop`)
and `ExecSpace` (its field `Exec`) may, and a proposition (a proof holds none: two proofs of one
proposition are equal), `ℕ`, `Bool`, `Fin n` and `List ℕ` may not. -/
partial def holdsSort (fuel : Nat) (seen : Array Expr) (ty : Expr) : MetaM Bool :=
  withTransparency .all <| forallTelescopeReducing ty fun _ b => do
    let b ← instantiateMVars (← whnf b)
    if b.isSort then return true
    if let .sort l ← whnf (← inferType b) then
      if (← instantiateLevelMVars l).isAlwaysZero then return false
    let .const k us := b.getAppFn | return true
    let some (.inductInfo v) := (← getEnv).find? k | return true
    if seen.contains b then return false
    if fuel == 0 then return true
    let ps := b.getAppArgs.extract 0 v.numParams
    v.ctors.anyM fun c => do
      let some (.ctorInfo cv) := (← getEnv).find? c | return true
      let cty ← instantiateForall (cv.type.instantiateLevelParams cv.levelParams us) ps
      forallTelescopeReducing cty fun fs _ => fs.anyM fun f => do
        holdsSort (fuel - 1) (seen.push b) (← inferType f)

/-- Whether a constant of type `t` whose value the walk cannot see (an `axiomInfo`: an axiom, or a
theorem or an unexposed definition of a `module` file as an importing module sees it,
Lean/AddDecl.lean:122-:136 of Lean v4.36.0) **may be a predicate**, or hide one (`reachesAnyIn`,
audit 124 M4, B196): a value of `t` may hold a type or a proposition (`holdsSort`,
with `8` levels of constructor fields), so its hidden value may be or hold a proposition that
reaches a target. So `Prop`, `Sort u`, an alias of either, `@[irreducible]` included, `Type` (a
hidden type may be `PLift P`, whose values are proofs of `P`), `List Prop` and `ExecSpace` may,
while a proposition (the constant is a proof, as a theorem is) and a datum of an inductive type
that holds no type and no proposition (`ℕ`, `Fin n`) may not. `true` when a step throws (fail
closed). Audit 125 M2: round 125 read a family of types (a conclusion `Sort l`, `l` never zero) and
every datum of an inductive type as no predicate, so GPUCoreTest/LintHiddenDefs.lean's `HT`, a
hidden `PLift` of a hang, and `HL`, a hidden list holding one, made no hang claim
(scratch/s126/b/verify/m2-use.lean). Round 124 read the conclusion as `forallTelescopeReducing`
passes it, unreduced, with `Expr.isProp`, so an unexposed definition at an alias of `Prop`,
`@[irreducible]` or not, was no predicate (scratch/s125/b/verify/m4-use.lean). A residual: a
hidden datum of a type that holds no proposition, as `n₀ : ℕ`, is read by its type only, though
its value may decide a proposition (`if P then 1 else 0`, classically). -/
def mayBePredicate (t : Expr) : MetaM Bool := do
  try holdsSort 8 #[] t catch _ => return true

/-- Whether one of the expressions `es` reaches one of the constants `targets` through the
constants of the modules of the mask `reach` and of the current module (`reachesAny`, which walks
the modules of `hangModules`; rule R7, audit 112 M1, walks those of `modulesImporting` at
`GPUCore.Hw`): it mentions one of them, or a constant whose type, value, constructors or inductive
type does, transitively; a constant it cannot find reaches them, and so does one whose value it
cannot see (an `axiomInfo`) that may be a predicate (`mayBePredicate`), unless it is a matcher, an
auxiliary recursor or a `noConfusion`, whose value Lean builds from its type (it fails closed). -/
def reachesAnyIn (reach : Array Bool) (targets : List Name) (es : Array Expr) : MetaM Bool := do
  let env := (← getEnv).setExporting false
  let mut seen : NameSet := {}
  let mut todo : Array Name := #[]
  for e in es do
    todo := todo ++ (← instantiateMVars e).getUsedConstants
  while !todo.isEmpty do
    let c := todo.back!
    todo := todo.pop
    if seen.contains c then continue
    seen := seen.insert c
    if targets.contains c then return true
    if let some i := env.getModuleIdxFor? c then
      unless reach[i.toNat]?.getD true do continue
    let some ci := env.find? c | return true
    match ci with
    | .defnInfo v => todo := todo ++ v.type.getUsedConstants ++ v.value.getUsedConstants
    | .opaqueInfo v => todo := todo ++ v.type.getUsedConstants ++ v.value.getUsedConstants
    | .inductInfo v => todo := todo ++ v.type.getUsedConstants ++ v.ctors.toArray
    | .ctorInfo v => todo := (todo ++ v.type.getUsedConstants).push v.induct
    | .axiomInfo v =>
      if !(isAuxRecursor env c || isNoConfusion env c || isMatcherCore env c) &&
          (← mayBePredicate v.type) then
        return true
      todo := todo ++ v.type.getUsedConstants
    | _ => todo := todo ++ ci.type.getUsedConstants
  return false

/-- Whether the domain `d` of a function type is **shown inhabited** (rule R6; a
local of `aboutWitnessesOf` until round 134): `provablyInhabitedS`, or `d` is a proposition that is
`True` in `whnf` at `.all` or has an instance (`synthInstance?`) that uses no local instance and is
trusted evidence (`trustedEvidence`), as `Nonempty ℕ`. A function of a type with such a domain can
be applied to the domain's value. As a `Shown`: `proved` when either step proves it; otherwise
`unknown` when a step throws at a resource limit (`budgetThrow`, as when instance search runs out
of heartbeats or the kernel's check of the evidence stops at one, `kernelAcceptsSafe`): the first
step, `provablyInhabitedS`, at any domain (at one that is not a proposition, its result is the
result), and the proposition's search at a proposition; and `unproved` at any other throw or
failure (`unproved` does not mean the domain is empty). Until round 169 the first step read every
throw as `false`, so a domain that is not a proposition gave `unproved` at a caught budget error. -/
def domainShownInhabitedS (d : Expr) : MetaM Shown := do
  let first ← provablyInhabitedS d
  if first == .proved then return .proved
  unless ← isProposition d do return first
  let second ← show MetaM Shown from do
    try
      if (← withTransparency .all (whnf d)).isConstOf ``True then return .proved
      let some i ← synthInstance? d | return .unproved
      let i ← instantiateMVars i
      return if !(← getLocalInstances).any (fun li => i.containsFVar li.fvar.fvarId!) &&
        (← trustedEvidence i) then .proved else .unproved
    catch ex => return if budgetThrow ex then .unknown else .unproved
  return if second == .proved then .proved
    else if first == .unknown || second == .unknown then .unknown else .unproved

/-- `domainShownInhabitedS d` is `proved`: `false` when it is `unknown` or `unproved` (fail closed
for a caller that accepts on `true`; `false` does not mean the domain is empty, so `blocksGuardIn`
and `aboutWitnessesIn` pass a guard at a domain shown empty only, `cannotBuild`). `shownToHoldS`
and `heldDomainS` read `domainShownInhabitedS` itself (since round 170); `jointFieldsGiven` reads
this wrapper, and `jointGivenIn` then tests the type again at `unknown`. -/
def domainShownInhabited (d : Expr) : MetaM Bool :=
  return (← domainShownInhabitedS d) == .proved

/-- The constructor that heads `e`, when the constant at the head of `e` is one. -/
def ctorHead? (e : Expr) : MetaM (Option ConstructorVal) := do
  let .const k _ := e.getAppFn | return none
  let some (.ctorInfo c) := (← getEnv).find? k | return none
  return some c

/-- `e` read by `apartAll` under the equations `sub`, with `fuel` steps: in `whnf`, a literal read
as its constructor (`Expr.toCtorIfLit`), and, while it is headed by no constructor and `sub`
equates it with a term, that term read the same way; `none` when `fuel` runs out before the term
is read (until round 139 the term reached was returned, so a chain of equations
longer than the fuel was read as ending there). Breaking change: the type was
`Nat → Array (Expr × Expr) → Expr → MetaM Expr`, and is `Nat → Array (Expr × Expr) → Expr →
MetaM (Option Expr)`; its one caller is `apartAll`. -/
partial def resolveIn (fuel : Nat) (sub : Array (Expr × Expr)) (e : Expr) :
    MetaM (Option Expr) := do
  let e ← (← whnf (← instantiateMVars e)).toCtorIfLit
  if (← ctorHead? e).isSome then return some e
  let some (_, t) := sub.find? (·.1 == e) | return some e
  if fuel == 0 then return none
  resolveIn (fuel - 1) sub t

/-- Whether the equations `eqs` **have no solution** (rule R6), with
`fuel` steps, `sub` the equations already read whose left side is headed by no constructor: each
side is read in `whnf`, a literal as its constructor, and a side headed by no constructor (a local,
a metavariable, a projection, a stuck term) is replaced by the term `sub` equates it with
(`resolveIn`); then two applications of different constructors of one inductive type clash, two of
one constructor give the equations of their fields past the parameters, a side headed by no
constructor is equated with the other (added to `sub`), and an equation between proofs holds (proof
irrelevance: proofs of one proposition are equal, whatever their constructors). Constructors are
disjoint and injective, so a clash shows that no values of the locals and metavariables of `eqs`
make them all hold. The equations are read together: `k = 0` and `k = 1` clash (the indices `k k` of
`TwoP k k X` against its constructor's `0 1`) though neither does alone, and so do `n = 0` and `n =
1` through a metavariable `n` (`Diag 0 1 X` against a constructor at `n n`). The answer is
three-valued (`Shown`): `proved` when a clash is found; `unproved` when the equations
are all read without one (a term that is a function of another, as `2 * k` against `1` once `k = 0`,
is not read at the other's value: not decided); and `unknown` when `fuel` runs out with an equation
left, when `resolveIn` runs out, and when a step throws. Audit 138 M1: until round 139 the answer
was a `Bool`, `false` also when the fuel ran out, so `Diag d (d + 1) X` (one constructor at `n n`),
whose indices clash only after `d` steps of `Nat.succ`, was read as a constructor not apart from the
type from `d = 255` at the `256` steps of `atCtorHere`, and `cannotBuild` was `unproved` there, not
`unknown` (scratch/s139/b/verify/h3m1.lean: `apartAll 256` at `(d, d + 1)` was `true` to `d = 255`
and `false` from `256`). Breaking change: the type was `Nat → List (Expr × Expr) → Array
(Expr × Expr) → MetaM Bool`; its callers are `apart` and `atCtorHere`, in this module, and
GPUCoreTest/LintIndex.lean (its audit 138 M1 measurement; audit 139 L1: until round 140 this
docstring named only the two in this module). -/
partial def apartAll (fuel : Nat) (eqs : List (Expr × Expr)) (sub : Array (Expr × Expr) := #[]) :
    MetaM Shown := do
  let (a, b) :: eqs := eqs | return .unproved
  if fuel == 0 then return .unknown
  try
    if (← isProof a) || (← isProof b) then return ← apartAll (fuel - 1) eqs sub
    let some a ← resolveIn fuel sub a | return .unknown
    let some b ← resolveIn fuel sub b | return .unknown
    if a == b then return ← apartAll (fuel - 1) eqs sub
    match ← ctorHead? a, ← ctorHead? b with
    | some ca, some cb =>
      unless ca.induct == cb.induct do return ← apartAll (fuel - 1) eqs sub
      if ca.name != cb.name then return .proved
      let xs := a.getAppArgs
      let ys := b.getAppArgs
      unless xs.size == ys.size do return ← apartAll (fuel - 1) eqs sub
      let fs := (List.range xs.size).filterMap fun i =>
        if i < ca.numParams then none else some (xs[i]!, ys[i]!)
      apartAll (fuel - 1) (fs ++ eqs) sub
    | none, _ => apartAll (fuel - 1) eqs (sub.push (a, b))
    | some _, none => apartAll (fuel - 1) eqs (sub.push (b, a))
  catch _ => return .unknown

/-- Whether the terms `a` and `b` are **apart** (rule R6): the one equation `a = b`
has no solution (`apartAll`, with `fuel` steps), as at `1` and `0`, `n + 1` and `0`, `(0, 1)` and
`(0, 0)`. Two proofs are never apart (proof irrelevance), so `Or.inl rfl` and `Or.inr rfl` of
`0 = 0 ∨ 0 = 0` are not, nor are `⟨0, Or.inl rfl⟩` and `⟨0, Or.inr rfl⟩` of a subtype, whose one
field past the parameters that differs is a proof. `unproved` at a local, a metavariable, a
projection or a stuck term (not decided), and `unknown` when `fuel` runs out or a step throws. Breaking change: the type was `Nat → Expr → Expr → MetaM Bool`; it
has no caller in the library (GPUCoreTest/LintIndex.lean reads it). -/
def apart (fuel : Nat) (a b : Expr) : MetaM Shown :=
  apartAll fuel [(a, b)]

/-- `atCtor` in the current metavariable context, which it may change (rule R6;
`jointGoals` reads the goals of one choice in one context; until round 142 `mayBuildIn` read each
constructor in a context of its own). -/
def atCtorHere {α : Type} (v : InductiveVal) (ls : List Level) (args : Array Expr) (t : Expr)
    (c : Name) (ifApart ifStuck ifUnknown : α) (k : Array Expr → MetaM α) : MetaM α := do
  let some (.ctorInfo cv) := (← getEnv).find? c | return ifStuck
  let ty ← instantiateForall (cv.type.instantiateLevelParams cv.levelParams ls)
    (args.extract 0 v.numParams)
  let (ms, _, r) ← forallMetaTelescopeReducing ty
  let rs := r.getAppArgs
  unless rs.size == args.size do return ifStuck
  let ixs := (List.range rs.size).filterMap fun i =>
    if i < v.numParams then none else some (rs[i]!, args[i]!)
  match ← apartAll 256 ixs with
  | .proved => return ifApart
  | .unknown => return ifUnknown
  | .unproved => pure ()
  unless ← isDefEq r t do return ifStuck
  let fs ← ms.filterM fun m => return !(← m.mvarId!.isAssigned)
  k (← fs.mapM fun m => do instantiateMVars (← inferType m))

/-- The constructor `c` of the inductive type `v`, at the universe levels `ls`, **read at** the
type `t`, an application of `v` to the arguments `args` (rule R6): in
a new metavariable depth (`withNewMCtxDepth`, inside `withoutModifyingState`, so nothing it assigns
survives), its type at the parameters of `args` gets a metavariable per field
(`forallMetaTelescopeReducing`). When the indices of its result and `t`'s, read together, have no
solution (`apartAll`, `256` steps: `0 1` against `k k`, or `n n` against `0 1`), it has no value at
`t`, and the answer is `ifApart`; else when its result unifies with `t` (`isDefEq`), the answer is
`k` at the types of its fields that the unification left unassigned (the others are fixed by `t`,
so they have values); else (the indices neither apart nor unified, as a local index against a
literal one) it is `ifStuck`, and so when `c` is no constructor; and when the search of the indices
is `unknown` (its `256` steps ran out or a step threw) it is `ifUnknown`. Audit 137
H3: until round 138 the indices were read one at a time (`apart`), so `TwoP k k X` was not apart
from `TwoP 0 1 X`. Audit 138 M1: until round 139 a search that ran out was read as one that found
no clash. Breaking change: `atCtor` and `atCtorHere` take `ifUnknown` after `ifStuck`;
their callers, all in this module, pass `false` (`jointGoals`, until round 142 `mayBuildIn`, until
round 140 `jointBuildIn`: not shown buildable), `.unknown` (`cannotBuildIn`, never `.unproved`) and
`true` (`blocksGuardIn`: blocks). -/
def atCtor {α : Type} (v : InductiveVal) (ls : List Level) (args : Array Expr) (t : Expr) (c : Name)
    (ifApart ifStuck ifUnknown : α) (k : Array Expr → MetaM α) : MetaM α :=
  withoutModifyingState <| withNewMCtxDepth <| atCtorHere v ls args t c ifApart ifStuck ifUnknown k

mutual

/-- `cannotBuild` with the types `seen` on the path (rule R6): a type of `seen`
recurs, and is read as having no value (`proved`). That is sound for an inductive type, the least
fixed point of its constructors: when each constructor cannot be built from the values that the
type's recursive occurrences would have if it had none, it has none (by induction on its values). -/
partial def cannotBuildIn (seen : Array Expr) (fuel : Nat) (t : Expr) : MetaM Shown := do
  try
    let t ← withTransparency .all (whnf (← instantiateMVars t))
    if let .forallE n d b bi := t then
      -- a domain whose search ran out of a budget is `unknown`, never `unproved`
      match ← domainShownInhabitedS d with
      | .proved => pure ()
      | r => return r
      if fuel == 0 then return .unknown
      return ← withLocalDecl n bi d fun x => cannotBuildIn seen (fuel - 1) (b.instantiate1 x)
    if seen.contains t then return .proved
    let .const k ls := t.getAppFn | return .unproved
    let some (.inductInfo v) := (← getEnv).find? k | return .unproved
    if v.ctors.isEmpty then return .proved
    let args := t.getAppArgs
    unless args.size == v.numParams + v.numIndices do return .unknown
    if fuel == 0 then return .unknown
    let seen := seen.push t
    if v.numIndices == 0 then
      return ← Shown.allM v.ctors (ctorCannotBuildIn seen (fuel - 1) ls args)
    Shown.allM v.ctors fun c =>
      atCtor v ls args t c .proved .unproved .unknown (fieldsCannotBuild seen (fuel - 1))
  catch _ => return .unknown

/-- Whether one of the field types `fts` is shown to have no value (`cannotBuildIn`, with `seen`
and `fuel` levels), or is a proposition (`isProposition`) shown empty (`provablyEmpty`); so a
constructor with these fields cannot be built (rule R6): `proved` at
one such field, else `unknown` when the search of one is `unknown` or the
emptiness search of a proposition ran out of a budget (`provablyEmptyS`), else `unproved`. -/
partial def fieldsCannotBuild (seen : Array Expr) (fuel : Nat) (fts : Array Expr) :
    MetaM Shown :=
  Shown.anyM fts.toList fun ft => do
    let r ← cannotBuildIn seen fuel ft
    if r == .proved then return .proved
    if ← isProposition ft then
      match ← provablyEmptyS ft with
      | .proved => return .proved
      | .unknown => return .unknown  -- a search that ran out of a budget
      | .unproved => pure ()
    return r

/-- `ctorCannotBuild` with the types `seen` on the path (`cannotBuildIn`). -/
partial def ctorCannotBuildIn (seen : Array Expr) (fuel : Nat) (ls : List Level)
    (args : Array Expr) (c : Name) : MetaM Shown := do
  let some (.ctorInfo cv) := (← getEnv).find? c | return .unknown
  let ty ← instantiateForall (cv.type.instantiateLevelParams cv.levelParams ls) args
  forallTelescope ty fun fs _ => do fieldsCannotBuild seen fuel (← fs.mapM inferType)

end

/-- Whether the type `t` is **shown to have no value** by its constructors (rule R6), with `fuel` levels: read in `whnf` at transparency `.all` (which
unfolds an alias, an `@[irreducible]` one included, a `let` and an annotation), it is an inductive
type with no constructor (at any index: `Empty`, `PEmpty`, `False`, `VoidAt X`); or a function type
whose domain is shown inhabited (`domainShownInhabited`) and whose codomain, at a fresh value of
the domain, is shown to have none, so a value of it applied to the domain's value would be a value
of the codomain (`Unit → VoidAt X`); or an inductive type each of whose constructors cannot be
built at its arguments. With no index, a constructor cannot be built when it has a field shown to
have no value or a proof field shown empty by `provablyEmpty` (`ctorCannotBuild`), as at `Empty ⊕
Empty`, `(Unit → VoidAt X) ⊕ Empty`, `Empty × Unit`, a structure with a field `e : Empty` and
`Fin 0` (whose proof field `val < 0` simp refutes). With indices, each constructor is read at the
type (`atCtor`): one whose result's indices and the type's, read together, have no solution
(`apartAll`) has no value there (`At 1 X`, whose one constructor is at `0`; `Two 0 0 X` and
`Two k k X`, whose one constructor is at `0 1`; `At (n + 1) X`), one whose result unifies with the
type cannot be built when one of its remaining fields cannot (as above), and one that neither is
apart nor unifies (a local index against a literal one) is not shown unbuildable. A recursive type
is read the same way, its occurrences on the path read as having no value (`cannotBuildIn`: `RAt 1
X`, whose constructor at every index needs a value of the type at that index, has none; `List α`
and `ℕ` have one, at `[]` and `0`). The result is `proved` when it is shown to have none,
`unproved` at any other type (a local, a hidden constant, a constructor not shown unbuildable: not
shown) and `unknown` when `fuel` runs out and when a step throws. The callers read
`unknown` as follows, each the reading that rejects more: `blocksGuardIn` (through
`fieldsCannotBuild`) reads a constructor whose fields are `unknown` as blocking, as one that cannot
be built; `aboutWitnessesIn` rejects a data type under a guard at `unknown` as at `proved`, rejects
a proposition at `unknown` (at `proved` it is read as `False`, which a guard that can fail accepts),
and at a sum read as one of its constructors (`ctorCannotBuild`) excludes a constructor at `unknown`
as at `proved`; within the search `fieldsCannotBuild` and `ctorCannotBuildIn` pass `unknown` on
(`Shown.anyM`, `Shown.allM`). Audit 135 H5: until round 136 an indexed or recursive family with a
constructor was not shown to have no value, so a guard passed `(Unit → VoidAt X) ⊕ At 1 X`
(`res_hat1` of GPUCoreTest/LintEmpty.lean, scratch/s136/b/verify/h5.lean). Audit 137 H4: until
round 138 the result was a `Bool`, `true` when `fuel` ran out or a step threw, so a proposition
nested in one-field structures (`Box`) past the fuel was read as `False`, and a guard that can fail
accepted `Gd X → ∀ p : Pick X, Box^17 (Nonempty p.T ∧ X = X)`, false at every `X` (`p := ⟨Empty⟩`;
scratch/s138/b/verify/h3h4.lean). Breaking change: the type was `Nat → Expr → MetaM
Bool`; its callers are those above, all in this module. -/
def cannotBuild (fuel : Nat) (t : Expr) : MetaM Shown :=
  cannotBuildIn #[] fuel t

/-- Whether the constructor `c`, at the universe levels `ls` and the parameters `args` of its type
(an inductive type with no index), **cannot be built** (rule R6): one
of its fields, data or proof, is shown to have no value (`cannotBuild`, with `fuel` levels), or is a
proof field (`isProposition`) shown empty (`provablyEmpty`): `proved`, else `unknown` when the
search of a field is (its fuel ran out or a step threw), else `unproved`. The simp call of
`provablyEmpty` is made at proof fields only, so that a walk of a large data type stays cheap; a
data field counts when its constructors show it empty. `unknown` when `c` is no constructor (fail
closed); a step that throws throws. Breaking change: the type was `Nat → List Level →
Array Expr → Name → MetaM Bool`; its one caller, `aboutWitnessesIn`, excludes a constructor at
`proved` and at `unknown`. -/
def ctorCannotBuild (fuel : Nat) (ls : List Level) (args : Array Expr) (c : Name) :
    MetaM Shown :=
  ctorCannotBuildIn #[] fuel ls args c

/-- Whether the proposition `t` is **shown to hold** (rule R6): it is shown
inhabited (`domainShownInhabitedS`: `True` in `whnf` at `.all`, or an instance that is trusted
evidence), or in `whnf` at `.all` it is an equation `a = b`, `HEq a b` or `a ↔ b` whose sides are
definitionally equal (`isDefEq` in a new metavariable depth, so that it assigns no metavariable of
the caller), so `rfl` proves it. A hypothesis shown to hold cannot fail. As a `Shown` (route B4): `proved` when a step proves it; else `unknown` when the first step is
`unknown` or the second throws an error that `budgetThrow` reads; else `unproved` (`Shown.anyM`).
Its `catch` is `MetaM`'s (`Core.tryCatch`), which rethrows a raw runtime heartbeat or depth
exception; that escapes. -/
def shownToHoldS (t : Expr) : MetaM Shown :=
  Shown.anyM [domainShownInhabitedS t, show MetaM Shown from do
    try
      let t ← withTransparency .all (whnf (← instantiateMVars t))
      let sides : Option (Expr × Expr) :=
        match t.eq?, t.heq?, t.iff? with
        | some (_, a, b), _, _ => some (a, b)
        | _, some (_, a, _, b), _ => some (a, b)
        | _, _, some (a, b) => some (a, b)
        | _, _, _ => none
      let some (a, b) := sides | return .unproved
      return if (← withoutModifyingState <| withNewMCtxDepth (isDefEq a b)) then .proved
        else .unproved
    catch ex => return if budgetThrow ex then .unknown else .unproved] id

/-- `shownToHoldS t` is `proved`: `false` when it is `unknown` or `unproved`, its value at every
`t` until round 170 (when it read the first step's `unknown` and every throw as `false`). -/
def shownToHold (t : Expr) : MetaM Bool :=
  return (← shownToHoldS t) == .proved

/-- Whether the domain `d` of a function type that the shared check `jointGoals` reads is **shown
to hold** (rule R6): a proposition (`isProposition`) shown to hold (`shownToHoldS`:
`True`, a trusted instance, or an equation whose sides are definitionally equal, as `0 = 0`), or a
type that is no proposition and is shown inhabited (`domainShownInhabitedS`, as `Unit`). A function
type with such a domain whose codomain does not depend on the domain's value has a value exactly
when its codomain has one (apply the function to the domain's value; conversely a constant
function). B236: a proposition that is in `whnf` at `.all` a function type from a type
with no constructor (in `whnf` at `.all`: `False`, `Empty`; so `¬ False`) holds too, by the
eliminator of the empty type. As a `Shown` (route B4): at a type that is
no proposition, `domainShownInhabitedS`; at a proposition, `proved` when a step proves it, else
`unknown` when `shownToHoldS` is or the last step throws an error that `budgetThrow` reads, else
`unproved`. -/
def heldDomainS (d : Expr) : MetaM Shown := do
  unless ← isProposition d do return ← domainShownInhabitedS d
  Shown.anyM [shownToHoldS d, show MetaM Shown from do
    try
      let .forallE _ a _ _ ← withTransparency .all (whnf (← instantiateMVars d)) | return .unproved
      let .const n _ := (← withTransparency .all (whnf a)).getAppFn | return .unproved
      let some (.inductInfo i) := (← getEnv).find? n | return .unproved
      return if i.ctors.isEmpty then .proved else .unproved
    catch ex => return if budgetThrow ex then .unknown else .unproved] id

/-- `heldDomainS d` is `proved`: `false` when it is `unknown` or `unproved`, its value at every
`d` until round 170 (when a step that threw was read as `false`; fail closed for a caller that
reads the function type further on `true`). -/
def heldDomain (d : Expr) : MetaM Bool :=
  return (← heldDomainS d) == .proved

/-- The metavariables that the expression `e` mentions, as it is and with its assigned
metavariables instantiated (rule R6): the variables of the shared check
`jointGoals` that `e` mentions, an assigned one included (a goal that mentions one is tied to every
other goal that does, whatever the value it was given). -/
def jointMVars (e : Expr) : MetaM (Array MVarId) := do
  return ((← instantiateMVars e).collectMVars (e.collectMVars {})).result

/-- A **value of the type** `ty` made of new metavariables, for the shared check `jointGoals` (rule
R6), with `depth` levels: when `ty` is no proposition and its `whnf` at the default
transparency is a structure (an inductive type with one constructor, no index and no recursion,
applied to its parameters), its constructor applied to a value of each field, made the same way
(each field's type at the values of the fields before it); otherwise, and at depth `0`, one new
metavariable of type `ty`. So a projection of the value reduces to the metavariable of its field
(`ToyExec.write` of the value is `?write`), which unification can assign, while a projection of one
metavariable of a structure type is stuck, and unification fails at it (fail closed). -/
partial def jointValue (depth : Nat) (ty : Expr) : MetaM Expr := do
  let fresh := mkFreshExprMVar ty
  if depth == 0 || (← isProp ty) then return ← fresh
  let w ← whnfD ty
  let .const k ls := w.getAppFn | fresh
  let some (.inductInfo v) := (← getEnv).find? k | fresh
  unless v.numIndices == 0 && !v.isRec && v.ctors.length == 1 &&
      w.getAppNumArgs == v.numParams do
    return ← fresh
  let some (.ctorInfo cv) := (← getEnv).find? v.ctors.head! | fresh
  let mut c := mkAppN (mkConst cv.name ls) w.getAppArgs
  let mut t ← instantiateForall (cv.type.instantiateLevelParams cv.levelParams ls) w.getAppArgs
  for _ in [0:cv.numFields] do
    let .forallE _ d b _ ← whnfD t | return ← fresh
    let m ← jointValue (depth - 1) d
    c := mkApp c m
    t := b.instantiate1 m
  return c

/-- The expression `e` with **each witness generalized once**, for the shared check `jointGoals`
(rule R6): every free variable of `e` that `gen` marks (in `aboutWitnessesIn`, a
witness) is replaced by its value in the table `tbl` (each witness with its value, shared by all
the goals), made at its first use by `jointValue` (`4` levels) at the witness's type, in which the
witnesses are replaced the same way first; the result is the new expression and the new table.
So every expression that mentions a witness is the same expression in the same metavariables:
with `w := ToyExec.write X`, `w` and `Nat.succ w` become `?w` and `Nat.succ ?w`, and unification
keeps their relation (`?w =?= 1` and `Nat.succ ?w =?= 1` do not both hold); an index that is a
function unification does not invert of a witness (`dblJ ?w =?= 0`, `dblJ` a definition by
multiplication), and a projection past the `4` levels, are not unified (fail closed). Each
projection of a structure value so made is then reduced (`ToyExec.read ⟨?w, ?a, ?t, ?r⟩` is `?r`),
so that one field's metavariable may be assigned a term in another's: `ReadBeforeArrive X`, which
is `Nat.le (Nat.succ X.read) X.arrive`, is built by `Nat.le.refl` at `?a := Nat.succ ?r`, which the
occurs check refuses while `?r` is written `ToyExec.read ⟨?w, ?a, ?t, ?r⟩`. A substitution of values
for the witnesses throughout `e`, types included, keeps `e` well typed, and so does the reduction,
a definitional equality. -/
partial def jointAbstract (gen : Expr → Bool) (tbl : Array (Expr × Expr)) (e : Expr) :
    MetaM (Expr × Array (Expr × Expr)) := do
  let mut tb := tbl
  let mut xs : Array Expr := #[]
  let mut vs : Array Expr := #[]
  for x in (collectFVars {} e).fvarIds do
    let xe := mkFVar x
    unless gen xe do continue
    if let some (_, v) := tb.find? (·.1 == xe) then
      xs := xs.push xe
      vs := vs.push v
    else
      let (ty, tb') ← jointAbstract gen tb (← instantiateMVars (← inferType xe))
      let v ← jointValue 4 ty
      tb := tb'.push (xe, v)
      xs := xs.push xe
      vs := vs.push v
  let red (x : Expr) : MetaM TransformStep := do
    let s? ← match x with
      | .proj _ _ s => pure (some s)
      | _ => do
        let .const f _ := x.getAppFn | pure none
        let some i ← getProjectionFnInfo? f | pure none
        pure (if x.getAppNumArgs == i.numParams + 1 then some x.appArg! else none)
    let some s := s? | return .continue
    unless (← ctorHead? (← instantiateMVars s)).isSome do return .continue
    return .visit (← whnfR x)
  return (← Meta.transform (e.replaceFVars xs vs) (post := red), tb)

/-- The goal `e` of the shared check `jointGoalsIn` without its mark `lintJointDerived` (rule R6,
audit 148 H5: a codomain of an implication read through), which may stand under a mark
`lintJointObligation`, the obligation's mark kept; `e` itself when it has none. -/
def jointUnderived (e : Expr) : Expr :=
  match annotation? `lintJointObligation e with
  | some o => mkAnnotation `lintJointObligation ((annotation? `lintJointDerived o).getD o)
  | none => (annotation? `lintJointDerived e).getD e

/-- Whether the goal `e` of the shared check `jointGoalsIn` is **derived** (rule R6):
marked `lintJointDerived`, under a mark `lintJointObligation` or not, as the search marks the
codomain of an implication it reads through its domain. -/
def jointDerived (e : Expr) : Bool :=
  jointUnderived e != e

/-- The part `e` that the shared check `jointGoalsIn` makes of one of its goals (a field of a
structure, of an indexed family's constructor or of a choice's constructor, or the codomain of an
implication read through) under **every mark of that goal** (rule R6): marked
`lintJointDerived` when `dv` (the goal is derived, `jointDerived`, or `e` is a codomain read
through), and that under `lintJointObligation` when `ob` (the goal is an obligation).
These are the two marks a goal of the search carries (the others, `lintJointBuilt`,
`lintJointUnread`, `lintJointLater`, `lintJointLaterTied` and, since round 152, `lintJointPending`,
mark the goals of `done`). Every assignment that builds a derived goal builds each of its parts, so
a part of a derived goal is derived too, and a fact for later goals when it is deferred
(`jointFacts`). Until round 150 a split kept only the obligation mark, so with `a : A X`, `b : A X →
((B X → Q X) ∧ True)`, `k : (B X → Q X) → R X` and `n : ¬ R X` (false: `n (k (b a).1)`) the field `B
X → Q X`, deferred, was no fact `k`'s domain was read through, and the four passed. -/
def jointMark (ob dv : Bool) (e : Expr) : Expr :=
  let e := if dv then mkAnnotation `lintJointDerived e else e
  if ob then mkAnnotation `lintJointObligation e else e

/-- The **foralls deferred** among the goals `done` of the shared check `jointGoalsIn` (rule R6): every goal of `done` marked `lintJointLater` or `lintJointLaterTied` (its verdict
not yet decided), its marks removed (`jointUnderived`), a hypothesis of the premise or a codomain
derived by reading an implication through. Each is a goal, so every assignment that builds the
goals builds it, whatever its verdict will be. -/
def jointDeferred (done : Array Expr) : Array Expr :=
  done.filterMap fun e =>
    jointUnderived <$> (annotation? `lintJointLater e).orElse fun _ => annotation? `lintJointLaterTied e

/-- The **goals built** among the goals `done` of the shared check `jointGoalsIn` (rule R6): every goal of `done` but the foralls deferred that are not derived
(marked `lintJointLater` or `lintJointLaterTied`, not `lintJointDerived`: hypotheses of the premise,
their verdict not yet decided), its marks removed (`jointUnderived`); that is, the goals passed
without being read (marked `lintJointUnread`), the goals replaced by the fields of
their one constructor, the goals that mention no variable, passed, and the implications read through
their domain (all three marked `lintJointBuilt`; the last since round 148), the
indexed families and choices built at a constructor (unmarked), and, since round 149, the codomains of implications read through that were deferred (`jointDerived`), and, since
round 152, the goals pending (marked `lintJointPending`: a goal that mentions no
variable whose codomain depends on a proof of its domain, a proposition not yet shown to hold or
given, kept among the goals built as until round 152 and read again when the goals are done). Every
assignment that builds the goals builds each of them. A forall deferred that is not derived is a
fact for a later negation (`jointDeferred`, read by `jointGoalsIn`) and, since round 153 (`jointFactsOf`), for a later goal written as an implication, not for a goal that only unfolds to
one: reading a hypothesis's implication through another hypothesis deferred unfolds what the search
may not decide, so `lo_proj` (GPUCoreTest/Lint.lean, the shape of `launchOrder_countermodel`),
true, was rejected in a trial (its `¬ S.killed X → ThreadFair X ∧ …` read through `¬
S.killed X`). Until round 147 only the goals passed without being read were read so (`jointGiven`),
so a structure `S := Q X ∧ R X` replaced by its fields was no fact a later `¬ S` was read through;
until round 148 an implication read through its domain was dropped once its codomain replaced it, so
with `S := True → Q X` the hypotheses `a : P X`, `b : P X → S` and `c : P X → ¬ S` (false: `c a (b
a)`) left `Q X` but not `S` among the facts, and `¬ S`, deferred, passed; until round 149 the
foralls deferred were left out, so with `S := B X → Q X`, `B X` held by nothing, `b` was read
through `P X` to `S`, which was deferred (its domain not shown to hold) and so no fact, and `¬ S`,
read through `P X` and deferred too, was matched against nothing, both then passing as untied
(`jointLaterPasses`). -/
def jointFacts (done : Array Expr) : Array Expr :=
  done.filterMap fun e =>
    match (annotation? `lintJointLater e).orElse fun _ => annotation? `lintJointLaterTied e with
    | some g => if jointDerived g then some (jointUnderived g) else none
    | none => some (jointUnderived ((((annotation? `lintJointUnread e).orElse fun _ =>
        annotation? `lintJointBuilt e).orElse fun _ => annotation? `lintJointPending e).getD e))

/-- The facts the domain `d` of the forall goal with codomain `b` of the shared check
`jointGoalsIn` is matched against (rule R6): the goals built (`jointFacts`), and,
when `b` is `False` (in `whnf` at transparency `.all`: a negation `¬ S`, `S → False`, `a ≠ b`),
every forall deferred too (`jointDeferred`), since a goal and its negation do not hold together,
whatever the goal is; `jointFacts` alone when a step throws. -/
def jointFactsFor (done : Array Expr) (b : Expr) : MetaM (Array Expr) := do
  if b.hasLooseBVars then return jointFacts done
  try
    if (← withTransparency .all (whnf b)).isConstOf ``False then
      return jointFacts done ++ jointDeferred done
    return jointFacts done
  catch _ => return jointFacts done

/-- The facts the domain `d` of the forall goal `g` with codomain `b` of the shared check
`jointGoalsIn` is matched against (rule R6): `jointFactsFor done b`, and, when `g`
is **written as an implication** (instantiated, its marks and other metadata removed, a forall
before any unfolding) and `d` is a forall that is **no negation** (in `whnf` at transparency
`.all`, a forall whose codomain, in `whnf` at `.all` when it does not depend on the bound
proof, is not `False`), every forall deferred too (`jointDeferred`), derived or not: a premise used
as a whole by a later implication (`F` in `F → Q`) is a fact for it whatever its own mark (built,
pending or deferred), since every assignment that builds the goals builds `F`. The match is
`jointGiven`'s (`isDefEq` at transparency `.all` in a new metavariable depth), so
`F := (h : D) → Tail D R h` and `F := D → R` (`Tail D R h := R`, reducible) are one fact, and
`[F, F → Q, ¬ Q]` is not built at either spelling, in any order (GPUCoreTest/LintJoint4.lean).
Until round 153 `D → R`, a forall whose domain is not given, was deferred (`lintJointLater`), not
pending as its dependent spelling was, and so no fact for `F → Q`, and the list was built at that
spelling. A goal that only unfolds to a forall, and a domain that is a negation, keep
`jointFactsFor`'s facts: GPUCoreTest/Lint.lean's `lo_proj` reads `(cudaStated O).Fair X`, whose
structure's field `¬ S.killed X → ThreadFair X ∧ …` is written as an implication once the
definition is unfolded, and reading it through its conjunct `¬ S.killed X`, deferred, unfolds what
the search may not decide (`jointFacts`; round 149's trial, and round 153's first form of this
function, which tested `g` alone, rejected the true `lo_proj`). So a contradiction that needs a
deferred negation as an implication's domain (`[¬ A, ¬ A → Q, ¬ Q]`) is not seen here (a residual,
R148-H5's; GPUCoreTest/LintJoint4.lean pins it). Audit 153 H4: the shared check passes this
function, not its value, to `jointGivenBy`, which applies it to the domain and to **each side of a
conjunctive domain** in turn (`jointFactsOf done g b side`), so a side that is a forall and no
negation is matched against the foralls deferred too, while the whole conjunction, no forall, keeps
`jointFactsFor`'s facts: `k : ((D → R) ∧ S) → Q` is read through `f : D → R`, deferred, and
`s : S` (GPUCoreTest/LintJoint5.lean; until round 154 the sides were matched against the whole
domain's facts, and so the deferred `f` was none of them). -/
def jointFactsOf (done : Array Expr) (g b d : Expr) : MetaM (Array Expr) := do
  let fs ← jointFactsFor done b
  unless (← instantiateMVars g).consumeMData.isForall do return fs
  let w ← try withTransparency .all (whnf (← instantiateMVars d)) catch _ => return fs
  let .forallE _ _ c _ := w | return fs
  let c ← if c.hasLooseBVars then pure c.consumeMData else
    try withTransparency .all (whnf c) catch _ => return fs
  if c.isConstOf ``False then return fs
  return fs ++ (jointDeferred done).filter fun e => !fs.contains e

/-- A constructor field's type or value `e` in the one normal form that the joint check reads it in
(rule R6): its metavariables instantiated, then beta and zeta reduced
to a **fixpoint** (`Core.transform`): every `let` unfolded and every beta redex reduced before its
subterms are visited (`pre`), and an application rebuilt from visited subterms reduced again when
its head has become a lambda (`post`), the result visited in turn. So no subterm of the result is a
`let` or a beta redex: `(let f := fun _ : Unit => T; f) u` is `T` (until round 159 the `post` was
the default and that application stayed `(fun _ : Unit => T) u`, which mentions `u`). It takes no
delta, iota or projection step, so it ends on a well-typed field type, where beta-zeta reduction is
strongly normalizing; `Core.transform`'s heartbeat and depth checks bound it on any other.
`jointFieldsGiven` reads every field in it (`jointOpenMentioned`, `jointFieldsMentioned`). -/
private def jointFieldNormal (e : Expr) : MetaM Expr := do
  Core.transform (← instantiateMVars e)
    (pre := fun e => do
      if let .letE _ _ v b _ := e then return .visit (b.instantiate1 v)
      return if e.isHeadBetaTarget then .visit e.headBeta else .continue)
    (post := fun e => return if e.isHeadBetaTarget then .visit e.headBeta else .done e)

/-- The metavariables that `e` mentions in its normal form (`jointFieldNormal`), with that form:
one pass over it (`Expr.collectMVars`), so a test of `n` fields against it is one lookup each. -/
private def jointMVarsOf (e : Expr) : MetaM (Expr × Std.HashSet MVarId) := do
  let t ← jointFieldNormal e
  return (t, ((t.collectMVars {}).result.foldl (·.insert ·) {}))

/-- The field `e` (a type or a value) of a constructor that `jointFieldsGiven` reads, in its normal
form (`jointFieldNormal`), with the open data fields among `xs` that it mentions (`data` marks the
data fields; an assigned one is instantiated away, so it is never among them): the **one test** of
audit 157 M2 for a proof field's type (whether it is matched whole). One pass over the normal form
and one lookup per field (until round 159 one scan of the normal form per field). -/
private def jointOpenMentioned (e : Expr) (xs : Array Expr) (data : Array Bool) :
    MetaM (Expr × Array Expr) := do
  let (t, ms) ← jointMVarsOf e
  return (t, (xs.zip data).filterMap fun (x, b) =>
    if b && x.isMVar && ms.contains x.mvarId! then some x else none)

/-- For each of the fields `xs` of a constructor, whether **another** field mentions it (its type
or its value, in normal form): computed once per terminal state of
`jointFieldsGiven`, each field's type and value normalized and scanned once (`jointMVarsOf`), so
for `n` fields whose types and values have normal forms of size at most `s` it costs `O(n · s)`
expected (hash lookups) plus the `2 · n` normalizations; until round 159 each open data field
scanned every other field, each scan normalizing it and testing all `n` fields, `O(n^3 · s)`. -/
private def jointFieldsMentioned (xs : Array Expr) : MetaM (Array Bool) := do
  let idx : Std.HashMap MVarId Nat := xs.zipIdx.foldl (init := {}) fun m (x, k) =>
    if x.isMVar then m.insert x.mvarId! k else m
  let mut seen := Array.replicate xs.size false
  for (y, j) in xs.zipIdx do
    for e in [← inferType y, y] do
      for m in (← jointMVarsOf e).2 do
        if let some k := idx[m]? then
          if k != j then seen := seen.set! k true
  return seen

mutual

/-- The worker of `jointGivenBy` (rule R6): whether the
domain `d` (or a side of it) is given, by the facts `facts d` or shown to hold (`heldDomain`), the
sides already decided read from `memo`. Private since round 155, because its memo
is keyed by the side alone: a call is correct only when `memo` was fresh at the outermost call and
serves one `gen`, `tbl` and `facts`. `jointGivenBy`, its one caller outside the workers, allocates a
fresh memo per call, and passes as `facts` its wrapper that reads each distinct side once,
instantiated in the callback's own state. Each fact and each route is an
alternative: one that runs out of a budget leaves the side to the next, and a side that none gives
while one ran out is no answer (a throw tagged `budgetTag`), its memo entry dropped so that a later
alternative tests it again. See `jointGivenBy` for what it decides and what it costs. -/
private partial def jointGivenIn (gen : Expr → Bool) (tbl : Array (Expr × Expr))
    (facts : Expr → MetaM (Array Expr)) (memo : IO.Ref (Std.HashMap Expr Bool)) (d : Expr) :
    MetaM Bool := do
  let d ← instantiateMVars d
  -- audit 153 M4: a side decided before (structurally equal, instantiated) is not decided again
  if let some v := (← memo.get)[d]? then return v
  -- audit 154 L1, audit 155 M3, audit 156 M2: `jointGivenBy`'s wrapper runs the callback in
  -- `try` and `withoutModifyingState`, its facts instantiated there
  let us ← facts d
  let fact (u : Expr) : MetaM Bool := do
    try
      withoutModifyingState do
        let same (a b : Expr) : MetaM Bool := do
          let a ← instantiateMVars a
          let b ← instantiateMVars b
          withNewMCtxDepth <| withTransparency .all <| isDefEq a b
        if ← same u d then return true
        let (ua, tb) ← jointAbstract gen tbl u
        let (da, _) ← jointAbstract gen tb d
        same ua da
    catch ex => if budgetThrow ex then throw ex else return false
  let mut unk := false
  let mut v := false
  try v ← anyBudgetM us.toList fact
  catch ex => if budgetThrow ex then unk := true else throw ex
  -- audit 154 H5: or shown to hold, by the test the whole domain gets (`heldDomainS`), at the
  -- witnesses' values (as the shared check's retry tests it) or as it is (as its test of a goal
  -- that mentions no variable does), so that a side `True` of `(D → R) ∧ True` is given too;
  -- audit 162 H1 (B4, B5): a test that ran out of a budget (`unknown`) leaves the side
  -- to the routes below, and when none gives it the side is no answer: the check ends (a throw
  -- tagged `budgetTag`, which each catch here rethrows to the shared check's own, fail closed)
  unless v do
    let h ← try
        withoutModifyingState do
          Shown.anyM [← instantiateMVars (← jointAbstract gen tbl d).1, d] heldDomainS
      catch ex => pure (if budgetThrow ex then .unknown else .unproved)
    v := h == .proved
    if h == .unknown then unk := true
  -- audit 152 H4: a conjunction through its sides; audit 153 H4: each side with its own facts;
  -- audit 155 H6: any inductive proposition through one of its constructors, each field given
  -- (`jointFieldsGiven`; until round 156 only `And`, so `S ∨ T` was not given by `s : S`); the
  -- side read as not given while it is decided, so that a side that unfolds to itself ends
  unless v do
    let mut w? : Option Expr := none
    try w? := some (← withTransparency .all (whnf d))
    catch ex => if budgetThrow ex then unk := true
    if let some w := w? then
      memo.modify (·.insert d false)
      try v ← jointBuiltGiven gen tbl facts memo w
      catch ex => if budgetThrow ex then unk := true
  if !v && unk then
    memo.modify (·.erase d)
    throwError MessageData.tagged budgetTag m!"a side's test ran out of a budget, nothing gave it"
  memo.modify (·.insert d v)
  return v

/-- Whether the side `w` (in `whnf` at transparency `.all`) that `jointGivenIn` decides is **built
by one constructor** of its type (rule R6): `w` an inductive type with no index and
no recursion applied to its parameters (`And`, `Or`, `Iff`, `Exists`, `True`, a structure or an
inductive proposition of the user's, one in `Type` too, as `SigT S` with one field `s : S`, BUGS
B252), and some constructor of it, its fields new metavariables at a new depth, with **each field
given** (`jointFieldsGiven`). Every assignment that builds the goals builds the fields, so the
constructor applied to them builds `w`. Each constructor is an alternative (`anyBudgetM`). `false`
for any other `w` (a forall, an indexed family such as `Eq`, a recursive type). In
`withoutModifyingState`, so nothing it assigns survives it. -/
private partial def jointBuiltGiven (gen : Expr → Bool) (tbl : Array (Expr × Expr))
    (facts : Expr → MetaM (Array Expr)) (memo : IO.Ref (Std.HashMap Expr Bool)) (w : Expr) :
    MetaM Bool := do
  let .const n ls := w.getAppFn | return false
  let some (.inductInfo i) := (← getEnv).find? n | return false
  unless i.numIndices == 0 && !i.isRec && w.getAppNumArgs == i.numParams do return false
  -- each constructor an alternative: one that runs out of a budget leaves `w` to the next
  anyBudgetM i.ctors fun c => do
    let some (.ctorInfo ci) := (← getEnv).find? c | return false
    withoutModifyingState <| withNewMCtxDepth do
      let ty ← instantiateForall (ci.type.instantiateLevelParams ci.levelParams ls) w.getAppArgs
      let (xs, _, _) ← forallMetaTelescopeReducing ty (some ci.numFields)
      let data ← xs.mapM fun x => return !(← isProp (← inferType x))
      jointFieldsGiven gen tbl facts memo xs data 0

/-- The fields `xs` (new metavariables, at a new depth) of a constructor that `jointGivenIn` tries
from the `i`-th on (rule R6): whether **each is given**, each field read in one
normal form by one test (`jointOpenMentioned`), a proof field whose type mentions no
data field still open (`data`, a metavariable not assigned) by `jointGivenIn` itself
(the memo shared, so a side is decided once), a proof field whose type mentions one by a fact of
`facts` that it is definitionally equal to (`isDefEq` at transparency `.all`, which may assign the
open data fields only: the search's metavariables belong to an outer depth), each such fact tried
in turn, in its own saved state, until the fields after it are given too (its facts read once per
distinct open side); and at the end every data field assigned (so `∃ x, P x` is
given by a fact `P 0`) or, audit 156 M4, mentioned by no other field (`jointFieldsMentioned`, once
per terminal state) and of a type shown inhabited (`domainShownInhabited`: so `∃ _ :
Unit, S` is given by `s : S`) or, audit 158 M2, given as a side by `jointGivenIn` (so `p : SigT S`,
built from `s : S`). -/
private partial def jointFieldsGiven (gen : Expr → Bool) (tbl : Array (Expr × Expr))
    (facts : Expr → MetaM (Array Expr)) (memo : IO.Ref (Std.HashMap Expr Bool))
    (xs : Array Expr) (data : Array Bool) (i : Nat) : MetaM Bool := do
  if h : i < xs.size then
    unless data[i]! do
      -- audit 157 M2: the type in the normal form of the final test below, which decides both
      -- whether the field is matched whole and what is matched (until round 158 `headBeta` only)
      let (t, opened) ← jointOpenMentioned (← inferType xs[i]) xs data
      if opened.isEmpty then
        unless ← jointGivenIn gen tbl facts memo t do return false
      else
        -- audit 156 M3: read once per distinct open side (`jointGivenBy`'s wrapper), not once per
        -- attempt of the fields before it (until round 157)
        let us ← facts t
        -- each fact an alternative (`anyBudgetM`: one that runs out of a budget leaves the next)
        return ← anyBudgetM us.toList fun u => do
          let s ← saveState
          if ← (try withTransparency .all (isDefEq u t)
              catch ex => if budgetThrow ex then throw ex else pure false) then
            if ← jointFieldsGiven gen tbl facts memo xs data (i + 1) then return true
          s.restore
          return false
    jointFieldsGiven gen tbl facts memo xs data (i + 1)
  else
    -- audit 156 M4: a data field still open is given when no other field mentions it (its type,
    -- or its value) and its type is shown inhabited (`domainShownInhabited`; until round 157 every
    -- data field had to be assigned, and `∃ _ : Unit, S` was not given by `s : S`); each other
    -- field read in normal form, so `h : (fun _ => S) ?w` does not mention `?w`;
    -- audit 158 M3: what each field mentions computed once for this state
    let seen ← jointFieldsMentioned xs
    (xs.zip (data.zip seen)).allM fun (x, b, m) => do
      if !b || (← x.mvarId!.isAssigned) then return true
      if m then return false
      let ty ← instantiateMVars (← inferType x)
      -- two alternatives (`anyBudgetM`): shown inhabited (an `unknown` search reads as not shown;
      -- `jointGivenIn` tests `ty` again and ends the check when it stays `unknown`), or,
      -- audit 158 M2, built from the facts, as a side (`jointGivenIn`, the memo shared: its own
      -- constructor when it is a non-recursive inductive with no index, so `p : SigT S` of
      -- `Outer S` is given by `s : S`; until round 159 a type not shown inhabited was not given)
      anyBudgetM [false, true] fun built => do
        try
          if built then jointGivenIn gen tbl facts memo ty
          else withoutModifyingState (domainShownInhabited ty)
        catch ex => if budgetThrow ex then throw ex else pure false

end

/-- Whether the domain `d` of a forall goal of the shared check `jointGoalsIn` is **given**: one of
the goals that every assignment building the goals builds, read from `facts`, the facts each
position allows (rule R6, audit 145 H5, audit 146 H1: the goals built, `jointFacts`; audit 148
H5: and the foralls deferred, for a negation, `jointFactsFor`; audit 152 H4: and for a forall
domain of a goal written as an implication, `jointFactsOf`; audit 145 H5 read only the goals passed
without being read, a local predicate's application, a projection, a constant that does not unfold,
a sort). `d` is given when it and a goal of `facts d` are definitionally equal without assigning any
metavariable (`isDefEq` in a new metavariable depth, at transparency `.all`), as they are
(instantiated) or at the witnesses' values (`jointAbstract`, the table `tbl`, each local that `gen`
marks; the goal's values made first, the domain's after them). Every assignment that builds the
goals builds that goal, so the domain then holds, and the forall has a value exactly when its
codomain has one. Audit 152 H4: a domain that is a conjunction (in `whnf` at transparency `.all`,
instantiated: `D ∧ S`) that no goal of `facts` is as a whole is given when each of its sides is,
read so in turn, since every assignment that builds both sides builds the conjunction; so the
pending function `(h : D ∧ S) → Tail (D ∧ S) R h` is read through the separate facts `D` and `S`
(GPUCoreTest/LintJoint4.lean; until round 153 only a goal `D ∧ S` gave it). Audit 153 H4: **each
side is matched against the facts of its own position**, `facts side`, as the whole domain is
against `facts d`: so with `jointFactsOf`, a side that is a forall and no negation, of a goal
written as an implication, is matched against the foralls deferred too, and `[f : D → R, s : S, k :
((D → R) ∧ S) → Q, nq : ¬ Q]` (refuted by `nq (k ⟨f, s⟩)`) reads `k` through `f`, deferred, and `s`,
at both spellings of `f` and of `k`'s side (`(h : D) → Tail D R h`) and in every order
(GPUCoreTest/LintJoint5.lean); until round 154 both sides were matched against the facts of the
whole conjunction, which is no forall, so the deferred `f` was no fact for its side `D → R` and the
list was accepted at the non-dependent spelling. Audit 154 H5: **each side also gets the test the
whole domain gets**: a side (or `d`) that no fact matches is given when it is shown to hold
(`heldDomain`: `True`, `0 = 0`, a trusted instance such as `Nonempty ℕ`, and since round 156 `¬
False`, B236), at the witnesses' values (`jointAbstract`, as the shared check's retry tests a whole
domain) or as it is (as its test of a goal that mentions no variable does). So `[f : D → R, k : ((D
→ R) ∧ True) → Q, nq : ¬ Q]` (refuted by `nq (k ⟨f, trivial⟩)`) reads `k` through `f` and `True`,
with the sides in either order, at both spellings of `f` and in every order
(GPUCoreTest/LintJoint5.lean, `p16_`); until round 155 a side was given by a fact only, and the
list was accepted (scratch/s155/b/verify/h5.lean). Audit 155 H6: **a side is also built**: a side
(or `d`) that no fact matches and `heldDomain` does not show is given when, in `whnf` at `.all`, it
is an inductive type with no index and no recursion (`Or`, `Iff`, `Exists`, `True`, a structure or
an inductive proposition of the user's; `And` as until round 156; since round 158, B252, one in
`Type`, such as a structure `SigT S` whose one field is `s : S`, `p20_`) one of whose constructors
has **every field given** (`jointBuiltGiven`, `jointFieldsGiven`): a proof field by this same test
(its own facts, the memo), a field that mentions a data field (the witness of `Exists.intro`) by a
fact it is definitionally equal to, which assigns the data field, and a data field
left open by its type shown inhabited when no other field mentions it (`∃ _ : Unit, S` by `s : S`,
`p18_`; until round 157 every data field had to be assigned, and those lists were accepted). So `[f
: D → R, s : S, k : ((D → R) ∧ (S ∨ T)) → Q, nq : ¬ Q]` (refuted by `nq (k ⟨f, Or.inl s⟩)`) reads
`k` through `f` and `Or.inl s`, and so do `Or.inr` (`t : T`), the sides swapped, a whole domain `S ∨
T`, an `∃` side given by `p : P 0` and an `Iff` side given by `S → T` and `T → S`, in every order
and at both spellings of `f` (GPUCoreTest/LintJoint5.lean, `p17_`); until round 156 only a
conjunction was read through its sides, and these lists were accepted
(scratch/s156/b/verify/h6.lean). Audit 157 M2: whether a field mentions a data field is read in one
normal form, beta and zeta reduced (`jointFieldNormal`), so `∃ u : Unit, S ∧ ((fun _ : Unit => T)
u)` with its redex kept is given by `s : S` and `t : T` (`p19_`), and since round 159 the normal form is a fixpoint, so `∃ u : Unit, S ∧ ((let f := fun _ : Unit => T; f) u)` is given
too (`p21_`). Audit 158 M2: a data field left open whose type is not shown inhabited is given when
that type is given as a side (its own round: a non-recursive inductive with no index built through
its constructor), so `Outer S` whose one field has type `SigT S` is given by `s : S`, at two levels
and three (`p22_`). Residuals: a field that mentions a data field is matched as a whole, so `∃ x, P
x ∧ Q x` is not given by `P 0` and `Q 0` (`q19_`); and a data field that another data field's type
mentions is not given (`n` of `Sig.intro (n : ℕ) (v : Fin n) (s : S)`). **What it promises**: `facts
side`, the matches, the tests of `heldDomainS` and each constructor tried run in
`withoutModifyingState`, so nothing that any of them assigns survives the call, whatever `facts` is
(until round 156 `facts` ran outside it, and a callback that assigned a metavariable
it captured and returned `#[]` kept the assignment, scratch/s156/b/verify/ m3.lean;
GPUCoreTest/LintJoint5.lean pins it now); `whnf` assigns none. Audit 156 M2: the callback's facts
are instantiated in its own state, before it is undone, so a callback that assigns a metavariable it
captured (or made) and returns it gives the value assigned (until round 157 the metavariable,
unassigned after, matched nothing: `false` at `D` for `?p := D`; LintJoint5 pins `true`). **A
callback's first answer for a side is final** for the call: `facts` is read once per distinct side
(instantiated), an open field's side too (until round 157 an open field's `facts t`
was read outside the memo, once per attempt of the fields before it; LintJoint5 pins one read), and
its answers need not agree across sides (m3.lean, `both^2 D`); the shared check's `facts`,
`jointFactsOf`, reads `done` and `whnf` only. `facts side`, each match, each test of `heldDomainS`,
the `whnf` of a side and each constructor tried run inside `try`: an error that one throws reads as
no fact, no match, not shown to hold and not built, so a side whose every step throws is not given
(`false`), and the exception does not reach the caller (until round 155 `facts d` ran
outside the `try`, and a callback that threw threw past `jointGivenBy`), except an error that
`budgetThrow` reads, which each `try` rethrows (route B5); and a side that
nothing gives and whose `heldDomainS` is `unknown` (a search that ran out of a budget) throws an
error tagged `budgetTag` (route B4), so the shared check's own `catch` (`jointMayBuild`,
`jointCtorMayBuild`) ends it, fail closed (until round 170 both were read as not given, and the goal
was deferred and could pass). A runtime exception (the heartbeat limit, the recursion depth, an
interrupt), which `try` does not catch (`Core.tryCatch`), propagates.

**What it costs**: one **round** per distinct side, a side being `d` or a side of a
field of a constructor of a side, reached from it through `whnf` at transparency `.all` (a
conjunction's two sides, a disjunction's two alternatives), and two sides being one when they are
structurally equal once instantiated (`Std.HashMap Expr Bool`, `memo`, local to the call: a side
decided once is read from it after). A round is one computation of `facts side`, one match of the
side against each of its facts (at most two `isDefEq` calls and two `jointAbstract` calls each),
when none matches one `jointAbstract` call and at most two tests of `heldDomain`,
and, when neither gives it, one `whnf` of the side and, at an inductive proposition, one try per
constructor: its fields made, each proof field that mentions no open data field
decided as a side (its own round, or read from the memo), each that mentions one matched against its
facts (one `isDefEq` per fact, the facts of the fields after it tried behind each match, so at most
the product of their counts per constructor; only `∃` and dependent structures have such fields),
and per terminal state one pass over the fields' normal forms (`jointFieldsMentioned`, `O(n · s)`
for `n` fields of normal-form size at most `s`; until round 159 `O(n^3 · s)`), then
per data field left open one `domainShownInhabited` and, when that fails, its type
decided as a side (a round of its own or read from the memo). The nested sides end: a
side is read as not given while it is decided (the memo), and a non-recursive inductive's field
types mention only constants declared before it and its parameters; a chain of distinct sides that
`whnf` unfolds without end is bounded only by the heartbeat limit. So a domain whose conjunction
tree, unfolded, has `n` distinct sides costs at most `n` rounds, whatever the sharing: `both^k D`
(`both P := P ∧ P` nested `k` times around `D`) with the fact `D` has `k + 1` distinct sides and
costs `k + 1` rounds (scratch/s154/b/verify/m4/: k = 20 in under a second;
GPUCoreTest/LintJoint5.lean pins it given). It takes no step of the shared check's fuel. Until
round 154 there was no memo, and each occurrence of a side was decided again: `2 ^ (k + 1) - 1`
rounds for `both^k D` (scratch/s154/b/verify/m4/ measured the base). The memo is sound because a
round assigns nothing that survives it (what it promises), so, when the facts of a side depend on
the side alone, a side's verdict does not depend on when it is decided (a side is read as not given
while it is decided, so a side that unfolds to itself ends); the memo is allocated here, fresh for
each call, and the worker that takes it is private. -/
def jointGivenBy (gen : Expr → Bool) (tbl : Array (Expr × Expr))
    (facts : Expr → MetaM (Array Expr)) (d : Expr) : MetaM Bool := do
  -- audit 156 M2, M3: each distinct side read once, its facts instantiated in its own state
  let read ← IO.mkRef ({} : Std.HashMap Expr (Array Expr))
  let once (e : Expr) : MetaM (Array Expr) := do
    let e ← instantiateMVars e
    if let some us := (← read.get)[e]? then return us
    let us ← try
        withoutModifyingState do (← facts e).mapM instantiateMVars
      catch ex => if budgetThrow ex then throw ex else pure #[]
    read.modify (·.insert e us)
    return us
  jointGivenIn gen tbl once (← IO.mkRef {}) d

/-- Whether the domain `d` of a forall goal of the shared check `jointGoalsIn` is given by one of
the goals `us` (rule R6): `jointGivenBy` with the facts `us` for the domain and for
each of its sides alike, at the same cost (one round per distinct side). The shared
check calls `jointGivenBy` with the facts of each position (`jointFactsOf`); this
form, with one fact set, is kept for direct calls (scratch/s154/b/verify/m4/,
GPUCoreTest/LintJoint5.lean). -/
def jointGiven (gen : Expr → Bool) (tbl : Array (Expr × Expr)) (us : Array Expr) (d : Expr) :
    MetaM Bool :=
  jointGivenBy gen tbl (fun _ => pure us) d

/-- The head of the goal `e` of the shared check `jointGoalsIn` when **no assignment can change
it** (rule R6): the head of its `whnf` at transparency `.all` (instantiated) when
that is a local or a projection of one (through projections), the local not one that `gen` marks
(a witness, whose value's fields are metavariables) and the head mentioning no metavariable;
`none` otherwise (a metavariable, a constant that does not unfold, a sort, an application), and
when a step throws. Two goals with such heads that differ (two locals, or projections at two
fields or of two locals, as `S.device a` and `O.before L a b` against `S.started X a`) are not
made one proposition by any assignment. -/
def jointRigidHead? (gen : Expr → Bool) (e : Expr) : MetaM (Option Expr) := do
  try
    let h := (← withTransparency .all (whnf (← instantiateMVars e))).getAppFn
    let mut r := h
    while r.isProj do r := r.projExpr!
    return if r.isFVar && !gen r && !h.hasMVar then some h else none
  catch _ => return none

/-- Whether the forall goal `g` of the shared check `jointGoalsIn`, **deferred** because its domain
was not shown to hold when it was read, and not shown to hold when it was read again under the final
assignment either, **passes** (rule R6): when its domain (read in `whnf` at
transparency `.all`, as `g` is, its metavariables kept) is shown empty under the final assignment,
at the witnesses' values (`jointAbstract`, the table `tbl`, each local that `gen` marks) or as it is
(`cannotBuild` at `16` levels is `proved`, or `provablyEmpty` at a proposition), since a function
out of an empty type exists; or when its verdict does not depend on the assignment: `tied` is
`false` (no goal after `g` when it was read, read or not, shared one of its metavariables), no
metavariable of `g` (`jointMVars`: as it is and instantiated) is assigned, none is one of a goal of
`os` (the other goals of `done`: those read and the other foralls deferred), so that no goal read
constrains it, and none is one of a goal of `us` (the goals of `done` passed without being read) unless the heads of that goal and of the domain cannot be made one by any assignment
(`jointRigidHead?`: two different locals, or projections at two fields or of two locals, none a
witness), and R6's walk (`aboutWitnessesIn`) reads a goal of the premise alone. Otherwise `false`:
its verdict depends on the assignment and is not decided (unknown, fail closed); `false` too when a
step throws. Until round 146 the goals not read were in no `os` nor `us`, so `∃ n, (Unit → P X n) ∧
¬ P X n`, `P` a local predicate, passed (`¬ P X ?n` was untied); now its domain is one of `us`
(`jointGiven`) and it is read through it, and `∃ n, (Unit → P X n) ∧ ¬ P X (0 + n)` fails here (the
heads are both `P`). Residuals: a relation between two different heads (a hypothesis about `P` and
`Q` that mentions no witness, or a proof field of the structure of two projections) is not read, so
`∃ n, P X n ∧ ¬ Q X n` passes whatever relates `P` and `Q`; and a goal of the premise is written
with the witness `X`, not its value's metavariables, so a forall about the witnesses alone whose
domain stays undecided and is no goal of `us` passes whatever other goal mentions `X` (`(_a : P X w)
(_b : ¬ P X (0 + w))`). Nothing it assigns survives (`withoutModifyingState`). -/
def jointLaterPasses (gen : Expr → Bool) (tbl : Array (Expr × Expr)) (g : Expr) (tied : Bool)
    (os us : Array Expr) : MetaM Bool := do
  try
    withoutModifyingState do
      let wr ← withTransparency .all (whnf g)
      let w ← if wr.isForall then pure wr else withTransparency .all (whnf (← instantiateMVars g))
      let .forallE _ d _ _ := w | return false
      -- each form an alternative: one whose test runs out of a budget leaves the routes after it
      -- (that error read as `false`, the answer the outer catch gives it)
      let empty (di : Expr) : MetaM Bool := do
        return (← cannotBuild 16 di) == Shown.proved || ((← isProposition di) && (← provablyEmpty di))
      for di in [← instantiateMVars (← jointAbstract gen tbl d).1, ← instantiateMVars d] do
        if ← (try empty di catch ex => if budgetThrow ex then pure false else throw ex) then
          return true
      if tied then return false
      let ms ← jointMVars g
      if ← ms.anyM fun m => m.isAssigned then return false
      for o in os do
        if (← jointMVars o).any ms.contains then return false
      -- audit 145 H5: a goal passed without being read that shares a metavariable of `g` ties it,
      -- unless no assignment makes its head the domain's
      let hd ← jointRigidHead? gen d
      for u in us do
        unless (← jointMVars u).any ms.contains do continue
        let hu ← jointRigidHead? gen u
        unless hu.isSome && hd.isSome && hu != hd do return false
      return true
  catch _ => return false

/-- The **distinct sides** of the conjunction `e` (rule R6), for the shared check's
reading of a conjunction goal that mentions no variable: `some (cs, ls)`, `cs` the distinct sides
that are conjunctions (in `whnf` at transparency `.all`: `P ∧ S`), `e` first, and `ls` the distinct
other sides, as they are written in their conjunction's `whnf`; both in the order met, depth first
and left side first; `none` when a side of `cs` is shown empty (`provablyEmptyS`: `P ∧ ¬ P` with `P`
decidable, `0 = 1 ∧ R`) or its search runs out (`provablyEmptyS` is `unknown`: `none` rejects the
goals, so it fails closed; until round 167 that side was read as not empty and split). Two sides are
one when they are structurally equal once instantiated (`Std.HashSet Expr`), so a side met again is
skipped. **What it costs**: one `whnf` per distinct side and one `provablyEmptyS` per distinct
conjunction side, with no fuel and no recursion (a list of sides to read): `both^k D` (`both P := P
∧ P` nested `k` times around `D`) has `k + 1` distinct sides, so `k` tests of `provablyEmptyS` and
`k + 1` calls of `whnf` (`[both^k D]` is built in under 10 ms at k = 4, 15, 16, 17 and 20:
scratch/s155/b/verify/m6/). **What each catch sees**: a `whnf` whose error its `catch` catches reads
its side as no conjunction, and `provablyEmptyS` answers `unknown` for the budget errors its routes
catch, so `none` here at a returned `unknown` fails closed; but both catches are `MetaM`'s
(`Core.tryCatch`, Lean v4.36 CoreM.lean:1013), which rethrow a raw runtime heartbeat or depth
exception, so such an exception, in `whnf` or in `provablyEmptyS`, escapes `jointSides` and fails
the lint command: this is no recovery from a global timeout. Assigns no metavariable (`whnf` and
`provablyEmptyS` assign none). -/
def jointSides (e : Expr) : MetaM (Option (Array Expr × Array Expr)) := do
  let mut seen : Std.HashSet Expr := {}
  let mut cs : Array Expr := #[]
  let mut ls : Array Expr := #[]
  let mut todo : List Expr := [e]
  repeat
    match todo with
    | [] => break
    | s :: rest =>
      todo := rest
      let s ← instantiateMVars s
      if seen.contains s then continue
      seen := seen.insert s
      let w ← try withTransparency .all (whnf s) catch _ => pure s
      unless w.isAppOfArity ``And 2 do
        ls := ls.push s
        continue
      if (← provablyEmptyS s) != .unproved then return none
      cs := cs.push s
      todo := w.appFn!.appArg! :: w.appArg! :: todo
  return some (cs, ls)

/-- Whether **one assignment** of the metavariables of the current context builds each of the goals
`gs`, propositions or types read in order (rule R6), with `fuel` steps, `tbl` the witnesses already generalized
(each local that `gen` marks with its value, shared by all the goals: `jointAbstract`) and `done`
the goals already read (an indexed family or a choice built), the forall goals deferred (marked),
the goals passed without being read (marked; audit 145 H5: until round 146 excluded) and the goals
replaced by their fields or passed for mentioning no variable (marked; audit 146 H1: until shift
147 excluded). A goal that mentions no variable (no metavariable, as it is or instantiated, and
nothing that `gen` marks) constrains none, but it is still a goal of its branch:
when it is shown to have no value, or the search is `unknown` (`fieldsCannotBuild`, the reading of a
constructor's fields elsewhere: `cannotBuild` at `16` levels, and `provablyEmpty` at a proposition;
`False`, `Empty`, a constructorless type, `0 = 1`), the goals fail (fail closed at `unknown`);
otherwise it is passed and not read further here (R6's walk, `aboutWitnessesIn`, reads it alone: a
conjunct, a side of a disjunction and a field of a constructor of a choice are walked), and it costs
no step; it stays in `done`, marked, among the goals built (`jointFacts`), and when
it is a function type whose codomain does not depend on its domain and that is not read through
(below), it is deferred, as a forall goal is, and read again when the goals are done. When it is a
function type whose codomain depends on a proof of its domain, a proposition, that is not yet shown
to hold or given (below), it is **pending**: it stays among the goals built, a fact
for every later goal as until round 152, marked `lintJointPending`, and when the goals are done it
is read again through its domain (one step) when a later goal gives that, and passes, as a goal
built does, when none does. Until round 152 it was kept among the goals built and never read again,
so the verdict depended on the order of the goals: with `D R : Prop`, `Tail D R h := R` reducible
and no witness, the goals `[(h : D) → Tail D R h, D, ¬ R]` (false: `n (f d)`) were built (the first
kept before `D` came, and `¬ R` matched against no `R`), while `[D, (h : D) → Tail D R h, ¬ R]` were
not; now both, and each of the six orders, with a semireducible `Tail`, and with `D` derived after
the first goal (`C`, `C → D`), are not built (GPUCoreTest/LintJoint3.lean, at `jointGoals`). A
goal pending whose domain nothing gives passes: no assignment of the witnesses enters it (it
mentions none), and it holds at every assignment that makes its domain false, so R6's walk, which
reads it alone, decides it. A conjunction that mentions no variable (in `whnf` at transparency
`.all`) is read through its distinct sides (`jointSides`), at no step: it fails when
a conjunction among them is shown empty (`provablyEmpty`), and otherwise it and each conjunction
among them are kept among the goals built and each other distinct side is a goal, in their place,
depth first and left side first. So its cost is bounded by its number of distinct sides, with no
fuel: measured through this check itself (`jointGoals`, at k = 17 and 20), `[both^k D]`, `[D, both^k
D]` and `[D, D → both^k R]` are built and `[both^k D, ¬ D]` and `[D, D → both^k R, ¬ R]` are not
(`both P := P ∧ P`; GPUCoreTest/LintJoint5.lean, audit 154 M6's guard). These verdicts are
`jointGoals`'s, not the outer lint's: `#lint_strata` on a fixture with a premise `both^20 (D X)`
exceeds the heartbeat limit (`maxHeartbeats` `200000`, outside this check; the runs of
campaign/attic/s155-lane-b-m6-outer/, outside the repository), so no committed module has such a
fixture (B249: until round 156 this text named `[D, D → both^20 D]` and fixtures
`m6_`, which no committed module has). Until round 155 the conjunction was first tested whole by
`fieldsCannotBuild` at `16` levels, which is `unknown` past `16` nested conjunctions (so `[both^17
D]` failed, closed) and decides each occurrence of a side again (`2 ^ 16` reads for `both^20 D`:
about 21 s; scratch/s155/b/verify/m6/), and then split into its two sides, each a goal read the same
way; since round 152 it was split: until then it was kept whole, so with `(h : D) →
R ∧ h = h` for the first goal the conjunction `R ∧ h = h`, read through `D`, was built and `¬ R` was
matched against no `R`, in every order. A conjunction that mentions a variable is still a structure
goal (below), one step per definition unfolded, with no memo (audit 154 M6's residual). Any other
goal is read in `whnf` at transparency `.all`, as `mayBuild` (the check of a bare indexed premise
until round 142) read it, so an irreducible definition is unfolded too (until round 142 at the
default transparency); a definition unfolded is one step:

* an implication, a universal or a negation (`¬ P` unfolds to `P → False`, `a ≠ b` to `a = b →
  False`) is read in `whnf` as it is, its metavariables kept: when its domain, at
  the witnesses' values (`jointAbstract`) and under the assignment, is shown to hold (`heldDomain`:
  `Unit`, `True`, `0 = 0`, `X.write = 1` once `?w := 1`) and its codomain does not depend on the
  domain's value, the codomain is the goal in its place (one step), whatever other goal shares its
  metavariables (until round 145 one whose metavariable (`jointMVars`) was another
  goal's, read or not, ended the check with `false`, so `∃ n, (Unit → TwoJ n 1 X) ∧ TwoJ n 1 X`,
  true at `n := 0`, was not built); a codomain that depends on the domain's value is read at a new
  local `x` of the domain (one step) when the goal is an obligation (below) or, audit 150 H5, when
  the domain is a proposition (`isProposition`, in `whnf` at `.all`), whatever the goal (one that
  mentions no variable too). That reading of a proof is exact: Lean 4's kernel and `isDefEq` apply
  proof irrelevance definitionally (any two proofs `h₁ h₂ : d` of a proposition `d` are
  definitionally equal, so `proof_irrel h₁ h₂ : h₁ = h₂` is `rfl`), so the codomain at `x` is
  definitionally the codomain at the proof that the premise or fact supplying the domain gives, and
  so is each goal read from it. A domain of data (`ℕ`, `Unit`) is not read so: its values differ,
  its codomain at a new local is the universal statement, not its value at one element, and that
  goal stays deferred (when it mentions a variable) or is kept among the goals built (when it
  mentions none), as until round 151. Until round 151 every codomain that depends on a proof was
  declined before its domain was looked up, so with `a : A X`, `b : (h : A X) → (B X → Q X) ∧ (h =
  h)`, `k : (B X → Q X) → R X` and `n : ¬ R X` (false: `n (k (b a).1)`) `b` was not read and `k` and
  `n` were deferred, all passing; now `b` is read through `A X` (given by `a`) to its fields, `k`
  through the derived field `B X → Q X` to `R X` and `n` through that to `False`, in either order,
  with the proof in either field or under a local predicate of it, with `k` depending on a proof too
  (two new locals, one goal by proof irrelevance), and with `A X` derived from a premise
  (GPUCoreTest/LintJoint2.lean, `p12_`). A dependent domain that nothing supplies yet is deferred,
  as a domain that the codomain does not depend on is, and read again when the goals are done (a
  goal that mentions no variable is pending, above: audit 151 H5, until round 152 it was kept among
  the goals built and never read again). An implication read so joins `done`, marked
  (`lintJointBuilt`), among the goals built, and so does its codomain when that is read through or
  kept in turn (until round 148 the implication was dropped, so `a : P X`, `b : P X →
  (True → Q X)`, `c : P X → ¬ (True → Q X)` reached `Q X` through `b` and kept neither `b` nor `True
  → Q X`, and `c`'s `¬ (True → Q X)` was deferred and passed; now it is read through `True → Q X` to
  `False`, in either order, under an existential, with `B X → Q X` for a hypothesis `B X`, and
  through a chain `P X → S₁`, `S₁ → S`). The codomain read through is marked derived
  (`lintJointDerived`), and when it is deferred in turn it stays a fact for every
  later forall (`jointFacts`); every forall deferred, derived or a hypothesis, is a fact for a later
  negation (`jointFactsFor`). Until round 149 a forall deferred was none, so with `a : P X`, `b : P
  X → B X → Q X` and `c : P X → ¬ (B X → Q X)` (false: `c a (b a)`), `B X` held by nothing, `b`'s
  codomain `B X → Q X`, deferred, was no domain `c`'s `¬ (B X → Q X)` was read through, and both
  passed; now `¬ (B X → Q X)` is read through it to `False`, in either order, under an existential,
  with the codomain deferred twice, through a chain, and with `b : B X → Q X` a hypothesis.
  Audit 149 H4: every part the search makes of a goal (the fields of a structure, of an indexed
  family's constructor and of each constructor of a choice, below) carries every mark of the goal
  (`jointMark`: derived, obligation), so a field of a derived goal is derived, and a fact when it is
  deferred. Until round 150 a split kept only the obligation mark, so with `a : A X`, `b : A X → ((B
  X → Q X) ∧ True)`, `k : (B X → Q X) → R X` and `n : ¬ R X` (false: `n (k (b a).1)`) the field `B X
  → Q X` was deferred and no fact, `k` was deferred (its domain not shown to hold, and `R X` no
  `False`, so the foralls deferred that are not derived were not offered), and so was `n`, all
  passing; now `k` is read through `B X → Q X` to `R X` and `n` through that to `False`, in either
  order, under an existential, with a structure (`PairJ`), an `Exists`, an `Or` (each constructor),
  an indexed family or a nested conjunction (the field at depth one or two) for `∧`, and through a
  chain of two implications (GPUCoreTest/LintJoint2.lean). Anything else is **deferred**
 : it joins `done`, marked, and when the goals are done it is read again under the
  final assignment, through its domain (as above, one step) when that is now shown to hold (or is a
  goal not read, below); when none is, each passes when its domain is shown empty (`cannotBuild` is
  `proved`, or `provablyEmpty` at a proposition: a function out of it exists) or when its verdict
  does not depend on the assignment (`jointLaterPasses`: no goal after it when it was read, read or
  not, no other goal of `done` shares one of its metavariables, a goal not read only at another
  head, and none is assigned, so R6's walk, `aboutWitnessesIn`, which reads a goal of the premise
  alone, decides it), and otherwise ends the check with `false` (unknown, fail closed). Until shift
  145 such a goal was passed when it was read, unless a goal of `done` or one after it shared one of
  its metavariables as written (then `false` at once; now such a goal is first read again under the
  final assignment); a goal of the premise is written with the witness `X`, not its value's
  metavariables, so `(_a : w = 0 → w = 1) (_b : w = 0)`, `w := ToyExec.write X`, was built (`_a`
  passed at the undecided `?w = 0`, then `_b` set `?w := 0`), while in the other order `_a` was read
  through `0 = 0` to `0 = 1` and not built; now both orders are read as the second;
* an inductive family with indices is built by one of its constructors read at it (`atCtorHere`:
  not apart, and `isDefEq`, whose assignments the later goals see), each witness it mentions (a
  local that `gen` marks) replaced by its value of `tbl` (`jointAbstract`: one per witness, made at
  its first use; audit 141 H3: until round 142 each distinct argument that mentions a witness was
  one metavariable of its own, so the indices `ToyExec.write X` and `Nat.succ (ToyExec.write X)`
  were two unrelated variables, both set to `1`; now they are `?w` and `Nat.succ ?w`, which are
  not both `1`), and the types of the constructor's remaining fields join the goals, read before
  the later ones under the same assignments (until round 141 each field was read
  alone by `mayBuildIn`, which accepts a field with no index, as `TwoP n 1 X ∨ TwoP n 1 X`, at
  once, so the field and the later goals could fix one variable at two values); a constructor with
  a field of the goal's own type gives no first value, and is not tried; each constructor is tried
  in a state of its own (`withoutModifyingState`, so a choice that fails later is undone and the
  next is tried); one step;
* an inductive type with one constructor, no index and no recursion (`And`, `Exists`, `Iff`,
  `PProd`, `Subtype`, `PSigma`, a structure) gives its fields' types as goals, read before the
  later ones, each field a fresh metavariable (`forallMetaTelescopeReducing`), so an existential's
  variable is one metavariable at all its uses; a field that is no proof (an existential's
  variable) is one step, a proof none, so a conjunction costs nothing (`Iff` gives two
  implications); the goal itself joins `done`, marked, among the goals built
  that a later forall's domain may be, though not among the goals whose metavariables tie a
  deferred forall (its fields, which are goals, carry them);
* an inductive type with no index and several constructors, or recursive (`Or`, `Sum`, `PSum`, an
  inductive of the user's), is a choice: one of its constructors, each tried in a state of its own,
  gives its fields' types as goals, read before the later ones (a constructor with a field of the
  goal's own type gives no first value, and is not tried); one step, the same decremented fuel
  given to every constructor tried;
* anything else (a local, a projection, a constant that does not unfold, a sort) is not read and is
  passed, and it joins `done`, marked: a forall whose domain is such a goal up to
  definitional equality, no metavariable assigned (`jointGiven`, as it is or at the witnesses'
  values), has that domain shown to hold, when it is read and when it is read again (every
  assignment that builds the goals builds it), and a forall deferred whose metavariable such a goal
  shares is unknown (`jointLaterPasses`) unless no assignment makes their heads one
  (`jointRigidHead?`). So `∃ n, (Unit → P X n) ∧ ¬ P X n`, `P` a local predicate, is not built (the
  first conjunct is read through `Unit` to `P X ?n`, not read, and the second, `P X ?n → False`, is
  read through it to `False`), in either order and as two hypotheses; until round 146 the goal not
  read was dropped, and the first form and the hypotheses were built. While
  `launchOrder_countermodel`'s `∃ a, LaunchOrderGuaranteed .. a ∧ ¬ S.started X a`, whose
  implication is deferred and shares `?a` with the goals `S.device ?a` and `O.before L ?a ?b`, not
  read, of other heads, is built, as until round 146. Audit 146 H1: every goal built
  (`jointFacts`: a goal not read, a goal replaced by its fields, an indexed family or a choice
  built at a constructor, a goal that mentions no variable) gives a forall's domain so, not only a
  goal not read. So `∃ n, P X n ∧ (P X n → Q X ∧ R X) ∧ (P X n → ¬ (Q X ∧ R X))`, false by
  `k h (f h)`, is not built: the second conjunct is read through `P X ?n` to `Q X ∧ R X`, which is
  replaced by its fields and kept, and the third through `P X ?n` to `¬ (Q X ∧ R X)` and through
  that to `False`; nor in any order, as three hypotheses, with an `Iff`, a three-field structure, an
  `Or` or an indexed family for `Q X ∧ R X`, nor `(Q X ∧ R X) ∧ ¬ (Q X ∧ R X)`. Until round 147 the
  structure was dropped once replaced by its fields, so `¬ (Q X ∧ R X)`, which mentions no
  metavariable, was deferred and passed (`jointLaterPasses`), and each of these was built.

A witness keeps its invariant: when the goals are done, the metavariables of the
values made for the witnesses since the first `chk` entries of `tbl` (`jointValue`'s: a proof field,
a dependent data field, a part at depth `0`, and each data field, whose type is usually a goal that
mentions no variable, as `ℕ`) are obligations: their types (instantiated) are the next goals, read
under the same assignment and fuel, and the search succeeds only when they are built too, the values
made meanwhile checked the same way. So with a witness `X : {n : ℕ // n = 0}` (its value `⟨?n,
?h⟩`), `X.val = 1` sets `?n := 1` and then fails at `?h : 1 = 0` (shown empty); until round 143 `?h`
was never read and the premise was built. Audit 143 H2: an obligation is marked (an annotation, as
are the goals it gives), and one that mentions a metavariable the search assigned is read or
unknown: it is read in `whnf` at `.all` as it is (its metavariables kept, so it is not a goal that
mentions no variable even when its instantiation is closed), through a hypothesis shown to hold
(above), and where it is not read (a function type that is not read through when it is read again
under the final assignment and whose domain is not shown empty, a head that is no inductive type, an
inductive type at other arguments) it ends the check with `false`. So with `X : PUJ`
(GPUCoreTest/LintJoint.lean, the field `h : Unit → n = 0`), `X.n = 1` fails at `?h : Unit → ?n =
0`, read as `?n = 0` at `?n := 1`, and so with `True →`, `(0 = 0) →` and an abbreviation of `Unit →
n = 0`; until round 144 the function type was passed, for its domain was not read and its
metavariable `?n` was no other goal's (the premise `X.n = 1` is stored as it is, with `X`). The same
reading through a domain shown to hold applies to a goal of the premise: a structure `FUJ X` with
the fields `X.write = 1` and `Unit → X.write = 0` is not built; until round 144 its second field was
passed. A goal that mentions no variable is read through such a domain too, after
`fieldsCannotBuild`. `false` when a step is due and `fuel` is `0`. What the fuel bounds: the steps charged along one branch of the search, its depth, not the total work.
Every constructor tried at a choice or at an indexed family gets the same decremented fuel, so with
at most `c` constructors tried at each step the search, counted at its steps, is a tree of depth at
most `fuel` with at most `c` children at a node: at most `c ^ fuel` leaves and at most `1 + c + ⋯ +
c ^ fuel` states (the points at which a step is due, the `c ^ fuel` deepest with no fuel left, where
the branch fails), of which at most `1 + c + ⋯ + c ^ (fuel - 1)` take a step (`4`, `7` and `3` for
`c = 2` at `fuel = 2`). Between two steps comes work that costs none (a proof field; a goal that
mentions no variable, whose own search is bounded by its `16` levels; a witness's value,
`jointAbstract`), so the total is not bounded by `fuel` alone. Audit 141 H2 and H3 change no count:
a witness's value takes no step, and the bare indexed premise, read with `mayBuild`'s `16` levels
until round 142, takes `jointMayBuild`'s `16` steps, as a conjunction does. Audit 144 H5: a
deferred forall read again takes a step only when it is read through, so the rereads are bounded by
the fuel too (each read through is a step of its branch, and the others are decided with none);
audit 145 H5: so is one read through a goal not read (`jointGiven`, which takes no step). Until
round 141 this docstring said one step per constructor tried, and until round 142 it gave `c ^ fuel`
as the bound on states. Audit 139 H1: until round 140 the leaves were collected first
(`jointLeaves`) and anything but a conjunction, an existential or a one-constructor type was
skipped, so `∃ n : ℕ, (TwoP n 1 X ∨ TwoP n 1 X) ∧ TwoP 0 n X` (each disjunct needs `n = 0`, the
right conjunct `n = 1`) was built through its right conjunct alone. Audit 139 M6: until round 140
each connective was one of the `16` levels, so a conjunction of `17` `True`s and `X = X` was
rejected. Audit 152 M1: a conjunction that mentions no variable is split into its sides at no cost
(round 152 split it at one step, so `17` conjuncts `True ∧ True` and `X = X`, which hold, ran out of
the outer lint's `16`; GPUCoreTest/LintJoint4.lean pins them accepted, and `17` conjuncts `(True ∧
True) ∧ X = X`, one step past the bound, rejected). -/
partial def jointGoalsIn (gen : Expr → Bool) (fuel : Nat) (tbl : Array (Expr × Expr))
    (chk : Nat) (done : Array Expr) : List Expr → MetaM Bool := fun gs => do
  -- audit 143 H2, audit 144 M1: the forall goal `g` read through its domain when that is shown
  -- to hold at the witnesses' values (`jointAbstract`) under the assignment (`heldDomain`),
  -- whatever other goal shares its metavariables (one step; a codomain that depends on the
  -- domain's value, at a new local, for an obligation and, audit 150 H5, at a domain that is a
  -- proposition, `isProposition`): `some` the verdict, `none` when it is not read through
  let through (g : Expr) (f : Nat) (rest : List Expr) (done : Array Expr) :
      MetaM (Option Bool) := do
    let ob := (annotation? `lintJointObligation g).isSome
    -- audit 148 H5, audit 149 H4: the codomain marked derived, and an obligation when `g` is
    let mark (e : Expr) : Expr := jointMark ob true e
    let wr ← withTransparency .all (whnf g)
    let w ← if wr.isForall then pure wr else withTransparency .all (whnf (← instantiateMVars g))
    let .forallE n d b bi := w | return none
    -- audit 150 H5: until round 151 every codomain that depends on a proof of its domain was
    -- declined here, before the domain was looked up
    if b.hasLooseBVars && !ob && !(← isProposition d) then return none
    let hs ← withoutModifyingState do
      heldDomainS (← instantiateMVars (← jointAbstract gen tbl d).1)
    -- audit 145 H5, audit 146 H1: or a goal built (`jointFacts`: one passed without being read,
    -- one replaced by its fields, an indexed family or a choice built, a codomain derived and
    -- deferred; audit 148 H5: for a negation, any forall deferred) gives the domain
    -- audit 152 H4: a written implication's domain matched against the foralls deferred too
    -- audit 153 H4: each side of a conjunctive domain matched against its own position's facts
    let held ← if hs == .proved then pure true else jointGivenBy gen tbl (jointFactsOf done g b) d
    -- audit 162 H1 (B4): a domain whose test ran out of a budget and that no goal
    -- gives is not built (fail closed); until round 170 the goal was declined, then passed
    if !held && hs == .unknown then return some false
    unless held do return none
    if f == 0 then return some false
    -- audit 147 H1: the implication read through stays a fact (`jointFacts`), as its codomain
    -- does when it is read through or kept in turn, so a later `¬ S` is read through `S`
    let done := done.push (mkAnnotation `lintJointBuilt g)
    -- audit 148 H5: the codomain marked derived, a fact for later goals even when it is deferred
    unless b.hasLooseBVars do
      return some (← jointGoalsIn gen (f - 1) tbl chk done (mark b :: rest))
    some <$> withLocalDecl n bi d fun x =>
      jointGoalsIn gen (f - 1) tbl chk done (mark (b.instantiate1 x) :: rest)
  match gs with
  | [] =>
    -- audit 142 H2: the witnesses' values keep their invariants, their metavariables' types
    -- the next goals
    if chk < tbl.size then
      let mut ms : Array MVarId := #[]
      for (_, v) in tbl.extract chk tbl.size do
        for m in (v.collectMVars {}).result do
          unless ms.contains m do ms := ms.push m
      -- audit 143 H2: each obligation marked, so that one tied to the assignment is read or
      -- unknown
      return ← jointGoalsIn gen fuel tbl tbl.size done (← ms.toList.mapM fun m => do
        return mkAnnotation `lintJointObligation (← m.getType))
    -- audit 144 H5: the foralls deferred (marked in `done`) read again under the final
    -- assignment: the first whose domain is now shown to hold is read through (one step), the
    -- others staying deferred; audit 151 H5: so are the goals pending (`lintJointPending`)
    let later (e : Expr) : Option (Expr × Bool) :=
      match annotation? `lintJointLater e with
      | some g => some (g, false)
      | none => (annotation? `lintJointLaterTied e).map fun g => (g, true)
    for i in [0:done.size] do
      let some g := ((later done[i]!).map (·.1)).orElse fun _ =>
          annotation? `lintJointPending done[i]! | continue
      if let some r ← through g fuel [] (done.extract 0 i ++ done.extract (i + 1) done.size) then
        return r
    -- when none is, each passes at a domain shown empty or when its verdict does not depend on the
    -- assignment (`jointLaterPasses`), and is otherwise unknown (fail closed); audit 145 H5: the
    -- goals passed without being read (`us`) apart from the others; audit 151 H5: a goal pending
    -- passes, as a goal built does
    let us := done.filterMap (annotation? `lintJointUnread ·)
    let gs := done.map fun e => ((later e).map (·.1)).getD e
    for i in [0:done.size] do
      let some (g, t) := later done[i]! | continue
      let os := (gs.extract 0 i ++ gs.extract (i + 1) gs.size).filter fun e =>
        (annotation? `lintJointUnread e).isNone && (annotation? `lintJointBuilt e).isNone &&
          (annotation? `lintJointPending e).isNone
      unless ← jointLaterPasses gen tbl g t os us do
        return false
    return true
  | g :: rest =>
    -- audit 148 H5: read without its mark `lintJointDerived` (kept on `g`, for `done`)
    let gi := jointUnderived (← instantiateMVars g)
    -- audit 143 H2: an obligation (a goal of the values' invariants) is marked
    let ob := (annotation? `lintJointObligation g).isSome
    -- audit 149 H4: each part made of `g` (a field of a split) carries every mark of `g`
    let mark (e : Expr) : Expr := jointMark ob (jointDerived g) e
    unless g.hasExprMVar || gi.hasExprMVar || gen gi do
      -- audit 151 H5: a conjunction is split, as a goal that mentions a variable is,
      -- so that a later negation of a side is read through it (until round 152 it was kept whole,
      -- and `¬ R` was deferred past `R ∧ h = h`); audit 152 M1: at no cost; audit 154 M6: through
      -- its distinct sides (`jointSides`), each read once, with no fuel and before any search of
      -- its fields (until round 155 `fieldsCannotBuild` at `16` levels, `unknown` past `16` nested
      -- conjunctions, so `[both^17 D]` failed)
      let wa ← try withTransparency .all (whnf gi) catch _ => pure gi
      if wa.isAppOfArity ``And 2 then
        let some (cs, ls) ← jointSides gi | return false
        let done := (cs.extract 1 cs.size).foldl
          (init := done.push (mkAnnotation `lintJointBuilt g))
          fun dn c => dn.push (mkAnnotation `lintJointBuilt (mark c))
        return ← jointGoalsIn gen fuel tbl chk done (ls.toList.map mark ++ rest)
      -- audit 140 H2: a goal that mentions no variable is still a goal of its branch
      if (← fieldsCannotBuild #[] 16 #[gi]) != Shown.unproved then return false
      -- audit 143 H2: through a hypothesis shown to hold that the codomain does not depend on;
      -- audit 146 H1: or that a goal built gives (`jointFacts`), and otherwise deferred, read again
      -- when the goals are done
      let wv ← withTransparency .all (whnf gi)
      if let .forallE _ d b _ := wv then
        if !b.hasLooseBVars then
          let hs ← heldDomainS d
          if hs == .proved || (← jointGivenBy gen tbl (jointFactsOf done gi b) d) then
            if fuel == 0 then return false
            -- audit 147 H1: the implication read through stays a fact; audit 148 H5: its
            -- codomain marked derived
            return ← jointGoalsIn gen (fuel - 1) tbl chk
              (done.push (mkAnnotation `lintJointBuilt g)) (jointMark ob true b :: rest)
          -- audit 162 H1 (B4): not deferred when the test ran out of a budget
          if hs == .unknown then return false
          return ← jointGoalsIn gen fuel tbl chk (done.push (mkAnnotation `lintJointLater g)) rest
        -- audit 150 H5: a codomain that depends on a proof of a domain shown to hold or given is
        -- read at a new local of the domain (`through`); audit 151 H5: otherwise pending, kept
        -- among the goals built (`jointFacts`) as until round 152 and read again when the goals
        -- are done, once a later goal may give the domain
        if ← isProposition d then
          if let some r ← through g fuel rest done then return r
          return ← jointGoalsIn gen fuel tbl chk (done.push (mkAnnotation `lintJointPending g)) rest
      -- audit 146 H1: kept among the goals built
      return ← jointGoalsIn gen fuel tbl chk (done.push (mkAnnotation `lintJointBuilt g)) rest
    let w ← withTransparency .all (whnf gi)
    let mut fuel := fuel
    if gi.consumeMData.headBeta.getAppFn != w.getAppFn then
      if fuel == 0 then return false
      fuel := fuel - 1
    -- audit 143 H2: an obligation that mentions a metavariable the search assigned, and that is
    -- not read, is unknown (fail closed); any other goal not read is passed, and
    -- kept in `done`, marked, for the foralls deferred
    let tied : MetaM Bool := do return ob && (← (← jointMVars g).anyM fun m => m.isAssigned)
    let unread (f : Nat) : MetaM Bool := do
      if ← tied then return false
      jointGoalsIn gen f tbl chk (done.push (mkAnnotation `lintJointUnread g)) rest
    if w.isForall then
      -- audit 143 H2: read in `whnf` as it is (its metavariables kept, so that a part of it is
      -- read as tied to the assignment), through a domain shown to hold; audit 144 M1: whatever
      -- other goal shares its metavariables
      if let some r ← through g fuel rest done then return r
      -- audit 144 H5: any other forall is deferred, read again under the final assignment, and
      -- marked tied when a goal after it (read or not) shares one of its metavariables (until
      -- round 145 that ended the check with `false` here)
      let ms ← jointMVars g
      let tiedAfter ← rest.anyM fun o => return (← jointMVars o).any ms.contains
      let k := if tiedAfter then `lintJointLaterTied else `lintJointLater
      return ← jointGoalsIn gen fuel tbl chk (done.push (mkAnnotation k g)) rest
    let .const k ls := w.getAppFn | return ← unread fuel
    let some (.inductInfo v) := (← getEnv).find? k | return ← unread fuel
    let args := w.getAppArgs
    if v.numIndices > 0 then
      unless args.size == v.numParams + v.numIndices do return false
      if fuel == 0 then return false
      -- audit 141 H3: each witness generalized once, its value at every index that mentions it
      let (t, tb') ← jointAbstract gen tbl (← instantiateMVars w)
      let as := t.getAppArgs
      unless as.size == args.size do return false
      let f := fuel - 1
      -- each constructor an alternative (`anyBudgetM`)
      return ← anyBudgetM v.ctors fun c => withoutModifyingState <|
        atCtorHere v ls as t c false false false fun fts => do
          -- audit 140 H3: the fields join the goals, under the same assignment
          let ti ← instantiateMVars t
          for ft in fts do
            if (← instantiateMVars ft) == ti then return false
          jointGoalsIn gen f tb' chk (done.push g) (fts.toList.map mark ++ rest)
    unless args.size == v.numParams do return ← unread fuel
    -- the types of the fields of the constructor `c` at the parameters `args`, each field a fresh
    -- metavariable
    let fields (c : Name) : MetaM (Option (Array Expr)) := do
      let some (.ctorInfo cv) := (← getEnv).find? c | return none
      let ty ← instantiateForall (cv.type.instantiateLevelParams cv.levelParams ls) args
      let (ms, _, _) ← forallMetaTelescopeReducing ty
      return some (← ms.mapM inferType)
    if v.ctors.length == 1 && !v.isRec then
      let some fts ← fields v.ctors.head! | return false
      for ft in fts do
        unless ← isProp ft do
          if fuel == 0 then return false
          fuel := fuel - 1
      -- audit 146 H1: the goal stays among the goals built (`jointFacts`), so that a later forall
      -- whose domain it is (`¬ S`) is read through it
      return ← jointGoalsIn gen fuel tbl chk (done.push (mkAnnotation `lintJointBuilt g))
        (fts.toList.map mark ++ rest)
    if fuel == 0 then return false
    let f := fuel - 1
    anyBudgetM v.ctors fun c => withoutModifyingState do
      let some fts ← fields c | return false
      for ft in fts do
        if (← whnfD (← instantiateMVars ft)) == w then return false
      jointGoalsIn gen f tbl chk (done.push g) (fts.toList.map mark ++ rest)

/-- `jointGoalsIn gen fuel tbl 0 done gs`: the shared check, the obligations of every value of `tbl`
read when the goals are done, those already in `tbl` included (rule R6). Its type is
the one round 140 gave it; its verdicts change as `jointGoalsIn` says (a witness keeps its
invariant). -/
def jointGoals (gen : Expr → Bool) (fuel : Nat) (tbl : Array (Expr × Expr)) (done : Array Expr)
    (gs : List Expr) : MetaM Bool :=
  jointGoalsIn gen fuel tbl 0 done gs

/-- Whether **one choice** of the witnesses may build the proposition or type `p` (rule R6): in a new metavariable depth (inside `withoutModifyingState`,
so nothing it assigns survives), one assignment builds `p` as the one goal of `jointGoals`, with
`fuel` steps along each branch (one per existential's variable, indexed family built, choice of a
constructor and definition unfolded; a connective that mentions no variable costs nothing, and a
goal that mentions none is checked by `fieldsCannotBuild`), each witness (a local that `gen` marks)
that an indexed family mentions replaced by one value shared by all the goals (`jointAbstract`). So
`∃ n : ℕ, TwoP n 1 X ∧ TwoP 0 n X` (GPUCoreTest/LintIndex.lean's `TwoP`, one constructor at `0 1`)
is not built: `n` is read as one metavariable `?n`, which the first conjunct sets to `0`, and `TwoP
0 0 X` is then apart from the constructor; nor are its forms with nested existentials, `PProd`,
`Subtype`, `PSigma` or a two-field structure, the conjuncts swapped, and `∃ n : ℕ, n = 0 ∧ n = 1`;
nor `∃ n : ℕ, ∃ _ : TwoP n (2 * n) X, X = X`, whose second index is not `1` at `n := 0` (`isDefEq`);
nor `∃ n : ℕ, (TwoP n 1 X ∨ TwoP n 1 X) ∧ TwoP 0 n X`, whose disjuncts are each read
with the right conjunct, the same with `Eith` (two constructors) or `PSum` for `Or`, the disjunction
on the right or inside an existential, or `TwoP n 1 X ↔ True` for it (its implication `True → TwoP n
1 X` is read through to `TwoP ?n 1 X`, which sets `?n := 0`; until round 145 both implications,
which mention `?n`, were unknown); nor `∃ n : ℕ, n ≠ 0 ∧ ∃ _ : TwoP n 1 X, X = X` (`n ≠ 0` is
deferred and read again at `?n := 0`, through `0 = 0` to `False`; until round 145 it was unknown,
for `TwoP ?n 1 X` mentions `?n`). While `∃ n : ℕ, TwoP n 1 X ∧ TwoP 0 1 X`, `∃ n m : ℕ, TwoP n 1 X ∧
TwoP 0 m X` (at `n := 0`, `m := 1`), `∃ n : ℕ, (TwoP n 1 X ∨ TwoP 0 n X) ∧ TwoP 0 n X` (its right
disjunct, at `n := 1`) and `∃ n : ℕ, ¬ TwoP n 1 X` (its one goal an implication, deferred and then
passed: no other goal mentions `?n`) are built, and so is a conjunction of `17` `True`s and `X = X`
(each `True` mentions no variable). Unification that does not decide an index (a
function of an existential's variable that it does not invert, as `n - 1` against `0`) does not
build it (fail closed). The bound: an existential's variable, an indexed family built, a choice and
an unfolded definition each take one of the `fuel` steps, so at `fuel` `16` the conjunction of `16`
conjuncts `X = X` is built and that of `17` is not. Residual: a proposition `whnf` does not unfold
(a hidden constant) is not read. Until round 145 an implication that mentioned no metavariable but a
local that `gen` marks (the witness `X`) was not read again when the other goals had fixed the
witness; since then it is deferred and read again at the witnesses' final values,
through a domain that is then shown to hold and passed at one shown empty; since round 146 also through a domain that a goal not read gives (`jointGiven`), so `(_a : ¬ P X)
(_b : P X)`, `P` a local predicate, is not built, in either order. When its domain stays undecided
and is no such goal it is passed, for a premise's goal is written with the witness `X`, not its
value's metavariables, so no other goal shares one of its metavariables (`jointLaterPasses`: `(_a :
P X w) (_b : ¬ P X (0 + w))`, a residual). Audit 140 H2: nor `∃ n : ℕ, Eith False (TwoJ n 1 X) ∧
TwoJ 0 n X` (GPUCoreTest/LintJoint.lean), whose left constructor's `False` field, which mentions
no variable, was dropped until round 141, nor its forms with `0 = 1`, an `Empty` field, a
constructorless proposition or three constructors; audit 140 H3: nor `∃ n : ℕ, Wrap X n ∧ TwoJ 0 n
X`, `Wrap`'s one constructor at index `n` with the field `TwoJ n 1 X ∨ TwoJ n 1 X`, which
`mayBuildIn` accepted alone until round 141. Audit 141 H3: nor, with `w := ToyExec.write X`, `TwoJ
0 w X ∧ TwoJ 0 (Nat.succ w) X` (the witness `X` is one value `⟨?w, ?a, ?t, ?r⟩` of `ToyExec`'s four
fields, so the indices are `?w` and `Nat.succ ?w`), its forms with `w + 1` for `Nat.succ w`, with
`TwoJ (dblJ w) 1 X ∧ TwoJ 0 (halfJ w) X` (`dblJ` and `halfJ` definitions that unification does not
invert: fail closed) and as the fields of one constructor (`SuccJ X true`), while `TwoJ 0 (w + 1) X
∧ TwoJ w 1 X` is built (at `?w := 0`). When `p` mentions no variable, `true` unless it is shown to
have no value or its search is `unknown` (`fieldsCannotBuild` is not `unproved`; B226: until shift
142 this docstring did not say `unknown`, at which the answer has been `false` since round 141);
`false` when the steps run out and when a step throws (fail closed). Breaking change:
`jointLeaves` and `jointBuildIn` (whose one caller was this definition) are replaced by
`jointGoals`; the type of `jointMayBuild` is unchanged, and its verdicts change as above. Since
round 142 it is the one check that an indexed family may be built (R6's bare indexed premise
included), and `mayBuild` and `mayBuildIn` are deleted. Audit 142 H2: since shift
143 each witness's value keeps its invariant (`jointGoalsIn`), so `X.val = 1` with a witness `X : {n
: ℕ // n = 0}` is not built. -/
def jointMayBuild (gen : Expr → Bool) (fuel : Nat) (p : Expr) : MetaM Bool := do
  try
    withoutModifyingState <| withNewMCtxDepth <| jointGoals gen fuel #[] #[] [p]
  catch _ => return false

/-- Whether **one assignment** builds every field of the constructor `c` together (rule R6): at the universe levels `ls` and the parameters `args` of its type, each field a new
metavariable (`forallMetaTelescopeReducing`) in a new metavariable depth (inside
`withoutModifyingState`, so nothing it assigns survives), the fields' types are the goals of one
`jointGoals` search, with `fuel` steps and one value for each witness (a local that `gen` marks)
shared by all of them. So the two fields `TwoJ 0 w X` and `TwoJ 0 (Nat.succ w) X` of one structure,
`w := ToyExec.write X`, are not built together (they need `w = 1` and `w + 1 = 1`), nor a
constructor's data field `n` with the fields `TwoJ n 1 X` and `TwoJ 0 n X`
(GPUCoreTest/LintJoint.lean). `false` when `c` is no constructor and when a step throws (fail
closed). -/
def jointCtorMayBuild (gen : Expr → Bool) (fuel : Nat) (ls : List Level) (args : Array Expr)
    (c : Name) : MetaM Bool := do
  try
    withoutModifyingState <| withNewMCtxDepth do
      let some (.ctorInfo cv) := (← getEnv).find? c | return false
      let ty ← instantiateForall (cv.type.instantiateLevelParams cv.levelParams ls) args
      let (ms, _, _) ← forallMetaTelescopeReducing ty
      jointGoals gen fuel #[] #[] (← ms.mapM inferType).toList
  catch _ => return false

/-- `blocksGuard` with the types `seen` on the path (rule R6): a type of `seen`
recurs and is read as blocking, which is sound as at `cannotBuildIn` (by induction on the values of
the type, each holds a value of a blocking field). -/
partial def blocksGuardIn (seen : Array Expr) (fuel : Nat) (t : Expr) : MetaM Bool := do
  try
    let t ← withTransparency .all (whnf (← instantiateMVars t))
    if let .forallE _ d _ _ := t then
      -- a domain not shown empty blocks, as one shown inhabited does (fail closed)
      return !(← isProposition t) && !(← provablyEmpty d) && (← cannotBuild 16 d) != .proved
    if seen.contains t then return true
    let .const k ls := t.getAppFn | return false
    let some (.inductInfo v) := (← getEnv).find? k | return false
    -- shown to have no value (`cannotBuild`): no constructor here, each constructor below
    if v.ctors.isEmpty then return true
    let args := t.getAppArgs
    unless args.size == v.numParams + v.numIndices do return true
    if fuel == 0 then return true
    let seen := seen.push t
    -- a constructor with the field types `fts` blocks when it cannot be built or a data field blocks
    -- (or its fields' search is `unknown`, fail closed)
    let blocks (fts : Array Expr) : MetaM Bool := do
      if (← fieldsCannotBuild seen (fuel - 1) fts) != Shown.unproved then return true
      fts.anyM fun ft => return !(← isProposition ft) && (← blocksGuardIn seen (fuel - 1) ft)
    if v.numIndices == 0 then
      return ← v.ctors.allM fun c => do
        let some (.ctorInfo cv) := (← getEnv).find? c | return true
        let ty ← instantiateForall (cv.type.instantiateLevelParams cv.levelParams ls) args
        forallTelescope ty fun fs _ => do blocks (← fs.mapM inferType)
    v.ctors.allM fun c => atCtor v ls args t c true true true blocks
  catch _ => return true

/-- Whether the data type `t` **blocks a guard** (rule R6): read in `whnf` at transparency `.all` (which unfolds an alias, a `let` and an
annotation), with `fuel` levels of fields, it is a function type that is not a proposition and whose
domain is not shown empty (neither `provablyEmpty` nor `cannotBuild` shows it), so a value of it
applied to a value of the domain, found or not, is a value of its codomain (fail closed: until shift
171 only a domain whose search showed a value or ran out blocked); or it is shown to have no value
(`cannotBuild`: an inductive type with no constructor, as `Empty`, `PEmpty` or `VoidAt X`, or one
each of whose constructors cannot be built); or an inductive type each of whose constructors has a
field that is not shown a proposition (`isProposition`) and blocks a guard, or cannot be built, so
every value of it holds a value of such a field: a product, `PProd`, `Σ`, `Σ'` or a structure with
one such field, and a `Sum` with one at both sides or with one at one side and a side that cannot be
built. An indexed family's constructors are read at the type (`atCtor`): one apart from it is
excluded, one that unifies with it is read at its remaining fields, and one that neither is apart
nor unifies is not shown buildable, and blocks (fail closed). A recursive type is read the same way,
its occurrences on the path read as blocking (`blocksGuardIn`). No guard passes such a type:
`aboutWitnessesOf` reads it as its fields, each unguarded where it blocks, and rejects it when it
cannot be built. `true` when `fuel` runs out and when a step throws (fail closed). Audit 133 M2:
round 133 asked this of the function type only, so a guard passed `(Unit → VoidAt X) × Unit`, which
has no value (scratch/s134/b/verify/m2.lean, GPUCoreTest/LintEmpty.lean). Audit 134 H4: until
round 135 a type with no constructor did not block, and a constructor that cannot be built was a
constructor that does not block, so a guard passed `(Unit → VoidAt X) ⊕ Empty`, whose values would
all be `inl` of a function into `VoidAt X`, and `Empty`, `Empty × Unit` and `(Unit → BoxAt X) ×
Empty` (scratch/s135/b/verify/h4.lean, GPUCoreTest/LintEmpty.lean). Audit 135 H5: until round 136
an indexed or recursive family did not block (scratch/s136/b/verify/h5.lean). -/
def blocksGuard (fuel : Nat) (t : Expr) : MetaM Bool :=
  blocksGuardIn #[] fuel t

/-- The local at the root of `ty` when `ty` is left abstract (`leftAbstract`, rule R6): the local that heads it in `whnf` at `.all`, or the one under its projections (`S` of
`S.started X a`). `none` when its head is no local and no projection of one (a metavariable
included), or when a step throws. -/
partial def abstractRoot? (ty : Expr) : MetaM (Option FVarId) := do
  try
    let w ← withTransparency .all (whnf ty)
    match w.getAppFn with
    | .fvar x => return some x
    | .proj _ i s => if ← projConstrained i s then return none else abstractRoot? s
    | _ => return none
  catch _ => return none

/-- Whether the guard `t`, a proposition hypothesis of a premise that mentions one of the witnesses
`ws`, is **shown possibly false** (rule R6), with `fuel` levels: not shown to hold
(`shownToHoldS` is `unproved`), and in `whnf` at `.all` it is `False`, or a conjunction one of whose
sides is shown possibly false, or it is shown to have no proof (`cannotBuild` is `proved`), or it
mentions no input and is left abstract (`leftAbstract`: a local or a projection of one, as
`S.complete X` at a parameter `S`, which the caller may make false), or it is left abstract at a
local that is neither an input nor a witness (`abstractRoot?`: `S.started X a` at a parameter `S`,
which the caller may make false at every `X` and `a`, an input `a` among its arguments included), or
one of the witnesses it mentions, of an inductive type with no index (not a proof), has a
constructor whose fields are shown inhabited (`provablyInhabited`) at which `t` is shown false or to
have no proof (`n = 0` and `TwoP n 1 X` at `n := k + 1`). Anything else is not shown possibly false,
and is read as a guard that cannot fail (fail closed): `Gd X`, which holds at every `X`, any guard
Lean does not decide, and since round 170 (route B4) one whose `shownToHoldS` is
`unknown` (a search that ran out of a budget, read as not shown to hold until then). `false` when a
step throws (a constructor whose test runs out of a budget leaves the next). The witness's value
that makes the guard false is not checked here against its other uses in the premise; the shared
check of a conjunction (`jointGoals`) reads them together (`res_ne` of GPUCoreTest/LintIndex.lean,
B221). A projection of a constrained value is not left abstract (`projConstrained`), so `s.val X →
False` at `s : {f // ∀ x, f x}` is not shown possibly false. -/
partial def guardCanFail (ws inputs : Array FVarId) (fuel : Nat) (t : Expr) : MetaM Bool := do
  if fuel == 0 then return false
  try
    -- audit 162 H1 (B4): `unknown` reads as a guard that cannot fail (fail closed)
    if (← shownToHoldS t) != .unproved then return false
    let w ← withTransparency .all (whnf (← instantiateMVars t))
    if w.isConstOf ``False then return true
    if let some (a, b) := w.and? then
      return (← guardCanFail ws inputs (fuel - 1) a) || (← guardCanFail ws inputs (fuel - 1) b)
    if (← cannotBuild 16 t) == Shown.proved then return true
    if !inputs.any t.containsFVar && (← leftAbstract t) then return true
    if let some r ← abstractRoot? t then
      if !inputs.contains r && !ws.contains r then return true
    for x in ws do
      unless t.containsFVar x do continue
      if ← isProof (.fvar x) then continue
      let xt ← withTransparency .all (whnf (← inferType (.fvar x)))
      let .const k ls := xt.getAppFn | continue
      let some (.inductInfo v) := (← getEnv).find? k | continue
      unless v.numIndices == 0 && xt.getAppArgs.size == v.numParams do continue
      for c in v.ctors do
        let some (.ctorInfo cv) := (← getEnv).find? c | continue
        let ty ← instantiateForall (cv.type.instantiateLevelParams cv.levelParams ls)
          xt.getAppArgs
        -- each constructor an alternative: one whose test runs out of a budget leaves the next
        -- (that error read as `false`, the answer the outer catch gives it)
        let falsified ← try forallTelescope ty fun fs _ => do
            let inh ← fs.allM fun f => do provablyInhabited (← inferType f)
            unless inh do return false
            let t' := t.replaceFVar (.fvar x) (mkAppN (mkAppN (.const c ls) xt.getAppArgs) fs)
            if (← withTransparency .all (whnf t')).isConstOf ``False then return true
            return (← cannotBuild 16 t') == Shown.proved
          catch ex => if budgetThrow ex then pure false else throw ex
        if falsified then return true
    return false
  catch _ => return false

/-- `e` with each **argument fixed by a later argument's type** dropped (replaced by `Unit`, rule
R6): an argument of a constant that is not explicit and on which the binder type of
a later explicit argument depends (`ParamInfo.backDeps`), as the parameters `X` of a projection
`Pick.T X p` and the type of an equation `@Eq (PickN X) p q`. A local that occurs in `e` only at
such arguments occurs in it only through the type of another term. A step that throws keeps its
term; the result is read only by `containsFVar`. -/
def dropFixedArgs (e : Expr) : MetaM Expr :=
  transform e (post := fun e => do
    let f := e.getAppFn
    unless f.isConst && e.isApp do return .done e
    let args := e.getAppArgs
    let some info ← (try some <$> getFunInfoNArgs f args.size catch _ => pure none)
      | return .done e
    let ps := info.paramInfo
    let fixed (i : Nat) : Bool := i < ps.size && !ps[i]!.binderInfo.isExplicit &&
      (List.range ps.size).any fun j => i < j && ps[j]!.binderInfo.isExplicit &&
        ps[j]!.backDeps.contains i
    return .done (mkAppN f (args.mapIdx fun i a => if fixed i then mkConst ``Unit else a)))

/-- Whether the proposition `p`, a premise of a hang statement, is **about the witnesses `ws`
alone** (rules R3 and R6), with `fuel` unfoldings; `guarded` when `p` is the
conclusion of implications one of whose hypotheses mentions a witness (a guard passes a data type
only when the type mentions no input); `canFail` when one of those guards is not
shown to hold (`shownToHold`) or is the caller's; `inputs` the locals that the walk
bound at a universal, an implication or a function type, whose values the user of the premise (the
caller of the function) chooses, so that none is a witness the premise fixes, and
those it bound at an existential or as the fields of a structure, which the rest of the premise may
tie to an input or a constant. "Left abstract" below is `leftAbstract` of a type
that mentions no input. At reducible transparency, and never under a guard at a data type shown to
have no value (`cannotBuild`), `p` is `True`; or `False` when `guarded`, so a
negation of a property of a witness is one; or a conjunction, disjunction or equivalence of two
such; or an existential that mentions a witness, whose domain is such unless a variable of it is
data (`isData`: the sort of the domain, in `whnf` at `.all`, is never zero) and, when not `guarded`
or when it mentions an input, the domain is shown inhabited (`provablyInhabited`) or left abstract,
and whose body is such at a fresh variable, a witness and an input; or a universal or an implication
whose body is such at a fresh variable, an input, and a witness too when its type mentions one and
it is a hypothesis (a universal's variable of a data type is the caller's choice, never a witness), guarded when a hypothesis mentions one (its type is a proposition to `isProp`) and
the implication itself is shown a proposition (`isProposition`); or a function type that is not
shown a proposition (a data domain or field read here, or one of sort `Sort u`) whose binder's type
is provably empty (`provablyEmpty`), which has a value (the function out of an empty type), or whose
body is such at a fresh variable, an input, guarded only when `guarded` and its binder's type
mentions no input; or a type that is not shown a proposition and mentions an input,
that is shown inhabited (`provablyInhabited`, under the binders of the inputs, so at each of their
values; `guarded` or not) and is read no further (no field, no unfolding, never left abstract); or
an application that mentions a witness and, with `fuel` left, unfolds to such a proposition
(`unfoldDefinition?`, a clause included), or is a structure each of whose fields is such unless it
is data (`isData`) and, when not `guarded` or when its type mentions an input (a field included),
its type is shown inhabited (`provablyInhabited`) or left abstract, or is an inductive predicate
with no constructor, or a proposition shown to have no proof by its constructors (`cannotBuild`,
read at its indices), and `guarded` under a guard that can fail (it is false, as
`False` is; a data type shown to have no value, `cannotBuild`, is never such), or
neither unfolds nor is such a structure (an inductive predicate, an equation, a field of an
execution space applied to a witness, an inductive family of data, a hidden constant) and is shown a
proposition (`isProposition`), `guarded` and does not block a guard (`blocksGuard`),
shown inhabited or left abstract; a head that is no constant (a local, a stuck projection) is read
at that last point too. The non-dependent structures (one constructor, no index, not recursive) are
read field by field, each field a witness and an input; every other data type is read only as
`provablyInhabited` and `leftAbstract` read it, so an inhabited family without a `Nonempty` instance
is rejected (fail closed). So `ReadBeforeArrive X ∧ H` is not, for `H` mentions no witness, and
neither are `X = X → H`, `ReadBeforeArrive X ∧ False` and a structure about `X` with a field
`False`, while the premises of `launchOrder_countermodel` and GPUCoreTest/Lint.lean's
`l_hangs_early_of` are. An unfolding that runs out of fuel is not. A residual (STATE D75): whether a
premise can hold is not decided, so one that no witness meets, such as `X ≠ X`, or `S.complete X`
over a space whose `complete` is `False`, is about the witnesses. Audit 123 M8 (B194): round 123
asked `isProp`, which reads the sort at the default transparency (`whnfD`), of the domain and of
each field, so with `U := Prop` made `@[irreducible]`, the domain `G : U` of `∃ _ : G, X = X` and a
field `bad : F`, `F : U`, of a structure about `X` were read as data and not asked; now a domain or
field is asked unless it is data, so also at `Sort u` (fail closed). `guarded` is still set by
`isProp`, whose `true` is positive evidence (the sort is always zero, `Level.isAlwaysZero`), so an
alias can only leave a hypothesis unguarded, which rejects more (fail closed). Audit 124 H3: shift
124 skipped a data domain or field, so `∃ _ : Empty, X = X`, and a structure about `X` with a field
`e : Empty`, were about `X`, though no proof of either exists; a data domain or field now passes
only when instance search shows it inhabited, when the statement leaves it abstract (the domain
`S.Agent` of `LaunchOrderGuaranteed`'s existential, at a local `S`), or as a proposition would, so
`Empty`, `Fin 0`, `{n : ℕ // n < 0}`, an inductive type with no constructor, an `@[irreducible]`
alias of `Empty` and a hidden `Empty` are rejected unless they mention a witness
(GPUCoreTest/LintEmpty.lean, GPUCoreTest/LintHidden.lean). A residual (STATE D75): a data
parameter that empties an abstract type, as `e : S.Agent ≃ Empty`, is read as a parameter. Until
round 135 an empty domain was accepted under a guard, as `False` is: the existential is then false,
and a guarded `False` is a negation of a property of a witness (audit 134 H4 closed it). Audit 125
H3: round 125 accepted any application that mentions a witness and neither unfolds nor is a
structure, so a data domain that is neither shown inhabited nor left abstract was accepted there as
if it were a proposition about the witness: `∃ _ : VoidAt X, X = X` with `VoidAt` an inductive
family with no constructor, `∃ _ : At 1 X, X = X` with one constructor at the index `0` only, a
field `v : VoidAt X` of a structure about `X`, the domain `Fin 1 × VoidAt X`, and the predicate `NoP
X`, an inductive predicate with no constructor, were about `X` though none has a proof
(scratch/s126/b/verify/h3-*.lean, GPUCoreTest/LintEmpty.lean). A residual (STATE D75): an
inductive predicate is accepted at every index, so `AtP 1 X`, with one constructor at the index `0`
only, is about `X`, as `X ≠ X` is. Audit 126 H6: round 126 set `guarded` at every hypothesis that
mentions a witness, in a data type as in a proposition, so the data domain `(X = X) → VoidAt X` of
`∃ _ : ((X = X) → VoidAt X), X = X` read `X = X` as a guard and accepted the constructorless `VoidAt
X` under it, though no such function exists (apply it to `rfl`); likewise `(X = X → X = X → VoidAt
X)` and a field `f : X = X → VoidAt X` of a proposition or a structure about `X`
(scratch/s127/b/verify/h6-*.lean). In a data type a hypothesis is no guard: `P → T` has a value when
`P` has none or `T` has one, so it is read as `T` is (shown inhabited, left abstract, or a structure
each of whose fields is such), or accepted when `P` is provably empty, as `X ≠ X` is to simp; a
guard of a proposition, as `X = X → False` (`¬ (X = X)`) and `X = X → ∃ _ : VoidAt X, X = X`, is
still one (GPUCoreTest/LintEmpty.lean). Audit 127 H6: round 127 read a local bound by a function
type of a data domain as a witness when its type mentions one, and a projection of it as left
abstract, so `∃ _ : ((p : Pick X) → p.T), X = X`, with `Pick X` a structure with the field `T :
Type`, was about `X` though no such function exists (apply it to `⟨Empty⟩`); likewise `(p : PickN X)
→ Fin p.n` with a field `n : ℕ` (`Fin` read field by field, `val < p.n` a proposition about the
witnesses), `(p q : Pick X) → p.T × q.T`, a field `f : (p : Pick X) → p.T` of a structure or of a
proposition about `X`, and the universals `∀ p : Pick X, ∃ _ : p.T, X = X`, `∀ p : Pick X, Nonempty
p.T` and `∀ p : PickN X, ∃ _ : Fin p.n, X = X` (scratch/s128/b/verify/h6-shapes.lean). Now such a
local is an input, and a data type that mentions one passes only when shown inhabited at every value
of it (until round 131 also when `guarded`): `List p.T` and `Fin (p.n + 1)` are, so `∃ _ : ((p :
Pick X) → List p.T), X = X` is about `X`, while a field, an index or an application of an input, and
a type the statement leaves abstract applied to one (`F p.n` at a parameter `F : ℕ → Type`, which is
no claim about every `n`), are rejected (fail closed; GPUCoreTest/LintEmpty.lean). A residual
(STATE D75) until round 137: a proposition was read as before, so one about an input whose type
mentions a witness was about the witnesses, as `∀ p : PickN X, p.n = 0` and `∀ p : Pick X, ¬
Nonempty p.T`, false at every `X`, were, as `X ≠ X` is (audit 136 H2 below). Audit 129 H4: shift
129 read the variable of an existential, and a field of a structure, as a witness only, so a type
headed by it (or by a projection of it) was left abstract, and one that mentions it was read field
by field, though the rest of the premise may fix it: `∀ p : Pick X, ∃ q : Pick X, q = p ∧ ∃ _ : q.T,
X = X`, impossible at `p := ⟨Empty⟩`, was about `X`, and so were its neighbours with `p = q`, `HEq q
p`, `(q = p ↔ True)`, a `let`, the conjuncts swapped, a definitional alias of `Pick`, and `Nonempty
q.T`; `∀ p : PickN X, ∃ q : ℕ, q = p.n ∧ ∃ _ : F q, X = X` at a parameter `F` (false at `F := fun _
=> Empty`, true at `F := fun _ => Unit`, so refuted at one instance only); and, with no input, `∃ q
: Pick X, q = ⟨Empty⟩ ∧ ∃ _ : q.T, X = X`, `∃ q : Pick X, ¬ Nonempty q.T ∧ ∃ _ : q.T, X = X`, `∃ n :
ℕ, n = 0 ∧ ∃ _ : Fin n, X = X` and the propositions with the fields `q : Pick X`, `q = p`, `t :
q.T`, or `T : Type`, `T = Empty`, `x : T` (scratch/s130/b/verify/h4-linked.lean). Now each such
local is an input as well, so a data type that mentions it passes only when shown inhabited at every
value of it, as `Fin (n + 1)` is. The fail-closed cost: `∃ p : Pick X, ∃ _ : p.T, X = X` and `∀ p :
Pick X, ∃ q : Pick X, ∃ _ : q.T, X = X`, which hold at `⟨Unit⟩`, are rejected
(GPUCoreTest/LintEmpty.lean). Audit 130 M2: round 130 let a guard pass any data type, so `∀ p q :
Pick X, q = p → ∃ _ : q.T, X = X`, false at `p := q := ⟨Empty⟩`, was about the witnesses, its domain
`q.T` passed under the guard `q = p`; likewise `∀ p : Pick X, X = X → ∃ _ : p.T, X = X` and `X = X →
LinkT X` (a structure with the fields `T : Type`, `T = Empty`, `x : T`), false at every `X`
(scratch/s131/b/verify/m2-base.lean). Now a guard passes a data type (a domain, a field, a type read
as a proposition) only when it mentions no input; one that mentions an input passes only when shown
inhabited at each of its values. The fail-closed cost: `∀ p : Pick X, Nonempty p.T → ∃ _ : p.T, X =
X` and `∀ p : PickN X, 0 < p.n → ∃ _ : Fin p.n, X = X`, which hold, are rejected
(GPUCoreTest/LintEmpty.lean). A residual (STATE D75) until round 135: a guard of a type that
mentions no input was read as before, so `X = X → ∃ _ : VoidAt X, X = X` was about the witnesses,
and so is a guarded `False`, as `∀ p : Pick X, Nonempty p.T → False`, false at `p := ⟨Unit⟩`.
Audit 131 M1: until round 132 the codomain of a function type that is not a proposition was read
under the guard around it, its domain dropped, so `∀ p : Pick X, X = X → ∃ _ : (p.T → VoidAt X), X =
X`, false at every `X` (`p := ⟨Unit⟩`, `rfl`, `()`), was about the witnesses, and so were its
neighbours with the guard `Nonempty p.T`, with the domain reached through `q = p`, the conjuncts
swapped, `(q = p ↔ True)`, a `let`, the alias `PickA` and a reducible alias of the function type,
with the domain `Fin (p.n + 1)`, and with a field `f : p.T → VoidAt X` of a proposition about the
input `p` (scratch/s132/b/verify/m1-*.lean). Now no guard passes the codomain of a function type
whose domain mentions an input: the caller may pick the input so that the domain is inhabited, so
the codomain is read as it is unguarded (shown inhabited, left abstract, or a structure each of
whose fields is such), unless the domain is provably empty. The fail-closed cost: `X = X → ∃ q :
Pick X, ∃ _ : (q.T → VoidAt X), X = X` and `X = X → LinkF X` (a proposition with the fields `T :
Type` and `f : T → VoidAt X`), which hold at `q := ⟨Empty⟩` and `T := Empty`, are rejected
(GPUCoreTest/LintEmpty.lean). Audit 132 M3: until round 133 a domain that mentions no input was
read as before, so `X = X → ∃ _ : (Unit → VoidAt X), X = X`, false at every `X` (apply the function
to `()`), was about the witnesses, as `X = X → ∃ _ : VoidAt X, X = X` is. Now no guard passes a data
function type (an existential's domain, a field, in `whnf` at `.all`) whose domain is not shown
empty (`provablyEmpty`, `cannotBuild`), nor its codomain: a function of the type applied to a value
of the domain, found or not, is a value of the codomain, so the codomain is read as the premise
itself is, unguarded (shown inhabited, left abstract, or a structure each of whose fields is such);
so the domains `Unit`, `True`, `Fin 1`, `Nonempty ℕ`, `Deep 0` (its search runs out) and `AtD 0` (a
value, `AtD.z 0`, that its search fails to find at once) of GPUCoreTest/LintEmpty.lean and
LintBudget2.lean are rejected there, and `Empty` and `False` (provably empty, so the function type
has a value) are accepted. Until round 171 only a domain shown inhabited (since round 133) or whose
search ran out (since round 169) passed no guard, so one inhabited but not shown so passed one: at
`AtD 0`, `X.write = 1 → ∃ _ : (AtD 0 → PtN X.write), X = X` (it is `X.write ≠ 1`, as its neighbour
at `Unit` is) was about the witnesses. Known false accepts (STATE D75), each refuted at every `X` by
a test of GPUCoreTest/LintEmpty.lean: a universal is a proposition, read as before, so `∀ p : Pick
X, X = X → ∀ _ : p.T, ∃ _ : VoidAt X, X = X` (false at `p := ⟨Unit⟩`) is about the witnesses, as
`∀ p : Pick X, Nonempty p.T → False` is. A residual read as before (STATE D75): until round 135 a guard passed a data type that mentions no input and is no such function type, so
`X = X → ∃ _ : VoidAt X, X = X`, also false at every `X`, was about the witnesses. Audit 133 M2:
until round 134 that check
read the function type only, so a guard passed a data type that holds one, `X = X → ∃ _ : (Unit →
VoidAt X) × Unit, X = X` was about the witnesses, and so were its neighbours with the function at
the right, nested, in `PProd`, in a one-field structure, in `Σ` and `Σ'`, under a `let`, through a
definitional alias, at both sides of a `Sum`, and as a field `f : (Unit → VoidAt X) × Unit` of a
proposition about `X`, each false at every `X` (scratch/s134/b/verify/m2.lean). Now no guard passes
a data type that blocks one (`blocksGuard`, in `whnf` at `.all`, with `16` levels of fields: such a
function type, or a non-recursive inductive type with no index each of whose constructors has a data
field that blocks one): a structure is read field by field as before, each blocking field read
unguarded, and a type of several constructors is about the witnesses when the fields of one of its
constructors are (GPUCoreTest/LintEmpty.lean). The fail-closed cost: a type that blocks a guard
and whose blocking parts have values that are not shown, as `(Unit → At 0 X) × Unit` (`At 0 X`, a
family with the value `.z X` and no instance, read unguarded) and `(Unit → At 0 X) ⊕ (Unit → At 0
X)`, is rejected where the guard passed it. Known false accepts (STATE D75): a proposition is read
as before, so `X = X → ∃ _ : (Unit → NoP X) ∧ True, X = X` (a universal into the constructorless
predicate `NoP X`, under the guard) is about the witnesses, as `res_fununiv` is; and a guard passes
an indexed or recursive family as before. Audit 134 H4: until round 135 a type with no constructor
did not block a guard, a constructor that cannot be built counted as one that does not block, and a
data type with no constructor was accepted under a guard as `False` is, so `X = X → ∃ _ : (Unit →
VoidAt X) ⊕ Empty, X = X` was about the witnesses, and so were its neighbours with `PEmpty`, `VoidAt
X`, an `@[irreducible]` alias of `Empty`, a `let`, `Empty ⊕ Empty`, three sides, a structure with a
field `e : Empty` and an inductive type whose one constructor has one, `Empty × Unit`, `(Unit →
BoxAt X) × Empty`, `(Empty → VoidAt X) × Empty` and `res_outer`'s `X = X → ∃ _ : VoidAt X, X = X`,
each false at every `X` (scratch/s135/b/verify/h4.lean). Now a type shown to have no value
(`cannotBuild`: no constructor, or each constructor with a field shown to have none or a proof field
shown empty by `provablyEmpty`) blocks a guard, and so does a type each of whose constructors blocks
one or cannot be built (`blocksGuard`); a data type shown to have no value is rejected under a guard
(without one, a data type is shown only inhabited or left abstract, as before); and of a type of
several constructors read as one of them, a constructor that cannot be built is excluded
(GPUCoreTest/LintEmpty.lean). The positive controls keep their verdicts: `(Unit → BoxAt X) ⊕
Empty` and `Empty ⊕ Unit` are about the witnesses (at `inl` and at `inr`). Audit 135 H5: until
round 136 an indexed or recursive family with a constructor was not shown to have no value, so a
guard passed `(Unit → VoidAt X) ⊕ At 1 X` (`At 1 X` has its one constructor at the index `0`), and
its neighbours at `At2 2 X`, `Two 0 0 X`, `RAt 1 X` and `At (n + 1) X`; and a guarded `False` or
predicate with no constructor was accepted under a guard that cannot fail, so `¬ (X = X)` and `X = X
→ ∃ _ : (Unit → NoP X) ∧ True, X = X` were about the witnesses, each false at every `X`
(scratch/s136/b/verify/h5.lean). Now an indexed family's constructors are read at its indices
(`cannotBuild`, `blocksGuard`), and `canFail` records whether one of the guards can fail: a
proposition hypothesis that mentions a witness and is not shown to hold (`shownToHold`: `X = X` is,
by `rfl`), or a guard of the caller; a guarded `False` or predicate with no constructor is about the
witnesses only when one can (the premise is then the negation of that guard). A guard that cannot
fail still passes a data type as before, so the positive controls keep their verdicts. Audit 136
H1: until round 137 a data type that blocks a guard was read again under the same guard when an
existential's domain or a field did not pass it, and the last case accepted any type under a guard,
so `X = X → ∃ _ : Two k k X, X = X`, with `k := Classical.choice (inferInstance : Nonempty ℕ)`,
`Classical.ofNonempty` or an opaque constant (each index neither apart from the constructor's `0 1`
nor unified with it, so `blocksGuard` blocks), was about the witnesses, though `Two t t X` is empty
at every `t` (scratch/s137/b/verify/h1h2.lean). Now the last case passes a type that is not shown a
proposition under a guard only when it does not block one; an undecided constructor (neither apart
nor unified) is not shown buildable. The fail-closed cost: a family at an index Lean does not decide
is rejected under a guard, as `At2 (Classical.choice _) X`, which has a value exactly when the index
is `0` or `1` (GPUCoreTest/LintIndex.lean). Audit 136 H2: until round 137 a predicate at an index
none of its constructors has (`AtP 1 X`, B198), a universal into an equation of an input's field (`∀
p : PickN X, p.n = 0`) and the negation of a property of an input (`∀ p : Pick X, ¬ Nonempty p.T`,
`∀ p : Pick X, Nonempty p.T → False`) were about the witnesses, each false at every `X`. Now a
proposition shown to have no proof by its constructors is read as `False`, and the variable of a
universal of a data type is no witness (the caller chooses it), so a proposition or a guard about it
alone mentions no witness, and a witness that occurs only at an argument another argument's type
fixes (`dropFixedArgs`: `X` at `PickN.n X p`) is not mentioned; each is rejected
(GPUCoreTest/LintEmpty.lean). Known false accepts that remain (STATE D75): a proposition about an
input and a witness together, as `∀ p : PickN X, (p.n = 0) = (X = X)` (false at `p := ⟨1⟩`), is read
as before. Audit 137 H3: until round 138 an inductive predicate with indices that `cannotBuild` did
not show empty was accepted, and its indices were read one at a time, so `X = X → ∃ _ : TwoP k k X,
X = X` and the bare `TwoP k k X` (`TwoP`, `Two`'s `Prop` twin, with one constructor at `0 1`), at `k
:= Classical.choice _`, `Classical.ofNonempty`, an opaque constant or a universal's variable, were
about the witnesses, and so were `Diag 0 1 X` (one constructor at `n n`), `TwoC k k X` (constructors
at `0 1` and `1 0`) and `TwoP k (2 * k) X`, each false at every `X`
(scratch/s138/b/verify/h3h4.lean). Now the indices are read together (`apartAll`), so `TwoP k k X`,
`Diag 0 1 X` and `TwoC k k X` are shown to have no proof and read as `False` (which only a guard
that can fail accepts), and an indexed predicate that `cannotBuild` does not show empty passes only
when one of its constructors may build it (`jointMayBuild` since round 142, `mayBuild` until then,
with the witnesses generalized and the inputs kept, since the caller chooses them: so `X = X`, `Y =
X`, `TwoP 0 1 X` and `Diag k k X` pass, and `TwoP k (2 * k) X` and `∀ k, At2P k X` do not). The
fail-closed cost: a predicate at an index Lean does not decide is rejected, as `At2P
(Classical.choice _) X`, which holds exactly when the index is `0` or `1`, and `RAtP
(Classical.choice _) X`, which holds exactly when it is `0` (GPUCoreTest/LintIndex.lean). A
residual this docstring named until round 142 (STATE D75): an index that mentions a witness was
generalized whole, so a premise whose indices are functions of one witness lost their relation; `∃ n
: ℕ, ∃ _ : TwoP n (2 * n) X, X = X` has been rejected since the shared check (`jointMayBuild`), and since round 142 each witness is one value at all its indices (`jointAbstract`), and the bare indexed premise is read by the shared check, so `WJ X
true` (GPUCoreTest/LintJoint.lean, whose one constructor takes `n : ℕ`, `TwoJ n 1 X` and `TwoJ 0 n
X`) is rejected. Audit 137 H4: until round 138 `cannotBuild` was `true` when its fuel ran out, so a
proposition nested in one-field structures (`Box`) past its fuel of `16` levels was read as `False`:
under a guard that can fail, `Gd X → ∀ p : Pick X, Box^n (Nonempty p.T ∧ X = X)`, false at every
`X`, was about the witnesses from `n = 15` (rejected below), and under one that cannot, `X = X → ∃ _
: Box^n (X = X), X = X`, which holds, was rejected from `n = 16` (measured from `0` to `20`). Now
`cannotBuild`'s search is three-valued (`Shown`), and a proposition whose search is `unknown` is
rejected (fail closed): the first is rejected at every `n`, the second still from `n = 16`, and so
is `Gd X → ∃ _ : Box^n (X = X), X = X`, which holds and was accepted as `False` under the guard from
`n = 16` (scratch/s138/b/verify/h3h4.lean; at `n = 17` and `2`, GPUCoreTest/LintIndex.lean).
Audit 140 H2: until round 141 a proposition of several constructors with no index and no recursion
(a choice of the user's, as `Eith a b`, `Or` under another name) was passed as a proposition, while
`Or`'s two sides are each walked, so `Eith False (TwoJ n 1 X)` passed with its `False` side; now
such a proposition is read as `Or` is, each field of every constructor about the witnesses (so an
unguarded `False`, `0 = 1`, `Empty` or constructorless side is rejected, as at `Or`: a conservative
rejection where another side holds, as `c1_orf` of GPUCoreTest/LintJoint.lean). Audit 142 H1:
until round 143 the fields of one constructor (a structure's, a one-constructor proposition's, each
constructor's of a choice) were walked one at a time, each indexed field read by its own search, so
the two fields `TwoJ 0 w X` and `TwoJ 0 (Nat.succ w) X` (`w := ToyExec.write X`) passed at `w = 1`
and at `w = 0`, though no `X` has both; now every constructor whose fields are walked
(`fieldsAbout`: the one-constructor case, the several-constructor proposition case and the data
choice under a guard) is first read by the shared check over all its fields (`jointCtorMayBuild`),
unless a guard that can fail is around it (as at `And`), so one assignment serves every field of one
candidate (GPUCoreTest/LintJoint.lean, `s1_`). Audit 142 H2: the shared check keeps a witness's
invariant (`jointGoalsIn`), so `X.val = 1` with a witness `X : {n : ℕ // n = 0}` is rejected
(`s2_`).
-/
partial def aboutWitnessesIn (ws inputs : Array FVarId) (guarded canFail : Bool) (fuel : Nat)
    (p : Expr) : MetaM Bool := do
  let p ← whnfR (← instantiateMVars p)
  -- audit 136 H2: a witness that occurs only at arguments fixed by another's type
  -- (`dropFixedArgs`) is not mentioned, as `X` at `p.n = 0`, `p : PickN X`
  let mentions (e : Expr) : MetaM Bool := do
    if !ws.any e.containsFVar then return false
    let e ← try dropFixedArgs e catch _ => pure e
    return ws.any e.containsFVar
  let input (e : Expr) : Bool := inputs.any e.containsFVar
  let abstract (e : Expr) : MetaM Bool := return !input e && (← leftAbstract e)
  let walk (ws : Array FVarId) (fuel : Nat) (q : Expr) :=
    aboutWitnessesIn ws inputs guarded canFail fuel q
  if p.isConstOf ``True then return true
  -- audit 135 H5: a guarded `False` only under a guard that can fail
  if p.isConstOf ``False then return guarded && canFail
  if let .forallE n t b bi := p then
    let prop ← isProposition p
    -- `provablyEmpty` runs only at a function type that is not a proposition
    if !prop then
      if ← provablyEmpty t then return true
    let wt ← mentions t
    let hyp := prop && wt && (← isProp t)
    -- audit 131 M1: no guard passes the codomain of a function type that is not a proposition
    -- when its domain mentions an input, which the caller may choose inhabited; audit 132 M3:
    -- nor when its domain is shown inhabited, at which a function of the type can be applied
    let mut g := if prop then guarded || hyp else guarded && !input t
    -- nor when its domain is not shown empty (`cannotBuild`; `provablyEmpty` returned above): a
    -- search that fails or runs out is no evidence that the domain has no value (fail closed)
    if !prop && g then g := (← cannotBuild 16 t) == .proved
    -- audit 135 H5: a hypothesis shown to hold (`shownToHold`) is a guard that cannot fail;
    -- audit 138 H3: and so is one not shown possibly false (`guardCanFail`, fail closed)
    let fails ← if prop && hyp && !canFail then guardCanFail ws inputs 16 t else pure false
    let f := if prop then canFail || fails else canFail && g
    -- audit 136 H2: the variable of a universal of a data type (no hypothesis) is the caller's
    -- choice, never a witness, so a proposition or a guard about it alone is about no witness
    return ← withLocalDecl n bi t fun x =>
      aboutWitnessesIn (if wt && (hyp || !prop) then ws.push x.fvarId! else ws)
        (inputs.push x.fvarId!) g f fuel (b.instantiate1 x)
  if input p && !(← isProposition p) then return ← provablyInhabited p
  let args := p.getAppArgs
  -- audit 136 H1: a guard passes a type that is not shown a proposition only when it does not
  -- block one (`blocksGuard`), as at an existential's domain and a field: a second look at a
  -- domain that blocks, under the same guard, is no new evidence
  let shown : MetaM Bool := do
    if ← isProposition p then return true
    return (guarded && !(← blocksGuard 16 p)) || (← provablyInhabited p) || (← abstract p)
  let some k := p.getAppFn.constName? | return (← mentions p) && (← shown)
  if k == ``Not && args.size == 1 then
    return ← walk ws fuel (mkForall `h .default args[0]! (mkConst ``False))
  -- audit 138 H3: one choice of the witnesses builds the leaves of a conjunction and of an
  -- existential together (`jointMayBuild`), unless a guard that can fail is around them (the
  -- premise is then the guard's negation where they have no proof, as at `False`); audit 139 H1:
  -- through every connective, a disjunction one of its sides, an implication unknown
  let joint : MetaM Bool := do
    if guarded && canFail then return true
    jointMayBuild (fun e => ws.any e.containsFVar) 16 p
  if [``And, ``Or, ``Iff].contains k && args.size == 2 then
    if k == ``And then
      unless ← joint do return false
    return (← walk ws fuel args[0]!) && (← walk ws fuel args[1]!)
  unless ← mentions p do return false
  -- audit 134 H4: a data type shown to have no value is no way out of a guard; audit 137 H4: nor
  -- one whose search is `unknown` (fail closed)
  if guarded && !(← isProposition p) && (← cannotBuild 16 p) != Shown.unproved then return false
  if k == ``Exists && args.size == 2 then
    unless ← joint do return false
    let .forallE n t _ bi ← whnf (← inferType args[1]!) | return false
    return ← withLocalDecl n bi t fun x => do
      unless (← isData x) && ((guarded && !input t && !(← blocksGuard 16 t)) ||
          (← provablyInhabited t) || (← abstract t)) do
        unless ← walk ws fuel t do return false
      aboutWitnessesIn (ws.push x.fvarId!) (inputs.push x.fvarId!) guarded canFail fuel
        (args[1]!.beta #[x])
  if fuel == 0 then return false
  if let some q ← (try unfoldDefinition? p catch _ => pure none) then
    return ← walk ws (fuel - 1) q
  let env ← getEnv
  let some (.inductInfo v) := env.find? k | return ← shown
  -- audit 136 H2 (B198): a predicate shown to have no proof (`cannotBuild`, read at its indices,
  -- as `AtP 1 X`) is read as `False`, as one with no constructor is; audit 137 H4: one whose
  -- search is `unknown` (its fuel ran out, or a step threw) is rejected (fail closed)
  if v.ctors.isEmpty then return guarded && canFail
  if ← isProposition p then
    match ← cannotBuild 16 p with
    | .proved => return guarded && canFail
    | .unknown => return false
    | .unproved => pure ()
  -- the fields of the constructor `c` at `p`'s parameters, each a witness and an input
  let fieldsAbout (c : Name) : MetaM Bool := do
    let some (.ctorInfo cv) := env.find? c | return false
    -- audit 142 H1: one assignment builds every field of the candidate together
    -- (`jointCtorMayBuild`, as `joint` at a conjunction), unless a guard that can fail is around
    unless guarded && canFail do
      unless ← jointCtorMayBuild (fun e => ws.any e.containsFVar) 16 p.getAppFn.constLevels! args c do
        return false
    let ty ← instantiateForall (cv.type.instantiateLevelParams cv.levelParams
      p.getAppFn.constLevels!) args
    forallTelescope ty fun fs _ => fs.allM fun f => do
      let ft ← inferType f
      let ins := inputs ++ fs.map (·.fvarId!)
      if (← isData f) && ((guarded && !ins.any ft.containsFVar && !(← blocksGuard 16 ft)) ||
          (← provablyInhabited ft) ||
          (!ins.any ft.containsFVar && (← leftAbstract ft))) then
        return true
      aboutWitnessesIn (ws ++ fs.map (·.fvarId!)) ins guarded canFail (fuel - 1) ft
  let plain := v.numIndices == 0 && !v.isRec && args.size == v.numParams
  if plain && v.ctors.length == 1 then return ← fieldsAbout v.ctors.head!
  -- audit 140 H2: a proposition of several constructors (a choice of the user's, as `Eith a b`)
  -- is read as `Or` is, every constructor's fields about the witnesses
  if plain && (← isProposition p) then return ← v.ctors.allM fieldsAbout
  -- audit 133 M2: a data type of several constructors that blocks a guard, read as one of them
  -- audit 134 H4: a constructor that cannot be built is excluded, never a way out
  if plain && guarded && !(← isProposition p) && (← blocksGuard 16 p) then
    return ← v.ctors.anyM fun c => do
      -- (and one whose search is `unknown`, fail closed)
      if (← (try ctorCannotBuild 15 p.getAppFn.constLevels! args c catch _ => pure .unknown)) !=
          Shown.unproved then
        return false
      fieldsAbout c
  -- audit 137 H3: an indexed predicate passes only when one of its constructors may build it, its
  -- witnesses generalized (an input that is no witness, as `k` of `∀ k, At2P k X`, is the
  -- caller's choice, so it is not: at `k := 2` it has no proof); audit 141 H2: with the shared
  -- search (`jointMayBuild`), so its constructor's fields are read together, as at a conjunction
  if v.numIndices > 0 && (← isProposition p) then
    return ← jointMayBuild (fun e => ws.any e.containsFVar) 16 p
  shown

/-- `aboutWitnessesIn ws inputs guarded guarded fuel p`: `aboutWitnessesIn` where a guard of the
caller can fail (rules R3 and R6; its type is the one round 127 gave it, audit 135 H5 added the
flag `canFail` to `aboutWitnessesIn`). -/
def aboutWitnessesOf (ws inputs : Array FVarId) (guarded : Bool) (fuel : Nat) (p : Expr) :
    MetaM Bool :=
  aboutWitnessesIn ws inputs guarded guarded fuel p

end GPUCore
