module

public import GPUCore.Contract
public import GPUCore.MachineAdmission
public import GPUCore.SC
public import GPUCore.PTXOptions
public import Mathlib.Data.Set.Finite.Basic

/-!
# Launch data, contracts and T-SC

LANES.md A5's tests of GPUCore/Machine.lean, GPUCore/Contract.lean and GPUCore/SC.lean, with
exact messages: a launch that sets no cluster has the 1×1×1 cluster, and no other field of a
launch has a default (REDESIGN.md 3.1); `machineSpace` on a toy
program whose one execution exits, which is maximal and has no race under any contract, and its
faults and kills on toy executions, and audit 92 F5's counterexample, which is no execution;
`Unconditional.hw` and
`Hangs.hw` pass the strata linter, and a U declaration that mentions `Law.memFair`, directly or
through a helper definition, fails it, as does an E declaration whose statement names
`NoLivenessUB` through a helper, while a definition by cases on `Law` passes; the
SC model, acyclicity of `po ∪ rf ∪ co ∪ fr`, is strict, so T-SC makes the graph of every
well-formed interleaving consistent with it; the axioms of the A5 theorems, of
`Terminates.mono` and `Hangs.anti` (REDESIGN.md 6.1) and of `machineSpace`'s fault and kill
theorems; a `PTXOptions` record of REDESIGN.md
4.6's six fields, whose equality is decided; and R-MIXED-RAW (LANES.md A8): `Contract.raw` on a
toy contract whose raw executions have no event, where the raw applicability holds and the
every-candidate one fails, with the footprint that prints the reading; and `kickFair_iff`
(REDESIGN.md 6.1, LANES.md A11) on two executions under a kick that is always in force with the
agent always runnable: `spinRun`, whose agent steps forever, is kick-fair, and `exitRun`, whose
agent steps once, is not; and the cyclic singleton contract (audit GPU-03), which provides
`ordAcyclic` with an order relating `exitRun`'s one event to itself, so it is not `LawSound`;
and rule R7 over hardware admission (audit GPU-07) on two toy contracts whose UB voids the whole
input: a U or L statement with no applicability premise, and an L one with no `NoLivenessUB`
companion, is rejected, and one with the premise and, for L, the companion is accepted; and
what the toy observations admit since `machineSpace` judges float replies (audit GPU-05's rest): `exitObs` and `faultObs` decode no float (`FloatDecode.rejectAll`), and since
`exitSem` and `faultSem f` request none, `exitSpace` and `faultSpace f` still admit every
execution under every numeric interpretation (`exitSpace_admissible`, `faultSpace_admissible`).
-/

public section

namespace GPUCore.Tests.Contract

/-- A launch that sets no cluster: on the whole device, not cooperative, in the domain 0, with
the wave width 32, no AMD data and no dependencies. -/
def plain (d : ℕ) (g b : Dim3) (r : ResourceUse) (s : ℕ) : Launch :=
  { device := d, grid := g, block := b, cooperative := false, domain := 0, partition := .device,
    resources := r, wave := 32, amd := none, stream := s, deps := [] }

example (d : ℕ) (g b : Dim3) (r : ResourceUse) (s : ℕ) : (plain d g b r s).cluster = Dim3.one :=
  rfl

/--
error: Fields missing: `cooperative`, `domain`, `partition`, `wave`, `amd`, `deps`

Hint: Add missing fields:
  ,̲
  ̲ ̲ ̲ ̲ ̲c̲o̲o̲p̲e̲r̲a̲t̲i̲v̲e̲ ̲:̲=̲ ̲_̲,̲ ̲d̲o̲m̲a̲i̲n̲ ̲:̲=̲ ̲_̲,̲ ̲p̲a̲r̲t̲i̲t̲i̲o̲n̲ ̲:̲=̲ ̲_̲,̲ ̲w̲a̲v̲e̲ ̲:̲=̲ ̲_̲,̲ ̲a̲m̲d̲ ̲:̲=̲ ̲_̲,̲ ̲d̲e̲p̲s̲ ̲:̲=̲ ̲_̲
-/
#guard_msgs in
example : Launch :=
  { device := 0, grid := Dim3.one, block := Dim3.one, resources := ⟨0, 0, 0⟩, stream := 0 }

/-! ## A machine execution space

`machineSpace` on one toy program: a vocabulary whose every type is `Unit`, a thread semantics
whose one step is the exit, and the execution with that one step. Its agent has started and is
done, so it is not runnable, and the execution is maximal (REDESIGN.md 6.1). The bodies are
exposed, so that the code of each definition compiles against the others. -/

/-- A toy vocabulary: one agent, and `Unit` for every other type. -/
@[expose] def unitVocab : Vocab where
  Agent := Unit
  Scope := Unit
  ScopeId := Unit
  scopeOf _ _ _ := none
  incl := .exact
  Path := Unit
  Alloc := Unit
  memKind _ := .device
  translate _ _ := ∅
  Instr := Unit
  granule _ _ _ := 1
  Access := Unit
  Loc := Unit
  Val := Unit
  reads _ := ∅
  writes _ _ := none
  FenceReq := Unit
  Domain := Unit
  SyncObj := Unit
  CollRole := Unit
  Participation := Unit
  JobReq := Unit
  JobId := Unit
  Resource := Unit
  OpKey := Unit
  Word := Unit
  LaunchEdge := Unit
  Reply := Unit
  readReply _ _ := none
  readReply_congr _ _ _ _ := rfl
  SyncInst := Unit
  JobFail := Unit
  Payload := Unit

/-- A toy thread semantics over `unitVocab`: one program, and a step that exits. -/
@[expose] def exitSem : ThreadSem unitVocab where
  Prog := Unit
  TState := Unit
  init _ _ _ := ()
  step _ _ _ := .ok ((), .exit)
  initMem _ _ _ := ()

/-- Toy observations for `exitSem`: nothing blocks, nothing is launchable, every run is complete,
no word is polled, no events conflict, and no float is decoded (`FloatDecode.rejectAll`, which
rejects every float event; `exitSem` requests none, so every execution is admitted,
`exitSpace_admissible`). -/
@[expose] def exitObs : MachineObs exitSem () where
  blocked _ _ := False
  launchable _ _ := False
  complete _ := True
  mixedSize _ := False
  frozenKept _ := True
  countedSteps _ := ⊤
  card_le_countedSteps _ := le_top
  resClosed _ := True
  prefixRunnable _ _ := False
  prefixLaunchable _ _ := False
  device _ := True
  Word := Empty
  WordClass := Unit
  awaited _ _ := False
  memKind _ _ := .device
  wordClass _ _ := ()
  coFrFinite _ _ := True
  decode := .rejectAll
  admissible _ _ := True
  Loc := Unit
  Conflict _ _ _ _ := False
  PartialOverlap _ _ _ := False

/-- The execution space of `exitSem`'s program under `exitObs`. -/
abbrev exitSpace : ExecSpace := machineSpace exitSem () exitObs

/-- **What `exitObs` admits (audit GPU-05's rest; every launch, numeric interpretation and
execution).** `exitSpace` admits every execution of `exitSem`: `exitObs` admits every one, and
`exitSem`'s step requests no float, so no event is a float event for `FloatDecode.rejectAll` to
reject (`Exec.admittedBy_of_noFloatStep`). -/
theorem exitSpace_admissible (L : Launch) (N : NumRules) (X : Exec exitSem () L) :
    exitSpace.admissible N X :=
  ⟨trivial, Exec.admittedBy_of_noFloatStep _ N X fun _ _ _ _ _ h => by simp [exitSem] at h; cases h⟩

/-- The execution of `exitSem` at `L` with its one step, the exit. -/
@[expose] def exitRun (L : Launch) : Exec exitSem () L where
  E := Unit
  ev _ := .step () .exit none
  po _ _ := False
  rf _ _ _ := False
  co _ _ := False
  sync _ := ∅
  land _ := none
  Φ _ := ()
  follows := ⟨fun _ => 0, fun _ _ => (), fun _ _ => none, fun _ => ⟨rfl, rfl⟩,
    fun _ _ _ => ⟨rfl, rfl⟩,
    ⟨.of_injective fun _ _ _ => rfl, fun _ _ _ _ _ => iff_of_false id (lt_irrefl 0)⟩,
    fun _ _ _ _ he => (by cases he; exact ⟨rfl, rfl⟩), fun _ _ _ he => (by cases he),
    fun _ _ h => h.elim, fun _ _ he => by cases he⟩
  readsFrom := ⟨fun _ _ _ h => h.elim, fun _ _ _ _ he => by cases he⟩

/-- The agent of `exitRun L` is done in `exitSpace`: its exit lies in a cut
(`Exec.reached_of_rf_po`). -/
theorem exitRun_done (L : Launch) : exitSpace.done (L := L) (exitRun L) () :=
  ⟨(), none, rfl, (exitRun L).reached_of_rf_po (fun _ _ _ h => False.elim h) (),
    fun _ _ _ => .inl rfl⟩

/-- The agent of `exitRun L` is not runnable. -/
theorem exitRun_not_runnable (L : Launch) :
    ¬ ExecSpace.Exec.Runnable (S := exitSpace) (L := L) (exitRun L) () :=
  fun h => h.2.2.1 (exitRun_done L)

/-- `exitRun L` is maximal: no agent of it is runnable. -/
theorem exitRun_maximal (L : Launch) :
    ExecSpace.Exec.Maximal (S := exitSpace) (L := L) (exitRun L) :=
  .inr (.inr fun _ => exitRun_not_runnable L)

/-- `exitRun L` is not killed. -/
theorem exitRun_not_killed (L : Launch) : ¬ exitSpace.killed (L := L) (exitRun L) :=
  fun ⟨_, h, _⟩ => nomatch h

/-! ## Faults and kills of `machineSpace`

A fault is one that a cut shows (a fault event in some cut,
`machineSpace_fault_iff`), and a killed run ends with the kill event. Program order relates only
events of one agent, ordered by their times, and a kill event comes after every other event
(`Follows`), so every execution is locally finite (`Exec.locallyFinite`) and a
finite prefix shows every fault event (`machinePrefix_fault_iff`), and a cut does when no read reads
from another thread (`machineSpace_fault_iff_of_cutFinite`), as on `faultRun f L`, whose one event
is a fault; and an execution has at most one kill event, which program order
relates to nothing, and an execution with it is finite, and killed when no event needs itself
(`machineSpace_killed_iff`), as `killRun L`, whose one event is the kill. Audit 92
F5's counterexamples are no executions now
(`poInf_not_exec`): `poInfRun`, a fault after infinitely many kill events in program order,
`infKillRun`, the kill and infinitely many steps, and `lateKillRun`, a step after the kill in
program order, are deleted as executions with their theorems, and kept as raw events and program
orders (`poInfEv` and `poInfPo`, `infKillEv` and `infKillPo`, `lateKillEv` and `lateKillPo`;
audit 104, the second low item) that no execution embeds (`poInfRun_not_exec`,
`infKillRun_not_exec`, `lateKillRun_not_exec`). -/

/-- A toy thread semantics over `unitVocab` whose step fails with `f`: an execution's fault event
follows only a step that fails (`Follows`, audit GPU-02), so `exitSem` has none. -/
@[expose] def faultSem (f : Fault) : ThreadSem unitVocab where
  Prog := Unit
  TState := Unit
  init _ _ _ := ()
  step _ _ _ := .error f
  initMem _ _ _ := ()

/-- `exitObs`'s observations, for `faultSem f`, with no float decoded (`FloatDecode.rejectAll`;
`faultSem f` requests none, so every execution is admitted, `faultSpace_admissible`). -/
@[expose] def faultObs (f : Fault) : MachineObs (faultSem f) () where
  blocked _ _ := False
  launchable _ _ := False
  complete _ := True
  mixedSize _ := False
  frozenKept _ := True
  countedSteps _ := 1
  card_le_countedSteps X := X.card_reachedAgentEvents_le.trans <|
    (X.card_agentEvents_le_of_error fun _ _ => ⟨f, rfl⟩).trans
      ((ENat.card_le_one_iff_subsingleton _).2 (inferInstanceAs (Subsingleton Unit)))
  resClosed _ := True
  prefixRunnable _ _ := False
  prefixLaunchable _ _ := False
  device _ := True
  Word := Empty
  WordClass := Unit
  awaited _ _ := False
  memKind _ _ := .device
  wordClass _ _ := ()
  coFrFinite _ _ := True
  decode := .rejectAll
  admissible _ _ := True
  Loc := Unit
  Conflict _ _ _ _ := False
  PartialOverlap _ _ _ := False

