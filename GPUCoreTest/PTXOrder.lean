module

public import GPUCoreTest.PTX95
public import GPUCoreTest.Handoff

/-!
# Program order and cuts of PTX candidates

Tests of `PTX.Cand.PoOrder`, the clause of `PTX.Cand.WellFormed` that makes a candidate's program
order a strict order with finitely many predecessors of each event that compares any two events of
one thread, and of `PTX.Cut`, the prefixes of `ptxSpace`, and `Replay.Reached` at
`PTX.Cand.PreservedRfBar` (the preserved program order, reads-from and barrier synchronization),
the events that a cut holds; each general theorem at two instances.

* Audit 106 H3: `twoWay`, the exit and a weak fence of one thread, each before the other in
  program order, satisfies no option's clauses (`twoWay_not_allowed`). Before, `allowed_of_quiet`
  gave it every option, and its thread was done with a program-order successor of its exit
  (scratch/s107/b/verify/R106-H3.lean). `ptxSpace_done_exit_last` and `ptxSpace_done_not_infinite`
  at `fenceExit` (a fence and then the exit of one thread) and `twoExits` (the exits of two
  threads).
* Audit 106 H4: in `hand L 1 (.exits 0)` every cut that holds thread `1`'s load holds thread `0`'s
  store (`load_cut_holds_store`, by `Cut.mem_of_rf`), so thread `1`'s load and exit are no cut
  (`thread1_not_cut`), and no device thread steps after the cut of all events
  (`exits_allCut_not_after`, by `ptxSpace_not_deviceStepAfter`). Before, thread `1`'s two events
  were a prefix of `ptxSpace` and the consumed store a device step after it
  (scratch/s107/b/verify/R106-H4.lean).
* Audit 107 H1 and audit 108 H2: `lb`, the load-buffering candidate whose four events form a
  cycle of program order and reads-from (`lb_cycle_po_rf`), satisfies every option's clauses
  (`lb_allowed`). Round 108 replayed along all of program order and reads-from, so no event of `lb`
  was reached, no thread started, and an observer completing at the two final stores gave a hang
  certificate at every top (B156). `lb`'s program-order edges join plain relaxed
  accesses to two bytes with no dependency, which PTX does not preserve (`lb_not_preserved`), so
  every event is reached (`lb_reached`), the set of all of them is a cut (`lb_univ_cut`), both
  threads start (`lb_started`), and that observer sees `lb` complete, so it gives no hang
  certificate (`lb_no_hangCert`). The counterexample stays as a fixture: along program order and
  reads-from no event of `lb` is reached (`lb_not_reached_po_rf`).
* Audit 107 M1: `PoOrder` compares any two events of one thread, so `unorderedFences` (two
  fences of one thread with no program order, `Tests.PTX95.unorderedFences_not_allowed`) satisfies
  no option's clauses (scratch/s108/b/verify/R107-M1.lean).
* Audit 108 M4: `ptxSpace_done_exit_last_of_thread_reached` gives round 107's conclusion of
  `ptxSpace_done_exit_last` for a done thread all of whose events are reached.
-/

public section

namespace GPUCore.Tests.PTXOrder

open PTX GPUCore.Tests.PTX95

/-! ## Program order is a strict order -/

/-- Audit 106 H3's candidate: the exit (the event 0) and a weak fence (the event 1) of the thread
0 of the CTA 0, each before the other in program order, with no other relation. -/
abbrev twoWay : Cand where
  E := Fin 2
  lab i := { exitLab 0 with kind := if i = 0 then .exit else .fence }
  po a b := a ≠ b
  rf _ _ _ := False
  co _ _ := False
  sc _ _ := False
  dep _ _ := False
  sdep _ _ := False

/-- **Audit 106 H3's regression: `twoWay` satisfies no option's clauses** (`Cand.Allowed`): a
transitive program order would relate the exit to itself through the fence (`Cand.PoOrder`).
Before, `allowed_of_quiet` gave every option, and the thread was done (the fence precedes the
exit) with the fence after its exit. -/
theorem twoWay_not_allowed (o : PTXOptions) : ¬ twoWay.Allowed o := fun h =>
  h.1.poOrder.1 (0 : Fin 2) (h.1.poOrder.2.1 _ (1 : Fin 2) _ (show (0 : Fin 2) ≠ 1 by decide)
    (show (1 : Fin 2) ≠ 0 by decide))

/-- A weak fence (the event 0) and then the exit (the event 1) of the thread 0 of the CTA 0, in
program order, with no other relation. -/
abbrev fenceExit : Cand where
  E := Fin 2
  lab i := { exitLab 0 with kind := if i = 0 then .fence else .exit }
  po a b := a < b
  rf _ _ _ := False
  co _ _ := False
  sc _ _ := False
  dep _ _ := False
  sdep _ _ := False

/-- The exits of the thread 0 of the CTA 1 (the event 0) and of the thread 0 of the CTA 0 (the
event 1), with no program order or other relation. -/
abbrev twoExits : Cand where
  E := Fin 2
  lab i := exitLab (if i = 0 then 1 else 0)
  po _ _ := False
  rf _ _ _ := False
  co _ _ := False
  sc _ _ := False
  dep _ _ := False
  sdep _ _ := False

/-- `fenceExit` is well formed (`Cand.WellFormed`): its one relation is the order of `Fin 2`
within one thread. -/
theorem fenceExit_wf : fenceExit.WellFormed :=
  ⟨fun _ _ _ h => h.elim, fun _ _ _ _ h => h.elim, fun _ _ h => h.elim, fun _ _ h => h.elim,
    fun _ _ _ => rfl, fun a h => lt_irrefl a h, fun _ _ _ h h' => lt_trans h h',
    fun _ => Set.toFinite _, fun a b _ => (lt_trichotomy a b).elim (fun h => .inr (.inl h))
      fun h => h.elim .inl fun h => .inr (.inr h)⟩

/-- `twoExits` is well formed (`Cand.WellFormed`): it has no relation, and its two events are of
two threads (`Cand.poOrder_of_empty`). -/
theorem twoExits_wf : twoExits.WellFormed :=
  ⟨fun _ _ _ h => h.elim, fun _ _ _ _ h => h.elim, fun _ _ h => h.elim, fun _ _ h => h.elim,
    fun _ _ h => h.elim, Cand.poOrder_of_empty (fun _ _ h => h)
      (by unfold Label.SameThread Label.tid; decide)⟩

/-- No event of `fenceExit` is a barrier wait: they are a fence and an exit. -/
theorem fenceExit_not_barWait : ∀ e : Fin 2, (fenceExit.lab e).kind ≠ .barWait := by decide

/-- No event of `twoExits` is a barrier wait: both are exits. -/
theorem twoExits_not_barWait : ∀ e : Fin 2, (twoExits.lab e).kind ≠ .barWait := by decide

/-- No event of `fenceExit` is a barrier arrive: they are a fence and an exit. Round 109's
statement (2ec35787), deleted in round 110 for `fenceExit_not_barWait` and restored at audit 110
M4. -/
theorem fenceExit_not_barArrive : ∀ e : Fin 2, (fenceExit.lab e).kind ≠ .barArrive := by decide

