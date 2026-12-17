module

public import GPUCore.Footprint
public import GPUCore.Lint

/-!
# Toy clauses and theorems for `#footprint`

LANES.md A2's three toy theorems, over a toy execution of one barrier: one on stated clauses only
(`write_before_read`), one with a reading reached through a `Provides` instance
(`toy_ptx_ordered`), and one with a denied clause (`launch_order_toy`). Their registry entries are
toys: the identifiers start with `TOY-`, and the quotes, digests and experiment are placeholders,
not vendor text. `GPUCoreTest/Footprint.lean` prints their footprints from another module, where
the proofs of this `module` are hidden.

`ToyProvides` stands in for REDESIGN.md 4.1's `Provides`, which LANES.md A5 adds to GPUCore.

For the strata linter (GPUCore/Lint.lean), `write_before_read` and `toy_ptx_ordered` are
`@[stratum U]`, `launch_order_toy` is `@[stratum E]`, and the denied clause `LaunchOrder` has its
companion `launch_order_hangs`, a `Hangs` statement over the toy execution space `toySpace`
(rule R3). The module's last command lints the four.
-/

public section

namespace GPUCore.Tests.Footprint

/-- The toy PTX document: its key, its version and a placeholder digest. -/
def ptx : Doc := { key := "ptx-isa", version := "9.5, page dated 2026-11-02", digest := "toy" }

/-- The toy CUDA document: its key, its version and a placeholder digest. -/
def cuda : Doc :=
  { key := "cuda-guide", version := "13.5, page dated 2026-10-31", digest := "toy" }

/-- A toy experiment, every field a placeholder. -/
def toyRun : Experiment :=
  { device := "toy", uuid := "toy", arch := "toy", toolkit := "toy", driver := "toy",
    compiler := "toy", date := "toy", sampling := "toy", source := "toy", dataHash := "toy" }

/-- A toy execution of one barrier: the times of a write, the arrival after it, the wait's return
and a read after the wait. -/
structure ToyExec where
  /-- The time of the write. -/
  write : Nat
  /-- The time of the arrival. -/
  arrive : Nat
  /-- The time the wait returns. -/
  wait : Nat
  /-- The time of the read. -/
  read : Nat

/-- The entry of `WriteBeforeArrive`: stated, active. -/
def writeBeforeArriveStated : Entry :=
  { id := "TOY-PO-WRITE", kind := "mem", ev := .stated { doc := ptx, sec := "toy", text := "toy" },
    status := .active, dir := "equal" }

/-- The entry of `WaitAfterArrive`: stated, active. -/
def waitAfterArriveStated : Entry :=
  { id := "TOY-BAR-WAIT", kind := "mem", ev := .stated { doc := ptx, sec := "toy", text := "toy" },
    status := .active, dir := "equal" }

/-- The entry of `ReadAfterWait`: stated, active. -/
def readAfterWaitStated : Entry :=
  { id := "TOY-PO-READ", kind := "mem", ev := .stated { doc := ptx, sec := "toy", text := "toy" },
    status := .active, dir := "equal" }

/-- The first entry of `BarPhase`: a reading of one toy quote, active. -/
def barPhaseReading : Entry :=
  { id := "TOY-R-BAR-PHASE", kind := "mem",
    ev := .reading [{ doc := ptx, sec := "toy", text := "toy" }] "toy gloss",
    status := .active, dir := "reading" }

/-- The second entry of `BarPhase`: measured in `toyRun`, active. -/
def barPhaseMeasured : Entry :=
  { id := "TOY-R-BAR-PHASE", kind := "mem", ev := .measured toyRun, status := .active,
    dir := "reading" }

/-- The entry of `LaunchOrder`: denied, active. -/
def launchOrderDenied : Entry :=
  { id := "TOY-LAUNCH-ORDER", kind := "prog",
    ev := .denied { doc := cuda, sec := "toy", text := "toy" }, status := .active,
    dir := "equal" }

/-- The stated toy clause: the write comes before the arrival. -/
@[clause writeBeforeArriveStated]
def WriteBeforeArrive (X : ToyExec) : Prop := X.write < X.arrive

/-- The stated toy clause: the wait returns at or after the arrival. -/
@[clause waitAfterArriveStated]
def WaitAfterArrive (X : ToyExec) : Prop := X.arrive ≤ X.wait

