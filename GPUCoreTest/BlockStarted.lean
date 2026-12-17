module

public import GPUCoreTest.BlockAtomic
public import GPUCore.PTXSpace

/-!
# The same-block rule's started threads and its transport to a ground truth (R111-M1)

Audit 111 M1: after R107-M2, `CudaMemFair.meets` concluded a hand-off on the events
(`ExecSpace.Exec.BlockHandoff`) and no longer that its two threads had started, and
`CudaObs.BlockFaithful` and `CudaMemFair.meets_faithful`, the transport to a supplied `cta`,
`stores` and `waits`, were deleted. Now:

* `ExecSpace.ReachedStarted` (GPUCore/Progress.lean): the agent of a reached event has started, a
  structural invariant of `machineSpace` (`machineSpace_reachedStarted`, instances in
  GPUCoreTest/MachineReplay.lean) and `PTX.ptxSpace` (`PTX.ptxSpace_reachedStarted`), and of
  `wgen` (`wgen_reachedStarted`).
* `CudaMemFair.meets_agents`: 73414c17's `CudaMemFair.meets`, two started device threads of one
  CTA, one storing the word and one awaiting it, read on the events; here at `blockObs` (the
  hand-off over `ptxSpace`) and at `wObs` (the generated weak runs).
* `ExecSpace.BlockFaithful` and `CudaMemFair.meets_faithful`: 73414c17's transport, with the
  faithfulness of the space's event readings; `PTX.ptxSpace_blockFaithful` at two observations of
  the hand-off, `wgen_blockFaithful`, and `meets_faithful` at `blockObs` and `wObs`.
* Audit 114 M3: `PTX.ptxSpace_blockFaithful` reads the word (`PTX.Cand.StoresWord`,
  `PTX.Cand.AwaitsWord`), and `PTX.ptxSpace_meets_agents` and `PTX.ptxSpace_meets_faithful` have
  no premise; here at `blockObs` and `Tests.Handoff.obs`. The regression that a write of another
  word does not meet `StoresWord` is GPUCoreTest/PTXSpace.lean's `uniform_not_storesWord`.
-/

@[expose] public section

namespace GPUCore.Tests.BlockStarted

section Handoff

open GPUCore GPUCore.Tests.Handoff GPUCore.Tests.BlockAtomic PTX

/-- `PTX.ptxSpace_reachedStarted` at two observations of the hand-off, `bobs` and `Tests.Handoff.obs`
(R111-M1). -/
example : (ptxSpace handoff bobs).ReachedStarted ∧ (ptxSpace handoff obs).ReachedStarted :=
  ⟨ptxSpace_reachedStarted _ _, ptxSpace_reachedStarted _ _⟩

/-- `CudaMemFair.meets_agents` at `blockObs`, at `ctaL` with two stale reads (R111-M1): two started
device threads of one CTA store the flag and await it at reached events. -/
example : ∃ a b, (ptxSpace handoff bobs).started
      (⟨hand ctaL 2 (.exits 2), 2, le_rfl, .exits 2, rfl⟩ : (ptxSpace handoff bobs).Exec ctaL) a ∧
    (ptxSpace handoff bobs).started
      (⟨hand ctaL 2 (.exits 2), 2, le_rfl, .exits 2, rfl⟩ : (ptxSpace handoff bobs).Exec ctaL) b ∧
    ExecSpace.Exec.StoresAt (S := ptxSpace handoff bobs)
      (⟨hand ctaL 2 (.exits 2), 2, le_rfl, .exits 2, rfl⟩ : (ptxSpace handoff bobs).Exec ctaL) () a ∧
    ExecSpace.Exec.AwaitsAt (S := ptxSpace handoff bobs)
      (⟨hand ctaL 2 (.exits 2), 2, le_rfl, .exits 2, rfl⟩ : (ptxSpace handoff bobs).Exec ctaL) () b ∧
    (a.1, a.2.1, a.2.2.1) = (b.1, b.2.1, b.2.2.1) :=
  match (CudaMemFair.meets_agents blockObs (ptxSpace_reachedStarted _ _) (k := .device)
      (X := ⟨hand ctaL 2 (.exits 2), 2, le_rfl, .exits 2, rfl⟩)
      ⟨Sum.inr (0 : Fin 4), handLab_inr 2 (.exits 2) (0 : Fin 4)⟩
      (block_handoff_qualifies (L := ctaL) (by decide) 2 _ _)).resolve_left id with
  | ⟨a, b, ha, hb, _, _, hs, hw, hsb⟩ => ⟨a, b, ha, hb, hs, hw, hsb⟩

/-- `PTX.ptxSpace_blockFaithful` at two observations of the hand-off, `bobs` and
`Tests.Handoff.obs` (R111-M1). -/
example : (ptxSpace handoff bobs).BlockFaithful (fun _ a => (a.1, a.2.1, a.2.2.1))
      (fun X x a => X.1.StoresWord bobs x a) (fun X x b => X.1.AwaitsWord bobs x b) ∧
    (ptxSpace handoff obs).BlockFaithful (fun _ a => (a.1, a.2.1, a.2.2.1))
      (fun X x a => X.1.StoresWord obs x a) (fun X x b => X.1.AwaitsWord obs x b) :=
  ⟨ptxSpace_blockFaithful _ _, ptxSpace_blockFaithful _ _⟩

