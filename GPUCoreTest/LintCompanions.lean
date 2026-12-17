module

public import GPUCoreTest.Lint

/-!
# R3's closed hangs: inhabited binders, carried premises, certificates in any module

Regressions of rule R3 of GPUCore/Lint.lean for audit 115 H4, B174 and audit 115 M3, in a module
of their own, since R3 reads the companions of a declaration's own module and
GPUCoreTest/Lint.lean has a companion of `LaunchOrderGuaranteed`.

1. **Audit 115 H4.** `lo_hangs_neg`, the review's fixture, is a closed hang under `launchOrder O`,
   which reads the denied clause `LaunchOrderGuaranteed`, over `noSpec`, which admits no launch
   (GPUCoreTest/Lint.lean shows that no hang over it exists), at a binder
   `z : {n : ℕ // n < 0}`. It holds vacuously and is no companion, so `lo_uses_h4` is rejected;
   since `provablyEmpty` asks simp too, R6 also rejects it, for that binder. Over the
   toy space of GPUCoreTest/FootprintToys.lean, whose `complete` is the denied toy
   clause `LaunchOrder`, `void_hangs` isolates the check: its binder, of the empty inductive type
   `Void0` (GPUCoreTest/Lint.lean), is no premise and has no `IsEmpty` instance, and only that
   no instance of it is certified rejects it. `nat_hangs` (`Nonempty ℕ`) counts, and so does
   `one_hangs` once `one0_inhabited` states, through the `abbrev` `One0Closure`, that `One0` is
   inhabited; `nat_hangs` then discharges R3 for `lo_toy_uses`.
2. **B174.** `plift_hangs` takes the false premise `0 = 1` behind `PLift`, which round 115 read as
   no premise, so it counted as a closed hang; it takes a premise now.
3. **Audit 115 M3.** `lo_sep` of GPUCoreTest/Lint.lean is certified here as there, by
   GPUCoreTest/LaunchOrderSat.lean's certificate, whose module does not import `lo_sep`'s.
-/

@[expose] public section

namespace GPUCore.Tests.LintCompanions

open GPUCore GPUCore.Tests GPUCore.Tests.Lint

/-! ## Audit 115 H4: a closed hang needs an instance of its binders -/

/-- A declaration that reaches the denied clause `LaunchOrderGuaranteed` through `launchOrder`:
`cudaStated O` is below `launchOrder O`. -/
@[stratum E]
theorem lo_uses_h4 {S : ExecSpace} (O : CudaObs S) : cudaStated O ≤ launchOrder O :=
  cudaStated_le_launchOrder O

