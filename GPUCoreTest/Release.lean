module

public import GPUCore.Contract
public import GPUCore.Registry.AMD
public import GPUCore.Registry.Khronos
public import GPUCore.Registry.NVIDIA
public import GPUCore.SC
public import GPUCore.SCContract
public import GPUCore.AMDContract
public import GPUCore.CandIso
public import GPUCore.Frag
public import GPUCore.FragFault
public import GPUCore.FragCompute
public import GPUCore.FragLin
public import GPUCore.Par
public import GPUCore.ParInst
public import GPUCore.Rounds
public import GPUCore.RoundsInst
public import GPUCore.PTXOptions
public import GPUCore.PTX95
public import GPUCore.PTXLaws
public import GPUCore.PTXAlias
public import GPUCore.PTXAsync
public import GPUCore.PTXBar
public import GPUCore.PTXAlloc
public import GPUCore.PTXDsmem
public import GPUCore.PTXClc
public import GPUCore.PTXMultimem
public import GPUCore.PTXFabric
public import GPUCore.PTXGranule
public import GPUCore.PTXValue
public import GPUCore.PTXThreads
public import GPUCore.PTXSpace
public import GPUCore.Staged
public import GPUCore.ProgressModels
public import GPUCore.MachineAdmission
public import GPUCore.AMDBar
public import GPUCore.Num.Admit
public import GPUCore.Num.Dot
public import GPUCore.Num.Order
public import GPUCore.Num.Profile
public import GPUCore.Num.Rms
public import GPUCore.Num.Rows
public import GPUCoreTest.ReleaseToys
public import GPUCoreTest.LaunchOrderSat

/-!
# The release-wide check and derived evidence

Tests of `#lint_release` (GPUCore/Lint.lean) and of the derivation graph of derived
entries (GPUCore/Footprint.lean), with exact messages.

* `#lint_release GPUCoreTest.ReleaseToys`, on an imported module: an untagged theorem that
  reaches a contradicted clause is rejected by R2 and as unclassified, and so is one over the
  mutual inductive type `MutA` alone, which reaches the clause through `MutB`; an
  untagged theorem that reaches an active stated clause is rejected as unclassified; so are the
  theorems `gen_contradicted` and `gen_stated`, which `#add_theorem` added by `addDecl`, with no
  declaration ranges; an untagged theorem that reaches no clause, a private theorem
  and the definitions (the clauses among them, the matcher `contradictedCases.match_1`) are not
  subject to the check. Audit 93 F2: the theorems named as Lean names generated ones
  (`proof_contradicted`, `proof_1`, `match_x.reach`, and `untagged_free.proof_1` and
  `match_x.gen_reach` from `#add_theorem`) are rejected as unclassified, and
  `proof_contradicted` by R2 too. The theorems Lean generated (the constructor theorems and
  `brecOn.eq` of `MutA` and `MutB`, `contradictedCases.eq_1` and `eq_2`) are rejected by R2,
  since R2 skips no theorem, and as unclassified, since the declarations they were generated for
  are untagged. Audit 94 F3: the theorems spelled as proofs abstracted out of
  an untagged declaration (`refPick.proof_1`, `genPick.proof_1` from `#add_theorem`, and Lean's
  `contradictedPick._proof_1`) are rejected as unclassified, and `contradictedPick._proof_1` by R2
  too; `taggedPick._proof_1`, abstracted out of a `@[stratum U]` definition whose footprint holds
  its clause, is not reported; `PredC.mk.inj`, a source theorem under the name of a constructor
  theorem, is rejected as unclassified. Audit 95 F4: a theorem Lean marks as generated for `p` is
  waived only when `p` is checked itself, so `PredC.mk.injEq`, added by `#add_theorem` under the
  name of a constructor theorem of the untagged `PredC.mk`, is rejected as unclassified, and so
  are Lean's constructor theorems and projection of the untagged `UntaggedS` and the projection
  of the untagged `PropS`, and the equation lemmas of the untagged `statedCases`; those of the
  `@[stratum U]` declarations `TaggedS`, `TaggedS.mk`, `TaggedPropS` and `taggedCases` are not
  reported, nor is `taggedCases.eq_5`, which `#add_theorem` adds under a name Lean reserves for an
  equation lemma of `taggedCases` (the residual: a command can still forge a generated theorem,
  but only under a checked parent whose footprint holds every clause it reaches). The matchers'
  equation lemmas are private and not subject. Their congruence equations, which Lean 4.37 makes
  public (`contradictedCases.match_1.congr_eq_1` and the like), are reported: those of
  `contradictedCases` by R2 and as unclassified, and those of `statedCases` and of `taggedCases`
  (though `taggedCases` is checked) as unclassified.
* `#generated_for`, on the imported module: what `releasedTheoremExt` recorded for each of those
  theorems (the declaration it was generated for, and the one it is spelled as abstracted out of),
  and for the equation lemma `contradictedPick.eq_1`, which it realizes here.
* `#lint_release GPUCoreTest.Release`, on the current module: an untagged theorem that reaches
  a stated clause is rejected as unclassified, and an untagged theorem over the imported `MutA`
  alone by R2 and as unclassified, through the footprint of `MutA` that
  GPUCoreTest/ReleaseToys.lean exported; so are their copies `local_gen_stated` and
  `local_gen_mutA`, added by `#add_theorem` with no declaration ranges; the
  equation lemma `contradictedPick.eq_1`, realized here, is rejected by R2 and, since
  `contradictedPick` is untagged, as unclassified.
  `#footprint MutB MutA` prints the exported footprints of both types, each with the contradicted
  clause.
* `#lint_release GPUCore`: the release scope of the library. This module imports every
  GPUCore module. The import cone of GPUCore/Footprint.lean holds
  the GPUCore modules that the message lists and counts (the guard below gives their number;
  round 112 added `GPUCore.PTXAlias`, round 113 `GPUCore.PTXThreads` and `GPUCore.Staged`, shift
  169 `GPUCore.CandIso`, round 173 `GPUCore.Frag`, B8400 `GPUCore.PTXAsync`). The two untagged released
  theorems of the library that reach a clause and that Lean generated, `PTX.SizeCert.ordered` (a
  projection) and `PTXAlloc.BadCols.eq_1` (an equation lemma), are waived since their parents
  `PTX.SizeCert` (`@[stratum U]`) and `PTXAlloc.BadCols` (`@[stated_text]`) are checked
 ; `#generated_for` shows them.
  It imports GPUCoreTest/LaunchOrderSat.lean too, whose `launchOrder_separates_premises`
  certifies the premises of `launchOrder_separates`, R3's companion of the denied
  `LaunchOrderGuaranteed`, satisfiable.
* Derived entries, over the entries of GPUCoreTest/ReleaseToys.lean: a derivation of stated
  evidence, through two derived entries, each with its proof theorem, supports an
  `@[stated_text]` theorem; a derived entry over a reading is rejected by R5 and one over a
  contradicted entry by R2; R5 rejects a derived entry whose proof names no theorem, and one whose
  proof theorem concludes with another clause (audit GPU-16), refutes its clause, takes its
  premise's clause at another argument, or assumes a hypothesis that is no premise (audit 103
  F3); a premise that names
  no registry entry, a premise that names a constant of another type, a derived entry with no
  premise, and a cyclic derivation are errors of `@[clause]`.

Every registry entry here is a toy: the identifiers start with `TOY-` and the quotes are
placeholders.
-/

public section

namespace GPUCore.Tests.Release

/-! ## The release-wide check -/

