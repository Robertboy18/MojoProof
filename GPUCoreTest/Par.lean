module

public import GPUCore.ParInst
public import GPUCoreTest.BarrierStaged
public import GPUCoreTest.SCContract
public import GPUCoreTest.FragValue

/-! # The parallel machine's instances: litmus tests and negative controls

GPUCore/Par.lean's machine at PTX95, the HSA model and SC (GPUCore/ParInst.lean), each with
candidates at which the machine's theorem applies (a sequential order exists,
`Par.ExecGraph.Seq`) and a negative control, a candidate whose missing synchronization edge lets a
read return a stale value, where the laws hold and the graph is not race free
(`Par.ExecGraph.not_raceFree_of_init`).

* Positive, HSA model and PTX95: `barN n (fun _ => true)` (GPUCoreTest/BarrierStaged.lean),
  message passing of `n` bytes behind a fenced CTA barrier, at every `n` (`barN_amd_seq`,
  `barN_ptx95_seq`): every conflict is a write and the read of its byte (`barN_conflict`), ordered
  by the fenced barrier at the HSA model (`barN_hb`) and by the barrier at PTX95 (`barN_base`).
* Positive, SC: every trace's candidate (`trace_sc_seq`), so `mp3` (three events) and `twoW` (two).
* Negative, HSA model and PTX95: `mpNg s n src false` (GPUCoreTest/Portability.lean), message
  passing whose flag read reads the initial value, at every scope, `n` and payload byte `i` read
  from the initial value (`mpNg_amd_control`, `mpNg_ptx95_control`): both contracts allow the
  stale payload read (`mpNg_false_stale`), the laws hold, and the graph is not race free.
* Negative, SC: `barMpNoFence` (GPUCoreTest/BarrierStaged.lean), a barrier without fences whose
  load reads the initial value: at the HSA model's edges (no edge through the barrier) the laws
  hold and the graph is not race free (`barMpNoFence_amd_control`); at SC's edges, which hold the
  barrier's (`Cand.BarSW`), the publishing law fails (`barMpNoFence_sc_publishes`), so SC refuses
  it (`barMpNoFence_not_sc`).
* Interleavings, HSA model: `barN n (fun _ => true)` completes (`barN_amd_completes`: no cycle of
  happens-before, dependencies and barrier waits, `Par.ExecGraph.Completes`), so the machine's value
  theorem numbers it by an interleaving at every `n` (`barN_amd_interleaving`; examples at `n = 1`
  and `n = 3`; the numbering keeps the barrier waits too, at `n = 2`). Negative: `br_amd_control`'s
  run (GPUCoreTest/FragValue.lean) meets the HSA model and orders its conflicts, but does not
  complete (`br_not_completes`), and has no interleaving; it meets the premises of
  `Par.amd_par_value`, the statement of ce837a82 restored, which gives it a numbering along
  HSA-happens-before with `Frag.RunValues` (`br_par_value`).
* Copies: `copyG cv rf`, an asynchronous copy, a wait and a load of the copied location in one
  worker, has well-formed copy completion (`copy_wf`). With the wait covering the copy, the copy
  happens before the load, the graph has the laws at the load reading the copy
  (`copy_covered_laws`), and the publishing law makes the load read the copy at every reads-from
  with the laws (`copy_covered_reads`, positive); without the cover nothing happens after the copy,
  the load may read the initial value under the laws, and the graph is not race free
  (`copy_uncovered_stale`, negative). Audit 183 H2's counterexample, `syncCopyG rf`: a copy, a
  load of its location and a synchronization edge from the copy to the load, with no wait and no
  cover, has the laws at the load reading the copy and breaks `Par.ExecGraph.CopyWf` at every
  reads-from (`sync_copy_rejected`); since `CopyWf` is no law it is race free and
  `Par.ExecGraph.par_value` applies there (`sync_copy_value`). Issue order: `issueG`, a copy and
  then an independent compute in one worker, has a schedule, and every schedule numbers the copy
  first, though the copy happens before nothing (`issue_order`).
