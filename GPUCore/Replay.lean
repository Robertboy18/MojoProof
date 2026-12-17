module

public import Mathlib.Logic.Relation
public import Mathlib.Data.Set.Finite.Lattice
import Mathlib.Data.Set.Card
import Mathlib.Data.Fintype.Powerset
import Mathlib.Order.Preorder.Finite

/-!
# Sources, cuts and reached events of a prerequisite relation

One closure and cut theory (B157), for every type `E` of events and every relation
`N : E → E → Prop` of "needed before": `N e' e` says that the event `e` needs `e'` before it. Each
model supplies its own relation: GPUCore/Progress.lean's machine executions take program order, the
kill after every other event and the reads' sources (`Exec.PoKillRf`); GPUCore/PTX95.lean's
candidates theirs. Before audit 108 M6 the two models each defined their sources, cuts and reached
events, with parallel proofs.

* `sources N e`: `e` and every event from which a chain of `N` steps leads to `e`; closed downwards
  under `N` (`sources_closed`), and inside every set closed downwards under `N` that holds `e`
  (`sources_subset_of_closed`).
* `IsCut N s`: `s` is finite, closed downwards under `N`, and none of its events needs itself
  through a chain of `N` steps. A cut holds the sources of its events (`IsCut.sources_subset`).
* `IsCut.exists_numbering`: on a cut, a numbering of the events, `ℕ`-valued, that
  every `N` edge into the cut increases. It is a numbering consistent with `N`, and only that: it
  is an operational replay of the cut (an order in which its events can be executed one at a time)
  only as far as `N` holds every ordering an execution must respect. An ordering that `N` leaves
  out, a barrier's arrivals before its wait say, the numbering need not keep.
* `Reached N e`: some cut holds `e`. `reached_iff`: exactly when `e` has finitely many sources and
  none of them needs itself; `exists_isCut_of_sources` and `exists_isCut_of_reached` put finitely
  many such events in one cut; `forall_reached_iff`: every event is reached exactly when every
  event has finitely many sources and no event needs itself; `not_reached_of_cycle`,
  `Reached.of_rel` (reached events are closed downwards), `reached_of_time`.
