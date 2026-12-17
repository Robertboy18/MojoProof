module

public meta import Lean.Elab.Command

/-!
# GPUCore.LintLimits: the limits the strata linter's checks run under, and the evidence they trust

Moved out of GPUCore/LintWalk.lean and GPUCore/Lint.lean, so that both modules stay under 2,500
lines (the names are unchanged):

* `budgetTag` and `budgetThrow`: whether an exception comes from a resource limit;
* `simpStepsMessage` and `tagSimpSteps`: simp's step-limit error read as a resource limit;
* `trustedAxioms`, `kernelAcceptsSafe` and `trustedEvidence`: a proof or an instance that a check
  relies on, its locals abstracted, is accepted by the kernel as a safe definition, and depends on
  no axiom beyond `propext`, `Classical.choice` and `Quot.sound`; the kernel's check at a resource
  limit throws an error that `budgetThrow` reads, so it is no rejection;
* `pinnedOptions`: the options that a check's search reads and that change its result when a file
  lowers or flips them;
* `defaultOptions`: options with each of `pinnedOptions`, `diagnostics`, `profiler` and every
  `trace` option removed, so that each reads as its Lean default; every other option in scope is
  kept as the file sets it, the `debug` options, `pp.all` and `pp.explicit` among them, which add
  work to a check (`pinnedOptions`);
* `withDefaultBudgets`: a command run under `defaultOptions` of the options in scope, whatever the
  file sets for the options removed.

GPUCore/LintWalk.lean, GPUCore/LintJointly.lean and GPUCore/Lint.lean use them.
-/

public meta section

namespace GPUCore

open Lean Meta

