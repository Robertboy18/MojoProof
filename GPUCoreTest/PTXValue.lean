module

public import GPUCore.PTXValue
public import GPUCore.PTXLaws

/-!
# The value a read takes

The tests of GPUCore/PTXValue.lean (LANES.md A13), with exact messages. Each general theorem is
used at two instances.

* Acyclic tournaments: `<` on the numbers 0, 1 and 2, whose latest element is 2, and the successor
  relation (`b = a + 1`, not transitive) on the numbers 5 and 6, whose latest element is 6.
* The value a read takes: the candidates of `wwr`, two weak writes of the thread 0 to the bytes 0-3
  and then a read of them, which reads them from the second write, and of `wr1`, one write and
  then the read, which reads them from the write; under every option, and at `PTX95` for every
  observations, option and launch.
* Round 99 round 2: `PTX95.reads_latest_of_finite` on the programs of `wwr` and `wr1`, whose
  candidates have finitely many events, with no finiteness premise.
* Audit 99 F1: D1's ordering hypothesis (`Cand.Ordered`) on every candidate of an
  interleaving of `acc`s; `Cand.rf_latest`, `PTX95.rf_latest` and `PTX95.rf_latest_of_finite`
  (the read reads from the latest write, and from no other) on `wwr` and `wr1`;
  `Cand.readsInit_of_empty` and `PTX95.readsInit_of_empty` on `rw1` (a read and then a write) and
  `rd1` (one read), whose read has no write before it; `Cand.not_rf_self` on `wwr` and `wInf`.
* Local finiteness (`Cand.CauseFinite`): `wInf`, one write and then infinitely many reads (its
  events are the numbers), is an infinite locally finite candidate that keeps the four laws, and
  `Cand.rf_latest` and `Cand.reads_latest` apply to it through
  `Cand.CauseFinite.finite_writesBefore`; `Cand.CauseFinite.of_finite` on `wwr` and `wr1`, and
  `PTX95.reads_latest_lf` on their programs. `Cand.CauseFinite.of_premises` on `wInf`
  (`wInf_lf_of_premises`) and on `wwr`'s candidate. `wInf` is not shown consistent at `PTX95`,
  so the `PTX95` forms are used on finite candidates only.
* The partition key: `Cand.CauseFinite.of_keys`, `Cand.acc_base_on` and
  `Cand.finite_base_on` at the thread number, as `Cand.CauseFinite.of_threads`,
  `Cand.acc_base_thread` and `Cand.finite_base_thread`, on `wInf` and on `ctaChain`, the writes
  of the thread 0 of the CTAs 0, 1, 2, ... in program order, which has infinitely many qualified
  thread ids (`ctaChain_not_finiteAgents`), so the forms at `Label.tid` do not apply to it; at
  `Label.tid`, as `Cand.acc_base` and `Cand.finite_base`, on `wInf`.
-/

public section

namespace GPUCore.Tests.PTXValue

open PTX

/-! ## Acyclic tournaments -/

/-- `<` on numbers has no cycle. -/
theorem lt_acyclic (a : ℕ) : ¬ Relation.TransGen (· < ·) a a := fun h =>
  lt_irrefl a (by rwa [Relation.transGen_eq_self] at h)

/-- The successor relation on numbers has no cycle: it lies in `<`. -/
theorem succ_acyclic (a : ℕ) : ¬ Relation.TransGen (fun a b : ℕ => b = a + 1) a a := fun h =>
  lt_acyclic a (Relation.TransGen.mono (fun x y (h : y = x + 1) => (by omega : x < y)) a a h)

/-- `<` is a tournament on every set of numbers. -/
theorem lt_pairwise (s : Set ℕ) : s.Pairwise fun a b => a < b ∨ b < a :=
  fun _ _ _ _ h => lt_or_gt_of_ne h

/-- The successor relation is a tournament on the numbers 5 and 6. -/
theorem succ_pairwise : ({5, 6} : Set ℕ).Pairwise fun a b => b = a + 1 ∨ a = b + 1 := by
  intro a ha b hb _
  simp only [Set.mem_insert_iff, Set.mem_singleton_iff] at ha hb
  omega

/-- `isStrictTotalOrder_of_acyclic` at `<` on the numbers 0, 1 and 2. -/
example : IsStrictTotalOrder ({0, 1, 2} : Set ℕ) fun a b => a.1 < b.1 :=
  isStrictTotalOrder_of_acyclic (lt_pairwise _) lt_acyclic

/-- `isStrictTotalOrder_of_acyclic` at the successor relation on the numbers 5 and 6, though the
successor relation is not transitive. -/
example : IsStrictTotalOrder ({5, 6} : Set ℕ) fun a b => b.1 = a.1 + 1 :=
  isStrictTotalOrder_of_acyclic succ_pairwise succ_acyclic

/-- 2 is the `<`-latest of the numbers 0, 1 and 2. -/
theorem two_latest : IsLatest (· < ·) ({0, 1, 2} : Set ℕ) 2 := by
  refine ⟨by simp, fun v hv hne => ?_⟩
  simp only [Set.mem_insert_iff, Set.mem_singleton_iff] at hv
  omega

/-- 6 is the latest of the numbers 5 and 6 in the successor relation. -/
theorem six_latest : IsLatest (fun a b : ℕ => b = a + 1) ({5, 6} : Set ℕ) 6 := by
  refine ⟨by simp, fun v hv hne => ?_⟩
  simp only [Set.mem_insert_iff, Set.mem_singleton_iff] at hv
  omega

/-- `IsLatest.unique` at `<`: every `<`-latest of the numbers 0, 1 and 2 is 2. -/
example {w : ℕ} (h : IsLatest (· < ·) ({0, 1, 2} : Set ℕ) w) : w = 2 :=
  h.unique lt_acyclic two_latest

/-- `IsLatest.unique` at the successor relation: every latest of the numbers 5 and 6 is 6. -/
example {w : ℕ} (h : IsLatest (fun a b : ℕ => b = a + 1) ({5, 6} : Set ℕ) w) : w = 6 :=
  h.unique succ_acyclic six_latest

/-- `existsUnique_latest` at `<` on the numbers 0, 1 and 2. -/
example : ∃! w, IsLatest (· < ·) ({0, 1, 2} : Set ℕ) w :=
  existsUnique_latest (Set.toFinite _) ⟨0, by simp⟩ (lt_pairwise _) lt_acyclic

/-- `existsUnique_latest` at the successor relation on the numbers 5 and 6. -/
example : ∃! w, IsLatest (fun a b : ℕ => b = a + 1) ({5, 6} : Set ℕ) w :=
  existsUnique_latest (Set.toFinite _) ⟨5, by simp⟩ succ_pairwise succ_acyclic

/-! ## The value a read takes -/

/-- A weak access of the thread 0 (in the CTA 0, cluster 0 and GPU 0) to the bytes 0-3 of device
memory at system scope, naming no proxy: a read when `rd`, a write otherwise. -/
@[expose] def acc (rd : Bool) : Label :=
  { kind := if rd then .read else .write, sem := .weak, scope := .sys, thread := 0, cta := 0,
    cluster := 0, gpu := 0, proxy := none, addr := 0, size := 4, bar := 0, phase := 0,
    mem := .device }

/-- Every `acc` is a memory operation. -/
theorem acc_isMem (rd : Bool) : (acc rd).IsMem := by
  cases rd <;> (unfold acc Label.IsMem Label.IsRead Label.IsWrite; decide)

/-- Every `acc` accesses each of the bytes 0-3. -/
theorem acc_byte (rd : Bool) {ℓ : ℕ} (h : ℓ < 4) : (acc rd).Byte ℓ :=
  ⟨acc_isMem rd, Nat.zero_le _, h⟩

/-- No `acc` is a barrier arrive. -/
theorem acc_not_arrive (rd : Bool) : (acc rd).kind ≠ .barArrive := by
  cases rd <;> decide

