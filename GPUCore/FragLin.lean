module

public import GPUCore.Frag
public import GPUCore.PTXLaws

/-! # Candidates of a fragment program from a numbering of its positions

For every program `P` of GPUCore/Frag.lean's fragment (`Frag.Litmus`), a numbering of its
instruction positions (`InstrPos P ≃ Fin n`) read as an interleaving (`PTX.Interleaving`,
GPUCore/PTXLaws.lean):

* `lin_exists`: every relation on the positions that a rank of the positions increases (for example
  the position within the thread) goes forwards along some numbering.
* `linTr P e`: the interleaving of the positions in the numbering `e`, with their labels
  (`posLabel`) and the dependencies of `Frag.Cands` (`linDep`). `lin_cands`: when `P` is placed at
  the launch and in bounds and `e` extends program order (`PosPo`), its candidate is one of
  `Frag.Cands P L`. `lin_valid`: the interleaving is valid when no position is a barrier arrive.
* `posLabel_tid`, `posLabel_ev`, `sameThread_iff`, `posLabel_ld`, `posLabel_st` and
  `posLabel_exit`: the labels of positions.
* For a program all of whose labels are weak reads, writes and exits (`AllWeak`; no fence, no
  barrier, no strong operation) and every numbering: no two events synchronize (`weak_sw`), base
  causality and HSA happens-before are program order (`weak_base`, `weak_hb`), the HSA model's
  clauses hold (`weak_amd`), and when no two writes share a byte (`WriteDisjoint`) PTX95 allows
  the candidate at every option (`weak_allowed`, from `PTX.tsc_ww`).
* `weak_hsaPair`: in the numbering's candidate two accesses of two threads that share a byte, one
  a write, are an HSA race pair (the body of `Cand.HsaRace` at the two events). `weak_racy`: in
  such a program no two of whose writes of one thread share a byte (`ThreadWriteDisjoint`), a read
  and a write of two threads that share a byte, the read first in the numbering, conflict
  (`Cand.Conflict`) and are a data race pair of PTX95 (`Cand.Racy`) at every fence proxy reading
  and causality shape. `weak_dataRace`: so the candidate has a data race and an HSA race.
  `weak_race`: when no two writes share a byte, that candidate is one of `Frag.Cands` that PTX95
  allows at every option and the HSA model's clauses hold of. `lin_first`: a numbering that
  extends program order puts a given position before every position of the other threads, and
  `lin_before` before a given position of another thread. `race_of`: so such a candidate exists
  for every such pair.
* `linSep P e`: the candidate of the numbering with coherence only within each thread. PTX95
  allows it at every option (`linSep_allowed`) whether or not two threads write one byte; PTX95
  allows no candidate whose coherence relates two racing writes (`Cand.CoDef`), as that of
  `linTr` does when two threads write one byte. `linSep_cause_write`: a causality path from a
  write stays in its thread and goes forwards. `lin_readsInit`: at a numbering of `lin_first`, a
  read that no earlier write of its thread at the byte precedes reads the initial value
  (`Cand.ReadsInit`) in both candidates.
* `RacePair L e p q ℓ`: the positions `p` and `q` are a data race pair of PTX95 in `linSep`, a
  candidate that PTX95 allows at every option, and an HSA race pair in `linTr`, one the HSA
  model's clauses hold of; `RacePair.races`: so each has a race. `race_pair`: when no two writes
  of one thread share a byte, a read `p` and a write `q` of two threads at one byte are a
  `RacePair` at a numbering of `lin_first` for `p`; `race_sep` is its existential form.
  `race_ww`: two writes of two threads at one byte are a `RacePair` at a numbering that extends
  program order, with no hypothesis on the other writes.
* `weak_exists`: a placed program in bounds of weak accesses no two of whose writes share a byte
  has a candidate that PTX95 allows at every option and the HSA model's clauses hold of.
  `local_raceFree`: a program each of whose bytes one thread accesses (`ThreadLocal`) has no data
  race and no HSA race in any candidate (`local_po`, `po_cause`: program order between two
  accesses of one byte is causality order). `write_raceFree`: the same for a program each of
  whose written bytes only the writer's thread accesses (`WriteLocal`; other bytes may be read by
  many threads; `write_po`). `instrs_range`: the instructions of a program whose
  threads are a `List.range` map.

Every statement here is for every program of the fragment, launch and numbering stated; none names
a particular kernel.
-/

@[expose] public section

namespace GPUCore.Frag

open PTX

/-! ### A numbering of the positions of a program as an interleaving -/

/-- Program order of positions: one thread, an earlier position. -/
def PosPo (P : Litmus) (p q : InstrPos P) : Prop := p.1.1 = q.1.1 ∧ p.1.2 < q.1.2

/-- **A relation that a rank of the positions increases has a numbering along which it goes
forwards** (for every program, rank `f` and such relation; `exists_linear`). With `f` the position
within the thread, every relation that increases it. -/
theorem lin_exists (P : Litmus) (f : InstrPos P → ℕ) (G : InstrPos P → InstrPos P → Prop)
    (hG : ∀ p q, G p q → f p < f q) :
    ∃ n, ∃ e : InstrPos P ≃ Fin n, ∀ p q, G p q → e p < e q := by
  have := pos_finite P
  refine exists_linear G fun a h => ?_
  have : ∀ x y, Relation.TransGen G x y → f x < f y := fun x y h => by
    induction h with
    | single h => exact hG _ _ h
    | tail _ h ih => exact ih.trans (hG _ _ h)
  exact lt_irrefl _ (this a a h)

/-- A position's label carries its thread's qualified number `P.pos` (for every program and
position). -/
theorem posLabel_tid (P : Litmus) (p : InstrPos P) : (posLabel P p).tid = P.pos p.1.1 := by
  simp only [posLabel]
  split
  · rename_i i _
    cases i <;> rfl
  · rfl

/-- Each position's label is the label of an event (for every program and position). -/
theorem posLabel_ev (P : Litmus) (p : InstrPos P) : ∃ ev, posLabel P p = evLabel P ev := by
  simp only [posLabel]
  split <;> exact ⟨_, rfl⟩

/-- At a placed program two positions' labels are of one thread exactly when the positions are
(for every placed program and two positions). -/
theorem sameThread_iff {P : Litmus} {L : Launch} (hL : P.Placed L) (p q : InstrPos P) :
    (posLabel P p).SameThread (posLabel P q) ↔ p.1.1 = q.1.1 := by
  unfold Label.SameThread
  rw [posLabel_tid, posLabel_tid, (hL.1 _ p.2.1).2, (hL.1 _ q.2.1).2]
  constructor
  · intro h
    simp only [Prod.mk.injEq] at h
    exact h.2.2.2
  · intro h
    rw [h]

/-- The label of a load position (for every program and position). -/
theorem posLabel_ld {P : Litmus} {p : InstrPos P} {r addr size : ℕ} {s : PTX.Sem}
    {sc : PTX.Scope} (h : (P.instrs p.1.1)[p.1.2]? = some (.ld r addr size s sc)) :
    (posLabel P p).kind = .read ∧ (posLabel P p).sem = s ∧ (posLabel P p).addr = addr ∧
      (posLabel P p).size = size := by
  simp only [posLabel, h]
  exact ⟨rfl, rfl, rfl, rfl⟩

/-- The label of a store position (for every program and position). -/
theorem posLabel_st {P : Litmus} {p : InstrPos P} {addr size : ℕ} {src : Src} {s : PTX.Sem}
    {sc : PTX.Scope} (h : (P.instrs p.1.1)[p.1.2]? = some (.st addr size src s sc)) :
    (posLabel P p).kind = .write ∧ (posLabel P p).sem = s ∧ (posLabel P p).addr = addr ∧
      (posLabel P p).size = size := by
  simp only [posLabel, h]
  exact ⟨rfl, rfl, rfl, rfl⟩

/-- The label of an exit position (for every program and position). -/
theorem posLabel_exit {P : Litmus} {p : InstrPos P} (h : (P.instrs p.1.1)[p.1.2]? = none) :
    (posLabel P p).kind = .exit ∧ (posLabel P p).sem = .weak := by
  simp only [posLabel, h]
  exact ⟨rfl, rfl⟩