/-- The tag of the errors that the checks raise when a search of theirs stops at a resource limit
that Lean does not tag itself (the kernel's check, `kernelAcceptsSafe`, and simp's step limit,
`tagSimpSteps`); `budgetThrow` reads it. -/
def budgetTag : Name := `GPUCore.lintBudget

/-- Whether the exception `ex` comes from a resource limit: a message tagged
`runtime.maxHeartbeats` or `runtime.maxRecDepth` anywhere in it (`MessageData.hasTag`). That is
`Exception.isRuntime` (the budget `maxHeartbeats` or the depth `maxRecDepth`, which `try … catch`
in `MetaM` rethrows, Lean v4.36 CoreM.lean:1017), and also the error "failed to synthesize" that
instance search makes of a runtime exception (`SynthInstance.main`, Meta/SynthInstance.lean:693,
at `synthInstance.maxHeartbeats` and at `maxHeartbeats`), which `catch` does catch; and a message
tagged `budgetTag`, the error of the kernel's check at a resource limit (`kernelAcceptsSafe`) and
simp's step limit (`tagSimpSteps`). -/
def budgetThrow (ex : Exception) : Bool :=
  match ex with
  | .error _ m => m.hasTag fun n =>
    n == `runtime.maxHeartbeats || n == `runtime.maxRecDepth || n == budgetTag
  | .internal .. => false

/-- The message of the error simp raises when it passes its step limit (`Simp.Config.maxSteps`):
an untagged `throwError` at Lean v4.36 Meta/Tactic/Simp/Main.lean:683. -/
def simpStepsMessage : String := "`simp` failed: maximum number of steps exceeded"

/-- `x`, with the error simp raises at its step limit (its message is `simpStepsMessage`, compared
whole) rethrown tagged `budgetTag`, so that `budgetThrow` reads it as a budget that ran out; every
other exception is rethrown unchanged. -/
def tagSimpSteps {α : Type} (x : MetaM α) : MetaM α :=
  try x catch ex => do
    if (← ex.toMessageData.toString) == simpStepsMessage then
      throwError MessageData.tagged budgetTag m!"{simpStepsMessage}"
    throw ex

/-- The axioms a proof or an instance that a check of this module relies on may depend on:
`propext`, `Classical.choice` and `Quot.sound` -/
def trustedAxioms : List Name := [``propext, ``Classical.choice, ``Quot.sound]

/-- Whether the kernel **accepts the term `e` as a safe definition**: with its
metavariables instantiated, `e` and its type have none, and the definition of a fresh name whose
type is the type of `e` and whose value is `e`, each with the locals of `e` abstracted
(`Closure.mkValueTypeClosure`, the value of a `let` local substituted, every other local and every
universe parameter a parameter of the definition), of safety `safe`, passes the kernel's check
(`Environment.addDeclCore` with checking on, whatever `debug.skipKernelTC` says, at the options'
`maxHeartbeats` and `maxRecDepth`, on the environment with its asynchronous-context restriction
lifted, and the resulting environment discarded, so nothing is declared). The kernel checks a safe
definition in safe mode: its value type-checks against its type and names no `unsafe` constant and
no `partial` one (it rejects one with "invalid declaration, it uses unsafe declaration" or "safe
declaration must not contain partial declaration"), and no constant missing from the kernel's
environment. So a proof of `False` from an `unsafe` or a `partial` self-recursive
`loop : Unit → False` (whose value names no axiom, so `collectAxioms` passes it) is rejected
(scratch/s133/b/verify/h2.lean, GPUCoreTest/LintKernel.lean); an `implemented_by` constant
is safe and its kernel value is the one it declares (`opaque` needs an instance of its type, and
`@[implemented_by] def` a terminating value, so neither gives `Unit → False`). When the kernel's
check stops at a resource limit (`KernelException.deterministicTimeout`, `.excessiveMemory`,
`.deepRecursion` or `.interrupted`, the four resource constructors of Lean v4.36
Environment.lean:287-290; every other constructor is a rejection), it throws an error tagged
`budgetTag`, which `budgetThrow` reads as a budget that ran out, so a caller that reads a `Shown`
answers `unknown`, not `unproved`; the term is not trusted either way. `false` when the kernel
rejects the definition or another step throws (fail closed); an exception `budgetThrow` reads is
rethrown. -/
def kernelAcceptsSafe (e : Expr) : MetaM Bool := do
  try
    let e ← instantiateMVars e
    let ty ← instantiateMVars (← inferType e)
    if e.hasMVar || ty.hasMVar then return false
    let r ← Closure.mkValueTypeClosure ty e (zetaDelta := true)
    let decl := Declaration.defnDecl
      { name := ← mkFreshUserName `_kernelAcceptsSafe, levelParams := r.levelParams.toList,
        type := r.type, value := r.value, hints := .opaque, safety := .safe }
    let opts ← getOptions
    match (← getEnv).unlockAsync.addDeclCore (Core.getMaxHeartbeats opts).toUSize
        (maxRecDepth.get opts).toUSize decl none with
    | .ok _ => return true
    | .error .deterministicTimeout | .error .excessiveMemory | .error .deepRecursion
    | .error .interrupted =>
      throwError MessageData.tagged budgetTag m!"the kernel's check of the evidence ran out"
    | .error _ => return false
  catch ex => if budgetThrow ex then throw ex else return false