/-- In the candidate of an interleaving of `acc`s, an event precedes the later ones in causality
order, under every fence proxy reading and causality shape. -/
theorem acc_cause {tr : Interleaving} (hl : ∀ i, ∃ rd, tr.lab i = acc rd) (fp : FenceProxy)
    (cs : CausalityShape) {a b : Fin tr.n} (h : a < b) : tr.toCand.Cause fp cs a b := by
  obtain ⟨x, hx⟩ := hl a
  obtain ⟨y, hy⟩ := hl b
  have hm : ∀ i z, tr.lab i = acc z → (tr.lab i).Byte 0 :=
    fun i z hz => hz ▸ acc_byte z (by decide)
  refine .inl ⟨.single (.inl ⟨h, (congrArg Label.tid hx).trans (congrArg Label.tid hy).symm⟩),
    ⟨0, hm a x hx, hm b y hy⟩, .inl ⟨((congrArg Label.view hx).trans
      (rfl : (acc x).view = (acc y).view)).trans (congrArg Label.view hy).symm,
    .inl ⟨Label.actsIn_generic _ fp (hm a x hx).1 (.inl ((congrArg Label.proxy hx).trans rfl)),
      Label.actsIn_generic _ fp (hm b y hy).1 (.inl ((congrArg Label.proxy hy).trans rfl))⟩⟩⟩

/-- The candidate of an interleaving of `acc`s has no data race under any fence proxy reading and
causality shape: causality order relates every two of its events. -/
theorem acc_raceFree {tr : Interleaving} (hl : ∀ i, ∃ rd, tr.lab i = acc rd) (fp : FenceProxy)
    (cs : CausalityShape) : ¬ tr.toCand.DataRace fp cs := by
  rintro ⟨a, b, ℓ, ⟨hne, -, -, -⟩, h₁, h₂, -⟩
  rcases lt_trichotomy a b with h | h | h
  · exact h₁ (acc_cause hl fp cs h)
  · exact hne h
  · exact h₂ (acc_cause hl fp cs h)

/-- Two writes of the thread 0 to the bytes 0-3 and then a read of them (`acc`), in trace order,
with no dependency. -/
@[expose] def wwr : Interleaving := ⟨3, fun i => acc (i = 2), fun _ _ => False, fun _ _ => False⟩

/-- A write of the thread 0 to the bytes 0-3 and then a read of them (`acc`), with no
dependency. -/
@[expose] def wr1 : Interleaving := ⟨2, fun i => acc (i = 1), fun _ _ => False, fun _ _ => False⟩

/-- `wwr` is valid: it has no dependency and no barrier. -/
theorem wwr_valid : wwr.Valid :=
  ⟨fun _ _ h => h.elim, fun _ _ h => h.elim, fun _ _ h => absurd h.1 (acc_not_arrive _)⟩

/-- `wr1` is valid: it has no dependency and no barrier. -/
theorem wr1_valid : wr1.Valid :=
  ⟨fun _ _ h => h.elim, fun _ _ h => h.elim, fun _ _ h => absurd h.1 (acc_not_arrive _)⟩

/-- In `wwr`, the read reads each of the bytes 0-3 from the second write. -/
theorem wwr_rf {ℓ : ℕ} (h : ℓ < 4) : wwr.toCand.rf (1 : Fin 3) (2 : Fin 3) ℓ :=
  ⟨by decide, .inl (by decide), acc_byte _ h, .inl (by decide), acc_byte _ h,
    fun w' h₀ h₁ => ((by decide : ∀ w' : Fin 3, 1 < w' → w' < 2 → False) w' h₀ h₁).elim⟩

/-- In `wr1`, the read reads each of the bytes 0-3 from the write. -/
theorem wr1_rf {ℓ : ℕ} (h : ℓ < 4) : wr1.toCand.rf (0 : Fin 2) (1 : Fin 2) ℓ :=
  ⟨by decide, .inl (by decide), acc_byte _ h, .inl (by decide), acc_byte _ h,
    fun w' h₀ h₁ => ((by decide : ∀ w' : Fin 2, 0 < w' → w' < 1 → False) w' h₀ h₁).elim⟩

/-- Causality order is a tournament on every set of events of the candidate of an interleaving of
`acc`s. -/
theorem acc_pairwise {tr : Interleaving} (hl : ∀ i, ∃ rd, tr.lab i = acc rd) (o : PTXOptions)
    (s : Set tr.toCand.E) : s.Pairwise fun a b =>
      tr.toCand.Cause o.fenceProxy o.causality a b ∨ tr.toCand.Cause o.fenceProxy o.causality b a :=
  fun _ _ _ _ h => (lt_or_gt_of_ne h).imp (acc_cause hl _ _) (acc_cause hl _ _)

/-- The candidate of a valid interleaving keeps `noReadFuture` under every option: causality order
and reads-from follow trace order. -/
theorem noReadFuture_of {tr : Interleaving} (hw : tr.Valid) (o : PTXOptions) :
    tr.toCand.holds o .noReadFuture :=
  fun _ _ _ hc hrf => lt_asymm (Interleaving.cause_lt hw _ _ hc) hrf.1

/-- The candidate of a valid interleaving keeps `noReadStale` under every option: a read of a byte
from before a write in coherence comes no later than the write in trace order. -/
theorem noReadStale_of {tr : Interleaving} (hw : tr.Valid) (o : PTXOptions) :
    tr.toCand.holds o .noReadStale :=
  fun _ _ _ hc h => absurd (tr.readsBefore_le h) (not_le.2 (Interleaving.cause_lt hw _ _ hc))

/-- The candidate of a valid interleaving keeps `coOrd` under every option: coherence is trace order
on writes. -/
theorem coOrd_of {tr : Interleaving} (hw : tr.Valid) (o : PTXOptions) : tr.toCand.holds o .coOrd :=
  fun _ _ h₁ h₂ _ hc => ⟨Interleaving.cause_lt hw _ _ hc, h₁, h₂⟩

/-- The labels of `wwr` are `acc`s. -/
theorem wwr_acc (i : Fin 3) : ∃ rd, wwr.lab i = acc rd := ⟨_, rfl⟩

/-- The labels of `wr1` are `acc`s. -/
theorem wr1_acc (i : Fin 2) : ∃ rd, wr1.lab i = acc rd := ⟨_, rfl⟩

/-- In `wwr`, the first write writes the byte `ℓ` before the read in causality order, for each of
the bytes 0-3, under every option. -/
theorem wwr_nonempty (o : PTXOptions) (ℓ : ℕ) (h : ℓ < 4) :
    (wwr.toCand.writesBefore o (2 : Fin 3) ℓ).Nonempty :=
  ⟨(0 : Fin 3), .inl (by decide), acc_byte _ h, acc_cause wwr_acc _ _ (by decide)⟩

/-- In `wr1`, the write writes the byte `ℓ` before the read in causality order, for each of the
bytes 0-3, under every option. -/
theorem wr1_nonempty (o : PTXOptions) (ℓ : ℕ) (h : ℓ < 4) :
    (wr1.toCand.writesBefore o (1 : Fin 2) ℓ).Nonempty :=
  ⟨(0 : Fin 2), .inl (by decide), acc_byte _ h, acc_cause wr1_acc _ _ (by decide)⟩

/-- `Cand.isLatest_of_rf` on `wwr`, under every option: the second write, which the read reads the
byte 0 from, is the causality-latest of the writes of the byte 0 before the read. -/
example (o : PTXOptions) : IsLatest (wwr.toCand.Cause o.fenceProxy o.causality)
    (wwr.toCand.writesBefore o (2 : Fin 3) 0) (1 : Fin 3) :=
  Cand.isLatest_of_rf
    (noReadStale_of wwr_valid o) (coOrd_of wwr_valid o) subset_rfl
    (acc_pairwise wwr_acc o _) ⟨.inl (by decide), acc_byte _ (by decide), acc_cause wwr_acc _ _
      (by decide)⟩ (wwr_rf (by decide))

/-- `Cand.isLatest_of_rf` on `wr1`, under every option: the write is the causality-latest of the
writes of the byte 3 before the read. -/
example (o : PTXOptions) : IsLatest (wr1.toCand.Cause o.fenceProxy o.causality)
    (wr1.toCand.writesBefore o (1 : Fin 2) 3) (0 : Fin 2) :=
  Cand.isLatest_of_rf
    (noReadStale_of wr1_valid o) (coOrd_of wr1_valid o) subset_rfl
    (acc_pairwise wr1_acc o _) ⟨.inl (by decide), acc_byte _ (by decide), acc_cause wr1_acc _ _
      (by decide)⟩ (wr1_rf (by decide))

