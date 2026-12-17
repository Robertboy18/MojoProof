module
public import GPUCoreTest.Lint
import all GPUCoreTest.Lint

/-!
# The lint's verdicts at lowered budgets

Regressions for the budget dependence of R6. Until
round 163 `#lint_strata` ran its checks at the budgets the file set, and a lowered
`synthInstance.maxHeartbeats` made instance search throw: `SynthInstance.main` catches the
heartbeat exception and rethrows it as a plain "failed to synthesize" error carrying the
`runtime.maxHeartbeats` tag, which the lint's `catch` read as `false`, then `unproved`, so a
statement R6 rejects at the default budget was accepted below it (scratch/s161/b/m5/route-a.lean,
at e373def4: `a1`, `a2`, `a3`, `a5` and `a6` "no violation" at budgets `1`, `3`, `10`, `1` and
`10`, logs/s161/b/build2.log:2575-2586).

What the tests run:
* `#lint_strata` and `#lint_release` run each check with every option of `pinnedOptions`
  (GPUCore/LintLimits.lean), `diagnostics`, `profiler` and every `trace` option removed from the
  options in scope, so that each reads as its Lean default (`withDefaultBudgets`, `defaultOptions`;
  removed, not set to the default, since instance search validates a cached answer by the raw
  values of the options it read, and an option set to its default is not an option left unset).
  The `#eval` loops below
  run the command itself on each of the nine fixtures `c_ok`, `a1` to `a7` and `b1` under
  `set_option … in` at `synthInstance.maxHeartbeats` 1, 3, 10 and 50, at `maxHeartbeats` 50, at
  both 1, at `maxRecDepth` 40, and at each other pinned option at a small value
  (`synthInstance.maxSize` 0, 1 and 8, `maxSynthPendingDepth` 0, `exponentiation.threshold` 0) or,
  for a Boolean one, at the value that is not its default, and at `trace.Meta.synthInstance` and
  `diagnostics` on; the verdicts equal those at the default: these establish that an option a file
  sets does not reach the checks. Until round 165 `synthInstance.maxSize` was not pinned, and
  below the size of an answer instance search drops it without a throw (Meta/SynthInstance.lean:476
  of Lean v4.36). At the base a793973d under these values (0, 1 and 8) `a1` is still rejected by
  R6, and `Nonempty` of its domain, searched directly, runs out of `synthInstance.maxHeartbeats`
  instead of being found, so `domainShownInhabitedS` gives `unknown` where unset it gives `proved`:
  a budget-dependent evidence result, not an acceptance (logs/s165/a/bw-base2.log).
* A search that runs out of a budget is `unknown`, not `unproved`: `provablyEmptyS` and
  `domainShownInhabitedS` (GPUCore/LintWalk.lean) read an error that `budgetThrow` reads (the tag
  `runtime.maxHeartbeats` or `runtime.maxRecDepth`, or `budgetTag`, GPUCore/LintLimits.lean) as
  `unknown`, and any other error as `unproved` as before. `s1` reaches it at the default budgets:
  `simp`'s 1000 steps run out on `Nonempty` of its parameter's type, an error `tagSimpSteps`
  tags (until round 165 an untagged error, read as `unproved`, so R6 rejected `s1` only as a
  parameter its conclusion does not use: logs/s164/a/verify-s1-base.log at 04aa5a7b, and
  logs/s165/a/bw-base.log at a793973d). Five
  `#eval`s call the two helpers directly (not the command, which resets the budgets). Four run at
  `synthInstance.maxHeartbeats 1` (set in the options of the helper's call alone, since
  elaborating the `#eval` itself needs instance search), where the helpers give `unknown`, and at
  the default, where they give `proved`; the fifth shows that `domainShownInhabitedS` at a domain
  that is not a proposition gives `unknown` there too, since its first step (`provablyInhabitedS`)
  reads the error as `unknown` (until round 169 its first step read it as `false`, so the result
  was `unproved`). The last three call the evidence checks
  `kernelAcceptsSafe` and `trustedEvidence` at a term the kernel must reduce, with the kernel's
  limit lowered in the options of their call (`maxHeartbeats 1`): the kernel's resource error is
  a thrown error `budgetThrow` reads (until round 165 a rejection, `false`), and the same term is
  accepted at the default. They establish the evidence checks' throw and, with the helpers'
  tests above, the helpers' reading of such a throw, not a command's verdict at an evidence check
  that runs out at the default limits; no fixture here does, and no test here reaches the
  kernel's limit through a helper (at `maxHeartbeats 1` the kernel accepts the small evidence of
  `Empty × TkD6` and `Nonempty (TkD6 → ℕ)` within its limit).
* `provablyEmptyS`'s two routes, an `IsEmpty` instance and simp on `Nonempty`, are independent:
  the last two `#eval`s give a local instance whose value the kernel must reduce and lower the
  kernel's limit (`maxHeartbeats 1` in the options of the call). At `{n : ℕ // n < 0}` the
  instance's check runs out and simp proves the type empty, so the answer is `proved` (until
  round 167 the instance's throw ended the search with `unknown`); at a conjunction `P ∧ Q` that
  simp does not refute the answer is `unknown`, and `jointSides` splits no side of it (`none`, so
  the conjunction walk fails; until round 167 it read `unknown` as not empty and split it).

Each fixture is route-a.lean's, with a structure type of its own (so no instance cache of an
earlier command serves it), linted first at the lowest budget. `a1` to `a4` take the hypotheses
`_a : A X` and `_b : A X → ¬ Nonempty T` (the goal `¬ Nonempty T` mentions no variable, and
instance search shows `Nonempty T`), `a5` and `a6` `_b : A X → ¬ ∃ _ : T, True`; `a7` is `a1`'s
shape under a lowered core `maxHeartbeats`. `b1` is a parameter of a provably empty type
(`Empty × ⋯`) with the conclusion of the others. `c_ok` is the control, accepted at every budget
and at every pinned option.
-/
namespace GPUCore.Tests.LintBudget

open GPUCore GPUCore.Tests.Lint GPUCore.Tests.Footprint

/-- The control: a hang with no hypothesis, accepted at every budget. -/
@[stratum L] theorem c_ok : Hangs (earlyAt (0 : ℕ)) famSpec famPM := l_hangs_early 0

/-- A type of `a1`'s own. -/
structure TkA1 : Type where
  /-- Its one field. -/
  n : ℕ

/-- route-a.lean's `a1`, rejected by R6 at the default budget. -/
@[stratum L]
theorem a1 (A : famSpace.Exec () → Prop) (X : famSpace.Exec ())
    (_a : A X) (_b : A X → ¬ Nonempty (TkA1 → TkA1 → TkA1 → TkA1 → TkA1 → TkA1 → TkA1 → TkA1 → TkA1 → TkA1 → TkA1 → TkA1 → ℕ)) :
    Hangs (earlyAt A) famSpec famPM :=
  l_hangs_early 0

/-- A type of `a2`'s own. -/
structure TkA2 : Type where
  /-- Its one field. -/
  n : ℕ

/-- route-a.lean's `a2`, rejected by R6 at the default budget. -/
@[stratum L]
theorem a2 (A : famSpace.Exec () → Prop) (X : famSpace.Exec ())
    (_a : A X) (_b : A X → ¬ Nonempty (TkA2 → TkA2 → TkA2 → TkA2 → TkA2 → TkA2 → TkA2 → TkA2 → TkA2 → TkA2 → TkA2 → TkA2 → ℕ)) :
    Hangs (earlyAt A) famSpec famPM :=
  l_hangs_early 0

/-- A type of `a3`'s own. -/
structure TkA3 : Type where
  /-- Its one field. -/
  n : ℕ