/-- The labels of `P`'s positions in the numbering `e`. -/
def linLab (P : Litmus) {n : ℕ} (e : InstrPos P ≃ Fin n) (i : Fin n) : PTX.Label :=
  posLabel P (e.symm i)

/-- The dependencies of `Frag.Cands` in the numbering `e`: `i` loads the register `r` and
precedes, in the trace and in its thread, the store `j` of the register `r`, with no load of
`r` between them. -/
def linDep (P : Litmus) {n : ℕ} (e : InstrPos P ≃ Fin n) (i j : Fin n) : Prop :=
  (i < j ∧ (linLab P e i).SameThread (linLab P e j)) ∧ ∃ r,
    (∃ addr size s sc, (P.instrs (e.symm i).1.1)[(e.symm i).1.2]? = some (.ld r addr size s sc)) ∧
    (∃ addr size s sc,
      (P.instrs (e.symm j).1.1)[(e.symm j).1.2]? = some (.st addr size (.reg r) s sc)) ∧
    ∀ m, (i < m ∧ (linLab P e i).SameThread (linLab P e m)) →
      (m < j ∧ (linLab P e m).SameThread (linLab P e j)) →
      ¬ ∃ addr size s sc, (P.instrs (e.symm m).1.1)[(e.symm m).1.2]? = some (.ld r addr size s sc)

/-- The interleaving of `P`'s positions in the numbering `e`, with their labels and the
dependencies of `Frag.Cands` (`linDep`). -/
def linTr (P : Litmus) {n : ℕ} (e : InstrPos P ≃ Fin n) : PTX.Interleaving :=
  ⟨n, linLab P e, linDep P e, linDep P e⟩

/-- **A numbering of the positions that extends program order is a candidate** (for every placed
program in bounds and every such numbering): the candidate of its interleaving (`linTr`). -/
@[stratum U]
theorem lin_cands {P : Litmus} {L : Launch} (hL : P.Placed L) (hB : P.InBounds) {n : ℕ}
    (e : InstrPos P ≃ Fin n) (he : ∀ p q, PosPo P p q → e p < e q) :
    Cands P L (linTr P e).toCand := by
  refine ⟨hL, hB, e.symm, fun _ => rfl, fun (i j : Fin n) => ?_,
    fun w r ℓ h => ⟨h.2.1, h.2.2.1, h.2.2.2.1, h.2.2.2.2.1, ne_of_lt h.1,
      fun h' => lt_asymm h.1 h'.1⟩,
    fun w w' r ℓ h h' => ?_, fun _ _ h => h.2, fun _ _ => Iff.rfl, fun _ _ => Iff.rfl⟩
  · show i < j ∧ (posLabel P (e.symm i)).SameThread (posLabel P (e.symm j)) ↔ _
    rw [sameThread_iff hL]
    constructor
    · rintro ⟨hij, hth⟩
      refine ⟨hth, ?_⟩
      rcases lt_trichotomy (e.symm i).1.2 (e.symm j).1.2 with h | h | h
      · exact h
      · exact absurd (e.symm.injective (Subtype.ext (Prod.ext hth h))) (ne_of_lt hij)
      · have := he _ _ ⟨hth.symm, h⟩
        simp only [Equiv.apply_symm_apply] at this
        exact absurd hij (not_lt.2 this.le)
    · rintro ⟨hth, h⟩
      have := he (e.symm i) (e.symm j) ⟨hth, h⟩
      simp only [Equiv.apply_symm_apply] at this
      exact ⟨this, hth⟩
  · rcases lt_trichotomy w w' with hw | hw | hw
    · exact absurd h'.2.2.1 (h.2.2.2.2.2 w' hw h'.1 h'.2.1)
    · exact hw
    · exact absurd h.2.2.1 (h'.2.2.2.2.2 w hw h.1 h.2.1)

/-- The interleaving of a numbering is valid when no position is a barrier arrive (for every
program and numbering): its dependencies follow the trace (`linDep`). -/
@[stratum U]
theorem lin_valid {P : Litmus} {n : ℕ} (e : InstrPos P ≃ Fin n)
    (hk : ∀ p, (posLabel P p).kind ≠ .barArrive) : (linTr P e).Valid :=
  ⟨fun _ _ h => h.1.1, fun _ _ h => h.1.1, fun a _ h => absurd h.1 (hk (e.symm a))⟩

/-! ### Programs of weak reads and writes -/

/-- **Every label of `P` is weak and a read, a write or an exit**: `P` has no fence, no barrier
and no strong operation. -/
def AllWeak (P : Litmus) : Prop :=
  ∀ p, (posLabel P p).sem = .weak ∧
    ((posLabel P p).kind = .read ∨ (posLabel P p).kind = .write ∨ (posLabel P p).kind = .exit)

/-- **No two writes of `P` share a byte**: two write positions that access one byte are one. -/
def WriteDisjoint (P : Litmus) : Prop :=
  ∀ p q : InstrPos P, ∀ ℓ, (posLabel P p).IsWrite → (posLabel P q).IsWrite →
    (posLabel P p).Byte ℓ → (posLabel P q).Byte ℓ → p = q

variable {P : Litmus} {n : ℕ}

/-- The interleaving of every numbering of a program of weak accesses is valid (`lin_valid`: no
barrier arrive). -/
@[stratum U]
theorem weak_valid (hP : AllWeak P) (e : InstrPos P ≃ Fin n) : (linTr P e).Valid :=
  lin_valid e fun p h => by
    rcases (hP p).2 with h' | h' | h' <;> rw [h'] at h <;> cases h

/-- No two events of the interleaving of a program of weak accesses synchronize (for every
numbering and fence proxy reading): it has no `fence.sc`, no barrier and no strong operation. -/
@[stratum U]
theorem weak_sw (hP : AllWeak P) (e : InstrPos P ≃ Fin n) (fp : FenceProxy) (x y : Fin n) :
    ¬ (linTr P e).toCand.SW fp x y := by
  rintro (⟨hf, -, -⟩ | hb | ⟨w, -, hrel, -, -, -⟩)
  · have h' : (posLabel P (e.symm x)).kind = .fence := hf.1
    rcases (hP (e.symm x)).2 with h | h | h <;> rw [h] at h' <;> cases h'
  · have h' : (posLabel P (e.symm x)).kind = .barArrive := hb.1
    rcases (hP (e.symm x)).2 with h | h | h <;> rw [h] at h' <;> cases h'
  · exact hrel.2.1 (hP (e.symm w)).1

/-- Base causality of the interleaving of a program of weak accesses is program order (for every
numbering and fence proxy reading; `weak_sw`). -/
@[stratum U]
theorem weak_base (hP : AllWeak P) (e : InstrPos P ≃ Fin n) {fp : FenceProxy} {x y : Fin n}
    (h : (linTr P e).toCand.Base fp x y) : (linTr P e).toCand.po x y := by
  unfold Cand.Base at h
  induction h with
  | single h => exact h.resolve_right (weak_sw hP e fp _ _)
  | tail _ h ih => exact (linTr P e).po_trans _ _ _ ih (h.resolve_right (weak_sw hP e fp _ _))

/-- HSA happens-before on the interleaving of a program of weak accesses is program order (for
every numbering): it has no strong operation and no fence. -/
@[stratum U]
theorem weak_hb (hP : AllWeak P) (e : InstrPos P ≃ Fin n) {x y : Fin n}
    (h : (linTr P e).toCand.HsaHB x y) : (linTr P e).toCand.po x y := by
  have step : ∀ x y, (linTr P e).toCand.HsaStep x y → (linTr P e).toCand.po x y := by
    rintro x y (h | h | h)
    · exact h
    · exact absurd (hP (e.symm x)).1 h.2.1
    · have h' : (posLabel P (e.symm x)).kind = .fence := h.1
      rcases (hP (e.symm x)).2 with k | k | k <;> rw [k] at h' <;> cases h'
  unfold Cand.HsaHB at h
  induction h with
  | single h => exact step _ _ h
  | tail _ h ih => exact (linTr P e).po_trans _ _ _ ih (step _ _ h)