/-- `Cand.reads_latest` on `wwr`, under every option: the writes of the byte 0 before the read have
a latest one, which is the second write; the read does not read the initial value. -/
example (o : PTXOptions) : ¬ wwr.toCand.ReadsInit (2 : Fin 3) 0 ∧
    IsLatest (wwr.toCand.Cause o.fenceProxy o.causality)
      (wwr.toCand.writesBefore o (2 : Fin 3) 0) (1 : Fin 3) := by
  obtain ⟨w, hw, h, hi⟩ := Cand.reads_latest (tsc_ptx95 o wwr_valid (acc_raceFree wwr_acc _ _)).1
    (noReadFuture_of wwr_valid o) (noReadStale_of wwr_valid o) (coOrd_of wwr_valid o)
    (Interleaving.ordAcyclic wwr_valid o) (Set.toFinite _)
    (wwr_nonempty o 0 (by decide)) (acc_pairwise wwr_acc o _) (r := (2 : Fin 3)) (ℓ := 0)
  rw [← h _ (wwr_rf (by decide)) (.inl (acc_cause wwr_acc _ _ (by decide)))] at hw
  exact ⟨hi, hw⟩

/-- `Cand.reads_latest` on `wr1`, under every option: the write of the byte 2 before the read is
the latest, every write the read reads the byte 2 from is that one, and the read does not read the
initial value. -/
example (o : PTXOptions) : ∃ w, IsLatest (wr1.toCand.Cause o.fenceProxy o.causality)
    (wr1.toCand.writesBefore o (1 : Fin 2) 2) w ∧
      (∀ w', wr1.toCand.rf w' (1 : Fin 2) 2 →
        (wr1.toCand.Cause o.fenceProxy o.causality w' (1 : Fin 2) ∨
          wr1.toCand.Cause o.fenceProxy o.causality (1 : Fin 2) w') → w' = w) ∧
      ¬ wr1.toCand.ReadsInit (1 : Fin 2) 2 :=
  Cand.reads_latest (tsc_ptx95 o wr1_valid (acc_raceFree wr1_acc _ _)).1
    (noReadFuture_of wr1_valid o) (noReadStale_of wr1_valid o) (coOrd_of wr1_valid o)
    (Interleaving.ordAcyclic wr1_valid o) (Set.toFinite _)
    (wr1_nonempty o 2 (by decide)) (acc_pairwise wr1_acc o _) (r := (1 : Fin 2)) (ℓ := 2)

/-- The program whose one candidate, at every launch, is `X`. -/
@[expose] def prog (X : Cand) : Prog := ⟨fun _ Y => Y = X⟩

/-- `PTX95.reads_latest` on the program of `wwr`, for every observations, option and launch: the
read of the byte 1 does not read the initial value, and the writes of the byte 1 before it have a
latest one. `ordAcyclic` from `PTX95.provides_ordAcyclic`, consistency from `PTX95.tsc`. -/
example (O : SpaceObs (prog wwr.toCand)) (o : PTXOptions) (L : Launch) :
    ∃ w, IsLatest (wwr.toCand.Cause o.fenceProxy o.causality)
      (wwr.toCand.writesBefore o (2 : Fin 3) 1) w ∧ ¬ wwr.toCand.ReadsInit (2 : Fin 3) 1 := by
  obtain ⟨w, hw, -, hi⟩ := PTX95.reads_latest (O := O)
    (h := PTX95.provides_ordAcyclic (O := O) fun _ _ hY => ⟨wwr, wwr_valid, hY⟩)
    (⟨wwr.toCand, rfl⟩ : (ptxSpace (prog wwr.toCand) O).Exec L)
    (PTX95.tsc (O := O) _ rfl wwr_valid (acc_raceFree wwr_acc _ _)) (r := (2 : Fin 3)) (ℓ := 1)
    (Set.toFinite _)
    (wwr_nonempty o 1 (by decide)) (acc_pairwise wwr_acc o _)
  exact ⟨w, hw, hi⟩

/-- `PTX95.reads_latest` on the program of `wr1`, for every observations, option and launch: the
read reads the byte 3 from the latest write of it before the read. -/
example (O : SpaceObs (prog wr1.toCand)) (o : PTXOptions) (L : Launch) :
    IsLatest (wr1.toCand.Cause o.fenceProxy o.causality)
      (wr1.toCand.writesBefore o (1 : Fin 2) 3) (0 : Fin 2) := by
  obtain ⟨w, hw, h, -⟩ := PTX95.reads_latest (O := O)
    (h := PTX95.provides_ordAcyclic (O := O) fun _ _ hY => ⟨wr1, wr1_valid, hY⟩)
    (⟨wr1.toCand, rfl⟩ : (ptxSpace (prog wr1.toCand) O).Exec L)
    (PTX95.tsc (O := O) _ rfl wr1_valid (acc_raceFree wr1_acc _ _)) (r := (1 : Fin 2)) (ℓ := 3)
    (Set.toFinite _)
    (wr1_nonempty o 3 (by decide)) (acc_pairwise wr1_acc o _)
  rwa [h _ (wr1_rf (by decide)) (.inl (acc_cause wr1_acc _ _ (by decide)))]

/-- `PTX95.reads_latest_of_finite` on the program of `wwr`, whose candidate has the three events
`Fin 3`, for every observations, option and launch: the read of the byte 0 does not read the
initial value. -/
example (O : SpaceObs (prog wwr.toCand)) (o : PTXOptions) (L : Launch) :
    ¬ wwr.toCand.ReadsInit (2 : Fin 3) 0 :=
  (PTX95.reads_latest_of_finite (O := O)
    (h := PTX95.provides_ordAcyclic (O := O) fun _ _ hY => ⟨wwr, wwr_valid, hY⟩)
    (⟨wwr.toCand, rfl⟩ : (ptxSpace (prog wwr.toCand) O).Exec L) (hE := Finite.of_fintype (Fin 3))
    (PTX95.tsc (O := O) _ rfl wwr_valid (acc_raceFree wwr_acc _ _)) (r := (2 : Fin 3)) (ℓ := 0)
    (wwr_nonempty o 0 (by decide)) (acc_pairwise wwr_acc o _)).elim fun _ h => h.2.2

/-- `PTX95.reads_latest_of_finite` on the program of `wr1`, whose candidate has the two events
`Fin 2`, for every observations, option and launch: the read reads the byte 1 from the latest
write of it before the read. -/
example (O : SpaceObs (prog wr1.toCand)) (o : PTXOptions) (L : Launch) :
    IsLatest (wr1.toCand.Cause o.fenceProxy o.causality)
      (wr1.toCand.writesBefore o (1 : Fin 2) 1) (0 : Fin 2) := by
  obtain ⟨w, hw, h, -⟩ := PTX95.reads_latest_of_finite (O := O)
    (h := PTX95.provides_ordAcyclic (O := O) fun _ _ hY => ⟨wr1, wr1_valid, hY⟩)
    (⟨wr1.toCand, rfl⟩ : (ptxSpace (prog wr1.toCand) O).Exec L) (hE := Finite.of_fintype (Fin 2))
    (PTX95.tsc (O := O) _ rfl wr1_valid (acc_raceFree wr1_acc _ _)) (r := (1 : Fin 2)) (ℓ := 1)
    (wr1_nonempty o 1 (by decide)) (acc_pairwise wr1_acc o _)
  rwa [h _ (wr1_rf (by decide)) (.inl (acc_cause wr1_acc _ _ (by decide)))]

/-! ## Audit 99 F1: the read reads from the latest write -/

/-- An `acc` read is a read. -/
theorem acc_read : (acc true).IsRead := .inl rfl

/-- An `acc` read is not a write. -/
theorem acc_not_write : ¬ (acc true).IsWrite := fun h => Or.elim h (by decide) (by decide)

/-- D1's ordering hypothesis (`Cand.Ordered`) holds at every event and byte of the candidate of an
interleaving of `acc`s, under every option: causality order relates every two of its events. -/
theorem acc_ordered {tr : Interleaving} (hl : ∀ i, ∃ rd, tr.lab i = acc rd) (o : PTXOptions)
    (r : tr.toCand.E) (ℓ : ℕ) : tr.toCand.Ordered o r ℓ :=
  ⟨fun _ _ _ h => (lt_or_gt_of_ne h).imp (acc_cause hl _ _) (acc_cause hl _ _),
    acc_pairwise hl o _⟩

/-- `Cand.not_rf_self` on `wwr`, under every option: its read, not a write, does not read the
byte 0 from itself. -/
example (o : PTXOptions) : ¬ wwr.toCand.rf (2 : Fin 3) (2 : Fin 3) 0 :=
  Cand.not_rf_self (r := (2 : Fin 3)) (tsc_ptx95 o wwr_valid (acc_raceFree wwr_acc _ _)).1
    acc_not_write 0

/-- `Cand.rf_latest` on `wwr`, under every option: the read reads the byte 0 from the latest write
of it before the read, and from no other write. -/
example (o : PTXOptions) : ∃ w, IsLatest (wwr.toCand.Cause o.fenceProxy o.causality)
    (wwr.toCand.writesBefore o (2 : Fin 3) 0) w ∧ wwr.toCand.rf w (2 : Fin 3) 0 ∧
      ∀ w', wwr.toCand.rf w' (2 : Fin 3) 0 → w' = w :=
  have hwf := (tsc_ptx95 o wwr_valid (acc_raceFree wwr_acc _ _)).1
  Cand.rf_latest hwf (noReadFuture_of wwr_valid o) (noReadStale_of wwr_valid o)
    (coOrd_of wwr_valid o) (Interleaving.ordAcyclic wwr_valid o) (r := (2 : Fin 3)) (ℓ := 0)
    ⟨acc_read, acc_byte _ (by decide)⟩ (Cand.not_rf_self (r := (2 : Fin 3)) hwf acc_not_write 0)
    (acc_ordered wwr_acc o _ _) (Set.toFinite _) (wwr_nonempty o 0 (by decide))

/-- `Cand.rf_latest` on `wr1`, under every option: the latest write of the byte 3 before the read,
from which the read reads it, is the write (the event 0). -/
example (o : PTXOptions) : IsLatest (wr1.toCand.Cause o.fenceProxy o.causality)
    (wr1.toCand.writesBefore o (1 : Fin 2) 3) (0 : Fin 2) := by
  have hwf := (tsc_ptx95 o wr1_valid (acc_raceFree wr1_acc _ _)).1
  obtain ⟨w, hw, -, h⟩ := Cand.rf_latest hwf (noReadFuture_of wr1_valid o)
    (noReadStale_of wr1_valid o) (coOrd_of wr1_valid o) (Interleaving.ordAcyclic wr1_valid o)
    (r := (1 : Fin 2)) (ℓ := 3) ⟨acc_read, acc_byte _ (by decide)⟩
    (Cand.not_rf_self (r := (1 : Fin 2)) hwf acc_not_write 3)
    (acc_ordered wr1_acc o _ _) (Set.toFinite _) (wr1_nonempty o 3 (by decide))
  rwa [h _ (wr1_rf (by decide))]

/-- A read of the thread 0 of the bytes 0-3 and then a write of them (`acc`), with no
dependency. -/
@[expose] def rw1 : Interleaving := ⟨2, fun i => acc (i = 0), fun _ _ => False, fun _ _ => False⟩

/-- One read of the thread 0 of the bytes 0-3 (`acc`). -/
@[expose] def rd1 : Interleaving := ⟨1, fun _ => acc true, fun _ _ => False, fun _ _ => False⟩

/-- `rw1` is valid: it has no dependency and no barrier. -/
theorem rw1_valid : rw1.Valid :=
  ⟨fun _ _ h => h.elim, fun _ _ h => h.elim, fun _ _ h => absurd h.1 (acc_not_arrive _)⟩

/-- `rd1` is valid: it has no dependency and no barrier. -/
theorem rd1_valid : rd1.Valid :=
  ⟨fun _ _ h => h.elim, fun _ _ h => h.elim, fun _ _ h => absurd h.1 (acc_not_arrive _)⟩

/-- The labels of `rw1` are `acc`s. -/
theorem rw1_acc (i : Fin 2) : ∃ rd, rw1.lab i = acc rd := ⟨_, rfl⟩

/-- The labels of `rd1` are `acc`s. -/
theorem rd1_acc (i : Fin 1) : ∃ rd, rd1.lab i = acc rd := ⟨_, rfl⟩

/-- In `rw1`, no write precedes the read (the event 0) in causality order, at every byte and under
every option. -/
theorem rw1_empty (o : PTXOptions) (ℓ : ℕ) : rw1.toCand.writesBefore o (0 : Fin 2) ℓ = ∅ :=
  Set.eq_empty_iff_forall_notMem.2 fun w hw =>
    Fin.not_lt_zero (n := 2) w (Interleaving.cause_lt rw1_valid _ _ hw.2.2)

/-- In `rd1`, no write precedes the read in causality order, at every byte and under every
option. -/
theorem rd1_empty (o : PTXOptions) (ℓ : ℕ) : rd1.toCand.writesBefore o (0 : Fin 1) ℓ = ∅ :=
  Set.eq_empty_iff_forall_notMem.2 fun w hw =>
    Fin.not_lt_zero (n := 1) w (Interleaving.cause_lt rd1_valid _ _ hw.2.2)

/-- `Cand.readsInit_of_empty` on `rw1`, under every option: the read, before the write, reads the
byte 1 from the initial value. -/
example (o : PTXOptions) : rw1.toCand.ReadsInit (0 : Fin 2) 1 :=
  have hwf := (tsc_ptx95 o rw1_valid (acc_raceFree rw1_acc _ _)).1
  Cand.readsInit_of_empty hwf (noReadFuture_of rw1_valid o) (r := (0 : Fin 2))
    ⟨acc_read, acc_byte _ (by decide)⟩ (Cand.not_rf_self (r := (0 : Fin 2)) hwf acc_not_write 1)
    (acc_ordered rw1_acc o _ _).1 (rw1_empty o 1)

/-- `Cand.readsInit_of_empty` on `rd1`, under every option: its one read reads the byte 3 from the
initial value. -/
example (o : PTXOptions) : rd1.toCand.ReadsInit (0 : Fin 1) 3 :=
  have hwf := (tsc_ptx95 o rd1_valid (acc_raceFree rd1_acc _ _)).1
  Cand.readsInit_of_empty hwf (noReadFuture_of rd1_valid o) (r := (0 : Fin 1))
    ⟨acc_read, acc_byte _ (by decide)⟩ (Cand.not_rf_self (r := (0 : Fin 1)) hwf acc_not_write 3)
    (acc_ordered rd1_acc o _ _).1 (rd1_empty o 3)

/-- `PTX95.readsInit_of_empty` on the program of `rw1`, for every observations, option and launch:
the read reads the byte 0 from the initial value. -/
example (O : SpaceObs (prog rw1.toCand)) (o : PTXOptions) (L : Launch) :
    rw1.toCand.ReadsInit (0 : Fin 2) 0 :=
  have hX := PTX95.tsc (O := O) (o := o) (⟨rw1.toCand, rfl⟩ : (ptxSpace (prog rw1.toCand) O).Exec L)
    rfl rw1_valid (acc_raceFree rw1_acc _ _)
  PTX95.readsInit_of_empty _ hX (r := (0 : Fin 2)) ⟨acc_read, acc_byte _ (by decide)⟩
    (Cand.not_rf_self (r := (0 : Fin 2)) hX.1 acc_not_write 0)
    (acc_ordered rw1_acc o _ _).1 (rw1_empty o 0)

/-- `PTX95.readsInit_of_empty` on the program of `rd1`, for every observations, option and launch:
the read reads the byte 2 from the initial value. -/
example (O : SpaceObs (prog rd1.toCand)) (o : PTXOptions) (L : Launch) :
    rd1.toCand.ReadsInit (0 : Fin 1) 2 :=
  have hX := PTX95.tsc (O := O) (o := o) (⟨rd1.toCand, rfl⟩ : (ptxSpace (prog rd1.toCand) O).Exec L)
    rfl rd1_valid (acc_raceFree rd1_acc _ _)
  PTX95.readsInit_of_empty _ hX (r := (0 : Fin 1)) ⟨acc_read, acc_byte _ (by decide)⟩
    (Cand.not_rf_self (r := (0 : Fin 1)) hX.1 acc_not_write 2)
    (acc_ordered rd1_acc o _ _).1 (rd1_empty o 2)

/-- `PTX95.rf_latest` on the program of `wwr`, for every observations, option and launch, with
local finiteness from `Cand.CauseFinite.of_finite`: the read reads the byte 2 from the latest
write of it before the read, the second write. -/
example (O : SpaceObs (prog wwr.toCand)) (o : PTXOptions) (L : Launch) :
    IsLatest (wwr.toCand.Cause o.fenceProxy o.causality)
      (wwr.toCand.writesBefore o (2 : Fin 3) 2) (1 : Fin 3) := by
  have hX := PTX95.tsc (O := O) (o := o) (⟨wwr.toCand, rfl⟩ : (ptxSpace (prog wwr.toCand) O).Exec L)
    rfl wwr_valid (acc_raceFree wwr_acc _ _)
  obtain ⟨w, hw, -, h⟩ := PTX95.rf_latest (O := O)
    (h := PTX95.provides_ordAcyclic (O := O) fun _ _ hY => ⟨wwr, wwr_valid, hY⟩) _ hX
    (Cand.CauseFinite.of_finite (X := wwr.toCand) o) (r := (2 : Fin 3)) (ℓ := 2)
    ⟨acc_read, acc_byte _ (by decide)⟩ (Cand.not_rf_self (r := (2 : Fin 3)) hX.1 acc_not_write 2)
    (acc_ordered wwr_acc o _ _) (wwr_nonempty o 2 (by decide))
  rwa [h _ (wwr_rf (by decide))]

/-- `PTX95.rf_latest` on the program of `wr1`, for every observations, option and launch: the
read reads the byte 0 from one write, the latest before it. -/
example (O : SpaceObs (prog wr1.toCand)) (o : PTXOptions) (L : Launch) :
    ∃ w, IsLatest (wr1.toCand.Cause o.fenceProxy o.causality)
      (wr1.toCand.writesBefore o (1 : Fin 2) 0) w ∧ wr1.toCand.rf w (1 : Fin 2) 0 ∧
        ∀ w', wr1.toCand.rf w' (1 : Fin 2) 0 → w' = w :=
  have hX := PTX95.tsc (O := O) (o := o) (⟨wr1.toCand, rfl⟩ : (ptxSpace (prog wr1.toCand) O).Exec L)
    rfl wr1_valid (acc_raceFree wr1_acc _ _)
  PTX95.rf_latest (O := O)
    (h := PTX95.provides_ordAcyclic (O := O) fun _ _ hY => ⟨wr1, wr1_valid, hY⟩) _ hX
    (Cand.CauseFinite.of_finite (X := wr1.toCand) o) (r := (1 : Fin 2)) (ℓ := 0)
    ⟨acc_read, acc_byte _ (by decide)⟩ (Cand.not_rf_self (r := (1 : Fin 2)) hX.1 acc_not_write 0)
    (acc_ordered wr1_acc o _ _) (wr1_nonempty o 0 (by decide))

/-- `PTX95.rf_latest_of_finite` on the program of `wwr`, whose candidate has the three events
`Fin 3`, for every observations, option and launch: the read reads the byte 3 from one write. -/
example (O : SpaceObs (prog wwr.toCand)) (o : PTXOptions) (L : Launch) :
    ∃ w, wwr.toCand.rf w (2 : Fin 3) 3 :=
  have hX := PTX95.tsc (O := O) (o := o) (⟨wwr.toCand, rfl⟩ : (ptxSpace (prog wwr.toCand) O).Exec L)
    rfl wwr_valid (acc_raceFree wwr_acc _ _)
  (PTX95.rf_latest_of_finite (O := O)
    (h := PTX95.provides_ordAcyclic (O := O) fun _ _ hY => ⟨wwr, wwr_valid, hY⟩) _
    (hE := Finite.of_fintype (Fin 3)) hX (r := (2 : Fin 3)) (ℓ := 3)
    ⟨acc_read, acc_byte _ (by decide)⟩ (Cand.not_rf_self (r := (2 : Fin 3)) hX.1 acc_not_write 3)
    (acc_ordered wwr_acc o _ _) (wwr_nonempty o 3 (by decide))).elim fun w h => ⟨w, h.2.1⟩

/-- `PTX95.rf_latest_of_finite` on the program of `wr1`, whose candidate has the two events
`Fin 2`, for every observations, option and launch: every write the read reads the byte 1 from is
the write (the event 0). -/
example (O : SpaceObs (prog wr1.toCand)) (o : PTXOptions) (L : Launch) :
    ∀ w', wr1.toCand.rf w' (1 : Fin 2) 1 → w' = (0 : Fin 2) := by
  have hX := PTX95.tsc (O := O) (o := o) (⟨wr1.toCand, rfl⟩ : (ptxSpace (prog wr1.toCand) O).Exec L)
    rfl wr1_valid (acc_raceFree wr1_acc _ _)
  obtain ⟨w, -, -, h⟩ := PTX95.rf_latest_of_finite (O := O)
    (h := PTX95.provides_ordAcyclic (O := O) fun _ _ hY => ⟨wr1, wr1_valid, hY⟩) _
    (hE := Finite.of_fintype (Fin 2)) hX (r := (1 : Fin 2)) (ℓ := 1)
    ⟨acc_read, acc_byte _ (by decide)⟩ (Cand.not_rf_self (r := (1 : Fin 2)) hX.1 acc_not_write 1)
    (acc_ordered wr1_acc o _ _) (wr1_nonempty o 1 (by decide))
  intro w' hw'
  rw [h w' hw', ← h _ (wr1_rf (by decide))]

/-- `PTX95.reads_latest_lf` on the program of `wwr`, for every observations, option and launch,
with local finiteness from `Cand.CauseFinite.of_finite`: the read of the byte 1 does not read
the initial value. -/
example (O : SpaceObs (prog wwr.toCand)) (o : PTXOptions) (L : Launch) :
    ¬ wwr.toCand.ReadsInit (2 : Fin 3) 1 :=
  (PTX95.reads_latest_lf (O := O)
    (h := PTX95.provides_ordAcyclic (O := O) fun _ _ hY => ⟨wwr, wwr_valid, hY⟩)
    (⟨wwr.toCand, rfl⟩ : (ptxSpace (prog wwr.toCand) O).Exec L)
    (PTX95.tsc (O := O) _ rfl wwr_valid (acc_raceFree wwr_acc _ _))
    (Cand.CauseFinite.of_finite (X := wwr.toCand) o) (r := (2 : Fin 3)) (ℓ := 1)
    (wwr_nonempty o 1 (by decide)) (acc_pairwise wwr_acc o _)).elim fun _ h => h.2.2

/-- `PTX95.reads_latest_lf` on the program of `wr1`, for every observations, option and launch:
the latest write of the byte 2 before the read is the write. -/
example (O : SpaceObs (prog wr1.toCand)) (o : PTXOptions) (L : Launch) :
    IsLatest (wr1.toCand.Cause o.fenceProxy o.causality)
      (wr1.toCand.writesBefore o (1 : Fin 2) 2) (0 : Fin 2) := by
  obtain ⟨w, hw, h, -⟩ := PTX95.reads_latest_lf (O := O)
    (h := PTX95.provides_ordAcyclic (O := O) fun _ _ hY => ⟨wr1, wr1_valid, hY⟩)
    (⟨wr1.toCand, rfl⟩ : (ptxSpace (prog wr1.toCand) O).Exec L)
    (PTX95.tsc (O := O) _ rfl wr1_valid (acc_raceFree wr1_acc _ _))
    (Cand.CauseFinite.of_finite (X := wr1.toCand) o) (r := (1 : Fin 2)) (ℓ := 2)
    (wr1_nonempty o 2 (by decide)) (acc_pairwise wr1_acc o _)
  rwa [h _ (wr1_rf (by decide)) (.inl (acc_cause wr1_acc _ _ (by decide)))]

/-! ## An infinite locally finite candidate -/

/-- One write of the thread 0 to the bytes 0-3 (the event 0) and then infinitely many reads of
them (the events 1, 2, ...), in program order, each reading them from the write; no coherence,
Fence-SC or dependency edge. Its events are the numbers, so it has infinitely many. -/
abbrev wInf : Cand where
  E := ℕ
  lab n := acc (n ≠ 0)
  po a b := a < b
  rf w r ℓ := w = 0 ∧ r ≠ 0 ∧ ℓ < 4
  co _ _ := False
  sc _ _ := False
  dep _ _ := False
  sdep _ _ := False

/-- `wInf` has infinitely many events. -/
theorem wInf_infinite : Infinite wInf.E := inferInstanceAs (Infinite ℕ)

/-- The event `n` of `wInf` writes exactly when it is the event 0. -/
theorem wInf_isWrite {n : ℕ} : (wInf.lab n).IsWrite ↔ n = 0 := by
  by_cases h : n = 0 <;> simp [acc, Label.IsWrite, h]

/-- The event `n` of `wInf` reads exactly when it is not the event 0. -/
theorem wInf_isRead {n : ℕ} : (wInf.lab n).IsRead ↔ n ≠ 0 := by
  by_cases h : n = 0 <;> simp [acc, Label.IsRead, h]

/-- The events of `wInf` access only the bytes 0-3. -/
theorem wInf_byte {n ℓ : ℕ} (h : (wInf.lab n).Byte ℓ) : ℓ < 4 := h.2.2

/-- A natural-number relation that increases has an increasing transitive closure. -/
theorem lt_of_transGen {R : ℕ → ℕ → Prop} (hR : ∀ a b, R a b → a < b) {a b : ℕ}
    (h : Relation.TransGen R a b) : a < b := by
  induction h with
  | single h => exact hR _ _ h
  | tail _ h ih => exact ih.trans (hR _ _ h)

/-- Base causality order of `wInf` follows the order of the numbers: it has no
synchronizes-with edge, since `wInf` has no Fence-SC order, no barrier and no strong write. -/
theorem wInf_base_lt {fp : FenceProxy} {a b : ℕ} (h : wInf.Base fp a b) : a < b :=
  lt_of_transGen (fun _ _ h => by
    rcases h with h | ⟨⟨-, -, h⟩ | ⟨h, -⟩ | ⟨_, _, ⟨-, hs, -⟩, -⟩⟩
    · exact h
    · exact h.elim
    · exact absurd h (acc_not_arrive _)
    · exact (hs rfl).elim) h

/-- No read of `wInf` reads a byte from before a write in coherence: `wInf` has no coherence
edge, and each read of a byte reads it from the write. -/
theorem wInf_not_readsBefore {r w ℓ : ℕ} : ¬ wInf.ReadsBefore r w ℓ := by
  rintro ⟨-, -, ⟨_, -, h⟩ | ⟨hr, hb, h⟩⟩
  · exact h
  · exact h 0 ⟨rfl, wInf_isRead.1 hr, wInf_byte hb⟩

/-- The first step of a causality path of `wInf` (`Cand.Step`) goes from a smaller number to a
larger one, under every fence proxy reading and causality shape: observation order follows
reads-from, from the write 0, and `wInf` has no from-reads and no coherence. -/
theorem wInf_step_lt {fp : FenceProxy} {cs : CausalityShape} {a z : ℕ}
    (hz : wInf.Step fp cs a z) : a < z := by
  rcases hz with hz | ⟨-, _, hz⟩ | ⟨-, hz⟩
  · exact lt_of_transGen (fun _ _ ⟨_, _, h⟩ => by obtain ⟨rfl, h, -⟩ := h; omega) hz
  · exact (wInf_not_readsBefore hz).elim
  · exact hz.elim

/-- Causality order of `wInf` follows the order of the numbers, under every fence proxy reading
and causality shape. -/
theorem wInf_cause_lt {fp : FenceProxy} {cs : CausalityShape} {a b : ℕ}
    (h : wInf.Cause fp cs a b) : a < b := by
  rcases h with h | ⟨z, hz, h⟩
  · exact wInf_base_lt h.1
  · exact lt_trans (wInf_step_lt hz) (wInf_base_lt h.1)

/-- In `wInf`, an event precedes the later ones in causality order, under every fence proxy
reading and causality shape. -/
theorem wInf_cause {fp : FenceProxy} {cs : CausalityShape} {a b : ℕ} (h : a < b) :
    wInf.Cause fp cs a b :=
  .inl ⟨.single (.inl h), ⟨0, acc_byte _ (by decide), acc_byte _ (by decide)⟩,
    .inl ⟨rfl, .inl ⟨Label.actsIn_generic _ fp (acc_byte _ (by decide : 0 < 4)).1 (.inl rfl),
      Label.actsIn_generic _ fp (acc_byte _ (by decide : 0 < 4)).1 (.inl rfl)⟩⟩⟩

/-- **`wInf` is locally finite** under every option (`Cand.CauseFinite`), though it has
infinitely many events: the causality predecessors of `e` are below `e`. -/
theorem wInf_lf (o : PTXOptions) : wInf.CauseFinite o :=
  fun e => (Set.finite_lt_nat e).subset fun _ h => wInf_cause_lt h

/-- **`Cand.CauseFinite.of_premises` on the infinite candidate `wInf`**, under every option: its
one agent is the thread 0; program order is the order of the numbers; the incoming edges of
every event, of base causality order and of `Step`, come from smaller numbers; and base causality
order follows the order of the numbers. -/
theorem wInf_lf_of_premises (o : PTXOptions) : wInf.CauseFinite o :=
  Cand.CauseFinite.of_premises ((Set.finite_singleton 0).subset fun _ ⟨_, he⟩ => he.symm)
    ⟨fun e => Set.finite_lt_nat e, fun _ _ _ hne => lt_or_gt_of_ne hne⟩
    (fun e => ⟨(Set.finite_lt_nat e).subset fun _ h => wInf_base_lt (.single h),
      (Set.finite_lt_nat e).subset fun _ h => wInf_step_lt h⟩)
    (fun a h => lt_irrefl a (wInf_base_lt h))

/-- **`Cand.CauseFinite.of_premises` on the candidate of the valid interleaving `wwr`**, under
every option: it has finitely many events, so finitely many agents and incoming edges; program
order is trace order within a thread, total on it; and base causality order follows trace order
(`Interleaving.base_lt`). -/
example (o : PTXOptions) : wwr.toCand.CauseFinite o :=
  Cand.CauseFinite.of_premises (Set.finite_range fun e => (wwr.lab e).tid)
    ⟨fun _ => Set.toFinite _, fun _ _ h hne =>
      (lt_or_gt_of_ne hne).imp (fun h' => ⟨h', h⟩) fun h' => ⟨h', h.symm⟩⟩
    (fun _ => ⟨Set.toFinite _, Set.toFinite _⟩)
    (fun a h => lt_irrefl a (Interleaving.base_lt wwr_valid _ h))

/-! ## The partition key of local finiteness -/

/-- **`Cand.CauseFinite.of_threads` on `wInf`**, under every option: its one thread number is 0,
and the other premises are those of `wInf_lf_of_premises`. -/
theorem wInf_lf_of_threads (o : PTXOptions) : wInf.CauseFinite o :=
  Cand.CauseFinite.of_threads ((Set.finite_singleton 0).subset fun _ ⟨_, he⟩ => he.symm)
    ⟨fun e => Set.finite_lt_nat e, fun _ _ _ hne => lt_or_gt_of_ne hne⟩
    (fun e => ⟨(Set.finite_lt_nat e).subset fun _ h => wInf_base_lt (.single h),
      (Set.finite_lt_nat e).subset fun _ h => wInf_step_lt h⟩)
    (fun a h => lt_irrefl a (wInf_base_lt h))

/-- `Cand.acc_base` on `wInf`, under every option: the event 3 is accessible for program order
and synchronizes-with. -/
example (o : PTXOptions) : Acc (fun a b => wInf.po a b ∨ wInf.SW o.fenceProxy a b) 3 :=
  Cand.acc_base (X := wInf) ((Set.finite_singleton 0).subset fun _ ⟨_, he⟩ => he.symm)
    ⟨fun e => Set.finite_lt_nat e, fun _ _ _ hne => lt_or_gt_of_ne hne⟩
    (fun a h => lt_irrefl a (wInf_base_lt (fp := o.fenceProxy) h)) 3

/-- `Cand.finite_base` on `wInf`, under every option: the event 3 has finitely many base
causality predecessors. -/
example (o : PTXOptions) : {a | wInf.Base o.fenceProxy a 3}.Finite :=
  Cand.finite_base (X := wInf) ((Set.finite_singleton 0).subset fun _ ⟨_, he⟩ => he.symm)
    ⟨fun e => Set.finite_lt_nat e, fun _ _ _ hne => lt_or_gt_of_ne hne⟩
    (fun e => ⟨(Set.finite_lt_nat e).subset fun _ h => wInf_base_lt (.single h),
      (Set.finite_lt_nat e).subset fun _ h => wInf_step_lt h⟩)
    (fun a h => lt_irrefl a (wInf_base_lt h)) 3

/-- The label of the event `n` of `ctaChain`: a weak write of the byte 0 by the thread 0 of the
CTA `n`. -/
def chainLab (n : ℕ) : Label :=
  { kind := .write, sem := .weak, scope := .cta, thread := 0, cta := n, cluster := 0, gpu := 0,
    proxy := none, addr := 0, size := 1, bar := 0, phase := 0, mem := .device }

/-- The candidate of audit 104 F7: the events are the numbers, the event `n` a write of the
thread 0 of the CTA `n` (`chainLab`), in program order `<`, with no other edge. It has one thread
number and infinitely many qualified thread ids; its program order crosses threads, so it is a
raw candidate that is not well formed (`Cand.WellFormed`). -/
abbrev ctaChain : Cand where
  E := ℕ
  lab := chainLab
  po a b := a < b
  rf _ _ _ := False
  co _ _ := False
  sc _ _ := False
  dep _ _ := False
  sdep _ _ := False

/-- Base causality order of `ctaChain` follows the order of the numbers: it has no
synchronizes-with edge, since it has no Fence-SC order, no barrier and no read. -/
theorem ctaChain_base_lt {fp : FenceProxy} {a b : ℕ} (h : ctaChain.Base fp a b) : a < b :=
  lt_of_transGen (fun _ _ h => by
    rcases h with h | ⟨⟨-, -, h⟩ | ⟨h, -⟩ | ⟨_, _, -, ⟨h, -⟩, -⟩⟩
    · exact h
    · exact h.elim
    · simp [chainLab] at h
    · simp [chainLab, Label.IsRead] at h) h

/-- `ctaChain` takes no step `Cand.Step`: it has no reads-from, no read and no coherence edge. -/
theorem ctaChain_not_step {fp : FenceProxy} {cs : CausalityShape} {a z : ℕ} :
    ¬ ctaChain.Step fp cs a z := by
  rintro (h | ⟨-, _, -, -, ⟨_, h, -⟩ | ⟨h, -⟩⟩ | ⟨-, h⟩)
  · induction h with
    | single h => exact h.2.elim fun _ h => h
    | tail _ h => exact h.2.elim fun _ h => h
  · exact h
  · simp [chainLab, Label.IsRead] at h
  · exact h

/-- `ctaChain` has one thread number, 0 (`Cand.FiniteKeys` at `Label.thread`). -/
theorem ctaChain_keys : ctaChain.FiniteKeys Label.thread :=
  (Set.finite_singleton 0).subset fun _ ⟨_, he⟩ => he.symm

/-- `ctaChain`'s program order has type at most ω on its thread number (`Cand.PoOmegaOn` at
`Label.thread`): the predecessors of `e` are the numbers below it, and `<` is total. -/
theorem ctaChain_poOmega : ctaChain.PoOmegaOn Label.thread :=
  ⟨fun e => Set.finite_lt_nat e, fun _ _ _ hne => lt_or_gt_of_ne hne⟩

