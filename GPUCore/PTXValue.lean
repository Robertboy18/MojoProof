module

public import GPUCore.PTX95
public import Mathlib.Data.Set.Finite.Basic

/-!
# The value a read takes (LANES.md A13)

D1's value lemma on finite executions, over the laws of GPUCore/Contract.lean (`Law`) as
GPUCore/PTX95.lean states them for a candidate (`PTX.Cand.holds`), with causality order
(`PTX.Cand.Cause`) as `ord`.

**Acyclic tournaments** (for every relation and set). A relation `r` is a tournament on a set `s`
when it relates every two distinct elements of `s` one way or the other (`Set.Pairwise`), and
acyclic when its transitive closure relates no element to itself. `r` need not be transitive
outside `s`.

* `GPUCore.IsLatest r s w`: `w` lies in `s` and every other element of `s` is `r`-before it.
* `GPUCore.isStrictTotalOrder_of_acyclic`: an acyclic tournament on `s` is a strict total order
  on `s` (`IsStrictTotalOrder`), finite or not.
* `GPUCore.IsLatest.unique`: an acyclic relation has at most one latest element in a set.
* `GPUCore.existsUnique_latest`: a nonempty finite set on which `r` is an acyclic tournament has
  exactly one `r`-latest element.

**The value a read takes** (for every candidate, option, read and byte). `PTX.Cand.writesBefore
X o r ℓ` is the set of writes of the byte `ℓ` that precede `r` in causality order under `o`; any
two of them overlap, at `ℓ`. `PTX.Cand.Ordered X o r ℓ` is D1's ordering hypothesis (REDESIGN.md
4.3 step 4): causality order relates every write of `ℓ` other than `r` to `r`, and every two
distinct writes of `ℓ` to each other, one way or the other. `PTX.Cand.CauseFinite X o` is D1's
local finiteness: every event has finitely many causality predecessors.

* `PTX.Cand.isLatest_of_rf` (`noReadStale` and `coOrd`): when causality order is a tournament on
  a set of such writes, a write of the set that `r` reads `ℓ` from is the latest of the set.
* `PTX.Cand.reads_latest` (the first conjunct of `Cand.WellFormed`, `noReadFuture`,
  `noReadStale`, `coOrd` and `ordAcyclic`): when `writesBefore X o r ℓ` is finite and nonempty and
  causality order is a tournament on it, it has a latest write `w`, every write that `r` reads `ℓ`
  from and that is related to `r` either way in causality order is `w`, and `r` does not read `ℓ`
  from the initial value. It does not say that `r` reads `ℓ` from `w`.
* `PTX.Cand.rf_latest` (`Cand.WellFormed` and the four laws): for a read `r` of `ℓ`
  that does not read `ℓ` from itself, under `Ordered X o r ℓ`, when `writesBefore X o r ℓ` is
  finite and nonempty, `r` reads `ℓ` from its latest write `w` and from no other write.
  `PTX.Cand.not_rf_self`: a read that is not a write does not read from itself.
* `PTX.Cand.readsInit_of_empty` (the first conjunct of `Cand.WellFormed` and `noReadFuture`): a
  read `r` of `ℓ` that does not read `ℓ` from itself, to which causality order relates every
  write of `ℓ` other than `r`, and before which no write of `ℓ` lies, reads the initial value.
* `PTX.Cand.CauseFinite.finite_writesBefore` and `PTX.Cand.CauseFinite.of_finite`: local
  finiteness makes every `writesBefore X o r ℓ` finite, and a candidate with finitely many events
  is locally finite.
* `PTX.Cand.CauseFinite.of_keys` (REDESIGN.md 4.3 step 4's derivation, for every partition key
  `κ : Label → K`): a candidate with finitely many keys (`FiniteKeys κ`), program
  order of type at most ω on each key (`PoOmegaOn κ`), finitely many incoming edges per event
  (`FiniteIn`) and acyclic base causality order (`BaseAcyclic`) is locally finite, through
  `PTX.Cand.acc_base_on` (the steps of base causality order are well founded) and
  `PTX.Cand.finite_base_on` (every event has finitely many base causality predecessors). At the
  qualified thread id `Label.tid` they are `CauseFinite.of_premises`, `acc_base` and
  `finite_base`, over `FiniteAgents` and `PoOmega`; at the thread number `Label.thread`, shift
  103's statements, `CauseFinite.of_threads`, `acc_base_thread` and `finite_base_thread`.
* `PTX95.reads_latest` and `PTX95.rf_latest`: the value lemma and the reads-from statement for
  every consistent candidate of `PTX95 P O o`, for every program, observations, option and launch,
  with `ordAcyclic` as an instance premise (`Provides`): `PTX95` provides the other three laws at
  every option and `ordAcyclic` at none in general (`PTX95.not_provides_ordAcyclic`).
  `PTX95.reads_latest` takes the finiteness of `writesBefore`, `PTX95.reads_latest_lf` and
  `PTX95.rf_latest` take local finiteness, and `PTX95.reads_latest_of_finite` and
  `PTX95.rf_latest_of_finite` take finitely many events (the candidates of interleavings, on
  `Fin n`, are such). `PTX95.readsInit_of_empty` is the initial-value statement.

**What is a premise.** Local finiteness (or the finiteness of `writesBefore X o r ℓ`), the
nonemptiness of `writesBefore X o r ℓ`, D1's ordering hypothesis (or, in `reads_latest`, that
causality order is a tournament on `writesBefore X o r ℓ`), and that `r` does not read `ℓ` from
itself are premises: none follows from the clauses, and the ordering hypothesis fails for racing
writes. REDESIGN.md 4.3 step 4 derives local finiteness from `ordAcyclic`, finitely many agents,
program order of type at most ω and finitely many incoming edges per event, and
`CauseFinite.of_premises` proves it with `BaseAcyclic` in place of `ordAcyclic`: the derivation
needs an acyclic order that contains program order, and causality order (`Cause`), whose
acyclicity is `PTX.Cand`'s law `ordAcyclic`, relates only overlapping events; that `ordAcyclic`
implies `BaseAcyclic` is not proved, and neither follows from the clauses.
`Exec.LocallyFinite` (GPUCore/Progress.lean) is a different law, about program order
predecessors in `Machine.Exec`: no map from a `Machine.Exec` to a `PTX.Cand` exists, and
finitely many program order predecessors of each event would not bound the writes before a read
in causality order, which also come from other threads through synchronization. Well-formedness
excludes a read reading from itself only when the read is not a write (`not_rf_self`); for a
read-modify-write it is a premise. The laws are premises of the candidate theorems; at `PTX95`
they come from `Cand.Allowed`, except `ordAcyclic`. Proved: the latest write exists (finiteness
and acyclicity) and is unique (acyclicity); under the ordering hypothesis the read reads `ℓ` from
it and from no other write (`noReadStale` and `coOrd` make a related source the latest,
`noReadFuture` excludes the writes after `r`, `Cand.WellFormed` makes the source a write of `ℓ`
and unique, and the ordering hypothesis relates it to `r`); and with no write of `ℓ` before `r`
the read takes the initial value. Without the ordering hypothesis nothing relates the source to
`r`: a read in a race may read from a write that causality order does not relate to it.
-/