/-- No event of `twoExits` is a barrier arrive: both are exits. Round 109's statement (2ec35787),
deleted in round 110 for `twoExits_not_barWait` and restored at audit 110 M4. -/
theorem twoExits_not_barArrive : ∀ e : Fin 2, (twoExits.lab e).kind ≠ .barArrive := by decide

/-- Every event of `fenceExit` is reached (`Replay.Reached` at `Cand.PreservedRfBar`, by
`PTX.Cand.reached_of_order` along the order of `Fin 2`: it has no reads-from, barrier wait or
dependency). -/
theorem fenceExit_reached (e : Fin 2) : Replay.Reached fenceExit.PreservedRfBar e :=
  fenceExit.reached_of_order (fun e => e.val) (fun _ _ h => h) (fun _ _ _ h => h.elim)
    (fun _ b h => absurd h.wait (fenceExit_not_barWait b))
    (fun _ _ h => h.elim False.elim False.elim)
    (fun _ => Set.toFinite _) e

/-- Every event of `twoExits` is reached (`Replay.Reached` at `Cand.PreservedRfBar`, by
`PTX.Cand.reached_of_order` at a constant time: it has no program order, reads-from, barrier wait
or dependency). -/
theorem twoExits_reached (e : Fin 2) : Replay.Reached twoExits.PreservedRfBar e :=
  twoExits.reached_of_order (fun _ => 0) (fun _ _ h => h.elim) (fun _ _ _ h => h.elim)
    (fun _ b h => absurd h.wait (twoExits_not_barWait b))
    (fun _ _ h => h.elim False.elim False.elim)
    (fun _ => Set.toFinite _) e

/-- The thread 0 of the CTA 0 is done in `fenceExit`, at every launch: its fence precedes its
exit (`ptxSpace_done_iff_of_reached`, every event being reached). -/
theorem fenceExit_done (L : Launch) : (ptxSpace (prog fenceExit) (obs _)).done
    (⟨fenceExit, rfl⟩ : (ptxSpace (prog fenceExit) (obs _)).Exec L) (0, 0, 0, 0) :=
  (ptxSpace_done_iff_of_reached fenceExit_reached _).2
    ⟨(1 : Fin 2), rfl, rfl, fun e _ => (by decide : ∀ e : Fin 2, e = 1 ∨ e < 1) e⟩

/-- The thread 0 of the CTA 0 is done in `twoExits`, at every launch: its one event is its exit
(`ptxSpace_done_iff_of_reached`). -/
theorem twoExits_done (L : Launch) : (ptxSpace (prog twoExits) (obs _)).done
    (⟨twoExits, rfl⟩ : (ptxSpace (prog twoExits) (obs _)).Exec L) (0, 0, 0, 0) :=
  (ptxSpace_done_iff_of_reached twoExits_reached _).2 ⟨(1 : Fin 2), rfl, rfl, fun e he =>
    .inl ((by decide : ∀ e : Fin 2, (twoExits.lab e).tid = (0, 0, 0, 0) → e = 1) e he)⟩

/-- `ptxSpace_done_exit_last` at `fenceExit`: the exit of its done thread is reached and precedes
none of the thread's reached events. -/
example (L : Launch) : ∃ x, Replay.Reached fenceExit.PreservedRfBar x ∧
    (fenceExit.lab x).tid = (0, 0, 0, 0) ∧ (fenceExit.lab x).kind = .exit ∧
      ∀ e, Replay.Reached fenceExit.PreservedRfBar e → (fenceExit.lab e).tid = (0, 0, 0, 0) →
        ¬ fenceExit.po x e :=
  ptxSpace_done_exit_last
    (X := (⟨fenceExit, rfl⟩ : (ptxSpace (prog fenceExit) (obs _)).Exec L)) fenceExit_wf
    (fenceExit_done L)

/-- `ptxSpace_done_exit_last` at `twoExits`. -/
example (L : Launch) : ∃ x, Replay.Reached twoExits.PreservedRfBar x ∧
    (twoExits.lab x).tid = (0, 0, 0, 0) ∧ (twoExits.lab x).kind = .exit ∧
      ∀ e, Replay.Reached twoExits.PreservedRfBar e → (twoExits.lab e).tid = (0, 0, 0, 0) →
        ¬ twoExits.po x e :=
  ptxSpace_done_exit_last
    (X := (⟨twoExits, rfl⟩ : (ptxSpace (prog twoExits) (obs _)).Exec L)) twoExits_wf
    (twoExits_done L)

/-- `ptxSpace_done_exit_last_of_thread_reached` at `fenceExit`: the events of its done thread are
reached, so its exit precedes none of the thread's events. -/
example (L : Launch) : ∃ x, (fenceExit.lab x).tid = (0, 0, 0, 0) ∧
    (fenceExit.lab x).kind = .exit ∧
      ∀ e, (fenceExit.lab e).tid = (0, 0, 0, 0) → ¬ fenceExit.po x e :=
  ptxSpace_done_exit_last_of_thread_reached
    (X := (⟨fenceExit, rfl⟩ : (ptxSpace (prog fenceExit) (obs _)).Exec L)) fenceExit_wf
    (fun e _ => fenceExit_reached e) (fenceExit_done L)

/-- `ptxSpace_done_exit_last_of_thread_reached` at `twoExits` and its thread 0 of the CTA 0. -/
example (L : Launch) : ∃ x, (twoExits.lab x).tid = (0, 0, 0, 0) ∧
    (twoExits.lab x).kind = .exit ∧ ∀ e, (twoExits.lab e).tid = (0, 0, 0, 0) → ¬ twoExits.po x e :=
  ptxSpace_done_exit_last_of_thread_reached
    (X := (⟨twoExits, rfl⟩ : (ptxSpace (prog twoExits) (obs _)).Exec L)) twoExits_wf
    (fun e _ => twoExits_reached e) (twoExits_done L)

/-- `ptxSpace_done_exit_last_of_reached` at `fenceExit`: every event is reached, so the exit of its
done thread precedes none of the thread's events. -/
example (L : Launch) : ∃ x, (fenceExit.lab x).tid = (0, 0, 0, 0) ∧
    (fenceExit.lab x).kind = .exit ∧
      ∀ e, (fenceExit.lab e).tid = (0, 0, 0, 0) → ¬ fenceExit.po x e :=
  ptxSpace_done_exit_last_of_reached
    (X := (⟨fenceExit, rfl⟩ : (ptxSpace (prog fenceExit) (obs _)).Exec L)) fenceExit_wf
    fenceExit_reached (fenceExit_done L)

/-- `ptxSpace_done_exit_last_of_reached` at `twoExits`. -/
example (L : Launch) : ∃ x, (twoExits.lab x).tid = (0, 0, 0, 0) ∧
    (twoExits.lab x).kind = .exit ∧ ∀ e, (twoExits.lab e).tid = (0, 0, 0, 0) → ¬ twoExits.po x e :=
  ptxSpace_done_exit_last_of_reached
    (X := (⟨twoExits, rfl⟩ : (ptxSpace (prog twoExits) (obs _)).Exec L)) twoExits_wf
    twoExits_reached (twoExits_done L)

