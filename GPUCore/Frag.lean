module

public import GPUCore.Par
public import GPUCore.FragProg
public import GPUCore.FragOrder
import Mathlib.Order.Extension.Linear
import Mathlib.Data.Finset.Sort

/-!
# A PTX fragment whose candidates its thread semantics generates

A fragment of PTX: loads and stores of bytes at immediate addresses (a store's bytes immediate or
a register's), the arrive and the wait of a CTA barrier, and fences, each with a memory-order
qualifier and a scope. For it:
* `Frag.V` and `Frag.sem`: its vocabulary and thread semantics (GPUCore/Machine.lean's `Vocab`
  and `ThreadSem`): one agent per thread, a byte per location, and a step per instruction, the
  thread's exit after its last;
* `Frag.Run`: its runs, finite executions (`Exec`) in which every thread has an exit event and
  none faults; a run is a graph and may represent a hang: `Frag.Terminates` says
  that a candidate's events, its exits among them, are reached, as `ptxSpace.done` asks;
* `Frag.Run.cand`: the PTX candidate (GPUCore/PTX95.lean's `PTX.Cand`) of a run, given a Fence-SC
  order, which no thread semantics produces;
* `Frag.Cands`: the candidates of a program stated without a run, one event per instruction
  position, the labels read off the instructions;
* `Frag.cands_of_run`: the candidate of every run, with every Fence-SC order, is in `Cands`, when
  the program is placed at the launch (`Litmus.Placed`: each thread is a thread of the launch's
  grid, with the launch's GPU, cluster, CTA and thread number, and each thread of the grid is one
  of the program's, audit 174 H1, so a candidate covers the launch, `Frag.Cands.covers`); a
  run's program is in bounds (`Litmus.InBounds`, each access within the program's bytes and
  naturally aligned), which `Cands` requires;
* `Frag.CProg`, `Frag.csem`, `Frag.CRun`, `Frag.CRun.ccand`: the programs with a compute step
  (a function of the registers before each instruction), their thread semantics, runs and
  candidates; `Frag.crun_pos`, `Frag.ccands_pos` and `Frag.ccands_of_run`: the candidate of every
  computing run is in `Cands` of its fragment program. A fragment program is the computing one
  whose compute step changes nothing (`Frag.CProg.ofLitmus`, `Frag.Run.toC`, `Frag.toC_cand`), and
  `Frag.cands_of_run` and `Frag.step_ok` are `ccands_of_run` and `cstep_ok` there (moved from
  GPUCore/FragCompute.lean in round 204);
* `Frag.run_of_cands`: every candidate in `Cands` is isomorphic to the candidate of a run
  (`PTX.Cand.Iso`), with the candidate's coherence and Fence-SC order: the run's events are the
  candidate's, each the step of its position, and each read's reply holds the values that the
  candidate's reads-from gives it, through the writes' sources;
* `Frag.cands_iff`: the two together, for every program placed at the launch and candidate;
* `Frag.ptx95_covers` and `Frag.amd_covers`: a candidate of `Cands` that PTX95 allows at an
  option, or the HSA model allows, is isomorphic to the candidate of a run, which it allows;
* `Frag.ptxProg`: the PTX program of a program in the supported domain (`Litmus.Supported`: in
  bounds and with matched barrier pairs).
* the value theorem (G1 step 2) at runs, declared in GPUCore/ParInst.lean in the namespace
  `GPUCore.Frag` (a module that uses them needs `import GPUCore.ParInst`): `Frag.ptx95_value`,
  `Frag.ptx95_value_of_terminates`, `Frag.ptx95_value_of_noFenceSC`, `Frag.amd_value`,
  `Frag.amd_value_of_noRace` and `Frag.amd_value_of_weak` (moved there in round 186, R184-M2,
  statements unchanged), corollaries of `Frag.run_value_of_laws` (moved with them), and
  `Frag.amd_value_bar` and `Frag.ptx95_value_of_weak` (there since round 183). A candidate of a
  run that PTX95 allows with no cycle of `Cand.PreservedRfBar` and the Fence-SC order (implied by
  `Terminates` when there is no `fence.sc`), or a terminating candidate that the HSA model
  allows, whose conflicting accesses its order relates (race freedom at that order, not PTX95's
  `DataRace`), is numbered by an interleaving (`Frag.IsInterleaving`: valid, each hold,
  `Cand.BarHold`, forwards, and the candidate's labels, program order, dependencies and
  reads-from those of the interleaving) whose sequential bytes (`Frag.scByte`) each read of the
  run returns (`Frag.RunValues`). `Frag.run_value_of_laws` is over any contract with the laws it
  uses (`Frag.ValueLaws`) whose order has no cycle with the barrier waits (`Cand.BarNeeds`), and
  is the parallel machine's value theorem at that order (`Par.run_il`, through
  `Par.ExecGraph.par_value`), as is `Frag.value_of_laws` (`Par.cand_par`), moved with it. The
  sequential bytes are those of the interleaving built from the run's own reads-from, not of an
  independent sequential machine. This module keeps `Frag.ptx95_value_weak`, whose order step is
  `Frag.weak_value_of_laws` (a linear extension, `exists_linear`, not the machine's laws) and whose
  value step is `Frag.run_values`: the machine's value case analysis (GPUCore/Par.lean's
  `Par.ExecGraph.seq_value`) at the run's events and reads-from, its sequential
  value read as `scByte` (`Frag.seqVal_scByte`).
* `Frag.base_of_weak` (R177-M2, the route of `Frag.ptx95_value_of_weak`): PTX95's race freedom
  gives the ordering premise when each conflicting pair has a weak access (so is not morally
  strong) and, under `rfCoFr`, each coherence edge is a chain of coherence edges between
  overlapping writes (a restriction of this proof, not of PTX ISA 9.5 §8.9.6, whose
  coherence is transitive and so may relate writes that share no byte).

`cands_iff`, `ptx95_covers` and `amd_covers` speak of graphs that may represent hangs: none has a
termination premise or conclusion (`Terminates`).

This module defines the thread semantics (`Frag.request`, `Frag.sem`), the runs, `Cands`, and
proves the statements above. The declarations they build on that need none of them are in two
modules it imports publicly, so `import GPUCore.Frag` provides them too:
GPUCore/FragProg.lean (the instructions, programs, accesses, vocabulary, labels, instruction
positions and the byte chase of `run_of_cands`) and GPUCore/FragOrder.lean (`Terminates`,
`IsWeakInterleaving`, `scByte` and the lemmas on candidates' orders that the value theorem uses).
-/

@[expose] public section

namespace GPUCore.Frag

/-- The request of the instruction `i` at the position `pc` of the instructions `is`, with the
registers `regs`. -/
def request (is : List Instr) (pc : ℕ) (regs : ℕ → List UInt8) : Instr → Request V
  | .ld _ addr size sem scope => .access [⟨false, addr, size, sem, scope, [], pc⟩]
  | .st addr size src sem scope =>
    let bs := match src with
      | .imm bs => bs
      | .reg r => regs r
    .access [⟨true, addr, size, sem, scope, padTo size bs, pc⟩]
  | .arrive id => .coll (id, arrivePhase is id pc) false ()
  | .wait id => .coll (id, waitedPhase is id pc) true ()
  | .fence sem scope => .fence (sem, scope)

/-- The instruction `i` accesses memory within `P`'s bytes at a naturally aligned address (a
multiple of its number of bytes), or does not access memory. `sem` faults at any other access. PTX
ISA 9.5 §6.4.1 makes a misaligned access undefined: "The address must be naturally aligned to a
multiple of the access size. If an address is not properly aligned, the resulting behavior is
undefined. For example, among other things, the access may proceed by silently masking off
low-order address bits to achieve proper rounding, or the instruction may fault." The fragment
reads it as a fault, one of the behaviors the text names, and gives a misaligned access no other
behavior; HSA 1.2 §3.3.2 makes only a misaligned atomic undefined, so at the HSA model the fault
of a misaligned weak access is the fragment's reading of PTX, not HSA's. Elsewhere in GPUCore's
fragment modules an access out of bounds is one that is not `InBoundsInstr`, a misaligned one
included. -/
def Litmus.InBoundsInstr (P : Litmus) : Instr → Prop
  | .ld _ addr size _ _ => 1 ≤ size ∧ addr + size ≤ P.bytes ∧ addr % size = 0
  | .st addr size _ _ _ => 1 ≤ size ∧ addr + size ≤ P.bytes ∧ addr % size = 0
  | _ => True

/-- `Litmus.InBoundsInstr` is decidable. -/
instance (P : Litmus) : (i : Instr) → Decidable (P.InBoundsInstr i)
  | .ld _ addr size _ _ =>
    inferInstanceAs (Decidable (1 ≤ size ∧ addr + size ≤ P.bytes ∧ addr % size = 0))
  | .st addr size _ _ _ =>
    inferInstanceAs (Decidable (1 ≤ size ∧ addr + size ≤ P.bytes ∧ addr % size = 0))
  | .arrive _ => inferInstanceAs (Decidable True)
  | .wait _ => inferInstanceAs (Decidable True)
  | .fence _ _ => inferInstanceAs (Decidable True)

/-- Every access of `P` reads or writes at least one byte, all within its memory, at a naturally
aligned address (`Litmus.InBoundsInstr`). -/
def Litmus.InBounds (P : Litmus) : Prop := ∀ t ∈ P.threads, ∀ i ∈ t, P.InBoundsInstr i

/-- `Litmus.InBounds` is decidable. -/
instance (P : Litmus) : Decidable P.InBounds :=
  inferInstanceAs (Decidable (∀ t ∈ P.threads, ∀ i ∈ t, P.InBoundsInstr i))

/-- The instruction `i` accesses bytes of one memory kind, or does not access
memory: each of its `size` bytes from `addr` has the kind of the first (`P.space`), the kind
`evLabel` labels the access with. `Litmus.InBoundsInstr` does not ask it: with the byte `0` in
device memory and the byte `1` in group-local memory, the aligned two-byte access at `0` is in
bounds and is labelled device memory, so its byte `1` is labelled with a kind other than the one
a one-byte access of `1` is labelled with (GPUCoreTest/Frag.lean's `mixP`). -/
def Litmus.OneKindInstr (P : Litmus) : Instr → Prop
  | .ld _ addr size _ _ => ∀ j < size, P.space (addr + j) = P.space addr
  | .st addr size _ _ _ => ∀ j < size, P.space (addr + j) = P.space addr
  | _ => True

/-- `Litmus.OneKindInstr` is decidable. -/
instance (P : Litmus) : (i : Instr) → Decidable (P.OneKindInstr i)
  | .ld _ addr size _ _ =>
    inferInstanceAs (Decidable (∀ j < size, P.space (addr + j) = P.space addr))
  | .st addr size _ _ _ =>
    inferInstanceAs (Decidable (∀ j < size, P.space (addr + j) = P.space addr))
  | .arrive _ => inferInstanceAs (Decidable True)
  | .wait _ => inferInstanceAs (Decidable True)
  | .fence _ _ => inferInstanceAs (Decidable True)

/-- Every access of `P` is of one memory kind (`Litmus.OneKindInstr`): no access
spans bytes of two kinds. The fragment's semantics does not ask it (an access over a mixed span
runs, labelled with the kind of its first byte), nor do `Litmus.Supported` and `Cands`
(GPUCoreTest/Frag.lean's `mixP` is supported and labels one byte with two kinds);
only the theorems that read the label's memory kind
(`PTX.Label.mem`) of a byte take it as a premise (`posLabel_mem`). Every program with one kind for
all its bytes has it (`Litmus.oneKind_of_const`), every program with the default `space` among
them. -/
def Litmus.OneKind (P : Litmus) : Prop := ∀ t ∈ P.threads, ∀ i ∈ t, P.OneKindInstr i

/-- `Litmus.OneKind` is decidable. -/
instance (P : Litmus) : Decidable P.OneKind :=
  inferInstanceAs (Decidable (∀ t ∈ P.threads, ∀ i ∈ t, P.OneKindInstr i))

/-- **A program with one memory kind for all its bytes has accesses of one kind** (for every
program whose `space` is constant, whatever its instructions; every program with the default
`space`, device memory, among them). -/
theorem Litmus.oneKind_of_const {P : Litmus} (h : ∀ ℓ ℓ', P.space ℓ = P.space ℓ') : P.OneKind := by
  intro t _ i _
  cases i with
  | ld _ addr _ _ _ => exact fun j _ => h (addr + j) addr
  | st addr _ _ _ _ => exact fun j _ => h (addr + j) addr
  | _ => trivial

/-- `P` is placed at `L`: every thread `a` of `P` is a thread of
`L`'s grid (`Launch.InGrid`), and its GPU, cluster, CTA and thread number (`P.pos a`) are the
launch's for it, `(L.device, L.clusterIndex a, L.cta a, a)`, the form of GPUCore/PTXSpace.lean's
`Launch.qualified L a`, so the labels' threads are the launch's; and every thread of `L`'s grid is
a thread of `P` (`L.grid.volume * L.block.volume ≤ P.threads.length`), so `P` lists the whole
launch and no participant of a barrier is left out (`Cands.covers`). Before audit 174 H1 the
second half was missing: a one-thread program was placed at a launch of two threads
(GPUCoreTest/Frag.lean's `h1P_not_placed`). -/
def Litmus.Placed (P : Litmus) (L : Launch) : Prop :=
  (∀ a < P.threads.length, L.InGrid a ∧ P.pos a = (L.device, L.clusterIndex a, L.cta a, a)) ∧
    L.grid.volume * L.block.volume ≤ P.threads.length

/-- `Litmus.Placed` is decidable. -/
instance (P : Litmus) (L : Launch) : Decidable (P.Placed L) :=
  inferInstanceAs (Decidable ((∀ a < P.threads.length,
    L.InGrid a ∧ P.pos a = (L.device, L.clusterIndex a, L.cta a, a)) ∧
      L.grid.volume * L.block.volume ≤ P.threads.length))

/-- `P` is in the fragment's supported domain: in bounds
(`Litmus.InBounds`: no access faults) and with matched barrier pairs (`Litmus.Paired`). It does
not ask `Litmus.OneKind`: a supported program may access bytes of two memory kinds
in one access, labelled with the first byte's kind (GPUCoreTest/Frag.lean's `mixP`). -/
def Litmus.Supported (P : Litmus) : Prop := P.InBounds ∧ P.Paired

/-- `Litmus.Supported` is decidable. -/
instance (P : Litmus) : Decidable P.Supported :=
  inferInstanceAs (Decidable (P.InBounds ∧ P.Paired))

/-- The fragment's thread semantics. A thread's state is its index, its next instruction position
and its registers. A step reads the reply to the last request (a load's bytes into its register),
then issues the request of the next instruction; past the last it exits, and a step after the
exit, or at an access out of bounds or misaligned (`Litmus.InBoundsInstr`), faults
(`Fault.noRule`). The initial memory is the
program's. -/
def sem : ThreadSem V where
  Prog := Litmus
  TState := ℕ × ℕ × (ℕ → List UInt8)
  init _ _ a := (a, 0, fun _ => [])
  step P s y :=
    let regs := absorb P s.1 s.2.1 s.2.2 y
    let is := P.instrs s.1
    match is[s.2.1]? with
    | some i =>
      if P.InBoundsInstr i then .ok ((s.1, s.2.1 + 1, regs), request is s.2.1 regs i)
      else .error .noRule
    | none => if s.2.1 = is.length then .ok ((s.1, s.2.1 + 1, regs), .exit) else .error .noRule
  initMem P _ ℓ := P.init ℓ

/-- A run of `P` at `L` has an exit event per thread: every event is a step of a thread of `P` (no
fault and no kill), and every thread of `P` has an exit event. This is not termination: the run is a graph, and its exits need not be reached at
`Cand.PreservedRfBar`, as `ptxSpace.done` asks (GPUCore/PTX95.lean); a run may represent a hang,
such as two threads that cross two barriers (GPUCoreTest/Frag.lean's `cr_not_terminates`).
`Terminates` says that a candidate's events are reached. -/
def Complete {P : Litmus} {L : Launch} (R : Exec sem P L) : Prop :=
  (∀ e, ∃ a r y, R.ev e = .step a r y ∧ a < P.threads.length) ∧
  ∀ a < P.threads.length, ∃ e y, R.ev e = .step a .exit y

/-- The runs of `P` at `L`: finite executions of `sem` with an exit event per thread (`Complete`),
graphs that may represent hangs (`Terminates`). -/
def Run (P : Litmus) (L : Launch) : Type 1 := {R : Exec sem P L // Finite R.E ∧ Complete R}

/-- The PTX candidate of the run `R` of `P` with the Fence-SC order `sc`: `R`'s events labelled by
`evLabel`, its program order and reads-from (a byte is a location), its coherence between two
writes (the instructions' labels say which events these are; `Exec` leaves its `co` to the memory
model and constrains it nowhere, so the candidate keeps the part a coherence order can have: the
pairs of writes, overlapping or not, since PTX95's `CoDef` makes `co` transitive and so relates
writes that share no byte through a third), `sc`, and the data dependency `dataDep`
as both dependency relations. -/
def Run.cand {P : Litmus} {L : Launch} (R : Run P L) (sc : R.1.E → R.1.E → Prop) : PTX.Cand where
  E := R.1.E
  lab e := evLabel P (R.1.ev e)
  po := R.1.po
  rf := R.1.rf
  co w w' := R.1.co w w' ∧ (evLabel P (R.1.ev w)).IsWrite ∧ (evLabel P (R.1.ev w')).IsWrite
  sc := sc
  dep := dataDep P R.1.ev R.1.po
  sdep := dataDep P R.1.ev R.1.po

/-- The label of the position `p` of `P`, read off its instruction as `evLabel` reads the event of
its step; the position past the last is the exit. -/
def posLabel (P : Litmus) (p : InstrPos P) : PTX.Label :=
  let a := p.1.1
  let is := P.instrs a
  match is[p.1.2]? with
  | some i => evLabel P (.step a (request is p.1.2 (fun _ => []) i) none)
  | none => evLabel P (.step a .exit none)

/-- **A position's label has the memory kind of each byte it accesses** (for every
program whose accesses are of one kind, `Litmus.OneKind`, every position and byte): the label's
`mem`, the kind of the access's first byte (`evLabel`), is the kind of every byte it accesses.
Without `OneKind` it fails: GPUCoreTest/Frag.lean's `mixP_mem` labels the two-byte access of
`mixP 1` with device memory, its byte `1` being group-local. -/
theorem posLabel_mem {P : Litmus} (hP : P.OneKind) {p : InstrPos P} {ℓ : ℕ}
    (hb : (posLabel P p).Byte ℓ) : (posLabel P p).mem = P.space ℓ := by
  obtain ⟨-, h1, h2⟩ := hb
  revert h1 h2
  simp only [posLabel]
  cases hi : (P.instrs p.1.1)[p.1.2]? with
  | none => simp [evLabel]
  | some i =>
    have hk : P.OneKindInstr i := hP _ (instrs_mem p.2.1) i (List.mem_of_getElem? hi)
    cases i with
    | ld dst addr size s sc =>
      intro h1 h2
      have h := hk (ℓ - addr) (by simp [evLabel, request] at h1 h2; omega)
      simp only [evLabel, request] at h1 h2 ⊢
      rw [← h, Nat.add_sub_cancel' h1]
    | st addr size src s sc =>
      intro h1 h2
      have h := hk (ℓ - addr) (by simp [evLabel, request] at h1 h2; omega)
      simp only [evLabel, request] at h1 h2 ⊢
      rw [← h, Nat.add_sub_cancel' h1]
    | _ => simp [evLabel, request]

/-- **Two positions that access a byte are labelled with one memory kind** (for
every program whose accesses are of one kind, `Litmus.OneKind`, positions and byte): both labels'
`mem` are the byte's kind (`posLabel_mem`). `mixP_mem` (GPUCoreTest/Frag.lean) is the
counterexample without `OneKind`. -/
theorem posLabel_mem_eq {P : Litmus} (hP : P.OneKind) {p p' : InstrPos P} {ℓ : ℕ}
    (hb : (posLabel P p).Byte ℓ) (hb' : (posLabel P p').Byte ℓ) :
    (posLabel P p).mem = (posLabel P p').mem :=
  (posLabel_mem hP hb).trans (posLabel_mem hP hb').symm

/-- **The candidates of `P` at `L`, stated without a run**: `X`'s events are `P`'s instruction
positions (an equivalence `pos`), with their labels (`posLabel`); program order is the order of
positions within a thread; reads-from relates a write to a read of a byte both access, the read
not before the write, with at most one source per byte; coherence relates only writes (overlapping
or not); and both dependency relations relate a load to a later store of its thread
whose source register it writes, no load of that register between them. `P` is placed at `L`
(`Litmus.Placed`) and in bounds (`Litmus.InBounds`): a program with an access out of bounds faults, has no run, and has no candidate (so
`ptxProg` asks for `Litmus.Supported`). A candidate is a graph and may represent a
hang (`Terminates`). -/
def Cands (P : Litmus) (L : Launch) (X : PTX.Cand) : Prop :=
  P.Placed L ∧ P.InBounds ∧
  ∃ pos : X.E ≃ InstrPos P,
    (∀ e, X.lab e = posLabel P (pos e)) ∧
    (∀ e e', X.po e e' ↔ (pos e).1.1 = (pos e').1.1 ∧ (pos e).1.2 < (pos e').1.2) ∧
    (∀ w e ℓ, X.rf w e ℓ → (X.lab w).IsWrite ∧ (X.lab w).Byte ℓ ∧ (X.lab e).IsRead ∧
      (X.lab e).Byte ℓ ∧ w ≠ e ∧ ¬ X.po e w) ∧
    (∀ w w' e ℓ, X.rf w e ℓ → X.rf w' e ℓ → w = w') ∧
    (∀ w w', X.co w w' → (X.lab w).IsWrite ∧ (X.lab w').IsWrite) ∧
    (∀ w e, X.dep w e ↔ X.sdep w e) ∧
    (∀ w e, X.dep w e ↔ X.po w e ∧ ∃ r,
      (∃ addr size s sc, (P.instrs (pos w).1.1)[(pos w).1.2]? = some (.ld r addr size s sc)) ∧
      (∃ addr size s sc,
        (P.instrs (pos e).1.1)[(pos e).1.2]? = some (.st addr size (.reg r) s sc)) ∧
      ∀ m, X.po w m → X.po m e →
        ¬ ∃ addr size s sc, (P.instrs (pos m).1.1)[(pos m).1.2]? = some (.ld r addr size s sc))

/-- The fragment's supported programs as PTX programs: `P`'s candidates at `L` are `Cands P L`,
generated from its instructions rather than given. `P` must be in the supported domain
(`Litmus.Supported`): a program with an access out of bounds has no
candidate (`Cands`), so its contracts (`PTX.NoMixedRace`, `AMDWellDefined`) would hold by
vacuity, and a program whose barrier operations are not matched pairs has phases the fragment does
not define. `ptxProg` does not represent faults: a program with an access out of bounds is
outside the domain and is no `ptxProg`. Its faulting executions are represented elsewhere
(GPUCore/FragFault.lean: `FRun`, its faulting runs, and `fcands_iff`, their candidates as those of
the program cut at its faults, `Litmus.cut`). A misaligned access faults as one out of bounds does
(`Litmus.InBoundsInstr`, PTX ISA §6.4.1). -/
def ptxProg (P : Litmus) (_ : P.Supported) : PTX.Prog := ⟨Cands P⟩

/-- **A candidate of a placed program has an event of every thread of the launch** (for every program, launch and candidate of `Cands`): for each thread `t` of `L`'s grid, the exit
position of `P`'s thread `t` (which `Litmus.Placed` makes a thread of `P`) is an event of `X` whose
thread is `(L.device, L.clusterIndex t, L.cta t, t)`, the form of `Launch.qualified L t`, so `X`
covers the launch's threads (`Cand.CoversThreads L.threads`, GPUCoreTest/Frag.lean's
`cands_coversThreads`). -/
theorem Cands.covers {P : Litmus} {L : Launch} {X : PTX.Cand} (h : Cands P L X) (t : ℕ)
    (ht : L.InGrid t) : ∃ x, (X.lab x).tid = (L.device, L.clusterIndex t, L.cta t, t) := by
  obtain ⟨hL, -, pos, hlab, -⟩ := h
  have hlt : t < P.threads.length := lt_of_lt_of_le ht hL.2
  refine ⟨pos.symm ⟨(t, (P.instrs t).length), hlt, le_rfl⟩, ?_⟩
  rw [hlab, Equiv.apply_symm_apply]
  have hn : (P.instrs t)[(P.instrs t).length]? = none := List.getElem?_eq_none (le_refl _)
  simp only [posLabel, hn, evLabel, PTX.Label.tid, (hL.1 t hlt).2]

/-! ## The candidates of a run are candidates of its program -/

/-- **An instruction's request is at most one access** (for every instruction, position and
registers): an access request of `request` is a list of one access. -/
theorem request_one (is : List Instr) (pc : ℕ) (regs : ℕ → List UInt8) (i : Instr)
    (as : List Acc) (h : request is pc regs i = .access as) : ∃ x, as = [x] := by
  cases i <;> simp only [request] at h <;> cases h <;> exact ⟨_, rfl⟩

/-- **The label does not read the registers or the reply** (for every program, thread,
instruction, position, registers and replies): `request`'s registers give a store's bytes, which
no label holds. -/
theorem label_request (P : Litmus) (a : ℕ) (is : List Instr) (pc : ℕ) (regs regs' : ℕ → List UInt8)
    (i : Instr) (y y' : Option (List UInt8)) :
    evLabel P (.step a (request is pc regs i) y) =
      evLabel P (.step a (request is pc regs' i) y') := by
  cases i <;> rfl

/-- **The load an event is, read off its instruction** (for every program, thread, position,
instruction there, registers, reply and register): the event of the request of the instruction
`i` at the position `pc` of the thread `a` loads into `r` exactly when `i` is a load into `r`. -/
theorem loadDst_request {P : Litmus} {a pc : ℕ} {i : Instr} (hi : (P.instrs a)[pc]? = some i)
    (regs : ℕ → List UInt8) (y : Option (List UInt8)) (r : ℕ) :
    loadDst P (.step a (request (P.instrs a) pc regs i) y) = some r ↔
      ∃ addr size s sc, (P.instrs a)[pc]? = some (.ld r addr size s sc) := by
  cases i <;> simp [request, loadDst, hi]

/-- **The register a store event's bytes come from, read off its instruction** (for every program,
thread, position, instruction there, registers, reply and register). -/
theorem storeSrc_request {P : Litmus} {a pc : ℕ} {i : Instr} (hi : (P.instrs a)[pc]? = some i)
    (regs : ℕ → List UInt8) (y : Option (List UInt8)) (r : ℕ) :
    storeSrc P (.step a (request (P.instrs a) pc regs i) y) = some r ↔
      ∃ addr size s sc, (P.instrs a)[pc]? = some (.st addr size (.reg r) s sc) := by
  cases i with
  | st addr size src sem scope => cases src <;> simp [request, storeSrc, hi]
  | _ => simp [request, storeSrc, hi]

/-- **`Cands` moves along an isomorphism of candidates** (for every program, launch and pair of
candidates). -/
theorem Cands.iso {P : Litmus} {L : Launch} {X Y : PTX.Cand} (h : Cands P L X) (i : X.Iso Y) :
    Cands P L Y := by
  obtain ⟨hL, hP, pos, hlab, hpo, hrf, hu, hco, hds, hdep⟩ := h
  refine ⟨hL, hP, i.e.symm.trans pos, ?_, ?_, ?_, ?_, ?_, ?_, ?_⟩ <;>
    simp only [i.e.surjective.forall, Equiv.trans_apply, Equiv.symm_apply_apply, i.lab, i.po,
      i.rf, i.co, i.dep, i.sdep, EmbeddingLike.apply_eq_iff_eq, ne_eq]
  · exact hlab
  · exact hpo
  · simpa only [ne_eq] using hrf
  · exact hu
  · exact hco
  · exact hds
  · exact hdep

/-! ## The fragment with computing registers

Moved here from GPUCore/FragCompute.lean in round 204, statements unchanged, so
that `cands_of_run` and `step_ok` are their instances at `CProg.ofLitmus`. -/

/-- A fragment program with a compute step: the program `prog`, and `comp a pc`, the function the
thread `a` applies to its registers before it issues the instruction at the position `pc`. -/
structure CProg where
  /-- The fragment program: instructions, threads, initial memory. -/
  prog : Litmus
  /-- The compute step of the thread `a` before the position `pc`. -/
  comp : ℕ → ℕ → (ℕ → List UInt8) → (ℕ → List UInt8)

/-- The fragment program `P` with the compute step that changes nothing. -/
def CProg.ofLitmus (P : Litmus) : CProg := ⟨P, fun _ _ regs => regs⟩

/-- The thread semantics of the programs with a compute step: `Frag.sem` with the compute step
`C.comp a pc` applied to the registers after the reply to the instruction before `pc` is read and
before the request of the instruction at `pc` is issued. -/
def csem : ThreadSem V where
  Prog := CProg
  TState := ℕ × ℕ × (ℕ → List UInt8)
  init _ _ a := (a, 0, fun _ => [])
  step C s y :=
    let regs := C.comp s.1 s.2.1 (absorb C.prog s.1 s.2.1 s.2.2 y)
    let is := C.prog.instrs s.1
    match is[s.2.1]? with
    | some i =>
      if C.prog.InBoundsInstr i then .ok ((s.1, s.2.1 + 1, regs), request is s.2.1 regs i)
      else .error .noRule
    | none => if s.2.1 = is.length then .ok ((s.1, s.2.1 + 1, regs), .exit) else .error .noRule
  initMem C _ ℓ := C.prog.init ℓ

/-- **The fragment's thread semantics is the computing one at the compute step that changes
nothing** (every program): `csem`'s step at `CProg.ofLitmus P` is `Frag.sem`'s at `P`. -/
theorem csem_step_ofLitmus (P : Litmus) : csem.step (CProg.ofLitmus P) = sem.step P := rfl

/-- A run of `C` at `L` has an exit event per thread (as `Frag.Complete`). -/
def CComplete {C : CProg} {L : Launch} (R : Exec csem C L) : Prop :=
  (∀ e, ∃ a r y, R.ev e = .step a r y ∧ a < C.prog.threads.length) ∧
  ∀ a < C.prog.threads.length, ∃ e y, R.ev e = .step a .exit y

/-- The runs of `C` at `L`: finite executions of `csem` with an exit event per thread. -/
def CRun (C : CProg) (L : Launch) : Type 1 := {R : Exec csem C L // Finite R.E ∧ CComplete R}

/-- The candidate of the run `R` with the Fence-SC order `sc`, as `Run.cand`: `R`'s events
labelled by `evLabel` of the fragment program, its program order and reads-from, its coherence
between writes, `sc`, and the fragment program's `dataDep` as both dependency relations. -/
def CRun.ccand {C : CProg} {L : Launch} (R : CRun C L) (sc : R.1.E → R.1.E → Prop) : PTX.Cand where
  E := R.1.E
  lab e := evLabel C.prog (R.1.ev e)
  po := R.1.po
  rf := R.1.rf
  co w w' := R.1.co w w' ∧ (evLabel C.prog (R.1.ev w)).IsWrite ∧
    (evLabel C.prog (R.1.ev w')).IsWrite
  sc := sc
  dep := dataDep C.prog R.1.ev R.1.po
  sdep := dataDep C.prog R.1.ev R.1.po

/-- **Each run of a fragment program is a run of it with the compute step that changes nothing**
(every program, launch and run): the same events, orders and reads-from. -/
def Run.toC {P : Litmus} {L : Launch} (R : Run P L) : CRun (CProg.ofLitmus P) L :=
  ⟨{ E := R.1.E, ev := R.1.ev, po := R.1.po, rf := R.1.rf, co := R.1.co, sync := R.1.sync,
      land := R.1.land, Φ := R.1.Φ, follows := R.1.follows, readsFrom := R.1.readsFrom },
    R.2.1, R.2.2⟩

/-- **The embedded run has the run's candidate** (every program, launch, run and Fence-SC
order). -/
theorem toC_cand {P : Litmus} {L : Launch} (R : Run P L) (sc : R.1.E → R.1.E → Prop) :
    R.toC.ccand sc = R.cand sc := rfl

/-- **A step of `csem` that does not fault** (every program, state, reply, next state and request)
keeps the thread, moves to the next instruction position, and issues the request of the
instruction there with the computed registers, or the exit at the position past the last. -/
theorem cstep_ok {C : CProg} {s s' : csem.TState} {y : Option (List UInt8)} {r : Request V}
    (h : csem.step C s y = .ok (s', r)) :
    s'.1 = s.1 ∧ s'.2.1 = s.2.1 + 1 ∧
      s'.2.2 = C.comp s.1 s.2.1 (absorb C.prog s.1 s.2.1 s.2.2 y) ∧
      ((∃ i, (C.prog.instrs s.1)[s.2.1]? = some i ∧ C.prog.InBoundsInstr i ∧
          r = request (C.prog.instrs s.1) s.2.1
            (C.comp s.1 s.2.1 (absorb C.prog s.1 s.2.1 s.2.2 y)) i) ∨
        ((C.prog.instrs s.1)[s.2.1]? = none ∧ s.2.1 = (C.prog.instrs s.1).length ∧
          r = .exit)) := by
  simp only [csem] at h
  split at h
  next i hi =>
    split at h
    next hb =>
      simp only [Except.ok.injEq] at h
      obtain ⟨rfl, rfl⟩ := h
      exact ⟨rfl, rfl, rfl, .inl ⟨i, hi, hb, rfl⟩⟩
    next => exact nomatch h
  next hn =>
    split at h
    next he =>
      simp only [Except.ok.injEq] at h
      obtain ⟨rfl, rfl⟩ := h
      exact ⟨rfl, rfl, rfl, .inr ⟨hn, he, rfl⟩⟩
    next => exact nomatch h

/-- The request of the position `j` of the thread `a` of `P` at the registers `regs`: its
instruction's, the exit past the last. -/
def creq (P : Litmus) (a j : ℕ) (regs : ℕ → List UInt8) : Request V :=
  match (P.instrs a)[j]? with
  | some i => request (P.instrs a) j regs i
  | none => .exit

/-- The reply of a step event, none for any other. -/
def evReply : Event V → Option (List UInt8)
  | .step _ _ y => y
  | _ => none

/-- **The registers of the thread `a` of `C` at the position `j`**, the replies of the steps at the
positions before being `y`: the compute step at `0` of the empty registers, and at `j + 1` the
compute step of the registers at `j` with the reply `y j` absorbed. -/
def cregs (C : CProg) (a : ℕ) (y : ℕ → Option (List UInt8)) : ℕ → ℕ → List UInt8
  | 0 => C.comp a 0 (fun _ => [])
  | j + 1 => C.comp a (j + 1) (absorb C.prog a (j + 1) (cregs C a y j) (y j))

/-- The reply of the event of the run `R` at the position `(a, j)` along `pos`, none outside the
positions. -/
def crep {C : CProg} {L : Launch} (R : CRun C L) (pos : R.1.E ≃ InstrPos C.prog) (a j : ℕ) :
    Option (List UInt8) :=
  if h : a < C.prog.threads.length ∧ j ≤ (C.prog.instrs a).length then
    evReply (R.1.ev (pos.symm ⟨(a, j), h⟩))
  else none

/-- A position's request is at most one access (every program, thread, position, registers). -/
theorem creq_one (P : Litmus) (a j : ℕ) (regs : ℕ → List UInt8) (as : List Acc)
    (h : creq P a j regs = .access as) : ∃ x, as = [x] := by
  unfold creq at h
  split at h
  next i _ => exact request_one _ _ _ i as h
  next => exact nomatch h

/-- **The events of a computing run are the steps of their positions** (every program, launch and
run): the program is in bounds, and an equivalence `pos` of the run's events with the program's
positions makes program order the order of the positions within a thread and makes each event the
step of the thread `(pos e).1.1` with the request of the instruction at its position at the
registers `cregs` that the compute steps give from the replies of the thread's events at the
earlier positions (`crep`). The events of each thread are its steps at
the positions `0, 1, …` in time order, the last its exit; the registers by induction on time. -/
theorem crun_pos {C : CProg} {L : Launch} (R : CRun C L) :
    C.prog.InBounds ∧ ∃ pos : R.1.E ≃ InstrPos C.prog,
      (∀ e e', R.1.po e e' ↔ (pos e).1.1 = (pos e').1.1 ∧ (pos e).1.2 < (pos e').1.2) ∧
      ∀ e, R.1.ev e = .step (pos e).1.1
        (creq C.prog (pos e).1.1 (pos e).1.2
          (cregs C (pos e).1.1 (crep R pos (pos e).1.1) (pos e).1.2))
        (evReply (R.1.ev e)) := by
  obtain ⟨-, hstep, hexit⟩ := R.2
  obtain ⟨t, st, rep, h0, hfr, ⟨hd, ho⟩, hst, hf, hpo, -⟩ := R.1.follows
  choose ag rq ry hev hlt using hstep
  have hag : ∀ e, (R.1.ev e).agent? = some (ag e) := fun e => by rw [hev e]; rfl
  have hag' : ∀ e a, (R.1.ev e).agent? = some a → ag e = a := fun e a h =>
    Option.some_inj.mp ((hag e).symm.trans h)
  have hok : ∀ e, csem.step C (st (ag e) (t e)) (rep (ag e) (t e)) =
      .ok (st (ag e) (t e + 1), rq e) := fun e => (hst e _ _ _ (hev e)).1
  have hry : ∀ e, rep (ag e) (t e + 1) = ry e := fun e => (hst e _ _ _ (hev e)).2
  have hnext : ∀ a n, (st a (n + 1) = st a n ∧ rep a (n + 1) = rep a n) ∨
      ∃ e, ag e = a ∧ t e = n := by
    intro a n
    by_cases hx : ∃ e, (R.1.ev e).agent? = some a ∧ t e = n
    · obtain ⟨e, ha, rfl⟩ := hx
      exact .inr ⟨e, hag' e a ha, rfl⟩
    · exact .inl (hfr a n fun e ha h => hx ⟨e, ha, h⟩)
  have hthr : ∀ a n, (st a n).1 = a := by
    intro a n
    induction n with
    | zero => rw [(h0 a).1]; rfl
    | succ n ih =>
      rcases hnext a n with ⟨h, -⟩ | ⟨e, rfl, rfl⟩
      · rw [h, ih]
      · rw [(cstep_ok (hok e)).1, ih]
  have hmono : ∀ a n m, n ≤ m → (st a n).2.1 ≤ (st a m).2.1 := by
    intro a n m hnm
    induction hnm with
    | refl => exact le_rfl
    | step _ ih =>
      rename_i m _
      rcases hnext a m with ⟨h, -⟩ | ⟨e, rfl, rfl⟩
      · rw [h]; exact ih
      · rw [(cstep_ok (hok e)).2.1]; exact le_trans ih (Nat.le_succ _)
  have hinc : ∀ e, (st (ag e) (t e + 1)).2.1 = (st (ag e) (t e)).2.1 + 1 := fun e =>
    (cstep_ok (hok e)).2.1
  have hlt' : ∀ e e', ag e = ag e' → t e < t e' →
      (st (ag e) (t e)).2.1 < (st (ag e') (t e')).2.1 := by
    intro e e' ha ht
    rw [← ha]
    exact lt_of_lt_of_le (show (st (ag e) (t e)).2.1 < (st (ag e) (t e + 1)).2.1 by
      rw [hinc e]; exact Nat.lt_succ_self _) (hmono _ _ _ ht)
  let k : R.1.E → ℕ := fun e => (st (ag e) (t e)).2.1
  have hk : ∀ e, ((∃ i, (C.prog.instrs (ag e))[k e]? = some i ∧ C.prog.InBoundsInstr i ∧
        rq e = request (C.prog.instrs (ag e)) (k e)
          (C.comp (ag e) (k e)
            (absorb C.prog (ag e) (k e) (st (ag e) (t e)).2.2 (rep (ag e) (t e)))) i) ∨
      ((C.prog.instrs (ag e))[k e]? = none ∧ k e = (C.prog.instrs (ag e)).length ∧
        rq e = .exit)) := by
    intro e
    have := (cstep_ok (hok e)).2.2.2
    rwa [hthr] at this
  have hkle : ∀ e, k e ≤ (C.prog.instrs (ag e)).length := by
    intro e
    rcases hk e with ⟨i, hi, -⟩ | ⟨-, h, -⟩
    · exact le_of_lt (List.getElem?_eq_some_iff.mp hi).1
    · exact le_of_eq h
  let f : R.1.E → InstrPos C.prog := fun e => ⟨(ag e, k e), hlt e, hkle e⟩
  have hinj : Function.Injective f := by
    intro e e' h
    have ha : ag e = ag e' := congrArg (fun p : InstrPos C.prog => p.1.1) h
    have hp : k e = k e' := congrArg (fun p : InstrPos C.prog => p.1.2) h
    by_contra hne
    rcases lt_trichotomy (t e) (t e') with h' | h' | h'
    · exact absurd hp (ne_of_lt (hlt' e e' ha h'))
    · exact hne (hd.1 e e' (ag e) (hag e) (ha ▸ hag e') h')
    · exact absurd hp.symm (ne_of_lt (hlt' e' e ha.symm h'))
  have hreach : ∀ a m j, j < (st a m).2.1 → ∃ e, ag e = a ∧ t e < m ∧ k e = j := by
    intro a m
    induction m with
    | zero => intro j hj; rw [(h0 a).1] at hj; exact absurd hj (Nat.not_lt_zero _)
    | succ m ih =>
      intro j hj
      rcases hnext a m with ⟨h, -⟩ | ⟨e, rfl, rfl⟩
      · rw [h] at hj
        obtain ⟨e, h1, h2, h3⟩ := ih j hj
        exact ⟨e, h1, Nat.lt_succ_of_lt h2, h3⟩
      · rw [hinc e] at hj
        rcases Nat.lt_succ_iff_lt_or_eq.mp hj with hj | rfl
        · obtain ⟨e', h1, h2, h3⟩ := ih j hj
          exact ⟨e', h1, Nat.lt_succ_of_lt h2, h3⟩
        · exact ⟨e, rfl, Nat.lt_succ_self _, rfl⟩
  have hsurj : Function.Surjective f := by
    rintro ⟨⟨a, j⟩, ha, hj⟩
    obtain ⟨x, yx, hx⟩ := hexit a ha
    have hax : ag x = a := hag' x a (by rw [hx]; rfl)
    have hrx : rq x = .exit := by
      have := hev x
      rw [hx] at this
      exact (Event.step.inj this).2.1.symm
    have hkx : k x = (C.prog.instrs a).length := by
      rcases hk x with ⟨i, -, -, hr⟩ | ⟨-, h, -⟩
      · rw [hrx] at hr
        cases i <;> exact nomatch hr
      · rw [h, hax]
    have h' : (st a (t x)).2.1 = (C.prog.instrs a).length := by subst hax; exact hkx
    rcases Nat.lt_or_eq_of_le hj with hj | hj
    · obtain ⟨e, h1, -, h3⟩ := hreach a (t x) j (by rw [h']; exact hj)
      exact ⟨e, Subtype.ext (Prod.ext h1 h3)⟩
    · exact ⟨x, Subtype.ext (Prod.ext hax (hkx.trans hj.symm))⟩
  have hIB : C.prog.InBounds := by
    intro t ht i hi
    obtain ⟨a, ha, rfl⟩ := List.getElem_of_mem ht
    obtain ⟨j, hj, rfl⟩ := List.getElem_of_mem hi
    have hia : C.prog.instrs a = C.prog.threads[a] := by simp [Litmus.instrs, ha]
    obtain ⟨e, he⟩ := hsurj ⟨(a, j), ha, by rw [hia]; exact le_of_lt hj⟩
    have h1 : ag e = a := congrArg (fun p : InstrPos C.prog => p.1.1) he
    have h2 : k e = j := congrArg (fun p : InstrPos C.prog => p.1.2) he
    rcases hk e with ⟨i', hi', hb, -⟩ | ⟨hn, -, -⟩
    · rw [h1, h2, hia, List.getElem?_eq_getElem hj, Option.some_inj] at hi'
      rw [hi']
      exact hb
    · rw [h1, h2, hia, List.getElem?_eq_getElem hj] at hn
      exact nomatch hn
  let pos : R.1.E ≃ InstrPos C.prog := Equiv.ofBijective f ⟨hinj, hsurj⟩
  have hposa : ∀ e, (pos e).1.1 = ag e := fun _ => rfl
  have hposk : ∀ e, (pos e).1.2 = k e := fun _ => rfl
  have hpoiff : ∀ e e', R.1.po e e' ↔ ag e = ag e' ∧ k e < k e' := by
    intro e e'
    constructor
    · intro h
      obtain ⟨b, h1, h2⟩ := hpo e e' h
      have ha := (hag' e b h1).trans (hag' e' b h2).symm
      exact ⟨ha, hlt' e e' ha ((ho e e' b h1 h2).1 h)⟩
    · rintro ⟨ha, hlk⟩
      refine (ho e e' (ag e) (hag e) (ha ▸ hag e')).2 ?_
      by_contra hn
      have := hmono (ag e) (t e') (t e) (not_lt.mp hn)
      have h2 : (st (ag e) (t e')).2.1 = k e' := by
        show (st (ag e) (t e')).2.1 = (st (ag e') (t e')).2.1
        rw [ha]
      exact absurd hlk (not_lt.mpr (h2.symm.trans_le this))
  -- the reply of the event at a position
  have hrep : ∀ e, crep R pos (ag e) (k e) = ry e := by
    intro e
    have hpe : pos.symm ⟨(ag e, k e), hlt e, hkle e⟩ = e := pos.symm_apply_eq.mpr rfl
    simp only [crep, dite_eq_left (show ag e < C.prog.threads.length ∧
      k e ≤ (C.prog.instrs (ag e)).length from ⟨hlt e, hkle e⟩), hpe, hev e, evReply]
  -- the registers of each thread at each time
  have hinv : ∀ a n, ((st a n).2.1 = 0 → (st a n).2.2 = fun _ => []) ∧
      ∀ j, (st a n).2.1 = j + 1 →
        (st a n).2.2 = cregs C a (crep R pos a) j ∧ rep a n = crep R pos a j := by
    intro a n
    induction n with
    | zero =>
      rw [(h0 a).1]
      exact ⟨fun _ => rfl, fun j h => nomatch h⟩
    | succ n ih =>
      rcases hnext a n with ⟨h, hr⟩ | ⟨e, rfl, rfl⟩
      · rw [h, hr]; exact ih
      · obtain ⟨-, h2, h3, -⟩ := cstep_ok (hok e)
        rw [hthr] at h3
        refine ⟨fun h => (Nat.succ_ne_zero _ (h2.symm.trans h)).elim, fun j hj => ?_⟩
        rw [h2] at hj
        have hkj : k e = j := Nat.succ_injective hj
        refine ⟨?_, by rw [hry e, ← hrep e, hkj]⟩
        rw [h3]
        show C.comp (ag e) (k e)
          (absorb C.prog (ag e) (k e) (st (ag e) (t e)).2.2 (rep (ag e) (t e))) = _
        rw [hkj]
        cases j with
        | zero =>
          rw [ih.1 hkj]
          rfl
        | succ j =>
          obtain ⟨hs, hr⟩ := ih.2 j hkj
          rw [hs, hr]
          rfl
  have hregs : ∀ e, C.comp (ag e) (k e)
      (absorb C.prog (ag e) (k e) (st (ag e) (t e)).2.2 (rep (ag e) (t e))) =
        cregs C (ag e) (crep R pos (ag e)) (k e) := by
    intro e
    rcases hj : k e with _ | j
    · rw [(hinv (ag e) (t e)).1 hj]
      rfl
    · obtain ⟨hs, hr⟩ := (hinv (ag e) (t e)).2 j hj
      rw [hs, hr]
      rfl
  refine ⟨hIB, pos, fun e e' => hpoiff e e', fun e => ?_⟩
  rw [hposa, hposk, hev e]
  simp only [evReply]
  congr 1
  unfold creq
  rcases hk e with ⟨i, hi, -, hr⟩ | ⟨hn, -, hr⟩
  · rw [hi, hr, hregs e]
  · rw [hn, hr]

/-- **The candidate of every computing run is a candidate of its fragment program, at the
positions of the run's steps** (every program placed at the launch, run and Fence-SC order): the
fields of `Frag.Cands C.prog L (R.ccand sc)` at an equivalence `pos` at which each event is the
step of its position with the registers `cregs` (`crun_pos`). The labels, `loadDst` and
`storeSrc` read no registers (`label_request`, `loadDst_request`, `storeSrc_request`), so they
are the positions' whatever the compute steps; reads-from and coherence are the run's. -/
theorem ccands_pos {C : CProg} {L : Launch} (hL : C.prog.Placed L) (R : CRun C L)
    (sc : R.1.E → R.1.E → Prop) :
    C.prog.Placed L ∧ C.prog.InBounds ∧ ∃ pos : R.1.E ≃ InstrPos C.prog,
      (∀ e, R.1.ev e = .step (pos e).1.1
        (creq C.prog (pos e).1.1 (pos e).1.2
          (cregs C (pos e).1.1 (crep R pos (pos e).1.1) (pos e).1.2))
        (evReply (R.1.ev e))) ∧
      (∀ e, (R.ccand sc).lab e = posLabel C.prog (pos e)) ∧
      (∀ e e', (R.ccand sc).po e e' ↔ (pos e).1.1 = (pos e').1.1 ∧ (pos e).1.2 < (pos e').1.2) ∧
      (∀ w e ℓ, (R.ccand sc).rf w e ℓ → ((R.ccand sc).lab w).IsWrite ∧
        ((R.ccand sc).lab w).Byte ℓ ∧ ((R.ccand sc).lab e).IsRead ∧
        ((R.ccand sc).lab e).Byte ℓ ∧ w ≠ e ∧ ¬ (R.ccand sc).po e w) ∧
      (∀ w w' e ℓ, (R.ccand sc).rf w e ℓ → (R.ccand sc).rf w' e ℓ → w = w') ∧
      (∀ w w', (R.ccand sc).co w w' → ((R.ccand sc).lab w).IsWrite ∧
        ((R.ccand sc).lab w').IsWrite) ∧
      (∀ w e, (R.ccand sc).dep w e ↔ (R.ccand sc).sdep w e) ∧
      (∀ w e, (R.ccand sc).dep w e ↔ (R.ccand sc).po w e ∧ ∃ r,
        (∃ addr size s sc,
          (C.prog.instrs (pos w).1.1)[(pos w).1.2]? = some (.ld r addr size s sc)) ∧
        (∃ addr size s sc,
          (C.prog.instrs (pos e).1.1)[(pos e).1.2]? = some (.st addr size (.reg r) s sc)) ∧
        ∀ m, (R.ccand sc).po w m → (R.ccand sc).po m e →
          ¬ ∃ addr size s sc,
            (C.prog.instrs (pos m).1.1)[(pos m).1.2]? = some (.ld r addr size s sc)) := by
  obtain ⟨hIB, pos, hpoiff, hev⟩ := crun_pos R
  have hshape : ∀ e as, creq C.prog (pos e).1.1 (pos e).1.2
      (cregs C (pos e).1.1 (crep R pos (pos e).1.1) (pos e).1.2) = .access as →
      ∃ x, as = [x] := fun e as h => creq_one _ _ _ _ as h
  have hloadDst : ∀ e r, loadDst C.prog (R.1.ev e) = some r ↔
      ∃ addr size s sc, (C.prog.instrs (pos e).1.1)[(pos e).1.2]? =
        some (.ld r addr size s sc) := by
    intro e r
    rw [hev e]
    unfold creq
    split
    next i hi => exact loadDst_request hi _ _ r
    next hn => simp [loadDst, hn]
  have hstoreSrc : ∀ e r, storeSrc C.prog (R.1.ev e) = some r ↔
      ∃ addr size s sc, (C.prog.instrs (pos e).1.1)[(pos e).1.2]? =
        some (.st addr size (.reg r) s sc) := by
    intro e r
    rw [hev e]
    unfold creq
    split
    next i hi => exact storeSrc_request hi _ _ r
    next hn => simp [storeSrc, hn]
  refine ⟨hL, hIB, pos, hev, fun e => ?_, fun e e' => hpoiff e e', fun w e ℓ h => ?_,
    fun w w' e ℓ h h' => ?_, fun _ _ h => h.2, fun _ _ => Iff.rfl, fun w e => ?_⟩
  · -- labels
    change evLabel C.prog (R.1.ev e) = posLabel C.prog (pos e)
    rw [hev e]
    rcases hi : (C.prog.instrs (pos e).1.1)[(pos e).1.2]? with _ | i
    · simp only [posLabel, creq, hi]
      rfl
    · simp only [posLabel, creq, hi]
      exact label_request _ _ _ _ _ _ _ _ _
  · -- reads-from
    obtain ⟨⟨v, hw⟩, hr, hne, hnpo⟩ := R.1.readsFrom.1 w e ℓ h
    rw [hev w] at hw
    rw [hev e] at hr
    obtain ⟨h1, h2⟩ := writes_label (P := C.prog) (hshape w) hw
    obtain ⟨h3, h4⟩ := reads_label (P := C.prog) (hshape e) hr
    change (evLabel C.prog (R.1.ev w)).IsWrite ∧ (evLabel C.prog (R.1.ev w)).Byte ℓ ∧
      (evLabel C.prog (R.1.ev e)).IsRead ∧ (evLabel C.prog (R.1.ev e)).Byte ℓ ∧ w ≠ e ∧
        ¬ R.1.po e w
    rw [hev w, hev e]
    exact ⟨h1, h2, h3, h4, hne, hnpo⟩
  · -- one source per byte
    obtain ⟨⟨v, hw⟩, hr, -, -⟩ := R.1.readsFrom.1 w e ℓ h
    obtain ⟨⟨v', hw'⟩, -, -, -⟩ := R.1.readsFrom.1 w' e ℓ h'
    have hr' := hr
    rw [hev e] at hr'
    cases hq : creq C.prog (pos e).1.1 (pos e).1.2
        (cregs C (pos e).1.1 (crep R pos (pos e).1.1) (pos e).1.2) with
    | access as =>
      have he : R.1.ev e = .step (pos e).1.1 (.access as) (evReply (R.1.ev e)) := by
        rw [← hq]; exact hev e
      obtain ⟨val, -, hv⟩ := R.1.readsFrom.2 e _ as _ he
      rcases hv ℓ hr with ⟨w₀, -, -, hu⟩ | ⟨hn, -⟩
      · exact (hu w v h hw).1.trans (hu w' v' h' hw').1.symm
      · exact absurd h (hn w)
    | _ => rw [hq] at hr'; exact False.elim hr'
  · -- the dependencies
    change dataDep C.prog R.1.ev R.1.po w e ↔ R.1.po w e ∧ ∃ r,
      (∃ addr size s sc, (C.prog.instrs (pos w).1.1)[(pos w).1.2]? =
        some (.ld r addr size s sc)) ∧
      (∃ addr size s sc, (C.prog.instrs (pos e).1.1)[(pos e).1.2]? =
        some (.st addr size (.reg r) s sc)) ∧
      ∀ m, R.1.po w m → R.1.po m e →
        ¬ ∃ addr size s sc, (C.prog.instrs (pos m).1.1)[(pos m).1.2]? =
          some (.ld r addr size s sc)
    constructor
    · rintro ⟨hp, r, h1, h2, h3⟩
      exact ⟨hp, r, (hloadDst w r).1 h1, (hstoreSrc e r).1 h2,
        fun m hm hm' hl => h3 m hm hm' ((hloadDst m r).2 hl)⟩
    · rintro ⟨hp, r, h1, h2, h3⟩
      exact ⟨hp, r, (hloadDst w r).2 h1, (hstoreSrc e r).2 h2,
        fun m hm hm' hl => h3 m hm hm' ((hloadDst m r).1 hl)⟩

/-- **The candidate of every computing run is a candidate of its fragment program** (every
program placed at the launch, run and Fence-SC order): `Frag.Cands C.prog L (R.ccand sc)`
(`ccands_pos`). -/
theorem ccands_of_run {C : CProg} {L : Launch} (hL : C.prog.Placed L) (R : CRun C L)
    (sc : R.1.E → R.1.E → Prop) : Cands C.prog L (R.ccand sc) := by
  obtain ⟨h1, h2, pos, -, h3⟩ := ccands_pos hL R sc
  exact ⟨h1, h2, pos, h3⟩

/-- **A step of `sem` that does not fault** (for every program, state, reply, next state and
request) keeps the thread, moves to the next instruction position, and issues the request of the
instruction there with the registers after the reply, or the exit at the position past the last
instruction: `cstep_ok` at `CProg.ofLitmus P`, whose step is `sem`'s (`csem_step_ofLitmus`). -/
theorem step_ok {P : Litmus} {s s' : sem.TState} {y : Option (List UInt8)} {r : Request V}
    (h : sem.step P s y = .ok (s', r)) :
    s'.1 = s.1 ∧ s'.2.1 = s.2.1 + 1 ∧ s'.2.2 = absorb P s.1 s.2.1 s.2.2 y ∧
      ((∃ i, (P.instrs s.1)[s.2.1]? = some i ∧ P.InBoundsInstr i ∧
          r = request (P.instrs s.1) s.2.1 (absorb P s.1 s.2.1 s.2.2 y) i) ∨
        ((P.instrs s.1)[s.2.1]? = none ∧ s.2.1 = (P.instrs s.1).length ∧ r = .exit)) :=
  cstep_ok (C := CProg.ofLitmus P) h

/-- **The candidate of every run is a candidate of its program** (for every program placed at the
launch, `Litmus.Placed`, run and Fence-SC order). A breaking correction, not the
statement of round 173 under its name: that asked only that each listed thread be in the launch's
grid, and its conclusion was false over the corrected `Cands` (GPUCoreTest/Frag.lean's `h4P`:
two empty threads in the grid at one position have a run, whose candidate no `Cands` holds),
so it is not kept. The events of each thread of a run are its steps
at the instruction positions `0, 1, …` in time order, the last its exit, so the program is in
bounds (a step at an access out of bounds faults), and `Run.cand` reads `Cands`' labels, program
order, reads-from, coherence and dependencies off them. It is `ccands_of_run` at
`CProg.ofLitmus P` and the embedded run `R.toC`, whose candidate is `R.cand sc` (`toC_cand`, by
`rfl`; audit 203 M4: one proof for both). -/
theorem cands_of_run {P : Litmus} {L : Launch} (hL : P.Placed L)
    (R : Run P L) (sc : R.1.E → R.1.E → Prop) : Cands P L (R.cand sc) :=
  ccands_of_run (C := CProg.ofLitmus P) hL R.toC sc

/-- **A program not in bounds has no run** (for every program and launch where it is placed):
a run's candidate is in `Cands` (`cands_of_run`), which asks for `Litmus.InBounds`; so a program
with an access out of bounds or misaligned is represented only by its faulting runs
(GPUCore/FragFault.lean). -/
theorem no_run_of_not_inBounds {P : Litmus} {L : Launch} (hL : P.Placed L) (h : ¬ P.InBounds) :
    IsEmpty (Run P L) :=
  ⟨fun R => h (cands_of_run hL R fun _ _ => False).2.1⟩

/-! ## Every candidate of a program is the candidate of a run -/

/-- The reply to the instruction at the position `j` of `is` with the byte values `v`: a load's
bytes, a store's none, nothing for any other instruction. -/
def runReply (is : List Instr) (j : ℕ) (v : ℕ → UInt8) : Option (List UInt8) :=
  match is[j]? with
  | some (.ld _ addr size _ _) => some ((List.range size).map fun i => v (addr + i))
  | some (.st ..) => some []
  | _ => none

/-- The last reply of the thread `a` before its step `n`. -/
noncomputable def runRep (P : Litmus) {X : PTX.Cand} (pos : X.E ≃ InstrPos P) (a : ℕ) :
    ℕ → Option (List UInt8)
  | 0 => none
  | n + 1 => runReply (P.instrs a) n (runByte P pos a n)

/-- The state of the thread `a` before its step `n`, by `sem`'s steps (unchanged at a fault). -/
noncomputable def runSt (P : Litmus) (L : Launch) {X : PTX.Cand} (pos : X.E ≃ InstrPos P) (a : ℕ) :
    ℕ → sem.TState
  | 0 => sem.init P L a
  | n + 1 =>
    match sem.step P (runSt P L pos a n) (runRep P pos a n) with
    | .ok (s, _) => s
    | .error _ => runSt P L pos a n

/-- The request of the step `n` of the thread `a` (an exit at a fault). -/
noncomputable def runReq (P : Litmus) (L : Launch) {X : PTX.Cand} (pos : X.E ≃ InstrPos P)
    (a n : ℕ) : Request V :=
  match sem.step P (runSt P L pos a n) (runRep P pos a n) with
  | .ok (_, r) => r
  | .error _ => .exit

/-- The registers the step `n` of the thread `a` issues its request with. -/
noncomputable def runRegs {P : Litmus} {X : PTX.Cand} (pos : X.E ≃ InstrPos P) (L : Launch)
    (a n : ℕ) : ℕ → List UInt8 :=
  absorb P a n (runSt P L pos a n).2.2 (runRep P pos a n)

/-- The state of the thread `a` at the time `n`, frozen after its last step. -/
noncomputable def runSt' {P : Litmus} {X : PTX.Cand} (pos : X.E ≃ InstrPos P) (L : Launch)
    (a n : ℕ) : sem.TState :=
  runSt P L pos a (min n (runLen P a))

/-- The reply the thread `a` holds at the time `n`, frozen after its last step. -/
noncomputable def runRep' {P : Litmus} {X : PTX.Cand} (pos : X.E ≃ InstrPos P) (a n : ℕ) :
    Option (List UInt8) :=
  runRep P pos a (min n (runLen P a))

/-- The event of the run of `X` at `e`: the step at its position, with `runReq`'s request and the
reply after it. -/
noncomputable def runEv {P : Litmus} {X : PTX.Cand} (pos : X.E ≃ InstrPos P) (L : Launch)
    (e : X.E) : Event V :=
  .step (pos e).1.1 (runReq P L pos (pos e).1.1 (pos e).1.2)
    (runRep P pos (pos e).1.1 ((pos e).1.2 + 1))

/-- The bytes a store with the source `src` at the position `jw` of the thread `b` writes from. -/
noncomputable def storeBytes {P : Litmus} {X : PTX.Cand} (pos : X.E ≃ InstrPos P) (L : Launch)
    (b jw : ℕ) : Src → List UInt8
  | .imm bs => bs
  | .reg r => runRegs pos L b jw r

/-- **A step of an in-bounds program at a position up to the exit does not fault** (for every
in-bounds program, thread, state at such a position and reply). -/
theorem step_ok_of_le {P : Litmus} (hP : P.InBounds) {a : ℕ} (ha : a < P.threads.length)
    {s : sem.TState} (y : Option (List UInt8)) (h1 : s.1 = a)
    (h2 : s.2.1 ≤ (P.instrs a).length) : ∃ s' r, sem.step P s y = .ok (s', r) := by
  obtain ⟨b, j, regs⟩ := s
  obtain rfl : b = a := h1
  change j ≤ _ at h2
  simp only [sem]
  rcases Nat.lt_or_eq_of_le h2 with hj | hj
  · have hi : (P.instrs b)[j]? = some (P.instrs b)[j] := List.getElem?_eq_getElem hj
    have hb := hP _ (instrs_mem ha) _ (List.getElem_mem hj)
    rw [hi]
    exact ⟨(b, j + 1, absorb P b j regs y),
      request (P.instrs b) j (absorb P b j regs y) (P.instrs b)[j], by simp only [hb, ↓reduceIte]⟩
  · have hi : (P.instrs b)[j]? = none := List.getElem?_eq_none (le_of_eq hj.symm)
    rw [hi]
    exact ⟨(b, j + 1, absorb P b j regs y), .exit, by simp only [eq_true hj, ↓reduceIte]⟩

/-- **A position labelled a write of `ℓ` is a store of `ℓ`** (for every program, position and
byte). -/
theorem posLabel_write {P : Litmus} {p : InstrPos P} {ℓ : ℕ} (hw : (posLabel P p).IsWrite)
    (hb : (posLabel P p).Byte ℓ) :
    ∃ addr size src s sc, (P.instrs p.1.1)[p.1.2]? = some (.st addr size src s sc) ∧
      addr ≤ ℓ ∧ ℓ < addr + size := by
  obtain ⟨-, h1, h2⟩ := hb
  revert hw h1 h2
  simp only [posLabel]
  cases (P.instrs p.1.1)[p.1.2]? with
  | none => simp [evLabel, PTX.Label.IsWrite]
  | some i =>
    cases i with
    | st addr size src s sc => intro _ h1 h2; exact ⟨addr, size, src, s, sc, rfl, h1, h2⟩
    | _ => simp [evLabel, request, PTX.Label.IsWrite]

/-- **A position labelled a read of `ℓ` is a load of `ℓ`** (for every program, position and
byte). -/
theorem posLabel_read {P : Litmus} {p : InstrPos P} {ℓ : ℕ} (hr : (posLabel P p).IsRead)
    (hb : (posLabel P p).Byte ℓ) :
    ∃ dst addr size s sc, (P.instrs p.1.1)[p.1.2]? = some (.ld dst addr size s sc) ∧
      addr ≤ ℓ ∧ ℓ < addr + size := by
  obtain ⟨-, h1, h2⟩ := hb
  revert hr h1 h2
  simp only [posLabel]
  cases (P.instrs p.1.1)[p.1.2]? with
  | none => simp [evLabel, PTX.Label.IsRead]
  | some i =>
    cases i with
    | ld dst addr size s sc => intro _ h1 h2; exact ⟨dst, addr, size, s, sc, rfl, h1, h2⟩
    | _ => simp [evLabel, request, PTX.Label.IsRead]

section
variable {P : Litmus} {L : Launch} {X : PTX.Cand} (pos : X.E ≃ InstrPos P)

/-- **The run's states and steps** (for every in-bounds program, launch, candidate, equivalence of
its events with the positions and thread): at each position `n` up to the exit, the state is the
thread's at the position `n`, and the step from it does not fault, going to the next state with
`runReq`'s request. -/
theorem runSt_spec (hP : P.InBounds) {a : ℕ} (ha : a < P.threads.length) :
    ∀ n ≤ (P.instrs a).length, ((runSt P L pos a n).1 = a ∧ (runSt P L pos a n).2.1 = n) ∧
      sem.step P (runSt P L pos a n) (runRep P pos a n) =
        .ok (runSt P L pos a (n + 1), runReq P L pos a n) := by
  have hs : ∀ n, (runSt P L pos a n).1 = a → (runSt P L pos a n).2.1 = n →
      n ≤ (P.instrs a).length → sem.step P (runSt P L pos a n) (runRep P pos a n) =
        .ok (runSt P L pos a (n + 1), runReq P L pos a n) := by
    intro n h1 h2 hn
    obtain ⟨s', r, h⟩ := step_ok_of_le hP ha (runRep P pos a n) h1 (by rw [h2]; exact hn)
    simp only [runSt, runReq, h]
  intro n
  induction n with
  | zero => intro hn; exact ⟨⟨rfl, rfl⟩, hs 0 rfl rfl hn⟩
  | succ n ih =>
    intro hn
    obtain ⟨⟨h1, h2⟩, h3⟩ := ih (Nat.le_of_succ_le hn)
    obtain ⟨h4, h5, -⟩ := step_ok h3
    have h1' : (runSt P L pos a (n + 1)).1 = a := h4.trans h1
    have h2' : (runSt P L pos a (n + 1)).2.1 = n + 1 := by rw [h5, h2]
    exact ⟨⟨h1', h2'⟩, hs (n + 1) h1' h2' hn⟩

/-- **The request of each step is its instruction's** (for every in-bounds program, launch,
candidate, equivalence and thread): at a position before the exit, the request of the
instruction there with the registers `runRegs`; at the exit's position, the exit. -/
theorem runReq_spec (hP : P.InBounds) {a : ℕ} (ha : a < P.threads.length) {n : ℕ}
    (hn : n ≤ (P.instrs a).length) :
    (∃ i, (P.instrs a)[n]? = some i ∧ P.InBoundsInstr i ∧
        runReq P L pos a n = request (P.instrs a) n (runRegs pos L a n) i) ∨
      ((P.instrs a)[n]? = none ∧ n = (P.instrs a).length ∧ runReq P L pos a n = .exit) := by
  obtain ⟨⟨h1, h2⟩, h3⟩ := runSt_spec pos (L := L) hP ha n hn
  have := (step_ok h3).2.2.2
  rw [h1, h2] at this
  exact this

/-- **The registers are the last loads' replies** (for every in-bounds program, launch,
candidate, equivalence and thread): at each position up to the exit, a register holds the reply
of the last load into it before the position, and nothing when there is none. -/
theorem runRegs_spec (hP : P.InBounds) {a : ℕ} (ha : a < P.threads.length) (r : ℕ) :
    ∀ n ≤ (P.instrs a).length, runRegs pos L a n r =
      match lastLoad (P.instrs a) r n with
      | none => []
      | some m => (runRep P pos a (m + 1)).getD [] := by
  intro n
  induction n with
  | zero => intro _; rfl
  | succ n ih =>
    intro hn
    obtain ⟨⟨h1, h2⟩, h3⟩ := runSt_spec pos (L := L) hP ha n (Nat.le_of_succ_le hn)
    have h4 : (runSt P L pos a (n + 1)).2.2 = runRegs pos L a n := by
      rw [(step_ok h3).2.2.1, h1, h2]; rfl
    have ih' := ih (Nat.le_of_succ_le hn)
    have e1 : runRegs pos L a (n + 1) =
        absorb P a (n + 1) (runRegs pos L a n) (runRep P pos a (n + 1)) := by
      show absorb P a (n + 1) (runSt P L pos a (n + 1)).2.2 (runRep P pos a (n + 1)) = _
      rw [h4]
    rw [e1]
    simp only [absorb, lastLoad]
    cases hi : (P.instrs a)[n]? with
    | none => exact ih'
    | some i =>
      cases i with
      | ld dst addr size sem scope =>
        by_cases hd : dst = r
        · subst hd
          simp [setReg]
        · simp only [setReg, hd, Ne.symm hd, ↓reduceIte]
          exact ih'
      | _ => exact ih'

/-- **The request at an event's position** (for every in-bounds program, launch, candidate and
equivalence): its instruction's, or the exit past the last instruction. -/
theorem runReq_pos (hP : P.InBounds) (e : X.E) :
    (∃ i, (P.instrs (pos e).1.1)[(pos e).1.2]? = some i ∧
        runReq P L pos (pos e).1.1 (pos e).1.2 =
          request (P.instrs (pos e).1.1) (pos e).1.2 (runRegs pos L (pos e).1.1 (pos e).1.2) i) ∨
      ((P.instrs (pos e).1.1)[(pos e).1.2]? = none ∧
        runReq P L pos (pos e).1.1 (pos e).1.2 = .exit) := by
  rcases runReq_spec pos (L := L) hP (pos e).2.1 (pos e).2.2 with ⟨i, hi, -, h⟩ | ⟨hi, -, h⟩
  · exact .inl ⟨i, hi, h⟩
  · exact .inr ⟨hi, h⟩

/-- **The run's event at a store** (for every in-bounds program, launch, candidate, equivalence and
event at a store). -/
theorem runEv_store (hP : P.InBounds) {w : X.E} {addr size : ℕ} {src : Src} {s : PTX.Sem}
    {sc : PTX.Scope}
    (hi : (P.instrs (pos w).1.1)[(pos w).1.2]? = some (.st addr size src s sc)) :
    runEv pos L w = .step (pos w).1.1
      (.access [⟨true, addr, size, s, sc,
        padTo size (storeBytes pos L (pos w).1.1 (pos w).1.2 src), (pos w).1.2⟩])
      (runRep P pos (pos w).1.1 ((pos w).1.2 + 1)) := by
  rcases runReq_pos pos (L := L) hP w with ⟨i, hi', h⟩ | ⟨hi', -⟩
  · rw [hi] at hi'
    obtain rfl := Option.some.inj hi'
    have e2 := congrArg (fun r => (Event.step (pos w).1.1 r
      (runRep P pos (pos w).1.1 ((pos w).1.2 + 1)) : Event V)) h
    cases src <;> exact e2
  · rw [hi] at hi'; exact nomatch hi'

/-- **The run's event at a load** (for every in-bounds program, launch, candidate, equivalence and
event at a load). -/
theorem runEv_load (hP : P.InBounds) {e : X.E} {dst addr size : ℕ} {s : PTX.Sem}
    {sc : PTX.Scope}
    (hi : (P.instrs (pos e).1.1)[(pos e).1.2]? = some (.ld dst addr size s sc)) :
    runEv pos L e = .step (pos e).1.1 (.access [⟨false, addr, size, s, sc, [], (pos e).1.2⟩])
      (runRep P pos (pos e).1.1 ((pos e).1.2 + 1)) := by
  rcases runReq_pos pos (L := L) hP e with ⟨i, hi', h⟩ | ⟨hi', -⟩
  · rw [hi] at hi'
    obtain rfl := Option.some.inj hi'
    exact congrArg (fun r => (Event.step (pos e).1.1 r
      (runRep P pos (pos e).1.1 ((pos e).1.2 + 1)) : Event V)) h
  · rw [hi] at hi'; exact nomatch hi'

/-- **The run's events have their positions' labels** (for every in-bounds program, launch,
candidate, equivalence and event). -/
theorem runEv_label (hP : P.InBounds) (e : X.E) :
    evLabel P (runEv pos L e) = posLabel P (pos e) := by
  unfold runEv
  rcases runReq_pos pos (L := L) hP e with ⟨i, hi, h⟩ | ⟨hi, h⟩
  · simp only [posLabel, hi]
    rw [h]
    exact label_request P _ _ _ _ _ i _ _
  · simp only [posLabel, hi]
    rw [h]
    rfl

/-- **The run's loads are the program's** (for every in-bounds program, launch, candidate,
equivalence, event and register). -/
theorem runEv_loadDst (hP : P.InBounds) (e : X.E) (r : ℕ) :
    loadDst P (runEv pos L e) = some r ↔
      ∃ addr size s sc, (P.instrs (pos e).1.1)[(pos e).1.2]? = some (.ld r addr size s sc) := by
  unfold runEv
  rcases runReq_pos pos (L := L) hP e with ⟨i, hi, h⟩ | ⟨hi, h⟩
  · rw [h]; exact loadDst_request hi _ _ r
  · rw [h, hi]; simp [loadDst]

/-- **The run's stores of registers are the program's** (for every in-bounds program, launch,
candidate, equivalence, event and register). -/
theorem runEv_storeSrc (hP : P.InBounds) (e : X.E) (r : ℕ) :
    storeSrc P (runEv pos L e) = some r ↔
      ∃ addr size s sc,
        (P.instrs (pos e).1.1)[(pos e).1.2]? = some (.st addr size (.reg r) s sc) := by
  unfold runEv
  rcases runReq_pos pos (L := L) hP e with ⟨i, hi, h⟩ | ⟨hi, h⟩
  · rw [h]; exact storeSrc_request hi _ _ r
  · rw [h, hi]; simp [storeSrc]

/-- **A store's bytes are the chase's step from it** (for every in-bounds program, launch,
candidate, equivalence, event at a store and byte it writes). -/
theorem store_byte (hP : P.InBounds) {w : X.E} {addr size : ℕ} {src : Src} {s : PTX.Sem}
    {sc : PTX.Scope} {ℓ : ℕ}
    (hi : (P.instrs (pos w).1.1)[(pos w).1.2]? = some (.st addr size src s sc)) :
    (storeBytes pos L (pos w).1.1 (pos w).1.2 src).getD (ℓ - addr) 0 =
      sumVal (reach (nxt P pos) 0) (storeVal P (pos w).1.1 (pos w).1.2 ℓ) := by
  cases src with
  | imm bs => simp only [storeBytes, storeVal, hi, sumVal]
  | reg r =>
    simp only [storeBytes]
    rw [runRegs_spec pos hP (pos w).2.1 r _ (pos w).2.2]
    simp only [storeVal, hi]
    cases hm : lastLoad (P.instrs (pos w).1.1) r (pos w).1.2 with
    | none => rfl
    | some m =>
      obtain ⟨-, addr', size', s', sc', hm'⟩ := lastLoad_spec hm
      by_cases hc : ℓ - addr < size' <;>
        simp only [hm', runRep, runReply, getD_range_map, Option.getD_some, hc, ↓reduceIte,
          sumVal, runByte]

/-- **The run's stores write the chase's bytes** (for every in-bounds program, launch, candidate,
equivalence, event at a store, byte it writes and value). -/
theorem runEv_writes (hP : P.InBounds) {w : X.E} {addr size : ℕ} {src : Src} {s : PTX.Sem}
    {sc : PTX.Scope} {ℓ : ℕ} {v : UInt8}
    (hi : (P.instrs (pos w).1.1)[(pos w).1.2]? = some (.st addr size src s sc))
    (h1 : addr ≤ ℓ) (h2 : ℓ < addr + size) :
    (runEv pos L w).Writes ℓ v ↔
      v = sumVal (reach (nxt P pos) 0) (storeVal P (pos w).1.1 (pos w).1.2 ℓ) := by
  rw [runEv_store pos hP hi, writes_one, writeAt_store h1 h2, store_byte pos hP hi]
  exact ⟨fun h => (Option.some.inj h).symm, fun h => congrArg some h.symm⟩

/-- **The run of a candidate follows `sem`** (for every in-bounds program, launch, candidate and
equivalence of its events with the positions under which program order is the order of
positions within a thread): at the times of the positions. -/
theorem run_follows (hP : P.InBounds)
    (hpo : ∀ e e', X.po e e' ↔ (pos e).1.1 = (pos e').1.1 ∧ (pos e).1.2 < (pos e').1.2) :
    Follows sem P L (runEv pos L) X.po := by
  refine ⟨fun e => (pos e).1.2, runSt' pos L, runRep' pos, fun a => ?_, fun a n h => ?_,
    ⟨⟨?_, ?_⟩, ?_⟩, ?_, ?_, ?_, ?_⟩
  · rw [runSt', runRep', Nat.zero_min]
    exact ⟨rfl, rfl⟩
  · by_cases hn : n < runLen P a
    · exfalso
      have ha : a < P.threads.length := by
        unfold runLen at hn; split at hn <;> omega
      have hl : n ≤ (P.instrs a).length := by rw [runLen_of_lt ha] at hn; omega
      exact h (pos.symm ⟨(a, n), ha, hl⟩) (by simp [runEv, Event.agent?]) (by simp)
    · have h1 : min (n + 1) (runLen P a) = runLen P a := Nat.min_eq_right (by omega)
      have h2 : min n (runLen P a) = runLen P a := Nat.min_eq_right (by omega)
      rw [runSt', runSt', runRep', runRep', h1, h2]
      exact ⟨rfl, rfl⟩
  · intro e e' b h h' ht
    have h1 : (pos e).1.1 = b := Option.some.inj h
    have h2 : (pos e').1.1 = b := Option.some.inj h'
    exact pos.injective (Subtype.ext (Prod.ext (h1.trans h2.symm) ht))
  · intro k hk
    simp [runEv] at hk
  · intro e e' b h h'
    rw [hpo]
    exact ⟨fun hp => hp.2, fun hl => ⟨(Option.some.inj h).trans (Option.some.inj h').symm, hl⟩⟩
  · intro e b r y he
    simp only [runEv, Event.step.injEq] at he
    obtain ⟨rfl, rfl, rfl⟩ := he
    have hk := runLen_of_lt (pos e).2.1
    have hj := (pos e).2.2
    simp only [runSt', runRep', hk,
      Nat.min_eq_left (by omega : (pos e).1.2 ≤ (P.instrs (pos e).1.1).length + 1),
      Nat.min_eq_left (by omega : (pos e).1.2 + 1 ≤ (P.instrs (pos e).1.1).length + 1)]
    exact ⟨(runSt_spec pos hP (pos e).2.1 _ hj).2, by trivial⟩
  · intro e b f he
    simp [runEv] at he
  · intro e e' hp
    exact ⟨(pos e).1.1, rfl, congrArg some ((hpo e e').1 hp).1.symm⟩
  · intro e e' he
    simp [runEv] at he

/-- **The run of a candidate reads from its reads-from** (for every in-bounds program, launch,
candidate and equivalence of its events with the positions, with `Cands`' labels, reads-from
clause and single source per byte): each read of a byte takes its source's byte, the initial
value when it has none. -/
theorem run_readsFrom (hP : P.InBounds) (hlab : ∀ e, X.lab e = posLabel P (pos e))
    (hrf : ∀ w e ℓ, X.rf w e ℓ → (X.lab w).IsWrite ∧ (X.lab w).Byte ℓ ∧ (X.lab e).IsRead ∧
      (X.lab e).Byte ℓ ∧ w ≠ e ∧ ¬ X.po e w)
    (hu : ∀ w w' e ℓ, X.rf w e ℓ → X.rf w' e ℓ → w = w') :
    ReadsFrom sem P L (runEv pos L) X.po X.rf := by
  refine ⟨fun w e ℓ h => ?_, fun e b as y he => ?_⟩
  · obtain ⟨hw, hbw, hr, hbr, hne, hnpo⟩ := hrf w e ℓ h
    rw [hlab] at hw hbw hr hbr
    obtain ⟨addr, size, src, s, sc, hi, h1, h2⟩ := posLabel_write hw hbw
    obtain ⟨dst, addr', size', s', sc', hi', h1', h2'⟩ := posLabel_read hr hbr
    refine ⟨⟨_, (runEv_writes pos hP hi h1 h2).2 rfl⟩, ?_, hne, hnpo⟩
    rw [runEv_load pos hP hi', reads_one]
    exact ⟨rfl, h1', h2'⟩
  · have he' := he
    simp only [runEv, Event.step.injEq] at he'
    obtain ⟨rfl, hreq, rfl⟩ := he'
    refine ⟨fun ℓ => runByte P pos (pos e).1.1 (pos e).1.2 ℓ, ?_, fun ℓ _ => ?_⟩
    · rcases runReq_pos pos (L := L) hP e with ⟨i, hi, h⟩ | ⟨hi, h⟩
      · rw [h] at hreq
        cases i with
        | ld dst addr size s sc =>
          simp only [request, Request.access.injEq] at hreq
          subst hreq
          simp [runRep, runReply, hi, readAll, Acc.readList]
        | st addr size src s sc =>
          simp only [request, Request.access.injEq] at hreq
          subst hreq
          simp [runRep, runReply, hi, readAll, Acc.readList]
        | _ => simp [request] at hreq
      · rw [h] at hreq; exact nomatch hreq
    · by_cases hs : ∃ w, X.rf w e ℓ
      · left
        obtain ⟨hW, hbW, -⟩ := hrf _ _ _ (Classical.choose_spec hs)
        rw [hlab] at hW hbW
        obtain ⟨addr, size, src, s, sc, hi, h1, h2⟩ := posLabel_write hW hbW
        have hv : runByte P pos (pos e).1.1 (pos e).1.2 ℓ =
            sumVal (reach (nxt P pos) 0)
              (storeVal P (pos (Classical.choose hs)).1.1 (pos (Classical.choose hs)).1.2 ℓ) := by
          unfold runByte
          rw [reach_step, nxt_src pos (src_some hs)]
        refine ⟨Classical.choose hs, Classical.choose_spec hs,
          (runEv_writes pos hP hi h1 h2).2 hv, fun w' v hw' hv' => ?_⟩
        obtain rfl : w' = Classical.choose hs := hu _ _ _ _ hw' (Classical.choose_spec hs)
        exact ⟨rfl, ((runEv_writes pos hP hi h1 h2).1 hv').trans hv.symm⟩
      · right
        refine ⟨fun w hw => hs ⟨w, hw⟩, ?_⟩
        show reach (nxt P pos) 0 ((pos e).1.1, (pos e).1.2, ℓ) = P.init ℓ
        rw [reach_step, nxt_init pos (src_none hs)]
        rfl

/-- **The run of a candidate is complete** (for every in-bounds program, launch, candidate and
equivalence of its events with the positions): each event is a step of a thread of `P`, and each
thread's exit position is an exit. -/
theorem run_complete (hP : P.InBounds) :
    (∀ e, ∃ a r y, runEv pos L e = .step a r y ∧ a < P.threads.length) ∧
      ∀ a < P.threads.length, ∃ e y, runEv pos L e = .step a .exit y := by
  refine ⟨fun e => ⟨_, _, _, rfl, (pos e).2.1⟩, fun a ha => ?_⟩
  have hx : runReq P L pos a (P.instrs a).length = .exit := by
    rcases runReq_spec pos (L := L) hP ha (le_refl _) with ⟨i, hi, -⟩ | ⟨-, -, h⟩
    · have hn : (P.instrs a)[(P.instrs a).length]? = none := List.getElem?_eq_none (le_refl _)
      rw [hn] at hi; exact nomatch hi
    · exact h
  refine ⟨pos.symm ⟨(a, (P.instrs a).length), ha, le_refl _⟩,
    runRep P pos a ((P.instrs a).length + 1), ?_⟩
  simp only [runEv, Equiv.apply_symm_apply, hx]

end

/-- **Every candidate of a program is the candidate of a run** (for every program, launch and
candidate of `Cands`, whose program is in bounds): the run on the candidate's events, each the step
at its position with the replies of the values its reads-from gives (`runByte`), with the
candidate's program order, reads-from and coherence, whose candidate with the candidate's Fence-SC
order is isomorphic to it. -/
theorem run_of_cands {P : Litmus} {L : Launch} {X : PTX.Cand} (h : Cands P L X) :
    ∃ (R : Run P L) (sc : R.1.E → R.1.E → Prop), Nonempty (PTX.Cand.Iso (R.cand sc) X) := by
  obtain ⟨-, hP, pos, hlab, hpo, hrf, hu, hco, hds, hdep⟩ := h
  have hfin : Finite X.E := by
    have := pos_finite P
    exact Finite.of_equiv _ pos.symm
  let R : Run P L :=
    ⟨{ E := X.E, ev := runEv pos L, po := X.po, rf := X.rf, co := X.co, sync := fun _ => ∅,
        land := fun _ => none, Φ := fun _ => (), follows := run_follows pos hP hpo,
        readsFrom := run_readsFrom pos hP hlab hrf hu },
      hfin, run_complete pos hP⟩
  have hl : ∀ e, X.lab e = evLabel P (runEv pos L e) := fun e =>
    (hlab e).trans (runEv_label pos hP e).symm
  have hd : ∀ a b, X.dep a b ↔ dataDep P (runEv pos L) X.po a b := by
    intro a b
    rw [hdep a b]
    simp only [dataDep, runEv_loadDst pos hP, runEv_storeSrc pos hP, ne_eq]
  refine ⟨R, X.sc, ⟨
    { e := Equiv.refl _, lab := fun a => hl a, po := fun _ _ => Iff.rfl,
      rf := fun _ _ _ => Iff.rfl, co := fun a b => ?_, sc := fun _ _ => Iff.rfl,
      dep := fun a b => hd a b, sdep := fun a b => (hds a b).symm.trans (hd a b) }⟩⟩
  refine ⟨fun hc => ?_, fun hc => And.left hc⟩
  have h3 := hco a b hc
  rw [hl a, hl b] at h3
  exact ⟨hc, h3⟩

/-- **The candidates of a program are its runs' candidates** (for every program placed at the
launch, `Litmus.Placed`, and candidate): `X` is in `Cands P L` exactly when it is isomorphic to the
candidate of a run of `P` at `L` with some Fence-SC order. Both sides are graphs that may represent
hangs: a run has an exit event per thread (`Complete`), not a reached exit
(`Terminates`). A breaking correction, as `cands_of_run` is: round 173's statement
under this name asked only that each listed thread be in the grid, and is false over the
corrected `Cands` (GPUCoreTest/Frag.lean's `h4P`). -/
theorem cands_iff {P : Litmus} {L : Launch} {X : PTX.Cand} (hL : P.Placed L) :
    Cands P L X ↔
      ∃ (R : Run P L) (sc : R.1.E → R.1.E → Prop), Nonempty (PTX.Cand.Iso (R.cand sc) X) :=
  ⟨run_of_cands, fun ⟨R, sc, ⟨i⟩⟩ => (cands_of_run hL R sc).iso i⟩

/-- **PTX95 covers the fragment** (for every program, launch, PTX95 option and candidate of
`Cands`): a candidate of `P` that PTX95 allows at `o` is isomorphic to the candidate of a run of
`P` with some Fence-SC order, and PTX95 allows that candidate at `o`. The
isomorphism keeps the labels and relations, not the values: a read's reply bytes are the run's.
The candidate and the run are graphs that may represent hangs (no `Terminates` premise or
conclusion). -/
@[stratum U]
theorem ptx95_covers {P : Litmus} {L : Launch} {X : PTX.Cand} {o} (h : Cands P L X)
    (ha : X.Allowed o) :
    ∃ (R : Run P L) (sc : R.1.E → R.1.E → Prop),
      Nonempty (PTX.Cand.Iso (R.cand sc) X) ∧ (R.cand sc).Allowed o :=
  let ⟨R, sc, ⟨i⟩⟩ := run_of_cands h
  ⟨R, sc, ⟨i⟩, (i.allowed o).1 ha⟩

/-- **The HSA model covers the fragment** (for every program, launch and candidate of `Cands`): a
candidate of `P` that the HSA model allows is isomorphic to the candidate of a run of `P` with some
Fence-SC order, and the HSA model allows that candidate. The candidate and the
run are graphs that may represent hangs (no `Terminates` premise or conclusion). -/
@[stratum U]
theorem amd_covers {P : Litmus} {L : Launch} {X : PTX.Cand} (h : Cands P L X)
    (ha : X.AMDConsistent) :
    ∃ (R : Run P L) (sc : R.1.E → R.1.E → Prop),
      Nonempty (PTX.Cand.Iso (R.cand sc) X) ∧ (R.cand sc).AMDConsistent :=
  let ⟨R, sc, ⟨i⟩⟩ := run_of_cands h
  ⟨R, sc, ⟨i⟩, i.amdConsistent.1 ha⟩

/-! ### The value theorem (G1 step 2) -/

section

open PTX

/-- A barrier wait is no plain access (for every label; `not_plain_of_kind`). -/
theorem not_plain_of_wait {l : Label} (h : l.kind = .barWait) : ¬ l.Plain :=
  not_plain_of_kind h (by decide) (by decide)

/-- Along a path of program order and barrier synchronization (`Cand.BarSW`) from a non-plain
event `a` to `c`, some non-plain `m` that `a` reaches at `Cand.PreservedRfBar` is `c` or before `c`
in program order (for every candidate whose program order is transitive): a program-order edge
from a non-plain event is kept (`Cand.Preserved`), and a `BarSW` edge is a `Cand.BarNeeds` edge
whose wait is not plain. -/
@[stratum U]
theorem bar_chain {X : Cand} (hpo : X.PoOrder) {a c : X.E} (ha : ¬ (X.lab a).Plain)
    (h : Relation.ReflTransGen (fun a b => X.po a b ∨ X.BarSW a b) a c) :
    ∃ m, Relation.ReflTransGen X.PreservedRfBar a m ∧ ¬ (X.lab m).Plain ∧
      (m = c ∨ X.po m c) := by
  induction h with
  | refl => exact ⟨a, .refl, ha, .inl rfl⟩
  | tail _ hbc ih =>
    obtain ⟨m, hm, hp, hmc⟩ := ih
    rcases hbc with h | h
    · rcases hmc with rfl | h'
      · exact ⟨m, hm, hp, .inr h⟩
      · exact ⟨m, hm, hp, .inr (hpo.2.1 _ _ _ h' h)⟩
    · refine ⟨_, ?_, not_plain_of_wait h.2.1, .inl rfl⟩
      rcases hmc with rfl | h'
      · exact hm.tail (Or.inr (Or.inr (Or.inl (Or.inl h))))
      · exact (hm.tail (Or.inl ⟨h', Or.inl hp⟩)).tail (Or.inr (Or.inr (Or.inl (Or.inl h))))

/-- **A terminating candidate has no cycle of program order and barrier synchronization** (for every
candidate whose program order is a `PoOrder` and that `Terminates`): a cycle with no `BarSW` edge is
a program-order cycle, against irreflexivity; one with a `BarSW` edge gives a cycle of
`Cand.PreservedRfBar` through its wait (`bar_chain`), whose events are not reached. It is not
`base_barNeeds_acyclic`'s premise: a terminating candidate may have a cycle of
`Cand.PreservedRfBar` and the Fence-SC order (GPUCoreTest/FragValue.lean's `fsc_control`). -/
@[stratum U]
theorem progress_of_terminates {X : Cand} (hpo : X.PoOrder) (hT : Terminates X) (a : X.E) :
    ¬ Relation.TransGen (fun a b => X.po a b ∨ X.BarSW a b) a a := by
  intro h
  rcases transGen_or_split h with h | ⟨x, y, hxy, h1, h2⟩
  · exact hpo.1 a (po_of_transGen hpo h)
  · obtain ⟨m, hm, hp, hmx⟩ := bar_chain hpo (not_plain_of_wait hxy.2.1) (h2.trans h1)
    have hmy : Relation.TransGen X.PreservedRfBar m y := by
      rcases hmx with rfl | h'
      · exact .single (Or.inr (Or.inr (Or.inl (Or.inl hxy))))
      · exact .tail (.single (Or.inl ⟨h', Or.inl hp⟩)) (Or.inr (Or.inr (Or.inl (Or.inl hxy))))
    have hyy : Relation.TransGen X.PreservedRfBar y y := by
      rcases Relation.reflTransGen_iff_eq_or_transGen.1 hm with rfl | h
      · exact hmy
      · exact h.trans hmy
    exact (Replay.forall_reached_iff.1 hT).2 y hyy

/-- **The laws the value theorem uses of a contract**, at a candidate `X` and the contract's order
`hb` (G1 step 2): `hb` is transitive and contains program order; no read reads from a write
`hb`-after it, nor from before a write `hb`-before it (`Cand.ReadsBefore`); overlapping writes in
`hb` order are in coherence order, and coherence never contradicts `hb` between overlapping
writes. PTX95 provides them at its base causality order (`ptx95_laws`), the HSA model at
HSA-happens-before (`amd_laws`). The barrier waits are not a law: `value_of_laws` asks that `hb`
and `Cand.BarNeeds` have no cycle. -/
@[stratum U]
structure ValueLaws (X : Cand) (hb : X.E → X.E → Prop) : Prop where
  /-- `hb` is transitive. -/
  trans : ∀ a b c, hb a b → hb b c → hb a c
  /-- `hb` contains program order. -/
  po : ∀ a b, X.po a b → hb a b
  /-- No read reads from a write `hb`-after it. -/
  noReadFuture : ∀ r w ℓ, hb r w → ¬ X.rf w r ℓ
  /-- No read reads a byte from before a write `hb`-before it. -/
  noReadStale : ∀ w r ℓ, hb w r → ¬ X.ReadsBefore r w ℓ
  /-- Overlapping writes in `hb` order are in coherence order. -/
  coOrd : ∀ w w', (X.lab w).IsWrite → (X.lab w').IsWrite → (X.lab w).Overlap (X.lab w') →
    hb w w' → X.co w w'
  /-- Coherence between overlapping writes is never against `hb`. -/
  coHb : ∀ w w', X.co w w' → (X.lab w).Overlap (X.lab w') → ¬ hb w' w

/-- `IsInterleaving X tr e`: the interleaving `tr` numbers the events of `X` by `e` (G1 step 2): it
is valid (`PTX.Interleaving.Valid`), each barrier wait follows every event that holds it
(`Cand.BarHold`, audit 177 H1: the premise of `PTX.Interleaving.reached`, so every event of `tr`
is reached, `IsInterleaving.reached`), and it has `X`'s labels, program order, dependencies, and
reads-from, which in `tr` is the last write of each byte before the read
(`PTX.Interleaving.LastWrite`). -/
def IsInterleaving (X : Cand) (tr : Interleaving) (e : X.E ≃ Fin tr.n) : Prop :=
  tr.Valid ∧ (∀ i j : Fin tr.n, tr.toCand.BarHold i j → i < j) ∧ (∀ a, tr.lab (e a) = X.lab a) ∧
    (∀ a b, X.po a b ↔ tr.toCand.po (e a) (e b)) ∧ (∀ a b, X.dep a b ↔ tr.dep (e a) (e b)) ∧
    (∀ a b, X.sdep a b ↔ tr.sdep (e a) (e b)) ∧
    ∀ w r ℓ, X.rf w r ℓ ↔ tr.LastWrite (e w) (e r) ℓ

/-- **A communication edge is an `hb` edge that `hb` does not reverse** (for every candidate and
order `hb` with `ValueLaws`, when reads-from joins distinct events and conflicting accesses are
`hb`-ordered): a `valueCom` edge joins conflicting accesses, and the laws exclude its reverse. -/
@[stratum U]
theorem valueCom_hb {X : Cand} {hb : X.E → X.E → Prop} (hL : ValueLaws X hb)
    (hwf : X.WellFormed) (hrfne : ∀ w r ℓ, X.rf w r ℓ → w ≠ r)
    (hrace : ∀ a b ℓ, X.Conflict a b ℓ → hb a b ∨ hb b a) {a b : X.E} (h : valueCom X a b) :
    hb a b ∧ ¬ hb b a := by
  rcases h with ⟨ℓ, h⟩ | ⟨h, ⟨ℓ, h1, h2⟩, hne⟩ | ⟨hne, ℓ, hw, hbw, hr⟩
  · obtain ⟨hw, -, hbw, hbr⟩ := hwf.1 a b ℓ h
    have hn : ¬ hb b a := fun h' => hL.noReadFuture b a ℓ h' h
    exact ⟨(hrace a b ℓ ⟨hrfne a b ℓ h, hbw, hbr, .inl hw⟩).resolve_right hn, hn⟩
  · have hn : ¬ hb b a := hL.coHb a b h ⟨ℓ, h1, h2⟩
    exact ⟨(hrace a b ℓ ⟨hne, h1, h2, .inl (hwf.2.2.1 a b h).1⟩).resolve_right hn, hn⟩
  · have hba : (X.lab a).Byte ℓ := by
      rcases hr with ⟨w', h', -⟩ | ⟨-, hb', -⟩
      · exact (hwf.1 w' a ℓ h').2.2.2
      · exact hb'
    have hn : ¬ hb b a := fun h' => hL.noReadStale b a ℓ h' ⟨hw, hbw, hr⟩
    exact ⟨(hrace a b ℓ ⟨hne, hba, hbw, .inr hw⟩).resolve_right hn, hn⟩

/-- **A numbering along program order, barrier synchronization and `valueCom` is a weak
interleaving** (for every candidate, order `hb` with `ValueLaws` and numbering `e` of its events):
a well-formed candidate whose dependencies lie in program order and whose conflicting accesses are
`hb`-ordered is numbered by `e` as the interleaving of its labels, dependencies and program order
read back through `e` (`IsWeakInterleaving`). `value_of_laws` and `weak_value_of_laws` build `e`
by `exists_linear`. -/
@[stratum U]
theorem weak_of_linear {X : Cand} {hb : X.E → X.E → Prop} (hL : ValueLaws X hb)
    (hwf : X.WellFormed) (hdep : ∀ a b, X.dep a b → X.po a b)
    (hsdep : ∀ a b, X.sdep a b → X.po a b) (hrace : ∀ a b ℓ, X.Conflict a b ℓ → hb a b ∨ hb b a)
    {n : ℕ} (e : X.E ≃ Fin n)
    (hlt : ∀ a b, (X.po a b ∨ X.BarSW a b) ∨ valueCom X a b → e a < e b) :
    IsWeakInterleaving X ⟨n, fun i => X.lab (e.symm i), fun i j => X.dep (e.symm i) (e.symm j),
      fun i j => X.sdep (e.symm i) (e.symm j)⟩ e := by
  classical
  let tr : Interleaving := ⟨n, fun i => X.lab (e.symm i), fun i j => X.dep (e.symm i) (e.symm j),
    fun i j => X.sdep (e.symm i) (e.symm j)⟩
  have hl : ∀ a, tr.lab (e a) = X.lab a := fun a => congrArg X.lab (e.symm_apply_apply a)
  have hl' : ∀ i, tr.lab i = X.lab (e.symm i) := fun _ => rfl
  have hco : ∀ w w', w ≠ w' → (X.lab w).IsWrite → (X.lab w').IsWrite →
      (X.lab w).Overlap (X.lab w') → X.co w w' ∨ X.co w' w := by
    rintro w w' hne hw hw' ⟨ℓ, h1, h2⟩
    rcases hrace w w' ℓ ⟨hne, h1, h2, .inl hw⟩ with h | h
    · exact .inl (hL.coOrd w w' hw hw' ⟨ℓ, h1, h2⟩ h)
    · exact .inr (hL.coOrd w' w hw' hw ⟨ℓ, h2, h1⟩ h)
  have hcoLt : ∀ a b, X.co a b → (X.lab a).Overlap (X.lab b) → a ≠ b → e a < e b :=
    fun a b h hov hne => hlt a b (Or.inr (Or.inr (Or.inl ⟨h, hov, hne⟩)))
  have hFR : ∀ r w ℓ, (X.lab w).IsWrite → (X.lab w).Byte ℓ →
      ((∃ w', X.rf w' r ℓ ∧ X.co w' w) ∨ X.ReadsInit r ℓ) → r ≠ w → e r < e w :=
    fun r w ℓ hw hb h hne => hlt r w (Or.inr (Or.inr (Or.inr ⟨hne, ℓ, hw, hb, h⟩)))
  have hrf : ∀ w r ℓ, X.rf w r ℓ ↔ tr.LastWrite (e w) (e r) ℓ := by
    intro w r ℓ
    constructor
    · intro h
      obtain ⟨hw, hr, hbw, hbr⟩ := hwf.1 w r ℓ h
      refine ⟨hlt w r (Or.inr (Or.inl ⟨ℓ, h⟩)), ?_, ?_, ?_, ?_, fun w' h₁ h₂ hw' hb' => ?_⟩
      · rw [hl]; exact hw
      · rw [hl]; exact hbw
      · rw [hl]; exact hr
      · rw [hl]; exact hbr
      rw [hl'] at hw' hb'
      have h₁' : e w < e (e.symm w') := lt_of_lt_of_eq h₁ (e.apply_symm_apply w').symm
      have h₂' : e (e.symm w') < e r := lt_of_eq_of_lt (e.apply_symm_apply w') h₂
      have hne : w ≠ e.symm w' := fun hh => lt_irrefl _ (hh ▸ h₁')
      have hne' : r ≠ e.symm w' := fun hh => lt_irrefl _ (hh ▸ h₂')
      rcases hco w (e.symm w') hne hw hw' ⟨ℓ, hbw, hb'⟩ with hc | hc
      · exact lt_asymm h₂' (hFR r _ ℓ hw' hb' (Or.inl ⟨w, h, hc⟩) hne')
      · exact lt_asymm h₁' (hcoLt _ _ hc ⟨ℓ, hb', hbw⟩ hne.symm)
    · rintro ⟨hwr, hw, hbw, hr, hbr, hlast⟩
      rw [hl] at hw hbw hr hbr
      have hrw : r ≠ w := fun hh => lt_irrefl (e w) (hh ▸ hwr)
      by_cases h0 : ∃ w0, X.rf w0 r ℓ
      · obtain ⟨w0, h0⟩ := h0
        by_cases hw0 : w0 = w
        · exact hw0 ▸ h0
        obtain ⟨hw0', -, hb0, -⟩ := hwf.1 w0 r ℓ h0
        rcases hco w w0 (Ne.symm hw0) hw hw0' ⟨ℓ, hbw, hb0⟩ with hc | hc
        · refine absurd ?_ (hlast (e w0) (hcoLt _ _ hc ⟨ℓ, hbw, hb0⟩ (Ne.symm hw0))
            (hlt _ _ (Or.inr (Or.inl ⟨ℓ, h0⟩))) (by rw [hl]; exact hw0'))
          rw [hl]; exact hb0
        · exact absurd hwr (lt_asymm (hFR r w ℓ hw hbw (Or.inl ⟨w0, h0, hc⟩) hrw))
      · exact absurd hwr (lt_asymm (hFR r w ℓ hw hbw
          (Or.inr ⟨hr, hbr, fun w h => h0 ⟨w, h⟩⟩) hrw))
  have hvalid : tr.Valid := by
    refine ⟨fun i j h => ?_, fun i j h => ?_, fun i j h => ?_⟩
    · have := hlt _ _ (Or.inl (Or.inl (hdep (e.symm i) (e.symm j) h)))
      rwa [e.apply_symm_apply, e.apply_symm_apply] at this
    · have := hlt _ _ (Or.inl (Or.inl (hsdep (e.symm i) (e.symm j) h)))
      rwa [e.apply_symm_apply, e.apply_symm_apply] at this
    · have := hlt (e.symm i) (e.symm j) (Or.inl (Or.inr h))
      rwa [e.apply_symm_apply, e.apply_symm_apply] at this
  have hpo : ∀ a b, X.po a b ↔ tr.toCand.po (e a) (e b) := by
    intro a b
    constructor
    · intro h
      have hs := hwf.2.2.2.2.1 a b h
      refine ⟨hlt a b (Or.inl (Or.inl h)), ?_⟩
      show (X.lab (e.symm (e a))).SameThread (X.lab (e.symm (e b)))
      rw [e.symm_apply_apply, e.symm_apply_apply]; exact hs
    · rintro ⟨hab, hs⟩
      have hs' : (X.lab (e.symm (e a))).SameThread (X.lab (e.symm (e b))) := hs
      rw [e.symm_apply_apply, e.symm_apply_apply] at hs'
      rcases hwf.2.2.2.2.2.2.2.2 a b hs' with rfl | h | h
      · exact absurd hab (lt_irrefl _)
      · exact h
      · exact absurd hab (lt_asymm (hlt b a (Or.inl (Or.inl h))))
  have hdepI : ∀ a b, X.dep a b ↔ tr.dep (e a) (e b) := by
    intro a b
    show _ ↔ X.dep (e.symm (e a)) (e.symm (e b))
    rw [e.symm_apply_apply, e.symm_apply_apply]
  have hsdepI : ∀ a b, X.sdep a b ↔ tr.sdep (e a) (e b) := by
    intro a b
    show _ ↔ X.sdep (e.symm (e a)) (e.symm (e b))
    rw [e.symm_apply_apply, e.symm_apply_apply]
  exact ⟨hvalid, hl, hpo, hdepI, hsdepI, hrf⟩

/-- **The value theorem with the weaker witness** (G1 step 2; for every finite candidate and order
`hb` with `ValueLaws` that contains barrier synchronization, `Cand.BarSW`): a well-formed candidate
whose reads-from joins distinct events, whose dependencies lie in program order, with no cycle of
program order and barrier synchronization, and whose conflicting accesses are `hb`-ordered one way
is numbered by a weak interleaving (`IsWeakInterleaving`: an event that holds a barrier wait may
come after it). A cycle through a `valueCom` edge would be an `hb` cycle, which `valueCom_hb`
excludes. -/
@[stratum U]
theorem weak_value_of_laws {X : Cand} [Finite X.E] {hb : X.E → X.E → Prop} (hL : ValueLaws X hb)
    (hbar : ∀ a b, X.BarSW a b → hb a b) (hwf : X.WellFormed)
    (hrfne : ∀ w r ℓ, X.rf w r ℓ → w ≠ r) (hdep : ∀ a b, X.dep a b → X.po a b)
    (hsdep : ∀ a b, X.sdep a b → X.po a b)
    (hprog : ∀ a, ¬ Relation.TransGen (fun a b => X.po a b ∨ X.BarSW a b) a a)
    (hrace : ∀ a b ℓ, X.Conflict a b ℓ → hb a b ∨ hb b a) :
    ∃ (tr : Interleaving) (e : X.E ≃ Fin tr.n), IsWeakInterleaving X tr e := by
  classical
  let G : X.E → X.E → Prop := fun a b => (X.po a b ∨ X.BarSW a b) ∨ valueCom X a b
  have hG1 : ∀ a b, G a b → hb a b := by
    rintro a b ((h | h) | h)
    exacts [hL.po _ _ h, hbar _ _ h, (valueCom_hb hL hwf hrfne hrace h).1]
  have hGhb : ∀ a b, Relation.TransGen G a b → hb a b := fun a b h => by
    induction h with
    | single h => exact hG1 _ _ h
    | tail _ h ih => exact hL.trans _ _ _ ih (hG1 _ _ h)
  have hac : ∀ a, ¬ Relation.TransGen G a a := by
    intro a h
    rcases transGen_or_split (r := fun a b => X.po a b ∨ X.BarSW a b) (s := valueCom X) h with
      h | ⟨x, y, hxy, h1, h2⟩
    · exact hprog a h
    · have hv := valueCom_hb hL hwf hrfne hrace hxy
      rcases Relation.reflTransGen_iff_eq_or_transGen.1 (h2.trans h1) with rfl | hh
      · exact hv.2 hv.1
      · exact hv.2 (hGhb _ _ hh)
  obtain ⟨n, e, hlt⟩ := exists_linear G hac
  exact ⟨⟨n, fun i => X.lab (e.symm i), fun i j => X.dep (e.symm i) (e.symm j),
    fun i j => X.sdep (e.symm i) (e.symm j)⟩, e, weak_of_linear hL hwf hdep hsdep hrace e hlt⟩

/-- **Every event of an interleaving that numbers a candidate is reached** (for every candidate,
interleaving and numbering with `IsInterleaving`, and every event of the interleaving): at
`Cand.PreservedRfBar` of the interleaving's candidate (`PTX.Interleaving.reached`, whose premises
are `IsInterleaving`'s first two conjuncts). -/
@[stratum U]
theorem IsInterleaving.reached {X : Cand} {tr : Interleaving} {e : X.E ≃ Fin tr.n}
    (h : IsInterleaving X tr e) (i : Fin tr.n) : Replay.Reached tr.toCand.PreservedRfBar i :=
  tr.reached h.1 h.2.1 i

/-- **An interleaving that numbers a candidate puts each hold of the candidate forwards** (for
every candidate, interleaving and numbering with `IsInterleaving`, and hold `Cand.BarHold` of the
candidate): the hold is one of the interleaving's (`barHold_of_equiv`). -/
@[stratum U]
theorem IsInterleaving.hold_lt {X : Cand} {tr : Interleaving} {e : X.E ≃ Fin tr.n}
    (h : IsInterleaving X tr e) {a b : X.E} (hab : X.BarHold a b) : e a < e b := by
  have hl : ∀ i, X.lab (e.symm i) = tr.toCand.lab i := fun i =>
    (h.2.2.1 (e.symm i)).symm.trans (congrArg tr.lab (e.apply_symm_apply i))
  have hab' : X.BarHold (e.symm (e a)) (e.symm (e b)) := by
    rwa [e.symm_apply_apply, e.symm_apply_apply]
  exact h.2.1 _ _ (barHold_of_equiv (X := tr.toCand) e.symm hl hab')

/-- **PTX95 provides the laws at its base causality order** (for every candidate and option at
which PTX95 allows it, all of whose events have one view and act in the generic proxy): from the
causality axiom, coherence and coherence's definition (`Cand.Allowed`); for overlapping accesses
the base causality order is causality order (`Cand.Cause`). -/
@[stratum U]
theorem ptx95_laws {X : Cand} {o : PTXOptions} (hA : X.Allowed o)
    (hv : ∀ a b, (X.lab a).view = (X.lab b).view) (hg : ∀ a, (X.lab a).Generic) :
    ValueLaws X (X.Base o.fenceProxy) := by
  have hc : ∀ a b, X.Base o.fenceProxy a b → (X.lab a).Overlap (X.lab b) →
      X.Cause o.fenceProxy o.causality a b := fun a b h ⟨ℓ, ha, hb⟩ =>
    Or.inl ⟨h, ⟨ℓ, ha, hb⟩, Or.inl ⟨hv a b, Or.inl ⟨Label.actsIn_generic _ _ ha.1 (hg a),
      Label.actsIn_generic _ _ hb.1 (hg b)⟩⟩⟩
  refine ⟨fun _ _ _ h h' => Relation.TransGen.trans h h', fun _ _ h => .single (Or.inl h),
    ?_, ?_, ?_, ?_⟩
  · intro r w ℓ h hrf
    obtain ⟨-, -, hbw, hbr⟩ := hA.1.1 w r ℓ hrf
    exact hA.2.2.2.2.2.2.1.1 r w ℓ (hc r w h ⟨ℓ, hbr, hbw⟩) hrf
  · intro w r ℓ h hrb
    have hbr : (X.lab r).Byte ℓ := by
      rcases hrb.2.2 with ⟨w', h', -⟩ | ⟨-, hb', -⟩
      · exact (hA.1.1 w' r ℓ h').2.2.2
      · exact hb'
    exact hA.2.2.2.2.2.2.1.2 w r ℓ (hc w r h ⟨ℓ, hrb.2.1, hbr⟩) hrb
  · intro w w' hw hw' hov h
    exact hA.2.2.1 w w' hw hw' hov (hc w w' h hov)
  · rintro w w' hco ⟨ℓ, h1, h2⟩ h
    have hw := hA.1.2.2.1 w w' hco
    have := hA.2.2.1 w' w hw.2 hw.1 ⟨ℓ, h2, h1⟩ (hc w' w h ⟨ℓ, h2, h1⟩)
    exact hA.2.1.1 w (hA.2.1.2.1 w w' w hco this)

/-- **The HSA model provides the laws at HSA-happens-before** (for every candidate consistent with
`AMDConsistent`): from load value, coherence order and `HsaHbCo`. HSA-happens-before has no
`Cand.BarSW` edge (the pinned LLVM text: barriers only synchronize execution), so with barrier
waits `value_of_laws`' premise on `Cand.BarNeeds` can fail (GPUCoreTest/FragValue.lean's
`br_amd_control`). -/
@[stratum U]
theorem amd_laws {X : Cand} (hX : X.AMDConsistent) : ValueLaws X X.HsaHB :=
  ⟨fun _ _ _ h h' => Relation.TransGen.trans h h', fun _ _ h => .single (Or.inl h),
    hX.2.2.2.2.1.1, hX.2.2.2.2.1.2, hX.coOrd, fun w w' h _ => hX.2.2.1 w w' h⟩

/-- An access step of a run accesses one location set (for every run and access step): the
request is a list of one access (`request_one`). -/
theorem run_access_one {P : Litmus} {L : Launch} (R : Run P L) {e : R.1.E} {a : ℕ}
    {as : List Acc} {y : Option (List UInt8)} (h : R.1.ev e = .step a (.access as) y) :
    ∃ x, as = [x] := by
  obtain ⟨t, st, rep, -, -, -, hst, -⟩ := R.1.follows
  rcases (step_ok (hst e _ _ _ h).1).2.2.2 with ⟨i, -, -, hr⟩ | ⟨-, -, hr⟩
  · exact request_one _ _ _ i as hr.symm
  · exact nomatch hr

/-- `replyByte R e ℓ`: the byte at `ℓ` of the reply of the run `R`'s access step `e` (its reply
list read from the access's address), `0` for any other event. -/
def replyByte {P : Litmus} {L : Launch} (R : Run P L) (e : R.1.E) (ℓ : ℕ) : UInt8 :=
  match R.1.ev e with
  | .step _ (.access [x]) (some bs) => bs.getD (ℓ - x.addr) 0
  | _ => 0

/-- `writeByte R e ℓ`: the byte the run `R`'s access step `e` writes at `ℓ` (`Acc.writeAt`), `0`
when it writes none there or is no access. -/
def writeByte {P : Litmus} {L : Launch} (R : Run P L) (e : R.1.E) (ℓ : ℕ) : UInt8 :=
  match R.1.ev e with
  | .step _ (.access [x]) _ => (x.writeAt ℓ).getD 0
  | _ => 0

/-- `RunValues R tr e`: each read of the run `R` returns, at each byte it reads, the value the
interleaving `tr` gives it (`scByte`), the writes' bytes read by `writeByte` through `e` and the
initial value from the program. -/
def RunValues {P : Litmus} {L : Launch} (R : Run P L) (tr : Interleaving) (e : R.1.E ≃ Fin tr.n) :
    Prop :=
  ∀ x ℓ, (R.1.ev x).Reads ℓ →
    replyByte R x ℓ = scByte tr (fun j => writeByte R (e.symm j)) P.init (e x) ℓ

/-- A run's event that writes `v` at `ℓ` has `writeByte` `v` there (for every run and event). -/
theorem writeByte_of_writes {P : Litmus} {L : Launch} (R : Run P L) {w : R.1.E} {ℓ : ℕ}
    {v : UInt8} (h : (R.1.ev w).Writes ℓ v) : writeByte R w ℓ = v := by
  obtain ⟨a, r, y, hev, -⟩ := R.2.2.1 w
  rw [hev] at h
  cases r with
  | access as =>
    obtain ⟨x, rfl⟩ := run_access_one R hev
    have hx := writes_one.1 h
    simp only [writeByte, hev, hx, Option.getD_some]
  | _ => exact False.elim h

/-- A run's access step that reads `ℓ`, with the reply of the values `val`, has `replyByte` `val ℓ`
there (for every run, access step and values). -/
theorem replyByte_of_reads {P : Litmus} {L : Launch} (R : Run P L) {x : R.1.E} {a : ℕ}
    {as : List Acc} {y : Option (List UInt8)} (hev : R.1.ev x = .step a (.access as) y) {val : ℕ → UInt8}
    (hy : y = V.readReply as val) {ℓ : ℕ} (hx : (R.1.ev x).Reads ℓ) : replyByte R x ℓ = val ℓ := by
  obtain ⟨x0, rfl⟩ := run_access_one R hev
  rw [hev] at hx
  obtain ⟨hw, h1, h2⟩ : x0.write = false ∧ x0.addr ≤ ℓ ∧ ℓ < x0.addr + x0.size := reads_one.1 hx
  subst hy
  simp only [replyByte, hev, V, readAll, Acc.readList, hw, List.append_nil, Bool.false_eq_true,
    ite_false, getD_range_map]
  rw [ite_eq_left (by omega)]
  congr 1
  omega

/-- **An interleaving's last write is the machine's last write before the read** (for every
machine graph over byte locations, interleaving `tr` and numbering `e` of the graph's events by
`tr`'s positions, the graph's writes those of `tr`'s labels through `e`): `e w` is `tr`'s last
write of `ℓ` before `e r` (`PTX.Interleaving.LastWrite`) exactly when `w` is the graph's last
write of `ℓ` before `r` in `e` (`Par.ExecGraph.LastBefore`) and `tr`'s label at `e r` reads
`ℓ`. -/
theorem lastWrite_iff_lastBefore {W S : Type} {G : Par.ExecGraph ⟨W, S, ℕ⟩} {tr : Interleaving}
    (e : G.E ≃ Fin tr.n)
    (hw : ∀ w ℓ, G.wr w ℓ ↔ (tr.lab (e w)).IsWrite ∧ (tr.lab (e w)).Byte ℓ) (w r : G.E) (ℓ : ℕ) :
    tr.LastWrite (e w) (e r) ℓ ↔
      G.LastBefore e w r ℓ ∧ (tr.lab (e r)).IsRead ∧ (tr.lab (e r)).Byte ℓ := by
  unfold Interleaving.LastWrite Par.ExecGraph.LastBefore
  constructor
  · rintro ⟨hlt, hW, hB, hR, hRB, hno⟩
    refine ⟨⟨(hw w ℓ).2 ⟨hW, hB⟩, hlt, fun w' hw' hlt' => le_of_not_gt fun h => ?_⟩, hR, hRB⟩
    obtain ⟨h1, h2⟩ := (hw w' ℓ).1 hw'
    exact hno (e w') h hlt' h1 h2
  · rintro ⟨⟨hW, hlt, hmax⟩, hR, hRB⟩
    obtain ⟨h1, h2⟩ := (hw w ℓ).1 hW
    refine ⟨hlt, h1, h2, hR, hRB, fun j hj1 hj2 hjW hjB => ?_⟩
    have := hmax (e.symm j) ((hw _ ℓ).2 (by rw [e.apply_symm_apply]; exact ⟨hjW, hjB⟩))
      (by rw [e.apply_symm_apply]; exact hj2)
    rw [e.apply_symm_apply] at this
    exact absurd hj1 (not_lt.2 this)

/-- **The machine's sequential value is the interleaving's** (for every machine graph over byte
locations, interleaving `tr`, numbering `e` of the graph's events by `tr`'s positions with the
graph's writes those of `tr`'s labels, write values `wv` and initial bytes `init`): at an event
whose label in `tr` reads `ℓ`, `Par.ExecGraph.seqVal` is `scByte`, the write values read through
`e`. -/
theorem seqVal_scByte {W S : Type} {G : Par.ExecGraph ⟨W, S, ℕ⟩} {tr : Interleaving}
    (e : G.E ≃ Fin tr.n)
    (hw : ∀ w ℓ, G.wr w ℓ ↔ (tr.lab (e w)).IsWrite ∧ (tr.lab (e w)).Byte ℓ)
    (wv : G.E → ℕ → UInt8) (init : ℕ → UInt8) {r : G.E} {ℓ : ℕ}
    (hr : (tr.lab (e r)).IsRead ∧ (tr.lab (e r)).Byte ℓ) :
    G.seqVal e wv init r ℓ = scByte tr (fun j => wv (e.symm j)) init (e r) ℓ := by
  have key : ∀ w, G.LastBefore e w r ℓ ↔ tr.LastWrite (e w) (e r) ℓ := fun w =>
    ⟨fun h => (lastWrite_iff_lastBefore e hw w r ℓ).2 ⟨h, hr⟩,
      fun h => ((lastWrite_iff_lastBefore e hw w r ℓ).1 h).1⟩
  unfold Par.ExecGraph.seqVal scByte
  by_cases h : ∃ w, G.LastBefore e w r ℓ
  · have h' : ∃ j, tr.LastWrite j (e r) ℓ := ⟨e h.choose, (key _).1 h.choose_spec⟩
    rw [dite_eq_left h, dite_eq_left h']
    have h1 := h.choose_spec
    have h2 : G.LastBefore e (e.symm h'.choose) r ℓ :=
      (key _).2 (by rw [e.apply_symm_apply]; exact h'.choose_spec)
    rw [show h.choose = e.symm h'.choose from
      e.injective (le_antisymm (h2.2.2 _ h1.1 h1.2.1) (h1.2.2 _ h2.1 h2.2.1))]
  · have h' : ¬ ∃ j, tr.LastWrite j (e r) ℓ := fun ⟨j, hj⟩ =>
      h ⟨e.symm j, (key _).2 (by rw [e.apply_symm_apply]; exact hj)⟩
    rw [dite_eq_right h, dite_eq_right h']

/-- **A read from a write returns that write's byte** (for every run, write `w` and read `r` of
`ℓ` from it): `replyByte R r ℓ = writeByte R w ℓ`, from the run's `ReadsFrom`. -/
theorem reply_rf {P : Litmus} {L : Launch} (R : Run P L) {w r : R.1.E} {ℓ : ℕ}
    (h : R.1.rf w r ℓ) : replyByte R r ℓ = writeByte R w ℓ := by
  obtain ⟨⟨v, hwv⟩, hr, -⟩ := R.1.readsFrom.1 w r ℓ h
  obtain ⟨a, q, y, hev, -⟩ := R.2.2.1 r
  cases q with
  | access as =>
    obtain ⟨val, hy, hval⟩ := R.1.readsFrom.2 r a as y hev
    rw [replyByte_of_reads R hev hy hr, writeByte_of_writes R hwv]
    rcases hval ℓ hr with ⟨w', hw', hwr', huniq⟩ | ⟨hno, -⟩
    · exact ((huniq w v h hwv).2).symm
    · exact absurd h (hno w)
  | _ => rw [hev] at hr; exact False.elim hr

/-- **A read from no write returns the initial byte** (for every run and read `r` of `ℓ` that
reads `ℓ` from no write): `replyByte R r ℓ = P.init ℓ`, from the run's `ReadsFrom`. -/
theorem reply_init {P : Litmus} {L : Launch} (R : Run P L) {r : R.1.E} {ℓ : ℕ}
    (hr : (R.1.ev r).Reads ℓ) (hn : ∀ w, ¬ R.1.rf w r ℓ) : replyByte R r ℓ = P.init ℓ := by
  obtain ⟨a, q, y, hev, -⟩ := R.2.2.1 r
  cases q with
  | access as =>
    obtain ⟨val, hy, hval⟩ := R.1.readsFrom.2 r a as y hev
    rw [replyByte_of_reads R hev hy hr]
    rcases hval ℓ hr with ⟨w, hw, -⟩ | ⟨-, hinit⟩
    · exact absurd hw (hn w)
    · exact hinit
  | _ => rw [hev] at hr; exact False.elim hr

/-- **A run whose reads-from is the last write of an interleaving returns its sequential values**
(for every run, interleaving and numbering): `RunValues`, from the run's `ReadsFrom`
(`reply_rf`, `reply_init`). Where `tr`'s label at the read reads the byte, the machine's value
case analysis (`Par.ExecGraph.seq_value`) at the run's events and reads-from, with
`tr`'s writes (`seqVal_scByte`); elsewhere the read reads from no write and `scByte` is the
initial byte. -/
theorem run_values {P : Litmus} {L : Launch} (R : Run P L) (tr : Interleaving)
    (e : R.1.E ≃ Fin tr.n) (hrf : ∀ w r ℓ, R.1.rf w r ℓ ↔ tr.LastWrite (e w) (e r) ℓ) :
    RunValues R tr e := by
  let G : Par.ExecGraph ⟨Unit, Unit, ℕ⟩ :=
    { E := R.1.E, worker := fun _ => (), op := fun _ => .load, space := fun _ => (),
      rd := fun x ℓ => (R.1.ev x).Reads ℓ ∧ (tr.lab (e x)).IsRead ∧ (tr.lab (e x)).Byte ℓ,
      wr := fun w ℓ => (tr.lab (e w)).IsWrite ∧ (tr.lab (e w)).Byte ℓ, rf := R.1.rf,
      po := fun _ _ => False, sync := fun _ _ => False, dep := fun _ _ => False,
      waitsFor := fun _ _ => False, cover := fun _ _ => False }
  have hw : ∀ w ℓ, G.wr w ℓ ↔ (tr.lab (e w)).IsWrite ∧ (tr.lab (e w)).Byte ℓ :=
    fun _ _ => Iff.rfl
  intro x ℓ hx
  by_cases hr : (tr.lab (e x)).IsRead ∧ (tr.lab (e x)).Byte ℓ
  · have hS : ∀ w r ℓ, G.rd r ℓ → (G.rf w r ℓ ↔ G.LastBefore e w r ℓ) := fun w r ℓ h' =>
      (hrf w r ℓ).trans ((lastWrite_iff_lastBefore e hw w r ℓ).trans (and_iff_left h'.2))
    rw [Par.ExecGraph.seq_value (G := G) e hS (replyByte R) (writeByte R) P.init
      (fun _ _ _ h => reply_rf R h)
      (fun r ℓ (h' : (R.1.ev r).Reads ℓ ∧ _) hn => reply_init R h'.1 hn) x ℓ ⟨hx, hr⟩,
      seqVal_scByte (G := G) e hw _ _ hr]
  · have hn : ¬ ∃ j, tr.LastWrite j (e x) ℓ := fun ⟨_, hj⟩ => hr ⟨hj.2.2.2.1, hj.2.2.2.2.1⟩
    rw [scByte, dite_eq_right hn]
    exact reply_init R hx fun w h => hn ⟨e w, (hrf w x ℓ).1 h⟩

/-- **PTX95's value theorem with the weaker witness** (the s178 `ptx95_value`; for
every program, launch, run, Fence-SC order and option): a terminating (`Terminates`) candidate of a
run that PTX95 allows, whose conflicting accesses are ordered by the base causality order, is
numbered by a weak interleaving (`IsWeakInterleaving`: an event that holds a barrier wait may come
after the wait), and each read returns its sequential bytes. Barrier synchronization lies in the
base causality order, and `progress_of_terminates` excludes its cycles with program order. Such a
candidate may have no `IsInterleaving` (GPUCoreTest/FragValue.lean's `fsc_control`, B305), so
`ptx95_value` asks for `hsc`. -/
@[stratum U]
theorem ptx95_value_weak {P : Litmus} {L : Launch} (R : Run P L) (sc : R.1.E → R.1.E → Prop)
    {o : PTXOptions} (hA : (R.cand sc).Allowed o) (hT : Terminates (R.cand sc))
    (hrace : ∀ a b ℓ, (R.cand sc).Conflict a b ℓ →
      (R.cand sc).Base o.fenceProxy a b ∨ (R.cand sc).Base o.fenceProxy b a) :
    ∃ (tr : Interleaving) (e : R.1.E ≃ Fin tr.n), IsWeakInterleaving (R.cand sc) tr e ∧
      RunValues R tr e := by
  have : Finite (R.cand sc).E := R.2.1
  obtain ⟨tr, e, h⟩ := weak_value_of_laws (X := R.cand sc) (ptx95_laws hA (fun _ _ =>
    (evLabel_view P _).trans (evLabel_view P _).symm) fun _ => evLabel_generic P _)
    (fun _ _ h => .single (Or.inr (Or.inr (Or.inl h)))) hA.1
    (fun w r ℓ h => (R.1.readsFrom.1 w r ℓ h).2.2.1) (fun _ _ h => h.1) (fun _ _ h => h.1)
    (progress_of_terminates hA.1.2.2.2.2.2 hT) hrace
  exact ⟨tr, e, h, run_values R tr e h.2.2.2.2.2⟩

/-- **A run of a program with no `fence.sc` has no Fence-SC event** (for every program with
`Litmus.NoFenceSC`, launch, run, Fence-SC order and event): an event is the request of an
instruction of its thread or an exit (`step_ok`). -/
theorem run_not_fenceSC {P : Litmus} {L : Launch} (R : Run P L) (sc : R.1.E → R.1.E → Prop)
    (hP : P.NoFenceSC) (x : R.1.E) : ¬ ((R.cand sc).lab x).IsFenceSC := by
  intro hf
  obtain ⟨t, st, rep, -, -, -, hst, -⟩ := R.1.follows
  obtain ⟨a, r, y, hev, -⟩ := R.2.2.1 x
  have hf' : (evLabel P (R.1.ev x)).IsFenceSC := hf
  rw [hev] at hf'
  rcases (step_ok (hst x _ _ _ hev).1).2.2.2 with ⟨i, hi, -, rfl⟩ | ⟨-, -, rfl⟩
  · have hm := List.mem_of_getElem? hi
    have hl : P.instrs (st a (t x)).1 ∈ P.threads := by
      by_cases hk : (st a (t x)).1 < P.threads.length
      · exact instrs_mem hk
      · simp [Litmus.instrs, List.getD_eq_getElem?_getD,
          List.getElem?_eq_none (not_lt.1 hk)] at hm
    rcases i with _ | _ | _ | _ | ⟨s, sc'⟩
    · simp [request, evLabel, PTX.Label.IsFenceSC] at hf'
    · simp [request, evLabel, PTX.Label.IsFenceSC] at hf'
    · simp [request, evLabel, PTX.Label.IsFenceSC] at hf'
    · simp [request, evLabel, PTX.Label.IsFenceSC] at hf'
    · have hs : s = .sc := by simpa [request, evLabel, PTX.Label.IsFenceSC] using hf'
      subst hs
      exact absurd (hP _ hl _ hm) (by simp [Instr.scFence])
  · simp [evLabel, PTX.Label.IsFenceSC] at hf'

/-- **Race freedom orders each conflicting pair with a weak access in base causality** (R177-M2;
for every finite candidate that PTX95 allows at an option `o`, with one view and the generic
proxy, acyclic base causality, no data race, a weak access in each conflicting pair, and, under
the causality shape `rfCoFr`, each coherence edge a chain (`Relation.TransGen`) of coherence
edges between overlapping writes): a pair of two threads is not morally strong (`Cand.MS` asks
both strong), so race freedom orders it in causality order (`Cand.Cause`); and causality order is
base causality, by induction along base causality: a step of a causality path (`Cand.Step`:
observation, a from-read, or coherence under `rfCoFr`) joins two conflicting events, or, for
coherence, the links of its chain, each two conflicting writes, which program order orders
within a thread and race freedom across threads, the other way excluded by `Cand.CausalityAx`
and `Cand.Coherence`; the links are ordered from the last back. A pair of one thread is in
program order.

`hco` is this proof's restriction, not a requirement of PTX ISA 9.5 §8.9.6,
which relates overlapping writes and does not say that coherence relates only those: coherence
is transitive (`Cand.CoDef`), so it may relate writes that share no byte, as in three writes of
one thread to the bytes `[0,1)`, `[0,2)` and `[1,2)` in that order
(GPUCoreTest/FragCo.lean's `h1_old`); there the chain through the middle write meets `hco`
(its `h1_co_value`). Coherence of an interleaving's candidate (trace order on writes) meets it
when every two writes that share no byte are joined, in trace order, through writes that overlap
(GPUCoreTest/FragValue.lean's `iso_ptx95_weak`). Without `hco` the statement is false under
`rfCoFr` (a counterexample checked by hand, not formalized here): in a candidate whose coherence
orders a weak write of the byte `x` of `t0` before a weak write of the byte `y` of `t1`, followed
in `t1` by a weak read of `x` and `y` that reads `x` from `t0`'s write, that write precedes the
read in causality order (coherence, then program order), with no data race, and in base
causality neither way. -/
@[stratum U]
theorem base_of_weak {X : Cand} [Finite X.E] {o : PTXOptions} (hA : X.Allowed o)
    (hv : ∀ a b, (X.lab a).view = (X.lab b).view) (hg : ∀ a, (X.lab a).Generic)
    (hirr : ∀ a, ¬ X.Base o.fenceProxy a a) (hr : ¬ X.DataRace o.fenceProxy o.causality)
    (hw : ∀ a b ℓ, X.Conflict a b ℓ → ¬ (X.lab a).Strong ∨ ¬ (X.lab b).Strong)
    (hco : o.causality = .rfCoFr → ∀ w w', X.co w w' →
      Relation.TransGen (fun x y => X.co x y ∧ (X.lab x).Overlap (X.lab y)) w w')
    {a b : X.E} {ℓ : ℕ} (h : X.Conflict a b ℓ) :
    X.Base o.fenceProxy a b ∨ X.Base o.fenceProxy b a := by
  classical
  have hL := ptx95_laws hA hv hg
  have hpo : X.PoOrder := hA.1.2.2.2.2.2
  have hth : ∀ x y, x ≠ y → (X.lab x).SameThread (X.lab y) →
      X.Base o.fenceProxy x y ∨ X.Base o.fenceProxy y x := fun x y hne hs =>
    ((hpo.2.2.2 x y hs).resolve_left hne).imp (hL.po x y) (hL.po y x)
  have hcr : ∀ x y ℓ, X.Conflict x y ℓ → ¬ (X.lab x).SameThread (X.lab y) →
      X.Cause o.fenceProxy o.causality x y ∨ X.Cause o.fenceProxy o.causality y x :=
    fun x y ℓ hc hs => Classical.byContradiction fun hn => hr ⟨x, y, ℓ, hc,
      fun h => hn (.inl h), fun h => hn (.inr h),
      fun hm => hm.1.elim hs fun hm => (hw x y ℓ hc).elim (· hm.1) (· hm.2.1)⟩
  have hbc : ∀ x y, X.Base o.fenceProxy x y → (X.lab x).Overlap (X.lab y) →
      X.Cause o.fenceProxy o.causality x y := fun x y h ⟨ℓ, hx, hy⟩ =>
    Or.inl ⟨h, ⟨ℓ, hx, hy⟩, Or.inl ⟨hv x y, Or.inl ⟨Label.actsIn_generic _ _ hx.1 (hg x),
      Label.actsIn_generic _ _ hy.1 (hg y)⟩⟩⟩
  have hob : ∀ w r, (X.MS o.fenceProxy w r ∧ ∃ ℓ, X.rf w r ℓ) →
      w = r ∨ X.Base o.fenceProxy w r := by
    rintro w r ⟨hm, ℓ, hrf⟩
    obtain ⟨hw', -, hbw, hbr⟩ := hA.1.1 w r ℓ hrf
    by_cases hne : w = r
    · exact .inl hne
    refine .inr (hm.1.elim (fun hs => (hth w r hne hs).resolve_right fun h =>
      hL.noReadFuture r w ℓ h hrf) fun hm => ?_)
    exact ((hw w r ℓ ⟨hne, hbw, hbr, .inl hw'⟩).elim (· hm.1) (· hm.2.1)).elim
  have hobs : ∀ x y, X.ObsOrd o.fenceProxy x y → x = y ∨ X.Base o.fenceProxy x y := by
    intro x y h
    change Relation.TransGen (fun w r => X.MS o.fenceProxy w r ∧ ∃ ℓ, X.rf w r ℓ) x y at h
    induction h with
    | single h => exact hob _ _ h
    | tail _ h ih =>
      rcases ih with rfl | ih
      · exact hob _ _ h
      · exact (hob _ _ h).elim (fun e => .inr (e ▸ ih)) fun h => .inr (ih.trans h)
  have : IsTrans X.E (X.Base o.fenceProxy) := ⟨fun _ _ _ => Relation.TransGen.trans⟩
  have : Std.Irrefl (X.Base o.fenceProxy) := ⟨hirr⟩
  have hcb : ∀ b a, X.Cause o.fenceProxy o.causality a b → X.Base o.fenceProxy a b := by
    intro b
    refine (Finite.wellFounded_of_trans_of_irrefl (X.Base o.fenceProxy)).induction
      (C := fun b => ∀ a, X.Cause o.fenceProxy o.causality a b → X.Base o.fenceProxy a b) b ?_
    intro b ih a h
    rcases h with h | ⟨z, hs, hzb⟩
    · exact h.1
    have hpair : ∀ x y ℓ, X.Base o.fenceProxy y b → X.Conflict x y ℓ →
        ¬ X.Cause o.fenceProxy o.causality y x → X.Base o.fenceProxy x y :=
      fun x y ℓ hyb hc hn => by
        by_cases hs : (X.lab x).SameThread (X.lab y)
        · exact (hth x y hc.1 hs).resolve_right fun h => hn (hbc y x h ⟨ℓ, hc.2.2.1, hc.2.1⟩)
        · exact ih y hyb x ((hcr x y ℓ hc hs).resolve_right hn)
    have hlink : ∀ x y, X.co x y → (X.lab x).Overlap (X.lab y) → X.Base o.fenceProxy y b →
        X.Base o.fenceProxy x y := fun x y hc ⟨ℓ, hbx, hby⟩ hyb => by
      obtain ⟨hwx, hwy⟩ := hA.1.2.2.1 x y hc
      have hne : x ≠ y := fun h => by subst h; exact hA.2.1.1 _ hc
      exact hpair x y ℓ hyb ⟨hne, hbx, hby, .inl hwx⟩ fun h =>
        hA.2.1.1 x (hA.2.1.2.1 x y x hc (hA.2.2.1 y x hwy hwx ⟨ℓ, hby, hbx⟩ h))
    have hchain : ∀ {c}, Relation.TransGen (fun x y => X.co x y ∧ (X.lab x).Overlap (X.lab y))
        a c → X.Base o.fenceProxy c b → X.Base o.fenceProxy a c := by
      intro c hac
      induction hac with
      | single h => exact hlink _ _ h.1 h.2
      | tail _ h ih' => exact fun hcb' =>
          (ih' ((hlink _ _ h.1 h.2 hcb').trans hcb')).trans (hlink _ _ h.1 h.2 hcb')
    have haz : a = z ∨ X.Base o.fenceProxy a z := by
      rcases hs with hs | ⟨hne, ℓ, hrb⟩ | ⟨hcs, hc⟩
      · exact hobs a z hs
      · have hba : (X.lab a).Byte ℓ := hrb.2.2.elim
          (fun ⟨w', hrf, _⟩ => (hA.1.1 w' a ℓ hrf).2.2.2) fun h => h.2.1
        exact .inr (hpair a z ℓ hzb.1 ⟨hne, hba, hrb.2.1, .inr hrb.1⟩ fun h =>
          hA.2.2.2.2.2.2.1.2 z a ℓ h hrb)
      · exact .inr (hchain (hco hcs a z hc) hzb.1)
    rcases haz with rfl | haz
    exacts [hzb.1, haz.trans hzb.1]
  by_cases hs : (X.lab a).SameThread (X.lab b)
  · exact hth a b h.1 hs
  · exact (hcr a b ℓ h hs).imp (hcb b a) (hcb a b)

/-- No instruction's request is labelled an exit (for every program, thread, instructions,
position, registers, instruction and reply). -/
theorem request_kind_ne_exit (P : Litmus) (a : ℕ) (is : List Instr) (pc : ℕ)
    (regs : ℕ → List UInt8) (i : Instr) (y : Option (List UInt8)) :
    (evLabel P (.step a (request is pc regs i) y)).kind ≠ .exit := by
  cases i <;> simp [request, evLabel]

/-- **No event of a run is after an exit in program order** (for every program, launch, run,
Fence-SC order and event labelled an exit): an exit is the step at the position past the last
instruction (`step_ok`: an instruction's request is no exit, `request_kind_ne_exit`), a thread's
position counts its steps, and a step past that position faults. -/
theorem run_exit_last {P : Litmus} {L : Launch} (R : Run P L) (sc : R.1.E → R.1.E → Prop)
    {a b : R.1.E} (ha : ((R.cand sc).lab a).kind = .exit) : ¬ R.1.po a b := by
  intro hab
  obtain ⟨t, st, rep, h0, hfr, ⟨-, ho⟩, hst, -, hpo, -⟩ := R.1.follows
  obtain ⟨c, hca, hcb⟩ := hpo a b hab
  obtain ⟨c1, ra, ya, hea, -⟩ := R.2.2.1 a
  obtain ⟨c2, rb, yb, heb, -⟩ := R.2.2.1 b
  have h1 : c1 = c := by rw [hea] at hca; exact Option.some_inj.mp hca
  have h2 : c2 = c := by rw [heb] at hcb; exact Option.some_inj.mp hcb
  rw [h1] at hea
  rw [h2] at heb
  have hnext : ∀ n, st c (n + 1) = st c n ∨
      ((st c (n + 1)).1 = (st c n).1 ∧ (st c (n + 1)).2.1 = (st c n).2.1 + 1) := by
    intro n
    by_cases hx : ∃ e, (R.1.ev e).agent? = some c ∧ t e = n
    · obtain ⟨e, hae, rfl⟩ := hx
      obtain ⟨c', r', y', he', -⟩ := R.2.2.1 e
      have : c' = c := by rw [he'] at hae; exact Option.some_inj.mp hae
      rw [this] at he'
      obtain ⟨h1, h2, -⟩ := step_ok (hst e c r' y' he').1
      exact .inr ⟨h1, h2⟩
    · exact .inl (hfr c n fun e ha h => hx ⟨e, ha, h⟩).1
  have hthr : ∀ n, (st c n).1 = c := by
    intro n
    induction n with
    | zero => rw [(h0 c).1]; rfl
    | succ n ih =>
      rcases hnext n with h | ⟨h, -⟩
      · rw [h, ih]
      · rw [h, ih]
  have hmono : ∀ n m, n ≤ m → (st c n).2.1 ≤ (st c m).2.1 := by
    intro n m hnm
    induction hnm with
    | refl => exact le_rfl
    | step _ ih =>
      rename_i m _
      rcases hnext m with h | ⟨-, h⟩
      · rw [h]; exact ih
      · rw [h]; omega
  obtain ⟨-, hia, -, hka⟩ := step_ok (hst a c ra ya hea).1
  obtain ⟨-, -, -, hkb⟩ := step_ok (hst b c rb yb heb).1
  rw [hthr] at hka hkb
  have hpa : (st c (t a)).2.1 = (P.instrs c).length := by
    rcases hka with ⟨i, -, -, hr⟩ | ⟨-, h, -⟩
    · have ha' : (evLabel P (R.1.ev a)).kind = .exit := ha
      rw [hea, hr] at ha'
      exact absurd ha' (request_kind_ne_exit P c _ _ _ i ya)
    · exact h
  have hge := hmono (t a + 1) (t b) ((ho a b c hca hcb).1 hab)
  rcases hkb with ⟨i, hi, -⟩ | ⟨-, h, -⟩
  · have := (List.getElem?_eq_some_iff.mp hi).1
    omega
  · omega

/-- **A terminating candidate of a run with no barrier arrive has no barrier wait** (for every
program, launch, run, Fence-SC order and well-formed candidate that `Terminates`): a wait's own
thread does not arrive, so the wait is held (`Cand.BarHold`) by that thread's exit, which follows
it in program order (`run_exit_last`), a cycle of `Cand.PreservedRfBar` through the wait, or, with
no exit, by the wait itself. -/
@[stratum U]
theorem run_no_wait {P : Litmus} {L : Launch} (R : Run P L) (sc : R.1.E → R.1.E → Prop)
    (hwf : (R.cand sc).WellFormed) (hT : Terminates (R.cand sc))
    (hnb : ∀ a, ((R.cand sc).lab a).kind ≠ .barArrive) (w : R.1.E) :
    ((R.cand sc).lab w).kind ≠ .barWait := by
  intro hw
  have hu : (R.cand sc).Unarrived ((R.cand sc).lab w).tid w := fun ⟨a, ha, _⟩ => hnb a ha
  have hcyc := (Replay.forall_reached_iff.1 hT).2
  by_cases hx : ∃ y, ((R.cand sc).lab y).tid = ((R.cand sc).lab w).tid ∧
      ((R.cand sc).lab y).kind = .exit
  · obtain ⟨y, hy, hk⟩ := hx
    have hhold : (R.cand sc).BarHold y w := ⟨hw, w, ⟨⟨rfl, rfl⟩, rfl⟩, hu, .inl ⟨hk, hy⟩⟩
    rcases hwf.2.2.2.2.2.2.2.2 w y hy.symm with rfl | h | h
    · rw [hk] at hw; exact nomatch hw
    · exact hcyc w (.tail (.single (.inl ⟨h, .inl (not_plain_of_kind hw (by decide)
        (by decide))⟩)) (.inr (.inr (.inl (.inr hhold)))))
    · exact run_exit_last R sc hk h
  · exact hcyc w (.single (.inr (.inr (.inl (.inr ⟨hw, w, ⟨⟨rfl, rfl⟩, rfl⟩, hu,
      .inr ⟨rfl, fun y hy hk => hx ⟨y, hy, hk⟩⟩⟩)))))

end

end GPUCore.Frag
