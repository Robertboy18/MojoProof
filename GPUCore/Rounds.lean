module

public import GPUCore.Par
public import Mathlib.Data.Fintype.Sigma
public import Mathlib.Data.Fintype.Sum

/-!
# Round programs on the parallel machine

A program of rounds over the machine of GPUCore/Par.lean, with no vendor in it (the
first step of B301's `runBlock_hw`, GPUCore/ParInst.lean's design note): `workers` workers run
`rounds` rounds, and in each round every worker does its writes, then all workers meet at a
barrier, then every worker does its reads, then all meet at a second barrier (`Par.Rounds`).

* `Par.Rounds.execGraph bar rf`: the execution graph of the program, built directly, for every
  reads-from `rf`: one event per write, read, barrier arrival and barrier wait; program order each
  worker's order; the synchronization edges (and the waiting) from every arrival at a barrier to
  every wait at it, when `bar` holds (`bar = false`: the barriers removed).
* `Par.ExecGraph.RoundOrder`: a graph ordered in rounds, for every machine: no event both reads
  and writes a location, two writes of a location in one round are one event, and happens-before
  orders the writes of a round before the accesses of later rounds and its reads, and the reads of
  a round before the writes of later rounds. `RoundOrder.raceFree`: such a graph is race free;
  `RoundOrder.value`: at the laws, by `Par.ExecGraph.par_value`, each read of a round returns the
  value of the write of its location in the latest round up to its own, or the initial value
  when no round up to its own writes it.