/-- `ptxSpace_done_not_infinite` at `fenceExit`: its done thread is not infinite. -/
example (L : Launch) : ¬ (ptxSpace (prog fenceExit) (obs _)).infinite
    (⟨fenceExit, rfl⟩ : (ptxSpace (prog fenceExit) (obs _)).Exec L) (0, 0, 0, 0) :=
  ptxSpace_done_not_infinite fenceExit_wf (fenceExit_done L)

/-- `ptxSpace_done_not_infinite` at `twoExits`. -/
example (L : Launch) : ¬ (ptxSpace (prog twoExits) (obs _)).infinite
    (⟨twoExits, rfl⟩ : (ptxSpace (prog twoExits) (obs _)).Exec L) (0, 0, 0, 0) :=
  ptxSpace_done_not_infinite twoExits_wf (twoExits_done L)

/-- `Cand.PoOrder.acyclic` at `fenceExit` and its event 0. -/
example : ¬ Relation.TransGen fenceExit.po (0 : Fin 2) (0 : Fin 2) :=
  fenceExit_wf.poOrder.acyclic _

/-- `Cand.PoOrder.acyclic` at the hand-off candidate `hand L 0 .spin` and the load 0. -/
example (L : Launch) :
    ¬ Relation.TransGen (Handoff.hand L 0 .spin).po (Sum.inr (0 : ℕ)) (Sum.inr (0 : ℕ)) :=
  (Handoff.hand_poOrder L 0 .spin).acyclic _

/-- `Cand.PoOrder.of_transGen` at `fenceExit`: a path of its program order from the fence to the
exit is one edge. -/
example (h : Relation.TransGen fenceExit.po (0 : Fin 2) (1 : Fin 2)) :
    fenceExit.po (0 : Fin 2) (1 : Fin 2) :=
  fenceExit_wf.poOrder.of_transGen h

/-- `Cand.PoOrder.of_transGen` at the hand-off candidate `hand L 0 .spin`: a path of its program
order between two of its events is one edge. -/
example (L : Launch) {a b : (Handoff.hand L 0 .spin).E}
    (h : Relation.TransGen (Handoff.hand L 0 .spin).po a b) : (Handoff.hand L 0 .spin).po a b :=
  (Handoff.hand_poOrder L 0 .spin).of_transGen h

/-- `Cand.poOrder_of_empty` at `Handoff.hand L 0 .none`, the candidate with no event. -/
example (L : Launch) : (Handoff.hand L 0 .none).PoOrder :=
  Cand.poOrder_of_empty (fun a => by rcases a with i | j; exacts [i.elim0, (j : Empty).elim])
    fun a => by rcases a with i | j; exacts [i.elim0, (j : Empty).elim]

/-- `Cand.PoOrder.exists_rank` at `fenceExit`: a rank that program order increases and that tells
apart the events of one thread. -/
example : ∃ t : Fin 2 → ℕ, (∀ a b, fenceExit.po a b → t a < t b) ∧
    ∀ a b, (fenceExit.lab a).SameThread (fenceExit.lab b) → t a = t b → a = b :=
  fenceExit_wf.poOrder.exists_rank

/-- `Cand.PoOrder.exists_rank` at the hand-off candidate `hand L 2 .spin`. -/
example (L : Launch) : ∃ t : (Handoff.hand L 2 .spin).E → ℕ,
    (∀ a b, (Handoff.hand L 2 .spin).po a b → t a < t b) ∧
      ∀ a b, ((Handoff.hand L 2 .spin).lab a).SameThread ((Handoff.hand L 2 .spin).lab b) →
        t a = t b → a = b :=
  (Handoff.hand_poOrder L 2 .spin).exists_rank

/-! ## Cuts -/

/-- The empty cut of a candidate. -/
def emptyCut (X : Cand) : Cut X :=
  ⟨⟨∅, Set.finite_empty, fun _ _ _ h => (h : False).elim⟩, fun _ h => (h : False).elim⟩

/-- The cut of all the events of `hand L m (.exits k)`. -/
def allCut (L : Launch) (m k : ℕ) : Cut (Handoff.hand L m (.exits k)) :=
  ⟨⟨Set.univ, Set.toFinite (α := Fin m ⊕ Fin (k + 2)) _, fun _ _ _ _ => trivial⟩,
    fun e _ hc => Replay.not_reached_of_cycle hc (Handoff.hand_reached _ _ _ e)⟩

/-- **Audit 106 H4's regression: a cut that holds thread `1`'s load holds the store it reads**, at
every launch and cut of `hand L 1 (.exits 0)` (`Cut.mem_of_rf`): the load reads the byte 0 from
thread `0`'s store. -/
theorem load_cut_holds_store (L : Launch) (c : Cut (Handoff.hand L 1 (.exits 0)))
    (h : (Sum.inr (0 : Fin 2) : Fin 1 ⊕ Fin 2) ∈ c.1.1) :
    (Sum.inl (0 : Fin 1) : Fin 1 ⊕ Fin 2) ∈ c.1.1 :=
  c.mem_of_rf (ℓ := 0) ⟨⟨Nat.one_pos, rfl⟩, ⟨(0 : Fin 2), rfl, rfl⟩, by decide⟩ h

/-- `Cut.mem_of_rf` at `hand L 2 (.exits 0)`: a cut that holds thread `1`'s load holds thread
`0`'s store. -/
example (L : Launch) (c : Cut (Handoff.hand L 2 (.exits 0)))
    (h : (Sum.inr (0 : Fin 2) : Fin 2 ⊕ Fin 2) ∈ c.1.1) :
    (Sum.inl (0 : Fin 2) : Fin 2 ⊕ Fin 2) ∈ c.1.1 :=
  c.mem_of_rf (ℓ := 3) ⟨⟨by decide, rfl⟩, ⟨(0 : Fin 2), rfl, rfl⟩, by decide⟩ h

/-- **Audit 106 H4: thread `1`'s load and exit are no cut of `hand L 1 (.exits 0)`**, at every
launch: a cut that holds the load holds the store (`load_cut_holds_store`). Before, they were a
prefix of `ptxSpace`, and the store, already consumed, a device step after it. -/
theorem thread1_not_cut (L : Launch) :
    ¬ ∃ c : Cut (Handoff.hand L 1 (.exits 0)), c.1.1 = {e | e.isRight} := by
  rintro ⟨c, hc⟩
  have h := load_cut_holds_store L c (by rw [hc]; exact rfl)
  rw [hc] at h
  exact Bool.false_ne_true h

/-- **Audit 106 H4: no device thread steps after the cut of all events of `hand L 1 (.exits 0)`**,
the least cut that holds thread `1`'s load and exit, at every launch
(`ptxSpace_not_deviceStepAfter`). -/
theorem exits_allCut_not_after (L : Launch)
    (hX : Handoff.handoff.cands L (Handoff.hand L 1 (.exits 0))) :
    ¬ (ptxSpace Handoff.handoff Handoff.obs).deviceStepAfter (X := ⟨_, hX⟩) (allCut L 1 0) :=
  ptxSpace_not_deviceStepAfter _ fun _ _ => trivial