/-- Whether the term `e`, a proof or an instance that a check of this module relies on, is
**trusted evidence**: the kernel accepts it as a safe definition,
its locals abstracted (`kernelAcceptsSafe`), and with its metavariables instantiated it has none,
every axiom
that a constant it names depends on is one of `trustedAxioms` (`collectAxioms` of each constant
`e.getUsedConstants` lists: it reads the declarations of the current module as the kernel checked
them, through every constant their types and values name, and for an imported constant the axiom
list its module recorded when it was compiled, with every definition body visible, so an unexposed
definition is read through its value, not as an axiom), and the value of each local of `e` that has
one (a `let`, dependent or not) is trusted evidence too. A local without a value is a hypothesis of
the statement being read, trusted as one: a proof built from it holds wherever the statement's
hypotheses do. It checks dependencies only; whether `e` has the type a caller wants is the caller's
check (`Meta.check` and `isDefEq`, not the kernel). A constant missing from the kernel's environment
contributes no axiom (`collectAxioms` skips it); `Meta.check` has found it in the elaborator's. So
a proof that uses `sorryAx` or a fresh `axiom`, directly or through a constant, is not trusted.
What is trusted: the kernel's check of the safe definition (types, and that no unsafe or partial
constant is named), and Lean's three axioms; not the elaborator (`Meta.check`), not the absence of
an axiom in a definition's body as `collectAxioms` reads it (it reads the bodies of
`unsafe` and `partial` definitions too, and a self-recursive one names no axiom, so until shift
133 an `unsafe` or `partial` `loop : Unit → False` gave trusted proofs of `IsEmpty ℕ`,
`Nonempty Empty` and `Decidable (0 = 1)` by `isTrue`, scratch/s133/b/verify/h2.lean).
`false` when a step throws (fail closed), but an exception that `budgetThrow` reads (the kernel's
check at a resource limit, `kernelAcceptsSafe`) is rethrown, so that a caller reading a `Shown`
answers `unknown`. -/
partial def trustedEvidence (e : Expr) : MetaM Bool := do
  try
    let e ← instantiateMVars e
    if e.hasMVar then return false
    for c in e.getUsedConstants do
      for a in ← collectAxioms c do
        unless trustedAxioms.contains a do return false
    for x in (collectFVars {} e).fvarIds do
      let some d := (← getLCtx).find? x | return false
      if let some v := d.value? (allowNondep := true) then
        unless ← trustedEvidence v do return false
    kernelAcceptsSafe e
  catch ex => if budgetThrow ex then throw ex else return false