* Racing read-modify-writes: `incG n`, `n` racing increments of the location 0, each reading the
  one before it, has `Par.ExecGraph.RmwAtomic` at every scope (`inc_atomic`), so the last of `n + 1`
  is `n` reads-from steps deep and writes `n + 1` (`inc_ends`, examples at two and four
  increments), and at the values, with each increment writing what it reads plus one from 0, the
  last writes `n + 1` (`inc_value`, `Par.ExecGraph.inc_last` at `incG`; examples at two and four).
  Negative: `lostG`, two increments that both read the initial value, has the laws, is not race
  free, and has `RmwAtomic` at no order (`lost_not_atomic`); at the values, both write 1 of 2, and
  `RmwAtomic` holds at the scope relation that puts each increment in no other's scope
  (`lost_value`, audit 183 M1's negative control).
* `Par.ptx95_rmwAtomic` and `Par.amd_rmwAtomic` at a candidate (B341): `rmw2`
  (GPUCoreTest/PTX95.lean), two serial read-modify-writes of the bytes 0-3, which PTX95 allows and
  which is SC-consistent, so consistent with the HSA model; at each byte the later in coherence
  reads it from a write (`rmw2_atomic`).
-/

@[expose] public section

namespace GPUCore.Tests.ParTest

open PTX GPUCore.Par GPUCore.Frag GPUCore.Tests.BarrierStaged GPUCore.Tests.AMDContract
  GPUCore.Tests.SCContract

/-! ## The fenced barrier, `barN n src` -/

section BarN

variable {n : ℕ} {src : ℕ → Bool}

/-- **The conflicts of `barN n src`** (for every `n` and sources): a write `i < n` and the read
`i + (n + 5)` of its byte, either way round; the fences and barrier events access no byte, and two
writes or two reads of one byte are one event. -/
theorem barN_conflict {a b : (barN n src).E} {ℓ : ℕ} (h : (barN n src).Conflict a b ℓ) :
    ∃ i : Fin n, (a.val = i.val ∧ b.val = i.val + (n + 5)) ∨
      (b.val = i.val ∧ a.val = i.val + (n + 5)) := by
  obtain ⟨hne, ha, hb, hw⟩ := h
  obtain ⟨-, ea⟩ := (barN_byte a ℓ).1 ha
  obtain ⟨-, eb⟩ := (barN_byte b ℓ).1 hb
  have hw' : a.val < n ∨ b.val < n := hw.imp (barN_isWrite a).1 (barN_isWrite b).1
  have hne' : a.val ≠ b.val := fun h => hne (Fin.ext h)
  have ha' := a.isLt
  have hb' := b.isLt
  by_cases h1 : a.val < n ∧ b.val = a.val + (n + 5)
  · exact ⟨⟨a.val, h1.1⟩, .inl ⟨rfl, h1.2⟩⟩
  by_cases h2 : b.val < n ∧ a.val = b.val + (n + 5)
  · exact ⟨⟨b.val, h2.1⟩, .inr ⟨rfl, h2.2⟩⟩
  exfalso
  unfold barAddr at ea eb
  split_ifs at ea eb <;> omega

/-- Reads-from of `barN n src` joins distinct events (for every `n` and sources). -/
theorem barN_rfne {w r : (barN n src).E} {ℓ : ℕ} (h : (barN n src).rf w r ℓ) : w ≠ r := by
  obtain ⟨-, -, h2, -⟩ := barN_rf.1 h
  intro e
  subst e
  omega

/-- **The write `i` precedes the read `i + (n + 5)` in base causality order** (for every `n`,
sources, fence proxy reading and `i < n`): program order to the arrive `n + 1`, its barrier
synchronization with the wait `n + 3` (`barN_barSW`), and program order to the read. -/
theorem barN_base (fp : FenceProxy) (i : Fin n) :
    (barN n src).Base fp (⟨i.val, by omega⟩ : Fin (2 * n + 5)) ⟨i.val + (n + 5), by omega⟩ :=
  .tail (.tail (.single (Or.inl ⟨show i.val < n + 1 by omega, Or.inl (le_refl _)⟩))
    (Or.inr (Or.inr (Or.inl barN_barSW))))
    (Or.inl ⟨show n + 3 < i.val + (n + 5) by omega, Or.inr (show n + 2 ≤ n + 3 by omega)⟩)

/-- Every conflict of `barN n src` is ordered by HSA-happens-before (for every `n` and sources:
`barN_conflict`, `barN_hb`). -/
theorem barN_hsa_ordered {a b : (barN n src).E} {ℓ : ℕ} (h : (barN n src).Conflict a b ℓ) :
    (barN n src).HsaHB a b ∨ (barN n src).HsaHB b a := by
  obtain ⟨i, ⟨h1, h2⟩ | ⟨h1, h2⟩⟩ := barN_conflict h
  · have e1 : a = ⟨i.val, by clear h1 h2 h; omega⟩ := Fin.ext h1
    have e2 : b = ⟨i.val + (n + 5), by clear h1 h2 h e1; omega⟩ := Fin.ext h2
    subst e1 e2
    exact .inl (barN_hb i)
  · have e1 : b = ⟨i.val, by clear h1 h2 h; omega⟩ := Fin.ext h1
    have e2 : a = ⟨i.val + (n + 5), by clear h1 h2 h e1; omega⟩ := Fin.ext h2
    subst e1 e2
    exact .inr (barN_hb i)

/-- Every conflict of `barN n src` is ordered by base causality order (for every `n`, sources and
fence proxy reading: `barN_conflict`, `barN_base`). -/
theorem barN_base_ordered {fp : FenceProxy} {a b : (barN n src).E} {ℓ : ℕ}
    (h : (barN n src).Conflict a b ℓ) : (barN n src).Base fp a b ∨ (barN n src).Base fp b a := by
  obtain ⟨i, ⟨h1, h2⟩ | ⟨h1, h2⟩⟩ := barN_conflict h
  · have e1 : a = ⟨i.val, by clear h1 h2 h; omega⟩ := Fin.ext h1
    have e2 : b = ⟨i.val + (n + 5), by clear h1 h2 h e1; omega⟩ := Fin.ext h2
    subst e1 e2
    exact .inl (barN_base fp i)
  · have e1 : b = ⟨i.val, by clear h1 h2 h; omega⟩ := Fin.ext h1
    have e2 : a = ⟨i.val + (n + 5), by clear h1 h2 h e1; omega⟩ := Fin.ext h2
    subst e1 e2
    exact .inr (barN_base fp i)

end BarN

/-- **The HSA instance's litmus test, at every size**: `barN n` with every payload read from its
write is consistent with the HSA model (`barN_amd`) and its conflicts are HSA-happens-before
ordered, so its graph at the HSA model's edges has a sequential order (`amd_seq`). -/
theorem barN_amd_seq (n : ℕ) : ∃ m, ∃ e : (barN n fun _ => true).E ≃ Fin m,
    (candGraph (barN n fun _ => true) fun a b =>
      (barN n fun _ => true).HsaSSO a b ∨ (barN n fun _ => true).HsaBarSync a b).Seq e :=
  amd_seq (barN_amd fun _ _ => rfl) (fun _ _ _ => barN_rfne) fun _ _ _ => barN_hsa_ordered

/-- **The PTX95 instance's litmus test, at every size and option**: `barN n` with every payload
read from its write is allowed (`barN_allowed`), of one view and the generic proxy, base causality
order is irreflexive (`barN_base_lt`) and orders its conflicts, so its graph at PTX95's edges has a
sequential order (`ptx95_seq`). -/
theorem barN_ptx95_seq (o : PTXOptions) (n : ℕ) : ∃ m, ∃ e : (barN n fun _ => true).E ≃ Fin m,
    (candGraph (barN n fun _ => true) ((barN n fun _ => true).SW o.fenceProxy)).Seq e :=
  ptx95_seq (barN_allowed o fun _ _ => rfl) (fun _ _ => rfl) (fun _ => Or.inl rfl)
    (fun _ _ _ => barN_rfne) (fun _ h => lt_irrefl _ (barN_base_lt h))
    fun _ _ _ => barN_base_ordered

/-- `barN_amd_seq` at one payload byte (seven events). -/
example : ∃ m, ∃ e : (barN 1 fun _ => true).E ≃ Fin m,
    (candGraph (barN 1 fun _ => true) fun a b =>
      (barN 1 fun _ => true).HsaSSO a b ∨ (barN 1 fun _ => true).HsaBarSync a b).Seq e :=
  barN_amd_seq 1

/-- `barN_amd_seq` at three payload bytes (eleven events). -/
example : ∃ m, ∃ e : (barN 3 fun _ => true).E ≃ Fin m,
    (candGraph (barN 3 fun _ => true) fun a b =>
      (barN 3 fun _ => true).HsaSSO a b ∨ (barN 3 fun _ => true).HsaBarSync a b).Seq e :=
  barN_amd_seq 3

/-- `barN_ptx95_seq` at one and at three payload bytes. -/
example (o : PTXOptions) :
    (∃ m, ∃ e : (barN 1 fun _ => true).E ≃ Fin m,
      (candGraph (barN 1 fun _ => true) ((barN 1 fun _ => true).SW o.fenceProxy)).Seq e) ∧
    ∃ m, ∃ e : (barN 3 fun _ => true).E ≃ Fin m,
      (candGraph (barN 3 fun _ => true) ((barN 3 fun _ => true).SW o.fenceProxy)).Seq e :=
  ⟨barN_ptx95_seq o 1, barN_ptx95_seq o 3⟩

/-! ## Completion and interleavings: the HSA model at `barN n src` -/

/-- **`barN n src` completes at the HSA model's edges** (for every `n` and sources;
`Par.ExecGraph.Completes`): HSA-happens-before (`barN_hb_lt`) and the barrier waits
(`barN_needs_lt`) increase the index of the event, and `barN` has no dependencies. -/
theorem barN_amd_completes {n : ℕ} {src : ℕ → Bool} :
    (candGraph (barN n src) fun a b =>
      (barN n src).HsaSSO a b ∨ (barN n src).HsaBarSync a b).Completes := by
  have key : ∀ a b, Relation.TransGen
      (fun a b => (barN n src).HsaHB a b ∨ (barN n src).BarNeeds a b) a b → a.val < b.val :=
    fun a b h => by
      induction h with
      | single h => exact h.elim barN_hb_lt barN_needs_lt
      | tail _ h ih => exact ih.trans (h.elim barN_hb_lt barN_needs_lt)
  exact completes_of (hb := (barN n src).HsaHB) (fun _ _ h => .single (.inl h))
    (fun _ _ h => .single (.inr h)) (fun _ _ h => h.elim False.elim False.elim)
    fun a h => lt_irrefl _ (key a a h)

/-- **The HSA instance's interleaving, at every size**: `barN n` with every payload read from its
write (thread 1 reads the `n` bytes thread 0 writes before the fenced barrier) is numbered by an
interleaving (`Frag.IsInterleaving`): the machine's value theorem at a candidate (`cand_par`), the
laws `amd_laws`, completion `barN_amd_completes`. -/
theorem barN_amd_interleaving (n : ℕ) : ∃ (tr : Interleaving)
    (e : (barN n fun _ => true).E ≃ Fin tr.n), IsInterleaving (barN n fun _ => true) tr e :=
  (cand_par (s := fun a b => (barN n fun _ => true).HsaSSO a b ∨
      (barN n fun _ => true).HsaBarSync a b)
    (amd_laws (barN_amd fun _ _ => rfl)) barN_wf (fun _ _ _ => barN_rfne) barN_amd_completes
    fun _ _ _ => barN_hsa_ordered).imp fun _ h => h.imp fun _ h => h.1