/-- The stated toy clause: the read comes after the wait returns. -/
@[clause readAfterWaitStated]
def ReadAfterWait (X : ToyExec) : Prop := X.wait < X.read

/-- The toy reading, with a reading entry and a measured one: the barrier's phase orders the
arrival before the wait's return. -/
@[clause barPhaseReading barPhaseMeasured]
def BarPhase (X : ToyExec) : Prop := X.arrive ≤ X.wait

/-- The denied toy clause: the read comes before the write. Its body is exposed, so
that a module that imports this one reads it as no hang claim: GPUCore/Lint.lean's `claimsHang`
counts a predicate whose body it cannot see as one, and `toySpace`'s `complete` is `LaunchOrder`. -/
@[expose, clause launchOrderDenied]
def LaunchOrder (X : ToyExec) : Prop := X.read < X.write

/-- **The toy theorem on stated clauses only.** For every toy execution `X` that satisfies the
three stated clauses, the write comes before the read. -/
@[stratum U]
theorem write_before_read (X : ToyExec) (h₁ : WriteBeforeArrive X) (h₂ : WaitAfterArrive X)
    (h₃ : ReadAfterWait X) : X.write < X.read := by
  unfold WriteBeforeArrive at h₁; unfold WaitAfterArrive at h₂; unfold ReadAfterWait at h₃; omega

/-- A toy contract: its consistent executions. -/
structure ToyContract where
  /-- The executions the contract's clauses allow. -/
  Consistent : ToyExec → Prop

/-- The toy law: the write comes before the read. -/
inductive ToyLaw where
  /-- The write comes before the read. -/
  | ordered

/-- The toy law `l` holds of the toy execution `X`. -/
def ToyLaw.Holds : ToyLaw → ToyExec → Prop
  | .ordered, X => X.write < X.read

/-- The toy stand-in for REDESIGN.md 4.1's `Provides`: every execution consistent under `C`
satisfies the law `l`. -/
class ToyProvides (C : ToyContract) (l : ToyLaw) : Prop where
  /-- Every consistent execution satisfies `l`. -/
  holds : ∀ X, C.Consistent X → l.Holds X

/-- The toy PTX contract: an execution is consistent when it satisfies `WriteBeforeArrive`, the
reading `BarPhase` and `ReadAfterWait`. Its body is not exposed, so a module that imports this one
sees only its name and type. -/
def toyPTX : ToyContract :=
  ⟨fun X => WriteBeforeArrive X ∧ BarPhase X ∧ ReadAfterWait X⟩

/-- The toy PTX contract provides the toy law, from its two stated clauses and the reading. -/
instance toyPTX_ordered : ToyProvides toyPTX .ordered where
  holds X h := by
    obtain ⟨h₁, h₂, h₃⟩ := h
    unfold WriteBeforeArrive at h₁; unfold BarPhase at h₂; unfold ReadAfterWait at h₃
    show X.write < X.read; omega

/-- For every toy contract `C` that provides the toy law, every execution consistent under `C` has
the write before the read. -/
theorem ordered_of_provides (C : ToyContract) [ToyProvides C .ordered] (X : ToyExec)
    (h : C.Consistent X) : X.write < X.read :=
  ToyProvides.holds (l := .ordered) X h

/-- **The toy theorem with a reading reached through a `Provides` instance.** For every toy
execution `X` consistent under `toyPTX`, the write comes before the read. The proof applies
`ordered_of_provides` with the instance `toyPTX_ordered`. -/
@[stratum U]
theorem toy_ptx_ordered (X : ToyExec) (h : toyPTX.Consistent X) : X.write < X.read :=
  ordered_of_provides toyPTX X h

/-- **The toy theorem with a denied clause.** For every toy execution `X` that satisfies the denied
`LaunchOrder` and the stated `WriteBeforeArrive` and `WaitAfterArrive`, the read comes before the
wait's return. -/
@[stratum E]
theorem launch_order_toy (X : ToyExec) (h : LaunchOrder X) (h₁ : WriteBeforeArrive X)
    (h₂ : WaitAfterArrive X) : X.read < X.wait := by
  unfold LaunchOrder at h; unfold WriteBeforeArrive at h₁; unfold WaitAfterArrive at h₂; omega

