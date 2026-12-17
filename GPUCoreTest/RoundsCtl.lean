module

public import GPUCoreTest.RoundsReg

/-! # The register copy without its barriers, and the register copy's runs

GPUCoreTest/RoundsReg.lean's `copy_reg` states, for the copy `rgL md n m I` whose stores store
the register its input load filled, that on every run PTX95, SC or the HSA model allows the byte
the run's last load of each lane returns is the byte TorchLean's `runBlock` stores for the lane.
This module gives its negative control on the same program and the existence of the runs it
quantifies over.

* `regP` keeps the program's bounds, placement, pairing and barrier lists (`inb_reg`,
  `placed_reg`, `paired_reg`, `sameBars_reg`), for every program, register and initial memory.
* `rg_stale` (every `n`, `m ≥ n`, initial memory `I` and lane `i` that is not its
  own mirror, `n - 1 - i ≠ i`): `rgL 0 n m I`, `copy_reg`'s `rgL 1 n m I` with its arrives and
  waits removed (`wsync 0` is empty; `rgL 1` has no fence), the same inputs, the same initial
  memory `I` and the same scratch bytes, has a numbering of its positions at which the last load
  of the lane `i`, of the byte `n + (n - 1 - i)`, reads from no write, both in a candidate PTX95
  allows at every option and in one that is SC-consistent and HSA-consistent, each in
  `Frag.Cands` at `ringL n`; the HSA-consistent one is a racy consistent candidate
  (GPUCoreTest/RoundsSync.lean's `rg0_racy`), outside the domain where the HSA contract applies.
  `copy_stale`: on the runs of those candidates (`run_of_cands`) that
  load returns `I (n + (n - 1 - i))`, the initial scratch byte, by the run's own reads-from
  (`reply_init`), so wherever `I (n + (n - 1 - i)) ≠ I (n - 1 - i)` the byte `runBlock` stores for
  the lane `i`, `xs (n - 1 - i) = I (n - 1 - i)`, is not that load's reply. `copy_controls`:
  at `n = 2`, `n = 3` (the lanes `0` and `2`; the lane `1` is its own mirror) and `n = 4`, at
  `copy_reg_insts`' memory, where the two bytes differ for every lane.
* `rg_fstale`, `fcopy_stale`, `fcopy_controls` (barrier removed and fences kept;
  the same premises): `rgFen n m I`, `rgL 2 n m I` with its arrives and waits removed and its
  release and acquire fences kept (`dropBars`), has one candidate, allowed by PTX95 at every
  option, SC-consistent and HSA-consistent, in which that load reads from no write, and a run of
  it that terminates and returns the initial scratch byte there. The HSA-consistent candidate is a
  racy consistent candidate: its accesses are weak and, without arrives,
  `Cand.HsaBarSync` orders nothing, so the mirrored lane's store and that load race and
  `rgFen n m I` is not `AMDWellDefined` (GPUCoreTest/RoundsSync.lean's `fen_racy`, `fcopy_racy`,
  `fen_not_wd`); it is no defined-behavior AMD counterexample. `rgL 0` is `rgL 2` with the
  barriers and the fences removed.
* `rg_noRace`, `rg_lin`, `rg_runs` (run existence; `md` 1 or 2, every `n`, `m ≥ n`
  and `I`): no candidate of `rgL md n m I` has a PTX95 data race at any fence proxy and causality
  shape, and `rgL md n m I` has a candidate in `Frag.Cands` at `ringL n` that is SC-consistent,
  HSA-consistent and allowed by PTX95 at every option, so a run of it at `ringL n` whose candidate
  PTX95 allows at every option and the HSA model allows, and that run terminates
  (`Frag.Terminates`): `copy_reg`'s quantifiers range over a nonempty set at every size.
* `cands_noHold`, `lin_terminates` (every program with `Litmus.Paired` and `Litmus.SameBars`): no
  wait of a candidate in `Frag.Cands` is held (`Cand.BarHold`), so a candidate isomorphic to a
  valid interleaving terminates (`terminates_of_time_dep`).
-/

@[expose] public section

namespace GPUCore.Par.Rounds.FragTest

open GPUCore GPUCore.Frag GPUCore.Frag.Test GPUCore.Frag.AMDTest PTX

/-! ## What `regP` keeps -/

/-- **`regP` keeps the bounds** (every program `P`, register `r` and initial memory `I`): a store
from a register has the address and size of the store it replaces. -/
theorem inb_reg {P : Litmus} (r : ℕ) (I : ℕ → UInt8) (h : P.InBounds) :
    (regP P r I).InBounds := by
  intro t ht i hi
  obtain ⟨t0, ht0, rfl⟩ := List.mem_map.1 ht
  obtain ⟨i0, hi0, rfl⟩ := List.mem_map.1 hi
  have h0 := h t0 ht0 i0 hi0
  cases i0 <;> exact h0

/-- **`regP` keeps the placement** (every program `P`, launch, register and initial memory): the
threads and their positions are `P`'s. -/
theorem placed_reg {P : Litmus} {L : Launch} (r : ℕ) (I : ℕ → UInt8) (h : P.Placed L) :
    (regP P r I).Placed L := by
  simpa only [Litmus.Placed, regP, List.length_map] using h

/-- `regI` keeps `pairedFrom`. -/
theorem pairedFrom_reg (r : ℕ) : ∀ (t : List Instr) (o : List ℕ),
    pairedFrom (t.map (regI r)) o = pairedFrom t o
  | [], _ => rfl
  | i :: t, o => by
    cases i <;> simp only [List.map_cons, regI, pairedFrom, pairedFrom_reg r t]

/-- **`regP` keeps the pairing of the barrier operations** (every program `P`, register and
initial memory). -/
theorem paired_reg {P : Litmus} (r : ℕ) (I : ℕ → UInt8) (h : P.Paired) : (regP P r I).Paired := by
  intro t ht
  obtain ⟨t0, ht0, rfl⟩ := List.mem_map.1 ht
  rw [pairedFrom_reg]
  exact h t0 ht0

/-- `regI` keeps the barrier operations of a thread. -/
theorem bars_reg (r : ℕ) (t : List Instr) :
    (t.map (regI r)).filter Instr.isBar = (t.filter Instr.isBar).map (regI r) := by
  rw [List.filter_map]
  congr 1
  exact List.filter_congr fun i _ => by cases i <;> rfl

/-- **`regP` keeps the barrier operations of the threads** (every program `P` with
`Litmus.SameBars`, register and initial memory). -/
theorem sameBars_reg {P : Litmus} (r : ℕ) (I : ℕ → UInt8) (h : P.SameBars) :
    (regP P r I).SameBars := by
  intro t ht t' ht'
  obtain ⟨t0, ht0, rfl⟩ := List.mem_map.1 ht
  obtain ⟨t1, ht1, rfl⟩ := List.mem_map.1 ht'
  rw [bars_reg, bars_reg, h t0 ht0 t1 ht1]

/-! ## The register copy's runs -/

/-- **`rgL md n m I` is in bounds at `m ≥ n`** (every `md`, `n`, `m ≥ n` and `I`; `v_inb`, the
store of the lane `j` at `n + j` and its loads at `j` and `n + (n - 1 - j)`, below `n + m`). -/
theorem rg_inb {md n m : ℕ} (hm : n ≤ m) (I : ℕ → UInt8) : (rgL md n m I).InBounds :=
  inb_reg 1 I (v_inb fun r _ i hi => ⟨Nat.one_pos, fun j _ => ⟨Nat.mod_one _, by
      show n + i + 1 ≤ n + m
      omega⟩, fun j _ => ⟨Nat.mod_one _, by
      show (if r = 0 then i else n + (n - 1 - i)) + 1 ≤ n + m
      split <;> omega⟩⟩)

/-- **No candidate of a register program of rounds has a PTX95 data race** (`md` 1 or 2, every
`z`, `n`, `k`, `p`, `q`, `wa` and `ra` at which `vR z n k p q wa ra` has disjoint writes, every
`B`, `I`, launch, candidate of `regP (vQ md z n k p q wa ra B) 1 I` in `Frag.Cands`, fence proxy and
causality shape): its labels are `vQ`'s (`reg_frame`), at which two conflicting events are rf-free
ordered (`v_rfFree`), so ordered by causality order (`v_noRace`'s argument). -/
theorem reg_noRace {md : ℕ} {z : ℕ → ℕ → ℕ} {n k : ℕ} {p q : ℕ → ℕ → ℕ}
    {wa ra : ℕ → ℕ → ℕ → ℕ} {B : ℕ} (hmd : md = 1 ∨ md = 2)
    (hD : (vR z n k p q wa ra).DisjointWrites) {I : ℕ → UInt8} {L : Launch} {X : PTX.Cand}
    (hC : Cands (regP (vQ md z n k p q wa ra B) 1 I) L X) (fp : FenceProxy)
    (cs : CausalityShape) : ¬ X.DataRace fp cs := by
  rintro ⟨a, b, ℓ, hc, hr⟩
  obtain ⟨-, -, pos, hlab, hpo, -⟩ := hC
  obtain ⟨hlab', hpo', -, hv, hg⟩ := reg_frame pos hlab hpo
  rcases v_rfFree hmd hD _ hlab' hpo' hc with h | h
  · exact hr.1 (X.cause_of_rfFree fp cs ⟨ℓ, hc.2.1, hc.2.2.1⟩ (hv a b) (hg a) (hg b) h)
  · exact hr.2.1 (X.cause_of_rfFree fp cs ⟨ℓ, hc.2.2.1, hc.2.1⟩ (hv b a) (hg b) (hg a) h)

/-- **No candidate of the register copy has a PTX95 data race** (`md` 1 or 2, every `n`, `m`,
`I`, launch, candidate in `Frag.Cands`, fence proxy and causality shape): `reg_noRace` at `rgD`. -/
theorem rg_noRace {md n m : ℕ} {I : ℕ → UInt8} (hmd : md = 1 ∨ md = 2) {L : Launch}
    {X : PTX.Cand} (hC : Cands (rgL md n m I) L X) (fp : FenceProxy) (cs : CausalityShape) :
    ¬ X.DataRace fp cs :=
  reg_noRace hmd (rgD n) hC fp cs

/-- **The register copy has a candidate every model allows** (`md` 1 or 2, every
`n`, `m ≥ n` and `I`): a numbering `e` of the positions of `rgL md n m I` whose interleaving is
valid and whose candidate is in `Frag.Cands` at `ringL n`, SC-consistent, HSA-consistent and
allowed by PTX95 at every option (`bars_cands` through `placed_reg`, `rg_inb`, `paired_reg` and
`sameBars_reg` of `v_prog`; `tsc_ww` at `rg_noRace`). -/
theorem rg_lin {md n m : ℕ} (hmd : md = 1 ∨ md = 2) (hm : n ≤ m) (I : ℕ → UInt8) :
    ∃ (N : ℕ) (e : InstrPos (rgL md n m I) ≃ Fin N),
      Cands (rgL md n m I) (ringL n) (linTr _ e).toCand ∧ (linTr _ e).Valid ∧
      (linTr _ e).toCand.SCConsistent ∧ (linTr _ e).toCand.AMDConsistent ∧
      ∀ o, (linTr _ e).toCand.Allowed o := by
  obtain ⟨hP, -, -, hS⟩ := v_prog md rgZ n 2 rgP rgQ (rgWa n) (rgRa n) (n + m)
  obtain ⟨N, e, hC, hv, hX, hA⟩ := bars_cands
    (placed_reg 1 I (v_placed md rgZ n 2 rgP rgQ (rgWa n) (rgRa n) (n + m))) (rg_inb hm I)
    (paired_reg 1 I hP) (sameBars_reg 1 I hS)
  exact ⟨N, e, hC, hv, hX, hA, fun o => tsc_ww o hv fun w w' ℓ _ _ hc hr =>
    rg_noRace hmd hC o.fenceProxy o.causality ⟨w, w', ℓ, hc, hr⟩⟩

/-! ## No barrier wait is held, so the runs terminate -/

/-- **A wait of a paired thread follows an arrive at its barrier** (every instruction list `is`,
open barriers `o`, position `j` and barrier `b`): when `pairedFrom is o` holds and `is` has a wait
at `b` at `j`, `b` is open in `o` or `is` arrives at `b` before `j`. -/
theorem paired_wait : ∀ (is : List Instr) (o : List ℕ) (j b : ℕ), pairedFrom is o = true →
    is[j]? = some (.wait b) → b ∈ o ∨ Instr.arrive b ∈ is.take j
  | [], _, _, _, _, h => by simp at h
  | i :: is, o, 0, b, hp, h => by
    rw [List.getElem?_cons_zero] at h
    obtain rfl : i = .wait b := Option.some.inj h
    simp only [pairedFrom, Bool.and_eq_true] at hp
    exact .inl (by simpa using hp.1)
  | i :: is, o, j + 1, b, hp, h => by
    rw [List.getElem?_cons_succ] at h
    cases i with
    | arrive c =>
      simp only [pairedFrom, Bool.and_eq_true] at hp
      rcases paired_wait is (c :: o) j b hp.2 h with h' | h'
      · rcases List.mem_cons.1 h' with rfl | h'
        · exact .inr (by simp)
        · exact .inl h'
      · exact .inr (by simp [h'])
    | wait c =>
      simp only [pairedFrom, Bool.and_eq_true] at hp
      rcases paired_wait is (o.erase c) j b hp.2 h with h' | h'
      · exact .inl (List.mem_of_mem_erase h')
      · exact .inr (by simp [h'])
    | ld _ _ _ _ _ =>
      simp only [pairedFrom] at hp
      exact (paired_wait is o j b hp h).imp id fun h' => by simp [h']
    | st _ _ _ _ _ =>
      simp only [pairedFrom] at hp
      exact (paired_wait is o j b hp h).imp id fun h' => by simp [h']
    | fence _ _ =>
      simp only [pairedFrom] at hp
      exact (paired_wait is o j b hp h).imp id fun h' => by simp [h']

/-- **A thread arrives at a barrier at each phase below its number of arrives there** (every
instruction list `is`, barrier `id` and `k` below the number of `is`'s arrives at `id`): some
position of `is` holds an arrive at `id` with `k` arrives at `id` before it. -/
theorem arrive_at : ∀ (is : List Instr) (id k : ℕ), k < (is.filter (· == .arrive id)).length →
    ∃ j, is[j]? = some (.arrive id) ∧ arrivePhase is id j = k
  | [], _, _, h => by simp at h
  | i :: is, id, k, h => by
    by_cases hi : i = .arrive id
    · subst hi
      cases k with
      | zero => exact ⟨0, rfl, rfl⟩
      | succ k =>
        obtain ⟨j, hj, hk⟩ := arrive_at is id k (by simpa using h)
        exact ⟨j + 1, hj, by simpa [arrivePhase] using hk⟩
    · obtain ⟨j, hj, hk⟩ := arrive_at is id k (by simpa [List.filter_cons, hi] using h)
      exact ⟨j + 1, hj, by simpa [arrivePhase, List.filter_cons, hi] using hk⟩

/-- A thread's arrives at a barrier are those among its barrier operations (every instruction
list and barrier). -/
theorem arrives_bars (is : List Instr) (id : ℕ) :
    is.filter (· == .arrive id) = (is.filter Instr.isBar).filter (· == .arrive id) := by
  rw [List.filter_filter]
  exact List.filter_congr fun i _ => by cases i <;> simp [Instr.isBar]

/-- The label of a wait position (for every program and position). -/
theorem posLabel_wait {P : Litmus} {p : InstrPos P} {id : ℕ}
    (h : (P.instrs p.1.1)[p.1.2]? = some (.wait id)) :
    (posLabel P p).kind = .barWait ∧ (posLabel P p).bar = id ∧
      (posLabel P p).phase = waitedPhase (P.instrs p.1.1) id p.1.2 := by
  simp only [posLabel, h]
  exact ⟨rfl, rfl, rfl⟩

/-- The label of an arrive position (for every program and position). -/
theorem posLabel_arrive {P : Litmus} {p : InstrPos P} {id : ℕ}
    (h : (P.instrs p.1.1)[p.1.2]? = some (.arrive id)) :
    (posLabel P p).kind = .barArrive ∧ (posLabel P p).bar = id ∧
      (posLabel P p).phase = arrivePhase (P.instrs p.1.1) id p.1.2 := by
  simp only [posLabel, h]
  exact ⟨rfl, rfl, rfl⟩

/-- A position labelled a barrier wait holds a wait (for every program and position). -/
theorem posLabel_barWait {P : Litmus} {p : InstrPos P} (h : (posLabel P p).kind = .barWait) :
    ∃ id, (P.instrs p.1.1)[p.1.2]? = some (.wait id) := by
  revert h
  simp only [posLabel]
  cases hi : (P.instrs p.1.1)[p.1.2]? with
  | none => simp [evLabel]
  | some i => cases i <;> simp [evLabel, request]

/-- **No barrier wait of a candidate of a paired program whose threads take one list of barrier
operations is held** (every program with `Litmus.Paired` and `Litmus.SameBars`,
launch, candidate in `Frag.Cands` and two events): `Cand.BarHold` is empty. A wait at a barrier
`id` follows an arrive at `id` in its thread (`paired_wait`), so it waits on the phase `k` of its
thread's last arrive, below the thread's number of arrives at `id`; every thread arrives at `id`
as often (`Litmus.SameBars`), so every thread has an arrive at `id` in the phase `k`
(`arrive_at`), and no thread of the wait's CTA is `Cand.Unarrived`. -/
theorem cands_noHold {P : Litmus} {L : Launch} {X : PTX.Cand} (hP : P.Paired) (hS : P.SameBars)
    (hC : Cands P L X) (a b : X.E) : ¬ X.BarHold a b := by
  rintro ⟨hk, x, -, hu, -⟩
  obtain ⟨-, -, pos, hlab, -⟩ := hC
  rw [hlab] at hk
  obtain ⟨id, hw⟩ := posLabel_barWait hk
  obtain ⟨-, hbar, hph⟩ := posLabel_wait hw
  have hq := (pos b).2.1
  have ht := (pos x).2.1
  have hpos : 0 < arrivePhase (P.instrs (pos b).1.1) id (pos b).1.2 := by
    rcases paired_wait _ [] _ _ (hP _ (instrs_mem hq)) hw with h | h
    · simp at h
    · exact List.length_pos_of_mem (List.mem_filter.2 ⟨h, by simp⟩)
  have hlt : arrivePhase (P.instrs (pos b).1.1) id (pos b).1.2 - 1 <
      ((P.instrs (pos x).1.1).filter (· == .arrive id)).length := by
    rw [arrives_bars, ← hS _ (instrs_mem hq) _ (instrs_mem ht), ← arrives_bars]
    have := ((List.take_sublist (pos b).1.2 (P.instrs (pos b).1.1)).filter
      (· == .arrive id)).length_le
    unfold arrivePhase at hpos ⊢
    omega
  obtain ⟨j, hj, hk'⟩ := arrive_at _ id _ hlt
  let q : InstrPos P := ⟨((pos x).1.1, j), ht, (List.getElem?_eq_some_iff.1 hj).1.le⟩
  have hq' : (P.instrs q.1.1)[q.1.2]? = some (.arrive id) := hj
  obtain ⟨g1, g2, g3⟩ := posLabel_arrive hq'
  have hl : X.lab (pos.symm q) = posLabel P q :=
    (hlab _).trans (congrArg _ (pos.apply_symm_apply q))
  apply hu
  exact ⟨pos.symm q, (congrArg PTX.Label.kind hl).trans g1,
    (congrArg PTX.Label.tid hl).trans ((posLabel_tid P q).trans
      ((posLabel_tid P (pos x)).symm.trans (congrArg PTX.Label.tid (hlab x).symm))),
    (congrArg PTX.Label.bar hl).trans (g2.trans (hbar.symm.trans
      (congrArg PTX.Label.bar (hlab b).symm))),
    (congrArg PTX.Label.phase hl).trans (g3.trans (hk'.trans (hph.symm.trans
      (congrArg PTX.Label.phase (hlab b).symm))))⟩

/-- **A run's candidate isomorphic to a valid interleaving of a paired program with one barrier
list terminates** (every program with `Litmus.Paired` and `Litmus.SameBars`,
launch, numbering `e` of its positions whose interleaving is valid and whose candidate is in
`Frag.Cands`, and candidate `X` isomorphic to it): `Frag.Terminates X`, by
`terminates_of_time_dep` at the trace position, along which program order, reads-from, the
barrier synchronization and the dependencies go forwards (`Interleaving.Valid`) and no wait is
held (`cands_noHold`). -/
theorem lin_terminates {P : Litmus} {L : Launch} (hP : P.Paired) (hS : P.SameBars) {N : ℕ}
    {e : InstrPos P ≃ Fin N} (hC : Cands P L (linTr P e).toCand) (hv : (linTr P e).Valid)
    {X : PTX.Cand} (i : X.Iso (linTr P e).toCand) : Frag.Terminates X :=
  ValueTest.terminates_of_time_dep i (fun a => a.val) (fun _ _ h => h.1) (fun _ _ _ h => h.1)
    (fun a b h => h.elim (hv.2.2 a b) fun h => absurd h (cands_noHold hP hS hC a b)) hv.1 hv.2.1

/-- **The register copy has a terminating run every model allows** (`md` 1 or 2,
every `n`, `m ≥ n` and `I`): a run of `rgL md n m I` at `ringL n` and a Fence-SC order at which
PTX95 allows its candidate at every option and the HSA model allows it, isomorphic to `rg_lin`'s
SC-consistent candidate (`run_of_cands`), whose every event is reached (`Frag.Terminates`, so
every thread runs to its exit: `lin_terminates`). -/
theorem rg_runs {md n m : ℕ} (hmd : md = 1 ∨ md = 2) (hm : n ≤ m) (I : ℕ → UInt8) :
    ∃ (R : Run (rgL md n m I) (ringL n)) (sc : R.1.E → R.1.E → Prop) (X : PTX.Cand),
      Nonempty ((R.cand sc).Iso X) ∧ X.SCConsistent ∧ (∀ o, (R.cand sc).Allowed o) ∧
      (R.cand sc).AMDConsistent ∧ Frag.Terminates (R.cand sc) := by
  obtain ⟨hP, -, -, hS⟩ := v_prog md rgZ n 2 rgP rgQ (rgWa n) (rgRa n) (n + m)
  obtain ⟨N, e, hC, hv, hX, hA, hO⟩ := rg_lin hmd hm I
  obtain ⟨R, sc, ⟨i⟩⟩ := run_of_cands hC
  exact ⟨R, sc, _, ⟨i⟩, hX, fun o => (i.allowed o).1 (hO o), i.amdConsistent.1 hA,
    lin_terminates (paired_reg 1 I hP) (sameBars_reg 1 I hS) hC hv i⟩

/-! ## The control: the register copy without its barriers -/

/-- The instructions of a lane of `rgL 0 n m I`: the input load, the store of the register `1`
and the load of the mirrored lane's byte (`wsync 0` is empty). -/
theorem rg0_instrs {n m a : ℕ} {I : ℕ → UInt8} (ha : a < n) :
    (rgL 0 n m I).instrs a = [.ld 1 a 1 .weak .cta, .st (n + a) 1 (.reg 1) .weak .cta,
      .ld 1 (n + (n - 1 - a)) 1 .weak .cta] := by
  rw [instrs_reg, vinstrs ha]
  simp [vb, mblk, wsync, mst, mld, regI, List.range_succ]

/-- `rgL 0 n m I` has `n` threads. -/
theorem rg0_len {md n m : ℕ} {I : ℕ → UInt8} : (rgL md n m I).threads.length = n := by
  simp [rgL, regP, rgV, vQ]

/-- Every label of `rgL 0 n m I` is weak and a read, a write or an exit (no barrier, no fence). -/
theorem rg0_weak {n m : ℕ} {I : ℕ → UInt8} : AllWeak (rgL 0 n m I) := fun x => by
  have ha : x.1.1 < n := lt_of_lt_of_eq x.2.1 rg0_len
  cases h : ((rgL 0 n m I).instrs x.1.1)[x.1.2]? with
  | none => exact ⟨(posLabel_exit h).2, .inr (.inr (posLabel_exit h).1)⟩
  | some ins =>
    have h0 := h
    rw [rg0_instrs ha] at h0
    rcases hj : x.1.2 with _ | _ | _ | j <;> rw [hj] at h0 <;> simp at h0 <;> subst h0
    · exact ⟨(posLabel_ld h).2.1, .inl (posLabel_ld h).1⟩
    · exact ⟨(posLabel_st h).2.1, .inr (.inl (posLabel_st h).1)⟩
    · exact ⟨(posLabel_ld h).2.1, .inl (posLabel_ld h).1⟩

/-- **SC consistency is invariant under isomorphism** (every two candidates and isomorphism `i`
from `X` to `Y`): `Y` is SC-consistent exactly when `X` is (`Iso.wellFormed`,
`Iso.com`, `Iso.barSW`, `Iso.deps`, `Iso.transGen` at `Cand.SCStep`), so SC consistency proved
of a candidate isomorphic to a run's holds of the run's own candidate. -/
theorem iso_sc {X Y : PTX.Cand} (i : X.Iso Y) : Y.SCConsistent ↔ X.SCConsistent := by
  have key : ∀ a, Relation.TransGen Y.SCStep (i.e a) (i.e a) ↔
      Relation.TransGen X.SCStep a a := fun a =>
    PTX.Cand.Iso.transGen i.e (fun a b => by
      delta PTX.Cand.SCStep
      simp only [i.po, i.com, i.barSW, i.sc]) a a
  delta PTX.Cand.SCConsistent PTX.Cand.CoTotal PTX.Cand.ScTotal PTX.Cand.DepsPo
  simp only [i.wellFormed, key, i.e.surjective.forall, ne_eq, Equiv.apply_eq_iff_eq, i.lab, i.co,
    i.sc, i.deps, i.po]

/-- **A read of a candidate of a program from no write is a run's read of the initial byte** (every
program, launch, run, Fence-SC order, candidate `X` isomorphic to the run's by `i`, event `x` and
byte `ℓ` that `x` reads from no write in `X`): the run's event `i.e.symm x` reads `ℓ` from no
write, has `x`'s label, and its reply at `ℓ` is the program's initial byte (`reply_init`). -/
theorem iso_reply {P : Litmus} {L : Launch} (R : Run P L) (sc : R.1.E → R.1.E → Prop)
    {X : PTX.Cand} (i : (R.cand sc).Iso X) {x : X.E} {ℓ : ℕ} (h : X.ReadsInit x ℓ) :
    (R.cand sc).ReadsInit (i.e.symm x) ℓ ∧ (R.cand sc).lab (i.e.symm x) = X.lab x ∧
      replyByte R (i.e.symm x) ℓ = P.init ℓ := by
  have h' : (R.cand sc).ReadsInit (i.e.symm x) ℓ :=
    (i.readsInit _ ℓ).1 (by rw [i.e.apply_symm_apply]; exact h)
  exact ⟨h', by rw [← i.lab, i.e.apply_symm_apply],
    reply_init R (ValueTest.reads_of_label R h'.1 h'.2.1) h'.2.2⟩

/-- **The register copy without its barriers reads the initial scratch byte** (every `n`, `m ≥ n`, initial memory `I` and lane `i` with `n - 1 - i ≠ i`): `rgL 0 n m I` has a
numbering `e` of its positions such that the last load `p` of the lane `i`, at `(i, 2)`, reads its
byte `n + (n - 1 - i)` from no write (`Cand.ReadsInit`), both in `linSep _ e`, a candidate in
`Frag.Cands` at `ringL n` that PTX95 allows at every option, and in the candidate of the
numbering, in `Frag.Cands` at `ringL n`, HSA-consistent and SC-consistent; the two differ in
coherence only. The numbering is `lin_first`'s, with `p` before every position of the other
threads; the lane `i` itself writes only the byte `n + i` (`lin_readsInit`; `linSep_allowed`,
`weak_amd`: every access is weak and there is no barrier and no fence). -/
theorem rg_stale {n m : ℕ} (hm : n ≤ m) (I : ℕ → UInt8) (i : Fin n) (hi : n - 1 - i ≠ i) :
    ∃ (N : ℕ) (e : InstrPos (rgL 0 n m I) ≃ Fin N) (p : InstrPos (rgL 0 n m I)),
      p.1 = ((i : ℕ), 2) ∧
      Cands (rgL 0 n m I) (ringL n) (linSep _ e) ∧ (∀ o, (linSep _ e).Allowed o) ∧
      (linSep _ e).ReadsInit (e p) (n + (n - 1 - i)) ∧
      Cands (rgL 0 n m I) (ringL n) (linTr _ e).toCand ∧
      (linTr _ e).toCand.AMDConsistent ∧ (linTr _ e).toCand.SCConsistent ∧
      (linTr _ e).toCand.ReadsInit (e p) (n + (n - 1 - i)) := by
  have hP : (rgL 0 n m I).Placed (ringL n) :=
    placed_reg 1 I (v_placed 0 rgZ n 2 rgP rgQ (rgWa n) (rgRa n) (n + m))
  have hB := rg_inb (md := 0) hm I
  have hlab : ∀ x : InstrPos (rgL 0 n m I), (posLabel _ x).sem = .weak ∧
      ((posLabel _ x).kind = .read ∨
        ((posLabel _ x).kind = .write ∧ (posLabel _ x).addr = n + x.1.1 ∧
          (posLabel _ x).size = 1 ∧ x.1.2 = 1) ∨ (posLabel _ x).kind = .exit) := fun x => by
    have ha : x.1.1 < n := lt_of_lt_of_eq x.2.1 rg0_len
    cases h : ((rgL 0 n m I).instrs x.1.1)[x.1.2]? with
    | none =>
      have := posLabel_exit h
      exact ⟨this.2, .inr (.inr this.1)⟩
    | some ins =>
      have h0 := h
      rw [rg0_instrs ha] at h0
      obtain ⟨hlt, -⟩ := List.getElem?_eq_some_iff.1 h0
      have hj : x.1.2 = 0 ∨ x.1.2 = 1 ∨ x.1.2 = 2 := by
        simp only [List.length_cons, List.length_nil] at hlt
        omega
      rcases hj with hj | hj | hj
      · rw [hj] at h0
        obtain rfl : Instr.ld 1 x.1.1 1 .weak .cta = ins := Option.some.inj h0
        have := posLabel_ld h
        exact ⟨this.2.1, .inl this.1⟩
      · rw [hj] at h0
        obtain rfl : Instr.st (n + x.1.1) 1 (.reg 1) .weak .cta = ins := Option.some.inj h0
        have := posLabel_st h
        exact ⟨this.2.1, .inr (.inl ⟨this.1, this.2.2.1, this.2.2.2, hj⟩)⟩
      · rw [hj] at h0
        obtain rfl : Instr.ld 1 (n + (n - 1 - x.1.1)) 1 .weak .cta = ins := Option.some.inj h0
        have := posLabel_ld h
        exact ⟨this.2.1, .inl this.1⟩
  have hW : AllWeak (rgL 0 n m I) := fun x => by
    refine ⟨(hlab x).1, ?_⟩
    rcases (hlab x).2 with h | h | h
    · exact .inl h
    · exact .inr (.inl h.1)
    · exact .inr (.inr h)
  have hin : (i : ℕ) < n := i.2
  have hlen : 2 ≤ ((rgL 0 n m I).instrs i).length := by
    rw [rg0_instrs hin]
    simp
  let p : InstrPos (rgL 0 n m I) := ⟨((i : ℕ), 2), by rw [rg0_len]; exact hin, hlen⟩
  have hget : ((rgL 0 n m I).instrs p.1.1)[p.1.2]? =
      some (.ld 1 (n + (n - 1 - i)) 1 .weak .cta) := by
    show ((rgL 0 n m I).instrs i)[2]? = _
    rw [rg0_instrs hin]
    rfl
  obtain ⟨hk, -, ha, hs⟩ := posLabel_ld hget
  have hpr : (posLabel _ p).IsRead := .inl hk
  have hpl : (posLabel _ p).Byte (n + (n - 1 - i)) :=
    ⟨.inl hpr, by rw [ha], by rw [ha, hs]; omega⟩
  obtain ⟨N, e, he, hfirst⟩ := lin_first _ p
  have hnw : ∀ x, PosPo _ x p → (posLabel _ x).IsWrite →
      ¬ (posLabel _ x).Byte (n + (n - 1 - i)) := fun x hx hxw hxb => by
    have hxi : x.1.1 = i := hx.1
    rcases (hlab x).2 with hk' | ⟨-, ha', hs', -⟩ | hk'
    · rcases hxw with w | w <;> rw [hk'] at w <;> cases w
    · obtain ⟨-, h1, h2⟩ := hxb
      rw [ha', hxi] at h1 h2
      rw [hs'] at h2
      omega
    · rcases hxw with w | w <;> rw [hk'] at w <;> cases w
  obtain ⟨h1, h2⟩ := lin_readsInit e he hfirst hpr hpl hnw
  exact ⟨N, e, p, rfl, linSep_cands hP hB e he, linSep_allowed hW e, h2, lin_cands hP hB e he,
    weak_amd hW e, (PTX.Interleaving.scConsistent_iff (weak_valid hW e)).2
      ⟨fun _ _ h => h.1.2, fun _ _ h => h.1.2⟩, h1⟩

/-- **The stale load of a run of the barrier-free register copy** (the run `R` of `rgL 0 n m I`,
Fence-SC order `sc`, event `r`, lane `i`, TorchLean's stores `out` of the block `b`): `r` has the
label of the last load of the lane `i` (the position `(i, 2)`), reads its byte `n + (n - 1 - i)`
from no write (`Cand.ReadsInit`), returns the initial byte `I (n + (n - 1 - i))` there
(`replyByte`), and, where that byte is not `I (n - 1 - i)`, the entry `i` of `out` is not the
thread index of the lane `i` with the byte `r` returns. -/
def CopyStale {n m : ℕ} {I : ℕ → UInt8} {L : Launch} (R : Run (rgL 0 n m I) L)
    (sc : R.1.E → R.1.E → Prop) (r : R.1.E) (b : ℕ)
    (out : List (UInt64 × UInt8)) (i : Fin n) : Prop :=
  (∃ p : InstrPos (rgL 0 n m I), p.1 = ((i : ℕ), 2) ∧ (R.cand sc).lab r = posLabel _ p) ∧
    (R.cand sc).ReadsInit r (n + (n - 1 - i)) ∧
    replyByte R r (n + (n - 1 - i)) = I (n + (n - 1 - i)) ∧
    (I (n + (n - 1 - i)) ≠ I (n - 1 - i) →
      out[(i : ℕ)]? ≠ some (TorchLean.Kernel.Block.thread n b i,
        replyByte R r (n + (n - 1 - i))))

/-- **The negative control of `copy_reg`, its HSA witness terminating and SC-consistent**
(`copy_stale`'s premises): `copy_stale`, with the run whose candidate the HSA model
allows SC-consistent itself (`iso_sc`: not only the isomorphic candidate) and terminating
(`lin_terminates`: `rgL 0 n m I` has no barrier, every label weak, `rg0_weak`). That run is the
one GPUCoreTest/RoundsSync.lean's `copy_staleR` shows an HSA race (`rg0_racy`). -/
theorem copy_staleT (A : TorchLean.Kernel.Arithmetic UInt8)
    (read : TorchLean.Kernel.Reader UInt8) {n m b : ℕ} (hm : n ≤ m) (h64 : (b + 1) * n < 2 ^ 64)
    (xs : ℕ → UInt8) (hx : ∀ ℓ < n, read 0 (TorchLean.Kernel.Block.thread n b ℓ) = .ok (xs ℓ))
    (junk : TorchLean.Kernel.Block.Shared UInt8) {I : ℕ → UInt8} (hI : ∀ ℓ < n, I ℓ = xs ℓ)
    (i : Fin n) (hi : n - 1 - i ≠ i) :
    ∀ out, (copyB UInt8 n m).runBlock A read b junk = pure out →
      (∃ (R : Run (rgL 0 n m I) (ringL n)) (sc : R.1.E → R.1.E → Prop) (r : R.1.E),
        (∀ o, (R.cand sc).Allowed o) ∧ CopyStale R sc r b out i) ∧
      ∃ (R : Run (rgL 0 n m I) (ringL n)) (sc : R.1.E → R.1.E → Prop) (r : R.1.E)
        (X : PTX.Cand), Nonempty ((R.cand sc).Iso X) ∧ X.SCConsistent ∧
        (R.cand sc).SCConsistent ∧ (R.cand sc).AMDConsistent ∧ Frag.Terminates (R.cand sc) ∧
        CopyStale R sc r b out i := by
  intro out ho
  have hrb := (copy_all A read (m := m) h64 xs hx junk).1
  rw [ite_eq_left hm] at hrb
  have hout : out[(i : ℕ)]? = some (TorchLean.Kernel.Block.thread n b i, I (n - 1 - i)) := by
    rw [← copy_pure_inj (hrb.symm.trans ho),
      copy_flatten (fun ℓ => (TorchLean.Kernel.Block.thread n b ℓ, xs (n - 1 - ℓ))),
      List.getElem?_map, List.getElem?_range i.2, hI _ (by have := i.2; omega)]
    rfl
  obtain ⟨N, e, p, hp, hC1, hA1, hR1, hC2, hX2, hS2, hR2⟩ := rg_stale hm I i hi
  have key : ∀ (R : Run (rgL 0 n m I) (ringL n)) (sc : R.1.E → R.1.E → Prop) {X : PTX.Cand}
      (j : (R.cand sc).Iso X) (x : X.E), X.lab x = posLabel _ p →
      X.ReadsInit x (n + (n - 1 - i)) → CopyStale R sc (j.e.symm x) b out i :=
      fun R sc X j x hl h => by
    obtain ⟨g1, g2, g3⟩ := iso_reply R sc j h
    refine ⟨⟨p, hp, g2.trans hl⟩, g1, g3, fun hne => ?_⟩
    rw [hout, g3]
    exact fun h => hne (congrArg Prod.snd (Option.some.inj h)).symm
  obtain ⟨hP0, -, -, hS0⟩ := v_prog 0 rgZ n 2 rgP rgQ (rgWa n) (rgRa n) (n + m)
  obtain ⟨R, sc, ⟨j⟩⟩ := run_of_cands hC1
  obtain ⟨R', sc', ⟨j'⟩⟩ := run_of_cands hC2
  exact ⟨⟨R, sc, j.e.symm (e p), fun o => (j.allowed o).1 (hA1 o),
      key R sc j (e p) (by rw [show (linSep _ e).lab (e p) = posLabel _ (e.symm (e p)) from rfl,
        e.symm_apply_apply]) hR1⟩,
    ⟨R', sc', j'.e.symm (e p), (linTr _ e).toCand, ⟨j'⟩, hS2, (iso_sc j').1 hS2,
      j'.amdConsistent.1 hX2,
      lin_terminates (paired_reg 1 I hP0) (sameBars_reg 1 I hS0) hC2 (weak_valid rg0_weak e) j',
      key R' sc' j' (e p) (congrArg (posLabel _) (e.symm_apply_apply p)) hR2⟩⟩

/-- **The negative control of `copy_reg`** (`copy_reg`'s premises at `n ≤ m`: every
`n`, `m ≥ n`, block `b` with `(b + 1) * n < 2 ^ 64`, arithmetic and reader over bytes whose input
`0` at the block's thread index of the lane `ℓ < n` is `xs ℓ`, storage `junk`, initial memory `I`
holding `xs ℓ` at each input byte `ℓ < n`; and a lane `i` that is not its own mirror): whenever
`runBlock` of `copyB UInt8 n m` stores `out`, there is a run of `rgL 0 n m I` (`copy_reg`'s
`rgL 1 n m I` without its arrives and waits) at `ringL n` whose candidate PTX95 allows at every
option, and a run of it whose candidate the HSA model allows and that is isomorphic to an
SC-consistent candidate, each with an event `r` at which `CopyStale` holds: the last load of the
lane `i` returns the initial scratch byte `I (n + (n - 1 - i))`, and where it differs from
`I (n - 1 - i)` the byte `runBlock` stores for the lane `i` is not that reply (`rg_stale`,
`run_of_cands`, `iso_reply`, `copy_all`). The HSA-consistent run terminates (`copy_staleT`) and is
a racy consistent candidate (GPUCoreTest/RoundsSync.lean's `copy_staleR`, from `rg0_racy`),
outside the HSA contract's domain. -/
theorem copy_stale (A : TorchLean.Kernel.Arithmetic UInt8)
    (read : TorchLean.Kernel.Reader UInt8) {n m b : ℕ} (hm : n ≤ m) (h64 : (b + 1) * n < 2 ^ 64)
    (xs : ℕ → UInt8) (hx : ∀ ℓ < n, read 0 (TorchLean.Kernel.Block.thread n b ℓ) = .ok (xs ℓ))
    (junk : TorchLean.Kernel.Block.Shared UInt8) {I : ℕ → UInt8} (hI : ∀ ℓ < n, I ℓ = xs ℓ)
    (i : Fin n) (hi : n - 1 - i ≠ i) :
    ∀ out, (copyB UInt8 n m).runBlock A read b junk = pure out →
      (∃ (R : Run (rgL 0 n m I) (ringL n)) (sc : R.1.E → R.1.E → Prop) (r : R.1.E),
        (∀ o, (R.cand sc).Allowed o) ∧ CopyStale R sc r b out i) ∧
      ∃ (R : Run (rgL 0 n m I) (ringL n)) (sc : R.1.E → R.1.E → Prop) (r : R.1.E)
        (X : PTX.Cand), Nonempty ((R.cand sc).Iso X) ∧ X.SCConsistent ∧
        (R.cand sc).AMDConsistent ∧ CopyStale R sc r b out i := by
  intro out ho
  obtain ⟨h1, R, sc, r, X, hj, hX, -, hA, -, h⟩ :=
    copy_staleT A read hm h64 xs hx junk hI i hi out ho
  exact ⟨h1, R, sc, r, X, hj, hX, hA, h⟩

/-- **The control at three sizes** (every arithmetic over bytes and storage; the reader `regRead`
and the initial memory `copy_reg_insts`' thread indices): `copy_stale` at `n = 2`, `m = 2`,
block `0` for both lanes, at `n = 3`, `m = 3`, block `0` for the lanes `0` and `2` (the lane `1`
is its own mirror), and at `n = 4`, `m = 6`, block `3` for every lane; at each the scratch byte
the stale load returns differs from the input byte `runBlock` stores (`decide`). -/
theorem copy_controls (A : TorchLean.Kernel.Arithmetic UInt8)
    (junk : TorchLean.Kernel.Block.Shared UInt8) :
    (∀ (i : Fin 2) out, (copyB UInt8 2 2).runBlock A regRead 0 junk = pure out →
      (∃ (R : Run (rgL 0 2 2 fun ℓ => (TorchLean.Kernel.Block.thread 2 0 ℓ).toUInt8) (ringL 2))
        (sc : R.1.E → R.1.E → Prop) (r : R.1.E),
        (∀ o, (R.cand sc).Allowed o) ∧ CopyStale R sc r 0 out i)) ∧
    (∀ (i : Fin 3), (i : ℕ) ≠ 1 → ∀ out,
      (copyB UInt8 3 3).runBlock A regRead 0 junk = pure out →
      (∃ (R : Run (rgL 0 3 3 fun ℓ => (TorchLean.Kernel.Block.thread 3 0 ℓ).toUInt8) (ringL 3))
        (sc : R.1.E → R.1.E → Prop) (r : R.1.E),
        (∀ o, (R.cand sc).Allowed o) ∧ CopyStale R sc r 0 out i)) ∧
    (∀ (i : Fin 4) out, (copyB UInt8 4 6).runBlock A regRead 3 junk = pure out →
      (∃ (R : Run (rgL 0 4 6 fun ℓ => (TorchLean.Kernel.Block.thread 4 3 ℓ).toUInt8) (ringL 4))
        (sc : R.1.E → R.1.E → Prop) (r : R.1.E),
        (∀ o, (R.cand sc).Allowed o) ∧ CopyStale R sc r 3 out i)) ∧
    (∀ i : Fin 2, (TorchLean.Kernel.Block.thread 2 0 (2 + (2 - 1 - i))).toUInt8 ≠
      (TorchLean.Kernel.Block.thread 2 0 (2 - 1 - i)).toUInt8) ∧
    (∀ i : Fin 3, (TorchLean.Kernel.Block.thread 3 0 (3 + (3 - 1 - i))).toUInt8 ≠
      (TorchLean.Kernel.Block.thread 3 0 (3 - 1 - i)).toUInt8) ∧
    (∀ i : Fin 4, (TorchLean.Kernel.Block.thread 4 3 (4 + (4 - 1 - i))).toUInt8 ≠
      (TorchLean.Kernel.Block.thread 4 3 (4 - 1 - i)).toUInt8) :=
  ⟨fun i out ho => (copy_stale A regRead le_rfl (by norm_num)
      (fun ℓ => (TorchLean.Kernel.Block.thread 2 0 ℓ).toUInt8) (fun _ _ => rfl) junk
      (fun _ _ => rfl) i (by have := i.2; omega) out ho).1,
    fun i h1 out ho => (copy_stale A regRead le_rfl (by norm_num)
      (fun ℓ => (TorchLean.Kernel.Block.thread 3 0 ℓ).toUInt8) (fun _ _ => rfl) junk
      (fun _ _ => rfl) i (by have := i.2; omega) out ho).1,
    fun i out ho => (copy_stale A regRead (by norm_num) (by norm_num)
      (fun ℓ => (TorchLean.Kernel.Block.thread 4 3 ℓ).toUInt8) (fun _ _ => rfl) junk
      (fun _ _ => rfl) i (by have := i.2; omega) out ho).1,
    by decide, by decide, by decide⟩

/-! ## The control with its fences kept -/

/-- `P` with its arrives and waits removed (`Instr.isBar`) and every other instruction kept. -/
def dropBars (P : Litmus) : Litmus :=
  { P with threads := P.threads.map (List.filter fun i => !i.isBar) }

/-- The instructions of `dropBars P` are `P`'s without its barrier operations. -/
theorem instrs_drop (P : Litmus) (a : ℕ) :
    (dropBars P).instrs a = (P.instrs a).filter fun i => !i.isBar := by
  simp only [Litmus.instrs, dropBars, List.getD_eq_getElem?_getD, List.getElem?_map]
  cases P.threads[a]? <;> rfl

/-- **`dropBars` keeps the bounds** (every program `P`). -/
theorem inb_drop {P : Litmus} (h : P.InBounds) : (dropBars P).InBounds := by
  intro t ht i hi
  obtain ⟨t0, ht0, rfl⟩ := List.mem_map.1 ht
  exact h t0 ht0 i (List.mem_of_mem_filter hi)

/-- **`dropBars` keeps the placement** (every program `P` and launch): the threads' number and
positions are `P`'s. -/
theorem placed_drop {P : Litmus} {L : Launch} (h : P.Placed L) : (dropBars P).Placed L := by
  simpa only [Litmus.Placed, dropBars, List.length_map] using h

/-- An instruction list without barrier operations is paired from every list of open barriers. -/
theorem pairedFrom_noBar : ∀ (t : List Instr) (o : List ℕ), (∀ i ∈ t, i.isBar = false) →
    pairedFrom t o = true
  | [], _, _ => rfl
  | i :: t, o, h => by
    have hi := h i List.mem_cons_self
    have ht := pairedFrom_noBar t o fun j hj => h j (List.mem_cons_of_mem _ hj)
    rcases i with _ | _ | _ | _ | _
    all_goals first | exact ht | simp [Instr.isBar] at hi

/-- **`dropBars P` is paired** (every program `P`): it has no barrier operation. -/
theorem paired_drop (P : Litmus) : (dropBars P).Paired := by
  intro t ht
  obtain ⟨t0, -, rfl⟩ := List.mem_map.1 ht
  exact pairedFrom_noBar _ [] fun j hj => by simpa using List.of_mem_filter hj

/-- **The threads of `dropBars P` take the same barrier operations** (every program `P`): none. -/
theorem sameBars_drop (P : Litmus) : (dropBars P).SameBars := by
  intro t ht t' ht'
  obtain ⟨t0, -, rfl⟩ := List.mem_map.1 ht
  obtain ⟨t1, -, rfl⟩ := List.mem_map.1 ht'
  simp [List.filter_filter]

/-- **No label of `dropBars P` is an arrive** (every program `P` and position). -/
theorem drop_noArrive (P : Litmus) (p : InstrPos (dropBars P)) :
    (posLabel _ p).kind ≠ .barArrive := fun h => by
  rcases hi : ((dropBars P).instrs p.1.1)[p.1.2]? with _ | i
  · rw [(posLabel_exit hi).1] at h
    cases h
  · have hi' := hi
    rw [instrs_drop] at hi'
    have hb := List.of_mem_filter (List.mem_of_getElem? hi')
    rw [posLabel_at hi] at h
    cases i <;> simp [request, evLabel, Instr.isBar] at h hb

/-- `rgFen n m I`: `copy_reg`'s `rgL 2 n m I` with its arrives and waits removed and its fences kept;
the same inputs, initial memory and scratch bytes. -/
abbrev rgFen (n m : ℕ) (I : ℕ → UInt8) : Litmus := dropBars (rgL 2 n m I)

/-- The instructions of a lane of `rgFen n m I`: `rgL 2 n m I`'s, a release and an acquire fence
where each arrive and wait was. -/
theorem rgFen_instrs {n m a : ℕ} {I : ℕ → UInt8} (ha : a < n) :
    (rgFen n m I).instrs a = [.fence .release .cta, .fence .acquire .cta, .ld 1 a 1 .weak .cta,
      .fence .release .cta, .fence .acquire .cta, .st (n + a) 1 (.reg 1) .weak .cta,
      .fence .release .cta, .fence .acquire .cta, .ld 1 (n + (n - 1 - a)) 1 .weak .cta,
      .fence .release .cta, .fence .acquire .cta] := by
  rw [instrs_drop, instrs_reg, vinstrs ha]
  simp [vb, mblk, wsync, mst, mld, regI, List.range_succ, Instr.isBar]

/-- `rgFen n m I` has `n` threads. -/
theorem rgFen_len {n m : ℕ} {I : ℕ → UInt8} : (rgFen n m I).threads.length = n := by
  simp [dropBars, rgL, regP, rgV, vQ]

/-- The instruction at each position of a lane of `rgFen n m I`: a fence, the input load at `2`, the
store at `5` or the mirrored lane's load at `8`. -/
theorem rgFen_get {n m a j : ℕ} {I : ℕ → UInt8} {ins : Instr} (ha : a < n)
    (h : ((rgFen n m I).instrs a)[j]? = some ins) :
    (∃ s, ins = .fence s .cta) ∨ (j = 2 ∧ ins = .ld 1 a 1 .weak .cta) ∨
      (j = 5 ∧ ins = .st (n + a) 1 (.reg 1) .weak .cta) ∨
      (j = 8 ∧ ins = .ld 1 (n + (n - 1 - a)) 1 .weak .cta) := by
  rw [rgFen_instrs ha] at h
  rcases j with _ | _ | _ | _ | _ | _ | _ | _ | _ | _ | _ | _ | j <;> simp at h <;> subst h <;>
    simp

/-- A write of `rgFen n m I` is the store at `5` of its lane `a`, of the one byte `n + a`. -/
theorem rgFen_wr {n m : ℕ} {I : ℕ → UInt8} {x : InstrPos (rgFen n m I)}
    (hw : (posLabel _ x).IsWrite) :
    (posLabel _ x).addr = n + x.1.1 ∧ (posLabel _ x).size = 1 ∧ x.1.2 = 5 := by
  obtain ⟨addr, size, src, s, sc, h, h1, h2⟩ := posLabel_wr hw
  rcases rgFen_get (lt_of_lt_of_eq x.2.1 rgFen_len) h with ⟨_, h'⟩ | ⟨_, h'⟩ | ⟨hj, h'⟩ | ⟨_, h'⟩
  · cases h'
  · cases h'
  · obtain ⟨rfl, rfl, -⟩ := Instr.st.inj h'
    exact ⟨h1, h2, hj⟩
  · cases h'

/-- **No two writes of `rgFen n m I` share a byte**: each lane `a` writes the byte `n + a` once. -/
theorem rgFen_wd {n m : ℕ} {I : ℕ → UInt8} : WriteDisjoint (rgFen n m I) :=
  fun p q ℓ hp hq hpl hql => by
    obtain ⟨a1, s1, j1⟩ := rgFen_wr hp
    obtain ⟨a2, s2, j2⟩ := rgFen_wr hq
    obtain ⟨-, b1, b1'⟩ := hpl
    obtain ⟨-, b2, b2'⟩ := hql
    exact Subtype.ext (Prod.ext (by omega) (by omega))

/-- **The register copy without its barriers, fences kept, reads the initial scratch byte**
(every `n`, `m ≥ n`, initial memory `I` and lane `i` with `n - 1 - i ≠ i`):
`rgFen n m I` has a numbering `e` of its positions whose interleaving is valid and whose candidate
is in `Frag.Cands` at `ringL n`, allowed by PTX95 at every option (`tsc_ww`: no two writes share a
byte), SC-consistent and HSA-consistent, and in it the last load `p` of the lane `i`, at `(i, 8)`,
reads its byte `n + (n - 1 - i)` from no write (`lin_first`, `lin_readsInit`; `lin_valid`: no
arrive). No barrier orders the mirrored lane's store before that load, and the fences alone order
nothing between the two lanes. The candidate is a racy consistent candidate for the HSA model
(GPUCoreTest/RoundsSync.lean's `fen_racy`, `fen_not_wd`), not a defined-behavior
AMD counterexample. -/
theorem rg_fstale {n m : ℕ} (hm : n ≤ m) (I : ℕ → UInt8) (i : Fin n) (hi : n - 1 - i ≠ i) :
    ∃ (N : ℕ) (e : InstrPos (rgFen n m I) ≃ Fin N) (p : InstrPos (rgFen n m I)),
      p.1 = ((i : ℕ), 8) ∧ Cands (rgFen n m I) (ringL n) (linTr _ e).toCand ∧
      (linTr _ e).Valid ∧ (∀ o, (linTr _ e).toCand.Allowed o) ∧
      (linTr _ e).toCand.AMDConsistent ∧ (linTr _ e).toCand.SCConsistent ∧
      (linTr _ e).toCand.ReadsInit (e p) (n + (n - 1 - i)) := by
  have hP : (rgFen n m I).Placed (ringL n) :=
    placed_drop (placed_reg 1 I (v_placed 2 rgZ n 2 rgP rgQ (rgWa n) (rgRa n) (n + m)))
  have hB : (rgFen n m I).InBounds := inb_drop (rg_inb hm I)
  have hin : (i : ℕ) < n := i.2
  have hlen : 8 ≤ ((rgFen n m I).instrs i).length := by
    rw [rgFen_instrs hin]
    simp
  let p : InstrPos (rgFen n m I) := ⟨((i : ℕ), 8), by rw [rgFen_len]; exact hin, hlen⟩
  have hget : ((rgFen n m I).instrs p.1.1)[p.1.2]? =
      some (.ld 1 (n + (n - 1 - i)) 1 .weak .cta) := by
    show ((rgFen n m I).instrs i)[8]? = _
    rw [rgFen_instrs hin]
    rfl
  obtain ⟨hk, -, ha, hs⟩ := posLabel_ld hget
  have hpr : (posLabel _ p).IsRead := .inl hk
  have hpl : (posLabel _ p).Byte (n + (n - 1 - i)) :=
    ⟨.inl hpr, by rw [ha], by rw [ha, hs]; omega⟩
  obtain ⟨N, e, he, hfirst⟩ := lin_first _ p
  have hnw : ∀ x, PosPo _ x p → (posLabel _ x).IsWrite →
      ¬ (posLabel _ x).Byte (n + (n - 1 - i)) := fun x hx hxw hxb => by
    have hxi : x.1.1 = i := hx.1
    obtain ⟨ha', hs', -⟩ := rgFen_wr hxw
    obtain ⟨-, h1, h2⟩ := hxb
    omega
  obtain ⟨h1, -⟩ := lin_readsInit e he hfirst hpr hpl hnw
  have hv := lin_valid e (drop_noArrive _)
  have hX : (linTr _ e).toCand.SCConsistent :=
    (PTX.Interleaving.scConsistent_iff hv).2 ⟨fun _ _ h => h.1.2, fun _ _ h => h.1.2⟩
  exact ⟨N, e, p, rfl, lin_cands hP hB e he, hv, fun o => tsc_ww o hv fun x y _ hx hy hc _ =>
      hc.1 (e.symm.injective (rgFen_wd (e.symm x) (e.symm y) _ hx hy hc.2.1 hc.2.2.1)),
    hX.amdConsistent, hX, h1⟩

/-- **The stale load of a run of the register copy without its barriers, fences kept** (the run
`R` of `rgFen n m I`, Fence-SC order `sc`, event `r`, lane `i`, TorchLean's stores `out` of the block
`b`): `CopyStale` at the position `(i, 8)` of `rgFen n m I`. -/
def FCopyStale {n m : ℕ} {I : ℕ → UInt8} {L : Launch} (R : Run (rgFen n m I) L)
    (sc : R.1.E → R.1.E → Prop) (r : R.1.E) (b : ℕ)
    (out : List (UInt64 × UInt8)) (i : Fin n) : Prop :=
  (∃ p : InstrPos (rgFen n m I), p.1 = ((i : ℕ), 8) ∧ (R.cand sc).lab r = posLabel _ p) ∧
    (R.cand sc).ReadsInit r (n + (n - 1 - i)) ∧
    replyByte R r (n + (n - 1 - i)) = I (n + (n - 1 - i)) ∧
    (I (n + (n - 1 - i)) ≠ I (n - 1 - i) →
      out[(i : ℕ)]? ≠ some (TorchLean.Kernel.Block.thread n b i,
        replyByte R r (n + (n - 1 - i))))

/-- **The negative control of `copy_reg` with the fences kept** (`copy_stale`'s
premises): whenever `runBlock` of `copyB UInt8 n m` stores `out`, there is a run of `rgFen n m I`
(`copy_reg`'s `rgL 2 n m I` without its arrives and waits, its fences kept) at `ringL n` whose
candidate PTX95 allows at every option and the HSA model allows, isomorphic to an SC-consistent
candidate, that terminates (`lin_terminates`: no barrier), with an event `r` at which
`FCopyStale` holds: the last load of the lane `i` returns the initial scratch byte
`I (n + (n - 1 - i))`, and where it differs from `I (n - 1 - i)` the byte `runBlock` stores for
the lane `i` is not that reply (`rg_fstale`, `run_of_cands`, `iso_reply`, `copy_all`). The run
is a racy consistent candidate (GPUCoreTest/RoundsSync.lean's `fcopy_racy`): the
HSA model calls `rgFen n m I` undefined (`fen_not_wd`), so it is no defined-behavior AMD
counterexample. -/
theorem fcopy_stale (A : TorchLean.Kernel.Arithmetic UInt8)
    (read : TorchLean.Kernel.Reader UInt8) {n m b : ℕ} (hm : n ≤ m) (h64 : (b + 1) * n < 2 ^ 64)
    (xs : ℕ → UInt8) (hx : ∀ ℓ < n, read 0 (TorchLean.Kernel.Block.thread n b ℓ) = .ok (xs ℓ))
    (junk : TorchLean.Kernel.Block.Shared UInt8) {I : ℕ → UInt8} (hI : ∀ ℓ < n, I ℓ = xs ℓ)
    (i : Fin n) (hi : n - 1 - i ≠ i) :
    ∀ out, (copyB UInt8 n m).runBlock A read b junk = pure out →
      ∃ (R : Run (rgFen n m I) (ringL n)) (sc : R.1.E → R.1.E → Prop) (r : R.1.E)
        (X : PTX.Cand), Nonempty ((R.cand sc).Iso X) ∧ X.SCConsistent ∧
        (∀ o, (R.cand sc).Allowed o) ∧ (R.cand sc).AMDConsistent ∧
        Frag.Terminates (R.cand sc) ∧ FCopyStale R sc r b out i := by
  intro out ho
  have hrb := (copy_all A read (m := m) h64 xs hx junk).1
  rw [ite_eq_left hm] at hrb
  have hout : out[(i : ℕ)]? = some (TorchLean.Kernel.Block.thread n b i, I (n - 1 - i)) := by
    rw [← copy_pure_inj (hrb.symm.trans ho),
      copy_flatten (fun ℓ => (TorchLean.Kernel.Block.thread n b ℓ, xs (n - 1 - ℓ))),
      List.getElem?_map, List.getElem?_range i.2, hI _ (by have := i.2; omega)]
    rfl
  obtain ⟨N, e, p, hp, hC, hv, hA, hX, hS, hR⟩ := rg_fstale hm I i hi
  obtain ⟨R, sc, ⟨j⟩⟩ := run_of_cands hC
  obtain ⟨g1, g2, g3⟩ := iso_reply R sc j hR
  refine ⟨R, sc, j.e.symm (e p), _, ⟨j⟩, hS, fun o => (j.allowed o).1 (hA o),
    j.amdConsistent.1 hX, lin_terminates (paired_drop _) (sameBars_drop _) hC hv j,
    ⟨p, hp, g2.trans (congrArg (posLabel _) (e.symm_apply_apply p))⟩, g1, g3, fun hne => ?_⟩
  rw [hout, g3]
  exact fun h => hne (congrArg Prod.snd (Option.some.inj h)).symm

/-- **The control with the fences kept at three sizes** (every arithmetic over bytes and storage;
`copy_controls`' reader and initial memory, at which the two bytes differ): `fcopy_stale` at
`n = 2`, `m = 2`, block `0` for both lanes, at `n = 3`, `m = 3`, block `0` for the lanes `0` and
`2`, and at `n = 4`, `m = 6`, block `3` for every lane. Each HSA-consistent run is a racy
consistent candidate (`fcopy_racy`). -/
theorem fcopy_controls (A : TorchLean.Kernel.Arithmetic UInt8)
    (junk : TorchLean.Kernel.Block.Shared UInt8) :
    (∀ (i : Fin 2) out, (copyB UInt8 2 2).runBlock A regRead 0 junk = pure out →
      (∃ (R : Run (rgFen 2 2 fun ℓ => (TorchLean.Kernel.Block.thread 2 0 ℓ).toUInt8) (ringL 2))
        (sc : R.1.E → R.1.E → Prop) (r : R.1.E),
        (∀ o, (R.cand sc).Allowed o) ∧ (R.cand sc).AMDConsistent ∧ FCopyStale R sc r 0 out i)) ∧
    (∀ (i : Fin 3), (i : ℕ) ≠ 1 → ∀ out,
      (copyB UInt8 3 3).runBlock A regRead 0 junk = pure out →
      (∃ (R : Run (rgFen 3 3 fun ℓ => (TorchLean.Kernel.Block.thread 3 0 ℓ).toUInt8) (ringL 3))
        (sc : R.1.E → R.1.E → Prop) (r : R.1.E),
        (∀ o, (R.cand sc).Allowed o) ∧ (R.cand sc).AMDConsistent ∧ FCopyStale R sc r 0 out i)) ∧
    (∀ (i : Fin 4) out, (copyB UInt8 4 6).runBlock A regRead 3 junk = pure out →
      (∃ (R : Run (rgFen 4 6 fun ℓ => (TorchLean.Kernel.Block.thread 4 3 ℓ).toUInt8) (ringL 4))
        (sc : R.1.E → R.1.E → Prop) (r : R.1.E),
        (∀ o, (R.cand sc).Allowed o) ∧ (R.cand sc).AMDConsistent ∧
          FCopyStale R sc r 3 out i)) := by
  refine ⟨fun i out ho => ?_, fun i h1 out ho => ?_, fun i out ho => ?_⟩
  · obtain ⟨R, sc, r, -, -, -, hA, hX, -, h⟩ := fcopy_stale A regRead le_rfl (by norm_num)
      (fun ℓ => (TorchLean.Kernel.Block.thread 2 0 ℓ).toUInt8) (fun _ _ => rfl) junk
      (fun _ _ => rfl) i (by have := i.2; omega) out ho
    exact ⟨R, sc, r, hA, hX, h⟩
  · obtain ⟨R, sc, r, -, -, -, hA, hX, -, h⟩ := fcopy_stale A regRead le_rfl (by norm_num)
      (fun ℓ => (TorchLean.Kernel.Block.thread 3 0 ℓ).toUInt8) (fun _ _ => rfl) junk
      (fun _ _ => rfl) i (by have := i.2; omega) out ho
    exact ⟨R, sc, r, hA, hX, h⟩
  · obtain ⟨R, sc, r, -, -, -, hA, hX, -, h⟩ := fcopy_stale A regRead (by norm_num) (by norm_num)
      (fun ℓ => (TorchLean.Kernel.Block.thread 4 3 ℓ).toUInt8) (fun _ _ => rfl) junk
      (fun _ _ => rfl) i (by have := i.2; omega) out ho
    exact ⟨R, sc, r, hA, hX, h⟩

end GPUCore.Par.Rounds.FragTest