/-- `cand_par` at `barN 2 fun _ => true` (nine events): the interleaving's numbering keeps
HSA-happens-before and the barrier waits (`Cand.BarNeeds`) too. -/
example : ∃ (tr : Interleaving) (e : (barN 2 fun _ => true).E ≃ Fin tr.n),
    IsInterleaving (barN 2 fun _ => true) tr e ∧
      (∀ a b, (barN 2 fun _ => true).HsaHB a b → e a < e b) ∧
      ∀ a b, (barN 2 fun _ => true).BarNeeds a b → e a < e b :=
  (cand_par (s := fun a b => (barN 2 fun _ => true).HsaSSO a b ∨
      (barN 2 fun _ => true).HsaBarSync a b)
    (amd_laws (barN_amd fun _ _ => rfl)) barN_wf (fun _ _ _ => barN_rfne) barN_amd_completes
    fun _ _ _ => barN_hsa_ordered).imp fun _ h => h.imp fun _ h => ⟨h.1, h.2.1, h.2.2.2⟩

/-- `barN_amd_interleaving` at one payload byte (seven events) and at three (eleven). -/
example : (∃ (tr : Interleaving) (e : (barN 1 fun _ => true).E ≃ Fin tr.n),
      IsInterleaving (barN 1 fun _ => true) tr e) ∧
    ∃ (tr : Interleaving) (e : (barN 3 fun _ => true).E ≃ Fin tr.n),
      IsInterleaving (barN 3 fun _ => true) tr e :=
  ⟨barN_amd_interleaving 1, barN_amd_interleaving 3⟩

/-- **The HSA model's completion premise fails at `br_amd_control`'s run** (one example, `brP` at
`lbL`, GPUCoreTest/FragValue.lean): the run's candidate is consistent with the HSA model and its
conflicts are HSA-happens-before ordered, so `Par.amd_par_value`'s other premises hold, but a cycle
of HSA-happens-before and the barrier waits runs through its load (`br_amd_control`), so its graph
does not complete (`not_completes_of`); it has no interleaving. -/
theorem br_not_completes : ∃ (R : Run Frag.ValueTest.brP Frag.Test.lbL) (sc : R.1.E → R.1.E → Prop),
    (R.cand sc).AMDConsistent ∧
      (∀ a b ℓ, (R.cand sc).Conflict a b ℓ → (R.cand sc).HsaHB a b ∨ (R.cand sc).HsaHB b a) ∧
      ¬ (candGraph (R.cand sc) fun a b =>
        (R.cand sc).HsaSSO a b ∨ (R.cand sc).HsaBarSync a b).Completes ∧
      ¬ ∃ (tr : Interleaving) (e : R.1.E ≃ Fin tr.n), IsInterleaving (R.cand sc) tr e := by
  obtain ⟨R, sc, ld, -, -, -, hX, hrace, -, -, -, -, -, -, -, hcyc, hni, -⟩ :=
    Frag.ValueTest.br_amd_control
  exact ⟨R, sc, hX, hrace, not_completes_of hcyc, hni⟩

/-- **The restored `Par.amd_par_value` applies at `br_amd_control`'s run** (one
example, `brP` at `lbL`): the run's candidate meets `amd_par_value`'s premises (it is consistent
with the HSA model and its conflicts are HSA-happens-before ordered), so some numbering keeps
HSA-happens-before and its reads return the bytes of that sequential order (`Frag.RunValues`),
while its graph does not complete and it has no interleaving (`br_not_completes`): the
ce837a82 statement concludes less than `Par.amd_il`, and needs no completion premise. -/
theorem br_par_value : ∃ (R : Run Frag.ValueTest.brP Frag.Test.lbL) (sc : R.1.E → R.1.E → Prop),
    ¬ (candGraph (R.cand sc) fun a b =>
      (R.cand sc).HsaSSO a b ∨ (R.cand sc).HsaBarSync a b).Completes ∧
      (∃ (tr : Interleaving) (e : R.1.E ≃ Fin tr.n), (∀ a, tr.lab (e a) = (R.cand sc).lab a) ∧
        (∀ a b, (R.cand sc).HsaHB a b → e a < e b) ∧ RunValues R tr e) ∧
      ¬ ∃ (tr : Interleaving) (e : R.1.E ≃ Fin tr.n), IsInterleaving (R.cand sc) tr e := by
  obtain ⟨R, sc, hX, hrace, hnc, hni⟩ := br_not_completes
  exact ⟨R, sc, hnc, amd_par_value R sc hX hrace, hni⟩

/-! ## SC: every trace -/

/-- **The SC instance's litmus test, at every trace**: the candidate of every trace of
GPUCore/SC.lean, under every thread map and byte map, is SC-consistent
(`Trace.toInterleaving_sc`), so its graph at SC's edges has a sequential order (`sc_seq`). -/
theorem trace_sc_seq {A Lc : Type} (tr : Trace A Lc) (th : A → ℕ × ℕ × ℕ × ℕ) (ad : Lc → ℕ) :
    ∃ m, ∃ e : (tr.toInterleaving th ad).toCand.E ≃ Fin m,
      (candGraph (tr.toInterleaving th ad).toCand fun a b =>
        (tr.toInterleaving th ad).toCand.Com a b ∨ (tr.toInterleaving th ad).toCand.BarSW a b ∨
          (tr.toInterleaving th ad).toCand.sc a b).Seq e :=
  sc_seq (Trace.toInterleaving_sc tr th ad)

/-- `sc_seq` at `mp3`'s candidate (three events: a write, and a read of it) and at `twoW` (two
writes of distinct bytes). -/
example : (∃ m, ∃ e : (mp3.toInterleaving thOf id).toCand.E ≃ Fin m,
      (candGraph (mp3.toInterleaving thOf id).toCand fun a b =>
        (mp3.toInterleaving thOf id).toCand.Com a b ∨
          (mp3.toInterleaving thOf id).toCand.BarSW a b ∨
          (mp3.toInterleaving thOf id).toCand.sc a b).Seq e) ∧
    ∃ m, ∃ e : twoW.E ≃ Fin m,
      (candGraph twoW fun a b => twoW.Com a b ∨ twoW.BarSW a b ∨ twoW.sc a b).Seq e :=
  have : Finite twoW.E := inferInstanceAs (Finite (Fin 2))
  ⟨trace_sc_seq mp3 thOf id, sc_seq twoW_sc⟩

/-! ## Negative controls -/

/-- Reads-from of `mpNg s n src fl` joins distinct events. -/
theorem mpNg_rfne {s : Scope} {n : ℕ} {src : ℕ → Bool} {fl : Bool} {w r : (mpNg s n src fl).E}
    {ℓ : ℕ} (h : (mpNg s n src fl).rf w r ℓ) : w ≠ r := by
  intro e
  subst e
  rcases mpNg_rf.1 h with ⟨-, h1, h2, -⟩ | ⟨-, -, h2, -⟩ <;> omega