/-- `PTX.ptxSpace_meets_agents` at `blockObs`, at `ctaL` with two stale reads: the
example above with no `ExecSpace.ReachedStarted` premise. -/
example : ∃ a b, (ptxSpace handoff bobs).started
      (⟨hand ctaL 2 (.exits 2), 2, le_rfl, .exits 2, rfl⟩ : (ptxSpace handoff bobs).Exec ctaL) a ∧
    (ptxSpace handoff bobs).started
      (⟨hand ctaL 2 (.exits 2), 2, le_rfl, .exits 2, rfl⟩ : (ptxSpace handoff bobs).Exec ctaL) b ∧
    ExecSpace.Exec.StoresAt (S := ptxSpace handoff bobs)
      (⟨hand ctaL 2 (.exits 2), 2, le_rfl, .exits 2, rfl⟩ : (ptxSpace handoff bobs).Exec ctaL) () a ∧
    ExecSpace.Exec.AwaitsAt (S := ptxSpace handoff bobs)
      (⟨hand ctaL 2 (.exits 2), 2, le_rfl, .exits 2, rfl⟩ : (ptxSpace handoff bobs).Exec ctaL) () b ∧
    (a.1, a.2.1, a.2.2.1) = (b.1, b.2.1, b.2.2.1) :=
  match (ptxSpace_meets_agents blockObs (k := .device)
      (X := ⟨hand ctaL 2 (.exits 2), 2, le_rfl, .exits 2, rfl⟩)
      ⟨Sum.inr (0 : Fin 4), handLab_inr 2 (.exits 2) (0 : Fin 4)⟩
      (block_handoff_qualifies (L := ctaL) (by decide) 2 _ _)).resolve_left id with
  | ⟨a, b, ha, hb, _, _, hs, hw, hsb⟩ => ⟨a, b, ha, hb, hs, hw, hsb⟩

/-- `CudaMemFair.meets_faithful` at `blockObs` and `PTX.ptxSpace_blockFaithful`, at `ctaL` with
three stale reads (R111-M1): two started device threads with one grid, cluster and CTA
index write and read the flag at reached device-scope atomic accesses of its bytes. -/
example : ∃ a b, (ptxSpace handoff bobs).started
      (⟨hand ctaL 2 (.exits 3), 2, le_rfl, .exits 3, rfl⟩ : (ptxSpace handoff bobs).Exec ctaL) a ∧
    (ptxSpace handoff bobs).started
      (⟨hand ctaL 2 (.exits 3), 2, le_rfl, .exits 3, rfl⟩ : (ptxSpace handoff bobs).Exec ctaL) b ∧
    (hand ctaL 2 (.exits 3)).StoresWord bobs () a ∧ (hand ctaL 2 (.exits 3)).AwaitsWord bobs () b ∧
    (a.1, a.2.1, a.2.2.1) = (b.1, b.2.1, b.2.2.1) :=
  match (CudaMemFair.meets_faithful blockObs (ptxSpace_reachedStarted _ _)
      (ptxSpace_blockFaithful _ _) (k := .device)
      (X := ⟨hand ctaL 2 (.exits 3), 2, le_rfl, .exits 3, rfl⟩)
      ⟨Sum.inr (0 : Fin 5), handLab_inr 2 (.exits 3) (0 : Fin 5)⟩
      (block_handoff_qualifies (L := ctaL) (by decide) 3 _ _)).resolve_left id with
  | ⟨a, b, ha, hb, _, _, hs, hw, hc⟩ => ⟨a, b, ha, hb, hs, hw, hc⟩

/-- `PTX.ptxSpace_meets_faithful` at `blockObs`, at `ctaL` with three stale reads:
the example above with no premise. -/
example : ∃ a b, (ptxSpace handoff bobs).started
      (⟨hand ctaL 2 (.exits 3), 2, le_rfl, .exits 3, rfl⟩ : (ptxSpace handoff bobs).Exec ctaL) a ∧
    (ptxSpace handoff bobs).started
      (⟨hand ctaL 2 (.exits 3), 2, le_rfl, .exits 3, rfl⟩ : (ptxSpace handoff bobs).Exec ctaL) b ∧
    (hand ctaL 2 (.exits 3)).StoresWord bobs () a ∧ (hand ctaL 2 (.exits 3)).AwaitsWord bobs () b ∧
    (a.1, a.2.1, a.2.2.1) = (b.1, b.2.1, b.2.2.1) :=
  match (ptxSpace_meets_faithful blockObs (k := .device)
      (X := ⟨hand ctaL 2 (.exits 3), 2, le_rfl, .exits 3, rfl⟩)
      ⟨Sum.inr (0 : Fin 5), handLab_inr 2 (.exits 3) (0 : Fin 5)⟩
      (block_handoff_qualifies (L := ctaL) (by decide) 3 _ _)).resolve_left id with
  | ⟨a, b, ha, hb, _, _, hs, hw, hc⟩ => ⟨a, b, ha, hb, hs, hw, hc⟩