/-- **Mutant.** GPUCoreTest/Lint.lean's `l_hangs_neg` with the conclusion
`Hangs (Sem z) noSpec (launchOrder O)`, proved by the same contradiction: a hang under a progress
model that reads `LaunchOrderGuaranteed`, over a specification that admits no launch, of a
semantics indexed by the empty `{n : ℕ // n < 0}`. It holds vacuously; round 115 counted it as a
closed hang at the clause, and R6 accepted it. -/
@[stratum L]
theorem lo_hangs_neg {Sem : {n : ℕ // n < 0} → Semantics famSpace} (O : CudaObs famSpace)
    (z : {n : ℕ // n < 0}) : Hangs (Sem z) noSpec (launchOrder O) :=
  absurd z.2 (Nat.not_lt_zero _)

/--
error: R3: GPUCore.Tests.LintCompanions.lo_uses_h4 reaches the denied clause GPUCore.LaunchOrderGuaranteed, and its module GPUCoreTest.LintCompanions has no companion of it: a @[stratum L] Hangs or HangsAtTops declaration without an R6 violation that reaches it and establishes a hang at it, with no hang claim in its binders, and either no premise, binders certified inhabited and a statement that reads it, or no premise, no launch or execution among its binders, binders certified inhabited and a proof that applies such a declaration or an introduction rule of a hang at it, one whose premises are about a launch or execution it takes alone and one of which asserts it of them (a binder is a premise, or a launch or execution, when its type is, unfolds to (at any of up to 1024 steps), returns or holds in a field of a constructor that can produce it, of any inductive type and to 4 levels, a proof, or a launch or execution; binders are certified inhabited when there is none, when instance search finds Nonempty of each in turn, or when a theorem of any module states their existential closure); or a separation, a @[stratum E] or @[stratum L] declaration that reaches it and concludes Hangs Sem Sp PM ∧ ¬ M.Fair X under a progress model M that reads it, with no hang claim and no binder of a provably empty type in its binders, no premise that reaches M, premises that supply every condition of the hang at X, and premises about a launch, execution or agent it takes alone, X among them, one of which asserts it of them, and a theorem of any module that states, up to definitional equality, the existential closure of its premises, so that they hold together (a reading: REDESIGN.md does not define the Fails companion, so only Hangs counts)
---
error: R3: GPUCore.Tests.LintCompanions.lo_hangs_neg reaches the denied clause GPUCore.LaunchOrderGuaranteed, and its module GPUCoreTest.LintCompanions has no companion of it: a @[stratum L] Hangs or HangsAtTops declaration without an R6 violation that reaches it and establishes a hang at it, with no hang claim in its binders, and either no premise, binders certified inhabited and a statement that reads it, or no premise, no launch or execution among its binders, binders certified inhabited and a proof that applies such a declaration or an introduction rule of a hang at it, one whose premises are about a launch or execution it takes alone and one of which asserts it of them (a binder is a premise, or a launch or execution, when its type is, unfolds to (at any of up to 1024 steps), returns or holds in a field of a constructor that can produce it, of any inductive type and to 4 levels, a proof, or a launch or execution; binders are certified inhabited when there is none, when instance search finds Nonempty of each in turn, or when a theorem of any module states their existential closure); or a separation, a @[stratum E] or @[stratum L] declaration that reaches it and concludes Hangs Sem Sp PM ∧ ¬ M.Fair X under a progress model M that reads it, with no hang claim and no binder of a provably empty type in its binders, no premise that reaches M, premises that supply every condition of the hang at X, and premises about a launch, execution or agent it takes alone, X among them, one of which asserts it of them, and a theorem of any module that states, up to definitional equality, the existential closure of its premises, so that they hold together (a reading: REDESIGN.md does not define the Fails companion, so only Hangs counts)
---
error: R3: GPUCore.Tests.LintCompanions.lo_hangs_neg reaches the denied clause GPUCore.Tests.Footprint.LaunchOrder, and its module GPUCoreTest.LintCompanions has no companion of it: a @[stratum L] Hangs or HangsAtTops declaration without an R6 violation that reaches it and establishes a hang at it, with no hang claim in its binders, and either no premise, binders certified inhabited and a statement that reads it, or no premise, no launch or execution among its binders, binders certified inhabited and a proof that applies such a declaration or an introduction rule of a hang at it, one whose premises are about a launch or execution it takes alone and one of which asserts it of them (a binder is a premise, or a launch or execution, when its type is, unfolds to (at any of up to 1024 steps), returns or holds in a field of a constructor that can produce it, of any inductive type and to 4 levels, a proof, or a launch or execution; binders are certified inhabited when there is none, when instance search finds Nonempty of each in turn, or when a theorem of any module states their existential closure); or a separation, a @[stratum E] or @[stratum L] declaration that reaches it and concludes Hangs Sem Sp PM ∧ ¬ M.Fair X under a progress model M that reads it, with no hang claim and no binder of a provably empty type in its binders, no premise that reaches M, premises that supply every condition of the hang at X, and premises about a launch, execution or agent it takes alone, X among them, one of which asserts it of them, and a theorem of any module that states, up to definitional equality, the existential closure of its premises, so that they hold together (a reading: REDESIGN.md does not define the Fails companion, so only Hangs counts)
---
error: R6: GPUCore.Tests.LintCompanions.lo_hangs_neg is @[stratum L], concludes with a hang and takes the parameter z : { n // n < 0 }, whose type is provably empty (instance search finds IsEmpty of it, or simp rewrites Nonempty of it to False), so it holds vacuously and is no evidence of a hang
-/
#guard_msgs in
#lint_strata lo_uses_h4 lo_hangs_neg

/-- info: (false, false, false) -/
#guard_msgs in
#eval show Lean.Meta.MetaM (Bool × Bool × Bool) from do
  return (← takesNoPremise (← Lean.getConstInfo ``lo_hangs_neg).type,
    ← premisesCertified ``lo_hangs_neg,
    ← establishesHangAt ``LaunchOrderGuaranteed ``lo_hangs_neg 4)

/-- An inductive type with one constructor and no field, for which no `Nonempty` instance is
declared. -/
inductive One0 : Type
  | mk

/-- The toy semantics of GPUCoreTest/FootprintToys.lean, whose space is complete exactly when
the denied toy clause `LaunchOrder` holds, indexed by an argument it ignores, so that a
statement's conclusion uses its binder. -/
def toySemAt {α : Sort _} (_ : α) : Semantics Footprint.toySpace := Footprint.toySem

/-- **Mutant.** `launch_order_hangs` at every value of the empty `Void0`: a
closed hang at `LaunchOrder` whose binder no value meets, so it states nothing. -/
@[stratum L]
theorem void_hangs (v : Void0) : Hangs (toySemAt v) Footprint.toySpec Footprint.toyPM :=
  Footprint.launch_order_hangs

/-- **Accepted.** `launch_order_hangs` at every natural number: a closed hang at `LaunchOrder`
whose binder instance search instantiates (`Nonempty ℕ`). -/
@[stratum L]
theorem nat_hangs (t : ℕ) : Hangs (toySemAt t) Footprint.toySpec Footprint.toyPM :=
  Footprint.launch_order_hangs

/-- **Accepted after `one0_inhabited`.** `launch_order_hangs` at every value of `One0`, which has
no `Nonempty` instance. -/
@[stratum L]
theorem one_hangs (v : One0) : Hangs (toySemAt v) Footprint.toySpec Footprint.toyPM :=
  Footprint.launch_order_hangs

/-- **Mutant (B174).** `launch_order_hangs` under the false premise `0 = 1`, wrapped in `PLift`:
round 115 read it as no premise, so this counted as a closed hang at `LaunchOrder`. -/
@[stratum L]
theorem plift_hangs (h : PLift (0 = 1)) :
    Hangs (toySemAt h) Footprint.toySpec Footprint.toyPM :=
  Footprint.launch_order_hangs

-- Each is a closed hang at `LaunchOrder` by its statement, except `plift_hangs`, which takes a
-- premise; `void_hangs` and `one_hangs` (no certificate yet) are no companions, `nat_hangs` is.
/--
info: [(true, false), (true, true), (true, false), (false, false)]
-/
#guard_msgs in
#eval show Lean.Meta.MetaM (List (Bool × Bool)) from
  [``void_hangs, ``nat_hangs, ``one_hangs, ``plift_hangs].mapM fun n => do
    return (← closedHangAt ``Footprint.LaunchOrder (← Lean.getConstInfo n).type,
      ← establishesHangAt ``Footprint.LaunchOrder n 4)

/-- The existential closure of `one_hangs`'s binders, `∃ _ : One0, True`, as a reducible alias. -/
abbrev One0Closure : Prop := ∃ _ : One0, True

/-- **`One0` is inhabited**, stated through the alias `One0Closure`: by `One0.mk`. -/
theorem one0_inhabited : One0Closure := ⟨.mk, trivial⟩

/-- info: (true, true) -/
#guard_msgs in
#eval show Lean.Meta.MetaM (Bool × Bool) from do
  return (← premisesCertified ``one_hangs,
    ← establishesHangAt ``Footprint.LaunchOrder ``one_hangs 4)

/-- A declaration that uses the denied toy clause `LaunchOrder`. -/
@[stratum E]
theorem lo_toy_uses (X : Footprint.ToyExec) (h : Footprint.LaunchOrder X) :
    Footprint.LaunchOrder X :=
  h

/--
info: lint_strata: 2 declarations, no violation
-/
#guard_msgs in
#lint_strata lo_toy_uses nat_hangs

/-! ## Audit 115 M3: a certificate in a module that does not import the separation's -/

-- `lo_sep` (GPUCoreTest/Lint.lean) is certified here as there: its certificate is
-- `launchOrder_separates_premises`, of GPUCoreTest/LaunchOrderSat.lean, which does not import
-- `lo_sep`'s module.
/-- info: (true, true) -/
#guard_msgs in
#eval show Lean.Meta.MetaM (Bool × Bool) from do
  return (← premisesCertified ``lo_sep, ← establishesHangAt ``LaunchOrderGuaranteed ``lo_sep 4)

end GPUCore.Tests.LintCompanions
