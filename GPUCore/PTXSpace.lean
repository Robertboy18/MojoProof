module

public import GPUCore.PTX95
public import GPUCore.PTXLaws
public import GPUCore.ProgressModels

/-!
# Readings of `ptxSpace` and of the PTX replay beside GPUCore/PTX95.lean

GPUCore/PTX95.lean is at its size bound, so these theorems about its definitions live here.

* `PTX.ptxSpace_blockHandoff_bytes`, for every program, observations, launch,
  candidate and word: a same-block hand-off of the word in `ptxSpace` is a reached device-scope
  atomic write and a reached device-scope atomic read that access the same bytes, at least one,
  the word's (`SpaceObs.wordByte`). Before audit 111 H1 each access had to touch some byte of
  the word, so a store and a read of disjoint bytes were a hand-off
  (scratch/s113/m/verify/R111-H1.lean).
* `PTX.Cand.PreservedRfSW`: round 109's replay relation (2ec35787's
  `Cand.PreservedRfBar`: preserved program order, reads-from or barrier synchronization), with
  round 109's `Cand.reached_of_order` and `Interleaving.reached` as
  `PTX.Cand.PreservedRfSW.reached_of_order` and `PTX.Interleaving.reached_preservedRfSW`. The
  tip's `Cand.PreservedRfBar` adds the barrier holds (`Cand.BarHold`) and the
  dependencies, so it reaches fewer events (`PTX.Cand.PreservedRfSW.reached_of_reached`), and
  the old statements at the tip's relation are false (scratch/s114/a/verify/R110-M3.lean, at
  GPUCoreTest/PTXReplay.lean's `bw`).
* `PTX.ptxSpace_reachedStarted` and `PTX.ptxSpace_blockFaithful` (R111-M1): the agent of a
  reached event has started (`ExecSpace.ReachedStarted`), and the same-block readings are
  faithful to the labels' writes and reads of the word's bytes and to the placement
  (`ExecSpace.BlockFaithful`), the premises of `CudaMemFair.meets_agents` and
  `CudaMemFair.meets_faithful`; audit 114 M3: the readings are word-specific (before, any reached
  write or read of the thread, of any word), and `PTX.ptxSpace_meets_agents` and
  `PTX.ptxSpace_meets_faithful` are the two theorems with those premises discharged.
* `PTX.Cand.arrive_or_exit_of_coversThreads`: a participant universe from the
  launch (`Launch.threads`, `Launch.qualified`) and a coverage premise (`PTX.Cand.CoversThreads`)
  under which a reached barrier wait has, for every participant of its CTA, an arrive or a reached
  exit. `Cand.BarHold` reads a CTA's threads as those with an event, so without the coverage a
  one-thread candidate replays completely at a launch whose CTA has a second thread.

GPUCoreTest/PTXSpace.lean has the instances.
-/

@[expose] public section

namespace GPUCore.PTX

/-- **A same-block hand-off in `ptxSpace` accesses one range of bytes** (for every
program, observations, launch, candidate and word): its store is a reached device-scope atomic
write and its read a reached device-scope atomic read, and the two access exactly the same bytes,
at least one: the bytes of the word (`SpaceObs.wordByte`). -/
@[stratum U]
theorem ptxSpace_blockHandoff_bytes {P : Prog} {O : SpaceObs P} {L : Launch}
    {X : (ptxSpace P O).Exec L} {x : O.Word}
    (h : ExecSpace.Exec.BlockHandoff (S := ptxSpace P O) X x) :
    ∃ s w : X.1.E, Replay.Reached X.1.PreservedRfBar s ∧ Replay.Reached X.1.PreservedRfBar w ∧
      (X.1.lab s).IsWrite ∧ (X.1.lab w).IsRead ∧ (X.1.lab s).DeviceAtomic ∧
      (X.1.lab w).DeviceAtomic ∧ (∃ ℓ, (X.1.lab s).Byte ℓ ∧ (X.1.lab w).Byte ℓ) ∧
      ∀ ℓ, (X.1.lab s).Byte ℓ ↔ (X.1.lab w).Byte ℓ := by
  obtain ⟨s, w, -, -, hs, hw, -, -, -, -, ⟨h1, h2, ⟨ℓ, hℓ⟩, h3⟩, ⟨h4, h5, -, h6⟩, -⟩ := h
  exact ⟨s, w, hs, hw, h1, h4, h2, h5, ⟨ℓ, (h3 ℓ).1 hℓ, (h6 ℓ).1 hℓ⟩,
    fun ℓ => (h3 ℓ).symm.trans (h6 ℓ)⟩