/--
info: footprint of GPUCore.Tests.Footprint.toy_ptx_ordered: 3 clauses
  GPUCore.Tests.Footprint.BarPhase: TOY-R-BAR-PHASE (mem), tiers {reading, measured}, status {active}
  GPUCore.Tests.Footprint.ReadAfterWait: TOY-PO-READ (mem), tiers {stated}, status {active}
  GPUCore.Tests.Footprint.WriteBeforeArrive: TOY-PO-WRITE (mem), tiers {stated}, status {active}
-/
#guard_msgs in
#footprint toy_ptx_ordered

/-- The toy execution space of the launch-order countermodel: one launch and one agent, an
execution for each `ToyExec`, which is infinite (the consumer spins), never killed, and complete
exactly when `LaunchOrder` holds. It has no fault, no finite prefix and no awaited word, and every
execution is numerically admissible (audit GPU-05's rest: it is no `machineSpace`, and its
executions have no float event for a decoding to judge, so it still admits every execution); it
has no events here, so no conflicts and no same-block
hand-off (`ExecSpace.Exec.BlockHandoff`, R107-M2), and it has no awaited word. Its body
is exposed, so that the code of `toySem`, `toySpec` and `toyPM` compiles. -/
@[expose] def toySpace : ExecSpace where
  Launch := Unit
  Agent := Unit
  Exec _ := ToyExec
  started _ _ := True
  done _ _ := False
  infinite _ _ := True
  blocked _ _ := False
  launchable _ _ := False
  infiniteRun _ := True
  killed _ := False
  complete X := LaunchOrder X
  mixedSize _ := False
  frozenKept _ := True
  fault _ _ := False
  countedSteps _ := ⊤
  resClosed _ := True
  Prefix _ := Empty
  prefixRunnable _ _ := False
  prefixLaunchable _ _ := False
  device _ := True
  deviceStepAfter _ := True
  Word := Unit
  WordClass := Unit
  awaited _ _ := False
  memKind _ _ := .device
  wordClass _ _ := ()
  coFrFinite _ _ := True
  admissible _ _ := True
  Ev _ := Empty
  Loc := Unit
  Conflict _ _ _ _ := False
  PartialOverlap _ _ _ := False
  evAgent _ := none
  evReached _ := False
  evStores _ _ := False
  evAwaits _ _ := False
  sameBlock _ _ _ := False

/-- The toy semantics: every toy execution of the one launch, no race, and no stated rule for any
operation key (binary32, `.unspecified`). -/
def toySem : Semantics toySpace :=
  { execs := fun _ => Set.univ, Race := fun _ => False,
    rule := fun _ =>
      ⟨FloatLib.Floats.Formats.BinaryInterchange.FloatFormat.binary32, .unspecified⟩ }

/-- The toy specification: the one launch, the postcondition `True`, not every wait blocking, and
the step bound `0`, which U reads only when every wait blocks. -/
def toySpec : Spec toySpace :=
  { admits := Set.univ, Meets := fun _ _ => True, blockingOnly := False, bound := fun _ => 0 }

/-- The toy progress model: it guarantees every agent, no kick is ever in force, it asks for
minimal progress, no memory kind and word class is fair, and the environment premises hold and
exclude kills. -/
def toyPM : ProgressModel toySpace :=
  { guaranteed := fun _ _ _ _ => True, kick := fun _ _ => False, minimal := true,
    memFair := fun _ _ => False, env := { noKill := True, Holds := fun _ => True },
    admission := .kick }

/-- **The companion of the denied clause `LaunchOrder` (rule R3).** The toy semantics hangs under
the toy progress model: the execution with every time `0` is maximal (it is infinite), fair, not
killed, and not complete, since `LaunchOrder` fails for it. -/
@[stratum L]
theorem launch_order_hangs : Hangs toySem toySpec toyPM := by
  unfold Hangs
  refine ⟨(), Set.mem_univ _, ⟨0, 0, 0, 0⟩, Set.mem_univ _, Or.inl trivial,
    And.intro (fun h => False.elim h) (fun _ => ?_), fun h => Nat.lt_irrefl 0 h, id⟩
  exact ⟨fun _ _ => Or.inl trivial, fun P => Empty.elim P, fun _ => Or.inl trivial,
    fun _ h _ => False.elim h, trivial⟩

/-- info: lint_strata: 4 declarations, no violation -/
#guard_msgs in
#lint_strata

end GPUCore.Tests.Footprint
