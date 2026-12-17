module

public import GPUCore.Footprint
public import GPUCore.Lint
meta import Lean.Elab.Command

/-!
# Toys for the release-wide check

The registry entries, clauses and untagged theorems that GPUCoreTest/Release.lean imports, so
that `#lint_release` (GPUCore/Lint.lean) is tested on an imported module, as in a
release, where the theorems are exported as axioms and their declaration ranges are not
imported. Every registry entry here is a toy: the identifiers start with `TOY-` and the quotes are
placeholders. The entries are exposed, so that derived entries of another module can name them.

`#add_theorem n m` is a test-only generator: it adds the theorem `n` with the
statement and proof of the theorem `m` by `addDecl`, as a generator would, with no declaration
ranges. `gen_contradicted` and `gen_stated` are added so, and `#has_ranges` shows that they have
none, while the source theorems have them.

Audit 93 F2: names do not make a theorem generated. `proof_contradicted`, `proof_1` and
`match_x.reach` are source theorems, and `untagged_free.proof_1` and `match_x.gen_reach` are added
by `#add_theorem`, under the names Lean gives to abstracted proofs and matchers; each reaches a
clause, and GPUCoreTest/Release.lean shows that `#lint_release` rejects each. Lean's own
theorems, the equation lemma `contradictedCases.eq_1` and the constructor theorems of `MutA` and
`MutB`, are marked as generated (`#generated_for`); each is checked by R2, and, since the
declarations they were generated for are untagged, is rejected as unclassified too. The matcher `contradictedCases.match_1` is a definition, not subject to the check.

Audit 94 F3 (section "Abstracted proofs"): a theorem spelled as a proof abstracted out of a
declaration `p` is not waived for that, since a source theorem or a command can take the
spelling. `refPick.proof_1` (a source theorem) and `genPick.proof_1` (added by `#add_theorem`)
are rejected as unclassified, and so is Lean's own `contradictedPick._proof_1`, whose parent is
untagged; `taggedPick._proof_1`, abstracted out of a `@[stratum U]` definition whose footprint
holds its clause, is waived. `PredC.mk.inj`, a source theorem under the name of a constructor
theorem, is rejected, since it has declaration ranges.

Audit 95 F4 (section "Checked parents"): a theorem Lean marks as generated for a declaration `p`
is waived only where `p` is checked itself, as an abstracted one is. `PredC.mk.injEq`, added by
`#add_theorem` under a constructor theorem's name, is rejected, since `PredC.mk` is untagged, and
so are the theorems Lean generates for untagged declarations (`UntaggedS`, `PropS`,
`statedCases`, `MutA`, `MutB`); those of the tagged `TaggedS`, `TaggedPropS` and `taggedCases`
are waived, and so is `taggedCases.eq_5`, added by `#add_theorem` (the residual).

`#generated_for n₁ … nₖ` (test-only) prints, for each `nᵢ`, whether it is a released theorem and
the declaration Lean generated it for (`generatedFor?`).
-/

@[expose] public section

namespace GPUCore.Tests.Release

/-- The toy document of these tests, with a placeholder digest. -/
def doc : Doc := { key := "ptx-isa", version := "9.5, page dated 2026-11-02", digest := "toy" }

/-- A toy stated entry, active. -/
def statedEntry : Entry :=
  { id := "TOY-STATED", kind := "mem", ev := .stated { doc := doc, sec := "toy", text := "toy" },
    status := .active, dir := "equal" }

/-- A toy stated entry, contradicted. -/
def contradictedEntry : Entry :=
  { id := "TOY-CONTRADICTED", kind := "mem",
    ev := .stated { doc := doc, sec := "toy", text := "toy" },
    status := .contradicted "a toy observation", dir := "equal" }

/-- A toy reading, active. -/
def readingEntry : Entry :=
  { id := "TOY-READING", kind := "mem", ev := .reading [] "a toy gloss", status := .active,
    dir := "reading" }

/-- A toy clause with the stated entry `statedEntry`. -/
@[clause statedEntry]
def StatedClause (n : Nat) : Prop := n = 0

/-- A toy clause with the contradicted entry `contradictedEntry`. -/
@[clause contradictedEntry]
def ContradictedClause (n : Nat) : Prop := n = 0

/-- **Mutant.** An untagged theorem that uses the contradicted clause `ContradictedClause`. -/
theorem untagged_contradicted (n : Nat) (h : ContradictedClause n) : ContradictedClause n := h

