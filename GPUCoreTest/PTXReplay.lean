module

public import GPUCoreTest.PTXOrder

/-!
# Replayed executions, barrier waits and dependencies of PTX candidates (B160)

Tests of `PTX.ptxSpace`'s replayed admission (an observer admits only candidates every event of
which is reached, `Replay.Reached` at `PTX.Cand.PreservedRfBar`), of the barrier holds
(`PTX.Cand.BarHold`) and the dependencies in `PTX.Cand.PreservedRfBar`, of the old replay relation
`PTX.Cand.PoRf`, and of the raw step bound `PTX.SpaceObs.RawCounted`; each general theorem at two
instances.

* Audit 109 H1: `lbAcq`, the load-buffering candidate `Tests.PTXOrder.lb` with acquire reads,
  satisfies every option's clauses (`lbAcq_allowed`), and its four events form a cycle of
  `Cand.PreservedRfBar` (`lbAcq_cycle`), so none is reached (`lbAcq_not_reached`), and of
  `Cand.PreservedRfDep`, which has no barrier need (`lbAcq_cycle_dep`). An observer
  now admits only candidates every event of which is reached at `Cand.PreservedRfDep`
  (`SpaceObs.replayed_of_admissible`), so it is admissible under no observer
  (`lbAcq_not_admissible`), an
  execution of no `Ax` or `Hw` model (`lbAcq_not_exec`) and gives no hang certificate at any top
  (`lbAcq_no_hangCert`, `lbAcq_no_hangCert_hw`, by `HangCert.reached` and `HangCert.reached_hw`).
  Before, an observer could admit it, and with completion at the final writes it gave a hang
  certificate at every top (scratch/s110/b/verify/R109-H1.lean). The relaxed `lb` stays an execution
  (`lb_exec`), and the hand-off's certificate is replayed (`handoff_cert_reached`).
* Audit 109 H2: `bw`, the one thread `[barWait, exit]`, is valid (`bw_valid`) and satisfies every
  option's clauses (`bw_allowed`), but its wait is held by the exit of its own thread, which never
  arrives (`bw_hold`), so no event is reached (`bw_not_reached`) and the thread is not done
  (`bw_not_done`). Before, both events were reached and the thread was done
  (scratch/s110/b/verify/R109-H2.lean). `bar2`, two threads that both arrive, wait and exit, has
  every event reached (`Interleaving.reached`) and both threads done (`bar2_done`); `ex1`, whose
  second thread exits before the first waits, is reached too (`ex1_reached`); `wOnly`, a wait with
  no arrive and no exit, is not (`wOnly_not_reached`, by `Cand.arrive_or_exit_of_reached`).
* Audit 109 M1: `dr` and `sr`, two reads of two threads, the second depending on the first
  (`dep`, `sdep`), with no program order: the singleton of the second read is no cut
  (`dr_singleton_not_cut`, `sr_singleton_not_cut`, by `Cut.mem_of_dep`). Before, it was a cut
  (scratch/s110/b/verify/R109-M1.lean).
* Audit 109 M3: round 108's replay relation, all of program order and reads-from, is
  `Cand.PoRf`; at it every event of `bw` and `back` (an invalid interleaving) is reached
  (`Interleaving.reached_poRf`), their cuts are numbered (`Cand.PoRf.exists_numbering`), and `lb`
  has no reached event (`Tests.PTXOrder.lb_not_reached_po_rf`).
* B160: the counted steps bound the reached events; the raw bound over all events is
  `SpaceObs.RawCounted`. `stall`, one thread whose wait precedes its arrive and then fences
  forever, has no reached event (`stall_not_reached`), and `stallObs` counts it `0` steps
  (`stallObs_counted`), so `stallObs` is not `RawCounted` (`stallObs_not_rawCounted`). Before,
  every observer charged it `⊤` (scratch/s110/b/verify/B160.lean).
-/

public section

namespace GPUCore.Tests.PTXReplay

open PTX GPUCore.Tests.PTX95 GPUCore.Tests.PTXOrder

/-! ## Audit 109 H1: an observer admits only replayed candidates -/

/-- `lb` with acquire reads: the thread 0 of the CTA 0 reads the byte 1 with
acquire (the event 0) and then writes the byte 0 (the event 1); the thread 1 of the CTA 1 reads the
byte 0 with acquire (the event 2) and then writes the byte 1 (the event 3); the writes relaxed;
the event 0 reads from the event 3 and the event 2 from the event 1; no coherence, Fence-SC order
or dependency. -/
abbrev lbAcq : Cand where
  E := Fin 4
  lab i :=
    { kind := if i = 0 ∨ i = 2 then .read else .write,
      sem := if i = 0 ∨ i = 2 then .acquire else .relaxed, scope := .gpu,
      thread := lbThr i, cta := lbThr i, cluster := 0, gpu := 0, proxy := none, addr := lbLoc i,
      size := 1, bar := 0, phase := 0, mem := .device }
  po a b := (a = 0 ∧ b = 1) ∨ (a = 2 ∧ b = 3)
  rf w r ℓ := ((w = 3 ∧ r = 0) ∨ (w = 1 ∧ r = 2)) ∧ ℓ = lbLoc r
  co _ _ := False
  sc _ _ := False
  dep _ _ := False
  sdep _ _ := False

/-- No event of `lbAcq` is a fence, a barrier arrive or a read-modify-write, or releases. -/
theorem lbAcq_facts : ∀ e : Fin 4, (lbAcq.lab e).kind ≠ .fence ∧ (lbAcq.lab e).kind ≠ .barArrive ∧
    (lbAcq.lab e).kind ≠ .rmw ∧ ¬ (lbAcq.lab e).Releasing := by
  unfold Label.Releasing; decide

/-- The writes of `lbAcq` are the events 1 and 3. -/
theorem lbAcq_isWrite {e : Fin 4} (h : (lbAcq.lab e).IsWrite) : e = 1 ∨ e = 3 := by
  revert h; revert e; unfold Label.IsWrite; decide

/-- The reads of `lbAcq` are the events 0 and 2. -/
theorem lbAcq_isRead {e : Fin 4} (h : (lbAcq.lab e).IsRead) : e = 0 ∨ e = 2 := by
  revert h; revert e; unfold Label.IsRead; decide

/-- The one byte of the event `e` of `lbAcq` is `lbLoc e`. -/
theorem lbAcq_byte {e : Fin 4} {ℓ : ℕ} (h : (lbAcq.lab e).Byte ℓ) : ℓ = lbLoc e := by
  obtain ⟨-, h1, h2⟩ := h
  change lbLoc e ≤ ℓ at h1
  change ℓ < lbLoc e + 1 at h2
  omega