/-- The stale payload read of `mpNg s n src fl` reads its byte from no write. -/
theorem mpNg_init {s : Scope} {n : ℕ} {src : ℕ → Bool} {fl : Bool} {i : Fin n}
    (hi : src i.val = false) :
    ((mpNg s n src fl).lab ⟨i.val + (n + 2), by omega⟩).IsRead ∧
      ((mpNg s n src fl).lab ⟨i.val + (n + 2), by omega⟩).Byte i.val ∧
      ∀ w, ¬ (mpNg s n src fl).rf w ⟨i.val + (n + 2), by omega⟩ i.val := by
  have hn : ∀ w, ¬ (mpNg s n src fl).rf w ⟨i.val + (n + 2), by omega⟩ i.val := fun w h => by
    rcases mpNg_rf.1 h with ⟨-, -, h2, -⟩ | ⟨h1, -, h2, -⟩
    · have h2' : i.val + (n + 2) = n + 1 := h2
      omega
    · have h2' : i.val + (n + 2) = w.val + (n + 2) := h2
      have e : w.val = i.val := by omega
      rw [e, hi] at h1
      exact Bool.false_ne_true h1
  rcases (mpNg_readsBefore (s := s) (fl := fl) hi).2.2 with ⟨w, h, -⟩ | h
  · exact absurd h (hn w)
  · exact h

/-- **The HSA instance's negative control** (every scope `s`, `n`, payload sources `src` and byte
`i < n` with `src i` false): `mpNg s n src false`, whose flag read reads the initial value, is
consistent with the HSA model with a stale payload read (`mpNg_false_stale`); at the HSA model's
edges its graph has the laws (`amd_laws`), and with no synchronization edge from the payload write
to the read it is not race free (`not_raceFree_of_init`). -/
theorem mpNg_amd_control (s : Scope) (n : ℕ) (src : ℕ → Bool) (i : Fin n) (hi : src i.val = false) :
    (candGraph (mpNg s n src false) fun a b =>
        (mpNg s n src false).HsaSSO a b ∨ (mpNg s n src false).HsaBarSync a b).Laws ∧
      ¬ (candGraph (mpNg s n src false) fun a b =>
        (mpNg s n src false).HsaSSO a b ∨ (mpNg s n src false).HsaBarSync a b).RaceFree ∧
      (mpNg s n src false).ReadsBefore ⟨i.val + (n + 2), by omega⟩ ⟨i.val, by omega⟩ i.val := by
  have hL := laws_of_valueLaws
    (s := fun a b => (mpNg s n src false).HsaSSO a b ∨ (mpNg s n src false).HsaBarSync a b)
    (amd_laws (mpNg_false_amd s n src)) mpNg_wf fun _ _ _ => mpNg_rfne
  have hrb := mpNg_readsBefore (s := s) (fl := false) hi
  obtain ⟨hR, hB, hn⟩ := mpNg_init (s := s) (fl := false) hi
  exact ⟨hL, ExecGraph.not_raceFree_of_init hL.publishes ⟨hrb.1, hrb.2.1⟩ ⟨hR, hB⟩ hn
    (fun h => by have := congrArg Fin.val h; simp at this)
    fun h => (mpNg_false_race_at s n src i).2.2.1 (candGraph_hb.1 h), hrb⟩

/-- **The PTX95 instance's negative control** (every option, scope `s`, `n`, payload sources `src`
and byte `i < n` with `src i` false): `mpNg s n src false` is allowed by PTX95 with a stale payload
read (`mpNg_false_stale`); at PTX95's edges its graph has the laws (`ptx95_laws`), and with no
synchronizes-with edge from the payload write to the read it is not race free
(`not_raceFree_of_init`; base causality order goes forwards, `mpNg_base_lt`). -/
theorem mpNg_ptx95_control (o : PTXOptions) (s : Scope) (n : ℕ) (src : ℕ → Bool) (i : Fin n)
    (hi : src i.val = false) :
    (candGraph (mpNg s n src false) ((mpNg s n src false).SW o.fenceProxy)).Laws ∧
      ¬ (candGraph (mpNg s n src false) ((mpNg s n src false).SW o.fenceProxy)).RaceFree ∧
      (mpNg s n src false).ReadsBefore ⟨i.val + (n + 2), by omega⟩ ⟨i.val, by omega⟩ i.val := by
  have hL := laws_of_valueLaws (s := (mpNg s n src false).SW o.fenceProxy)
    (ptx95_laws (mpNg_false_allowed o s n src) (fun _ _ => rfl) fun _ => Or.inl rfl) mpNg_wf
    fun _ _ _ => mpNg_rfne
  have hrb := mpNg_readsBefore (s := s) (fl := false) hi
  obtain ⟨hR, hB, hn⟩ := mpNg_init (s := s) (fl := false) hi
  exact ⟨hL, ExecGraph.not_raceFree_of_init hL.publishes ⟨hrb.1, hrb.2.1⟩ ⟨hR, hB⟩ hn
    (fun h => by have := congrArg Fin.val h; simp at this)
    (fun h => by have := mpNg_base_lt (candGraph_hb.1 h); simp at this), hrb⟩

/-- `mpNg_amd_control` and `mpNg_ptx95_control` at one payload byte and at two, with the byte 0
stale. -/
example (o : PTXOptions) (s : Scope) :
    ¬ (candGraph (mpNg s 1 (fun _ => false) false) fun a b =>
        (mpNg s 1 (fun _ => false) false).HsaSSO a b ∨
          (mpNg s 1 (fun _ => false) false).HsaBarSync a b).RaceFree ∧
      ¬ (candGraph (mpNg s 2 (fun _ => false) false)
        ((mpNg s 2 (fun _ => false) false).SW o.fenceProxy)).RaceFree :=
  ⟨(mpNg_amd_control s 1 _ 0 rfl).2.1, (mpNg_ptx95_control o s 2 _ 0 rfl).2.1⟩

/-- The load 4 of `barMpNoFence` reads the byte 0 from no write. -/
theorem barMpNoFence_init :
    (barMpNoFence.lab (4 : Fin 5)).IsRead ∧ (barMpNoFence.lab (4 : Fin 5)).Byte 0 ∧
      ∀ w, ¬ barMpNoFence.rf w (4 : Fin 5) 0 := by
  rcases barMpNoFence_stale.2.2 with ⟨_, h, -⟩ | h
  · exact h.elim
  · exact h

/-- **The missing edge, at the HSA model's edges** (`barMpNoFence`, a CTA barrier without fences):
the HSA model allows its stale load (`barMpNoFence_amd_stale`), its graph has the laws, and, the
barrier giving no edge, it is not race free. -/
theorem barMpNoFence_amd_control :
    (candGraph barMpNoFence fun a b => barMpNoFence.HsaSSO a b ∨ barMpNoFence.HsaBarSync a b).Laws ∧
      ¬ (candGraph barMpNoFence fun a b =>
        barMpNoFence.HsaSSO a b ∨ barMpNoFence.HsaBarSync a b).RaceFree := by
  have hL := laws_of_valueLaws
    (s := fun a b => barMpNoFence.HsaSSO a b ∨ barMpNoFence.HsaBarSync a b)
    (amd_laws barMpNoFence_amd_stale.1) barMpNoFence_wf fun _ _ _ h => h.elim
  obtain ⟨hR, hB, hn⟩ := barMpNoFence_init
  exact ⟨hL, ExecGraph.not_raceFree_of_init (w := (0 : Fin 5)) hL.publishes
    ⟨barMpNoFence_stale.1, barMpNoFence_stale.2.1⟩ ⟨hR, hB⟩ hn (by decide : (0 : Fin 5) ≠ 4)
    fun h => (by decide : ¬ barMpNoFence.po 4 0) (barMpNoFence_hb (candGraph_hb.1 h))⟩