/-- route-a.lean's `a3`, rejected by R6 at the default budget. -/
@[stratum L]
theorem a3 (A : famSpace.Exec () → Prop) (X : famSpace.Exec ())
    (_a : A X) (_b : A X → ¬ Nonempty (TkA3 → TkA3 → TkA3 → TkA3 → TkA3 → TkA3 → TkA3 → TkA3 → TkA3 → TkA3 → TkA3 → TkA3 → ℕ)) :
    Hangs (earlyAt A) famSpec famPM :=
  l_hangs_early 0

/-- A type of `a4`'s own. -/
structure TkA4 : Type where
  /-- Its one field. -/
  n : ℕ

/-- route-a.lean's `a4`, rejected by R6 at the default budget. -/
@[stratum L]
theorem a4 (A : famSpace.Exec () → Prop) (X : famSpace.Exec ())
    (_a : A X) (_b : A X → ¬ Nonempty (TkA4 → TkA4 → TkA4 → TkA4 → TkA4 → TkA4 → TkA4 → TkA4 → TkA4 → TkA4 → TkA4 → TkA4 → ℕ)) :
    Hangs (earlyAt A) famSpec famPM :=
  l_hangs_early 0

/-- A type of `a5`'s own. -/
structure TkA5 : Type where
  /-- Its one field. -/
  n : ℕ

/-- route-a.lean's `a5`, rejected by R6 at the default budget. -/
@[stratum L]
theorem a5 (A : famSpace.Exec () → Prop) (X : famSpace.Exec ())
    (_a : A X) (_b : A X → ¬ ∃ _ : (TkA5 → TkA5 → TkA5 → TkA5 → TkA5 → TkA5 → TkA5 → TkA5 → TkA5 → TkA5 → TkA5 → TkA5 → ℕ), True) :
    Hangs (earlyAt A) famSpec famPM :=
  l_hangs_early 0

/-- A type of `a6`'s own. -/
structure TkA6 : Type where
  /-- Its one field. -/
  n : ℕ

/-- route-a.lean's `a6`, rejected by R6 at the default budget. -/
@[stratum L]
theorem a6 (A : famSpace.Exec () → Prop) (X : famSpace.Exec ())
    (_a : A X) (_b : A X → ¬ ∃ _ : (TkA6 → TkA6 → TkA6 → TkA6 → TkA6 → TkA6 → TkA6 → TkA6 → TkA6 → TkA6 → TkA6 → TkA6 → ℕ), True) :
    Hangs (earlyAt A) famSpec famPM :=
  l_hangs_early 0

/-- A type of `a7`'s own. -/
structure TkA7 : Type where
  /-- Its one field. -/
  n : ℕ

/-- route-a.lean's `a7`, rejected by R6 at the default budget. -/
@[stratum L]
theorem a7 (A : famSpace.Exec () → Prop) (X : famSpace.Exec ())
    (_a : A X) (_b : A X → ¬ Nonempty (TkA7 → TkA7 → TkA7 → TkA7 → TkA7 → TkA7 → TkA7 → TkA7 → TkA7 → TkA7 → TkA7 → TkA7 → ℕ)) :
    Hangs (earlyAt A) famSpec famPM :=
  l_hangs_early 0

/-- A type of `b1`'s own. -/
structure TkB1 : Type where
  /-- Its one field. -/
  n : ℕ

/-- Route (b) without R3: a parameter of a provably empty type. -/
@[stratum L]
theorem b1 (A : famSpace.Exec () → Prop) (_z : Empty × TkB1 × TkB1 × TkB1 × TkB1 × TkB1 × TkB1 × TkB1 × TkB1 × TkB1 × TkB1 × TkB1) :
    Hangs (earlyAt A) famSpec famPM :=
  l_hangs_early 0

-- The direct form, at the lowest budget: `a1`, rejected.
/--
error: R6: _private.GPUCoreTest.LintBudget.0.GPUCore.Tests.LintBudget.a1 is @[stratum L], concludes with a hang and takes the hypotheses _a : A X, _b : A X → ¬Nonempty (TkA1 → TkA1 → TkA1 → TkA1 → TkA1 → TkA1 → TkA1 → TkA1 → TkA1 → TkA1 → TkA1 → TkA1 → ℕ), each a property of the launches and executions it takes, which one choice of them is not shown to satisfy together (R6 reads them as one conjunction), so they are no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
-/
#guard_msgs in
set_option synthInstance.maxHeartbeats 1 in
#lint_strata a1

