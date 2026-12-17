module

public import GPUCoreTest.Machine

/-!
# Progress reads "after" on executable cuts

`machineSpace`'s prefixes, at which the kick and the device steps after are read, are the cuts
(`MachineCut`, GPUCore/Progress.lean): the finite prefixes closed under program order and the kill
(`MachinePrefix`) that are also closed under the reads' sources, so that the replies of a cut's
reads are produced inside it. Audit 105 M4's counterexample (scratch/s106/a/verify/R105-M4.lean,
logs/s106/a/verify-4.log) is `wrRun` below, over `rfV` (GPUCoreTest/Machine.lean): agent `0`
stores `true` (`W`, the event `0`) and agent `1` reads it (`R`, the event `1`, reply `true`, not
the initial `false`), with `rf W R`. `{R}` is a prefix (`pR`), and before the fix it was one of
`machineSpace`'s, after which `W`, the store whose value `R` returned, was a device step. Now:

* `{R}` is no cut (`pR_not_cut`), and at every cut that holds `R` no device step comes after it
  (`not_deviceStepAfter_of_R`, by `MachineCut.mem_of_rf`): `W` is not after it;
* `∅` and `{W}` are cuts, after which `W` and `R` are device steps (`deviceStepAfter_empty`,
  `deviceStepAfter_W`);
* `Exec.sources_closed` at `wrRun` (through `rf`) and at `stepKill` (through the kill);
  `Exec.exists_cut` at `wrRun` (by `Exec.cutFinite_of_finite`) and at `stepKill` (by
  `Exec.cutFinite_of_rf_po`), and `Exec.cutFinite_of_rf_po` at `setRun`.

Audit 106 H1 (scratch/s107/a/verify/R106-H1.lean, logs/s107/a/verify-3.log): before, a cut
needed only closure under the reads' sources, and `cycRun` below, two agents each of whose one
access reads the location and stores `true`, each read replying `true` from the other's store (a
cross-agent reads-from cycle), had its two events as a cut, though neither can be replayed first
with its recorded reply. A cut now asks that none of its events needs itself (`Exec.Acyclic`):

* no cut of `cycRun` holds either event (`cyc_not_reached`), and `cycRun` is finite, so
  `Exec.CutFinite`, but not `Exec.Acyclic` (`cyc_not_acyclic`);
* `MachineCut.exists_replay`, `MachineCut.mem_of_needs` and `MachineCut.sources_subset` at
  `wrRun` and at `stepKill`; `Exec.acyclic_of_time` and `Exec.acyclic_of_rf_po` at `wrRun`,
  `stepKill` and `setRun`.

Audit 106 H2 (scratch/s107/a/verify/R106-H2.lean): before, a device step after a cut was any
device event outside it, and in `chainRun` below, where agent `n`'s one access reads from agent
`n + 1`'s store, agent `0`'s event lies in no cut (its sources are every event), yet it was a
device step after the empty cut, so `chainRun` was kick-fair under a kick at every cut with agent
`0` runnable, though no device thread is infinite. A device step after a cut is now a device event
in some cut (`machineSpace_deviceStepAfter_iff`: in a cut that extends it):

* no event of `chainRun` is reached (`chain_not_reached`), and `chainRun` is not kick-fair under
  `chainPM` (`chain_not_kickFair`, by `kickFair_iff`); nor is `cycRun` under any kick
  (`cyc_not_kickFair`);
* `Exec.reached_iff`, `Exec.exists_cut_of_sources`, `Exec.exists_cut_of_reached`,
  `Exec.reached_of_cutFinite` and `Exec.reached_of_rf_po` at `wrRun`, `stepKill` and `setRun`;
  `kickFair_iff` at `wrRun`, `cycRun` and `chainRun`; `machineSpace_deviceStepAfter_iff` at the
  cuts `∅` and `{W}` of `wrRun`.

Audit 107 H2 (scratch/s108/a/verify/R107-H2.lean): before, `machineSpace`'s `started`,
`infiniteRun` and `killed` read every event, while its prefixes were the cuts, so `chainRun`, none
of whose events is reached, was an infinite run in which every agent had started, and `cycKill`
below, `cycRun`'s two accesses followed by the kill, was killed, though no cut holds its kill. They
now read the reached events, as `infinite` and `done` do:

* no agent of `chainRun` has started and `chainRun` is no infinite run
  (`chain_not_started_infiniteRun`); it is maximal because no agent is runnable;
* `cycKill` has the kill and is not killed (`cycKill_not_killed`, by
  `machineSpace_killed_iff_acyclic`), so audit 104's `machineSpace_killed_iff_kill` without its
  new hypothesis `hA` fails there;
* `kickFair_infinite_events`, the implication from left to right of `kickFair_iff`
  with no hypothesis that the device events are reached, at `stepKill`, `wrRun` and `chainRun`,
  where no event is reached.

Audit 107 M5: `Exec.exists_prefix`, every finite set of events in a prefix closed under the reads'
sources when each event has finitely many sources, at `cycRun`, which is not acyclic, and at
`wrRun`.

Audit 108 M4 (scratch/s109/a/verify/R108-M4.lean): `machineSpace`'s killed before audit 107 H2,
`Finite X.E ∧ ∃ k, X.ev k = .kill ∧ ∀ e, ¬ X.po k e`, is still having the kill event, with no
acyclicity (`Exec.killedRaw_iff`), and killed is now that predicate with no cycle of needs
(`machineSpace_killed_iff_raw`): at `cycKill` the old predicate holds and killed does not
(`cycKill_killedRaw`), and at `stepKill` both hold.

Audit 108 M5 (scratch/s109/a/verify/R108-M5.lean): before, the counted steps bounded every agent
event, so every observation counted `⊤` steps of `chainRun`, which has an agent step per natural
number, and no finite step bound of U held of it, though none of its agents has started and it is
no infinite run. They now bound the reached agents' events (`MachineObs.card_le_countedSteps`), so
`chainObs0` counts `0` steps of `chainRun` (`chain_counted_zero`); at `stepKill`, every event of
which is reached, the two counts agree (`Exec.card_reachedAgentEvents_eq`).

BUGS.md B155: `cycInf` below is infinite and each of its events has finitely many
sources (`Exec.CutFinite`), yet none lies in a cut: agent `1`'s access and agent `0`'s first access
read from each other, and each later access of agent `0` reads from the one before it. Agent `0`,
the device thread of `chainObs`, has infinitely many events, none reached, so `cycInf` is not
kick-fair under `chainPM` and `kickFair_iff` before round 107, with `Exec.CutFinite` as its only
extra hypothesis and every event counted, fails there (`cycInf_old_kickFair_iff_fails`).
-/

@[expose] public section

namespace GPUCore.Tests.MachineCut

open GPUCore GPUCore.Tests.Machine

/-- Agent `0` stores `true`, agent `1` reads, agent `2` exits; the state is the agent. The initial
memory is `false`. -/
abbrev wrSem : ThreadSem rfV where
  Prog := Unit
  TState := Fin 3
  init _ _ a := a
  step _ s _ := .ok (s, match s with
    | 0 => .access [some true]
    | 1 => .access [none]
    | 2 => .exit)
  initMem _ _ _ := false

/-- `W` (`0`), agent `0`'s store of `true`, and `R` (`1`), agent `1`'s read with the reply
`true`. -/
def wrEv : Fin 2 → Event rfV
  | 0 => .step 0 (.access [some true]) none
  | 1 => .step 1 (.access [none]) (some true)