/-- `ctaChain` has finitely many incoming edges per event under every option (`Cand.FiniteIn`). -/
theorem ctaChain_finiteIn (o : PTXOptions) : ctaChain.FiniteIn o := fun e =>
  ⟨(Set.finite_lt_nat e).subset fun _ h => ctaChain_base_lt (.single h),
    Set.finite_empty.subset fun _ h => ctaChain_not_step h⟩

/-- **`ctaChain` has infinitely many qualified thread ids**: `FiniteAgents`
fails, so `Cand.CauseFinite.of_premises`, `Cand.acc_base` and `Cand.finite_base` do not apply to
it. -/
theorem ctaChain_not_finiteAgents : ¬ ctaChain.FiniteAgents := fun h =>
  Set.infinite_range_of_injective (f := fun n : ℕ => (0, 0, n, 0))
    (fun a b h => by simpa using h) (h.subset fun _ ⟨n, hn⟩ => ⟨n, hn⟩)

/-- **`Cand.CauseFinite.of_threads` on `ctaChain`**, under every option: shift
103's derivation of local finiteness, on the thread number, applies to it. -/
theorem ctaChain_lf (o : PTXOptions) : ctaChain.CauseFinite o :=
  Cand.CauseFinite.of_threads ctaChain_keys ctaChain_poOmega (ctaChain_finiteIn o)
    fun a h => lt_irrefl a (ctaChain_base_lt h)