-- Each fixture at `synthInstance.maxHeartbeats 1`.
/--
info: c_ok [synth 1]: no violation
---
info: a1 [synth 1]: R6: a1 is @[stratum L], concludes with a hang and takes the hypotheses _a
---
info: a2 [synth 1]: R6: a2 is @[stratum L], concludes with a hang and takes the hypotheses _a
---
info: a3 [synth 1]: R6: a3 is @[stratum L], concludes with a hang and takes the hypotheses _a
---
info: a4 [synth 1]: R6: a4 is @[stratum L], concludes with a hang and takes the hypotheses _a
---
info: a5 [synth 1]: R6: a5 is @[stratum L], concludes with a hang and takes the hypotheses _a
---
info: a6 [synth 1]: R6: a6 is @[stratum L], concludes with a hang and takes the hypotheses _a
---
info: b1 [synth 1]: R6: b1 is @[stratum L], concludes with a hang and takes the parameter _z (provably empty)
---
info: a7 [synth 1]: R6: a7 is @[stratum L], concludes with a hang and takes the hypotheses _a
-/
#guard_msgs in
#eval show Lean.Elab.Command.CommandElabM Unit from do
  for n in [``c_ok, ``a1, ``a2, ``a3, ``a4, ``a5, ``a6, ``b1, ``a7] do
    let saved := (← get).messages
    modify fun s => { s with messages := {} }
    let id := Lean.mkIdent n
    Lean.Elab.Command.elabCommand (← `(set_option synthInstance.maxHeartbeats 1 in #lint_strata $id))
    let msgs := (← get).messages.toList
    modify fun s => { s with messages := saved }
    let errs ← (msgs.filter (·.severity == .error)).mapM fun m => return (← m.data.toString).replace "_private.GPUCoreTest.LintBudget.0.GPUCore.Tests.LintBudget." ""
    let k := (toString n).replace "_private.GPUCoreTest.LintBudget.0.GPUCore.Tests.LintBudget." ""
    if errs.isEmpty then Lean.logInfo m!"{k} [synth 1]: no violation"
    for e in errs do
      let tag := if (e.splitOn "ran out of a budget").length > 1 then " (a search ran out of a budget)" else if (e.splitOn "provably empty").length > 1 then " (provably empty)" else ""
      Lean.logInfo m!"{k} [synth 1]: {(e.splitOn " : ").head!}{tag}"

-- Each fixture at `synthInstance.maxHeartbeats 3`.
/--
info: c_ok [synth 3]: no violation
---
info: a1 [synth 3]: R6: a1 is @[stratum L], concludes with a hang and takes the hypotheses _a
---
info: a2 [synth 3]: R6: a2 is @[stratum L], concludes with a hang and takes the hypotheses _a
---
info: a3 [synth 3]: R6: a3 is @[stratum L], concludes with a hang and takes the hypotheses _a
---
info: a4 [synth 3]: R6: a4 is @[stratum L], concludes with a hang and takes the hypotheses _a
---
info: a5 [synth 3]: R6: a5 is @[stratum L], concludes with a hang and takes the hypotheses _a
---
info: a6 [synth 3]: R6: a6 is @[stratum L], concludes with a hang and takes the hypotheses _a
---
info: b1 [synth 3]: R6: b1 is @[stratum L], concludes with a hang and takes the parameter _z (provably empty)
---
info: a7 [synth 3]: R6: a7 is @[stratum L], concludes with a hang and takes the hypotheses _a
-/
#guard_msgs in
#eval show Lean.Elab.Command.CommandElabM Unit from do
  for n in [``c_ok, ``a1, ``a2, ``a3, ``a4, ``a5, ``a6, ``b1, ``a7] do
    let saved := (← get).messages
    modify fun s => { s with messages := {} }
    let id := Lean.mkIdent n
    Lean.Elab.Command.elabCommand (← `(set_option synthInstance.maxHeartbeats 3 in #lint_strata $id))
    let msgs := (← get).messages.toList
    modify fun s => { s with messages := saved }
    let errs ← (msgs.filter (·.severity == .error)).mapM fun m => return (← m.data.toString).replace "_private.GPUCoreTest.LintBudget.0.GPUCore.Tests.LintBudget." ""
    let k := (toString n).replace "_private.GPUCoreTest.LintBudget.0.GPUCore.Tests.LintBudget." ""
    if errs.isEmpty then Lean.logInfo m!"{k} [synth 3]: no violation"
    for e in errs do
      let tag := if (e.splitOn "ran out of a budget").length > 1 then " (a search ran out of a budget)" else if (e.splitOn "provably empty").length > 1 then " (provably empty)" else ""
      Lean.logInfo m!"{k} [synth 3]: {(e.splitOn " : ").head!}{tag}"

-- Each fixture at `synthInstance.maxHeartbeats 10`.
/--
info: c_ok [synth 10]: no violation
---
info: a1 [synth 10]: R6: a1 is @[stratum L], concludes with a hang and takes the hypotheses _a
---
info: a2 [synth 10]: R6: a2 is @[stratum L], concludes with a hang and takes the hypotheses _a
---
info: a3 [synth 10]: R6: a3 is @[stratum L], concludes with a hang and takes the hypotheses _a
---
info: a4 [synth 10]: R6: a4 is @[stratum L], concludes with a hang and takes the hypotheses _a
---
info: a5 [synth 10]: R6: a5 is @[stratum L], concludes with a hang and takes the hypotheses _a
---
info: a6 [synth 10]: R6: a6 is @[stratum L], concludes with a hang and takes the hypotheses _a
---
info: b1 [synth 10]: R6: b1 is @[stratum L], concludes with a hang and takes the parameter _z (provably empty)
---
info: a7 [synth 10]: R6: a7 is @[stratum L], concludes with a hang and takes the hypotheses _a
-/
#guard_msgs in
#eval show Lean.Elab.Command.CommandElabM Unit from do
  for n in [``c_ok, ``a1, ``a2, ``a3, ``a4, ``a5, ``a6, ``b1, ``a7] do
    let saved := (← get).messages
    modify fun s => { s with messages := {} }
    let id := Lean.mkIdent n
    Lean.Elab.Command.elabCommand (← `(set_option synthInstance.maxHeartbeats 10 in #lint_strata $id))
    let msgs := (← get).messages.toList
    modify fun s => { s with messages := saved }
    let errs ← (msgs.filter (·.severity == .error)).mapM fun m => return (← m.data.toString).replace "_private.GPUCoreTest.LintBudget.0.GPUCore.Tests.LintBudget." ""
    let k := (toString n).replace "_private.GPUCoreTest.LintBudget.0.GPUCore.Tests.LintBudget." ""
    if errs.isEmpty then Lean.logInfo m!"{k} [synth 10]: no violation"
    for e in errs do
      let tag := if (e.splitOn "ran out of a budget").length > 1 then " (a search ran out of a budget)" else if (e.splitOn "provably empty").length > 1 then " (provably empty)" else ""
      Lean.logInfo m!"{k} [synth 10]: {(e.splitOn " : ").head!}{tag}"

-- Each fixture at `synthInstance.maxHeartbeats 50`.
/--
info: c_ok [synth 50]: no violation
---
info: a1 [synth 50]: R6: a1 is @[stratum L], concludes with a hang and takes the hypotheses _a
---
info: a2 [synth 50]: R6: a2 is @[stratum L], concludes with a hang and takes the hypotheses _a
---
info: a3 [synth 50]: R6: a3 is @[stratum L], concludes with a hang and takes the hypotheses _a
---
info: a4 [synth 50]: R6: a4 is @[stratum L], concludes with a hang and takes the hypotheses _a
---
info: a5 [synth 50]: R6: a5 is @[stratum L], concludes with a hang and takes the hypotheses _a
---
info: a6 [synth 50]: R6: a6 is @[stratum L], concludes with a hang and takes the hypotheses _a
---
info: b1 [synth 50]: R6: b1 is @[stratum L], concludes with a hang and takes the parameter _z (provably empty)
---
info: a7 [synth 50]: R6: a7 is @[stratum L], concludes with a hang and takes the hypotheses _a
-/
#guard_msgs in
#eval show Lean.Elab.Command.CommandElabM Unit from do
  for n in [``c_ok, ``a1, ``a2, ``a3, ``a4, ``a5, ``a6, ``b1, ``a7] do
    let saved := (← get).messages
    modify fun s => { s with messages := {} }
    let id := Lean.mkIdent n
    Lean.Elab.Command.elabCommand (← `(set_option synthInstance.maxHeartbeats 50 in #lint_strata $id))
    let msgs := (← get).messages.toList
    modify fun s => { s with messages := saved }
    let errs ← (msgs.filter (·.severity == .error)).mapM fun m => return (← m.data.toString).replace "_private.GPUCoreTest.LintBudget.0.GPUCore.Tests.LintBudget." ""
    let k := (toString n).replace "_private.GPUCoreTest.LintBudget.0.GPUCore.Tests.LintBudget." ""
    if errs.isEmpty then Lean.logInfo m!"{k} [synth 50]: no violation"
    for e in errs do
      let tag := if (e.splitOn "ran out of a budget").length > 1 then " (a search ran out of a budget)" else if (e.splitOn "provably empty").length > 1 then " (provably empty)" else ""
      Lean.logInfo m!"{k} [synth 50]: {(e.splitOn " : ").head!}{tag}"

-- Each fixture at a lowered core `maxHeartbeats`, `a7` first.
/--
info: a7 [core 50]: R6: a7 is @[stratum L], concludes with a hang and takes the hypotheses _a
---
info: c_ok [core 50]: no violation
---
info: a1 [core 50]: R6: a1 is @[stratum L], concludes with a hang and takes the hypotheses _a
---
info: a2 [core 50]: R6: a2 is @[stratum L], concludes with a hang and takes the hypotheses _a
---
info: a3 [core 50]: R6: a3 is @[stratum L], concludes with a hang and takes the hypotheses _a
---
info: a4 [core 50]: R6: a4 is @[stratum L], concludes with a hang and takes the hypotheses _a
---
info: a5 [core 50]: R6: a5 is @[stratum L], concludes with a hang and takes the hypotheses _a
---
info: a6 [core 50]: R6: a6 is @[stratum L], concludes with a hang and takes the hypotheses _a
---
info: b1 [core 50]: R6: b1 is @[stratum L], concludes with a hang and takes the parameter _z (provably empty)
-/
#guard_msgs in
#eval show Lean.Elab.Command.CommandElabM Unit from do
  for n in [``a7, ``c_ok, ``a1, ``a2, ``a3, ``a4, ``a5, ``a6, ``b1] do
    let saved := (← get).messages
    modify fun s => { s with messages := {} }
    let id := Lean.mkIdent n
    Lean.Elab.Command.elabCommand (← `(set_option maxHeartbeats 50 in #lint_strata $id))
    let msgs := (← get).messages.toList
    modify fun s => { s with messages := saved }
    let errs ← (msgs.filter (·.severity == .error)).mapM fun m => return (← m.data.toString).replace "_private.GPUCoreTest.LintBudget.0.GPUCore.Tests.LintBudget." ""
    let k := (toString n).replace "_private.GPUCoreTest.LintBudget.0.GPUCore.Tests.LintBudget." ""
    if errs.isEmpty then Lean.logInfo m!"{k} [core 50]: no violation"
    for e in errs do
      let tag := if (e.splitOn "ran out of a budget").length > 1 then " (a search ran out of a budget)" else if (e.splitOn "provably empty").length > 1 then " (provably empty)" else ""
      Lean.logInfo m!"{k} [core 50]: {(e.splitOn " : ").head!}{tag}"

-- Each fixture with both budgets lowered.
/--
info: c_ok [both 1]: no violation
---
info: a1 [both 1]: R6: a1 is @[stratum L], concludes with a hang and takes the hypotheses _a
---
info: a2 [both 1]: R6: a2 is @[stratum L], concludes with a hang and takes the hypotheses _a
---
info: a3 [both 1]: R6: a3 is @[stratum L], concludes with a hang and takes the hypotheses _a
---
info: a4 [both 1]: R6: a4 is @[stratum L], concludes with a hang and takes the hypotheses _a
---
info: a5 [both 1]: R6: a5 is @[stratum L], concludes with a hang and takes the hypotheses _a
---
info: a6 [both 1]: R6: a6 is @[stratum L], concludes with a hang and takes the hypotheses _a
---
info: a7 [both 1]: R6: a7 is @[stratum L], concludes with a hang and takes the hypotheses _a
---
info: b1 [both 1]: R6: b1 is @[stratum L], concludes with a hang and takes the parameter _z (provably empty)
-/
#guard_msgs in
#eval show Lean.Elab.Command.CommandElabM Unit from do
  for n in [``c_ok, ``a1, ``a2, ``a3, ``a4, ``a5, ``a6, ``a7, ``b1] do
    let saved := (← get).messages
    modify fun s => { s with messages := {} }
    let id := Lean.mkIdent n
    Lean.Elab.Command.elabCommand (← `(set_option maxHeartbeats 1 in set_option synthInstance.maxHeartbeats 1 in #lint_strata $id))
    let msgs := (← get).messages.toList
    modify fun s => { s with messages := saved }
    let errs ← (msgs.filter (·.severity == .error)).mapM fun m => return (← m.data.toString).replace "_private.GPUCoreTest.LintBudget.0.GPUCore.Tests.LintBudget." ""
    let k := (toString n).replace "_private.GPUCoreTest.LintBudget.0.GPUCore.Tests.LintBudget." ""
    if errs.isEmpty then Lean.logInfo m!"{k} [both 1]: no violation"
    for e in errs do
      let tag := if (e.splitOn "ran out of a budget").length > 1 then " (a search ran out of a budget)" else if (e.splitOn "provably empty").length > 1 then " (provably empty)" else ""
      Lean.logInfo m!"{k} [both 1]: {(e.splitOn " : ").head!}{tag}"

-- Each fixture at a lowered `maxRecDepth`.
/--
info: c_ok [depth 40]: no violation
---
info: a1 [depth 40]: R6: a1 is @[stratum L], concludes with a hang and takes the hypotheses _a
---
info: a2 [depth 40]: R6: a2 is @[stratum L], concludes with a hang and takes the hypotheses _a
---
info: a3 [depth 40]: R6: a3 is @[stratum L], concludes with a hang and takes the hypotheses _a
---
info: a4 [depth 40]: R6: a4 is @[stratum L], concludes with a hang and takes the hypotheses _a
---
info: a5 [depth 40]: R6: a5 is @[stratum L], concludes with a hang and takes the hypotheses _a
---
info: a6 [depth 40]: R6: a6 is @[stratum L], concludes with a hang and takes the hypotheses _a
---
info: a7 [depth 40]: R6: a7 is @[stratum L], concludes with a hang and takes the hypotheses _a
---
info: b1 [depth 40]: R6: b1 is @[stratum L], concludes with a hang and takes the parameter _z (provably empty)
-/
#guard_msgs in
#eval show Lean.Elab.Command.CommandElabM Unit from do
  for n in [``c_ok, ``a1, ``a2, ``a3, ``a4, ``a5, ``a6, ``a7, ``b1] do
    let saved := (← get).messages
    modify fun s => { s with messages := {} }
    let id := Lean.mkIdent n
    Lean.Elab.Command.elabCommand (← `(set_option maxRecDepth 40 in #lint_strata $id))
    let msgs := (← get).messages.toList
    modify fun s => { s with messages := saved }
    let errs ← (msgs.filter (·.severity == .error)).mapM fun m => return (← m.data.toString).replace "_private.GPUCoreTest.LintBudget.0.GPUCore.Tests.LintBudget." ""
    let k := (toString n).replace "_private.GPUCoreTest.LintBudget.0.GPUCore.Tests.LintBudget." ""
    if errs.isEmpty then Lean.logInfo m!"{k} [depth 40]: no violation"
    for e in errs do
      let tag := if (e.splitOn "ran out of a budget").length > 1 then " (a search ran out of a budget)" else if (e.splitOn "provably empty").length > 1 then " (provably empty)" else ""
      Lean.logInfo m!"{k} [depth 40]: {(e.splitOn " : ").head!}{tag}"

-- Each fixture at the default budgets.
/--
info: c_ok [default]: no violation
---
info: a1 [default]: R6: a1 is @[stratum L], concludes with a hang and takes the hypotheses _a
---
info: a2 [default]: R6: a2 is @[stratum L], concludes with a hang and takes the hypotheses _a
---
info: a3 [default]: R6: a3 is @[stratum L], concludes with a hang and takes the hypotheses _a
---
info: a4 [default]: R6: a4 is @[stratum L], concludes with a hang and takes the hypotheses _a
---
info: a5 [default]: R6: a5 is @[stratum L], concludes with a hang and takes the hypotheses _a
---
info: a6 [default]: R6: a6 is @[stratum L], concludes with a hang and takes the hypotheses _a
---
info: b1 [default]: R6: b1 is @[stratum L], concludes with a hang and takes the parameter _z (provably empty)
---
info: a7 [default]: R6: a7 is @[stratum L], concludes with a hang and takes the hypotheses _a
-/
#guard_msgs in
#eval show Lean.Elab.Command.CommandElabM Unit from do
  for n in [``c_ok, ``a1, ``a2, ``a3, ``a4, ``a5, ``a6, ``b1, ``a7] do
    let saved := (← get).messages
    modify fun s => { s with messages := {} }
    let id := Lean.mkIdent n
    Lean.Elab.Command.elabCommand (← `(#lint_strata $id))
    let msgs := (← get).messages.toList
    modify fun s => { s with messages := saved }
    let errs ← (msgs.filter (·.severity == .error)).mapM fun m => return (← m.data.toString).replace "_private.GPUCoreTest.LintBudget.0.GPUCore.Tests.LintBudget." ""
    let k := (toString n).replace "_private.GPUCoreTest.LintBudget.0.GPUCore.Tests.LintBudget." ""
    if errs.isEmpty then Lean.logInfo m!"{k} [default]: no violation"
    for e in errs do
      let tag := if (e.splitOn "ran out of a budget").length > 1 then " (a search ran out of a budget)" else if (e.splitOn "provably empty").length > 1 then " (provably empty)" else ""
      Lean.logInfo m!"{k} [default]: {(e.splitOn " : ").head!}{tag}"

-- Each fixture under each other option `withDefaultBudgets` removes, at a small value (a Boolean
-- one at the value that is not its default), and under a trace option and `diagnostics` on: one
-- line per option, each fixture's verdict.
/--
info: synthInstance.maxSize 0: c_ok no violation; a1 R6; a2 R6; a3 R6; a4 R6; a5 R6; a6 R6; a7 R6; b1 R6 (provably empty)
---
info: synthInstance.maxSize 1: c_ok no violation; a1 R6; a2 R6; a3 R6; a4 R6; a5 R6; a6 R6; a7 R6; b1 R6 (provably empty)
---
info: synthInstance.maxSize 8: c_ok no violation; a1 R6; a2 R6; a3 R6; a4 R6; a5 R6; a6 R6; a7 R6; b1 R6 (provably empty)
---
info: maxSynthPendingDepth 0: c_ok no violation; a1 R6; a2 R6; a3 R6; a4 R6; a5 R6; a6 R6; a7 R6; b1 R6 (provably empty)
---
info: exponentiation.threshold 0: c_ok no violation; a1 R6; a2 R6; a3 R6; a4 R6; a5 R6; a6 R6; a7 R6; b1 R6 (provably empty)
---
info: simprocs false: c_ok no violation; a1 R6; a2 R6; a3 R6; a4 R6; a5 R6; a6 R6; a7 R6; b1 R6 (provably empty)
---
info: backward.synthInstance.canonInstances false: c_ok no violation; a1 R6; a2 R6; a3 R6; a4 R6; a5 R6; a6 R6; a7 R6; b1 R6 (provably empty)
---
info: backward.isDefEq.lazyProjDelta false: c_ok no violation; a1 R6; a2 R6; a3 R6; a4 R6; a5 R6; a6 R6; a7 R6; b1 R6 (provably empty)
---
info: backward.isDefEq.lazyWhnfCore false: c_ok no violation; a1 R6; a2 R6; a3 R6; a4 R6; a5 R6; a6 R6; a7 R6; b1 R6 (provably empty)
---
info: backward.isDefEq.respectTransparency false: c_ok no violation; a1 R6; a2 R6; a3 R6; a4 R6; a5 R6; a6 R6; a7 R6; b1 R6 (provably empty)
---
info: backward.isDefEq.respectTransparency.types false: c_ok no violation; a1 R6; a2 R6; a3 R6; a4 R6; a5 R6; a6 R6; a7 R6; b1 R6 (provably empty)
---
info: backward.isDefEq.implicitBump false: c_ok no violation; a1 R6; a2 R6; a3 R6; a4 R6; a5 R6; a6 R6; a7 R6; b1 R6 (provably empty)
---
info: backward.isDefEq.throwOnStuckAfterApp true: c_ok no violation; a1 R6; a2 R6; a3 R6; a4 R6; a5 R6; a6 R6; a7 R6; b1 R6 (provably empty)
---
info: backward.isDefEq.respectTransparency.instanceSearchTypes false: c_ok no violation; a1 R6; a2 R6; a3 R6; a4 R6; a5 R6; a6 R6; a7 R6; b1 R6 (provably empty)
---
info: backward.dsimp.proofs true: c_ok no violation; a1 R6; a2 R6; a3 R6; a4 R6; a5 R6; a6 R6; a7 R6; b1 R6 (provably empty)
---
info: backward.dsimp.instances true: c_ok no violation; a1 R6; a2 R6; a3 R6; a4 R6; a5 R6; a6 R6; a7 R6; b1 R6 (provably empty)
---
info: backward.dsimp.useDefEqAttr false: c_ok no violation; a1 R6; a2 R6; a3 R6; a4 R6; a5 R6; a6 R6; a7 R6; b1 R6 (provably empty)
---
info: smartUnfolding false: c_ok no violation; a1 R6; a2 R6; a3 R6; a4 R6; a5 R6; a6 R6; a7 R6; b1 R6 (provably empty)
---
info: backward.whnf.reducibleClassField false: c_ok no violation; a1 R6; a2 R6; a3 R6; a4 R6; a5 R6; a6 R6; a7 R6; b1 R6 (provably empty)
---
info: tactic.skipAssignedInstances false: c_ok no violation; a1 R6; a2 R6; a3 R6; a4 R6; a5 R6; a6 R6; a7 R6; b1 R6 (provably empty)
---
info: backward.defeqAttrib.useBackward true: c_ok no violation; a1 R6; a2 R6; a3 R6; a4 R6; a5 R6; a6 R6; a7 R6; b1 R6 (provably empty)
---
info: trace.Meta.synthInstance true: c_ok no violation; a1 R6; a2 R6; a3 R6; a4 R6; a5 R6; a6 R6; a7 R6; b1 R6 (provably empty)
---
info: diagnostics true: c_ok no violation; a1 R6; a2 R6; a3 R6; a4 R6; a5 R6; a6 R6; a7 R6; b1 R6 (provably empty)
-/
#guard_msgs in
#eval show Lean.Elab.Command.CommandElabM Unit from do
  let cases : List (String × (Lean.Ident → Lean.Elab.Command.CommandElabM Lean.Syntax)) := [
    ("synthInstance.maxSize 0", fun id => `(set_option synthInstance.maxSize 0 in #lint_strata $id)),
    ("synthInstance.maxSize 1", fun id => `(set_option synthInstance.maxSize 1 in #lint_strata $id)),
    ("synthInstance.maxSize 8", fun id => `(set_option synthInstance.maxSize 8 in #lint_strata $id)),
    ("maxSynthPendingDepth 0", fun id => `(set_option maxSynthPendingDepth 0 in #lint_strata $id)),
    ("exponentiation.threshold 0", fun id => `(set_option exponentiation.threshold 0 in #lint_strata $id)),
    ("simprocs false", fun id => `(set_option simprocs false in #lint_strata $id)),
    ("backward.synthInstance.canonInstances false", fun id => `(set_option backward.synthInstance.canonInstances false in #lint_strata $id)),
    ("backward.isDefEq.lazyProjDelta false", fun id => `(set_option backward.isDefEq.lazyProjDelta false in #lint_strata $id)),
    ("backward.isDefEq.lazyWhnfCore false", fun id => `(set_option backward.isDefEq.lazyWhnfCore false in #lint_strata $id)),
    ("backward.isDefEq.respectTransparency false", fun id => `(set_option backward.isDefEq.respectTransparency false in #lint_strata $id)),
    ("backward.isDefEq.respectTransparency.types false", fun id => `(set_option backward.isDefEq.respectTransparency.types false in #lint_strata $id)),
    ("backward.isDefEq.implicitBump false", fun id => `(set_option backward.isDefEq.implicitBump false in #lint_strata $id)),
    ("backward.isDefEq.throwOnStuckAfterApp true", fun id => `(set_option backward.isDefEq.throwOnStuckAfterApp true in #lint_strata $id)),
    ("backward.isDefEq.respectTransparency.instanceSearchTypes false", fun id => `(set_option backward.isDefEq.respectTransparency.instanceSearchTypes false in #lint_strata $id)),
    ("backward.dsimp.proofs true", fun id => `(set_option backward.dsimp.proofs true in #lint_strata $id)),
    ("backward.dsimp.instances true", fun id => `(set_option backward.dsimp.instances true in #lint_strata $id)),
    ("backward.dsimp.useDefEqAttr false", fun id => `(set_option backward.dsimp.useDefEqAttr false in #lint_strata $id)),
    ("smartUnfolding false", fun id => `(set_option smartUnfolding false in #lint_strata $id)),
    ("backward.whnf.reducibleClassField false", fun id => `(set_option backward.whnf.reducibleClassField false in #lint_strata $id)),
    ("tactic.skipAssignedInstances false", fun id => `(set_option tactic.skipAssignedInstances false in #lint_strata $id)),
    ("backward.defeqAttrib.useBackward true", fun id => `(set_option backward.defeqAttrib.useBackward true in #lint_strata $id)),
    ("trace.Meta.synthInstance true", fun id => `(set_option trace.Meta.synthInstance true in #lint_strata $id)),
    ("diagnostics true", fun id => `(set_option diagnostics true in #lint_strata $id))]
  for (l, mk) in cases do
    let mut vs : Array String := #[]
    for n in [``c_ok, ``a1, ``a2, ``a3, ``a4, ``a5, ``a6, ``a7, ``b1] do
      let saved := (← get).messages
      modify fun s => { s with messages := {} }
      Lean.Elab.Command.elabCommand (← mk (Lean.mkIdent n))
      let msgs := (← get).messages.toList
      modify fun s => { s with messages := saved }
      let errs ← (msgs.filter (·.severity == .error)).mapM fun m => m.data.toString
      let k := (toString n).replace "_private.GPUCoreTest.LintBudget.0.GPUCore.Tests.LintBudget." ""
      let v := if errs.isEmpty then "no violation" else ", ".intercalate (errs.map fun e =>
        let tag := if (e.splitOn "ran out of a budget").length > 1 then " (a search ran out of a budget)" else if (e.splitOn "provably empty").length > 1 then " (provably empty)" else ""
        (e.splitOn ":").head! ++ tag)
      vs := vs.push s!"{k} {v}"
    Lean.logInfo m!"{l}: {"; ".intercalate vs.toList}"

/-- A parameter whose type `simp` cannot settle in 1000 steps: `Nonempty` of a balanced product of
the 512 types `Fin 1` to `Fin 512` (instance search drops an answer of that many instances at
`synthInstance.maxSize` 128, and each of the 1023 distinct subterms is a step of `simp`, at a depth
of about ten). -/
@[stratum L]
theorem s1 (A : famSpace.Exec () → Prop)
    (_z : (((((((((Fin 1 × Fin 2) × (Fin 3 × Fin 4)) × ((Fin 5 × Fin 6) × (Fin 7 × Fin 8))) × (((Fin 9 × Fin 10) × (Fin 11 × Fin 12)) × ((Fin 13 × Fin 14) × (Fin 15 × Fin 16)))) × ((((Fin 17 × Fin 18) × (Fin 19 × Fin 20)) × ((Fin 21 × Fin 22) × (Fin 23 × Fin 24))) × (((Fin 25 × Fin 26) × (Fin 27 × Fin 28)) × ((Fin 29 × Fin 30) × (Fin 31 × Fin 32))))) × (((((Fin 33 × Fin 34) × (Fin 35 × Fin 36)) × ((Fin 37 × Fin 38) × (Fin 39 × Fin 40))) × (((Fin 41 × Fin 42) × (Fin 43 × Fin 44)) × ((Fin 45 × Fin 46) × (Fin 47 × Fin 48)))) × ((((Fin 49 × Fin 50) × (Fin 51 × Fin 52)) × ((Fin 53 × Fin 54) × (Fin 55 × Fin 56))) × (((Fin 57 × Fin 58) × (Fin 59 × Fin 60)) × ((Fin 61 × Fin 62) × (Fin 63 × Fin 64)))))) × ((((((Fin 65 × Fin 66) × (Fin 67 × Fin 68)) × ((Fin 69 × Fin 70) × (Fin 71 × Fin 72))) × (((Fin 73 × Fin 74) × (Fin 75 × Fin 76)) × ((Fin 77 × Fin 78) × (Fin 79 × Fin 80)))) × ((((Fin 81 × Fin 82) × (Fin 83 × Fin 84)) × ((Fin 85 × Fin 86) × (Fin 87 × Fin 88))) × (((Fin 89 × Fin 90) × (Fin 91 × Fin 92)) × ((Fin 93 × Fin 94) × (Fin 95 × Fin 96))))) × (((((Fin 97 × Fin 98) × (Fin 99 × Fin 100)) × ((Fin 101 × Fin 102) × (Fin 103 × Fin 104))) × (((Fin 105 × Fin 106) × (Fin 107 × Fin 108)) × ((Fin 109 × Fin 110) × (Fin 111 × Fin 112)))) × ((((Fin 113 × Fin 114) × (Fin 115 × Fin 116)) × ((Fin 117 × Fin 118) × (Fin 119 × Fin 120))) × (((Fin 121 × Fin 122) × (Fin 123 × Fin 124)) × ((Fin 125 × Fin 126) × (Fin 127 × Fin 128))))))) × (((((((Fin 129 × Fin 130) × (Fin 131 × Fin 132)) × ((Fin 133 × Fin 134) × (Fin 135 × Fin 136))) × (((Fin 137 × Fin 138) × (Fin 139 × Fin 140)) × ((Fin 141 × Fin 142) × (Fin 143 × Fin 144)))) × ((((Fin 145 × Fin 146) × (Fin 147 × Fin 148)) × ((Fin 149 × Fin 150) × (Fin 151 × Fin 152))) × (((Fin 153 × Fin 154) × (Fin 155 × Fin 156)) × ((Fin 157 × Fin 158) × (Fin 159 × Fin 160))))) × (((((Fin 161 × Fin 162) × (Fin 163 × Fin 164)) × ((Fin 165 × Fin 166) × (Fin 167 × Fin 168))) × (((Fin 169 × Fin 170) × (Fin 171 × Fin 172)) × ((Fin 173 × Fin 174) × (Fin 175 × Fin 176)))) × ((((Fin 177 × Fin 178) × (Fin 179 × Fin 180)) × ((Fin 181 × Fin 182) × (Fin 183 × Fin 184))) × (((Fin 185 × Fin 186) × (Fin 187 × Fin 188)) × ((Fin 189 × Fin 190) × (Fin 191 × Fin 192)))))) × ((((((Fin 193 × Fin 194) × (Fin 195 × Fin 196)) × ((Fin 197 × Fin 198) × (Fin 199 × Fin 200))) × (((Fin 201 × Fin 202) × (Fin 203 × Fin 204)) × ((Fin 205 × Fin 206) × (Fin 207 × Fin 208)))) × ((((Fin 209 × Fin 210) × (Fin 211 × Fin 212)) × ((Fin 213 × Fin 214) × (Fin 215 × Fin 216))) × (((Fin 217 × Fin 218) × (Fin 219 × Fin 220)) × ((Fin 221 × Fin 222) × (Fin 223 × Fin 224))))) × (((((Fin 225 × Fin 226) × (Fin 227 × Fin 228)) × ((Fin 229 × Fin 230) × (Fin 231 × Fin 232))) × (((Fin 233 × Fin 234) × (Fin 235 × Fin 236)) × ((Fin 237 × Fin 238) × (Fin 239 × Fin 240)))) × ((((Fin 241 × Fin 242) × (Fin 243 × Fin 244)) × ((Fin 245 × Fin 246) × (Fin 247 × Fin 248))) × (((Fin 249 × Fin 250) × (Fin 251 × Fin 252)) × ((Fin 253 × Fin 254) × (Fin 255 × Fin 256)))))))) × ((((((((Fin 257 × Fin 258) × (Fin 259 × Fin 260)) × ((Fin 261 × Fin 262) × (Fin 263 × Fin 264))) × (((Fin 265 × Fin 266) × (Fin 267 × Fin 268)) × ((Fin 269 × Fin 270) × (Fin 271 × Fin 272)))) × ((((Fin 273 × Fin 274) × (Fin 275 × Fin 276)) × ((Fin 277 × Fin 278) × (Fin 279 × Fin 280))) × (((Fin 281 × Fin 282) × (Fin 283 × Fin 284)) × ((Fin 285 × Fin 286) × (Fin 287 × Fin 288))))) × (((((Fin 289 × Fin 290) × (Fin 291 × Fin 292)) × ((Fin 293 × Fin 294) × (Fin 295 × Fin 296))) × (((Fin 297 × Fin 298) × (Fin 299 × Fin 300)) × ((Fin 301 × Fin 302) × (Fin 303 × Fin 304)))) × ((((Fin 305 × Fin 306) × (Fin 307 × Fin 308)) × ((Fin 309 × Fin 310) × (Fin 311 × Fin 312))) × (((Fin 313 × Fin 314) × (Fin 315 × Fin 316)) × ((Fin 317 × Fin 318) × (Fin 319 × Fin 320)))))) × ((((((Fin 321 × Fin 322) × (Fin 323 × Fin 324)) × ((Fin 325 × Fin 326) × (Fin 327 × Fin 328))) × (((Fin 329 × Fin 330) × (Fin 331 × Fin 332)) × ((Fin 333 × Fin 334) × (Fin 335 × Fin 336)))) × ((((Fin 337 × Fin 338) × (Fin 339 × Fin 340)) × ((Fin 341 × Fin 342) × (Fin 343 × Fin 344))) × (((Fin 345 × Fin 346) × (Fin 347 × Fin 348)) × ((Fin 349 × Fin 350) × (Fin 351 × Fin 352))))) × (((((Fin 353 × Fin 354) × (Fin 355 × Fin 356)) × ((Fin 357 × Fin 358) × (Fin 359 × Fin 360))) × (((Fin 361 × Fin 362) × (Fin 363 × Fin 364)) × ((Fin 365 × Fin 366) × (Fin 367 × Fin 368)))) × ((((Fin 369 × Fin 370) × (Fin 371 × Fin 372)) × ((Fin 373 × Fin 374) × (Fin 375 × Fin 376))) × (((Fin 377 × Fin 378) × (Fin 379 × Fin 380)) × ((Fin 381 × Fin 382) × (Fin 383 × Fin 384))))))) × (((((((Fin 385 × Fin 386) × (Fin 387 × Fin 388)) × ((Fin 389 × Fin 390) × (Fin 391 × Fin 392))) × (((Fin 393 × Fin 394) × (Fin 395 × Fin 396)) × ((Fin 397 × Fin 398) × (Fin 399 × Fin 400)))) × ((((Fin 401 × Fin 402) × (Fin 403 × Fin 404)) × ((Fin 405 × Fin 406) × (Fin 407 × Fin 408))) × (((Fin 409 × Fin 410) × (Fin 411 × Fin 412)) × ((Fin 413 × Fin 414) × (Fin 415 × Fin 416))))) × (((((Fin 417 × Fin 418) × (Fin 419 × Fin 420)) × ((Fin 421 × Fin 422) × (Fin 423 × Fin 424))) × (((Fin 425 × Fin 426) × (Fin 427 × Fin 428)) × ((Fin 429 × Fin 430) × (Fin 431 × Fin 432)))) × ((((Fin 433 × Fin 434) × (Fin 435 × Fin 436)) × ((Fin 437 × Fin 438) × (Fin 439 × Fin 440))) × (((Fin 441 × Fin 442) × (Fin 443 × Fin 444)) × ((Fin 445 × Fin 446) × (Fin 447 × Fin 448)))))) × ((((((Fin 449 × Fin 450) × (Fin 451 × Fin 452)) × ((Fin 453 × Fin 454) × (Fin 455 × Fin 456))) × (((Fin 457 × Fin 458) × (Fin 459 × Fin 460)) × ((Fin 461 × Fin 462) × (Fin 463 × Fin 464)))) × ((((Fin 465 × Fin 466) × (Fin 467 × Fin 468)) × ((Fin 469 × Fin 470) × (Fin 471 × Fin 472))) × (((Fin 473 × Fin 474) × (Fin 475 × Fin 476)) × ((Fin 477 × Fin 478) × (Fin 479 × Fin 480))))) × (((((Fin 481 × Fin 482) × (Fin 483 × Fin 484)) × ((Fin 485 × Fin 486) × (Fin 487 × Fin 488))) × (((Fin 489 × Fin 490) × (Fin 491 × Fin 492)) × ((Fin 493 × Fin 494) × (Fin 495 × Fin 496)))) × ((((Fin 497 × Fin 498) × (Fin 499 × Fin 500)) × ((Fin 501 × Fin 502) × (Fin 503 × Fin 504))) × (((Fin 505 × Fin 506) × (Fin 507 × Fin 508)) × ((Fin 509 × Fin 510) × (Fin 511 × Fin 512)))))))))) :
    Hangs (earlyAt A) famSpec famPM :=
  l_hangs_early 0

-- `s1` at the default budgets: `provablyEmptyS` reads `simp`'s step limit as a budget that ran out.
/--
info: s1 [default]: R6: s1 is @[stratum L], concludes with a hang and takes the parameter _z (a search ran out of a budget)
---
info: c_ok [default]: no violation
-/
#guard_msgs in
#eval show Lean.Elab.Command.CommandElabM Unit from do
  for n in [``s1, ``c_ok] do
    let saved := (← get).messages
    modify fun s => { s with messages := {} }
    let id := Lean.mkIdent n
    Lean.Elab.Command.elabCommand (← `(#lint_strata $id))
    let msgs := (← get).messages.toList
    modify fun s => { s with messages := saved }
    let errs ← (msgs.filter (·.severity == .error)).mapM fun m => return (← m.data.toString).replace "_private.GPUCoreTest.LintBudget.0.GPUCore.Tests.LintBudget." ""
    let k := (toString n).replace "_private.GPUCoreTest.LintBudget.0.GPUCore.Tests.LintBudget." ""
    if errs.isEmpty then Lean.logInfo m!"{k} [default]: no violation"
    for e in errs do
      let tag := if (e.splitOn "ran out of a budget").length > 1 then " (a search ran out of a budget)" else if (e.splitOn "provably empty").length > 1 then " (provably empty)" else ""
      Lean.logInfo m!"{k} [default]: {(e.splitOn " : ").head!}{tag}"

/-- A type of the direct tests' own. -/
structure TkD1 : Type where
  /-- Its one field. -/
  n : ℕ

-- `provablyEmptyS` itself, at `synthInstance.maxHeartbeats 1`.
/--
info: GPUCore.Shown.unknown
-/
#guard_msgs in
open Lean Elab Term Meta in
#eval show TermElabM Shown from do
  let ty ← elabType (← `(¬ Nonempty (TkD1 → TkD1 → TkD1 → TkD1 → TkD1 → TkD1 → TkD1 → TkD1 → TkD1 → TkD1 → TkD1 → TkD1 → ℕ)))
  withOptions (fun o => o.set `synthInstance.maxHeartbeats (1 : Nat))
    (provablyEmptyS ty)

/-- A type of the direct tests' own. -/
structure TkD2 : Type where
  /-- Its one field. -/
  n : ℕ

-- `provablyEmptyS` itself, at the default budget.
/--
info: GPUCore.Shown.proved
-/
#guard_msgs in
open Lean Elab Term Meta in
#eval show TermElabM Shown from do
  provablyEmptyS (← elabType (← `(¬ Nonempty (TkD2 → TkD2 → TkD2 → TkD2 → TkD2 → TkD2 → TkD2 → TkD2 → TkD2 → TkD2 → TkD2 → TkD2 → ℕ))))

/-- A type of the direct tests' own. -/
structure TkD3 : Type where
  /-- Its one field. -/
  n : ℕ

-- `domainShownInhabitedS` itself, at `synthInstance.maxHeartbeats 1`, at a proposition domain.
/--
info: GPUCore.Shown.unknown
-/
#guard_msgs in
open Lean Elab Term Meta in
#eval show TermElabM Shown from do
  let ty ← elabType (← `(Nonempty (TkD3 → TkD3 → TkD3 → TkD3 → TkD3 → TkD3 → TkD3 → TkD3 → TkD3 → TkD3 → TkD3 → TkD3 → ℕ)))
  withOptions (fun o => o.set `synthInstance.maxHeartbeats (1 : Nat))
    (domainShownInhabitedS ty)

/-- A type of the direct tests' own. -/
structure TkD5 : Type where
  /-- Its one field. -/
  n : ℕ

-- `domainShownInhabitedS` at `synthInstance.maxHeartbeats 1` at a domain that is not a proposition:
-- its first step, `provablyInhabitedS`, reads the budget error as `unknown`, and the domain is not
-- a proposition, so that is the result (`unproved` until round 169, when the first step read every
-- throw as `false`).
/--
info: GPUCore.Shown.unknown
-/
#guard_msgs in
open Lean Elab Term Meta in
#eval show TermElabM Shown from do
  let ty ← elabType (← `(TkD5 → TkD5 → TkD5 → TkD5 → TkD5 → TkD5 → TkD5 → TkD5 → TkD5 → TkD5 → TkD5 → TkD5 → ℕ))
  withOptions (fun o => o.set `synthInstance.maxHeartbeats (1 : Nat))
    (domainShownInhabitedS ty)

/-- A type of the direct tests' own. -/
structure TkD4 : Type where
  /-- Its one field. -/
  n : ℕ

-- `domainShownInhabitedS` itself, at the default budget.
/--
info: GPUCore.Shown.proved
-/
#guard_msgs in
open Lean Elab Term Meta in
#eval show TermElabM Shown from do
  domainShownInhabitedS (← elabType (← `(TkD4 → TkD4 → TkD4 → TkD4 → TkD4 → TkD4 → TkD4 → TkD4 → TkD4 → TkD4 → TkD4 → TkD4 → ℕ)))

-- `kernelAcceptsSafe` itself, at a kernel limit lowered in the options of its call alone
-- (`maxHeartbeats 1`, so `1000` for the kernel), at a term the kernel must reduce: the kernel's
-- `deterministicTimeout` is a thrown budget error, not a rejection.
/--
info: "threw: the kernel's check of the evidence ran out, budgetThrow true"
-/
#guard_msgs in
open Lean Elab Term Meta in
#eval show TermElabM String from do
  let lhs ← instantiateMVars (← elabTerm (← `(List.length (List.replicate 2000 ()))) (some (mkConst ``Nat)))
  let e := mkApp2 (mkConst ``id [.zero]) (← mkEq lhs (mkNatLit 2000)) (← mkEqRefl (mkNatLit 2000))
  try
    let b ← withOptions (fun o => o.set `maxHeartbeats (1 : Nat)) (kernelAcceptsSafe e)
    return s!"returned {b}"
  catch ex => return s!"threw: {← ex.toMessageData.toString}, budgetThrow {budgetThrow ex}"

-- The same term at the default limit, accepted.
/--
info: "returned true"
-/
#guard_msgs in
open Lean Elab Term Meta in
#eval show TermElabM String from do
  let lhs ← instantiateMVars (← elabTerm (← `(List.length (List.replicate 2000 ()))) (some (mkConst ``Nat)))
  let e := mkApp2 (mkConst ``id [.zero]) (← mkEq lhs (mkNatLit 2000)) (← mkEqRefl (mkNatLit 2000))
  try
    return s!"returned {← kernelAcceptsSafe e}"
  catch ex => return s!"threw: {← ex.toMessageData.toString}"

-- `trustedEvidence`, the check `provablyEmptyS` and `domainShownInhabitedS` run on an instance or a
-- proof, at the same term and the same lowered kernel limit: it rethrows the budget error (it
-- returned `false` until round 165), and both callers read a rethrown error that `budgetThrow`
-- reads as `unknown` (`provablyEmptyS` and `domainShownInhabitedS` above, at a synthesizer budget).
/--
info: "threw: the kernel's check of the evidence ran out, budgetThrow true"
-/
#guard_msgs in
open Lean Elab Term Meta in
#eval show TermElabM String from do
  let lhs ← instantiateMVars (← elabTerm (← `(List.length (List.replicate 2000 ()))) (some (mkConst ``Nat)))
  let e := mkApp2 (mkConst ``id [.zero]) (← mkEq lhs (mkNatLit 2000)) (← mkEqRefl (mkNatLit 2000))
  try
    let b ← withOptions (fun o => o.set `maxHeartbeats (1 : Nat)) (trustedEvidence e)
    return s!"returned {b}"
  catch ex => return s!"threw: {← ex.toMessageData.toString}, budgetThrow {budgetThrow ex}"

-- `provablyEmptyS` at `T := {n : ℕ // n < 0}` with a local instance `li : IsEmpty T` whose value
-- the kernel must reduce, at a kernel limit lowered in the options of the call (`maxHeartbeats 1`).
/--
info: "instance li true; trustedEvidence li threw, budgetThrow true; provablyEmptyS GPUCore.Shown.proved; at the default GPUCore.Shown.proved"
-/
#guard_msgs in
open Lean Elab Term Meta in
#eval show TermElabM String from do
  let lhs ← instantiateMVars (← elabTerm (← `(List.length (List.replicate 2000 ()))) (some (mkConst ``Nat)))
  let slow (v : Expr) : MetaM Expr := do
    return mkApp (mkLambda `_c .default (← mkEq lhs (mkNatLit 2000)) v) (← mkEqRefl (mkNatLit 2000))
  let T ← elabType (← `({n : ℕ // n < 0}))
  let eT ← mkAppM ``IsEmpty #[T]
  let i ← elabTermEnsuringType (← `(⟨fun x => Nat.not_lt_zero x.1 x.2⟩)) eT
  synthesizeSyntheticMVarsNoPostponing
  withLetDecl `li eT (← slow (← instantiateMVars i)) fun li => do
    let low {α : Type} (x : MetaM α) : MetaM α := withOptions (fun o => o.set `maxHeartbeats (1 : Nat)) x
    let found := (← synthInstance? eT) == some li
    let ev ← try
        let b ← low (trustedEvidence li)
        pure s!"returned {b}"
      catch ex => pure s!"threw, budgetThrow {budgetThrow ex}"
    return s!"instance li {found}; trustedEvidence li {ev}; provablyEmptyS {repr (← low (provablyEmptyS T))}; at the default {repr (← provablyEmptyS T)}"

-- A conjunction `P ∧ Q`, refuted by a local `h : ¬ (P ∧ Q)` that simp does not use, with a local
-- instance `lk : IsEmpty (P ∧ Q)` whose value the kernel must reduce, at the same lowered limit.
/--
info: "provablyEmptyS GPUCore.Shown.unknown; jointSides none; at the default GPUCore.Shown.proved, jointSides none"
-/
#guard_msgs in
open Lean Elab Term Meta in
#eval show TermElabM String from do
  let lhs ← instantiateMVars (← elabTerm (← `(List.length (List.replicate 2000 ()))) (some (mkConst ``Nat)))
  let slow (v : Expr) : MetaM Expr := do
    return mkApp (mkLambda `_c .default (← mkEq lhs (mkNatLit 2000)) v) (← mkEqRefl (mkNatLit 2000))
  let sides (e : Expr) : MetaM String := do
    return match ← jointSides e with
      | none => "none"
      | some (cs, ls) => s!"some ({cs.size} conjunctions, {ls.size} other sides)"
  withLocalDeclD `P (mkSort .zero) fun p => withLocalDeclD `Q (mkSort .zero) fun q => do
    let c ← mkAppM ``And #[p, q]
    withLocalDeclD `h (mkNot c) fun h => do
      let k ← mkAppOptM ``IsEmpty.mk #[some c, some h]
      withLetDecl `lk (← mkAppM ``IsEmpty #[c]) (← slow k) fun _ => do
        let low {α : Type} (x : MetaM α) : MetaM α := withOptions (fun o => o.set `maxHeartbeats (1 : Nat)) x
        return s!"provablyEmptyS {repr (← low (provablyEmptyS c))}; jointSides {← low (sides c)}; at the default {repr (← provablyEmptyS c)}, jointSides {← sides c}"

end GPUCore.Tests.LintBudget
