module

public import GPUCore.Contract
public import GPUCore.PTXOptions
public import GPUCore.Registry.NVIDIA
public import GPUCore.Replay
public import Mathlib.Data.Finset.Dedup

/-!
# The PTX 9.5 contract `PTX95`

LANES.md A8 and REDESIGN.md 4.1 and 4.6: the memory consistency model of PTX ISA 9.5 chapter 8 as a
`Contract` over the candidates of a PTX program, for every `PTXOptions`.

* `PTX.Label` and `PTX.Cand`: the labels of PTX events and the candidates, with program order,
  reads-from per byte, coherence, the Fence-SC order and two dependency relations, syntactic and
  semantic. `PTX.Prog`, `PTX.SpaceObs` and `PTX.ptxSpace`: a program's candidates per launch, the
  observations chapter 8 does not give, and the `ExecSpace` they make. `PTXVocab`: the law
  vocabulary.
* The relations of §8.7-8.9: moral strength `PTX.Cand.MS`, observation order `PTX.Cand.ObsOrd`,
  release and acquire patterns, synchronizes-with `PTX.Cand.SW` (with `PTX.Cand.BarSW`,
  R-BAR-PHASE), base causality `PTX.Cand.Base`, proxy-preserved base causality `PTX.Cand.PPBase`
  (R-SAMEADDR) and causality `PTX.Cand.Cause` (R-CAUSALITY-SHAPE).
* The clauses of §8.7.2-8.10, each a `@[clause]` with its registry entries
  (GPUCore/Registry/NVIDIA.lean, GPUCore/Registry/Readings.lean), and `PTX.Cand.Allowed o`.
* `PTX95 P O o`, its laws (`Contract.Holds`, for every `Law`), its `Provides` lemmas,
  `PTX95.survivorsRaw` and `PTX95Raw` with `PTX95Raw.applies_of_raw`. Its order is causality
  order among reached events (`PTX.Cand.RCause`), whose edges relate reached
  events (`PTX.Cand.RCause.reached`, `PTX95.ord_path_reached`, `PTX95.ord_path_mem_reached`;
  audit 116 H2); the clauses read the candidate. Its applicability `PTX.NoMixedRace` excludes
  the contract's own mixed-size races (`PTX.Cand.RMixedRace`; `PTX95.applies_iff`,
  `PTX95.not_mixedSizeRace_of_applies`, `PTX95Raw.not_mixedSizeRace_of_applies`).
* `PTX.SizeCert` and `applies_of_sizeCert` (REDESIGN.md 4.1): applicability without any axiom,
  for transitive program order (`PTX.Cand.RfFree.restrict`), asked at the one
  launch by `applies_of_sizeCert_at`; `applies_of_singleGranule` needs no order
  premise; `PTX.SizeCert.not_mixedRace` excludes the raw mixed-size races without it.
  `PTX.SizeCert.of_singleGranule` (BUGS.md B120): a program each of whose memory events accesses
  one whole granule of one region (`PTX.Prog.SingleGranule`) has a size certificate.
* Serial read-modify-writes, for every candidate: `PTX.Cand.rmwSerial_after` (the
  later of a serial pair reads every shared byte from a write that does not precede the earlier
  in coherence, so not from the initial value), `PTX.Cand.rmw_init` (the two do not both read the
  initial value of a byte) and `PTX.Cand.rmwSerial_source` (under the clauses of an option, the
  later reads from the earlier, from a write after it, or from a write racing with it).
* The option order (REDESIGN.md 4.6): `PTXOptions.Le` and its `PartialOrder`, `PTX95.anti`,
  `PTX95.race_anti`, `PTX95.mixed_anti`, `PTXOptions.bot` and `PTXOptions.tops`; `HangCert`
  and `HangsAtTops`, a hang at every member of `PTXOptions.tops` by one launch and one execution
  (REDESIGN.md 6.4), with `HangCert.hangs` and `HangsAtTops.hangs`.
* T-SC (REDESIGN.md 4.2) is in GPUCore/PTXLaws.lean, moved there unchanged at round 117 (this
  module's size bound, before audit 116 H1): `PTX.Interleaving`, an interleaving of labelled
  events, its candidate `PTX.Interleaving.toCand` (reads-from the last write per byte, coherence
  and the Fence-SC order from trace order), `PTX.tsc_ptx95` (a race-free valid interleaving
  satisfies the clauses of every option) and `PTX95.tsc` at the contract.

Readings and departures, each printed on its declaration:

* A label's CTA and cluster ids name a CTA and a cluster of its GPU, so scope inclusion, barrier
  synchronization and the same-CTA case of §8.9.5 compare the GPU too (`PTX.Label.SameCta`,
  `PTX.Label.SameCluster`; audit GPU-06), and a thread is its GPU, cluster, CTA and number
  (`PTX.Label.tid`, `PTX.Label.SameThread`): moral strength and the program order of an
  interleaving compare it, not the bare number. A label names no grid, so two
  grids on one GPU that reuse a CTA id are not told apart. The agents of `PTX.ptxSpace`, and the
  threads its `SpaceObs` speaks of, are qualified threads too (before, bare thread
  numbers, so that threads of two CTAs with one number were one agent), and an agent is done when
  one of its exits follows all its other events in program order.
* A candidate gives its dependency relations, coherence and Fence-SC order; no thread semantics
  produces them (the semantics of PTX instructions is not transcribed). A candidate gives the
  view of each access too (`PTX.Label.view`, R-SAMEADDR): nothing derives views, and so aliases,
  from instructions and their mappings.
* §8.2.6's initial write W0 is not an event of a candidate (R-INIT-WRITE): a read of a byte
  with no reads-from source for it reads W0 (`PTX.Cand.ReadsInit`), and W0 precedes in coherence
  every write of the byte. `PTX.Cand.ReadsBefore` says once what reading a byte from before a
  write in coherence means, initial reads included, and every clause that constrains such a read
  is stated through it: from-reads `FR` (so communication order, SC per location and causality
  order see initial reads), `Atomicity`, `RmwAtomicity`, `RmwSerial` and `CausalityAx`
 . An explicit initial event would change every candidate; reads-from,
  observation order and the No-Thin-Air clauses need none, since W0 has no reads-from or
  dependency into it and no release semantics.
* §8.7.2's "performed completely before A2 is initiated" is read on a candidate (R-RMW-SERIAL,
  `PTX.Cand.RmwSerial`): coherence orders the two read-modify-writes, the later reads none of the
  earlier's bytes from a write before the earlier or from the initial value, and the earlier
  reads nothing from the later or from a write after it in coherence.
* Proxy-preserved base causality relates memory operations only (§8.9.5), so causality order
  relates no fence: Fence-SC over full causality (`FenceSCBase.full`) relates no pair of fences
  (`PTX.Cand.fenceSCAx_cause`), and over base causality (`FenceSCBase.base`, R-FENCE-SC-BASE) it
  does.
* `scOrderFix = some true` imposes the original SC-order axioms of §8.9.3: no text of the repair
  of Sprokholt et al. is pinned. The Fence-SC order contributes to synchronizes-with for every
  option, and `scOrderFix` decides only whether §8.9.3's axioms constrain it; REDESIGN.md 4.6 has
  `none` omit the order's contribution to `ord` too, and with that contribution `none ≤ some b`
  would not give `PTX95.anti`, since §8.9.6 forbids coherence between racing writes, a clause
  that more `ord` edges weaken.
* The fields `fenceProxy` and `causality` add `ord` or `exempt` edges, which the §8.9.6 clause
  above makes anti-monotone, so the order relates only equal values of them; `PTXOptions.bot` is
  least only among the options with its `fenceProxy` and `causality`.
* `chain ep` (audit GPU-01) says that a base causality path over any addresses whose ends meet the
  endpoint rule `ep` (`PTX.Endpoint`: at the same address, generic proxy or same proxy and CTA;
  or aliases with an alias proxy fence on the path) is causality order; `PTX95.provides_chain`
  provides it at every endpoint rule, for every program and option, and `PTX95.d1Laws_iff`
  reduces D1's laws to `ordAcyclic`. §8.9.5's alias case is the rule `alias`: a
  label's bytes are physical and its view (`PTX.Label.view`) is the mapping it reaches them
  through, and `PTX.Proxy.alias` is the proxy of `fence.proxy.alias`. `PTX95.stepMeaning` gives
  the edge step `barPhase` a meaning (B149). `PTX95.d1Laws_ofTraces` gives D1's laws for every
  program of valid interleavings (`Prog.ofTraces`), not for weak candidates. A program's
  candidates are given, not generated by a thread semantics (`PTX.Prog`, open).
* `PTX95.lawSound` (audit GPU-03): `PTX95`'s `ordAcyclic` is `Contract.OrdAcyclic` of its order,
  so `Provides.ordAcyclic_sound` applies to it.
* Laws that the transcription does not model hold of no execution (the edge kinds other than
  `barPhase`, `ntaExit`, `memFair`); `ordAcyclic` is not a clause, and
  `PTX95.not_provides_ordAcyclic` (BUGS.md B120) shows it is not provided: `PTX.Cand` admits a
  thread that waits at a barrier before its own arrive, and the candidate `PTX.barCycle` of
  that shape satisfies the clauses at every option while its causality order has a cycle.
  `PTX95.provides_ordAcyclic` provides it for a program whose candidates are all candidates of
  valid interleavings (`PTX.Interleaving.ordAcyclic`): causality order then follows trace order.
* `tsc_ptx95` (GPUCore/PTXLaws.lean) is over `PTX.Interleaving`, not over the traces of
  GPUCore/SC.lean, which carry no PTX labels; a valid interleaving has its dependencies and
  barrier synchronization in trace order.