/--
error: R2: GPUCore.Tests.Release.gen_contradicted reaches the clause GPUCore.Tests.Release.ContradictedClause, with the status {contradicted}
---
error: unclassified: GPUCore.Tests.Release.gen_contradicted reaches the clauses GPUCore.Tests.Release.ContradictedClause and has no stratum and no @[stated_text]
---
error: unclassified: GPUCore.Tests.Release.gen_stated reaches the clauses GPUCore.Tests.Release.StatedClause and has no stratum and no @[stated_text]
---
error: unclassified: GPUCore.Tests.Release.proof_1 reaches the clauses GPUCore.Tests.Release.StatedClause and has no stratum and no @[stated_text]
---
error: R2: GPUCore.Tests.Release.proof_contradicted reaches the clause GPUCore.Tests.Release.ContradictedClause, with the status {contradicted}
---
error: unclassified: GPUCore.Tests.Release.proof_contradicted reaches the clauses GPUCore.Tests.Release.ContradictedClause and has no stratum and no @[stated_text]
---
error: R2: GPUCore.Tests.Release.untagged_contradicted reaches the clause GPUCore.Tests.Release.ContradictedClause, with the status {contradicted}
---
error: unclassified: GPUCore.Tests.Release.untagged_contradicted reaches the clauses GPUCore.Tests.Release.ContradictedClause and has no stratum and no @[stated_text]
---
error: R2: GPUCore.Tests.Release.untagged_mutA reaches the clause GPUCore.Tests.Release.ContradictedClause, with the status {contradicted}
---
error: unclassified: GPUCore.Tests.Release.untagged_mutA reaches the clauses GPUCore.Tests.Release.ContradictedClause and has no stratum and no @[stated_text]
---
error: unclassified: GPUCore.Tests.Release.untagged_stated reaches the clauses GPUCore.Tests.Release.StatedClause and has no stratum and no @[stated_text]
---
error: unclassified: GPUCore.Tests.Release.PropS.h reaches the clauses GPUCore.Tests.Release.StatedClause and has no stratum and no @[stated_text]
---
error: unclassified: GPUCore.Tests.Release.UntaggedS.h reaches the clauses GPUCore.Tests.Release.StatedClause and has no stratum and no @[stated_text]
---
error: R2: GPUCore.Tests.Release.contradictedCases.eq_1 reaches the clause GPUCore.Tests.Release.ContradictedClause, with the status {contradicted}
---
error: unclassified: GPUCore.Tests.Release.contradictedCases.eq_1 reaches the clauses GPUCore.Tests.Release.ContradictedClause and has no stratum and no @[stated_text]
---
error: R2: GPUCore.Tests.Release.contradictedCases.eq_2 reaches the clause GPUCore.Tests.Release.ContradictedClause, with the status {contradicted}
---
error: unclassified: GPUCore.Tests.Release.contradictedCases.eq_2 reaches the clauses GPUCore.Tests.Release.ContradictedClause and has no stratum and no @[stated_text]
---
error: R2: GPUCore.Tests.Release.contradictedPick._proof_1 reaches the clause GPUCore.Tests.Release.ContradictedClause, with the status {contradicted}
---
error: unclassified: GPUCore.Tests.Release.contradictedPick._proof_1 reaches the clauses GPUCore.Tests.Release.ContradictedClause and has no stratum and no @[stated_text]
---
error: unclassified: GPUCore.Tests.Release.genPick.proof_1 reaches the clauses GPUCore.Tests.Release.StatedClause and has no stratum and no @[stated_text]
---
error: unclassified: GPUCore.Tests.Release.match_x.gen_reach reaches the clauses GPUCore.Tests.Release.StatedClause and has no stratum and no @[stated_text]
---
error: unclassified: GPUCore.Tests.Release.match_x.reach reaches the clauses GPUCore.Tests.Release.StatedClause and has no stratum and no @[stated_text]
---
error: unclassified: GPUCore.Tests.Release.refPick.proof_1 reaches the clauses GPUCore.Tests.Release.StatedClause and has no stratum and no @[stated_text]
---
error: unclassified: GPUCore.Tests.Release.statedCases.eq_1 reaches the clauses GPUCore.Tests.Release.StatedClause and has no stratum and no @[stated_text]
---
error: unclassified: GPUCore.Tests.Release.statedCases.eq_2 reaches the clauses GPUCore.Tests.Release.StatedClause and has no stratum and no @[stated_text]
---
error: unclassified: GPUCore.Tests.Release.untagged_free.proof_1 reaches the clauses GPUCore.Tests.Release.StatedClause and has no stratum and no @[stated_text]
---
error: R2: GPUCore.Tests.Release.MutA.brecOn.eq reaches the clause GPUCore.Tests.Release.ContradictedClause, with the status {contradicted}
---
error: unclassified: GPUCore.Tests.Release.MutA.brecOn.eq reaches the clauses GPUCore.Tests.Release.ContradictedClause and has no stratum and no @[stated_text]
---
error: R2: GPUCore.Tests.Release.MutA.ofB.inj reaches the clause GPUCore.Tests.Release.ContradictedClause, with the status {contradicted}
---
error: unclassified: GPUCore.Tests.Release.MutA.ofB.inj reaches the clauses GPUCore.Tests.Release.ContradictedClause and has no stratum and no @[stated_text]
---
error: R2: GPUCore.Tests.Release.MutA.ofB.injEq reaches the clause GPUCore.Tests.Release.ContradictedClause, with the status {contradicted}
---
error: unclassified: GPUCore.Tests.Release.MutA.ofB.injEq reaches the clauses GPUCore.Tests.Release.ContradictedClause and has no stratum and no @[stated_text]
---
error: R2: GPUCore.Tests.Release.MutA.ofB.sizeOf_spec reaches the clause GPUCore.Tests.Release.ContradictedClause, with the status {contradicted}
---
error: unclassified: GPUCore.Tests.Release.MutA.ofB.sizeOf_spec reaches the clauses GPUCore.Tests.Release.ContradictedClause and has no stratum and no @[stated_text]
---
error: R2: GPUCore.Tests.Release.MutB.brecOn.eq reaches the clause GPUCore.Tests.Release.ContradictedClause, with the status {contradicted}
---
error: unclassified: GPUCore.Tests.Release.MutB.brecOn.eq reaches the clauses GPUCore.Tests.Release.ContradictedClause and has no stratum and no @[stated_text]
---
error: R2: GPUCore.Tests.Release.MutB.ofA.inj reaches the clause GPUCore.Tests.Release.ContradictedClause, with the status {contradicted}
---
error: unclassified: GPUCore.Tests.Release.MutB.ofA.inj reaches the clauses GPUCore.Tests.Release.ContradictedClause and has no stratum and no @[stated_text]
---
error: R2: GPUCore.Tests.Release.MutB.ofA.injEq reaches the clause GPUCore.Tests.Release.ContradictedClause, with the status {contradicted}
---
error: unclassified: GPUCore.Tests.Release.MutB.ofA.injEq reaches the clauses GPUCore.Tests.Release.ContradictedClause and has no stratum and no @[stated_text]
---
error: R2: GPUCore.Tests.Release.MutB.ofA.sizeOf_spec reaches the clause GPUCore.Tests.Release.ContradictedClause, with the status {contradicted}
---
error: unclassified: GPUCore.Tests.Release.MutB.ofA.sizeOf_spec reaches the clauses GPUCore.Tests.Release.ContradictedClause and has no stratum and no @[stated_text]
---
error: R2: GPUCore.Tests.Release.MutB.ofClause.sizeOf_spec reaches the clause GPUCore.Tests.Release.ContradictedClause, with the status {contradicted}
---
error: unclassified: GPUCore.Tests.Release.MutB.ofClause.sizeOf_spec reaches the clauses GPUCore.Tests.Release.ContradictedClause and has no stratum and no @[stated_text]
---
error: unclassified: GPUCore.Tests.Release.PredC.mk.inj reaches the clauses GPUCore.Tests.Release.StatedClause and has no stratum and no @[stated_text]
---
error: unclassified: GPUCore.Tests.Release.PredC.mk.injEq reaches the clauses GPUCore.Tests.Release.StatedClause and has no stratum and no @[stated_text]
---
error: unclassified: GPUCore.Tests.Release.UntaggedS.mk.inj reaches the clauses GPUCore.Tests.Release.StatedClause and has no stratum and no @[stated_text]
---
error: unclassified: GPUCore.Tests.Release.UntaggedS.mk.injEq reaches the clauses GPUCore.Tests.Release.StatedClause and has no stratum and no @[stated_text]
---
error: unclassified: GPUCore.Tests.Release.UntaggedS.mk.sizeOf_spec reaches the clauses GPUCore.Tests.Release.StatedClause and has no stratum and no @[stated_text]
---
error: R2: GPUCore.Tests.Release.contradictedCases.match_1.congr_eq_1 reaches the clause GPUCore.Tests.Release.ContradictedClause, with the status {contradicted}
---
error: unclassified: GPUCore.Tests.Release.contradictedCases.match_1.congr_eq_1 reaches the clauses GPUCore.Tests.Release.ContradictedClause and has no stratum and no @[stated_text]
---
error: R2: GPUCore.Tests.Release.contradictedCases.match_1.congr_eq_2 reaches the clause GPUCore.Tests.Release.ContradictedClause, with the status {contradicted}
---
error: unclassified: GPUCore.Tests.Release.contradictedCases.match_1.congr_eq_2 reaches the clauses GPUCore.Tests.Release.ContradictedClause and has no stratum and no @[stated_text]
---
error: unclassified: GPUCore.Tests.Release.statedCases.match_1.congr_eq_1 reaches the clauses GPUCore.Tests.Release.StatedClause and has no stratum and no @[stated_text]
---
error: unclassified: GPUCore.Tests.Release.statedCases.match_1.congr_eq_2 reaches the clauses GPUCore.Tests.Release.StatedClause and has no stratum and no @[stated_text]
---
error: unclassified: GPUCore.Tests.Release.taggedCases.match_1.congr_eq_1 reaches the clauses GPUCore.Tests.Release.StatedClause and has no stratum and no @[stated_text]
---
error: unclassified: GPUCore.Tests.Release.taggedCases.match_1.congr_eq_2 reaches the clauses GPUCore.Tests.Release.StatedClause and has no stratum and no @[stated_text]
---
error: unclassified: GPUCore.Tests.Release.taggedCases.match_1.congr_eq_3 reaches the clauses GPUCore.Tests.Release.StatedClause and has no stratum and no @[stated_text]
-/
#guard_msgs in
#lint_release GPUCoreTest.ReleaseToys