/-- `Exec.card_agentEvents_le_of_error` at `faultSem f` (every fault, launch and execution): since its one agent's every step fails, an execution has at most one event of an
agent, the bound `faultObs f` counts. -/
example (f : Fault) (L : Launch) (X : Exec (faultSem f) () L) :
    ENat.card {e // (X.ev e).agent?.isSome} ≤ 1 :=
  (X.card_agentEvents_le_of_error fun _ _ => ⟨f, rfl⟩).trans
    ((ENat.card_le_one_iff_subsingleton _).2 (inferInstanceAs (Subsingleton Unit)))

/-- The execution space of `faultSem f`'s program under `faultObs f`. -/
abbrev faultSpace (f : Fault) : ExecSpace := machineSpace (faultSem f) () (faultObs f)

/-- **What `faultObs f` admits (audit GPU-05's rest; every fault, launch, numeric interpretation
and execution).** `faultSpace f` admits every execution of `faultSem f`: `faultObs f` admits every
one, and `faultSem f`'s step fails, so it requests no float and no event is a float event for
`FloatDecode.rejectAll` to reject (`Exec.admittedBy_of_noFloatStep`). -/
theorem faultSpace_admissible (f : Fault) (L : Launch) (N : NumRules) (X : Exec (faultSem f) () L) :
    (faultSpace f).admissible N X :=
  ⟨trivial, Exec.admittedBy_of_noFloatStep _ N X fun _ _ _ _ _ h => by simp [faultSem] at h⟩

/-- The execution of `faultSem f` at `L` whose one event is a fault of its agent with `f`. -/
@[expose] def faultRun (f : Fault) (L : Launch) : Exec (faultSem f) () L where
  E := Unit
  ev _ := .fault () f
  po _ _ := False
  rf _ _ _ := False
  co _ _ := False
  sync _ := ∅
  land _ := none
  Φ _ := ()
  follows := ⟨fun _ => 0, fun _ _ => (), fun _ _ => none, fun _ => ⟨rfl, rfl⟩,
    fun _ _ _ => ⟨rfl, rfl⟩,
    ⟨.of_injective fun _ _ _ => rfl, fun _ _ _ _ _ => iff_of_false id (lt_irrefl 0)⟩,
    fun _ _ _ _ he => (by cases he), fun _ _ _ he => (by cases he; exact ⟨rfl, fun _ _ => le_rfl⟩),
    fun _ _ h => h.elim, fun _ _ he => by cases he⟩
  readsFrom := ⟨fun _ _ _ h => h.elim, fun _ _ _ _ he => by cases he⟩

/-- `faultRun f L` has one event. -/
instance (f : Fault) (L : Launch) : Finite (faultRun f L).E := inferInstanceAs (Finite Unit)

/-- **`faultRun f L` is locally finite** (every fault and launch; audit 104, the second low
item: the name is back), `Exec.locallyFinite` at it. -/
theorem faultRun_locallyFinite (f : Fault) (L : Launch) : (faultRun f L).LocallyFinite :=
  (faultRun f L).locallyFinite

/-- `Exec.agent_event_unique_of_error` at `faultSem f` (every fault, launch and execution): two events of its one agent are the same event. -/
example (f : Fault) (L : Launch) (X : Exec (faultSem f) () L) (e e' : X.E)
    (he : (X.ev e).agent? = some ()) (he' : (X.ev e').agent? = some ()) : e = e' :=
  X.agent_event_unique_of_error (fun _ _ => ⟨f, rfl⟩) he he'

/-- `machineSpace_killed_iff_acyclic` at `faultRun f L` (every fault and launch):
it is not killed, since its one event is the fault, not the kill. -/
example (f : Fault) (L : Launch) : ¬ (faultSpace f).killed (L := L) (faultRun f L) := fun h => by
  obtain ⟨⟨_, he⟩, -⟩ := (machineSpace_killed_iff_acyclic (faultObs f) (faultRun f L)).1 h
  cases he

/-- **Accepted.** `faultRun f L` shows the fault `f`, through `machineSpace_fault_iff`: its fault
event lies in a cut (`Exec.reached_of_rf_po`, since audit 106 H2). -/
theorem faultRun_fault (f : Fault) (L : Launch) : (faultSpace f).fault (L := L) (faultRun f L) f :=
  (machineSpace_fault_iff (faultObs f) _ f).2
    ⟨(), (), rfl, (faultRun f L).reached_of_rf_po (fun _ _ _ h => False.elim h) ()⟩

/-- `machineSpace_fault_iff_of_cutFinite` and `machinePrefix_fault_iff` at `faultRun f L` (every
fault and launch): it has no reads-from, so its fault event lies in a cut, and a
finite prefix holds it. -/
example (f : Fault) (L : Launch) : (faultSpace f).fault (L := L) (faultRun f L) f ∧
    ∃ p : MachinePrefix (faultRun f L), ∃ e ∈ p.1, ∃ a, (faultRun f L).ev e = .fault a f :=
  ⟨(machineSpace_fault_iff_of_cutFinite (faultObs f) f
      ((faultRun f L).cutFinite_of_rf_po fun _ _ _ h => False.elim h)
      ((faultRun f L).acyclic_of_rf_po fun _ _ _ h => False.elim h)).2 ⟨(), (), rfl⟩,
    (machinePrefix_fault_iff (faultRun f L) f).2 ⟨(), (), rfl⟩⟩

/-- **Regression (every fault, launch and execution of `faultSem f`).** Audit 92
F5's counterexample `poInfRun`, an event `ι 0` after infinitely many distinct events `ι (n + 1)` in
program order, all kills, is no execution: no event has infinitely many program-order
predecessors (`Exec.locallyFinite`), and no execution has two kill events (`Exec.kill_unique`). -/
theorem poInf_not_exec (f : Fault) (L : Launch) (X : Exec (faultSem f) () L) (ι : ℕ → X.E)
    (hι : Function.Injective ι) :
    ¬ (∀ n, X.po (ι (n + 1)) (ι 0)) ∧ ¬ (∀ n, X.ev (ι (n + 1)) = .kill) := by
  refine ⟨fun h => Set.infinite_range_of_injective hι ((X.locallyFinite (ι 0)).subset ?_),
    fun h => absurd (hι (X.kill_unique (h 0) (h 1))) (by decide)⟩
  rintro _ ⟨n, rfl⟩
  cases n with
  | zero => exact .inr (.inl rfl)
  | succ n => exact .inr (.inr (.single (h n)))

/-- Audit 92 F5's `poInfRun f`, kept as raw events (the second low item): the
naturals, a fault of the agent with `f` at event `0` and the kill at every other event. -/
def poInfEv (f : Fault) : ℕ → Event unitVocab
  | 0 => .fault () f
  | _ + 1 => .kill

/-- The program order of `poInfRun`: every event `n > 0` before event `0`. -/
def poInfPo (a b : ℕ) : Prop := b = 0 ∧ 0 < a

/-- **`poInfRun` is no execution** (the second low item; every fault, launch,
execution of `faultSem f` and injective map): no execution embeds the events `poInfEv f` with
the program order `poInfPo`, by `poInf_not_exec`. -/
theorem poInfRun_not_exec (f : Fault) (L : Launch) (X : Exec (faultSem f) () L) (ι : ℕ → X.E)
    (hι : Function.Injective ι) :
    ¬ ((∀ n, X.ev (ι n) = poInfEv f n) ∧ ∀ a b, poInfPo a b → X.po (ι a) (ι b)) :=
  fun ⟨_, hpo⟩ => (poInf_not_exec f L X ι hι).1 fun n => hpo _ _ ⟨rfl, Nat.succ_pos n⟩

/-- The execution of `exitSem` at `L` whose one event is the kill. -/
@[expose] def killRun (L : Launch) : Exec exitSem () L where
  E := Unit
  ev _ := .kill
  po _ _ := False
  rf _ _ _ := False
  co _ _ := False
  sync _ := ∅
  land _ := none
  Φ _ := ()
  follows := ⟨fun _ => 0, fun _ _ => (), fun _ _ => none, fun _ => ⟨rfl, rfl⟩,
    fun _ _ _ => ⟨rfl, rfl⟩, ⟨.of_injective fun _ _ _ => rfl, fun _ _ _ he _ => nomatch he⟩,
    fun _ _ _ _ he => (nomatch he),
    fun _ _ _ he => (nomatch he), fun _ _ h => h.elim,
    fun _ _ _ hne => absurd (Subsingleton.elim _ _) hne⟩
  readsFrom := ⟨fun _ _ _ h => h.elim, fun _ _ _ _ he => by cases he⟩

/-- **Accepted.** `killRun L` is killed: it ends with the kill event, and has no reads-from, so no
event needs itself (`Exec.acyclic_of_rf_po`) and a cut holds the kill
(`machineSpace_killed_iff_acyclic`). -/
theorem killRun_killed (L : Launch) : exitSpace.killed (L := L) (killRun L) :=
  (machineSpace_killed_iff_acyclic exitObs (killRun L)).2
    ⟨⟨(), rfl⟩, (killRun L).acyclic_of_rf_po fun _ _ _ h => False.elim h⟩

/-- Audit 92 F5's `infKillRun`, kept as raw events (the second low item): the
naturals, the kill at event `0` and the exit step of the agent at every other event. -/
def infKillEv : ℕ → Event unitVocab
  | 0 => .kill
  | _ + 1 => .step () .exit none

/-- The program order of `infKillRun`: the steps in their order. -/
def infKillPo (a b : ℕ) : Prop := 0 < a ∧ a < b

/-- **`infKillRun` is no execution** (the second low item; every launch, execution
of `exitSem` and injective map): no execution embeds the events `infKillEv` with the program
order `infKillPo`, since an execution with a kill event is finite (`Exec.finite_of_kill`). -/
theorem infKillRun_not_exec (L : Launch) (X : Exec exitSem () L) (ι : ℕ → X.E)
    (hι : Function.Injective ι) :
    ¬ ((∀ n, X.ev (ι n) = infKillEv n) ∧ ∀ a b, infKillPo a b → X.po (ι a) (ι b)) :=
  fun ⟨hev, _⟩ =>
    haveI := X.finite_of_kill (e := ι 0) (hev 0)
    @not_finite ℕ _ (Finite.of_injective ι hι)

/-- Audit 92 F5's `lateKillRun`, kept as raw events (the second low item): the kill
at `false` and the exit step of the agent at `true`. -/
def lateKillEv : Bool → Event unitVocab
  | false => .kill
  | true => .step () .exit none

/-- The program order of `lateKillRun`: the kill before the exit step. -/
def lateKillPo (a b : Bool) : Prop := a = false ∧ b = true

/-- **`lateKillRun` is no execution** (the second low item; every launch, execution
of `exitSem` and map): no execution embeds the events `lateKillEv` with the program order
`lateKillPo`, since program order relates a kill event to nothing (`Exec.not_po_kill`). -/
theorem lateKillRun_not_exec (L : Launch) (X : Exec exitSem () L) (ι : Bool → X.E) :
    ¬ ((∀ b, X.ev (ι b) = lateKillEv b) ∧ ∀ a b, lateKillPo a b → X.po (ι a) (ι b)) :=
  fun ⟨hev, hpo⟩ => (X.not_po_kill (e := ι false) (hev false) (ι true)).1 (hpo _ _ ⟨rfl, rfl⟩)

/-- `killRun L` is not infinite (`machineSpace_killed_not_infiniteRun`). -/
theorem killRun_not_infiniteRun (L : Launch) : ¬ exitSpace.infiniteRun (L := L) (killRun L) :=
  machineSpace_killed_not_infiniteRun exitObs (killRun_killed L)

/-- `Exec.kill_last`, `Exec.not_po_kill`, `Exec.finite_of_kill` and `machineSpace_killed_iff` at
`killRun L` (every launch): its kill comes after every other event, program order relates it to
nothing, the run is finite, and it is killed because it has the kill and no reads-from. -/
example (L : Launch) :
    (∃ t : (killRun L).E → ℕ, ∀ e', e' ≠ () → t e' < t ()) ∧ (∀ e, ¬ (killRun L).po () e) ∧
      Finite (killRun L).E ∧ exitSpace.killed (L := L) (killRun L) :=
  have : Finite unitVocab.Agent := inferInstanceAs (Finite Unit)
  ⟨let ⟨t, _, h⟩ := (killRun L).kill_last (e := ()) rfl; ⟨t, h⟩,
    fun e => ((killRun L).not_po_kill (e := ()) rfl e).1, (killRun L).finite_of_kill (e := ()) rfl,
    (machineSpace_killed_iff exitObs (killRun L)
      ((killRun L).acyclic_of_rf_po fun _ _ _ h => False.elim h)).2 ⟨(), rfl⟩⟩

/-- `exitRun L` has no race under any contract, since no two of its events conflict
(`Contract.Race`, REDESIGN.md 4.1). -/
theorem exitRun_race_free {W : LawVocab} (C : Contract exitSpace W) (L : Launch) :
    ¬ C.Race (L := L) (exitRun L) :=
  fun ⟨_, _, _, h, _⟩ => h.1

/-- info: lint_strata: 2 declarations, no violation -/
#guard_msgs in
#lint_strata Unconditional.hw Hangs.hw

/-- **Mutant.** A U declaration that takes memory fairness as a law of the contract: its statement
mentions `Law.memFair`, which is liveness only (REDESIGN.md 4.1), so rule R1 rejects it. -/
@[stratum U]
theorem u_mem_fair {S : ExecSpace} {W : LawVocab} (C : Contract S W) (k : MemKind)
    (w : W.WordClass) [Provides C (.memFair k w)] {L : S.Launch} (X : S.Exec L)
    (hX : C.Consistent X) : C.Holds (.memFair k w) X :=
  Provides.holds X hX

/--
error: R1: GPUCore.Tests.Contract.u_mem_fair is @[stratum U] and reaches the memory-fairness law GPUCore.Law.memFair
-/
#guard_msgs in
#lint_strata u_mem_fair

/-- The memory-fairness law for the memory kind `k` and the word class `w`, under another name. -/
def fairLaw {W : LawVocab} (k : MemKind) (w : W.WordClass) : Law W := .memFair k w

/-- **Mutant.** `u_mem_fair` with the law named through the helper definition
`fairLaw`, in its premise and its conclusion: the same memory-fairness assumption, which R1 finds
through the footprint. -/
@[stratum U]
theorem u_fair_law {S : ExecSpace} {W : LawVocab} (C : Contract S W) (k : MemKind)
    (w : W.WordClass) [Provides C (fairLaw k w)] {L : S.Launch} (X : S.Exec L)
    (hX : C.Consistent X) : C.Holds (fairLaw k w) X :=
  Provides.holds X hX

/--
error: R1: GPUCore.Tests.Contract.u_fair_law is @[stratum U] and reaches the memory-fairness law GPUCore.Law.memFair
-/
#guard_msgs in
#lint_strata u_fair_law

/-- Whether the law `l` is a memory-fairness law, by cases on `l`. -/
def isMemFair {W : LawVocab} : Law W → Bool
  | .memFair _ _ => true
  | _ => false

/-- **Accepted.** A U declaration that takes from a contract a law `l` that is not a
memory-fairness law: it uses `isMemFair`, which analyses `Law` by cases, and assumes no memory
fairness. -/
@[stratum U]
theorem u_not_mem_fair {S : ExecSpace} {W : LawVocab} (C : Contract S W) (l : Law W)
    (_hl : isMemFair l = false) [Provides C l] {L : S.Launch} (X : S.Exec L)
    (hX : C.Consistent X) : C.Holds l X :=
  Provides.holds X hX

/-- info: lint_strata: 1 declaration, no violation -/
#guard_msgs in
#lint_strata u_not_mem_fair

/-- The liveness-UB freedom `NoLivenessUB Sem Sp PM V`, under another name. -/
def noUB {S : ExecSpace} (Sem : Semantics S) (Sp : Spec S) (PM : ProgressModel S)
    (V : LiveView S) : Prop :=
  NoLivenessUB Sem Sp PM V

/-- **Mutant.** An E declaration whose statement names `NoLivenessUB` through the
helper definition `noUB`: rule R7 finds it through the footprint of the statement. -/
@[stratum E]
theorem e_no_ub_helper {S : ExecSpace} (Sem : Semantics S) (Sp : Spec S) (PM : ProgressModel S)
    (V : LiveView S) (h : noUB Sem Sp PM V) : noUB Sem Sp PM V := h

/--
error: R7: GPUCore.Tests.Contract.e_no_ub_helper has a statement that reaches NoLivenessUB and is not @[stratum L]
-/
#guard_msgs in
#lint_strata e_no_ub_helper

/-- **Accepted.** An L declaration whose statement names `NoLivenessUB` through `noUB` and
concludes with `NoLivenessUB`. -/
@[stratum L]
theorem l_no_ub_helper {S : ExecSpace} (Sem : Semantics S) (Sp : Spec S) (PM : ProgressModel S)
    (V : LiveView S) (h : noUB Sem Sp PM V) : NoLivenessUB Sem Sp PM V := h

/-- info: lint_strata: 1 declaration, no violation -/
#guard_msgs in
#lint_strata l_no_ub_helper

/-- The SC model: `po ∪ rf ∪ co ∪ fr` is acyclic. -/
def scModel (A Lc : Type) : ClauseModel A Lc :=
  ⟨[.acyclic fun G a b => (G.po a b ∨ G.rf a b) ∨ (G.co a b ∨ G.fr a b)]⟩

/-- The SC model is strict. -/
theorem scModel_allStrict (A Lc : Type) : (scModel A Lc).AllStrict := by
  intro c hc
  rw [List.mem_singleton.1 hc]
  exact ⟨_, .union (.union .po .rf) (.union .co .fr), .inl rfl⟩

/-- T-SC at the SC model. -/
theorem sc_consistent {A Lc : Type} {tr : Trace A Lc} (hw : tr.WF) :
    (scModel A Lc).Consistent tr.graph :=
  tsc_strict (scModel_allStrict A Lc) hw

/-- info: 'GPUCore.tsc_strict' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in
#print axioms tsc_strict

/--
info: 'GPUCore.Ax_sub_Hw' depends on axioms: [propext, Classical.choice, Quot.sound]
-/
#guard_msgs in
#print axioms Ax_sub_Hw

/--
info: 'GPUCore.Hw_sub_Ax' depends on axioms: [propext, Classical.choice, Quot.sound]
-/
#guard_msgs in
#print axioms Hw_sub_Ax

/--
info: 'GPUCore.Unconditional.hw' depends on axioms: [propext, Classical.choice, Quot.sound]
-/
#guard_msgs in
#print axioms Unconditional.hw

/--
info: 'GPUCore.Hangs.hw' depends on axioms: [propext, Classical.choice, Quot.sound]
-/
#guard_msgs in
#print axioms Hangs.hw

/--
info: 'GPUCore.Terminates.mono' depends on axioms: [propext, Classical.choice, Quot.sound]
-/
#guard_msgs in
#print axioms Terminates.mono

/--
info: 'GPUCore.Hangs.anti' depends on axioms: [propext, Classical.choice, Quot.sound]
-/
#guard_msgs in
#print axioms Hangs.anti

/--
info: 'GPUCore.machineSpace_fault_iff' depends on axioms: [propext, Classical.choice, Quot.sound]
-/
#guard_msgs in
#print axioms machineSpace_fault_iff

/--
info: 'GPUCore.machineSpace_killed_not_infiniteRun' depends on axioms: [propext, Classical.choice, Quot.sound]
-/
#guard_msgs in
#print axioms machineSpace_killed_not_infiniteRun

/--
info: 'GPUCore.machineSpace_killed_iff' depends on axioms: [propext, Classical.choice, Quot.sound]
-/
#guard_msgs in
#print axioms machineSpace_killed_iff

/-- info: 'GPUCore.not_allStrict_acyclic_sameLoc' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in
#print axioms not_allStrict_acyclic_sameLoc

/-- info: 'GPUCore.not_allStrict_empty_po' does not depend on any axioms -/
#guard_msgs in
#print axioms not_allStrict_empty_po

/-- info: 'GPUCore.empty_po_fails' does not depend on any axioms -/
#guard_msgs in
#print axioms empty_po_fails

example :
    ({ scPerLoc := .derived, fenceProxy := .generic, causality := .rfFr, fenceSC := .absent,
       scOrderFix := none, nta := .absent } : PTXOptions) ≠
      { scPerLoc := .derived, fenceProxy := .generic, causality := .rfFr, fenceSC := .absent,
        scOrderFix := none, nta := .semantic } := by
  decide

/-! ## R-MIXED-RAW (LANES.md A8)

`Contract.raw` on a toy contract over `raceSpace`, in which any two events of an execution conflict
at the one location with a partial overlap: the contract's clauses admit only the executions with
no event, so R-MIXED-RAW's applicability holds at every launch (`applies_of_raw`), while
`exitRun`, a candidate with an event, has a mixed-size race, so the every-candidate condition
fails. `#footprint` prints `R-MIXED-RAW` for the applicability and for the hardware corollary
`Unconditional.hw_raw`, and the R-MIXED-RAW theorems pass the strata linter. -/

/-- Toy observations for `exitSem` under which any two events of an execution conflict, with a
partial overlap, at the one location. -/
@[expose] def raceObs : MachineObs exitSem () :=
  { exitObs with Conflict := fun _ _ _ _ => True, PartialOverlap := fun _ _ _ => True }

/-- The execution space of `exitSem`'s program under `raceObs`. -/
abbrev raceSpace : ExecSpace := machineSpace exitSem () raceObs

/-- The execution of `exitSem` at `L` with no event. -/
@[expose] def emptyRun (L : Launch) : Exec exitSem () L where
  E := Empty
  ev e := e.elim
  po _ _ := False
  rf _ _ _ := False
  co _ _ := False
  sync _ := ∅
  land _ := none
  Φ _ := ()
  follows := ⟨fun e => e.elim, fun _ _ => (), fun _ _ => none, fun _ => ⟨rfl, rfl⟩,
    fun _ _ _ => ⟨rfl, rfl⟩, ⟨.of_injective fun e => e.elim, fun e => e.elim⟩, fun e => e.elim,
    fun e => e.elim, fun e => e.elim, fun e => e.elim⟩
  readsFrom := ⟨fun e => e.elim, fun e => e.elim⟩

/-- A toy contract over `raceSpace` whose clauses admit only the executions with no event, which
orders and exempts no pair of events, and which applies at every launch. -/
@[expose] def emptyContract (W : LawVocab) : Contract raceSpace W where
  Consistent X := Exec.E X → False
  Applies _ := True
  survives := []
  Holds _ := fun _ => True
  ord _ _ _ _ := False
  exempt _ _ _ := False
  outcome := .defined
  ubScope := .perExecution
  clauses := []

/-- `emptyRun L` is a raw execution of `emptyContract W` under every numeric interpretation. -/
theorem emptyRun_raw (W : LawVocab) (N : NumRules) (L : Launch) :
    emptyRun L ∈ (Ax (emptyContract W) N).execs L :=
  ⟨fun e => e.elim, trivial, fun e => e.elim⟩

/-- R-MIXED-RAW's applicability of `emptyContract W` holds at every launch: its raw executions
have no event. -/
@[stratum U]
theorem emptyContract_raw_applies (W : LawVocab) (N : NumRules) (L : Launch) :
    ((emptyContract W).raw N).Applies L :=
  applies_of_raw fun _ hX ⟨a, _⟩ => hX.1 a

/-- `exitRun L` has a mixed-size race under `emptyContract W`: its one event, which lies in a cut
(`Exec.reached_of_rf_po`), conflicts with itself, with a partial overlap, and nothing orders or
exempts the pair. -/
theorem exitRun_mixedSizeRace (W : LawVocab) (L : Launch) :
    (emptyContract W).MixedSizeRace (L := L) (exitRun L) :=
  have hr := (exitRun L).reached_of_rf_po (fun _ _ _ h => False.elim h) ()
  ⟨(), (), (), ⟨trivial, hr, hr⟩, trivial, id, id, id⟩

/-- The every-candidate condition fails for `emptyContract W`: `exitRun L` is a candidate with a
mixed-size race. So R-MIXED-RAW's applicability does not give it. -/
theorem emptyContract_not_forall (W : LawVocab) (L : Launch) :
    ¬ ∀ X : raceSpace.Exec L, ¬ (emptyContract W).MixedSizeRace X :=
  fun h => h (exitRun L) (exitRun_mixedSizeRace W L)

/-- info: lint_strata: 12 declarations, no violation -/
#guard_msgs in
#lint_strata applies_of_raw applies_raw_of_forall Ax_raw Contract.raw_race
  Contract.raw_mixedSizeRace Contract.raw_survivorsRaw Provides.raw D1Laws.raw
  Unconditional.applies_raw Unconditional.hw_raw Hangs.hw_raw emptyContract_raw_applies

/--
info: footprint of GPUCore.Tests.Contract.emptyContract_raw_applies: 1 clause
  GPUCore.Contract.NoRawMixedRace: R-MIXED-RAW (mem), tiers {reading}, status {active}
---
info: footprint of GPUCore.Unconditional.hw_raw: 1 clause
  GPUCore.Contract.NoRawMixedRace: R-MIXED-RAW (mem), tiers {reading}, status {active}
-/
#guard_msgs in
#footprint emptyContract_raw_applies Unconditional.hw_raw

/--
info: 'GPUCore.Unconditional.hw_raw' depends on axioms: [propext, Classical.choice, Quot.sound]
-/
#guard_msgs in
#print axioms Unconditional.hw_raw

/--
info: 'GPUCore.Tests.Contract.emptyContract_raw_applies' depends on axioms: [propext, Classical.choice, Quot.sound]
-/
#guard_msgs in
#print axioms emptyContract_raw_applies

/-! ## `kickFair_iff` (LANES.md A11)

Under `spinObs`, the agent of `exitSem`'s program is a device thread runnable at every prefix,
and under `kickAlways` a kick is in force at every prefix, so `kickFair_iff`'s persistence
hypothesis holds from the empty prefix on. `spinRun L`, whose events are the naturals in their
order, all steps of the agent, is locally finite and kick-fair; `exitRun L`, with one event, is
locally finite and not kick-fair. -/

/-- Toy observations for `exitSem`: as `exitObs`, but the agent is runnable at every prefix. -/
@[expose] def spinObs : MachineObs exitSem () :=
  { exitObs with prefixRunnable := fun _ _ => True }

/-- The execution space of `exitSem`'s program under `spinObs`. -/
abbrev spinSpace : ExecSpace := machineSpace exitSem () spinObs

/-- A progress model over `spinObs` that guarantees no agent, keeps a kick in force at every
prefix, asks for no minimal progress or memory fairness, and admits kills. -/
@[expose] def kickAlways : ProgressModel spinSpace where
  guaranteed _ _ _ _ := False
  kick _ _ := True
  minimal := false
  memFair _ _ := False
  env := ⟨False, fun _ => True⟩
  admission := .kick

/-- The execution of `exitSem` at `L` whose events are the naturals, in their order, each an exit
step of the agent. -/
@[expose] def spinRun (L : Launch) : Exec exitSem () L where
  E := ℕ
  ev _ := .step () .exit none
  po a b := a < b
  rf _ _ _ := False
  co _ _ := False
  sync _ := ∅
  land _ := none
  Φ _ := ()
  follows := ⟨id, fun _ _ => (), fun _ _ => none, fun _ => ⟨rfl, rfl⟩, fun _ _ _ => ⟨rfl, rfl⟩,
    ⟨.of_injective fun _ _ h => h, fun _ _ _ _ _ => Iff.rfl⟩,
    fun _ _ _ _ he => by cases he; exact ⟨rfl, rfl⟩,
    fun _ _ _ he => (by cases he), fun _ _ _ => ⟨(), rfl, rfl⟩, fun _ _ he => by cases he⟩
  readsFrom := ⟨fun _ _ _ h => h.elim, fun _ _ _ _ he => by cases he⟩

/-- `kickFair_iff`'s persistence hypothesis under `spinObs` and `kickAlways`, for every
execution: from the empty cut on, a kick is in force and the agent is runnable. -/
theorem kickAlways_persists {L : Launch} (X : Exec exitSem () L) :
    ∃ S₀ : MachineCut X, ∀ S : MachineCut X, S₀.1.1 ⊆ S.1.1 →
      kickAlways.kick X S ∧ ∃ a, spinObs.device a ∧
        (spinObs.prefixRunnable S.1 a ∨ spinObs.prefixLaunchable S.1 a) :=
  ⟨⟨⟨∅, Set.finite_empty, fun _ _ _ h => h⟩, fun _ _ _ _ h => h,
      fun _ h => absurd h (Set.notMem_empty _)⟩,
    fun _ _ => ⟨trivial, (), trivial, .inl trivial⟩⟩

/-- `exitSem`'s program has finitely many device threads under `spinObs`: it has one agent. -/
theorem spinObs_agents : {a | spinObs.device a}.Finite :=
  @Set.toFinite _ _ (@Subtype.finite _ (inferInstanceAs (Finite Unit)) _)

/-- `spinRun L` is locally finite: `Exec.locallyFinite` at it (BUGS.md B145; before round 105, a
proof that the predecessors of `n` are at most `n`). -/
theorem spinRun_locallyFinite (L : Launch) : (spinRun L).LocallyFinite :=
  (spinRun L).locallyFinite

/-- `exitRun L` is locally finite: `Exec.locallyFinite` at it (BUGS.md B145; before round 105, a
proof that it has one event). -/
theorem exitRun_locallyFinite (L : Launch) : (exitRun L).LocallyFinite :=
  (exitRun L).locallyFinite

/-- The agent of `exitSem`'s program has infinitely many events in `spinRun L`: every natural is
one of its events. -/
theorem spinRun_infinite (L : Launch) : spinSpace.infinite (L := L) (spinRun L) () := by
  show Infinite {e : (spinRun L).E //
    ((spinRun L).ev e).agent? = some () ∧ Replay.Reached (spinRun L).PoKillRf e}
  exact Infinite.of_injective
    (fun n : ℕ => ⟨n, rfl, (spinRun L).reached_of_rf_po (fun _ _ _ h => False.elim h) n⟩)
    fun _ _ h => Subtype.mk.inj h

/-- **Accepted.** `spinRun L` is kick-fair under `kickAlways`, by `kickFair_iff`: its agent has
infinitely many events. -/
theorem spinRun_kickFair (L : Launch) : kickAlways.KickFair (spinRun L) :=
  (kickFair_iff (kickAlways_persists _) spinObs_agents).2 ⟨(), trivial, spinRun_infinite L⟩

/-- **Rejected.** `exitRun L` is not kick-fair under `kickAlways`, by `kickFair_iff`: its agent has
one event. -/
theorem exitRun_not_kickFair (L : Launch) : ¬ kickAlways.KickFair (exitRun L) := by
  intro h
  have : Finite (exitRun L).E := inferInstanceAs (Finite Unit)
  obtain ⟨a, -, hi⟩ :=
    (kickFair_iff (kickAlways_persists _) spinObs_agents).1 h
  have hf : Finite {e : (exitRun L).E // ((exitRun L).ev e).agent? = some a ∧
    Replay.Reached (exitRun L).PoKillRf e} := Subtype.finite
  exact @not_finite _ hi hf

/--
info: 'GPUCore.kickFair_iff' depends on axioms: [propext, Classical.choice, Quot.sound]
-/
#guard_msgs in
#print axioms kickFair_iff

/-! ## The cyclic singleton contract (audit GPU-03)

`cyclicContract W` over `exitSpace`: every candidate consistent, every law holding, and every
pair of events ordered at every location, so the one event of `exitRun L` precedes itself. It
provides `ordAcyclic`, as it provides every law, though its order has a cycle: its meaning of the
law is not the shared one (`LawSound`), so `Provides.ordAcyclic_sound` does not apply to it, and
it has no D1 laws (`cyclicContract_not_d1Laws`). -/

/-- The cyclic singleton contract. -/
@[expose] def cyclicContract (W : LawVocab) : Contract exitSpace W where
  Consistent _ := True
  Applies _ := True
  survives := []
  Holds _ _ _ := True
  ord _ _ _ _ := True
  exempt _ _ _ := False
  outcome := .defined
  ubScope := .perExecution
  clauses := []

/-- `cyclicContract W` provides `ordAcyclic`. -/
example (W : LawVocab) : Provides (cyclicContract W) .ordAcyclic := ⟨fun _ _ => trivial⟩

/-- GPU-03's regression: `exitRun L` is consistent under `cyclicContract W`, and its one event
precedes itself in the contract's order, which is so not acyclic, and the contract is not
`LawSound`. -/
theorem cyclicContract_not_lawSound (W : LawVocab) (L : Launch) :
    (cyclicContract W).Consistent (L := L) (exitRun L) ∧
      ¬ (cyclicContract W).OrdAcyclic (L := L) (exitRun L) ∧ ¬ LawSound (cyclicContract W) :=
  ⟨trivial, fun h => h () () (.single trivial),
    fun h => h.ordAcyclic (L := L) (exitRun L) trivial () () (.single trivial)⟩

/-- **Audit 103 F9's regression: the cyclic singleton has no D1 laws**, at any set of endpoint
rules: it provides `ordAcyclic` and every other law, but D1's laws ask `LawSound`, which it is
not (`cyclicContract_not_lawSound`). At 9b5350dd it had them at every `E`
(scratch/s104/b/verify/F9.lean). -/
theorem cyclicContract_not_d1Laws (W : LawVocab) (E : Set W.EndpointRule) :
    ¬ D1Laws (cyclicContract W) E :=
  fun h => (cyclicContract_not_lawSound W (plain 0 Dim3.one Dim3.one ⟨0, 0, 0⟩ 0)).2.2 h.sound

/-! ## R7 over hardware admission (audit GPU-07)

Rule R7's second half (GPUCore/Lint.lean `ruleR7Hw`; REDESIGN.md 2 R7, 4.1) on two toy contracts
whose UB voids the whole input, `toyCuda W` over `exitSpace` and `toyCudaRace W` over
`raceSpace`. A hardware statement over such a contract takes the applicability premise
`∀ L ∈ Sp.admits, C.Applies L`, and an L one also names a `NoLivenessUB` companion at the same
contract, numeric interpretation, specification and progress model. The fixtures that take an
assumed inclusion of hardware admission in the raw model in place of the premise, the shape that
GPU-07's base fixtures had (scratch/s111/b/verify/GPU-07.lean), are rejected with the rule's
message, over each contract and over a contract that is a variable, whose UB scope R7 cannot
decide and so reads as `.perInput`; so is an L statement with the premise and no companion. The
statements with the premise, and the L ones with the companion too, are accepted over both
contracts. Over the `.perExecution` contract `cyclicContract W` R7 asks for neither. The hangs
`Hangs.hw` and `Hangs.hw_raw` and the raw corollary `Unconditional.hw_raw` stay accepted (the
guards above): a hang is a countermodel, no claim of R7's shapes, and `hw_raw` discharges its
applicability by its raw U statement. -/

/-- A toy contract over `exitSpace` whose UB voids the whole input: every candidate consistent,
every law holding, no pair ordered or exempt, applying at every launch, with the UB scope
`.perInput`. -/
@[expose] def toyCuda (W : LawVocab) : Contract exitSpace W where
  Consistent _ := True
  Applies _ := True
  survives := []
  Holds _ _ _ := True
  ord _ _ _ _ := False
  exempt _ _ _ := False
  outcome := .defined
  ubScope := .perInput
  clauses := []

/-- A toy contract over `raceSpace` whose UB voids the whole input: as `emptyContract W`, whose
clauses admit only the executions with no event, but with the UB scope `.perInput`. -/
@[expose] def toyCudaRace (W : LawVocab) : Contract raceSpace W where
  Consistent X := Exec.E X → False
  Applies _ := True
  survives := []
  Holds _ := fun _ => True
  ord _ _ _ _ := False
  exempt _ _ _ := False
  outcome := .defined
  ubScope := .perInput
  clauses := []

/-- **Rejected by R7 (the U shape of GPU-07).** A raw U statement transferred to hardware
admission by an assumed inclusion `hsub` of hardware admission in the raw model, with no
applicability premise, over a contract `C` that is a variable, so whose UB scope R7 cannot
decide. -/
@[stratum U]
theorem r7_u_sub {S : ExecSpace} {W : LawVocab} {C : Contract S W} {N : NumRules} {Sp : Spec S}
    (h : Unconditional (Ax C N) Sp)
    (hsub : ∀ L ∈ Sp.admits, (Hw C N).execs L ⊆ (Ax C N).execs L) :
    Unconditional (Hw C N) Sp where
  safe L hL X hX := h.safe L hL X (hsub L hL hX)
  raceFree L hL X hX := h.raceFree L hL X (hsub L hL hX)
  «partial» L hL X hX := h.partial L hL X (hsub L hL hX)
  blocking hb L hL hr X hX := h.blocking hb L hL hr X (hsub L hL hX)

/-- **Rejected by R7 (the L shape of GPU-07).** A raw termination statement transferred to
hardware admission by an assumed inclusion `hsub`, with no applicability premise and no
`NoLivenessUB` companion, over a contract `C` that is a variable. -/
@[stratum L]
theorem r7_l_sub {S : ExecSpace} {W : LawVocab} {C : Contract S W} {N : NumRules} {Sp : Spec S}
    {PM : ProgressModel S} (h : Terminates (Ax C N) Sp PM)
    (hsub : ∀ L ∈ Sp.admits, (Hw C N).execs L ⊆ (Ax C N).execs L) :
    Terminates (Hw C N) Sp PM :=
  ⟨h.1, fun L hL X hX hm hf => h.2 L hL X (hsub L hL hX) hm hf⟩

/-- **Rejected by R7.** `r7_u_sub` over `toyCuda W`, whose UB scope is `.perInput`. -/
@[stratum U]
theorem r7_u_cuda_sub {W : LawVocab} {N : NumRules} {Sp : Spec exitSpace}
    (h : Unconditional (Ax (toyCuda W) N) Sp)
    (hsub : ∀ L ∈ Sp.admits, (Hw (toyCuda W) N).execs L ⊆ (Ax (toyCuda W) N).execs L) :
    Unconditional (Hw (toyCuda W) N) Sp :=
  r7_u_sub h hsub

/-- **Rejected by R7.** `r7_u_sub` over `toyCudaRace W`, whose UB scope is `.perInput`. -/
@[stratum U]
theorem r7_u_race_sub {W : LawVocab} {N : NumRules} {Sp : Spec raceSpace}
    (h : Unconditional (Ax (toyCudaRace W) N) Sp)
    (hsub : ∀ L ∈ Sp.admits, (Hw (toyCudaRace W) N).execs L ⊆ (Ax (toyCudaRace W) N).execs L) :
    Unconditional (Hw (toyCudaRace W) N) Sp :=
  r7_u_sub h hsub

/-- **Rejected by R7, twice.** `r7_l_sub` over `toyCuda W`: no applicability premise and no
companion. -/
@[stratum L]
theorem r7_l_cuda_sub {W : LawVocab} {N : NumRules} {Sp : Spec exitSpace}
    {PM : ProgressModel exitSpace} (h : Terminates (Ax (toyCuda W) N) Sp PM)
    (hsub : ∀ L ∈ Sp.admits, (Hw (toyCuda W) N).execs L ⊆ (Ax (toyCuda W) N).execs L) :
    Terminates (Hw (toyCuda W) N) Sp PM :=
  r7_l_sub h hsub

/-- **Rejected by R7.** A termination statement over hardware admission under `toyCudaRace W`
with the applicability premise and no `NoLivenessUB` companion. -/
@[stratum L]
theorem r7_l_race_applies {W : LawVocab} {N : NumRules} {Sp : Spec raceSpace}
    {PM : ProgressModel raceSpace} (h : Terminates (Ax (toyCudaRace W) N) Sp PM)
    (hap : ∀ L ∈ Sp.admits, (toyCudaRace W).Applies L) :
    Terminates (Hw (toyCudaRace W) N) Sp PM :=
  r7_l_sub h fun L hL => Hw_sub_Ax (hap L hL)

/-- **Accepted by R7.** A U statement over hardware admission under `toyCuda W` with the
applicability premise. -/
@[stratum U]
theorem r7_u_cuda_applies {W : LawVocab} {N : NumRules} {Sp : Spec exitSpace}
    (h : Unconditional (Ax (toyCuda W) N) Sp) (hap : ∀ L ∈ Sp.admits, (toyCuda W).Applies L) :
    Unconditional (Hw (toyCuda W) N) Sp :=
  h.hw hap

/-- **Accepted by R7.** A U statement over hardware admission under `toyCudaRace W` with the
applicability premise. -/
@[stratum U]
theorem r7_u_race_applies {W : LawVocab} {N : NumRules} {Sp : Spec raceSpace}
    (h : Unconditional (Ax (toyCudaRace W) N) Sp)
    (hap : ∀ L ∈ Sp.admits, (toyCudaRace W).Applies L) :
    Unconditional (Hw (toyCudaRace W) N) Sp :=
  h.hw hap

/-- **Accepted by R7.** A termination statement over hardware admission under `toyCuda W` with
the applicability premise and the `NoLivenessUB` companion over the raw model at the same
specification and progress model. -/
@[stratum L]
theorem r7_l_cuda_companion {W : LawVocab} {N : NumRules} {Sp : Spec exitSpace}
    {PM : ProgressModel exitSpace} {V : LiveView exitSpace}
    (h : Terminates (Ax (toyCuda W) N) Sp PM) (hap : ∀ L ∈ Sp.admits, (toyCuda W).Applies L)
    (_hub : NoLivenessUB (Ax (toyCuda W) N) Sp PM V) :
    Terminates (Hw (toyCuda W) N) Sp PM :=
  r7_l_sub h fun L hL => Hw_sub_Ax (hap L hL)

/-- **Accepted by R7.** A termination statement over hardware admission under `toyCudaRace W`
with the applicability premise and the `NoLivenessUB` companion over hardware admission at the
same specification and progress model. -/
@[stratum L]
theorem r7_l_race_companion {W : LawVocab} {N : NumRules} {Sp : Spec raceSpace}
    {PM : ProgressModel raceSpace} {V : LiveView raceSpace}
    (h : Terminates (Ax (toyCudaRace W) N) Sp PM)
    (hap : ∀ L ∈ Sp.admits, (toyCudaRace W).Applies L)
    (_hub : NoLivenessUB (Hw (toyCudaRace W) N) Sp PM V) :
    Terminates (Hw (toyCudaRace W) N) Sp PM :=
  r7_l_race_applies h hap

/-- **Accepted by R7.** `r7_u_sub` over `cyclicContract W`, whose UB scope is `.perExecution`:
R7 asks for no applicability premise there. -/
@[stratum U]
theorem r7_cyclic_u_sub {W : LawVocab} {N : NumRules} {Sp : Spec exitSpace}
    (h : Unconditional (Ax (cyclicContract W) N) Sp)
    (hsub : ∀ L ∈ Sp.admits,
      (Hw (cyclicContract W) N).execs L ⊆ (Ax (cyclicContract W) N).execs L) :
    Unconditional (Hw (cyclicContract W) N) Sp :=
  r7_u_sub h hsub

/-- **Accepted by R7.** `r7_l_sub` over `cyclicContract W`, whose UB scope is `.perExecution`:
R7 asks for no applicability premise and no companion there. (Round 111 stated it as the
conjunction of the U and the L statement, which R6 rejects under `@[stratum L]`; the U half is
`r7_cyclic_u_sub`.) -/
@[stratum L]
theorem r7_cyclic_sub {W : LawVocab} {N : NumRules} {Sp : Spec exitSpace}
    {PM : ProgressModel exitSpace} (ht : Terminates (Ax (cyclicContract W) N) Sp PM)
    (hsub : ∀ L ∈ Sp.admits,
      (Hw (cyclicContract W) N).execs L ⊆ (Ax (cyclicContract W) N).execs L) :
    Terminates (Hw (cyclicContract W) N) Sp PM :=
  r7_l_sub ht hsub

/--
error: R7: GPUCore.Tests.Contract.r7_u_sub concludes with GPUCore.Unconditional over hardware admission under the contract C, whose ubScope R7 cannot decide (it reduces to neither .perInput nor .perExecution), so R7 reads it as .perInput, and takes no applicability premise ∀ L ∈ Sp.admits, (C).Applies L (REDESIGN.md 4.1)
---
error: R7: GPUCore.Tests.Contract.r7_l_sub concludes with GPUCore.Terminates over hardware admission under the contract C, whose ubScope R7 cannot decide (it reduces to neither .perInput nor .perExecution), so R7 reads it as .perInput, and takes no applicability premise ∀ L ∈ Sp.admits, (C).Applies L (REDESIGN.md 4.1)
---
error: R7: GPUCore.Tests.Contract.r7_l_sub is an L hardware statement, GPUCore.Terminates over hardware admission under the contract C, whose ubScope R7 cannot decide (it reduces to neither .perInput nor .perExecution), so R7 reads it as .perInput, and names no NoLivenessUB companion: a premise NoLivenessUB over Ax or Hw of that contract at the same numeric interpretation, with the specification Sp and the progress model PM (REDESIGN.md 2 R7)
---
error: R7: GPUCore.Tests.Contract.r7_u_cuda_sub concludes with GPUCore.Unconditional over hardware admission under the contract toyCuda W, whose UB voids the whole input (its ubScope is .perInput), and takes no applicability premise ∀ L ∈ Sp.admits, (toyCuda W).Applies L (REDESIGN.md 4.1)
---
error: R7: GPUCore.Tests.Contract.r7_u_race_sub concludes with GPUCore.Unconditional over hardware admission under the contract toyCudaRace W, whose UB voids the whole input (its ubScope is .perInput), and takes no applicability premise ∀ L ∈ Sp.admits, (toyCudaRace W).Applies L (REDESIGN.md 4.1)
---
error: R7: GPUCore.Tests.Contract.r7_l_cuda_sub concludes with GPUCore.Terminates over hardware admission under the contract toyCuda W, whose UB voids the whole input (its ubScope is .perInput), and takes no applicability premise ∀ L ∈ Sp.admits, (toyCuda W).Applies L (REDESIGN.md 4.1)
---
error: R7: GPUCore.Tests.Contract.r7_l_cuda_sub is an L hardware statement, GPUCore.Terminates over hardware admission under the contract toyCuda W, whose UB voids the whole input (its ubScope is .perInput), and names no NoLivenessUB companion: a premise NoLivenessUB over Ax or Hw of that contract at the same numeric interpretation, with the specification Sp and the progress model PM (REDESIGN.md 2 R7)
---
error: R7: GPUCore.Tests.Contract.r7_l_race_applies is an L hardware statement, GPUCore.Terminates over hardware admission under the contract toyCudaRace W, whose UB voids the whole input (its ubScope is .perInput), and names no NoLivenessUB companion: a premise NoLivenessUB over Ax or Hw of that contract at the same numeric interpretation, with the specification Sp and the progress model PM (REDESIGN.md 2 R7)
-/
#guard_msgs in
#lint_strata r7_u_sub r7_l_sub r7_u_cuda_sub r7_u_race_sub r7_l_cuda_sub r7_l_race_applies

/-- info: lint_strata: 6 declarations, no violation -/
#guard_msgs in
#lint_strata r7_u_cuda_applies r7_u_race_applies r7_l_cuda_companion r7_l_race_companion
  r7_cyclic_u_sub r7_cyclic_sub

/-! ## R7 through a helper

Round 112's R7 read a claim's semantics only once unfolded at its head, and failed closed only
where the result named `Hw`, so a hardware statement over hardware admission stated through a
helper, `⟨hwExecsVia C N, C.Race, N⟩` with `hwExecsVia C N := (Hw C N).execs`, was read as no
hardware statement (scratch/s113/m/verify/R112-M1.lean, the U shape;
scratch/s114/b/verify/R112-M1-L.lean, the L shape). A semantics that reaches `Hw` through any
definition is now read up to definitional equality as `Hw C N` or `Ax C N` (GPUCore/Lint.lean
`reachesHw`, `semOfContract?`), and rejected when it is neither. So `r7_u_via` and `r7_l_via`,
`r7_u_sub` and `r7_l_race_applies` through the helper, are rejected with R7's messages over the
helper's contract, and `r7_u_none`, over hardware admission restricted to no execution, which is
neither, fails closed; the statements through the helper with the applicability premise, and the
L one with its `NoLivenessUB` companion through the helper too, are accepted, and so is a raw
statement through the raw model's helper `axExecsVia`, which reaches no `Hw`. Audit 114 M1:
round 114 tried definitional equality only at a semantics that reaches `Hw`, so `Hw C N`'s
execution set written out as a set-builder literal, which names no `Hw`, was skipped
(scratch/s115/b/verify/R114-M1.lean, R114-M1-L.lean); R7 now tries `semOfContract?` first, so
`r7_u_literal` and `r7_l_literal` are rejected with R7's messages. -/

/-- Hardware admission's executions under `C` and `N`, through a helper (audit 112 M1's shape):
`Semantics.mk (hwExecsVia C N) C.Race N` is `Hw C N` up to definitional equality only. -/
def hwExecsVia {S : ExecSpace} {W : LawVocab} (C : Contract S W) (N : NumRules) :
    (L : S.Launch) → Set (S.Exec L) :=
  (Hw C N).execs

/-- The raw model's executions under `C` and `N`, through a helper, as `hwExecsVia`. -/
def axExecsVia {S : ExecSpace} {W : LawVocab} (C : Contract S W) (N : NumRules) :
    (L : S.Launch) → Set (S.Exec L) :=
  (Ax C N).execs

/-- Hardware admission under `C` and `N` restricted to no execution: a semantics that reaches
`Hw` but is neither `Hw` nor `Ax` of a contract up to definitional equality. -/
def hwNone {S : ExecSpace} {W : LawVocab} (C : Contract S W) (N : NumRules) : Semantics S :=
  ⟨fun L => (Hw C N).execs L ∩ ∅, C.Race, N⟩

/-- **Rejected by R7 (the U shape).** `r7_u_sub` through the helper `hwExecsVia`:
no applicability premise, over a contract `C` that is a variable. -/
@[stratum U]
theorem r7_u_via {S : ExecSpace} {W : LawVocab} {C : Contract S W} {N : NumRules} {Sp : Spec S}
    (h : Unconditional (Ax C N) Sp)
    (hsub : ∀ L ∈ Sp.admits, hwExecsVia C N L ⊆ (Ax C N).execs L) :
    Unconditional ⟨hwExecsVia C N, C.Race, N⟩ Sp :=
  r7_u_sub h hsub

/-- **Rejected by R7 (the L shape).** A termination statement through the helper
`hwExecsVia` with the applicability premise and no `NoLivenessUB` companion. -/
@[stratum L]
theorem r7_l_via {S : ExecSpace} {W : LawVocab} {C : Contract S W} {N : NumRules} {Sp : Spec S}
    {PM : ProgressModel S} (h : Terminates (Ax C N) Sp PM)
    (hap : ∀ L ∈ Sp.admits, C.Applies L) :
    Terminates ⟨hwExecsVia C N, C.Race, N⟩ Sp PM :=
  r7_l_sub h fun L hL => Hw_sub_Ax (hap L hL)

/-- **Rejected by R7, failing closed.** A U statement over `hwNone C N`, which
reaches `Hw` and is neither `Hw` nor `Ax` of a contract, so its contract cannot be read. -/
@[stratum U]
theorem r7_u_none {S : ExecSpace} {W : LawVocab} {C : Contract S W} {N : NumRules} {Sp : Spec S}
    (h : Unconditional (Ax C N) Sp)
    (hsub : ∀ L ∈ Sp.admits, (hwNone C N).execs L ⊆ (Ax C N).execs L) :
    Unconditional (hwNone C N) Sp where
  safe L hL X hX := h.safe L hL X (hsub L hL hX)
  raceFree L hL X hX := h.raceFree L hL X (hsub L hL hX)
  «partial» L hL X hX := h.partial L hL X (hsub L hL hX)
  blocking hb L hL hr X hX := h.blocking hb L hL hr X (hsub L hL hX)

/--
error: R7: GPUCore.Tests.Contract.r7_u_via concludes with GPUCore.Unconditional over hardware admission under the contract C, whose ubScope R7 cannot decide (it reduces to neither .perInput nor .perExecution), so R7 reads it as .perInput, and takes no applicability premise ∀ L ∈ Sp.admits, (C).Applies L (REDESIGN.md 4.1)
---
error: R7: GPUCore.Tests.Contract.r7_l_via is an L hardware statement, GPUCore.Terminates over hardware admission under the contract C, whose ubScope R7 cannot decide (it reduces to neither .perInput nor .perExecution), so R7 reads it as .perInput, and names no NoLivenessUB companion: a premise NoLivenessUB over Ax or Hw of that contract at the same numeric interpretation, with the specification Sp and the progress model PM (REDESIGN.md 2 R7)
---
error: R7: GPUCore.Tests.Contract.r7_u_none concludes with GPUCore.Unconditional over a semantics that reaches hardware admission Hw but is not Ax or Hw of a contract, once unfolded at its head or up to definitional equality, so its contract cannot be inspected; R7 fails closed (REDESIGN.md 4.1)
-/
#guard_msgs in
#lint_strata r7_u_via r7_l_via r7_u_none

/-- **Rejected by R7 (the U shape).** `r7_u_sub` over `Hw C N`'s execution set
written out as a set-builder literal, which names no `Hw`: no applicability premise, over a
contract `C` that is a variable. -/
@[stratum U]
theorem r7_u_literal {S : ExecSpace} {W : LawVocab} {C : Contract S W} {N : NumRules}
    {Sp : Spec S} (h : Unconditional (Ax C N) Sp)
    (hsub : ∀ L ∈ Sp.admits, {X : S.Exec L | S.admissible N X ∧ (∀ l ∈ C.survives, C.Holds l X) ∧
      (C.Applies L → C.Consistent X)} ⊆ (Ax C N).execs L) :
    Unconditional ⟨fun L => {X | S.admissible N X ∧ (∀ l ∈ C.survives, C.Holds l X) ∧
      (C.Applies L → C.Consistent X)}, C.Race, N⟩ Sp :=
  r7_u_sub h hsub

/-- **Rejected by R7 (the L shape).** A termination statement over `Hw C N`'s
execution set written out as a literal, with the applicability premise and no `NoLivenessUB`
companion. -/
@[stratum L]
theorem r7_l_literal {S : ExecSpace} {W : LawVocab} {C : Contract S W} {N : NumRules}
    {Sp : Spec S} {PM : ProgressModel S} (h : Terminates (Ax C N) Sp PM)
    (hap : ∀ L ∈ Sp.admits, C.Applies L) :
    Terminates ⟨fun L => {X | S.admissible N X ∧ (∀ l ∈ C.survives, C.Holds l X) ∧
      (C.Applies L → C.Consistent X)}, C.Race, N⟩ Sp PM :=
  r7_l_sub h fun L hL => Hw_sub_Ax (hap L hL)

/--
error: R7: GPUCore.Tests.Contract.r7_u_literal concludes with GPUCore.Unconditional over hardware admission under the contract C, whose ubScope R7 cannot decide (it reduces to neither .perInput nor .perExecution), so R7 reads it as .perInput, and takes no applicability premise ∀ L ∈ Sp.admits, (C).Applies L (REDESIGN.md 4.1)
---
error: R7: GPUCore.Tests.Contract.r7_l_literal is an L hardware statement, GPUCore.Terminates over hardware admission under the contract C, whose ubScope R7 cannot decide (it reduces to neither .perInput nor .perExecution), so R7 reads it as .perInput, and names no NoLivenessUB companion: a premise NoLivenessUB over Ax or Hw of that contract at the same numeric interpretation, with the specification Sp and the progress model PM (REDESIGN.md 2 R7)
-/
#guard_msgs in
#lint_strata r7_u_literal r7_l_literal

/-- **Accepted by R7.** A U statement through the helper `hwExecsVia` under
`toyCuda W` with the applicability premise. -/
@[stratum U]
theorem r7_u_via_applies {W : LawVocab} {N : NumRules} {Sp : Spec exitSpace}
    (h : Unconditional (Ax (toyCuda W) N) Sp) (hap : ∀ L ∈ Sp.admits, (toyCuda W).Applies L) :
    Unconditional ⟨hwExecsVia (toyCuda W) N, (toyCuda W).Race, N⟩ Sp :=
  h.hw hap

/-- **Accepted by R7.** A termination statement through the helper `hwExecsVia`
under `toyCudaRace W` with the applicability premise and the `NoLivenessUB` companion through the
helper too. -/
@[stratum L]
theorem r7_l_via_companion {W : LawVocab} {N : NumRules} {Sp : Spec raceSpace}
    {PM : ProgressModel raceSpace} {V : LiveView raceSpace}
    (h : Terminates (Ax (toyCudaRace W) N) Sp PM)
    (hap : ∀ L ∈ Sp.admits, (toyCudaRace W).Applies L)
    (_hub : NoLivenessUB ⟨hwExecsVia (toyCudaRace W) N, (toyCudaRace W).Race, N⟩ Sp PM V) :
    Terminates ⟨hwExecsVia (toyCudaRace W) N, (toyCudaRace W).Race, N⟩ Sp PM :=
  r7_l_race_applies h hap

/-- **Accepted by R7.** A raw U statement through the raw model's helper
`axExecsVia`, which reaches no `Hw`: no hardware statement. -/
@[stratum U]
theorem r7_u_ax_via {S : ExecSpace} {W : LawVocab} {C : Contract S W} {N : NumRules}
    {Sp : Spec S} (h : Unconditional (Ax C N) Sp) :
    Unconditional ⟨axExecsVia C N, C.Race, N⟩ Sp :=
  h

/-- info: lint_strata: 3 declarations, no violation -/
#guard_msgs in
#lint_strata r7_u_via_applies r7_l_via_companion r7_u_ax_via

-- R7 reads the helper's semantics as `Hw C N`, and `hwNone C N` and the raw helper's as no
-- hardware admission (GPUCore/Lint.lean `semOfContract?`).
/-- info: [true, false, false] -/
#guard_msgs in
#eval show Lean.Meta.MetaM (List Bool) from do
  let read (n : Lean.Name) : Lean.Meta.MetaM Bool := do
    Lean.Meta.forallTelescope (← Lean.getConstInfo n).type fun _ body => do
      let some sem := body.getAppArgs[1]? | return false
      return (← semOfContract? sem).any (·.isAppOfArity ``Hw 4)
  [``r7_u_via, ``r7_u_none, ``r7_u_ax_via].mapM read

-- Both of the first two reach `Hw` (`reachesHw`), and the raw helper's semantics does not.
/-- info: [true, true, false] -/
#guard_msgs in
#eval show Lean.Meta.MetaM (List Bool) from
  [``r7_u_via, ``r7_u_none, ``r7_u_ax_via].mapM fun n => do
    Lean.Meta.forallTelescope (← Lean.getConstInfo n).type fun _ body => do
      let some sem := body.getAppArgs[1]? | return false
      reachesHw sem

end GPUCore.Tests.Contract