/-- Two events of `lbAcq` with a common byte have one byte. -/
theorem lbAcq_overlap {a b : Fin 4} (h : (lbAcq.lab a).Overlap (lbAcq.lab b)) :
    lbLoc a = lbLoc b := by
  obtain ⟨_, h1, h2⟩ := h
  exact (lbAcq_byte h1).symm.trans (lbAcq_byte h2)

/-- `lbAcq` has no synchronizes-with edge, under every fence proxy reading: it has no fence,
barrier or release. -/
theorem lbAcq_not_sw (fp : FenceProxy) (a b : Fin 4) : ¬ lbAcq.SW fp a b := by
  rintro (⟨h, -⟩ | ⟨h, -⟩ | ⟨w, r, ⟨-, -, h, -⟩, -⟩)
  · exact (lbAcq_facts a).1 h.1
  · exact (lbAcq_facts a).2.1 h
  · exact (lbAcq_facts a).2.2.2 h

/-- `lbAcq`'s base causality order is its program order, under every fence proxy reading. -/
theorem lbAcq_base_po (fp : FenceProxy) {a b : Fin 4} (h : lbAcq.Base fp a b) : lbAcq.po a b := by
  induction h with
  | single h' => exact h'.resolve_right (lbAcq_not_sw fp _ _)
  | tail _ h' ih => exact (lb_po_chain _ _ _ ih (h'.resolve_right (lbAcq_not_sw fp _ _))).elim

/-- `lbAcq` has no causality order, under every fence proxy reading and causality shape: its
program order joins two bytes. -/
theorem lbAcq_not_cause (fp : FenceProxy) (cs : CausalityShape) (a b : Fin 4) :
    ¬ lbAcq.Cause fp cs a b := by
  have hpp : ∀ a b : Fin 4, ¬ lbAcq.PPBase fp a b :=
    fun a b ⟨hb, ho, _⟩ => lb_po_loc a b (lbAcq_base_po fp hb) (lbAcq_overlap ho)
  rintro (h | ⟨z, -, h⟩)
  exacts [hpp a b h, hpp z b h]

/-- No read of `lbAcq` reads before a write: each reads from a write. -/
theorem lbAcq_not_readsBefore (r w : Fin 4) (ℓ : ℕ) : ¬ lbAcq.ReadsBefore r w ℓ := by
  have src : ∀ r : Fin 4, (r = 0 ∨ r = 2) → ∃ w : Fin 4, (w = 3 ∧ r = 0) ∨ (w = 1 ∧ r = 2) := by
    decide
  rintro ⟨-, -, ⟨_, -, h⟩ | ⟨hr, hb, hn⟩⟩
  · exact h
  · obtain ⟨w', hw'⟩ := src r (lbAcq_isRead hr)
    exact hn w' ⟨hw', lbAcq_byte hb⟩

/-- **`lbAcq` satisfies the clauses of every option**: there is no release, so no
synchronizes-with edge (`lbAcq_not_sw`); program order joins two bytes, so there is no causality
order (`lbAcq_not_cause`); and no-thin-air sees only reads-from, which goes from the writes to the
reads (`lb_rf_rank`). -/
theorem lbAcq_allowed (o : PTXOptions) : lbAcq.Allowed o := by
  have wfrf : ∀ w w' r : Fin 4, ((w = 3 ∧ r = 0) ∨ (w = 1 ∧ r = 2)) →
      ((w' = 3 ∧ r = 0) ∨ (w' = 1 ∧ r = 2)) → w = w' := by decide
  have wfrf1 : ∀ w r : Fin 4, ((w = 3 ∧ r = 0) ∨ (w = 1 ∧ r = 2)) → (lbAcq.lab w).IsWrite ∧
      (lbAcq.lab r).IsRead ∧ (lbAcq.lab w).Byte (lbLoc r) ∧ (lbAcq.lab r).Byte (lbLoc r) := by
    unfold Label.Byte Label.IsMem Label.IsRead Label.IsWrite; decide
  have pthr : ∀ a b : Fin 4, ((a = 0 ∧ b = 1) ∨ (a = 2 ∧ b = 3)) → lbThr a = lbThr b := by decide
  have pirr : ∀ a : Fin 4, ¬ ((a = 0 ∧ a = 1) ∨ (a = 2 ∧ a = 3)) := by decide
  have wloc : ∀ w w' : Fin 4, (w = 1 ∨ w = 3) → (w' = 1 ∨ w' = 3) → w ≠ w' →
      lbLoc w ≠ lbLoc w' := by decide
  have nfs : ∀ e : Fin 4, ¬ (lbAcq.lab e).IsFenceSC := fun e h => (lbAcq_facts e).1 h.1
  refine ⟨⟨fun w r ℓ ⟨h, hl⟩ => by subst hl; exact wfrf1 w r h,
    fun w w' r _ h h' => wfrf w w' r h.1 h'.1, fun _ _ h => False.elim h, fun _ _ h => False.elim h,
    fun a b h => show ((0 : ℕ), (0 : ℕ), lbThr a, lbThr a) = (0, 0, lbThr b, lbThr b) by
      rw [pthr a b h],
    fun a h => pirr a h, fun a b c h h' => (lb_po_chain a b c h h').elim,
    fun _ => Set.toFinite (α := Fin 4) _,
    fun a b h => lb_po_total a b (congrArg (fun t : ℕ × ℕ × ℕ × ℕ => t.2.2.2) h)⟩,
    ⟨fun _ h => h, fun _ _ _ h => False.elim h,
      fun w w' hne hw hw' ho _ => (wloc w w' (lbAcq_isWrite hw) (lbAcq_isWrite hw') hne
        (lbAcq_overlap ho)).elim,
      fun _ _ _ _ _ _ h => h⟩,
    fun w w' _ _ _ hc => (lbAcq_not_cause _ _ w w' hc).elim,
    fun r w _ _ _ ⟨_, ℓ, h⟩ => lbAcq_not_readsBefore r w ℓ h,
    fun a _ ha => absurd ha (lbAcq_facts a).2.2.1,
    fun _ a _ hp => absurd hp.2.1 (lbAcq_facts a).2.2.1,
    ⟨fun r w _ hc _ => lbAcq_not_cause _ _ r w hc, fun w r _ hc _ => lbAcq_not_cause _ _ w r hc⟩,
    ?_, ?_,
    fun _ => ⟨fun _ h => h, fun _ _ _ h => False.elim h, fun f _ _ hf => absurd hf (nfs f)⟩, ?_⟩
  · intro _ s _ hs a _ hcyc
    refine absurd (lb_rank_lt lbRank ?_ hcyc) (lt_irrefl _)
    rintro x y ⟨hx, hy, h | ⟨_, hrf, -⟩ | h | ⟨-, ℓ, h⟩⟩
    · by_cases hxy : x = y
      · subst hxy; exact (pirr x h).elim
      · exact (lb_po_loc x y h (lbAcq_overlap (hs x hx y hy hxy).2)).elim
    · exact lb_rf_rank x y hrf
    · exact False.elim h
    · exact (lbAcq_not_readsBefore x y ℓ h).elim
  · cases o.fenceSC with
    | absent => trivial
    | base => exact fun f _ hf => absurd hf (nfs f)
    | full => exact fun f _ hf => absurd hf (nfs f)
  · have nta : ∀ d, lbAcq.NoThinAir d := fun d a hcyc => by
      refine absurd (lb_rank_lt lbRank ?_ hcyc) (lt_irrefl _)
      rintro x y (h | ⟨_, hrf, -⟩)
      · cases d <;> exact False.elim h
      · exact lb_rf_rank x y hrf
    cases o.nta with
    | absent => trivial
    | syntactic => exact nta .syn
    | semantic => exact nta .sem