/-! The release-wide view of the selector: `generatedFor?` reads what
GPUCoreTest/ReleaseToys.lean recorded in `releasedTheoremExt` when it was written. -/

section
-- `#generated_for` names Lean's auxiliary declarations on purpose.
set_option linter.auxLemma false

/--
info: GPUCore.Tests.Release.proof_contradicted: released theorem, not generated
---
info: GPUCore.Tests.Release.proof_1: released theorem, not generated
---
info: GPUCore.Tests.Release.match_x.reach: released theorem, not generated
---
info: GPUCore.Tests.Release.untagged_free.proof_1: released theorem, not generated
---
info: GPUCore.Tests.Release.match_x.gen_reach: released theorem, not generated
---
info: GPUCore.Tests.Release.contradictedPick._proof_1: released theorem, not generated, spelled as abstracted out of GPUCore.Tests.Release.contradictedPick
---
info: GPUCore.Tests.Release.contradictedCases.match_1: not a released theorem, not generated
---
info: GPUCore.Tests.Release.MutA.ofB.injEq: released theorem, generated for GPUCore.Tests.Release.MutA.ofB
---
info: GPUCore.Tests.Release.MutB.ofClause.sizeOf_spec: released theorem, generated for GPUCore.Tests.Release.MutB.ofClause
---
info: GPUCore.Tests.Release.MutA.brecOn.eq: released theorem, generated for GPUCore.Tests.Release.MutA.brecOn
---
info: GPUCore.Tests.Release.untagged_mutA: released theorem, not generated
---
info: GPUCore.Tests.Release.refPick.proof_1: released theorem, not generated, spelled as abstracted out of GPUCore.Tests.Release.refPick
---
info: GPUCore.Tests.Release.genPick.proof_1: released theorem, not generated, spelled as abstracted out of GPUCore.Tests.Release.genPick
---
info: GPUCore.Tests.Release.taggedPick._proof_1: released theorem, not generated, spelled as abstracted out of GPUCore.Tests.Release.taggedPick
---
info: GPUCore.Tests.Release.PredC.mk.inj: released theorem, not generated
---
info: GPUCore.Tests.Release.PredC.mk.injEq: released theorem, generated for GPUCore.Tests.Release.PredC.mk
-/
#guard_msgs in
#generated_for proof_contradicted proof_1 match_x.reach untagged_free.proof_1 match_x.gen_reach
  contradictedPick._proof_1 contradictedCases.match_1 MutA.ofB.injEq MutB.ofClause.sizeOf_spec
  MutA.brecOn.eq untagged_mutA refPick.proof_1 genPick.proof_1 taggedPick._proof_1 PredC.mk.inj
  PredC.mk.injEq

/-! Equation lemmas: `contradictedCases.eq_2`, which GPUCoreTest/ReleaseToys.lean realized with
`contradictedCases.eq_1`, and `contradictedPick.eq_1`, which this command realizes in this module
for the imported `contradictedPick`; Lean reserves both names (`isReservedName`). -/

/--
info: GPUCore.Tests.Release.contradictedCases.eq_2: released theorem, generated for GPUCore.Tests.Release.contradictedCases
---
info: GPUCore.Tests.Release.contradictedPick.eq_1: released theorem, generated for GPUCore.Tests.Release.contradictedPick
-/
#guard_msgs in
#generated_for contradictedCases.eq_2 contradictedPick.eq_1

end

/-- **Mutant.** An untagged theorem of this module that uses the stated clause `StatedClause`. -/
theorem local_untagged (n : Nat) (h : StatedClause n) : StatedClause n := h

/-- **Mutant.** An untagged theorem of this module over the imported `MutA` alone, which reaches
the contradicted clause `ContradictedClause` through the footprint of `MutA` that
GPUCoreTest/ReleaseToys.lean exported. -/
theorem local_mutA (a : MutA) : a = a := rfl

/-! **Mutants.** Theorems of this module added by `#add_theorem`, with no
declaration ranges: `local_gen_mutA`, with the statement and proof of `local_mutA`, reaches the
contradicted clause; `local_gen_stated`, with those of `local_untagged`, reaches the stated
clause. -/

#add_theorem local_gen_mutA local_mutA
#add_theorem local_gen_stated local_untagged

/--
info: GPUCore.Tests.Release.local_gen_mutA: no declaration ranges
-/
#guard_msgs in
#has_ranges local_gen_mutA