/-- **The HSA model's clauses hold of every numbering of a program of weak accesses**
(`PTX.Interleaving.scConsistent_iff`: its dependencies are of one thread, so its candidate is SC;
then `Cand.SCConsistent.amdConsistent`). -/
@[stratum U]
theorem weak_amd (hP : AllWeak P) (e : InstrPos P ≃ Fin n) : (linTr P e).toCand.AMDConsistent :=
  ((Interleaving.scConsistent_iff (weak_valid hP e)).2
    ⟨fun _ _ h => h.1.2, fun _ _ h => h.1.2⟩).amdConsistent

/-- **PTX95 allows every numbering of a program of weak accesses no two of whose writes share a
byte**, at every option (`PTX.tsc_ww`: the candidate has no racing pair of writes). -/
@[stratum U]
theorem weak_allowed (hP : AllWeak P) (hw : WriteDisjoint P) (e : InstrPos P ≃ Fin n)
    (o : PTXOptions) : (linTr P e).toCand.Allowed o :=
  tsc_ww o (weak_valid hP e) fun x y _ hx hy hc _ =>
    hc.1 (e.symm.injective (hw (e.symm x) (e.symm y) _ hx hy hc.2.1 hc.2.2.1))

/-- **No two writes of one thread of `P` share a byte**: two write positions of one thread that
access one byte are one. Writes of two threads may share a byte. -/
def ThreadWriteDisjoint (P : Litmus) : Prop :=
  ∀ p q : InstrPos P, ∀ ℓ, p.1.1 = q.1.1 → (posLabel P p).IsWrite → (posLabel P q).IsWrite →
    (posLabel P p).Byte ℓ → (posLabel P q).Byte ℓ → p = q

/-- A program no two of whose writes share a byte has no two such writes in one thread. -/
theorem WriteDisjoint.thread (h : WriteDisjoint P) : ThreadWriteDisjoint P :=
  fun p q ℓ _ hp hq hpl hql => h p q ℓ hp hq hpl hql

/-- **Two accesses of two threads at one byte, one a write, are an HSA race pair** (for every
placed program of weak accesses, every numbering, and every two events `a`, `b` of two threads that
access the byte `ℓ`, one a write): in the candidate of the numbering, `a` and `b` conflict at `ℓ`,
are reached (no barrier wait), neither is before the other in HSA happens-before (program order,
`weak_hb`), and they are not exempt (`a` is weak): the body of `Cand.HsaRace` at `a`, `b`, `ℓ`. -/
@[stratum U]
theorem weak_hsaPair {L : Launch} (hL : P.Placed L) (hP : AllWeak P) (e : InstrPos P ≃ Fin n)
    {a b : Fin n} {ℓ : ℕ} (hto : (e.symm a).1.1 ≠ (e.symm b).1.1)
    (hal : (posLabel P (e.symm a)).Byte ℓ) (hbl : (posLabel P (e.symm b)).Byte ℓ)
    (hw : (posLabel P (e.symm a)).IsWrite ∨ (posLabel P (e.symm b)).IsWrite) :
    ((linTr P e).toCand.Conflict a b ℓ ∧ Replay.Reached (linTr P e).toCand.PreservedRfBar a ∧
        Replay.Reached (linTr P e).toCand.PreservedRfBar b) ∧
      ¬ (linTr P e).toCand.HsaHB a b ∧ ¬ (linTr P e).toCand.HsaHB b a ∧
      ¬ (linTr P e).toCand.HsaExempt a b := by
  have hv := weak_valid hP e
  have hth : ∀ {x y : Fin n}, (posLabel P (e.symm x)).SameThread (posLabel P (e.symm y)) →
      (e.symm x).1.1 = (e.symm y).1.1 := fun h => (sameThread_iff hL _ _).1 h
  have hwait : ∀ i, ((linTr P e).lab i).kind ≠ .barWait := fun i h => by
    have h' : (posLabel P (e.symm i)).kind = .barWait := h
    rcases (hP (e.symm i)).2 with k | k | k <;> rw [k] at h' <;> cases h'
  exact ⟨⟨⟨fun h => hto (congrArg (fun x => (e.symm x).1.1) h), hal, hbl, hw⟩,
      (linTr P e).reached_of_noWait hv hwait a, (linTr P e).reached_of_noWait hv hwait b⟩,
    fun h => hto (hth (weak_hb hP e h).2), fun h => hto (Eq.symm (hth (weak_hb hP e h).2)),
    fun h => h.1 (hP (e.symm a)).1⟩