/-- **`lbAcq`'s four events form a cycle of `Cand.PreservedRfBar`**: each read
acquires, so PTX keeps its program-order edge (`Cand.Preserved`), and each read reads from the
other thread's write: 0, 1, 2, 3 and 0 again. -/
theorem lbAcq_cycle : Relation.TransGen lbAcq.PreservedRfBar 0 0 :=
  .tail (.tail (.tail
    (.single (.inl ⟨.inl ⟨rfl, rfl⟩, .inr (.inr (.inl (by unfold Label.Acquiring; decide)))⟩))
    (.inr (.inl ⟨0, .inr ⟨rfl, rfl⟩, rfl⟩)))
    (.inl ⟨.inr ⟨rfl, rfl⟩, .inr (.inr (.inl (by unfold Label.Acquiring; decide)))⟩))
    (.inr (.inl ⟨1, .inl ⟨rfl, rfl⟩, rfl⟩))

/-- **`lbAcq`'s cycle is causal**: the four events form a cycle of
`Cand.PreservedRfDep` too, the relation without barrier needs that admission reads. -/
theorem lbAcq_cycle_dep : Relation.TransGen lbAcq.PreservedRfDep 0 0 :=
  .tail (.tail (.tail
    (.single (.inl ⟨.inl ⟨rfl, rfl⟩, .inr (.inr (.inl (by unfold Label.Acquiring; decide)))⟩))
    (.inr (.inl ⟨0, .inr ⟨rfl, rfl⟩, rfl⟩)))
    (.inl ⟨.inr ⟨rfl, rfl⟩, .inr (.inr (.inl (by unfold Label.Acquiring; decide)))⟩))
    (.inr (.inl ⟨1, .inl ⟨rfl, rfl⟩, rfl⟩))

/-- **No event of `lbAcq` is reached**: each lies on the cycle `lbAcq_cycle`
(`Replay.not_reached_of_cycle`, the events 1, 2 and 3 by the rotations of the cycle through
`Replay.Reached.of_rel`). -/
theorem lbAcq_not_reached (e : Fin 4) : ¬ Replay.Reached lbAcq.PreservedRfBar e := by
  have h0 := Replay.not_reached_of_cycle lbAcq_cycle
  have e01 : lbAcq.PreservedRfBar 0 1 :=
    .inl ⟨.inl ⟨rfl, rfl⟩, .inr (.inr (.inl (by unfold Label.Acquiring; decide)))⟩
  have e12 : lbAcq.PreservedRfBar 1 2 := .inr (.inl ⟨0, .inr ⟨rfl, rfl⟩, rfl⟩)
  have e23 : lbAcq.PreservedRfBar 2 3 :=
    .inl ⟨.inr ⟨rfl, rfl⟩, .inr (.inr (.inl (by unfold Label.Acquiring; decide)))⟩
  fin_cases e
  · exact h0
  · exact fun h => h0 (h.of_rel e01)
  · exact fun h => h0 ((h.of_rel e12).of_rel e01)
  · exact fun h => h0 (((h.of_rel e23).of_rel e12).of_rel e01)

/-- No execution of `prog lbAcq` is replayed at `Cand.PreservedRfDep`, under every observer and at
every launch: its candidate is `lbAcq`, whose event 0 lies on `lbAcq_cycle_dep`. -/
theorem lbAcq_not_replayed_dep {O : SpaceObs (prog lbAcq)} {L : Launch}
    (X : (ptxSpace (prog lbAcq) O).Exec L) : ¬ ∀ e, Replay.Reached X.1.PreservedRfDep e := by
  obtain ⟨_, rfl⟩ := X
  exact fun h => Replay.not_reached_of_cycle lbAcq_cycle_dep (h 0)

/-- No execution of `prog lbAcq` is replayed at `Cand.PreservedRfBar`, under every observer and at
every launch (bd1594a7's statement, a corollary of `lbAcq_not_replayed_dep`: a replay at
`Cand.PreservedRfBar` is one at `Cand.PreservedRfDep`, `Cand.PreservedRfDep.le`). -/
theorem lbAcq_not_replayed {O : SpaceObs (prog lbAcq)} {L : Launch}
    (X : (ptxSpace (prog lbAcq) O).Exec L) : ¬ ∀ e, Replay.Reached X.1.PreservedRfBar e :=
  fun h => lbAcq_not_replayed_dep X fun e => (h e).mono fun _ _ => Cand.PreservedRfDep.le

/-- **Audit 109 H1's regression: `lbAcq` is admissible under no observer**, at every launch and
numeric rules: an observer admits only replayed candidates (`ptxSpace_reached_of_admissible`), and
no execution of `prog lbAcq` is replayed (`lbAcq_not_replayed_dep`). -/
theorem lbAcq_not_admissible (O : SpaceObs (prog lbAcq)) {L : Launch} (N : NumRules)
    (X : (ptxSpace (prog lbAcq) O).Exec L) : ¬ (ptxSpace (prog lbAcq) O).admissible N X :=
  fun h => lbAcq_not_replayed_dep X (ptxSpace_reached_of_admissible h)