/-- **In `ptxSpace` the agent of a reached event has started** (R111-M1; for every program and
observations): `ptxSpace` reads `started` as a reached event of the thread, so
`ExecSpace.ReachedStarted` holds. -/
@[stratum U]
theorem ptxSpace_reachedStarted (P : Prog) (O : SpaceObs P) : (ptxSpace P O).ReachedStarted :=
  fun e _ hr ha => ⟨e, hr, Option.some_inj.1 ha⟩

/-- `X.StoresWord O x a`: the thread `a` writes the word `x` at a reached event of `X`: by a device-scope atomic write (`Label.DeviceAtomic`) of exactly the word's bytes
(`SpaceObs.wordByte`), at least one. -/
def Cand.StoresWord {P : Prog} (O : SpaceObs P) (X : Cand) (x : O.Word)
    (a : ℕ × ℕ × ℕ × ℕ) : Prop :=
  ∃ s : X.E, Replay.Reached X.PreservedRfBar s ∧ (X.lab s).tid = a ∧ (X.lab s).IsWrite ∧
    (X.lab s).DeviceAtomic ∧ (∃ ℓ, O.wordByte x ℓ) ∧ ∀ ℓ, O.wordByte x ℓ ↔ (X.lab s).Byte ℓ

/-- `X.AwaitsWord O x b`: the thread `b` reads the word `x` at a reached event of `X`: by a device-scope atomic read of exactly the word's bytes, at least one. -/
def Cand.AwaitsWord {P : Prog} (O : SpaceObs P) (X : Cand) (x : O.Word)
    (b : ℕ × ℕ × ℕ × ℕ) : Prop :=
  ∃ w : X.E, Replay.Reached X.PreservedRfBar w ∧ (X.lab w).tid = b ∧ (X.lab w).IsRead ∧
    (X.lab w).DeviceAtomic ∧ (∃ ℓ, O.wordByte x ℓ) ∧ ∀ ℓ, O.wordByte x ℓ ↔ (X.lab w).Byte ℓ

/-- **`ptxSpace`'s same-block readings are faithful to the labels and the placement** (R111-M1; for every program and observations): a thread that stores the word `x` at a reached
event (`ExecSpace.Exec.StoresAt`) writes `x` at a reached event (`Cand.StoresWord`: a device-scope
atomic write of exactly the bytes of `x`), one that awaits `x` (`ExecSpace.Exec.AwaitsAt`) so reads
`x` (`Cand.AwaitsWord`), and two threads that the launch places in one CTA (`ExecSpace.sameBlock`)
have one grid, cluster and CTA index (`(a.1, a.2.1, a.2.2.1)`). Before audit 114 M3 the store and
wait readings were any reached write and any reached read of the thread, of any bytes, so a store
to another word met them (scratch/s115/a/verify/R114-M3.lean). -/
@[stratum U]
theorem ptxSpace_blockFaithful (P : Prog) (O : SpaceObs P) :
    (ptxSpace P O).BlockFaithful (fun _ a => (a.1, a.2.1, a.2.2.1))
      (fun X x a => X.1.StoresWord O x a) (fun X x b => X.1.AwaitsWord O x b) where
  store_of := fun ⟨s, hr, ha, hs⟩ => ⟨s, hr, Option.some_inj.1 ha, hs⟩
  wait_of := fun ⟨w, hr, hb, hw⟩ => ⟨w, hr, Option.some_inj.1 hb, hw⟩
  cta_of := id

/-- **CUDA's same-block memory fairness over `ptxSpace`, with no premise** (for
every program, observations, CUDA observations, memory kind, launch, candidate and awaited word):
`CudaMemFair.meets_agents` with its premise `ExecSpace.ReachedStarted` discharged
(`ptxSpace_reachedStarted`). When `CudaMemFair C k` takes the class of the awaited word `x` to be
fair, its class is cross-proxy, or started device threads `a` and `b`, which the launch places in
one CTA, store `x` and read it at reached events. -/
@[stratum E]
theorem ptxSpace_meets_agents {P : Prog} {O : SpaceObs P} (C : CudaObs (ptxSpace P O))
    {k : MemKind} {L : Launch} {X : (ptxSpace P O).Exec L} {x : O.Word}
    (hx : (ptxSpace P O).awaited X x) (h : CudaMemFair C k ((ptxSpace P O).wordClass X x)) :
    C.crossProxy ((ptxSpace P O).wordClass X x) ∨ ∃ a b, (ptxSpace P O).started X a ∧
      (ptxSpace P O).started X b ∧ (ptxSpace P O).device a ∧ (ptxSpace P O).device b ∧
      ExecSpace.Exec.StoresAt (S := ptxSpace P O) X x a ∧
      ExecSpace.Exec.AwaitsAt (S := ptxSpace P O) X x b ∧ (ptxSpace P O).sameBlock L a b :=
  CudaMemFair.meets_agents C (ptxSpace_reachedStarted P O) hx h