/-- `ptxSpace_not_deviceStepAfter` at `hand L 2 (.exits 0)` and its cut of all events. -/
example (L : Launch) (hX : Handoff.handoff.cands L (Handoff.hand L 2 (.exits 0))) :
    ¬ (ptxSpace Handoff.handoff Handoff.obs).deviceStepAfter (X := ⟨_, hX⟩) (allCut L 2 0) :=
  ptxSpace_not_deviceStepAfter _ fun _ _ => trivial

/-- Thread `0`'s store is a device step after the empty cut of `hand L 1 (.exits 0)`, at every
launch: the cut of all events extends it and holds the store. -/
example (L : Launch) (hX : Handoff.handoff.cands L (Handoff.hand L 1 (.exits 0))) :
    (ptxSpace Handoff.handoff Handoff.obs).deviceStepAfter (X := ⟨_, hX⟩)
      (emptyCut (Handoff.hand L 1 (.exits 0))) :=
  ⟨Sum.inl (0 : Fin 1), Handoff.hand_reached _ _ _ _, fun h => (h : False),
    show (0 : ℕ) < 2 by decide⟩

/-- `ptxSpace_deviceStepAfter_iff` at `hand L 1 (.exits 0)`: a cut that extends the empty one
holds a device event outside it. -/
example (L : Launch) (hX : Handoff.handoff.cands L (Handoff.hand L 1 (.exits 0))) :
    ∃ q : Cut (Handoff.hand L 1 (.exits 0)),
      (emptyCut (Handoff.hand L 1 (.exits 0))).1.1 ⊆ q.1.1 ∧ ∃ e ∈ q.1.1,
        e ∉ (emptyCut (Handoff.hand L 1 (.exits 0))).1.1 ∧
          Handoff.obs.device ((Handoff.hand L 1 (.exits 0)).lab e).tid :=
  (ptxSpace_deviceStepAfter_iff (X := ⟨_, hX⟩) _).1
    ⟨Sum.inl (0 : Fin 1), Handoff.hand_reached _ _ _ _, fun h => (h : False),
      show (0 : ℕ) < 2 by decide⟩

/-- `Cut.isCut` at `hand L 1 (.exits 0)`: a cut that holds thread `1`'s exit holds its load,
which precedes the exit in program order, an order PTX preserves since the exit is no plain access
(`Cand.Preserved`). -/
example (L : Launch) (c : Cut (Handoff.hand L 1 (.exits 0)))
    (h : (Sum.inr (1 : Fin 2) : Fin 1 ⊕ Fin 2) ∈ c.1.1) :
    (Sum.inr (0 : Fin 2) : Fin 1 ⊕ Fin 2) ∈ c.1.1 :=
  c.isCut.closed (e₁ := (Sum.inr (0 : Fin 2) : Fin 1 ⊕ Fin 2))
    (e₂ := (Sum.inr (1 : Fin 2) : Fin 1 ⊕ Fin 2))
    (.inl ⟨show (0 : Fin 2) < 1 by decide, .inr (.inl fun h => by
      rcases h with h | h <;> cases h)⟩) h

/-- `Cut.isCut` at `fenceExit`: a cut that holds the exit holds the fence. -/
example (c : Cut fenceExit) (h : (1 : Fin 2) ∈ c.1.1) : (0 : Fin 2) ∈ c.1.1 :=
  c.isCut.closed (.inl ⟨show (0 : Fin 2) < 1 by decide, .inl (by unfold Label.Plain; decide)⟩) h

/-- `Replay.IsCut.sources_subset` at a cut of `fenceExit`: a cut that holds the exit holds its
sources along `Cand.PreservedRfBar`. -/
example (c : Cut fenceExit) (h : (1 : Fin 2) ∈ c.1.1) :
    Replay.sources fenceExit.PreservedRfBar 1 ⊆ c.1.1 :=
  c.isCut.sources_subset h

/-- `Replay.IsCut.sources_subset` at `hand L 1 (.exits 0)` and its cut of all events. -/
example (L : Launch) (e : Fin 1 ⊕ Fin 2) :
    Replay.sources (Handoff.hand L 1 (.exits 0)).PreservedRfBar e ⊆ (allCut L 1 0).1.1 :=
  (allCut L 1 0).isCut.sources_subset trivial

/-- `Replay.IsCut.exists_numbering` at the cut of all events of `hand L 1 (.exits 0)`: a numbering
of the events that every edge of `Cand.PreservedRfBar` into the cut increases. -/
example (L : Launch) : ∃ t : Fin 1 ⊕ Fin 2 → ℕ, ∀ e₁ e₂,
    (Handoff.hand L 1 (.exits 0)).PreservedRfBar e₁ e₂ → e₂ ∈ (allCut L 1 0).1.1 →
      t e₁ < t e₂ :=
  (allCut L 1 0).isCut.exists_numbering

/-- `Replay.IsCut.exists_numbering` at every cut of `fenceExit`. -/
example (c : Cut fenceExit) : ∃ t : Fin 2 → ℕ, ∀ e₁ e₂, fenceExit.PreservedRfBar e₁ e₂ →
    e₂ ∈ c.1.1 → t e₁ < t e₂ :=
  c.isCut.exists_numbering

/-- `Cut.reached` at the cut of all events of `hand L 1 (.exits 0)`: each of them is reached. -/
example (L : Launch) (e : Fin 1 ⊕ Fin 2) :
    Replay.Reached (Handoff.hand L 1 (.exits 0)).PreservedRfBar e :=
  (allCut L 1 0).reached (e := e) trivial

/-- `Cut.reached` at a cut of `fenceExit` that holds the exit. -/
example (c : Cut fenceExit) (h : (1 : Fin 2) ∈ c.1.1) :
    Replay.Reached fenceExit.PreservedRfBar 1 :=
  c.reached h

/-- `Cand.exists_cut_of_reached` at `hand L 1 (.exits 0)`: a cut holds all its events. -/
example (L : Launch) : ∃ c : Cut (Handoff.hand L 1 (.exits 0)), Set.univ ⊆ c.1.1 :=
  Cand.exists_cut_of_reached (Set.toFinite (α := Fin 1 ⊕ Fin 2) _) fun e _ =>
    Handoff.hand_reached _ _ _ e

/-- `Cand.exists_cut_of_reached` at `fenceExit`. -/
example : ∃ c : Cut fenceExit, Set.univ ⊆ c.1.1 :=
  Cand.exists_cut_of_reached (Set.toFinite _) fun e _ => fenceExit_reached e

/-- `Cut.exists_of_isCut` at `fenceExit`: the set of its events is a cut, every event being
reached. -/
example : ∃ c : Cut fenceExit, c.1.1 = Set.univ :=
  Cut.exists_of_isCut ⟨Set.toFinite _, fun _ _ _ _ => trivial,
    fun e _ hc => Replay.not_reached_of_cycle hc (fenceExit_reached e)⟩

/-- `Cut.exists_of_isCut` at `twoExits`. -/
example : ∃ c : Cut twoExits, c.1.1 = Set.univ :=
  Cut.exists_of_isCut ⟨Set.toFinite _, fun _ _ _ _ => trivial,
    fun e _ hc => Replay.not_reached_of_cycle hc (twoExits_reached e)⟩