/-- **`lbAcq` is an execution of no raw or hardware model** over `ptxSpace (prog lbAcq) O`, for
every observer, contract, numeric rules and launch: both ask admission (`lbAcq_not_admissible`).
Before, every `Ax (PTX95 (prog lbAcq) O o) N` with an observer admitting it had it as an execution,
as `lbAcq_allowed` shows its clauses hold. -/
theorem lbAcq_not_exec (O : SpaceObs (prog lbAcq)) {W : LawVocab}
    (C : Contract (ptxSpace (prog lbAcq) O) W) (N : NumRules) {L : Launch}
    (X : (ptxSpace (prog lbAcq) O).Exec L) : X ∉ (Ax C N).execs L ∧ X ∉ (Hw C N).execs L :=
  ⟨fun h => lbAcq_not_admissible O N X h.2, fun h => lbAcq_not_admissible O N X h.1⟩

/-- **Audit 109 H1's regression: `lbAcq` gives no hang certificate of raw models at any top**,
for every observer, family of contracts, numeric rules, spec and progress model: the execution of
a certificate is replayed (`HangCert.reached`), and no execution of `prog lbAcq` is
(`lbAcq_not_replayed_dep`). Before, with completion at the final writes and `Tests.PTX95.startedPM`,
the family `fun o => Ax (PTX95 (prog lbAcq) O o) N` had one (scratch/s110/b/verify/R109-H1.lean). -/
theorem lbAcq_no_hangCert (O : SpaceObs (prog lbAcq)) {W : LawVocab}
    (C : PTXOptions → Contract (ptxSpace (prog lbAcq) O) W) (N : NumRules)
    (Sp : Spec (ptxSpace (prog lbAcq) O)) (PM : ProgressModel (ptxSpace (prog lbAcq) O))
    (c : HangCert (fun o => Ax (C o) N) Sp PM) : False :=
  lbAcq_not_replayed_dep c.X c.reached

/-- **`lbAcq` gives no hang certificate of hardware models at any top**, for every observer, family
of contracts, numeric rules, spec and progress model (`HangCert.reached_hw`,
`lbAcq_not_replayed_dep`). -/
theorem lbAcq_no_hangCert_hw (O : SpaceObs (prog lbAcq)) {W : LawVocab}
    (C : PTXOptions → Contract (ptxSpace (prog lbAcq) O) W) (N : NumRules)
    (Sp : Spec (ptxSpace (prog lbAcq) O)) (PM : ProgressModel (ptxSpace (prog lbAcq) O))
    (c : HangCert (fun o => Hw (C o) N) Sp PM) : False :=
  lbAcq_not_replayed_dep c.X c.reached_hw

/-- `lbAcq_no_hangCert` at the PTX 9.5 contracts: `lbAcq` hangs at no top
(`HangsAtTops`), for every observer, numeric rules, spec and progress model. -/
example (O : SpaceObs (prog lbAcq)) (N : NumRules) (Sp : Spec (ptxSpace (prog lbAcq) O))
    (PM : ProgressModel (ptxSpace (prog lbAcq) O)) :
    ¬ HangsAtTops (fun o => Ax (PTX95 (prog lbAcq) O o) N) Sp PM :=
  fun ⟨c⟩ => lbAcq_no_hangCert O _ N Sp PM c

/-- **The relaxed `lb` stays an execution of every PTX 9.5 raw model**, at every
option, numeric rules and launch, under `Tests.PTXOrder.cobs`: it satisfies the option's clauses
(`lb_allowed`), and `cobs` admits it, since every event is reached (`lb_reached`). -/
theorem lb_exec (o : PTXOptions) (N : NumRules) (L : Launch) :
    (⟨lb, rfl⟩ : (ptxSpace (prog lb) cobs).Exec L) ∈ (Ax (PTX95 (prog lb) cobs o) N).execs L :=
  (⟨lb_allowed o, lb_reached⟩ : _ ∧ _)

/-- `SpaceObs.card_le_countedSteps_of_replayed` at `lb`: `cobs` counts the four events of `lb`, at
every launch (`lb_reached`). -/
example (L : Launch) :
    ENat.card lb.E ≤ cobs.countedSteps (⟨lb, rfl⟩ : (ptxSpace (prog lb) cobs).Exec L) :=
  SpaceObs.card_le_countedSteps_of_replayed (O := cobs)
    (X := (⟨lb, rfl⟩ : (prog lb).Candidate L)) lb_reached

/-- **The hand-off's hang certificate is replayed at admission's relation** (`HangCert.reached`
at `Tests.Handoff.twoCta_hangs_across_clusters`): every event of its execution is
reached at `Cand.PreservedRfDep`. -/
theorem handoff_cert_reached_dep :
    ∀ e, Replay.Reached Handoff.twoCta_hangs_across_clusters.some.X.1.PreservedRfDep e :=
  Handoff.twoCta_hangs_across_clusters.some.reached

/-- **The hand-off's hang certificate is replayed** (bd1594a7's statement): every event of its
execution is reached at `Cand.PreservedRfBar`, as every candidate of `handoff` is
(`Tests.Handoff.exec_reached`). -/
theorem handoff_cert_reached :
    ∀ e, Replay.Reached Handoff.twoCta_hangs_across_clusters.some.X.1.PreservedRfBar e :=
  Handoff.exec_reached _

/-! ## Audit 109 H2: a barrier wait waits for every thread of its CTA -/

/-- The wait of the barrier 0 in phase 0, and then the exit, of the thread 0 of the CTA 0. -/
@[expose] def bw : Interleaving :=
  { n := 2, lab := fun i => if i = 0 then { exitLab 0 with kind := .barWait } else exitLab 0,
    dep := fun _ _ => False, sdep := fun _ _ => False }

/-- The wait of `bw`, as an event of its candidate. -/
abbrev bw0 : bw.toCand.E := (0 : Fin 2)

/-- The exit of `bw`, as an event of its candidate. -/
abbrev bw1 : bw.toCand.E := (1 : Fin 2)

/-- No event of `bw` is a barrier arrive. -/
theorem bw_not_arrive : ∀ a : Fin 2, (bw.lab a).kind ≠ .barArrive := by decide

/-- No event of `bw` is a write. -/
theorem bw_not_write : ∀ a : Fin 2, ¬ (bw.lab a).IsWrite := by
  unfold Label.IsWrite; decide

/-- `bw` is valid (`Interleaving.Valid`): it has no dependency and no arrive. -/
theorem bw_valid : bw.Valid :=
  ⟨fun _ _ h => h.elim, fun _ _ h => h.elim, fun a _ h => absurd h.1 (bw_not_arrive a)⟩