@[expose] public section

namespace GPUCore

variable {α : Type*} {r : α → α → Prop} {s : Set α}

/-- `w` is an `r`-latest element of `s`: it lies in `s`, and every other element of `s` is
`r`-before it. -/
def IsLatest (r : α → α → Prop) (s : Set α) (w : α) : Prop := w ∈ s ∧ ∀ v ∈ s, v ≠ w → r v w

/-- An acyclic tournament on `s` is transitive between elements of `s`, through any element. -/
private theorem tournament_trans (ht : s.Pairwise fun a b => r a b ∨ r b a)
    (ha : ∀ a, ¬ Relation.TransGen r a a) {a b c : α} (has : a ∈ s) (hcs : c ∈ s) (hab : r a b)
    (hbc : r b c) : r a c := by
  by_cases h : a = c
  · subst h
    exact (ha a (.tail (.single hab) hbc)).elim
  · exact (ht has hcs h).resolve_right fun hca => ha a (.tail (.tail (.single hab) hbc) hca)

/-- **An acyclic tournament is a strict total order** on its set, for every relation `r` and set
`s`, finite or not: when `r` relates every two distinct elements of `s` one way or the other and
its transitive closure relates no element to itself, `r` restricted to `s` is trichotomous,
irreflexive and transitive. -/
theorem isStrictTotalOrder_of_acyclic (ht : s.Pairwise fun a b => r a b ∨ r b a)
    (ha : ∀ a, ¬ Relation.TransGen r a a) : IsStrictTotalOrder s fun a b => r a.1 b.1 where
  trichotomous a b h₁ h₂ :=
    Subtype.ext (Classical.byContradiction fun h => (ht a.2 b.2 h).elim h₁ h₂)
  irrefl a h := ha a.1 (.single h)
  trans a _ c h₁ h₂ := tournament_trans ht ha a.2 c.2 h₁ h₂

/-- **An acyclic relation has at most one latest element** in a set, for every relation `r` and
set `s`: two `r`-latest elements of `s` that differ are each `r`-before the other, a cycle. -/
theorem IsLatest.unique (ha : ∀ a, ¬ Relation.TransGen r a a) {w₁ w₂ : α}
    (h₁ : IsLatest r s w₁) (h₂ : IsLatest r s w₂) : w₁ = w₂ :=
  Classical.byContradiction fun hne =>
    ha w₁ (.tail (.single (h₂.2 w₁ h₁.1 hne)) (h₁.2 w₂ h₂.1 (Ne.symm hne)))

/-- A nonempty finite subset of `s`, a set on which `r` is an acyclic tournament, has an
`r`-latest element. -/
private theorem exists_latest_finset (ht : s.Pairwise fun a b => r a b ∨ r b a)
    (ha : ∀ a, ¬ Relation.TransGen r a a) (t : Finset α) :
    ↑t ⊆ s → t.Nonempty → ∃ w ∈ t, ∀ v ∈ t, v ≠ w → r v w := by
  classical
  refine Finset.induction_on t (fun _ h => absurd h Finset.not_nonempty_empty) ?_
  intro a t hat ih hts _
  have has : a ∈ s := hts (Finset.mem_insert_self a t)
  have hts' : ↑t ⊆ s := fun x hx => hts (Finset.mem_insert_of_mem hx)
  rcases t.eq_empty_or_nonempty with rfl | htne
  · refine ⟨a, Finset.mem_insert_self a ∅, fun v hv hva => ?_⟩
    exact absurd ((Finset.mem_insert.1 hv).resolve_left hva) (Finset.notMem_empty v)
  · obtain ⟨w, hw, hlat⟩ := ih hts' htne
    have haw : a ≠ w := fun h => hat (by rw [h]; exact hw)
    rcases ht has (hts' hw) haw with h | h
    · refine ⟨w, Finset.mem_insert_of_mem hw, fun v hv hvw => ?_⟩
      rcases Finset.mem_insert.1 hv with rfl | hv
      · exact h
      · exact hlat v hv hvw
    · refine ⟨a, Finset.mem_insert_self a t, fun v hv hva => ?_⟩
      rcases Finset.mem_insert.1 hv with rfl | hv
      · exact absurd rfl hva
      · by_cases hvw : v = w
        · rw [hvw]
          exact h
        · exact tournament_trans ht ha (hts' hv) has (hlat v hv hvw) h

/-- **The latest element of a finite acyclic tournament** (LANES.md A13), for every relation `r`
and set `s`: when `s` is finite and nonempty and `r` is an acyclic tournament on it, `s` has exactly
one `r`-latest element. -/
theorem existsUnique_latest (hs : s.Finite) (hne : s.Nonempty)
    (ht : s.Pairwise fun a b => r a b ∨ r b a) (ha : ∀ a, ¬ Relation.TransGen r a a) :
    ∃! w, IsLatest r s w := by
  obtain ⟨t, rfl⟩ := hs.exists_finset_coe
  obtain ⟨w, hw, h⟩ := exists_latest_finset ht ha t subset_rfl (Finset.coe_nonempty.1 hne)
  exact ⟨w, ⟨hw, h⟩, fun _ h' => h'.unique ha ⟨hw, h⟩⟩

namespace PTX

namespace Cand

variable (X : Cand)

/-- The writes of the byte `ℓ` that precede the event `r` in causality order under `o`: those that
a read `r` of `ℓ` can read `ℓ` from among the writes related to it in causality order, since
`noReadFuture` excludes the later ones. -/
def writesBefore (o : PTXOptions) (r : X.E) (ℓ : ℕ) : Set X.E :=
  {w | (X.lab w).IsWrite ∧ (X.lab w).Byte ℓ ∧ X.Cause o.fenceProxy o.causality w r}

/-- **D1's ordering hypothesis** at the read `r` and the byte `ℓ` under `o` (REDESIGN.md 4.3
step 4: "A read's overlapping writes are pairwise `ord`-related with it and with each other"),
with causality order as `ord`: causality order relates every write of `ℓ` other than `r` to `r`
one way or the other, and every two distinct writes of `ℓ` to each other one way or the other. -/
def Ordered (o : PTXOptions) (r : X.E) (ℓ : ℕ) : Prop :=
  (∀ w, (X.lab w).IsWrite → (X.lab w).Byte ℓ → w ≠ r →
    X.Cause o.fenceProxy o.causality w r ∨ X.Cause o.fenceProxy o.causality r w) ∧
  {w | (X.lab w).IsWrite ∧ (X.lab w).Byte ℓ}.Pairwise fun a b =>
    X.Cause o.fenceProxy o.causality a b ∨ X.Cause o.fenceProxy o.causality b a

/-- **D1's local finiteness** of the candidate `X` under `o` (REDESIGN.md 4.3 step 4, LANES.md
A13's `Exec.locallyFinite`): every event has finitely many predecessors in causality order. A
premise of the theorems that use it, which `CauseFinite.of_premises` derives from REDESIGN.md
4.3 step 4's premises (`FiniteAgents`, `PoOmega`, `FiniteIn` and `BaseAcyclic`, the last in place
of `ordAcyclic`). It is not `Exec.LocallyFinite` (GPUCore/Progress.lean),
which counts the program order predecessors of a machine execution. -/
def CauseFinite (o : PTXOptions) : Prop :=
  ∀ e, {a | X.Cause o.fenceProxy o.causality a e}.Finite