/-- **The SC instance's negative control** (`barMpNoFence`): at SC's edges the barrier's arrive 1
synchronizes with the wait 3 (`Cand.BarSW`), so the store 0 happens before the load 4, which reads
from no write: the publishing law fails. -/
theorem barMpNoFence_sc_publishes :
    ¬ (candGraph barMpNoFence fun a b =>
      barMpNoFence.Com a b ∨ barMpNoFence.BarSW a b ∨ barMpNoFence.sc a b).Publishes := by
  intro h
  have hs : barMpNoFence.BarSW (1 : Fin 5) (3 : Fin 5) := by
    unfold Cand.BarSW Label.SameCta Label.SameCluster; decide
  obtain ⟨hR, hB, hn⟩ := barMpNoFence_init
  have hb : (candGraph barMpNoFence fun a b =>
      barMpNoFence.Com a b ∨ barMpNoFence.BarSW a b ∨ barMpNoFence.sc a b).Hb
      (0 : Fin 5) (4 : Fin 5) :=
    candGraph_hb.2 (.tail (.tail (.single (Or.inl (Or.inl ⟨rfl, rfl⟩)))
      (Or.inr (Or.inr (Or.inl hs)))) (Or.inl (Or.inr (Or.inr (Or.inr ⟨rfl, rfl⟩)))))
  obtain ⟨w₀, h₀⟩ := (h (0 : Fin 5) (4 : Fin 5) (0 : ℕ) hb
    ⟨barMpNoFence_stale.1, barMpNoFence_stale.2.1⟩ ⟨hR, hB⟩).1
  exact hn w₀ h₀

/-- **SC refuses `barMpNoFence`**: an SC-consistent candidate has the laws at SC's edges
(`sc_valueLaws`, `laws_of_valueLaws`), and `barMpNoFence`'s graph there breaks the publishing law
(`barMpNoFence_sc_publishes`). -/
theorem barMpNoFence_not_sc : ¬ barMpNoFence.SCConsistent := fun hX =>
  barMpNoFence_sc_publishes (laws_of_valueLaws
    (s := fun a b => barMpNoFence.Com a b ∨ barMpNoFence.BarSW a b ∨ barMpNoFence.sc a b)
    (sc_valueLaws hX) hX.1 fun _ _ _ => sc_rf_ne hX).publishes


/-! ## Copy completion: a wait that covers a copy publishes it -/

/-- The machine of the copy tests: workers, memory spaces and locations are numbers. -/
abbrev natArch : Arch := ⟨ℕ, ℕ, ℕ⟩

/-- **A copy, a wait and a load** (`cv`: whether the wait covers the copy; `rf`: reads-from): one
worker runs the asynchronous copy 0, which writes the location 0, the wait 1 and the load 2, which
reads the location 0, in program order (index order); no synchronization edges, dependencies or
waiting; the wait covers the copy when `cv`. -/
abbrev copyG (cv : Bool) (rf : Fin 3 → Fin 3 → ℕ → Prop) : ExecGraph natArch where
  E := Fin 3
  worker _ := (0 : ℕ)
  op i := match i.val with
    | 0 => .copy
    | 1 => .wait
    | _ => .load
  space _ := (0 : ℕ)
  rd i ℓ := i.val = 2 ∧ ℓ = 0
  wr i ℓ := i.val = 0 ∧ ℓ = 0
  rf := rf
  po a b := a.val < b.val
  sync _ _ := False
  dep _ _ := False
  waitsFor _ _ := False
  cover c t := cv = true ∧ c.val = 0 ∧ t.val = 1

/-- Copy completion is well formed in `copyG cv rf` (for every `cv` and reads-from;
`Par.ExecGraph.CopyWf`): the one cover goes from the copy 0 to the wait 1, and there are no
synchronization edges. -/
theorem copy_wf (cv : Bool) (rf : Fin 3 → Fin 3 → ℕ → Prop) : (copyG cv rf).CopyWf :=
  ⟨fun c t ⟨_, hc, ht⟩ => by
    obtain rfl : c = 0 := Fin.ext hc
    obtain rfl : t = 1 := Fin.ext ht
    exact ⟨rfl, rfl⟩, fun _ _ h => h.elim⟩

/-- Happens-before of `copyG cv rf` increases the index (for every `cv`, reads-from and pair):
program order and the cover do. -/
theorem copy_hb_lt {cv : Bool} {rf : Fin 3 → Fin 3 → ℕ → Prop} {a b : Fin 3}
    (h : (copyG cv rf).Hb a b) : a.val < b.val := by
  have step : ∀ a b : Fin 3, (copyG cv rf).HbStep a b → a.val < b.val := by
    rintro a b (⟨h, -⟩ | h | ⟨-, h1, h2⟩)
    · exact h
    · exact h.elim
    · omega
  have h' : Relation.TransGen (copyG cv rf).HbStep a b := h
  clear h
  induction h' with
  | single hs => exact step _ _ hs
  | tail _ hs ih => exact ih.trans (step _ _ hs)

/-- **A covering wait publishes the copy** (positive; for every reads-from with the laws): in
`copyG true rf` the copy happens before the load (the cover, then program order out of the wait),
so the publishing law makes the load read the location 0 from the copy, its one write. -/
theorem copy_covered_reads {rf : Fin 3 → Fin 3 → ℕ → Prop} (h : (copyG true rf).Laws) :
    rf 0 2 0 := by
  have hb : (copyG true rf).Hb 0 2 :=
    .tail (b := 1) (.single (.inr (.inr ⟨rfl, rfl, rfl⟩)))
      (.inl ⟨(by decide : (1 : ℕ) < 2), (by decide : Op.wait ≠ Op.copy)⟩)
  obtain ⟨w, hw⟩ := (h.publishes 0 2 0 hb ⟨rfl, rfl⟩ ⟨rfl, rfl⟩).1
  obtain rfl : w = 0 := Fin.ext (h.rfWf w 2 0 hw).1.1
  exact hw

/-- **A covering wait publishes, at reads-from with the laws** (positive; one example): with the
load 2 reading the location 0 from the copy 0, `copyG true` has the laws, so `copy_covered_reads`
is not vacuous; the copy happens before the load only through the wait 1 that covers it
(`Par.ExecGraph.hb_of_copy`). -/
theorem copy_covered_laws :
    (copyG true fun w r ℓ => w.val = 0 ∧ r.val = 2 ∧ ℓ = 0).Laws ∧
      ∀ b, (copyG true fun w r ℓ => w.val = 0 ∧ r.val = 2 ∧ ℓ = 0).Hb 0 b →
        ∃ t, (copyG true fun w r ℓ => w.val = 0 ∧ r.val = 2 ∧ ℓ = 0).cover 0 t ∧
          (copyG true fun w r ℓ => w.val = 0 ∧ r.val = 2 ∧ ℓ = 0).op t = .wait ∧
          (t = b ∨ (copyG true fun w r ℓ => w.val = 0 ∧ r.val = 2 ∧ ℓ = 0).Hb t b) := by
  refine ⟨⟨fun w r ℓ ⟨h1, h2, h3⟩ => ⟨⟨h1, h3⟩, ⟨h2, h3⟩, fun e => by subst e; omega⟩,
    fun w r ℓ h hw hr => ⟨⟨0, rfl, hr.1, hr.2⟩, fun w₀ h₀ hb => ?_⟩,
    fun w r ℓ h hb => ?_⟩, fun b h => ExecGraph.hb_of_copy (copy_wf true _) rfl h⟩
  · have h1 := copy_hb_lt hb
    have h2 := h₀.1
    have h3 := hw.1
    omega
  · have h1 := copy_hb_lt hb
    have h2 := h.1
    have h3 := h.2.1
    omega