/-- **CUDA's same-block memory fairness over `ptxSpace`, read on the labels, with no premise**
(for every program, observations, CUDA observations, memory kind, launch, candidate
and awaited word): `CudaMemFair.meets_faithful` with its premises discharged
(`ptxSpace_reachedStarted`, `ptxSpace_blockFaithful`). When `CudaMemFair C k` takes the class of
the awaited word `x` to be fair, its class is cross-proxy, or a started device thread `a` writes
`x` and a started device thread `b` of `a`'s grid, cluster and CTA reads `x`, each at a reached
device-scope atomic access of exactly the bytes of `x` (`Cand.StoresWord`, `Cand.AwaitsWord`).
Over a general `ExecSpace` neither premise holds: `ExecSpace.ReachedStarted` and
`ExecSpace.BlockFaithful` are properties of the space's readings. -/
@[stratum E]
theorem ptxSpace_meets_faithful {P : Prog} {O : SpaceObs P} (C : CudaObs (ptxSpace P O))
    {k : MemKind} {L : Launch} {X : (ptxSpace P O).Exec L} {x : O.Word}
    (hx : (ptxSpace P O).awaited X x) (h : CudaMemFair C k ((ptxSpace P O).wordClass X x)) :
    C.crossProxy ((ptxSpace P O).wordClass X x) ∨ ∃ a b, (ptxSpace P O).started X a ∧
      (ptxSpace P O).started X b ∧ (ptxSpace P O).device a ∧ (ptxSpace P O).device b ∧
      X.1.StoresWord O x a ∧ X.1.AwaitsWord O x b ∧
      (a.1, a.2.1, a.2.2.1) = (b.1, b.2.1, b.2.2.1) :=
  CudaMemFair.meets_faithful C (ptxSpace_reachedStarted P O) (ptxSpace_blockFaithful P O) hx h

/-- `L.qualified t`: the thread `t` of the launch `L` as a qualified PTX thread, in the form of
`Label.tid` (R110-M1): the launch's device as its GPU, the linear index of its cluster
(`Launch.clusterIndex`), its CTA (`Launch.cta`) and its number `t` in the grid. A reading
(docs/TRUST.md T79): a label's thread number numbers the thread in its grid. -/
def _root_.GPUCore.Launch.qualified (L : Launch) (t : ℕ) : ℕ × ℕ × ℕ × ℕ :=
  (L.device, L.clusterIndex t, L.cta t, t)

/-- `L.threads`: the qualified threads (`Launch.qualified`) of the threads of the grid of `L`
(`Launch.InGrid`; R110-M1), the participants of the barriers of a launch. -/
def _root_.GPUCore.Launch.threads (L : Launch) : Set (ℕ × ℕ × ℕ × ℕ) :=
  {q | ∃ t, L.InGrid t ∧ L.qualified t = q}

/-- `X.CoversThreads T`: every qualified thread of `T` has an event in the candidate `X`
(R110-M1). `T` is a participant universe, such as the threads of a launch (`Launch.threads`).
`Cand.BarHold` reads the threads of a CTA as those with an event in `X`, so it reads every thread of
`T` only in a candidate that covers `T`. -/
def Cand.CoversThreads (X : Cand) (T : Set (ℕ × ℕ × ℕ × ℕ)) : Prop :=
  ∀ t ∈ T, ∃ x, (X.lab x).tid = t

/-- **A reached barrier wait has, for each participant of its CTA, an arrive or a reached exit**
(R110-M1; for every candidate that covers the participant universe `T`, `Cand.CoversThreads`,
barrier wait `e` reached at `Cand.PreservedRfBar` and participant `t ∈ T` of `e`'s GPU, cluster and
CTA): the thread `t` has an arrive at `e`'s barrier and phase, or an exit of `t` is reached
(`Cand.arrive_or_exit_of_reached` at the event of `t` that `CoversThreads` gives). Without the
coverage it fails: GPUCoreTest/PTXSpace.lean's `one_regression`, a one-thread candidate at a
launch whose CTA has a second thread. -/
@[stratum U]
theorem Cand.arrive_or_exit_of_coversThreads {X : Cand} {T : Set (ℕ × ℕ × ℕ × ℕ)}
    (hT : X.CoversThreads T) {e : X.E} (hw : (X.lab e).kind = .barWait)
    (he : Replay.Reached X.PreservedRfBar e) {t : ℕ × ℕ × ℕ × ℕ} (ht : t ∈ T)
    (hc : (t.1, t.2.1, t.2.2.1) = ((X.lab e).gpu, (X.lab e).cluster, (X.lab e).cta)) :
    (∃ a, (X.lab a).kind = .barArrive ∧ (X.lab a).tid = t ∧ (X.lab a).bar = (X.lab e).bar ∧
      (X.lab a).phase = (X.lab e).phase) ∨
    ∃ y, (X.lab y).kind = .exit ∧ (X.lab y).tid = t ∧ Replay.Reached X.PreservedRfBar y := by
  obtain ⟨x, rfl⟩ := hT t ht
  exact Cand.arrive_or_exit_of_reached hw
    ⟨⟨congrArg (·.1) hc, congrArg (·.2.1) hc⟩, congrArg (·.2.2) hc⟩ he