/-- `Cand.acc_base_thread` on `ctaChain`, under every option: the event 5 is accessible for
program order and synchronizes-with. -/
example (o : PTXOptions) : Acc (fun a b => ctaChain.po a b ∨ ctaChain.SW o.fenceProxy a b) 5 :=
  Cand.acc_base_thread ctaChain_keys ctaChain_poOmega
    (fun a h => lt_irrefl a (ctaChain_base_lt (fp := o.fenceProxy) h)) 5

/-- `Cand.finite_base_thread` on `ctaChain`, under every option: the event 5 has finitely many
base causality predecessors. -/
example (o : PTXOptions) : {a | ctaChain.Base o.fenceProxy a 5}.Finite :=
  Cand.finite_base_thread ctaChain_keys ctaChain_poOmega (ctaChain_finiteIn o)
    (fun a h => lt_irrefl a (ctaChain_base_lt h)) 5

/-- `Cand.acc_base_thread` on `wInf`, under every option: the event 3 is accessible for program
order and synchronizes-with, from its one thread number 0. -/
example (o : PTXOptions) : Acc (fun a b => wInf.po a b ∨ wInf.SW o.fenceProxy a b) 3 :=
  Cand.acc_base_thread (X := wInf) ((Set.finite_singleton 0).subset fun _ ⟨_, he⟩ => he.symm)
    ⟨fun e => Set.finite_lt_nat e, fun _ _ _ hne => lt_or_gt_of_ne hne⟩
    (fun a h => lt_irrefl a (wInf_base_lt (fp := o.fenceProxy) h)) 3

