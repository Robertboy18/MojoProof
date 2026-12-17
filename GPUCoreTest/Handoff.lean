module

public import GPUCore.ProgressModels
public import GPUCore.PTX95
public import GPUCore.Footprint

/-!
# A two-CTA flag hand-off at contract level

LANES.md A12 and REDESIGN.md 6.4's `twoCta_hangs_across_clusters` and
`twoCta_terminates_in_cluster`, over the raw model `Ax (PTX95 handoff obs o)` of a toy PTX
program.

* `handoff`: thread `0` stores the flag, a relaxed GPU-scope 4-byte write of device memory at
  byte 0, and exits; thread `1` loads the flag until it reads the store, then exits. Its
  candidates at the launch `L` are listed by hand (`hand L m p`), with each label's CTA, cluster
  and GPU read off `L` at its thread (`placed`; `hand_sameCluster_iff`: at a proper
  launch the labels' clusters are the launch's): thread `0` has its first `m ≤ 2` events, and
  thread `1` has none (`Poll.none`), `k` loads of the initial value, a load of the store and its
  exit (`Poll.exits k`), or infinitely many loads of the initial value (`Poll.spin`). The finite
  candidates in which a thread has started and not exited are not listed: a thread is runnable
  in them, so they are not maximal.
* `obs` and `cobs`: the observations. Nothing is blocked or killed; the progress agents are
  qualified threads, and the threads `0` and `1` placed at the launch (`agentOf`,
  `Dev`) are the device threads; such a thread with no event is launchable; a candidate is complete when both threads
  have exited; the flag is awaited when thread `1` has an event, and its `co ∪ fr` is
  prefix-finite when every event has finitely many `co ∪ fr` predecessors. The threads are
  guaranteed progress with each other as CUDA §5.9.2 says, read off the launch
  (`Launch.CoProgress`): when both are threads of the grid and the launch is cooperative or their
  CTAs are in one cluster, as at `oneL` (a cluster of 2 CTAs), and not at `twoL` (no cluster set,
  so each CTA is its own cluster, and not cooperative); the host waits; the flag is not a same-block atomic (two CTAs) and not
  cross-proxy.
* `twoCta_hangs_across_clusters`: `HangsAtTops` under `cudaStated cobs`, one launch and one
  execution at every member of `PTXOptions.tops` (`@[stratum L]`; `twoCta_hangs_each_top`: `Hangs`
  at each of them; `twoCta_hangs`: at every option), with the witness of REDESIGN.md 6.4:
  thread `0` never starts and thread `1` loads the initial value forever. It has no write, so it
  satisfies the clauses of every option (`allowed_of_noWrite`).
* `twoCta_terminates_in_cluster`: `Terminates` under `cudaXcta cobs` (`cudaStated` with
  R-MEMFAIR-XCTA) at every option. The proof uses no clause of `PTX95`: every listed candidate
  that is fair is complete. The spinning candidate in which the store has happened is unfair only
  by memory fairness on the flag, which R-MEMFAIR-XCTA gives and `cudaStated` does not.
* `#footprint` of both theorems: the second shows R-MEMFAIR-XCTA as a reading (`MemFairXcta`),
  the first does not, and neither shows a denied entry; `#lint_strata` of both finds no
  violation of R1-R7.

Not here: that the spinning candidate with the store is consistent, which would make
`twoCta_terminates_in_cluster` false under `cudaStated`; and a thread semantics that produces the
candidates, which are listed by hand.
-/

@[expose] public section

namespace GPUCore.Tests.Handoff

open PTX

/-- The flag store of thread `0`: a relaxed GPU-scope write of the 4 bytes of device memory from
byte 0, naming no proxy. Its CTA, cluster and GPU fields are `0` here; `hand` replaces them by the
launch's (`placed`). -/
def store : Label :=
  { kind := .write, sem := .relaxed, scope := .gpu, thread := 0, cta := 0, cluster := 0, gpu := 0,
    proxy := none, addr := 0, size := 4, bar := 0, phase := 0, mem := .device }

/-- The exit of thread `0`. -/
def exit0 : Label := { store with kind := .exit, size := 0 }

/-- A flag load of thread `1`: a relaxed GPU-scope read of the bytes of `store`. -/
def load : Label := { store with kind := .read, thread := 1 }

/-- The exit of thread `1`. -/
def exit1 : Label := { load with kind := .exit, size := 0 }

/-- What thread `1` does in a candidate: nothing (`none`); `k` loads of the initial value, a load
of the store and its exit (`exits k`); or infinitely many loads of the initial value (`spin`). -/
inductive Poll
  | none
  | exits (k : ℕ)
  | spin

/-- The events of thread `1` under `p`: none; the `k + 2` events of `exits k`; one per load of
`spin`. -/
def Poll.E : Poll → Type
  | .none => Empty
  | .exits k => Fin (k + 2)
  | .spin => ℕ

/-- The label of each event of thread `1` under `p`: a load, except the last event of `exits k`,
the exit. -/
def Poll.lab : (p : Poll) → p.E → Label
  | .none, j => (j : Empty).elim
  | .exits k, j => if (j : Fin (k + 2)).val ≤ k then load else exit1
  | .spin, _ => load

/-- Program order of thread `1` under `p`: the order of the events' indices. -/
def Poll.po : (p : Poll) → p.E → p.E → Prop
  | .none, _, _ => False
  | .exits k, i, j => @LT.lt (Fin (k + 2)) _ i j
  | .spin, i, j => @LT.lt ℕ _ i j

/-- The event of thread `1` under `p` that reads the store: the load `k` of `exits k`; none
otherwise. -/
def Poll.readsStore : (p : Poll) → p.E → Prop
  | .none, _ => False
  | .exits k, j => (j : Fin (k + 2)).val = k
  | .spin, _ => False

/-- The labels of `hand L m p`: thread `0`'s events are the store and the exit, in that order, and
thread `1`'s are `p.lab`. -/
def handLab (m : ℕ) (p : Poll) : Fin m ⊕ p.E → Label
  | .inl ⟨0, _⟩ => store
  | .inl ⟨_ + 1, _⟩ => exit0
  | .inr j => p.lab j

/-- The label `l` at the launch `L`: its CTA (`Launch.cta`), its cluster
(`Launch.clusterIndex`) and its GPU (`L.device`) are those of its thread `l.thread` in `L`; its
other fields are `l`'s. -/
def placed (L : Launch) (l : Label) : Label :=
  { l with cta := L.cta l.thread, cluster := L.clusterIndex l.thread, gpu := L.device }

/-- The candidate at the launch `L` in which thread `0` has its first `m` events (`m ≤ 2` in
`handoff`) and thread `1` does `p`, each label placed at `L` (`placed`): program order within each
thread; the load that reads the store reads its 4 bytes
from it when thread `0` has stored; no coherence, Fence-SC order or dependency. -/
def hand (L : Launch) (m : ℕ) (p : Poll) : Cand where
  E := Fin m ⊕ p.E
  lab e := placed L (handLab m p e)
  po := fun
    | .inl i, .inl j => i < j
    | .inr i, .inr j => p.po i j
    | _, _ => False
  rf w r ℓ := (∃ h : 0 < m, w = .inl ⟨0, h⟩) ∧ (∃ j, r = .inr j ∧ p.readsStore j) ∧ ℓ < 4
  co _ _ := False
  sc _ _ := False
  dep _ _ := False
  sdep _ _ := False

/-- The hand-off program: at the launch `L`, its candidates are `hand L m p` for `m ≤ 2`. -/
abbrev handoff : Prog := ⟨fun L X => ∃ m ≤ 2, ∃ p, X = hand L m p⟩

/-- The qualified thread (`PTX.Label.tid`) of the thread `t` at the launch `L`: the
GPU `L.device`, the cluster `Launch.clusterIndex` and the CTA `Launch.cta` of `t`, and `t`, as
`placed` places the labels of `t`. -/
def agentOf (L : Launch) (t : ℕ) : ℕ × ℕ × ℕ × ℕ := (L.device, L.clusterIndex t, L.cta t, t)

/-- **Every event of a hand-off candidate is of the qualified thread of its thread** (every launch,
every candidate and event): `placed` places it at `agentOf`. -/
theorem exec_tid {L : Launch} (X : handoff.Candidate L) :
    ∀ e, (X.1.lab e).tid = agentOf L (X.1.lab e).thread := by
  obtain ⟨_, m, -, p, rfl⟩ := X
  intro e
  rfl

/-- The index of an event of thread `1` under `p`: its number in `exits k` and `spin`. -/
def Poll.idx : (p : Poll) → p.E → ℕ
  | .none, j => (j : Empty).elim
  | .exits _, j => (j : Fin _).val
  | .spin, j => (j : ℕ)

/-- Distinct events of thread `1` have distinct indices (`Poll.idx`; for every poll). -/
theorem Poll.idx_injective : ∀ p : Poll, Function.Injective p.idx
  | .none => fun j => (j : Empty).elim
  | .exits _ => fun _ _ h => Fin.ext h
  | .spin => fun _ _ h => h

/-- Program order of thread `1` goes forwards in the indices (`Poll.idx`; for every poll). -/
theorem Poll.idx_lt : ∀ (p : Poll) {i j : p.E}, p.po i j → p.idx i < p.idx j
  | .none, i, _, _ => (i : Empty).elim
  | .exits _, _, _, h => h
  | .spin, _, _, h => h

/-- The time of an event of `hand L m p`: thread `0`'s `i`-th event at `i`, thread `1`'s event
`j` at `m + Poll.idx j`, after all of thread `0`'s. -/
def handTime (m : ℕ) (p : Poll) : Fin m ⊕ p.E → ℕ
  | .inl i => i.val
  | .inr j => m + p.idx j