/-- **A wait that does not cover the copy does not publish it** (negative): in `copyG false`, with
the load reading the initial value, no event happens after the copy (program order out of a copy
is no step of happens-before), so the laws hold; the copy and the load race
(`not_raceFree_of_init`). With the cover (`copy_covered_reads`) the same reads-from breaks the
laws. -/
theorem copy_uncovered_stale :
    (copyG false fun _ _ _ => False).Laws ∧ ¬ (copyG false fun _ _ _ => False).RaceFree ∧
      ¬ (copyG true fun _ _ _ => False).Laws := by
  have hno : ∀ b, ¬ (copyG false fun _ _ _ => False).Hb 0 b := fun b h => by
    obtain ⟨c, hc, -⟩ := Relation.TransGen.head'_iff.1 h
    rcases hc with ⟨-, hne⟩ | hc | ⟨hc, -⟩
    · exact hne rfl
    · exact hc
    · exact Bool.false_ne_true hc
  have hL : (copyG false fun _ _ _ => False).Laws :=
    ⟨fun _ _ _ h => h.elim, fun w r ℓ h hw _ => by
      obtain rfl : w = 0 := Fin.ext hw.1
      exact absurd h (hno r), fun _ _ _ h => h.elim⟩
  exact ⟨hL, (copyG false fun _ _ _ => False).not_raceFree_of_init (w := 0) (r := 2) (ℓ := 0)
    hL.publishes
    ⟨rfl, rfl⟩ ⟨rfl, rfl⟩
    (fun _ h => h) (by decide) fun h => absurd (copy_hb_lt h) (by decide),
    fun h => copy_covered_reads h⟩

/-- **Audit 183 H2's counterexample** (`rf`: reads-from): the asynchronous copy 0, which writes
the location 0, and the load 1, which reads it, with a synchronization edge from the copy to the
load and no wait, cover, program order, dependencies or waiting. -/
abbrev syncCopyG (rf : Fin 2 → Fin 2 → ℕ → Prop) : ExecGraph natArch where
  E := Fin 2
  worker _ := (0 : ℕ)
  op i := match i.val with
    | 0 => .copy
    | _ => .load
  space _ := (0 : ℕ)
  rd i ℓ := i.val = 1 ∧ ℓ = 0
  wr i ℓ := i.val = 0 ∧ ℓ = 0
  rf := rf
  po _ _ := False
  sync a b := a.val = 0 ∧ b.val = 1
  dep _ _ := False
  waitsFor _ _ := False
  cover _ _ := False

/-- Happens-before of `syncCopyG rf` is the one edge from the copy 0 to the load 1 (for every
reads-from and pair). -/
theorem syncCopy_hb {rf : Fin 2 → Fin 2 → ℕ → Prop} {a b : Fin 2} (h : (syncCopyG rf).Hb a b) :
    a.val = 0 ∧ b.val = 1 := by
  have step : ∀ a b : Fin 2, (syncCopyG rf).HbStep a b → a.val = 0 ∧ b.val = 1 := by
    rintro a b (⟨h, -⟩ | h | h)
    · exact h.elim
    · exact h
    · exact h.elim
  have h' : Relation.TransGen (syncCopyG rf).HbStep a b := h
  clear h
  induction h' with
  | single hs => exact step _ _ hs
  | tail _ hs ih =>
    have h1 := (step _ _ hs).1
    have h2 := ih.2
    omega

/-- **A synchronization edge out of a copy is rejected** (negative): at every
reads-from, `syncCopyG` breaks copy completion (`Par.ExecGraph.CopyWf`), since its synchronization
edge leaves a copy; with the load reading the copy it has the laws (`Par.ExecGraph.Laws`:
reads-from well formed, the publishing law and no read from the future), so the edge publishes the
copy with no wait at every result whose premises are the laws, and only the copy results, which
take `CopyWf` (`Par.ExecGraph.hb_of_copy`), exclude it (`sync_copy_value`). -/
theorem sync_copy_rejected : (∀ rf, ¬ (syncCopyG rf).CopyWf) ∧
    (syncCopyG fun w r ℓ => w.val = 0 ∧ r.val = 1 ∧ ℓ = 0).Laws := by
  refine ⟨fun _ h => h.2 0 1 ⟨rfl, rfl⟩ rfl,
    ⟨fun w r ℓ ⟨h1, h2, h3⟩ => ⟨⟨h1, h3⟩, ⟨h2, h3⟩, fun e => by subst e; omega⟩,
    fun w r ℓ h hw hr => ⟨⟨0, rfl, (syncCopy_hb h).2, hr.2⟩, fun w₀ h₀ hb => ?_⟩,
    fun w r ℓ h hb => ?_⟩⟩
  · have h1 := (syncCopy_hb hb).2
    have h2 := hw.1
    omega
  · have h1 := (syncCopy_hb hb).1
    have h2 := h.2.1
    omega

/-- **The value theorem applies at audit 183 H2's graph** (positive, one example,
for every value type): with the load 1 reading the copy 0, `syncCopyG` has the laws
(`sync_copy_rejected`) and is race free (its one conflict, the copy and the load, is ordered by the
synchronization edge), so `Par.ExecGraph.par_value` applies, at the numbering of `Fin 2` by
itself: at all values with the load returning the value of the write it reads from, the load
returns the value the sequential order gives it. Copy completion, which the graph breaks, is no
premise of it. -/
theorem sync_copy_value :
    (syncCopyG fun w r ℓ => w.val = 0 ∧ r.val = 1 ∧ ℓ = 0).RaceFree ∧
      ∀ {V : Type} (rv wv : Fin 2 → ℕ → V) (init : ℕ → V),
        (∀ w r ℓ, (w.val = 0 ∧ r.val = 1 ∧ ℓ = 0) → rv r ℓ = wv w ℓ) →
        rv 1 0 = (syncCopyG fun w r ℓ => w.val = 0 ∧ r.val = 1 ∧ ℓ = 0).seqVal
          (Equiv.refl (Fin 2)) wv init 1 0 := by
  have h01 : (syncCopyG fun w r ℓ => w.val = 0 ∧ r.val = 1 ∧ ℓ = 0).Hb 0 1 :=
    .single (.inr (.inl ⟨rfl, rfl⟩))
  have key : ∀ a : Fin 2, a = 0 ∨ a = 1 := by decide
  have hR : (syncCopyG fun w r ℓ => w.val = 0 ∧ r.val = 1 ∧ ℓ = 0).RaceFree := by
    rintro a b ℓ ⟨hne, -, -, -⟩
    rcases key a with rfl | rfl <;> rcases key b with rfl | rfl
    · exact absurd rfl hne
    · exact .inl h01
    · exact .inr h01
    · exact absurd rfl hne
  refine ⟨hR, fun rv wv init hv => ExecGraph.par_value sync_copy_rejected.2 hR
    (Equiv.refl (Fin 2)) (fun a b h => ?_) rv wv init hv
    (fun r ℓ hr hn => (hn 0 ⟨rfl, hr⟩).elim) 1 0 ⟨rfl, rfl⟩⟩
  have h1 := (syncCopy_hb h).1
  have h2 := (syncCopy_hb h).2
  show a.val < b.val
  omega

/-- **A copy and then an independent compute** (one worker): the asynchronous copy 0, which
writes the location 0, and the compute 1, in program order; no reads, reads-from,
synchronization edges, dependencies, waiting or cover. -/
abbrev issueG : ExecGraph natArch where
  E := Fin 2
  worker _ := (0 : ℕ)
  op i := match i.val with
    | 0 => .copy
    | _ => .compute
  space _ := (0 : ℕ)
  rd _ _ := False
  wr i ℓ := i.val = 0 ∧ ℓ = 0
  rf _ _ _ := False
  po a b := a.val < b.val
  sync _ _ := False
  dep _ _ := False
  waitsFor _ _ := False
  cover _ _ := False