/-- `Cand.finite_base_thread` on `wInf`, under every option: the event 3 has finitely many base
causality predecessors, from its one thread number 0. -/
example (o : PTXOptions) : {a | wInf.Base o.fenceProxy a 3}.Finite :=
  Cand.finite_base_thread (X := wInf) ((Set.finite_singleton 0).subset fun _ ⟨_, he⟩ => he.symm)
    ⟨fun e => Set.finite_lt_nat e, fun _ _ _ hne => lt_or_gt_of_ne hne⟩
    (fun e => ⟨(Set.finite_lt_nat e).subset fun _ h => wInf_base_lt (.single h),
      (Set.finite_lt_nat e).subset fun _ h => wInf_step_lt h⟩)
    (fun a h => lt_irrefl a (wInf_base_lt h)) 3

/-- `wInf`'s reads-from is well formed (`Cand.WellFormed`). -/
theorem wInf_wf : wInf.WellFormed :=
  ⟨fun _ _ _ ⟨h₀, hr, hℓ⟩ => ⟨wInf_isWrite.2 h₀, wInf_isRead.2 hr, acc_byte _ hℓ, acc_byte _ hℓ⟩,
    fun _ _ _ _ h h' => h.1.trans h'.1.symm, fun _ _ h => h.elim, fun _ _ h => h.elim,
    fun _ _ _ => rfl, fun a h => lt_irrefl a h, fun _ _ _ h h' => lt_trans h h',
    fun b => Set.finite_lt_nat b, fun a b _ =>
      (lt_trichotomy a b).elim (fun h => .inr (.inl h)) fun h => h.imp_right .inr⟩

