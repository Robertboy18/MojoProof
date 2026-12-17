module

/-!
# T-SC for contracts whose clauses are strict

REDESIGN.md 4.2 (LANES.md A5): every well-formed interleaving gives a consistent execution of
any contract whose clauses are acyclicity or irreflexivity of relations inside trace order.

* `Act`, `TEvent` and `Trace`: an interleaving, its events in trace order; each read names the
  write it reads from. `Trace.WF`: each read reads from the latest earlier write to its location,
  or from the initial value when there is none.
* `Graph` and `Trace.graph`: the event graph of an interleaving, with program order, reads-from,
  coherence (trace order on same-location writes) and from-reads.
* `GRel`, a relation of every event graph, and `Strict`, the relations built from `po`, `rf`,
  `co` and `fr` by union, sequence, transitive closure, intersection with any relation, difference
  and filtering. `Strict.lt`: on the graph of a well-formed trace, a strict relation lies inside
  trace order.
* `Clause`, `ClauseModel`, `ClauseModel.AllStrict` and `tsc_strict`.
* `Strict` rejects `acyclic loc` (`not_strict_sameLoc`, `not_allStrict_acyclic_sameLoc`) and
  `empty po` (`not_allStrict_empty_po`, and `empty_po_fails`: some well-formed trace has a
  program-order edge).

The contracts here are clause lists over the event graphs of this file, which are not executions
of an `ExecSpace` and carry no PTX labels. `tsc_ptx95` is in GPUCore/PTXLaws.lean, over its own
interleavings of PTX events (`PTX.Interleaving`).

The file imports nothing but Lean's prelude (`Init`).