/-- Distinct events of `hand L m p` have distinct times (`handTime`; for every `m` and poll). -/
theorem handTime_injective (m : ℕ) (p : Poll) : Function.Injective (handTime m p) := by
  rintro (i | i) (j | j) h <;> simp only [handTime] at h
  · exact congrArg Sum.inl (Fin.ext h)
  · have := i.isLt; omega
  · have := j.isLt; omega
  · exact congrArg Sum.inr (p.idx_injective (Nat.add_left_cancel h))

/-- **No event of a hand-off candidate is a barrier wait** (for every
launch, number `m`, poll and event): its kinds are the store's, the loads' and the exits'. -/
theorem hand_not_barWait (L : Launch) (m : ℕ) (p : Poll) (e : (hand L m p).E) :
    ((hand L m p).lab e).kind ≠ .barWait := by
  cases p with
  | none => rcases e with ⟨_ | _, _⟩ | j
            · exact fun h => by cases h
            · exact fun h => by cases h
            · exact (j : Empty).elim
  | exits k => rcases e with ⟨_ | _, _⟩ | j
               · exact fun h => by cases h
               · exact fun h => by cases h
               · show (if (j : Fin (k + 2)).val ≤ k then load else exit1).kind ≠ .barWait
                 split <;> exact fun h => by cases h
  | spin => rcases e with ⟨_ | _, _⟩ | j
            · exact fun h => by cases h
            · exact fun h => by cases h
            · exact fun h => by cases h

/-- **No event of a hand-off candidate is a barrier arrive** (for every launch, number `m`, poll
and event): its kinds are the store's, the loads' and the exits'. Round 109's statement
(2ec35787), deleted in round 110 for `hand_not_barWait` and restored at audit 110 M4. -/
theorem hand_not_barArrive (L : Launch) (m : ℕ) (p : Poll) (e : (hand L m p).E) :
    ((hand L m p).lab e).kind ≠ .barArrive := by
  cases p with
  | none => rcases e with ⟨_ | _, _⟩ | j
            · exact fun h => by cases h
            · exact fun h => by cases h
            · exact (j : Empty).elim
  | exits k => rcases e with ⟨_ | _, _⟩ | j
               · exact fun h => by cases h
               · exact fun h => by cases h
               · show (if (j : Fin (k + 2)).val ≤ k then load else exit1).kind ≠ .barArrive
                 split <;> exact fun h => by cases h
  | spin => rcases e with ⟨_ | _, _⟩ | j
            · exact fun h => by cases h
            · exact fun h => by cases h
            · exact fun h => by cases h

/-- **Every event of a hand-off candidate is reached** (for every
launch, number `m`, poll and event): program order and the reads-from of the load from the store
go forwards in `handTime`, which is injective, and there is no barrier wait (`hand_not_barWait`)
or dependency, so `PTX.Cand.reached_of_order` applies. -/
theorem hand_reached (L : Launch) (m : ℕ) (p : Poll) (e : (hand L m p).E) :
    Replay.Reached (hand L m p).PreservedRfBar e := by
  refine (hand L m p).reached_of_order (handTime m p) (fun e₁ e₂ hp => ?_)
    (fun w r ℓ h => ?_) (fun _ b h => absurd h.wait (hand_not_barWait L m p b))
    (fun _ _ h => h.elim False.elim False.elim)
    (fun n => (Set.finite_Iic n).preimage (handTime_injective m p).injOn) e
  · rcases e₁ with i | i <;> rcases e₂ with j | j
    · exact hp
    · exact (hp : False).elim
    · exact (hp : False).elim
    · exact Nat.add_lt_add_left (p.idx_lt hp) m
  · obtain ⟨⟨hm, rfl⟩, ⟨j, rfl, -⟩, -⟩ := h
    show 0 < m + p.idx j
    omega

/-- **Every event of every candidate of the hand-off is reached** (every launch,
candidate and event; `hand_reached`), so `ptxSpace handoff obs` reads its candidates as before
audit 107 H1 (`PTX.ptxSpace_started_iff_of_reached`). -/
theorem exec_reached {L : Launch} (X : handoff.Candidate L) :
    ∀ e, Replay.Reached X.1.PreservedRfBar e := by
  obtain ⟨_, m, -, p, rfl⟩ := X
  exact hand_reached L m p

/-- `a` is a device thread of the hand-off at the launch `L`: the qualified thread of the thread
`0` or `1` at `L` (`agentOf`). -/
def Dev (L : Launch) (a : ℕ × ℕ × ℕ × ℕ) : Prop := a.2.2.2 < 2 ∧ a = agentOf L a.2.2.2

/-- The qualified CTA of the qualified thread `a`: its GPU, cluster and CTA fields, as
`PTX.Label.SameCta` compares two labels' (before, the CTA field alone, so
`(0, 0, 0, 0)` and `(1, 3, 0, 1)`, two device threads of different GPUs and clusters, were in one
CTA; audit 106 M4: before that, `Launch.cta` at its thread number, which ignored the fields); at
`agentOf L t` it is `(L.device, L.clusterIndex t, L.cta t)`, the agent's CTA at the launch
(`agentCta_agentOf_eq`). -/
def agentCta (_ : Launch) (a : ℕ × ℕ × ℕ × ℕ) : ℕ × ℕ × ℕ := (a.1, a.2.1, a.2.2.1)

/-- **Two placed threads are in one qualified CTA exactly when the launch puts them in one CTA**
(for every launch and two thread numbers): `Launch.clusterIndex` is a function of
`Launch.cta`, and both placed threads are on `L.device`. -/
theorem agentCta_agentOf_eq (L : Launch) (a b : ℕ) :
    agentCta L (agentOf L a) = agentCta L (agentOf L b) ↔ L.cta a = L.cta b :=
  ⟨fun h => congrArg (·.2.2) h, fun h => by
    simp only [agentCta, agentOf, Launch.clusterIndex, Launch.clusterOf, h]⟩

/-- The flag's word class in the candidate `X` at the launch `L`: whether
R-MEMFAIR-XCTA's condition holds of it there, that is, thread `0` has stored the flag, thread `1`
has loaded it, and the two threads are in different CTAs of `L` (`Launch.cta`). -/
def FlagXcta (L : Launch) (X : Cand) : Prop :=
  (∃ e, (X.lab e).thread = 0 ∧ (X.lab e).kind = .write) ∧
    (∃ e, (X.lab e).thread = 1 ∧ (X.lab e).kind = .read) ∧ L.cta 0 ≠ L.cta 1