/--
error: R2: GPUCore.Tests.Release.local_gen_mutA reaches the clause GPUCore.Tests.Release.ContradictedClause, with the status {contradicted}
---
error: unclassified: GPUCore.Tests.Release.local_gen_mutA reaches the clauses GPUCore.Tests.Release.ContradictedClause and has no stratum and no @[stated_text]
---
error: unclassified: GPUCore.Tests.Release.local_gen_stated reaches the clauses GPUCore.Tests.Release.StatedClause and has no stratum and no @[stated_text]
---
error: R2: GPUCore.Tests.Release.local_mutA reaches the clause GPUCore.Tests.Release.ContradictedClause, with the status {contradicted}
---
error: unclassified: GPUCore.Tests.Release.local_mutA reaches the clauses GPUCore.Tests.Release.ContradictedClause and has no stratum and no @[stated_text]
---
error: unclassified: GPUCore.Tests.Release.local_untagged reaches the clauses GPUCore.Tests.Release.StatedClause and has no stratum and no @[stated_text]
---
error: R2: GPUCore.Tests.Release.contradictedPick.eq_1 reaches the clause GPUCore.Tests.Release.ContradictedClause, with the status {contradicted}
---
error: unclassified: GPUCore.Tests.Release.contradictedPick.eq_1 reaches the clauses GPUCore.Tests.Release.ContradictedClause and has no stratum and no @[stated_text]
-/
#guard_msgs in
#lint_release GPUCoreTest.Release

/-! ## Mutual inductive types, through the exported footprints -/

/--
info: footprint of GPUCore.Tests.Release.MutB: 1 clause
  GPUCore.Tests.Release.ContradictedClause: TOY-CONTRADICTED (mem), tiers {stated}, status {contradicted}
---
info: footprint of GPUCore.Tests.Release.MutA: 1 clause
  GPUCore.Tests.Release.ContradictedClause: TOY-CONTRADICTED (mem), tiers {stated}, status {contradicted}
-/
#guard_msgs in
#footprint MutB MutA

/--
info: lint_release: 40 modules (GPUCore.Footprint, GPUCore.Fault, GPUCore.Machine, GPUCore.Progress, GPUCore.LintWalk, GPUCore.LintJointly, GPUCore.Lint, GPUCore.Contract, GPUCore.PTX95, GPUCore.PTXLaws, GPUCore.SCContract, GPUCore.AMDContract, GPUCore.CandIso, GPUCore.FragProg, GPUCore.FragOrder, GPUCore.Frag, GPUCore.FragFault, GPUCore.FragCompute, GPUCore.FragLin, GPUCore.ParInst, GPUCore.RoundsInst, GPUCore.PTXAlias, GPUCore.PTXAsync, GPUCore.PTXBar, GPUCore.PTXAlloc, GPUCore.PTXDsmem, GPUCore.PTXClc, GPUCore.PTXMultimem, GPUCore.PTXFabric, GPUCore.PTXGranule, GPUCore.PTXValue, GPUCore.PTXThreads, GPUCore.ProgressModels, GPUCore.PTXSpace, GPUCore.Staged, GPUCore.MachineAdmission, GPUCore.AMDBar, GPUCore.Num.Rows, GPUCore.Num.Admit, GPUCore.Num.Rms), 5946 declarations, 592 checked, no violation
-/
#guard_msgs in
#lint_release GPUCore

/--
info: GPUCore.PTX.SizeCert.ordered: released theorem, generated for GPUCore.PTX.SizeCert
---
info: GPUCore.PTXAlloc.BadCols.eq_1: released theorem, generated for GPUCore.PTXAlloc.BadCols
-/
#guard_msgs in
#generated_for PTX.SizeCert.ordered PTXAlloc.BadCols.eq_1

/-! ## Derived entries -/

/-- A toy entry derived from the stated entry `statedEntry`. -/
def derivedStated : Entry :=
  { id := "TOY-DERIVED", kind := "mem",
    ev := .derived ["GPUCore.Tests.Release.statedEntry"] "GPUCore.Tests.Release.derivedStated_proof",
    status := .active, dir := "equal" }

/-- A toy entry derived from the derived entry `derivedStated` and the stated entry
`statedEntry`. -/
def derivedTwice : Entry :=
  { id := "TOY-DERIVED-TWICE", kind := "mem",
    ev := .derived ["GPUCore.Tests.Release.derivedStated", "GPUCore.Tests.Release.statedEntry"]
      "GPUCore.Tests.Release.derivedTwice_proof",
    status := .active, dir := "equal" }

/-- A toy entry derived from the reading `readingEntry`. -/
def derivedReading : Entry :=
  { id := "TOY-DERIVED-READING", kind := "mem",
    ev := .derived ["GPUCore.Tests.Release.readingEntry"] "a toy proof", status := .active,
    dir := "equal" }

/-- A toy entry derived from the contradicted entry `contradictedEntry`. -/
def derivedContradicted : Entry :=
  { id := "TOY-DERIVED-CONTRADICTED", kind := "mem",
    ev := .derived ["GPUCore.Tests.Release.contradictedEntry"] "a toy proof", status := .active,
    dir := "equal" }

/-- A toy clause on a derivation of stated evidence, two derived entries deep. -/
@[clause derivedTwice]
def DerivedClause (n : Nat) : Prop := n = 0

/-- A toy clause holding the derived entry `derivedStated`. -/
@[clause derivedStated]
def DerivedStatedClause (n : Nat) : Prop := n = 0

/-- The proof of `derivedStated`: from its premise's clause `StatedClause` to its clause. -/
@[stratum E]
theorem derivedStated_proof (n : Nat) (h : StatedClause n) : DerivedStatedClause n := h