/-! ## Well-formed specializations -/

/-- `Cand.WellFormed.poOmega` on `wInf`: its program order is of type at most ω. -/
example : wInf.PoOmega := wInf_wf.poOmega

/-- `Cand.WellFormed.poOmega` on the candidate of the valid interleaving `wwr`, under every option
(well formed by `tsc_ptx95`). -/
example (o : PTXOptions) : wwr.toCand.PoOmega :=
  (tsc_ptx95 o wwr_valid (acc_raceFree wwr_acc _ _)).1.poOmega

/-- `Cand.acc_base_of_wellFormed` on `wInf`, under every option: the event 3 is accessible for
program order and synchronizes-with, with no `PoOmega` premise. -/
example (o : PTXOptions) : Acc (fun a b => wInf.po a b ∨ wInf.SW o.fenceProxy a b) 3 :=
  Cand.acc_base_of_wellFormed wInf_wf ((Set.finite_singleton 0).subset fun _ ⟨_, he⟩ => he.symm)
    (fun a h => lt_irrefl a (wInf_base_lt (fp := o.fenceProxy) h)) 3

/-- `Cand.acc_base_of_wellFormed` on the candidate of `wwr`, under every option, at its read. -/
example (o : PTXOptions) :
    Acc (fun a b => wwr.toCand.po a b ∨ wwr.toCand.SW o.fenceProxy a b) (2 : Fin 3) :=
  Cand.acc_base_of_wellFormed (tsc_ptx95 o wwr_valid (acc_raceFree wwr_acc _ _)).1
    (Set.finite_range fun e => (wwr.lab e).tid)
    (fun a h => lt_irrefl a (Interleaving.base_lt wwr_valid _ h)) _