/-- `Replay.reached_iff` at `fenceExit`'s exit: its sources along `Cand.PreservedRfBar` are finite
and on no cycle. -/
example : (Replay.sources fenceExit.PreservedRfBar 1).Finite ∧
    ∀ e' ∈ Replay.sources fenceExit.PreservedRfBar 1,
      ¬ Relation.TransGen fenceExit.PreservedRfBar e' e' :=
  (Replay.reached_iff 1).1 (fenceExit_reached 1)

/-- `Replay.not_reached_of_cycle` at `twoWay`: its exit precedes itself through the fence in the
preserved program order (neither is a plain access, `Cand.Preserved`). -/
example : ¬ Replay.Reached twoWay.PreservedRfBar (0 : Fin 2) :=
  Replay.not_reached_of_cycle (.tail (b := (1 : Fin 2))
    (.single (.inl ⟨show (0 : Fin 2) ≠ 1 by decide, .inl (by unfold Label.Plain; decide)⟩))
    (.inl ⟨show (1 : Fin 2) ≠ 0 by decide, .inl (by unfold Label.Plain; decide)⟩))

/-- `ptxSpace_started_iff_of_reached` at `fenceExit`: the thread 0 of the CTA 0 has started. -/
example (L : Launch) : (ptxSpace (prog fenceExit) (obs _)).started
    (⟨fenceExit, rfl⟩ : (ptxSpace (prog fenceExit) (obs _)).Exec L) (0, 0, 0, 0) :=
  (ptxSpace_started_iff_of_reached fenceExit_reached _).2 ⟨(0 : Fin 2), rfl⟩

/-- `ptxSpace_started_iff_of_reached` at `twoExits`: the thread 0 of the CTA 1 has started. -/
example (L : Launch) : (ptxSpace (prog twoExits) (obs _)).started
    (⟨twoExits, rfl⟩ : (ptxSpace (prog twoExits) (obs _)).Exec L) (0, 0, 1, 0) :=
  (ptxSpace_started_iff_of_reached twoExits_reached _).2 ⟨(0 : Fin 2), rfl⟩

/-- `ptxSpace_infinite_iff_of_reached` at `twoExits`: the thread 0 of the CTA 0 is not
infinite. -/
example (L : Launch) : ¬ (ptxSpace (prog twoExits) (obs _)).infinite
    (⟨twoExits, rfl⟩ : (ptxSpace (prog twoExits) (obs _)).Exec L) (0, 0, 0, 0) := fun h => by
  have := (ptxSpace_infinite_iff_of_reached twoExits_reached _).1 h
  exact not_finite {e : Fin 2 // (twoExits.lab e).tid = (0, 0, 0, 0)}

/-- `ptxSpace_infiniteRun_iff_of_reached` at `fenceExit`: its run is not infinite. -/
example (L : Launch) : ¬ (ptxSpace (prog fenceExit) (obs _)).infiniteRun
    (⟨fenceExit, rfl⟩ : (ptxSpace (prog fenceExit) (obs _)).Exec L) := fun h => by
  have := (ptxSpace_infiniteRun_iff_of_reached fenceExit_reached).1 h
  exact not_finite (Fin 2)

/-- `ptxSpace_infiniteRun_iff_of_reached` at `Tests.PTX95.allExits`: its run is infinite. -/
example (L : Launch) : (ptxSpace (prog allExits) (obs _)).infiniteRun
    (⟨allExits, rfl⟩ : (ptxSpace (prog allExits) (obs _)).Exec L) :=
  (ptxSpace_infiniteRun_iff_of_reached allExits_reached).2 (inferInstanceAs (Infinite ℕ))

/-- No event of `Tests.PTX95.exitWrite` is a barrier arrive: they are an exit and a write. -/
theorem exitWrite_not_barArrive : ∀ e : Fin 2, (exitWrite.toCand.lab e).kind ≠ .barArrive := by
  decide

/-- No event of `Tests.PTX95.exitWrite` is a barrier wait: they are an exit and a write. -/
theorem exitWrite_not_barWait : ∀ e : Fin 2, (exitWrite.toCand.lab e).kind ≠ .barWait := by
  decide

/-- `Interleaving.reached` at `Tests.PTX95.exitWrite`: it is valid (it has no dependency or
barrier), and no wait is held (it has no wait), so both its events are reached. -/
example : ∀ e, Replay.Reached exitWrite.toCand.PreservedRfBar e :=
  exitWrite.reached ⟨fun _ _ h => h.elim, fun _ _ h => h.elim,
    fun a _ h => absurd h.1 (exitWrite_not_barArrive a)⟩
    fun _ b h => absurd h.1 (exitWrite_not_barWait b)

/-! ## Replayable cuts -/

/-- The byte of the event `i` of `lb`: 1 for the events 0 and 3, 0 for the events 1 and 2. -/
@[expose] def lbLoc (i : Fin 4) : ℕ := if i = 0 ∨ i = 3 then 1 else 0

/-- The thread and CTA of the event `i` of `lb`: 0 for the events 0 and 1, 1 for 2 and 3. -/
@[expose] def lbThr (i : Fin 4) : ℕ := if i.val < 2 then 0 else 1

/-- Audit 107 H1's load-buffering candidate: the thread 0 of the CTA 0 reads the byte 1 (the
event 0) and then writes the byte 0 (the event 1); the thread 1 of the CTA 1 reads the byte 0 (the
event 2) and then writes the byte 1 (the event 3); all relaxed, GPU scope, device memory, one byte
each; the event 0 reads from the event 3 and the event 2 from the event 1; no coherence, Fence-SC
order or dependency. -/
abbrev lb : Cand where
  E := Fin 4
  lab i :=
    { kind := if i = 0 ∨ i = 2 then .read else .write, sem := .relaxed, scope := .gpu,
      thread := lbThr i, cta := lbThr i, cluster := 0, gpu := 0, proxy := none, addr := lbLoc i,
      size := 1, bar := 0, phase := 0, mem := .device }
  po a b := (a = 0 ∧ b = 1) ∨ (a = 2 ∧ b = 3)
  rf w r ℓ := ((w = 3 ∧ r = 0) ∨ (w = 1 ∧ r = 2)) ∧ ℓ = lbLoc r
  co _ _ := False
  sc _ _ := False
  dep _ _ := False
  sdep _ _ := False

/-- A path of a relation whose edges increase `f` increases `f` (for every type, relation and
rank). -/
theorem lb_rank_lt {α : Type} {R : α → α → Prop} (f : α → ℕ) (h : ∀ x y, R x y → f x < f y)
    {a b : α} (hab : Relation.TransGen R a b) : f a < f b := by
  induction hab with
  | single h' => exact h _ _ h'
  | tail _ h' ih => exact lt_trans ih (h _ _ h')

/-- No event of `lb` is a fence, an arrive or a read-modify-write, and each is relaxed. -/
theorem lb_lab_facts : ∀ e : Fin 4, (lb.lab e).kind ≠ .fence ∧ (lb.lab e).kind ≠ .barArrive ∧
    (lb.lab e).kind ≠ .rmw ∧ (lb.lab e).sem = .relaxed := by decide