/-- The observations of `handoff`'s candidates: nothing blocked, killed, faulted or mixed-size;
the qualified threads of the numbers `0` and `1` are the device threads, and one
placed at the launch (`Dev`) with no event (at the prefix) is launchable; a qualified thread is
runnable at a prefix when it has an event and no exit in it; complete when both threads have
exited; every candidate frozen-kept, resource-closed and numerically
admissible (audit GPU-05's rest: `ptxSpace` takes its admission from `SpaceObs.admissible` alone,
and PTX95's candidates have no float event, so every candidate is still admitted), each being
replayed (`exec_reached`); the counted steps are the number of events
(before, `0`); one word,
the flag, in device memory, awaited when thread `1` has an event, with `co ∪ fr` prefix-finite
when every event has finitely many `co ∪ fr` predecessors, its bytes `0` to `3`, those of
`store` (`wordByte`, read by the same-block rule, R107-M2); its class is a proposition,
`FlagXcta` (before, one class `()` for every candidate). -/
noncomputable abbrev obs : SpaceObs handoff where
  blocked _ _ := False
  launchable := fun {L} X a => Dev L a ∧ ∀ e, (X.1.lab e).tid ≠ a
  complete X := ∀ a < 2, ∃ e, (X.1.lab e).thread = a ∧ (X.1.lab e).kind = .exit
  mixedSize _ := False
  frozenKept _ := True
  killed _ := False
  fault _ _ := False
  countedSteps X := ENat.card X.1.E
  card_le_countedSteps _ := ENat.card_le_card_of_injective Subtype.val_injective
  resClosed _ := True
  prefixRunnable := fun {_} {X} q a => a.2.2.2 < 2 ∧ (∃ e ∈ q.1, (X.1.lab e).tid = a) ∧
    ∀ e ∈ q.1, (X.1.lab e).tid = a → (X.1.lab e).kind ≠ .exit
  prefixLaunchable := fun {L} {X} q a => Dev L a ∧ ∀ e ∈ q.1, (X.1.lab e).tid ≠ a
  device a := a.2.2.2 < 2
  Word := Unit
  WordClass := Prop
  awaited X _ := ∃ e, (X.1.lab e).thread = 1
  memKind _ _ := .device
  wordClass {L} X _ := FlagXcta L X.1
  coFrFinite X _ := ∀ b, {a | X.1.co a b ∨ X.1.FR a b}.Finite
  admissible _ _ := True
  replayed_of_admissible _ e := (exec_reached _ e).mono fun _ _ => Cand.PreservedRfDep.le
  wordByte _ ℓ := ℓ < 4

/-- The progress observations: the qualified threads `0` and `1` at the launch (`Dev`) are
guaranteed progress with each other when the launch relates them (`Launch.CoProgress`, CUDA §5.9.2: both are threads of the grid, the
thread with linear index `t` being in CTA `t / L.block.volume`, and the launch is cooperative or
their CTAs, at their 3D grid coordinates divided by the cluster's dimensions, are in one cluster);
thread `0`'s CTA comes first in launch order; the host waits at every
prefix and does not poll; no other process runs; HOST-CFP and the dependencies hold, and no
thread depends on another; thread `0`'s CTA comes first in ID order too, and the launch is not
dispatched in reverse; the flag is not a same-block atomic (`blockAtomic`), even at the one-block
launch `ctaL`, so this fixture instantiates REDESIGN.md 6.4's cross-CTA hand-off and not the
guide's same-block Execution.Model.Device.0 (the second; that case is
GPUCoreTest/ProgressModels.lean's `toyObs` at `.device0`); the flag is not of an object with
automatic storage duration (`automatic`), not cross-proxy and not special; two
qualified threads are in one CTA when their qualified CTAs, the GPU, cluster and CTA fields, agree
(`agentCta`; audit 107 L1: before, when their CTA fields agreed; audit 106 M4: before that, when
`Launch.cta` put their thread numbers in one CTA); a
qualified thread stores the flag (a word of global memory) when it has a write event and waits on
it when it has a read event; the flag meets
R-MEMFAIR-XCTA's condition (`xctaWord`) when its class, `FlagXcta`, holds, as `xctaWord_meets`
proves (before, `xctaWord` was `True` on the one class). -/
abbrev cobs : CudaObs (ptxSpace handoff obs) where
  group := fun (L : Launch) a b => Dev L a ∧ Dev L b ∧ L.CoProgress a.2.2.2 b.2.2.2
  group_equivalence _ := equivalence_eq_or (fun h => ⟨h.2.1, h.1, h.2.2.symm⟩)
    fun h h' => ⟨h.1, h'.2.1, h.2.2.trans h'.2.2⟩
  before := fun (L : Launch) a b => a = agentOf L 0 ∧ b = agentOf L 1
  waiting _ _ := True
  polling _ _ := False
  alone _ := True
  hostCFP _ := True
  depsKept _ := True
  deps _ _ _ := False
  idLt := fun (L : Launch) a b => a = agentOf L 0 ∧ b = agentOf L 1
  reverseDispatch _ := False
  blockAtomic _ := False
  crossProxy _ := False
  special _ := False
  sameCta := fun (L : Launch) a b => agentCta L a = agentCta L b
  xctaStore X _ a := ∃ e, (X.1.lab e).tid = a ∧ (X.1.lab e).kind = .write
  waiter X _ b := ∃ e, (X.1.lab e).tid = b ∧ (X.1.lab e).kind = .read
  xctaWord c := c
  xctaWord_meets := fun {L} X _ _ ⟨⟨e, he, hk⟩, ⟨e', he', hk'⟩, hc⟩ =>
    ⟨(X.1.lab e).tid, (X.1.lab e').tid, ⟨e, exec_reached X e, rfl⟩,
      ⟨e', exec_reached X e', rfl⟩,
      show (X.1.lab e).thread < 2 by rw [he]; decide,
      show (X.1.lab e').thread < 2 by rw [he']; decide, ⟨e, rfl, hk⟩, ⟨e', rfl, hk'⟩,
      show agentCta L (X.1.lab e).tid ≠ agentCta L (X.1.lab e').tid by
        rw [exec_tid X e, exec_tid X e', he, he']; exact fun h => hc ((agentCta_agentOf_eq L 0 1).1 h)⟩
  automatic _ _ := False
  xctaWord_static _ _ _ _ h := h
  blockAtomic_static _ _ _ _ h := h
  blockAtomic_meets _ _ _ h := False.elim h

/-- The launch of two one-thread CTAs on device 0 that sets no cluster: each CTA is its own
cluster. -/
def twoL : Launch :=
  { device := 0, grid := ⟨2, 1, 1⟩, block := Dim3.one, cooperative := false, domain := 0,
    partition := .device, resources := ⟨0, 0, 0⟩, wave := 32, amd := none, stream := 0,
    deps := [] }

/-- `twoL` with a cluster of 2 CTAs: both CTAs are in one cluster. -/
def oneL : Launch := { twoL with cluster := ⟨2, 1, 1⟩ }

/-- REDESIGN.md 6.4's `FlagHandoff.twoClusters`: the specification admitting `twoL` alone, a proper
launch (`Launch.Proper`), with
postcondition `True`, not every wait blocking, and the step bound `0`, which U reads only when
every wait blocks. -/
abbrev twoClusters : Spec (ptxSpace handoff obs) :=
  { admits := {L | L.Proper ∧ L = twoL}, Meets := fun _ _ => True, blockingOnly := False,
    bound := fun _ => 0 }

/-- REDESIGN.md 6.4's `FlagHandoff.oneCluster`: `twoClusters` admitting `oneL` instead. -/
abbrev oneCluster : Spec (ptxSpace handoff obs) :=
  { twoClusters with admits := {L | L.Proper ∧ L = oneL} }

/-- **The labels' clusters are the launch's** (for every proper launch, every `m`
and `p`, and all events of `hand L m p`): two labels are in one cluster (`PTX.Label.SameCluster`)
exactly when their threads are in one cluster of `L` (`Launch.clusterOf`), by
`Launch.clusterIndex_eq_iff`; `placed` gives both labels the GPU `L.device`. -/
theorem hand_sameCluster_iff {L : Launch} (hL : L.Proper) (m : ℕ) (p : Poll)
    (e e' : (hand L m p).E) :
    ((hand L m p).lab e).SameCluster ((hand L m p).lab e') ↔
      L.clusterOf ((hand L m p).lab e).thread = L.clusterOf ((hand L m p).lab e').thread := by
  show L.device = L.device ∧
      L.clusterIndex (handLab m p e).thread = L.clusterIndex (handLab m p e').thread ↔
    L.clusterOf (handLab m p e).thread = L.clusterOf (handLab m p e').thread
  exact (and_iff_right rfl).trans (L.clusterIndex_eq_iff hL _ _)

/-- `hand_sameCluster_iff` at the two admitted launches: the store and the first load of
`hand L 2 (.exits 0)` are in different clusters at `twoL` (each CTA its own cluster) and in one at
`oneL`; both launches are proper. -/
example : twoL.Proper ∧ oneL.Proper ∧
    ¬ ((hand twoL 2 (.exits 0)).lab (.inl ⟨0, by omega⟩)).SameCluster
      ((hand twoL 2 (.exits 0)).lab (.inr ⟨0, by omega⟩)) ∧
    ((hand oneL 2 (.exits 0)).lab (.inl ⟨0, by omega⟩)).SameCluster
      ((hand oneL 2 (.exits 0)).lab (.inr ⟨0, by omega⟩)) :=
  ⟨by decide, by decide,
    fun h => absurd ((hand_sameCluster_iff (by decide) 2 (.exits 0) _ _).1 h) (by decide),
    (hand_sameCluster_iff (by decide) 2 (.exits 0) _ _).2 (by decide)⟩

/-- **Audit 103 F8's regression**: the hand-off's old count `0` is rejected, since an
observation's count must bound the candidate's events (`PTX.SpaceObs.card_le_countedSteps`) and
the finite hand-off `hand twoL 2 (.exits 0)` has `4` (the store, thread `0`'s exit, the load of the
store and thread `1`'s exit); `obs` counts the events instead. -/
example : ¬ ∀ X : handoff.Candidate twoL, ENat.card X.1.E ≤ 0 :=
  fun h => absurd (h ⟨hand twoL 2 (.exits 0), 2, le_rfl, .exits 0, rfl⟩)
    (show ¬ ENat.card (Fin 2 ⊕ Fin (0 + 2)) ≤ 0 by simp [ENat.card_eq_coe_fintype_card])

/-- `obs`'s counts, audit 103 F8's regression: `4` at `hand twoL 2 (.exits 0)` and `⊤` at
`hand twoL 0 .spin`. -/
example :
    (ptxSpace handoff obs).countedSteps
      (⟨hand twoL 2 (.exits 0), 2, le_rfl, .exits 0, rfl⟩ : (ptxSpace handoff obs).Exec twoL) = 4 ∧
    (ptxSpace handoff obs).countedSteps
      (⟨hand twoL 0 .spin, 0, by omega, .spin, rfl⟩ : (ptxSpace handoff obs).Exec twoL) = ⊤ := by
  refine ⟨?_, ?_⟩
  · show ENat.card (Fin 2 ⊕ Fin (0 + 2)) = 4
    simp [ENat.card_eq_coe_fintype_card]
  · show ENat.card (Fin 0 ⊕ ℕ) = ⊤
    exact ENat.card_eq_top_of_infinite

/-- The numeric interpretation: no stated rule for any operation key (binary32, `.unspecified`). -/
abbrev N : NumRules :=
  fun _ => ⟨FloatLib.Floats.Formats.BinaryInterchange.FloatFormat.binary32, .unspecified⟩

/-! ## The events -/

/-- Every event of thread `1` is of thread `1`. -/
theorem Poll.lab_thread : ∀ (p : Poll) (j : p.E), (p.lab j).thread = 1
  | .none, j => (j : Empty).elim
  | .exits k, j => by
    show (if (j : Fin (k + 2)).val ≤ k then load else exit1).thread = 1
    split <;> rfl
  | .spin, _ => rfl

/-- The events `.inl i` are of thread `0`. -/
theorem handLab_inl (m : ℕ) (p : Poll) (i : Fin m) : (handLab m p (.inl i)).thread = 0 := by
  obtain ⟨_ | _, _⟩ := i <;> rfl

/-- The events `.inr j` are of thread `1`. -/
theorem handLab_inr (m : ℕ) (p : Poll) (j : p.E) : (handLab m p (.inr j)).thread = 1 :=
  Poll.lab_thread p j

/-- No event of `hand L 0 p` is of thread `0`. -/
theorem hand0_thread (p : Poll) (e : Fin 0 ⊕ p.E) : (handLab 0 p e).thread ≠ 0 := by
  rcases e with i | j
  · exact i.elim0
  · rw [handLab_inr]; decide

/-- No event of `hand L m .none` is of thread `1`. -/
theorem handNone_thread (m : ℕ) (e : Fin m ⊕ Poll.none.E) : (handLab m .none e).thread ≠ 1 := by
  rcases e with i | j
  · rw [handLab_inl]; decide
  · exact (j : Empty).elim

/-! ## The hang across clusters -/

/-- **A candidate with no write, `fence.sc`, reads-from, coherence, Fence-SC order or dependency,
whose program order is a strict order with finitely many predecessors of each event
(`PTX.Cand.PoOrder`, as `Cand.WellFormed` asks since audit 106 H3: before, an acyclic program
order) and relates events of one thread (`PTX.Label.SameThread`, as `Cand.WellFormed` asks since
audit 104 F3), satisfies the clauses of every option**, for every such candidate:
its memory operations are reads of the initial value, and every edge of SC per location's cycle is
one of program order, which is acyclic (`Cand.PoOrder.acyclic`). -/
theorem allowed_of_noWrite (X : Cand) (hw : ∀ e, ¬ (X.lab e).IsWrite)
    (hfs : ∀ e, ¬ (X.lab e).IsFenceSC) (hrf : ∀ w r ℓ, ¬ X.rf w r ℓ) (hco : ∀ a b, ¬ X.co a b)
    (hsc : ∀ a b, ¬ X.sc a b) (hdep : ∀ a b, ¬ X.dep a b) (hsdep : ∀ a b, ¬ X.sdep a b)
    (hord : X.PoOrder)
    (hpt : ∀ a b, X.po a b → (X.lab a).SameThread (X.lab b)) (o : PTXOptions) : X.Allowed o := by
  refine ⟨⟨fun _ _ _ h => (hrf _ _ _ h).elim, fun _ _ _ _ h => (hrf _ _ _ h).elim,
    fun _ _ h => (hco _ _ h).elim, fun _ _ h => (hsc _ _ h).elim, hpt, hord⟩,
    ⟨fun _ h => hco _ _ h, fun _ _ _ h => (hco _ _ h).elim,
    fun w _ _ h => absurd h (hw w), fun w _ h => absurd h (hw w)⟩,
    fun w _ h => absurd h (hw w), fun _ w _ h => absurd h (hw w),
    fun a _ ha => absurd (Or.inr ha) (hw a), fun _ a _ hp => absurd (Or.inr hp.2.1) (hw a),
    ⟨fun _ _ _ _ h => hrf _ _ _ h, fun w _ _ _ h => hw w h.1⟩, ?_, ?_,
    fun _ => ⟨fun _ h => hsc _ _ h, fun _ _ _ h => (hsc _ _ h).elim,
      fun f _ _ hf => absurd hf (hfs f)⟩, ?_⟩
  · intro _ s _ _ a _ hcyc
    refine hord.acyclic a (Relation.TransGen.mono (fun x y h => ?_) a a hcyc)
    rcases h with ⟨-, -, h | ⟨_, h⟩ | h | ⟨-, _, h, -⟩⟩
    · exact h
    · exact (hrf _ _ _ h).elim
    · exact (hco _ _ h).elim
    · exact (hw _ h).elim
  · cases o.fenceSC with
    | absent => trivial
    | base => exact fun f _ hf => absurd hf (hfs f)
    | full => exact fun f _ hf => absurd hf (hfs f)
  · have nta : ∀ d, X.NoThinAir d := fun d a hcyc => by
      obtain ⟨b, h | ⟨_, h⟩, -⟩ := Relation.TransGen.head'_iff.mp hcyc
      · cases d
        · exact hdep _ _ h
        · exact hsdep _ _ h
      · exact hrf _ _ _ h
    cases o.nta with
    | absent => trivial
    | syntactic => exact nta .syn
    | semantic => exact nta .sem

/-- **`hand L m p`'s program order is a strict order with finitely many predecessors of each
event that relates any two distinct events of one thread** (`PTX.Cand.PoOrder`), at every launch, number `m` and poll `p`: the order of the indices within each
thread, and no edge across them; events of different threads are of different thread numbers. -/
theorem hand_poOrder (L : Launch) (m : ℕ) (p : Poll) : (hand L m p).PoOrder := by
  have hp : (∀ a, ¬ p.po a a) ∧ (∀ a b c, p.po a b → p.po b c → p.po a c) ∧
      (∀ b, {a | p.po a b}.Finite) ∧ ∀ a b, a = b ∨ p.po a b ∨ p.po b a := by
    cases p with
    | none =>
      exact ⟨fun a => (a : Empty).elim, fun a => (a : Empty).elim, fun b => (b : Empty).elim,
        fun a => (a : Empty).elim⟩
    | exits k =>
      exact ⟨fun a h => @lt_irrefl (Fin (k + 2)) _ a h,
        fun _ _ _ h h' => @lt_trans (Fin (k + 2)) _ _ _ _ h h',
        fun _ => Set.toFinite (α := Fin (k + 2)) _,
        fun a b => (@lt_trichotomy (Fin (k + 2)) _ a b).elim (fun h => .inr (.inl h))
          fun h => h.elim .inl fun h => .inr (.inr h)⟩
    | spin =>
      exact ⟨fun a h => @lt_irrefl ℕ _ a h, fun _ _ _ h h' => @lt_trans ℕ _ _ _ _ h h',
        fun b => Set.finite_lt_nat (b : ℕ),
        fun a b => (@lt_trichotomy ℕ _ a b).elim (fun h => .inr (.inl h))
          fun h => h.elim .inl fun h => .inr (.inr h)⟩
  have hthr : ∀ (i : Fin m) (j : p.E),
      ¬ ((hand L m p).lab (.inl i)).SameThread ((hand L m p).lab (.inr j)) := fun i j hs => by
    have h := congrArg (·.2.2.2) hs
    change (handLab m p (.inl i)).thread = (handLab m p (.inr j)).thread at h
    rw [handLab_inl, handLab_inr] at h
    exact absurd h (by decide)
  refine ⟨fun a h => ?_, fun a b c h h' => ?_, fun b => ?_, fun a b hs => ?_⟩
  · rcases a with i | i
    · exact lt_irrefl i h
    · exact hp.1 i h
  · rcases a with i | i <;> rcases b with j | j <;> rcases c with l | l
    all_goals first
      | exact (h : False).elim
      | exact (h' : False).elim
      | exact @lt_trans (Fin m) _ _ _ _ h h'
      | exact hp.2.1 _ _ _ h h'
  · rcases b with j | j
    · refine ((Set.toFinite (α := Fin m) {i | i < j}).image Sum.inl).subset fun a ha => ?_
      rcases a with i | i
      · exact ⟨i, ha, rfl⟩
      · exact (ha : False).elim
    · refine ((hp.2.2.1 j).image Sum.inr).subset fun a ha => ?_
      rcases a with i | i
      · exact (ha : False).elim
      · exact ⟨i, ha, rfl⟩
  · rcases a with i | i <;> rcases b with j | j
    · exact (@lt_trichotomy (Fin m) _ i j).elim (fun h => .inr (.inl h))
        fun h => h.elim (fun h => .inl (congrArg _ h)) fun h => .inr (.inr h)
    · exact absurd hs (hthr i j)
    · exact absurd (Eq.symm hs) (hthr j i)
    · exact (hp.2.2.2 i j).elim (fun h => .inl (congrArg _ h)) fun h => .inr h

/-- The loads of `p` are not writes or `fence.sc`, and the events of `hand L 0 p` neither. -/
theorem hand0_quiet (p : Poll) (hp : ∀ j, p.lab j = load) (e : Fin 0 ⊕ p.E) :
    ¬ (handLab 0 p e).IsWrite ∧ ¬ (handLab 0 p e).IsFenceSC := by
  rcases e with i | j
  · exact i.elim0
  · show ¬ (p.lab j).IsWrite ∧ ¬ (p.lab j).IsFenceSC
    rw [hp]
    exact ⟨fun h => Or.elim h (fun h => absurd h (by decide)) (fun h => absurd h (by decide)),
      fun h => absurd h.1 (by decide)⟩

/-- **The witness consists of reads of the initial value**: `hand L 0 .spin`, thread `1` loading the
flag forever and thread `0` never starting, satisfies the clauses of every option. -/
theorem starve_allowed (L : Launch) (o : PTXOptions) : (hand L 0 .spin).Allowed o := by
  refine allowed_of_noWrite _ (fun e => (hand0_quiet .spin (fun _ => rfl) e).1)
    (fun e => (hand0_quiet .spin (fun _ => rfl) e).2) ?_ (fun _ _ h => h) (fun _ _ h => h)
    (fun _ _ h => h) (fun _ _ h => h) (hand_poOrder L 0 .spin) (fun a b _ => ?_) o
  · rintro _ _ _ ⟨⟨h, -⟩, -⟩
    exact absurd h (by decide)
  · rcases a with i | _
    · exact i.elim0
    rcases b with j | _
    · exact j.elim0
    rfl

/-- `allowed_of_noWrite` at `hand twoL 0 .none`, the candidate with no event, at
`PTXOptions.bot`. -/
example : (hand twoL 0 .none).Allowed (.bot .generic .rfFr) :=
  allowed_of_noWrite _ (fun e => (hand0_quiet .none (fun j => (j : Empty).elim) e).1)
    (fun e => (hand0_quiet .none (fun j => (j : Empty).elim) e).2)
    (fun _ _ _ h => by obtain ⟨⟨h, -⟩, -⟩ := h; exact absurd h (by decide)) (fun _ _ h => h)
    (fun _ _ h => h)
    (fun _ _ h => h) (fun _ _ h => h)
    (hand_poOrder twoL 0 .none)
    (fun a _ _ => by rcases a with i | j; exact i.elim0; exact (j : Empty).elim) _

/-- The witness as an execution at the launch `L`. -/
def starveX (L : Launch) : (ptxSpace handoff obs).Exec L :=
  ⟨hand L 0 .spin, 0, by omega, .spin, rfl⟩

/-- **The witness is fair under `cudaStated cobs` across clusters**: thread `1` is the only started
thread and is infinite; thread `0` is in another cluster of a launch that is not cooperative, so
it is not guaranteed; thread `1`'s loads are device steps after every prefix; the flag has no
write, so its `co ∪ fr` is empty. -/
theorem starve_fair : (cudaStated cobs).Fair (starveX twoL) := by
  refine ⟨fun h => (h : False).elim, fun _ => ⟨?_, ?_, fun h => absurd h (by decide), ?_,
    ⟨trivial, trivial⟩⟩⟩
  · rintro a ⟨-, b, ⟨e, -, he⟩, -, hab⟩
    have hb : b = agentOf twoL 1 := by
      rcases e with i | j
      · exact i.elim0
      · exact he.symm.trans (congrArg (agentOf twoL) (handLab_inr 0 .spin j))
    subst hb
    have ha : a = agentOf twoL 1 := by
      rcases hab with h | ⟨-, ha, h⟩
      · exact h.symm
      · obtain h0 | h1 : a.2.2.2 = 0 ∨ a.2.2.2 = 1 := by have := ha.1; omega
        · rw [h0] at h
          exact absurd h (by decide)
        · exact ha.2.trans (congrArg (agentOf twoL) h1)
    subst ha
    left
    exact Infinite.of_injective
      (fun n : ℕ => (⟨Sum.inr n, hand_reached _ _ _ _, rfl⟩ :
        {e : Fin 0 ⊕ ℕ // Replay.Reached (hand twoL 0 .spin).PreservedRfBar e ∧
          ((hand twoL 0 .spin).lab e).tid = agentOf twoL 1}))
      (fun _ _ h => Sum.inr_injective (congrArg Subtype.val h))
  · intro q _ _
    have hq : Set.Finite (α := Fin 0 ⊕ ℕ) q.1.1 := q.1.2.1
    obtain ⟨n, hn⟩ := (hq.preimage (f := (Sum.inr : ℕ → Fin 0 ⊕ ℕ))
      fun _ _ _ _ h => Sum.inr_injective h).exists_notMem
    -- thread `1`'s load `n`, reached and outside `q`
    exact ⟨Sum.inr n, hand_reached _ _ _ _, hn, Nat.one_lt_two⟩
  · intro _ _ _ b
    refine Set.finite_empty.subset fun a ha => ?_
    rcases ha with h | ⟨-, _, h, -⟩
    · exact (h : False).elim
    · exact ((hand0_quiet .spin (fun _ => rfl) b).1 h).elim

/-- The witness's run is infinite: each of thread `1`'s loads is reached (`hand_reached`; for every
launch). -/
theorem starve_infiniteRun (L : Launch) : (ptxSpace handoff obs).infiniteRun (starveX L) :=
  Infinite.of_injective
    (fun n : ℕ => (⟨Sum.inr n, hand_reached _ _ _ _⟩ :
      {e : Fin 0 ⊕ ℕ // Replay.Reached (hand L 0 .spin).PreservedRfBar e}))
    (fun _ _ h => Sum.inr_injective (congrArg Subtype.val h))

/-- The witness is not complete: thread `0` has no exit. -/
theorem starve_not_complete (L : Launch) : ¬ (ptxSpace handoff obs).complete (starveX L) := by
  intro h
  obtain ⟨e, he, -⟩ := (h : ∀ a < 2, ∃ e : Fin 0 ⊕ ℕ,
    (handLab 0 .spin e).thread = a ∧ (handLab 0 .spin e).kind = .exit) 0 (by omega)
  exact hand0_thread .spin e he

/-- **The hand-off hangs across clusters**, at every option: under `cudaStated cobs`, the launch
`twoL` (each CTA its own cluster) has a maximal fair execution, consistent under `PTX95 handoff obs
o`, that is neither complete nor killed: thread `0` never starts and thread `1` loads the initial
value forever. One example. -/
theorem twoCta_hangs (o : PTXOptions) :
    Hangs (Ax (PTX95 handoff obs o) N) twoClusters (cudaStated cobs) :=
  ⟨twoL, ⟨by decide, rfl⟩, starveX twoL, (⟨starve_allowed twoL o, trivial⟩ : _ ∧ _),
    Or.inl (starve_infiniteRun twoL), starve_fair,
    starve_not_complete twoL, fun h => (h : False)⟩

/-- **REDESIGN.md 6.4's `twoCta_hangs_across_clusters`**, by one witness: a
`HangCert` of the family `fun o => Ax (PTX95 handoff obs o) N` under `cudaStated cobs`, with the
one launch `twoL` and the one execution `starveX twoL`, an execution of `Ax (PTX95 handoff obs o)
N` at every member `o` of `PTXOptions.tops`, maximal, fair, not complete and not killed. Tagged
`@[stratum L]`, so rule R6 checks it. One example. -/
@[stratum L]
theorem twoCta_hangs_across_clusters :
    HangsAtTops (fun o => Ax (PTX95 handoff obs o) N) twoClusters (cudaStated cobs) :=
  ⟨⟨twoL, ⟨by decide, rfl⟩, starveX twoL, fun o _ => (⟨starve_allowed twoL o, trivial⟩ : _ ∧ _),
    Or.inl (starve_infiniteRun twoL), starve_fair,
    starve_not_complete twoL, fun h => (h : False)⟩⟩

/-- **The hand-off hangs across clusters at each member of `PTXOptions.tops`**, the statement of
`twoCta_hangs_across_clusters` before round 105: `HangsAtTops.hangs` at it. -/
theorem twoCta_hangs_each_top : ∀ o ∈ PTXOptions.tops,
    Hangs (Ax (PTX95 handoff obs o) N) twoClusters (cudaStated cobs) :=
  twoCta_hangs_across_clusters.hangs

/-! ## Termination in one cluster -/

/-- At a launch that relates `b` to `a` (`Launch.CoProgress`: one cluster, or a cooperative
launch), under `cudaXcta cobs`, an execution in which a device thread `a` has no event while a
device thread `b` has one is not fair: `a` is guaranteed (CUDA §5.9.2) and neither infinite, done
nor blocked. -/
theorem idle_not_fair {L : Launch} {a b : ℕ} (hL : L.CoProgress b a)
    {X : (ptxSpace handoff obs).Exec L}
    (ha : a < 2) (hb : b < 2) (hs : ∃ e, (X.1.lab e).thread = b)
    (h : ∀ e, (X.1.lab e).thread ≠ a) : ¬ (cudaXcta cobs).Fair X := by
  intro hf
  obtain ⟨e₀, he₀⟩ := hs
  have hne : ∀ e, (X.1.lab e).tid ≠ agentOf L a := fun e he => h e (congrArg (·.2.2.2) he)
  rcases (hf.2 fun h => (h : False)).1 (agentOf L a)
      ⟨ha, agentOf L b, ⟨e₀, exec_reached X e₀, (exec_tid X e₀).trans (congrArg (agentOf L) he₀)⟩,
        hb, Or.inr ⟨⟨hb, rfl⟩, ⟨ha, rfl⟩, hL⟩⟩ with
    hi | ⟨e, -, he, -⟩ | hbl
  · have : Infinite
        {e // Replay.Reached X.1.PreservedRfBar e ∧ (X.1.lab e).tid = agentOf L a} := hi
    obtain ⟨⟨e, -, he⟩⟩ := Infinite.nonempty
      {e // Replay.Reached X.1.PreservedRfBar e ∧ (X.1.lab e).tid = agentOf L a}
    exact hne e he
  · exact hne e he
  · exact (hbl : False)

/-- In one cluster, under `cudaXcta cobs`, the finite executions `hand L 1 p` (thread `0` stored and
did not exit) are not fair: thread `0` is guaranteed and neither infinite, done nor blocked. -/
theorem hand1_not_fair {L : Launch} {p : Poll} [Finite p.E] (hX : handoff.cands L (hand L 1 p)) :
    ¬ (cudaXcta cobs).Fair (⟨hand L 1 p, hX⟩ : (ptxSpace handoff obs).Exec L) := by
  intro hf
  rcases (hf.2 fun h => (h : False)).1 (agentOf L 0)
      ⟨show 0 < 2 by decide, agentOf L 0,
        ⟨Sum.inl 0, hand_reached _ _ _ _,
          (exec_tid _ _).trans (congrArg (agentOf L) (handLab_inl 1 p 0))⟩,
        show 0 < 2 by decide, Or.inl rfl⟩ with
    hi | ⟨e, -, he, hk, -⟩ | hbl
  · exact not_infinite_iff_finite.mpr
      (inferInstance : Finite {e : Fin 1 ⊕ p.E //
        Replay.Reached (hand L 1 p).PreservedRfBar e ∧ ((hand L 1 p).lab e).tid = agentOf L 0}) hi
  · rcases e with i | j
    · obtain rfl : i = 0 := Subsingleton.elim _ _
      have hk' : Kind.write = Kind.exit := hk
      exact absurd hk' (by decide)
    · exact Nat.zero_ne_one
        (show (0 : ℕ) = 1 from (congrArg (·.2.2.2) he).symm.trans (handLab_inr 1 p j))
  · exact (hbl : False)

/-- Thread `1` has finitely many events under `Poll.none`. -/
instance : Finite Poll.none.E := inferInstanceAs (Finite Empty)

/-- Thread `1` has finitely many events under `Poll.exits k`. -/
instance (k : ℕ) : Finite (Poll.exits k).E := inferInstanceAs (Finite (Fin (k + 2)))

/-- Under `cudaXcta cobs`, at a launch that puts the threads `0` and `1` in different CTAs, an
execution `hand L m .spin` with `m ≥ 1` (the store has happened and thread `1` loads the initial
value forever) is not fair: the flag is awaited and fair under R-MEMFAIR-XCTA (its class
`FlagXcta` holds), and every load precedes the store in from-reads, so its `co ∪ fr` is not
prefix-finite. -/
theorem spin_not_fair {L : Launch} {m : ℕ} (hm : 0 < m) (hc : L.cta 0 ≠ L.cta 1)
    (hX : handoff.cands L (hand L m .spin)) :
    ¬ (cudaXcta cobs).Fair (⟨hand L m .spin, hX⟩ : (ptxSpace handoff obs).Exec L) := by
  intro hf
  have h := (hf.2 fun h => (h : False)).2.2.2.1 ()
    ⟨Sum.inr (0 : ℕ), handLab_inr m .spin (0 : ℕ)⟩
    (Or.inr ⟨rfl, ⟨Sum.inl ⟨0, hm⟩, handLab_inl m .spin ⟨0, hm⟩, rfl⟩,
      ⟨Sum.inr (0 : ℕ), handLab_inr m .spin (0 : ℕ), rfl⟩, hc⟩) (Sum.inl ⟨0, hm⟩)
  refine Set.infinite_of_injective_forall_mem (α := ℕ)
    (f := fun n => (Sum.inr n : Fin m ⊕ ℕ)) Sum.inr_injective (fun n => ?_) h
  refine Or.inr ⟨Sum.inr_ne_inl, 0, Or.inl rfl,
    ⟨Or.inr (Or.inl rfl), le_refl 0, show 0 < 0 + 4 by decide⟩,
    Or.inr ⟨Or.inl rfl, ⟨Or.inl (Or.inl rfl), le_refl 0, show 0 < 0 + 4 by decide⟩,
      fun w hw => ?_⟩⟩
  obtain ⟨-, ⟨_, -, hr⟩, -⟩ := hw
  exact hr

/-- `cudaXcta_memFair_iff` at `cobs` (audit GPU-09): a class `c` of the flag is
fair under `cudaXcta cobs` on device memory exactly when `c` holds (R-MEMFAIR-XCTA's condition,
`FlagXcta`), and on Tensor Memory never. Before F7 the flag was fair on every kind. -/
example (c : Prop) : ((cudaXcta cobs).memFair .device c ↔ c) ∧ ¬ (cudaXcta cobs).memFair .tmem c :=
  ⟨⟨fun h => ((cudaXcta_memFair_iff cobs .device c).1 h).elim
      (fun h => h.elim False.elim False.elim) fun h => h.2,
    fun h => (cudaXcta_memFair_iff cobs .device c).2 (.inr ⟨rfl, h⟩)⟩,
    fun h => ((cudaXcta_memFair_iff cobs .tmem c).1 h).elim
      (fun h => h.elim False.elim False.elim) fun h => nomatch h.1⟩

/-- One CTA of the hand-off's two threads (grid `1×1×1`, block `2×1×1`). -/
def ctaL : Launch := { twoL with grid := Dim3.one, block := ⟨2, 1, 1⟩ }

/-- **Audit 103 F7's regression** (one example, every observations): at `ctaL`, one CTA of both
threads, no progress observations of the hand-off that put its two placed threads in one CTA
(`sameCta` at the device threads `Dev ctaL`, the qualified threads `agentOf ctaL 0` and
`agentOf ctaL 1`) have a constant-true `xctaWord`, since `hand ctaL 2 (.exits 0)` awaits the flag
and `CudaObs.xctaWord_meets` would give a started store and a started waiter, placed threads
(`exec_tid`), in different CTAs. Audit 106 M4: before, the premise asked `sameCta` at every two
tuples of the thread numbers `0` and `1`, tuples of other CTAs and GPUs included, which
observations comparing the agents' CTAs (`cobs`) do not meet; that form is
`no_constant_xctaWord_of_numbers`. Before audit 103 F7, `cobs` had `xctaWord _ := True`, and the
flag was fair under `cudaXcta cobs` at every launch. -/
theorem no_constant_xctaWord (O : CudaObs (ptxSpace handoff obs))
    (hcta : ∀ a b, Dev ctaL a → Dev ctaL b → O.sameCta ctaL a b) :
    ¬ ∀ c, O.xctaWord c := fun h => by
  let X : handoff.Candidate ctaL := ⟨hand ctaL 2 (.exits 0), 2, le_rfl, .exits 0, rfl⟩
  obtain ⟨_, _, ⟨e, -, rfl⟩, ⟨e', -, rfl⟩, ha, hb, -, -, hn⟩ := O.xctaWord_meets (L := ctaL) X ()
    ⟨Sum.inr ⟨0, by decide⟩, handLab_inr 2 (.exits 0) _⟩ (h _)
  exact hn (hcta _ _ ⟨ha, exec_tid X e⟩ ⟨hb, exec_tid X e'⟩)

/-- `no_constant_xctaWord` with its premise before audit 106 M4: `sameCta` at every two tuples of
the thread numbers `0` and `1` at `ctaL`, which includes the placed threads (`Dev ctaL`). -/
theorem no_constant_xctaWord_of_numbers (O : CudaObs (ptxSpace handoff obs))
    (hcta : ∀ a b : ℕ × ℕ × ℕ × ℕ, a.2.2.2 < 2 → b.2.2.2 < 2 → O.sameCta ctaL a b) :
    ¬ ∀ c, O.xctaWord c :=
  no_constant_xctaWord O fun a b ha hb => hcta a b ha.1 hb.1

/-- `cobs` with the `sameCta` of the fixture before audit 106 M4: `Launch.cta` at the agents'
thread numbers, which ignores the tuples' CTA fields (`agentCta` reads them now). -/
abbrev numObs : CudaObs (ptxSpace handoff obs) :=
  { cobs with
    sameCta := fun (L : Launch) a b => L.cta a.2.2.2 = L.cta b.2.2.2
    xctaWord_meets := fun {L} X _ _ ⟨⟨e, he, hk⟩, ⟨e', he', hk'⟩, hc⟩ =>
      ⟨(X.1.lab e).tid, (X.1.lab e').tid, ⟨e, exec_reached X e, rfl⟩,
        ⟨e', exec_reached X e', rfl⟩,
        show (X.1.lab e).thread < 2 by rw [he]; decide,
        show (X.1.lab e').thread < 2 by rw [he']; decide, ⟨e, rfl, hk⟩, ⟨e', rfl, hk'⟩,
        show L.cta (X.1.lab e).thread ≠ L.cta (X.1.lab e').thread by rw [he, he']; exact hc⟩
    blockAtomic_meets := fun _ _ _ h => False.elim h }

/-- `no_constant_xctaWord` at `cobs`, whose `sameCta` compares the agents' qualified CTAs: `ctaL`
places both threads in its one CTA, so neither `xctaWord` nor R-MEMFAIR-XCTA makes the flag of
`hand ctaL 2 (.exits 0)` fair; and `no_constant_xctaWord_of_numbers` at `numObs`, whose `sameCta`
reads the thread numbers. -/
example : ¬ (∀ c, cobs.xctaWord c) ∧
    ¬ MemFairXcta cobs .device ((ptxSpace handoff obs).wordClass
      (⟨hand ctaL 2 (.exits 0), 2, le_rfl, .exits 0, rfl⟩ : handoff.Candidate ctaL) ()) ∧
    ¬ (∀ c, numObs.xctaWord c) :=
  ⟨no_constant_xctaWord cobs fun a b ha hb => by
      rw [ha.2, hb.2]
      exact (agentCta_agentOf_eq ctaL _ _).2
        ((Nat.div_eq_of_lt ha.1).trans (Nat.div_eq_of_lt hb.1).symm),
    fun h => h.2.2.2 (by decide),
    no_constant_xctaWord_of_numbers numObs fun a b ha hb =>
      show ctaL.cta a.2.2.2 = ctaL.cta b.2.2.2 from
      (Nat.div_eq_of_lt ha).trans (Nat.div_eq_of_lt hb).symm⟩

/-- **Audit 106 M4's regression** (one example): `cobs`, which compares the agents' qualified CTAs,
fails the premise `no_constant_xctaWord` had before (`no_constant_xctaWord_of_numbers`'s): the
tuples `(0, 0, 0, 0)` and `(0, 0, 1, 1)`, of the thread numbers `0` and `1` in different CTAs, are
not `sameCta` at `ctaL`. The premise holds at the placed threads (`Dev ctaL`). -/
example : ¬ ∀ a b : ℕ × ℕ × ℕ × ℕ, a.2.2.2 < 2 → b.2.2.2 < 2 → cobs.sameCta ctaL a b :=
  fun h => (by decide : (0 : ℕ) ≠ 1)
    (congrArg (·.2.2) (h (0, 0, 0, 0) (0, 0, 1, 1) (by decide) (by decide)))

/-- **`MemFairXcta.meets` at the hand-off** (for every launch that puts the threads `0` and `1`
in different CTAs): R-MEMFAIR-XCTA makes the flag of `hand L 2 (.exits 0)` fair on device memory,
and so (`MemFairXcta.meets`) two started device threads of the hand-off, a storer and a waiter,
are in different CTAs of `L`. -/
theorem flag_xcta_cross {L : Launch} (hc : L.cta 0 ≠ L.cta 1) :
    ∃ a b, a < 2 ∧ b < 2 ∧ L.cta a ≠ L.cta b := by
  let X : handoff.Candidate L := ⟨hand L 2 (.exits 0), 2, le_rfl, .exits 0, rfl⟩
  obtain ⟨-, _, _, ⟨e, -, rfl⟩, ⟨e', -, rfl⟩, ha, hb, -, -, hn⟩ := MemFairXcta.meets cobs (X := X)
    (x := ()) ⟨Sum.inr ⟨0, by decide⟩, handLab_inr 2 (.exits 0) _⟩
    ⟨rfl, ⟨Sum.inl ⟨0, by decide⟩, handLab_inl 2 (.exits 0) _, rfl⟩,
      ⟨Sum.inr ⟨0, by decide⟩, handLab_inr 2 (.exits 0) _, rfl⟩, hc⟩
  refine ⟨(X.1.lab e).thread, (X.1.lab e').thread, ha, hb, fun h => hn ?_⟩
  show agentCta L (X.1.lab e).tid = agentCta L (X.1.lab e').tid
  rw [exec_tid X e, exec_tid X e']
  exact (agentCta_agentOf_eq L _ _).2 h

/-- `flag_xcta_cross` at `oneL` (two CTAs of one cluster) and at `twoL` (two clusters). -/
example : (∃ a b, a < 2 ∧ b < 2 ∧ oneL.cta a ≠ oneL.cta b) ∧
    ∃ a b, a < 2 ∧ b < 2 ∧ twoL.cta a ≠ twoL.cta b :=
  ⟨flag_xcta_cross (by decide), flag_xcta_cross (by decide)⟩

/-- The stores of the flag in the execution `X`, read off its labels (the first):
the qualified thread `a` stores the flag when one of its events is a write (the hand-off's one
write is thread `0`'s store of the flag). -/
def labStore {L : Launch} (X : (ptxSpace handoff obs).Exec L) (_ : Unit)
    (a : ℕ × ℕ × ℕ × ℕ) : Prop :=
  ∃ e, (X.1.lab e).tid = a ∧ (X.1.lab e).kind = .write

/-- The waits on the flag in `X`, read off its labels: the qualified thread `b` waits on the flag
when one of its events is a read (every read of the hand-off is a load of the flag). -/
def labWait {L : Launch} (X : (ptxSpace handoff obs).Exec L) (_ : Unit)
    (b : ℕ × ℕ × ℕ × ℕ) : Prop :=
  ∃ e, (X.1.lab e).tid = b ∧ (X.1.lab e).kind = .read

/-- **`cobs` is faithful** (the first): its qualifying stores and waiters are the
label-derived `labStore` and `labWait`, and its `sameCta` compares the agents' qualified CTAs
(`agentCta`), the placement (`CudaObs.XctaFaithful`), so
`MemFairXcta.meets_faithful` applies to it. -/
theorem cobs_xctaFaithful : cobs.XctaFaithful agentCta labStore labWait :=
  ⟨id, id, id⟩

/-- **No faithful observations make the store-free spin fair by R-MEMFAIR-XCTA** (the first; for every observations faithful to the labels and the placement, and every launch):
the flag of `hand L 0 .spin`, which thread `1` loads forever while thread `0` never runs, is not
fair under `MemFairXcta O`, since `MemFairXcta.meets_faithful` would give a thread with a write
event. -/
theorem spin_not_xcta_of_faithful (O : CudaObs (ptxSpace handoff obs))
    (hf : O.XctaFaithful agentCta labStore labWait) {L : Launch}
    (hX : handoff.cands L (hand L 0 .spin)) :
    ¬ MemFairXcta O .device ((ptxSpace handoff obs).wordClass
      (⟨hand L 0 .spin, hX⟩ : (ptxSpace handoff obs).Exec L) ()) := fun h => by
  obtain ⟨-, a, -, -, -, -, -, ⟨e, -, hk⟩, -⟩ := MemFairXcta.meets_faithful O hf
    (X := (⟨hand L 0 .spin, hX⟩ : (ptxSpace handoff obs).Exec L)) (x := ())
    ⟨Sum.inr (0 : ℕ), handLab_inr 0 .spin (0 : ℕ)⟩ h
  rcases e with ⟨_, h0⟩ | j
  · exact absurd h0 (Nat.not_lt_zero _)
  · exact absurd hk (by simp [hand, placed, handLab, Poll.lab, load, store])

/-- `spin_not_xcta_of_faithful` at `cobs` (`cobs_xctaFaithful`), at `twoL` and at `oneL`. -/
example : ¬ MemFairXcta cobs .device ((ptxSpace handoff obs).wordClass
      (⟨hand twoL 0 .spin, 0, by decide, .spin, rfl⟩ : (ptxSpace handoff obs).Exec twoL) ()) ∧
    ¬ MemFairXcta cobs .device ((ptxSpace handoff obs).wordClass
      (⟨hand oneL 0 .spin, 0, by decide, .spin, rfl⟩ : (ptxSpace handoff obs).Exec oneL) ()) :=
  ⟨spin_not_xcta_of_faithful cobs cobs_xctaFaithful _,
    spin_not_xcta_of_faithful cobs cobs_xctaFaithful _⟩

/-- **Audit 104 F7's (the first) observations**: `cobs` with no two threads in one CTA
(`sameCta`), every thread a qualifying store and a waiter of the flag, and every class meeting
R-MEMFAIR-XCTA (`xctaWord`). They meet `CudaObs.xctaWord_meets`: an awaited flag gives a started
device thread, the qualified thread of a load, taken as both the store and the waiter. -/
abbrev trueObs : CudaObs (ptxSpace handoff obs) :=
  { cobs with
    sameCta := fun _ _ _ => False
    xctaStore := fun _ _ _ => True
    waiter := fun _ _ _ => True
    xctaWord := fun _ => True
    xctaWord_meets := fun X _ ⟨e, he⟩ _ => ⟨(X.1.lab e).tid, (X.1.lab e).tid,
      ⟨e, exec_reached X e, rfl⟩, ⟨e, exec_reached X e, rfl⟩,
      show (X.1.lab e).thread < 2 by rw [he]; decide,
      show (X.1.lab e).thread < 2 by rw [he]; decide, trivial, trivial, id⟩
    xctaWord_static := fun _ _ _ _ h => h
    blockAtomic_meets := fun _ _ _ h => False.elim h }

/-- **Audit 104 F7's (the first) regression** (one example): under `trueObs` the flag of the
store-free spin `hand twoL 0 .spin` is fair by R-MEMFAIR-XCTA (`MemFairXcta`), and
`MemFairXcta.meets` gives its two witnesses; `trueObs` fails the premise of
`MemFairXcta.meets_faithful` (`CudaObs.XctaFaithful`), as `spin_not_xcta_of_faithful` shows. -/
example : MemFairXcta trueObs .device ((ptxSpace handoff obs).wordClass
      (⟨hand twoL 0 .spin, 0, by decide, .spin, rfl⟩ : (ptxSpace handoff obs).Exec twoL) ()) ∧
    ¬ trueObs.XctaFaithful agentCta labStore labWait :=
  ⟨⟨rfl, trivial⟩, fun hf => spin_not_xcta_of_faithful trueObs hf (L := twoL)
    ⟨0, by decide, .spin, rfl⟩ ⟨rfl, trivial⟩⟩

/-- `MemFairXcta.static` at `cobs`, at `oneL` and at `twoL` (the second): the flag
of `hand L 2 (.exits 0)`, fair by R-MEMFAIR-XCTA there, is not of an object with automatic
storage duration, and is in device memory (R-XCTA-DEVICE). -/
example : (¬ cobs.automatic (L := oneL) ⟨hand oneL 2 (.exits 0), 2, le_rfl, .exits 0, rfl⟩ () ∧
      XctaDevice .device) ∧
    (¬ cobs.automatic (L := twoL) ⟨hand twoL 2 (.exits 0), 2, le_rfl, .exits 0, rfl⟩ () ∧
      XctaDevice .device) :=
  ⟨MemFairXcta.static cobs ⟨Sum.inr ⟨0, by decide⟩, handLab_inr 2 (.exits 0) _⟩
      ⟨rfl, ⟨Sum.inl ⟨0, by decide⟩, handLab_inl 2 (.exits 0) _, rfl⟩,
        ⟨Sum.inr ⟨0, by decide⟩, handLab_inr 2 (.exits 0) _, rfl⟩, by decide⟩,
    MemFairXcta.static cobs ⟨Sum.inr ⟨0, by decide⟩, handLab_inr 2 (.exits 0) _⟩
      ⟨rfl, ⟨Sum.inl ⟨0, by decide⟩, handLab_inl 2 (.exits 0) _, rfl⟩,
        ⟨Sum.inr ⟨0, by decide⟩, handLab_inr 2 (.exits 0) _, rfl⟩, by decide⟩⟩

/-- Under `cudaXcta cobs`, the execution with no event is not fair: the host waits at the empty
prefix, at which both threads are launchable, and no device thread steps after it. -/
theorem empty_not_fair {L : Launch} (hX : handoff.cands L (hand L 0 .none)) :
    ¬ (cudaXcta cobs).Fair (⟨hand L 0 .none, hX⟩ : (ptxSpace handoff obs).Exec L) := by
  intro hf
  have q : Cut (hand L 0 .none) :=
    ⟨⟨∅, Set.finite_empty, fun _ _ _ h => (h : False).elim⟩, fun _ h => (h : False).elim⟩
  obtain ⟨e, -⟩ := (hf.2 fun h => (h : False)).2.1 q ⟨trivial, Or.inl trivial⟩
    ⟨agentOf L 0, show 0 < 2 by decide, Or.inr ⟨⟨show 0 < 2 by decide, rfl⟩, fun e _ => by
      rcases e with i | j
      · exact i.elim0
      · exact (j : Empty).elim⟩⟩
  rcases e with i | j
  · exact i.elim0
  · exact (j : Empty).elim

/-- The executions `hand L 2 (.exits k)` are complete: both threads have exited. -/
theorem exits_complete {L : Launch} {k : ℕ} (hX : handoff.cands L (hand L 2 (.exits k))) :
    (ptxSpace handoff obs).complete
      (⟨hand L 2 (.exits k), hX⟩ : (ptxSpace handoff obs).Exec L) := by
  intro a ha
  obtain rfl | rfl : a = 0 ∨ a = 1 := by omega
  · exact ⟨Sum.inl 1, rfl, rfl⟩
  · refine ⟨Sum.inr ⟨k + 1, by omega⟩, handLab_inr 2 _ _, ?_⟩
    show (if k + 1 ≤ k then load else exit1).kind = .exit
    split
    · omega
    · rfl

/-- **REDESIGN.md 6.4's `twoCta_terminates_in_cluster`**, at every option: under `cudaStated cobs`
with R-MEMFAIR-XCTA (`cudaXcta cobs`), every maximal fair execution of the hand-off at `oneL` (both
CTAs in one cluster) under `PTX95 handoff obs o` is complete, and no kill is admitted. The proof
uses no clause of `PTX95`: every listed candidate that is fair is complete. One example. -/
theorem twoCta_terminates_in_cluster (o : PTXOptions) :
    Terminates (Ax (PTX95 handoff obs o) N) oneCluster (cudaXcta cobs) := by
  refine ⟨trivial, ?_⟩
  rintro L ⟨-, rfl⟩ ⟨X, m, hm, p, rfl⟩ - - hf
  rcases p with _ | k | _
  · interval_cases m
    · exact (empty_not_fair _ hf).elim
    · exact (hand1_not_fair _ hf).elim
    · exact (idle_not_fair (a := 1) (b := 0) (by decide) (by decide) (by decide)
        ⟨Sum.inl 0, handLab_inl 2 .none 0⟩ (handNone_thread 2) hf).elim
  · interval_cases m
    · exact (idle_not_fair (a := 0) (b := 1) (by decide) (by decide) (by decide)
        ⟨Sum.inr ⟨0, by omega⟩, handLab_inr 0 _ _⟩ (hand0_thread _) hf).elim
    · exact (hand1_not_fair _ hf).elim
    · exact exits_complete _
  · interval_cases m
    · exact (idle_not_fair (a := 0) (b := 1) (by decide) (by decide) (by decide)
        ⟨Sum.inr (0 : ℕ), handLab_inr 0 .spin (0 : ℕ)⟩ (hand0_thread _) hf).elim
    · exact (spin_not_fair (by decide) (by decide) _ hf).elim
    · exact (spin_not_fair (by decide) (by decide) _ hf).elim

/--
info: footprint of GPUCore.Tests.Handoff.twoCta_hangs_across_clusters: 23 clauses
  GPUCore.CudaEnvHolds: CUDA-5.9.1-HOST-CFP, CUDA-5.9.3.1-DEPS (prog), tiers {stated}, status {active}
  GPUCore.CudaGuaranteed: CUDA-5.9.2-RES-CLUSTER, CUDA-5.9.2-OTHER-CLUSTERS (prog), tiers {stated}, status {active}
  GPUCore.CudaKick: CUDA-5.9.3-RES-KICK, CUDA-5.9.3-HOST-POLL, CUDA-5.9.3-ENV-ALONE, R-KICK-ENABLED (prog), tiers {stated, reading}, status {active}
  GPUCore.CudaMemFair: CUDA-5.9.2-Execution.Model.Device.0, PTX-8.6.1-CROSS-PROXY (mem, prog), tiers {stated, example}, status {active}
  GPUCore.cudaMinimal: CUDA-5.9.3-Execution.Model.API.2 (prog), tiers {example}, status {active}
  GPUCore.PTX.NoMixedRace: PTX-8.7.2-MIXED (mem), tiers {stated}, status {active}
  GPUCore.PTX.Cand.Atomicity: PTX-8.10.3-ATOMICITY (mem), tiers {stated}, status {active}
  GPUCore.PTX.Cand.BarSW: R-BAR-PHASE (mem), tiers {reading}, status {active}
  GPUCore.PTX.Cand.CausalityAx: PTX-8.10.6-CAUSALITY (mem), tiers {stated}, status {active}
  GPUCore.PTX.Cand.Cause: R-CAUSALITY-SHAPE (mem), tiers {reading}, status {active}
  GPUCore.PTX.Cand.CoDef: PTX-8.9.6-CO (mem), tiers {stated}, status {active}
  GPUCore.PTX.Cand.Coherence: PTX-8.10.1-COHERENCE (mem), tiers {stated}, status {active}
  GPUCore.PTX.Cand.FenceSCAx: PTX-8.10.2-FENCE-SC (mem), tiers {stated}, status {active}
  GPUCore.PTX.Cand.FenceSCOverBase: R-FENCE-SC-BASE (mem), tiers {reading}, status {active}
  GPUCore.PTX.Cand.NTASem: PTX-8.10.4-NTA (mem), tiers {stated}, status {active}
  GPUCore.PTX.Cand.NTASyn: R-NTA-SYNTACTIC (mem), tiers {reading}, status {active}
  GPUCore.PTX.Cand.PPBase: R-SAMEADDR (mem), tiers {reading}, status {active}
  GPUCore.PTX.Cand.Racy: PTX-8.7.1-RACE (mem), tiers {stated}, status {active}
  GPUCore.PTX.Cand.ReadsInit: R-INIT-WRITE (mem), tiers {reading}, status {active}
  GPUCore.PTX.Cand.RmwAtomicity: PTX-8.10.3-RMW (mem), tiers {stated}, status {active}
  GPUCore.PTX.Cand.RmwSerial: R-RMW-SERIAL, PTX-8.7.2-RMW-PARTIAL (mem), tiers {stated, reading}, status {active}
  GPUCore.PTX.Cand.SCOrder: PTX-8.9.3-SC-ORDER (mem), tiers {stated}, status {active}
  GPUCore.PTX.Cand.SCPerLocAx: PTX-8.10.5-SC-PER-LOC (mem), tiers {stated}, status {active}
  liveness-only: GPUCore.Admission, GPUCore.EnvPremises, GPUCore.ProgressModel, GPUCore.cudaStated
-/
#guard_msgs in
#footprint twoCta_hangs_across_clusters

/--
info: footprint of GPUCore.Tests.Handoff.twoCta_terminates_in_cluster: 25 clauses
  GPUCore.CudaEnvHolds: CUDA-5.9.1-HOST-CFP, CUDA-5.9.3.1-DEPS (prog), tiers {stated}, status {active}
  GPUCore.CudaGuaranteed: CUDA-5.9.2-RES-CLUSTER, CUDA-5.9.2-OTHER-CLUSTERS (prog), tiers {stated}, status {active}
  GPUCore.CudaKick: CUDA-5.9.3-RES-KICK, CUDA-5.9.3-HOST-POLL, CUDA-5.9.3-ENV-ALONE, R-KICK-ENABLED (prog), tiers {stated, reading}, status {active}
  GPUCore.CudaMemFair: CUDA-5.9.2-Execution.Model.Device.0, PTX-8.6.1-CROSS-PROXY (mem, prog), tiers {stated, example}, status {active}
  GPUCore.MemFairXcta: R-MEMFAIR-XCTA, R-STORAGE-DURATION (mem), tiers {reading}, status {active}
  GPUCore.XctaDevice: R-XCTA-DEVICE (mem), tiers {reading}, status {active}
  GPUCore.cudaMinimal: CUDA-5.9.3-Execution.Model.API.2 (prog), tiers {example}, status {active}
  GPUCore.PTX.NoMixedRace: PTX-8.7.2-MIXED (mem), tiers {stated}, status {active}
  GPUCore.PTX.Cand.Atomicity: PTX-8.10.3-ATOMICITY (mem), tiers {stated}, status {active}
  GPUCore.PTX.Cand.BarSW: R-BAR-PHASE (mem), tiers {reading}, status {active}
  GPUCore.PTX.Cand.CausalityAx: PTX-8.10.6-CAUSALITY (mem), tiers {stated}, status {active}
  GPUCore.PTX.Cand.Cause: R-CAUSALITY-SHAPE (mem), tiers {reading}, status {active}
  GPUCore.PTX.Cand.CoDef: PTX-8.9.6-CO (mem), tiers {stated}, status {active}
  GPUCore.PTX.Cand.Coherence: PTX-8.10.1-COHERENCE (mem), tiers {stated}, status {active}
  GPUCore.PTX.Cand.FenceSCAx: PTX-8.10.2-FENCE-SC (mem), tiers {stated}, status {active}
  GPUCore.PTX.Cand.FenceSCOverBase: R-FENCE-SC-BASE (mem), tiers {reading}, status {active}
  GPUCore.PTX.Cand.NTASem: PTX-8.10.4-NTA (mem), tiers {stated}, status {active}
  GPUCore.PTX.Cand.NTASyn: R-NTA-SYNTACTIC (mem), tiers {reading}, status {active}
  GPUCore.PTX.Cand.PPBase: R-SAMEADDR (mem), tiers {reading}, status {active}
  GPUCore.PTX.Cand.Racy: PTX-8.7.1-RACE (mem), tiers {stated}, status {active}
  GPUCore.PTX.Cand.ReadsInit: R-INIT-WRITE (mem), tiers {reading}, status {active}
  GPUCore.PTX.Cand.RmwAtomicity: PTX-8.10.3-RMW (mem), tiers {stated}, status {active}
  GPUCore.PTX.Cand.RmwSerial: R-RMW-SERIAL, PTX-8.7.2-RMW-PARTIAL (mem), tiers {stated, reading}, status {active}
  GPUCore.PTX.Cand.SCOrder: PTX-8.9.3-SC-ORDER (mem), tiers {stated}, status {active}
  GPUCore.PTX.Cand.SCPerLocAx: PTX-8.10.5-SC-PER-LOC (mem), tiers {stated}, status {active}
  liveness-only: GPUCore.Admission, GPUCore.EnvPremises, GPUCore.ProgressModel, GPUCore.cudaStated, GPUCore.cudaXcta
-/
#guard_msgs in
#footprint twoCta_terminates_in_cluster

/-- info: lint_strata: 2 declarations, no violation -/
#guard_msgs in
#lint_strata twoCta_hangs_across_clusters twoCta_terminates_in_cluster

end GPUCore.Tests.Handoff