/-- `Cand.finite_base_of_wellFormed` on `wInf`, under every option: the event 3 has finitely many
base causality predecessors. -/
example (o : PTXOptions) : {a | wInf.Base o.fenceProxy a 3}.Finite :=
  Cand.finite_base_of_wellFormed wInf_wf
    ((Set.finite_singleton 0).subset fun _ ⟨_, he⟩ => he.symm)
    (fun e => ⟨(Set.finite_lt_nat e).subset fun _ h => wInf_base_lt (.single h),
      (Set.finite_lt_nat e).subset fun _ h => wInf_step_lt h⟩)
    (fun a h => lt_irrefl a (wInf_base_lt h)) 3

/-- `Cand.finite_base_of_wellFormed` on the candidate of `wwr`, under every option, at its read. -/
example (o : PTXOptions) : {a | wwr.toCand.Base o.fenceProxy a (2 : Fin 3)}.Finite :=
  Cand.finite_base_of_wellFormed (tsc_ptx95 o wwr_valid (acc_raceFree wwr_acc _ _)).1
    (Set.finite_range fun e => (wwr.lab e).tid) (fun _ => ⟨Set.toFinite _, Set.toFinite _⟩)
    (fun a h => lt_irrefl a (Interleaving.base_lt wwr_valid _ h)) _

/-- `Cand.CauseFinite.of_wellFormed` on `wInf`, under every option: locally finite with no
`PoOmega` premise. -/
example (o : PTXOptions) : wInf.CauseFinite o :=
  Cand.CauseFinite.of_wellFormed wInf_wf ((Set.finite_singleton 0).subset fun _ ⟨_, he⟩ => he.symm)
    (fun e => ⟨(Set.finite_lt_nat e).subset fun _ h => wInf_base_lt (.single h),
      (Set.finite_lt_nat e).subset fun _ h => wInf_step_lt h⟩)
    (fun a h => lt_irrefl a (wInf_base_lt h))

/-- `Cand.CauseFinite.of_wellFormed` on the candidate of `wwr`, under every option. -/
example (o : PTXOptions) : wwr.toCand.CauseFinite o :=
  Cand.CauseFinite.of_wellFormed (tsc_ptx95 o wwr_valid (acc_raceFree wwr_acc _ _)).1
    (Set.finite_range fun e => (wwr.lab e).tid) (fun _ => ⟨Set.toFinite _, Set.toFinite _⟩)
    (fun a h => lt_irrefl a (Interleaving.base_lt wwr_valid _ h))

/-- `wInf` keeps `noReadFuture` under every option. -/
theorem wInf_noReadFuture (o : PTXOptions) : wInf.holds o .noReadFuture := fun _ _ _ hc hrf => by
  have := wInf_cause_lt hc
  obtain ⟨rfl, h, -⟩ := hrf
  omega

/-- `wInf` keeps `noReadStale` under every option (`wInf_not_readsBefore`). -/
theorem wInf_noReadStale (o : PTXOptions) : wInf.holds o .noReadStale :=
  fun _ _ _ _ h => wInf_not_readsBefore h

/-- `wInf` keeps `coOrd` under every option: its one write is not before itself. -/
theorem wInf_coOrd (o : PTXOptions) : wInf.holds o .coOrd := fun _ _ h₁ h₂ _ hc => by
  have := wInf_cause_lt hc
  rw [wInf_isWrite.1 h₁, wInf_isWrite.1 h₂] at this
  exact (lt_irrefl 0 this).elim

/-- `wInf` keeps `ordAcyclic` under every option: causality order follows the order of the
numbers. -/
theorem wInf_ordAcyclic (o : PTXOptions) : wInf.holds o .ordAcyclic := fun a h =>
  lt_irrefl a (lt_of_transGen (fun _ _ h => wInf_cause_lt h) h)

/-- D1's ordering hypothesis holds in `wInf` at every byte, read and option: its one write
precedes every read. -/
theorem wInf_ordered (o : PTXOptions) (r ℓ : ℕ) : wInf.Ordered o r ℓ :=
  ⟨fun w hw _ hne => by
    rw [wInf_isWrite.1 hw] at hne ⊢
    exact .inl (wInf_cause (Nat.pos_of_ne_zero hne.symm)),
    fun a ha b hb hab => (hab ((wInf_isWrite.1 ha.1).trans (wInf_isWrite.1 hb.1).symm)).elim⟩

/-- In `wInf`, the write (the event 0) writes each of the bytes 0-3 before every read. -/
theorem wInf_nonempty (o : PTXOptions) {r ℓ : ℕ} (hr : r ≠ 0) (hℓ : ℓ < 4) :
    (wInf.writesBefore o r ℓ).Nonempty :=
  ⟨0, wInf_isWrite.2 rfl, acc_byte _ hℓ, wInf_cause (Nat.pos_of_ne_zero hr)⟩

/-- `Cand.CauseFinite.finite_writesBefore` on `wInf`, under every option: the writes of the
byte 2 before the event 7 are finitely many. -/
example (o : PTXOptions) : (wInf.writesBefore o 7 2).Finite :=
  (wInf_lf o).finite_writesBefore 7 2

/-- `Cand.CauseFinite.finite_writesBefore` on `wwr`, under every option, with local finiteness
from `Cand.CauseFinite.of_finite`: the writes of the byte 0 before the read are finitely
many. -/
example (o : PTXOptions) : (wwr.toCand.writesBefore o (2 : Fin 3) 0).Finite :=
  (Cand.CauseFinite.of_finite (X := wwr.toCand) o).finite_writesBefore _ _

/-- `Cand.not_rf_self` on `wInf`: the read 5, not a write, does not read the byte 1 from
itself. -/
example : ¬ wInf.rf 5 5 1 := Cand.not_rf_self wInf_wf (mt wInf_isWrite.1 (by decide)) 1

/-- **`Cand.rf_latest` on the infinite candidate `wInf`**, for every option, read `r` (an event
other than 0) and byte `ℓ` among 0-3, with the finiteness of `writesBefore` from local
finiteness: `r` reads `ℓ` from the latest write before it, and from no other write. -/
example (o : PTXOptions) {r ℓ : ℕ} (hr : r ≠ 0) (hℓ : ℓ < 4) :
    ∃ w, IsLatest (wInf.Cause o.fenceProxy o.causality) (wInf.writesBefore o r ℓ) w ∧
      wInf.rf w r ℓ ∧ ∀ w', wInf.rf w' r ℓ → w' = w :=
  Cand.rf_latest wInf_wf (wInf_noReadFuture o) (wInf_noReadStale o) (wInf_coOrd o)
    (wInf_ordAcyclic o) ⟨wInf_isRead.2 hr, acc_byte _ hℓ⟩
    (Cand.not_rf_self wInf_wf (mt wInf_isWrite.1 hr) ℓ) (wInf_ordered o r ℓ)
    ((wInf_lf o).finite_writesBefore r ℓ) (wInf_nonempty o hr hℓ)

/-- `Cand.reads_latest` on the infinite candidate `wInf`, for every option, read and byte among
0-3: the read does not read the initial value. -/
example (o : PTXOptions) {r ℓ : ℕ} (hr : r ≠ 0) (hℓ : ℓ < 4) : ¬ wInf.ReadsInit r ℓ :=
  (Cand.reads_latest wInf_wf (wInf_noReadFuture o) (wInf_noReadStale o) (wInf_coOrd o)
    (wInf_ordAcyclic o) ((wInf_lf o).finite_writesBefore r ℓ) (wInf_nonempty o hr hℓ)
    (fun a ha b hb hab => (wInf_ordered o r ℓ).2 (x := a) ⟨ha.1, ha.2.1⟩ (y := b)
      ⟨hb.1, hb.2.1⟩ hab)).elim fun _ h => h.2.2

/-- info: lint_strata: 13 declarations, no violation -/
#guard_msgs in
#lint_strata Cand.isLatest_of_rf Cand.reads_latest PTX95.reads_latest PTX95.reads_latest_of_finite
  Cand.not_rf_self Cand.rf_latest Cand.readsInit_of_empty Cand.CauseFinite.finite_writesBefore
  Cand.CauseFinite.of_finite PTX95.reads_latest_lf PTX95.rf_latest PTX95.rf_latest_of_finite
  PTX95.readsInit_of_empty

end GPUCore.Tests.PTXValue