/-- The writes of `lb` are the events 1 and 3. -/
theorem lb_isWrite {e : Fin 4} (h : (lb.lab e).IsWrite) : e = 1 ∨ e = 3 := by
  revert h; revert e; unfold Label.IsWrite; decide

/-- The reads of `lb` are the events 0 and 2. -/
theorem lb_isRead {e : Fin 4} (h : (lb.lab e).IsRead) : e = 0 ∨ e = 2 := by
  revert h; revert e; unfold Label.IsRead; decide

/-- The one byte that the event `e` of `lb` accesses is `lbLoc e`. -/
theorem lb_byte {e : Fin 4} {ℓ : ℕ} (h : (lb.lab e).Byte ℓ) : ℓ = lbLoc e := by
  obtain ⟨-, h1, h2⟩ := h
  change lbLoc e ≤ ℓ at h1
  change ℓ < lbLoc e + 1 at h2
  omega

/-- Two overlapping events of `lb` access one byte. -/
theorem lb_overlap {a b : Fin 4} (h : (lb.lab a).Overlap (lb.lab b)) : lbLoc a = lbLoc b := by
  obtain ⟨_, h1, h2⟩ := h
  exact (lb_byte h1).symm.trans (lb_byte h2)

/-- `lb`'s program order has no two consecutive edges. -/
theorem lb_po_chain : ∀ a b c : Fin 4, ((a = 0 ∧ b = 1) ∨ (a = 2 ∧ b = 3)) →
    ((b = 0 ∧ c = 1) ∨ (b = 2 ∧ c = 3)) → False := by decide

/-- `lb`'s program order relates events of two bytes. -/
theorem lb_po_loc : ∀ a b : Fin 4, ((a = 0 ∧ b = 1) ∨ (a = 2 ∧ b = 3)) → lbLoc a ≠ lbLoc b := by
  decide

/-- `lb`'s program order compares any two events of one thread. -/
theorem lb_po_total : ∀ a b : Fin 4, lbThr a = lbThr b →
    a = b ∨ ((a = 0 ∧ b = 1) ∨ (a = 2 ∧ b = 3)) ∨ ((b = 0 ∧ a = 1) ∨ (b = 2 ∧ a = 3)) := by
  decide

/-- `lb` has no synchronizes-with edge, under every fence proxy reading. -/
theorem lb_not_sw (fp : FenceProxy) (a b : Fin 4) : ¬ lb.SW fp a b := by
  rintro (⟨h, -⟩ | ⟨h, -⟩ | ⟨w, r, ⟨-, -, h, -⟩, -⟩)
  · exact (lb_lab_facts a).1 h.1
  · exact (lb_lab_facts a).2.1 h
  · rw [Label.Releasing, (lb_lab_facts a).2.2.2] at h
    rcases h with h | h | h <;> cases h

/-- `lb`'s base causality order is its program order, under every fence proxy reading. -/
theorem lb_base_po (fp : FenceProxy) {a b : Fin 4} (h : lb.Base fp a b) : lb.po a b := by
  induction h with
  | single h' => exact h'.resolve_right (lb_not_sw fp _ _)
  | tail _ h' ih => exact (lb_po_chain _ _ _ ih (h'.resolve_right (lb_not_sw fp _ _))).elim

/-- `lb` has no causality order, under every fence proxy reading and causality shape. -/
theorem lb_not_cause (fp : FenceProxy) (cs : CausalityShape) (a b : Fin 4) :
    ¬ lb.Cause fp cs a b := by
  have hpp : ∀ a b : Fin 4, ¬ lb.PPBase fp a b :=
    fun a b ⟨hb, ho, _⟩ => lb_po_loc a b (lb_base_po fp hb) (lb_overlap ho)
  rintro (h | ⟨z, -, h⟩)
  exacts [hpp a b h, hpp z b h]

/-- No read of `lb` reads before a write: each reads its byte from a write. -/
theorem lb_not_readsBefore (r w : Fin 4) (ℓ : ℕ) : ¬ lb.ReadsBefore r w ℓ := by
  have src : ∀ r : Fin 4, (r = 0 ∨ r = 2) → ∃ w : Fin 4, (w = 3 ∧ r = 0) ∨ (w = 1 ∧ r = 2) := by
    decide
  rintro ⟨-, -, ⟨_, -, h⟩ | ⟨hr, hb, hn⟩⟩
  · exact h
  · obtain ⟨w', hw'⟩ := src r (lb_isRead hr)
    exact hn w' ⟨hw', lb_byte hb⟩

/-- The rank of an event of `lb`: 1 for the reads, 0 for the writes. -/
@[expose] def lbRank (i : Fin 4) : ℕ := if i = 0 ∨ i = 2 then 1 else 0

/-- `lb`'s reads-from goes from rank 0 to rank 1 (`lbRank`). -/
theorem lb_rf_rank : ∀ w r : Fin 4, ((w = 3 ∧ r = 0) ∨ (w = 1 ∧ r = 2)) → lbRank w < lbRank r := by
  decide