SC is one contract among others, not an assumption of the library: GPUCore/SCContract.lean states
it as the `Contract` `SC` over PTX candidates, beside `PTX95` (GPUCore/Contract.lean, "Why
contracts").
-/

@[expose] public section

namespace GPUCore

/-- The kind of a trace event: a read, a write, or neither. -/
inductive Act where
  /-- A read. -/
  | read
  /-- A write. -/
  | write
  /-- Neither a read nor a write. -/
  | other
  deriving Repr, DecidableEq

/-- An event of an interleaving (REDESIGN.md 4.2): its agent, its kind, its location, and, for a
read, the index in the trace of the write it reads from, `none` for the initial value. -/
structure TEvent (A Lc : Type) where
  /-- The agent. -/
  agent : A
  /-- The kind. -/
  act : Act
  /-- The location. -/
  loc : Lc
  /-- For a read, the index of the write it reads from; `none`, the initial value. -/
  src : Option Nat

/-- An interleaving (REDESIGN.md 4.2): `n` events in trace order. -/
structure Trace (A Lc : Type) where
  /-- The number of events. -/
  n : Nat
  /-- The events, in trace order. -/
  ev : Fin n → TEvent A Lc

/-- An event graph: events, what each is, and program order, reads-from, coherence and
from-reads. -/
structure Graph (A Lc : Type) where
  /-- The events. -/
  E : Type
  /-- What each event is. -/
  ev : E → TEvent A Lc
  /-- Program order. -/
  po : E → E → Prop
  /-- Reads-from, from the write to the read. -/
  rf : E → E → Prop
  /-- Coherence order. -/
  co : E → E → Prop
  /-- From-reads, from the read to the write. -/
  fr : E → E → Prop

/-- A relation of every event graph: for each graph, a relation on its events. -/
abbrev GRel (A Lc : Type) : Type 1 := (G : Graph A Lc) → G.E → G.E → Prop

variable {A Lc : Type}

namespace Trace

/-- A well-formed interleaving (REDESIGN.md 4.2): every read reads from the initial value, when no
earlier write is to its location, or from the latest earlier write to its location. -/
def WF (tr : Trace A Lc) : Prop :=
  ∀ r : Fin tr.n, (tr.ev r).act = .read →
    ((tr.ev r).src = none ∧ ∀ k : Fin tr.n, k.val < r.val → (tr.ev k).act = .write →
      (tr.ev k).loc ≠ (tr.ev r).loc) ∨
    (∃ w : Fin tr.n, (tr.ev r).src = some w.val ∧ w.val < r.val ∧ (tr.ev w).act = .write ∧
      (tr.ev w).loc = (tr.ev r).loc ∧ ∀ k : Fin tr.n, w.val < k.val → k.val < r.val →
        (tr.ev k).act = .write → (tr.ev k).loc ≠ (tr.ev r).loc)

/-- The event graph of the interleaving `tr` (REDESIGN.md 4.2): program order is trace order
within an agent; a read reads from the write it names; coherence is trace order on writes to one
location; and a read is from-read before every coherence successor of its write and, when it
reads the initial value, before every write to its location. -/
abbrev graph (tr : Trace A Lc) : Graph A Lc where
  E := Fin tr.n
  ev := tr.ev
  po i j := i.val < j.val ∧ (tr.ev i).agent = (tr.ev j).agent
  rf w r := (tr.ev r).act = .read ∧ (tr.ev r).src = some w.val
  co w w' := (tr.ev w).act = .write ∧ (tr.ev w').act = .write ∧ (tr.ev w).loc = (tr.ev w').loc ∧
    w.val < w'.val
  fr r w := (∃ w₀ : Fin tr.n, ((tr.ev r).act = .read ∧ (tr.ev r).src = some w₀.val) ∧
      ((tr.ev w₀).act = .write ∧ (tr.ev w).act = .write ∧ (tr.ev w₀).loc = (tr.ev w).loc ∧
        w₀.val < w.val)) ∨
    ((tr.ev r).act = .read ∧ (tr.ev r).src = none ∧ (tr.ev w).act = .write ∧
      (tr.ev w).loc = (tr.ev r).loc)

variable {tr : Trace A Lc} {a b : Fin tr.n}

/-- A read and a write are distinct events. -/
theorem ne_of_read_write (hr : (tr.ev a).act = .read) (hw : (tr.ev b).act = .write) :
    b.val ≠ a.val := by
  intro he
  have hba : b = a := Fin.ext he
  rw [hba, hr] at hw
  cases hw

/-- Program order lies inside trace order. -/
theorem po_lt (h : tr.graph.po a b) : a.val < b.val := by
  obtain ⟨h₁, _⟩ := h
  exact h₁

/-- Coherence lies inside trace order. -/
theorem co_lt (h : tr.graph.co a b) : a.val < b.val := by
  obtain ⟨_, _, _, h₁⟩ := h
  exact h₁

/-- On a well-formed trace, reads-from lies inside trace order. -/
theorem rf_lt (hw : tr.WF) (h : tr.graph.rf a b) : a.val < b.val := by
  obtain ⟨hr, hs⟩ := h
  rcases hw b hr with ⟨hn, _⟩ | ⟨w, hsw, hlt, _⟩
  · rw [hn] at hs
    cases hs
  · rw [hsw] at hs
    have hwa : w.val = a.val := Option.some.inj hs
    omega

/-- On a well-formed trace, from-reads lies inside trace order. -/
theorem fr_lt (hw : tr.WF) (h : tr.graph.fr a b) : a.val < b.val := by
  rcases h with ⟨w₀, ⟨hr, hs⟩, _, hwb, hloc, hlt⟩ | ⟨hr, hn, hwb, hloc⟩
  · rcases hw a hr with ⟨hn, _⟩ | ⟨w, hsw, _, _, hwloc, hnone⟩
    · rw [hn] at hs
      cases hs
    · rw [hsw] at hs
      have hww : w.val = w₀.val := Option.some.inj hs
      rcases Nat.lt_or_ge a.val b.val with hab | hab
      · exact hab
      · have hne := ne_of_read_write hr hwb
        have hl : (tr.ev b).loc = (tr.ev a).loc := by
          rw [← hloc, ← hwloc, Fin.ext hww]
        exact absurd hl (hnone b (by omega) (by omega) hwb)
  · rcases hw a hr with ⟨_, hno⟩ | ⟨w, hsw, _⟩
    · rcases Nat.lt_or_ge a.val b.val with hab | hab
      · exact hab
      · have hne := ne_of_read_write hr hwb
        exact absurd hloc (hno b (by omega) hwb)
    · rw [hn] at hsw
      cases hsw

end Trace

/-- The relations inside trace order on the graph of every well-formed interleaving
(REDESIGN.md 4.2): `po`, `rf`, `co` and `fr`, closed under union, sequence, transitive closure,
intersection with any relation (`loc`, a predicate, a path or scope test), difference with any
relation, and filtering of both ends. -/
inductive Strict : GRel A Lc → Prop where
  /-- Program order. -/
  | po : Strict fun G => G.po
  /-- Reads-from. -/
  | rf : Strict fun G => G.rf
  /-- Coherence. -/
  | co : Strict fun G => G.co
  /-- From-reads. -/
  | fr : Strict fun G => G.fr
  /-- The union of two strict relations. -/
  | union {r s : GRel A Lc} : Strict r → Strict s → Strict fun G a b => r G a b ∨ s G a b
  /-- The sequence of two strict relations. -/
  | seq {r s : GRel A Lc} : Strict r → Strict s → Strict fun G a c => ∃ b, r G a b ∧ s G b c
  /-- The transitive closure of a strict relation. -/
  | plus {r : GRel A Lc} : Strict r → Strict fun G => Relation.TransGen (r G)
  /-- A strict relation intersected with any relation `s`. -/
  | inter {r : GRel A Lc} (s : GRel A Lc) : Strict r → Strict fun G a b => r G a b ∧ s G a b
  /-- A strict relation minus any relation `s`. -/
  | diff {r : GRel A Lc} (s : GRel A Lc) : Strict r → Strict fun G a b => r G a b ∧ ¬ s G a b
  /-- A strict relation with its ends filtered by `P` and `Q`. -/
  | filt {r : GRel A Lc} (P Q : (G : Graph A Lc) → G.E → Prop) : Strict r →
      Strict fun G a b => P G a ∧ r G a b ∧ Q G b

/-- On the graph of a well-formed interleaving, a strict relation lies inside trace order. -/
theorem Strict.lt {r : GRel A Lc} (h : Strict r) {tr : Trace A Lc} (hw : tr.WF)
    {a b : Fin tr.n} (hab : r tr.graph a b) : a.val < b.val := by
  induction h generalizing a b with
  | po => exact Trace.po_lt hab
  | rf => exact Trace.rf_lt hw hab
  | co => exact Trace.co_lt hab
  | fr => exact Trace.fr_lt hw hab
  | union _ _ ih₁ ih₂ => exact hab.elim ih₁ ih₂
  | seq _ _ ih₁ ih₂ =>
    obtain ⟨c, h₁, h₂⟩ := hab
    exact Nat.lt_trans (ih₁ h₁) (ih₂ h₂)
  | plus _ ih =>
    induction hab with
    | single h₁ => exact ih h₁
    | tail _ h₁ ih' => exact Nat.lt_trans ih' (ih h₁)
  | inter _ _ ih => exact ih hab.1
  | diff _ _ ih => exact ih hab.1
  | filt _ _ _ ih => exact ih hab.2.1

/-- A clause over event graphs (REDESIGN.md 4.2): a relation is acyclic, irreflexive or empty. -/
inductive Clause (A Lc : Type) where
  /-- The relation is acyclic. -/
  | acyclic (r : GRel A Lc)
  /-- The relation is irreflexive. -/
  | irreflexive (r : GRel A Lc)
  /-- The relation is empty. -/
  | empty (r : GRel A Lc)

/-- The graph `G` satisfies the clause. -/
def Clause.Holds : Clause A Lc → Graph A Lc → Prop
  | .acyclic r, G => ∀ a, ¬ Relation.TransGen (r G) a a
  | .irreflexive r, G => ∀ a, ¬ r G a a
  | .empty r, G => ∀ a b, ¬ r G a b

/-- A contract's clauses over event graphs (REDESIGN.md 4.2). -/
structure ClauseModel (A Lc : Type) where
  /-- The clauses. -/
  clauses : List (Clause A Lc)

/-- The graph `G` satisfies every clause of `C`. -/
def ClauseModel.Consistent (C : ClauseModel A Lc) (G : Graph A Lc) : Prop :=
  ∀ c ∈ C.clauses, c.Holds G

/-- Every clause of `C` is the acyclicity or the irreflexivity of a strict relation
(REDESIGN.md 4.2). -/
def ClauseModel.AllStrict (C : ClauseModel A Lc) : Prop :=
  ∀ c ∈ C.clauses, ∃ r, Strict r ∧ (c = .acyclic r ∨ c = .irreflexive r)

/-- T-SC for strict contracts (REDESIGN.md 4.2): when every clause of `C` is the acyclicity or
irreflexivity of a strict relation, the graph of every well-formed interleaving is consistent. -/
theorem tsc_strict {C : ClauseModel A Lc} (hC : C.AllStrict) {tr : Trace A Lc} (hw : tr.WF) :
    C.Consistent tr.graph := by
  intro c hc
  obtain ⟨r, hr, rfl | rfl⟩ := hC c hc
  · intro a ha
    exact Nat.lt_irrefl _ ((Strict.plus hr).lt hw ha)
  · intro a ha
    exact Nat.lt_irrefl _ (hr.lt hw ha)

/-- Same location, as a relation of every event graph. -/
def sameLoc : GRel A Lc := fun G a b => (G.ev a).loc = (G.ev b).loc

/-- Same location is not strict: it relates an event to itself. -/
theorem not_strict_sameLoc [Inhabited A] [Inhabited Lc] : ¬ Strict (sameLoc : GRel A Lc) := by
  intro h
  have hw : (⟨1, fun _ => ⟨default, .other, default, none⟩⟩ : Trace A Lc).WF :=
    fun _ hr => nomatch hr
  exact Nat.lt_irrefl _ (h.lt hw (a := ⟨0, Nat.zero_lt_one⟩) (b := ⟨0, Nat.zero_lt_one⟩) rfl)

/-- `Strict` rejects `acyclic loc`: a model with that clause is not `AllStrict`. -/
theorem not_allStrict_acyclic_sameLoc [Inhabited A] [Inhabited Lc] :
    ¬ (⟨[.acyclic sameLoc]⟩ : ClauseModel A Lc).AllStrict := by
  intro h
  obtain ⟨r, hr, h' | h'⟩ := h _ (List.mem_singleton_self _)
  · cases h'
    exact not_strict_sameLoc hr
  · cases h'

/-- `Strict` rejects `empty po`: a model with that clause is not `AllStrict`. -/
theorem not_allStrict_empty_po :
    ¬ (⟨[.empty fun G => G.po]⟩ : ClauseModel A Lc).AllStrict := by
  intro h
  obtain ⟨r, _, h' | h'⟩ := h _ (List.mem_singleton_self _)
  · cases h'
  · cases h'

/-- The clause `empty po` fails on the graph of some well-formed interleaving. -/
theorem empty_po_fails [Inhabited A] [Inhabited Lc] :
    ∃ tr : Trace A Lc, tr.WF ∧ ¬ (Clause.empty fun G => G.po).Holds tr.graph := by
  refine ⟨⟨2, fun _ => ⟨default, .other, default, none⟩⟩, ?_, ?_⟩
  · intro _ hr
    nomatch hr
  · intro h
    exact h ⟨0, Nat.zero_lt_two⟩ ⟨1, Nat.one_lt_two⟩ ⟨Nat.zero_lt_one, rfl⟩

end GPUCore
