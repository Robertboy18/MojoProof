module

public import GPUCoreTest.FragValue

/-!
# The weak value theorem at runs with coherence edges

Tests of GPUCore/ParInst.lean's `Frag.ptx95_value_of_weak` (and so GPUCore/Frag.lean's
`Frag.base_of_weak`) at runs whose coherence is not empty (BUGS B319); its premise `hco` asks
under `rfCoFr` that each coherence edge be a chain of coherence edges between overlapping writes:
* `h1_old`: audit 180 H4's sequential example, audit 173 H1's `h1P` at `oneL` (one thread, weak
  CTA-scope stores to the bytes `[0,1)`, `[0,2)` and `[1,2)` in that order;
  GPUCoreTest/Frag.lean): every run of it whose candidate is isomorphic to its sequential
  interleaving's relates the first and the third store in coherence, and they share no byte, so
  `hco`'s form before audit 180 H4 (coherence only between overlapping writes) fails there;
* `h1_co_value` (one example, every option): a run of `h1P` at which that form fails and
  `ptx95_value_of_weak` applies, every premise discharged (`iso_ptx95_weak`: the first and the
  third store are joined through the second); `h1P` has no load, so `RunValues` holds vacuously
  there;
* `tw_value` (one example, every option): `twP` at `lbL`, two threads, `t0` storing `1` to the
  byte 0 and arriving at the barrier 0, `t1` arriving and waiting at it, then storing `2` to the
  byte 0 and loading it: a run of it with a coherence edge (the two stores, of two threads), at
  which `ptx95_value_of_weak` applies, every premise discharged (`iso_ptx95_weak`; race freedom
  through the barrier, `tw_raceFree`).
`h1P` (four events) and `twP` (eight events) are two programs of different sizes; the theorems on
them are about those programs, while `base_of_weak` and `ptx95_value_of_weak` are about every
candidate and run. General lemmas, for every two labels: `overlap_iff`, and the decidability of
`Label.IsMem` and `Label.Overlap` that the `decide` calls here use.
-/

@[expose] public section

namespace GPUCore.Frag.CoTest

open GPUCore GPUCore.Frag GPUCore.Frag.Test GPUCore.Frag.ValueTest PTX