/-- **`lb` satisfies the clauses of every option** (`Cand.Allowed`): its two locations differ, its
stores have no dependency, SC per location sees no cycle and no-thin-air reads dependencies only. -/
theorem lb_allowed (o : PTXOptions) : lb.Allowed o := by
  have wfrf : ∀ w w' r : Fin 4, ((w = 3 ∧ r = 0) ∨ (w = 1 ∧ r = 2)) →
      ((w' = 3 ∧ r = 0) ∨ (w' = 1 ∧ r = 2)) → w = w' := by decide
  have wfrf1 : ∀ w r : Fin 4, ((w = 3 ∧ r = 0) ∨ (w = 1 ∧ r = 2)) → (lb.lab w).IsWrite ∧
      (lb.lab r).IsRead ∧ (lb.lab w).Byte (lbLoc r) ∧ (lb.lab r).Byte (lbLoc r) := by
    unfold Label.Byte Label.IsMem Label.IsRead Label.IsWrite; decide
  have pthr : ∀ a b : Fin 4, ((a = 0 ∧ b = 1) ∨ (a = 2 ∧ b = 3)) → lbThr a = lbThr b := by decide
  have pirr : ∀ a : Fin 4, ¬ ((a = 0 ∧ a = 1) ∨ (a = 2 ∧ a = 3)) := by decide
  have wloc : ∀ w w' : Fin 4, (w = 1 ∨ w = 3) → (w' = 1 ∨ w' = 3) → w ≠ w' →
      lbLoc w ≠ lbLoc w' := by decide
  have nfs : ∀ e : Fin 4, ¬ (lb.lab e).IsFenceSC := fun e h => (lb_lab_facts e).1 h.1
  refine ⟨⟨fun w r ℓ ⟨h, hl⟩ => by subst hl; exact wfrf1 w r h,
    fun w w' r _ h h' => wfrf w w' r h.1 h'.1, fun _ _ h => False.elim h, fun _ _ h => False.elim h,
    fun a b h => show ((0 : ℕ), (0 : ℕ), lbThr a, lbThr a) = (0, 0, lbThr b, lbThr b) by
      rw [pthr a b h],
    fun a h => pirr a h, fun a b c h h' => (lb_po_chain a b c h h').elim,
    fun _ => Set.toFinite (α := Fin 4) _,
    fun a b h => lb_po_total a b (congrArg (fun t : ℕ × ℕ × ℕ × ℕ => t.2.2.2) h)⟩,
    ⟨fun _ h => h, fun _ _ _ h => False.elim h,
      fun w w' hne hw hw' ho _ => (wloc w w' (lb_isWrite hw) (lb_isWrite hw') hne
        (lb_overlap ho)).elim,
      fun _ _ _ _ _ _ h => h⟩,
    fun w w' _ _ _ hc => (lb_not_cause _ _ w w' hc).elim,
    fun r w _ _ _ ⟨_, ℓ, h⟩ => lb_not_readsBefore r w ℓ h,
    fun a _ ha => absurd ha (lb_lab_facts a).2.2.1,
    fun _ a _ hp => absurd hp.2.1 (lb_lab_facts a).2.2.1,
    ⟨fun r w _ hc _ => lb_not_cause _ _ r w hc, fun w r _ hc _ => lb_not_cause _ _ w r hc⟩, ?_, ?_,
    fun _ => ⟨fun _ h => h, fun _ _ _ h => False.elim h, fun f _ _ hf => absurd hf (nfs f)⟩, ?_⟩
  · intro _ s _ hs a _ hcyc
    refine absurd (lb_rank_lt lbRank ?_ hcyc) (lt_irrefl _)
    rintro x y ⟨hx, hy, h | ⟨_, hrf, -⟩ | h | ⟨-, ℓ, h⟩⟩
    · by_cases hxy : x = y
      · subst hxy; exact (pirr x h).elim
      · exact (lb_po_loc x y h (lb_overlap (hs x hx y hy hxy).2)).elim
    · exact lb_rf_rank x y hrf
    · exact False.elim h
    · exact (lb_not_readsBefore x y ℓ h).elim
  · cases o.fenceSC with
    | absent => trivial
    | base => exact fun f _ hf => absurd hf (nfs f)
    | full => exact fun f _ hf => absurd hf (nfs f)
  · have nta : ∀ d, lb.NoThinAir d := fun d a hcyc => by
      refine absurd (lb_rank_lt lbRank ?_ hcyc) (lt_irrefl _)
      rintro x y (h | ⟨_, hrf, -⟩)
      · cases d <;> exact False.elim h
      · exact lb_rf_rank x y hrf
    cases o.nta with
    | absent => trivial
    | syntactic => exact nta .syn
    | semantic => exact nta .sem

/-- `lb`'s four events form a cycle of program order and reads-from, round 108's replay relation
(`Cand.Needs` then, `Cand.PoRf` now): 0, 1, 2, 3 and 0 again. -/
theorem lb_cycle_po_rf :
    Relation.TransGen (fun a b : Fin 4 => lb.po a b ∨ ∃ ℓ, lb.rf a b ℓ) (0 : Fin 4) 0 :=
  .tail (b := (3 : Fin 4)) (.tail (b := (2 : Fin 4)) (.tail (b := (1 : Fin 4))
    (.single (Or.inl (Or.inl ⟨rfl, rfl⟩))) (Or.inr ⟨0, Or.inr ⟨rfl, rfl⟩, rfl⟩))
      (Or.inl (Or.inr ⟨rfl, rfl⟩))) (Or.inr ⟨1, Or.inl ⟨rfl, rfl⟩, rfl⟩)

/-- Every event of `lb` follows the event 0 along program order and reads-from. -/
theorem lb_from0_po_rf (e : Fin 4) :
    Relation.ReflTransGen (fun a b : Fin 4 => lb.po a b ∨ ∃ ℓ, lb.rf a b ℓ) 0 e := by
  have h1 : Relation.ReflTransGen (fun a b : Fin 4 => lb.po a b ∨ ∃ ℓ, lb.rf a b ℓ) 0 1 :=
    .single (Or.inl (Or.inl ⟨rfl, rfl⟩))
  have h2 : Relation.ReflTransGen (fun a b : Fin 4 => lb.po a b ∨ ∃ ℓ, lb.rf a b ℓ) 0 2 :=
    h1.tail (Or.inr ⟨0, Or.inr ⟨rfl, rfl⟩, rfl⟩)
  have h3 : Relation.ReflTransGen (fun a b : Fin 4 => lb.po a b ∨ ∃ ℓ, lb.rf a b ℓ) 0 3 :=
    h2.tail (Or.inl (Or.inr ⟨rfl, rfl⟩))
  fin_cases e
  exacts [.refl, h1, h2, h3]

/-- **Audit 108 H2's counterexample, kept as a fixture: along all of program order and
reads-from, round 108's replay relation, no event of `lb` is reached** (`Replay.Reached`): each
follows the event 0 (`lb_from0_po_rf`), which precedes itself (`lb_cycle_po_rf`). So that replay
left `lb`, which every option allows (`lb_allowed`), with no started thread, and an observer
completing at its final stores gave a false hang certificate (B156). -/
theorem lb_not_reached_po_rf (e : Fin 4) :
    ¬ Replay.Reached (fun a b : Fin 4 => lb.po a b ∨ ∃ ℓ, lb.rf a b ℓ) e :=
  fun ⟨_, hs, he⟩ => hs.acyclic 0 (hs.sources_subset he (lb_from0_po_rf e)) lb_cycle_po_rf

/-- `Replay.not_reached_of_cycle` at `lb`'s event 0 and program order with reads-from. -/
example : ¬ Replay.Reached (fun a b : Fin 4 => lb.po a b ∨ ∃ ℓ, lb.rf a b ℓ) (0 : Fin 4) :=
  Replay.not_reached_of_cycle lb_cycle_po_rf

/-- Every event of `lb` is a plain access (`Label.Plain`): a read or a write. -/
theorem lb_plain : ∀ e : Fin 4, (lb.lab e).Plain := by
  unfold Label.Plain; decide

/-- **No program-order edge of `lb` is one PTX preserves** (`Cand.Preserved`): each joins a relaxed
read and a relaxed write of one thread, both plain, to two bytes (`lb_po_loc`), with no
dependency. -/
theorem lb_not_preserved (a b : Fin 4) : ¬ lb.Preserved a b := by
  rintro ⟨hpo, h | h | h | h | h | h | h⟩
  · exact h (lb_plain a)
  · exact h (lb_plain b)
  · rw [Label.Acquiring, (lb_lab_facts a).2.2.2] at h
    rcases h with h | h | h <;> cases h
  · rw [Label.Releasing, (lb_lab_facts b).2.2.2] at h
    rcases h with h | h | h <;> cases h
  · exact lb_po_loc a b hpo (lb_overlap h)
  · exact h
  · exact h