namespace Cand

/-- `X.PreservedRfSW e' e`: round 109's replay relation (2ec35787's `Cand.PreservedRfBar`): `e'` precedes `e` in preserved program order (`Cand.Preserved`), `e` reads from
`e'` at some byte, or the arrive `e'` synchronizes with the wait `e` (`Cand.BarSW`). The tip's
`Cand.PreservedRfBar` adds the holds of a wait (`Cand.BarHold`) and the
dependencies. -/
def PreservedRfSW (X : Cand) (e' e : X.E) : Prop :=
  X.Preserved e' e ∨ (∃ ℓ, X.rf e' e ℓ) ∨ X.BarSW e' e

/-- **Round 109's relation is in the tip's** (for every candidate and two events):
`Cand.PreservedRfSW` is contained in `Cand.PreservedRfBar` (`Cand.BarSW` is a barrier need,
`Cand.BarNeeds`). -/
@[stratum U]
theorem PreservedRfSW.le {X : Cand} {e' e : X.E} (h : X.PreservedRfSW e' e) :
    X.PreservedRfBar e' e :=
  h.elim .inl fun h => h.elim (fun h => .inr (.inl h)) fun h => .inr (.inr (.inl (.inl h)))

/-- **An event reached at the tip's relation is reached at round 109's** (for every candidate and
event; `Replay.Reached.mono` at `PreservedRfSW.le`). -/
@[stratum U]
theorem PreservedRfSW.reached_of_reached {X : Cand} {e : X.E}
    (h : Replay.Reached X.PreservedRfBar e) : Replay.Reached X.PreservedRfSW e :=
  h.mono fun _ _ => PreservedRfSW.le

/-- **2ec35787's `Cand.reached_of_order`, at round 109's relation** (for every
candidate, order, and event): when program order, reads-from and barrier synchronization
(`Cand.BarSW`) go forward in `t` and finitely many events lie below each bound, every event is
reached at `Cand.PreservedRfSW`. At the tip's relation the statement is false
(scratch/s114/a/verify/R110-M3.lean); its form there is `Cand.reached_of_order`, which also asks
the holds and the dependencies forward. -/
@[stratum U]
theorem PreservedRfSW.reached_of_order {X : Cand} (t : X.E → ℕ)
    (hpo : ∀ a b, X.po a b → t a < t b) (hrf : ∀ w r ℓ, X.rf w r ℓ → t w < t r)
    (hbar : ∀ a b, X.BarSW a b → t a < t b) (hfin : ∀ n, {e | t e ≤ n}.Finite) (e : X.E) :
    Replay.Reached X.PreservedRfSW e :=
  Replay.reached_of_time t (fun a b h => h.elim (fun h => hpo a b h.1) fun h =>
    h.elim (fun ⟨ℓ, h⟩ => hrf a b ℓ h) (hbar a b)) hfin e

end Cand

/-- **2ec35787's `Interleaving.reached`, at round 109's relation** (for every valid
interleaving and event): every event is reached at `Cand.PreservedRfSW`. At the tip's relation the
statement is false (scratch/s114/a/verify/R110-M3.lean, at a valid interleaving whose wait its own
thread's exit holds); its form there is `Interleaving.reached`, which asks the holds forward. -/
@[stratum U]
theorem Interleaving.reached_preservedRfSW (tr : Interleaving) (hw : tr.Valid) (e : tr.toCand.E) :
    Replay.Reached tr.toCand.PreservedRfSW e :=
  Cand.PreservedRfSW.reached_of_order (X := tr.toCand) (fun e => e.val) (fun _ _ h => h.1)
    (fun _ _ _ h => h.1) (fun a b h => hw.2.2 a b h) (fun _ => Set.toFinite _) e

end GPUCore.PTX