* `exists_closed_of_sources` (audit 107 M5's content, with no acyclicity): the sources of finitely
  many events, each with finitely many, form a finite set closed downwards under `N` that holds
  them.
* `IsCut.mono`, `Reached.mono`, `sources_mono`: a relation with more edges has larger sources and
  fewer cuts and reached events.
* `IsMaxCut N s`: `s` is a cut that no event extends, a replay that stopped
  because nothing more could be performed. `IsMaxCut.mem`: every maximal cut holds each event all
  of whose `N` predecessors it holds (an event with none included), since with it the cut is still
  a cut (`IsCut.insert`). `IsCut.subset_maxCut` (every type of events and relation,
  no finiteness asked): every cut lies in every maximal cut, so a reached event is in every maximal
  cut (`Reached.mem_maxCut`), every maximal cut is the set of reached events
  (`IsMaxCut.eq_reached`), and any two maximal cuts are equal. So every replay that ends in a
  maximal cut performs every reached event. A replay that stops part way need not, since the empty
  set is a cut, and neither need one that never stops: with no dependencies on
  `ℕ`, the run `1, 2, 3, …` never stops and never performs the reached event `0`, and there is no
  maximal cut (GPUCoreTest/Replay.lean's `free_run_omits_zero` and `free_no_maxCut`).
  `IsCut.exists_maxCut`: on a finite type of events every cut lies in a maximal one, so there
  `reached_iff_forall_maxCut`: an event is reached exactly when every maximal cut holds it. The
  converse direction needs a maximal cut to exist, and on an infinite type there may be none
  (GPUCoreTest/Replay.lean's `opt_no_maxCut`, an unreached event that every maximal cut holds,
  vacuously).
* `IsCut.union`: two cuts' union is a cut. `reached_iff_forall_extends` (every type
  of events and relation, no finiteness asked): an event is reached exactly when every cut lies in
  a cut that holds it, so wherever a replay has got to, a reached event can still be performed;
  that a replay that never stops does perform it does not follow (`free_run_omits_zero`).
-/

@[expose] public section

namespace GPUCore.Replay

universe u

variable {E : Type u}

/-- `sources N e`: the event `e` and every event from which a chain of `N` steps leads to `e`, the
events that `e` needs before it, directly or through others. -/
def sources (N : E → E → Prop) (e : E) : Set E :=
  {e' | Relation.ReflTransGen N e' e}

/-- `IsCut N s`: the set `s` of events is a cut of the relation `N`: it is finite,
closed downwards under `N` (with each event, every event it needs), and none of its events needs
itself through a chain of `N` steps. -/
structure IsCut (N : E → E → Prop) (s : Set E) : Prop where
  /-- A cut has finitely many events. -/
  finite : s.Finite
  /-- A cut holds every event that one of its events needs. -/
  closed : ∀ ⦃e₁ e₂ : E⦄, N e₁ e₂ → e₂ ∈ s → e₁ ∈ s
  /-- No event of a cut needs itself through a chain of `N` steps. -/
  acyclic : ∀ e ∈ s, ¬ Relation.TransGen N e e

/-- `Reached N e`: some cut of `N` holds the event `e`. An event with infinitely
many sources, or one of whose sources needs itself, is reached by none (`reached_iff`). -/
def Reached (N : E → E → Prop) (e : E) : Prop :=
  ∃ s, IsCut N s ∧ e ∈ s

variable {N : E → E → Prop}

/-- An event is one of its sources (for every relation and event). -/
theorem mem_sources_self (e : E) : e ∈ sources N e :=
  .refl

/-- **The sources of `e` are closed downwards under `N`** (for every relation, event and `N`
edge into a source). -/
theorem sources_closed (e : E) {e₁ e₂ : E} (h : N e₁ e₂) (h₂ : e₂ ∈ sources N e) :
    e₁ ∈ sources N e :=
  Relation.ReflTransGen.head h h₂

/-- **A set closed downwards under `N` holds the sources of its events** (for every relation, set
closed downwards under it, and event of the set): along a chain of `N` steps. -/
theorem sources_subset_of_closed {s : Set E} (hs : ∀ ⦃e₁ e₂ : E⦄, N e₁ e₂ → e₂ ∈ s → e₁ ∈ s)
    {e : E} (he : e ∈ s) : sources N e ⊆ s :=
  fun e' h => by
    have h' : Relation.ReflTransGen N e' e := h
    clear h
    induction h' using Relation.ReflTransGen.head_induction_on with
    | refl => exact he
    | head hn _ ih => exact hs hn ih

/-- **A cut holds the sources of its events** (for every relation, cut and event of it). -/
theorem IsCut.sources_subset {s : Set E} (c : IsCut N s) {e : E} (he : e ∈ s) :
    sources N e ⊆ s :=
  sources_subset_of_closed c.closed he

/-- **On a cut, a numbering consistent with `N`** (for every relation and cut):
numbered by their numbers of sources (finitely many inside the cut), each event of the cut gets a
larger number than every event it needs (two events with one number need neither the other). This
is what the theorem proves, and all it proves: the numbering is an operational replay of the cut,
an order in which its events can be executed one at a time, only as far as `N` holds every ordering
that an execution must respect; an ordering that `N` leaves out it need not keep. -/
theorem IsCut.exists_numbering {s : Set E} (c : IsCut N s) :
    ∃ t : E → ℕ, ∀ e₁ e₂, N e₁ e₂ → e₂ ∈ s → t e₁ < t e₂ :=
  ⟨fun e => (sources N e).ncard, fun e₁ e₂ h h₂ => by
    refine Set.ncard_lt_ncard ⟨fun x hx => Relation.ReflTransGen.tail hx h, fun hs => ?_⟩
      (c.finite.subset (c.sources_subset h₂))
    exact c.acyclic e₂ h₂ (Relation.TransGen.tail' (hs (show e₂ ∈ sources N e₂ from .refl)) h)⟩

/-- **An event of a cut is reached** (for every relation, cut and event of it). -/
theorem IsCut.reached {s : Set E} (c : IsCut N s) {e : E} (he : e ∈ s) : Reached N e :=
  ⟨s, c, he⟩

/-- **The sources of finitely many events, each with finitely many, form a finite set closed
downwards under `N`** (for every relation and finite set `s` of
events each of which has finitely many sources, with no acyclicity asked): the union of their
sources, which holds `s`. -/
theorem exists_closed_of_sources {s : Set E} (hs : s.Finite)
    (hfin : ∀ e ∈ s, (sources N e).Finite) :
    ∃ p : Set E, s ⊆ p ∧ p.Finite ∧ (∀ ⦃e₁ e₂ : E⦄, N e₁ e₂ → e₂ ∈ p → e₁ ∈ p) ∧
      p ⊆ ⋃ e ∈ s, sources N e :=
  ⟨⋃ e ∈ s, sources N e, fun _ he => Set.mem_biUnion he .refl, hs.biUnion hfin,
    fun _ _ h h₂ =>
      let ⟨e, he, h₂⟩ := Set.mem_iUnion₂.mp h₂
      Set.mem_biUnion he (sources_closed e h h₂),
    subset_rfl⟩

/-- **Finitely many events lie in one cut when their sources are finitely many and none needs
itself** (for every relation and finite set `s` of events such that each event of `s` has finitely
many sources, none of which needs itself): the union of their sources
(`exists_closed_of_sources`). -/
theorem exists_isCut_of_sources {s : Set E} (hs : s.Finite)
    (hfin : ∀ e ∈ s, (sources N e).Finite)
    (hcyc : ∀ e ∈ s, ∀ e' ∈ sources N e, ¬ Relation.TransGen N e' e') :
    ∃ p, IsCut N p ∧ s ⊆ p :=
  let ⟨p, hsp, hf, hc, hp⟩ := exists_closed_of_sources hs hfin
  ⟨p, ⟨hf, hc, fun e' h₂ => let ⟨e, he, h₂⟩ := Set.mem_iUnion₂.mp (hp h₂); hcyc e he e' h₂⟩, hsp⟩

/-- **An event is reached exactly when its sources are finitely many and none needs itself** (for
every relation and event): a cut holds the sources of its events (`IsCut.sources_subset`), and the
sources form a cut (`exists_isCut_of_sources`). -/
theorem reached_iff (e : E) : Reached N e ↔
    (sources N e).Finite ∧ ∀ e' ∈ sources N e, ¬ Relation.TransGen N e' e' :=
  ⟨fun ⟨_, c, hc⟩ => ⟨c.finite.subset (c.sources_subset hc),
      fun e' he' => c.acyclic e' (c.sources_subset hc he')⟩,
    fun ⟨hf, hcyc⟩ =>
      let ⟨p, c, hp⟩ := exists_isCut_of_sources (N := N) (Set.finite_singleton e)
        (fun x hx => by rw [Set.mem_singleton_iff.mp hx]; exact hf)
        (fun x hx => by rw [Set.mem_singleton_iff.mp hx]; exact hcyc)
      c.reached (hp rfl)⟩

/-- **Finitely many reached events lie in one cut** (for every relation and finite set of reached
events): the union of their sources (`exists_isCut_of_sources`, `reached_iff`). -/
theorem exists_isCut_of_reached {s : Set E} (hs : s.Finite) (h : ∀ e ∈ s, Reached N e) :
    ∃ p, IsCut N p ∧ s ⊆ p :=
  exists_isCut_of_sources hs (fun e he => ((reached_iff e).1 (h e he)).1)
    fun e he => ((reached_iff e).1 (h e he)).2

/-- **An event that needs itself is reached by no cut** (for every relation and event on a cycle
of `N`). -/
theorem not_reached_of_cycle {e : E} (h : Relation.TransGen N e e) : ¬ Reached N e :=
  fun ⟨_, c, hc⟩ => c.acyclic e hc h

/-- **Reached events are closed downwards under `N`** (for every relation and `N` edge into a
reached event): the cut that holds the later event holds the earlier. -/
theorem Reached.of_rel {e₁ e₂ : E} (h : N e₁ e₂) (h₂ : Reached N e₂) : Reached N e₁ :=
  let ⟨s, c, hs⟩ := h₂
  ⟨s, c, c.closed h hs⟩

/-- **A time along which every `N` edge goes forwards leaves no event needing itself** (for every
relation and `t : E → ℕ` that grows along `N`): a chain of `N` steps goes forwards in `t`. -/
theorem acyclic_of_time (t : E → ℕ) (h : ∀ e₁ e₂, N e₁ e₂ → t e₁ < t e₂) (e : E) :
    ¬ Relation.TransGen N e e := by
  have key : ∀ a b, Relation.TransGen N a b → t a < t b := fun a b hab => by
    induction hab with
    | single h' => exact h _ _ h'
    | tail _ h' ih => exact ih.trans (h _ _ h')
  exact fun he => lt_irrefl _ (key e e he)

/-- **Every event is reached exactly when every event has finitely many sources and no event needs
itself** (for every relation): `reached_iff` at each event. -/
theorem forall_reached_iff : (∀ e, Reached N e) ↔
    (∀ e, (sources N e).Finite) ∧ ∀ e, ¬ Relation.TransGen N e e :=
  ⟨fun h => ⟨fun e => ((reached_iff e).1 (h e)).1, fun e => ((reached_iff e).1 (h e)).2 e .refl⟩,
    fun ⟨hf, hA⟩ e => (reached_iff e).2 ⟨hf e, fun e' _ => hA e'⟩⟩

/-- **A time along which every `N` edge goes forwards, taking each value at finitely many events,
reaches every event** (for every relation and `t : E → ℕ` that grows along `N` with finite sets
`{e | t e ≤ n}`): the sources of `e` are at times at most `t e` (`acyclic_of_time`). -/
theorem reached_of_time (t : E → ℕ) (h : ∀ e₁ e₂, N e₁ e₂ → t e₁ < t e₂)
    (hfin : ∀ n, {e | t e ≤ n}.Finite) (e : E) : Reached N e :=
  (reached_iff e).2 ⟨(hfin (t e)).subset fun e' he' => by
      show t e' ≤ t e
      induction (he' : Relation.ReflTransGen N e' e) with
      | refl => exact le_rfl
      | tail _ hn ih => exact ih.trans (h _ _ hn).le,
    fun e' _ => acyclic_of_time t h e'⟩

/-- **A relation with more edges has larger sources** (for every two relations `N ≤ N'` and
event). -/
theorem sources_mono {N' : E → E → Prop} (hle : ∀ a b, N a b → N' a b) (e : E) :
    sources N e ⊆ sources N' e :=
  fun _ h => Relation.ReflTransGen.mono hle _ _ h

/-- **A cut of a relation with more edges is a cut** (for every two relations `N ≤ N'` and cut of
`N'`): closure under `N'` gives closure under `N`, and a chain of `N` steps is one of `N'`. -/
theorem IsCut.mono {N' : E → E → Prop} (hle : ∀ a b, N a b → N' a b) {s : Set E}
    (c : IsCut N' s) : IsCut N s :=
  ⟨c.finite, fun _ _ h h₂ => c.closed (hle _ _ h) h₂,
    fun e he hc => c.acyclic e he (Relation.TransGen.mono hle _ _ hc)⟩

/-- **An event reached under a relation with more edges is reached** (for every two relations
`N ≤ N'` and event): `IsCut.mono`. -/
theorem Reached.mono {N' : E → E → Prop} (hle : ∀ a b, N a b → N' a b) {e : E}
    (h : Reached N' e) : Reached N e :=
  let ⟨s, c, hs⟩ := h
  ⟨s, c.mono hle, hs⟩

/-- **A cut with one more event, every event it needs in the cut, is a cut** (for
every relation, cut `s` and event `e` each of whose `N` predecessors lies in `s`, `e` without any
included): `insert e s` is finite and closed downwards, and a chain of `N` steps from `e` back to
`e` would end with a step from an event of `s`, whose sources `s` holds (`IsCut.sources_subset`),
so `e` would lie in `s` on a cycle. -/
theorem IsCut.insert {s : Set E} (c : IsCut N s) {e : E} (h : ∀ e', N e' e → e' ∈ s) :
    IsCut N (insert e s) where
  finite := c.finite.insert e
  closed := by
    intro e₁ e₂ h₁ h₂
    rcases h₂ with rfl | h₂
    · exact Set.mem_insert_of_mem _ (h e₁ h₁)
    · exact Set.mem_insert_of_mem _ (c.closed h₁ h₂)
  acyclic := by
    intro x hx hc
    rcases hx with rfl | hx
    · obtain ⟨b, hb, h'⟩ := Relation.TransGen.tail'_iff.1 hc
      exact c.acyclic x (c.sources_subset (h b h') hb) hc
    · exact c.acyclic x hx hc

/-- `IsMaxCut N s`: `s` is a cut of `N` that no event extends: every event whose
addition to `s` gives a cut is in `s`. A replay that has stopped is such a cut only when it stopped
because nothing more could be performed, not part way. -/
structure IsMaxCut (N : E → E → Prop) (s : Set E) : Prop where
  /-- A maximal cut is a cut. -/
  cut : IsCut N s
  /-- No event outside a maximal cut extends it to a cut. -/
  max : ∀ e, IsCut N (insert e s) → e ∈ s

/-- **Every maximal cut holds each event all of whose `N` predecessors it holds** (for every relation, maximal cut and event; an event with no `N` predecessor included): with the
event the cut is still a cut (`IsCut.insert`), and no event extends a maximal cut. That every
reached event is in every maximal cut follows (`Reached.mem_maxCut`). -/
theorem IsMaxCut.mem {s : Set E} (m : IsMaxCut N s) {e : E} (h : ∀ e', N e' e → e' ∈ s) :
    e ∈ s :=
  m.max e (m.cut.insert h)

/-- **Every cut lies in every maximal cut** (for every type of events, relation, cut
and maximal cut, with no finiteness of the type asked): number the cut consistently with `N`
(`IsCut.exists_numbering`, which reads only the cut's finiteness and acyclicity) and induct on the
number: the `N` predecessors of an event of the cut lie in the cut (it is closed downwards) with
smaller numbers, so in the maximal cut, which therefore holds the event (`IsMaxCut.mem`). -/
theorem IsCut.subset_maxCut {s t : Set E} (c : IsCut N s) (m : IsMaxCut N t) : s ⊆ t := by
  obtain ⟨f, hf⟩ := c.exists_numbering
  suffices h : ∀ n, ∀ e ∈ s, f e = n → e ∈ t from fun e he => h _ e he rfl
  intro n
  induction n using Nat.strong_induction_on with
  | _ n ih =>
    intro e he hn
    exact m.mem fun e' h' => ih (f e') (hn ▸ hf e' e h' he) e' (c.closed h' he) rfl

/-- **A reached event is in every maximal cut** (for every type of events, relation,
reached event and maximal cut, with no finiteness asked): a cut holds it (`Reached`), and every cut
lies in every maximal cut (`IsCut.subset_maxCut`). So every replay that ends in a maximal cut
performs every reached event; one that never stops need not (GPUCoreTest/
Replay.lean's `free_run_omits_zero`, the run `1, 2, 3, …` on `ℕ` with no dependencies). -/
theorem Reached.mem_maxCut {e : E} (h : Reached N e) {s : Set E} (m : IsMaxCut N s) : e ∈ s :=
  let ⟨_, c, he⟩ := h
  c.subset_maxCut m he

/-- **Every maximal cut is the set of reached events** (for every type of events,
relation and maximal cut): its events are reached (`IsCut.reached`), and every reached event is in
it (`Reached.mem_maxCut`). So any two maximal cuts of a relation are equal. -/
theorem IsMaxCut.eq_reached {s : Set E} (m : IsMaxCut N s) : s = {e | Reached N e} :=
  Set.ext fun _ => ⟨fun h => m.cut.reached h, fun h => Reached.mem_maxCut h m⟩

/-- **On a finite type of events, every cut lies in a maximal cut** (for every
relation on a finite type and cut): a cut holding `s` that is maximal under inclusion among them
(`Set.Finite.exists_maximal`), which no event extends. -/
theorem IsCut.exists_maxCut [Finite E] {s : Set E} (c : IsCut N s) :
    ∃ t, s ⊆ t ∧ IsMaxCut N t := by
  obtain ⟨t, ht⟩ := Set.Finite.exists_maximal (s := {t : Set E | IsCut N t ∧ s ⊆ t})
    (Set.toFinite _) ⟨s, c, subset_rfl⟩
  exact ⟨t, ht.1.2, ht.1.1, fun e he => ht.2 ⟨he, ht.1.2.trans (Set.subset_insert e t)⟩
    (Set.subset_insert e t) (Set.mem_insert e t)⟩

/-- **On a finite type of events, an event is reached exactly when every maximal cut holds it**
(for every relation on a finite type and event): one way for every type
(`Reached.mem_maxCut`); the other because the empty cut lies in a maximal cut
(`IsCut.exists_maxCut`), whose events are reached. The finiteness is needed for the second only:
on an infinite type a relation may have no maximal cut (GPUCoreTest/Replay.lean's
`opt_no_maxCut`). -/
theorem reached_iff_forall_maxCut [Finite E] {e : E} :
    Reached N e ↔ ∀ s, IsMaxCut N s → e ∈ s :=
  ⟨fun h _ m => h.mem_maxCut m, fun h =>
    let ⟨s, _, m⟩ := IsCut.exists_maxCut (N := N) (s := ∅)
      ⟨Set.finite_empty, fun _ _ _ h => h.elim, fun _ h => h.elim⟩
    m.cut.reached (h s m)⟩

/-- **The union of two cuts is a cut** (for every relation and two cuts): it is
finite, closed downwards (each event lies in one of the two, which holds what it needs), and no
event of it needs itself (each lies in a cut). -/
theorem IsCut.union {s t : Set E} (c : IsCut N s) (d : IsCut N t) : IsCut N (s ∪ t) :=
  ⟨c.finite.union d.finite,
    fun _ _ h h₂ => h₂.elim (fun h₂ => .inl (c.closed h h₂)) fun h₂ => .inr (d.closed h h₂),
    fun e he => he.elim (c.acyclic e) (d.acyclic e)⟩

/-- **An event is reached exactly when every cut lies in a cut that holds it** (for
every type of events, relation and event, with no finiteness asked): a cut holding `e` joins every
cut (`IsCut.union`), and the empty cut lies in one holding `e`. So wherever a replay has got to, a
reached event can still be performed. A replay that never stops need not perform it: on `ℕ` with
no dependencies, the run `1, 2, 3, …` never performs `0` (GPUCoreTest/Replay.lean's
`free_run_omits_zero`). -/
theorem reached_iff_forall_extends {e : E} :
    Reached N e ↔ ∀ s, IsCut N s → ∃ t, IsCut N t ∧ s ⊆ t ∧ e ∈ t :=
  ⟨fun ⟨u, c, he⟩ s d => ⟨s ∪ u, d.union c, Set.subset_union_left, Set.subset_union_right he⟩,
    fun h =>
      let ⟨t, c, _, he⟩ := h ∅ ⟨Set.finite_empty, fun _ _ _ h => h.elim, fun _ h => h.elim⟩
      ⟨t, c, he⟩⟩

end GPUCore.Replay