* `Par.Rounds.DisjointWrites`: in every round the writes of the workers, in worker order, are to
  distinct locations (the shape of TorchLean's `DisjointWrites` of a block round).
  `Par.Rounds.roundOrder`: under it the graph with its barriers is ordered in rounds;
  `Par.Rounds.completes`: every graph of the program completes (with or without barriers);
  `Par.Rounds.laws_lastRf`: the graph whose reads-from is the last write
  (`Par.Rounds.lastRf`) has the laws, so `Par.Rounds.value` is about at least one graph.
* `Par.Rounds.value`: **the round value theorem**, for every program with disjoint writes, every
  number of workers and rounds, and every reads-from with the laws.
* `Par.Rounds.laws_unsynced`: the negative control. With the barriers removed, when no worker
  reads a location it writes, the graph in which no read reads from a write has the laws, so a
  read may return the initial value after another worker's write of its round (a stale read);
  with the barriers that graph has not the laws (`Par.Rounds.not_laws_noRf`).
* `Par.Rounds.roundOrder_of_embed`, `Par.Rounds.value_of_embed`: a graph of any machine with a
  map `f` of the program's events to its events is ordered in rounds, race free and meets the
  round value theorem at the images, when its reads and writes are the images of the program's,
  `f` sends each worker's order (at distinct images) and every barrier (arrival to wait) into its
  happens-before, and each fiber of `f` is of one round and one phase (  the location of an event of `P` is one byte, so a four-byte store of a candidate is the image
  of four writes of `P`; before, `f` was injective, which no multibyte access meets).
  GPUCore/RoundsInst.lean states it at the candidates of each memory contract.
* `Par.Rounds.roundOrder_of_gembed`, `Par.Rounds.value_of_gembed`: the same for a
  program whose barriers are not all-worker. `grp t i` is the group of the worker `i` at the
  barrier whose arrivals are at the time `t`; a barrier joins only the workers of one group, and a
  worker alone in its group does not take it (a barrier that a subset of the workers takes: the
  subset one group, every other worker alone). `f` need send an arrival and a wait into the
  graph's happens-before only when the two workers have one group there; the premises on the
  groups are that a write of a location and a later access of it are of one group at the first
  barrier of the write's round, and a read of a location and a later round's write of it of one
  group at the second barrier of the read's round. At one group for every worker these hold by
  `rfl`: `roundOrder`, `roundOrder_of_embed` and `value_of_embed` are its corollaries.
  GPUCoreTest/RoundsGrp.lean gives the graph of a program with group barriers, two programs of
  different sizes whose barriers are each taken by two workers or one, and the control without
  one pair's barrier.
* `Par.Rounds.hb_map`: happens-before of the graph with the barriers goes along every
  map that sends each worker's order and every barrier into a transitive relation; the statements
  of round 196's deleted `hb_of_embed` and `eq_or_hb_of_embed` are its instances
  (GPUCoreTest/RoundsGrp.lean). A graph ordered in rounds does not give them: `RoundOrder`
  orders only writes and reads of one location, not an arrival before a wait, nor an event before
  another worker's access of a different location.

No theorem here builds a candidate of a contract that embeds a round program; GPUCoreTest's
RoundsFrag.lean builds one of a fragment program, for one round program at two sizes.
-/

@[expose] public section

namespace GPUCore.Par

/-! ## Graphs ordered in rounds -/

namespace ExecGraph

variable {A : Arch} {G : ExecGraph A}

/-- **A graph ordered in rounds** at the round numbering `rnd` (for every machine and graph): no
event both reads and writes a location; two writes of a location in one round are one event
(disjoint writes); happens-before orders a write before every write of the location in a later
round, before every read of it in its round or a later one, and a read before every write of its
location in a later round. -/
structure RoundOrder (G : ExecGraph A) (rnd : G.E → ℕ) : Prop where
  /-- No event reads and writes a location. -/
  not_rd_wr : ∀ a ℓ, G.rd a ℓ → ¬ G.wr a ℓ
  /-- Two writes of a location in one round are one event. -/
  wr_wr : ∀ w w' ℓ, G.wr w ℓ → G.wr w' ℓ → rnd w = rnd w' → w = w'
  /-- A write happens before the writes of its location in later rounds. -/
  wr_hb_wr : ∀ w w' ℓ, G.wr w ℓ → G.wr w' ℓ → rnd w < rnd w' → G.Hb w w'
  /-- A write happens before the reads of its location in its round and later ones. -/
  wr_hb_rd : ∀ w r ℓ, G.wr w ℓ → G.rd r ℓ → rnd w ≤ rnd r → G.Hb w r
  /-- A read happens before the writes of its location in later rounds. -/
  rd_hb_wr : ∀ r w ℓ, G.rd r ℓ → G.wr w ℓ → rnd r < rnd w → G.Hb r w

/-- **A graph ordered in rounds is race free** (for every machine, graph and round numbering):
two writes of a location are one event or in different rounds, and a write and a read of it are
ordered by the round of the write being at most that of the read or not. -/
theorem RoundOrder.raceFree {rnd : G.E → ℕ} (hO : G.RoundOrder rnd) : G.RaceFree := by
  rintro a b ℓ ⟨hne, ha, hb, hw⟩
  by_cases hwa : G.wr a ℓ
  · by_cases hwb : G.wr b ℓ
    · rcases lt_trichotomy (rnd a) (rnd b) with h | h | h
      · exact .inl (hO.wr_hb_wr a b ℓ hwa hwb h)
      · exact absurd (hO.wr_wr a b ℓ hwa hwb h) hne
      · exact .inr (hO.wr_hb_wr b a ℓ hwb hwa h)
    · have hrb := hb.resolve_right hwb
      rcases le_or_gt (rnd a) (rnd b) with h | h
      · exact .inl (hO.wr_hb_rd a b ℓ hwa hrb h)
      · exact .inr (hO.rd_hb_wr b a ℓ hrb hwa h)
  · have hra := ha.resolve_right hwa
    have hwb := hw.resolve_left hwa
    rcases le_or_gt (rnd b) (rnd a) with h | h
    · exact .inr (hO.wr_hb_rd b a ℓ hwb hra h)
    · exact .inl (hO.rd_hb_wr a b ℓ hra hwb h)

/-- At most one write is the last before a read in a numbering (for every machine, graph and
numbering). -/
theorem lastBefore_unique {n : ℕ} {e : G.E ≃ Fin n} {w w' r : G.E} {ℓ : A.Loc}
    (h : G.LastBefore e w r ℓ) (h' : G.LastBefore e w' r ℓ) : w = w' :=
  e.injective (le_antisymm (h'.2.2 w h.1 h.2.1) (h.2.2 w' h'.1 h'.2.1))

/-- The sequential value of a read at the last write before it is that write's value (for every
machine, graph, numbering and values). -/
theorem seqVal_of_lastBefore {V : Type} {n : ℕ} {e : G.E ≃ Fin n} (wv : G.E → A.Loc → V)
    (init : A.Loc → V) {w r : G.E} {ℓ : A.Loc} (h : G.LastBefore e w r ℓ) :
    G.seqVal e wv init r ℓ = wv w ℓ := by
  unfold seqVal
  split
  · rename_i hex; rw [lastBefore_unique hex.choose_spec h]
  · rename_i hex; exact absurd ⟨w, h⟩ hex

/-- The sequential value of a read with no write before it is the initial value (for every
machine, graph, numbering and values). -/
theorem seqVal_of_none {V : Type} {n : ℕ} {e : G.E ≃ Fin n} (wv : G.E → A.Loc → V)
    (init : A.Loc → V) {r : G.E} {ℓ : A.Loc} (h : ∀ w, ¬ G.LastBefore e w r ℓ) :
    G.seqVal e wv init r ℓ = init ℓ := by
  unfold seqVal
  split
  · rename_i hex; exact absurd hex.choose_spec (h _)
  · rfl

/-- **The value theorem of a graph ordered in rounds** (for every machine, graph with the laws
ordered in rounds at `rnd`, numbering `e` along happens-before, and values `rv`, `wv`, `init` as
in `par_value`): a read `r` of `ℓ` returns the value `wv w ℓ` of the write `w` of `ℓ` in the
latest round up to `rnd r` that writes `ℓ`, and the initial value `init ℓ` when every write of
`ℓ` is in a later round. `par_value`, with the write `w` the last before `r` in `e`. -/
theorem RoundOrder.value {rnd : G.E → ℕ} (hO : G.RoundOrder rnd) (hL : G.Laws) {n : ℕ}
    (e : G.E ≃ Fin n) (he : ∀ a b, G.Hb a b → e a < e b) {V : Type} (rv wv : G.E → A.Loc → V)
    (init : A.Loc → V) (hv : ∀ w r ℓ, G.rf w r ℓ → rv r ℓ = wv w ℓ)
    (hi : ∀ r ℓ, G.rd r ℓ → (∀ w, ¬ G.rf w r ℓ) → rv r ℓ = init ℓ) {r : G.E} {ℓ : A.Loc}
    (hr : G.rd r ℓ) :
    (∀ w, G.wr w ℓ → rnd w ≤ rnd r → (∀ w', G.wr w' ℓ → rnd w' ≤ rnd r → rnd w' ≤ rnd w) →
      rv r ℓ = wv w ℓ) ∧
    ((∀ w, G.wr w ℓ → rnd r < rnd w) → rv r ℓ = init ℓ) := by
  have hpv := par_value hL hO.raceFree e he rv wv init hv hi r ℓ hr
  refine ⟨fun w hw hle hmax => ?_, fun hlate => ?_⟩
  · rw [hpv]
    refine seqVal_of_lastBefore wv init ⟨hw, he _ _ (hO.wr_hb_rd w r ℓ hw hr hle), ?_⟩
    intro w' hw' hlt
    rcases le_or_gt (rnd w') (rnd r) with h | h
    · rcases (hmax w' hw' h).lt_or_eq with h' | h'
      · exact (he _ _ (hO.wr_hb_wr w' w ℓ hw' hw h')).le
      · exact hO.wr_wr w' w ℓ hw' hw h' ▸ le_rfl
    · exact absurd hlt (not_lt.2 (he _ _ (hO.rd_hb_wr r w' ℓ hr hw' h)).le)
  · rw [hpv]
    exact seqVal_of_none wv init fun w hw =>
      absurd hw.2.1 (not_lt.2 (he _ _ (hO.rd_hb_wr r w ℓ hr hw.1 (hlate w hw.1))).le)

end ExecGraph

/-! ## Round programs -/

/-- **A round program** over the locations `Loc` (every number of workers and rounds):
`workers` workers run `rounds` rounds; in the round `r` the worker `i` writes the locations
`writes r i` in order, every worker arrives at and waits on a barrier, the worker `i` reads the
locations `reads r i` in order, and every worker arrives at and waits on a second barrier. -/
structure Rounds (Loc : Type) where
  /-- The number of workers. -/
  workers : ℕ
  /-- The number of rounds. -/
  rounds : ℕ
  /-- `writes r i`: the locations the worker `i` writes in the round `r`, in order. -/
  writes : ℕ → ℕ → List Loc
  /-- `reads r i`: the locations the worker `i` reads in the round `r`, in order. -/
  reads : ℕ → ℕ → List Loc

namespace Rounds

variable {Loc : Type} (P : Rounds Loc)

/-- The machine of round programs over `Loc`: workers are numbers, one memory space, and the
locations `Loc`. -/
def arch (Loc : Type) : Arch where
  Worker := ℕ
  Space := Unit
  Loc := Loc

/-- The steps of the worker `i` in the round `r`, in its order: its writes (one per position of
`writes r i`), its arrival at and its wait on the first barrier, its reads (one per position of
`reads r i`), and its arrival at and its wait on the second barrier. -/
abbrev Steps (r i : ℕ) : Type :=
  Fin (P.writes r i).length ⊕ Unit ⊕ Unit ⊕ Fin (P.reads r i).length ⊕ Unit ⊕ Unit

/-- The events of the program: a round, a worker and a step of the worker in the round. -/
abbrev Ev : Type := Σ r : Fin P.rounds, Σ i : Fin P.workers, P.Steps r i

/-- The phase of an event in its round: `0` a write, `1` and `2` the arrival and the wait of the
first barrier, `3` a read, `4` and `5` the arrival and the wait of the second barrier. -/
def phase : P.Ev → ℕ
  | ⟨_, _, .inl _⟩ => 0
  | ⟨_, _, .inr (.inl _)⟩ => 1
  | ⟨_, _, .inr (.inr (.inl _))⟩ => 2
  | ⟨_, _, .inr (.inr (.inr (.inl _)))⟩ => 3
  | ⟨_, _, .inr (.inr (.inr (.inr (.inl _))))⟩ => 4
  | ⟨_, _, .inr (.inr (.inr (.inr (.inr _))))⟩ => 5

/-- The position of a write or a read in its worker's list of the round (`0` for the barrier
events). -/
def idx : P.Ev → ℕ
  | ⟨_, _, .inl j⟩ => j
  | ⟨_, _, .inr (.inr (.inr (.inl j)))⟩ => j
  | _ => 0

/-- The time of an event: `6 r + phase`, `r` its round. -/
def time (a : P.Ev) : ℕ := 6 * a.1 + P.phase a

/-- The location an event writes: that of its position in `writes`, for a write. -/
def wloc : P.Ev → Option Loc
  | ⟨r, i, .inl j⟩ => some (P.writes r i)[j]
  | _ => none

/-- The location an event reads: that of its position in `reads`, for a read. -/
def rloc : P.Ev → Option Loc
  | ⟨r, i, .inr (.inr (.inr (.inl j)))⟩ => some (P.reads r i)[j]
  | _ => none

/-- The operation of an event: a store, a signal (a barrier arrival), a wait, or a load. -/
def op (a : P.Ev) : Op :=
  if P.phase a = 0 then .store else if P.phase a = 3 then .load
  else if P.phase a % 3 = 1 then .signal else .wait

/-- `Lt a b`: `a` is at an earlier time than `b`, or at the same time at an earlier position. -/
def Lt (a b : P.Ev) : Prop := P.time a < P.time b ∨ P.time a = P.time b ∧ P.idx a < P.idx b

/-- `Bar a b`: `a` is an arrival at a barrier and `b` a wait on the same barrier (of the same
round), of any workers. -/
def Bar (a b : P.Ev) : Prop := a.1 = b.1 ∧ P.phase a % 3 = 1 ∧ P.phase b = P.phase a + 1

/-- **The execution graph of the round program** at the reads-from `rf` (every `rf`), with the
barriers when `bar` holds: an event per step (`Ev`), the worker its own, a store, load, signal or
wait (`op`), one memory space, the location of a write or a read (`wloc`, `rloc`); program order
the worker's order of its steps; the synchronization edges and the waiting from every arrival at
a barrier to every wait on it (`Bar`) when `bar` holds, none when not; no dependency and no
cover. -/
def execGraph (bar : Bool) (rf : P.Ev → P.Ev → Loc → Prop) : ExecGraph (arch Loc) where
  E := P.Ev
  worker a := (a.2.1 : ℕ)
  op := P.op
  space _ := ()
  rd a ℓ := P.rloc a = some ℓ
  wr a ℓ := P.wloc a = some ℓ
  rf := rf
  po a b := a.2.1 = b.2.1 ∧ P.Lt a b
  sync a b := bar = true ∧ P.Bar a b
  dep _ _ := False
  waitsFor a b := bar = true ∧ P.Bar a b
  cover _ _ := False

/-- **Disjoint writes**: in every round, the locations the workers write, in worker order, are
distinct (the shape of TorchLean's `DisjointWrites` at a block round, with the writes of the
lanes flattened in lane order). -/
def DisjointWrites : Prop :=
  ∀ r < P.rounds, ((List.range P.workers).flatMap (P.writes r)).Nodup

/-- **The read-from of the last write**: `w` writes `ℓ` in a round up to that of `r`, which reads
`ℓ`, and no write of `ℓ` is in a later round up to that of `r`. -/
def lastRf (w r : P.Ev) (ℓ : Loc) : Prop :=
  P.wloc w = some ℓ ∧ P.rloc r = some ℓ ∧ (w.1 : ℕ) ≤ r.1 ∧
    ∀ w' : P.Ev, P.wloc w' = some ℓ → (w'.1 : ℕ) ≤ r.1 → (w'.1 : ℕ) ≤ w.1

variable {P}

/-- A write is in the phase `0`. -/
theorem phase_of_wloc {a : P.Ev} {ℓ : Loc} (h : P.wloc a = some ℓ) : P.phase a = 0 := by
  rcases a with ⟨_, _, _ | _ | _ | _ | _ | _⟩ <;> simp_all [wloc, phase]

/-- A read is in the phase `3`. -/
theorem phase_of_rloc {a : P.Ev} {ℓ : Loc} (h : P.rloc a = some ℓ) : P.phase a = 3 := by
  rcases a with ⟨_, _, _ | _ | _ | _ | _ | _⟩ <;> simp_all [rloc, phase]

/-- No event of the program is an asynchronous copy. -/
theorem op_ne_copy (a : P.Ev) : P.op a ≠ .copy := by
  unfold op; split_ifs <;> decide

/-- `Lt` is transitive. -/
theorem lt_trans {a b c : P.Ev} (h : P.Lt a b) (h' : P.Lt b c) : P.Lt a c := by
  unfold Lt at *; omega

/-- `Lt` is irreflexive. -/
theorem lt_irrefl (a : P.Ev) : ¬ P.Lt a a := by
  unfold Lt; omega

/-- Every execution step of a graph of the program goes forwards in `Lt` (for every program,
barrier choice and reads-from). -/
theorem lt_of_schedStep {bar : Bool} {rf : P.Ev → P.Ev → Loc → Prop} {a b : P.Ev}
    (h : (P.execGraph bar rf).SchedStep a b) : P.Lt a b := by
  have hbar : ∀ {a b : P.Ev}, P.Bar a b → P.Lt a b := by
    rintro a b ⟨h1, -, h3⟩
    have := congrArg Fin.val h1
    left; unfold time; omega
  rcases h with h | h | h | h | h
  · exact h.2
  · exact hbar h.2
  · exact h.elim
  · exact h.elim
  · exact hbar h.2

/-- A path of execution steps of a graph of the program goes forwards in `Lt`. -/
theorem lt_of_transGen {bar : Bool} {rf : P.Ev → P.Ev → Loc → Prop} {a b : P.Ev}
    (h : Relation.TransGen (P.execGraph bar rf).SchedStep a b) : P.Lt a b := by
  induction h with
  | single h => exact lt_of_schedStep h
  | tail _ h ih => exact lt_trans ih (lt_of_schedStep h)

/-- Happens-before of a graph of the program goes forwards in `Lt`. -/
theorem lt_of_hb {bar : Bool} {rf : P.Ev → P.Ev → Loc → Prop} {a b : P.Ev}
    (h : (P.execGraph bar rf).Hb a b) : P.Lt a b :=
  lt_of_transGen (Relation.TransGen.mono (fun _ _ => ExecGraph.schedStep_of_hbStep) _ _ h)

/-- **Every graph of the program completes** (for every program, with or without the barriers,
and every reads-from): every execution step goes forwards in `Lt`. -/
theorem completes (bar : Bool) (rf : P.Ev → P.Ev → Loc → Prop) : (P.execGraph bar rf).Completes :=
  fun a h => lt_irrefl a (lt_of_transGen h)

/-- A barrier orders: an event before an arrival of its worker happens before every event after
a wait on that barrier of the latter's worker (for every program and reads-from, the barriers
kept). -/
theorem hb_of_bar {rf : P.Ev → P.Ev → Loc → Prop} {a b ar wt : P.Ev} (h1 : a.2.1 = ar.2.1)
    (h2 : P.Lt a ar) (h3 : P.Bar ar wt) (h4 : wt.2.1 = b.2.1) (h5 : P.Lt wt b) :
    (P.execGraph true rf).Hb a b :=
  .tail (.tail (.single (.inl ⟨⟨h1, h2⟩, op_ne_copy a⟩)) (.inr (.inl ⟨rfl, h3⟩)))
    (.inl ⟨⟨h4, h5⟩, op_ne_copy wt⟩)

/-- The first barrier of the round `ρ` orders every event before it in time before every event
after it. -/
theorem hb_bar₀ {rf : P.Ev → P.Ev → Loc → Prop} {a b : P.Ev} (ρ : Fin P.rounds)
    (ha : P.time a < 6 * ρ + 1) (hb : 6 * ρ + 2 < P.time b) : (P.execGraph true rf).Hb a b :=
  hb_of_bar (ar := ⟨ρ, a.2.1, .inr (.inl ())⟩) (wt := ⟨ρ, b.2.1, .inr (.inr (.inl ()))⟩) rfl
    (.inl ha) ⟨rfl, by simp [phase], by simp [phase]⟩ rfl (.inl hb)

/-- **Happens-before goes along every map that keeps each worker's order and the barriers**
(for every program, reads-from, map `f` of the program's events into any type and
transitive relation `S` there): when `f` sends each worker's order (`hpo`) and every barrier,
arrival to wait (`hbar`), into `S`, it sends the happens-before of the graph with the barriers
into `S`, each step of a happens-before path of the program being one of program order or a
barrier (the graph has no cover). At `S` the happens-before of a graph of any machine it is the
statement of `hb_of_embed`, at `S` equality or that happens-before the statement of
`eq_or_hb_of_embed`, both deleted in round 196 and kept as examples in
GPUCoreTest/RoundsGrp.lean. -/
theorem hb_map {β : Type*} {S : β → β → Prop} (hS : ∀ a b c, S a b → S b c → S a c)
    {f : P.Ev → β} {rf : P.Ev → P.Ev → Loc → Prop}
    (hpo : ∀ x y, x.2.1 = y.2.1 → P.Lt x y → S (f x) (f y))
    (hbar : ∀ x y, P.Bar x y → S (f x) (f y)) {x y : P.Ev} (h : (P.execGraph true rf).Hb x y) :
    S (f x) (f y) := by
  have step : ∀ x y, (P.execGraph true rf).HbStep x y → S (f x) (f y) := fun x y h => by
    rcases h with h | h | h
    exacts [hpo x y h.1.1 h.1.2, hbar x y h.2, h.elim]
  induction h with
  | single h => exact step _ _ h
  | tail _ h ih => exact hS _ _ _ ih (step _ _ h)

/-- **Disjoint writes make the writes of a location in one round one event** (for every program
with `DisjointWrites`). -/
theorem eq_of_wloc (hD : P.DisjointWrites) {a b : P.Ev} {ℓ : Loc} (ha : P.wloc a = some ℓ)
    (hb : P.wloc b = some ℓ) (h : a.1 = b.1) : a = b := by
  rcases a with ⟨ρ, i, j | _ | _ | _ | _ | _⟩ <;> simp [wloc] at ha
  rcases b with ⟨ρ', i', j' | _ | _ | _ | _ | _⟩ <;> simp [wloc] at hb
  subst h
  have hN := List.nodup_flatMap.1 (hD ρ ρ.2)
  rcases lt_trichotomy (i : ℕ) i' with hi | hi | hi
  · have hd := List.pairwise_iff_getElem.1 hN.2 i i' (by simp) (by simp) hi
    simp only [Function.onFun, List.getElem_range] at hd
    exact absurd (hb ▸ List.getElem_mem _) (List.disjoint_left.1 hd (ha ▸ List.getElem_mem _))
  · obtain rfl : i = i' := Fin.ext hi
    have hj : (j : ℕ) = j' :=
      ((hN.1 i (by simp)).getElem_inj_iff).1 (by simpa using ha.trans hb.symm)
    obtain rfl : j = j' := Fin.ext hj
    rfl
  · have hd := List.pairwise_iff_getElem.1 hN.2 i' i (by simp) (by simp) hi
    simp only [Function.onFun, List.getElem_range] at hd
    exact absurd (ha ▸ List.getElem_mem _) (List.disjoint_left.1 hd (hb ▸ List.getElem_mem _))

end Rounds

/-! ## Graphs that embed a round program with group barriers -/

namespace Rounds

variable {A : Arch} {P : Rounds A.Loc} {G : ExecGraph A}

/-- **A graph that embeds a round program with group barriers is ordered in rounds** (for every machine, graph `G`, program with `DisjointWrites`, barrier groups `grp` and map `f` of
the program's events to `G`'s whose fibers are each of one round and one phase, `hf`, and every
numbering `rnd` of `G`'s events that gives the image of an event its round, `hrnd`). The barrier
whose arrivals are at the time `t` (`6 r + 1` the first of the round `r`, `6 r + 4` the second)
joins only the workers of one group: `f` need send an arrival at it and a wait on it into `G`'s
happens-before only when the two workers have one group `grp t i` there (`hbar`); a worker alone
in its group does not take the barrier, so a barrier that a subset of the workers takes is the
groups of one subset and of single workers. The premises on the groups (`hloc₀`, `hloc₁`): a
write of a location and a later access of it (the same round or a later one) are of workers of
one group at the first barrier of the write's round, and a read of a location and a write of it
in a later round are of workers of one group at the second barrier of the read's round. If the
reads and writes of `G` are the images of the program's, at their locations, and `f` sends each
worker's order, at distinct images, into `G`'s happens-before, `G` is ordered in rounds at `rnd`:
the first barrier of a round orders a write before the accesses of its location by the
write's group, the second a read before the later writes by its group. At one group for every
worker and barrier (`grp` constant) the premises on the groups hold by `rfl` and `hbar` is every
barrier's: `roundOrder`, `roundOrder_of_embed`. -/
theorem roundOrder_of_gembed (grp : ℕ → ℕ → ℕ) (hD : P.DisjointWrites)
    (hloc₀ : ∀ x y : P.Ev, ∀ ℓ, P.wloc x = some ℓ → (P.wloc y = some ℓ ∨ P.rloc y = some ℓ) →
      (x.1 : ℕ) ≤ y.1 → grp (6 * x.1 + 1) x.2.1 = grp (6 * x.1 + 1) y.2.1)
    (hloc₁ : ∀ x y : P.Ev, ∀ ℓ, P.rloc x = some ℓ → P.wloc y = some ℓ → (x.1 : ℕ) < y.1 →
      grp (6 * x.1 + 4) x.2.1 = grp (6 * x.1 + 4) y.2.1)
    {f : P.Ev → G.E} (hf : ∀ x y, f x = f y → x.1 = y.1 ∧ P.phase x = P.phase y)
    {rnd : G.E → ℕ} (hrnd : ∀ x, rnd (f x) = x.1)
    (hrd : ∀ a ℓ, G.rd a ℓ ↔ ∃ x, f x = a ∧ P.rloc x = some ℓ)
    (hwr : ∀ a ℓ, G.wr a ℓ ↔ ∃ x, f x = a ∧ P.wloc x = some ℓ)
    (hpo : ∀ x y, x.2.1 = y.2.1 → P.Lt x y → f x ≠ f y → G.Hb (f x) (f y))
    (hbar : ∀ x y, P.Bar x y → grp (P.time x) x.2.1 = grp (P.time x) y.2.1 → G.Hb (f x) (f y)) :
    G.RoundOrder rnd := by
  have hb0 : ∀ (x y : P.Ev) (ρ : Fin P.rounds), P.time x < 6 * ρ + 1 → 6 * ρ + 2 < P.time y →
      grp (6 * ρ + 1) x.2.1 = grp (6 * ρ + 1) y.2.1 → P.phase x ≠ 1 → P.phase y ≠ 2 →
      G.Hb (f x) (f y) := by
    intro x y ρ hx hy hg h1 h2
    have e1 := hpo x ⟨ρ, x.2.1, .inr (.inl ())⟩ rfl (.inl hx) fun h => h1 (hf _ _ h).2
    have e2 := hbar ⟨ρ, x.2.1, .inr (.inl ())⟩ ⟨ρ, y.2.1, .inr (.inr (.inl ()))⟩
      ⟨rfl, by simp [phase], by simp [phase]⟩ hg
    have e3 := hpo ⟨ρ, y.2.1, .inr (.inr (.inl ()))⟩ y rfl (.inl hy)
      fun h => h2 (hf _ _ h).2.symm
    exact Relation.TransGen.trans (Relation.TransGen.trans e1 e2) e3
  have hb1 : ∀ (x y : P.Ev) (ρ : Fin P.rounds), P.time x < 6 * ρ + 4 → 6 * ρ + 5 < P.time y →
      grp (6 * ρ + 4) x.2.1 = grp (6 * ρ + 4) y.2.1 → P.phase x ≠ 4 → P.phase y ≠ 5 →
      G.Hb (f x) (f y) := by
    intro x y ρ hx hy hg h1 h2
    have e1 := hpo x ⟨ρ, x.2.1, .inr (.inr (.inr (.inr (.inl ()))))⟩ rfl (.inl hx)
      fun h => h1 (hf _ _ h).2
    have e2 := hbar ⟨ρ, x.2.1, .inr (.inr (.inr (.inr (.inl ()))))⟩
      ⟨ρ, y.2.1, .inr (.inr (.inr (.inr (.inr ()))))⟩ ⟨rfl, by simp [phase], by simp [phase]⟩ hg
    have e3 := hpo ⟨ρ, y.2.1, .inr (.inr (.inr (.inr (.inr ()))))⟩ y rfl (.inl hy)
      fun h => h2 (hf _ _ h).2.symm
    exact Relation.TransGen.trans (Relation.TransGen.trans e1 e2) e3
  refine ⟨fun a ℓ hr hw => ?_, fun w w' ℓ hw hw' h => ?_, fun w w' ℓ hw hw' h => ?_,
    fun w r ℓ hw hr h => ?_, fun r w ℓ hr hw h => ?_⟩
  · obtain ⟨x, rfl, hx⟩ := (hrd a ℓ).1 hr
    obtain ⟨y, hy, hy'⟩ := (hwr _ ℓ).1 hw
    have := (hf _ _ hy).2; have := phase_of_rloc hx; have := phase_of_wloc hy'
    omega
  · obtain ⟨x, rfl, hx⟩ := (hwr w ℓ).1 hw
    obtain ⟨y, rfl, hy⟩ := (hwr w' ℓ).1 hw'
    simp only [hrnd] at h
    exact congrArg f (eq_of_wloc hD hx hy (Fin.ext h))
  · obtain ⟨x, rfl, hx⟩ := (hwr w ℓ).1 hw
    obtain ⟨y, rfl, hy⟩ := (hwr w' ℓ).1 hw'
    simp only [hrnd] at h
    have := phase_of_wloc hx; have := phase_of_wloc hy
    exact hb0 x y x.1 (by unfold time; omega) (by unfold time; omega)
      (hloc₀ x y ℓ hx (.inl hy) h.le) (by omega) (by omega)
  · obtain ⟨x, rfl, hx⟩ := (hwr w ℓ).1 hw
    obtain ⟨y, rfl, hy⟩ := (hrd r ℓ).1 hr
    simp only [hrnd] at h
    have := phase_of_wloc hx; have := phase_of_rloc hy
    exact hb0 x y x.1 (by unfold time; omega) (by unfold time; omega)
      (hloc₀ x y ℓ hx (.inr hy) h) (by omega) (by omega)
  · obtain ⟨x, rfl, hx⟩ := (hrd r ℓ).1 hr
    obtain ⟨y, rfl, hy⟩ := (hwr w ℓ).1 hw
    simp only [hrnd] at h
    have := phase_of_rloc hx; have := phase_of_wloc hy
    exact hb1 x y x.1 (by unfold time; omega) (by unfold time; omega)
      (hloc₁ x y ℓ hx hy h) (by omega) (by omega)

end Rounds

namespace Rounds

variable {Loc : Type} {P : Rounds Loc}

/-- **The graph of a program with disjoint writes, with its barriers, is ordered in rounds**
(for every program with `DisjointWrites` and reads-from; rounds the events' rounds): the first
barrier of a round orders its writes before its reads and every later access, the second its
reads before the later rounds' writes. `roundOrder_of_gembed` at the identity and one group. -/
theorem roundOrder (hD : P.DisjointWrites) (rf : P.Ev → P.Ev → Loc → Prop) :
    (P.execGraph true rf).RoundOrder fun a => (a.1 : ℕ) :=
  roundOrder_of_gembed (G := P.execGraph true rf) (f := id) (rnd := fun a => (a.1 : ℕ))
    (fun _ _ => 0) hD (fun _ _ _ _ _ _ => rfl) (fun _ _ _ _ _ _ => rfl)
    (fun _ _ h => ⟨congrArg Sigma.fst h, congrArg P.phase h⟩) (fun _ => rfl)
    (fun a _ => ⟨fun h => ⟨a, rfl, h⟩, fun ⟨_, h, h'⟩ => by subst h; exact h'⟩)
    (fun a _ => ⟨fun h => ⟨a, rfl, h⟩, fun ⟨_, h, h'⟩ => by subst h; exact h'⟩)
    (fun x _ h h' _ => .single (.inl ⟨⟨h, h'⟩, op_ne_copy x⟩))
    fun _ _ h _ => .single (.inr (.inl ⟨rfl, h⟩))

/-- **The round value theorem** (for every program with disjoint writes, every number of workers
and rounds, every reads-from with the laws, and values `rv`, `wv`, `init` as in `par_value`):
with the barriers, a read `r` of `ℓ` in the round `r.1` returns the value `wv w ℓ` of the write
`w` of `ℓ` in the latest round up to `r.1` that writes `ℓ`, and `init ℓ` when no round up to
`r.1` writes `ℓ`. `RoundOrder.value` at `roundOrder`, with a numbering along happens-before
(`Frag.exists_linear`, every graph of the program completing). -/
theorem value (hD : P.DisjointWrites) {rf : P.Ev → P.Ev → Loc → Prop}
    (hL : (P.execGraph true rf).Laws)
    {V : Type} (rv wv : P.Ev → Loc → V) (init : Loc → V)
    (hv : ∀ w r ℓ, rf w r ℓ → rv r ℓ = wv w ℓ)
    (hi : ∀ r ℓ, P.rloc r = some ℓ → (∀ w, ¬ rf w r ℓ) → rv r ℓ = init ℓ) {r : P.Ev} {ℓ : Loc}
    (hr : P.rloc r = some ℓ) :
    (∀ w, P.wloc w = some ℓ → (w.1 : ℕ) ≤ r.1 →
      (∀ w', P.wloc w' = some ℓ → (w'.1 : ℕ) ≤ r.1 → (w'.1 : ℕ) ≤ w.1) → rv r ℓ = wv w ℓ) ∧
    ((∀ w, P.wloc w = some ℓ → (r.1 : ℕ) < w.1) → rv r ℓ = init ℓ) := by
  have : Finite (P.execGraph true rf).E := inferInstanceAs (Finite P.Ev)
  obtain ⟨n, e, he⟩ :=
    Frag.exists_linear (P.execGraph true rf).HbStep fun a h => lt_irrefl a (lt_of_hb h)
  exact (roundOrder hD rf).value hL e (fun _ _ h => ExecGraph.hb_lt e he h) rv wv init hv hi hr

/-- **The graph whose reads-from is the last write has the laws** (for every program with
disjoint writes, with the barriers): its reads-from joins a write to a read of another phase; a
read reads from the write of the latest round up to its own (`Nat.find`) whenever a write
happens before it; that write is in a round no earlier than a write happening before the read,
so it does not happen before it; and it is in an earlier time than the read. -/
theorem laws_lastRf (hD : P.DisjointWrites) : (P.execGraph true P.lastRf).Laws where
  rfWf w r ℓ h := ⟨h.1, h.2.1, fun he => by
    subst he; have := phase_of_wloc h.1; have := phase_of_rloc h.2.1; omega⟩
  publishes w r ℓ hH hw hr := by
    classical
    have hlt := lt_of_hb hH
    have := phase_of_wloc hw; have := phase_of_rloc hr
    have hle : (w.1 : ℕ) ≤ r.1 := by unfold Lt time at hlt; omega
    have hex : ∃ k, ∃ w' : P.Ev, P.wloc w' = some ℓ ∧ (w'.1 : ℕ) + k = r.1 :=
      ⟨r.1 - w.1, w, hw, by omega⟩
    obtain ⟨w₀, hw₀, hk⟩ := Nat.find_spec hex
    refine ⟨⟨w₀, hw₀, hr, by omega, fun w' hw' hle' => ?_⟩, ?_⟩
    · have := Nat.find_min' hex ⟨w', hw', (by omega : (w'.1 : ℕ) + (r.1 - w'.1) = r.1)⟩
      omega
    · rintro w₁ ⟨hw₁, -, -, hmax⟩ hH₁
      have h1 := hmax w hw hle
      have h2 := lt_of_hb hH₁
      have := phase_of_wloc hw₁
      rcases h1.lt_or_eq with h | h
      · unfold Lt time at h2; omega
      · exact lt_irrefl w (eq_of_wloc hD hw hw₁ (Fin.ext h) ▸ h2)
  noFuture w r ℓ h hH := by
    have hlt := lt_of_hb hH
    have := phase_of_wloc h.1; have := phase_of_rloc h.2.1
    have := h.2.2.1
    unfold Lt time at hlt; omega

/-- With the barriers removed, happens-before stays in a worker. -/
theorem worker_eq_of_hb {rf : P.Ev → P.Ev → Loc → Prop} {a b : P.Ev}
    (h : (P.execGraph false rf).Hb a b) : a.2.1 = b.2.1 := by
  induction h with
  | single h => rcases h with h | h | h; exacts [h.1.1, absurd h.1 (by decide), h.elim]
  | tail _ h ih =>
    rcases h with h | h | h; exacts [ih.trans h.1.1, absurd h.1 (by decide), h.elim]

/-- **The negative control: with the barriers removed, a read may return the initial value**
(for every program in which no worker reads a location it writes): the graph without barriers in
which no read reads from a write has the laws, since happens-before stays in a worker. So the
round value theorem fails without the barriers whenever a round writes a location another
worker reads in it (GPUCoreTest/Rounds.lean). -/
theorem laws_unsynced
    (hown : ∀ a b : P.Ev, ∀ ℓ, P.wloc a = some ℓ → P.rloc b = some ℓ → a.2.1 ≠ b.2.1) :
    (P.execGraph false fun _ _ _ => False).Laws where
  rfWf _ _ _ h := h.elim
  publishes w r ℓ hH hw hr := absurd (worker_eq_of_hb hH) (hown w r ℓ hw hr)
  noFuture _ _ _ h := h.elim

/-- **With the barriers, a read after a write of its location reads from a write** (for every
program): the graph with the barriers in which no read reads from a write has not the laws when
some write of a location is in a round up to that of a read of it (the first barrier of the
write's round orders them). -/
theorem not_laws_noRf {w r : P.Ev} {ℓ : Loc} (hw : P.wloc w = some ℓ) (hr : P.rloc r = some ℓ)
    (hle : (w.1 : ℕ) ≤ r.1) : ¬ (P.execGraph true fun _ _ _ => False).Laws := by
  intro hL
  have := phase_of_wloc hw; have := phase_of_rloc hr
  obtain ⟨w₀, h⟩ := (hL.publishes w r ℓ (hb_bar₀ w.1 (by unfold time; omega)
    (by unfold time; omega)) hw hr).1
  exact h

end Rounds

/-! ## Graphs that embed a round program -/

namespace Rounds

variable {A : Arch} {P : Rounds A.Loc} {G : ExecGraph A}

/-- The round of an event of a graph `G` under a map `f` of the program's events to `G`'s: the
round of an event `f` maps to it, `0` at an event out of `f`'s range. -/
noncomputable def embRound (f : P.Ev → G.E) (a : G.E) : ℕ := by
  classical exact if h : ∃ x, f x = a then (h.choose.1 : ℕ) else 0

/-- At a map whose fibers are each in one round, the round of the image of an event is the
event's round. -/
theorem embRound_apply {f : P.Ev → G.E} (hf : ∀ x y, f x = f y → x.1 = y.1) (x : P.Ev) :
    embRound f (f x) = x.1 := by
  unfold embRound
  split
  · rename_i h; exact congrArg (fun r : Fin P.rounds => (r : ℕ)) (hf _ _ h.choose_spec)
  · rename_i h; exact absurd ⟨x, rfl⟩ h

/-- **A graph that embeds a round program with disjoint writes is ordered in rounds** (for every
machine, graph `G`, program with `DisjointWrites` and map `f` of its events to `G`'s whose fibers
are each of one round and one phase, `hf`: several writes or several reads of one worker in one
round, the bytes of one access, may share an image): if the reads and writes of `G` are the
images of the program's, at their locations, and `f` sends each worker's order, at distinct
images, and the barriers to `G`'s happens-before, `G` is ordered in rounds at `embRound f`.
Every event of `G` out of `f`'s range neither reads nor writes. `roundOrder_of_gembed` at one
group. -/
theorem roundOrder_of_embed (hD : P.DisjointWrites) {f : P.Ev → G.E}
    (hf : ∀ x y, f x = f y → x.1 = y.1 ∧ P.phase x = P.phase y)
    (hrd : ∀ a ℓ, G.rd a ℓ ↔ ∃ x, f x = a ∧ P.rloc x = some ℓ)
    (hwr : ∀ a ℓ, G.wr a ℓ ↔ ∃ x, f x = a ∧ P.wloc x = some ℓ)
    (hpo : ∀ x y, x.2.1 = y.2.1 → P.Lt x y → f x ≠ f y → G.Hb (f x) (f y))
    (hbar : ∀ x y, P.Bar x y → G.Hb (f x) (f y)) : G.RoundOrder (embRound f) :=
  roundOrder_of_gembed (fun _ _ => 0) hD (fun _ _ _ _ _ _ => rfl) (fun _ _ _ _ _ _ => rfl) hf
    (rnd := embRound f) (embRound_apply fun x y h => (hf x y h).1) hrd hwr hpo
    fun x y h _ => hbar x y h

/-- **The round value theorem at a graph that embeds a program with group barriers** (shift
196; for every machine, finite graph `G` with the laws and no happens-before cycle, program with
`DisjointWrites`, barrier groups `grp` with the premises `hloc₀` and `hloc₁` and map `f` as in
`roundOrder_of_gembed`, `f` sending an arrival at a barrier and a wait on it into `G`'s
happens-before only when the two workers have one group at it, and values `rv`, `wv`, `init` as
in `par_value`): the image of a read `y` of `ℓ` returns the value of the image of the write of
`ℓ` in the latest round up to `y.1` that writes `ℓ`, and `init ℓ` when no round up to `y.1`
writes `ℓ`; `G` is race free. `RoundOrder.value` and `RoundOrder.raceFree` at
`roundOrder_of_gembed`, with a numbering along happens-before (`Frag.exists_linear`). At one
group: `value_of_embed`. -/
theorem value_of_gembed (grp : ℕ → ℕ → ℕ) (hD : P.DisjointWrites)
    (hloc₀ : ∀ x y : P.Ev, ∀ ℓ, P.wloc x = some ℓ → (P.wloc y = some ℓ ∨ P.rloc y = some ℓ) →
      (x.1 : ℕ) ≤ y.1 → grp (6 * x.1 + 1) x.2.1 = grp (6 * x.1 + 1) y.2.1)
    (hloc₁ : ∀ x y : P.Ev, ∀ ℓ, P.rloc x = some ℓ → P.wloc y = some ℓ → (x.1 : ℕ) < y.1 →
      grp (6 * x.1 + 4) x.2.1 = grp (6 * x.1 + 4) y.2.1)
    {f : P.Ev → G.E} (hf : ∀ x y, f x = f y → x.1 = y.1 ∧ P.phase x = P.phase y)
    (hrd : ∀ a ℓ, G.rd a ℓ ↔ ∃ x, f x = a ∧ P.rloc x = some ℓ)
    (hwr : ∀ a ℓ, G.wr a ℓ ↔ ∃ x, f x = a ∧ P.wloc x = some ℓ)
    (hpo : ∀ x y, x.2.1 = y.2.1 → P.Lt x y → f x ≠ f y → G.Hb (f x) (f y))
    (hbar : ∀ x y, P.Bar x y → grp (P.time x) x.2.1 = grp (P.time x) y.2.1 → G.Hb (f x) (f y))
    (hL : G.Laws) [Finite G.E]
    (hcyc : ∀ a, ¬ G.Hb a a) {V : Type} (rv wv : G.E → A.Loc → V) (init : A.Loc → V)
    (hv : ∀ w r ℓ, G.rf w r ℓ → rv r ℓ = wv w ℓ)
    (hi : ∀ r ℓ, G.rd r ℓ → (∀ w, ¬ G.rf w r ℓ) → rv r ℓ = init ℓ) {y : P.Ev} {ℓ : A.Loc}
    (hy : P.rloc y = some ℓ) :
    G.RaceFree ∧
    (∀ x, P.wloc x = some ℓ → (x.1 : ℕ) ≤ y.1 →
      (∀ x', P.wloc x' = some ℓ → (x'.1 : ℕ) ≤ y.1 → (x'.1 : ℕ) ≤ x.1) →
        rv (f y) ℓ = wv (f x) ℓ) ∧
    ((∀ x, P.wloc x = some ℓ → (y.1 : ℕ) < x.1) → rv (f y) ℓ = init ℓ) := by
  have hfr : ∀ x y, f x = f y → x.1 = y.1 := fun x y h => (hf x y h).1
  have hO : G.RoundOrder (embRound f) :=
    roundOrder_of_gembed grp hD hloc₀ hloc₁ hf (rnd := embRound f) (embRound_apply hfr) hrd hwr
      hpo hbar
  obtain ⟨n, e, he⟩ := Frag.exists_linear G.HbStep hcyc
  have hval := hO.value hL e (fun _ _ h => ExecGraph.hb_lt e he h) rv wv init hv hi
    ((hrd _ ℓ).2 ⟨y, rfl, hy⟩)
  refine ⟨hO.raceFree, fun x hx hle hmax => hval.1 (f x) ((hwr _ ℓ).2 ⟨x, rfl, hx⟩)
    (by simp only [embRound_apply hfr]; exact hle) fun w' hw' hle' => ?_,
    fun hlate => hval.2 fun w hw => ?_⟩
  · obtain ⟨x', rfl, hx'⟩ := (hwr w' ℓ).1 hw'
    simp only [embRound_apply hfr] at hle' ⊢
    exact hmax x' hx' hle'
  · obtain ⟨x, rfl, hx⟩ := (hwr w ℓ).1 hw
    simp only [embRound_apply hfr]
    exact hlate x hx

/-- **The round value theorem at a graph that embeds the program** (for every machine, finite
graph `G` with the laws and no happens-before cycle, program with `DisjointWrites`, map `f` whose
fibers are each of one round and one phase, as in `roundOrder_of_embed`, and values `rv`, `wv`,
`init` as in `par_value`): the image of a read `y` of `ℓ` returns the value of the image of the
write of `ℓ` in the latest round up to `y.1` that writes `ℓ`, and `init ℓ` when no round up to
`y.1` writes `ℓ`; `G` is race free. `value_of_gembed` at one group. -/
theorem value_of_embed (hD : P.DisjointWrites) {f : P.Ev → G.E}
    (hf : ∀ x y, f x = f y → x.1 = y.1 ∧ P.phase x = P.phase y)
    (hrd : ∀ a ℓ, G.rd a ℓ ↔ ∃ x, f x = a ∧ P.rloc x = some ℓ)
    (hwr : ∀ a ℓ, G.wr a ℓ ↔ ∃ x, f x = a ∧ P.wloc x = some ℓ)
    (hpo : ∀ x y, x.2.1 = y.2.1 → P.Lt x y → f x ≠ f y → G.Hb (f x) (f y))
    (hbar : ∀ x y, P.Bar x y → G.Hb (f x) (f y)) (hL : G.Laws) [Finite G.E]
    (hcyc : ∀ a, ¬ G.Hb a a) {V : Type} (rv wv : G.E → A.Loc → V) (init : A.Loc → V)
    (hv : ∀ w r ℓ, G.rf w r ℓ → rv r ℓ = wv w ℓ)
    (hi : ∀ r ℓ, G.rd r ℓ → (∀ w, ¬ G.rf w r ℓ) → rv r ℓ = init ℓ) {y : P.Ev} {ℓ : A.Loc}
    (hy : P.rloc y = some ℓ) :
    G.RaceFree ∧
    (∀ x, P.wloc x = some ℓ → (x.1 : ℕ) ≤ y.1 →
      (∀ x', P.wloc x' = some ℓ → (x'.1 : ℕ) ≤ y.1 → (x'.1 : ℕ) ≤ x.1) →
        rv (f y) ℓ = wv (f x) ℓ) ∧
    ((∀ x, P.wloc x = some ℓ → (y.1 : ℕ) < x.1) → rv (f y) ℓ = init ℓ) :=
  value_of_gembed (fun _ _ => 0) hD (fun _ _ _ _ _ _ => rfl) (fun _ _ _ _ _ _ => rfl) hf hrd hwr
    hpo (fun x y h _ => hbar x y h) hL hcyc rv wv init hv hi hy

end Rounds

end GPUCore.Par