/-- Two labels overlap (`Label.Overlap`) exactly when both are memory operations of at least one
byte each and each starts before the other ends (for every two labels). -/
theorem overlap_iff (l l' : Label) : l.Overlap l' ↔ l.IsMem ∧ l'.IsMem ∧
    l.addr < l.addr + l.size ∧ l'.addr < l'.addr + l'.size ∧ l.addr < l'.addr + l'.size ∧
      l'.addr < l.addr + l.size := by
  constructor
  · rintro ⟨ℓ, ⟨h1, h2, h3⟩, h4, h5, h6⟩
    exact ⟨h1, h4, by omega, by omega, by omega, by omega⟩
  · rintro ⟨h1, h2, h3, h4, h5, h6⟩
    rcases le_total l.addr l'.addr with h | h
    · exact ⟨l'.addr, ⟨h1, h, h6⟩, h2, le_rfl, h4⟩
    · exact ⟨l.addr, ⟨h1, le_rfl, h3⟩, h2, h, h5⟩

/-- `Label.IsMem` is decidable: a read or a write, each a disjunction of two equalities of
kinds. -/
instance memDec (l : Label) : Decidable l.IsMem :=
  inferInstanceAs (Decidable ((l.kind = .read ∨ l.kind = .rmw) ∨ (l.kind = .write ∨ l.kind = .rmw)))

/-- `Label.Overlap` is decidable (`overlap_iff`). -/
instance overlapDec (l l' : Label) : Decidable (l.Overlap l') :=
  decidable_of_iff _ (overlap_iff l l').symm

/-! ### Audit 180 H4's sequential example -/

/-- **Coherence of `h1P`'s sequential run relates two writes that share no byte** (for every run
of `h1P` at `oneL` and Fence-SC order whose candidate is isomorphic to `h1T`'s): the first store
(the byte 0) precedes the third (the byte 1) in trace order, so in coherence; so it is not the
case that coherence relates only overlapping writes, `ptx95_value_of_weak`'s premise `hco` before
audit 180 H4 under `rfCoFr`. -/
theorem h1_old {R : Run h1P oneL} {sc : R.1.E → R.1.E → Prop} (i : (R.cand sc).Iso h1T.toCand) :
    ¬ ∀ w w', (R.cand sc).co w w' → ((R.cand sc).lab w).Overlap ((R.cand sc).lab w') := by
  intro h
  have hl : ∀ c, (R.cand sc).lab (i.e.symm c) = h1T.toCand.lab c := fun c => by
    rw [← i.lab, i.e.apply_symm_apply]
  have hc : (R.cand sc).co (i.e.symm (0 : Fin 4)) (i.e.symm (2 : Fin 4)) := by
    rw [← i.co, i.e.apply_symm_apply, i.e.apply_symm_apply]
    exact ⟨by decide, .inl rfl, .inl rfl⟩
  have ho := h _ _ hc
  rw [hl, hl] at ho
  exact absurd ho (by decide)

/-- **`ptx95_value_of_weak` at audit 180 H4's sequential example** (one example, `h1P` at `oneL`,
every option `o`): a run of `h1P` and a Fence-SC order at which coherence relates two writes that
share no byte (`h1_old`), numbered by an interleaving whose sequential bytes each read returns:
`iso_ptx95_weak` at the run of `h1T` (`run_of_cands`), every premise discharged; `hch` by
evaluation (the first and the third store, which share no byte, are joined through the second,
which overlaps both). `h1P` has no load, so `RunValues` holds vacuously. -/
theorem h1_co_value (o : PTXOptions) :
    ∃ (R : Run h1P oneL) (sc : R.1.E → R.1.E → Prop),
      ¬ (∀ w w', (R.cand sc).co w w' → ((R.cand sc).lab w).Overlap ((R.cand sc).lab w')) ∧
      ∃ (tr : PTX.Interleaving) (e : R.1.E ≃ Fin tr.n), IsInterleaving (R.cand sc) tr e ∧
        RunValues R tr e := by
  obtain ⟨R, sc, ⟨i⟩⟩ := run_of_cands h1_cands
  exact ⟨R, sc, h1_old i, iso_ptx95_weak R sc i o h1_valid h1_raceFree (h1_terminates i)
    (by unfold PTX.Label.IsFenceSC; decide)
    (by unfold Label.IsMem Label.IsRead Label.IsWrite Label.Strong; decide)
    (by unfold Label.IsWrite; decide)⟩

/-! ### Two writes of one byte across two threads -/

/-- Two writes of one byte across two threads, ordered through the barrier 0: `t0` stores `1` to
the byte 0 (weak, CTA scope) and arrives (`bar.arrive`); `t1` arrives and waits (`bar.sync`),
stores `2` to the byte 0 and loads the byte 0 (weak, CTA scope); one byte. -/
def twP : Litmus where
  threads := [[.st 0 1 (.imm [1]) .weak .cta, .arrive 0],
    [.arrive 0, .wait 0, .st 0 1 (.imm [2]) .weak .cta, .ld 0 0 1 .weak .cta]]
  pos t := (0, 0, 0, t)
  init _ := 0
  bytes := 1

/-- The positions of `twP` (`pos2`). -/
abbrev twPos : Fin 8 ≃ InstrPos twP := pos2 twP rfl (m := 2) (k := 4) rfl rfl

/-- The interleaving of `twP` that runs `t0` first, with no dependency: `0` `t0`'s store, `1`
`t0`'s arrive, `2` `t0`'s exit, `3` `t1`'s arrive, `4` the wait, `5` `t1`'s store, `6` the load,
`7` `t1`'s exit. -/
abbrev twT : PTX.Interleaving :=
  ⟨8, fun i => posLabel twP (twPos i), fun _ _ => False, fun _ _ => False⟩

/-- No instruction of `twP` is a store of a register's bytes. -/
theorem tw_noRegSt (a i addr size r : ℕ) (s : PTX.Sem) (sc : PTX.Scope) :
    (twP.instrs a)[i]? ≠ some (.st addr size (.reg r) s sc) := by
  intro h
  rcases a with _ | _ | a <;> rcases i with _ | _ | _ | _ | _ | i <;>
    simp [Litmus.instrs, twP] at h

/-- Program order of `twT` is by position within a thread. -/
theorem tw_po : ∀ a b : Fin 8, twT.toCand.po a b ↔
    (twPos a).1.1 = (twPos b).1.1 ∧ (twPos a).1.2 < (twPos b).1.2 := by
  decide

/-- **`twT`'s candidate is a candidate of `twP`** (`Cands`, at `lbL`). -/
theorem tw_cands : Cands twP lbL twT.toCand :=
  ⟨by decide, by decide, twPos, fun _ => rfl, tw_po, tr_rf twT, tr_u twT, fun _ _ h => h.2,
    fun _ _ => Iff.rfl, fun _ _ => ⟨False.elim, fun ⟨_, r, _, ⟨addr, size, s, sc, h⟩, _⟩ =>
      tw_noRegSt _ _ addr size r s sc h⟩⟩

/-- `twT` is valid: it has no dependency, and both arrives come before the wait. -/
theorem tw_valid : twT.Valid :=
  ⟨fun _ _ h => h.elim, fun _ _ h => h.elim, by
    unfold PTX.Cand.BarSW PTX.Label.SameCta PTX.Label.SameCluster; decide⟩

/-- The memory operations of `twT`: the stores `0` and `5` and the load `6`. -/
theorem tw_mem : ∀ a : Fin 8, (twT.toCand.lab a).IsMem ↔ a = 0 ∨ a = 5 ∨ a = 6 := by
  unfold Label.IsMem Label.IsRead Label.IsWrite; decide

/-- Base causality of `twT`'s candidate orders its memory operations in trace order, under every
fence proxy reading: `t0`'s store before `t1`'s store and the load, by program order to `t0`'s
arrive, which synchronizes with the wait (`Cand.BarSW`), and program order from the wait; `t1`'s
store before the load by program order. -/
theorem tw_base (fp : FenceProxy) : twT.toCand.Base fp 0 5 ∧ twT.toCand.Base fp 0 6 ∧
    twT.toCand.Base fp 5 6 := by
  have h01 : twT.toCand.po 0 1 := by decide
  have h45 : twT.toCand.po 4 5 := by decide
  have h46 : twT.toCand.po 4 6 := by decide
  have h56 : twT.toCand.po 5 6 := by decide
  have h14 : twT.toCand.BarSW 1 4 := by
    unfold PTX.Cand.BarSW PTX.Label.SameCta PTX.Label.SameCluster; decide
  have h04 : twT.toCand.Base fp 0 4 := .tail (.single (.inl h01)) (.inr (.inr (.inl h14)))
  exact ⟨.tail h04 (.inl h45), .tail h04 (.inl h46), .single (.inl h56)⟩

/-- Two events of `twT`'s candidate in base causality that access a common byte are in causality
order, under every fence proxy reading and causality shape: one view, the generic proxy. -/
theorem tw_cause (fp : FenceProxy) (cs : CausalityShape) {a b : Fin 8}
    (hab : twT.toCand.Base fp a b) {ℓ : ℕ} (ha : (twT.lab a).Byte ℓ) (hb : (twT.lab b).Byte ℓ) :
    twT.toCand.Cause fp cs a b := by
  have hv : ∀ a b : Fin 8, (twT.lab a).view = (twT.lab b).view := by decide
  have hg : ∀ a : Fin 8, (twT.lab a).proxy = none := by decide
  exact .inl ⟨hab, ⟨ℓ, ha, hb⟩, .inl ⟨hv a b,
    .inl ⟨PTX.Label.actsIn_generic _ fp ha.1 (.inl (hg a)),
      PTX.Label.actsIn_generic _ fp hb.1 (.inl (hg b))⟩⟩⟩

/-- `twT`'s candidate has no data race, under every fence proxy reading and causality shape: its
conflicting pairs, the two stores and each store with the load, are in causality order
(`tw_base`, `tw_cause`). -/
theorem tw_raceFree (fp : FenceProxy) (cs : CausalityShape) : ¬ twT.toCand.DataRace fp cs := by
  obtain ⟨h05, h06, h56⟩ := tw_base fp
  rintro ⟨a, b, ℓ, ⟨hne, ha, hb, -⟩, h₁, h₂, -⟩
  rcases (tw_mem a).1 ha.1 with rfl | rfl | rfl <;>
    rcases (tw_mem b).1 hb.1 with rfl | rfl | rfl
  · exact hne rfl
  · exact h₁ (tw_cause fp cs h05 ha hb)
  · exact h₁ (tw_cause fp cs h06 ha hb)
  · exact h₂ (tw_cause fp cs h05 hb ha)
  · exact hne rfl
  · exact h₁ (tw_cause fp cs h56 ha hb)
  · exact h₂ (tw_cause fp cs h06 hb ha)
  · exact h₂ (tw_cause fp cs h56 hb ha)
  · exact hne rfl

/-- The barrier waits of `twT`'s candidate go forwards: both threads arrive, so nothing holds the
wait (`Cand.BarHold`), and both arrives precede it. -/
theorem tw_barNeeds : ∀ a b : Fin 8, twT.toCand.BarNeeds a b → a < b := by
  have hsw : ∀ a b : Fin 8, twT.toCand.BarSW a b → a < b := by
    unfold PTX.Cand.BarSW PTX.Label.SameCta PTX.Label.SameCluster; decide
  have hu : ∀ x b : Fin 8, (twT.lab b).kind = .barWait → ∃ a : Fin 8,
      (twT.lab a).kind = .barArrive ∧ (twT.lab a).tid = (twT.lab x).tid ∧
        (twT.lab a).bar = (twT.lab b).bar ∧ (twT.lab a).phase = (twT.lab b).phase := by
    decide
  rintro a b (h | ⟨hk, x, -, hx, -⟩)
  exacts [hsw a b h, (hx (hu x b hk)).elim]

/-- A candidate isomorphic to `twT`'s terminates (`terminates_of_time_bar` at the position). -/
theorem tw_terminates {X : PTX.Cand} (i : X.Iso twT.toCand) : Terminates X :=
  terminates_of_time_bar i (fun a => a.val) (fun _ _ h => h.1) (fun _ _ _ h => h.1) tw_barNeeds
    (fun _ _ h => h) (fun _ _ h => h)

/-- **`ptx95_value_of_weak` at two writes of one byte across two threads** (one example, `twP`
at `lbL`, every option `o`): a run of `twP` and a Fence-SC order whose coherence is not empty
(`t0`'s store precedes `t1`'s), numbered by an interleaving whose sequential bytes each read
returns: `iso_ptx95_weak` at the run of `twT` (`run_of_cands`), every premise discharged; `hch`
by evaluation (the two writes overlap). -/
theorem tw_value (o : PTXOptions) :
    ∃ (R : Run twP lbL) (sc : R.1.E → R.1.E → Prop), (∃ w w', (R.cand sc).co w w') ∧
      ∃ (tr : PTX.Interleaving) (e : R.1.E ≃ Fin tr.n), IsInterleaving (R.cand sc) tr e ∧
        RunValues R tr e := by
  obtain ⟨R, sc, ⟨i⟩⟩ := run_of_cands tw_cands
  refine ⟨R, sc, ⟨i.e.symm (0 : Fin 8), i.e.symm (5 : Fin 8), ?_⟩,
    iso_ptx95_weak R sc i o tw_valid tw_raceFree (tw_terminates i)
      (by unfold PTX.Label.IsFenceSC; decide)
      (by unfold Label.IsMem Label.IsRead Label.IsWrite Label.Strong; decide)
      (by unfold Label.IsWrite; decide)⟩
  rw [← i.co, i.e.apply_symm_apply, i.e.apply_symm_apply]
  exact ⟨by decide, by unfold Label.IsWrite; decide, by unfold Label.IsWrite; decide⟩

end GPUCore.Frag.CoTest