/-- **Mutant.** An untagged theorem that uses the stated clause `StatedClause`. -/
theorem untagged_stated (n : Nat) (h : StatedClause n) : StatedClause n := h

/-- **Not subject.** An untagged theorem that reaches no clause. -/
theorem untagged_free (n : Nat) : n = n := rfl

/-- **Not subject.** A private theorem that uses the stated clause `StatedClause`: it is not
released. -/
private theorem private_stated (n : Nat) (h : StatedClause n) : StatedClause n := h

/-- **Not subject.** A definition that uses the stated clause `StatedClause`. -/
def statedPred : Nat → Prop := StatedClause

mutual

/-- A toy type, mutual with `MutB`: a `MutA` holds a `MutB`. -/
inductive MutA where
  /-- A `MutA` from a `MutB`. -/
  | ofB (b : MutB)

/-- A toy type, mutual with `MutA`: a `MutB` holds a `MutA` or a proof of
`ContradictedClause 0`. -/
inductive MutB where
  /-- A `MutB` from a `MutA`. -/
  | ofA (a : MutA)
  /-- A `MutB` from a proof of the contradicted clause. -/
  | ofClause (h : ContradictedClause 0)

end

/-- **Mutant.** An untagged theorem over `MutA` alone, which reaches the contradicted clause
`ContradictedClause` through `MutB`. -/
theorem untagged_mutA (a : MutA) : a = a := rfl

open Lean Elab Command in
/-- `#add_theorem n m`: add the theorem `n`, in the current namespace, with the statement and
proof of the theorem `m` of the current module, by `addDecl`, as a generator would: with no
declaration ranges and no docstring. A test-only command. -/
syntax (name := addTheorem) "#add_theorem " ident ident : command

open Lean Elab Command in
/-- Elaborate `#add_theorem n m`. -/
@[command_elab addTheorem] meta def elabAddTheorem : CommandElab := fun stx => liftCoreM do
  let n := (← getCurrNamespace) ++ stx[1].getId
  let m ← realizeGlobalConstNoOverloadWithInfo stx[2]
  let some (.thmInfo v) := ((← getEnv).setExporting false).find? m
    | throwError "add_theorem: {m} is not a theorem of the current module"
  addDecl (.thmDecl { v with name := n })

open Lean Elab Command in
/-- `#has_ranges n₁ … nₖ`: whether each declaration `nᵢ` has declaration ranges. A test-only
command. -/
syntax (name := hasRanges) "#has_ranges" (ppSpace ident)+ : command

open Lean Elab Command in
/-- Elaborate `#has_ranges n₁ … nₖ`: an information message for each declaration. -/
@[command_elab hasRanges] meta def elabHasRanges : CommandElab := fun stx => do
  for id in stx[1].getArgs do
    let n ← liftCoreM <| realizeGlobalConstNoOverloadWithInfo id
    let r := if (← findDeclarationRanges? n).isSome then "declaration ranges" else
      "no declaration ranges"
    logInfo m!"{n}: {r}"

/-! **Mutants.** `gen_contradicted`, added by `#add_theorem` with the statement and
proof of `untagged_contradicted`, reaches the contradicted clause `ContradictedClause`;
`gen_stated`, with those of `untagged_stated`, reaches the stated clause `StatedClause`. Neither
has declaration ranges. -/

#add_theorem gen_contradicted untagged_contradicted
#add_theorem gen_stated untagged_stated

/--
info: GPUCore.Tests.Release.gen_contradicted: no declaration ranges
---
info: GPUCore.Tests.Release.gen_stated: no declaration ranges
---
info: GPUCore.Tests.Release.untagged_contradicted: declaration ranges
-/
#guard_msgs in
#has_ranges gen_contradicted gen_stated untagged_contradicted

/-! ## Names do not make a theorem generated -/

/-- **Mutant.** An untagged source theorem named as Lean names an abstracted proof, which uses the
contradicted clause `ContradictedClause`. -/
theorem proof_contradicted (n : Nat) (h : ContradictedClause n) : ContradictedClause n := h

/-- **Mutant.** An untagged source theorem named `proof_1`, which uses the stated clause
`StatedClause`. -/
theorem proof_1 (n : Nat) (h : StatedClause n) : StatedClause n := h

namespace match_x

