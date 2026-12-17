module

public import Mathlib.Logic.Relation
public import Mathlib.Logic.Equiv.Defs
public import Mathlib.Data.Fin.Basic
public import Mathlib.Order.Fin.Basic
public import Mathlib.Data.Set.Card
import Mathlib.Order.Extension.Linear
import Mathlib.Data.Finset.Sort

/-!
# One abstract parallel machine

A machine with no vendor in it: workers, memory spaces and locations
(`Arch`), and an execution graph over them (`ExecGraph`): events, each of a worker and an operation
(`Op`: load, store, read-modify-write, compute, asynchronous copy, signal, wait, fence, exit), the
locations each event reads and writes, reads-from, program order, and the synchronization edges
(`ExecGraph.sync`: a barrier, a semaphore signal-wait pair, a fenced release-acquire pair,
whatever the instance calls one), dependencies (`ExecGraph.dep`), waiting at sync points
(`ExecGraph.waitsFor`), and copy completion (`ExecGraph.cover`). Happens-before (`ExecGraph.Hb`)
is the transitive closure of program order out of events that are not asynchronous copies, the
synchronization edges, and copy completion (`ExecGraph.HbStep`).

## Design note

What existed. GPUCore's vendor-neutral layer is `ExecSpace`, `LawVocab` and `Contract`
(GPUCore/Contract.lean): a contract names its laws (`Law`: `noReadFuture`, `noReadStale`, `coOrd`,
`ordAcyclic`, `chain`, `edge`, `rmwAtomic`, ...) over a space of executions, but a law has no
meaning shared between contracts except as the contract reads it (only `ordAcyclic` is read
alike). The candidates every memory contract is stated over are `PTX.Cand` (GPUCore/PTX95.lean):
PTX95, the HSA model (`Cand.AMDConsistent`) and sequential consistency (`Cand.SCConsistent`) are
all predicates on them, and their labels carry PTX's kinds, scopes and proxies. The law-parametric
value theorem (`Frag.ValueLaws`, GPUCore/Frag.lean; `Frag.value_of_laws`, GPUCore/ParInst.lean
since round 186, where it is this machine's at `hb`) is over `PTX.Cand` and takes the order `hb` as
a free relation.

What this module adds. A refinement, not a replacement: the laws stated once over this machine, with
one meaning, and the value theorem proved once from them. `Contract`, `PTX.Cand` and `ValueLaws`
are unchanged; GPUCore/ParInst.lean maps a candidate to a graph (`Par.candGraph`, a choice of
synchronization edges) and proves the laws there from each contract (PTX95, the HSA model, SC). The
law set:

* `ExecGraph.RfWf`: reads-from joins a write of the location to a distinct read of it;
* `ExecGraph.Publishes`, the publishing law: a read that happens after a write of its location reads
  from some write, and not from one that happens before that write;
* `ExecGraph.NoFuture`: no read reads from a write that happens after it.

These are `Laws`. Two of the three design laws are theorems of them for a race-free graph
(`ExecGraph.RaceFree`: conflicting events are ordered by happens-before): race-free runs are
sequential (`seq_of_laws`: every numbering along happens-before is a sequential order in which each
read reads from the last write of its location before it, `ExecGraph.Seq`; `par_value`, each read's
value is the one that order gives it), and atomics are atomic at every scope (`atomic_of_laws`). For
a racy graph the laws give neither: the machine has no coherence order. Atomicity of racing
read-modify-writes is a law of its own over an order the instance supplies (`RmwAtomic`, round 183
below).

The sequential order is any numbering of the events along happens-before; that one exists (a finite
graph whose happens-before has no cycle has one) follows from `Frag.exists_linear`
(declared at the end of this module since round 186; GPUCore/ParInst.lean's
`Par.ExecGraph.exists_seq`, GPUCore/Rounds.lean's `Par.Rounds.value`).

## Design note

Audit 182 H1 (B331): the sequential order above asks nothing of dependencies or barrier waits, so
it is weaker than `Frag.IsInterleaving`, which asks that dependencies go forwards and each barrier
wait follow every event it waits for. Two fields and one premise close the gap:

* `dep`, one dependency relation (the instance maps its address, data and control dependencies to
  it), and `waitsFor`, waiting at a sync point (an arrival, or an event that holds the wait back).
  Neither is an edge of happens-before: they order execution, not visibility.
* `Completes`, barrier completion as a machine notion: no cycle of happens-before steps,
  dependencies and waiting. `Schedule e` is a sequential order along which dependencies and
  waiting go forwards too; a race-free graph with the laws has one when it completes
  (`sched_of_laws`, and GPUCore/ParInst.lean's `Par.ExecGraph.exists_sched`).

An instance must prove `Completes` from its contract. PTX95 does when no cycle of
`Cand.PreservedRfBar` and the Fence-SC order exists (`Frag.base_barNeeds_acyclic`). The HSA model
does not by itself: its happens-before has no edge for an unfenced barrier, so a consistent,
race-free candidate can wait for an event that happens after the wait (GPUCore/ParInst.lean's
`Par.amd_par_value`).

Audit 182 H2 (copies): `cover c t`, the wait `t` covers the copy `c`. Program order out of a copy
is no step of happens-before; a copy happens before an event only through a wait that covers it.
So the publishing law (`Publishes`) reads `cover` for copies (GPUCoreTest/Par.lean's copy
tests).

Audit 182 H2 (B332, racing read-modify-writes): `RmwAtomic inScope ℓ mo`, over an order `mo` of
the instance (its coherence order): two distinct read-modify-writes of `ℓ` in each other's scope
are ordered by `mo`, the later reads `ℓ` from some write and from none before the earlier, and the
earlier reads it neither from the later nor from a write after it. When every write of `ℓ` is such
a read-modify-write, each reads the one just before it or the initial value (`rmw_reads_prev`), it
is as many reads-from steps deep as there are writes before it (`rmw_depth`), and so the last of
`n` increments from 0 writes `n` (`rmw_last`). The laws do not give it (GPUCoreTest/Par.lean's
`lost_not_atomic`). GPUCore/ParInst.lean proves it for PTX95 from R-RMW-SERIAL
(`Par.ptx95_rmwAtomic`), and for the HSA model, whose contract has no read-modify-write atomicity
law (R-AMD-UNSTATED), from coherence totality and R-AMD-CO-LOC (`Par.amd_rmwAtomic`).

## Design note

Audit 183 H2 (copies): copy completion is well formed (`CopyWf`): `cover` goes from a copy to a
wait, and no synchronization edge leaves a copy, so a copy happens before an event only through a
wait that covers it (`hb_of_copy`). Round 184 made it a field of `Laws`; audit 184 H1 found that
this strengthened every value result, which never reads it, so since round 185 it is a premise of
`hb_of_copy` alone, and `Laws` holds the three laws above. A schedule keeps
program order out of a copy too (`SchedStep`: a copy is issued in program order), while
happens-before does not (its writes become visible at the covering wait). So `Completes` and
`Schedule` read `SchedStep`, which holds every program order edge, and the schedule numbers a copy
before a later independent computation of its worker (GPUCoreTest/Par.lean's `issue_order`).

Audit 183 M1 (atomics at the value level): `inc_last`, for every graph with `RfWf` (a field of
`Laws`) and `RmwAtomic`: when each write of `ℓ` is a read-modify-write writing the value it reads
plus one, each read from no write returning 0 and each read from a write returning that write's
value, the last of the `n` writes of `ℓ` writes `n`. Its read is `n - 1` reads-from steps deep
(`rmw_last`), and a read `k` deep returns `k` (`rfDepth_val`).

## Design note

Audit 184 M2 (the value theorem proved once): the value case analysis is `seq_value`, for every
numbering along which each read reads from the last write before it (no law, no race premise);
`par_value` is it at `seq_of_laws`. GPUCore/ParInst.lean's run value theorems (`Par.run_par`,
`Par.run_il` and their PTX95, HSA and SC corollaries) instantiate `par_value` at a candidate's
graph, and GPUCore/Frag.lean's `Frag.run_values` instantiates `seq_value` at a run.
-/

@[expose] public section

namespace GPUCore.Par

/-- The operations of a machine event: a load, a store, a read-modify-write, a computation that
accesses no memory, an asynchronous copy, a signal (a barrier arrive, a semaphore release), a wait
(a barrier wait, a semaphore acquire), a fence, and a worker's exit. -/
inductive Op where
  | load
  | store
  | rmw
  | compute
  | copy
  | signal
  | wait
  | fence
  | exit
  deriving Repr, DecidableEq

/-- **A machine**: its workers, its memory spaces and its locations. -/
structure Arch where
  /-- The workers. -/
  Worker : Type
  /-- The memory spaces. -/
  Space : Type
  /-- The locations. -/
  Loc : Type

/-- **An execution graph of the machine `A`**: its events, each of a worker, an operation and a
memory space; the locations each event reads (`rd e ℓ`) and writes (`wr e ℓ`); reads-from per
location (`rf w r ℓ`: `r` reads `ℓ` from `w`); program order; and the synchronization edges. -/
structure ExecGraph (A : Arch) where
  /-- The events. -/
  E : Type
  /-- The worker of each event. -/
  worker : E → A.Worker
  /-- The operation of each event. -/
  op : E → Op
  /-- The memory space each event accesses. -/
  space : E → A.Space
  /-- `rd e ℓ`: the event `e` reads the location `ℓ`. -/
  rd : E → A.Loc → Prop
  /-- `wr e ℓ`: the event `e` writes the location `ℓ`. -/
  wr : E → A.Loc → Prop
  /-- `rf w r ℓ`: the event `r` reads the location `ℓ` from the event `w`. -/
  rf : E → E → A.Loc → Prop
  /-- Program order. -/
  po : E → E → Prop
  /-- The synchronization edges. -/
  sync : E → E → Prop
  /-- Dependencies (address, data, control: the instance maps its own to this one relation):
  `dep a b`, the event `b` depends on `a`. -/
  dep : E → E → Prop
  /-- Waiting at a sync point: `waitsFor a t`, the wait `t` completes only after `a` (an arrival
  at `t`'s sync point, or an event that holds it back). An order of execution, not of
  visibility. -/
  waitsFor : E → E → Prop
  /-- Copy completion: `cover c t`, the wait `t` covers the asynchronous copy `c` (it returns only
  when `c`'s writes are complete). -/
  cover : E → E → Prop

namespace ExecGraph

variable {A : Arch} (G : ExecGraph A)

/-- A step of happens-before (`Hb`): program order out of an event that is no asynchronous copy
(a copy's writes are not complete when its worker moves on), a synchronization edge, or a copy's
completion at a wait that covers it (`cover`). -/
def HbStep (a b : G.E) : Prop := (G.po a b ∧ G.op a ≠ .copy) ∨ G.sync a b ∨ G.cover a b

/-- Happens-before: the transitive closure of `HbStep`. So a copy happens before an event only
through a wait that covers it: changing a copy into a computation, or dropping the wait's cover,
changes happens-before and so what the publishing law asks. -/
def Hb (a b : G.E) : Prop := Relation.TransGen G.HbStep a b

/-- `Clash a b ℓ`: the distinct events `a` and `b` both access the location `ℓ`, and one writes
it. -/
def Clash (a b : G.E) (ℓ : A.Loc) : Prop :=
  a ≠ b ∧ (G.rd a ℓ ∨ G.wr a ℓ) ∧ (G.rd b ℓ ∨ G.wr b ℓ) ∧ (G.wr a ℓ ∨ G.wr b ℓ)

/-- Reads-from joins a write of the location to a distinct read of it. -/
def RfWf : Prop := ∀ w r ℓ, G.rf w r ℓ → G.wr w ℓ ∧ G.rd r ℓ ∧ w ≠ r

/-- **The publishing law**: a read of `ℓ` that happens after a write `w` of `ℓ` reads `ℓ` from some
write, and from none that happens before `w`. -/
def Publishes : Prop :=
  ∀ w r ℓ, G.Hb w r → G.wr w ℓ → G.rd r ℓ →
    (∃ w₀, G.rf w₀ r ℓ) ∧ ∀ w₀, G.rf w₀ r ℓ → ¬ G.Hb w₀ w

/-- No read reads from a write that happens after it. -/
def NoFuture : Prop := ∀ w r ℓ, G.rf w r ℓ → ¬ G.Hb r w

/-- **Race freedom**: every two conflicting events (`Clash`) are ordered by happens-before. -/
def RaceFree : Prop := ∀ a b ℓ, G.Clash a b ℓ → G.Hb a b ∨ G.Hb b a

/-- **Atomicity at a scope** `inScope`: a read-modify-write `u` that reads `ℓ` from `w` has no
other write `w'` of `ℓ` in its scope between them; `w'` happens before `w` or after `u`. -/
def AtomicAt (inScope : G.E → G.E → Prop) : Prop :=
  ∀ w u w' ℓ, G.op u = .rmw → G.rf w u ℓ → G.wr w' ℓ → inScope w' u → w' ≠ w → w' ≠ u →
    G.Hb w' w ∨ G.Hb u w'

/-- **Copy completion is well formed**: a cover goes from an asynchronous copy to a wait, and no
synchronization edge leaves a copy. So a copy is published only by a wait that covers it
(`hb_of_copy`), not by an edge out of the copy itself (a copy, a load of its
location, and an edge `sync` from the copy to the load, with no wait). -/
def CopyWf : Prop :=
  (∀ c t, G.cover c t → G.op c = .copy ∧ G.op t = .wait) ∧ ∀ c b, G.sync c b → G.op c ≠ .copy

/-- **The machine's laws**, exactly those the value theorem reads: reads-from is well formed
(`RfWf`), the publishing law (`Publishes`), and no read from the future (`NoFuture`). Copy
completion (`CopyWf`) is not one of them: it is a premise of the results that read
it (`hb_of_copy`). -/
structure Laws : Prop where
  /-- Reads-from joins a write to a distinct read of the location. -/
  rfWf : G.RfWf
  /-- The publishing law. -/
  publishes : G.Publishes
  /-- No read from the future. -/
  noFuture : G.NoFuture

/-- `LastBefore e w r ℓ`: in the numbering `e`, `w` is the last write of `ℓ` before `r`. -/
def LastBefore {n : ℕ} (e : G.E ≃ Fin n) (w r : G.E) (ℓ : A.Loc) : Prop :=
  G.wr w ℓ ∧ e w < e r ∧ ∀ w', G.wr w' ℓ → e w' < e r → e w' ≤ e w

/-- **`Seq e`: the numbering `e` is a sequential order of the graph**: happens-before goes forwards
along it, and each read of `ℓ` reads `ℓ` from exactly the last write of `ℓ` before it (from none
when there is none). -/
def Seq {n : ℕ} (e : G.E ≃ Fin n) : Prop :=
  (∀ a b, G.Hb a b → e a < e b) ∧ ∀ w r ℓ, G.rd r ℓ → (G.rf w r ℓ ↔ G.LastBefore e w r ℓ)

/-- A step of execution order, which a schedule keeps: program order (out of a copy too: a copy is
issued in program order, though its writes are visible only at a covering wait), a
synchronization edge, a cover, a dependency, or waiting (`waitsFor`). Every happens-before step is
one (`HbStep`). -/
def SchedStep (a b : G.E) : Prop :=
  G.po a b ∨ G.sync a b ∨ G.cover a b ∨ G.dep a b ∨ G.waitsFor a b

/-- **Completion**, the premise that every wait completes: no cycle of execution steps
(`SchedStep`: program order, synchronization, covers, dependencies and waiting). It fails at a
wait that waits for an event that happens after it, or for itself (a worker that holds its sync
point back for ever). -/
def Completes : Prop := ∀ a, ¬ Relation.TransGen G.SchedStep a a

/-- **`Schedule e`: the numbering `e` is a schedule**: a sequential order (`Seq`) along which every
execution step (`SchedStep`) goes forwards: program order, out of a copy too, dependencies, and
each wait after every event it waits for (`waitsFor`). -/
def Schedule {n : ℕ} (e : G.E ≃ Fin n) : Prop :=
  G.Seq e ∧ ∀ a b, G.SchedStep a b → e a < e b

open Classical in
/-- `seqVal e wv init r ℓ`: the value of `ℓ` that `r` reads in the sequential order `e`, where the
write `w` writes `wv w ℓ` and `init ℓ` is the initial value: that of the last write of `ℓ` before
`r`, or `init ℓ` when there is none. -/
noncomputable def seqVal {V : Type} {n : ℕ} (e : G.E ≃ Fin n) (wv : G.E → A.Loc → V)
    (init : A.Loc → V) (r : G.E) (ℓ : A.Loc) : V :=
  if h : ∃ w, G.LastBefore e w r ℓ then wv h.choose ℓ else init ℓ

variable {G}

/-- A read reads from the last write of its location before it, in every numbering along
happens-before of a race-free graph with the laws (for every machine and graph). -/
theorem lastBefore_of_rf (hL : G.Laws) (hR : G.RaceFree) {n : ℕ} (e : G.E ≃ Fin n)
    (he : ∀ a b, G.Hb a b → e a < e b) {w r : G.E} {ℓ : A.Loc} (h : G.rf w r ℓ) :
    G.LastBefore e w r ℓ := by
  obtain ⟨hw, hr, hne⟩ := hL.rfWf w r ℓ h
  have hwr : G.Hb w r := (hR w r ℓ ⟨hne, .inr hw, .inl hr, .inl hw⟩).resolve_right
    (hL.noFuture w r ℓ h)
  refine ⟨hw, he w r hwr, fun w' hw' hlt => ?_⟩
  by_cases e1 : w' = w
  · subst e1
    exact le_refl _
  have e2 : w' ≠ r := fun h' => by rw [h'] at hlt; exact lt_irrefl _ hlt
  have h1 : G.Hb w' r := (hR w' r ℓ ⟨e2, .inr hw', .inl hr, .inl hw'⟩).resolve_right
    fun h' => absurd (he r w' h') (not_lt.2 hlt.le)
  have h2 : ¬ G.Hb w w' := (hL.publishes w' r ℓ h1 hw' hr).2 w h
  rcases hR w' w ℓ ⟨e1, .inr hw', .inr hw, .inl hw'⟩ with h3 | h3
  · exact (he w' w h3).le
  · exact absurd h3 h2

/-- **Race-free runs are sequential** (for every machine, graph with the laws `Laws` and no race,
`RaceFree`, and numbering `e` of its events along which happens-before goes forwards): `e` is a
sequential order (`Seq`), each read reading from exactly the last write of its location before
it. -/
theorem seq_of_laws (hL : G.Laws) (hR : G.RaceFree) {n : ℕ} (e : G.E ≃ Fin n)
    (he : ∀ a b, G.Hb a b → e a < e b) : G.Seq e := by
  refine ⟨he, fun w r ℓ hr => ⟨lastBefore_of_rf hL hR e he, fun h => ?_⟩⟩
  have hne : w ≠ r := fun h' => by rw [h'] at h; exact lt_irrefl _ h.2.1
  have hwr : G.Hb w r := (hR w r ℓ ⟨hne, .inr h.1, .inl hr, .inl h.1⟩).resolve_right
    fun h' => absurd (he r w h') (not_lt.2 h.2.1.le)
  obtain ⟨w₀, h₀⟩ := (hL.publishes w r ℓ hwr h.1 hr).1
  have h₀' := lastBefore_of_rf hL hR e he h₀
  have : w₀ = w := e.injective (le_antisymm (h.2.2 w₀ h₀'.1 h₀'.2.1) (h₀'.2.2 w h.1 h.2.1))
  rw [← this]
  exact h₀

/-- **Happens-before goes forwards along a numbering along which its steps do** (for every
machine, graph and numbering `e`): induction on the closure. -/
theorem hb_lt {n : ℕ} (e : G.E ≃ Fin n) (he : ∀ a b, G.HbStep a b → e a < e b) {a b : G.E}
    (h : G.Hb a b) : e a < e b := by
  induction h with
  | single h => exact he _ _ h
  | tail _ h ih => exact ih.trans (he _ _ h)

/-- Every happens-before step is an execution step (for every machine and graph). -/
theorem schedStep_of_hbStep {a b : G.E} (h : G.HbStep a b) : G.SchedStep a b := by
  rcases h with h | h | h
  · exact .inl h.1
  · exact .inr (.inl h)
  · exact .inr (.inr (.inl h))

/-- **Race-free runs have schedules** (for every machine, graph with the laws and no race, and
numbering `e` along which the execution steps `SchedStep` go forwards): `e` is a schedule
(`Schedule`): `seq_of_laws`, happens-before going forwards along `e` (`hb_lt`). -/
theorem sched_of_laws (hL : G.Laws) (hR : G.RaceFree) {n : ℕ} (e : G.E ≃ Fin n)
    (he : ∀ a b, G.SchedStep a b → e a < e b) : G.Schedule e :=
  ⟨seq_of_laws hL hR e fun _ _ => hb_lt e fun a b h => he a b (schedStep_of_hbStep h), he⟩

/-- **A copy happens before an event only through a wait that covers it** (for every machine and
graph with `CopyWf`, copy `c` and event `b`): the first step of happens-before out of `c` is no
program order edge (out of a copy) and no synchronization edge (`CopyWf`), so it is a cover of `c`
by a wait `t`, which is `b` or happens before it. -/
theorem hb_of_copy (hW : G.CopyWf) {c b : G.E} (hc : G.op c = .copy) (h : G.Hb c b) :
    ∃ t, G.cover c t ∧ G.op t = .wait ∧ (t = b ∨ G.Hb t b) := by
  obtain ⟨t, h1, h2⟩ := Relation.TransGen.head'_iff.1 h
  rcases h1 with ⟨-, h1⟩ | h1 | h1
  · exact absurd hc h1
  · exact absurd hc (hW.2 c t h1)
  · exact ⟨t, h1, (hW.1 c t h1).2, (Relation.reflTransGen_iff_eq_or_transGen.1 h2).imp Eq.symm id⟩

/-- **Reads return the values of a sequential order** (for every machine, graph, numbering `e`
and values; no law and no race premise): if each read of `ℓ` reads `ℓ` from exactly the last write
of `ℓ` before it in `e` (`LastBefore`, the second half of `Seq`) and returns `rv r ℓ`, the value
`wv w ℓ` of the write it reads from, or the initial value `init ℓ` when it reads from none, then it
returns the value `e` gives it (`seqVal`). The value case analysis, done once: `par_value` is it
at a race-free graph with the laws, and GPUCore/Frag.lean's `Frag.run_values` at a run. -/
theorem seq_value {V : Type} {n : ℕ} (e : G.E ≃ Fin n)
    (hS : ∀ w r ℓ, G.rd r ℓ → (G.rf w r ℓ ↔ G.LastBefore e w r ℓ)) (rv wv : G.E → A.Loc → V)
    (init : A.Loc → V) (hv : ∀ w r ℓ, G.rf w r ℓ → rv r ℓ = wv w ℓ)
    (hi : ∀ r ℓ, G.rd r ℓ → (∀ w, ¬ G.rf w r ℓ) → rv r ℓ = init ℓ) :
    ∀ r ℓ, G.rd r ℓ → rv r ℓ = G.seqVal e wv init r ℓ := by
  intro r ℓ hr
  unfold seqVal
  split
  · rename_i h
    exact hv _ r ℓ ((hS _ r ℓ hr).2 h.choose_spec)
  · rename_i h
    exact hi r ℓ hr fun w hw => h ⟨w, (hS w r ℓ hr).1 hw⟩

/-- **The machine's value theorem** (for every machine, graph with the laws and no race, numbering
`e` along happens-before, and values): if each read `r` of `ℓ` returns `rv r ℓ`, the value `wv w ℓ`
of the write it reads from, or the initial value `init ℓ` when it reads from none, then it returns
the value the sequential order `e` gives it (`seqVal`): `seq_value` at `seq_of_laws`. -/
theorem par_value {V : Type} (hL : G.Laws) (hR : G.RaceFree) {n : ℕ} (e : G.E ≃ Fin n)
    (he : ∀ a b, G.Hb a b → e a < e b) (rv wv : G.E → A.Loc → V) (init : A.Loc → V)
    (hv : ∀ w r ℓ, G.rf w r ℓ → rv r ℓ = wv w ℓ)
    (hi : ∀ r ℓ, G.rd r ℓ → (∀ w, ¬ G.rf w r ℓ) → rv r ℓ = init ℓ) :
    ∀ r ℓ, G.rd r ℓ → rv r ℓ = G.seqVal e wv init r ℓ :=
  seq_value e (seq_of_laws hL hR e he).2 rv wv init hv hi

/-- **Atomics are atomic at every scope in a race-free graph with the laws** (for every machine,
graph with well-formed reads-from and the publishing law, and scope relation): no write of `ℓ`
lies, in happens-before, between a read-modify-write and the write it reads from. Not a law of its
own: a consequence of two of the laws (`RfWf`, `Publishes`; not `NoFuture`) and
`RaceFree`. -/
theorem atomic_of_laws (hwf : G.RfWf) (hP : G.Publishes) (hR : G.RaceFree)
    (inScope : G.E → G.E → Prop) : G.AtomicAt inScope := by
  intro w u w' ℓ _ h hw' _ hne hne'
  obtain ⟨hw, hu, -⟩ := hwf w u ℓ h
  rcases hR w' u ℓ ⟨hne', .inr hw', .inl hu, .inl hw'⟩ with h1 | h1
  · have h2 : ¬ G.Hb w w' := (hP w' u ℓ h1 hw' hu).2 w h
    rcases hR w' w ℓ ⟨hne, .inr hw', .inr hw, .inl hw'⟩ with h3 | h3
    · exact .inl h3
    · exact absurd h3 h2
  · exact .inr h1

/-- **A read from no write races with a write of its location that does not happen after it** (for
every machine and graph with the publishing law, the one law it reads): were they
ordered, the write would happen before the read, and the publishing law would give the read a
write to read from. This is how a missing synchronization edge shows: the read may return the
initial value, and the graph is not race free. -/
theorem not_raceFree_of_init (hP : G.Publishes) {w r : G.E} {ℓ : A.Loc} (hw : G.wr w ℓ)
    (hr : G.rd r ℓ) (hi : ∀ w₀, ¬ G.rf w₀ r ℓ) (hne : w ≠ r) (hrw : ¬ G.Hb r w) :
    ¬ G.RaceFree := by
  intro hR
  rcases hR w r ℓ ⟨hne, .inr hw, .inl hr, .inl hw⟩ with h | h
  · obtain ⟨w₀, h₀⟩ := (hP w r ℓ h hw hr).1
    exact hi w₀ h₀
  · exact hrw h

/-! ## Atomicity of racing read-modify-writes -/

/-- **Scoped atomicity of racing read-modify-writes** at the location `ℓ`, the scope relation
`inScope` and the order `mo` (a modification order of `ℓ`): every two distinct read-modify-writes
`v` and `u` that read `ℓ` with `inScope v u` are ordered by `mo`, and when `v` precedes `u`, `u`
reads `ℓ` from some write (not the initial value) and from none that precedes `v`, and `v` reads `ℓ`
neither from `u` nor from a write that `u` precedes. Unlike `AtomicAt` it is asked of racing graphs,
and it is no consequence of `Laws` (GPUCoreTest/Par.lean's `lost_not_atomic`). -/
def RmwAtomic (inScope : G.E → G.E → Prop) (ℓ : A.Loc) (mo : G.E → G.E → Prop) : Prop :=
  ∀ v u, G.op v = .rmw → G.op u = .rmw → G.rd v ℓ → G.rd u ℓ → inScope v u → v ≠ u →
    (mo v u ∨ mo u v) ∧ (mo v u → (∃ w, G.rf w u ℓ) ∧ (∀ w, G.rf w u ℓ → ¬ mo w v) ∧
      ∀ w, G.rf w v ℓ → w ≠ u ∧ ¬ mo u w)

/-- **Each read-modify-write reads the one before it, or the initial value** (for every machine,
graph, location `ℓ`, scope relation and order `mo` with `RmwAtomic`, `mo` irreflexive on the writes
of `ℓ`, when every write of `ℓ` is a read-modify-write that reads `ℓ` and every two writes of `ℓ`
are in each other's scope): a write `u` of `ℓ` reads `ℓ` from no write and no write of `ℓ` precedes
it in `mo`, or it reads `ℓ` from a write `w` that precedes it in `mo`, and every other write of `ℓ`
that precedes `u` precedes `w`. -/
theorem rmw_reads_prev {inScope : G.E → G.E → Prop} {ℓ : A.Loc} {mo : G.E → G.E → Prop}
    (hA : G.RmwAtomic inScope ℓ mo) (hirr : ∀ a, G.wr a ℓ → ¬ mo a a) (hwf : G.RfWf)
    (hw : ∀ w, G.wr w ℓ → G.op w = .rmw ∧ G.rd w ℓ)
    (hs : ∀ a b, G.wr a ℓ → G.wr b ℓ → inScope a b) {u : G.E} (hu : G.wr u ℓ) :
    ((∀ w, ¬ G.rf w u ℓ) ∧ ∀ v, G.wr v ℓ → ¬ mo v u) ∨
      ∃ w, G.rf w u ℓ ∧ mo w u ∧ ∀ v, G.wr v ℓ → mo v u → v = w ∨ mo v w := by
  obtain ⟨hou, hru⟩ := hw u hu
  by_cases h : ∃ w, G.rf w u ℓ
  · obtain ⟨w, hwu⟩ := h
    obtain ⟨hww, -, hne⟩ := hwf w u ℓ hwu
    obtain ⟨how, hrw⟩ := hw w hww
    have hmo : mo w u := by
      rcases (hA w u how hou hrw hru (hs w u hww hu) hne).1 with h | h
      · exact h
      · exact absurd rfl (((hA u w hou how hru hrw (hs u w hu hww) hne.symm).2 h).2.2 w hwu).1
    refine .inr ⟨w, hwu, hmo, fun v hv hvu => ?_⟩
    obtain ⟨hov, hrv⟩ := hw v hv
    by_cases hvw : v = w
    · exact .inl hvw
    have hvu' : v ≠ u := by rintro rfl; exact hirr v hv hvu
    rcases (hA v w hov how hrv hrw (hs v w hv hww) hvw).1 with h | h
    · exact .inr h
    · exact absurd h (((hA v u hov hou hrv hru (hs v u hv hu) hvu').2 hvu).2.1 w hwu)
  · refine .inl ⟨fun w hw' => h ⟨w, hw'⟩, fun v hv hvu => ?_⟩
    obtain ⟨hov, hrv⟩ := hw v hv
    have hvu' : v ≠ u := by rintro rfl; exact hirr v hv hvu
    exact h ((hA v u hov hou hrv hru (hs v u hv hu) hvu').2 hvu).1

/-- `RfDepth ℓ k u`: the read of `ℓ` by `u` is `k` reads-from steps deep: `u` reads `ℓ` from no
write when `k = 0`, and from a write whose read is `k - 1` deep otherwise. So an increment that
writes the value it reads plus one, from the initial value 0, writes `k + 1` at `u`. -/
def RfDepth (ℓ : A.Loc) : ℕ → G.E → Prop
  | 0, u => ∀ w, ¬ G.rf w u ℓ
  | k + 1, u => ∃ w, G.rf w u ℓ ∧ RfDepth ℓ k w

/-- **The depth of a read-modify-write is the number of writes before it** (for every machine,
graph, location `ℓ` with finitely many writes, scope relation and order `mo` with `RmwAtomic`, `mo`
irreflexive and transitive on the writes of `ℓ`, every write of `ℓ` a read-modify-write that reads
`ℓ`, every two in each other's scope): the read of `ℓ` by a write `u` of `ℓ` is as deep
(`RfDepth`) as the number of writes of `ℓ` before `u` in `mo`. -/
theorem rmw_depth {inScope : G.E → G.E → Prop} {ℓ : A.Loc} {mo : G.E → G.E → Prop}
    (hA : G.RmwAtomic inScope ℓ mo) (hirr : ∀ a, G.wr a ℓ → ¬ mo a a)
    (htr : ∀ a b c, G.wr a ℓ → G.wr b ℓ → G.wr c ℓ → mo a b → mo b c → mo a c) (hwf : G.RfWf)
    (hw : ∀ w, G.wr w ℓ → G.op w = .rmw ∧ G.rd w ℓ)
    (hs : ∀ a b, G.wr a ℓ → G.wr b ℓ → inScope a b) (hfin : {v | G.wr v ℓ}.Finite) {u : G.E}
    (hu : G.wr u ℓ) : G.RfDepth ℓ {v | G.wr v ℓ ∧ mo v u}.ncard u := by
  suffices ∀ k u, G.wr u ℓ → {v | G.wr v ℓ ∧ mo v u}.ncard = k → G.RfDepth ℓ k u from
    this _ u hu rfl
  intro k
  induction k with
  | zero =>
    intro u hu hk
    rcases G.rmw_reads_prev hA hirr hwf hw hs hu with ⟨h, -⟩ | ⟨w, hwu, hmo, -⟩
    · exact h
    · exact absurd hk (Set.ncard_ne_zero_of_mem (a := w) ⟨(hwf w u ℓ hwu).1, hmo⟩
        (hfin.subset fun _ ⟨h, _⟩ => h))
  | succ k ih =>
    intro u hu hk
    rcases G.rmw_reads_prev hA hirr hwf hw hs hu with ⟨-, h⟩ | ⟨w, hwu, hmo, hprev⟩
    · rw [Set.eq_empty_of_forall_notMem (s := {v | G.wr v ℓ ∧ mo v u})
        fun v ⟨hv1, hv2⟩ => h v hv1 hv2, Set.ncard_empty] at hk
      omega
    · have hww := (hwf w u ℓ hwu).1
      have hset : {v | G.wr v ℓ ∧ mo v u} = insert w {v | G.wr v ℓ ∧ mo v w} := by
        ext v
        constructor
        · rintro ⟨hv, hvu⟩
          rcases hprev v hv hvu with rfl | h
          · exact Set.mem_insert _ _
          · exact Set.mem_insert_of_mem _ ⟨hv, h⟩
        · rintro (rfl | ⟨hv, hvw⟩)
          · exact ⟨hww, hmo⟩
          · exact ⟨hv, htr _ _ _ hv hww hu hvw hmo⟩
      rw [hset, Set.ncard_insert_of_notMem (a := w) (s := {v | G.wr v ℓ ∧ mo v w})
        (fun ⟨_, h⟩ => hirr w hww h) (hfin.subset fun _ ⟨h, _⟩ => h)] at hk
      exact ⟨w, hwu, ih w hww (by omega)⟩

/-- **`n` increments end at `n`** (for every graph and order as in `rmw_depth`, and every write
`u` of `ℓ` that every other write of `ℓ` precedes in `mo`): the last of the writes of `ℓ` reads `ℓ`
as deep (`RfDepth`) as their number less one, so of `n` increments from 0 the last writes `n`. -/
theorem rmw_last {inScope : G.E → G.E → Prop} {ℓ : A.Loc} {mo : G.E → G.E → Prop}
    (hA : G.RmwAtomic inScope ℓ mo) (hirr : ∀ a, G.wr a ℓ → ¬ mo a a)
    (htr : ∀ a b c, G.wr a ℓ → G.wr b ℓ → G.wr c ℓ → mo a b → mo b c → mo a c) (hwf : G.RfWf)
    (hw : ∀ w, G.wr w ℓ → G.op w = .rmw ∧ G.rd w ℓ)
    (hs : ∀ a b, G.wr a ℓ → G.wr b ℓ → inScope a b) (hfin : {v | G.wr v ℓ}.Finite) {u : G.E}
    (hu : G.wr u ℓ) (hlast : ∀ v, G.wr v ℓ → v ≠ u → mo v u) :
    G.RfDepth ℓ ({v | G.wr v ℓ}.ncard - 1) u := by
  have hset : {v | G.wr v ℓ ∧ mo v u} = {v | G.wr v ℓ} \ {u} := by
    ext v
    constructor
    · rintro ⟨hv, hvu⟩
      refine ⟨hv, fun e => ?_⟩
      rw [Set.mem_singleton_iff] at e
      subst e
      exact hirr v hv hvu
    · rintro ⟨hv, hne⟩
      exact ⟨hv, hlast v hv fun e => hne (Set.mem_singleton_iff.2 e)⟩
  have := G.rmw_depth hA hirr htr hwf hw hs hfin hu
  rwa [hset, Set.ncard_sdiff_singleton_of_mem hu] at this

/-- **A read `k` reads-from steps deep returns `k`** (for every machine, graph with `RfWf`,
location `ℓ` and values `rv` (read) and `wv` (written) in which every write of `ℓ` reads `ℓ`): when
a read from a write returns its value, a read from no write returns 0, and each write of `ℓ` writes
the value it reads plus one, a read of `ℓ` that is `k` deep (`RfDepth`) returns `k`. -/
theorem rfDepth_val {ℓ : A.Loc} (rv wv : G.E → A.Loc → ℕ) (hwf : G.RfWf)
    (hw : ∀ w, G.wr w ℓ → G.rd w ℓ) (hv : ∀ w r, G.rf w r ℓ → rv r ℓ = wv w ℓ)
    (hi : ∀ r, G.rd r ℓ → (∀ w, ¬ G.rf w r ℓ) → rv r ℓ = 0)
    (hinc : ∀ w, G.wr w ℓ → wv w ℓ = rv w ℓ + 1) :
    ∀ k u, G.rd u ℓ → G.RfDepth ℓ k u → rv u ℓ = k := by
  intro k
  induction k with
  | zero => exact fun u hu h => hi u hu h
  | succ k ih =>
    rintro u - ⟨w, hwu, hk⟩
    have hww := (hwf w u ℓ hwu).1
    rw [hv w u hwu, hinc w hww, ih w (hw w hww) hk]

/-- **`n` atomic increments from 0 end at `n`, at the values** (for every machine,
graph with `RfWf` (of the laws only that one is read), location `ℓ` with finitely many writes,
scope relation and order `mo` with `RmwAtomic`, `mo` irreflexive and transitive on the writes of
`ℓ`, and values `rv` and `wv`): when every write of `ℓ` is a read-modify-write that reads `ℓ`,
every two are in each other's scope, each writes the value it reads plus one, a read from a write
returns that write's value and a read from no write returns 0, the write `u` that every other write
of `ℓ` precedes in `mo` writes the number of writes of `ℓ`: `rmw_last` and `rfDepth_val`. Without
the scope premise (two increments out of each other's scope) or without `RmwAtomic` both may read 0
(GPUCoreTest/Par.lean's `lost_value`). -/
theorem inc_last {inScope : G.E → G.E → Prop} {ℓ : A.Loc} {mo : G.E → G.E → Prop}
    (hA : G.RmwAtomic inScope ℓ mo) (hirr : ∀ a, G.wr a ℓ → ¬ mo a a)
    (htr : ∀ a b c, G.wr a ℓ → G.wr b ℓ → G.wr c ℓ → mo a b → mo b c → mo a c) (hwf : G.RfWf)
    (hw : ∀ w, G.wr w ℓ → G.op w = .rmw ∧ G.rd w ℓ)
    (hs : ∀ a b, G.wr a ℓ → G.wr b ℓ → inScope a b) (hfin : {v | G.wr v ℓ}.Finite) {u : G.E}
    (hu : G.wr u ℓ) (hlast : ∀ v, G.wr v ℓ → v ≠ u → mo v u) (rv wv : G.E → A.Loc → ℕ)
    (hv : ∀ w r, G.rf w r ℓ → rv r ℓ = wv w ℓ)
    (hi : ∀ r, G.rd r ℓ → (∀ w, ¬ G.rf w r ℓ) → rv r ℓ = 0)
    (hinc : ∀ w, G.wr w ℓ → wv w ℓ = rv w ℓ + 1) : wv u ℓ = {v | G.wr v ℓ}.ncard := by
  have h1 := G.rfDepth_val rv wv hwf (fun w h => (hw w h).2) hv hi hinc _ u (hw u hu).2
    (G.rmw_last hA hirr htr hwf hw hs hfin hu hlast)
  have h2 : 0 < {v | G.wr v ℓ}.ncard := (Set.ncard_pos hfin).2 ⟨u, hu⟩
  rw [hinc u hu, h1]
  omega

end ExecGraph

/-- **A finite acyclic relation has a linear extension** (for every finite type and relation with
no cycle, `TransGen G a a` for no `a`): a numbering `e : α ≃ Fin n` along which every `G` edge goes
forwards. Mathlib's `LinearExtension` of the partial order `ReflTransGen G`. Declared here (in the
namespace `GPUCore.Frag`) since round 186, moved from GPUCore/FragOrder.lean so that machine
modules with no candidate in them use it (GPUCore/Rounds.lean). -/
theorem _root_.GPUCore.Frag.exists_linear {α : Type} [Finite α] (G : α → α → Prop)
    (hac : ∀ a, ¬ Relation.TransGen G a a) :
    ∃ n, ∃ e : α ≃ Fin n, ∀ a b, G a b → e a < e b := by
  let po : PartialOrder α :=
    { le := Relation.ReflTransGen G
      le_refl := fun _ => .refl
      le_trans := fun _ _ _ => Relation.ReflTransGen.trans
      le_antisymm := fun a b hab hba => by
        rcases Relation.reflTransGen_iff_eq_or_transGen.1 hab with h | h
        · exact h.symm
        rcases Relation.reflTransGen_iff_eq_or_transGen.1 hba with h' | h'
        · exact h'
        exact absurd (h.trans h') (hac a) }
  have : Finite (LinearExtension α) := inferInstanceAs (Finite α)
  let : Fintype (LinearExtension α) := Fintype.ofFinite _
  let f := Fintype.orderIsoFinOfCardEq (LinearExtension α) rfl
  let e : α ≃ Fin (Fintype.card (LinearExtension α)) := f.symm.toEquiv
  refine ⟨_, e, fun a b h => ?_⟩
  have hne : a ≠ b := by rintro rfl; exact hac a (Relation.TransGen.single h)
  have hle : toLinearExtension a ≤ toLinearExtension b :=
    toLinearExtension.monotone (Relation.ReflTransGen.single h)
  exact f.symm.lt_iff_lt.2 (lt_of_le_of_ne hle hne)

end GPUCore.Par