* GPUCore/PTXLaws.lean holds `PTX95.provides_ordAcyclic`, `PTX95.not_provides_ordAcyclic`, D1's
  laws (`PTX95.d1Laws_iff`, `PTX95.d1Laws`, `Prog.ofTraces`, `PTX95.d1Laws_ofTraces`,
  `PTX95.not_d1Laws`) and the replayed executions of `ptxSpace` (`ptxSpace_reached_of_admissible`,
  `HangCert.reached`), moved there at round 115 (2ca67d36; this module's size bound), the
  theorems of audit 114 H2 and M2 about admission (`ptxSpace_not_admissible_of_cycle`,
  `SpaceObs.AdmitsReplayed`, `SpaceObs.ReplaysBar`), and `PTX.barCycle` with its lemmas, moved
  there unchanged at round 116 (this module's size bound, before audit 115 H1).
* Imports: a module that imports `GPUCore.PTX95` and not `GPUCore.PTXLaws` does not
  see the declarations moved to GPUCore/PTXLaws.lean. The 17 of round 115 are
  `PTX95.provides_ordAcyclic`, `PTX95.not_provides_ordAcyclic`, `PTX95.d1Laws_iff`,
  `PTX95.d1Laws`, `PTX.Prog.ofTraces`, `PTX95.d1Laws_ofTraces`, `PTX95.not_d1Laws`,
  `PTX.ptxSpace_reached_of_admissible`, `PTX.SpaceObs.RawCounted`,
  `PTX.SpaceObs.RawCounted.countedSteps_eq_top`, `PTX.SpaceObs.card_le_countedSteps_of_replayed`,
  `PTX.SpaceObs.rawCounted_of_reached`, `PTX.Cand.PoRf`, `PTX.Cand.PoRf.exists_numbering`,
  `PTX.Interleaving.reached_poRf`, `HangCert.reached` and `HangCert.reached_hw`; the 8 of shift
  116 are `PTX.barCycleKind`, `PTX.barCycle`, `PTX.barCycle_not_isWrite`, `PTX.barCycle_not_rmw`,
  `PTX.barCycle_not_fenceSC`, `PTX.barCycle_isMem`, `PTX.barCycle_allowed` and
  `PTX.barCycle_cause`; the 18 of round 117 are T-SC's: `PTX.Interleaving`,
  `PTX.Interleaving.LastWrite`, `PTX.Interleaving.toCand`, `PTX.Interleaving.Valid`,
  `PTX.Interleaving.lt_of_transGen`, `PTX.Interleaving.exists_lastWrite`,
  `PTX.Interleaving.readsBefore_le`, `PTX.Interleaving.fr_lt`, `PTX.Interleaving.obsOrd_lt`,
  `PTX.Interleaving.sw_lt`, `PTX.Interleaving.base_lt`, `PTX.Interleaving.cause_lt`,
  `PTX.Interleaving.ordAcyclic`, `PTX.Interleaving.noThinAir`, `PTX.Interleaving.reached`,
  `PTX.Interleaving.reached_of_noWait`, `PTX.tsc_ptx95` and `PTX95.tsc`. Import
  `GPUCore.PTXLaws` for them.
-/

@[expose] public section

namespace GPUCore

namespace PTX

/-- The scopes of PTX ISA 9.5 §8.5: CTA, cluster, GPU and system. -/
inductive Scope where
  /-- `.cta`. -/
  | cta
  /-- `.cluster`. -/
  | cluster
  /-- `.gpu`. -/
  | gpu
  /-- `.sys`. -/
  | sys
  deriving Repr, DecidableEq

/-- The memory-order qualifier of an event (PTX ISA 9.5 §8.4): weak, `.relaxed`, `.acquire`,
`.release`, `.acq_rel`, and the `.sc` of `fence.sc`. -/
inductive Sem where
  /-- A weak operation (no qualifier). -/
  | weak
  /-- `.relaxed`. -/
  | relaxed
  /-- `.acquire`. -/
  | acquire
  /-- `.release`. -/
  | release
  /-- `.acq_rel`. -/
  | acqRel
  /-- `.sc`. -/
  | sc
  deriving Repr, DecidableEq

/-- The proxies of PTX ISA 9.5 §8.6 that a candidate distinguishes: the generic proxy, the async,
texture, surface and constant proxies, and the alias proxy of `fence.proxy.alias` (§8.9.5). -/
inductive Proxy where
  /-- The generic proxy. -/
  | generic
  /-- The async proxy. -/
  | async
  /-- The texture proxy. -/
  | texture
  /-- The surface proxy. -/
  | surface
  /-- The constant proxy. -/
  | constant
  /-- The alias proxy, which `fence.proxy.alias` names (`Label.IsAliasFence`). -/
  | alias
  deriving Repr, DecidableEq

/-- The kinds of event of a PTX candidate: a read, a write, a read-modify-write, a fence, the arrive
and the wait of a CTA barrier (R-BAR-PHASE: `bar.sync` and `bar.red` are an arrive followed in
program order by a wait, and `bar.arrive` is an arrive), and a thread's exit. -/
inductive Kind where
  /-- A read. -/
  | read
  /-- A write. -/
  | write
  /-- A read-modify-write (an atomic operation). -/
  | rmw
  /-- A fence. -/
  | fence
  /-- The arrive of a CTA barrier. -/
  | barArrive
  /-- The wait of a CTA barrier. -/
  | barWait
  /-- A thread's exit. -/
  | exit
  deriving Repr, DecidableEq

/-- The label of an event of a PTX candidate: its kind, memory-order qualifier and scope; its
thread and that thread's CTA, cluster and GPU; the proxy it names, `none` when it names none; its
first physical byte and number of bytes (memory operations only); its barrier and phase (barrier
events only); the kind of memory it accesses; and the view through which it accesses it. -/
structure Label where
  /-- The kind of event. -/
  kind : Kind
  /-- The memory-order qualifier. -/
  sem : Sem
  /-- The scope. -/
  scope : Scope
  /-- The thread. -/
  thread : ℕ
  /-- The CTA of the thread. -/
  cta : ℕ
  /-- The cluster of the thread. -/
  cluster : ℕ
  /-- The GPU of the thread. -/
  gpu : ℕ
  /-- The proxy the instruction names; `none` when it names none. -/
  proxy : Option Proxy
  /-- The first byte accessed. -/
  addr : ℕ
  /-- The number of bytes accessed. -/
  size : ℕ
  /-- The barrier of a barrier event. -/
  bar : ℕ
  /-- The phase of a barrier event. -/
  phase : ℕ
  /-- The kind of memory accessed. -/
  mem : MemKind
  /-- The view, the virtual mapping through which a memory operation reaches its bytes (PTX ISA
  9.5 §8.9.5's aliases): `addr` and `size` are physical, and two operations that
  overlap through one view are performed to the same address, through two views are aliases
  (`Label.Alias`). `0` by default: labels of one view have no aliases. -/
  view : ℕ := 0
  deriving Repr, DecidableEq

namespace Label

/-- `l` reads memory: it is a read or a read-modify-write. -/
def IsRead (l : Label) : Prop := l.kind = .read ∨ l.kind = .rmw

/-- `l` writes memory: it is a write or a read-modify-write. -/
def IsWrite (l : Label) : Prop := l.kind = .write ∨ l.kind = .rmw

/-- `l` is a memory operation: it reads or writes memory. -/
def IsMem (l : Label) : Prop := l.IsRead ∨ l.IsWrite

/-- `l` is a `fence.sc`. -/
def IsFenceSC (l : Label) : Prop := l.kind = .fence ∧ l.sem = .sc

/-- `l` is strong (PTX ISA 9.5 §8.4): it is not weak. -/
def Strong (l : Label) : Prop := l.sem ≠ .weak

/-- `l` is a device-scope atomic access, a reading (R107-M2, B154): it is strong (`Strong`, PTX ISA
9.5 §8.4's morally strong accesses, the atomics of CUDA's `cuda::atomic`) and its scope includes
the GPU (`.gpu` or `.sys`), as CUDA's device-scope `memory_order_relaxed` atomics compile to
`.relaxed.gpu` accesses. The same-block rule of `CudaMemFair` asks such a store and such reads
(`ptxSpace`'s `evStores` and `evAwaits`): a weak or CTA-scope write is not one (B154). -/
def DeviceAtomic (l : Label) : Prop := l.Strong ∧ (l.scope = .gpu ∨ l.scope = .sys)

/-- `l` has release semantics: `.release`, `.acq_rel` or `.sc`. -/
def Releasing (l : Label) : Prop := l.sem = .release ∨ l.sem = .acqRel ∨ l.sem = .sc

/-- `l` has acquire semantics: `.acquire`, `.acq_rel` or `.sc`. -/
def Acquiring (l : Label) : Prop := l.sem = .acquire ∨ l.sem = .acqRel ∨ l.sem = .sc

/-- `l.Byte ℓ`: `l` is a memory operation that accesses the physical byte `ℓ`. -/
def Byte (l : Label) (ℓ : ℕ) : Prop := l.IsMem ∧ l.addr ≤ ℓ ∧ ℓ < l.addr + l.size

/-- `l` and `l'` overlap: some byte is accessed by both. -/
def Overlap (l l' : Label) : Prop := ∃ ℓ, l.Byte ℓ ∧ l'.Byte ℓ

/-- `l` and `l'` are aliases (PTX ISA 9.5 §8.9.5): they overlap, so access one
memory location, through two views (`Label.view`), so at two virtual addresses. -/
def Alias (l l' : Label) : Prop := l.Overlap l' ∧ l.view ≠ l'.view

/-- `l` and `l'` have the same first byte and number of bytes. -/
def SameBytes (l l' : Label) : Prop := l.addr = l'.addr ∧ l.size = l'.size

/-- The threads of `l` and `l'` are of one cluster: the same GPU and cluster id. A cluster id
names a cluster of its GPU, so two GPUs may reuse it (audit GPU-06). -/
def SameCluster (l l' : Label) : Prop := l.gpu = l'.gpu ∧ l.cluster = l'.cluster

/-- The threads of `l` and `l'` are of one CTA: the same GPU, cluster id and CTA id. A CTA id names
a CTA of its GPU, so two GPUs may reuse it (audit GPU-06). -/
def SameCta (l l' : Label) : Prop := l.SameCluster l' ∧ l.cta = l'.cta

/-- The thread of `l`, qualified: its GPU, cluster id, CTA id and thread number. Audit 103 F5
(audit GPU-06): round 103 compared the bare thread numbers, so two GPUs' threads with one number
were one thread for moral strength and program order. A thread number is read as naming a thread
of its CTA (as `threadIdx` does) or of its GPU; under either numbering the qualified thread tells
two threads apart, and where numbers are unique on a GPU it is the thread number and GPU. Thread
identity is qualified rather than required unique by `Cand.WellFormed`: a uniqueness clause would
make a candidate that reuses a number inconsistent, so its race would go unseen. -/
def tid (l : Label) : ℕ × ℕ × ℕ × ℕ := (l.gpu, l.cluster, l.cta, l.thread)

/-- `l` and `l'` are of one thread: the same GPU, cluster id, CTA id and thread number
(`Label.tid`). -/
def SameThread (l l' : Label) : Prop := l.tid = l'.tid

instance (l l' : Label) : Decidable (l.SameThread l') := inferInstanceAs (Decidable (_ = _))

/-- The scope of `l` includes the thread of `l'`: the same CTA (`SameCta`), cluster
(`SameCluster`) or GPU, as the scope of `l` says, or any thread at system scope. Audit GPU-06:
round 102 compared the CTA or cluster id alone, so a CTA-scope operation of one GPU included the
threads of another GPU's CTA with the same id. -/
def Includes (l l' : Label) : Prop :=
  match l.scope with
  | .cta => l.SameCta l'
  | .cluster => l.SameCluster l'
  | .gpu => l.gpu = l'.gpu
  | .sys => True

/-- The proxy `l` acts in when a fence that names none is read by `fp` (`FenceProxy`): the proxy it
names; for a fence that names none, the generic proxy under `FenceProxy.generic` and none under
`FenceProxy.notGeneric`; and for any other event that names none, the generic proxy. -/
def actsIn (fp : FenceProxy) (l : Label) : Option Proxy :=
  match l.proxy, l.kind, fp with
  | some p, _, _ => some p
  | none, .fence, .notGeneric => none
  | none, _, _ => some .generic

/-- `l` is an alias proxy fence, `fence.proxy.alias` (PTX ISA 9.5 §8.9.5): a fence
that names the alias proxy. -/
def IsAliasFence (l : Label) : Prop := l.kind = .fence ∧ l.proxy = some .alias

end Label

/-- The dependency relations of a candidate: syntactic (Dat3M) and semantic (the PTX text). -/
inductive Dep where
  /-- The syntactic dependency relation. -/
  | syn
  /-- The semantic dependency relation. -/
  | sem
  deriving Repr, DecidableEq

/-- A PTX candidate execution: its events and their labels; program order; reads-from per byte
(`rf w r ℓ`: `r` reads the byte `ℓ` from `w`); coherence order; the Fence-SC order; and the
syntactic and semantic dependency relations, which no thread semantics produces here. -/
structure Cand where
  /-- The events. -/
  E : Type
  /-- The label of each event. -/
  lab : E → Label
  /-- Program order. -/
  po : E → E → Prop
  /-- Reads-from per byte. -/
  rf : E → E → ℕ → Prop
  /-- Coherence order. -/
  co : E → E → Prop
  /-- The Fence-SC order. -/
  sc : E → E → Prop
  /-- The syntactic dependency relation. -/
  dep : E → E → Prop
  /-- The semantic dependency relation. -/
  sdep : E → E → Prop

namespace Cand

variable (X : Cand)

/-- The dependency relation `d` of `X`. -/
def deps : Dep → X.E → X.E → Prop
  | .syn => X.dep
  | .sem => X.sdep

/-- Moral strength (PTX ISA 9.5 §8.7) under the fence proxy reading `fp`: `a` and `b` are of one
thread (`Label.SameThread`: the same GPU, cluster, CTA and thread number), or both
are strong and the scope of each includes the other's thread; both act in the same proxy; and if
both are memory operations, they overlap completely. -/
def MS (fp : FenceProxy) (a b : X.E) : Prop :=
  ((X.lab a).SameThread (X.lab b) ∨
    ((X.lab a).Strong ∧ (X.lab b).Strong ∧ (X.lab a).Includes (X.lab b) ∧
      (X.lab b).Includes (X.lab a))) ∧
  (X.lab a).actsIn fp ≠ none ∧ (X.lab a).actsIn fp = (X.lab b).actsIn fp ∧
  ((X.lab a).IsMem → (X.lab b).IsMem → (X.lab a).SameBytes (X.lab b))

/-- Observation order (PTX ISA 9.5 §8.9.2): the transitive closure of a read reading, from a
morally strong write, some byte. Its intermediate events read and write, so they are
read-modify-writes once reads-from is well formed (`Cand.WellFormed`). -/
def ObsOrd (fp : FenceProxy) : X.E → X.E → Prop :=
  Relation.TransGen fun w r => X.MS fp w r ∧ ∃ ℓ, X.rf w r ℓ

/-- **R-INIT-WRITE**, a read of the initial value (PTX ISA 9.5 §8.2.6): `r` reads the byte `ℓ`
and has no reads-from source for it, so it reads the hypothetical initial write W0 of `ℓ`, which
a candidate does not represent. -/
@[clause Registry.r_init_write]
def ReadsInit (r : X.E) (ℓ : ℕ) : Prop := (X.lab r).IsRead ∧ (X.lab r).Byte ℓ ∧ ∀ w, ¬ X.rf w r ℓ

/-- `r` reads the byte `ℓ` of the write `w` from before `w` in coherence: `w` writes `ℓ`, and `r`
reads `ℓ` from a write that precedes `w` in coherence, or from the initial value (`ReadsInit`),
which precedes every write of `ℓ` in coherence (R-INIT-WRITE). `FR`, `Atomicity`,
`RmwAtomicity`, `RmwSerial` and `CausalityAx` are stated through it. -/
def ReadsBefore (r w : X.E) (ℓ : ℕ) : Prop :=
  (X.lab w).IsWrite ∧ (X.lab w).Byte ℓ ∧ ((∃ w', X.rf w' r ℓ ∧ X.co w' w) ∨ X.ReadsInit r ℓ)

/-- From-reads: `r` is not `w` and reads a byte of the write `w` from before `w` in coherence
(`ReadsBefore`): from a write that precedes `w` in coherence, or from the initial value. -/
def FR (r w : X.E) : Prop := r ≠ w ∧ ∃ ℓ, X.ReadsBefore r w ℓ

/-- A release pattern from `x` to the strong write `w` (PTX ISA 9.5 §8.8): `x` has release
semantics, and `x` is `w`, or `x` precedes `w` in program order and is a fence or a memory
operation on the bytes of `w`. -/
def RelPat (x w : X.E) : Prop :=
  (X.lab w).IsWrite ∧ (X.lab w).Strong ∧ (X.lab x).Releasing ∧
    (x = w ∨ (X.po x w ∧ ((X.lab x).kind = .fence ∨
      ((X.lab x).IsMem ∧ (X.lab x).SameBytes (X.lab w)))))

/-- An acquire pattern from the strong read `r` to `y` (PTX ISA 9.5 §8.8): `y` has acquire
semantics, and `y` is `r`, or `r` precedes `y` in program order and `y` is a fence or a memory
operation on the bytes of `r`. -/
def AcqPat (r y : X.E) : Prop :=
  (X.lab r).IsRead ∧ (X.lab r).Strong ∧ (X.lab y).Acquiring ∧
    (y = r ∨ (X.po r y ∧ ((X.lab y).kind = .fence ∨
      ((X.lab y).IsMem ∧ (X.lab y).SameBytes (X.lab r)))))

/-- **R-BAR-PHASE** (PTX ISA 9.5 §8.9.4): the arrive `a` synchronizes with the wait `b` of the same
barrier, phase and CTA (`Label.SameCta`: the same GPU, cluster and CTA id; audit GPU-06). -/
@[clause Registry.r_bar_phase]
def BarSW (a b : X.E) : Prop :=
  (X.lab a).kind = .barArrive ∧ (X.lab b).kind = .barWait ∧ (X.lab a).bar = (X.lab b).bar ∧
    (X.lab a).phase = (X.lab b).phase ∧ (X.lab a).SameCta (X.lab b)

/-- Synchronizes-with (PTX ISA 9.5 §8.9.4) under `fp`: two `fence.sc` ordered by the Fence-SC
order, a barrier arrive and wait (`BarSW`), or a release pattern from `a` whose write precedes in
observation order a read of an acquire pattern to `b`, with `a` and `b` morally strong. -/
def SW (fp : FenceProxy) (a b : X.E) : Prop :=
  ((X.lab a).IsFenceSC ∧ (X.lab b).IsFenceSC ∧ X.sc a b) ∨ X.BarSW a b ∨
    ∃ w r, X.RelPat a w ∧ X.AcqPat r b ∧ X.ObsOrd fp w r ∧ X.MS fp a b

/-- Base causality order (PTX ISA 9.5 §8.9.5) under `fp`: the transitive closure of program order
and synchronizes-with. -/
def Base (fp : FenceProxy) : X.E → X.E → Prop :=
  Relation.TransGen fun a b => X.po a b ∨ X.SW fp a b

/-- An alias proxy fence lies on a base causality path from `a` to `b` under `fp` (PTX ISA 9.5
§8.9.5): some `fence.proxy.alias` (`Label.IsAliasFence`) follows `a` and precedes
`b` in base causality. -/
def AliasFenced (fp : FenceProxy) (a b : X.E) : Prop :=
  ∃ f, (X.lab f).IsAliasFence ∧ X.Base fp a f ∧ X.Base fp f b

/-- **R-SAMEADDR**, proxy-preserved base causality order (PTX ISA 9.5 §8.9.5) under `fp`: `a`
precedes `b` in base causality, they overlap (physical bytes, `Label.Overlap`), and either they
are performed to the same address (one view, `Label.view`) and both act in the generic proxy or
both act in the same proxy and are of the same CTA (`Label.SameCta`; audit GPU-06), or they are
aliases (two views, `Label.Alias`) and an alias proxy fence lies on a base causality path from
`a` to `b` (`AliasFenced`). On events of one view the alias case relates nothing
and the rest is round 111's relation (`Cand.ppBase_sameView_iff`). -/
@[clause Registry.r_sameaddr]
def PPBase (fp : FenceProxy) (a b : X.E) : Prop :=
  X.Base fp a b ∧ (X.lab a).Overlap (X.lab b) ∧
    (((X.lab a).view = (X.lab b).view ∧
        (((X.lab a).actsIn fp = some .generic ∧ (X.lab b).actsIn fp = some .generic) ∨
          ((X.lab a).actsIn fp = (X.lab b).actsIn fp ∧ (X.lab a).SameCta (X.lab b)))) ∨
      ((X.lab a).view ≠ (X.lab b).view ∧ X.AliasFenced fp a b))

/-- The step before the last proxy-preserved base causality path of causality order, by the
shape `cs`: observation order or from-reads, and also coherence under `CausalityShape.rfCoFr`. -/
def Step (fp : FenceProxy) (cs : CausalityShape) (a z : X.E) : Prop :=
  X.ObsOrd fp a z ∨ X.FR a z ∨ (cs = .rfCoFr ∧ X.co a z)

/-- **R-CAUSALITY-SHAPE**, causality order (PTX ISA 9.5 §8.9.5) under `fp` and `cs`: `a` precedes
`b` in proxy-preserved base causality, or `a` takes a step (`Step`) to some `z` that precedes `b`
in proxy-preserved base causality. -/
@[clause Registry.r_causality_shape]
def Cause (fp : FenceProxy) (cs : CausalityShape) (a b : X.E) : Prop :=
  X.PPBase fp a b ∨ ∃ z, X.Step fp cs a z ∧ X.PPBase fp z b

/-- `X` with its program order, coherence and Fence-SC order replaced by `po`, `co` and `sc`: its events, labels, reads-from and dependencies are those of `X`, and `X` is
`X.reorder X.po X.co X.sc` by definition. The `reorder_*` lemmas carry base causality and
causality order from one reordering of `X` to one with more edges. -/
def reorder (po co sc : X.E → X.E → Prop) : Cand := { X with po := po, co := co, sc := sc }

/-- `X` restricted to the events `p`: its program order, coherence and Fence-SC
order relate only two events of `p`; its events, labels, reads-from and dependencies are those of
`X`. Its causality order is not `Cand.RCause`: between two reached events they agree
(`Cand.rcause_iff_of_reached_ends`), but the restriction keeps the reads-from and barrier
synchronization of `X`, so at the reached events its causality order can relate an unreached
acquire load or barrier wait (GPUCoreTest/PTXRace.lean's `relAcq_restrict_cause`); what its
edges end at, for every set, is `PTX.Cand.restrict_cause_or` (GPUCore/PTXLaws.lean). -/
def restrict (p : X.E → Prop) : Cand :=
  X.reorder (fun a b => p a ∧ p b ∧ X.po a b) (fun a b => p a ∧ p b ∧ X.co a b)
    (fun a b => p a ∧ p b ∧ X.sc a b)

section reorder

variable {X} {po co sc po' co' sc' : X.E → X.E → Prop} {fp : FenceProxy} {cs : CausalityShape}

/-- **Base causality grows with program order and the Fence-SC order**, for every
candidate, two reorderings of it (`Cand.reorder`), fence proxy reading and events: a base
causality path of `X.reorder po co sc` is one of `X.reorder po' co' sc'` when `po'` holds `po`
and `sc'` holds `sc`. -/
@[stratum U]
theorem reorder_base (hpo : ∀ a b, po a b → po' a b) (hsc : ∀ a b, sc a b → sc' a b)
    {a b : X.E} (h : (X.reorder po co sc).Base fp a b) : (X.reorder po' co' sc').Base fp a b := by
  refine Relation.TransGen.mono ?_ a b h
  intro x y hxy
  rcases hxy with h | ⟨h1, h2, h3⟩ | h | ⟨w, r, hw, hr, ho, hm⟩
  · exact .inl (hpo x y h)
  · exact .inr (.inl ⟨h1, h2, hsc x y h3⟩)
  · exact .inr (.inr (.inl h))
  · exact .inr (.inr (.inr ⟨w, r, ⟨hw.1, hw.2.1, hw.2.2.1,
      hw.2.2.2.imp_right fun h => ⟨hpo _ _ h.1, h.2⟩⟩, ⟨hr.1, hr.2.1, hr.2.2.1,
      hr.2.2.2.imp_right fun h => ⟨hpo _ _ h.1, h.2⟩⟩, ho, hm⟩))

/-- **`Cand.AliasFenced` grows with program order and the Fence-SC order**, for
every candidate, two reorderings of it, fence proxy reading and events (`Cand.reorder_base`). -/
@[stratum U]
theorem reorder_aliasFenced (hpo : ∀ a b, po a b → po' a b) (hsc : ∀ a b, sc a b → sc' a b)
    {a b : X.E} (h : (X.reorder po co sc).AliasFenced fp a b) :
    (X.reorder po' co' sc').AliasFenced fp a b :=
  let ⟨f, hf, h₁, h₂⟩ := h
  ⟨f, hf, reorder_base hpo hsc h₁, reorder_base hpo hsc h₂⟩

/-- **Proxy-preserved base causality grows with program order and the Fence-SC order**, for every candidate, two reorderings of it, fence proxy reading and events. -/
@[stratum U]
theorem reorder_ppBase (hpo : ∀ a b, po a b → po' a b) (hsc : ∀ a b, sc a b → sc' a b)
    {a b : X.E} (h : (X.reorder po co sc).PPBase fp a b) :
    (X.reorder po' co' sc').PPBase fp a b :=
  ⟨reorder_base hpo hsc h.1, h.2.1,
    h.2.2.imp_right fun h => ⟨h.1, reorder_aliasFenced hpo hsc h.2⟩⟩

/-- **Causality order grows with program order, coherence and the Fence-SC order**, for every candidate, two reorderings of it (`Cand.reorder`), fence proxy reading, shape and
events: causality order of `X.reorder po co sc` is in that of `X.reorder po' co' sc'` when `po'`,
`co'` and `sc'` hold `po`, `co` and `sc`. Reads-from is the same in both, so is reading the
initial value (`Cand.ReadsInit`). -/
@[stratum U]
theorem reorder_cause (hpo : ∀ a b, po a b → po' a b) (hco : ∀ a b, co a b → co' a b)
    (hsc : ∀ a b, sc a b → sc' a b) {a b : X.E} (h : (X.reorder po co sc).Cause fp cs a b) :
    (X.reorder po' co' sc').Cause fp cs a b := by
  rcases h with h | ⟨z, hs, h⟩
  · exact .inl (reorder_ppBase hpo hsc h)
  refine .inr ⟨z, ?_, reorder_ppBase hpo hsc h⟩
  rcases hs with hs | ⟨hne, ℓ, hw, hb, ⟨w', hr, hc⟩ | hi⟩ | ⟨hcs, hc⟩
  · exact .inl hs
  · exact .inr (.inl ⟨hne, ℓ, hw, hb, .inl ⟨w', hr, hco _ _ hc⟩⟩)
  · exact .inr (.inl ⟨hne, ℓ, hw, hb, .inr hi⟩)
  · exact .inr (.inr ⟨hcs, hco _ _ hc⟩)

/-- **Base causality of a restriction is base causality**, for every candidate,
set of events (`Cand.restrict`), fence proxy reading and events (`Cand.reorder_base`). -/
@[stratum U]
theorem restrict_base {p : X.E → Prop} {a b : X.E} (h : (X.restrict p).Base fp a b) :
    X.Base fp a b :=
  reorder_base (X := X) (po' := X.po) (co' := X.co) (sc' := X.sc) (fun _ _ h => h.2.2)
    (fun _ _ h => h.2.2) h

/-- **Base causality is that of the restriction to a set of all events**, for every
candidate, set `p` that holds every event (the named premise `hp`), fence proxy reading and events
(`Cand.reorder_base`). -/
@[stratum U]
theorem base_restrict {p : X.E → Prop} (hp : ∀ e, p e) {a b : X.E} (h : X.Base fp a b) :
    (X.restrict p).Base fp a b :=
  reorder_base (X := X) (po := X.po) (co := X.co) (sc := X.sc) (fun a b h => ⟨hp a, hp b, h⟩)
    (fun a b h => ⟨hp a, hp b, h⟩) h

end reorder

/-- `a` and `b` conflict at the byte `ℓ` (PTX ISA 9.5 §8.7.1): they are distinct, both access `ℓ`,
and one of them writes. -/
def Conflict (a b : X.E) (ℓ : ℕ) : Prop :=
  a ≠ b ∧ (X.lab a).Byte ℓ ∧ (X.lab b).Byte ℓ ∧ ((X.lab a).IsWrite ∨ (X.lab b).IsWrite)

/-- `a` and `b` overlap partially: they overlap and do not access the same bytes. -/
def PartialOverlap (a b : X.E) : Prop :=
  (X.lab a).Overlap (X.lab b) ∧ ¬ (X.lab a).SameBytes (X.lab b)

/-- **PTX-8.7.1-RACE**: `a` and `b` are related neither way in causality order and are not morally
strong, the data-race condition of §8.7.1 for a conflicting pair. -/
@[clause Registry.ptx_data_race]
def Racy (fp : FenceProxy) (cs : CausalityShape) (a b : X.E) : Prop :=
  ¬ X.Cause fp cs a b ∧ ¬ X.Cause fp cs b a ∧ ¬ X.MS fp a b

/-- `X` has a data race (PTX ISA 9.5 §8.7.1) under `fp` and `cs`: two events that conflict at a byte
and are in a data race (`Racy`). -/
def DataRace (fp : FenceProxy) (cs : CausalityShape) : Prop :=
  ∃ a b ℓ, X.Conflict a b ℓ ∧ X.Racy fp cs a b

/-- `X` has a mixed-size data race (PTX ISA 9.5 §8.7.2) under `fp` and `cs`: two conflicting
events that overlap partially, related neither way in causality order, and not morally strong. -/
def MixedRace (fp : FenceProxy) (cs : CausalityShape) : Prop :=
  ∃ a b ℓ, X.Conflict a b ℓ ∧ X.PartialOverlap a b ∧ ¬ X.Cause fp cs a b ∧
    ¬ X.Cause fp cs b a ∧ ¬ X.MS fp a b

/-- Program order of `X` is a strict order in which every event has finitely many predecessors and
any two distinct events of one thread are related (audit 106 H3 and B153): it is
irreflexive and transitive, the events before any event are finitely many, and two distinct events
of one qualified thread (`Label.SameThread`) are in program order one way or the other. So each
thread's events are in a linear order of type at most ω, as REDESIGN.md asks of generated
executions (:254-257): numbering each event by its predecessors embeds each thread's events in the
numbers (`Cand.PoOrder.exists_rank`). Before audit 106 H3, program order could relate two events
both ways, so an exit could precede an event that preceded it, and a thread could be `done` at an
exit after infinitely many of its events; before audit 107 M1, two events of one thread could be
unrelated (two fences of one thread with no program order between them were `Allowed` at every
option), so the order was partial and no thread trace. -/
def PoOrder : Prop :=
  (∀ a, ¬ X.po a a) ∧ (∀ a b c, X.po a b → X.po b c → X.po a c) ∧ (∀ b, {a | X.po a b}.Finite) ∧
    ∀ a b, (X.lab a).SameThread (X.lab b) → a = b ∨ X.po a b ∨ X.po b a

/-- `X` is well formed: reads-from takes a byte that both access from a write to a read, and each
byte of a read from at most one write; coherence relates writes; the Fence-SC order relates
`fence.sc` operations; program order relates events of one thread (`Label.SameThread`, the
qualified thread id; audit 104 F3: before, a candidate's program order could cross threads, GPUs
included, and so order a racing pair through base causality); and program order is a strict order
with finitely many predecessors of each event that relates any two distinct events of one thread
(`PoOrder`; audit 106 H3 and B153: before, it could be any relation within a thread; audit 107
M1: before, two events of one thread could be unrelated). Coherence may relate writes that do not
overlap: it is transitive (`CoDef`), and two writes that each overlap a third need not overlap each
other. -/
def WellFormed : Prop :=
  (∀ w r ℓ, X.rf w r ℓ →
    (X.lab w).IsWrite ∧ (X.lab r).IsRead ∧ (X.lab w).Byte ℓ ∧ (X.lab r).Byte ℓ) ∧
  (∀ w w' r ℓ, X.rf w r ℓ → X.rf w' r ℓ → w = w') ∧
  (∀ w w', X.co w w' → (X.lab w).IsWrite ∧ (X.lab w').IsWrite) ∧
  (∀ a b, X.sc a b → (X.lab a).IsFenceSC ∧ (X.lab b).IsFenceSC) ∧
  (∀ a b, X.po a b → (X.lab a).SameThread (X.lab b)) ∧ X.PoOrder

/-- **PTX-8.9.6-CO**, coherence order (PTX ISA 9.5 §8.9.6) under `fp` and `cs`: it is a strict
partial order; two distinct overlapping writes that are morally strong or related in causality
order are related in it; and two overlapping writes in a data race (`Racy`) are not. -/
@[clause Registry.ptx_co_def]
def CoDef (fp : FenceProxy) (cs : CausalityShape) : Prop :=
  (∀ w, ¬ X.co w w) ∧ (∀ a b c, X.co a b → X.co b c → X.co a c) ∧
  (∀ w w', w ≠ w' → (X.lab w).IsWrite → (X.lab w').IsWrite → (X.lab w).Overlap (X.lab w') →
    (X.MS fp w w' ∨ X.Cause fp cs w w' ∨ X.Cause fp cs w' w) → X.co w w' ∨ X.co w' w) ∧
  (∀ w w', (X.lab w).IsWrite → (X.lab w').IsWrite → (X.lab w).Overlap (X.lab w') →
    X.Racy fp cs w w' → ¬ X.co w w')

/-- **PTX-8.10.1-COHERENCE** (PTX ISA 9.5 §8.10.1) under `fp` and `cs`: a write that precedes an
overlapping write in causality order precedes it in coherence order. -/
@[clause Registry.ptx_coherence]
def Coherence (fp : FenceProxy) (cs : CausalityShape) : Prop :=
  ∀ w w', (X.lab w).IsWrite → (X.lab w').IsWrite → (X.lab w).Overlap (X.lab w') →
    X.Cause fp cs w w' → X.co w w'

/-- **PTX-8.10.3-ATOMICITY**, single-copy atomicity (PTX ISA 9.5 §8.10.3) under `fp`: a read `r`
morally strong with a write `w` does not both read a byte of `w` from `w` and a byte of `w` from
before `w` in coherence (`ReadsBefore`: from a write that precedes `w` in coherence, or from the
initial value). -/
@[clause Registry.ptx_atomicity]
def Atomicity (fp : FenceProxy) : Prop :=
  ∀ r w, (X.lab r).IsRead → (X.lab w).IsWrite → X.MS fp r w →
    ¬ ((∃ ℓ, (X.lab w).Byte ℓ ∧ X.rf w r ℓ) ∧ ∃ ℓ, X.ReadsBefore r w ℓ)

/-- **PTX-8.10.3-RMW**, the atomicity of read-modify-writes (PTX ISA 9.5 §8.10.3) under `fp`: a
read-modify-write `a` that overlaps and is morally strong with a write `w` does not both read a
byte of `w` from before `w` in coherence (`ReadsBefore`, the initial value included) and follow
`w` in coherence. -/
@[clause Registry.ptx_rmw_atomicity]
def RmwAtomicity (fp : FenceProxy) : Prop :=
  ∀ a w, (X.lab a).kind = .rmw → (X.lab w).IsWrite → (X.lab a).Overlap (X.lab w) →
    X.MS fp a w → ¬ ((∃ ℓ, X.ReadsBefore a w ℓ) ∧ X.co w a)

/-- `a` and `b` are a serial pair on memory of the kind `k` (PTX ISA 9.5 §8.7.2): distinct
overlapping read-modify-writes, `a` on `k`, whose scopes include each other's threads. -/
def SerialPair (k : MemKind) (a b : X.E) : Prop :=
  a ≠ b ∧ (X.lab a).kind = .rmw ∧ (X.lab b).kind = .rmw ∧ (X.lab a).Overlap (X.lab b) ∧
    (X.lab a).Includes (X.lab b) ∧ (X.lab b).Includes (X.lab a) ∧ (X.lab a).mem = k

/-- **R-RMW-SERIAL** on memory of the kind `k`, PTX ISA 9.5 §8.7.2: "Either the read-modify-write
operation specified by A1 is performed completely before A2 is initiated, or vice versa." The two
read-modify-writes `a` and `b` of a serial pair on `k` (`SerialPair`) are related in coherence,
and when `a` precedes `b` in it, `b` reads no byte of `a` from before `a` in coherence
(`ReadsBefore`: from a write that precedes `a` in coherence, or from the initial value), and `a`
reads no byte from `b` or from a write that `b` precedes in coherence. -/
@[clause Registry.r_rmw_serial Registry.ptx_rmw_partial]
def RmwSerial (k : MemKind) : Prop :=
  ∀ a b, X.SerialPair k a b → (X.co a b ∨ X.co b a) ∧
    (X.co a b → (∀ ℓ, ¬ X.ReadsBefore b a ℓ) ∧ ∀ ℓ w, X.rf w a ℓ → w ≠ b ∧ ¬ X.co b w)

/-- **PTX-8.10.6-CAUSALITY** (PTX ISA 9.5 §8.10.6) under `fp` and `cs`: a read does not read from a
write it precedes in causality order, and a read that a write `w` precedes in causality order
reads no byte of `w` from before `w` in coherence (`ReadsBefore`: from a write that precedes `w`
in coherence, or from the initial value). -/
@[clause Registry.ptx_causality]
def CausalityAx (fp : FenceProxy) (cs : CausalityShape) : Prop :=
  (∀ r w ℓ, X.Cause fp cs r w → ¬ X.rf w r ℓ) ∧
  (∀ w r ℓ, X.Cause fp cs w r → ¬ X.ReadsBefore r w ℓ)

/-- Communication order (PTX ISA 9.5 §8.9.7): reads-from of some byte, coherence, or from-reads. -/
def Com (a b : X.E) : Prop := (∃ ℓ, X.rf a b ℓ) ∨ X.co a b ∨ X.FR a b

/-- **PTX-8.10.5-SC-PER-LOC** (PTX ISA 9.5 §8.10.5) under `fp`: in every set of memory operations
that pairwise overlap and are morally strong, program order and communication order between them
form no cycle. -/
@[clause Registry.ptx_sc_per_loc]
def SCPerLocAx (fp : FenceProxy) : Prop :=
  ∀ s : Set X.E, (∀ a ∈ s, (X.lab a).IsMem) →
    (∀ a ∈ s, ∀ b ∈ s, a ≠ b → X.MS fp a b ∧ (X.lab a).Overlap (X.lab b)) →
    ∀ a ∈ s, ¬ Relation.TransGen (fun x y => x ∈ s ∧ y ∈ s ∧ (X.po x y ∨ X.Com x y)) a a

/-- **PTX-8.10.2-FENCE-SC** (PTX ISA 9.5 §8.10.2) under `fp`, over the relation `R`: two morally
strong `fence.sc` related by `R` are related the same way by the Fence-SC order. -/
@[clause Registry.ptx_fence_sc]
def FenceSCAx (fp : FenceProxy) (R : X.E → X.E → Prop) : Prop :=
  ∀ f₁ f₂, (X.lab f₁).IsFenceSC → (X.lab f₂).IsFenceSC → X.MS fp f₁ f₂ → R f₁ f₂ → X.sc f₁ f₂

/-- **R-FENCE-SC-BASE**: PTX ISA 9.5 §8.10.2 over base causality order (`FenceSCBase.base`). -/
@[clause Registry.r_fence_sc_base]
def FenceSCOverBase (fp : FenceProxy) : Prop := X.FenceSCAx fp (X.Base fp)

/-- The Fence-SC clause of the option `b`: none (`absent`), over base causality (`base`) or over
causality (`full`). -/
def FenceSCClause (fp : FenceProxy) (cs : CausalityShape) : FenceSCBase → Prop
  | .absent => True
  | .base => X.FenceSCOverBase fp
  | .full => X.FenceSCAx fp (X.Cause fp cs)

/-- **PTX-8.9.3-SC-ORDER** (PTX ISA 9.5 §8.9.3) under `fp`: the Fence-SC order is a strict partial
order that relates every two distinct morally strong `fence.sc`. -/
@[clause Registry.ptx_sc_order]
def SCOrder (fp : FenceProxy) : Prop :=
  (∀ f, ¬ X.sc f f) ∧ (∀ a b c, X.sc a b → X.sc b c → X.sc a c) ∧
  (∀ f₁ f₂, f₁ ≠ f₂ → (X.lab f₁).IsFenceSC → (X.lab f₂).IsFenceSC → X.MS fp f₁ f₂ →
    X.sc f₁ f₂ ∨ X.sc f₂ f₁)

/-- No thin air over the dependency relation `d`: dependencies and reads-from form no cycle. -/
def NoThinAir (d : Dep) : Prop :=
  ∀ a, ¬ Relation.TransGen (fun x y => X.deps d x y ∨ ∃ ℓ, X.rf x y ℓ) a a

/-- **R-NTA-SYNTACTIC**: PTX ISA 9.5 §8.10.4 over the syntactic dependency relation. -/
@[clause Registry.r_nta_syntactic]
def NTASyn : Prop := X.NoThinAir .syn

/-- **PTX-8.10.4-NTA**: PTX ISA 9.5 §8.10.4 over the semantic dependency relation. -/
@[clause Registry.ptx_nta]
def NTASem : Prop := X.NoThinAir .sem

/-- The No-Thin-Air clause of the dependency relation `d`. -/
def NTAOf : Dep → Prop
  | .syn => X.NTASyn
  | .sem => X.NTASem

/-- The No-Thin-Air clause of the option `n`: none, syntactic or semantic. -/
def NTAClause : NTA → Prop
  | .absent => True
  | .syntactic => X.NTAOf .syn
  | .semantic => X.NTAOf .sem

/-- The clauses of `PTX95 o` on `X` (PTX ISA 9.5 §8.9.3-8.10): well-formedness, coherence order,
coherence, single-copy and read-modify-write atomicity, serial atomics on every memory kind,
causality, SC per location if `o.scPerLoc` is `separate`, the Fence-SC clause of `o.fenceSC`, the
SC-order axioms if `o.scOrderFix` is not `none`, and the No-Thin-Air clause of `o.nta`. -/
def Allowed (o : PTXOptions) : Prop :=
  X.WellFormed ∧ X.CoDef o.fenceProxy o.causality ∧ X.Coherence o.fenceProxy o.causality ∧
  X.Atomicity o.fenceProxy ∧ X.RmwAtomicity o.fenceProxy ∧ (∀ k, X.RmwSerial k) ∧
  X.CausalityAx o.fenceProxy o.causality ∧ (o.scPerLoc = .separate → X.SCPerLocAx o.fenceProxy) ∧
  X.FenceSCClause o.fenceProxy o.causality o.fenceSC ∧
  (o.scOrderFix ≠ none → X.SCOrder o.fenceProxy) ∧ X.NTAClause o.nta

end Cand

/-- A PTX program: its candidates at each launch. The candidates are given, not generated: nothing
relates `cands` to a thread semantics (GPUCore/Machine.lean's `Exec` and `Follows`), so a
statement over `P` holds of the candidates `P` lists, whatever produced them. Audit 103 F6(d)
and F1: tying the candidates of a program to the executions of its thread semantics, so that
they are those the instructions generate, is an open item. -/
structure Prog where
  /-- `cands L X`: `X` is a candidate of the program at the launch `L`. -/
  cands : Launch → Cand → Prop

/-- The candidates of `P` at `L`. -/
def Prog.Candidate (P : Prog) (L : Launch) : Type 1 := {X : Cand // P.cands L X}

/-- `l` is a plain memory access: a read or a write (`Kind.read`,
`Kind.write`), at any memory-order qualifier. A read-modify-write, a fence, a barrier arrive or
wait and an exit are not. -/
def Label.Plain (l : Label) : Prop := l.kind = .read ∨ l.kind = .write

/-- `X.Preserved e' e`: the program-order edge from `e'` to `e` of the candidate `X` is one that
every execution keeps: `e'` precedes `e` in program order, and `e'` or `e` is
not a plain access (`Label.Plain`: a read-modify-write, fence, barrier arrive or wait, or exit keeps
its place in its thread both ways), or `e'` has acquire semantics, or `e` has release semantics, or
the two access a common byte (`Label.Overlap`), or `e` depends on `e'` syntactically (`dep`) or
semantically (`sdep`). The program-order edges left out join two plain accesses to disjoint bytes,
the earlier not acquiring and the later not releasing, with no dependency between them: those
whose order PTX ISA 9.5 chapter 8 lets an execution invert, so that a later independent store is
executed before an earlier read (load buffering, `Cand.Allowed` at every option:
GPUCoreTest/PTXOrder.lean's `lb`). A reading (docs/TRUST.md T77). -/
def Cand.Preserved (X : Cand) (e' e : X.E) : Prop :=
  X.po e' e ∧ (¬ (X.lab e').Plain ∨ ¬ (X.lab e).Plain ∨ (X.lab e').Acquiring ∨
    (X.lab e).Releasing ∨ (X.lab e').Overlap (X.lab e) ∨ X.dep e' e ∨ X.sdep e' e)

/-- `X.Unarrived t e`: the qualified thread `t` (`Label.tid`) has no barrier arrive in `X` at the
barrier and phase of the event `e`. -/
def Cand.Unarrived (X : Cand) (t : ℕ × ℕ × ℕ × ℕ) (e : X.E) : Prop :=
  ¬ ∃ a, (X.lab a).kind = .barArrive ∧ (X.lab a).tid = t ∧ (X.lab a).bar = (X.lab e).bar ∧
    (X.lab a).phase = (X.lab e).phase

/-- `X.BarHold e' e`: the barrier wait `e` of `X` is held by `e'` (docs/TRUST.md
T79): some thread of `e`'s CTA, the thread of an event `x` with `Label.SameCta`, has no arrive at
`e`'s barrier and phase (`Cand.Unarrived`), and `e'` is an exit of that thread, or `e'` is `e`
itself when that thread has no exit. A wait of `bar.sync` completes when every thread of its CTA
has arrived in its phase, a thread that has exited counting as arrived (PTX ISA 9.5 `exit`: a
barrier waiting on all threads is released when only exited threads hold it up). So a wait waits
for the exit of each thread of its CTA that does not arrive, and for itself, that is never, when
such a thread neither arrives nor exits. The threads of a CTA are read as those with an event in
`X`, and every wait as waiting for all of them (no thread count). -/
def Cand.BarHold (X : Cand) (e' e : X.E) : Prop :=
  (X.lab e).kind = .barWait ∧ ∃ x, (X.lab x).SameCta (X.lab e) ∧ X.Unarrived (X.lab x).tid e ∧
    (((X.lab e').kind = .exit ∧ (X.lab e').tid = (X.lab x).tid) ∨
      (e' = e ∧ ∀ y, (X.lab y).tid = (X.lab x).tid → (X.lab y).kind ≠ .exit))

/-- `X.BarNeeds e' e`: the barrier wait `e` of `X` waits for `e'`:
`e'` is an arrive of `e`'s barrier, phase and CTA (`Cand.BarSW`), or `e'` holds `e`
(`Cand.BarHold`). -/
def Cand.BarNeeds (X : Cand) (e' e : X.E) : Prop :=
  X.BarSW e' e ∨ X.BarHold e' e

/-- The later end of a `Cand.BarNeeds` edge is a barrier wait (for every candidate and edge). -/
@[stratum U]
theorem Cand.BarNeeds.wait {X : Cand} {e' e : X.E} (h : X.BarNeeds e' e) :
    (X.lab e).kind = .barWait :=
  h.elim (fun h => h.2.1) fun h => h.1

/-- `X.PreservedRfBar e' e`: the event `e` of the candidate `X` waits for the event `e'` in every
execution of `X`, the relation at which `Replay` reads PTX candidates (docs/TRUST.md T77, T79): the program-order edge from `e'` to `e` is one that
every execution keeps (`Cand.Preserved`), or `e` reads some byte from `e'`, or `e` is a barrier
wait that waits for `e'` (`Cand.BarNeeds`: an arrive of its barrier, phase and CTA, R-BAR-PHASE,
or the exit of a thread of its CTA that does not arrive, or `e` itself when such a thread neither
arrives nor exits), or `e` depends on `e'` syntactically (`dep`) or semantically (`sdep`), in
program order or not. Release and acquire patterns are included as far as their steps go: a
pattern's program-order step joins a fence, which is no plain access, or two accesses with common
bytes (`Label.Overlap`), and observation order (`Cand.ObsOrd`) is a chain of reads-from. The
Fence-SC order (`Cand.sc`) and coherence (`Cand.co`) are not included: they are orders among the
events that `Cand.Allowed` constrains, at some options not at all (`FenceSC.absent`), and not waits
of one event for another. Before audit 108 H1 the relation (`Cand.PoRf` now) was all of program
order and reads-from: it left out the barriers, so the seven events of GPUCoreTest/PTX95.lean's
`barCross`, whose waits form a cycle with their arrives, were a cut
(scratch/s109/b/verify/R108-H1.lean); and it held every program-order edge, so the
load-buffering candidate `lb`, Allowed at every option, had no reached event and gave a hang
certificate at every top (B156; scratch/s109/b/verify/R108-H2.lean). Before
audit 109 H2 a wait needed only the arrives that exist, so the one thread `[barWait, exit]`,
which never arrives, was done (scratch/s110/b/verify/R109-H2.lean); before audit 109 M1 the
dependencies counted only inside program order, so a read could be in a cut without the read of
another thread it depends on (scratch/s110/b/verify/R109-M1.lean). -/
def Cand.PreservedRfBar (X : Cand) (e' e : X.E) : Prop :=
  X.Preserved e' e ∨ (∃ ℓ, X.rf e' e ℓ) ∨ X.BarNeeds e' e ∨ X.dep e' e ∨ X.sdep e' e

/-- `X.PreservedRfDep e' e`: `Cand.PreservedRfBar` without the barrier needs, the
causal waits: kept program order, reads-from at some byte, and the dependencies. Admission reads
it (`SpaceObs.replayed_of_admissible`), so a candidate with a cycle of it is no execution
(GPUCore/PTXLaws.lean's `ptxSpace_not_admissible_of_cycle`; audit 114 H2: a cycle of causality
order, `Cand.Cause`, can be admitted, GPUCoreTest/PTX95.lean's `barCross_cause`), and a barrier
that never completes leaves one that blocks (docs/TRUST.md T78). -/
def Cand.PreservedRfDep (X : Cand) (e' e : X.E) : Prop :=
  X.Preserved e' e ∨ (∃ ℓ, X.rf e' e ℓ) ∨ X.dep e' e ∨ X.sdep e' e

/-- **`Cand.PreservedRfDep` is in `Cand.PreservedRfBar`** (every candidate and two
events). -/
@[stratum U]
theorem Cand.PreservedRfDep.le {X : Cand} {e' e : X.E} (h : X.PreservedRfDep e' e) :
    X.PreservedRfBar e' e :=
  h.elim .inl fun h => h.elim (fun h => .inr (.inl h)) fun h => .inr (.inr (.inr h))

/-- `X.RCause fp cs a b`: `a` and `b` are reached (`Replay.Reached`
at `Cand.PreservedRfBar`), and `a` precedes `b` in causality order (`Cand.Cause`) of `X`
restricted to its reached events (`Cand.restrict` at that set), whose program order, coherence
and Fence-SC order relate only reached events. It is the order of `PTX95` (`Contract.ord`), so a
race of two reached events is judged by ordering witnesses among reached events: before
audit 115 H1 the order was `Cand.Cause` of all of `X`, and an unreached `fence.sc` ordered two
reached stores (scratch/s116/a/verify/R115-H1.lean, GPUCoreTest/PTXRace.lean's `fence_race`).
Every edge of it has reached ends (`Cand.RCause.reached`), so every event on a path of
`PTX95`'s order is reached (`PTX95.ord_path_reached`): before audit 116 H2 only the restriction
was required, whose reads-from and barrier synchronization are those of `X`, so a reached
release store preceded an unreached acquire load that read from it, and that load preceded a
reached store by from-reads, a path between reached events through an unreached one
(scratch/s117/a/verify/R116-H2.lean). Its reads-from is that of `X`: a reached read reads only
from reached writes (`Replay.Reached.of_rel`), and restricting reads-from would make a read whose
write is dropped read the initial value (`Cand.ReadsInit`), so the restriction would not be
monotone. Between reached events it is the causality order of the restriction
(`Cand.rcause_iff_of_reached_ends`), so the races of `PTX95`, of reached events, are those of
audit 115 H1. It lies in `Cand.Cause` (`Cand.RCause.cause`), and is it when every event is
reached (`Cand.rcause_iff_of_reached`). -/
def Cand.RCause (X : Cand) (fp : FenceProxy) (cs : CausalityShape) (a b : X.E) : Prop :=
  Replay.Reached X.PreservedRfBar a ∧ Replay.Reached X.PreservedRfBar b ∧
    (X.restrict (Replay.Reached X.PreservedRfBar)).Cause fp cs a b

/-- `X.RRacy fp cs a b`: `Cand.Racy` at the order `Cand.RCause`: `a` and `b` are
related neither way by causality order among reached events and are not morally strong. -/
def Cand.RRacy (X : Cand) (fp : FenceProxy) (cs : CausalityShape) (a b : X.E) : Prop :=
  ¬ X.RCause fp cs a b ∧ ¬ X.RCause fp cs b a ∧ ¬ X.MS fp a b

/-- **Causality order among reached events is causality order**, for every
candidate, fence proxy reading, shape and events (`Cand.reorder_cause`). -/
@[stratum U]
theorem Cand.RCause.cause {X : Cand} {fp : FenceProxy} {cs : CausalityShape} {a b : X.E}
    (h : X.RCause fp cs a b) : X.Cause fp cs a b :=
  Cand.reorder_cause (X := X) (po' := X.po) (co' := X.co) (sc' := X.sc) (fun _ _ h => h.2.2)
    (fun _ _ h => h.2.2) (fun _ _ h => h.2.2) h.2.2

/-- **Causality order among reached events relates reached events**, for every
candidate, fence proxy reading, shape and events: both ends of a `Cand.RCause` edge are reached
(`Replay.Reached` at `Cand.PreservedRfBar`). Before audit 116 H2 an unreached acquire load could
end one and begin another (scratch/s117/a/verify/R116-H2.lean). -/
@[stratum U]
theorem Cand.RCause.reached {X : Cand} {fp : FenceProxy} {cs : CausalityShape} {a b : X.E}
    (h : X.RCause fp cs a b) :
    Replay.Reached X.PreservedRfBar a ∧ Replay.Reached X.PreservedRfBar b :=
  ⟨h.1, h.2.1⟩

/-- **Causality order among reached events, between reached events** (the
definition of `Cand.RCause` before it, at reached ends), for every candidate, fence proxy reading,
shape and two reached events (the named premises `ha` and `hb`): it is causality order of the
candidate restricted to its reached events. So the races of `PTX95`, of two reached events
(`PTX95.race_iff`), are those of audit 115 H1. -/
@[stratum U]
theorem Cand.rcause_iff_of_reached_ends {X : Cand} {fp : FenceProxy} {cs : CausalityShape}
    {a b : X.E} (ha : Replay.Reached X.PreservedRfBar a) (hb : Replay.Reached X.PreservedRfBar b) :
    X.RCause fp cs a b ↔ (X.restrict (Replay.Reached X.PreservedRfBar)).Cause fp cs a b :=
  ⟨fun h => h.2.2, fun h => ⟨ha, hb, h⟩⟩

/-- **Causality order among reached events when every event is reached**, for
every candidate every event of which is reached (`Replay.Reached` at `Cand.PreservedRfBar`, the
named premise `hR`), fence proxy reading, shape and events: it is causality order. -/
@[stratum U]
theorem Cand.rcause_iff_of_reached {X : Cand} {fp : FenceProxy} {cs : CausalityShape} {a b : X.E}
    (hR : ∀ e, Replay.Reached X.PreservedRfBar e) : X.RCause fp cs a b ↔ X.Cause fp cs a b :=
  ⟨Cand.RCause.cause, fun h => ⟨hR a, hR b, Cand.reorder_cause (X := X) (po := X.po) (co := X.co)
    (sc := X.sc) (fun a b h => ⟨hR a, hR b, h⟩) (fun a b h => ⟨hR a, hR b, h⟩)
    (fun a b h => ⟨hR a, hR b, h⟩) h⟩⟩

/-- **A raw race is one among reached events**, for every candidate, fence proxy
reading, shape and events: `Cand.Racy` gives `Cand.RRacy` (`Cand.RCause.cause`). The converse
fails: two reached stores ordered only through an unreached `fence.sc` are `RRacy` and not `Racy`
(GPUCoreTest/PTXRace.lean's `fence_race`). -/
@[stratum U]
theorem Cand.Racy.rRacy {X : Cand} {fp : FenceProxy} {cs : CausalityShape} {a b : X.E}
    (h : X.Racy fp cs a b) : X.RRacy fp cs a b :=
  ⟨mt Cand.RCause.cause h.1, mt Cand.RCause.cause h.2.1, h.2.2⟩

/-- **`Cand.RRacy` is `Cand.Racy` when every event is reached**, for every
candidate every event of which is reached (the named premise `hR`), fence proxy reading, shape and
events (`Cand.rcause_iff_of_reached`). -/
@[stratum U]
theorem Cand.rRacy_iff_of_reached {X : Cand} {fp : FenceProxy} {cs : CausalityShape} {a b : X.E}
    (hR : ∀ e, Replay.Reached X.PreservedRfBar e) : X.RRacy fp cs a b ↔ X.Racy fp cs a b := by
  unfold Cand.RRacy Cand.Racy
  rw [Cand.rcause_iff_of_reached hR, Cand.rcause_iff_of_reached hR]

/-- `X.RMixedRace fp cs`: `X` has a mixed-size data race among its reached events,
two reached events (`Replay.Reached` at `Cand.PreservedRfBar`) that conflict at a byte
(`Cand.Conflict`), overlap partially (`Cand.PartialOverlap`), are related neither way by causality
order among reached events (`Cand.RCause`) and are not morally strong. These are the mixed-size
races of `PTX95` (`PTX95.mixedSizeRace_iff`), which its applicability `NoMixedRace` excludes;
`Cand.MixedRace` is the condition at raw causality order, of every two events. -/
def Cand.RMixedRace (X : Cand) (fp : FenceProxy) (cs : CausalityShape) : Prop :=
  ∃ a b ℓ, (X.Conflict a b ℓ ∧ Replay.Reached X.PreservedRfBar a ∧
    Replay.Reached X.PreservedRfBar b) ∧ X.PartialOverlap a b ∧ ¬ X.RCause fp cs a b ∧
    ¬ X.RCause fp cs b a ∧ ¬ X.MS fp a b

/-- The finite prefixes of the candidate `X`: the finite sets of its events closed
downwards under `Cand.PreservedRfBar`, that is, holding with each event the events it waits for
(its kept program-order predecessors, the writes it reads from, and for a barrier wait every
arrive of its barrier, phase and CTA), a reading of REDESIGN.md 6.1's "finite prefix"
(docs/TRUST.md T77). Before audit 108 H1, a prefix was closed under all of program order, and a
cut (`Cut`) under reads-from too; a prefix need not now hold an earlier plain access that a later
one may pass, and holds a wait's arrives. -/
def Prefix (X : Cand) : Type :=
  {s : Set X.E // s.Finite ∧ ∀ e₁ e₂, X.PreservedRfBar e₁ e₂ → e₂ ∈ s → e₁ ∈ s}

/-- The replayable cuts of the candidate `X`:
its finite prefixes (`Prefix`, closed under `Cand.PreservedRfBar`) none of whose events waits for
itself through a chain of `Cand.PreservedRfBar` steps; their sets are exactly the cuts of
`Replay` at `Cand.PreservedRfBar` (`Cut.isCut`, `Cut.exists_of_isCut`), so the events of a cut can
be numbered with each after every event it waits for (`Replay.IsCut.exists_numbering`). Before
audit 106 H4 a read could lie in a prefix without its source; before audit 107 H1 a cycle of
program order and reads-from could lie in a cut; before audit 108 H1 a barrier wait could lie in
a cut without the arrives it waits for, so the seven events of GPUCoreTest/PTX95.lean's
`barCross`, and its events 0 and 1, formed cuts (scratch/s109/b/verify/R108-H1.lean). -/
def Cut (X : Cand) : Type :=
  {p : Prefix X // ∀ e ∈ p.1, ¬ Relation.TransGen X.PreservedRfBar e e}

/-- **The set of a cut is a cut of `Replay` at `Cand.PreservedRfBar`** (for every
candidate and cut): finite, closed downwards under `Cand.PreservedRfBar`, with no event on a cycle
of it. -/
@[stratum U]
theorem Cut.isCut {X : Cand} (c : Cut X) : Replay.IsCut X.PreservedRfBar c.1.1 :=
  ⟨c.1.2.1, fun _ _ h h₂ => c.1.2.2 _ _ h h₂, c.2⟩

/-- **Every cut of `Replay` at `Cand.PreservedRfBar` is the set of a cut** (for every
candidate and set of its events that is such a cut). -/
@[stratum U]
theorem Cut.exists_of_isCut {X : Cand} {s : Set X.E} (h : Replay.IsCut X.PreservedRfBar s) :
    ∃ c : Cut X, c.1.1 = s :=
  ⟨⟨⟨s, h.finite, fun _ _ h' h₂ => h.closed h' h₂⟩, h.acyclic⟩, rfl⟩

/-- **An event of a cut is reached** (for every candidate, cut and event of it):
`Replay.Reached` at `Cand.PreservedRfBar`. -/
@[stratum U]
theorem Cut.reached {X : Cand} (c : Cut X) {e : X.E} (he : e ∈ c.1.1) :
    Replay.Reached X.PreservedRfBar e :=
  c.isCut.reached he

/-- **A read's source lies in every cut that holds the read** (for every candidate,
cut, write, read and byte): when `r` reads `ℓ` from `w`, every cut that holds `r` holds `w`, so `w`
is no event after it. -/
@[stratum U]
theorem Cut.mem_of_rf {X : Cand} (c : Cut X) {w r : X.E} {ℓ : ℕ} (h : X.rf w r ℓ)
    (hr : r ∈ c.1.1) : w ∈ c.1.1 :=
  c.isCut.closed (.inr (.inl ⟨ℓ, h⟩)) hr

/-- **A barrier wait's arrives lie in every cut that holds the wait** (for every
candidate, cut, arrive and wait of one barrier, phase and CTA, `Cand.BarSW`). -/
@[stratum U]
theorem Cut.mem_of_barSW {X : Cand} (c : Cut X) {a b : X.E} (h : X.BarSW a b)
    (hb : b ∈ c.1.1) : a ∈ c.1.1 :=
  c.isCut.closed (.inr (.inr (.inl (.inl h)))) hb

/-- **A dependency's source lies in every cut that holds its target** (for every
candidate, cut and pair of events related by `dep` or `sdep`, in program order or not). -/
@[stratum U]
theorem Cut.mem_of_dep {X : Cand} (c : Cut X) {a b : X.E} (h : X.dep a b ∨ X.sdep a b)
    (hb : b ∈ c.1.1) : a ∈ c.1.1 :=
  c.isCut.closed (.inr (.inr (.inr h))) hb

/-- **A reached barrier wait has, for each thread of its CTA, an arrive of that thread at its
barrier and phase or a reached exit of that thread** (for every candidate, barrier
wait `e` reached at `Cand.PreservedRfBar` and event `x` of its CTA, `Label.SameCta`): a thread of
the CTA with no arrive holds the wait until its exit (`Cand.BarHold`), and forever when it has no
exit. -/
@[stratum U]
theorem Cand.arrive_or_exit_of_reached {X : Cand} {e x : X.E} (hw : (X.lab e).kind = .barWait)
    (hx : (X.lab x).SameCta (X.lab e)) (he : Replay.Reached X.PreservedRfBar e) :
    (∃ a, (X.lab a).kind = .barArrive ∧ (X.lab a).tid = (X.lab x).tid ∧
      (X.lab a).bar = (X.lab e).bar ∧ (X.lab a).phase = (X.lab e).phase) ∨
    ∃ y, (X.lab y).kind = .exit ∧ (X.lab y).tid = (X.lab x).tid ∧
      Replay.Reached X.PreservedRfBar y := by
  by_cases ha : X.Unarrived (X.lab x).tid e
  · right
    by_cases hy : ∃ y, (X.lab y).kind = .exit ∧ (X.lab y).tid = (X.lab x).tid
    · obtain ⟨y, hyk, hyt⟩ := hy
      exact ⟨y, hyk, hyt, he.of_rel (.inr (.inr (.inl (.inr ⟨hw, x, hx, ha, .inl ⟨hyk, hyt⟩⟩))))⟩
    · exact absurd he (Replay.not_reached_of_cycle (.single (.inr (.inr (.inl (.inr
        ⟨hw, x, hx, ha, .inr ⟨rfl, fun y hyt hyk => hy ⟨y, hyk, hyt⟩⟩⟩))))))
  · exact .inl (not_not.1 ha)

/-- **Finitely many reached events lie in one cut** (for every
candidate and finite set of events each reached at `Cand.PreservedRfBar`):
`Replay.exists_isCut_of_reached`. -/
@[stratum U]
theorem Cand.exists_cut_of_reached {X : Cand} {s : Set X.E} (hs : s.Finite)
    (h : ∀ e ∈ s, Replay.Reached X.PreservedRfBar e) : ∃ c : Cut X, s ⊆ c.1.1 :=
  let ⟨_, hp, hsp⟩ := Replay.exists_isCut_of_reached hs h
  let ⟨c, hc⟩ := Cut.exists_of_isCut hp
  ⟨c, hc ▸ hsp⟩

/-- **A time along which program order, reads-from, barrier waits and dependencies go forwards,
taking each value at finitely many events, reaches every event** (for every candidate and `t : X.E → ℕ` that grows along program order, from
each write to each read that reads from it, into each barrier wait from each event it waits for
(`Cand.BarNeeds`), and along `dep` and `sdep`, with finite sets `{e | t e ≤ n}`):
`Replay.reached_of_time` at `Cand.PreservedRfBar`, each of whose edges is one of these. Before
audit 109 H2 and M1 the premises were the first three with `Cand.BarSW` for `Cand.BarNeeds`, and
no dependency premise; that statement no longer holds (scratch/s110/b/verify/R109-H2.lean,
R109-M1.lean). -/
@[stratum U]
theorem Cand.reached_of_order {X : Cand} (t : X.E → ℕ) (hpo : ∀ a b, X.po a b → t a < t b)
    (hrf : ∀ w r ℓ, X.rf w r ℓ → t w < t r) (hbar : ∀ a b, X.BarNeeds a b → t a < t b)
    (hdep : ∀ a b, X.dep a b ∨ X.sdep a b → t a < t b)
    (hfin : ∀ n, {e | t e ≤ n}.Finite) (e : X.E) : Replay.Reached X.PreservedRfBar e :=
  Replay.reached_of_time t (fun a b h => h.elim (fun h => hpo a b h.1) fun h =>
    h.elim (fun ⟨ℓ, h⟩ => hrf a b ℓ h) fun h => h.elim (hbar a b) (hdep a b)) hfin e

/-- The observations of the candidates of `P` that PTX ISA 9.5 chapter 8 does not give (as
`MachineObs`): blocking, launchability, completion, mixed-size races as the progress model reads
them, frozen locations, kills, faults, step counts, resource closure, runnability at a prefix,
device threads, the polled words and their classes, kinds and finiteness, and numeric
admissibility. `@[stratum U]`: its field `prefixRunnable` reads a `Prefix`, which
is closed under barrier synchronization (`Cand.BarSW`, a clause), and `#lint_release` waives its
projections only because the rules run on `SpaceObs` itself, and its constructor theorems only
because they run on `SpaceObs.mk`, tagged below. -/
@[stratum U]
structure SpaceObs (P : Prog) where
  /-- `blocked X a`: the qualified thread `a` (`Label.tid`) is blocked at the end of `X`. -/
  blocked : ∀ {L}, P.Candidate L → ℕ × ℕ × ℕ × ℕ → Prop
  /-- `launchable X a`: the qualified thread `a` has not started and can. -/
  launchable : ∀ {L}, P.Candidate L → ℕ × ℕ × ℕ × ℕ → Prop
  /-- `complete X`: every thread is done and every job has landed. -/
  complete : ∀ {L}, P.Candidate L → Prop
  /-- `mixedSize X`: `X` has a mixed-size race, observed; U does not read it. -/
  mixedSize : ∀ {L}, P.Candidate L → Prop
  /-- `frozenKept X`: every read of a frozen location returns its frozen value. -/
  frozenKept : ∀ {L}, P.Candidate L → Prop
  /-- `killed X`: `X` ends with a kill. -/
  killed : ∀ {L}, P.Candidate L → Prop
  /-- `fault X f`: a finite prefix of `X` shows the fault `f`. -/
  fault : ∀ {L}, P.Candidate L → Fault → Prop
  /-- The number of steps of the threads of `X`; `⊤` when they are infinitely many. -/
  countedSteps : ∀ {L}, P.Candidate L → ℕ∞
  /-- The counted steps bound the reached events of `X` (`Replay.Reached` at
  `Cand.PreservedRfBar`), the steps that progress reads (B160, as `MachineObs.card_le_countedSteps`;
  audit 103 F8: before, an observation could count `0` steps of a candidate with many). Before
  B160 they bounded every event of `X`, so every observer charged `⊤` to an infinite candidate with
  no reached event (scratch/s110/b/verify/B160.lean); that raw bound is `SpaceObs.RawCounted`, and
  it holds of every candidate all of whose events are reached
  (`SpaceObs.card_le_countedSteps_of_replayed`). -/
  card_le_countedSteps : ∀ {L} (X : P.Candidate L),
    ENat.card {e // Replay.Reached X.1.PreservedRfBar e} ≤ countedSteps X
  /-- `resClosed L`: every possible holder of the resources of `L` is a thread of its candidates. -/
  resClosed : Launch → Prop
  /-- `prefixRunnable p a`: the qualified thread `a` is runnable at the prefix `p`. -/
  prefixRunnable : ∀ {L} {X : P.Candidate L}, Prefix X.1 → ℕ × ℕ × ℕ × ℕ → Prop
  /-- `prefixLaunchable p a`: the qualified thread `a` is launchable at the prefix `p`. -/
  prefixLaunchable : ∀ {L} {X : P.Candidate L}, Prefix X.1 → ℕ × ℕ × ℕ × ℕ → Prop
  /-- `device a`: the qualified thread `a` is a device thread of the program. -/
  device : ℕ × ℕ × ℕ × ℕ → Prop
  /-- The memory words of memory fairness. -/
  Word : Type
  /-- The word classes of memory fairness. -/
  WordClass : Type
  /-- `awaited X w`: a poll of `X` waits on the word `w`. -/
  awaited : ∀ {L}, P.Candidate L → Word → Prop
  /-- The memory kind of the word `w` in `X`. -/
  memKind : ∀ {L}, P.Candidate L → Word → MemKind
  /-- The word class of the word `w` in `X`. -/
  wordClass : ∀ {L}, P.Candidate L → Word → WordClass
  /-- `coFrFinite X w`: `co ∪ fr` of `X`, restricted to `w`, is prefix-finite. -/
  coFrFinite : ∀ {L}, P.Candidate L → Word → Prop
  /-- `admissible N X`: every float event of `X` returns a value that `N` admits for its key. -/
  admissible : ∀ {L}, NumRules → P.Candidate L → Prop
  /-- Every event of an admitted candidate is reached at `Cand.PreservedRfDep` (  audit 110 H2, docs/TRUST.md T78): a replay performs it to the end once barrier waits are set
  aside, none of its events on a cycle of causal waits. So an `Allowed` candidate with a cycle of
  `Cand.PreservedRfDep` is no execution and certifies no hang (`HangCert.reached`,
  `ptxSpace_not_admissible_of_cycle`; audit 114 H2: not a cycle of causality order, `Cand.Cause`,
  which the admitted `barCross` of GPUCoreTest/PTXSpace.lean has), and one whose barriers never
  complete can be admitted, as an execution that blocks: its events after a blocked wait are
  unreached at `Cand.PreservedRfBar`, which the readings use. Before audit 109 H1 an observer
  could admit every candidate (scratch/s110/b/verify/R109-H1.lean); before audit 110 H2 it asked
  every event reached at `Cand.PreservedRfBar`, so no observer admitted crossed barriers, and `Ax`
  and `Hw` of them had no execution (scratch/s113/m/verify/R110-H2.lean). -/
  replayed_of_admissible : ∀ {L} {N : NumRules} {X : P.Candidate L}, admissible N X →
    ∀ e, Replay.Reached X.1.PreservedRfDep e
  /-- `wordByte x ℓ`: the byte `ℓ` is a byte of the word `x`, the atomic object whose stores and
  reads the same-block rule reads (R107-M2): each accesses exactly these bytes. By
  default no byte is, so no event stores or awaits a word. -/
  wordByte : Word → ℕ → Prop := fun _ _ => False

attribute [stratum U] SpaceObs.mk

/-- The `ExecSpace` of the candidates of the PTX program `P` with the observations `O`: its agents
are qualified threads (`Label.tid`: GPU, cluster, CTA and thread number, the thread identity of
program order, `Label.SameThread`; audit 105 H4: before, they were thread numbers, so that one
CTA's thread `0` running forever discharged the fairness of another CTA's thread `0` that
starved). Its operational fields read the reached events (`Replay.Reached` at
`Cand.PreservedRfBar`: those some replayable cut holds), as
`machineSpace` reads a machine execution's at `Exec.PoKillRf`: an agent has started when one
of its reached events is; it is done when one of its reached events is an exit that every other of
its reached events precedes in program order (before, each event could take itself
as its exit, so infinitely many exits with no last one were done); it is infinite when it has
infinitely many reached events, and the run is infinite when it has infinitely many reached events.
The events of a candidate are its own, its locations are bytes, two reached events conflict as
`Cand.Conflict` says (before, any two events, so two weak stores of one byte after
waits that never complete, which no cut holds, made an execution racy,
scratch/s115/a/verify/R114-H1.lean), and two events overlap partially as `Cand.PartialOverlap`
says. The races of the contracts over it (`Contract.Race`, `Contract.MixedSizeRace`, which `Ax`,
`Hw` and `Unconditional.raceFree` read) are so those of reached events (`PTX95.race_iff`); the
clauses and the applicability of `PTX95` read the candidate's raw races (`Cand.DataRace`,
`NoMixedRace`). Its prefixes are the replayable cuts of
a candidate (`Cut`: finite, closed under `Cand.PreservedRfBar`, the program order every execution
keeps, reads-from and barrier synchronization, with no event that waits for itself; audit 106 H4:
before, the finite po-closed sets; audit 108 H1: before, closed under all of program order and
reads-from, and not under barrier synchronization), runnable and
launchable at a cut as `O` says at its prefix, and a device thread steps after a cut when a reached
device thread's event lies outside it, that is, when a cut that extends it holds one
(`ptxSpace_deviceStepAfter_iff`; audit 106 H4: before, any event outside the prefix counted, a
store that a read in the prefix had consumed included). Before audit 107 H1, `started`, `done`,
`infinite` and `infiniteRun` read every event of the candidate and the cuts needed no replay order,
so the events of a cycle of program order and reads-from, which no replay can execute first,
started their threads and gave a device step after the empty cut
(scratch/s108/b/verify/R107-H1.lean). Between audit 107 H1 and audit 108 H2 the replay kept all
of program order, so the load-buffering candidate, whose two threads both finish, had no reached
event and gave a hang certificate at every top (B156; scratch/s109/b/verify/R108-H2.lean): its
events are now all reached (GPUCoreTest/PTXOrder.lean's `lb_reached`).
`ptxSpace_started_iff_of_reached` and its companions give the raw readings back when every event
is reached (`Cand.reached_of_order`). A candidate is admissible when `O` admits it, and `O` admits
only candidates every event of which is reached at `Cand.PreservedRfDep`, the causal waits
(`SpaceObs.replayed_of_admissible`; docs/TRUST.md T78), so under `Ax`
and `Hw` an `Allowed` candidate with a cycle of `Cand.PreservedRfDep` is no execution and certifies
no hang (`HangCert.reached`, `ptxSpace_not_admissible_of_cycle`; audit 114 H2: before, this said
"a causality cycle", but a cycle of causality order, `Cand.Cause`, or of the barrier needs can be
admitted, as GPUCoreTest/PTXSpace.lean's `stuckObs` admits `barCross`), and one whose barriers
never complete may be an execution that blocks (before audit 110 H2, no execution), when `O`
admits it (`SpaceObs.AdmitsReplayed`). The same-block rule reads the events
(R107-M2): an event's agent is its label's qualified thread, it is reached as above, it stores to
a word when its label writes exactly the word's bytes (`O.wordByte`, at least one) by a
device-scope atomic (`Label.DeviceAtomic`) and awaits it when its label so reads them (before, any one of them, so a store and a read of disjoint bytes of a word were a hand-off,
scratch/s113/m/verify/R111-H1.lean), and two agents are in one CTA
when their qualified CTAs, the GPU, cluster and CTA fields that the labels' placement gives
(`Label.SameCta`), agree. `O` gives the rest,
`killed` and `fault` included: they are observations, not read from cuts. -/
def ptxSpace (P : Prog) (O : SpaceObs P) : ExecSpace.{1} where
  Launch := Launch
  Agent := ℕ × ℕ × ℕ × ℕ
  Exec := P.Candidate
  started X a := ∃ e, Replay.Reached X.1.PreservedRfBar e ∧ (X.1.lab e).tid = a
  done X a := ∃ x, Replay.Reached X.1.PreservedRfBar x ∧ (X.1.lab x).tid = a ∧
    (X.1.lab x).kind = .exit ∧
    ∀ e, Replay.Reached X.1.PreservedRfBar e → (X.1.lab e).tid = a → e = x ∨ X.1.po e x
  infinite X a := Infinite {e // Replay.Reached X.1.PreservedRfBar e ∧ (X.1.lab e).tid = a}
  blocked := O.blocked
  launchable := O.launchable
  infiniteRun X := Infinite {e // Replay.Reached X.1.PreservedRfBar e}
  killed := O.killed
  complete := O.complete
  mixedSize := O.mixedSize
  frozenKept := O.frozenKept
  fault := O.fault
  countedSteps := O.countedSteps
  resClosed := O.resClosed
  Prefix X := Cut X.1
  prefixRunnable {_ _} p := O.prefixRunnable p.1
  prefixLaunchable {_ _} p := O.prefixLaunchable p.1
  device := O.device
  deviceStepAfter {_ X} p :=
    ∃ e, Replay.Reached X.1.PreservedRfBar e ∧ e ∉ p.1.1 ∧ O.device (X.1.lab e).tid
  Word := O.Word
  WordClass := O.WordClass
  awaited := O.awaited
  memKind := O.memKind
  wordClass := O.wordClass
  coFrFinite := O.coFrFinite
  admissible := O.admissible
  Ev X := X.1.E
  Loc := ℕ
  Conflict X a b ℓ := X.1.Conflict a b ℓ ∧ Replay.Reached X.1.PreservedRfBar a ∧
    Replay.Reached X.1.PreservedRfBar b
  PartialOverlap X a b := X.1.PartialOverlap a b
  evAgent {_ X} e := some (X.1.lab e).tid
  evReached {_ X} e := Replay.Reached X.1.PreservedRfBar e
  evStores {_ X} e x := (X.1.lab e).IsWrite ∧ (X.1.lab e).DeviceAtomic ∧
    (∃ ℓ, O.wordByte x ℓ) ∧ ∀ ℓ, O.wordByte x ℓ ↔ (X.1.lab e).Byte ℓ
  evAwaits {_ X} e x := (X.1.lab e).IsRead ∧ (X.1.lab e).DeviceAtomic ∧
    (∃ ℓ, O.wordByte x ℓ) ∧ ∀ ℓ, O.wordByte x ℓ ↔ (X.1.lab e).Byte ℓ
  sameBlock _ a b := (a.1, a.2.1, a.2.2.1) = (b.1, b.2.1, b.2.2.1)

/-- The program order of a well-formed candidate is a strict order with finitely many predecessors
of each event (`Cand.PoOrder`, the last conjunct of `Cand.WellFormed`). -/
theorem Cand.WellFormed.poOrder {X : Cand} (h : X.WellFormed) : X.PoOrder :=
  h.2.2.2.2.2

/-- **A done thread's exit is its last reached event** (for every
program, observations, launch, well-formed candidate and qualified thread): when `a` is done in
`X`, its exit is reached and precedes none of its reached events in program order. Before
audit 106 H3, program order could relate two events both ways, so the exit of a done thread could
precede another of its events; before audit 107 H1, `done` read every event, and so did this
statement (`∀ e, (X.1.lab e).tid = a → ¬ X.1.po x e`), which no longer follows: `done` reads the
reached events only, and an event after the exit that no cut holds is no step of the thread. -/
@[stratum U]
theorem ptxSpace_done_exit_last {P : Prog} {O : SpaceObs P} {L : Launch}
    {X : (ptxSpace P O).Exec L} (hX : X.1.WellFormed) {a : ℕ × ℕ × ℕ × ℕ}
    (h : (ptxSpace P O).done X a) :
    ∃ x, Replay.Reached X.1.PreservedRfBar x ∧ (X.1.lab x).tid = a ∧ (X.1.lab x).kind = .exit ∧
      ∀ e, Replay.Reached X.1.PreservedRfBar e → (X.1.lab e).tid = a → ¬ X.1.po x e := by
  obtain ⟨x, hr, hx, hk, hall⟩ := h
  refine ⟨x, hr, hx, hk, fun e hre he hxe => ?_⟩
  obtain ⟨hirr, htr, -⟩ := hX.poOrder
  rcases hall e hre he with rfl | hex
  · exact hirr _ hxe
  · exact hirr _ (htr _ _ _ hxe hex)

/-- **A done thread's exit is its last event, when every event of the thread is reached**
(for every program, observations, launch, well-formed candidate, qualified thread
`a` all of whose events are reached, `Replay.Reached` at `Cand.PreservedRfBar`, and done `a`):
round 107's conclusion of `ptxSpace_done_exit_last` (no event of `a` follows its exit in program
order, reached or not), for that one thread, under the premise `hR` on that thread's events.
Without the premise the conclusion holds of the reached events only (`ptxSpace_done_exit_last`):
an event after the exit that no cut holds is no step of the thread, and `done` does not see it. -/
@[stratum U]
theorem ptxSpace_done_exit_last_of_thread_reached {P : Prog} {O : SpaceObs P} {L : Launch}
    {X : (ptxSpace P O).Exec L} (hX : X.1.WellFormed) {a : ℕ × ℕ × ℕ × ℕ}
    (hR : ∀ e, (X.1.lab e).tid = a → Replay.Reached X.1.PreservedRfBar e)
    (h : (ptxSpace P O).done X a) :
    ∃ x, (X.1.lab x).tid = a ∧ (X.1.lab x).kind = .exit ∧
      ∀ e, (X.1.lab e).tid = a → ¬ X.1.po x e :=
  let ⟨x, _, hx, hk, hall⟩ := ptxSpace_done_exit_last hX h
  ⟨x, hx, hk, fun e he => hall e (hR e he) he⟩

/-- **A done thread's exit is its last event, when every event is reached** (for every program, observations, launch, well-formed candidate all of whose events
are reached, `Replay.Reached` at `Cand.PreservedRfBar`, and qualified thread): round 107's
statement of `ptxSpace_done_exit_last` (no event of a done thread follows its exit in program
order), under the premise `hR` that every event of the candidate is reached; it restores that
statement for such candidates only (the interleavings' candidates among them,
`Interleaving.reached`), not for every candidate. `ptxSpace_done_exit_last_of_thread_reached`
asks the premise of the done thread's events only, and `ptxSpace_done_exit_last` gives the
conclusion on reached events with no premise. -/
@[stratum U]
theorem ptxSpace_done_exit_last_of_reached {P : Prog} {O : SpaceObs P} {L : Launch}
    {X : (ptxSpace P O).Exec L} (hX : X.1.WellFormed)
    (hR : ∀ e, Replay.Reached X.1.PreservedRfBar e)
    {a : ℕ × ℕ × ℕ × ℕ} (h : (ptxSpace P O).done X a) :
    ∃ x, (X.1.lab x).tid = a ∧ (X.1.lab x).kind = .exit ∧
      ∀ e, (X.1.lab e).tid = a → ¬ X.1.po x e :=
  ptxSpace_done_exit_last_of_thread_reached hX (fun e _ => hR e) h

/-- **A done thread is not infinite** (audit 106 H3 and B153; for every program,
observations, launch, well-formed candidate and qualified thread): the reached events of a done
thread other than its exit precede the exit, which has finitely many predecessors in program order
(`Cand.PoOrder`), so they are finitely many. Before audit 106 H3, `done` and `infinite` could both
hold, at a program order of type ω + 1. -/
@[stratum U]
theorem ptxSpace_done_not_infinite {P : Prog} {O : SpaceObs P} {L : Launch}
    {X : (ptxSpace P O).Exec L} (hX : X.1.WellFormed) {a : ℕ × ℕ × ℕ × ℕ}
    (h : (ptxSpace P O).done X a) : ¬ (ptxSpace P O).infinite X a := by
  obtain ⟨x, -, -, -, hall⟩ := h
  intro hinf
  have hfin :
      ({e | Replay.Reached X.1.PreservedRfBar e ∧ (X.1.lab e).tid = a} : Set X.1.E).Finite :=
    ((hX.poOrder.2.2.1 x).insert x).subset fun e he => hall e he.1 he.2
  have : Finite {e // Replay.Reached X.1.PreservedRfBar e ∧ (X.1.lab e).tid = a} := hfin.to_subtype
  exact @not_finite _ hinf this

/-- **A device step after a cut is a device event in a cut that extends it** (for
every program, observations, launch, candidate and cut), as `machineSpace_deviceStepAfter_iff`
says of machine executions: `ptxSpace`'s `deviceStepAfter` asks a reached device event outside the
cut, and the cut and that event lie in one cut (`Cand.exists_cut_of_reached`). -/
@[stratum U]
theorem ptxSpace_deviceStepAfter_iff {P : Prog} {O : SpaceObs P} {L : Launch}
    {X : (ptxSpace P O).Exec L} (p : (ptxSpace P O).Prefix X) :
    (ptxSpace P O).deviceStepAfter p ↔
      ∃ q : Cut X.1, p.1.1 ⊆ q.1.1 ∧ ∃ e ∈ q.1.1, e ∉ p.1.1 ∧ O.device (X.1.lab e).tid := by
  constructor
  · rintro ⟨e, hr, hn, hd⟩
    obtain ⟨q, hq⟩ := X.1.exists_cut_of_reached (p.1.2.1.insert e) fun x hx =>
      hx.elim (fun h => h ▸ hr) fun h => Cut.reached (X := X.1) p h
    exact ⟨q, (Set.subset_insert e _).trans hq, e, hq (Set.mem_insert e _), hn, hd⟩
  · rintro ⟨q, -, e, hq, hn, hd⟩
    exact ⟨e, q.reached hq, hn, hd⟩

/-- **`started` reads the raw events when every event is reached** (for every
program, observations, launch, candidate all of whose events some cut holds, and qualified
thread): the reading of `ptxSpace` before audit 107 H1. -/
@[stratum U]
theorem ptxSpace_started_iff_of_reached {P : Prog} {O : SpaceObs P} {L : Launch}
    {X : (ptxSpace P O).Exec L} (hR : ∀ e, Replay.Reached X.1.PreservedRfBar e)
    (a : ℕ × ℕ × ℕ × ℕ) : (ptxSpace P O).started X a ↔ ∃ e, (X.1.lab e).tid = a :=
  ⟨fun ⟨e, _, he⟩ => ⟨e, he⟩, fun ⟨e, he⟩ => ⟨e, hR e, he⟩⟩

/-- **`done` reads the raw events when every event is reached** (for every program,
observations, launch, candidate all of whose events some cut holds, and qualified thread): the
reading of `ptxSpace` before audit 107 H1. -/
@[stratum U]
theorem ptxSpace_done_iff_of_reached {P : Prog} {O : SpaceObs P} {L : Launch}
    {X : (ptxSpace P O).Exec L} (hR : ∀ e, Replay.Reached X.1.PreservedRfBar e)
    (a : ℕ × ℕ × ℕ × ℕ) : (ptxSpace P O).done X a ↔ ∃ x, (X.1.lab x).tid = a ∧ (X.1.lab x).kind = .exit ∧
      ∀ e, (X.1.lab e).tid = a → e = x ∨ X.1.po e x :=
  ⟨fun ⟨x, _, hx, hk, hall⟩ => ⟨x, hx, hk, fun e he => hall e (hR e) he⟩,
    fun ⟨x, hx, hk, hall⟩ => ⟨x, hR x, hx, hk, fun e _ he => hall e he⟩⟩

/-- **`infinite` reads the raw events when every event is reached** (for every
program, observations, launch, candidate all of whose events some cut holds, and qualified
thread): the reading of `ptxSpace` before audit 107 H1. -/
@[stratum U]
theorem ptxSpace_infinite_iff_of_reached {P : Prog} {O : SpaceObs P} {L : Launch}
    {X : (ptxSpace P O).Exec L} (hR : ∀ e, Replay.Reached X.1.PreservedRfBar e)
    (a : ℕ × ℕ × ℕ × ℕ) : (ptxSpace P O).infinite X a ↔ Infinite {e // (X.1.lab e).tid = a} :=
  (Equiv.subtypeEquivRight fun e => and_iff_right (hR e)).infinite_iff

/-- **`infiniteRun` reads the raw events when every event is reached** (for every
program, observations, launch and candidate all of whose events some cut holds): the reading of
`ptxSpace` before audit 107 H1. -/
@[stratum U]
theorem ptxSpace_infiniteRun_iff_of_reached {P : Prog} {O : SpaceObs P} {L : Launch}
    {X : (ptxSpace P O).Exec L} (hR : ∀ e, Replay.Reached X.1.PreservedRfBar e) :
    (ptxSpace P O).infiniteRun X ↔ Infinite X.1.E :=
  (Equiv.subtypeUnivEquiv hR).infinite_iff

/-- A path of a strict program order (`Cand.PoOrder`) is one edge of it: program order is
transitive (for every candidate and two events). -/
theorem Cand.PoOrder.of_transGen {X : Cand} (h : X.PoOrder) {a b : X.E}
    (hab : Relation.TransGen X.po a b) : X.po a b := by
  induction hab with
  | single h' => exact h'
  | tail _ h' ih => exact h.2.1 _ _ _ ih h'

/-- **A strict program order is acyclic** (for every candidate and event): no path of it leads from
an event to itself (`Cand.PoOrder.of_transGen` and irreflexivity). -/
theorem Cand.PoOrder.acyclic {X : Cand} (h : X.PoOrder) (a : X.E) :
    ¬ Relation.TransGen X.po a a :=
  fun hab => h.1 a (h.of_transGen hab)

/-- A program order that relates no two events, in a candidate with no two events of one thread,
is a strict order with finitely many predecessors of each event that relates any two distinct
events of one thread (`Cand.PoOrder`; for every such candidate; audit 107 M1: before, the second
premise was not asked, and two unrelated events of one thread made an order). -/
theorem Cand.poOrder_of_empty {X : Cand} (h : ∀ a b, ¬ X.po a b)
    (ht : ∀ a b, (X.lab a).SameThread (X.lab b) → a = b) : X.PoOrder :=
  ⟨fun a => h a a, fun a b _ hab => (h a b hab).elim,
    fun b => Set.finite_empty.subset fun a ha => (h a b ha).elim, fun a b hs => .inl (ht a b hs)⟩

/-- **Each thread's events embed in the numbers along program order** (for every
candidate with `Cand.PoOrder`): numbered by their predecessors in program order, the events go
forwards along program order, and two distinct events of one thread get distinct numbers. So each
thread's events, in program order, are in a linear order of type at most ω. -/
theorem Cand.PoOrder.exists_rank {X : Cand} (h : X.PoOrder) :
    ∃ t : X.E → ℕ, (∀ a b, X.po a b → t a < t b) ∧
      ∀ a b, (X.lab a).SameThread (X.lab b) → t a = t b → a = b := by
  have hlt : ∀ a b, X.po a b → {e | X.po e a}.ncard < {e | X.po e b}.ncard := fun a b hab =>
    Set.ncard_lt_ncard ⟨fun e he => h.2.1 e a b he hab, fun hs => h.1 a (hs hab)⟩ (h.2.2.1 b)
  refine ⟨fun e => {e' | X.po e' e}.ncard, hlt, fun a b hs he => ?_⟩
  rcases h.2.2.2 a b hs with hab | hab | hab
  · exact hab
  · exact absurd he (hlt a b hab).ne
  · exact absurd he (hlt b a hab).ne'

/-- **No device thread steps after a cut that holds every device event** (for every
program, observations, launch, candidate and cut), as `machineSpace_not_deviceStepAfter` says of
machine executions: a reached event outside `p` is no device thread's. -/
@[stratum U]
theorem ptxSpace_not_deviceStepAfter {P : Prog} {O : SpaceObs P} {L : Launch}
    {X : (ptxSpace P O).Exec L} (p : (ptxSpace P O).Prefix X)
    (h : ∀ e, O.device (X.1.lab e).tid → e ∈ p.1.1) : ¬ (ptxSpace P O).deviceStepAfter p :=
  fun ⟨e, _, he, hd⟩ => he (h e hd)

/-- **PTX-8.7.2-MIXED**, the applicability of `PTX95 o` (PTX ISA 9.5 §8.7.2): no candidate of `P`
at `L` has a mixed-size data race among its reached events under `o` (`Cand.RMixedRace`: reached
events, judged by causality order among reached events, `Cand.RCause`), the mixed-size races of
`PTX95 o` itself (`PTX95.applies_iff`). Before audit 116 H1 it excluded the mixed-size races of
raw causality order (`Cand.MixedRace`), another order: raw causality ordered two reached stores
through an unreached `fence.sc`, so `PTX95` applied to a program whose one admitted execution has
a mixed-size race of the contract (scratch/s117/a/verify/R116-H1.lean, GPUCoreTest/PTXRace.lean's
`wide_not_applies`). -/
@[clause Registry.ptx_mixed_size_axioms]
def NoMixedRace (P : Prog) (o : PTXOptions) (L : Launch) : Prop :=
  ∀ X, P.cands L X → ¬ X.RMixedRace o.fenceProxy o.causality

/-- The endpoint rules of a causality chain (PTX ISA 9.5 §8.9.5, REDESIGN.md 4.1's
`EndpointRule`): the three cases of proxy-preserved base causality order, each a condition on the
two ends of a base causality path over any addresses (audit GPU-01), and for `alias` on a fence
along it. A label's bytes (`addr`, `size`) are physical memory locations and its view
(`Label.view`) is the virtual mapping it reaches them through: two operations that overlap
through one view are performed to the same address (R-SAMEADDR), and through two views are
aliases (`Label.Alias`). §8.9.5's third case (REDESIGN.md 4.1, line 492: "X and Y are aliases
and there is an alias proxy fence along the base causality path from X to Y") is
`alias`: the fence is a `fence.proxy.alias` (`Label.IsAliasFence`, a fence that names
`Proxy.alias`) that follows the first end and precedes the second in base causality
(`Cand.AliasFenced`). The text puts no proxy or CTA condition on aliases, and `alias` adds none.
An access lies within one view: an operation whose bytes span two mappings is not stated. -/
inductive Endpoint where
  /-- The two operations are performed to the same address and both act in the generic proxy. -/
  | generic
  /-- The two operations are performed to the same address, act in the same proxy and are of the
  same CTA (`Label.SameCta`). -/
  | sameCta
  /-- The two operations are aliases, and an alias proxy fence lies on a base causality path from
  the first to the second. `alias` is a Lean keyword: a `cases` alternative names it `«alias»`. -/
  | alias
  deriving Repr, DecidableEq

/-- `X.EndpointOK fp ep a b`: the events `a` and `b` of `X` meet the endpoint rule `ep` under the
fence proxy reading `fp` (PTX ISA 9.5 §8.9.5, R-SAMEADDR: the same address is overlapping bytes
through one view; aliases overlap through two).
`Cand.ppBase_iff` says that proxy-preserved base causality is base causality between the ends of
some endpoint rule. -/
def Cand.EndpointOK (X : Cand) (fp : FenceProxy) : Endpoint → X.E → X.E → Prop
  | .generic, a, b => (X.lab a).Overlap (X.lab b) ∧ (X.lab a).view = (X.lab b).view ∧
      (X.lab a).actsIn fp = some .generic ∧ (X.lab b).actsIn fp = some .generic
  | .sameCta, a, b => (X.lab a).Overlap (X.lab b) ∧ (X.lab a).view = (X.lab b).view ∧
      (X.lab a).actsIn fp = (X.lab b).actsIn fp ∧ (X.lab a).SameCta (X.lab b)
  | .alias, a, b => (X.lab a).Alias (X.lab b) ∧ X.AliasFenced fp a b

/-- **Proxy-preserved base causality is base causality between the ends of an endpoint rule**
(PTX ISA 9.5 §8.9.5), for every candidate, events and fence proxy reading: `a` precedes `b` in
`PPBase` exactly when it precedes `b` in base causality and the two meet `generic`, `sameCta` or
`alias`. -/
@[stratum U]
theorem Cand.ppBase_iff (X : Cand) (fp : FenceProxy) (a b : X.E) :
    X.PPBase fp a b ↔ X.Base fp a b ∧ ∃ ep, X.EndpointOK fp ep a b := by
  constructor
  · rintro ⟨hb, ho, ⟨hv, hg | hc⟩ | ⟨hv, hf⟩⟩
    · exact ⟨hb, .generic, ho, hv, hg⟩
    · exact ⟨hb, .sameCta, ho, hv, hc⟩
    · exact ⟨hb, .alias, ⟨ho, hv⟩, hf⟩
  · rintro ⟨hb, ep, he⟩
    cases ep with
    | generic => exact ⟨hb, he.1, .inl ⟨he.2.1, .inl he.2.2⟩⟩
    | sameCta => exact ⟨hb, he.1, .inl ⟨he.2.1, .inr he.2.2⟩⟩
    | «alias» => exact ⟨hb, he.1.1, .inr ⟨he.1.2, he.2⟩⟩

/-- **`Cand.EndpointOK` grows with program order and the Fence-SC order**, for
every candidate, two reorderings of it (`Cand.reorder`), fence proxy reading, endpoint rule and
events: only `alias` reads an order, through `Cand.AliasFenced` (`Cand.reorder_aliasFenced`). -/
@[stratum U]
theorem Cand.reorder_endpointOK {X : Cand} {po co sc po' co' sc' : X.E → X.E → Prop}
    {fp : FenceProxy} (hpo : ∀ a b, po a b → po' a b) (hsc : ∀ a b, sc a b → sc' a b)
    {ep : Endpoint} {a b : X.E} (h : (X.reorder po co sc).EndpointOK fp ep a b) :
    (X.reorder po' co' sc').EndpointOK fp ep a b := by
  cases ep with
  | generic => exact h
  | sameCta => exact h
  | «alias» => exact ⟨h.1, Cand.reorder_aliasFenced hpo hsc h.2⟩

end PTX

/-- The law vocabulary of `PTX95`: one job kind, launch-edge kind, protocol word, RMW operation,
scope pair and word class each (none of them is modelled), the proxies as path classes, the
endpoint rules `PTX.Endpoint` of §8.9.5 (audit GPU-01: round 102 had one, `Unit`), the two
dependency relations, and `FenceSCBase` as the Fence-SC options. -/
def PTXVocab : LawVocab where
  JobKind := Unit
  LaunchEdgeKind := Unit
  PathClass := PTX.Proxy
  ProtoWord := Unit
  EndpointRule := PTX.Endpoint
  RMWOp := Unit
  ScopePair := Unit
  DepRel := PTX.Dep
  SCOrderOpt := FenceSCBase
  WordClass := Unit

namespace PTX

/-- The memory kinds, in their order. -/
def memKinds : List MemKind :=
  [.device, .peer, .hostMapped, .managed, .fabric, .multicast, .tmem, .amdFine, .amdCoarse,
    .groupLocal]

/-- Every memory kind is one of `memKinds`. -/
theorem mem_memKinds (k : MemKind) : k ∈ memKinds := by
  cases k <;> simp [memKinds]

/-- The laws that survive where `PTX95` does not apply (PTX ISA 9.5 §8.7.2, R-RMW-SERIAL): serial
atomics on every memory kind. -/
def survivors : List (Law PTXVocab) := memKinds.map fun k => .rmwAtomic () () k

/-- What the law `l` says of the candidate `X` under `o`: the causality laws of §8.10.6, coherence
(§8.10.1), acyclic causality order, a base causality path over any addresses whose ends meet the
endpoint rule `ep` in causality order (`chain ep`, §8.9.5; audit GPU-01: round 102's `chain`
held of no candidate), a barrier arrive and wait in base causality (`edge barPhase`), serial
atomics (`rmwAtomic`), coherence on distinct overlapping morally strong writes
(`coTotalStrong`), the No-Thin-Air clause of a dependency relation, and the Fence-SC clause of an
option. The laws the transcription does not model hold of no candidate: the other edge kinds,
`ntaExit` and `memFair`. -/
def Cand.holds (X : Cand) (o : PTXOptions) : Law PTXVocab → Prop
  | .noReadFuture => ∀ r w ℓ, X.Cause o.fenceProxy o.causality r w → ¬ X.rf w r ℓ
  | .noReadStale => ∀ w r ℓ, X.Cause o.fenceProxy o.causality w r → ¬ X.ReadsBefore r w ℓ
  | .coOrd => ∀ w w', (X.lab w).IsWrite → (X.lab w').IsWrite → (X.lab w).Overlap (X.lab w') →
      X.Cause o.fenceProxy o.causality w w' → X.co w w'
  | .ordAcyclic => ∀ a, ¬ Relation.TransGen (X.Cause o.fenceProxy o.causality) a a
  | .chain ep => ∀ a b, X.Base o.fenceProxy a b → X.EndpointOK o.fenceProxy ep a b →
      X.Cause o.fenceProxy o.causality a b
  | .edge .barPhase => ∀ a b, X.BarSW a b → X.Base o.fenceProxy a b
  | .edge _ => False
  | .rmwAtomic _ _ k => X.RmwSerial k
  | .coTotalStrong => ∀ w w', w ≠ w' → (X.lab w).IsWrite → (X.lab w').IsWrite →
      (X.lab w).Overlap (X.lab w') → X.MS o.fenceProxy w w' → X.co w w' ∨ X.co w' w
  | .ntaSem d => X.NTAOf d
  | .ntaExit _ => False
  | .fenceSC b => X.FenceSCClause o.fenceProxy o.causality b
  | .memFair _ _ => False

end PTX

open PTX

/-- **The PTX 9.5 contract** (REDESIGN.md 4.1, LANES.md A8) of the program `P` with the
observations `O` under the options `o`: the clauses `Cand.Allowed o`; applicability
`NoMixedRace` (PTX-8.7.2-MIXED), over every candidate; the surviving laws `survivors`
(R-RMW-SERIAL); the laws `Cand.holds`; causality order among reached events (`Cand.RCause`) as `ord` at every location and moral strength as `exempt`; races with defined behaviour; UB voiding the whole input; and the ids of the
clauses' registry entries.

The clauses read an access's memory kind (`Label.mem`) only in R-RMW-SERIAL, which is stated for
each kind (`survivors`). Group-local memory (`MemKind.groupLocal`, B339) is the shared state space
of PTX ISA 9.5 §5.1.7: "The shared (.shared) state space is a memory that is owned by an executing
CTA and is accessible to the threads of all the CTAs within a cluster."; its accesses are
otherwise constrained as device memory's, and that the threads accessing it are of one cluster is
not checked. -/
def PTX95 (P : Prog) (O : SpaceObs P) (o : PTXOptions) : Contract (ptxSpace P O) PTXVocab where
  Consistent X := Cand.Allowed X.1 o
  Applies L := NoMixedRace P o L
  survives := survivors
  Holds l _ X := Cand.holds X.1 o l
  ord X _ a b := X.1.RCause o.fenceProxy o.causality a b
  exempt X a b := Cand.MS X.1 o.fenceProxy a b
  outcome := .defined
  ubScope := .perInput
  clauses := ["PTX-8.7.1-RACE", "PTX-8.7.2-MIXED", "PTX-8.9.3-SC-ORDER", "PTX-8.9.6-CO",
    "PTX-8.10.1-COHERENCE", "PTX-8.10.2-FENCE-SC", "PTX-8.10.3-ATOMICITY", "PTX-8.10.3-RMW",
    "PTX-8.10.4-NTA", "PTX-8.10.5-SC-PER-LOC", "PTX-8.10.6-CAUSALITY", "R-RMW-SERIAL",
    "R-SAMEADDR", "R-BAR-PHASE", "R-CAUSALITY-SHAPE", "R-FENCE-SC-BASE", "R-NTA-SYNTACTIC",
    "R-INIT-WRITE"]

/-- `PTX95 o` read under R-MIXED-RAW at the numeric interpretation `N` (REDESIGN.md 4.1):
`Contract.raw`, whose applicability (`Contract.NoRawMixedRace`) quantifies over the raw admitted
executions at `N` (`Ax`) and excludes on them the mixed-size races of the contract itself
(`Contract.MixedSizeRace`, among reached events, `PTX95.mixedSizeRace_iff`), as `PTX95`'s does on
every candidate. "Raw" qualifies the executions, not the race: it does not exclude
`PTX.Cand.MixedRace`, the mixed-size races of raw causality order, which `PTX.NoMixedRace` read
before audit 116 H1. GPUCoreTest/PTXRace.lean's `wide true` has no such race and neither
contract applies to it (`wide_not_raw`, `wide_not_applies`); a size certificate excludes those
races (`PTX.SizeCert.not_mixedRace`). -/
def PTX95Raw (P : Prog) (O : SpaceObs P) (o : PTXOptions) (N : NumRules) :
    Contract (ptxSpace P O) PTXVocab :=
  (PTX95 P O o).raw N

variable {P : Prog} {O : SpaceObs P} {o o' : PTXOptions}

/-- **The races of `PTX95 o` on `X`** (REDESIGN.md 4.1), for every
program, observations, option, launch and candidate: two events that conflict at a byte
(`Cand.Conflict`) and are both reached (`Replay.Reached` at `Cand.PreservedRfBar`), related neither
way by causality order among reached events (`Cand.RCause`) and not morally strong
(`Cand.RRacy`). Before audit 114 H1 the races were those of `Cand.DataRace`, of every two
events, reached or not; before audit 115 H1 the order was causality order of the whole candidate
(`Cand.Racy`), which an unreached `fence.sc` could put between two reached stores
(scratch/s116/a/verify/R115-H1.lean). `PTX95.race_iff_of_reached` is the statement before
audit 114 H1 under the premise that every event is reached. -/
@[stratum U]
theorem PTX95.race_iff {L : Launch} (X : (ptxSpace P O).Exec L) :
    (PTX95 P O o).Race X ↔ ∃ a b ℓ, (X.1.Conflict a b ℓ ∧ Replay.Reached X.1.PreservedRfBar a ∧
      Replay.Reached X.1.PreservedRfBar b) ∧ X.1.RRacy o.fenceProxy o.causality a b :=
  Iff.rfl

/-- **The mixed-size races of `PTX95 o` on `X`**, for every program,
observations, option, launch and candidate: two reached events (`Replay.Reached` at
`Cand.PreservedRfBar`) that conflict at a byte, overlap partially, are related neither way by
causality order among reached events (`Cand.RCause`) and are not morally strong. Before
audit 114 H1 they were those of `Cand.MixedRace`, of every two events, and before audit 115 H1
the order was `Cand.Cause` (`PTX95.mixedSizeRace_iff_of_reached` is the statement before
audit 114 H1 under the premise that every event is reached). -/
@[stratum U]
theorem PTX95.mixedSizeRace_iff {L : Launch} (X : (ptxSpace P O).Exec L) :
    (PTX95 P O o).MixedSizeRace X ↔ ∃ a b ℓ, (X.1.Conflict a b ℓ ∧
      Replay.Reached X.1.PreservedRfBar a ∧ Replay.Reached X.1.PreservedRfBar b) ∧
      X.1.PartialOverlap a b ∧ ¬ X.1.RCause o.fenceProxy o.causality a b ∧
      ¬ X.1.RCause o.fenceProxy o.causality b a ∧ ¬ X.1.MS o.fenceProxy a b :=
  Iff.rfl

/-- **The races of `PTX95 o` on a candidate all of whose events are reached** (the statement of `PTX95.race_iff` before it), for every program, observations, option, launch and
candidate every event of which is reached (`Replay.Reached` at `Cand.PreservedRfBar`, the named
premise `hR`): they are those of `Cand.DataRace`, causality order among reached events being then
causality order (`Cand.rRacy_iff_of_reached`). Without `hR` a data race of unreached events is
none of `PTX95 o` (scratch/s115/a/verify/R114-H1.lean, GPUCoreTest/PTXRace.lean's
`quiet_not_race`), and a race of `PTX95 o` need be no data race (GPUCoreTest/PTXRace.lean's `fence_race`). -/
@[stratum U]
theorem PTX95.race_iff_of_reached {L : Launch} {X : (ptxSpace P O).Exec L}
    (hR : ∀ e, Replay.Reached X.1.PreservedRfBar e) :
    (PTX95 P O o).Race X ↔ X.1.DataRace o.fenceProxy o.causality :=
  ⟨fun ⟨a, b, ℓ, h, hr⟩ => ⟨a, b, ℓ, h.1, (Cand.rRacy_iff_of_reached hR).1 hr⟩,
    fun ⟨a, b, ℓ, h, hr⟩ => ⟨a, b, ℓ, ⟨h, hR a, hR b⟩, (Cand.rRacy_iff_of_reached hR).2 hr⟩⟩

/-- **The mixed-size races of `PTX95 o` on a candidate all of whose events are reached**
(the statement of `PTX95.mixedSizeRace_iff` before it), for every program,
observations, option, launch and candidate every event of which is reached (the named premise
`hR`): they are those of `Cand.MixedRace` (`Cand.rcause_iff_of_reached`). -/
@[stratum U]
theorem PTX95.mixedSizeRace_iff_of_reached {L : Launch} {X : (ptxSpace P O).Exec L}
    (hR : ∀ e, Replay.Reached X.1.PreservedRfBar e) :
    (PTX95 P O o).MixedSizeRace X ↔ X.1.MixedRace o.fenceProxy o.causality := by
  rw [PTX95.mixedSizeRace_iff]
  simp only [Cand.rcause_iff_of_reached hR]
  exact ⟨fun ⟨a, b, ℓ, h, hr⟩ => ⟨a, b, ℓ, h.1, hr⟩,
    fun ⟨a, b, ℓ, h, hr⟩ => ⟨a, b, ℓ, ⟨h, hR a, hR b⟩, hr⟩⟩

/-- **`PTX95 o` applies at `L` exactly when no execution at `L` has a mixed-size race of
`PTX95 o`**, for every program, observations, option and launch: applicability
(`NoMixedRace`) and the contract's mixed-size races (`PTX95.mixedSizeRace_iff`) judge a pair by the
same order, causality among reached events (`Cand.RCause`). Before audit 116 H1 applicability
read raw causality order (`Cand.MixedRace`), and `PTX95` applied to the program of
GPUCoreTest/PTXRace.lean's `wide true`, whose one execution has a mixed-size race of the contract
(scratch/s117/a/verify/R116-H1.lean). -/
@[stratum U]
theorem PTX95.applies_iff {L : Launch} :
    (PTX95 P O o).Applies L ↔ ∀ X : (ptxSpace P O).Exec L, ¬ (PTX95 P O o).MixedSizeRace X :=
  ⟨fun h X => h X.1 X.2, fun h X hX => h ⟨X, hX⟩⟩

/-- **No admitted execution of a launch at which `PTX95 o` applies has a mixed-size race of
`PTX95 o`**, for every program, observations, option, numeric rules and launch:
neither a raw execution (`Ax`) nor a hardware one (`Hw`), by `PTX95.applies_iff`. -/
@[stratum U]
theorem PTX95.not_mixedSizeRace_of_applies {N : NumRules} {L : Launch}
    (h : (PTX95 P O o).Applies L) :
    (∀ X ∈ (Ax (PTX95 P O o) N).execs L, ¬ (PTX95 P O o).MixedSizeRace X) ∧
      ∀ X ∈ (Hw (PTX95 P O o) N).execs L, ¬ (PTX95 P O o).MixedSizeRace X :=
  ⟨fun X _ => PTX95.applies_iff.1 h X, fun X _ => PTX95.applies_iff.1 h X⟩

/-- **`noReadFuture`** of the raw model of `PTX95 o`, for every option (PTX-8.10.6-CAUSALITY). -/
@[stratum U]
theorem PTX95.provides_noReadFuture : Provides (PTX95 P O o) .noReadFuture :=
  ⟨fun _ h => h.2.2.2.2.2.2.1.1⟩

/-- **`noReadStale`** of the raw model of `PTX95 o`, for every option (PTX-8.10.6-CAUSALITY). -/
@[stratum U]
theorem PTX95.provides_noReadStale : Provides (PTX95 P O o) .noReadStale :=
  ⟨fun _ h => h.2.2.2.2.2.2.1.2⟩

/-- **`coOrd`** of the raw model of `PTX95 o`, for every option (PTX-8.10.1-COHERENCE). -/
@[stratum U]
theorem PTX95.provides_coOrd : Provides (PTX95 P O o) .coOrd :=
  ⟨fun _ h => h.2.2.1⟩

/-- **`coTotalStrong`** of the raw model of `PTX95 o`, for every option (PTX-8.9.6-CO): distinct
overlapping morally strong writes are related in coherence. -/
@[stratum U]
theorem PTX95.provides_coTotalStrong : Provides (PTX95 P O o) .coTotalStrong :=
  ⟨fun _ h w w' hne hw hw' ho hms => h.2.1.2.2.1 w w' hne hw hw' ho (.inl hms)⟩

/-- **`rmwAtomic`** of the raw model of `PTX95 o`, for every option, RMW operation, scope pair and
memory kind (R-RMW-SERIAL). -/
@[stratum U]
theorem PTX95.provides_rmwAtomic (op : PTXVocab.RMWOp) (sc : PTXVocab.ScopePair) (k : MemKind) :
    Provides (PTX95 P O o) (.rmwAtomic op sc k) :=
  ⟨fun _ h => h.2.2.2.2.2.1 k⟩

/-- **`edge barPhase`** of the raw model of `PTX95 o`, for every option (R-BAR-PHASE): a barrier
arrive precedes, in base causality, every wait of its barrier, phase and CTA. -/
@[stratum U]
theorem PTX95.provides_barPhase : Provides (PTX95 P O o) (.edge .barPhase) :=
  ⟨fun _ _ _ _ hb => .single (.inr (.inr (.inl hb)))⟩

/-- **`fenceSC`** of the raw model of `PTX95 o` at the option's own Fence-SC value, for every
option. -/
@[stratum U]
theorem PTX95.provides_fenceSC : Provides (PTX95 P O o) (.fenceSC o.fenceSC) :=
  ⟨fun _ h => h.2.2.2.2.2.2.2.2.1⟩

/-- **`ntaSem syn`** of the raw model of `PTX95 o` when `o.nta` is `syntactic` (R-NTA-SYNTACTIC). -/
@[stratum U]
theorem PTX95.provides_ntaSyn (hn : o.nta = .syntactic) : Provides (PTX95 P O o) (.ntaSem .syn) :=
  ⟨fun X h => by
    have h' := h.2.2.2.2.2.2.2.2.2.2
    rw [hn] at h'
    exact h'⟩

/-- **`ntaSem sem`** of the raw model of `PTX95 o` when `o.nta` is `semantic` (PTX-8.10.4-NTA). -/
@[stratum U]
theorem PTX95.provides_ntaSem (hn : o.nta = .semantic) : Provides (PTX95 P O o) (.ntaSem .sem) :=
  ⟨fun X h => by
    have h' := h.2.2.2.2.2.2.2.2.2.2
    rw [hn] at h'
    exact h'⟩

/-- **The law `chain` holds on every execution** under `PTX95 o`, for every program,
observations, option, endpoint rule and launch, consistent or not (PTX ISA 9.5 §8.9.5,
R-SAMEADDR): a base causality path whose ends meet the endpoint rule is
proxy-preserved base causality (`Cand.ppBase_iff`), so causality order. -/
@[stratum U]
theorem PTX95.holds_chain (ep : PTXVocab.EndpointRule) {L : Launch} (X : (ptxSpace P O).Exec L) :
    (PTX95 P O o).Holds (.chain ep) X :=
  fun a b hb he => .inl ((Cand.ppBase_iff X.1 _ a b).2 ⟨hb, ep, he⟩)

/-- **`chain`** of the raw model of `PTX95 o`, for every program, observations, option and
endpoint rule (PTX ISA 9.5 §8.9.5, R-SAMEADDR; audit GPU-01): it holds on every execution
(`PTX95.holds_chain`). -/
@[stratum U]
theorem PTX95.provides_chain (ep : PTXVocab.EndpointRule) : Provides (PTX95 P O o) (.chain ep) :=
  ⟨fun X _ => PTX95.holds_chain ep X⟩

/-- `X.AcrossBar fp a b` (B149): a base causality path from `a` to `b` crosses a barrier: `a` is,
or precedes in base causality, an arrive that synchronizes with a wait (`BarSW`, R-BAR-PHASE)
that is, or precedes in base causality, `b`. -/
def PTX.Cand.AcrossBar (X : PTX.Cand) (fp : FenceProxy) (a b : X.E) : Prop :=
  ∃ x y, X.BarSW x y ∧ (a = x ∨ X.Base fp a x) ∧ (y = b ∨ X.Base fp y b)

/-- **`Cand.AcrossBar` grows with program order and the Fence-SC order**, for every
candidate, two reorderings of it (`PTX.Cand.reorder`), fence proxy reading and events
(`PTX.Cand.reorder_base`). -/
@[stratum U]
theorem PTX.Cand.reorder_acrossBar {X : PTX.Cand} {po co sc po' co' sc' : X.E → X.E → Prop}
    {fp : FenceProxy} (hpo : ∀ a b, po a b → po' a b) (hsc : ∀ a b, sc a b → sc' a b) {a b : X.E}
    (h : (X.reorder po co sc).AcrossBar fp a b) : (X.reorder po' co' sc').AcrossBar fp a b :=
  let ⟨x, y, hxy, hax, hyb⟩ := h
  ⟨x, y, hxy, hax.imp_right (PTX.Cand.reorder_base hpo hsc),
    hyb.imp_right (PTX.Cand.reorder_base hpo hsc)⟩

/-- What the steps of ordering witnesses mean for `PTX95 P O o` (B149): `chain ep` stands for base causality among reached events (of the candidate
restricted to its reached events, `Cand.restrict` at `Replay.Reached` at `Cand.PreservedRfBar`)
between two reached events that meet the endpoint rule `ep` there (PTX ISA 9.5 §8.9.5), which is
proxy-preserved base causality there (`Cand.ppBase_iff`), so in `PTX95`'s order (`Cand.RCause`);
`edge barPhase` stands for a path among reached events across a barrier (`Cand.AcrossBar`)
between two reached events that meet some endpoint rule, whose barrier synchronization
(`Cand.BarSW`) is a base causality edge there, so in `PTX95`'s order too. Both ends are reached
since audit 116 H2, as `PTX95`'s order requires: barrier synchronization and the acquire
pattern of the restriction can end at an unreached event. Neither needs its law: before audit 115 H1 the steps stood for base
causality of the whole candidate, and `chain ep` and `edge barPhase` put it in causality order of
the whole candidate (`Cand.Cause`), which an unreached `fence.sc` can make larger than the order
among reached events. The other edge kinds stand for no relation: the transcription models none of
them, and their laws hold of no execution (`Cand.holds`). A candidate has no cluster barrier
event (`clusterBarPhase`), no asynchronous job or job wait (`localJobWait`), no launch, stream,
graph or kernel start and end event (`launch`) and no `launch_dependents` (`pdlTrigger`); it has
fences that name proxies, but no law orders one proxy's operations before another's through them
(`proxyFence`; the alias proxy fence is the endpoint rule `alias`); and it has no protocol word
(`pollExit`). -/
@[stratum U]
def PTX95.stepMeaning (P : Prog) (O : SpaceObs P) (o : PTXOptions) :
    StepMeaning (PTX95 P O o) where
  rel X s _ a b := match s with
    | .chain ep => Replay.Reached X.1.PreservedRfBar a ∧ Replay.Reached X.1.PreservedRfBar b ∧
        (X.1.restrict (Replay.Reached X.1.PreservedRfBar)).Base o.fenceProxy a b ∧
        (X.1.restrict (Replay.Reached X.1.PreservedRfBar)).EndpointOK o.fenceProxy ep a b
    | .edge .barPhase => Replay.Reached X.1.PreservedRfBar a ∧
        Replay.Reached X.1.PreservedRfBar b ∧
        (X.1.restrict (Replay.Reached X.1.PreservedRfBar)).AcrossBar o.fenceProxy a b ∧
        ∃ ep, (X.1.restrict (Replay.Reached X.1.PreservedRfBar)).EndpointOK o.fenceProxy ep a b
    | .edge _ => False
  sound X s _ _ a b hr := by
    cases s with
    | chain ep =>
      exact ⟨hr.1, hr.2.1, .inl ((Cand.ppBase_iff (X.1.restrict (Replay.Reached
        X.1.PreservedRfBar)) _ a b).2 ⟨hr.2.2.1, ep, hr.2.2.2⟩)⟩
    | edge k =>
      cases k with
      | barPhase =>
        obtain ⟨ha, hb', ⟨x, y, hxy, hax, hyb⟩, ep, he⟩ := hr
        have hb : (X.1.restrict (Replay.Reached X.1.PreservedRfBar)).Base o.fenceProxy x y :=
          .single (.inr (.inr (.inl hxy)))
        refine ⟨ha, hb', .inl
          ((Cand.ppBase_iff (X.1.restrict (Replay.Reached X.1.PreservedRfBar)) _ a b).2
            ⟨?_, ep, he⟩)⟩
        rcases hax with rfl | hax <;> rcases hyb with rfl | hyb
        exacts [hb, Relation.TransGen.trans hb hyb, Relation.TransGen.trans hax hb,
          Relation.TransGen.trans (Relation.TransGen.trans hax hb) hyb]
      | _ => exact (hr : False).elim

/-- **`PTX95`'s meaning of `ordAcyclic` gives the shared one** (audit GPU-03), for every program,
observations and option: its order is causality order among reached events at every location
(`Cand.RCause`), which lies in causality order (`Cand.RCause.cause`), and the law
says that causality order is acyclic, so its order is acyclic (`Contract.OrdAcyclic`). -/
@[stratum U]
theorem PTX95.lawSound : LawSound (PTX95 P O o) :=
  ⟨fun _ h _ a hc => h a (Relation.TransGen.mono (by intro x y h; exact Cand.RCause.cause h) a a hc)⟩

/-- **Every edge of a path of `PTX95`'s order has reached ends**, for every
program, observations, option, launch, execution, location and events: a path of
`(PTX95 P O o).ord X ℓ` (`Relation.TransGen`) is one of its edges between events that are
reached (`Replay.Reached` at `Cand.PreservedRfBar`, `Cand.RCause.reached`). Before audit 116 H2
a path between two reached events could pass through an unreached acquire load
(scratch/s117/a/verify/R116-H2.lean, GPUCoreTest/PTXRace.lean's `relAcq`). -/
@[stratum U]
theorem PTX95.ord_path_reached {L : Launch} {X : (ptxSpace P O).Exec L} {ℓ : (ptxSpace P O).Loc}
    {a b : (ptxSpace P O).Ev X} (h : Relation.TransGen ((PTX95 P O o).ord X ℓ) a b) :
    Relation.TransGen (fun x y => (PTX95 P O o).ord X ℓ x y ∧
      Replay.Reached X.1.PreservedRfBar x ∧ Replay.Reached X.1.PreservedRfBar y) a b :=
  Relation.TransGen.mono (fun _ _ h => ⟨h, Cand.RCause.reached h⟩) a b h

/-- **Every event on a path of `PTX95`'s order is reached**, for every program,
observations, option, launch, execution, location and events: when `PTX95`'s order has a path
from `a` to `b`, every event `c` that the order leads to from `a` in zero or more steps, so `a`
and every event of the path, is reached (`Replay.Reached` at `Cand.PreservedRfBar`). -/
@[stratum U]
theorem PTX95.ord_path_mem_reached {L : Launch} {X : (ptxSpace P O).Exec L}
    {ℓ : (ptxSpace P O).Loc} {a b c : (ptxSpace P O).Ev X}
    (h : Relation.TransGen ((PTX95 P O o).ord X ℓ) a b)
    (hc : Relation.ReflTransGen ((PTX95 P O o).ord X ℓ) a c) :
    Replay.Reached X.1.PreservedRfBar c := by
  rcases hc.cases_tail with rfl | ⟨d, -, hd⟩
  · induction h with
    | single h => exact (Cand.RCause.reached h).1
    | tail _ _ ih => exact ih
  · exact (Cand.RCause.reached hd).2

attribute [instance] PTX95.provides_noReadFuture PTX95.provides_noReadStale PTX95.provides_coOrd
  PTX95.provides_coTotalStrong PTX95.provides_rmwAtomic PTX95.provides_barPhase
  PTX95.provides_fenceSC PTX95.provides_chain PTX95.lawSound

/-- **The surviving laws of `PTX95 o` hold raw**, for every option: serial atomics on every memory
kind (R-RMW-SERIAL). -/
@[stratum U]
theorem PTX95.survivorsRaw : (PTX95 P O o).SurvivorsRaw := by
  intro l hl L X hX
  obtain ⟨k, -, rfl⟩ := List.mem_map.1 hl
  exact hX.2.2.2.2.2.1 k

/-- **R-MIXED-RAW's applicability for `PTX95`** (REDESIGN.md 4.1, `applies_of_raw`), for every
option: when no raw execution of `PTX95 o` at `L` under `N` has a mixed-size race of the contract
(`Contract.MixedSizeRace`, not `PTX.Cand.MixedRace`), `PTX95Raw o N` applies at
`L`. -/
@[stratum U]
theorem PTX95Raw.applies_of_raw {N : NumRules} {L : Launch}
    (h : ∀ X ∈ (Ax (PTX95 P O o) N).execs L, ¬ (PTX95 P O o).MixedSizeRace X) :
    (PTX95Raw P O o N).Applies L :=
  GPUCore.applies_of_raw h

/-- **No admitted execution of a launch at which `PTX95Raw o N` applies has a mixed-size race of
`PTX95Raw o N`** (R-MIXED-RAW), for every program, observations, option, numeric
rules and launch: its applicability (`Contract.NoRawMixedRace`) excludes the mixed-size races of
the contract itself on its raw executions (`Ax`), and a hardware execution (`Hw`) of a launch at
which it applies is raw (`Hw_sub_Ax`). -/
@[stratum U]
theorem PTX95Raw.not_mixedSizeRace_of_applies {N : NumRules} {L : Launch}
    (h : (PTX95Raw P O o N).Applies L) :
    (∀ X ∈ (Ax (PTX95Raw P O o N) N).execs L, ¬ (PTX95Raw P O o N).MixedSizeRace X) ∧
      ∀ X ∈ (Hw (PTX95Raw P O o N) N).execs L, ¬ (PTX95Raw P O o N).MixedSizeRace X :=
  ⟨h, fun X hX => h X (Hw_sub_Ax h hX)⟩

/-! ## `SizeCert`: applicability without any axiom -/

namespace PTX

/-- The rf-free order of `X`: the transitive closure of program order and barrier
synchronization, which no read decides. -/
def Cand.RfFree (X : Cand) : X.E → X.E → Prop :=
  Relation.TransGen fun a b => X.po a b ∨ X.BarSW a b

/-- The label `l` acts in the generic proxy: it names it, or names none. -/
def Label.Generic (l : Label) : Prop := l.proxy = none ∨ l.proxy = some .generic

/-- **A size certificate** for `P` (REDESIGN.md 4.1's `SizeCert`, as a proposition): in every
candidate at every launch, two conflicting events that overlap partially act in the generic proxy
and are ordered by the rf-free order. REDESIGN.md's granule and region conditions and its
`check : Bool` are not transcribed. `@[stratum U]`: `#lint_release` waives its projection
`SizeCert.ordered` only because the rules run on `SizeCert` itself. -/
@[stratum U]
structure SizeCert (P : Prog) : Prop where
  /-- Partially overlapping conflicting events act in the generic proxy through one view
  (`Label.view`) and are rf-free ordered. -/
  ordered : ∀ L X, P.cands L X → ∀ a b ℓ, X.Conflict a b ℓ → X.PartialOverlap a b →
    (X.lab a).Generic ∧ (X.lab b).Generic ∧ (X.lab a).view = (X.lab b).view ∧
      (X.RfFree a b ∨ X.RfFree b a)

/-- The rf-free order lies in base causality, for every fence proxy reading. -/
@[stratum U]
theorem Cand.rfFree_base (X : Cand) (fp : FenceProxy) {a b : X.E} (h : X.RfFree a b) :
    X.Base fp a b := by
  induction h with
  | single h => exact .single (h.imp id fun hb => .inr (.inl hb))
  | tail _ h ih => exact ih.tail (h.imp id fun hb => .inr (.inl hb))

/-- A generic memory operation acts in the generic proxy under every fence proxy reading. -/
theorem Label.actsIn_generic (l : Label) (fp : FenceProxy) (hm : l.IsMem) (hg : l.Generic) :
    l.actsIn fp = some .generic := by
  have hk : l.kind ≠ .fence := by
    rintro hk
    rcases hm with (h | h) | (h | h) <;> rw [hk] at h <;> cases h
  rcases hg with hg | hg
  · unfold Label.actsIn
    rw [hg]
    cases hkk : l.kind <;> cases fp <;> simp_all
  · unfold Label.actsIn
    rw [hg]

/-- Generic overlapping events of one view (`Label.view`) ordered by the rf-free order are ordered
by causality order, for every option. Audit 104 F6: two aliases, of two views, need an alias
proxy fence (GPUCoreTest/PTXAlias.lean `fenced_rfFree_not_cause`). -/
@[stratum U]
theorem Cand.cause_of_rfFree (X : Cand) (fp : FenceProxy) (cs : CausalityShape) {a b : X.E}
    (ho : (X.lab a).Overlap (X.lab b)) (hv : (X.lab a).view = (X.lab b).view)
    (ga : (X.lab a).Generic) (gb : (X.lab b).Generic) (h : X.RfFree a b) : X.Cause fp cs a b := by
  obtain ⟨ℓ, ha, hb⟩ := ho
  exact .inl ⟨X.rfFree_base fp h, ⟨ℓ, ha, hb⟩,
    .inl ⟨hv, .inl ⟨(X.lab a).actsIn_generic fp ha.1 ga, (X.lab b).actsIn_generic fp hb.1 gb⟩⟩⟩

/-- **An rf-free path between two distinct reached events is one of the candidate restricted to
its reached events**, for every candidate whose program order is transitive (the
named premise `ht`) and two distinct reached events (`Replay.Reached` at `Cand.PreservedRfBar`):
the path's program-order steps merge into one between barrier arrives and waits, and an arrive, a
wait and an event before either in program order are reached when the next event is (a barrier
synchronization and a program-order edge to or from a barrier are waits,
`Cand.PreservedRfBar`). Without `ht` the path could pass through an unreached plain access. -/
@[stratum U]
theorem Cand.RfFree.restrict {X : Cand} (ht : ∀ a b c : X.E, X.po a b → X.po b c → X.po a c)
    {a b : X.E} (h : X.RfFree a b) (hne : a ≠ b) (ha : Replay.Reached X.PreservedRfBar a)
    (hb : Replay.Reached X.PreservedRfBar b) :
    (X.restrict (Replay.Reached X.PreservedRfBar)).RfFree a b := by
  have np : ∀ e, (X.lab e).kind = .barWait ∨ (X.lab e).kind = .barArrive →
      ¬ (X.lab e).Plain := by
    rintro e hk (h | h) <;> rcases hk with hk | hk <;> rw [hk] at h <;> cases h
  have key : ∀ y, Relation.ReflTransGen (fun a b => X.po a b ∨ X.BarSW a b) y b →
      ∀ x, (x = y ∨ X.po x y) → (¬ (X.lab x).Plain ∨ Replay.Reached X.PreservedRfBar x) →
        Replay.Reached X.PreservedRfBar x ∧ Relation.ReflTransGen
          (fun a b => (X.restrict (Replay.Reached X.PreservedRfBar)).po a b ∨
            (X.restrict (Replay.Reached X.PreservedRfBar)).BarSW a b) x b := by
    intro y hy
    induction hy using Relation.ReflTransGen.head_induction_on with
    | refl =>
      rintro x (rfl | hxb) hx
      · exact ⟨hb, .refl⟩
      · have hxr : Replay.Reached X.PreservedRfBar x :=
          hx.elim (fun hp => Replay.Reached.of_rel (.inl ⟨hxb, .inl hp⟩) hb) id
        exact ⟨hxr, .single (.inl ⟨hxr, hb, hxb⟩)⟩
    | head hyz _ ih =>
      rcases hyz with hyz | hyz
      · rintro x hx hxr
        exact ih x (.inr (hx.elim (fun e => e ▸ hyz) fun hxy => ht _ _ _ hxy hyz)) hxr
      · obtain ⟨hzr, hzb⟩ := ih _ (.inl rfl) (.inl (np _ (.inl hyz.2.1)))
        have hyr := Replay.Reached.of_rel (.inr (.inr (.inl (.inl hyz)))) hzr
        rintro x (rfl | hxy) -
        · exact ⟨hyr, .head (.inr hyz) hzb⟩
        · have hxr := Replay.Reached.of_rel (.inl ⟨hxy, .inr (.inl (np _ (.inr hyz.1)))⟩) hyr
          exact ⟨hxr, .head (.inl ⟨hxr, hyr, hxy⟩) (.head (.inr hyz) hzb)⟩
  obtain ⟨-, h'⟩ := key a h.to_reflTransGen a (.inl rfl) (.inr ha)
  exact (Relation.reflTransGen_iff_eq_or_transGen.1 h').resolve_left (Ne.symm hne)

/-! ### Single granules (BUGS.md B120) -/

/-- The label `l` accesses one whole granule of one region, under the region map `reg` (from bytes
to regions) and the granule sizes `gran` (from regions to numbers of bytes): every byte it accesses
lies in the region of its first byte, its first byte is a multiple of that region's granule size,
and its number of bytes is that size. -/
def Label.InGranule (l : Label) (reg gran : ℕ → ℕ) : Prop :=
  (∀ ℓ, l.Byte ℓ → reg ℓ = reg l.addr) ∧ l.addr % gran (reg l.addr) = 0 ∧
    l.size = gran (reg l.addr)

/-- Two multiples `x` and `y` of `g` whose ranges of `g` numbers from them share the number `ℓ` are
equal. -/
private theorem eq_of_aligned {g x y ℓ : ℕ} (hx : x % g = 0) (hy : y % g = 0) (h₁ : x ≤ ℓ)
    (h₂ : ℓ < x + g) (h₃ : y ≤ ℓ) (h₄ : ℓ < y + g) : x = y := by
  obtain ⟨p, rfl⟩ := Nat.dvd_of_mod_eq_zero hx
  obtain ⟨q, rfl⟩ := Nat.dvd_of_mod_eq_zero hy
  have hlt : ∀ {p q : ℕ}, p < q → g * q ≤ ℓ → ℓ < g * p + g → False := fun {p q} h ha hb => by
    have := Nat.mul_le_mul_left g (Nat.succ_le_of_lt h)
    rw [Nat.mul_succ] at this
    omega
  rcases Nat.lt_trichotomy p q with h | h | h
  · exact (hlt h h₃ h₂).elim
  · rw [h]
  · exact (hlt h h₁ h₄).elim

/-- Two labels that each access one whole granule of one region, under the same region map and
granule sizes, and that overlap, access the same bytes. -/
theorem Label.sameBytes_of_inGranule {reg gran : ℕ → ℕ} {l l' : Label}
    (h : l.InGranule reg gran) (h' : l'.InGranule reg gran) (ho : l.Overlap l') :
    l.SameBytes l' := by
  obtain ⟨ℓ, hb, hb'⟩ := ho
  obtain ⟨hr, ha, hs⟩ := h
  obtain ⟨hr', ha', hs'⟩ := h'
  have hg : gran (reg l'.addr) = gran (reg l.addr) := by rw [← hr ℓ hb, ← hr' ℓ hb']
  obtain ⟨-, h₁, h₂⟩ := hb
  obtain ⟨-, h₃, h₄⟩ := hb'
  rw [hg] at ha' hs'
  rw [hs] at h₂
  rw [hs'] at h₄
  have he := eq_of_aligned ha ha' h₁ h₂ h₃ h₄
  exact ⟨he, hs.trans hs'.symm⟩

/-- `P` accesses memory in single granules under the region map `reg` and the granule sizes
`gran`: every memory event of every candidate of `P` at every launch accesses one whole granule of
one region (`Label.InGranule`). This strengthens REDESIGN.md 4.1's granule and region condition,
which lets an access touch several whole granules; its frozen-read condition and `check` are not
transcribed. -/
def Prog.SingleGranule (P : Prog) (reg gran : ℕ → ℕ) : Prop :=
  ∀ L X, P.cands L X → ∀ e, (X.lab e).IsMem → (X.lab e).InGranule reg gran

/-- **A size certificate from single granules** (BUGS.md B120): a program that accesses memory in
single granules under some region map and granule sizes (`Prog.SingleGranule`) has a size
certificate, since two of its events that overlap access the same bytes, so no conflicting pair of
them overlaps partially. -/
@[stratum U]
theorem SizeCert.of_singleGranule {P : Prog} {reg gran : ℕ → ℕ} (h : P.SingleGranule reg gran) :
    SizeCert P :=
  ⟨fun L X hX a b _ hc hp =>
    absurd (Label.sameBytes_of_inGranule (h L X hX a hc.2.1.1) (h L X hX b hc.2.2.1.1) hp.1) hp.2⟩

/-- **A size certificate excludes the mixed-size races of raw causality order** (`Cand.MixedRace`),
for every program with a size certificate, fence proxy reading, shape, launch and candidate: the
strength of `applies_of_sizeCert` before audit 116 H1, when `PTX95`'s applicability
(`NoMixedRace`) excluded these races. -/
@[stratum U]
theorem SizeCert.not_mixedRace {P : Prog} (c : SizeCert P) (fp : FenceProxy) (cs : CausalityShape)
    (L : Launch) (X : Cand) (hX : P.cands L X) : ¬ X.MixedRace fp cs := by
  rintro ⟨a, b, ℓ, hc, hp, h₁, h₂, -⟩
  obtain ⟨ga, gb, hv, hab | hba⟩ := c.ordered L X hX a b ℓ hc hp
  · exact h₁ (X.cause_of_rfFree _ _ hp.1 hv ga gb hab)
  · obtain ⟨ℓ', h₁', h₂'⟩ := hp.1
    exact h₂ (X.cause_of_rfFree _ _ ⟨ℓ', h₂', h₁'⟩ hv.symm gb ga hba)

end PTX

/-- **PTX applicability at one launch without any axiom**: a size certificate for
`P` gives `PTX95 o` at the launch `L`, for every observations and option, when the program order
of every candidate of `P` at `L` is transitive (the named premise `ht`, read at `L` only): the
rf-free order of two reached events is then one among reached events (`Cand.RfFree.restrict`), so
they are ordered by `Cand.RCause`. A well-formed candidate's program order is transitive
(`Cand.WellFormed.poOrder`), but the candidates of a program need not be well formed, so `ht`
stays a premise; it holds of every interleaving (`PTX.Interleaving.po_trans`) and of every
candidate of a thread semantics (`PTX.Prog.ofSem_po_trans`, GPUCore/PTXThreads.lean). -/
@[stratum U]
theorem applies_of_sizeCert_at (c : SizeCert P) (L : Launch)
    (ht : ∀ X, P.cands L X → ∀ a b d : X.E, X.po a b → X.po b d → X.po a d)
    (o : PTXOptions) : (PTX95 P O o).Applies L := by
  rintro X hX ⟨a, b, ℓ, ⟨hc, ha, hb⟩, hp, h₁, h₂, -⟩
  obtain ⟨ga, gb, hv, hab | hba⟩ := c.ordered L X hX a b ℓ hc hp
  · exact h₁ ⟨ha, hb, (X.restrict (Replay.Reached X.PreservedRfBar)).cause_of_rfFree _ _ hp.1 hv
      ga gb (hab.restrict (ht X hX) hc.1 ha hb)⟩
  · obtain ⟨ℓ', h₁', h₂'⟩ := hp.1
    exact h₂ ⟨hb, ha, (X.restrict (Replay.Reached X.PreservedRfBar)).cause_of_rfFree _ _
      ⟨ℓ', h₂', h₁'⟩ hv.symm gb ga (hba.restrict (ht X hX) (Ne.symm hc.1) hb ha)⟩

/-- **PTX applicability without any axiom** (REDESIGN.md 4.1, `applies_of_sizeCert`): a size
certificate for `P` gives `PTX95 o` at every launch, for every option, when the program order of
every candidate of `P` is transitive (the named premise `ht`), by `applies_of_sizeCert_at` at
each launch. Audit 116 H1 added `ht` with the reached reading of `NoMixedRace`; the strength
before it, without `ht`, is `SizeCert.not_mixedRace`. Audit 117 M7: `applies_of_sizeCert_at`
asks `ht` at the one launch only, and `applies_of_singleGranule` asks none. -/
@[stratum U]
theorem applies_of_sizeCert (c : SizeCert P)
    (ht : ∀ L X, P.cands L X → ∀ a b d : X.E, X.po a b → X.po b d → X.po a d)
    (o : PTXOptions) (L : Launch) : (PTX95 P O o).Applies L :=
  applies_of_sizeCert_at c L (ht L) o

/-- **PTX applicability from single granules, with no premise** (BUGS.md B120): a
program that accesses memory in single granules under some region map and granule sizes
(`PTX.Prog.SingleGranule`) gives `PTX95 o` at every launch, for every observations and option:
two of its events that overlap access the same bytes (`PTX.Label.sameBytes_of_inGranule`), so no
conflicting pair overlaps partially. `applies_of_sizeCert` at `PTX.SizeCert.of_singleGranule`
asks transitive program order besides. -/
@[stratum U]
theorem applies_of_singleGranule {reg gran : ℕ → ℕ} (h : P.SingleGranule reg gran)
    (o : PTXOptions) (L : Launch) : (PTX95 P O o).Applies L := by
  rintro X hX ⟨a, b, ℓ, ⟨hc, -, -⟩, hp, -⟩
  exact hp.2 (PTX.Label.sameBytes_of_inGranule (h L X hX a hc.2.1.1) (h L X hX b hc.2.2.1.1) hp.1)

/-! ## The option order (REDESIGN.md 4.6) -/

namespace PTXOptions

/-- The rank of a Fence-SC option in the order: none, then causality (which relates no fences,
`PTX.Cand.fenceSCAx_cause`), then base causality. -/
def fenceSCRank : FenceSCBase → ℕ
  | .absent => 0
  | .full => 1
  | .base => 2

/-- Equal ranks are equal Fence-SC options. -/
theorem fenceSCRank_inj {a b : FenceSCBase} (h : fenceSCRank a = fenceSCRank b) : a = b := by
  cases a <;> cases b <;> first | rfl | (simp [fenceSCRank] at h)

/-- **The option order** (REDESIGN.md 4.6), field by field and proved by `PTX95.anti`,
`PTX95.race_anti` and `PTX95.mixed_anti`: `scPerLoc` derived below separate; `fenceProxy` and
`causality` equal; `fenceSC` by `fenceSCRank`; `scOrderFix` `none` below both `some` values; and
`nta` absent below syntactic and semantic. -/
structure Le (o o' : PTXOptions) : Prop where
  /-- `scPerLoc`: derived, or equal. -/
  scPerLoc : o.scPerLoc = .derived ∨ o.scPerLoc = o'.scPerLoc
  /-- `fenceProxy`: equal. -/
  fenceProxy : o.fenceProxy = o'.fenceProxy
  /-- `causality`: equal. -/
  causality : o.causality = o'.causality
  /-- `fenceSC`: no higher rank. -/
  fenceSC : fenceSCRank o.fenceSC ≤ fenceSCRank o'.fenceSC
  /-- `scOrderFix`: `none`, or equal. -/
  scOrderFix : o.scOrderFix = none ∨ o.scOrderFix = o'.scOrderFix
  /-- `nta`: absent, or equal. -/
  nta : o.nta = .absent ∨ o.nta = o'.nta

/-- A field that is the least value or equal, twice, is the least value or equal. -/
theorem orEq_trans {α : Type} {a b c d : α} (h : a = d ∨ a = b) (h' : b = d ∨ b = c) :
    a = d ∨ a = c := by
  rcases h with h | h
  · exact .inl h
  · subst h
    exact h'

/-- A field that is the least value or equal, both ways, is equal. -/
theorem orEq_antisymm {α : Type} {a b c : α} (h : a = c ∨ a = b) (h' : b = c ∨ b = a) :
    a = b := by
  rcases h with h | h
  · rcases h' with h' | h'
    · exact h.trans h'.symm
    · exact h'.symm
  · exact h

/-- The option order is a partial order. -/
instance : PartialOrder PTXOptions where
  le := Le
  le_refl _ := ⟨.inr rfl, rfl, rfl, Nat.le_refl _, .inr rfl, .inr rfl⟩
  le_trans _ _ _ h h' := ⟨orEq_trans (Le.scPerLoc h) (Le.scPerLoc h'),
    (Le.fenceProxy h).trans (Le.fenceProxy h'), (Le.causality h).trans (Le.causality h'),
    Nat.le_trans (Le.fenceSC h) (Le.fenceSC h'), orEq_trans (Le.scOrderFix h) (Le.scOrderFix h'),
    orEq_trans (Le.nta h) (Le.nta h')⟩
  le_antisymm a b h h' := by
    have e₁ := orEq_antisymm (Le.scPerLoc h) (Le.scPerLoc h')
    have e₄ := fenceSCRank_inj (Nat.le_antisymm (Le.fenceSC h) (Le.fenceSC h'))
    have e₅ := orEq_antisymm (Le.scOrderFix h) (Le.scOrderFix h')
    have e₆ := orEq_antisymm (Le.nta h) (Le.nta h')
    have e₂ := Le.fenceProxy h
    have e₃ := Le.causality h
    cases a
    cases b
    simp only [PTXOptions.mk.injEq]
    exact ⟨e₁, e₂, e₃, e₄, e₅, e₆⟩

/-- The least option with the fence proxy reading `fp` and the causality shape `cs`: SC per
location derived, no Fence-SC axiom, no SC-order axioms and no No-Thin-Air. No option is least
outright, since the order relates only equal `fenceProxy` and `causality` values. -/
def bot (fp : FenceProxy) (cs : CausalityShape) : PTXOptions :=
  ⟨.derived, fp, cs, .absent, none, .absent⟩

/-- `bot` is below every option with its `fenceProxy` and `causality`. -/
theorem bot_le (o : PTXOptions) : bot o.fenceProxy o.causality ≤ o :=
  ⟨.inl rfl, rfl, rfl, Nat.zero_le _, .inl rfl, .inl rfl⟩

/-- The maximal option above `o`: SC per location separate, `o`'s fence proxy and causality shape,
Fence-SC over base causality, `o`'s SC-order variant (the original when `o` has none), and `o`'s
No-Thin-Air (syntactic when `o` has none). -/
def top (o : PTXOptions) : PTXOptions :=
  ⟨.separate, o.fenceProxy, o.causality, .base, some (o.scOrderFix.getD false),
    if o.nta = .semantic then .semantic else .syntactic⟩

/-- Every option is below its `top`. -/
theorem le_top (o : PTXOptions) : o ≤ o.top := by
  refine ⟨?_, rfl, rfl, ?_, ?_, ?_⟩
  · show o.scPerLoc = .derived ∨ o.scPerLoc = .separate
    cases o.scPerLoc <;> simp
  · show fenceSCRank o.fenceSC ≤ 2
    cases o.fenceSC <;> simp [fenceSCRank]
  · show o.scOrderFix = none ∨ o.scOrderFix = some (o.scOrderFix.getD false)
    cases o.scOrderFix <;> simp
  · show o.nta = .absent ∨ o.nta = if o.nta = .semantic then .semantic else .syntactic
    cases o.nta <;> simp

/-- An option whose SC per location is separate, whose Fence-SC is over base causality, and which
has SC-order axioms and No-Thin-Air is maximal: an option above it is equal to it. -/
theorem eq_of_le {t o' : PTXOptions} (hs : t.scPerLoc = .separate) (hf : t.fenceSC = .base)
    (hb : t.scOrderFix ≠ none) (hn : t.nta ≠ .absent) (h : t ≤ o') : o' = t := by
  have e₁ : t.scPerLoc = o'.scPerLoc := (Le.scPerLoc h).resolve_left (by rw [hs]; decide)
  have e₄ : t.fenceSC = o'.fenceSC := by
    have h₄ := Le.fenceSC h
    rw [hf] at h₄ ⊢
    cases hh : o'.fenceSC <;> simp [hh, fenceSCRank] at h₄ ⊢
  have e₅ : t.scOrderFix = o'.scOrderFix := (Le.scOrderFix h).resolve_left hb
  have e₆ : t.nta = o'.nta := (Le.nta h).resolve_left hn
  have e₂ := Le.fenceProxy h
  have e₃ := Le.causality h
  cases t
  cases o'
  simp only [PTXOptions.mk.injEq]
  exact ⟨e₁.symm, e₂.symm, e₃.symm, e₄.symm, e₅.symm, e₆.symm⟩

/-- Every `top` is maximal: an option above it is equal to it. -/
theorem top_maximal (o o' : PTXOptions) (h : o.top ≤ o') : o' = o.top := by
  refine eq_of_le rfl rfl (Option.some_ne_none _) ?_ h
  show (if o.nta = .semantic then NTA.semantic else .syntactic) ≠ .absent
  split <;> decide

/-- The maximal options (REDESIGN.md 4.6): SC per location separate, Fence-SC over base causality,
either SC-order variant and either No-Thin-Air, for each fence proxy reading and causality
shape. -/
def tops : Finset PTXOptions :=
  (do
    let fp ← [FenceProxy.generic, .notGeneric]
    let cs ← [CausalityShape.rfFr, .rfCoFr]
    let b ← [false, true]
    let n ← [NTA.syntactic, .semantic]
    pure (⟨.separate, fp, cs, .base, some b, n⟩ : PTXOptions)).toFinset

/-- The `top` of every option is one of `tops`. -/
theorem top_mem (o : PTXOptions) : o.top ∈ tops := by
  obtain ⟨s, fp, cs, f, b, n⟩ := o
  show (⟨.separate, fp, cs, .base, some (b.getD false),
    if n = .semantic then .semantic else .syntactic⟩ : PTXOptions) ∈ tops
  clear s f
  simp only [tops, List.mem_toFinset]
  rcases b with _ | (_ | _) <;> cases fp <;> cases cs <;> cases n <;> decide

/-- Every option lies below one of `tops`. -/
theorem exists_top (o : PTXOptions) : ∃ t ∈ tops, o ≤ t :=
  ⟨o.top, o.top_mem, o.le_top⟩

end PTXOptions

section HangCert

variable {S : ExecSpace}

/-- **A countermodel certificate at every member of `PTXOptions.tops`** (REDESIGN.md 4.6 and 6.4:
one witness checked at every top; audit GPU-08): one admitted launch and one
execution of it that is an execution of `Sem o` at every top `o`, and is maximal, fair under
`PM`, not complete and not killed. `Hangs (Sem o) Sp PM` at each top separately lets each top
have its own launch and execution, since `Hangs` is existential. Maximality, fairness,
completion and kills are properties of the execution in `S`, not of `Sem o`, so only being an
execution is checked per top. -/
structure HangCert (Sem : PTXOptions → Semantics S) (Sp : Spec S) (PM : ProgressModel S) where
  /-- The launch. -/
  L : S.Launch
  /-- The launch is admitted. -/
  admits : L ∈ Sp.admits
  /-- The execution. -/
  X : S.Exec L
  /-- The execution is one of `Sem o` at every member `o` of `PTXOptions.tops`. -/
  execs : ∀ o ∈ PTXOptions.tops, X ∈ (Sem o).execs L
  /-- The execution is maximal. -/
  maximal : X.Maximal
  /-- The execution is fair under `PM`. -/
  fair : PM.Fair X
  /-- The execution is not complete. -/
  not_complete : ¬ S.complete X
  /-- The execution is not killed. -/
  not_killed : ¬ S.killed X

/-- A hang of the family `Sem` at every member of `PTXOptions.tops` by one witness: a
`HangCert` exists. Rule R6 asks a `@[stratum L]` hang over the PTX 9.5 contract in this shape,
its family's option the contract's (GPUCore/Lint.lean). -/
def HangsAtTops (Sem : PTXOptions → Semantics S) (Sp : Spec S) (PM : ProgressModel S) : Prop :=
  Nonempty (HangCert Sem Sp PM)

/-- A certificate gives the hang at each member of `PTXOptions.tops`, for every family. -/
theorem HangCert.hangs {Sem : PTXOptions → Semantics S} {Sp : Spec S} {PM : ProgressModel S}
    (c : HangCert Sem Sp PM) {o : PTXOptions} (ho : o ∈ PTXOptions.tops) : Hangs (Sem o) Sp PM :=
  ⟨c.L, c.admits, c.X, c.execs o ho, c.maximal, c.fair, c.not_complete, c.not_killed⟩

/-- `HangsAtTops` gives the hang at every member of `PTXOptions.tops`, for every family; the
converse fails (GPUCoreTest/Lint.lean `toyFam_no_cert`). -/
theorem HangsAtTops.hangs {Sem : PTXOptions → Semantics S} {Sp : Spec S}
    {PM : ProgressModel S} (h : HangsAtTops Sem Sp PM) :
    ∀ o ∈ PTXOptions.tops, Hangs (Sem o) Sp PM :=
  fun _ ho => h.some.hangs ho

end HangCert

namespace PTX

/-- Causality order ends at a memory operation. -/
@[stratum U]
theorem Cand.cause_mem (X : Cand) {fp : FenceProxy} {cs : CausalityShape} {a b : X.E}
    (h : X.Cause fp cs a b) : (X.lab b).IsMem := by
  rcases h with ⟨_, ⟨_, _, hb⟩, _⟩ | ⟨_, _, _, ⟨_, _, hb⟩, _⟩ <;> exact hb.1

/-- **Fence-SC over causality relates no fences** (PTX ISA 9.5 §8.9.5: proxy-preserved base
causality relates memory operations only): the clause of `FenceSCBase.full` holds of every
candidate. -/
@[stratum U]
theorem Cand.fenceSCAx_cause (X : Cand) (fp : FenceProxy) (cs : CausalityShape) :
    X.FenceSCAx fp (X.Cause fp cs) := by
  intro _ f₂ _ h₂ _ hc
  have hm := X.cause_mem hc
  exfalso
  rcases hm with (h | h) | (h | h) <;> rw [h₂.1] at h <;> cases h

/-- The Fence-SC clause is antitone in `fenceSCRank`. -/
@[stratum U]
theorem Cand.fenceSCClause_anti (X : Cand) (fp : FenceProxy) (cs : CausalityShape)
    {b b' : FenceSCBase} (h : PTXOptions.fenceSCRank b ≤ PTXOptions.fenceSCRank b')
    (h' : X.FenceSCClause fp cs b') : X.FenceSCClause fp cs b := by
  cases b with
  | absent => trivial
  | full => exact X.fenceSCAx_cause fp cs
  | base =>
    cases b' with
    | base => exact h'
    | absent => simp [PTXOptions.fenceSCRank] at h
    | full => simp [PTXOptions.fenceSCRank] at h

/-- The clauses are antitone in the option order: a candidate consistent under `o'` is consistent
under every `o ≤ o'`. -/
@[stratum U]
theorem Cand.allowed_anti (X : Cand) (h : o ≤ o') (hc : X.Allowed o') : X.Allowed o := by
  have e₂ : o.fenceProxy = o'.fenceProxy := PTXOptions.Le.fenceProxy h
  have e₃ : o.causality = o'.causality := PTXOptions.Le.causality h
  unfold Cand.Allowed at hc ⊢
  rw [e₂, e₃]
  obtain ⟨wf, cd, ch, at', ra, rs, ca, spl, fsc, sco, nta⟩ := hc
  refine ⟨wf, cd, ch, at', ra, rs, ca, ?_, ?_, ?_, ?_⟩
  · intro hs
    rcases PTXOptions.Le.scPerLoc h with h₁ | h₁
    · rw [h₁] at hs
      cases hs
    · exact spl (h₁.symm.trans hs)
  · exact X.fenceSCClause_anti _ _ (PTXOptions.Le.fenceSC h) fsc
  · intro hn
    rcases PTXOptions.Le.scOrderFix h with h₁ | h₁
    · exact absurd h₁ hn
    · exact sco fun h₀ => hn (h₁.trans h₀)
  · rcases PTXOptions.Le.nta h with h₁ | h₁
    · rw [h₁]
      trivial
    · rw [h₁]
      exact nta

end PTX

/-- **The clauses of `PTX95` are antitone in the option order** (REDESIGN.md 4.6, `PTX95.anti`),
for every program, launch and candidate. -/
@[stratum U]
theorem PTX95.anti (h : o ≤ o') {L : Launch} (X : (ptxSpace P O).Exec L) :
    (PTX95 P O o').Consistent X → (PTX95 P O o).Consistent X :=
  X.1.allowed_anti h

/-- **The races of `PTX95` are antitone in the option order** (REDESIGN.md 4.6,
`PTX95.race_anti`): related options have the same `ord` and `exempt`. -/
@[stratum U]
theorem PTX95.race_anti (h : o ≤ o') {L : Launch} (X : (ptxSpace P O).Exec L) :
    (PTX95 P O o').Race X → (PTX95 P O o).Race X := by
  rw [PTX95.race_iff, PTX95.race_iff, PTXOptions.Le.fenceProxy h, PTXOptions.Le.causality h]
  exact id

/-- **The mixed-size races of `PTX95` are antitone in the option order** (REDESIGN.md 4.6,
`PTX95.mixed_anti`). -/
@[stratum U]
theorem PTX95.mixed_anti (h : o ≤ o') {L : Launch} (X : (ptxSpace P O).Exec L) :
    (PTX95 P O o').MixedSizeRace X → (PTX95 P O o).MixedSizeRace X := by
  rw [PTX95.mixedSizeRace_iff, PTX95.mixedSizeRace_iff, PTXOptions.Le.fenceProxy h,
    PTXOptions.Le.causality h]
  exact id

/-! ## Serial read-modify-writes (PTX ISA 9.5 §8.7.2) -/

namespace PTX

variable {X : Cand} {k : MemKind} {a b : X.E} {ℓ : ℕ}

/-- A serial pair `a`, `b` on `k`, swapped, is a serial pair on the memory kind of `b`. -/
theorem Cand.SerialPair.swap (h : X.SerialPair k a b) : X.SerialPair (X.lab b).mem b a := by
  obtain ⟨hne, ha, hb, ⟨ℓ, h₁, h₂⟩, hi, hi', -⟩ := h
  exact ⟨hne.symm, hb, ha, ⟨ℓ, h₂, h₁⟩, hi', hi, rfl⟩

/-- **The later of two serial read-modify-writes reads the earlier's bytes from no write before
it** (PTX ISA 9.5 §8.7.2, R-RMW-SERIAL, R-INIT-WRITE), for every candidate: if `X` satisfies
`RmwSerial k`, `a` and `b` are a serial pair on `k` and `a` precedes `b` in coherence, then `b`
reads every byte that both access from some write, and from none that precedes `a` in coherence
(so not from the initial value), and `a` reads no byte from `b` or from a write that `b` precedes
in coherence. -/
@[stratum U]
theorem Cand.rmwSerial_after (hs : X.RmwSerial k) (hp : X.SerialPair k a b) (hab : X.co a b) :
    (∀ ℓ, (X.lab a).Byte ℓ → (X.lab b).Byte ℓ → ∃ w, X.rf w b ℓ ∧ ¬ X.co w a) ∧
      ∀ ℓ w, X.rf w a ℓ → w ≠ b ∧ ¬ X.co b w := by
  obtain ⟨h₁, h₂⟩ := (hs a b hp).2 hab
  refine ⟨fun ℓ hℓ hℓ' => Classical.byContradiction fun hn => h₁ ℓ ⟨.inr hp.2.1, hℓ, ?_⟩, h₂⟩
  by_cases hw : ∃ w, X.rf w b ℓ
  · obtain ⟨w, hw⟩ := hw
    exact .inl ⟨w, hw, Classical.byContradiction fun hc => hn ⟨w, hw, fun h => hc h⟩⟩
  · exact .inr ⟨.inr hp.2.2.1, hℓ', fun w h => hw ⟨w, h⟩⟩

/-- **Two serial read-modify-writes do not both read the initial value** of a byte that both
access (PTX ISA 9.5 §8.7.2 and §8.2.6, R-RMW-SERIAL, R-INIT-WRITE), for every
candidate with serial atomics on every memory kind: whichever precedes the other in coherence,
the later reads the byte from a write (`Cand.rmwSerial_after`). -/
@[stratum U]
theorem Cand.rmw_init (hs : ∀ k, X.RmwSerial k) (hp : X.SerialPair k a b)
    (hℓ : (X.lab a).Byte ℓ) (hℓ' : (X.lab b).Byte ℓ) : ¬ (X.ReadsInit a ℓ ∧ X.ReadsInit b ℓ) := by
  rintro ⟨⟨-, -, ha⟩, -, -, hb⟩
  rcases (hs k a b hp).1 with hab | hba
  · obtain ⟨w, hw, -⟩ := (Cand.rmwSerial_after (hs k) hp hab).1 ℓ hℓ hℓ'
    exact hb w hw
  · obtain ⟨w, hw, -⟩ := (Cand.rmwSerial_after (hs _) hp.swap hba).1 ℓ hℓ' hℓ
    exact ha w hw

/-- **The later of two serial read-modify-writes reads from the earlier, from a write after it,
or from a write racing with it** (PTX ISA 9.5 §8.7.2 and §8.9.6), for every candidate and
option: if `X` satisfies the clauses of `o`, `a` and `b` are a serial pair and `a` precedes `b`
in coherence, then on every byte `ℓ` that both access, `b` reads from a write `w` that is `a`,
follows `a` in coherence, or conflicts with `a` at `ℓ` in a data race (`Racy`, which `CoDef`
keeps out of coherence). A candidate with no data race has the first two only. -/
@[stratum U]
theorem Cand.rmwSerial_source {o : PTXOptions} (h : X.Allowed o) (hp : X.SerialPair k a b)
    (hab : X.co a b) (hℓ : (X.lab a).Byte ℓ) (hℓ' : (X.lab b).Byte ℓ) :
    ∃ w, X.rf w b ℓ ∧
      (w = a ∨ X.co a w ∨ (X.Conflict w a ℓ ∧ X.Racy o.fenceProxy o.causality w a)) := by
  obtain ⟨w, hw, hn⟩ := (Cand.rmwSerial_after (h.2.2.2.2.2.1 k) hp hab).1 ℓ hℓ hℓ'
  obtain ⟨hww, -, hwb, -⟩ := h.1.1 w b ℓ hw
  refine ⟨w, hw, ?_⟩
  by_cases hwa : w = a
  · exact .inl hwa
  by_cases hr : X.Racy o.fenceProxy o.causality w a
  · exact .inr (.inr ⟨⟨hwa, hwb, hℓ, .inl hww⟩, hr⟩)
  refine .inr (.inl ((h.2.1.2.2.1 w a hwa hww (.inr hp.2.1) ⟨ℓ, hwb, hℓ⟩ ?_).resolve_left hn))
  by_contra hc
  exact hr ⟨fun h' => hc (.inr (.inl h')), fun h' => hc (.inr (.inr h')), fun h' => hc (.inl h')⟩

end PTX

end GPUCore