/-- The proof of `derivedTwice`: from its premises' clauses to its clause. -/
@[stratum E]
theorem derivedTwice_proof (n : Nat) (h : DerivedStatedClause n) (_h' : StatedClause n) :
    DerivedClause n := h

/-- **Accepted.** A theorem advertised as resting on stated text that uses `DerivedClause`, whose
ancestors are stated or derived. -/
@[stated_text, stratum E]
theorem stated_on_derived (n : Nat) (h : DerivedClause n) : DerivedClause n := h

/-- info: lint_strata: 1 declaration, no violation -/
#guard_msgs in
#lint_strata stated_on_derived

/-! `#footprint` prints the ancestors of the clause's derived entry, through both derived entries,
read from the entries of the imported GPUCoreTest/ReleaseToys.lean. -/

/--
info: footprint of GPUCore.Tests.Release.stated_on_derived: 1 clause
  GPUCore.Tests.Release.DerivedClause: TOY-DERIVED-TWICE (mem), tiers {derived}, status {active}
    derived from GPUCore.Tests.Release.derivedStated: TOY-DERIVED (mem), tier derived, status active
    derived from GPUCore.Tests.Release.statedEntry: TOY-STATED (mem), tier stated, status active
-/
#guard_msgs in
#footprint stated_on_derived

/-- A toy clause on a derivation of a reading. -/
@[clause derivedReading]
def DerivedReadingClause (n : Nat) : Prop := n = 0

/-- **Mutant.** A theorem advertised as resting on stated text that uses `DerivedReadingClause`,
derived from a reading. -/
@[stated_text, stratum E]
theorem stated_on_derived_reading (n : Nat) (h : DerivedReadingClause n) :
    DerivedReadingClause n := h

/--
error: R5: GPUCore.Tests.Release.stated_on_derived_reading is @[stated_text] and reaches the clause GPUCore.Tests.Release.DerivedReadingClause, derived from the entry GPUCore.Tests.Release.readingEntry, of the tier reading
---
error: R5: GPUCore.Tests.Release.stated_on_derived_reading is @[stated_text] and reaches the clause GPUCore.Tests.Release.DerivedReadingClause, whose derived entry TOY-DERIVED-READING is not derived: its proof "a toy proof" names no theorem
---
error: R5: GPUCore.Tests.Release.stated_on_derived_reading is @[stated_text] and uses the clause GPUCore.Tests.Release.DerivedReadingClause as DerivedReadingClause n, which no entry of it credits: the proof "a toy proof" of its derived entry TOY-DERIVED-READING names no theorem
-/
#guard_msgs in
#lint_strata stated_on_derived_reading

/-! A derived entry is a derivation only when its proof is a theorem that implies its clause
from its premises' clauses at the same arguments (audit GPU-16: R5 discarded the proof, so a
clause that its stated premise refutes passed as derived; audit 103 F3: R5 looked for the
clauses anywhere in the proof's statement, so the refutation itself passed). -/

/-- A toy entry derived from `statedEntry` (`n = 0`) by the refutation `bogus_refuted`. -/
def bogusDerived : Entry :=
  { id := "TOY-BOGUS-DERIVED", kind := "mem",
    ev := .derived ["GPUCore.Tests.Release.statedEntry"] "GPUCore.Tests.Release.bogus_refuted",
    status := .active, dir := "equal" }

/-- A toy clause that the premise of `bogusDerived` refutes: `n = 1`. -/
@[clause bogusDerived]
def BogusClause (n : Nat) : Prop := n = 1

/-- `StatedClause n` refutes `BogusClause n`. -/
@[stratum E]
theorem bogus_refuted (n : Nat) (h : StatedClause n) : ¬ BogusClause n := fun h' => by
  have h0 : n = 0 := h
  have h1 : n = 1 := h'
  omega

/-- **Mutant (audit GPU-16).** A theorem advertised as resting on stated text that
uses `BogusClause`, whose derived entry's proof refutes the clause from its premise. -/
@[stated_text, stratum E]
theorem stated_on_bogus (n : Nat) (h : BogusClause n) : BogusClause n := h

/--
error: R5: GPUCore.Tests.Release.stated_on_bogus is @[stated_text] and reaches the clause GPUCore.Tests.Release.BogusClause, whose derived entry TOY-BOGUS-DERIVED is not derived: the conclusion of its proof GPUCore.Tests.Release.bogus_refuted is not one of GPUCore.Tests.Release.BogusClause applied to arguments (its head is Not), so it is not a positive implication
---
error: R5: GPUCore.Tests.Release.stated_on_bogus is @[stated_text] and uses the clause GPUCore.Tests.Release.BogusClause as BogusClause n, which no entry of it credits: the proof GPUCore.Tests.Release.bogus_refuted of its derived entry TOY-BOGUS-DERIVED concludes with ¬BogusClause n
-/
#guard_msgs in
#lint_strata stated_on_bogus

/-- A toy entry derived from `statedEntry` by the proof of another entry, which does not conclude
with its clause. -/
def borrowedDerived : Entry :=
  { id := "TOY-BORROWED-DERIVED", kind := "mem",
    ev := .derived ["GPUCore.Tests.Release.statedEntry"] "GPUCore.Tests.Release.derivedStated_proof",
    status := .active, dir := "equal" }

/-- A toy clause on `borrowedDerived`: `n = 1`. -/
@[clause borrowedDerived]
def BorrowedClause (n : Nat) : Prop := n = 1

/-- **Mutant (audit GPU-16).** A theorem advertised as resting on stated text that uses
`BorrowedClause`, whose derived entry's proof concludes with another clause. -/
@[stated_text, stratum E]
theorem stated_on_borrowed (n : Nat) (h : BorrowedClause n) : BorrowedClause n := h

/--
error: R5: GPUCore.Tests.Release.stated_on_borrowed is @[stated_text] and reaches the clause GPUCore.Tests.Release.BorrowedClause, whose derived entry TOY-BORROWED-DERIVED is not derived: the conclusion of its proof GPUCore.Tests.Release.derivedStated_proof is not one of GPUCore.Tests.Release.BorrowedClause applied to arguments (its head is GPUCore.Tests.Release.DerivedStatedClause), so it is not a positive implication
---
error: R5: GPUCore.Tests.Release.stated_on_borrowed is @[stated_text] and uses the clause GPUCore.Tests.Release.BorrowedClause as BorrowedClause n, which no entry of it credits: the proof GPUCore.Tests.Release.derivedStated_proof of its derived entry TOY-BORROWED-DERIVED concludes with DerivedStatedClause n
-/
#guard_msgs in
#lint_strata stated_on_borrowed

/-- A toy entry derived from `statedEntry` by a proof whose hypothesis is at another argument. -/
def offArgDerived : Entry :=
  { id := "TOY-OFF-ARG-DERIVED", kind := "mem",
    ev := .derived ["GPUCore.Tests.Release.statedEntry"] "GPUCore.Tests.Release.offArg_proof",
    status := .active, dir := "equal" }

/-- A toy clause on `offArgDerived`: `n = n`. -/
@[clause offArgDerived]
def OffArgClause (n : Nat) : Prop := n = n

/-- The proof of `offArgDerived`: from `StatedClause 0`, not `StatedClause n`. -/
@[stratum E]
theorem offArg_proof (n : Nat) (_h : StatedClause 0) : OffArgClause n := Eq.refl n

/-- **Mutant.** A theorem advertised as resting on stated text that uses
`OffArgClause`, whose derived entry's proof takes its premise's clause at another argument. -/
@[stated_text, stratum E]
theorem stated_on_offArg (n : Nat) (h : OffArgClause n) : OffArgClause n := h

/--
error: R5: GPUCore.Tests.Release.stated_on_offArg is @[stated_text] and reaches the clause GPUCore.Tests.Release.OffArgClause, whose derived entry TOY-OFF-ARG-DERIVED is not derived: a hypothesis of its proof GPUCore.Tests.Release.offArg_proof applies GPUCore.Tests.Release.StatedClause to other arguments than its conclusion
-/
#guard_msgs in
#lint_strata stated_on_offArg

/-- A toy entry derived from `statedEntry` by a proof with a hypothesis that is no premise. -/
def extraDerived : Entry :=
  { id := "TOY-EXTRA-DERIVED", kind := "mem",
    ev := .derived ["GPUCore.Tests.Release.statedEntry"] "GPUCore.Tests.Release.extra_proof",
    status := .active, dir := "equal" }

/-- A toy clause on `extraDerived`: `n = 1`, which `StatedClause n` (`n = 0`) refutes. -/
@[clause extraDerived]
def ExtraClause (n : Nat) : Prop := n = 1

/-- The proof of `extraDerived`: its premise's clause and the extra hypothesis `n = 1`. -/
@[stratum E]
theorem extra_proof (n : Nat) (_h : StatedClause n) (h1 : n = 1) : ExtraClause n := h1

/-- **Mutant.** A theorem advertised as resting on stated text that uses
`ExtraClause`, whose derived entry's proof assumes more than the premise. -/
@[stated_text, stratum E]
theorem stated_on_extra (n : Nat) (h : ExtraClause n) : ExtraClause n := h

/--
error: R5: GPUCore.Tests.Release.stated_on_extra is @[stated_text] and reaches the clause GPUCore.Tests.Release.ExtraClause, whose derived entry TOY-EXTRA-DERIVED is not derived: a hypothesis of its proof GPUCore.Tests.Release.extra_proof (its head is Eq) is not a clause that holds one of its premises
-/
#guard_msgs in
#lint_strata stated_on_extra

/-- A toy entry derived from `statedEntry` by a proof with an extra binder of an empty type. -/
def emptyDerived : Entry :=
  { id := "TOY-EMPTY-DERIVED", kind := "mem",
    ev := .derived ["GPUCore.Tests.Release.statedEntry"] "GPUCore.Tests.Release.empty_proof",
    status := .active, dir := "equal" }

/-- A toy clause on `emptyDerived`: `n = 1`, which `StatedClause n` (`n = 0`) refutes. -/
@[clause emptyDerived]
def EmptyClause (n : Nat) : Prop := n = 1

/-- The proof of `emptyDerived`: its premise's clause and a binder `z : Empty`, which is not an
argument of the clause and proves anything. -/
@[stratum E]
theorem empty_proof (n : Nat) (z : Empty) (_h : StatedClause n) : EmptyClause n := Empty.elim z

/-- **Mutant.** A theorem advertised as resting on stated text that uses
`EmptyClause`, whose derived entry's proof takes a data binder the clause does not. -/
@[stated_text, stratum E]
theorem stated_on_empty (n : Nat) (h : EmptyClause n) : EmptyClause n := h

/--
error: R5: GPUCore.Tests.Release.stated_on_empty is @[stated_text] and reaches the clause GPUCore.Tests.Release.EmptyClause, whose derived entry TOY-EMPTY-DERIVED is not derived: the binder z : Empty of its proof GPUCore.Tests.Release.empty_proof is not a proposition and not an argument of its conclusion's clause
-/
#guard_msgs in
#lint_strata stated_on_empty

/-- A toy entry derived from `statedEntry` by a proof with an extra instance binder. -/
def instDerived : Entry :=
  { id := "TOY-INST-DERIVED", kind := "mem",
    ev := .derived ["GPUCore.Tests.Release.statedEntry"] "GPUCore.Tests.Release.inst_proof",
    status := .active, dir := "equal" }

/-- A toy clause on `instDerived`: `n = 1`, which `StatedClause n` (`n = 0`) refutes. -/
@[clause instDerived]
def InstClause (n : Nat) : Prop := n = 1

set_option linter.concreteInstances false in
/-- The proof of `instDerived`: its premise's clause and an instance binder `[Inhabited Empty]`,
which is not an argument of the clause and proves anything. -/
@[stratum E]
theorem inst_proof (n : Nat) [Inhabited Empty] (_h : StatedClause n) : InstClause n :=
  Empty.elim default

/-- **Mutant.** A theorem advertised as resting on stated text that uses
`InstClause`, whose derived entry's proof takes an instance binder the clause does not. -/
@[stated_text, stratum E]
theorem stated_on_inst (n : Nat) (h : InstClause n) : InstClause n := h

/--
error: R5: GPUCore.Tests.Release.stated_on_inst is @[stated_text] and reaches the clause GPUCore.Tests.Release.InstClause, whose derived entry TOY-INST-DERIVED is not derived: the binder inst✝ : Inhabited Empty of its proof GPUCore.Tests.Release.inst_proof is not a proposition and not an argument of its conclusion's clause
-/
#guard_msgs in
#lint_strata stated_on_inst

/-- A toy entry derived from `statedEntry` by `mid_proof`, with two holders, `MidZero` and
`MidOne`. -/
def midEntry : Entry :=
  { id := "TOY-MID", kind := "mem",
    ev := .derived ["GPUCore.Tests.Release.statedEntry"] "GPUCore.Tests.Release.mid_proof",
    status := .active, dir := "equal" }

/-- A toy entry derived from `midEntry` by `top_proof`. -/
def topEntry : Entry :=
  { id := "TOY-TOP", kind := "mem",
    ev := .derived ["GPUCore.Tests.Release.midEntry"] "GPUCore.Tests.Release.top_proof",
    status := .active, dir := "equal" }

/-- A toy clause holding `midEntry`: `n = 0`, the conclusion of its proof `mid_proof`. -/
@[clause midEntry]
def MidZero (n : Nat) : Prop := n = 0

/-- A second toy clause holding `midEntry`: `n = 1`, which its proof does not conclude. -/
@[clause midEntry]
def MidOne (n : Nat) : Prop := n = 1

/-- A toy clause holding `topEntry`: `n = 1`, which `StatedClause n` (`n = 0`) refutes. -/
@[clause topEntry]
def TopClause (n : Nat) : Prop := n = 1

/-- The proof of `midEntry`: from its premise's clause `StatedClause` to its holder `MidZero`. -/
@[stratum E]
theorem mid_proof (n : Nat) (h : StatedClause n) : MidZero n := h

/-- The proof of `topEntry`: from `midEntry`'s other holder `MidOne`, not the `MidZero` that
`mid_proof` concludes, to `TopClause`. -/
@[stratum E]
theorem top_proof (n : Nat) (h : MidOne n) : TopClause n := h

/-- **Mutant.** A theorem advertised as resting on stated text that uses
`TopClause`, whose two derivations pass one by one but do not compose: `mid_proof` concludes
`MidZero`, and `top_proof` assumes `MidOne`. At `n = 0` the stated premise holds and `TopClause`
does not. -/
@[stated_text, stratum E]
theorem stated_on_twoHolders (n : Nat) (h : TopClause n) : TopClause n := h

/--
error: R5: GPUCore.Tests.Release.stated_on_twoHolders is @[stated_text] and reaches the clause GPUCore.Tests.Release.TopClause, whose derived entry TOY-TOP is not derived: a hypothesis of its proof GPUCore.Tests.Release.top_proof is GPUCore.Tests.Release.MidOne, a clause that holds its premise GPUCore.Tests.Release.midEntry, but the proof of that premise concludes with GPUCore.Tests.Release.MidZero, so the two derivations do not compose
-/
#guard_msgs in
#lint_strata stated_on_twoHolders

/-- At `0` the stated premise of `TopClause` holds and `TopClause` does not. -/
example : StatedClause 0 ∧ ¬ TopClause 0 := ⟨rfl, fun h => absurd (show (0 : Nat) = 1 from h) (by decide)⟩

/-! Audit 106 H5: the hypothesis for a derived premise is the proposition that the premise's
proof concludes with, universe levels included (GPUCore/Lint.lean `concludesWith`). -/

/-- A toy entry derived from `statedEntry` by `univMid_proof`, at the universe level `0`. -/
def univMidEntry : Entry :=
  { id := "TOY-UNIV-MID", kind := "mem",
    ev := .derived ["GPUCore.Tests.Release.statedEntry"] "GPUCore.Tests.Release.univMid_proof",
    status := .active, dir := "equal" }

/-- A toy entry derived from `univMidEntry` by `univTop_proof`, at the universe level `1`. -/
def univTopEntry : Entry :=
  { id := "TOY-UNIV-TOP", kind := "mem",
    ev := .derived ["GPUCore.Tests.Release.univMidEntry"] "GPUCore.Tests.Release.univTop_proof",
    status := .active, dir := "equal" }

/-- A toy clause holding `univMidEntry`: every type of `Sort u` is a subsingleton, true at `u = 0`
(proof irrelevance) and false at `u = 1` (`Bool`). -/
@[clause univMidEntry]
def UnivMid.{u} (_n : Nat) : Prop := ∀ α : Sort u, Subsingleton α

/-- A toy clause holding `univTopEntry`: false. -/
@[clause univTopEntry]
def UnivTop (_n : Nat) : Prop := False

/-- The proof of `univMidEntry`: from `StatedClause` to `UnivMid` at the level `0`. -/
@[stratum E]
theorem univMid_proof (n : Nat) (_h : StatedClause n) : UnivMid.{0} n := fun _ => ⟨fun _ _ => rfl⟩

/-- The proof of `univTopEntry`: from `UnivMid` at the level `1`, which `univMid_proof` does not
conclude, to `UnivTop`. -/
@[stratum E]
theorem univTop_proof (n : Nat) (h : UnivMid.{1} n) : UnivTop n :=
  absurd (@Subsingleton.elim Bool (h Bool) true false) (by decide)

/-- **Mutant.** A theorem advertised as resting on stated text that uses `UnivTop`,
whose two derivations name the same clause `UnivMid` at the same argument but at two universe
levels, so they do not compose: at `0` the stated premise holds and `UnivTop` does not. -/
@[stated_text, stratum E]
theorem stated_on_univTop (n : Nat) (h : UnivTop n) : UnivTop n := h

/--
error: R5: GPUCore.Tests.Release.stated_on_univTop is @[stated_text] and reaches the clause GPUCore.Tests.Release.UnivTop, whose derived entry TOY-UNIV-TOP is not derived: a hypothesis of its proof GPUCore.Tests.Release.univTop_proof is UnivMid.{1} n, a clause that holds its premise GPUCore.Tests.Release.univMidEntry, but the proof GPUCore.Tests.Release.univMid_proof of that premise concludes with UnivMid.{0} n, which is not that proposition at reducible transparency, so the two derivations do not compose
-/
#guard_msgs in
#lint_strata stated_on_univTop

/-- At `0` the stated premise of `UnivTop` and `UnivMid.{0}` hold, and `UnivMid.{1}` and `UnivTop`
do not. -/
example : StatedClause 0 ∧ UnivMid.{0} 0 ∧ ¬ UnivMid.{1} 0 ∧ ¬ UnivTop 0 :=
  ⟨rfl, univMid_proof 0 rfl,
    fun h => absurd (@Subsingleton.elim Bool (h Bool) true false) (by decide), id⟩

/-- **Mutant.** A theorem advertised as resting on stated text whose final use of
`UnivMid` is at the level `1`, where it is false (the `example` above), while `UnivMid`'s only
entry is derived by `univMid_proof`, which concludes `UnivMid.{0} n`. -/
@[stated_text, stratum E]
theorem stated_on_univMid (n : Nat) (h : UnivMid.{1} n) : UnivMid.{1} n := h

/--
error: R5: GPUCore.Tests.Release.stated_on_univMid is @[stated_text] and uses the clause GPUCore.Tests.Release.UnivMid as UnivMid.{1} n, which no entry of it credits: the proof GPUCore.Tests.Release.univMid_proof of its derived entry TOY-UNIV-MID concludes with UnivMid.{0} n
-/
#guard_msgs in
#lint_strata stated_on_univMid

/-- `UnivMid` at the level `1`, under a definition that is no clause. -/
def UnivMidOne (n : Nat) : Prop := UnivMid.{1} n

/-- **Mutant.** The use of `stated_on_univMid` reached through the definition
`UnivMidOne`, whose value R5 walks at the levels of its use. -/
@[stated_text, stratum E]
theorem stated_on_univMidOne (n : Nat) (h : UnivMidOne n) : UnivMidOne n := h

/--
error: R5: GPUCore.Tests.Release.stated_on_univMidOne is @[stated_text] and uses the clause GPUCore.Tests.Release.UnivMid as UnivMid.{1} n in GPUCore.Tests.Release.UnivMidOne, which no entry of it credits: the proof GPUCore.Tests.Release.univMid_proof of its derived entry TOY-UNIV-MID concludes with UnivMid.{0} n
-/
#guard_msgs in
#lint_strata stated_on_univMidOne

/-- **Accepted.** The final use of `UnivMid` at the level `0`, which
`univMid_proof` concludes. -/
@[stated_text, stratum E]
theorem stated_on_univMid0 (n : Nat) (h : UnivMid.{0} n) : UnivMid.{0} n := h

/-- info: lint_strata: 1 declaration, no violation -/
#guard_msgs in
#lint_strata stated_on_univMid0

/-- A toy stated entry: the stated text of the tagged wrappers below. -/
def univWrapEntry : Entry :=
  { id := "TOY-UNIV-WRAP", kind := "mem", ev := .stated { doc := doc, sec := "toy", text := "toy" },
    status := .active, dir := "equal" }

/-- `UnivMid` at the level `1`, under a clause with a stated entry: a tagged
wrapper, false at every argument (the `example` above). -/
@[clause univWrapEntry]
def UnivMidWrapOne (n : Nat) : Prop := UnivMid.{1} n

/-- `UnivMid` at the level `0`, under a clause with a stated entry: a tagged
wrapper, true at every argument (`univMid_proof`). -/
@[clause univWrapEntry]
def UnivMidWrapZero (n : Nat) : Prop := UnivMid.{0} n

/-- **Mutant.** A theorem advertised as resting on stated text that uses
`UnivMid` at the level `0` directly, which `univMid_proof` concludes, and at the level `1` inside
the tagged wrapper `UnivMidWrapOne`: round 108 did not walk a clause's body, so the direct use
marked `UnivMid` used and the wrapped use was never checked. At `0` the direct use holds and the
wrapped one does not (the `example` above). -/
@[stated_text, stratum E]
theorem stated_on_univMidWrapOne (n : Nat) (h : UnivMid.{0} n ∧ UnivMidWrapOne n) :
    UnivMid.{0} n ∧ UnivMidWrapOne n := h

/--
error: R5: GPUCore.Tests.Release.stated_on_univMidWrapOne is @[stated_text] and uses the clause GPUCore.Tests.Release.UnivMid as UnivMid.{1} n in GPUCore.Tests.Release.UnivMidWrapOne, which no entry of it credits: the proof GPUCore.Tests.Release.univMid_proof of its derived entry TOY-UNIV-MID concludes with UnivMid.{0} n
-/
#guard_msgs in
#lint_strata stated_on_univMidWrapOne

/-- **Accepted.** The same shape with the tagged wrapper `UnivMidWrapZero`, whose
body uses `UnivMid` at the level `0`, which `univMid_proof` concludes: walking a clause's body at
the levels and arguments of its use credits a use that a derived entry proves. -/
@[stated_text, stratum E]
theorem stated_on_univMidWrapZero (n : Nat) (h : UnivMid.{0} n ∧ UnivMidWrapZero n) :
    UnivMid.{0} n ∧ UnivMidWrapZero n := h

/-- info: lint_strata: 1 declaration, no violation -/
#guard_msgs in
#lint_strata stated_on_univMidWrapZero

/-- At `0` the tagged wrapper `UnivMidWrapZero` holds and `UnivMidWrapOne` does not. -/
example : UnivMidWrapZero 0 ∧ ¬ UnivMidWrapOne 0 :=
  ⟨univMid_proof 0 rfl, fun h => absurd (@Subsingleton.elim Bool (h Bool) true false) (by decide)⟩

/-- A type that ignores its proposition: `Nat`, whatever the proposition. -/
def BinderTy (_ : Prop) : Type := Nat

/-- `UnivMid` at the level `1` in the annotation of a binder that an application consumes: declared `Nat → Prop`, the function `fun (_ : BinderTy (UnivMid.{1} 0)) =>
UnivMid.{0} 0`, whose application is its body. -/
def UnivMidBinderOne : Nat → Prop := fun (_ : BinderTy (UnivMid.{1} 0)) => UnivMid.{0} 0

/-- The twin of `UnivMidBinderOne` with the annotation at the level `0`. -/
def UnivMidBinderZero : Nat → Prop := fun (_ : BinderTy (UnivMid.{0} 0)) => UnivMid.{0} 0

/-- **Mutant.** A theorem advertised as resting on stated text through
`UnivMidBinderOne`: round 109 walked its value only applied to `n` (`Expr.beta`), which drops the
annotation `BinderTy (UnivMid.{1} 0)`, so the body's use at the level `0` marked `UnivMid` used and
the use at `1` (false, the `example` above) was never checked
(scratch/s110/a/verify/R109-M2.lean, logs/s110/a/verify-base.log). -/
@[stated_text, stratum E]
theorem stated_on_univMidBinderOne (n : Nat) (h : UnivMidBinderOne n) : UnivMidBinderOne n := h

/--
error: R5: GPUCore.Tests.Release.stated_on_univMidBinderOne is @[stated_text] and uses the clause GPUCore.Tests.Release.UnivMid as UnivMid.{1} 0 in GPUCore.Tests.Release.UnivMidBinderOne, which no entry of it credits: the proof GPUCore.Tests.Release.univMid_proof of its derived entry TOY-UNIV-MID concludes with UnivMid.{0} n
-/
#guard_msgs in
#lint_strata stated_on_univMidBinderOne

/-- **Accepted.** The same through `UnivMidBinderZero`, whose annotation and body
use `UnivMid` at the level `0`, which `univMid_proof` concludes. -/
@[stated_text, stratum E]
theorem stated_on_univMidBinderZero (n : Nat) (h : UnivMidBinderZero n) : UnivMidBinderZero n := h

/-- info: lint_strata: 1 declaration, no violation -/
#guard_msgs in
#lint_strata stated_on_univMidBinderZero

/-- Applied, each binder wrapper is its body `UnivMid.{0} 0`, which holds: the annotation is not
part of the proposition. -/
example (n : Nat) : UnivMidBinderOne n ∧ UnivMidBinderZero n :=
  ⟨univMid_proof 0 rfl, univMid_proof 0 rfl⟩

/-- A toy entry derived from `statedEntry` by `univAll_proof`, at every universe level. -/
def univAllEntry : Entry :=
  { id := "TOY-UNIV-ALL", kind := "mem",
    ev := .derived ["GPUCore.Tests.Release.statedEntry"] "GPUCore.Tests.Release.univAll_proof",
    status := .active, dir := "equal" }

/-- A toy entry derived from `univAllEntry` by `univNext_proof`, at the universe level `1`. -/
def univNextEntry : Entry :=
  { id := "TOY-UNIV-NEXT", kind := "mem",
    ev := .derived ["GPUCore.Tests.Release.univAllEntry"] "GPUCore.Tests.Release.univNext_proof",
    status := .active, dir := "equal" }

/-- A toy clause holding `univAllEntry`: every type of `Sort u` has an endomap, at every `u`. -/
@[clause univAllEntry]
def UnivAll.{u} (_n : Nat) : Prop := ∀ α : Sort u, Nonempty (α → α)

/-- A toy clause holding `univNextEntry`: `Bool` has an endomap. -/
@[clause univNextEntry]
def UnivNext (_n : Nat) : Prop := Nonempty (Bool → Bool)

/-- The proof of `univAllEntry`: from `StatedClause` to `UnivAll` at every universe level. -/
@[stratum E]
theorem univAll_proof.{u} (n : Nat) (_h : StatedClause n) : UnivAll.{u} n := fun _ => ⟨id⟩

/-- The proof of `univNextEntry`: from `UnivAll` at the level `1` to `UnivNext`. -/
@[stratum E]
theorem univNext_proof (n : Nat) (h : UnivAll.{1} n) : UnivNext n := h Bool

/-- **Accepted.** A theorem advertised as resting on stated text that uses
`UnivNext`: `univAll_proof` concludes `UnivAll` at every level, so at the level `1` that
`univNext_proof` assumes, and the derivations compose. -/
@[stated_text, stratum E]
theorem stated_on_univNext (n : Nat) (h : UnivNext n) : UnivNext n := h

/-- info: lint_strata: 1 declaration, no violation -/
#guard_msgs in
#lint_strata stated_on_univNext

/-- A toy clause on a derivation of a contradicted entry. -/
@[clause derivedContradicted]
def DerivedContradictedClause (n : Nat) : Prop := n = 0

/-- **Mutant.** A theorem that uses `DerivedContradictedClause`, derived from a contradicted
entry. -/
@[stratum E]
theorem uses_derived_contradicted (n : Nat) (h : DerivedContradictedClause n) :
    DerivedContradictedClause n := h

/--
error: R2: GPUCore.Tests.Release.uses_derived_contradicted reaches the clause GPUCore.Tests.Release.DerivedContradictedClause, derived from the entry GPUCore.Tests.Release.contradictedEntry, with the status {contradicted}
-/
#guard_msgs in
#lint_strata uses_derived_contradicted

/-- A toy entry whose premise names no declaration. -/
def derivedDangling : Entry :=
  { id := "TOY-DANGLING", kind := "mem",
    ev := .derived ["GPUCore.Tests.Release.noSuchEntry"] "a toy proof", status := .active,
    dir := "equal" }

/--
error: clause: the premise "GPUCore.Tests.Release.noSuchEntry" of the derived entry GPUCore.Tests.Release.derivedDangling names no registry entry
-/
#guard_msgs in
/-- **Mutant.** A clause on a derived entry with a dangling premise. -/
@[clause derivedDangling]
def DanglingClause (n : Nat) : Prop := n = 0

/-- A toy entry whose premise names the document `doc`, not an entry. -/
def derivedFromDoc : Entry :=
  { id := "TOY-FROM-DOC", kind := "mem", ev := .derived ["GPUCore.Tests.Release.doc"] "a toy proof",
    status := .active, dir := "equal" }

/--
error: clause: GPUCore.Tests.Release.doc is not of type `GPUCore.Entry`
-/
#guard_msgs in
/-- **Mutant.** A clause on a derived entry whose premise is not an entry. -/
@[clause derivedFromDoc]
def FromDocClause (n : Nat) : Prop := n = 0

/-- A toy derived entry with no premise. -/
def derivedFromNothing : Entry :=
  { id := "TOY-FROM-NOTHING", kind := "mem", ev := .derived [] "a toy proof", status := .active,
    dir := "equal" }

/--
error: clause: the derived entry GPUCore.Tests.Release.derivedFromNothing has no premise
-/
#guard_msgs in
/-- **Mutant.** A clause on a derived entry with no premise. -/
@[clause derivedFromNothing]
def FromNothingClause (n : Nat) : Prop := n = 0

/-- A toy entry derived from `cycleB`. -/
def cycleA : Entry :=
  { id := "TOY-CYCLE-A", kind := "mem",
    ev := .derived ["GPUCore.Tests.Release.cycleB"] "a toy proof", status := .active,
    dir := "equal" }

/-- A toy entry derived from `cycleA`. -/
def cycleB : Entry :=
  { id := "TOY-CYCLE-B", kind := "mem",
    ev := .derived ["GPUCore.Tests.Release.cycleA"] "a toy proof", status := .active,
    dir := "equal" }

/--
error: clause: the derivation of GPUCore.Tests.Release.cycleA is cyclic: GPUCore.Tests.Release.cycleA → GPUCore.Tests.Release.cycleB → GPUCore.Tests.Release.cycleA
-/
#guard_msgs in
/-- **Mutant.** A clause on a cyclic derivation. -/
@[clause cycleA]
def CycleClause (n : Nat) : Prop := n = 0

end GPUCore.Tests.Release