/-- **Mutant.** An untagged source theorem in a namespace named as Lean names a matcher, which
uses the stated clause `StatedClause`. -/
theorem reach (n : Nat) (h : StatedClause n) : StatedClause n := h

end match_x

/-! **Mutants.** `untagged_free.proof_1`, named as a proof abstracted out of `untagged_free`
(which does not mention it), and `match_x.gen_reach`, in the namespace `match_x`, added by
`#add_theorem` with the statement and proof of `untagged_stated`, with no declaration ranges. -/

#add_theorem untagged_free.proof_1 untagged_stated
#add_theorem match_x.gen_reach untagged_stated

/--
info: GPUCore.Tests.Release.untagged_free.proof_1: no declaration ranges
---
info: GPUCore.Tests.Release.match_x.gen_reach: no declaration ranges
-/
#guard_msgs in
#has_ranges untagged_free.proof_1 match_x.gen_reach

/-- **Untagged parent.** A definition with a proof of the contradicted clause inside it, which
Lean abstracts out of it as the theorem `contradictedPick._proof_1 : ContradictedClause 0` (the
`id` gives the proof that type; a bare `rfl` would give it `0 = 0`, which reaches no clause). Its
abstracted proof and its equation lemma are rejected as unclassified, since it is untagged. -/
def contradictedPick : {m : Nat // ContradictedClause m} := ⟨0, id rfl⟩

/-- **Untagged parent.** A definition by cases over a proof of the contradicted clause, with its
matcher `contradictedCases.match_1` and its equation lemmas `contradictedCases.eq_1` and
`contradictedCases.eq_2`, which are rejected as unclassified, since it is untagged. -/
def contradictedCases : (n : Nat) → ContradictedClause n → Nat
  | 0, _ => 0
  | _ + 1, _ => 1

/-! ## Abstracted proofs

Nothing unforgeable marks a proof that Lean abstracts out of a declaration `p`: `refPick.proof_1`
is a source theorem and `genPick.proof_1` one that `#add_theorem` adds, and each is used by a
source definition, `refPick` or `genPick`, as Lean's `p._proof_N` are by `p`. Each reaches the
stated clause `StatedClause`, and GPUCoreTest/Release.lean shows that `#lint_release` rejects
each as unclassified, as it does Lean's own `contradictedPick._proof_1`, whose parent is untagged.
The positive case: `taggedPick._proof_1`, a proof Lean abstracts out of the `@[stratum U]`
definition `taggedPick`, on which the rules run, is not reported. The matcher
`statedCases.match_1` of a definition by cases over a proof of `StatedClause` is a definition,
not subject to the check; its equation lemmas `statedCases.eq_1` and `statedCases.eq_2` are
rejected as unclassified since `statedCases` is untagged. -/

/-- **Mutant.** A source theorem named as Lean names a proof abstracted out of
`refPick`, which uses the stated clause `StatedClause`. -/
theorem refPick.proof_1 : StatedClause 0 := rfl

/-- **Mutant.** An untagged source definition, written after `refPick.proof_1`,
whose value uses it. -/
def refPick : {m : Nat // StatedClause m} := ⟨0, refPick.proof_1⟩

/-- A private theorem of `StatedClause 0`, which `#add_theorem` copies; it is not released. -/
private theorem stated_zero : StatedClause 0 := rfl

/-! **Mutant.** `genPick.proof_1`, added by `#add_theorem` with the statement and
proof of `stated_zero`, with no declaration ranges, and used by the untagged definition
`genPick`. -/

#add_theorem genPick.proof_1 stated_zero

/-- **Mutant.** An untagged definition whose value uses `genPick.proof_1`. -/
def genPick : {m : Nat // StatedClause m} := ⟨0, genPick.proof_1⟩

/--
info: GPUCore.Tests.Release.refPick.proof_1: declaration ranges
---
info: GPUCore.Tests.Release.genPick.proof_1: no declaration ranges
-/
#guard_msgs in
#has_ranges refPick.proof_1 genPick.proof_1

/-- **Positive.** A `@[stratum U]` definition with a proof of the stated clause
inside it, which Lean abstracts out of it as the theorem `taggedPick._proof_1 : StatedClause 0`;
the rules run on `taggedPick`, whose footprint holds the clause. -/
@[stratum U] def taggedPick : {m : Nat // StatedClause m} := ⟨0, id rfl⟩

/-- A toy inductive predicate on the stated clause: Lean generates no injectivity theorems for its
constructor `PredC.mk`. -/
inductive PredC : Prop where
  /-- A `PredC` from a proof of the stated clause. -/
  | mk (h : StatedClause 0)

/-- **Mutant.** A source theorem named as Lean names a constructor's injectivity theorem, where
Lean generated none, which uses the stated clause `StatedClause`. -/
theorem PredC.mk.inj (h : StatedClause 0) : StatedClause 0 := h

/-! **Mutant.** `PredC.mk.injEq`, added by `#add_theorem` with the statement and
proof of `stated_zero`, with no declaration ranges: a command can take the name of a theorem Lean
generates, and `leanParent?` names `PredC.mk` for it, but `#lint_release` rejects it as
unclassified, since `PredC.mk` has no stratum and no `@[stated_text]`. -/

#add_theorem PredC.mk.injEq stated_zero

/-- **Untagged parent.** A definition by cases over a proof of the stated clause, with its matcher
`statedCases.match_1` and its equation lemmas `statedCases.eq_1` and `statedCases.eq_2`, which are
rejected as unclassified, since it is untagged. -/
def statedCases : (n : Nat) → StatedClause n → Nat
  | 0, _ => 0
  | _ + 1, _ => 1

open Lean Elab Command in
/-- `#generated_for n₁ … nₖ`: for each declaration `nᵢ`, whether it is a released theorem
(`isReleasedTheorem`), the declaration Lean generated it for (`generatedFor?`), and the
declaration it is spelled as abstracted out of (`abstractedFor?`), if any. A test-only command. -/
syntax (name := generatedForCmd) "#generated_for" (ppSpace ident)+ : command

open Lean Elab Command in
/-- Elaborate `#generated_for n₁ … nₖ`: an information message for each declaration. -/
@[command_elab generatedForCmd] meta def elabGeneratedFor : CommandElab := fun stx => do
  for id in stx[1].getArgs do
    let n ← liftCoreM <| realizeGlobalConstNoOverloadWithInfo id
    let env ← getEnv
    let kind := if isReleasedTheorem env n then "released theorem" else "not a released theorem"
    let gen := match generatedFor? env n with
      | some p => s!"generated for {p}"
      | none => "not generated"
    let abs := match abstractedFor? env n with
      | some p => s!", spelled as abstracted out of {p}"
      | none => ""
    logInfo m!"{n}: {kind}, {gen}{abs}"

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
-/
#guard_msgs in
#generated_for proof_contradicted proof_1 match_x.reach untagged_free.proof_1 match_x.gen_reach

section
-- `#generated_for` names Lean's auxiliary declarations on purpose.
set_option linter.auxLemma false

/--
info: GPUCore.Tests.Release.contradictedPick._proof_1: released theorem, not generated, spelled as abstracted out of GPUCore.Tests.Release.contradictedPick
---
info: GPUCore.Tests.Release.contradictedCases.match_1: not a released theorem, not generated
---
info: GPUCore.Tests.Release.contradictedCases.eq_1: released theorem, generated for GPUCore.Tests.Release.contradictedCases
---
info: GPUCore.Tests.Release.MutA.ofB.injEq: released theorem, generated for GPUCore.Tests.Release.MutA.ofB
---
info: GPUCore.Tests.Release.MutA.ofB.inj: released theorem, generated for GPUCore.Tests.Release.MutA.ofB
---
info: GPUCore.Tests.Release.MutB.ofClause.sizeOf_spec: released theorem, generated for GPUCore.Tests.Release.MutB.ofClause
---
info: GPUCore.Tests.Release.MutA.brecOn.eq: released theorem, generated for GPUCore.Tests.Release.MutA.brecOn
---
info: GPUCore.Tests.Release.untagged_mutA: released theorem, not generated
-/
#guard_msgs in
#generated_for contradictedPick._proof_1 contradictedCases.match_1 contradictedCases.eq_1
  MutA.ofB.injEq MutA.ofB.inj MutB.ofClause.sizeOf_spec MutA.brecOn.eq untagged_mutA

/--
info: GPUCore.Tests.Release.refPick.proof_1: released theorem, not generated, spelled as abstracted out of GPUCore.Tests.Release.refPick
---
info: GPUCore.Tests.Release.genPick.proof_1: released theorem, not generated, spelled as abstracted out of GPUCore.Tests.Release.genPick
---
info: GPUCore.Tests.Release.taggedPick._proof_1: released theorem, not generated, spelled as abstracted out of GPUCore.Tests.Release.taggedPick
---
info: GPUCore.Tests.Release.statedCases.match_1: not a released theorem, not generated
---
info: GPUCore.Tests.Release.statedCases.eq_1: released theorem, generated for GPUCore.Tests.Release.statedCases
---
info: GPUCore.Tests.Release.statedCases.eq_2: released theorem, generated for GPUCore.Tests.Release.statedCases
---
info: GPUCore.Tests.Release.PredC.mk.inj: released theorem, not generated
---
info: GPUCore.Tests.Release.PredC.mk.injEq: released theorem, generated for GPUCore.Tests.Release.PredC.mk
-/
#guard_msgs in
#generated_for refPick.proof_1 genPick.proof_1 taggedPick._proof_1 statedCases.match_1
  statedCases.eq_1 statedCases.eq_2 PredC.mk.inj PredC.mk.injEq

/--
info: GPUCore.Tests.Release.MutA.ofB.inj: no declaration ranges
---
info: GPUCore.Tests.Release.MutA.ofB.injEq: no declaration ranges
---
info: GPUCore.Tests.Release.MutB.ofClause.sizeOf_spec: no declaration ranges
---
info: GPUCore.Tests.Release.MutA.brecOn.eq: no declaration ranges
---
info: GPUCore.Tests.Release.PredC.mk.inj: declaration ranges
---
info: GPUCore.Tests.Release.PredC.mk.injEq: no declaration ranges
-/
#guard_msgs in
#has_ranges MutA.ofB.inj MutA.ofB.injEq MutB.ofClause.sizeOf_spec MutA.brecOn.eq PredC.mk.inj
  PredC.mk.injEq

end

/-! ## Checked parents

A theorem that Lean marks as generated for a declaration `p` is waived only where `p` is checked
itself (not private, with a stratum or `@[stated_text]`, and reaching every clause the theorem
reaches), as a theorem spelled as abstracted out of `p` is. The cases, each of
which reaches the stated clause `StatedClause`, and how GPUCoreTest/Release.lean shows that
`#lint_release` treats them:

* the constructor theorems of `UntaggedS.mk` and the projection `UntaggedS.h` (of a structure
  whose field reaches the clause) are rejected as unclassified, and those of `TaggedS.mk` and
  `TaggedS.h`, under the `@[stratum U]` constructor `TaggedS.mk` and structure `TaggedS`, are
  waived;
* the projection `PropS.h` of the untagged structure `PropS` in `Prop` is rejected, and the
  projection `TaggedPropS.h` of the `@[stratum U]` structure `TaggedPropS` is waived;
* the equation lemmas of the untagged `statedCases` are rejected (GPUCoreTest/Release.lean),
  and those of the `@[stratum U]` definition `taggedCases` are waived;
* the matchers `statedCases.match_1` and `taggedCases.match_1` are definitions, and their
  equation lemmas, which `#generated_for` realizes here, are private (Lean names them under the
  private prefix of this module), so none is subject to the check;
* the proofs abstracted out of declarations (`contradictedPick._proof_1`,
  `taggedPick._proof_1`) are as in section "Abstracted proofs".

**Residual.** `taggedCases.eq_5`, added by `#add_theorem` with the statement and proof of
`stated_zero` under a name that Lean reserves for an equation lemma of `taggedCases` (which has
three), is waived: a command can still forge a generated theorem, but only under a checked parent
whose footprint holds every clause it reaches. -/

/-- **Mutant.** A toy structure whose field reaches the stated clause, untagged,
with an untagged constructor; Lean generates `UntaggedS.mk.inj`, `UntaggedS.mk.injEq` and
`UntaggedS.mk.sizeOf_spec` for `UntaggedS.mk` and the projection `UntaggedS.h` (a theorem, since
the field is a proof) for `UntaggedS`, each of which reaches the clause. -/
structure UntaggedS where
  /-- The number. -/
  n : Nat
  /-- The stated clause at `n`. -/
  h : StatedClause n

/-- **Positive.** A toy structure whose field reaches the stated clause,
`@[stratum U]`, as its constructor `TaggedS.mk` is, so that the rules run on both: Lean generates
the constructor theorems for `TaggedS.mk` and the projection `TaggedS.h` (a theorem, since the
field is a proof) for `TaggedS`. -/
@[stratum U]
structure TaggedS where
  /-- The number. -/
  n : Nat
  /-- The stated clause at `n`. -/
  h : StatedClause n

attribute [stratum U] TaggedS.mk

/-- **Mutant.** A toy structure in `Prop` whose field is the stated clause, untagged;
its projection `PropS.h` is a theorem that reaches the clause. -/
structure PropS : Prop where
  /-- The stated clause at 0. -/
  h : StatedClause 0

/-- **Positive.** A toy structure in `Prop` whose field is the stated clause,
`@[stratum U]`, so that the rules run on it; its projection is `TaggedPropS.h`. -/
@[stratum U]
structure TaggedPropS : Prop where
  /-- The stated clause at 0. -/
  h : StatedClause 0

/-- **Positive.** A `@[stratum U]` definition by cases over a proof of the stated
clause, with its matcher `taggedCases.match_1` and its equation lemmas `taggedCases.eq_1`,
`taggedCases.eq_2` and `taggedCases.eq_3`. Its patterns differ from those of `statedCases`, since
Lean reuses a matcher of the same shape. -/
@[stratum U]
def taggedCases : (n : Nat) → StatedClause n → Nat
  | 0, _ => 0
  | 1, _ => 1
  | _ + 2, _ => 2

#add_theorem taggedCases.eq_5 stated_zero

section
-- `#generated_for` names Lean's auxiliary declarations on purpose.
set_option linter.auxLemma false

/-! `#generated_for` realizes the equation lemmas of the definitions and of the matchers. -/

/--
info: GPUCore.Tests.Release.UntaggedS.mk.inj: released theorem, generated for GPUCore.Tests.Release.UntaggedS.mk
---
info: GPUCore.Tests.Release.UntaggedS.mk.injEq: released theorem, generated for GPUCore.Tests.Release.UntaggedS.mk
---
info: GPUCore.Tests.Release.UntaggedS.mk.sizeOf_spec: released theorem, generated for GPUCore.Tests.Release.UntaggedS.mk
---
info: GPUCore.Tests.Release.TaggedS.mk.inj: released theorem, generated for GPUCore.Tests.Release.TaggedS.mk
---
info: GPUCore.Tests.Release.TaggedS.mk.injEq: released theorem, generated for GPUCore.Tests.Release.TaggedS.mk
---
info: GPUCore.Tests.Release.TaggedS.mk.sizeOf_spec: released theorem, generated for GPUCore.Tests.Release.TaggedS.mk
---
info: GPUCore.Tests.Release.PropS.h: released theorem, generated for GPUCore.Tests.Release.PropS
---
info: GPUCore.Tests.Release.TaggedPropS.h: released theorem, generated for GPUCore.Tests.Release.TaggedPropS
---
info: GPUCore.Tests.Release.taggedCases.eq_1: released theorem, generated for GPUCore.Tests.Release.taggedCases
---
info: GPUCore.Tests.Release.taggedCases.eq_3: released theorem, generated for GPUCore.Tests.Release.taggedCases
---
info: _private.GPUCoreTest.ReleaseToys.0.GPUCore.Tests.Release.statedCases.match_1.eq_1: released theorem, generated for _private.GPUCoreTest.ReleaseToys.0.GPUCore.Tests.Release.statedCases.match_1
---
info: _private.GPUCoreTest.ReleaseToys.0.GPUCore.Tests.Release.taggedCases.match_1.eq_1: released theorem, generated for _private.GPUCoreTest.ReleaseToys.0.GPUCore.Tests.Release.taggedCases.match_1
---
info: GPUCore.Tests.Release.taggedCases.eq_5: released theorem, generated for GPUCore.Tests.Release.taggedCases
-/
#guard_msgs in
#generated_for UntaggedS.mk.inj UntaggedS.mk.injEq UntaggedS.mk.sizeOf_spec TaggedS.mk.inj
  TaggedS.mk.injEq TaggedS.mk.sizeOf_spec PropS.h TaggedPropS.h taggedCases.eq_1 taggedCases.eq_3
  statedCases.match_1.eq_1 taggedCases.match_1.eq_1 taggedCases.eq_5

/--
info: GPUCore.Tests.Release.TaggedS.mk.injEq: no declaration ranges
---
info: GPUCore.Tests.Release.taggedCases.eq_5: no declaration ranges
-/
#guard_msgs in
#has_ranges TaggedS.mk.injEq taggedCases.eq_5

end

end GPUCore.Tests.Release