/-- `bw`'s candidate satisfies the clauses of every option (`tsc_ptx95`: it is valid and has no
write, so no data race). -/
theorem bw_allowed (o : PTXOptions) : bw.toCand.Allowed o :=
  tsc_ptx95 o bw_valid fun ⟨a, b, _, ⟨_, _, _, hw⟩, _⟩ => hw.elim (bw_not_write a) (bw_not_write b)

/-- **The exit of `bw` holds its wait** (`Cand.BarHold`): the thread of the wait has no arrive at
its barrier and phase, and the exit is that thread's. -/
theorem bw_hold : bw.toCand.BarHold bw1 bw0 :=
  ⟨rfl, bw0, ⟨⟨rfl, rfl⟩, rfl⟩, fun ⟨a, ha, _⟩ => bw_not_arrive a ha, .inl ⟨rfl, rfl⟩⟩

/-- The wait of `bw` precedes its exit along `Cand.PreservedRfBar`: PTX keeps program order at a
barrier event, which is no plain access. -/
theorem bw_po : bw.toCand.PreservedRfBar bw0 bw1 :=
  .inl ⟨⟨show (0 : Fin 2) < 1 by decide, rfl⟩, .inl (by unfold Label.Plain; decide)⟩

/-- `Cand.BarNeeds.wait` at `bw_hold`: the event that the exit of `bw` holds is a wait. -/
example : (bw.toCand.lab bw0).kind = .barWait :=
  Cand.BarNeeds.wait (e' := bw1) (Or.inr bw_hold)

/-- `Cand.BarNeeds.wait` at `Tests.PTX95.barCross_barSW_61`: the event 1 of `barCross`, with which
its arrive 6 synchronizes, is a wait. -/
example : (barCross.lab (1 : Fin 7)).kind = .barWait :=
  Cand.BarNeeds.wait (e' := (6 : Fin 7)) (Or.inl barCross_barSW_61)

/-- **Audit 109 H2's regression: no event of `bw` is reached**: its wait precedes its exit
(`bw_po`), which holds the wait (`bw_hold`). Before, the wait needed only the arrives that exist,
and both events were reached (scratch/s110/b/verify/R109-H2.lean). -/
theorem bw_not_reached (e : bw.toCand.E) : ¬ Replay.Reached bw.toCand.PreservedRfBar e := by
  have h0 : ¬ Replay.Reached bw.toCand.PreservedRfBar bw0 :=
    Replay.not_reached_of_cycle (.tail (.single bw_po) (.inr (.inr (.inl (.inr bw_hold)))))
  change Fin 2 at e
  fin_cases e
  · exact h0
  · exact fun h => h0 (h.of_rel bw_po)

/-- **Audit 109 H2's regression: the thread of `bw` is not done** in `ptxSpace`, at every launch:
no event is reached (`bw_not_reached`). Before, it was done (scratch/s110/b/verify/R109-H2.lean). -/
theorem bw_not_done (L : Launch) :
    ¬ (ptxSpace (prog bw.toCand) (obs _)).done
      (⟨bw.toCand, rfl⟩ : (ptxSpace (prog bw.toCand) (obs _)).Exec L) (0, 0, 0, 0) :=
  fun ⟨x, hx, _⟩ => bw_not_reached x hx

/-- `Interleaving.reached` does not apply to `bw`, though it is valid: the hold of its wait goes
backwards in the trace (`bw_hold`). -/
example : ¬ ∀ a b : Fin bw.n, bw.toCand.BarHold a b → a < b :=
  fun h => absurd (h bw1 bw0 bw_hold) (by decide)

/-- The label of an event of the kind `k` of the thread `t` of the CTA 0, at the barrier 0 in
phase 0. -/
@[expose] def barLab (k : Kind) (t : ℕ) : Label := { exitLab 0 with kind := k, thread := t }

/-- Two threads of the CTA 0 that both arrive at the barrier 0, wait and exit: the arrives (the
events 0 and 1), the waits (2 and 3) and the exits (4 and 5) of the threads 0 and 1. -/
@[expose] def bar2 : Interleaving :=
  { n := 6,
    lab := fun i => barLab (if i.val < 2 then .barArrive else if i.val < 4 then .barWait else .exit)
      (i.val % 2),
    dep := fun _ _ => False, sdep := fun _ _ => False }

/-- Each arrive of `bar2` precedes each of its waits. -/
theorem bar2_arrive_lt : ∀ a b : Fin 6, (bar2.lab a).kind = .barArrive →
    (bar2.lab b).kind = .barWait → a < b := by decide

/-- `bar2` is valid (`Interleaving.Valid`): it has no dependency, and its arrives precede its
waits. -/
theorem bar2_valid : bar2.Valid :=
  ⟨fun _ _ h => h.elim, fun _ _ h => h.elim, fun a b h => bar2_arrive_lt a b h.1 h.2.1⟩

/-- Every thread of `bar2` arrives at the barrier and phase of every event. -/
theorem bar2_arrived : ∀ x b : Fin 6, ∃ a : Fin 6, (bar2.lab a).kind = .barArrive ∧
    (bar2.lab a).tid = (bar2.lab x).tid ∧ (bar2.lab a).bar = (bar2.lab b).bar ∧
      (bar2.lab a).phase = (bar2.lab b).phase := by
  unfold Label.tid; decide

/-- **Every event of `bar2` is reached** (`Interleaving.reached`): it is valid, and no wait is held,
since both threads arrive (`bar2_arrived`). -/
theorem bar2_reached (e : Fin 6) : Replay.Reached bar2.toCand.PreservedRfBar e :=
  bar2.reached bar2_valid (fun _ b ⟨_, x, _, hu, _⟩ => (hu (bar2_arrived x b)).elim) e

/-- **A barrier with all its arrivals completes**: both threads of `bar2` are done
in `ptxSpace`, at every launch: each exit is reached (`bar2_reached`) and follows the thread's
other events in program order. -/
theorem bar2_done (L : Launch) (t : Fin 2) :
    (ptxSpace (prog bar2.toCand) (obs _)).done
      (⟨bar2.toCand, rfl⟩ : (ptxSpace (prog bar2.toCand) (obs _)).Exec L) (0, 0, 0, t.val) := by
  fin_cases t
  · refine ⟨(4 : Fin 6), bar2_reached _, rfl, rfl, fun e _ he => ?_⟩
    change Fin 6 at e
    change (bar2.lab e).tid = (0, 0, 0, 0) at he
    fin_cases e <;>
      first | exact .inl rfl | exact .inr ⟨by decide, rfl⟩ | exact absurd he (by decide)
  · refine ⟨(5 : Fin 6), bar2_reached _, rfl, rfl, fun e _ he => ?_⟩
    change Fin 6 at e
    change (bar2.lab e).tid = (0, 0, 0, 1) at he
    fin_cases e <;>
      first | exact .inl rfl | exact .inr ⟨by decide, rfl⟩ | exact absurd he (by decide)

/-- `Cand.arrive_or_exit_of_reached` at `bar2`'s wait 2 and its thread 1: that thread arrives. -/
example : (∃ a, (bar2.toCand.lab a).kind = .barArrive ∧
      (bar2.toCand.lab a).tid = (bar2.toCand.lab (1 : Fin 6)).tid ∧
      (bar2.toCand.lab a).bar = (bar2.toCand.lab (2 : Fin 6)).bar ∧
      (bar2.toCand.lab a).phase = (bar2.toCand.lab (2 : Fin 6)).phase) ∨
    ∃ y, (bar2.toCand.lab y).kind = .exit ∧
      (bar2.toCand.lab y).tid = (bar2.toCand.lab (1 : Fin 6)).tid ∧
      Replay.Reached bar2.toCand.PreservedRfBar y :=
  Cand.arrive_or_exit_of_reached (X := bar2.toCand) (e := (2 : Fin 6)) (x := (1 : Fin 6)) rfl
    ⟨⟨rfl, rfl⟩, rfl⟩ (bar2_reached 2)

/-- The thread 1 of the CTA 0 exits (the event 0) before the thread 0 arrives at the barrier 0
(1), waits (2) and exits (3). -/
@[expose] def ex1 : Interleaving :=
  { n := 4,
    lab := fun i => if i = 0 then barLab .exit 1 else
      barLab (if i = 1 then .barArrive else if i = 2 then .barWait else .exit) 0,
    dep := fun _ _ => False, sdep := fun _ _ => False }

/-- Each arrive of `ex1` precedes each of its waits. -/
theorem ex1_arrive_lt : ∀ a b : Fin 4, (ex1.lab a).kind = .barArrive →
    (ex1.lab b).kind = .barWait → a < b := by decide

/-- Each hold of a wait of `ex1` (`Cand.BarHold`) goes forwards: the one thread that does not
arrive, the thread 1, exits first. -/
theorem ex1_hold_lt : ∀ a b : Fin 4, ex1.toCand.BarHold a b → a < b := by
  intro a b ⟨hw, x, _, hu, h⟩
  change Fin 4 at x
  fin_cases b <;> try exact absurd hw (by decide)
  fin_cases x
  · rcases h with ⟨ha, ht⟩ | ⟨-, hy⟩
    · fin_cases a <;> first | decide | exact absurd ha (by decide) | exact absurd ht (by decide)
    · exact absurd (by decide) (hy (0 : Fin 4) rfl)
  all_goals exact (hu ⟨(1 : Fin 4), by decide⟩).elim

/-- **Every event of `ex1` is reached** (`Interleaving.reached`): it is valid, and the exit of the
thread 1, which never arrives, precedes the wait it holds (`ex1_hold_lt`). -/
theorem ex1_reached (e : Fin 4) : Replay.Reached ex1.toCand.PreservedRfBar e :=
  ex1.reached ⟨fun _ _ h => h.elim, fun _ _ h => h.elim, fun a b h => ex1_arrive_lt a b h.1 h.2.1⟩
    ex1_hold_lt e

/-- `Cand.arrive_or_exit_of_reached` at `ex1`'s wait 2 and its thread 1: that thread has no
arrive, so its exit is reached. -/
example : ∃ y, (ex1.toCand.lab y).kind = .exit ∧
    (ex1.toCand.lab y).tid = (ex1.toCand.lab (0 : Fin 4)).tid ∧
      Replay.Reached ex1.toCand.PreservedRfBar y :=
  (Cand.arrive_or_exit_of_reached (X := ex1.toCand) (e := (2 : Fin 4)) (x := (0 : Fin 4)) rfl
    ⟨⟨rfl, rfl⟩, rfl⟩ (ex1_reached 2)).resolve_left
    fun ⟨a, ha, ht, _⟩ => absurd ht (by revert ha; revert a; unfold Label.tid; decide)

/-- One wait of the barrier 0 by the thread 0 of the CTA 0, with no arrive and no exit. -/
@[expose] def wOnly : Interleaving :=
  { n := 1, lab := fun _ => barLab .barWait 0, dep := fun _ _ => False, sdep := fun _ _ => False }

/-- **`wOnly`'s wait is not reached** (`Cand.arrive_or_exit_of_reached`): its thread neither
arrives nor exits. -/
theorem wOnly_not_reached : ¬ Replay.Reached wOnly.toCand.PreservedRfBar (0 : Fin 1) := fun h =>
  (Cand.arrive_or_exit_of_reached (X := wOnly.toCand) (e := (0 : Fin 1)) (x := (0 : Fin 1)) rfl
    ⟨⟨rfl, rfl⟩, rfl⟩ h).elim (fun ⟨a, ha, _⟩ => by revert ha; revert a; decide)
    fun ⟨y, hy, _⟩ => by
      change Fin 1 at y
      fin_cases y
      exact absurd hy (by decide)

/-! ## Audit 109 M1: a dependency is a prerequisite in or out of program order -/

/-- A relaxed read of the byte 0 by the thread `t` of the CTA `t`. -/
@[expose] def rd (t : ℕ) : Label := { wr .relaxed t 0 1 with kind := .read }

/-- Two reads of the threads 0 and 1, the second depending syntactically on the first. -/
@[expose] def dr : Interleaving :=
  { n := 2, lab := fun i => rd i.val, dep := fun a b => a = 0 ∧ b = 1, sdep := fun _ _ => False }

/-- Two reads of the threads 0 and 1, the second depending semantically on the first. -/
@[expose] def sr : Interleaving :=
  { n := 2, lab := fun i => rd i.val, dep := fun _ _ => False, sdep := fun a b => a = 0 ∧ b = 1 }

/-- No event of `dr` or `sr` is a barrier wait. -/
theorem rd_not_wait : ∀ a : Fin 2, (rd a.val).kind ≠ .barWait := by decide

/-- **Audit 109 M1's regression: the singleton of `dr`'s second read is no cut** (`PTX.Cut`):
every cut that holds it holds the read it depends on (`Cut.mem_of_dep`). Before, the dependency
counted only inside program order, and it was a cut (scratch/s110/b/verify/R109-M1.lean). -/
theorem dr_singleton_not_cut : ¬ ∃ c : Cut dr.toCand, c.1.1 = {(1 : Fin 2)} := fun ⟨c, hc⟩ => by
  have h := c.mem_of_dep (a := (0 : Fin 2)) (b := (1 : Fin 2)) (.inl ⟨rfl, rfl⟩)
    (by rw [hc]; exact Set.mem_singleton _)
  rw [hc] at h
  exact absurd (show (0 : Fin 2) = 1 from h) (by decide)

/-- **The singleton of `sr`'s second read is no cut** (`PTX.Cut`): every cut that holds it holds the
read it depends on (`Cut.mem_of_dep`). -/
theorem sr_singleton_not_cut : ¬ ∃ c : Cut sr.toCand, c.1.1 = {(1 : Fin 2)} := fun ⟨c, hc⟩ => by
  have h := c.mem_of_dep (a := (0 : Fin 2)) (b := (1 : Fin 2)) (.inr ⟨rfl, rfl⟩)
    (by rw [hc]; exact Set.mem_singleton _)
  rw [hc] at h
  exact absurd (show (0 : Fin 2) = 1 from h) (by decide)

/-- Every event of `dr` is reached (`Interleaving.reached`): it is valid, its dependency going
forwards, and it has no wait. -/
example (e : Fin 2) : Replay.Reached dr.toCand.PreservedRfBar e :=
  dr.reached ⟨fun a b ⟨h1, h2⟩ => by subst h1; subst h2; decide, fun _ _ h => h.elim,
    fun _ b h => absurd h.2.1 (rd_not_wait b)⟩ (fun _ b h => absurd h.1 (rd_not_wait b)) e

/-! ## Audit 109 M3: round 108's replay relation, `Cand.PoRf` -/

/-- Two reads of the threads 0 and 1, the first depending on the second: not valid, since the
dependency goes backwards in the trace. -/
@[expose] def back : Interleaving :=
  { n := 2, lab := fun i => rd i.val, dep := fun a b => a = 1 ∧ b = 0, sdep := fun _ _ => False }

/-- `back` is not valid (`Interleaving.Valid`). -/
theorem back_not_valid : ¬ back.Valid :=
  fun h => absurd (h.1 (1 : Fin 2) (0 : Fin 2) ⟨rfl, rfl⟩) (by decide)

/-- **At the old relation every event of `bw` is reached, and at the new one none**: `Interleaving.reached_poRf` and `bw_not_reached`. -/
theorem bw_poRf (e : bw.toCand.E) :
    Replay.Reached bw.toCand.PoRf e ∧ ¬ Replay.Reached bw.toCand.PreservedRfBar e :=
  ⟨bw.reached_poRf e, bw_not_reached e⟩

/-- `Interleaving.reached_poRf` at `back`, which is not valid (`back_not_valid`). -/
theorem back_reached_poRf (e : Fin 2) : Replay.Reached back.toCand.PoRf e :=
  back.reached_poRf e

/-- `Cand.PoRf.exists_numbering` at the cut of `bw`'s old relation that holds both events: they
are numbered along program order and reads-from. -/
example : ∃ t : bw.toCand.E → ℕ, ∀ e₁ e₂, bw.toCand.PoRf e₁ e₂ → t e₁ < t e₂ :=
  let ⟨_, hs, hu⟩ := Replay.exists_isCut_of_reached (Set.toFinite Set.univ)
    fun e _ => (bw_poRf e).1
  let ⟨t, ht⟩ := Cand.PoRf.exists_numbering hs
  ⟨t, fun a b h => ht a b h (hu (Set.mem_univ b))⟩

/-- `Cand.PoRf.exists_numbering` at the cut of `back`'s old relation that holds both events. -/
example : ∃ t : back.toCand.E → ℕ, ∀ e₁ e₂, back.toCand.PoRf e₁ e₂ → t e₁ < t e₂ :=
  let ⟨_, hs, hu⟩ := Replay.exists_isCut_of_reached (Set.toFinite Set.univ)
    fun e _ => back_reached_poRf e
  let ⟨t, ht⟩ := Cand.PoRf.exists_numbering hs
  ⟨t, fun a b h => ht a b h (hu (Set.mem_univ b))⟩

/-- At the old relation no event of `lb` is reached (`Tests.PTXOrder.lb_not_reached_po_rf`, whose
relation is `lb.PoRf`), and at the new one every event is (`lb_reached`). -/
example (e : Fin 4) : ¬ Replay.Reached lb.PoRf e ∧ Replay.Reached lb.PreservedRfBar e :=
  ⟨lb_not_reached_po_rf e, lb_reached e⟩

/-! ## B160: the counted steps bound the reached events -/

/-- One thread: the wait of the barrier 0 (the event 0), its arrive (the event 1), then fences. -/
@[expose] def stall : Cand where
  E := ℕ
  lab n := barLab (if n = 0 then .barWait else if n = 1 then .barArrive else .fence) 0
  po a b := a < b
  rf _ _ _ := False
  co _ _ := False
  sc _ _ := False
  dep _ _ := False
  sdep _ _ := False

/-- **No event of `stall` is reached**: its wait precedes its arrive in program order (PTX keeps it
at a barrier event), and the arrive synchronizes with the wait (`Cand.BarSW`), and every other
event follows the wait in program order. -/
theorem stall_not_reached (n : ℕ) : ¬ Replay.Reached stall.PreservedRfBar n := by
  have h0 : ¬ Replay.Reached stall.PreservedRfBar (0 : ℕ) :=
    Replay.not_reached_of_cycle (.tail (.single (b := (1 : ℕ))
      (.inl ⟨Nat.zero_lt_one, .inl (by unfold Label.Plain; decide)⟩))
      (.inr (.inr (.inl (.inl ⟨by decide, by decide, rfl, rfl, ⟨rfl, rfl⟩, rfl⟩)))))
  rcases Nat.eq_zero_or_pos n with rfl | hn
  · exact h0
  · exact fun h => h0 (h.of_rel (e₁ := (0 : ℕ)) (.inl ⟨hn, .inl (by unfold Label.Plain; decide)⟩))

/-- No execution of `prog stall` is replayed, under every observer and at every launch: no event of
its candidate `stall` is reached (`stall_not_reached`). -/
theorem stall_not_replayed {O : SpaceObs (prog stall)} {L : Launch}
    (X : (ptxSpace (prog stall) O).Exec L) : ¬ ∀ e, Replay.Reached X.1.PreservedRfBar e := by
  obtain ⟨_, rfl⟩ := X
  exact fun h => stall_not_reached 0 (h (0 : ℕ))

/-- **Every event of `stall` is reached at `Cand.PreservedRfDep`**: its program
order goes forward in `ℕ`, and its only backward wait is the barrier's. -/
theorem stall_reached_dep (n : ℕ) : Replay.Reached stall.PreservedRfDep n :=
  Replay.reached_of_time id (fun _ _ h => by
    rcases h with h | ⟨_, h⟩ | h | h
    · exact h.1
    · exact h.elim
    · exact h.elim
    · exact h.elim) (fun n => Set.finite_le_nat n) n

/-- `ptxSpace_reached_of_admissible` at `stall`: an admitted execution of `prog stall` is reached
at `Cand.PreservedRfDep` (as `stall_reached_dep` says of every event), though no event is at
`Cand.PreservedRfBar` (`stall_not_replayed`); before audit 110 H2 no observer admitted it. -/
example (O : SpaceObs (prog stall)) {L : Launch} (N : NumRules)
    (X : (ptxSpace (prog stall) O).Exec L) (h : (ptxSpace (prog stall) O).admissible N X) :
    (∀ e, Replay.Reached X.1.PreservedRfDep e) ∧ ¬ ∀ e, Replay.Reached X.1.PreservedRfBar e :=
  ⟨ptxSpace_reached_of_admissible h, stall_not_replayed X⟩

/-- `HangCert.reached_hw` at `stall`: the execution of a hang certificate of hardware models of
`prog stall` is reached at `Cand.PreservedRfDep` and not at `Cand.PreservedRfBar`, for every
observer, family of contracts, numeric rules, spec and progress model; before audit 110 H2 there
was no such certificate. -/
example (O : SpaceObs (prog stall)) {W : LawVocab}
    (C : PTXOptions → Contract (ptxSpace (prog stall) O) W) (N : NumRules)
    (Sp : Spec (ptxSpace (prog stall) O)) (PM : ProgressModel (ptxSpace (prog stall) O))
    (c : HangCert (fun o => Hw (C o) N) Sp PM) :
    (∀ e, Replay.Reached c.X.1.PreservedRfDep e) ∧ ¬ ∀ e, Replay.Reached c.X.1.PreservedRfBar e :=
  ⟨c.reached_hw, stall_not_replayed c.X⟩

/-- `Tests.PTX95.obs` counting no step: the counted steps of `stall`, none of whose events is
reached. -/
@[expose] def stallObs : SpaceObs (prog stall) :=
  { obs (prog stall) with
    countedSteps := fun _ => 0
    card_le_countedSteps := fun X => by
      obtain ⟨_, rfl⟩ := X
      exact ((ENat.card_eq_zero_iff_empty _).2 ⟨fun ⟨e, he⟩ => stall_not_reached e he⟩).le }

/-- **B160's regression: `stallObs` counts `0` steps of `stall`**, at every launch, though `stall`
has infinitely many events. Before, every observer counted `⊤` (scratch/s110/b/verify/B160.lean). -/
theorem stallObs_counted (L : Launch) :
    stallObs.countedSteps (⟨stall, rfl⟩ : (prog stall).Candidate L) = 0 :=
  rfl

/-- **`stallObs` does not count every event** (`SpaceObs.RawCounted`): an observer that does
charges `⊤` to the infinite `stall` (`SpaceObs.RawCounted.countedSteps_eq_top`). -/
theorem stallObs_not_rawCounted : ¬ stallObs.RawCounted := fun h =>
  absurd (h.countedSteps_eq_top (⟨stall, rfl⟩ : (prog stall).Candidate Handoff.twoL)
    (inferInstanceAs (Infinite ℕ))) ENat.zero_ne_top

/-- `Tests.PTX95.obs` counts every event (`SpaceObs.RawCounted`), for every program: it counts `⊤`
steps. -/
theorem obs_rawCounted (P : Prog) : (obs P).RawCounted :=
  fun _ => le_top

/-- `SpaceObs.RawCounted.countedSteps_eq_top` at `obs_rawCounted` and `Tests.PTX95.allExits`,
which has infinitely many exits, at every launch. -/
example (L : Launch) :
    (obs (prog allExits)).countedSteps (⟨allExits, rfl⟩ : (prog allExits).Candidate L) = ⊤ :=
  (@obs_rawCounted _).countedSteps_eq_top _ (inferInstanceAs (Infinite ℕ))

/-- **Every observer of the hand-off counts every event** (`SpaceObs.rawCounted_of_reached`): every
event of every candidate of `Tests.Handoff.handoff` is reached (`Tests.Handoff.exec_reached`). -/
theorem handoff_rawCounted (O : SpaceObs Handoff.handoff) : O.RawCounted :=
  SpaceObs.rawCounted_of_reached Handoff.exec_reached

/-- **Every observer of `prog lb` counts every event** (`SpaceObs.rawCounted_of_reached`): its one
candidate is `lb`, every event of which is reached (`lb_reached`). -/
theorem lb_rawCounted (O : SpaceObs (prog lb)) : O.RawCounted :=
  SpaceObs.rawCounted_of_reached fun X => by
    obtain ⟨_, rfl⟩ := X
    exact lb_reached

/-- `SpaceObs.RawCounted.countedSteps_eq_top` at `handoff_rawCounted` and the hand-off's spinning
witness, which has infinitely many loads: `Tests.Handoff.obs` counts it `⊤` steps. -/
example : Handoff.obs.countedSteps (Handoff.starveX Handoff.twoL) = ⊤ :=
  (@handoff_rawCounted Handoff.obs).countedSteps_eq_top _ (inferInstanceAs (Infinite (Fin 0 ⊕ ℕ)))

/-- `SpaceObs.card_le_countedSteps_of_replayed` at the hand-off's spinning witness, every event of
which is reached (`Tests.Handoff.exec_reached`). -/
example :
    ENat.card (Handoff.starveX Handoff.twoL).1.E ≤
      Handoff.obs.countedSteps (Handoff.starveX Handoff.twoL) :=
  SpaceObs.card_le_countedSteps_of_replayed (O := Handoff.obs)
    (X := Handoff.starveX Handoff.twoL) (Handoff.exec_reached _)

end GPUCore.Tests.PTXReplay
