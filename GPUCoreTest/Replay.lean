module

public import GPUCore.Replay
public import Mathlib.Order.Interval.Set.Infinite
public import Mathlib.Data.Fintype.Card

/-!
# The closure and cut theory at four relations

GPUCore/Replay.lean's sources, cuts and reached events, for every type of events and relation
`N` of "needed before", at four relations that are not machine executions (the machine's
instance, `Exec.PoKillRf`, is GPUCoreTest/MachineCut.lean's):

* `succRel` on `ℕ`: `n + 1` needs `n`. The sources of `n` are `{m | m ≤ n}`, finitely many, and
  no event needs itself, so every event is reached (`succ_reached`), the cuts being finite sets
  closed downwards, such as `Set.Iic n` (`succCut`).
* `ltRel` on `Fin 3`: `b` needs every `a < b`. The type is finite and the relation acyclic, so
  every event is reached (`lt_reached`) and `Set.univ` is a cut (`ltCut`).
* `predRel` on `ℕ`: `n` needs `n + 1`. No event needs itself, but each has infinitely many
  sources, so none is reached (`pred_not_reached`, by `reached_iff`).
* `swapRel` on `Bool`: each event needs the other. Each has finitely many sources, but both lie
  on a cycle, so neither is reached (`swap_not_reached`, by `reached_iff`;
  `not_reached_of_cycle`), and yet their sources form a finite set closed downwards
  (`exists_closed_of_sources` needs no acyclicity).

Maximal cuts: `Set.univ` is the maximal cut of `ltRel` (`ltMaxCut`) and `∅` that
of `swapRel` (`swapMaxCut`); every cut lies in each, every maximal cut is the set of reached
events, and an event is reached exactly when every maximal cut holds it, both types being finite.
A fifth relation shows that the last needs a maximal cut to exist:

* `optRel` on `Option ℕ`: `some j` needs every `some i` with `i < j`, and `none` needs itself.
  Every maximal cut would hold every `some n`, infinitely many, so there is none
  (`opt_no_maxCut`), and `none`, which is unreached, is in every maximal cut, vacuously.

A sixth relation shows what a replay that never stops performs:

* `freeRel` on `ℕ`, with no edges: every finite set is a cut (`free_cut`), and every prefix
  `Set.Icc 1 n` of the run `1, 2, 3, …` is a cut that `n + 1` extends (`free_prefix`), so the run
  never stops; it never performs `0`, which is reached (`free_run_omits_zero`), and there is no
  maximal cut (`free_no_maxCut`). What holds is `reached_iff_forall_extends`: every cut, each
  prefix of the run included, lies in a cut that holds `0`.

Each general theorem of GPUCore/Replay.lean is used at two of them below (the maximal-cut ones
also at GPUCoreTest/PTXNumAdmit.lean's `readAt`).
-/

@[expose] public section

namespace GPUCore.Tests.Replay

open GPUCore GPUCore.Replay

/-- The successor relation on `ℕ`: `n + 1` needs `n`. -/
def succRel (a b : ℕ) : Prop := b = a + 1

/-- The order relation on `Fin 3`: `b` needs every `a < b`. -/
def ltRel (a b : Fin 3) : Prop := a < b

/-- The predecessor relation on `ℕ`: `n` needs `n + 1`, an infinite descending chain of needs. -/
def predRel (a b : ℕ) : Prop := a = b + 1

/-- The swap relation on `Bool`: each event needs the other, a cycle of two. -/
def swapRel (a b : Bool) : Prop := a ≠ b

/-- The one-step relation on `Fin 3`: `a + 1` needs `a`, fewer edges than `ltRel`. -/
def stepRel (a b : Fin 3) : Prop := a.val + 1 = b.val

/-- `succRel` goes forwards in time `id`. -/
theorem succ_time : ∀ a b, succRel a b → id a < id b :=
  fun a _ h => h ▸ Nat.lt_succ_self a

/-- `ltRel` goes forwards in time `Fin.val`. -/
theorem lt_time : ∀ a b, ltRel a b → (a : Fin 3).val < (b : Fin 3).val :=
  fun _ _ h => h

/-- `swapRel` relates `false` to `true` and back, so `true` needs itself through two steps. -/
theorem swap_cycle (e : Bool) : Relation.TransGen swapRel e e :=
  .tail (.single (b := !e) (show e ≠ !e by cases e <;> decide)) (show (!e) ≠ e by cases e <;> decide)

/-- `predRel`'s sources of `n` are every `m ≥ n`. -/
theorem pred_sources (n : ℕ) : sources predRel n = Set.Ici n := by
  ext m
  constructor
  · intro h
    show n ≤ m
    induction (h : Relation.ReflTransGen predRel m n) with
    | refl => exact le_rfl
    | tail _ hn ih =>
      have hn' : _ = _ + 1 := hn
      omega
  · intro (h : n ≤ m)
    obtain ⟨k, rfl⟩ := Nat.exists_eq_add_of_le h
    clear h
    induction k with
    | zero => exact mem_sources_self n
    | succ k ih =>
      exact sources_closed n (show predRel (n + (k + 1)) (n + k) from rfl) ih

/-! ## Sources -/

/-- `mem_sources_self` at `succRel` (every natural): `n` is a source of itself. -/
example (n : ℕ) : n ∈ sources succRel n := mem_sources_self n

/-- `mem_sources_self` at `swapRel` (every event): `e` is a source of itself. -/
example (e : Bool) : e ∈ sources swapRel e := mem_sources_self e

/-- `sources_closed` at `succRel`: `3 + 1` needs `3`, so `3` is a source of `4`. -/
example : (3 : ℕ) ∈ sources succRel 4 := sources_closed 4 (rfl : succRel 3 4) (mem_sources_self 4)

/-- `sources_closed` at `swapRel`: `true` needs `false`, so `false` is a source of `true`, and so
`true` is a source of itself through `false` too. -/
example : false ∈ sources swapRel true ∧ true ∈ sources swapRel true :=
  have h : false ∈ sources swapRel true :=
    sources_closed true (show false ≠ true by decide) (mem_sources_self true)
  ⟨h, sources_closed true (show true ≠ false by decide) h⟩

/-- `sources_subset_of_closed` at `succRel` (every `n ≤ k`): `Set.Iic k` is closed downwards and
holds `n`, so it holds `n`'s sources. -/
theorem succ_sources_subset {n k : ℕ} (h : n ≤ k) : sources succRel n ⊆ Set.Iic k :=
  sources_subset_of_closed (fun a b (hab : b = a + 1) (hb : b ≤ k) =>
    (show a ≤ k by omega)) h

/-- `sources_subset_of_closed` at `predRel` (every `n ≥ k`): `Set.Ici k` is closed downwards and
holds `n`, so it holds `n`'s sources. -/
example {n k : ℕ} (h : k ≤ n) : sources predRel n ⊆ Set.Ici k :=
  sources_subset_of_closed (fun a b (hab : a = b + 1) (hb : k ≤ b) =>
    (show k ≤ a by omega)) h

/-- `sources_mono` at `succRel` and `<` (every natural): each `succRel` edge is a `<` edge. -/
example (n : ℕ) : sources succRel n ⊆ sources (· < ·) n :=
  sources_mono (fun a _ (h : _ = a + 1) => h ▸ Nat.lt_succ_self a) n

/-- `sources_mono` at `stepRel` and `ltRel` (every event): each `stepRel` edge is an `ltRel`
edge. -/
example (e : Fin 3) : sources stepRel e ⊆ sources ltRel e :=
  sources_mono (N := stepRel) (N' := ltRel) (fun a b (h : a.val + 1 = b.val) => show a < b from Fin.lt_def.2 (by omega)) e

/-! ## Cuts -/

/-- `Set.Iic n` is a cut of `succRel` (every natural): finite, closed downwards, and no event
needs itself (`acyclic_of_time` at `id`). -/
theorem succCut (n : ℕ) : IsCut succRel (Set.Iic n) :=
  ⟨Set.finite_le_nat n, fun a b (hab : b = a + 1) (hb : b ≤ n) => (show a ≤ n by omega),
    fun e _ => acyclic_of_time id succ_time e⟩

/-- `Set.univ` is a cut of `ltRel`: `Fin 3` is finite, and no event needs itself
(`acyclic_of_time` at `Fin.val`). -/
theorem ltCut : IsCut ltRel (Set.univ : Set (Fin 3)) :=
  ⟨Set.finite_univ, fun _ _ _ _ => Set.mem_univ _,
    fun e _ => acyclic_of_time (fun a : Fin 3 => a.val) lt_time e⟩

/-- `IsCut.sources_subset` at `succCut 5`: the cut holds `3`, so it holds `3`'s sources. -/
example : sources succRel 3 ⊆ Set.Iic 5 := (succCut 5).sources_subset (show (3 : ℕ) ≤ 5 by decide)

/-- `IsCut.sources_subset` at `ltCut`: the cut holds `2`, so it holds `2`'s sources. -/
example : sources ltRel (2 : Fin 3) ⊆ Set.univ := ltCut.sources_subset (Set.mem_univ _)

/-- `IsCut.exists_numbering` at `succCut 5`: a numbering of `ℕ` that every `succRel` edge into
`Set.Iic 5` increases. -/
example : ∃ t : ℕ → ℕ, ∀ a b, succRel a b → b ∈ Set.Iic 5 → t a < t b :=
  (succCut 5).exists_numbering

/-- `IsCut.exists_numbering` at `ltCut`: a numbering of `Fin 3` that every `ltRel` edge
increases. -/
example : ∃ t : Fin 3 → ℕ, ∀ a b, ltRel a b → b ∈ Set.univ → t a < t b :=
  ltCut.exists_numbering

/-- `IsCut.reached` at `succCut 5`: `3` is reached. -/
example : Reached succRel 3 := (succCut 5).reached (show (3 : ℕ) ≤ 5 by decide)

/-- `IsCut.reached` at `ltCut`: every event is reached. -/
example (e : Fin 3) : Reached ltRel e := ltCut.reached (Set.mem_univ e)

/-- `IsCut.mono` at `succCut 5` and the empty relation: a cut of `succRel` is one of a relation
with fewer edges. -/
example : IsCut (fun _ _ : ℕ => False) (Set.Iic 5) := (succCut 5).mono fun _ _ h => h.elim

/-- `IsCut.mono` at `ltCut` and `stepRel`: a cut of `ltRel` is one of `stepRel`. -/
theorem stepCut : IsCut stepRel (Set.univ : Set (Fin 3)) :=
  ltCut.mono (N := stepRel) fun a b (h : a.val + 1 = b.val) => show a < b from Fin.lt_def.2 (by omega)

/-! ## Finite closed sets, with no acyclicity -/

/-- `exists_closed_of_sources` at `swapRel`, a cycle: `true` has finitely many sources, so they
form a finite set closed downwards that holds it, though `swapRel` has no cut holding `true`. -/
example : ∃ p : Set Bool, {true} ⊆ p ∧ p.Finite ∧
    (∀ ⦃e₁ e₂ : Bool⦄, swapRel e₁ e₂ → e₂ ∈ p → e₁ ∈ p) ∧ p ⊆ ⋃ e ∈ ({true} : Set Bool),
      sources swapRel e :=
  exists_closed_of_sources (Set.finite_singleton true) fun _ _ => Set.toFinite _

/-- `exists_closed_of_sources` at `succRel`: `3` and `7` have finitely many sources, so they lie
in a finite set closed downwards. -/
example : ∃ p : Set ℕ, {3, 7} ⊆ p ∧ p.Finite ∧
    (∀ ⦃e₁ e₂ : ℕ⦄, succRel e₁ e₂ → e₂ ∈ p → e₁ ∈ p) ∧ p ⊆ ⋃ e ∈ ({3, 7} : Set ℕ),
      sources succRel e :=
  exists_closed_of_sources (Set.toFinite _) fun e _ =>
    (Set.finite_le_nat e).subset (succ_sources_subset le_rfl)

/-- `exists_isCut_of_sources` at `succRel`: `3` and `7`, with finitely many sources and no cycle,
lie in one cut. -/
example : ∃ p : Set ℕ, IsCut succRel p ∧ {3, 7} ⊆ p :=
  exists_isCut_of_sources (Set.toFinite _)
    (fun e _ => (Set.finite_le_nat e).subset (succ_sources_subset le_rfl))
    fun _ _ e' _ => acyclic_of_time id succ_time e'

/-- `exists_isCut_of_sources` at `ltRel`: all three events lie in one cut. -/
example : ∃ p : Set (Fin 3), IsCut ltRel p ∧ Set.univ ⊆ p :=
  exists_isCut_of_sources Set.finite_univ (fun _ _ => Set.toFinite _)
    fun _ _ e' _ => acyclic_of_time (fun a : Fin 3 => a.val) lt_time e'

/-! ## Reached events -/

/-- `acyclic_of_time` at `succRel` (every natural): no event needs itself. -/
example (n : ℕ) : ¬ Relation.TransGen succRel n n := acyclic_of_time id succ_time n

/-- `acyclic_of_time` at `ltRel` (every event): no event needs itself. -/
example (e : Fin 3) : ¬ Relation.TransGen ltRel e e :=
  acyclic_of_time (fun a : Fin 3 => a.val) lt_time e

/-- No event of `predRel` needs itself (every natural): a `predRel` chain read backwards is a
`succRel` chain, and `succRel` is acyclic. No time into `ℕ` grows along `predRel`, whose chains
of needs descend forever. -/
theorem pred_acyclic (n : ℕ) : ¬ Relation.TransGen predRel n n := fun h =>
  acyclic_of_time id succ_time n (Relation.TransGen.swap _ _ h)

/-- **Every event of `succRel` is reached** (`reached_of_time` at `id`; every natural). -/
theorem succ_reached (n : ℕ) : Reached succRel n :=
  reached_of_time id succ_time (fun k => Set.finite_le_nat k) n

/-- **Every event of `ltRel` is reached** (`reached_of_time` at `Fin.val`; every event). -/
theorem lt_reached (e : Fin 3) : Reached ltRel e :=
  reached_of_time (fun a : Fin 3 => a.val) lt_time (fun _ => Set.toFinite _) e

/-- **No event of `predRel` is reached** (`reached_iff`; every natural): each has infinitely many
sources, though none needs itself (`pred_acyclic`). -/
theorem pred_not_reached (n : ℕ) : ¬ Reached predRel n := fun h =>
  (Set.Ici_infinite n) (pred_sources n ▸ ((reached_iff n).1 h).1)

/-- **No event of `swapRel` is reached** (`reached_iff`; every event): each has finitely many
sources, but it is one of them and needs itself. -/
theorem swap_not_reached (e : Bool) : ¬ Reached swapRel e := fun h =>
  ((reached_iff e).1 h).2 e (mem_sources_self e) (swap_cycle e)

/-- `not_reached_of_cycle` at `swapRel` (every event). -/
example (e : Bool) : ¬ Reached swapRel e := not_reached_of_cycle (swap_cycle e)

/-- `not_reached_of_cycle` at the full relation on `Unit`, a loop. -/
example : ¬ Reached (fun _ _ : Unit => True) () := not_reached_of_cycle (.single trivial)

/-- `exists_isCut_of_reached` at `succRel`: `3`, `5` and `8`, each reached, lie in one cut. -/
example : ∃ p : Set ℕ, IsCut succRel p ∧ {3, 5, 8} ⊆ p :=
  exists_isCut_of_reached (Set.toFinite _) fun e _ => succ_reached e

/-- `exists_isCut_of_reached` at `ltRel`: all three events lie in one cut. -/
example : ∃ p : Set (Fin 3), IsCut ltRel p ∧ Set.univ ⊆ p :=
  exists_isCut_of_reached Set.finite_univ fun e _ => lt_reached e

/-- `Reached.of_rel` at `succRel`: `4` is reached and needs `3`, so `3` is reached. -/
example : Reached succRel 3 := (succ_reached 4).of_rel (rfl : succRel 3 4)

/-- `Reached.of_rel` at `ltRel`: `2` is reached and needs `0`, so `0` is reached. -/
example : Reached ltRel 0 := (lt_reached 2).of_rel (show (0 : Fin 3) < 2 by decide)

/-- `Reached.mono` at `succRel` and the empty relation (every natural). -/
example (n : ℕ) : Reached (fun _ _ : ℕ => False) n := (succ_reached n).mono fun _ _ h => h.elim

/-- `Reached.mono` at `ltRel` and `stepRel` (every event). -/
example (e : Fin 3) : Reached stepRel e :=
  (lt_reached e).mono (N := stepRel) fun a b (h : a.val + 1 = b.val) => show a < b from Fin.lt_def.2 (by omega)

/-- `forall_reached_iff` at `succRel`: every event is reached, from finitely many sources at each
and no cycle. -/
example : ∀ n, Reached succRel n :=
  forall_reached_iff.2 ⟨fun n => (Set.finite_le_nat n).subset (succ_sources_subset le_rfl),
    fun n => acyclic_of_time id succ_time n⟩

/-- `forall_reached_iff` at `swapRel`: not every event is reached, since `true` needs itself. -/
example : ¬ ∀ e, Reached swapRel e := fun h =>
  (forall_reached_iff.1 h).2 true (swap_cycle true)

/-- `forall_reached_iff` at `predRel`: not every event is reached, since `0` has infinitely many
sources. -/
example : ¬ ∀ n, Reached predRel n := fun h =>
  (Set.Ici_infinite 0) (pred_sources 0 ▸ (forall_reached_iff.1 h).1 0)

/-! ## Maximal cuts -/

/-- `Set.univ` is the maximal cut of `ltRel` on `Fin 3`: it is a cut (`ltCut`) and holds every
event. -/
theorem ltMaxCut : IsMaxCut ltRel (Set.univ : Set (Fin 3)) :=
  ⟨ltCut, fun e _ => Set.mem_univ e⟩

/-- `∅` is the maximal cut of `swapRel` on `Bool`: every set holding an event is no cut, since the
event is unreached (`swap_not_reached`). -/
theorem swapMaxCut : IsMaxCut swapRel (∅ : Set Bool) :=
  ⟨⟨Set.finite_empty, fun _ _ _ h => h.elim, fun _ h => h.elim⟩,
    fun e c => absurd (c.reached (Set.mem_insert e _)) (swap_not_reached e)⟩

/-- `IsCut.subset_maxCut` at `ltRel` and `swapRel`: every cut of `ltRel` lies in `Set.univ`, and
every cut of `swapRel` is empty. -/
example (s : Set (Fin 3)) (c : IsCut ltRel s) : s ⊆ Set.univ := c.subset_maxCut ltMaxCut

example (s : Set Bool) (c : IsCut swapRel s) : s = ∅ :=
  Set.subset_empty_iff.1 (c.subset_maxCut swapMaxCut)

/-- `Reached.mem_maxCut` at `ltRel` and `stepRel`: every maximal cut holds every event. -/
example (e : Fin 3) {s : Set (Fin 3)} (m : IsMaxCut ltRel s) : e ∈ s := (lt_reached e).mem_maxCut m

example {s : Set (Fin 3)} (m : IsMaxCut stepRel s) : (2 : Fin 3) ∈ s :=
  (stepCut.reached (Set.mem_univ 2)).mem_maxCut m

/-- `IsMaxCut.eq_reached` at `ltRel` and `swapRel`: the maximal cut is unique, `Set.univ` and `∅`
respectively. -/
example (s : Set (Fin 3)) (m : IsMaxCut ltRel s) : s = Set.univ :=
  m.eq_reached.trans (Set.eq_univ_of_forall lt_reached)

example (s : Set Bool) (m : IsMaxCut swapRel s) : s = ∅ :=
  m.eq_reached.trans swapMaxCut.eq_reached.symm

/-- `reached_iff_forall_maxCut` at `ltRel` and `swapRel` (finite types): every maximal cut of
`ltRel` holds every event, and no event of `swapRel` is in every maximal cut. -/
example (e : Fin 3) : ∀ s, IsMaxCut ltRel s → e ∈ s := reached_iff_forall_maxCut.1 (lt_reached e)

example (e : Bool) : ¬ ∀ s, IsMaxCut swapRel s → e ∈ s :=
  fun h => swap_not_reached e (reached_iff_forall_maxCut.2 h)

/-- The relation on `Option ℕ` in which `some j` needs every `some i` with `i < j` and `none`
needs itself. -/
def optRel : Option ℕ → Option ℕ → Prop
  | some i, some j => i < j
  | none, none => True
  | _, _ => False

/-- **`optRel` has no maximal cut**: a maximal cut holds each event all of whose
predecessors it holds (`IsMaxCut.mem`), so by induction every `some n`, and so is infinite, while
a cut is finite. -/
theorem opt_no_maxCut (s : Set (Option ℕ)) : ¬ IsMaxCut optRel s := fun m => by
  have h : ∀ n, some n ∈ s := fun n => by
    induction n using Nat.strong_induction_on with
    | _ n ih =>
      refine m.mem fun e' h' => ?_
      cases e' with
      | none => exact False.elim h'
      | some i => exact ih i h'
  obtain ⟨M, hM⟩ := (m.cut.finite.preimage (Option.some_injective ℕ).injOn).bddAbove
  have := hM (h (M + 1))
  omega

/-- **Without finiteness, every maximal cut can hold an unreached event**: `none`
lies on a cycle of `optRel` (`not_reached_of_cycle`), so it is unreached, and it is in every
maximal cut since there is none (`opt_no_maxCut`); `reached_iff_forall_maxCut` needs its
`Finite`. -/
example : (∀ s, IsMaxCut optRel s → none ∈ s) ∧ ¬ Reached optRel none :=
  ⟨fun s m => absurd m (opt_no_maxCut s), not_reached_of_cycle (.single trivial)⟩

/-! ## A run that never stops -/

/-- The relation on `ℕ` with no edges: no event needs another. -/
def freeRel (_ _ : ℕ) : Prop := False

/-- **Every finite set of `ℕ` is a cut of `freeRel`** (every finite set): nothing
is needed, so nothing is missing and nothing needs itself. -/
theorem free_cut {s : Set ℕ} (hs : s.Finite) : IsCut freeRel s :=
  ⟨hs, fun _ _ h _ => False.elim h, fun _ _ h => by
    cases h with
    | single h => exact h
    | tail _ h => exact h⟩

/-- **Every prefix of the run `1, 2, 3, …` extends** (every length `n`): the prefix
`Set.Icc 1 n` is a cut of `freeRel` that omits `0`, and the next event `n + 1`, not in it, extends
it to a cut, so it is not maximal. -/
theorem free_prefix (n : ℕ) :
    IsCut freeRel (Set.Icc 1 n) ∧ (0 : ℕ) ∉ Set.Icc 1 n ∧
      IsCut freeRel (insert (n + 1) (Set.Icc 1 n)) ∧ n + 1 ∉ Set.Icc 1 n ∧
      ¬ IsMaxCut freeRel (Set.Icc 1 n) := by
  have hf : (Set.Icc 1 n).Finite := (Set.finite_le_nat n).subset fun _ h => h.2
  have hx : n + 1 ∉ Set.Icc 1 n := fun h => by have := h.2; omega
  exact ⟨free_cut hf, fun h => by have := h.1; omega, free_cut (hf.insert _), hx,
    fun m => hx (m.max _ (free_cut (hf.insert _)))⟩

/-- **A replay that never stops need not perform a reached event**: `0` is reached
at `freeRel` (the cut `{0}` holds it), no prefix of the run `1, 2, 3, …` is maximal
(`free_prefix`), and the run performs no `0`: it lies in none of its prefixes. So "every replay
that does not stop part way performs every reached event" fails; `Replay.Reached.mem_maxCut` is
about replays that end in a maximal cut. -/
theorem free_run_omits_zero :
    Reached freeRel 0 ∧ (∀ n, ¬ IsMaxCut freeRel (Set.Icc 1 n)) ∧ (0 : ℕ) ∉ ⋃ n, Set.Icc 1 n :=
  ⟨⟨{0}, free_cut (Set.finite_singleton 0), rfl⟩, fun n => (free_prefix n).2.2.2.2,
    fun h => let ⟨_, hn⟩ := Set.mem_iUnion.1 h; (free_prefix _).2.1 hn⟩

/-- **`freeRel` has no maximal cut** (every set): a cut is finite, so bounded
above, and the number after its bound extends it to a cut (`free_cut`). -/
theorem free_no_maxCut (s : Set ℕ) : ¬ IsMaxCut freeRel s := fun m => by
  obtain ⟨M, hM⟩ := m.cut.finite.bddAbove
  have := hM (m.max (M + 1) (free_cut (m.cut.finite.insert _)))
  omega

/-- `IsCut.union` at `freeRel` and `succRel`: `{0}` with a prefix of the run, and two cuts
`Set.Iic`. -/
example : IsCut freeRel ({0} ∪ Set.Icc 1 3) :=
  (free_cut (Set.finite_singleton 0)).union (free_prefix 3).1

example : IsCut succRel (Set.Iic 2 ∪ Set.Iic 5) := (succCut 2).union (succCut 5)

/-- `reached_iff_forall_extends` at `freeRel` and `succRel` (every prefix, cut and event): each
prefix of the run lies in a cut that holds `0`, and every cut of `succRel` in one that holds `n`. -/
example (n : ℕ) : ∃ t, IsCut freeRel t ∧ Set.Icc 1 n ⊆ t ∧ 0 ∈ t :=
  reached_iff_forall_extends.1 free_run_omits_zero.1 _ (free_prefix n).1

example (n : ℕ) {s : Set ℕ} (c : IsCut succRel s) : ∃ t, IsCut succRel t ∧ s ⊆ t ∧ n ∈ t :=
  reached_iff_forall_extends.1 (succ_reached n) s c

/-- `reached_iff_forall_extends` the other way at `predRel` and `swapRel` (every event): an
unreached event lies in no cut that extends every cut. -/
example (n : ℕ) : ¬ ∀ s, IsCut predRel s → ∃ t, IsCut predRel t ∧ s ⊆ t ∧ n ∈ t :=
  fun h => pred_not_reached n (reached_iff_forall_extends.2 h)

example (e : Bool) : ¬ ∀ s, IsCut swapRel s → ∃ t, IsCut swapRel t ∧ s ⊆ t ∧ e ∈ t :=
  fun h => swap_not_reached e (reached_iff_forall_extends.2 h)

end GPUCore.Tests.Replay