/-- **A schedule issues a copy in program order** (positive, one example):
`issueG` has the laws, is race free and completes, so it has a schedule
(`ExecGraph.exists_sched`); every schedule numbers the copy before the compute
(`Par.ExecGraph.SchedStep` holds program order out of a copy), though the copy happens before
nothing (program order out of a copy is no step of happens-before). -/
theorem issue_order : ¬ issueG.Hb 0 1 ∧
    (∀ n (e : issueG.E ≃ Fin n), issueG.Schedule e → e 0 < e 1) ∧
    ∃ n, ∃ e : issueG.E ≃ Fin n, issueG.Schedule e := by
  have hno : ∀ a b, ¬ issueG.Hb a b := fun a b h => by
    obtain ⟨c, hc, -⟩ := Relation.TransGen.head'_iff.1 h
    rcases hc with ⟨hpo, hne⟩ | hc | hc
    · have h1 : a.val < c.val := hpo
      have h2 := c.isLt
      obtain rfl : a = 0 := Fin.ext (by omega)
      exact hne rfl
    · exact hc
    · exact hc
  have hstep : ∀ a b, issueG.SchedStep a b → a.val < b.val := by
    rintro a b (h | h | h | h | h)
    · exact h
    all_goals exact False.elim h
  have key : ∀ a b, Relation.TransGen issueG.SchedStep a b → a.val < b.val := fun a b h => by
    induction h with
    | single h => exact hstep _ _ h
    | tail _ h ih => exact ih.trans (hstep _ _ h)
  have hL : issueG.Laws := ⟨fun _ _ _ h => h.elim, fun _ _ _ h => absurd h (hno _ _),
    fun _ _ _ h => h.elim⟩
  have hR : issueG.RaceFree := fun a b ℓ ⟨hne, ha, hb, _⟩ => by
    rcases ha with ha | ha
    · exact ha.elim
    rcases hb with hb | hb
    · exact hb.elim
    exact absurd (Fin.ext (ha.1.trans hb.1.symm)) hne
  have : Finite issueG.E := inferInstanceAs (Finite (Fin 2))
  exact ⟨hno 0 1, fun _ _ hS => hS.2 0 1 (.inl (by decide : (0 : ℕ) < 1)),
    ExecGraph.exists_sched hL hR fun a h => lt_irrefl _ (key a a h)⟩

/-! ## Atomicity of racing read-modify-writes: `n` increments end at `n` -/

/-- **`n` racing increments** (`n` workers, one read-modify-write of the location 0 each, no
program order or synchronization): the increment `i + 1` reads the location 0 from the increment
`i`, the increment 0 from no write. -/
abbrev incG (n : ℕ) : ExecGraph natArch where
  E := Fin n
  worker i := i.val
  op _ := .rmw
  space _ := (0 : ℕ)
  rd _ ℓ := ℓ = 0
  wr _ ℓ := ℓ = 0
  rf w r ℓ := ℓ = 0 ∧ w.val + 1 = r.val
  po _ _ := False
  sync _ _ := False
  dep _ _ := False
  waitsFor _ _ := False
  cover _ _ := False

/-- `incG n` has `RmwAtomic` at every scope relation, with the index order as the order (for every
`n`). -/
theorem inc_atomic (n : ℕ) (inScope : Fin n → Fin n → Prop) :
    (incG n).RmwAtomic inScope 0 fun a b => a.val < b.val := by
  intro v u _ _ _ _ _ hne
  have hne' : v.val ≠ u.val := fun h => hne (Fin.ext h)
  refine ⟨Nat.lt_or_gt_of_ne hne', fun h => ?_⟩
  have h' : v.val < u.val := h
  have hu := u.isLt
  refine ⟨⟨⟨u.val - 1, by omega⟩, rfl, show u.val - 1 + 1 = u.val by omega⟩, ?_, ?_⟩
  · rintro w ⟨-, hw⟩ (hwv : w.val < v.val)
    omega
  · rintro w ⟨-, hw⟩
    refine ⟨fun e => ?_, fun (huw : u.val < w.val) => ?_⟩
    · subst e; omega
    · omega

/-- Reads-from of `incG n` is well formed (for every `n`): it joins the increment `i` to the
increment `i + 1`. -/
theorem inc_rfWf (n : ℕ) : (incG n).RfWf :=
  fun _ _ _ h => ⟨h.1, h.1, fun e => by subst e; exact absurd h.2 (Nat.succ_ne_self _)⟩

/-- `incG n` has `n` writes of the location 0 (for every `n`). -/
theorem inc_card (n : ℕ) : {v : (incG n).E | (incG n).wr v 0}.ncard = n := by
  rw [Set.eq_univ_of_forall (s := {v : (incG n).E | (incG n).wr v 0}) fun _ => rfl,
    Set.ncard_univ]
  show Nat.card (Fin n) = n
  simp

/-- **`n + 1` racing increments end at `n + 1`** (for every `n`): the last increment of `incG (n +
1)` reads the location 0 `n` deep (`RfDepth`), by `rmw_last`, so it writes `n + 1`. -/
theorem inc_ends (n : ℕ) : (incG (n + 1)).RfDepth 0 n (Fin.last n) := by
  have h := (incG (n + 1)).rmw_last (inc_atomic (n + 1) fun _ _ => True)
    (fun a _ => lt_irrefl a.val) (fun _ _ _ _ _ _ h1 h2 => Nat.lt_trans h1 h2) (inc_rfWf _)
    (fun _ _ => ⟨rfl, rfl⟩) (fun _ _ _ _ => trivial) (Set.toFinite _) (u := Fin.last n) rfl
    fun v _ hv => Fin.val_lt_last hv
  rwa [inc_card, Nat.add_sub_cancel] at h

/-- `inc_ends` at two increments and at four. -/
example : (incG 2).RfDepth 0 1 (Fin.last 1) ∧ (incG 4).RfDepth 0 3 (Fin.last 3) :=
  ⟨inc_ends 1, inc_ends 3⟩

/-- **`n + 1` atomic increments from 0 end at `n + 1`, at the values** (for every
`n` and values `rv` (read) and `wv` (written) of the location 0): when a read from a write returns
its value, a read from no write returns 0, and each increment writes what it reads plus one, the
last increment of `incG (n + 1)` writes `n + 1`: `Par.ExecGraph.inc_last` with `inc_atomic` at the
scope relation that puts every two increments in one scope, the index order as `mo`. -/
theorem inc_value (n : ℕ) (rv wv : Fin (n + 1) → ℕ → ℕ)
    (hv : ∀ w r, (incG (n + 1)).rf w r 0 → rv r 0 = wv w 0)
    (hi : ∀ r, (incG (n + 1)).rd r 0 → (∀ w, ¬ (incG (n + 1)).rf w r 0) → rv r 0 = 0)
    (hinc : ∀ w, (incG (n + 1)).wr w 0 → wv w 0 = rv w 0 + 1) : wv (Fin.last n) 0 = n + 1 := by
  have h := (incG (n + 1)).inc_last (inc_atomic (n + 1) fun _ _ => True)
    (fun a _ => lt_irrefl a.val) (fun _ _ _ _ _ _ h1 h2 => Nat.lt_trans h1 h2) (inc_rfWf _)
    (fun _ _ => ⟨rfl, rfl⟩) (fun _ _ _ _ => trivial) (Set.toFinite _) (u := Fin.last n) rfl
    (fun v _ hv => Fin.val_lt_last hv) rv wv hv hi hinc
  rwa [inc_card] at h