/-- **Finitely many keys** under `κ` (the first premise of the finite-partition argument
`CauseFinite.of_keys`): the keys `κ` gives the labels of the events of `X` are
finitely many. `FiniteAgents` is this at the qualified thread id `Label.tid`, and round 103's
premise is this at the thread number `Label.thread`. -/
def FiniteKeys {K : Type*} (κ : Label → K) : Prop := {k | ∃ e, κ (X.lab e) = k}.Finite

/-- **Program order of type at most ω on each key** of `κ` (the second premise of
`CauseFinite.of_keys`): every event has finitely many program-order predecessors,
and program order relates every two distinct events with the same key one way or the other.
`PoOmega` is this at `Label.tid` (`Label.SameThread`), and round 103's premise is this at
`Label.thread`. -/
def PoOmegaOn {K : Type*} (κ : Label → K) : Prop :=
  (∀ e, {a | X.po a e}.Finite) ∧ ∀ a b, κ (X.lab a) = κ (X.lab b) → a ≠ b → X.po a b ∨ X.po b a

/-- **Finitely many agents** (REDESIGN.md 4.3 step 4's premise of local finiteness): the threads
of the events of `X`, each its GPU, cluster, CTA and number (`Label.tid`), are
finitely many. It is `FiniteKeys Label.tid`. -/
def FiniteAgents : Prop := {t | ∃ e, (X.lab e).tid = t}.Finite

/-- **Program order of type at most ω** (REDESIGN.md 4.3 step 4's premise of local finiteness), on
each thread: every event has finitely many program-order predecessors, and program order relates
every two distinct events of one thread (`Label.SameThread`) one way or the
other. It is `PoOmegaOn Label.tid`. -/
def PoOmega : Prop :=
  (∀ e, {a | X.po a e}.Finite) ∧
    ∀ a b, (X.lab a).SameThread (X.lab b) → a ≠ b → X.po a b ∨ X.po b a

/-- **Finitely many incoming edges per event** (REDESIGN.md 4.3 step 4's premise of local
finiteness) under `o`, for the edges that make causality order (`Cause`): every event has finitely
many predecessors in program order or synchronizes-with (the steps of base causality order,
`Base`), and finitely many in `Step` (the first step of a causality path that is not one of base
causality order). -/
def FiniteIn (o : PTXOptions) : Prop :=
  ∀ e, {a | X.po a e ∨ X.SW o.fenceProxy a e}.Finite ∧
    {a | X.Step o.fenceProxy o.causality a e}.Finite

/-- **Base causality order is acyclic** under `o`: no event precedes itself in `Base`. The
hypothesis that stands for REDESIGN.md 4.3 step 4's `ordAcyclic` in the derivation of local
finiteness (`CauseFinite.of_premises`), which needs an acyclic order that contains program
order. `PTX.Cand`'s law `ordAcyclic` has the acyclicity of causality order (`Cause`), which relates
only events that overlap (`PPBase`) and does not contain program order; that it implies
`BaseAcyclic` is not proved. -/
def BaseAcyclic (o : PTXOptions) : Prop := ∀ a, ¬ X.Base o.fenceProxy a a

variable {X} {o : PTXOptions}

/-- **A read takes the latest write it reads** (LANES.md A13), for every candidate, option, read,
byte and set of writes, from `noReadStale` and `coOrd`: when `W` is a set of writes of `ℓ` that
precede `r` in causality order and causality order relates every two distinct writes of `W` one way
or the other, a write `w₀` of `W` that `r` reads `ℓ` from is the causality-latest write of `W`.
A write of `W` after `w₀` in causality order would follow it in coherence (`coOrd`), so `r` would
read `ℓ` from before it (`ReadsBefore`), which `noReadStale` forbids. -/
@[stratum U]
theorem isLatest_of_rf (hs : X.holds o .noReadStale) (hc : X.holds o .coOrd) {r : X.E} {ℓ : ℕ}
    {W : Set X.E} (hW : W ⊆ X.writesBefore o r ℓ)
    (ht : W.Pairwise fun a b =>
      X.Cause o.fenceProxy o.causality a b ∨ X.Cause o.fenceProxy o.causality b a)
    {w₀ : X.E} (hw₀ : w₀ ∈ W) (hrf : X.rf w₀ r ℓ) :
    IsLatest (X.Cause o.fenceProxy o.causality) W w₀ := by
  refine ⟨hw₀, fun v hv hne => (ht hv hw₀ hne).resolve_right fun h => ?_⟩
  obtain ⟨hw, hb, hvr⟩ := hW hv
  obtain ⟨hw', hb', -⟩ := hW hw₀
  exact hs v r ℓ hvr ⟨hw, hb, .inl ⟨w₀, hrf, hc w₀ v hw' hw ⟨ℓ, hb', hb⟩ h⟩⟩

/-- **D1's value lemma on finite executions** (LANES.md A13), for every candidate, option, read
and byte: in a candidate whose reads-from takes a byte of a write (the first conjunct of
`Cand.WellFormed`) and which keeps the laws `noReadFuture`, `noReadStale`, `coOrd` and
`ordAcyclic`, when the writes of `ℓ` before `r` in causality order (`writesBefore`) are finitely
many and at least one, and causality order relates every two distinct ones one way or the other,
they have a causality-latest write `w`; every write that `r` reads `ℓ` from and that causality
order relates to `r` either way is `w`; and `r` does not read `ℓ` from the initial value. It does
not conclude that `r` reads `ℓ` from `w`, since nothing here relates the source to `r`:
`rf_latest` does, under D1's ordering hypothesis (`Ordered`). -/
@[stratum U]
theorem reads_latest (hwf : X.WellFormed) (hf : X.holds o .noReadFuture)
    (hs : X.holds o .noReadStale) (hc : X.holds o .coOrd) (ha : X.holds o .ordAcyclic)
    {r : X.E} {ℓ : ℕ} (hfin : (X.writesBefore o r ℓ).Finite)
    (hne : (X.writesBefore o r ℓ).Nonempty)
    (ht : (X.writesBefore o r ℓ).Pairwise fun a b =>
      X.Cause o.fenceProxy o.causality a b ∨ X.Cause o.fenceProxy o.causality b a) :
    ∃ w, IsLatest (X.Cause o.fenceProxy o.causality) (X.writesBefore o r ℓ) w ∧
      (∀ w', X.rf w' r ℓ →
        (X.Cause o.fenceProxy o.causality w' r ∨ X.Cause o.fenceProxy o.causality r w') →
          w' = w) ∧ ¬ X.ReadsInit r ℓ := by
  obtain ⟨w, hw, -⟩ := existsUnique_latest hfin hne ht ha
  refine ⟨w, hw, fun w' hrf hrel => ?_, fun hi => ?_⟩
  · obtain ⟨hw', -, hb', -⟩ := hwf.1 w' r ℓ hrf
    have hmem : w' ∈ X.writesBefore o r ℓ :=
      ⟨hw', hb', hrel.resolve_right fun h => hf r w' ℓ h hrf⟩
    exact (isLatest_of_rf hs hc subset_rfl ht hmem hrf).unique ha hw
  · obtain ⟨v, hv, hb, hvr⟩ := hne
    exact hs v r ℓ hvr ⟨hv, hb, .inr hi⟩

/-- **A read that is not a write does not read from itself**, for every well-formed candidate
(`Cand.WellFormed`: a reads-from source is a write), event and byte. -/
@[stratum U]
theorem not_rf_self (hwf : X.WellFormed) {r : X.E} (h : ¬ (X.lab r).IsWrite) (ℓ : ℕ) :
    ¬ X.rf r r ℓ :=
  fun hrf => h (hwf.1 r r ℓ hrf).1

/-- **The read reads from the latest write** (LANES.md A13), for every candidate,
option, read and byte: in a candidate whose reads-from is well formed (`Cand.WellFormed`) and
which keeps the laws `noReadFuture`, `noReadStale`, `coOrd` and `ordAcyclic`, let `r` read the
byte `ℓ` and not read it from itself, let D1's ordering hypothesis hold at `r` and `ℓ`
(`Ordered`), and let the writes of `ℓ` before `r` in causality order (`writesBefore`) be finitely
many and at least one. Then they have a causality-latest write `w`, `r` reads `ℓ` from `w`, and
`r` reads `ℓ` from no other write. The source exists since `r` does not read the initial value
(`reads_latest`); it is a write of `ℓ` (`Cand.WellFormed`), so `Ordered` relates it to `r`, and
`reads_latest` makes it `w`. -/
@[stratum U]
theorem rf_latest (hwf : X.WellFormed) (hf : X.holds o .noReadFuture)
    (hs : X.holds o .noReadStale) (hc : X.holds o .coOrd) (ha : X.holds o .ordAcyclic)
    {r : X.E} {ℓ : ℕ} (hr : (X.lab r).IsRead ∧ (X.lab r).Byte ℓ) (hself : ¬ X.rf r r ℓ)
    (hord : X.Ordered o r ℓ) (hfin : (X.writesBefore o r ℓ).Finite)
    (hne : (X.writesBefore o r ℓ).Nonempty) :
    ∃ w, IsLatest (X.Cause o.fenceProxy o.causality) (X.writesBefore o r ℓ) w ∧ X.rf w r ℓ ∧
      ∀ w', X.rf w' r ℓ → w' = w := by
  have ht : (X.writesBefore o r ℓ).Pairwise fun a b =>
      X.Cause o.fenceProxy o.causality a b ∨ X.Cause o.fenceProxy o.causality b a :=
    fun a ha b hb hab => hord.2 (x := a) ⟨ha.1, ha.2.1⟩ (y := b) ⟨hb.1, hb.2.1⟩ hab
  obtain ⟨w, hw, hu, hi⟩ := reads_latest hwf hf hs hc ha hfin hne ht
  obtain ⟨w', hrf⟩ : ∃ w', X.rf w' r ℓ :=
    Classical.byContradiction fun h => hi ⟨hr.1, hr.2, fun w' h' => h ⟨w', h'⟩⟩
  obtain ⟨hw', -, hb', -⟩ := hwf.1 w' r ℓ hrf
  obtain rfl := hu w' hrf (hord.1 w' hw' hb' fun h => hself (h ▸ hrf))
  exact ⟨w', hw, hrf, fun v hv => hwf.2.1 v w' r ℓ hv hrf⟩

/-- **A read with no write before it takes the initial value** (LANES.md A13; REDESIGN.md 4.3
step 4: "The initial value is coherence-first"), for every candidate, option, read and byte: in a
candidate whose reads-from takes a byte of a write (the first conjunct of `Cand.WellFormed`) and
which keeps `noReadFuture`, a read `r` of the byte `ℓ` that does not read `ℓ` from itself, to
which causality order relates every write of `ℓ` other than `r` one way or the other (the first
half of `Ordered`), and before which no write of `ℓ` lies in causality order (`writesBefore` is
empty), reads `ℓ` from the initial value (`ReadsInit`). -/
@[stratum U]
theorem readsInit_of_empty (hwf : X.WellFormed) (hf : X.holds o .noReadFuture) {r : X.E}
    {ℓ : ℕ} (hr : (X.lab r).IsRead ∧ (X.lab r).Byte ℓ) (hself : ¬ X.rf r r ℓ)
    (hrel : ∀ w, (X.lab w).IsWrite → (X.lab w).Byte ℓ → w ≠ r →
      X.Cause o.fenceProxy o.causality w r ∨ X.Cause o.fenceProxy o.causality r w)
    (he : X.writesBefore o r ℓ = ∅) : X.ReadsInit r ℓ := by
  refine ⟨hr.1, hr.2, fun w hrf => ?_⟩
  obtain ⟨hw, -, hb, -⟩ := hwf.1 w r ℓ hrf
  rcases hrel w hw hb fun h => hself (h ▸ hrf) with h | h
  · exact Set.eq_empty_iff_forall_notMem.1 he w ⟨hw, hb, h⟩
  · exact hf r w ℓ h hrf

/-- **Local finiteness bounds the writes before a read**, for every candidate, option, event and
byte: in a candidate that is locally finite under `o` (`CauseFinite`), the writes of `ℓ` before
`r` in causality order (`writesBefore`) are finitely many, since they are causality predecessors
of `r`. -/
@[stratum U]
theorem CauseFinite.finite_writesBefore (h : X.CauseFinite o) (r : X.E) (ℓ : ℕ) :
    (X.writesBefore o r ℓ).Finite :=
  (h r).subset fun _ hw => hw.2.2

/-- **A finite candidate is locally finite**, for every candidate with finitely many events and
every option: each set of causality predecessors is a set of events. -/
@[stratum U]
theorem CauseFinite.of_finite [Finite X.E] (o : PTXOptions) : X.CauseFinite o :=
  fun _ => Set.toFinite _

/-- **The steps of base causality order are well founded** under `o`, for every candidate, key
`κ` and option, when the keys are finitely many (`FiniteKeys κ`), program order has type at most
ω on each key (`PoOmegaOn κ`) and base causality order is acyclic (`BaseAcyclic`): every event is
accessible for program order and synchronizes-with (the finite-partition argument,
for every partition key). An infinite descending chain of steps would visit one key infinitely
often; each later visit precedes the first in base causality order, so, by acyclicity and the
totality of program order on the key, in program order, and the first visit would have
infinitely many program-order predecessors. -/
@[stratum U]
theorem acc_base_on {K : Type*} (κ : Label → K) (ha : X.FiniteKeys κ) (hpo : X.PoOmegaOn κ)
    (hb : X.BaseAcyclic o) (e : X.E) : Acc (fun a b => X.po a b ∨ X.SW o.fenceProxy a b) e := by
  by_contra h0
  let G : X.E → X.E → Prop := fun a b => X.po a b ∨ X.SW o.fenceProxy a b
  have step : ∀ x : {x // ¬ Acc G x}, ∃ y : {y // ¬ Acc G y}, G y.1 x.1 := by
    rintro ⟨x, hx⟩
    by_contra h
    exact hx ⟨x, fun y hy => by_contra fun hn => h ⟨⟨y, hn⟩, hy⟩⟩
  choose g hg using step
  let f : ℕ → X.E := fun n => (g^[n] ⟨e, h0⟩).1
  have hf : ∀ n, G (f (n + 1)) (f n) := fun n => by
    show G (g^[n + 1] ⟨e, h0⟩).1 (g^[n] ⟨e, h0⟩).1
    rw [Function.iterate_succ_apply']
    exact hg _
  have hk : ∀ n k, Relation.TransGen G (f (n + k + 1)) (f n) := by
    intro n k
    induction k with
    | zero => exact .single (hf n)
    | succ k ih => exact .head (hf (n + k + 1)) ih
  have hlt : ∀ n m, n < m → Relation.TransGen G (f m) (f n) := fun n m h => by
    obtain ⟨k, rfl⟩ := Nat.exists_eq_add_of_lt h
    exact hk n k
  have hfib : ∃ t, {n | κ (X.lab (f n)) = t}.Infinite := by
    by_contra hc
    have hc' : ∀ t, {n | κ (X.lab (f n)) = t}.Finite := fun t => by
      by_contra h
      exact hc ⟨t, h⟩
    exact Set.infinite_univ ((ha.biUnion fun t _ => hc' t).subset
      fun n _ => Set.mem_biUnion ⟨f n, rfl⟩ rfl)
  obtain ⟨t, hI⟩ := hfib
  obtain ⟨n₀, hn₀⟩ := hI.nonempty
  have hI' := hI.sdiff (Set.finite_le_nat n₀)
  have hinj : Set.InjOn f ({n | κ (X.lab (f n)) = t} \ {i | i ≤ n₀}) := by
    intro m _ m' _ he
    by_contra hne
    rcases lt_or_gt_of_ne hne with h | h
    · have h' := hlt m m' h
      rw [← he] at h'
      exact hb _ h'
    · have h' := hlt m' m h
      rw [he] at h'
      exact hb _ h'
  have hsub : f '' ({n | κ (X.lab (f n)) = t} \ {i | i ≤ n₀}) ⊆ {a | X.po a (f n₀)} := by
    rintro _ ⟨m, ⟨hm, hle⟩, rfl⟩
    have hc := hlt n₀ m (lt_of_not_ge hle)
    have hne : f m ≠ f n₀ := fun he => by
      rw [he] at hc
      exact hb _ hc
    rcases hpo.2 _ _ ((hm : _ = t).trans (hn₀ : _ = t).symm) hne with h | h
    · exact h
    · exact (hb _ (Relation.TransGen.head (Or.inl h) hc)).elim
  exact Set.Infinite.image hinj hI' ((hpo.1 (f n₀)).subset hsub)

/-- **The steps of base causality order are well founded** under `o`, for every candidate with
finitely many agents (`FiniteAgents`), program order of type at most ω (`PoOmega`) and acyclic
base causality order (`BaseAcyclic`): `acc_base_on` at the qualified thread id `Label.tid`. -/
@[stratum U]
theorem acc_base (ha : X.FiniteAgents) (hpo : X.PoOmega) (hb : X.BaseAcyclic o) (e : X.E) :
    Acc (fun a b => X.po a b ∨ X.SW o.fenceProxy a b) e :=
  acc_base_on Label.tid ha hpo hb e

/-- **The steps of base causality order are well founded** under `o`, for every candidate with
finitely many thread numbers, program order of type at most ω on each thread number and acyclic
base causality order: `acc_base_on` at `Label.thread`, round 103's statement of `acc_base`. -/
@[stratum U]
theorem acc_base_thread (ha : X.FiniteKeys Label.thread) (hpo : X.PoOmegaOn Label.thread)
    (hb : X.BaseAcyclic o) (e : X.E) : Acc (fun a b => X.po a b ∨ X.SW o.fenceProxy a b) e :=
  acc_base_on Label.thread ha hpo hb e

/-- **Base causality order is locally finite** under `o`, for every candidate, key `κ` and option,
with finitely many keys, program order of type at most ω on each key, finitely many incoming edges
per event and acyclic base causality order: every event has finitely many predecessors in `Base`,
by well-founded induction on its steps (`acc_base_on`), since every event has finitely many
incoming steps. -/
@[stratum U]
theorem finite_base_on {K : Type*} (κ : Label → K) (ha : X.FiniteKeys κ) (hpo : X.PoOmegaOn κ)
    (hin : X.FiniteIn o) (hb : X.BaseAcyclic o) (e : X.E) :
    {a | X.Base o.fenceProxy a e}.Finite := by
  induction acc_base_on κ ha hpo hb e with
  | intro e _ ih =>
    refine ((hin e).1.union ((hin e).1.biUnion fun y hy => ih y hy)).subset fun a hx => ?_
    obtain ⟨y, hay, hye⟩ := Relation.TransGen.tail'_iff.mp hx
    rcases Relation.reflTransGen_iff_eq_or_transGen.mp hay with rfl | h
    · exact Or.inl hye
    · exact Or.inr (Set.mem_biUnion hye h)

/-- **Base causality order is locally finite** under `o`, for every candidate with finitely many
agents, program order of type at most ω, finitely many incoming edges per event and acyclic base
causality order: `finite_base_on` at `Label.tid`. -/
@[stratum U]
theorem finite_base (ha : X.FiniteAgents) (hpo : X.PoOmega) (hin : X.FiniteIn o)
    (hb : X.BaseAcyclic o) (e : X.E) : {a | X.Base o.fenceProxy a e}.Finite :=
  finite_base_on Label.tid ha hpo hin hb e

/-- **Base causality order is locally finite** under `o`, for every candidate with finitely many
thread numbers, program order of type at most ω on each thread number, finitely many incoming
edges per event and acyclic base causality order: `finite_base_on` at `Label.thread`, round 103's
statement of `finite_base`. -/
@[stratum U]
theorem finite_base_thread (ha : X.FiniteKeys Label.thread) (hpo : X.PoOmegaOn Label.thread)
    (hin : X.FiniteIn o) (hb : X.BaseAcyclic o) (e : X.E) :
    {a | X.Base o.fenceProxy a e}.Finite :=
  finite_base_on Label.thread ha hpo hin hb e

/-- **Local finiteness from finitely many keys** (REDESIGN.md 4.3 step 4's derivation, for every
partition key), for every candidate, key `κ` and option: a candidate with finitely
many keys (`FiniteKeys κ`), program order of type at most ω on each key (`PoOmegaOn κ`), finitely
many incoming edges per event (`FiniteIn`) and acyclic base causality order (`BaseAcyclic`, which
stands for the step's `ordAcyclic`) is locally finite under `o`. A causality predecessor of `e`
precedes it in base causality order, whose predecessors are finitely many (`finite_base_on`), or
takes a `Step` to such a predecessor. -/
@[stratum U]
theorem CauseFinite.of_keys {K : Type*} (κ : Label → K) (ha : X.FiniteKeys κ)
    (hpo : X.PoOmegaOn κ) (hin : X.FiniteIn o) (hb : X.BaseAcyclic o) : X.CauseFinite o :=
  fun e => ((finite_base_on κ ha hpo hin hb e).union ((finite_base_on κ ha hpo hin hb e).biUnion
    fun z _ => (hin z).2)).subset fun a h => by
    rcases h with ⟨h, -⟩ | ⟨z, hs, hz, -⟩
    · exact Or.inl h
    · exact Or.inr (Set.mem_biUnion hz hs)

/-- **Local finiteness from REDESIGN.md 4.3 step 4's premises** (LANES.md A13's target), for every
candidate and option: a candidate with finitely many agents (`FiniteAgents`), program order of type
at most ω (`PoOmega`), finitely many incoming edges per event (`FiniteIn`) and acyclic base
causality order (`BaseAcyclic`, which stands for the step's `ordAcyclic`) is locally finite under
`o`: `CauseFinite.of_keys` at `Label.tid`. -/
@[stratum U]
theorem CauseFinite.of_premises (ha : X.FiniteAgents) (hpo : X.PoOmega) (hin : X.FiniteIn o)
    (hb : X.BaseAcyclic o) : X.CauseFinite o :=
  CauseFinite.of_keys Label.tid ha hpo hin hb

/-- **Local finiteness from finitely many thread numbers**, for every candidate and option: a
candidate with finitely many thread numbers, program order of type at most ω on each thread
number, finitely many incoming edges per event and acyclic base causality order is locally finite
under `o`: `CauseFinite.of_keys` at `Label.thread`, round 103's statement of
`CauseFinite.of_premises`. -/
@[stratum U]
theorem CauseFinite.of_threads (ha : X.FiniteKeys Label.thread)
    (hpo : X.PoOmegaOn Label.thread) (hin : X.FiniteIn o) (hb : X.BaseAcyclic o) :
    X.CauseFinite o :=
  CauseFinite.of_keys Label.thread ha hpo hin hb

/-- **A well-formed candidate's program order is of type at most ω** (`PoOmega`; audit 108 L1,
BUGS.md B158), for every well-formed candidate (`Cand.WellFormed`): its clause `Cand.PoOrder` gives
every event finitely many program-order predecessors and relates two events of one thread
(`Label.SameThread`) one way or the other when they are distinct. -/
@[stratum U]
theorem WellFormed.poOmega (hX : X.WellFormed) : X.PoOmega :=
  ⟨hX.poOrder.2.2.1, fun a b hs hne => (hX.poOrder.2.2.2 a b hs).resolve_left hne⟩

/-- **The steps of base causality order are well founded** under `o`, for every well-formed
candidate (`Cand.WellFormed`) with finitely many agents (`FiniteAgents`) and acyclic base
causality order (`BaseAcyclic`): `acc_base` with its `PoOmega` premise given by
well-formedness (`WellFormed.poOmega`). `acc_base` keeps the premise, since it takes any
candidate. -/
@[stratum U]
theorem acc_base_of_wellFormed (hX : X.WellFormed) (ha : X.FiniteAgents) (hb : X.BaseAcyclic o)
    (e : X.E) : Acc (fun a b => X.po a b ∨ X.SW o.fenceProxy a b) e :=
  acc_base ha hX.poOmega hb e

/-- **Base causality order is locally finite** under `o`, for every well-formed candidate
(`Cand.WellFormed`) with finitely many agents, finitely many incoming edges per event and acyclic
base causality order: `finite_base` with its `PoOmega` premise given by
well-formedness (`WellFormed.poOmega`). `finite_base` keeps the premise, since it takes any
candidate. -/
@[stratum U]
theorem finite_base_of_wellFormed (hX : X.WellFormed) (ha : X.FiniteAgents) (hin : X.FiniteIn o)
    (hb : X.BaseAcyclic o) (e : X.E) : {a | X.Base o.fenceProxy a e}.Finite :=
  finite_base ha hX.poOmega hin hb e

/-- **Local finiteness of a well-formed candidate** under `o`, for every
well-formed candidate (`Cand.WellFormed`) with finitely many agents (`FiniteAgents`), finitely
many incoming edges per event (`FiniteIn`) and acyclic base causality order (`BaseAcyclic`):
`CauseFinite.of_premises` with its `PoOmega` premise given by well-formedness
(`WellFormed.poOmega`). `CauseFinite.of_premises` keeps the premise, since it takes any
candidate. -/
@[stratum U]
theorem CauseFinite.of_wellFormed (hX : X.WellFormed) (ha : X.FiniteAgents) (hin : X.FiniteIn o)
    (hb : X.BaseAcyclic o) : X.CauseFinite o :=
  CauseFinite.of_premises ha hX.poOmega hin hb

end Cand

end PTX

open PTX

variable {P : Prog} {O : SpaceObs P} {o : PTXOptions}

/-- **D1's value lemma for `PTX95`** (LANES.md A13), for every program, observations, option,
launch, consistent candidate, read and byte, when the raw model of `PTX95 P O o` provides
`ordAcyclic` (a premise: `PTX95.provides_ordAcyclic` gives it for programs of valid interleavings,
and `PTX95.not_provides_ordAcyclic` shows it fails in general): `Cand.reads_latest`, with
reads-from from `Cand.WellFormed` and the other three laws from `Cand.Allowed`. -/
@[stratum U]
theorem PTX95.reads_latest [h : Provides (PTX95 P O o) .ordAcyclic] {L : Launch}
    (X : (ptxSpace P O).Exec L) (hX : (PTX95 P O o).Consistent X) {r : X.1.E} {ℓ : ℕ}
    (hfin : (X.1.writesBefore o r ℓ).Finite) (hne : (X.1.writesBefore o r ℓ).Nonempty)
    (ht : (X.1.writesBefore o r ℓ).Pairwise fun a b =>
      X.1.Cause o.fenceProxy o.causality a b ∨ X.1.Cause o.fenceProxy o.causality b a) :
    ∃ w, IsLatest (X.1.Cause o.fenceProxy o.causality) (X.1.writesBefore o r ℓ) w ∧
      (∀ w', X.1.rf w' r ℓ →
        (X.1.Cause o.fenceProxy o.causality w' r ∨ X.1.Cause o.fenceProxy o.causality r w') →
          w' = w) ∧ ¬ X.1.ReadsInit r ℓ :=
  Cand.reads_latest hX.1 (PTX95.provides_noReadFuture.holds X hX)
    (PTX95.provides_noReadStale.holds X hX) (PTX95.provides_coOrd.holds X hX) (h.holds X hX)
    hfin hne ht

/-- **D1's value lemma for `PTX95` on locally finite candidates** (LANES.md A13), for every
program, observations, option, launch, consistent candidate that is locally finite under `o`
(`Cand.CauseFinite`, a premise), read and byte, when the raw model of `PTX95 P O o` provides
`ordAcyclic`: `PTX95.reads_latest` with the finiteness of `writesBefore` from local finiteness
(`Cand.CauseFinite.finite_writesBefore`). -/
@[stratum U]
theorem PTX95.reads_latest_lf [h : Provides (PTX95 P O o) .ordAcyclic] {L : Launch}
    (X : (ptxSpace P O).Exec L) (hX : (PTX95 P O o).Consistent X) (hlf : X.1.CauseFinite o)
    {r : X.1.E} {ℓ : ℕ} (hne : (X.1.writesBefore o r ℓ).Nonempty)
    (ht : (X.1.writesBefore o r ℓ).Pairwise fun a b =>
      X.1.Cause o.fenceProxy o.causality a b ∨ X.1.Cause o.fenceProxy o.causality b a) :
    ∃ w, IsLatest (X.1.Cause o.fenceProxy o.causality) (X.1.writesBefore o r ℓ) w ∧
      (∀ w', X.1.rf w' r ℓ →
        (X.1.Cause o.fenceProxy o.causality w' r ∨ X.1.Cause o.fenceProxy o.causality r w') →
          w' = w) ∧ ¬ X.1.ReadsInit r ℓ :=
  PTX95.reads_latest X hX (hlf.finite_writesBefore r ℓ) hne ht

/-- **D1's value lemma for `PTX95` on finite candidates** (LANES.md A13), for every program,
observations, option, launch, consistent candidate with finitely many events, read and byte, when
the raw model of `PTX95 P O o` provides `ordAcyclic`: `PTX95.reads_latest_lf`, since a finite
candidate is locally finite (`Cand.CauseFinite.of_finite`). The finiteness of the events is a
premise: neither `Exec.LocallyFinite` (about program order in `Machine.Exec`) nor the clauses
give it. -/
@[stratum U]
theorem PTX95.reads_latest_of_finite [h : Provides (PTX95 P O o) .ordAcyclic] {L : Launch}
    (X : (ptxSpace P O).Exec L) [hE : Finite X.1.E] (hX : (PTX95 P O o).Consistent X)
    {r : X.1.E} {ℓ : ℕ} (hne : (X.1.writesBefore o r ℓ).Nonempty)
    (ht : (X.1.writesBefore o r ℓ).Pairwise fun a b =>
      X.1.Cause o.fenceProxy o.causality a b ∨ X.1.Cause o.fenceProxy o.causality b a) :
    ∃ w, IsLatest (X.1.Cause o.fenceProxy o.causality) (X.1.writesBefore o r ℓ) w ∧
      (∀ w', X.1.rf w' r ℓ →
        (X.1.Cause o.fenceProxy o.causality w' r ∨ X.1.Cause o.fenceProxy o.causality r w') →
          w' = w) ∧ ¬ X.1.ReadsInit r ℓ :=
  PTX95.reads_latest_lf X hX (.of_finite o) hne ht

/-- **The read reads from the latest write, for `PTX95`** (LANES.md A13), for every
program, observations, option, launch, consistent candidate that is locally finite under `o`
(`Cand.CauseFinite`, a premise), read `r` of a byte `ℓ` that does not read `ℓ` from itself, and
byte, under D1's ordering hypothesis at `r` and `ℓ` (`Cand.Ordered`), when some write of `ℓ`
precedes `r` in causality order and the raw model of `PTX95 P O o` provides `ordAcyclic`: `r`
reads `ℓ` from the causality-latest write of `ℓ` before it and from no other write
(`Cand.rf_latest`, with reads-from from `Cand.WellFormed` and the other three laws from
`Cand.Allowed`). -/
@[stratum U]
theorem PTX95.rf_latest [h : Provides (PTX95 P O o) .ordAcyclic] {L : Launch}
    (X : (ptxSpace P O).Exec L) (hX : (PTX95 P O o).Consistent X) (hlf : X.1.CauseFinite o)
    {r : X.1.E} {ℓ : ℕ} (hr : (X.1.lab r).IsRead ∧ (X.1.lab r).Byte ℓ) (hself : ¬ X.1.rf r r ℓ)
    (hord : X.1.Ordered o r ℓ) (hne : (X.1.writesBefore o r ℓ).Nonempty) :
    ∃ w, IsLatest (X.1.Cause o.fenceProxy o.causality) (X.1.writesBefore o r ℓ) w ∧
      X.1.rf w r ℓ ∧ ∀ w', X.1.rf w' r ℓ → w' = w :=
  Cand.rf_latest hX.1 (PTX95.provides_noReadFuture.holds X hX)
    (PTX95.provides_noReadStale.holds X hX) (PTX95.provides_coOrd.holds X hX) (h.holds X hX)
    hr hself hord (hlf.finite_writesBefore r ℓ) hne

/-- **The read reads from the latest write, for `PTX95` on finite candidates** (LANES.md A13),
for every program, observations, option, launch, consistent candidate with finitely many events,
read and byte, under the premises of `PTX95.rf_latest` other than local finiteness:
`PTX95.rf_latest`, since a finite candidate is locally finite (`Cand.CauseFinite.of_finite`). -/
@[stratum U]
theorem PTX95.rf_latest_of_finite [h : Provides (PTX95 P O o) .ordAcyclic] {L : Launch}
    (X : (ptxSpace P O).Exec L) [hE : Finite X.1.E] (hX : (PTX95 P O o).Consistent X)
    {r : X.1.E} {ℓ : ℕ} (hr : (X.1.lab r).IsRead ∧ (X.1.lab r).Byte ℓ) (hself : ¬ X.1.rf r r ℓ)
    (hord : X.1.Ordered o r ℓ) (hne : (X.1.writesBefore o r ℓ).Nonempty) :
    ∃ w, IsLatest (X.1.Cause o.fenceProxy o.causality) (X.1.writesBefore o r ℓ) w ∧
      X.1.rf w r ℓ ∧ ∀ w', X.1.rf w' r ℓ → w' = w :=
  PTX95.rf_latest X hX (.of_finite o) hr hself hord hne

/-- **A read with no write before it takes the initial value, for `PTX95`** (LANES.md A13), for
every program, observations, option, launch, consistent candidate, read and byte:
`Cand.readsInit_of_empty`, with reads-from from `Cand.WellFormed` and `noReadFuture` from
`Cand.Allowed`; no instance premise. -/
@[stratum U]
theorem PTX95.readsInit_of_empty {L : Launch} (X : (ptxSpace P O).Exec L)
    (hX : (PTX95 P O o).Consistent X) {r : X.1.E} {ℓ : ℕ}
    (hr : (X.1.lab r).IsRead ∧ (X.1.lab r).Byte ℓ) (hself : ¬ X.1.rf r r ℓ)
    (hrel : ∀ w, (X.1.lab w).IsWrite → (X.1.lab w).Byte ℓ → w ≠ r →
      X.1.Cause o.fenceProxy o.causality w r ∨ X.1.Cause o.fenceProxy o.causality r w)
    (he : X.1.writesBefore o r ℓ = ∅) : X.1.ReadsInit r ℓ :=
  Cand.readsInit_of_empty hX.1 (PTX95.provides_noReadFuture.holds X hX) hr hself hrel he

end GPUCore
