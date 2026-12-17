module

public import GPUCoreTest.FootprintToys

/-!
# The strata linter on derived evidence

Rules R1, R3 and R4 read a clause's derived entries through their ancestors (`clauseAncestors`,
GPUCore/Footprint.lean), as R2 and R5 do, and a clause with a numeric ancestor is a numeric
clause, whose operation keys R4 checks. Each mutant below is a clause whose own entry is an
active derived entry of kind `"mem"`, so that only its ancestry carries the fault, and is rejected
with its exact message:

* R1: a U theorem over a clause derived from an active progress entry (kind `"prog"`), one over a
  clause derived from the entry of a liveness-only memory-fairness clause, and one over a clause
  derived from a resource-availability entry (kind `"res"`) that is not a stated resource-safety
  rule;
* R3: a theorem over a clause derived from a denied entry, with no `Hangs` companion;
* R4: a theorem over a clause derived from a measured entry whose experiment has no UUID;
* R4's keys: theorems over clauses derived from a numeric entry (kind `"num"`), one naming no
  operation key and one naming a key without its ISA.

Each has an accepted counterpart: a U theorem over a clause derived from a stated `"mem"` entry
(R1), a theorem over a clause derived from a denied entry whose module has a `Hangs` companion
(R3), one over a clause derived from a measured entry with a full experiment (R4), and one over a
clause derived from a numeric entry that names a full key (R4's keys). Every registry entry here
is a toy: the identifiers start with `TOY-` and the quotes are placeholders.
-/

public section

namespace GPUCore.Tests.Derived

open GPUCore.Tests.Footprint

/-- The toy document of these tests, with a placeholder digest. The entries of a clause are read
when `@[clause]` is applied, so the documents and experiments they name are declared here, where
their bodies are visible. -/
def doc : Doc := { key := "ptx-isa", version := "9.5, page dated 2026-11-02", digest := "toy" }

/-- A toy quote of `doc`. -/
def quote : Quote := { doc := doc, sec := "toy", text := "toy" }

/-- A toy experiment, every field a placeholder. -/
def fullRun : Experiment :=
  { device := "toy", uuid := "toy", arch := "toy", toolkit := "toy", driver := "toy",
    compiler := "toy", date := "toy", sampling := "toy", source := "toy", dataHash := "toy" }

/-- `fullRun` without its UUID. -/
def noUuidRun : Experiment := { fullRun with uuid := "" }

/-! ## R1 -/

/-- A toy progress premise (kind `"prog"`): stated, active. -/
def progStated : Entry :=
  { id := "TOY-PROG", kind := "prog", ev := .stated quote, status := .active, dir := "equal" }

/-- A toy memory-model entry (kind `"mem"`): stated, active. -/
def memStated : Entry :=
  { id := "TOY-MEM", kind := "mem", ev := .stated quote, status := .active, dir := "equal" }

/-- A toy entry of kind `"mem"`, derived from the progress premise `progStated`. -/
def fromProg : Entry :=
  { id := "TOY-FROM-PROG", kind := "mem",
    ev := .derived ["GPUCore.Tests.Derived.progStated"] "a toy proof", status := .active,
    dir := "equal" }

/-- A toy entry of kind `"mem"`, derived from the stated entry `memStated`. -/
def fromMem : Entry :=
  { id := "TOY-FROM-MEM", kind := "mem",
    ev := .derived ["GPUCore.Tests.Derived.memStated"] "a toy proof", status := .active,
    dir := "equal" }

/-- A toy clause derived from a progress premise: the wait returns at or after the arrival. -/
@[clause fromProg]
def FromProg (X : ToyExec) : Prop := X.arrive ≤ X.wait

/-- A toy clause derived from a stated memory-model entry: the write comes before the arrival. -/
@[clause fromMem]
def FromMem (X : ToyExec) : Prop := X.write < X.arrive

/-- **R1 mutant.** A U theorem over `FromProg`, derived from a progress premise. -/
@[stratum U]
theorem u_from_prog (X : ToyExec) (h : FromProg X) : FromProg X := h

/--
error: R1: GPUCore.Tests.Derived.u_from_prog is @[stratum U] and reaches the clause GPUCore.Tests.Derived.FromProg, derived from the entry GPUCore.Tests.Derived.progStated, of kind prog, a progress or availability entry
-/
#guard_msgs in
#lint_strata u_from_prog

/-- **Accepted (R1).** A U theorem over `FromMem`, derived from a stated memory-model entry. -/
@[stratum U]
theorem u_from_mem (X : ToyExec) (h : FromMem X) : FromMem X := h

/-- info: lint_strata: 1 declaration, no violation -/
#guard_msgs in
#lint_strata u_from_mem

/-- A toy memory-fairness entry (kind `"mem"`): stated, active. -/
def memFairStated : Entry :=
  { id := "TOY-MEM-FAIR", kind := "mem", ev := .stated quote, status := .active, dir := "equal" }

/-- A toy memory-fairness clause, liveness-only: the wait returns at or after the arrival. -/
@[clause memFairStated, liveness_only]
def MemFairToy (X : ToyExec) : Prop := X.arrive ≤ X.wait

/-- A toy entry of kind `"mem"`, derived from `memFairStated`, the entry of the liveness-only
clause `MemFairToy`. -/
def fromMemFair : Entry :=
  { id := "TOY-FROM-MEM-FAIR", kind := "mem",
    ev := .derived ["GPUCore.Tests.Derived.memFairStated"] "a toy proof", status := .active,
    dir := "equal" }

/-- A toy clause derived from the entry of a memory-fairness clause. -/
@[clause fromMemFair]
def FromMemFair (X : ToyExec) : Prop := X.arrive ≤ X.wait

/-- **R1 mutant.** A U theorem over `FromMemFair`, derived from the entry of the liveness-only
clause `MemFairToy`. -/
@[stratum U]
theorem u_from_mem_fair (X : ToyExec) (h : FromMemFair X) : FromMemFair X := h

/--
error: R1: GPUCore.Tests.Derived.u_from_mem_fair is @[stratum U] and reaches the clause GPUCore.Tests.Derived.FromMemFair, derived from the entry GPUCore.Tests.Derived.memFairStated of the liveness-only GPUCore.Tests.Derived.MemFairToy
-/
#guard_msgs in
#lint_strata u_from_mem_fair

/-- A toy resource-availability entry (kind `"res"`, as RES-EXT): a reading, active. -/
def resReading : Entry :=
  { id := "TOY-RES-AVAIL", kind := "res", ev := .reading [quote] "a toy gloss", status := .active,
    dir := "reading" }

/-- A toy entry of kind `"mem"`, derived from the resource-availability entry `resReading`. -/
def fromRes : Entry :=
  { id := "TOY-FROM-RES", kind := "mem",
    ev := .derived ["GPUCore.Tests.Derived.resReading"] "a toy proof", status := .active,
    dir := "equal" }

/-- A toy clause derived from a resource-availability entry. -/
@[clause fromRes]
def FromRes (X : ToyExec) : Prop := X.arrive ≤ X.wait

/-- **R1 mutant.** A U theorem over `FromRes`, derived from a resource-availability entry. -/
@[stratum U]
theorem u_from_res (X : ToyExec) (h : FromRes X) : FromRes X := h

/--
error: R1: GPUCore.Tests.Derived.u_from_res is @[stratum U] and reaches the clause GPUCore.Tests.Derived.FromRes, derived from the entry GPUCore.Tests.Derived.resReading, of kind res, and the clause is not a stated resource-safety rule or release condition
-/
#guard_msgs in
#lint_strata u_from_res

/-! ## R3 -/

/-- A toy denied entry (kind `"mem"`), active. -/
def deniedEntry : Entry :=
  { id := "TOY-DENIED", kind := "mem", ev := .denied quote, status := .active, dir := "equal" }

/-- A toy entry of kind `"mem"`, derived from the denied entry `deniedEntry`. -/
def fromDenied : Entry :=
  { id := "TOY-FROM-DENIED", kind := "mem",
    ev := .derived ["GPUCore.Tests.Derived.deniedEntry"] "a toy proof", status := .active,
    dir := "equal" }

/-- A second toy entry of kind `"mem"`, derived from the denied entry `deniedEntry`. -/
def fromDeniedHung : Entry :=
  { id := "TOY-FROM-DENIED-HUNG", kind := "mem",
    ev := .derived ["GPUCore.Tests.Derived.deniedEntry"] "a toy proof", status := .active,
    dir := "equal" }

/-- A toy clause derived from a denied entry, with no companion: the read comes before the
write. -/
@[clause fromDenied]
def FromDenied (X : ToyExec) : Prop := X.read < X.write

/-- A toy clause derived from a denied entry, whose companion is `from_denied_hangs`: the read
comes before the write. -/
@[clause fromDeniedHung]
def FromDeniedHung (X : ToyExec) : Prop := X.read < X.write

/-- **R3 mutant.** A theorem over `FromDenied`, derived from a denied entry, in a module with no
`Hangs` declaration that reaches it. -/
@[stratum E]
theorem uses_from_denied (X : ToyExec) (h : FromDenied X) : FromDenied X := h

/--
error: R3: GPUCore.Tests.Derived.uses_from_denied reaches the clause GPUCore.Tests.Derived.FromDenied, derived from the denied entry GPUCore.Tests.Derived.deniedEntry, and its module GPUCoreTest.Derived has no companion of it: a @[stratum L] Hangs or HangsAtTops declaration without an R6 violation that reaches it and establishes a hang at it, with no hang claim in its binders, and either no premise, binders certified inhabited and a statement that reads it, or no premise, no launch or execution among its binders, binders certified inhabited and a proof that applies such a declaration or an introduction rule of a hang at it, one whose premises are about a launch or execution it takes alone and one of which asserts it of them (a binder is a premise, or a launch or execution, when its type is, unfolds to (at any of up to 1024 steps), returns or holds in a field of a constructor that can produce it, of any inductive type and to 4 levels, a proof, or a launch or execution; binders are certified inhabited when there is none, when instance search finds Nonempty of each in turn, or when a theorem of any module states their existential closure); or a separation, a @[stratum E] or @[stratum L] declaration that reaches it and concludes Hangs Sem Sp PM ∧ ¬ M.Fair X under a progress model M that reads it, with no hang claim and no binder of a provably empty type in its binders, no premise that reaches M, premises that supply every condition of the hang at X, and premises about a launch, execution or agent it takes alone, X among them, one of which asserts it of them, and a theorem of any module that states, up to definitional equality, the existential closure of its premises, so that they hold together (a reading: REDESIGN.md does not define the Fails companion, so only Hangs counts)
-/
#guard_msgs in
#lint_strata uses_from_denied

/-- The toy execution space of `GPUCoreTest/FootprintToys.lean`, complete exactly when
`FromDeniedHung` holds. Its body is exposed, as `toySpace`'s is. -/
@[expose] def hungSpace : ExecSpace := { toySpace with complete := fun X => FromDeniedHung X }

/-- The toy semantics over `hungSpace`, as `toySem`. -/
def hungSem : Semantics hungSpace :=
  { execs := fun _ => Set.univ, Race := fun _ => False,
    rule := fun _ =>
      ⟨FloatLib.Floats.Formats.BinaryInterchange.FloatFormat.binary32, .unspecified⟩ }

/-- The toy specification over `hungSpace`, as `toySpec`. -/
def hungSpec : Spec hungSpace :=
  { admits := Set.univ, Meets := fun _ _ => True, blockingOnly := False, bound := fun _ => 0 }

/-- The toy progress model over `hungSpace`, as `toyPM`. -/
def hungPM : ProgressModel hungSpace :=
  { guaranteed := fun _ _ _ _ => True, kick := fun _ _ => False, minimal := true,
    memFair := fun _ _ => False, env := { noKill := True, Holds := fun _ => True },
    admission := .kick }

/-- **The companion of `FromDeniedHung` (rule R3).** The toy semantics over `hungSpace` hangs:
the execution with every time `0` is maximal (it is infinite), fair, not killed, and not complete,
since `FromDeniedHung` fails for it. -/
@[stratum L]
theorem from_denied_hangs : Hangs hungSem hungSpec hungPM := by
  unfold Hangs
  refine ⟨(), Set.mem_univ _, ⟨0, 0, 0, 0⟩, Set.mem_univ _, Or.inl trivial,
    And.intro (fun h => False.elim h) (fun _ => ?_), fun h => Nat.lt_irrefl 0 h, id⟩
  exact ⟨fun _ _ => Or.inl trivial, fun P => Empty.elim P, fun _ => Or.inl trivial,
    fun _ h _ => False.elim h, trivial⟩

/-- **Accepted (R3).** A theorem over `FromDeniedHung`, derived from a denied entry, whose module
has the companion `from_denied_hangs`. -/
@[stratum E]
theorem uses_from_denied_hung (X : ToyExec) (h : FromDeniedHung X) : FromDeniedHung X := h

/-- info: lint_strata: 2 declarations, no violation -/
#guard_msgs in
#lint_strata uses_from_denied_hung from_denied_hangs

/-! ## R4 -/

/-- A toy measured entry (kind `"mem"`) whose experiment has no UUID, active. -/
def measuredNoUuid : Entry :=
  { id := "TOY-MEASURED-NO-UUID", kind := "mem", ev := .measured noUuidRun, status := .active,
    dir := "reading" }

/-- A toy measured entry (kind `"mem"`) with a full experiment, active. -/
def measuredFull : Entry :=
  { id := "TOY-MEASURED", kind := "mem", ev := .measured fullRun, status := .active,
    dir := "reading" }

/-- A toy entry of kind `"mem"`, derived from `measuredNoUuid`. -/
def fromMeasuredNoUuid : Entry :=
  { id := "TOY-FROM-MEASURED-NO-UUID", kind := "mem",
    ev := .derived ["GPUCore.Tests.Derived.measuredNoUuid"] "a toy proof", status := .active,
    dir := "equal" }

/-- A toy entry of kind `"mem"`, derived from `measuredFull`. -/
def fromMeasuredFull : Entry :=
  { id := "TOY-FROM-MEASURED", kind := "mem",
    ev := .derived ["GPUCore.Tests.Derived.measuredFull"] "a toy proof", status := .active,
    dir := "equal" }

/-- A toy clause derived from a measured entry whose experiment has no UUID. -/
@[clause fromMeasuredNoUuid]
def FromMeasuredNoUuid (X : ToyExec) : Prop := X.arrive ≤ X.wait

/-- A toy clause derived from a measured entry with a full experiment. -/
@[clause fromMeasuredFull]
def FromMeasuredFull (X : ToyExec) : Prop := X.arrive ≤ X.wait

/-- **R4 mutant.** A theorem over `FromMeasuredNoUuid`. -/
@[stratum E]
theorem uses_from_no_uuid (X : ToyExec) (h : FromMeasuredNoUuid X) : FromMeasuredNoUuid X := h

/--
error: R4: GPUCore.Tests.Derived.uses_from_no_uuid reaches the clause GPUCore.Tests.Derived.FromMeasuredNoUuid, derived from the measured entry GPUCore.Tests.Derived.measuredNoUuid, which cites an experiment without uuid
-/
#guard_msgs in
#lint_strata uses_from_no_uuid

/-- **Accepted (R4).** A theorem over `FromMeasuredFull`. -/
@[stratum E]
theorem uses_from_full (X : ToyExec) (h : FromMeasuredFull X) : FromMeasuredFull X := h

/-- info: lint_strata: 1 declaration, no violation -/
#guard_msgs in
#lint_strata uses_from_full

/-! ## R4's operation keys -/

/-- A toy numeric entry (kind `"num"`): stated, active. -/
def numStated : Entry :=
  { id := "TOY-NUM", kind := "num", ev := .stated quote, status := .active, dir := "equal" }

/-- A toy entry of kind `"mem"`, derived from the numeric entry `numStated`: a clause that holds
it is numeric through its ancestry. -/
def fromNum : Entry :=
  { id := "TOY-FROM-NUM", kind := "mem",
    ev := .derived ["GPUCore.Tests.Derived.numStated"] "a toy proof", status := .active,
    dir := "equal" }

/-- A toy operation key with every required field. -/
def toyKey : Num.OpKey :=
  { isa := "ptx-9.5", op := "toy.op", kind := "toy.f32", target := "sm_toy", sass := none,
    sku := none, mode := { ftz := false, satfinite := false, registers := [] }, tool := none }

/-- `toyKey` without its ISA. -/
def noIsaKey : Num.OpKey := { toyKey with isa := "" }

/-- A toy clause derived from a numeric entry, with a full operation key: `toyKey`'s result is a
binary32 value. -/
@[clause fromNum]
def FromNumKeyed (N : NumRules) : Prop :=
  (N toyKey).1 = FloatLib.Floats.Formats.BinaryInterchange.FloatFormat.binary32

/-- A toy clause derived from a numeric entry, naming no operation key: every result is a
binary32 value. -/
@[clause fromNum]
def FromNumUnkeyed (N : NumRules) : Prop :=
  ∀ k, (N k).1 = FloatLib.Floats.Formats.BinaryInterchange.FloatFormat.binary32

/-- A toy clause derived from a numeric entry, whose operation key has no ISA. -/
@[clause fromNum]
def FromNumNoIsa (N : NumRules) : Prop :=
  (N noIsaKey).1 = FloatLib.Floats.Formats.BinaryInterchange.FloatFormat.binary32

/-- **R4 mutant.** A theorem over `FromNumUnkeyed`, which names no key. -/
@[stratum E]
theorem uses_from_num_unkeyed (N : NumRules) (h : FromNumUnkeyed N) : FromNumUnkeyed N := h

/--
error: R4: GPUCore.Tests.Derived.uses_from_num_unkeyed reaches the numeric clause GPUCore.Tests.Derived.FromNumUnkeyed, which names no operation key
-/
#guard_msgs in
#lint_strata uses_from_num_unkeyed

/-- **R4 mutant.** A theorem over `FromNumNoIsa`, whose key has no ISA. -/
@[stratum E]
theorem uses_from_num_no_isa (N : NumRules) (h : FromNumNoIsa N) : FromNumNoIsa N := h

/--
error: R4: GPUCore.Tests.Derived.uses_from_num_no_isa reaches the numeric clause GPUCore.Tests.Derived.FromNumNoIsa, whose operation key GPUCore.Tests.Derived.noIsaKey lacks isa
-/
#guard_msgs in
#lint_strata uses_from_num_no_isa

/-- **Accepted (R4's keys).** A theorem over `FromNumKeyed`, whose key is full. -/
@[stratum E]
theorem uses_from_num_keyed (N : NumRules) (h : FromNumKeyed N) : FromNumKeyed N := h

/-- info: lint_strata: 1 declaration, no violation -/
#guard_msgs in
#lint_strata uses_from_num_keyed

/-! ## `#footprint`

`#footprint` prints, under each clause, the ancestors of its derived entries, the entries that
R1, R3 and R4 read, and the operation keys of a numeric clause, with the required fields a key
lacks: here for the R1 mutant over a clause derived from a liveness-only clause's entry, the R4
mutant over a measured entry with no UUID, and the three theorems over numeric clauses (a full
key, no key, a key with no ISA). -/

/--
info: footprint of GPUCore.Tests.Derived.u_from_mem_fair: 1 clause
  GPUCore.Tests.Derived.FromMemFair: TOY-FROM-MEM-FAIR (mem), tiers {derived}, status {active}
    derived from GPUCore.Tests.Derived.memFairStated: TOY-MEM-FAIR (mem), tier stated, status active
---
info: footprint of GPUCore.Tests.Derived.uses_from_no_uuid: 1 clause
  GPUCore.Tests.Derived.FromMeasuredNoUuid: TOY-FROM-MEASURED-NO-UUID (mem), tiers {derived}, status {active}
    derived from GPUCore.Tests.Derived.measuredNoUuid: TOY-MEASURED-NO-UUID (mem), tier measured, status active
---
info: footprint of GPUCore.Tests.Derived.uses_from_num_keyed: 1 clause
  GPUCore.Tests.Derived.FromNumKeyed: TOY-FROM-NUM (mem), tiers {derived}, status {active}
    derived from GPUCore.Tests.Derived.numStated: TOY-NUM (num), tier stated, status active
    operation key GPUCore.Tests.Derived.toyKey
---
info: footprint of GPUCore.Tests.Derived.uses_from_num_unkeyed: 1 clause
  GPUCore.Tests.Derived.FromNumUnkeyed: TOY-FROM-NUM (mem), tiers {derived}, status {active}
    derived from GPUCore.Tests.Derived.numStated: TOY-NUM (num), tier stated, status active
    operation keys: none
---
info: footprint of GPUCore.Tests.Derived.uses_from_num_no_isa: 1 clause
  GPUCore.Tests.Derived.FromNumNoIsa: TOY-FROM-NUM (mem), tiers {derived}, status {active}
    derived from GPUCore.Tests.Derived.numStated: TOY-NUM (num), tier stated, status active
    operation key GPUCore.Tests.Derived.noIsaKey, lacking isa
-/
#guard_msgs in
#footprint u_from_mem_fair uses_from_no_uuid uses_from_num_keyed uses_from_num_unkeyed
  uses_from_num_no_isa

end GPUCore.Tests.Derived