/-- `inc_value` at two increments and at four: the last writes 2, and 4. -/
example (rv wv : Fin 2 → ℕ → ℕ) (hv : ∀ w r, (incG 2).rf w r 0 → rv r 0 = wv w 0)
    (hi : ∀ r, (incG 2).rd r 0 → (∀ w, ¬ (incG 2).rf w r 0) → rv r 0 = 0)
    (hinc : ∀ w, (incG 2).wr w 0 → wv w 0 = rv w 0 + 1) (rv' wv' : Fin 4 → ℕ → ℕ)
    (hv' : ∀ w r, (incG 4).rf w r 0 → rv' r 0 = wv' w 0)
    (hi' : ∀ r, (incG 4).rd r 0 → (∀ w, ¬ (incG 4).rf w r 0) → rv' r 0 = 0)
    (hinc' : ∀ w, (incG 4).wr w 0 → wv' w 0 = rv' w 0 + 1) :
    wv (Fin.last 1) 0 = 2 ∧ wv' (Fin.last 3) 0 = 4 :=
  ⟨inc_value 1 rv wv hv hi hinc, inc_value 3 rv' wv' hv' hi' hinc'⟩

/-- **A lost update** (negative): two racing read-modify-writes of the location 0 that both read
it from no write. -/
abbrev lostG : ExecGraph natArch where
  E := Fin 2
  worker i := i.val
  op _ := .rmw
  space _ := (0 : ℕ)
  rd _ ℓ := ℓ = 0
  wr _ ℓ := ℓ = 0
  rf _ _ _ := False
  po _ _ := False
  sync _ _ := False
  dep _ _ := False
  waitsFor _ _ := False
  cover _ _ := False

/-- **The laws do not make racing read-modify-writes atomic** (negative; one example): `lostG`
has the laws (nothing happens before anything), is not race free, and has `RmwAtomic` at no order,
even at the scope relation that puts every two events in one scope: whichever increment is later
reads the initial value. -/
theorem lost_not_atomic : lostG.Laws ∧ ¬ lostG.RaceFree ∧
    ∀ mo, ¬ lostG.RmwAtomic (fun _ _ => True) 0 mo := by
  have hno : ∀ a b, ¬ lostG.Hb a b := fun a b h => by
    obtain ⟨c, hc, -⟩ := Relation.TransGen.head'_iff.1 h
    rcases hc with ⟨h, -⟩ | h | h
    · exact h
    · exact h
    · exact h
  refine ⟨⟨fun _ _ _ h => h.elim, fun _ _ _ h => absurd h (hno _ _), fun _ _ _ h => h.elim⟩,
    fun hR => ?_, fun mo hA => ?_⟩
  · rcases hR 0 1 0 ⟨by decide, .inr rfl, .inr rfl, .inl rfl⟩ with h | h
    · exact hno _ _ h
    · exact hno _ _ h
  · rcases (hA 0 1 rfl rfl rfl rfl trivial (by decide)).1 with h | h
    · obtain ⟨⟨w, hw⟩, -⟩ := (hA 0 1 rfl rfl rfl rfl trivial (by decide)).2 h
      exact hw
    · obtain ⟨⟨w, hw⟩, -⟩ := (hA 1 0 rfl rfl rfl rfl trivial (by decide)).2 h
      exact hw

/-- **Increments out of each other's scope may both read 0, at the values** (audit 183 M1's
negative control; one example): `lostG` has the laws and two writes of the location 0, and
`RmwAtomic` holds at every order at the scope relation that puts each increment in no other's
scope (`Par.ExecGraph.inc_last`'s scope premise fails); when a read from no write returns 0 and
each increment writes what it reads plus one, both write 1, not 2. At the scope relation that puts
the two in one scope, `RmwAtomic` fails at every order (`lost_not_atomic`). -/
theorem lost_value : lostG.Laws ∧ (∀ mo, lostG.RmwAtomic (fun a b => a = b) 0 mo) ∧
    {v : lostG.E | lostG.wr v 0}.ncard = 2 ∧
    ∀ rv wv : lostG.E → ℕ → ℕ, (∀ r, lostG.rd r 0 → (∀ w, ¬ lostG.rf w r 0) → rv r 0 = 0) →
      (∀ w, lostG.wr w 0 → wv w 0 = rv w 0 + 1) → wv 0 0 = 1 ∧ wv 1 0 = 1 := by
  refine ⟨lost_not_atomic.1, fun _ v u _ _ _ _ h hne => absurd h hne, ?_, fun rv wv hi hinc => ?_⟩
  · rw [Set.eq_univ_of_forall (s := {v : lostG.E | lostG.wr v 0}) fun _ => rfl, Set.ncard_univ]
    show Nat.card (Fin 2) = 2
    simp
  · rw [hinc 0 rfl, hinc 1 rfl, hi 0 rfl fun _ h => h, hi 1 rfl fun _ h => h]
    exact ⟨rfl, rfl⟩

/-- **`Par.ptx95_rmwAtomic` and `Par.amd_rmwAtomic` at a candidate** (B341; for every
synchronization edges `s` and byte `ℓ < 4`): `rmw2` (GPUCoreTest/PTX95.lean), two serial
read-modify-writes of the bytes 0-3, is allowed by PTX95 under `text` (`tsc_ptx95`), so its graph
has `RmwAtomic` at PTX's serial scope with coherence as the order, and is SC-consistent, so
consistent with the HSA model (`Cand.SCConsistent.amdConsistent`), and has `RmwAtomic` at every
scope; at either, whichever of the two is later in coherence reads `ℓ` from a write. -/
theorem rmw2_atomic (s : Fin 2 → Fin 2 → Prop) {ℓ : ℕ} (hℓ : ℓ < 4) :
    (candGraph Tests.PTX95.rmw2.toCand s).RmwAtomic
      (fun a b => (Tests.PTX95.rmw2.toCand.lab a).Includes (Tests.PTX95.rmw2.toCand.lab b) ∧
        (Tests.PTX95.rmw2.toCand.lab b).Includes (Tests.PTX95.rmw2.toCand.lab a)) ℓ
      Tests.PTX95.rmw2.toCand.co ∧
    (∀ inScope, (candGraph Tests.PTX95.rmw2.toCand s).RmwAtomic inScope ℓ
      Tests.PTX95.rmw2.toCand.co) ∧
    ((∃ w, Tests.PTX95.rmw2.toCand.rf w (1 : Fin 2) ℓ) ∨
      ∃ w, Tests.PTX95.rmw2.toCand.rf w (0 : Fin 2) ℓ) := by
  have hP := ptx95_rmwAtomic (s := s)
    (tsc_ptx95 Tests.PTX95.text Tests.PTX95.rmw2_valid
      (Tests.PTX95.rmw2_raceFree _ _)).2.2.2.2.2.1 ℓ
  have hX : Tests.PTX95.rmw2.toCand.SCConsistent :=
    (Interleaving.scConsistent_iff Tests.PTX95.rmw2_valid).2
      ⟨fun _ _ h => h.elim, fun _ _ h => h.elim⟩
  have hr : ∀ i : Fin 2, (candGraph Tests.PTX95.rmw2.toCand s).rd i ℓ := fun i =>
    ⟨.inr rfl, Tests.PTX95.rmw_byte i.val hℓ⟩
  refine ⟨hP, fun inScope => amd_rmwAtomic hX.amdConsistent inScope ℓ, ?_⟩
  have h01 := hP (0 : Fin 2) (1 : Fin 2) rfl rfl (hr 0) (hr 1) ⟨trivial, trivial⟩
    (by decide : (0 : Fin 2) ≠ 1)
  have h10 := hP (1 : Fin 2) (0 : Fin 2) rfl rfl (hr 1) (hr 0) ⟨trivial, trivial⟩
    (by decide : (1 : Fin 2) ≠ 0)
  rcases h01.1 with h | h
  · exact .inl (h01.2 h).1
  · exact .inr (h10.2 h).1

end GPUCore.Tests.ParTest