/-- **A read before a write of another thread at one byte is a data race pair** (for every placed
program of weak accesses no two of whose writes of one thread share a byte, every numbering, and
every read `a` and write `b` of two threads that share the byte `ℓ`, `a` first): in the candidate
of the numbering, `a` and `b` conflict at `ℓ` (`Cand.Conflict`) and, at every fence proxy reading
and causality shape, neither is before the other in causality order and they are not morally
strong (`Cand.Racy`). -/
@[stratum U]
theorem weak_racy {L : Launch} (hL : P.Placed L) (hP : AllWeak P) (hw : ThreadWriteDisjoint P)
    (e : InstrPos P ≃ Fin n) {a b : Fin n} {ℓ : ℕ} (hak : (posLabel P (e.symm a)).kind = .read)
    (hbk : (posLabel P (e.symm b)).kind = .write) (hto : (e.symm a).1.1 ≠ (e.symm b).1.1)
    (hal : (posLabel P (e.symm a)).Byte ℓ) (hbl : (posLabel P (e.symm b)).Byte ℓ) (hab : a < b) :
    (linTr P e).toCand.Conflict a b ℓ ∧ ∀ fp cs, (linTr P e).toCand.Racy fp cs a b := by
  have hv := weak_valid hP e
  have has : (posLabel P (e.symm a)).sem = .weak := (hP (e.symm a)).1
  have hth : ∀ {x y : Fin n}, (posLabel P (e.symm x)).SameThread (posLabel P (e.symm y)) →
      (e.symm x).1.1 = (e.symm y).1.1 := fun h => (sameThread_iff hL _ _).1 h
  have hbw : ((linTr P e).lab b).IsWrite := .inl hbk
  have hnw : ¬ ((linTr P e).lab a).IsWrite := by
    rintro (h | h) <;> (have h' : (posLabel P (e.symm a)).kind = _ := h) <;> rw [hak] at h' <;>
      cases h'
  refine ⟨⟨fun h => hto (congrArg (fun x => (e.symm x).1.1) h), hal, hbl, .inr hbw⟩,
    fun fp cs => ⟨?_, fun h => absurd (Interleaving.cause_lt hv fp cs h) (not_lt.2 hab.le), ?_⟩⟩
  · rintro (⟨hb', -⟩ | ⟨z, hs, hzb, hov, -⟩)
    · exact hto (hth (weak_base hP e hb').2)
    · rcases hs with hs | hs | ⟨-, hs⟩
      · obtain ⟨x, ⟨-, ℓ', hrf⟩, -⟩ := Relation.TransGen.head'_iff.1 hs
        exact hnw hrf.2.1
      · obtain ⟨-, ℓ', hzw, -, -⟩ := hs
        obtain ⟨ℓ'', hz'', hb''⟩ := hov
        have hzb₀ := weak_base hP e hzb
        have hzb' : z = b :=
          e.symm.injective (hw (e.symm z) (e.symm b) ℓ'' (hth hzb₀.2) hzw hbw hz'' hb'')
        subst hzb'
        exact lt_irrefl _ hzb₀.1
      · exact hnw hs.2.1
  · rintro ⟨hst | ⟨hs, -⟩, -⟩
    · exact hto (hth hst)
    · exact hs has

/-- **A read before a write of another thread at one byte is a data race and an HSA race** (for
every placed program of weak accesses no two of whose writes of one thread share a byte, every
numbering, and every read `a` and write `b` of two threads that share a byte, `a` first): in the
candidate of the numbering, `a` and `b` are a data race of PTX95 at every fence proxy reading and
causality shape (`Cand.DataRace`) and an HSA race (`Cand.HsaRace`): they conflict, are of two
threads, weak and reached, and neither is before the other in causality order or HSA
happens-before (`weak_racy`, `weak_hsaPair`). -/
@[stratum U]
theorem weak_dataRace {L : Launch} (hL : P.Placed L) (hP : AllWeak P) (hw : ThreadWriteDisjoint P)
    (e : InstrPos P ≃ Fin n) {a b : Fin n} {ℓ : ℕ} (hak : (posLabel P (e.symm a)).kind = .read)
    (hbk : (posLabel P (e.symm b)).kind = .write) (hto : (e.symm a).1.1 ≠ (e.symm b).1.1)
    (hal : (posLabel P (e.symm a)).Byte ℓ) (hbl : (posLabel P (e.symm b)).Byte ℓ) (hab : a < b) :
    (∀ fp cs, (linTr P e).toCand.DataRace fp cs) ∧ (linTr P e).toCand.HsaRace :=
  have h := weak_racy hL hP hw e hak hbk hto hal hbl hab
  ⟨fun fp cs => ⟨a, b, ℓ, h.1, h.2 fp cs⟩, a, b, ℓ,
    weak_hsaPair hL hP e hto hal hbl (.inr (.inl hbk))⟩

/-- **A read before a write of another thread at one byte is a race** (for every placed program
in bounds of weak accesses no two of whose writes share a byte, every numbering that extends
program order, and every read `a` and write `b` of two threads that share a byte, `a` first): the
candidate of the numbering is one of `Frag.Cands`, PTX95 allows it at every option and the HSA
model's clauses hold of it, and `a` and `b` are a data race of PTX95 at every fence proxy reading
and causality shape and an HSA race (`weak_dataRace`). -/
@[stratum U]
theorem weak_race {L : Launch} (hL : P.Placed L) (hB : P.InBounds) (hP : AllWeak P)
    (hw : WriteDisjoint P) (e : InstrPos P ≃ Fin n) (he : ∀ p q, PosPo P p q → e p < e q)
    {a b : Fin n} {ℓ : ℕ} (hak : (posLabel P (e.symm a)).kind = .read)
    (hbk : (posLabel P (e.symm b)).kind = .write) (hto : (e.symm a).1.1 ≠ (e.symm b).1.1)
    (hal : (posLabel P (e.symm a)).Byte ℓ) (hbl : (posLabel P (e.symm b)).Byte ℓ) (hab : a < b) :
    Cands P L (linTr P e).toCand ∧ (∀ o, (linTr P e).toCand.Allowed o) ∧
      (∀ fp cs, (linTr P e).toCand.DataRace fp cs) ∧ (linTr P e).toCand.AMDConsistent ∧
      (linTr P e).toCand.HsaRace :=
  have h := weak_dataRace hL hP hw.thread e hak hbk hto hal hbl hab
  ⟨lin_cands hL hB e he, weak_allowed hP hw e, h.1, weak_amd hP e, h.2⟩

/-- **A numbering that extends program order and puts the position `p` before every position of
the other threads** (for every program and position; `lin_exists` at the rank of a position within
its thread, past `p`'s for the threads other than `p`'s). -/
theorem lin_first (P : Litmus) (p : InstrPos P) :
    ∃ n, ∃ e : InstrPos P ≃ Fin n, (∀ x y, PosPo P x y → e x < e y) ∧
      ∀ x : InstrPos P, x.1.1 ≠ p.1.1 → e p < e x := by
  obtain ⟨n, e, he⟩ := lin_exists P
    (fun x => if x.1.1 = p.1.1 then x.1.2 else x.1.2 + p.1.2 + 1)
    (fun x y => PosPo P x y ∨ (x = p ∧ y.1.1 ≠ p.1.1)) fun x y h => by
      rcases h with ⟨h1, h2⟩ | ⟨h1, h2⟩
      · rw [h1]
        split_ifs <;> omega
      · rw [h1, ite_eq_left rfl, ite_eq_right h2]
        omega
  exact ⟨n, e, fun x y h => he x y (.inl h), fun x h => he p x (.inr ⟨rfl, h⟩)⟩

/-- **A numbering that extends program order and puts the position `p` before the position `q`
of another thread** (for every program and two such positions; `lin_first`). -/
theorem lin_before (P : Litmus) {p q : InstrPos P} (hto : p.1.1 ≠ q.1.1) :
    ∃ n, ∃ e : InstrPos P ≃ Fin n, (∀ x y, PosPo P x y → e x < e y) ∧ e p < e q := by
  obtain ⟨n, e, he, hp⟩ := lin_first P p
  exact ⟨n, e, he, hp q (Ne.symm hto)⟩

/-- **A read and a write of two threads at one byte race** (for every placed program in bounds of
weak accesses no two of whose writes share a byte, and every read position `p` and write position
`q` of two threads that share a byte): some candidate of `Frag.Cands` that PTX95 allows at every
option and the HSA model's clauses hold of has a data race of PTX95 at every fence proxy reading
and causality shape and an HSA race (`weak_race`, at a numbering that extends program order and
puts `p` before `q`, `lin_before`). -/
@[stratum U]
theorem race_of {L : Launch} (hL : P.Placed L) (hB : P.InBounds) (hP : AllWeak P)
    (hw : WriteDisjoint P) {p q : InstrPos P} {ℓ : ℕ} (hpk : (posLabel P p).kind = .read)
    (hqk : (posLabel P q).kind = .write) (hto : p.1.1 ≠ q.1.1) (hpl : (posLabel P p).Byte ℓ)
    (hql : (posLabel P q).Byte ℓ) :
    ∃ X, Cands P L X ∧ (∀ o, X.Allowed o) ∧ (∀ fp cs, X.DataRace fp cs) ∧ X.AMDConsistent ∧
      X.HsaRace := by
  obtain ⟨n, e, he, hpq⟩ := lin_before P hto
  have ha : e.symm (e p) = p := e.symm_apply_apply p
  have hb : e.symm (e q) = q := e.symm_apply_apply q
  exact ⟨_, weak_race hL hB hP hw e he (a := e p) (b := e q)
    (by rw [ha]; exact hpk) (by rw [hb]; exact hqk) (by rw [ha, hb]; exact hto)
    (by rw [ha]; exact hpl) (by rw [hb]; exact hql) hpq⟩

/-! ### Writes of two threads at one byte: coherence within each thread -/

/-- The candidate of the numbering `e` with coherence only within each thread (`Cand.reorder` of
the candidate of `linTr P e`): its events, labels, program order, reads-from, Fence-SC order and
dependencies are those of `linTr P e`; coherence relates two writes of one thread in the
numbering's order, and no two writes of two threads. -/
def linSep (P : Litmus) {n : ℕ} (e : InstrPos P ≃ Fin n) : PTX.Cand :=
  (linTr P e).toCand.reorder (linTr P e).toCand.po
    (fun a b => (linTr P e).toCand.co a b ∧ (linLab P e a).SameThread (linLab P e b))
    (linTr P e).toCand.sc

/-- Causality order of `linSep P e` is in that of `linTr P e` (`Cand.reorder_cause`: its
coherence is in that of `linTr P e`). -/
@[stratum U]
theorem linSep_cause {e : InstrPos P ≃ Fin n} {fp : FenceProxy} {cs : CausalityShape}
    {a b : Fin n} (h : (linSep P e).Cause fp cs a b) : (linTr P e).toCand.Cause fp cs a b :=
  Cand.reorder_cause (X := (linTr P e).toCand) (po' := (linTr P e).toCand.po)
    (co' := (linTr P e).toCand.co) (sc' := (linTr P e).toCand.sc) (fun _ _ h => h)
    (fun _ _ h => h.1) (fun _ _ h => h) h

/-- A read of a byte from before a write in coherence in `linSep P e` is one in `linTr P e`. -/
@[stratum U]
theorem linSep_readsBefore {e : InstrPos P ≃ Fin n} {r w : Fin n} {ℓ : ℕ}
    (h : (linSep P e).ReadsBefore r w ℓ) : (linTr P e).toCand.ReadsBefore r w ℓ := by
  obtain ⟨h1, h2, ⟨w', hr, hc⟩ | hi⟩ := h
  · exact ⟨h1, h2, .inl ⟨w', hr, hc.1⟩⟩
  · exact ⟨h1, h2, .inr hi⟩

/-- **The candidate of `linSep` is a candidate** (for every placed program in bounds and every
numbering that extends program order; `lin_cands`): its coherence relates writes. -/
@[stratum U]
theorem linSep_cands {L : Launch} (hL : P.Placed L) (hB : P.InBounds) (e : InstrPos P ≃ Fin n)
    (he : ∀ p q, PosPo P p q → e p < e q) : Cands P L (linSep P e) := by
  obtain ⟨-, -, pos, h1, h2, h3, h4, h5, h6, h7⟩ := lin_cands hL hB e he
  exact ⟨hL, hB, pos, h1, h2, h3, h4, fun w w' h => h5 w w' (And.left h), h6, h7⟩

/-- **A causality path of `linSep P e` from a write stays in its thread and goes forwards** (for
every program of weak accesses, numbering, fence proxy reading and causality shape): no write
reads, and observation order and coherence of `linSep P e` relate events of one thread, in the
numbering's order. -/
@[stratum U]
theorem linSep_cause_write (hP : AllWeak P) {e : InstrPos P ≃ Fin n} {fp : FenceProxy}
    {cs : CausalityShape} {w w' : Fin n} (h : (linSep P e).Cause fp cs w w')
    (hw : ((linSep P e).lab w).IsWrite) :
    w < w' ∧ (linLab P e w).SameThread (linLab P e w') := by
  have hP' : ∀ x, ((linSep P e).lab x).sem = .weak ∧ (((linSep P e).lab x).kind = .read ∨
      ((linSep P e).lab x).kind = .write ∨ ((linSep P e).lab x).kind = .exit) :=
    fun x => hP (e.symm x)
  have hrw : ∀ x, ((linSep P e).lab x).IsRead → ¬ ((linSep P e).lab x).IsWrite := by
    intro x hr hw
    rcases (hP' x).2 with k | k | k
    · rcases hw with w | w <;> rw [k] at w <;> cases w
    · rcases hr with r | r <;> rw [k] at r <;> cases r
    · rcases hr with r | r <;> rw [k] at r <;> cases r
  have hms : ∀ {fp x y}, (linSep P e).MS fp x y → (linLab P e x).SameThread (linLab P e y) :=
    fun h => h.1.resolve_right fun h' => h'.1 (hP' _).1
  have hpb : ∀ {x y : Fin n}, (linSep P e).PPBase fp x y →
      x < y ∧ (linLab P e x).SameThread (linLab P e y) := fun h =>
    weak_base hP e (Cand.reorder_base (X := (linTr P e).toCand) (po' := (linTr P e).toCand.po)
      (co' := (linTr P e).toCand.co) (sc' := (linTr P e).toCand.sc) (fun _ _ h => h)
      (fun _ _ h => h) h.1)
  rcases h with h | ⟨z, hs, hz⟩
  · exact hpb h
  · have hwz : w < z ∧ (linLab P e w).SameThread (linLab P e z) := by
      rcases hs with hs | ⟨-, ℓ, -, -, ⟨w'', hr, -⟩ | hi⟩ | ⟨-, hc⟩
      · clear hz
        induction hs with
        | single h => exact ⟨h.2.choose_spec.1, hms h.1⟩
        | tail _ h ih => exact ⟨ih.1.trans h.2.choose_spec.1, Eq.trans ih.2 (hms h.1)⟩
      · exact absurd hw (hrw w hr.2.2.2.1)
      · exact absurd hw (hrw w hi.1)
      · exact ⟨hc.1.1, hc.2⟩
    exact ⟨hwz.1.trans (hpb hz).1, Eq.trans hwz.2 (hpb hz).2⟩

/-- **PTX95 allows the candidate of `linSep` of every numbering of a program of weak accesses**, at
every option, whether or not writes of two threads share a byte (for every program of weak
accesses and every numbering; the proof of `PTX.tsc_ww`, with coherence within each thread): a
causality path from a write stays in its thread (no write reads, and observation order and
coherence relate events of one thread), so coherence holds of two writes in causality order,
and a racing pair of writes is of two threads, which coherence does not relate
(`linSep_cause_write`). -/
@[stratum U]
theorem linSep_allowed (hP : AllWeak P) (e : InstrPos P ≃ Fin n) (o : PTXOptions) :
    (linSep P e).Allowed o := by
  have hv := weak_valid hP e
  have hP' : ∀ x, ((linSep P e).lab x).sem = .weak ∧ (((linSep P e).lab x).kind = .read ∨
      ((linSep P e).lab x).kind = .write ∨ ((linSep P e).lab x).kind = .exit) :=
    fun x => hP (e.symm x)
  have hnf : ∀ f, ¬ ((linSep P e).lab f).IsFenceSC := fun f h => by
    have h2 := h.2
    rw [(hP' f).1] at h2
    cases h2
  have hms : ∀ {fp x y}, (linSep P e).MS fp x y → (linLab P e x).SameThread (linLab P e y) :=
    fun h => h.1.resolve_right fun h' => h'.1 (hP' _).1
  -- a causality path from a write stays in its thread and goes forwards
  have hcw : ∀ {fp cs} {w w' : Fin n}, ((linSep P e).lab w).IsWrite →
      (linSep P e).Cause fp cs w w' → w < w' ∧ (linLab P e w).SameThread (linLab P e w') :=
    fun hw h => linSep_cause_write hP h hw
  -- two overlapping writes of one thread in the numbering's order are in causality order
  have hcp : ∀ {fp cs} {w w' : Fin n}, w < w' → (linLab P e w).SameThread (linLab P e w') →
      ((linSep P e).lab w).IsMem → ((linSep P e).lab w').IsMem →
      ((linSep P e).lab w).Overlap ((linSep P e).lab w') → (linSep P e).Cause fp cs w w' := by
    intro fp cs w w' hlt hst hm hm' hov
    obtain ⟨ev, hev⟩ := posLabel_ev P (e.symm w)
    obtain ⟨ev', hev'⟩ := posLabel_ev P (e.symm w')
    have g : ((linSep P e).lab w).Generic := by
      show (posLabel P (e.symm w)).Generic
      rw [hev]
      exact evLabel_generic _ _
    have g' : ((linSep P e).lab w').Generic := by
      show (posLabel P (e.symm w')).Generic
      rw [hev']
      exact evLabel_generic _ _
    refine .inl ⟨.single (.inl ⟨hlt, hst⟩), hov, .inl ⟨?_, .inl
      ⟨Label.actsIn_generic _ fp hm g, Label.actsIn_generic _ fp hm' g'⟩⟩⟩
    show (posLabel P (e.symm w)).view = (posLabel P (e.symm w')).view
    rw [hev, hev', evLabel_view, evLabel_view]
  have hwf := (linTr P e).wellFormed
  obtain ⟨w1, w2, w3, w4, w5, w6⟩ := hwf
  refine ⟨⟨w1, w2, fun w w' h => w3 w w' (And.left h), w4, w5, w6⟩,
    ⟨fun _ h => lt_irrefl _ h.1.1,
      fun _ _ _ h h' => ⟨⟨h.1.1.trans h'.1.1, h.1.2.1, h'.1.2.2⟩, Eq.trans h.2 h'.2⟩, ?_, ?_⟩,
    ?_, ?_, ?_, ?_, ?_, ?_, ?_, ?_, ?_⟩
  · -- coherence relates two distinct writes of one thread in morally strong or causality order
    intro w w' hne hw₁ hw₂ _ h
    have hst : (linLab P e w).SameThread (linLab P e w') := by
      rcases h with h | h | h
      · exact hms h
      · exact (hcw hw₁ h).2
      · exact Eq.symm (hcw hw₂ h).2
    exact (lt_or_gt_of_ne (α := Fin n) hne).imp (fun h => ⟨⟨h, hw₁, hw₂⟩, hst⟩)
      (fun h => ⟨⟨h, hw₂, hw₁⟩, Eq.symm hst⟩)
  · -- two racing overlapping writes are not in coherence: coherence would put them in causality
    rintro w w' hw₁ hw₂ hov hrc hco
    exact hrc.1 (hcp hco.1.1 hco.2 (.inr hw₁) (.inr hw₂) hov)
  · -- coherence
    exact fun w w' hw₁ hw₂ _ hc => ⟨⟨(hcw hw₁ hc).1, hw₁, hw₂⟩, (hcw hw₁ hc).2⟩
  · -- single-copy atomicity
    rintro r w - - - ⟨⟨ℓ, -, hrf⟩, ℓ', h⟩
    exact absurd ((linTr P e).readsBefore_le (linSep_readsBefore h)) (not_le.2 hrf.1)
  · -- read-modify-write atomicity
    rintro a w - - - - ⟨⟨ℓ, h⟩, hco⟩
    exact absurd ((linTr P e).readsBefore_le (linSep_readsBefore h)) (not_le.2 hco.1.1)
  · -- serial atomics: no read-modify-write
    rintro k a b ⟨-, ha, -⟩
    rcases (hP' a).2 with h | h | h <;> rw [h] at ha <;> cases ha
  · -- causality
    exact ⟨fun r w ℓ hc hrf => lt_asymm (Interleaving.cause_lt hv _ _ (linSep_cause hc)) hrf.1,
      fun w r ℓ hc h => absurd ((linTr P e).readsBefore_le (linSep_readsBefore h))
        (not_le.2 (Interleaving.cause_lt hv _ _ (linSep_cause hc)))⟩
  · -- SC per location
    intro _ _ _ _ a _ h
    refine lt_irrefl _ ((linTr P e).lt_of_transGen ?_ h)
    rintro x y ⟨-, -, h | ⟨ℓ, h⟩ | h | ⟨hne, ℓ, h⟩⟩
    · exact h.1
    · exact h.1
    · exact h.1.1
    · exact (linTr P e).fr_lt ⟨hne, ℓ, linSep_readsBefore h⟩
  · -- Fence-SC: no `fence.sc`
    cases o.fenceSC with
    | absent => trivial
    | base => exact fun f _ h _ _ _ => absurd h (hnf f)
    | full => exact fun f _ h _ _ _ => absurd h (hnf f)
  · -- the SC-order axioms
    exact fun _ => ⟨fun _ h => lt_irrefl _ h.1, fun _ _ _ h h' => ⟨h.1.trans h'.1, h.2.1, h'.2.2⟩,
      fun f _ _ h _ _ => absurd h (hnf f)⟩
  · -- No-Thin-Air: the dependencies and reads-from of `linTr P e`
    cases o.nta with
    | absent => trivial
    | syntactic => exact Interleaving.noThinAir hv .syn
    | semantic => exact Interleaving.noThinAir hv .sem

/-- **At a numbering that puts a read position first, the read reads the initial value** (for
every program, numbering `e` that extends program order and puts the position `p` before every
position of the other threads, and byte `ℓ` that `p` reads and no write of `p`'s thread before
`p` accesses): in the candidate of the numbering and in `linSep P e`, `e p` reads `ℓ` from no
write (`Cand.ReadsInit`): every write before it in the numbering is of its thread and before it. -/
@[stratum U]
theorem lin_readsInit (e : InstrPos P ≃ Fin n) (he : ∀ x y, PosPo P x y → e x < e y)
    {p : InstrPos P} {ℓ : ℕ} (hfirst : ∀ x : InstrPos P, x.1.1 ≠ p.1.1 → e p < e x)
    (hpr : (posLabel P p).IsRead) (hpl : (posLabel P p).Byte ℓ)
    (hnw : ∀ x, PosPo P x p → (posLabel P x).IsWrite → ¬ (posLabel P x).Byte ℓ) :
    (linTr P e).toCand.ReadsInit (e p) ℓ ∧ (linSep P e).ReadsInit (e p) ℓ := by
  have hp : e.symm (e p) = p := e.symm_apply_apply p
  have key : ∀ w, ¬ (linTr P e).toCand.rf w (e p) ℓ := by
    intro w h
    have hlt : w < e p := h.1
    have hww : (posLabel P (e.symm w)).IsWrite := h.2.1
    have hwl : (posLabel P (e.symm w)).Byte ℓ := h.2.2.1
    have hw : e (e.symm w) = w := e.apply_symm_apply w
    by_cases ht : (e.symm w).1.1 = p.1.1
    · rcases lt_trichotomy (e.symm w).1.2 p.1.2 with h' | h' | h'
      · exact hnw _ ⟨ht, h'⟩ hww hwl
      · have hx : e.symm w = p := Subtype.ext (Prod.ext ht h')
        rw [← hw, hx] at hlt
        exact lt_irrefl _ hlt
      · have h'' := he p (e.symm w) ⟨ht.symm, h'⟩
        rw [hw] at h''
        exact lt_asymm hlt h''
    · have h'' := hfirst _ ht
      rw [hw] at h''
      exact lt_asymm hlt h''
  have hpr' : ((linTr P e).toCand.lab (e p)).IsRead := by
    show (posLabel P (e.symm (e p))).IsRead
    rw [hp]
    exact hpr
  have hpl' : ((linTr P e).toCand.lab (e p)).Byte ℓ := by
    show (posLabel P (e.symm (e p))).Byte ℓ
    rw [hp]
    exact hpl
  exact ⟨⟨hpr', hpl', key⟩, hpr', hpl', key⟩

/-- **The positions `p` and `q` are a racing pair in both models at the numbering `e`** (at the
byte `ℓ`): `linSep P e` is a candidate of `Frag.Cands P L` that PTX95 allows at every option, in
which the events `e p` and `e q` conflict at `ℓ` (`Cand.Conflict`) and are a data race pair at
every fence proxy reading and causality shape (`Cand.Racy`); and the candidate of the numbering
is one of `Frag.Cands P L` that the HSA model's clauses hold of, in which `e p` and `e q` are an
HSA race pair (the body of `Cand.HsaRace` at `e p`, `e q`, `ℓ`). -/
def RacePair (L : Launch) (e : InstrPos P ≃ Fin n) (p q : InstrPos P) (ℓ : ℕ) : Prop :=
  (Cands P L (linSep P e) ∧ (∀ o, (linSep P e).Allowed o) ∧
      (linSep P e).Conflict (e p) (e q) ℓ ∧ ∀ fp cs, (linSep P e).Racy fp cs (e p) (e q)) ∧
    Cands P L (linTr P e).toCand ∧ (linTr P e).toCand.AMDConsistent ∧
      ((linTr P e).toCand.Conflict (e p) (e q) ℓ ∧
          Replay.Reached (linTr P e).toCand.PreservedRfBar (e p) ∧
          Replay.Reached (linTr P e).toCand.PreservedRfBar (e q)) ∧
        ¬ (linTr P e).toCand.HsaHB (e p) (e q) ∧ ¬ (linTr P e).toCand.HsaHB (e q) (e p) ∧
        ¬ (linTr P e).toCand.HsaExempt (e p) (e q)

/-- **A racing pair in both models gives a data race and an HSA race** (for every program, launch,
numbering, two positions and byte): `linSep P e` has a data race of PTX95 at every fence proxy
reading and causality shape, and the candidate of the numbering an HSA race. -/
@[stratum U]
theorem RacePair.races {L : Launch} {e : InstrPos P ≃ Fin n} {p q : InstrPos P} {ℓ : ℕ}
    (h : RacePair L e p q ℓ) :
    (∃ X, Cands P L X ∧ (∀ o, X.Allowed o) ∧ ∀ fp cs, X.DataRace fp cs) ∧
      ∃ X, Cands P L X ∧ X.AMDConsistent ∧ X.HsaRace :=
  ⟨⟨_, h.1.1, h.1.2.1, fun fp cs => ⟨_, _, _, h.1.2.2.1, h.1.2.2.2 fp cs⟩⟩,
    _, h.2.1, h.2.2.1, _, _, _, h.2.2.2⟩

/-- **A read and a write of two threads at one byte are a racing pair in both models** (for every
placed program in bounds of weak accesses no two of whose writes of one thread share a byte, and
every read position `p` and write position `q` of two threads that access the byte `ℓ`): at a
numbering `e` that extends program order and puts `p` before every position of the other threads
(`lin_first`; so `e p < e q`), `p` and `q` are a racing pair in both models at `ℓ` (`RacePair`:
a data race pair of PTX95 in `linSep P e`, which PTX95 allows at every option, `linSep_allowed`,
and an HSA race pair in the candidate of the numbering, which the HSA model's clauses hold of,
`weak_amd`; `weak_racy`, `weak_hsaPair`). PTX95 allows no candidate whose coherence relates two
racing writes (`Cand.CoDef`); the HSA model's coherence relates every two overlapping writes
(`Cand.CoTotal`), so the two candidates differ in coherence only. `lin_readsInit` gives what `p`
reads. -/
@[stratum U]
theorem race_pair {L : Launch} (hL : P.Placed L) (hB : P.InBounds) (hP : AllWeak P)
    (hw : ThreadWriteDisjoint P) {p q : InstrPos P} {ℓ : ℕ} (hpk : (posLabel P p).kind = .read)
    (hqk : (posLabel P q).kind = .write) (hto : p.1.1 ≠ q.1.1) (hpl : (posLabel P p).Byte ℓ)
    (hql : (posLabel P q).Byte ℓ) :
    ∃ n, ∃ e : InstrPos P ≃ Fin n, (∀ x y, PosPo P x y → e x < e y) ∧
      (∀ x : InstrPos P, x.1.1 ≠ p.1.1 → e p < e x) ∧
      RacePair L e p q ℓ := by
  obtain ⟨n, e, he, hfirst⟩ := lin_first P p
  have ha : e.symm (e p) = p := e.symm_apply_apply p
  have hb : e.symm (e q) = q := e.symm_apply_apply q
  have hto' : (e.symm (e p)).1.1 ≠ (e.symm (e q)).1.1 := by rw [ha, hb]; exact hto
  have hpl' : (posLabel P (e.symm (e p))).Byte ℓ := by rw [ha]; exact hpl
  have hql' : (posLabel P (e.symm (e q))).Byte ℓ := by rw [hb]; exact hql
  have hqk' : (posLabel P (e.symm (e q))).kind = .write := by rw [hb]; exact hqk
  have hr := weak_racy hL hP hw e (a := e p) (b := e q) (by rw [ha]; exact hpk) hqk' hto' hpl'
    hql' (hfirst q (Ne.symm hto))
  refine ⟨n, e, he, hfirst, ⟨linSep_cands hL hB e he, linSep_allowed hP e, hr.1, fun fp cs => ?_⟩,
    lin_cands hL hB e he, weak_amd hP e,
    weak_hsaPair (a := e p) (b := e q) hL hP e hto' hpl' hql' (.inr (.inl hqk'))⟩
  obtain ⟨h1, h2, h3⟩ := hr.2 fp cs
  exact ⟨fun h => h1 (linSep_cause h), fun h => h2 (linSep_cause h), h3⟩

/-- **A read and a write of two threads at one byte race in both models**
(for every placed program in bounds of weak accesses no two of whose writes of one thread share a
byte, and every read position `p` and write position `q` of two threads that share a byte): some
candidate of `Frag.Cands` that PTX95 allows at every option has a data race of PTX95 at every
fence proxy reading and causality shape (`linSep`, coherence within each thread), and some
candidate of `Frag.Cands` that the HSA model's clauses hold of has an HSA race (the candidate of
the numbering); the existential form of `race_pair`, whose pair is the events of `p` and `q`. -/
@[stratum U]
theorem race_sep {L : Launch} (hL : P.Placed L) (hB : P.InBounds) (hP : AllWeak P)
    (hw : ThreadWriteDisjoint P) {p q : InstrPos P} {ℓ : ℕ} (hpk : (posLabel P p).kind = .read)
    (hqk : (posLabel P q).kind = .write) (hto : p.1.1 ≠ q.1.1) (hpl : (posLabel P p).Byte ℓ)
    (hql : (posLabel P q).Byte ℓ) :
    (∃ X, Cands P L X ∧ (∀ o, X.Allowed o) ∧ ∀ fp cs, X.DataRace fp cs) ∧
      ∃ X, Cands P L X ∧ X.AMDConsistent ∧ X.HsaRace := by
  obtain ⟨n, e, -, -, h⟩ := race_pair hL hB hP hw hpk hqk hto hpl hql
  exact h.races

/-- **Two writes of two threads at one byte are a racing pair in both models** (for every placed
program in bounds of weak accesses, and every two write positions `p` and `q` of two threads that
access the byte `ℓ`; no hypothesis on the program's other writes): at a numbering `e` that extends
program order (`lin_exists`), `p` and `q` are a racing pair in both models at `ℓ` (`RacePair`;
for PTX95, a causality path from a write stays in its thread, `linSep_cause_write`, and weak
accesses of two threads are not morally strong; `weak_hsaPair` for the HSA model). -/
@[stratum U]
theorem race_ww {L : Launch} (hL : P.Placed L) (hB : P.InBounds) (hP : AllWeak P)
    {p q : InstrPos P} {ℓ : ℕ} (hpw : (posLabel P p).IsWrite) (hqw : (posLabel P q).IsWrite)
    (hto : p.1.1 ≠ q.1.1) (hpl : (posLabel P p).Byte ℓ) (hql : (posLabel P q).Byte ℓ) :
    ∃ n, ∃ e : InstrPos P ≃ Fin n, (∀ x y, PosPo P x y → e x < e y) ∧
      RacePair L e p q ℓ := by
  obtain ⟨n, e, he⟩ := lin_exists P (·.1.2) (PosPo P) fun _ _ h => h.2
  have ha : e.symm (e p) = p := e.symm_apply_apply p
  have hb : e.symm (e q) = q := e.symm_apply_apply q
  have hto' : (e.symm (e p)).1.1 ≠ (e.symm (e q)).1.1 := by rw [ha, hb]; exact hto
  have hpl' : (posLabel P (e.symm (e p))).Byte ℓ := by rw [ha]; exact hpl
  have hql' : (posLabel P (e.symm (e q))).Byte ℓ := by rw [hb]; exact hql
  have hpw' : (posLabel P (e.symm (e p))).IsWrite := by rw [ha]; exact hpw
  have hqw' : (posLabel P (e.symm (e q))).IsWrite := by rw [hb]; exact hqw
  have hth : ∀ {x y : Fin n}, (linLab P e x).SameThread (linLab P e y) →
      (e.symm x).1.1 = (e.symm y).1.1 := fun h => (sameThread_iff hL _ _).1 h
  refine ⟨n, e, he, ⟨linSep_cands hL hB e he, linSep_allowed hP e,
      ⟨fun h => hto' (congrArg (fun x => (e.symm x).1.1) h), hpl', hql', .inl hpw'⟩,
      fun fp cs => ⟨fun h => hto' (hth (linSep_cause_write hP h hpw').2),
        fun h => hto' (Eq.symm (hth (linSep_cause_write hP h hqw').2)),
        fun h => hto' (hth (h.1.resolve_right fun h' => h'.1 (hP (e.symm (e p))).1))⟩⟩,
    lin_cands hL hB e he, weak_amd hP e,
    weak_hsaPair (a := e p) (b := e q) hL hP e hto' hpl' hql' (.inl hpw')⟩

/-! ### Accesses of each byte in one thread -/

/-- **A program has a numbering whose candidate PTX95 allows at every option and the HSA model's
clauses hold of** (for every placed program in bounds of weak accesses no two of whose writes
share a byte): the numbering of `lin_exists` at the position within the thread (`lin_cands`,
`weak_allowed`, `weak_amd`). -/
@[stratum U]
theorem weak_exists {L : Launch} (hL : P.Placed L) (hB : P.InBounds) (hP : AllWeak P)
    (hw : WriteDisjoint P) : ∃ X, Cands P L X ∧ (∀ o, X.Allowed o) ∧ X.AMDConsistent := by
  obtain ⟨m, e, he⟩ := lin_exists P (·.1.2) (PosPo P) fun _ _ h => h.2
  exact ⟨_, lin_cands hL hB e he, weak_allowed hP hw e, weak_amd hP e⟩

/-- **Program order between two accesses of one byte is causality order** (for every program,
launch, candidate of `Frag.Cands`, fence proxy reading and causality shape): the labels of a
candidate have one view and act in the generic proxy (`posLabel_ev`). -/
@[stratum U]
theorem po_cause {L : Launch} {X : PTX.Cand} (h : Cands P L X) {fp : FenceProxy}
    {cs : CausalityShape} {x y : X.E} {ℓ : ℕ} (hxy : X.po x y) (hx : (X.lab x).Byte ℓ)
    (hy : (X.lab y).Byte ℓ) : X.Cause fp cs x y := by
  obtain ⟨-, -, pos, hlab, -⟩ := h
  obtain ⟨evx, hevx⟩ := posLabel_ev _ (pos x)
  obtain ⟨evy, hevy⟩ := posLabel_ev _ (pos y)
  have gx : (X.lab x).Generic := by rw [hlab, hevx]; exact evLabel_generic _ _
  have gy : (X.lab y).Generic := by rw [hlab, hevy]; exact evLabel_generic _ _
  refine .inl ⟨.single (.inl hxy), ⟨ℓ, hx, hy⟩, .inl ⟨?_, .inl
    ⟨Label.actsIn_generic _ fp hx.1 gx, Label.actsIn_generic _ fp hy.1 gy⟩⟩⟩
  rw [hlab, hlab, hevx, hevy, evLabel_view, evLabel_view]

/-- **Every byte of `P` is accessed by one thread only**: two positions that access one byte are
of one thread. -/
def ThreadLocal (P : Litmus) : Prop :=
  ∀ p q : InstrPos P, ∀ ℓ, (posLabel P p).Byte ℓ → (posLabel P q).Byte ℓ → p.1.1 = q.1.1

/-- Two distinct accesses of one byte of a candidate of a program each of whose bytes one thread
accesses are in program order, one way (for every such program, launch and candidate). -/
@[stratum U]
theorem local_po {L : Launch} {X : PTX.Cand} (h : Cands P L X) (hl : ThreadLocal P) {a b : X.E}
    {ℓ : ℕ} (hne : a ≠ b) (ha : (X.lab a).Byte ℓ) (hb : (X.lab b).Byte ℓ) :
    X.po a b ∨ X.po b a := by
  obtain ⟨-, -, pos, hlab, hpo, -⟩ := h
  rw [hlab] at ha hb
  have hth : (pos a).1.1 = (pos b).1.1 := hl _ _ ℓ ha hb
  rcases lt_trichotomy (pos a).1.2 (pos b).1.2 with h | h | h
  · exact .inl ((hpo a b).2 ⟨hth, h⟩)
  · exact absurd (pos.injective (Subtype.ext (Prod.ext hth h))) hne
  · exact .inr ((hpo b a).2 ⟨hth.symm, h⟩)

/-- **A program each of whose bytes one thread accesses has no data race and no HSA race** (for
every such program, launch and candidate of `Frag.Cands`; for PTX95 at every fence proxy reading
and causality shape): two accesses of one byte are in program order (`local_po`), so in causality
order (`po_cause`) and in HSA happens-before. -/
@[stratum U]
theorem local_raceFree {L : Launch} {X : PTX.Cand} (h : Cands P L X) (hl : ThreadLocal P) :
    (∀ fp cs, ¬ X.DataRace fp cs) ∧ ¬ X.HsaRace := by
  refine ⟨fun fp cs => ?_, ?_⟩
  · rintro ⟨a, b, ℓ, ⟨hne, ha, hb, -⟩, h₁, h₂, -⟩
    rcases local_po h hl hne ha hb with hab | hba
    exacts [h₁ (po_cause h hab ha hb), h₂ (po_cause h hba hb ha)]
  · rintro ⟨a, b, ℓ, ⟨⟨hne, ha, hb, -⟩, -, -⟩, h₁, h₂, -⟩
    rcases local_po h hl hne ha hb with hab | hba
    exacts [h₁ (.single (.inl hab)), h₂ (.single (.inl hba))]

/-- **Every byte that `P` writes is accessed by its writer's thread only**: a write position and
any position that access one byte are of one thread. Bytes that no position writes may be read by
many threads. -/
def WriteLocal (P : Litmus) : Prop :=
  ∀ p q : InstrPos P, ∀ ℓ, (posLabel P p).IsWrite → (posLabel P p).Byte ℓ →
    (posLabel P q).Byte ℓ → p.1.1 = q.1.1

/-- Two distinct accesses of one byte of a candidate of a program each of whose written bytes
only the writer's thread accesses, one of them a write, are in program order, one way (for every
such program, launch and candidate). -/
@[stratum U]
theorem write_po {L : Launch} {X : PTX.Cand} (h : Cands P L X) (hl : WriteLocal P) {a b : X.E}
    {ℓ : ℕ} (hne : a ≠ b) (ha : (X.lab a).Byte ℓ) (hb : (X.lab b).Byte ℓ)
    (hw : (X.lab a).IsWrite ∨ (X.lab b).IsWrite) : X.po a b ∨ X.po b a := by
  obtain ⟨-, -, pos, hlab, hpo, -⟩ := h
  simp only [hlab] at ha hb hw
  have hth : (pos a).1.1 = (pos b).1.1 := by
    rcases hw with hw | hw
    exacts [hl _ _ ℓ hw ha hb, (hl _ _ ℓ hw hb ha).symm]
  rcases lt_trichotomy (pos a).1.2 (pos b).1.2 with h | h | h
  · exact .inl ((hpo a b).2 ⟨hth, h⟩)
  · exact absurd (pos.injective (Subtype.ext (Prod.ext hth h))) hne
  · exact .inr ((hpo b a).2 ⟨hth.symm, h⟩)

/-- **A program each of whose written bytes only the writer's thread accesses has no data race
and no HSA race** (for every such program, launch and candidate of `Frag.Cands`; for PTX95 at
every fence proxy reading and causality shape): two conflicting accesses, one a write, are in
program order (`write_po`), so in causality order (`po_cause`) and in HSA happens-before. Bytes
that no position writes may be read by any number of threads. -/
@[stratum U]
theorem write_raceFree {L : Launch} {X : PTX.Cand} (h : Cands P L X) (hl : WriteLocal P) :
    (∀ fp cs, ¬ X.DataRace fp cs) ∧ ¬ X.HsaRace := by
  refine ⟨fun fp cs => ?_, ?_⟩
  · rintro ⟨a, b, ℓ, ⟨hne, ha, hb, hw⟩, h₁, h₂, -⟩
    rcases write_po h hl hne ha hb hw with hab | hba
    exacts [h₁ (po_cause h hab ha hb), h₂ (po_cause h hba hb ha)]
  · rintro ⟨a, b, ℓ, ⟨⟨hne, ha, hb, hw⟩, -, -⟩, h₁, h₂, -⟩
    rcases write_po h hl hne ha hb hw with hab | hba
    exacts [h₁ (.single (.inl hab)), h₂ (.single (.inl hba))]

/-- The instructions of the thread `a` of a program whose threads are `f 0`, ..., `f (N - 1)`:
`f a` for `a < N`, else none (for every such program). -/
theorem instrs_range {N : ℕ} {f : ℕ → List Instr} (h : P.threads = (List.range N).map f)
    (a : ℕ) : P.instrs a = if a < N then f a else [] := by
  unfold Litmus.instrs
  rw [List.getD_eq_getElem?_getD, h]
  split_ifs with ha
  · simp [List.getElem?_range ha]
  · rw [List.getElem?_eq_none (by simp only [List.length_map, List.length_range]; omega)]
    rfl

/-- **A program has a candidate that PTX95 allows at every option, and one that the HSA model's
clauses hold of** (for every placed program in bounds of weak accesses, with no hypothesis on its
writes; two candidates, not one): `Frag.linSep` of the numbering of `lin_exists` at the position
within the thread (`linSep_cands`, `linSep_allowed`), and the numbering's own candidate
(`lin_cands`, `weak_amd`). `weak_exists` gives one candidate of both when no two writes share a
byte. -/
@[stratum U]
theorem weak_cands {L : Launch} (hL : P.Placed L) (hB : P.InBounds) (hP : AllWeak P) :
    (∃ X, Cands P L X ∧ ∀ o, X.Allowed o) ∧ ∃ X, Cands P L X ∧ X.AMDConsistent := by
  obtain ⟨m, e, he⟩ := lin_exists P (·.1.2) (PosPo P) fun _ _ h => h.2
  exact ⟨⟨_, linSep_cands hL hB e he, linSep_allowed hP e⟩, _, lin_cands hL hB e he,
    weak_amd hP e⟩

end GPUCore.Frag