/-- `PTX.ptxSpace_meets_faithful` at `Tests.Handoff.obs` (every CUDA observations,
memory kind, launch, execution and awaited word). -/
example (C : CudaObs (ptxSpace handoff obs)) {k : MemKind} {L : Launch}
    {X : (ptxSpace handoff obs).Exec L} {x : obs.Word} (hx : (ptxSpace handoff obs).awaited X x)
    (h : CudaMemFair C k ((ptxSpace handoff obs).wordClass X x)) :
    C.crossProxy ((ptxSpace handoff obs).wordClass X x) ∨ ∃ a b,
      (ptxSpace handoff obs).started X a ∧ (ptxSpace handoff obs).started X b ∧
      (ptxSpace handoff obs).device a ∧ (ptxSpace handoff obs).device b ∧
      X.1.StoresWord obs x a ∧ X.1.AwaitsWord obs x b ∧
      (a.1, a.2.1, a.2.2.1) = (b.1, b.2.1, b.2.2.1) :=
  ptxSpace_meets_faithful C hx h

end Handoff

section Weak

open GPUCore GPUCore.Tests.Generated

/-- **In `wgen` the agent of a step has started** (R111-M1): `wgen`'s events are the steps of the
schedule, each reached, of the thread that takes it, and a thread has started when it has a step. -/
theorem wgen_reachedStarted : wgen.ReachedStarted := fun {_ τ} e a _ ha => by
  rcases hτ : τ e.1 with _ | ⟨a', f⟩
  · simp [hτ] at ha
  · simp only [hτ, Option.map_some, Option.some.injEq] at ha
    subst ha
    exact ⟨e.1, f, hτ⟩

/-- **`wgen`'s same-block readings are faithful to the roles** (R111-M1): a thread that stores the
flag at a step is Device.0's producer stepping at its first instruction, a thread that awaits it
the consumer, and the launch places every two threads in one CTA (`cta := ()`). -/
theorem wgen_blockFaithful : wgen.BlockFaithful (fun _ _ => ())
    (fun {p} τ _ a => ∃ i f, τ i = some (a, f) ∧ role p a = .producer)
    (fun {p} τ _ b => ∃ i f, τ i = some (b, f) ∧ role p b = .consumer) where
  store_of := fun {_ τ _ _} ⟨s, _, ha, a', f, hτ, hr, _⟩ => by
    simp only [hτ, Option.map_some, Option.some.injEq] at ha
    subst ha
    exact ⟨s.1, f, hτ, hr⟩
  wait_of := fun {_ τ _ _} ⟨w, _, hb, b', f, hτ, hr, _⟩ => by
    simp only [hτ, Option.map_some, Option.some.injEq] at hb
    subst hb
    exact ⟨w.1, f, hτ, hr⟩
  cta_of := fun _ => rfl

/-- `CudaMemFair.meets_agents` at `wObs` (R111-M1; every weak schedule of Device.0 whose flag is
awaited and of a fair class): two started threads store the flag and await it at steps. -/
example {τ : ℕ → Option (Fin 2 × Bool)} (hx : wgen.awaited (L := Prog.device0) τ ())
    (h : CudaMemFair wObs .device (wgen.wordClass (L := Prog.device0) τ ())) :
    ∃ a b, wgen.started (L := Prog.device0) τ a ∧ wgen.started (L := Prog.device0) τ b ∧
      ExecSpace.Exec.StoresAt (S := wgen) (L := Prog.device0) τ () a ∧
      ExecSpace.Exec.AwaitsAt (S := wgen) (L := Prog.device0) τ () b :=
  match (CudaMemFair.meets_agents wObs wgen_reachedStarted hx h).resolve_left id with
  | ⟨a, b, ha, hb, _, _, hs, hw, _⟩ => ⟨a, b, ha, hb, hs, hw⟩

/-- `CudaMemFair.meets_faithful` at `wObs` and `wgen_blockFaithful` (R111-M1; every weak schedule
of Device.0 whose flag is awaited and of a fair class, on Tensor Memory): Device.0's producer and
its consumer have started, each at a step of its role. -/
example {τ : ℕ → Option (Fin 2 × Bool)} (hx : wgen.awaited (L := Prog.device0) τ ())
    (h : CudaMemFair wObs .tmem (wgen.wordClass (L := Prog.device0) τ ())) :
    ∃ a b, (∃ i f, τ i = some (a, f) ∧ role Prog.device0 a = .producer) ∧
      ∃ i f, τ i = some (b, f) ∧ role Prog.device0 b = .consumer :=
  match (CudaMemFair.meets_faithful wObs wgen_reachedStarted wgen_blockFaithful hx h).resolve_left
      id with
  | ⟨a, b, _, _, _, _, hs, hw, _⟩ => ⟨a, b, hs, hw⟩

end Weak

end GPUCore.Tests.BlockStarted