/-- **Audit 108 H2's regression, the replay: every event of `lb` is reached** (`Replay.Reached` at
`Cand.PreservedRfBar`, by `Replay.reached_of_time` at `lbRank`, the writes before the reads): no
program-order edge is preserved (`lb_not_preserved`), reads-from goes from a write to a read
(`lb_rf_rank`), and there is no barrier wait or dependency. Before, the replay relation was all of
program order and reads-from, and no event was reached (`lb_not_reached_po_rf`). -/
theorem lb_reached (e : Fin 4) : Replay.Reached lb.PreservedRfBar e :=
  Replay.reached_of_time lbRank (fun a b h => by
    rcases h with h | ⟨_, h, -⟩ | h | h | h
    · exact (lb_not_preserved a b h).elim
    · exact lb_rf_rank a b h
    · exact (lb_plain b).elim (fun h' => nomatch h.wait.symm.trans h')
        fun h' => nomatch h.wait.symm.trans h'
    · exact h.elim
    · exact h.elim) (fun _ => Set.toFinite _) e

/-- The set of all events of `lb` is a cut (`PTX.Cut`, by `Cut.exists_of_isCut`): every event is
reached (`lb_reached`), so none is on a cycle. Round 108's `lb_univ_not_cut` said the opposite
along all of program order and reads-from. -/
theorem lb_univ_cut : ∃ c : Cut lb, c.1.1 = Set.univ :=
  Cut.exists_of_isCut ⟨Set.toFinite _, fun _ _ _ _ => trivial,
    fun e _ hc => Replay.not_reached_of_cycle hc (lb_reached e)⟩

/-- `lb`, with every qualified thread a device thread. -/
@[expose] def dobs : SpaceObs (prog lb) := { obs (prog lb) with device := fun _ => True }

/-- The write of the thread 0 of the CTA 0 of `lb` (the event 1) is a device step after the empty
cut at `dobs`, at every launch: it is reached (`lb_reached`). Round 108's `lb_not_deviceStepAfter`
said that no thread stepped after any cut. -/
theorem lb_deviceStepAfter (L : Launch) :
    (ptxSpace (prog lb) dobs).deviceStepAfter
      (X := (⟨lb, rfl⟩ : (ptxSpace (prog lb) dobs).Exec L)) (emptyCut lb) :=
  ⟨(1 : Fin 4), lb_reached 1, fun h => (h : False), trivial⟩

/-- `ptxSpace_deviceStepAfter_iff` at `lb` and `dobs`: a cut extends the empty one with a device
event. -/
example (L : Launch) : ∃ q : Cut lb, (emptyCut lb).1.1 ⊆ q.1.1 ∧ ∃ e ∈ q.1.1,
    e ∉ (emptyCut lb).1.1 ∧ dobs.device (lb.lab e).tid :=
  (ptxSpace_deviceStepAfter_iff (X := (⟨lb, rfl⟩ : (ptxSpace (prog lb) dobs).Exec L)) _).1
    (lb_deviceStepAfter L)

/-- Both threads of `lb` have started in `ptxSpace` (for every observer and launch): the thread 0
of the CTA 0 and the thread 1 of the CTA 1, whose first events are reached (`lb_reached`). Shift
108's `lb_not_started` said that no thread had. -/
theorem lb_started (O : SpaceObs (prog lb)) (L : Launch) :
    (ptxSpace (prog lb) O).started (⟨lb, rfl⟩ : (ptxSpace (prog lb) O).Exec L) (0, 0, 0, 0) ∧
      (ptxSpace (prog lb) O).started (⟨lb, rfl⟩ : (ptxSpace (prog lb) O).Exec L) (0, 0, 1, 1) :=
  ⟨⟨(0 : Fin 4), lb_reached 0, rfl⟩, ⟨(2 : Fin 4), lb_reached 2, rfl⟩⟩

/-- `lb`'s run is not infinite in `ptxSpace` (for every observer and launch): every event is
reached (`ptxSpace_infiniteRun_iff_of_reached`), and it has four. -/
theorem lb_not_infiniteRun (O : SpaceObs (prog lb)) (L : Launch) :
    ¬ (ptxSpace (prog lb) O).infiniteRun (⟨lb, rfl⟩ : (ptxSpace (prog lb) O).Exec L) := fun h => by
  have := (ptxSpace_infiniteRun_iff_of_reached lb_reached).1 h
  exact not_finite (Fin 4)

/-- `dobs` with completion at the final stores (audit 108 H2's observer): an execution of
`prog lb` is complete when every write of its candidate is reached (`Replay.Reached` at
`Cand.PreservedRfBar`). -/
@[expose] def cobs : SpaceObs (prog lb) :=
  { dobs with
    complete := fun X => ∀ e, (X.1.lab e).kind = .write → Replay.Reached X.1.PreservedRfBar e }

/-- Every execution of `prog lb` is complete under `cobs`, at every launch: its candidate is `lb`,
both of whose writes are reached (`lb_reached`). -/
theorem lb_complete {L : Launch} (X : (ptxSpace (prog lb) cobs).Exec L) :
    (ptxSpace (prog lb) cobs).complete X := by
  obtain ⟨_, rfl⟩ := X
  intro e _
  exact lb_reached e

/-- **Audit 108 H2's regression: `lb` gives no hang certificate** (`HangCert`) over
`ptxSpace (prog lb) cobs`, for every semantics, spec and progress model, so at no top: its one
execution is complete (`lb_complete`). Before, no event of `lb` was reached, so under `cobs` the
execution was incomplete and, with `Tests.PTX95.startedPM`, maximal, fair and not killed, and a
spec admitting the launch gave a certificate at every top (scratch/s109/b/verify/R108-H2.lean). -/
theorem lb_no_hangCert (Sem : PTXOptions → Semantics (ptxSpace (prog lb) cobs))
    (Sp : Spec (ptxSpace (prog lb) cobs)) (PM : ProgressModel (ptxSpace (prog lb) cobs))
    (c : HangCert Sem Sp PM) : False :=
  c.not_complete (lb_complete c.X)

/-- `lb` hangs at no top over `ptxSpace (prog lb) cobs` (`HangsAtTops`), for every semantics, spec
and progress model (`lb_no_hangCert`). -/
theorem lb_not_hangsAtTops (Sem : PTXOptions → Semantics (ptxSpace (prog lb) cobs))
    (Sp : Spec (ptxSpace (prog lb) cobs)) (PM : ProgressModel (ptxSpace (prog lb) cobs)) :
    ¬ HangsAtTops Sem Sp PM :=
  fun ⟨c⟩ => lb_no_hangCert Sem Sp PM c

/-- **Audit 108 H2's regression in one statement**, at every option and launch: `lb` satisfies the
option's clauses, along all of program order and reads-from its event 0 precedes itself, every
event is reached along the preserved order, reads-from and barriers, and a device thread steps
after its empty cut. Round 108's `lb_h1` had no event reached and no device step. -/
theorem lb_h2 (o : PTXOptions) (L : Launch) : lb.Allowed o ∧
    Relation.TransGen (fun a b : Fin 4 => lb.po a b ∨ ∃ ℓ, lb.rf a b ℓ) 0 0 ∧
      (∀ e, Replay.Reached lb.PreservedRfBar e) ∧
        (ptxSpace (prog lb) dobs).deviceStepAfter
          (X := (⟨lb, rfl⟩ : (ptxSpace (prog lb) dobs).Exec L)) (emptyCut lb) :=
  ⟨lb_allowed o, lb_cycle_po_rf, lb_reached, lb_deviceStepAfter L⟩

end GPUCore.Tests.PTXOrder