/-- The options that `withDefaultBudgets` pins at their Lean defaults: each one that a check's
search reads and that changes its result when a file lowers or flips it, with no throw that the
checks read as a budget (Lean v4.36): `synthInstance.maxSize` (Meta/SynthInstance.lean:30, read
at :1213; an answer built from that many instances or more is dropped at :476, so a search can
return `none`), `maxSynthPendingDepth` (Meta/Basic.lean:630, read at Meta/SynthInstance.lean:1386;
past it a pending instance problem fails), `exponentiation.threshold`
(Util/SafeExponentiation.lean:15; past it `whnf` (Meta/WHNF.lean:1002), `isDefEq` on offsets
(Meta/Offset.lean:39) and simp's `Nat` and `Int` simprocs leave a power unevaluated), `simprocs`
(Meta/Tactic/Simp/Simproc.lean:320; off, simp runs no simproc), the search modes
`backward.synthInstance.canonInstances` (Meta/SynthInstance.lean:35), the seven
`backward.isDefEq` options of Meta/ExprDefEq.lean:16-120 (`lazyProjDelta`, `lazyWhnfCore`,
`respectTransparency`, `respectTransparency.types`, `implicitBump`, `throwOnStuckAfterApp`,
`respectTransparency.instanceSearchTypes`), `backward.dsimp.proofs`
(Meta/Tactic/Simp/Main.lean:21), `backward.dsimp.instances` (Meta/Tactic/Simp/Types.lean:19) and
`backward.dsimp.useDefEqAttr` (Meta/Tactic/Simp/SimpTheorems.lean:40), `smartUnfolding`
(Meta/WHNF.lean:57) and `backward.whnf.reducibleClassField` (Meta/WHNF.lean:807), which `whnf` and
`isDefEq` read through `Lean.OptionFlags` (CoreM.lean:206-219), `tactic.skipAssignedInstances`
(Meta/Tactic/Util.lean:176; simp's rewriting reads it at Meta/Tactic/Simp/Rewrite.lean:59) and
`backward.defeqAttrib.useBackward` (DefEqAttrib.lean:19; read at Meta/Tactic/Simp/Rewrite.lean:110
and :221); and the budgets `maxHeartbeats` (CoreM.lean:30), `synthInstance.maxHeartbeats`
(Meta/SynthInstance.lean:20) and `maxRecDepth` (Util/RecDepth.lean:15), which throw when they run
out. The other options of Lean's `Meta` and `Core` sources print, lint or check a declaration when
it is made (`synthInstance.checkSynthOrder`, `simp.rfl.checkTransparency`), configure the compiler,
`grind`, `sym`, matcher and equation generation (whose equation options are stored at definition
time, Meta/Eqns.lean:38-44) or the elaborator of syntax, none of which a check runs, or add work to
a check: the `debug` options (`debug.simp.check.have`, Meta/Tactic/Simp/Main.lean:27, read at :421;
`debug.tactic.simp.checkDefEqAttr`, Meta/Tactic/Simp/SimpTheorems.lean:46, read at
Meta/Tactic/Simp/Rewrite.lean:227; `debug.synthInstance.checkCacheHits`, Meta/SynthInstance.lean:25,
a second search at each cache hit, :1283) and `pp.all` and `pp.explicit` (read when `check` fails,
Meta/Check.lean:74). These are not pinned, and `defaultOptions` keeps them, so under them a check
does that work and its search can run out where it does not at the defaults. simp's step limit is
its configuration (`maxSteps := 1000`), not an option. -/
def pinnedOptions : List Name :=
  [`maxHeartbeats, `synthInstance.maxHeartbeats, `synthInstance.maxSize, `maxSynthPendingDepth,
    `maxRecDepth, `exponentiation.threshold, `simprocs, `backward.synthInstance.canonInstances,
    `backward.isDefEq.lazyProjDelta, `backward.isDefEq.lazyWhnfCore,
    `backward.isDefEq.respectTransparency, `backward.isDefEq.respectTransparency.types,
    `backward.isDefEq.implicitBump, `backward.isDefEq.throwOnStuckAfterApp,
    `backward.isDefEq.respectTransparency.instanceSearchTypes, `backward.dsimp.proofs,
    `backward.dsimp.instances, `backward.dsimp.useDefEqAttr, `smartUnfolding,
    `backward.whnf.reducibleClassField, `tactic.skipAssignedInstances,
    `backward.defeqAttrib.useBackward]

/-- The options `o` with each option of `pinnedOptions`, `diagnostics`, `profiler` and every
option whose name starts with `trace` removed, so that each reads as its Lean default (an absent
option gives its registered `defValue`). The last three only record and print, but recording costs
heartbeats, so under them a search runs out where it does not at the defaults. Every other option
of `o` is kept as `o` has it: the `debug` options, `pp.all` and `pp.explicit` (`pinnedOptions`),
under which a check does more work and can run out where it does not at the defaults, and any
option that a simproc or an instance reads for itself. An option is removed, not set to its
default: Lean v4.36 validates a cached instance against the raw values of the options its search
read (`validOptionAccesses`, Meta/SynthInstance.lean:935-936), so a search under an option set to
its default value misses every entry that a search with the option unset made, and runs again (in
round 164 the eight lints now in GPUCoreTest/LintJoint7.lean, then at the end of
GPUCoreTest/LintJoint5.lean within one percent of the heartbeat limit, each exceeded it). -/
def defaultOptions (o : Options) : Options := Id.run do
  let mut r : Options := {}
  for (n, v) in o do
    unless pinnedOptions.contains n || n == `diagnostics || n == `profiler ||
        (`trace).isPrefixOf n do
      r := r.insert n v
  return r

open Elab Command in
/-- `x` under `defaultOptions` of the options in scope (each option of `pinnedOptions` at its Lean
default: `maxHeartbeats` `200000`, `synthInstance.maxHeartbeats` `20000`, `synthInstance.maxSize`
`128`, `maxSynthPendingDepth` `1`, `maxRecDepth` `512`, `exponentiation.threshold` `256`, the
Boolean ones at theirs; no `trace` option, `diagnostics` or `profiler`), and the command state's
depth at `maxRecDepth`'s default (restored after), whatever the file or a `set_option … in` sets
for these, so a check's search reads each of them at its default. Every other option keeps the
value in scope (`defaultOptions`): under the `debug` options, `pp.all` or `pp.explicit` a check
does more work, and its search can run out where it does not at the defaults. -/
def withDefaultBudgets {α : Type} (x : CommandElabM α) : CommandElabM α := do
  let d ← modifyGet fun s => (s.maxRecDepth, { s with maxRecDepth := maxRecDepth.defValue })
  try withScope (fun sc => { sc with opts := defaultOptions sc.opts }) x
  finally modify fun s => { s with maxRecDepth := d }

end GPUCore
