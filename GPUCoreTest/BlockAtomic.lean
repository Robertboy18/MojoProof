module

public import GPUCoreTest.Handoff
public import GPUCoreTest.Generated

/-!
# The same-block rule reads a hand-off on the events (R107-M2, B154)

CUDA's stated memory fairness (`CudaMemFair`, GPUCore/ProgressModels.lean) has a same-block
branch, read from the example CUDA-5.9.2-Execution.Model.Device.0 (GPUCore/Registry/NVIDIA.lean:
a thread spins on an atomic object that a thread of its block stores; "Outcome: grid eventually
terminates per device.threads.4 because the atomic object does not have automatic storage
duration."). Audit 106 M6: that branch asked only the storage condition. R107-M2: then it asked
the observer's own `blockStore`, `blockWait` and `sameCta`, so an observer that took every thread
to store and await every word (round 108's `unfaithfulObs`, scratch/s111/a/verify/R107-M2.lean)
made the awaited flag of the store-free spin `hand L 0 .spin` fair; B154: at observations
faithful to the labels the store was any write. Now `CudaObs.blockAtomic_meets` asks of every
awaited word of a same-block class a hand-off on the execution's events
(`ExecSpace.Exec.BlockHandoff`): a reached device-scope atomic store and a reached device-scope
atomic read of the word (in `PTX.ptxSpace`, labels that write and read exactly the word's
bytes, `PTX.Label.DeviceAtomic`; audit 111 H1: before, a byte of the word), by device threads that the launch places in one CTA.

* `spin_not_blockAtomic`: under every observations of the hand-off's candidates and every
  progress observations of them, an awaited word of the store-free spin `hand L 0 .spin` is fair
  under `CudaMemFair` only as cross-proxy; `spin_not_qualifies`, the negative fixture that
  replaces round 108's `spin_qualifies_unfaithful`: no observations of `ptxSpace handoff obs`
  qualify the spin's flag by the same-block branch, so `unfaithfulObs` (every class a same-block
  atomic, none cross-proxy) is no `CudaObs` (scratch/s111/a/verify/R107-M2-tip-reject.lean, rejected at
  its `evStores`).
* `blockObs` and `block_handoff_qualifies`: the positive same-block hand-off. With the flag's class
  read off the labels (`FlagBlock`: a device-scope atomic store by thread `0`, a device-scope
  atomic read by thread `1`, one CTA), the flag of `hand L 2 (.exits k)` is fair under
  `CudaMemFair blockObs` at every launch that places both threads in one CTA and every number `k`
  of stale reads; instances at `ctaL` at two sizes, and the flag at `twoL`, two CTAs, is not fair.
  `deviceAtomic_weak_cta`: B154's labels, a weak store and a CTA-scope store, are no device-scope
  atomics.
* `wdevice0_qualifies` and `wdevice0_not_qualifies`: over the generated weak runs
  (GPUCoreTest/Generated.lean, a second space), the flag of Device.0, a same-block atomic
  hand-off, is fair under `CudaMemFair wObs` exactly when thread `1`, its producer, has stepped;
  `CudaMemFair.meets` at `wObs` gives the producer's step at its store and the consumer's read.
-/

@[expose] public section

namespace GPUCore.Tests.BlockAtomic

section Handoff

open GPUCore GPUCore.Tests.Handoff PTX

/-- **The store-free spin is no same-block hand-off** (audit 106 M6's and R107-M2's regression;
every observations `O'` of the hand-off's candidates, every progress observations `O` of them,
every launch at which `hand L 0 .spin` is a candidate, every awaited word and memory kind): if
`CudaMemFair O k` takes the class of the word to be fair, the class is cross-proxy. No event of
`hand L 0 .spin` writes (`hand0_quiet`), so `CudaMemFair.meets` finds no store on its events.
Before R107-M2 this needed observations faithful to the candidate's writes
(`CudaObs.BlockFaithful`), and round 108's `unfaithfulObs` made the flag fair by the same-block
branch (scratch/s111/a/verify/R107-M2.lean). -/
theorem spin_not_blockAtomic {O' : SpaceObs handoff} (O : CudaObs (ptxSpace handoff O'))
    {L : Launch} (hX : handoff.cands L (hand L 0 .spin)) {x : O'.Word}
    (hx : (ptxSpace handoff O').awaited (⟨hand L 0 .spin, hX⟩ : (ptxSpace handoff O').Exec L) x)
    {k : MemKind}
    (h : CudaMemFair O k ((ptxSpace handoff O').wordClass
      (⟨hand L 0 .spin, hX⟩ : (ptxSpace handoff O').Exec L) x)) :
    O.crossProxy ((ptxSpace handoff O').wordClass
      (⟨hand L 0 .spin, hX⟩ : (ptxSpace handoff O').Exec L) x) :=
  (CudaMemFair.meets O hx h).resolve_right
    fun ⟨s, _, _, _, _, _, _, _, _, _, hs, _⟩ => (hand0_quiet .spin (fun _ => rfl) s).1 hs.1

/-- **No observations qualify the store-free spin by the same-block branch** (R107-M2's negative
fixture, which replaces round 108's `spin_qualifies_unfaithful`; every progress observations of
`ptxSpace handoff obs`, every launch at which `hand L 0 .spin` is a candidate, every memory kind):
the class of its awaited flag is not fair under `CudaMemFair O k` unless it is cross-proxy
(`spin_not_blockAtomic` at `obs`, whose flag the spin's loads await). -/
theorem spin_not_qualifies (O : CudaObs (ptxSpace handoff obs)) {L : Launch}
    (hX : handoff.cands L (hand L 0 .spin)) {k : MemKind}
    (hc : ¬ O.crossProxy ((ptxSpace handoff obs).wordClass
      (⟨hand L 0 .spin, hX⟩ : (ptxSpace handoff obs).Exec L) ())) :
    ¬ CudaMemFair O k ((ptxSpace handoff obs).wordClass
      (⟨hand L 0 .spin, hX⟩ : (ptxSpace handoff obs).Exec L) ()) := fun h =>
  hc (spin_not_blockAtomic O hX ⟨Sum.inr (0 : ℕ), handLab_inr 0 .spin (0 : ℕ)⟩ h)

/-- `spin_not_qualifies` at `twoL`: round 108's `unfaithfulObs`, every class a same-block atomic
and none cross-proxy, is no `CudaObs` of the hand-off. -/
example : ¬ ∃ O : CudaObs (ptxSpace handoff obs), (∀ c, O.blockAtomic c) ∧ ∀ c, ¬ O.crossProxy c :=
  fun ⟨O, hb, hc⟩ => spin_not_qualifies O (L := twoL) (k := .device) ⟨0, by decide, .spin, rfl⟩
    (hc _) (.inl (hb _))

/-- `spin_not_qualifies` at `cobs`, at `oneL`, on Tensor Memory. -/
example : ¬ CudaMemFair cobs .tmem ((ptxSpace handoff obs).wordClass
      (⟨hand oneL 0 .spin, 0, by decide, .spin, rfl⟩ : (ptxSpace handoff obs).Exec oneL) ()) :=
  spin_not_qualifies cobs _ id

/-! ### The positive same-block hand-off -/

/-- The flag's class for the same-block rule in the candidate `X` at the launch `L`: thread `0`
has a device-scope atomic write of exactly the flag's four bytes, thread `1` a device-scope atomic
read of exactly them (`PTX.Label.DeviceAtomic`; audit 111 H1: before, of the first byte), and `L`
places the two threads in one CTA (`Launch.cta`). -/
abbrev FlagBlock (L : Launch) (X : Cand) : Prop :=
  (∃ e, (X.lab e).thread = 0 ∧ (X.lab e).IsWrite ∧ (X.lab e).DeviceAtomic ∧
      ∀ ℓ, ℓ < 4 ↔ (X.lab e).Byte ℓ) ∧
    (∃ e, (X.lab e).thread = 1 ∧ (X.lab e).IsRead ∧ (X.lab e).DeviceAtomic ∧
      ∀ ℓ, ℓ < 4 ↔ (X.lab e).Byte ℓ) ∧
    L.cta 0 = L.cta 1

/-- `obs` with the flag's class `FlagBlock`, the same-block hand-off read off the labels. -/
noncomputable abbrev bobs : SpaceObs handoff := { obs with wordClass := fun {L} X _ => FlagBlock L X.1 }

/-- **The same-block observations of the hand-off**: `cobs`'s progress observations, with the
flag a same-block atomic exactly when its class, `FlagBlock`, holds (`blockAtomic`), and none
taken to meet R-MEMFAIR-XCTA's condition. They meet `CudaObs.blockAtomic_meets` on the events:
thread `0`'s write and thread `1`'s read are reached (`exec_reached`), by device-scope atomics, of
the flag's bytes `0..3` (`wordByte`), and the launch places their qualified threads in one CTA
(`agentCta_agentOf_eq`). -/
abbrev blockObs : CudaObs (ptxSpace handoff bobs) :=
  { cobs with
    blockAtomic := fun c => c
    xctaWord := fun _ => False
    xctaWord_meets := fun _ _ _ h => False.elim h
    xctaWord_static := fun _ _ _ h => False.elim h
    blockAtomic_static := fun _ _ _ _ h => h
    blockAtomic_meets := fun {L} X _ _ ⟨⟨e, he, hw, hd, hb⟩, ⟨e', he', hr, hd', hb'⟩, hc⟩ =>
      ⟨e, e', (X.1.lab e).tid, (X.1.lab e').tid, exec_reached X e, exec_reached X e', rfl, rfl,
        show (X.1.lab e).thread < 2 by rw [he]; decide,
        show (X.1.lab e').thread < 2 by rw [he']; decide,
        ⟨hw, hd, ⟨0, show 0 < 4 by decide⟩, hb⟩, ⟨hr, hd', ⟨0, show 0 < 4 by decide⟩, hb'⟩,
        show agentCta L (X.1.lab e).tid = agentCta L (X.1.lab e').tid by
          rw [exec_tid X e, exec_tid X e', he, he']; exact (agentCta_agentOf_eq L 0 1).2 hc⟩ }

/-- **The same-block hand-off qualifies** (the positive fixture of R107-M2; every launch that
places threads `0` and `1` in one CTA, every number `k` of stale reads, every memory kind): the
flag of `hand L 2 (.exits k)`, which thread `0` stores and thread `1` reads by relaxed GPU-scope
accesses, is fair under `CudaMemFair blockObs` by the same-block branch. -/
theorem block_handoff_qualifies {L : Launch} (hL : L.cta 0 = L.cta 1) (k : ℕ)
    (hX : handoff.cands L (hand L 2 (.exits k))) (m : MemKind) :
    CudaMemFair blockObs m ((ptxSpace handoff bobs).wordClass
      (⟨hand L 2 (.exits k), hX⟩ : (ptxSpace handoff bobs).Exec L) ()) :=
  Or.inl (show FlagBlock L (hand L 2 (.exits k)) by
    refine ⟨⟨.inl (⟨0, by decide⟩ : Fin 2), ?_⟩, ⟨.inr (⟨0, by omega⟩ : Fin (k + 2)), ?_⟩, hL⟩ <;>
      simp [hand, placed, handLab, Poll.lab, load, store, Label.IsWrite, Label.IsRead,
        Label.DeviceAtomic, Label.Strong, Label.Byte, Label.IsMem])

/-- `block_handoff_qualifies` at `ctaL`, one CTA of both threads, at two sizes: no stale read and
three, with `CudaMemFair.meets` giving the hand-off on the events of the first. -/
example : CudaMemFair blockObs .device ((ptxSpace handoff bobs).wordClass
      (⟨hand ctaL 2 (.exits 0), 2, le_rfl, .exits 0, rfl⟩ : (ptxSpace handoff bobs).Exec ctaL) ()) ∧
    CudaMemFair blockObs .device ((ptxSpace handoff bobs).wordClass
      (⟨hand ctaL 2 (.exits 3), 2, le_rfl, .exits 3, rfl⟩ : (ptxSpace handoff bobs).Exec ctaL) ()) ∧
    ExecSpace.Exec.BlockHandoff (S := ptxSpace handoff bobs)
      (⟨hand ctaL 2 (.exits 0), 2, le_rfl, .exits 0, rfl⟩ : (ptxSpace handoff bobs).Exec ctaL) () :=
  ⟨block_handoff_qualifies (by decide) 0 _ _, block_handoff_qualifies (by decide) 3 _ _,
    (CudaMemFair.meets blockObs (k := .device)
      (X := ⟨hand ctaL 2 (.exits 0), 2, le_rfl, .exits 0, rfl⟩)
      ⟨Sum.inr (0 : Fin 2), handLab_inr 2 (.exits 0) (0 : Fin 2)⟩
      (block_handoff_qualifies (L := ctaL) (by decide) 0 _ _)).resolve_left id⟩

/-- `CudaMemFair.meets_started` at `blockObs`, at `ctaL` with two stale reads: the hand-off's
storing and reading threads have started (in `ptxSpace` the agent of a reached event has). -/
example : ∃ (s w : (hand ctaL 2 (.exits 2)).E) (a b : (ptxSpace handoff bobs).Agent),
    (ptxSpace handoff bobs).started
      (⟨hand ctaL 2 (.exits 2), 2, le_rfl, .exits 2, rfl⟩ : (ptxSpace handoff bobs).Exec ctaL) a ∧
    (ptxSpace handoff bobs).started
      (⟨hand ctaL 2 (.exits 2), 2, le_rfl, .exits 2, rfl⟩ : (ptxSpace handoff bobs).Exec ctaL) b ∧
    a.2.2.2 < 2 ∧ b.2.2.2 < 2 ∧ some ((hand ctaL 2 (.exits 2)).lab s).tid = some a ∧
    some ((hand ctaL 2 (.exits 2)).lab w).tid = some b ∧
    ((hand ctaL 2 (.exits 2)).lab s).IsWrite ∧ ((hand ctaL 2 (.exits 2)).lab w).IsRead ∧
    (a.1, a.2.1, a.2.2.1) = (b.1, b.2.1, b.2.2.1) :=
  match (CudaMemFair.meets_started blockObs (k := .device)
      (X := ⟨hand ctaL 2 (.exits 2), 2, le_rfl, .exits 2, rfl⟩)
      (fun e _ hr ha => ⟨e, hr, Option.some_injective _ ha⟩)
      ⟨Sum.inr (0 : Fin 4), handLab_inr 2 (.exits 2) (0 : Fin 4)⟩
      (block_handoff_qualifies (L := ctaL) (by decide) 2 _ _)).resolve_left id with
  | ⟨s, w, a, b, ha, hb, hda, hdb, has, haw, hst, hwt, hsb⟩ =>
    ⟨s, w, a, b, ha, hb, hda, hdb, has, haw, hst.1, hwt.1, hsb⟩

/-- At `twoL`, which places the two threads in two CTAs, the hand-off's flag is not fair under
`CudaMemFair blockObs`: `FlagBlock` asks one CTA. -/
example : ¬ CudaMemFair blockObs .device ((ptxSpace handoff bobs).wordClass
      (⟨hand twoL 2 (.exits 0), 2, le_rfl, .exits 0, rfl⟩ : (ptxSpace handoff bobs).Exec twoL) ()) :=
  fun h => h.elim (fun h => absurd h.2.2 (by decide)) id

/-- **B154's labels are no device-scope atomics** (two labels): `store` made weak, and `store` at
CTA scope, are not `PTX.Label.DeviceAtomic`, so neither is a store that the same-block rule reads
(before B154's fix, at faithful observations, any write was). -/
theorem deviceAtomic_weak_cta :
    ¬ ({ store with sem := .weak } : Label).DeviceAtomic ∧
      ¬ ({ store with scope := .cta } : Label).DeviceAtomic :=
  ⟨fun h => h.1 rfl, fun h => h.2.elim (fun e => nomatch e) fun e => nomatch e⟩

end Handoff

section Weak

open GPUCore GPUCore.Tests.Generated

/-- **Device.0's same-block hand-off qualifies once its producer steps** (one program, every
generated weak schedule and memory kind): when thread `1` of Device.0 has stepped, the flag's
class is fair under `CudaMemFair wObs`. -/
theorem wdevice0_qualifies {τ : ℕ → Option (Fin 2 × Bool)} (h1 : ∃ i f, τ i = some (1, f))
    (k : MemKind) : CudaMemFair wObs k (wgen.wordClass (L := Prog.device0) τ ()) :=
  .inl ⟨rfl, h1⟩

/-- **Without its store, Device.0's flag does not qualify** (one program, every weak schedule and
memory kind): when thread `1` of Device.0 never steps, the flag's class is not fair under
`CudaMemFair wObs`. -/
theorem wdevice0_not_qualifies {τ : ℕ → Option (Fin 2 × Bool)} (h1 : ¬ ∃ i f, τ i = some (1, f))
    (k : MemKind) : ¬ CudaMemFair wObs k (wgen.wordClass (L := Prog.device0) τ ()) :=
  fun h => h.elim (fun h => h1 h.2) id

/-- `wdevice0_qualifies` and `wdevice0_not_qualifies` at two schedules: thread `1` steps first,
and only thread `0` steps. -/
example :
    CudaMemFair wObs .device (wgen.wordClass (L := Prog.device0) (fun _ => some (1, true)) ()) ∧
      ¬ CudaMemFair wObs .device
        (wgen.wordClass (L := Prog.device0) (fun _ => some (0, false)) ()) :=
  ⟨wdevice0_qualifies ⟨0, true, rfl⟩ _, wdevice0_not_qualifies (fun ⟨_, _, h⟩ => by simp at h) _⟩

/-- `CudaMemFair.meets` at `wObs` (every weak schedule of Device.0 whose flag is awaited and of a
fair class): the schedule has a same-block hand-off of the flag on its steps. -/
example {τ : ℕ → Option (Fin 2 × Bool)} (hx : wgen.awaited (L := Prog.device0) τ ())
    (h : CudaMemFair wObs .device (wgen.wordClass (L := Prog.device0) τ ())) :
    ExecSpace.Exec.BlockHandoff (S := wgen) (L := Prog.device0) τ () :=
  (CudaMemFair.meets wObs hx h).resolve_left id

/-- `CudaMemFair.meets_started` at `wObs` (every weak schedule of Device.0 whose flag is awaited
and of a fair class): its producer and its consumer have stepped (in `wgen` the agent of a step
has). -/
example {τ : ℕ → Option (Fin 2 × Bool)} (hx : wgen.awaited (L := Prog.device0) τ ())
    (h : CudaMemFair wObs .device (wgen.wordClass (L := Prog.device0) τ ())) :
    ∃ a b, (∃ i f, τ i = some (a, f)) ∧ (∃ i f, τ i = some (b, f)) :=
  match (CudaMemFair.meets_started wObs (X := τ) (L := Prog.device0)
      (fun e a _ ha => by
        rcases hτ : τ e.1 with _ | ⟨a', f⟩
        · simp [hτ] at ha
        · simp only [hτ, Option.map_some, Option.some.injEq] at ha
          subst ha
          exact ⟨e.1, f, hτ⟩) hx h).resolve_left id with
  | ⟨_, _, a, b, ha, hb, _⟩ => ⟨a, b, ha, hb⟩

/-- `CudaMemFair.meets` at `wObs`, read on the steps (every weak schedule of Device.0 whose flag is
awaited and of a fair class, on Tensor Memory): a producer steps at its store and a consumer at
its read. -/
example {τ : ℕ → Option (Fin 2 × Bool)} (hx : wgen.awaited (L := Prog.device0) τ ())
    (h : CudaMemFair wObs .tmem (wgen.wordClass (L := Prog.device0) τ ())) :
    ∃ i j a b f g, τ i = some (a, f) ∧ role .device0 a = .producer ∧
      (wrun .device0 τ i).pc a = 0 ∧ τ j = some (b, g) ∧ role .device0 b = .consumer ∧
      (wrun .device0 τ j).pc b = 0 :=
  match (CudaMemFair.meets wObs hx h).resolve_left id with
  | ⟨s, w, _, _, _, _, _, _, _, _, ⟨a, f, hs, ha, hs0⟩, ⟨b, g, hw, hb, hw0⟩, _⟩ =>
    ⟨s.1, w.1, a, b, f, g, hs, ha, hs0, hw, hb, hw0⟩

end Weak

end GPUCore.Tests.BlockAtomic