/-- The execution of `wrSem` at `L`: `W` at time `0`, `R` at time `1`, no program order, and `R`
reads the location from `W`. -/
def wrRun (L : Launch) : Exec wrSem () L where
  E := Fin 2
  ev := wrEv
  po _ _ := False
  rf w e _ := w = 0 ∧ e = 1
  co _ _ := False
  sync _ := ∅
  land _ := none
  Φ _ := ()
  follows := by
    refine ⟨Fin.val, fun a _ => a, fun a n => if a = 1 ∧ 2 ≤ n then some true else none,
      ?_, ?_, ⟨.of_injective Fin.val_injective, ?_⟩, ?_, ?_, ?_, ?_⟩
    · intro a
      exact ⟨rfl, by simp⟩
    · intro a n hn
      refine ⟨rfl, ?_⟩
      by_cases ha : a = 1
      · subst ha
        have h1 : (1 : ℕ) ≠ n := hn 1 rfl
        by_cases h2 : 2 ≤ n
        · simp [h2, show 2 ≤ n + 1 by omega]
        · simp [h2, show ¬ 2 ≤ n + 1 by omega]
      · simp [ha]
    · intro e e' a he he'
      fin_cases e <;> fin_cases e'
      all_goals first
        | exact iff_of_false id (lt_irrefl _)
        | exact absurd (he.trans he'.symm) (by decide)
    · intro e a r y he
      fin_cases e
      · cases he
        exact ⟨rfl, by decide⟩
      · cases he
        exact ⟨rfl, by decide⟩
    · intro e a f he
      fin_cases e <;> cases he
    · intro e e' h
      exact h.elim
    · intro e _ he
      fin_cases e <;> cases he
  readsFrom := by
    refine ⟨?_, ?_⟩
    · rintro w e ℓ ⟨rfl, rfl⟩
      exact ⟨⟨true, some true, List.mem_singleton_self _, rfl⟩,
        ⟨none, List.mem_singleton_self _, rfl⟩, by decide, id⟩
    · intro e a as y he
      fin_cases e
      · cases he
        exact ⟨fun _ => false, rfl, fun ℓ ⟨x, hx, hr⟩ => by
          rw [List.mem_singleton] at hx; subst hx
          exact nomatch (hr : (some true : Option Bool) = none)⟩
      · cases he
        refine ⟨fun _ => true, rfl, fun ℓ _ =>
          .inl ⟨0, ⟨rfl, rfl⟩, ⟨some true, List.mem_singleton_self _, rfl⟩, ?_⟩⟩
        rintro w' v ⟨rfl, -⟩ ⟨x, hx, hv⟩
        rw [List.mem_singleton] at hx; subst hx
        exact ⟨rfl, (Option.some_inj.mp hv).symm⟩

/-- `{R}` is a prefix of `wrRun L`: no program order and no kill. -/
def pR (L : Launch) : MachinePrefix (wrRun L) :=
  ⟨({1} : Set (Fin 2)), Set.finite_singleton _, fun (e e' : Fin 2) h _ => by
    rcases h with h | h
    · exact h.elim
    · fin_cases e' <;> cases h⟩

/-- `R` reads from `W` in `wrRun L`. -/
theorem rf_W_R (L : Launch) : (wrRun L).rf (0 : Fin 2) (1 : Fin 2) () := ⟨rfl, rfl⟩

/-- **Regression (every launch).** `{R}`, the prefix `pR L`, is no cut of
`wrRun L`: a cut that holds `R` holds `W`, the store `R` reads from (`MachineCut.mem_of_rf`). -/
theorem pR_not_cut (L : Launch) : ¬ ∃ c : MachineCut (wrRun L), c.1 = pR L := fun ⟨c, hc⟩ => by
  have h := c.mem_of_rf (rf_W_R L) (by rw [hc]; exact Set.mem_singleton (1 : Fin 2))
  rw [hc] at h
  change (0 : Fin 2) ∈ ({1} : Set (Fin 2)) at h
  exact absurd (Set.mem_singleton_iff.mp h) (by decide)

/-- The events of `wrRun L` are `W` and `R`. -/
theorem wrRun_cases (L : Launch) (e : (wrRun L).E) : e = (0 : Fin 2) ∨ e = (1 : Fin 2) :=
  (by decide : ∀ e : Fin 2, e = 0 ∨ e = 1) e

/-- **Regression (every launch and observations).** No device step comes after a
cut of `wrRun L` that holds `R`: such a cut holds `W` (`MachineCut.mem_of_rf`), and so every
event. Before, `deviceStepAfter` was read on prefixes, and `W` was a device step after `{R}`
under every observations that make agent `0` a device thread (scratch/s106/a/verify/R105-M4.lean,
`R105M4.after`). -/
theorem not_deviceStepAfter_of_R (L : Launch) (O : MachineObs wrSem ()) (c : MachineCut (wrRun L))
    (hR : (1 : Fin 2) ∈ c.1.1) : ¬ (machineSpace wrSem () O).deviceStepAfter (X := wrRun L) c :=
  fun ⟨e, _, _, hn, _⟩ => hn <| by
    rcases wrRun_cases L e with rfl | rfl
    · exact c.mem_of_rf (rf_W_R L) hR
    · exact hR

/-- `Exec.acyclic_of_time` at `wrRun L` (every launch): every need goes forwards in the events'
numbers, `W` (`0`) before `R` (`1`). -/
theorem wrRun_acyclic (L : Launch) : (wrRun L).Acyclic :=
  (wrRun L).acyclic_of_time (fun e : Fin 2 => e.val) fun (e₁ e₂ : Fin 2) h => by
    rcases h with h | ⟨h, -⟩ | ⟨_, h₁, h₂⟩
    · exact h.elim
    · fin_cases e₂ <;> cases h
    · subst h₁ h₂
      decide

/-- The empty cut of `wrRun L`. -/
def cutEmpty (L : Launch) : MachineCut (wrRun L) :=
  ⟨⟨∅, Set.finite_empty, fun _ _ _ h => h⟩, fun _ _ _ _ h => h, fun _ h => absurd h (Set.notMem_empty _)⟩

/-- The cut `{W}` of `wrRun L`: `W` reads nothing, and no event comes before it. -/
def cutW (L : Launch) : MachineCut (wrRun L) :=
  ⟨⟨({0} : Set (Fin 2)), Set.finite_singleton _, fun (e e' : Fin 2) h _ => by
      rcases h with h | h
      · exact h.elim
      · fin_cases e' <;> cases h⟩,
    fun (w e : Fin 2) _ h he => absurd (h.2.symm.trans (Set.mem_singleton_iff.mp he))
      (by decide), fun e _ => wrRun_acyclic L e⟩

/-- `Exec.cutFinite_of_finite` at `wrRun L` (every launch): it has two events. -/
theorem wrRun_cutFinite (L : Launch) : (wrRun L).CutFinite :=
  @Exec.cutFinite_of_finite _ _ _ _ (wrRun L) (inferInstanceAs (Finite (Fin 2)))

/-- `Exec.reached_of_cutFinite` at `wrRun L` (every launch and event): every event lies in a cut. -/
theorem wrRun_reached (L : Launch) (e : (wrRun L).E) : Replay.Reached (wrRun L).PoKillRf e :=
  (wrRun L).reached_of_cutFinite (wrRun_cutFinite L) (wrRun_acyclic L) e

/-- **Accepted (every launch, and observations with agent `0` a device thread).** `W` is a device
step after the empty cut of `wrRun L` (since audit 106 H2, through `wrRun_reached`). -/
theorem deviceStepAfter_empty (L : Launch) (O : MachineObs wrSem ()) (hd : O.device 0) :
    (machineSpace wrSem () O).deviceStepAfter (X := wrRun L) (cutEmpty L) :=
  ⟨(0 : Fin 2), 0, wrRun_reached L _, Set.notMem_empty _, rfl, hd⟩

/-- **Accepted (every launch, and observations with agent `1` a device thread).** `R` is a device
step after the cut `{W}` of `wrRun L` (since audit 106 H2, through `wrRun_reached`). -/
theorem deviceStepAfter_W (L : Launch) (O : MachineObs wrSem ()) (hd : O.device 1) :
    (machineSpace wrSem () O).deviceStepAfter (X := wrRun L) (cutW L) :=
  ⟨(1 : Fin 2), 1, wrRun_reached L _,
    fun h => (by decide : (1 : Fin 2) ≠ 0) (Set.mem_singleton_iff.mp h), rfl, hd⟩

/-- `machineSpace_deviceStepAfter_iff` at the empty cut of `wrRun L` (every launch, and
observations with agent `0` a device thread): a cut that extends it holds `W`. -/
example (L : Launch) (O : MachineObs wrSem ()) (hd : O.device 0) : ∃ c : MachineCut (wrRun L),
    (cutEmpty L).1.1 ⊆ c.1.1 ∧ ∃ e ∈ c.1.1, e ∉ (cutEmpty L).1.1 ∧
      ∃ a, ((wrRun L).ev e).agent? = some a ∧ O.device a :=
  (machineSpace_deviceStepAfter_iff O (cutEmpty L)).1 (deviceStepAfter_empty L O hd)

/-- `machineSpace_deviceStepAfter_iff` at the cut `{W}` of `wrRun L` (every launch, and
observations with agent `1` a device thread), from right to left. -/
example (L : Launch) (O : MachineObs wrSem ()) (hd : O.device 1) :
    (machineSpace wrSem () O).deviceStepAfter (X := wrRun L) (cutW L) :=
  let ⟨c, hc⟩ := (wrRun L).exists_cut_of_reached (Set.finite_singleton (1 : Fin 2))
    fun e he => wrRun_reached L e
  (machineSpace_deviceStepAfter_iff O (cutW L)).2 ⟨c, fun x hx => by
      rw [Set.mem_singleton_iff.mp hx]
      exact c.mem_of_rf (rf_W_R L) (hc rfl),
    (1 : Fin 2), hc rfl, fun h => (by decide : (1 : Fin 2) ≠ 0) (Set.mem_singleton_iff.mp h),
    1, rfl, hd⟩

/-- `Exec.sources_closed` at `wrRun L` (every launch): `R` is a source of itself and reads from
`W`, so `W` is a source of `R`. -/
example (L : Launch) : (0 : Fin 2) ∈ Replay.sources (wrRun L).PoKillRf (1 : Fin 2) :=
  (wrRun L).sources_closed (1 : Fin 2) (.inr (.inr ⟨(), rf_W_R L⟩)) Relation.ReflTransGen.refl

/-- `Exec.sources_closed` at `stepKill L` (every launch): the kill (`false`) is a source of itself
and comes after every other event, so the exit (`true`) is a source of the kill. -/
example (L : Launch) : true ∈ Replay.sources (stepKill L).PoKillRf false :=
  (stepKill L).sources_closed false (e₂ := false) (.inr (.inl ⟨rfl, (by decide : (true : Bool) ≠ false)⟩))
    Relation.ReflTransGen.refl

/-- `Exec.exists_cut` at `wrRun L` (every launch): a cut holds `R`, and so `W`. -/
example (L : Launch) : ∃ c : MachineCut (wrRun L), (1 : Fin 2) ∈ c.1.1 ∧ (0 : Fin 2) ∈ c.1.1 :=
  let ⟨c, hc⟩ := (wrRun L).exists_cut (wrRun_cutFinite L) (wrRun_acyclic L)
    (Set.finite_singleton (1 : Fin 2))
  ⟨c, hc rfl, c.mem_of_rf (rf_W_R L) (hc rfl)⟩

/-- `Exec.acyclic_of_rf_po` at `stepKill L` (every launch; it has no reads-from). -/
theorem stepKill_acyclic (L : Launch) : (stepKill L).Acyclic :=
  (stepKill L).acyclic_of_rf_po fun _ _ _ h => False.elim h

/-- `Exec.cutFinite_of_rf_po` at `stepKill L` (every launch; it has no reads-from). -/
theorem stepKill_cutFinite (L : Launch) : (stepKill L).CutFinite :=
  (stepKill L).cutFinite_of_rf_po fun _ _ _ h => False.elim h

/-- `Exec.exists_cut` at `stepKill L` (every launch): a cut holds the exit. -/
example (L : Launch) : ∃ c : MachineCut (stepKill L), true ∈ c.1.1 :=
  let ⟨c, hc⟩ := (stepKill L).exists_cut (stepKill_cutFinite L) (stepKill_acyclic L)
    (Set.finite_singleton true)
  ⟨c, hc rfl⟩

/-- `Exec.acyclic_of_time` at `stepKill L` (every launch): the exit (`true`) at time `0`, the kill
(`false`) at time `1`. -/
example (L : Launch) : (stepKill L).Acyclic :=
  (stepKill L).acyclic_of_time (fun b : Bool => if b then 0 else 1) fun (e₁ e₂ : Bool) h => by
    rcases h with h | ⟨h, hne⟩ | ⟨_, h⟩
    · exact h.elim
    · cases e₂
      · cases e₁
        · exact absurd rfl hne
        · decide
      · exact nomatch h
    · exact h.elim

/-- `Exec.reached_of_cutFinite` at `stepKill L` (every launch and event). -/
theorem stepKill_reached (L : Launch) (e : (stepKill L).E) :
    Replay.Reached (stepKill L).PoKillRf e :=
  (stepKill L).reached_of_cutFinite (stepKill_cutFinite L) (stepKill_acyclic L) e

/-- `Exec.reached_of_rf_po` at `stepKill L` (every launch): the kill lies in a cut, which holds
every event (`MachinePrefix.eq_univ_of_kill`). -/
example (L : Launch) : ∃ c : MachineCut (stepKill L), c.1.1 = Set.univ :=
  let ⟨c, hc⟩ := (Exec.reached_iff_cut (X := stepKill L) false).1
    ((stepKill L).reached_of_rf_po (fun _ _ _ h => False.elim h) false)
  ⟨c, c.1.eq_univ_of_kill rfl hc⟩

/-- `Exec.reached_of_rf_po` at `setRun L` (every launch and event), whose uncountably many events
have no reads-from. -/
example (L : Launch) (e : (setRun L).E) : Replay.Reached (setRun L).PoKillRf e :=
  (setRun L).reached_of_rf_po (fun _ _ _ h => False.elim h) e

/-- `Exec.acyclic_of_rf_po` at `setRun L` (every launch). -/
example (L : Launch) : (setRun L).Acyclic :=
  (setRun L).acyclic_of_rf_po fun _ _ _ h => False.elim h

/-- `MachineCut.mem_of_needs` at `wrRun L` (every launch and cut): a cut that holds `R` holds `W`,
which `R` needs. -/
example (L : Launch) (c : MachineCut (wrRun L)) (h : (1 : Fin 2) ∈ c.1.1) : (0 : Fin 2) ∈ c.1.1 :=
  c.mem_of_needs (.inr (.inr ⟨(), rf_W_R L⟩)) h

/-- `MachineCut.mem_of_needs` at `stepKill L` (every launch and cut): a cut that holds the kill
holds the exit. -/
example (L : Launch) (c : MachineCut (stepKill L)) (h : false ∈ c.1.1) : true ∈ c.1.1 :=
  c.mem_of_needs (e₂ := false) (.inr (.inl ⟨rfl, (by decide : (true : Bool) ≠ false)⟩)) h

/-- `MachineCut.sources_subset` at `wrRun L` (every launch and cut that holds `R`). -/
example (L : Launch) (c : MachineCut (wrRun L)) (h : (1 : Fin 2) ∈ c.1.1) :
    Replay.sources (wrRun L).PoKillRf (1 : Fin 2) ⊆ c.1.1 :=
  c.sources_subset h

/-- `MachineCut.sources_subset` at `stepKill L` (every launch and cut that holds the kill). -/
example (L : Launch) (c : MachineCut (stepKill L)) (h : false ∈ c.1.1) :
    Replay.sources (stepKill L).PoKillRf false ⊆ c.1.1 :=
  c.sources_subset h

/-- `MachineCut.exists_replay` at the cut `{W}` of `wrRun L` and at every cut of it (every launch):
a replay order in which `W` comes before `R` whenever the cut holds `R`. -/
example (L : Launch) (c : MachineCut (wrRun L)) (h : (1 : Fin 2) ∈ c.1.1) :
    ∃ t : (wrRun L).E → ℕ, t (0 : Fin 2) < t (1 : Fin 2) :=
  let ⟨t, ht⟩ := c.exists_replay
  ⟨t, ht _ _ (.inr (.inr ⟨(), rf_W_R L⟩)) h⟩

/-- `MachineCut.exists_replay` at every cut of `stepKill L` that holds the kill (every launch): the
exit is replayed before the kill. -/
example (L : Launch) (c : MachineCut (stepKill L)) (h : false ∈ c.1.1) :
    ∃ t : (stepKill L).E → ℕ, t true < t false :=
  let ⟨t, ht⟩ := c.exists_replay
  ⟨t, ht true false (.inr (.inl ⟨rfl, (by decide : (true : Bool) ≠ false)⟩)) h⟩

/-- `Exec.exists_cut_of_sources` at `wrRun L` (every launch): the sources of `R`, two events, none
on a cycle, give a cut that holds `R`. -/
example (L : Launch) : ∃ c : MachineCut (wrRun L), (1 : Fin 2) ∈ c.1.1 :=
  let ⟨c, hc⟩ := (wrRun L).exists_cut_of_sources (Set.finite_singleton (1 : Fin 2))
    (fun e _ => wrRun_cutFinite L e) fun _ _ e' _ => wrRun_acyclic L e'
  ⟨c, hc rfl⟩

/-- `Exec.exists_cut_of_sources` at `stepKill L` (every launch): both events lie in one cut. -/
example (L : Launch) : ∃ c : MachineCut (stepKill L), Set.univ ⊆ c.1.1 :=
  (stepKill L).exists_cut_of_sources (@Set.finite_univ _ (inferInstanceAs (Finite Bool)))
    (fun e _ => stepKill_cutFinite L e) fun _ _ e' _ => stepKill_acyclic L e'

/-- `Exec.exists_cut_of_reached` at `stepKill L` (every launch): the exit and the kill lie in one
cut. -/
example (L : Launch) : ∃ c : MachineCut (stepKill L), true ∈ c.1.1 ∧ false ∈ c.1.1 :=
  let ⟨c, hc⟩ := (stepKill L).exists_cut_of_reached (s := {true, false})
    ((Set.finite_singleton false).insert true) fun e _ => stepKill_reached L e
  ⟨c, hc (Set.mem_insert _ _), hc (Set.mem_insert_of_mem _ rfl)⟩

/-- `Exec.reached_iff` at `wrRun L` (every launch): `R`'s sources are finitely many and none is on
a cycle of needs. -/
example (L : Launch) : (Replay.sources (wrRun L).PoKillRf (1 : Fin 2)).Finite ∧
    ∀ e' ∈ Replay.sources (wrRun L).PoKillRf (1 : Fin 2),
      ¬ Relation.TransGen (wrRun L).PoKillRf e' e' :=
  ((wrRun L).reached_iff _).1 (wrRun_reached L _)

/-- `Exec.cutFinite_of_rf_po` at `setRun L` (every launch), whose uncountably many events have no
reads-from: each has finitely many sources. -/
example (L : Launch) : (setRun L).CutFinite :=
  (setRun L).cutFinite_of_rf_po fun _ _ _ h => False.elim h

/-! ## Audit 106 H1: a cross-agent reads-from cycle lies in no cut -/

/-- Each agent's one access reads the location and stores `true`; the initial memory is
`false`. -/
abbrev cycSem : ThreadSem rfV where
  Prog := Unit
  TState := Unit
  init _ _ _ := ()
  step _ _ _ := .ok ((), .access [none, some true])
  initMem _ _ _ := false

/-- Agent `0`'s and agent `1`'s access, each with the reply `true`. -/
def cycEv : Fin 2 → Event rfV
  | 0 => .step 0 (.access [none, some true]) (some true)
  | 1 => .step 1 (.access [none, some true]) (some true)

/-- Each access stores `true`. -/
theorem cycEv_writes (i : Fin 2) : (cycEv i).Writes () true := by
  fin_cases i <;> exact ⟨some true, by simp, rfl⟩

/-- Each access reads the location. -/
theorem cycEv_reads (i : Fin 2) : (cycEv i).Reads () := by
  fin_cases i <;> exact ⟨none, by simp, rfl⟩

/-- The execution of `cycSem` at `L` (audit 106 finding 1, reduced to one location and two
events): no program order, and each access reads from the other's store, so each read's reply
`true` is the other's stored value, and neither can be replayed first. -/
def cycRun (L : Launch) : Exec cycSem () L where
  E := Fin 2
  ev := cycEv
  po _ _ := False
  rf w e _ := w ≠ e
  co _ _ := False
  sync _ := ∅
  land _ := none
  Φ _ := ()
  follows := by
    refine ⟨fun _ => 0, fun _ _ => (), fun a n => if a ≠ 2 ∧ 1 ≤ n then some true else none,
      ?_, ?_, ⟨⟨?_, ?_⟩, ?_⟩, ?_, ?_, ?_, ?_⟩
    · intro a
      exact ⟨rfl, by simp⟩
    · intro a n hn
      refine ⟨rfl, ?_⟩
      fin_cases a
      · have : (0 : ℕ) ≠ n := hn (0 : Fin 2) rfl
        simp [show 1 ≤ n by omega, show 1 ≤ n + 1 by omega]
      · have : (0 : ℕ) ≠ n := hn (1 : Fin 2) rfl
        simp [show 1 ≤ n by omega, show 1 ≤ n + 1 by omega]
      · simp
    · intro e e' a he he' _
      fin_cases e <;> fin_cases e'
      all_goals first
        | rfl
        | exact absurd (he.trans he'.symm) (by decide)
    · intro k hk
      fin_cases k <;> cases hk
    · intro e e' a _ _
      exact iff_of_false id (lt_irrefl _)
    · intro e a r y he
      fin_cases e
      · cases he
        exact ⟨rfl, by decide⟩
      · cases he
        exact ⟨rfl, by decide⟩
    · intro e a f he
      fin_cases e <;> cases he
    · intro e e' h
      exact h.elim
    · intro e _ he
      fin_cases e <;> cases he
  readsFrom := by
    refine ⟨fun w e ℓ h => ⟨⟨true, cycEv_writes w⟩, cycEv_reads e, h, id⟩, ?_⟩
    intro e a as y he
    have hfin : ∀ w' j i : Fin 2, i ≠ j → w' ≠ j → w' = i := by decide
    have key : ∀ i j : Fin 2, i ≠ j → ∀ w' v, w' ≠ j → (cycEv w').Writes () v →
        w' = i ∧ v = true := by
      intro i j hij w' v hw' hW
      refine ⟨hfin w' j i hij hw', ?_⟩
      obtain ⟨b, hw''⟩ : ∃ b, cycEv w' = .step b (.access [none, some true]) (some true) := by
        fin_cases w'
        exacts [⟨0, rfl⟩, ⟨1, rfl⟩]
      rw [hw''] at hW
      obtain ⟨x, hx, hv⟩ := hW
      simp only [List.mem_cons, List.not_mem_nil, or_false] at hx
      rcases hx with rfl | rfl
      · exact nomatch hv
      · exact (Option.some_inj.mp hv).symm
    fin_cases e
    · cases he
      exact ⟨fun _ => true, rfl, fun ℓ _ => .inl ⟨1, (by decide : (1 : Fin 2) ≠ 0),
        cycEv_writes 1, fun w' v hw' hv => key 1 0 (by decide) w' v hw' hv⟩⟩
    · cases he
      exact ⟨fun _ => true, rfl, fun ℓ _ => .inl ⟨0, (by decide : (0 : Fin 2) ≠ 1),
        cycEv_writes 0, fun w' v hw' hv => key 0 1 (by decide) w' v hw' hv⟩⟩

/-- Each event of `cycRun L` needs itself: it reads from the other, which reads from it. -/
theorem cyc_cycle (L : Launch) (e : (cycRun L).E) : Relation.TransGen (cycRun L).PoKillRf e e := by
  have h : ∀ i j : Fin 2, i ≠ j → (cycRun L).PoKillRf i j := fun i j hij => .inr (.inr ⟨(), hij⟩)
  have h01 : (0 : Fin 2) ≠ 1 := by decide
  have : ∀ e : Fin 2, Relation.TransGen (cycRun L).PoKillRf e e := by
    intro e
    fin_cases e
    · exact .tail (.single (h 0 1 h01)) (h 1 0 h01.symm)
    · exact .tail (.single (h 1 0 h01.symm)) (h 0 1 h01)
  exact this e

/-- **Regression (every launch).** `cycRun L` is not acyclic (`Exec.Acyclic`). -/
theorem cyc_not_acyclic (L : Launch) : ¬ (cycRun L).Acyclic :=
  fun h => h (0 : Fin 2) (cyc_cycle L _)

/-- `cycRun L` is finite, so every event has finitely many sources (`Exec.cutFinite_of_finite`). -/
theorem cyc_cutFinite (L : Launch) : (cycRun L).CutFinite :=
  @Exec.cutFinite_of_finite _ _ _ _ (cycRun L) (inferInstanceAs (Finite (Fin 2)))

/-- **Regression (every launch and event).** No cut of `cycRun L` holds either
event, though both have finitely many sources (`cyc_cutFinite`): before, the two events formed a
cut (scratch/s107/a/verify/R106-H1.lean, `R106H1.univ_cut`), through which no replay passes
(`R106H1.no_replay`). By `Exec.reached_iff`. -/
theorem cyc_not_reached (L : Launch) (e : (cycRun L).E) : ¬ Replay.Reached (cycRun L).PoKillRf e :=
  fun h => ((cycRun L).reached_iff e).1 h |>.2 e .refl (cyc_cycle L e)

/-- **Regression (every launch, observations and progress model).** `cycRun L` is
not kick-fair when a kick is in force and a device thread enabled at every cut, over finitely many
device threads (`kickFair_iff`): no device event lies in a cut. -/
theorem cyc_not_kickFair (L : Launch) (O : MachineObs cycSem ())
    (PM : ProgressModel (machineSpace cycSem () O))
    (hk : ∃ S₀ : MachineCut (cycRun L), ∀ S : MachineCut (cycRun L), S₀.1.1 ⊆ S.1.1 →
      PM.kick (cycRun L) S ∧ ∃ a, O.device a ∧ (O.prefixRunnable S.1 a ∨ O.prefixLaunchable S.1 a))
    (hagents : {a | O.device a}.Finite) : ¬ PM.KickFair (cycRun L) := fun hf =>
  let ⟨_, _, hi⟩ := (kickFair_iff hk hagents).1 hf
  let ⟨x, _, hx⟩ := @Infinite.nonempty _ hi
  cyc_not_reached L x hx

/-! ## Audit 106 H2: an event in no cut is no device step after a cut -/

/-- One agent for each natural number. -/
abbrev chainV : Vocab := { rfV with Agent := ℕ, scopeOf := fun _ _ _ => none }

/-- Each agent's one access reads the location and stores `true`; the initial memory is
`false`. -/
abbrev chainSem : ThreadSem chainV where
  Prog := Unit
  TState := Unit
  init _ _ _ := ()
  step _ _ _ := .ok ((), .access [none, some true])
  initMem _ _ _ := false

/-- Agent `n`'s access, with the reply `true`. -/
def chainEv (n : ℕ) : Event chainV := .step n (.access [none, some true]) (some true)

/-- The execution of `chainSem` at `L` (audit 106 finding 2, over one location): no program
order, and agent `n`'s access reads from agent `n + 1`'s store. -/
def chainRun (L : Launch) : Exec chainSem () L where
  E := ℕ
  ev := chainEv
  po _ _ := False
  rf w e _ := w = e + 1
  co _ _ := False
  sync _ := ∅
  land _ := none
  Φ _ := ()
  follows := by
    refine ⟨fun _ => 0, fun _ _ => (), fun _ n => if 1 ≤ n then some true else none,
      ?_, ?_, ⟨⟨?_, ?_⟩, ?_⟩, ?_, ?_, ?_, ?_⟩
    · intro a
      exact ⟨rfl, by simp⟩
    · intro a n hn
      have : (0 : ℕ) ≠ n := hn a rfl
      exact ⟨rfl, by simp [show 1 ≤ n by omega, show 1 ≤ n + 1 by omega]⟩
    · intro e e' a he he' _
      exact (Option.some_inj.mp he).trans (Option.some_inj.mp he').symm
    · intro k hk
      cases hk
    · intro e e' a _ _
      exact iff_of_false id (lt_irrefl _)
    · intro e a r y he
      cases he
      exact ⟨rfl, by simp⟩
    · intro e a f he
      cases he
    · intro e e' h
      exact h.elim
    · intro e _ he
      cases he
  readsFrom := by
    refine ⟨fun w e ℓ h => ⟨⟨true, some true, by simp, rfl⟩, ⟨none, by simp, rfl⟩,
      by omega, id⟩, ?_⟩
    intro e a as y he
    cases he
    refine ⟨fun _ => true, rfl, fun ℓ _ => .inl ⟨e + 1, rfl, ⟨some true, by simp, rfl⟩, ?_⟩⟩
    rintro w' v hw' ⟨x, hx, hv⟩
    refine ⟨hw', ?_⟩
    simp only [List.mem_cons, List.not_mem_nil, or_false] at hx
    rcases hx with rfl | rfl
    · exact nomatch hv
    · exact (Option.some_inj.mp hv).symm

/-- Agent `0` is the device thread, runnable at every cut; nothing else is observed, and no float
is decoded (`FloatDecode.rejectAll`, which rejects every float event; `chainSem` requests none, so
every execution is admitted, `chainObs_admits`). -/
abbrev chainObs : MachineObs chainSem () where
  blocked _ _ := False
  launchable _ _ := False
  complete _ := False
  mixedSize _ := False
  frozenKept _ := True
  countedSteps _ := ⊤
  card_le_countedSteps _ := le_top
  resClosed _ := True
  prefixRunnable _ _ := True
  prefixLaunchable _ _ := False
  device a := a = 0
  Word := Empty
  WordClass := Unit
  awaited _ _ := False
  memKind _ _ := .device
  wordClass _ _ := ()
  coFrFinite _ _ := True
  decode := .rejectAll
  admissible _ _ := True
  Loc := Unit
  Conflict _ _ _ _ := False
  PartialOverlap _ _ _ := False

/-- **What `chainObs` admits (audit GPU-05's rest; every launch, rules and execution).**
`machineSpace chainSem () chainObs` admits every execution: `chainObs` admits every one
(`machineSpace_admissible_of_true`), and `chainSem`'s step is an access, so it requests no float
and no event is a float event for `FloatDecode.rejectAll` to reject
(`Exec.admittedBy_of_noFloatStep`). -/
theorem chainObs_admits {L : Launch} (N : NumRules) (X : Exec chainSem () L) :
    (machineSpace chainSem () chainObs).admissible N X :=
  (machineSpace_admissible_of_true chainObs (fun _ _ => trivial) N X).2 <|
    Exec.admittedBy_of_noFloatStep _ N X fun _ _ _ _ _ h => by simp at h

/-- A kick at every cut; nothing guaranteed. -/
def chainPM : ProgressModel (machineSpace chainSem () chainObs) where
  guaranteed _ _ _ _ := False
  kick _ _ := True
  minimal := false
  memFair _ _ := False
  env := ⟨False, fun _ => True⟩
  admission := .kick

/-- **Regression (every launch and event).** No cut of `chainRun L` holds an event:
a cut that holds agent `n`'s event holds every later agent's, infinitely many. -/
theorem chain_not_reached (L : Launch) (n : ℕ) : ¬ Replay.Reached (chainRun L).PoKillRf n :=
  fun h => by
    obtain ⟨c, hc⟩ := (Exec.reached_iff_cut _).1 h
    have hall : ∀ k : ℕ, (n + k : ℕ) ∈ c.1.1 := fun k => by
      induction k with
      | zero => exact hc
      | succ k ih =>
        exact c.mem_of_rf (show (chainRun L).rf (n + k + 1 : ℕ) (n + k : ℕ) () from rfl) ih
    exact Set.infinite_of_not_bddAbove (s := {m : ℕ | n ≤ m})
      (fun ⟨b, hb⟩ => absurd (hb (show n ≤ n + b + 1 by omega)) (by omega))
      (c.1.2.1.subset fun m (hm : n ≤ m) => by
        obtain ⟨k, rfl⟩ := Nat.exists_eq_add_of_le hm
        exact hall k)

/-- At every cut of an execution `X` of `chainSem` that contains the empty cut (every cut),
`chainPM` has a kick and agent `0`, the one device thread, is runnable (every launch and
execution): `kickFair_iff`'s hypothesis `hk`. -/
theorem chainPM_kick {L : Launch} (X : Exec chainSem () L) : ∃ S₀ : MachineCut X,
    ∀ S : MachineCut X, S₀.1.1 ⊆ S.1.1 → chainPM.kick X S ∧
      ∃ a, chainObs.device a ∧ (chainObs.prefixRunnable S.1 a ∨ chainObs.prefixLaunchable S.1 a) :=
  ⟨⟨⟨∅, Set.finite_empty, fun _ _ _ h => h⟩, fun _ _ _ _ h => h,
    fun _ h => absurd h (Set.notMem_empty _)⟩, fun _ _ => ⟨trivial, 0, rfl, .inl trivial⟩⟩

/-- **Regression (every launch).** `chainRun L` is not kick-fair under `chainPM`,
which has a kick at every cut with agent `0`, the one device thread, runnable there
(`kickFair_iff`): no device event lies in a cut. Before, agent `0`'s event, outside every cut, was
a device step after each, and `chainRun L` was kick-fair (scratch/s107/a/verify/R106-H2.lean,
`R106H2.kickFair`). -/
theorem chain_not_kickFair (L : Launch) : ¬ chainPM.KickFair (chainRun L) := fun hf =>
  let ⟨_, _, hi⟩ := (kickFair_iff (chainPM_kick (chainRun L)) (Set.finite_singleton (0 : ℕ))).1 hf
  let ⟨x, _, hx⟩ := @Infinite.nonempty _ hi
  chain_not_reached L x hx

/-- `kickFair_infinite_events` at `chainRun L` (every launch), where no event lies in a cut, so
`kickFair_iff`'s hypothesis `hcut` before audit 107 H2 fails: agent `0`, the one
device thread, has one event, so `chainRun L` is not kick-fair under `chainPM`. -/
example (L : Launch) : ¬ chainPM.KickFair (chainRun L) := fun hf =>
  let ⟨_, _, hi⟩ :=
    kickFair_infinite_events (chainPM_kick (chainRun L)) (Set.finite_singleton (0 : ℕ)) hf
  @not_finite _ hi (Finite.of_injective (β := Unit) (fun _ => ()) fun x y _ =>
    Subtype.ext (Option.some_inj.mp (x.2.trans y.2.symm : some x.1 = some y.1)))

/-- `kickFair_iff` at `wrRun L` (every launch, observations and progress model with a kick in force
and a device thread enabled at every cut over finitely many device threads): `wrRun L` is finite,
so not kick-fair. -/
example (L : Launch) (O : MachineObs wrSem ()) (PM : ProgressModel (machineSpace wrSem () O))
    (hk : ∃ S₀ : MachineCut (wrRun L), ∀ S : MachineCut (wrRun L), S₀.1.1 ⊆ S.1.1 →
      PM.kick (wrRun L) S ∧ ∃ a, O.device a ∧ (O.prefixRunnable S.1 a ∨ O.prefixLaunchable S.1 a))
    (hagents : {a | O.device a}.Finite) : ¬ PM.KickFair (wrRun L) := fun hf =>
  let ⟨_, _, hi⟩ := (kickFair_iff hk hagents).1 hf
  @not_finite _ hi (Finite.of_injective (β := Fin 2) Subtype.val Subtype.val_injective)

/-- `kickFair_infinite_events` at `stepKill L` (every launch, observations and progress model with a
kick in force and a device thread enabled at every cut over finitely many device threads):
`stepKill L` is finite, so not kick-fair. -/
example (L : Launch) (O : MachineObs natSem ()) (PM : ProgressModel (machineSpace natSem () O))
    (hk : ∃ S₀ : MachineCut (stepKill L), ∀ S : MachineCut (stepKill L), S₀.1.1 ⊆ S.1.1 →
      PM.kick (stepKill L) S ∧
        ∃ a, O.device a ∧ (O.prefixRunnable S.1 a ∨ O.prefixLaunchable S.1 a))
    (hagents : {a | O.device a}.Finite) : ¬ PM.KickFair (stepKill L) := fun hf =>
  let ⟨_, _, hi⟩ := kickFair_infinite_events hk hagents hf
  @not_finite _ hi (Finite.of_injective (β := Bool) Subtype.val Subtype.val_injective)

/-- The statements of `kickFair_iff` (with its hypothesis `hcut`), `kickFair_iff_of_cutFinite` and
`kickFair_iff_reached` before audit 107 H2 (every thread semantics, program, observations,
progress model and machine execution with `kickFair_iff`'s hypotheses `hk` and `hagents`),
corollaries of `kickFair_iff`, with their right sides written out as they read then. Under `hcut`
a device thread's reached events are all its events; under `Exec.CutFinite` and `Exec.Acyclic`
every event is reached (`Exec.forall_reached_iff`, `machineSpace_reads_of_reached`). -/
example {V : Vocab} {I : ThreadSem V} {P : I.Prog} {L : Launch} {O : MachineObs I P}
    {PM : ProgressModel (machineSpace I P O)} {X : Exec I P L}
    (hk : ∃ S₀ : MachineCut X, ∀ S : MachineCut X, S₀.1.1 ⊆ S.1.1 →
      PM.kick X S ∧ ∃ a, O.device a ∧ (O.prefixRunnable S.1 a ∨ O.prefixLaunchable S.1 a))
    (hagents : {a | O.device a}.Finite) :
    ((∀ e a, (X.ev e).agent? = some a → O.device a → Replay.Reached X.PoKillRf e) →
      (PM.KickFair X ↔ ∃ a, O.device a ∧ Infinite {e // (X.ev e).agent? = some a})) ∧
    (X.CutFinite → X.Acyclic →
      (PM.KickFair X ↔ ∃ a, O.device a ∧ Infinite {e // (X.ev e).agent? = some a})) ∧
    (PM.KickFair X ↔
      ∃ a, O.device a ∧ Infinite {e // (X.ev e).agent? = some a ∧ Replay.Reached X.PoKillRf e}) :=
  ⟨fun hcut => (kickFair_iff hk hagents).trans <| exists_congr fun a => and_congr_right fun ha =>
      (Equiv.subtypeEquivRight
        (p := fun e => (X.ev e).agent? = some a ∧ Replay.Reached X.PoKillRf e)
        (q := fun e => (X.ev e).agent? = some a)
        fun e => ⟨And.left, fun h => ⟨h, hcut e a h ha⟩⟩).infinite_iff,
    fun hX hA => (kickFair_iff hk hagents).trans <| exists_congr fun a => and_congr_right fun _ =>
      (machineSpace_reads_of_reached O (X.forall_reached_iff.2 ⟨hX, hA⟩)).2.2.1 a,
    kickFair_iff hk hagents⟩

/-! ## Audit 107 H2: started, infinite runs and kills read the reached events -/

/-- **Regression (every launch and observations).** No agent of `chainRun L` has
started in `machineSpace`, and `chainRun L` is no infinite run there: none of its events lies in a
cut (`chain_not_reached`). Before, `started` and `infiniteRun` read every event, and `chainRun L`
was an infinite run in which every agent had started (scratch/s108/a/verify/R107-H2.lean). -/
theorem chain_not_started_infiniteRun (L : Launch) (O : MachineObs chainSem ()) :
    (∀ a, ¬ (machineSpace chainSem () O).started (chainRun L) a) ∧
      ¬ (machineSpace chainSem () O).infiniteRun (chainRun L) :=
  ⟨fun _ ⟨e, _, he⟩ => chain_not_reached L e he,
    fun (h : Infinite {e // Replay.Reached (chainRun L).PoKillRf e}) =>
      let ⟨x⟩ := @Infinite.nonempty _ h
      chain_not_reached L x.1 x.2⟩

/-- `chainRun L` is maximal in `machineSpace` (every launch and observations): no agent has
started, so none is runnable (`chain_not_started_infiniteRun`). Before audit 107 H2 it was maximal
as an infinite run. -/
example (L : Launch) (O : MachineObs chainSem ()) :
    ExecSpace.Exec.Maximal (S := machineSpace chainSem () O) (L := L) (chainRun L) :=
  .inr (.inr fun a h => (chain_not_started_infiniteRun L O).1 a h.1)

/-- `cycRun`'s two accesses, then the kill. -/
def cycKillEv : Fin 3 → Event rfV
  | 0 => .step 0 (.access [none, some true]) (some true)
  | 1 => .step 1 (.access [none, some true]) (some true)
  | 2 => .kill

/-- Each access of `cycKillEv` stores `true`, and only `true`. -/
theorem cycKillEv_writes (i : Fin 3) (hi : i ≠ 2) :
    (cycKillEv i).Writes () true ∧ ∀ v, (cycKillEv i).Writes () v → v = true := by
  obtain ⟨b, hb⟩ : ∃ b, cycKillEv i = .step b (.access [none, some true]) (some true) := by
    fin_cases i
    exacts [⟨0, rfl⟩, ⟨1, rfl⟩, absurd rfl hi]
  rw [hb]
  refine ⟨⟨some true, by simp, rfl⟩, fun v ⟨x, hx, hv⟩ => ?_⟩
  simp only [List.mem_cons, List.not_mem_nil, or_false] at hx
  rcases hx with rfl | rfl
  · exact nomatch hv
  · exact (Option.some_inj.mp hv).symm

/-- The execution of `cycSem` at `L` whose events are `cycRun L`'s two accesses, each reading from
the other's store, at the times `0` and `1`, then the kill at the time `2`. -/
def cycKill (L : Launch) : Exec cycSem () L where
  E := Fin 3
  ev := cycKillEv
  po _ _ := False
  rf w e _ := w ≠ e ∧ w ≠ 2 ∧ e ≠ 2
  co _ _ := False
  sync _ := ∅
  land _ := none
  Φ _ := ()
  follows := by
    refine ⟨Fin.val, fun _ _ => (),
      fun a n => if (a = 0 ∧ 1 ≤ n) ∨ (a = 1 ∧ 2 ≤ n) then some true else none,
      ?_, ?_, ⟨.of_injective Fin.val_injective, ?_⟩, ?_, ?_, ?_, ?_⟩
    · intro a
      exact ⟨rfl, by simp⟩
    · intro a n hn
      refine ⟨rfl, ?_⟩
      fin_cases a
      · have : (0 : ℕ) ≠ n := hn (0 : Fin 3) rfl
        simp [show 1 ≤ n by omega, show 1 ≤ n + 1 by omega]
      · have : (1 : ℕ) ≠ n := hn (1 : Fin 3) rfl
        by_cases h : 2 ≤ n
        · simp [h, show 2 ≤ n + 1 by omega]
        · simp [h, show ¬ 2 ≤ n + 1 by omega]
      · simp
    · intro e e' a he he'
      fin_cases e <;> fin_cases e'
      all_goals first
        | exact iff_of_false id (lt_irrefl _)
        | exact absurd (he.trans he'.symm) (by decide)
    · intro e a r y he
      fin_cases e
      · cases he
        exact ⟨rfl, by decide⟩
      · cases he
        exact ⟨rfl, by decide⟩
      · cases he
    · intro e a f he
      fin_cases e <;> cases he
    · intro e e' h
      exact h.elim
    · intro e e' he hne
      fin_cases e <;> fin_cases e'
      all_goals first
        | exact absurd rfl hne
        | decide
        | cases he
  readsFrom := by
    refine ⟨fun w e ℓ ⟨hne, hw, he⟩ => ⟨⟨true, (cycKillEv_writes w hw).1⟩, ?_, hne, id⟩, ?_⟩
    · obtain ⟨b, hb⟩ : ∃ b, cycKillEv e = .step b (.access [none, some true]) (some true) := by
        fin_cases e
        exacts [⟨0, rfl⟩, ⟨1, rfl⟩, absurd rfl he]
      rw [hb]
      exact ⟨none, by simp, rfl⟩
    intro e a as y he
    have hfin : ∀ i j w' : Fin 3, i ≠ j → i ≠ 2 → j ≠ 2 → w' ≠ j → w' ≠ 2 → w' = i := by decide
    have key : ∀ i j : Fin 3, i ≠ j → i ≠ 2 → j ≠ 2 → ∀ w' v, w' ≠ j ∧ w' ≠ 2 ∧ j ≠ 2 →
        (cycKillEv w').Writes () v → w' = i ∧ v = true :=
      fun i j hij hi hj w' v ⟨hw', hw'2, _⟩ hW =>
        ⟨hfin i j w' hij hi hj hw' hw'2, (cycKillEv_writes w' hw'2).2 v hW⟩
    fin_cases e
    · cases he
      exact ⟨fun _ => true, rfl, fun ℓ _ => .inl ⟨1,
        (by decide : (1 : Fin 3) ≠ 0 ∧ (1 : Fin 3) ≠ 2 ∧ (0 : Fin 3) ≠ 2),
        (cycKillEv_writes 1 (by decide)).1,
        fun w' v hw' hv => key 1 0 (by decide) (by decide) (by decide) w' v hw' hv⟩⟩
    · cases he
      exact ⟨fun _ => true, rfl, fun ℓ _ => .inl ⟨0,
        (by decide : (0 : Fin 3) ≠ 1 ∧ (0 : Fin 3) ≠ 2 ∧ (1 : Fin 3) ≠ 2),
        (cycKillEv_writes 0 (by decide)).1,
        fun w' v hw' hv => key 0 1 (by decide) (by decide) (by decide) w' v hw' hv⟩⟩
    · cases he

/-- **Regression (every launch and observations).** `cycKill L` has the kill and is
not killed in `machineSpace`: its two accesses need each other, so no cut holds them, and a cut
that holds the kill holds every event (`machineSpace_killed_iff_acyclic`). So killed is not having
the kill event (`machineSpace_killed_iff_kill` without its hypothesis `hA`), and the killed
alternative of maximality fails at `cycKill L`. Before, killed was having the kill event
(scratch/s108/a/verify/R107-H2.lean). -/
theorem cycKill_not_killed (L : Launch) (O : MachineObs cycSem ()) :
    (cycKill L).ev (2 : Fin 3) = .kill ∧ ¬ (machineSpace cycSem () O).killed (cycKill L) ∧
      ¬ ((machineSpace cycSem () O).killed (cycKill L) ↔ ∃ e, (cycKill L).ev e = .kill) := by
  have h01 : (cycKill L).PoKillRf (0 : Fin 3) (1 : Fin 3) :=
    .inr (.inr ⟨(), (by decide : (0 : Fin 3) ≠ 1 ∧ (0 : Fin 3) ≠ 2 ∧ (1 : Fin 3) ≠ 2)⟩)
  have h10 : (cycKill L).PoKillRf (1 : Fin 3) (0 : Fin 3) :=
    .inr (.inr ⟨(), (by decide : (1 : Fin 3) ≠ 0 ∧ (1 : Fin 3) ≠ 2 ∧ (0 : Fin 3) ≠ 2)⟩)
  have hn : ¬ (machineSpace cycSem () O).killed (cycKill L) := fun h =>
    ((machineSpace_killed_iff_acyclic O _).1 h).2 (0 : Fin 3) (.tail (.single h01) h10)
  exact ⟨rfl, hn, fun h => hn (h.2 ⟨(2 : Fin 3), rfl⟩)⟩

/-! ## Audit 108 M4: killed is the old kill predicate with no cycle of needs -/

/-- **Regression (every launch and observations).** The kill predicate before
audit 107 H2 holds of `cycKill L` (`Exec.killedRaw_iff`: it has the kill `2`), with no
acyclicity asked, while `cycKill L` is not killed (`cycKill_not_killed`); so it has a cycle of
needs (`machineSpace_killed_iff_raw`), and killed is that predicate with no such cycle, not that
predicate alone. -/
theorem cycKill_killedRaw (L : Launch) (O : MachineObs cycSem ()) :
    (Finite (cycKill L).E ∧ ∃ k, (cycKill L).ev k = .kill ∧ ∀ e, ¬ (cycKill L).po k e) ∧
      ¬ (machineSpace cycSem () O).killed (cycKill L) ∧ ¬ (cycKill L).Acyclic :=
  have hraw := (Exec.killedRaw_iff (cycKill L)).2 ⟨(2 : Fin 3), rfl⟩
  ⟨hraw, (cycKill_not_killed L O).2.1,
    fun hA => (cycKill_not_killed L O).2.1 ((machineSpace_killed_iff_raw O _).2 ⟨hraw, hA⟩)⟩

/-- `Exec.killedRaw_iff` and `machineSpace_killed_iff_raw` at `stepKill L` (every launch): it has
the kill `false` and no cycle of needs (`stepKill_acyclic`), so the old kill predicate holds and
`stepKill L` is killed under `natObs`. -/
example (L : Launch) :
    (Finite (stepKill L).E ∧ ∃ k, (stepKill L).ev k = .kill ∧ ∀ e, ¬ (stepKill L).po k e) ∧
      (machineSpace natSem () natObs).killed (stepKill L) :=
  have hraw := (Exec.killedRaw_iff (stepKill L)).2 ⟨false, rfl⟩
  ⟨hraw, (machineSpace_killed_iff_raw natObs (stepKill L)).2 ⟨hraw, stepKill_acyclic L⟩⟩

/-! ## Audit 108 M5: the counted steps bound the reached agents' events -/

/-- `chainObs` counting the reached agents' events, the least count that
`MachineObs.card_le_countedSteps` allows. -/
noncomputable abbrev chainObs0 : MachineObs chainSem () :=
  { chainObs with
    countedSteps := fun X => ENat.card {e // (X.ev e).agent?.isSome ∧ Replay.Reached X.PoKillRf e}
    card_le_countedSteps := fun _ => le_rfl }

/-- Every event of `chainRun L` is an agent step, one per natural number (every launch). -/
theorem chain_agentEvents_infinite (L : Launch) :
    Infinite {e // ((chainRun L).ev e).agent?.isSome} :=
  Infinite.of_injective (fun n : ℕ => (⟨n, rfl⟩ : {e // ((chainRun L).ev e).agent?.isSome}))
    fun _ _ h => congrArg Subtype.val h

/-- **Regression (every launch).** `chainObs0` counts `0` steps of `chainRun L`,
none of whose events is reached (`chain_not_reached`), though it has infinitely many agent events
(`chain_agentEvents_infinite`); no agent of it has started and it is no infinite run
(`chain_not_started_infiniteRun`). Before, the counted steps bounded every agent event, so every
observation counted `⊤` steps of `chainRun L` and no finite step bound of U held of a
specification with it among its executions (scratch/s109/a/verify/R108-M5.lean). -/
theorem chain_counted_zero (L : Launch) :
    chainObs0.countedSteps (chainRun L) = 0 ∧
      ENat.card {e // ((chainRun L).ev e).agent?.isSome} = ⊤ ∧
      (∀ a, ¬ (machineSpace chainSem () chainObs0).started (chainRun L) a) ∧
      ¬ (machineSpace chainSem () chainObs0).infiniteRun (chainRun L) :=
  ⟨(ENat.card_eq_zero_iff_empty _).2 ⟨fun x => chain_not_reached L x.1 x.2.2⟩,
    have := chain_agentEvents_infinite L
    ENat.card_eq_top_of_infinite, chain_not_started_infiniteRun L chainObs0⟩

/-- `Exec.card_reachedAgentEvents_le` at `chainRun L` (every launch), where it is strict: `0`
reached agent events, infinitely many in all (`chain_counted_zero`). -/
example (L : Launch) :
    ENat.card {e // ((chainRun L).ev e).agent?.isSome ∧ Replay.Reached (chainRun L).PoKillRf e} ≤
      ENat.card {e // ((chainRun L).ev e).agent?.isSome} :=
  (chainRun L).card_reachedAgentEvents_le

/-- `Exec.card_reachedAgentEvents_le` at `stepKill L` (every launch). -/
example (L : Launch) :
    ENat.card {e // ((stepKill L).ev e).agent?.isSome ∧ Replay.Reached (stepKill L).PoKillRf e} ≤
      ENat.card {e // ((stepKill L).ev e).agent?.isSome} :=
  (stepKill L).card_reachedAgentEvents_le

/-- `Exec.card_reachedAgentEvents_eq` at `stepKill L` (every launch), every event of which is
reached (`stepKill_reached`): its agent event, the exit step, is counted either way. -/
example (L : Launch) :
    ENat.card {e // ((stepKill L).ev e).agent?.isSome ∧ Replay.Reached (stepKill L).PoKillRf e} =
      ENat.card {e // ((stepKill L).ev e).agent?.isSome} :=
  (stepKill L).card_reachedAgentEvents_eq (stepKill_reached L)

/-! ## Audit 107 M5: finite sets of events lie in prefixes closed under the reads' sources -/

/-- `Exec.exists_prefix` at `cycRun L` (every launch), which is not acyclic (`cyc_not_acyclic`), so
no cut holds an event (`cyc_not_reached`): its two events lie in one prefix closed under the reads'
sources. -/
example (L : Launch) : ∃ p : MachinePrefix (cycRun L), Set.univ ⊆ p.1 ∧
    ∀ w e ℓ, (cycRun L).rf w e ℓ → e ∈ p.1 → w ∈ p.1 :=
  (cycRun L).exists_prefix (cyc_cutFinite L) (@Set.finite_univ _ (inferInstanceAs (Finite (Fin 2))))

/-- `Exec.exists_prefix` at `wrRun L` (every launch): `R` lies in a prefix closed under the reads'
sources, which so holds `W`. -/
example (L : Launch) : ∃ p : MachinePrefix (wrRun L), (0 : Fin 2) ∈ p.1 ∧ (1 : Fin 2) ∈ p.1 :=
  let ⟨p, hs, hrf⟩ := (wrRun L).exists_prefix (wrRun_cutFinite L) (Set.finite_singleton (1 : Fin 2))
  ⟨p, hrf _ _ () (rf_W_R L) (hs rfl), hs rfl⟩

/-- `Exec.exists_prefix_of_sources` at `wrRun L` (every launch): `R` has finitely many sources, so
it lies in a prefix closed under the reads' sources, which so holds `W`, and which lies among `R`'s
sources. -/
example (L : Launch) : ∃ p : MachinePrefix (wrRun L), (0 : Fin 2) ∈ p.1 ∧ (1 : Fin 2) ∈ p.1 ∧
    p.1 ⊆ Replay.sources (wrRun L).PoKillRf (1 : Fin 2) :=
  let ⟨p, hs, hrf, hsub⟩ := (wrRun L).exists_prefix_of_sources (Set.finite_singleton (1 : Fin 2))
    fun e _ => wrRun_cutFinite L e
  ⟨p, hrf _ _ () (rf_W_R L) (hs rfl), hs rfl, fun x hx => by
    obtain ⟨_, hi, h⟩ := Set.mem_iUnion₂.mp (hsub hx)
    rwa [Set.mem_singleton_iff.mp hi] at h⟩

/-- `Exec.exists_prefix_of_sources` at `cycRun L` (every launch), which is not acyclic: the event
`0` has finitely many sources (`cyc_cutFinite`), so it lies in a prefix closed under the reads'
sources, which so holds the event `1`, the store `0` reads from. -/
example (L : Launch) : ∃ p : MachinePrefix (cycRun L), (0 : Fin 2) ∈ p.1 ∧ (1 : Fin 2) ∈ p.1 :=
  let ⟨p, hs, hrf, _⟩ := (cycRun L).exists_prefix_of_sources (Set.finite_singleton (0 : Fin 2))
    fun e _ => cyc_cutFinite L e
  ⟨p, hs rfl, hrf (1 : Fin 2) (0 : Fin 2) () (by decide : (1 : Fin 2) ≠ 0) (hs rfl)⟩

/-- `Exec.forall_reached_iff` at `wrRun L` (every launch), from right to left: every event has
finitely many sources and none needs itself, so every event lies in a cut. -/
example (L : Launch) : ∀ e, Replay.Reached (wrRun L).PoKillRf e :=
  (wrRun L).forall_reached_iff.2 ⟨wrRun_cutFinite L, wrRun_acyclic L⟩

/-- `Exec.forall_reached_iff` at `cycRun L` (every launch), from left to right: `cycRun L` is not
acyclic (`cyc_not_acyclic`), so not every event lies in a cut. -/
example (L : Launch) : ¬ ∀ e, Replay.Reached (cycRun L).PoKillRf e :=
  fun h => cyc_not_acyclic L ((cycRun L).forall_reached_iff.1 h).2

/-- `machineSpace_reads_of_reached` at `wrRun L` (every launch and observations), every event of
which lies in a cut (`wrRun_reached`): `W`'s agent `0` has started, and the run, of two events,
is not infinite. -/
example (L : Launch) (O : MachineObs wrSem ()) :
    (machineSpace wrSem () O).started (wrRun L) (0 : Fin 3) ∧
      ¬ (machineSpace wrSem () O).infiniteRun (wrRun L) :=
  let h := machineSpace_reads_of_reached O (wrRun_reached L)
  ⟨(h.1 (0 : Fin 3)).2 ⟨(0 : Fin 2), rfl⟩, fun hi =>
    not_finite_iff_infinite.mpr (h.2.2.2.1.1 hi) (inferInstanceAs (Finite (Fin 2)))⟩

/-! ## BUGS.md B155: an infinite execution with finitely many sources and no reached event -/

/-- Agent `1`'s access is the event `0`; agent `0`'s accesses are the events `n + 1`. -/
def cycInfEv : ℕ → Event chainV
  | 0 => .step 1 (.access [none, some true]) (some true)
  | _ + 1 => .step 0 (.access [none, some true]) (some true)

/-- Each access of `cycInfEv` stores `true`. -/
theorem cycInfEv_writes (n : ℕ) : (cycInfEv n).Writes () true := by
  rcases n with _ | n <;> exact ⟨some true, by simp, rfl⟩

/-- Each access of `cycInfEv` stores only `true`. -/
theorem cycInfEv_writes_eq (n : ℕ) (v : Bool) (h : (cycInfEv n).Writes () v) : v = true := by
  obtain ⟨b, hb⟩ : ∃ b, cycInfEv n = .step b (.access [none, some true]) (some true) := by
    rcases n with _ | n
    exacts [⟨1, rfl⟩, ⟨0, rfl⟩]
  rw [hb] at h
  obtain ⟨x, hx, hv⟩ := h
  simp only [List.mem_cons, List.not_mem_nil, or_false] at hx
  rcases hx with rfl | rfl
  · exact nomatch hv
  · exact (Option.some_inj.mp hv).symm

/-- Each access of `cycInfEv` reads the location. -/
theorem cycInfEv_reads (n : ℕ) : (cycInfEv n).Reads () := by
  rcases n with _ | n <;> exact ⟨none, by simp, rfl⟩

/-- The execution of `chainSem` at `L` (BUGS.md B155): agent `1`'s access (the event `0`) and agent
`0`'s first access (the event `1`) read from each other, and each later access of agent `0` reads
from the one before it; program order is the order of agent `0`'s accesses. -/
def cycInf (L : Launch) : Exec chainSem () L where
  E := ℕ
  ev := cycInfEv
  po e e' := 1 ≤ e ∧ e < e'
  rf w e _ := (w = 1 ∧ e = 0) ∨ e = w + 1
  co _ _ := False
  sync _ := ∅
  land _ := none
  Φ _ := ()
  follows := by
    refine ⟨fun e => e - 1, fun _ _ => (), fun a n => if a ≤ 1 ∧ 1 ≤ n then some true else none,
      ?_, ?_, ⟨⟨?_, ?_⟩, ?_⟩, ?_, ?_, ?_, ?_⟩
    · intro a
      exact ⟨rfl, by simp⟩
    · intro a n hn
      refine ⟨rfl, ?_⟩
      by_cases ha : a ≤ 1
      · have hn' : 1 ≤ n := by
          rcases Nat.le_one_iff_eq_zero_or_eq_one.mp ha with rfl | rfl
          · exact absurd (Nat.add_sub_cancel n 1) (hn (n + 1) rfl)
          · have h0 : 0 - 1 ≠ n := hn 0 rfl
            omega
        simp [ha, hn', show 1 ≤ n + 1 by omega]
      · simp [ha]
    · intro e e' a he he' h
      rcases e with _ | e <;> rcases e' with _ | e'
      · rfl
      · exact absurd (Option.some_inj.mp (he.trans he'.symm : some (1 : ℕ) = some 0)) (by decide)
      · exact absurd (Option.some_inj.mp (he.trans he'.symm : some (0 : ℕ) = some 1)) (by decide)
      · have h' : e + 1 - 1 = e' + 1 - 1 := h
        omega
    · intro k hk
      rcases k with _ | k <;> cases hk
    · intro e e' a he he'
      rcases e with _ | e <;> rcases e' with _ | e'
      · exact iff_of_false (fun h : 1 ≤ 0 ∧ 0 < 0 => absurd h.1 (by decide)) (lt_irrefl _)
      · exact absurd (Option.some_inj.mp (he.trans he'.symm : some (1 : ℕ) = some 0)) (by decide)
      · exact absurd (Option.some_inj.mp (he.trans he'.symm : some (0 : ℕ) = some 1)) (by decide)
      · show 1 ≤ e + 1 ∧ e + 1 < e' + 1 ↔ e + 1 - 1 < e' + 1 - 1
        constructor
        · intro h
          omega
        · intro h
          omega
    · intro e a r y he
      rcases e with _ | e
      · cases he
        exact ⟨rfl, by simp⟩
      · cases he
        exact ⟨rfl, by simp⟩
    · intro e a f he
      rcases e with _ | e <;> cases he
    · intro e e' h
      obtain ⟨h1, h2⟩ := h
      obtain ⟨n, rfl⟩ : ∃ n, e = n + 1 := ⟨e - 1, by omega⟩
      obtain ⟨m, rfl⟩ : ∃ m, e' = m + 1 := ⟨e' - 1, by omega⟩
      exact ⟨0, rfl, rfl⟩
    · intro e _ he
      rcases e with _ | e <;> cases he
  readsFrom := by
    refine ⟨fun w e ℓ h => ⟨⟨true, cycInfEv_writes w⟩, cycInfEv_reads e, ?_, ?_⟩, ?_⟩
    · rcases h with ⟨rfl, rfl⟩ | rfl <;> omega
    · rintro ⟨_, h'⟩
      rcases h with ⟨rfl, rfl⟩ | rfl <;> omega
    intro e a as y he
    rcases e with _ | e
    · cases he
      refine ⟨fun _ => true, rfl, fun ℓ _ => .inl ⟨1, .inl ⟨rfl, rfl⟩, cycInfEv_writes 1, ?_⟩⟩
      intro w' v hw' hW
      refine ⟨?_, cycInfEv_writes_eq w' v hW⟩
      rcases hw' with ⟨rfl, -⟩ | h
      · rfl
      · omega
    · cases he
      refine ⟨fun _ => true, rfl, fun ℓ _ => .inl ⟨e, .inr rfl, cycInfEv_writes e, ?_⟩⟩
      intro w' v hw' hW
      refine ⟨?_, cycInfEv_writes_eq w' v hW⟩
      rcases hw' with ⟨-, h⟩ | h
      · omega
      · omega

/-- Every need of `cycInf L` goes to an event at most the larger of its target and `1`. -/
theorem cycInf_needs_le (L : Launch) {e' e : ℕ} (h : (cycInf L).PoKillRf e' e) : e' ≤ max e 1 := by
  rcases h with ⟨_, h⟩ | ⟨hk, _⟩ | ⟨_, ⟨h, _⟩ | h⟩
  · exact le_max_iff.2 (.inl (Nat.le_of_lt h))
  · rcases e with _ | e <;> cases hk
  · exact le_max_iff.2 (.inr (Nat.le_of_eq h))
  · exact le_max_iff.2 (.inl (by omega))

/-- **`cycInf L` has finitely many sources at each event** (B155; every launch): each source of
`e` is at most the larger of `e` and `1` (`cycInf_needs_le`). -/
theorem cycInf_cutFinite (L : Launch) : (cycInf L).CutFinite := fun (e : ℕ) =>
  (Set.finite_Iic (max e 1)).subset fun (e' : ℕ)
    (h : Relation.ReflTransGen (cycInf L).PoKillRf e' e) => by
    show e' ≤ max e 1
    induction h using Relation.ReflTransGen.head_induction_on with
    | refl => exact le_max_left e 1
    | head hac _ ih => exact (cycInf_needs_le L hac).trans (max_le ih (le_max_right e 1))

/-- The event `0` of `cycInf L` needs itself: it reads from the event `1`, which reads from it. -/
theorem cycInf_cycle (L : Launch) : Relation.TransGen (cycInf L).PoKillRf (0 : ℕ) (0 : ℕ) :=
  .tail (.single (.inr (.inr ⟨(), .inr rfl⟩))) (.inr (.inr ⟨(), .inl ⟨rfl, rfl⟩⟩))

/-- **Regression (B155; every launch).** `cycInf L` is not acyclic (`Exec.Acyclic`). -/
theorem cycInf_not_acyclic (L : Launch) : ¬ (cycInf L).Acyclic :=
  fun h => h (0 : ℕ) (cycInf_cycle L)

/-- **Regression (B155; every launch and event).** No cut of `cycInf L` holds an event, though
each has finitely many sources (`cycInf_cutFinite`): the event `0`, which needs itself
(`cycInf_cycle`), is a source of every event. By `Exec.reached_iff`. -/
theorem cycInf_not_reached (L : Launch) (e : ℕ) : ¬ Replay.Reached (cycInf L).PoKillRf e := by
  have h0 : Relation.ReflTransGen (cycInf L).PoKillRf (0 : ℕ) e := by
    rcases e with _ | _ | e
    · exact .refl
    · exact .single (.inr (.inr ⟨(), .inr rfl⟩))
    · exact .tail (.single (.inr (.inr ⟨(), .inr rfl⟩)))
        (.inl (show 1 ≤ 1 ∧ 1 < e + 2 from ⟨le_rfl, by omega⟩))
  exact fun h => (((cycInf L).reached_iff e).1 h).2 (0 : ℕ) h0 (cycInf_cycle L)

/-- **Regression (BUGS.md B155; every launch and observations).** `cycInf L`
has finitely many sources at each event (`cycInf_cutFinite`), is not acyclic, and agent `0`, the
one device thread of `chainObs`, has infinitely many events, none of them in a cut, so it is not
infinite in `machineSpace`. Under `chainPM`, with a kick and agent `0` runnable at every cut,
`cycInf L` is not kick-fair (`kickFair_iff`), so the statement of `kickFair_iff` before round 107,
with `Exec.CutFinite` as its only extra hypothesis and every event of agent `0` counted, fails
here: its right side holds and its left side does not. -/
theorem cycInf_old_kickFair_iff_fails (L : Launch) (O : MachineObs chainSem ()) :
    (cycInf L).CutFinite ∧ ¬ (cycInf L).Acyclic ∧
      Infinite {e // ((cycInf L).ev e).agent? = some (0 : ℕ)} ∧
      ¬ (machineSpace chainSem () O).infinite (cycInf L) (0 : ℕ) ∧
      ¬ (chainPM.KickFair (cycInf L) ↔
        ∃ a, chainObs.device a ∧ Infinite {e // ((cycInf L).ev e).agent? = some a}) := by
  have hi : Infinite {e // ((cycInf L).ev e).agent? = some (0 : ℕ)} :=
    Infinite.of_injective (fun n : ℕ => (⟨n + 1, rfl⟩ : {e // ((cycInf L).ev e).agent? = some 0}))
      fun _ _ h => Nat.succ_injective (congrArg Subtype.val h)
  have hr : ∀ a,
      ¬ Infinite {e // ((cycInf L).ev e).agent? = some a ∧ Replay.Reached (cycInf L).PoKillRf e} :=
    fun _ h => let ⟨x⟩ := @Infinite.nonempty _ h; cycInf_not_reached L x.1 x.2.2
  refine ⟨cycInf_cutFinite L, cycInf_not_acyclic L, hi, hr 0, fun h => ?_⟩
  obtain ⟨a, _, ha⟩ :=
    (kickFair_iff (chainPM_kick (cycInf L)) (Set.finite_singleton (0 : ℕ))).1 (h.2 ⟨0, rfl, hi⟩)
  exact hr a ha

end GPUCore.Tests.MachineCut
