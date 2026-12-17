module

public import GPUCoreTest.FragValue
public import GPUCore.FragLin

/-! # The staged block program at AMD, fenced and unfenced

The HSA model orders two threads' accesses only through a strong release-acquire pair of accesses
(`Cand.HsaSSO`) or through release and acquire FENCES around a barrier (`Cand.HsaBarSync`,
AMDGPU-BAR-SW). `stagedP n k` (GPUCoreTest/FragValue.lean) has weak accesses and no fence, so
its HSA-happens-before is program order (`staged_hb_thread`) and the premise `hrace` of
`amd_value_bar` fails at every candidate of it with two threads and a stage
(`staged_unordered`, `staged_no_hrace`).

* `fstagedP n k`, the fenced staged block program (every `n` and `k`): each barrier of `stagedP`
  is a workgroup-scope release fence, an arrive, a wait and a workgroup-scope acquire fence, as
  the AMDGPU memory model lowers a workgroup barrier (`Registry.amd_bar_sync`).
* `fstaged_hb` (every `n`, `k`, launch and candidate): every conflicting pair is ordered by
  HSA-happens-before; so `fstaged_amd_value` (every terminating run allowed by the HSA model) is
  `amd_value_bar` with no per-run ordering premise.
* Runs at two threads (B321): `staged_races`, runs of the unfenced `stagedP 2 1` and `stagedP 2 2`
  (numbered in lockstep, `lock2`) at which the ordering premise fails; `fstaged_witness`, a
  terminating run of `fstagedP 2 1` and one of `fstagedP 2 2` that the HSA model allows, in which
  thread 1 reads, after its barrier wait, a byte that thread 0 wrote, and at which
  `fstaged_amd_value`'s conclusion holds (`RunPublishes`).
* The unfenced program's stale read (B321): `staged_stale`, a terminating run of `stagedP 2 1`
  and one of `stagedP 2 2` that the HSA model allows (`amd_of_trace`), in which thread 0, after
  its barrier wait, reads the initial value of a byte that thread 1 wrote before its arrive at
  that barrier phase (`RunStale`). `staged_stale_value`, the same at `stagedV 1` and `stagedV 2`,
  `stagedP` with its input bytes `1`: the stale read returns the initial `0` and thread 1's store
  wrote `1` (`RunStaleValue`, `replyByte` and `writeByte`).
* The fenced program at that input: `fstaged_rf` (every `n`, `k` and candidate
  that the HSA model allows) and `fstaged_reads` (every run of `fstagedI n k ι`, the fenced
  program with the initial bytes `ι`, whose candidate the HSA model allows): each staging load
  of the thread `l` reads from the store of its stage of the mirrored lane `n - 1 - l` and returns
  the byte it wrote, never the initial value; the mirrored lane is another thread exactly when
  `2 * l + 1 ≠ n` (`mirror_ne_iff`), the thread `l` itself at the middle lane of an odd `n`;
  `fstaged_value_witness`, a run of `fstagedV 1` and one of `fstagedV 2` (`stagedV k`'s initial
  bytes) that the HSA model allows, in which `staged_stale_value`'s load
  returns the `1` that the other thread stored (`RunPublishesValue`). That the byte is `1` in
  every run is not proved: the registers are chased at the witness runs only.
-/

@[expose] public section

namespace GPUCore.Frag.AMDTest

open GPUCore GPUCore.Frag GPUCore.Frag.Test GPUCore.Frag.ValueTest PTX

/-! ### Lists of blocks -/

/-- `K` blocks of `S` instructions have `K * S` instructions (for every block function). -/
theorem blocks_length (g : ℕ → List Instr) {S : ℕ} (hg : ∀ r, (g r).length = S) (K : ℕ) :
    ((List.range K).flatMap g).length = K * S := by
  induction K with
  | zero => simp
  | succ K ih =>
    rw [List.range_succ, List.flatMap_append, List.flatMap_singleton, List.length_append, ih, hg]
    ring

/-- The instruction `o` of the block `q` of `K` blocks of `S` instructions, followed by `tl`, is
at `q * S + o` (for every block function and tail). -/
theorem blocks_get (g : ℕ → List Instr) {S : ℕ} (hg : ∀ r, (g r).length = S) {K q o : ℕ}
    (tl : List Instr) (hq : q < K) (ho : o < S) :
    ((List.range K).flatMap g ++ tl)[q * S + o]? = (g q)[o]? := by
  induction K generalizing tl with
  | zero => omega
  | succ K ih =>
    rw [List.range_succ, List.flatMap_append, List.flatMap_singleton, List.append_assoc]
    rcases (by omega : q < K ∨ q = K) with h | rfl
    · exact ih _ h
    · rw [List.getElem?_append_right, blocks_length g hg, Nat.add_sub_cancel_left,
        List.getElem?_append_left]
      all_goals first
        | (rw [hg]; omega)
        | (rw [blocks_length g hg]; omega)

/-! ### The unfenced staged program: HSA-happens-before is program order -/

/-- A stage of `stagedT` has 7 instructions. -/
theorem stage_len (n k l r : ℕ) : (stage n k l r).length = 7 := rfl

/-- The instruction `o` of the stage `q` of `stagedT n k l` is at `q * 7 + o`. -/
theorem sget {n k l q o : ℕ} (hq : q < k) (ho : o < 7) :
    (stagedT n k l)[q * 7 + o]? = (stage n k l q)[o]? :=
  blocks_get _ (stage_len n k l) _ hq ho

/-- `stagedT n k l` has `k * 7 + 1` instructions. -/
theorem stlen (n k l : ℕ) : (stagedT n k l).length = k * 7 + 1 := by
  rw [stagedT, List.length_append, blocks_length _ (stage_len n k l), List.length_singleton]

/-- `stagedP n k` has `n` threads. -/
theorem sthreads (n k : ℕ) : (stagedP n k).threads.length = n := by simp [stagedP]

/-- The thread `l < n` of `stagedP n k` runs `stagedT n k l`. -/
theorem sinstrs {n k l : ℕ} (hl : l < n) : (stagedP n k).instrs l = stagedT n k l := by
  simp [Litmus.instrs, stagedP, List.getD_eq_getElem?_getD, List.getElem?_range hl]

/-- The position `j` of the thread `l` of `stagedP n k`. -/
def spos {n k : ℕ} (l j : ℕ) (hl : l < n) (hj : j ≤ k * 7 + 1) : InstrPos (stagedP n k) :=
  ⟨(l, j), show l < _ ∧ j ≤ _ by rw [sthreads, sinstrs hl, stlen]; exact ⟨hl, hj⟩⟩

/-- No instruction of `stagedT n k l` is a fence, and each of its stores is weak. -/
theorem staged_mem {n k l : ℕ} {i : Instr} (hi : i ∈ stagedT n k l) :
    (∀ s sc, i ≠ .fence s sc) ∧ ∀ a sz src s sc, i = .st a sz src s sc → s = .weak := by
  simp only [stagedT, List.mem_append, List.mem_flatMap, List.mem_singleton] at hi
  rcases hi with ⟨r, -, hi⟩ | rfl
  · simp only [stage, List.mem_cons, List.not_mem_nil, or_false] at hi
    rcases hi with rfl | rfl | rfl | rfl | rfl | rfl | rfl <;>
      exact ⟨fun _ _ h => (by cases h), fun _ _ _ _ _ h => by
        first | (cases h; done) | (cases h; rfl)⟩
  · exact ⟨fun _ _ h => (by cases h), fun _ _ _ _ _ h => (by cases h; rfl)⟩

/-- A label of a position that writes is that of a store, with its semantics (every program). -/
theorem lab_write {P : Litmus} {p : InstrPos P} (h : (posLabel P p).IsWrite) :
    ∃ a sz src s sc, (P.instrs p.1.1)[p.1.2]? = some (.st a sz src s sc) ∧
      (posLabel P p).sem = s := by
  rcases hi : (P.instrs p.1.1)[p.1.2]? with _ | i
  · simp [PTX.Label.IsWrite, (posLabel_exit hi).1] at h
  · cases i
    case st a sz src s sc => exact ⟨a, sz, src, s, sc, rfl, (posLabel_st hi).2.1⟩
    all_goals simp [posLabel, hi, evLabel, request, PTX.Label.IsWrite] at h

/-- A label of a position that is a fence is that of a fence instruction (every program). -/
theorem lab_fence {P : Litmus} {p : InstrPos P} (h : (posLabel P p).kind = .fence) :
    ∃ s sc, (P.instrs p.1.1)[p.1.2]? = some (.fence s sc) := by
  rcases hi : (P.instrs p.1.1)[p.1.2]? with _ | i
  · simp [(posLabel_exit hi).1] at h
  · cases i
    case fence s sc => exact ⟨s, sc, rfl⟩
    all_goals simp [posLabel, hi, evLabel, request] at h

/-- A step of HSA-happens-before of a candidate of `stagedP n k` is a step of program order
(every `n`, `k` and candidate): no write is strong, so no pair is in `HsaSSO`, and no event is a
fence, so none is in `HsaBarSync`. -/
theorem staged_step_po {n k : ℕ} {X : PTX.Cand} (pos : X.E ≃ InstrPos (stagedP n k))
    (hlab : ∀ e, X.lab e = posLabel (stagedP n k) (pos e)) {x y : X.E} (h : X.HsaStep x y) :
    X.po x y := by
  have hl : (pos x).1.1 < n := lt_of_lt_of_eq (pos x).2.1 (sthreads n k)
  rcases h with h | h | h
  · exact h
  · exfalso
    obtain ⟨hw, hs, -⟩ := h
    rw [hlab] at hw hs
    obtain ⟨a, sz, src, s, sc, hi, hsem⟩ := lab_write hw
    rw [sinstrs hl] at hi
    exact hs (hsem.trans ((staged_mem (List.mem_of_getElem? hi)).2 _ _ _ _ _ rfl))
  · exfalso
    obtain ⟨hk, -⟩ := h
    rw [hlab] at hk
    obtain ⟨s, sc, hi⟩ := lab_fence hk
    rw [sinstrs hl] at hi
    exact (staged_mem (List.mem_of_getElem? hi)).1 s sc rfl

/-- A step of HSA-happens-before of a candidate of `stagedP n k` relates two events of one
thread (every `n`, `k` and candidate): it is a step of program order (`staged_step_po`). -/
theorem staged_step {n k : ℕ} {X : PTX.Cand} (pos : X.E ≃ InstrPos (stagedP n k))
    (hlab : ∀ e, X.lab e = posLabel (stagedP n k) (pos e))
    (hpo : ∀ e e', X.po e e' ↔ (pos e).1.1 = (pos e').1.1 ∧ (pos e).1.2 < (pos e').1.2)
    {x y : X.E} (h : X.HsaStep x y) : (pos x).1.1 = (pos y).1.1 :=
  ((hpo x y).1 (staged_step_po pos hlab h)).1

/-- **HSA-happens-before of a candidate of `stagedP n k` relates only events of one thread**
(every `n`, `k` and candidate; `staged_step`). -/
theorem staged_hb_thread {n k : ℕ} {X : PTX.Cand} (pos : X.E ≃ InstrPos (stagedP n k))
    (hlab : ∀ e, X.lab e = posLabel (stagedP n k) (pos e))
    (hpo : ∀ e e', X.po e e' ↔ (pos e).1.1 = (pos e').1.1 ∧ (pos e).1.2 < (pos e').1.2)
    {x y : X.E} (h : X.HsaHB x y) : (pos x).1.1 = (pos y).1.1 := by
  unfold PTX.Cand.HsaHB at h
  induction h with
  | single h => exact staged_step pos hlab hpo h
  | tail _ h ih => exact ih.trans (staged_step pos hlab hpo h)

/-- **The unfenced staged program has an unordered cross-thread conflict at every candidate**
(every `n ≥ 2`, `k ≥ 1`, launch and candidate of `stagedP n k`): the thread 0's
store of the staging byte `k * n` in the stage 0 and the thread `n - 1`'s load of it in the stage
0 conflict, and HSA-happens-before orders them neither way (`staged_hb_thread`). -/
theorem staged_unordered {n k : ℕ} (hn : 2 ≤ n) (hk : 1 ≤ k) {L : Launch} {X : PTX.Cand}
    (hC : Cands (stagedP n k) L X) :
    ∃ a b ℓ, X.Conflict a b ℓ ∧ ¬ X.HsaHB a b ∧ ¬ X.HsaHB b a := by
  obtain ⟨-, -, pos, hlab, hpo, -⟩ := hC
  have h0 : 0 < n := by omega
  have h1 : n - 1 < n := by omega
  have iw : (stagedT n k 0)[1]? = some (.st (k * n) 1 (.reg 0) .weak .cta) := by
    have := sget (n := n) (l := 0) (q := 0) (o := 1) hk (by norm_num)
    simpa [stage] using this
  have ir : (stagedT n k (n - 1))[4]? = some (.ld 1 (k * n) 1 .weak .cta) := by
    have := sget (n := n) (l := n - 1) (q := 0) (o := 4) hk (by norm_num)
    simpa [stage] using this
  have hja : 1 ≤ k * 7 + 1 := by omega
  have hjb : 4 ≤ k * 7 + 1 := by omega
  obtain ⟨a, ea⟩ : ∃ a : X.E, pos a = spos 0 1 h0 hja := ⟨pos.symm _, pos.apply_symm_apply _⟩
  obtain ⟨b, eb⟩ : ∃ b : X.E, pos b = spos (n - 1) 4 h1 hjb := ⟨pos.symm _, pos.apply_symm_apply _⟩
  have la : (X.lab a).kind = .write ∧ (X.lab a).addr = k * n ∧ (X.lab a).size = 1 := by
    rw [hlab, ea]
    obtain ⟨hk', -, ha, hs⟩ := posLabel_st (p := spos 0 1 h0 hja) (by
      show ((stagedP n k).instrs 0)[1]? = _
      rw [sinstrs h0]; exact iw)
    exact ⟨hk', ha, hs⟩
  have lb : (X.lab b).kind = .read ∧ (X.lab b).addr = k * n ∧ (X.lab b).size = 1 := by
    rw [hlab, eb]
    obtain ⟨hk', -, ha, hs⟩ := posLabel_ld (p := spos (n - 1) 4 h1 hjb) (by
      show ((stagedP n k).instrs (n - 1))[4]? = _
      rw [sinstrs h1]; exact ir)
    exact ⟨hk', ha, hs⟩
  have hth : (pos a).1.1 ≠ (pos b).1.1 := by
    rw [ea, eb]; show 0 ≠ n - 1; omega
  refine ⟨a, b, k * n, ⟨fun h => hth (by rw [h]), ⟨.inr (.inl la.1), by omega, by omega⟩,
    ⟨.inl (.inl lb.1), by omega, by omega⟩, .inl (.inl la.1)⟩,
    fun h => hth (staged_hb_thread pos hlab hpo h),
    fun h => hth (staged_hb_thread pos hlab hpo h).symm⟩

/-- **`amd_value_bar`'s ordering premise fails at every run of the unfenced staged program**
(every `n ≥ 2`, `k ≥ 1`, launch at which it is placed, run and Fence-SC order):
`staged_unordered` at the run's candidate (`cands_of_run`). So `staged_amd_value` applies to no
run of `stagedP n k` with two threads and a stage. -/
theorem staged_no_hrace {n k : ℕ} (hn : 2 ≤ n) (hk : 1 ≤ k) {L : Launch}
    (hL : (stagedP n k).Placed L) (R : Run (stagedP n k) L) (sc : R.1.E → R.1.E → Prop) :
    ¬ ∀ a b ℓ, (R.cand sc).Conflict a b ℓ → (R.cand sc).HsaHB a b ∨ (R.cand sc).HsaHB b a := by
  intro h
  obtain ⟨a, b, ℓ, hc, h1, h2⟩ := staged_unordered hn hk (cands_of_run hL R sc)
  exact (h a b ℓ hc).elim h1 h2

/-! ### The fenced staged program -/

/-- The stage `r` of `fstagedP n k`'s thread `l`: `stage`'s accesses, with each `bar.sync 0` as
the AMDGPU memory model lowers a workgroup barrier: a release fence at CTA (workgroup) scope, the
arrive, the wait and an acquire fence at CTA scope. `l` loads the byte `r * n + l` into the
register 0 and stores it to the staging byte `k * n + l`; the block synchronizes; `l` loads the
staging byte `k * n + (n - 1 - l)` into the register 1; the block synchronizes. -/
def fstage (n k l r : ℕ) : List Instr :=
  [.ld 0 (r * n + l) 1 .weak .cta, .st (k * n + l) 1 (.reg 0) .weak .cta, .fence .release .cta,
    .arrive 0, .wait 0, .fence .acquire .cta, .ld 1 (k * n + (n - 1 - l)) 1 .weak .cta,
    .fence .release .cta, .arrive 0, .wait 0, .fence .acquire .cta]

/-- The thread `l` of `fstagedP n k`: its `k` stages (`fstage`), then a store of the register 1
to the output byte `k * n + n + l`. -/
def fstagedT (n k l : ℕ) : List Instr :=
  (List.range k).flatMap (fstage n k l) ++ [.st (k * n + n + l) 1 (.reg 1) .weak .cta]

/-- **The fenced staged block program** of `n` threads and `k` stages: `stagedP n k` with fenced
barriers (`fstage`); `n` threads of one CTA, the input bytes `[0, k * n)`, the staging bytes
`[k * n, k * n + n)` and the output bytes `[k * n + n, k * n + 2 * n)`, all `0` at the start. -/
def fstagedP (n k : ℕ) : Litmus :=
  { threads := (List.range n).map (fstagedT n k), pos := fun t => (0, 0, 0, t), init := fun _ => 0,
    bytes := k * n + 2 * n }

/-- A stage of `fstagedT` has 11 instructions. -/
theorem fstage_len (n k l r : ℕ) : (fstage n k l r).length = 11 := rfl

/-- The instruction `o` of the stage `q` of `fstagedT n k l` is at `q * 11 + o`. -/
theorem fget {n k l q o : ℕ} (hq : q < k) (ho : o < 11) :
    (fstagedT n k l)[q * 11 + o]? = (fstage n k l q)[o]? :=
  blocks_get _ (fstage_len n k l) _ hq ho

/-- `fstagedT n k l` has `k * 11 + 1` instructions. -/
theorem ftlen (n k l : ℕ) : (fstagedT n k l).length = k * 11 + 1 := by
  rw [fstagedT, List.length_append, blocks_length _ (fstage_len n k l), List.length_singleton]

/-- `fstagedP n k` has `n` threads. -/
theorem fthreads (n k : ℕ) : (fstagedP n k).threads.length = n := by simp [fstagedP]

/-- The thread `l < n` of `fstagedP n k` runs `fstagedT n k l`. -/
theorem finstrs {n k l : ℕ} (hl : l < n) : (fstagedP n k).instrs l = fstagedT n k l := by
  simp [Litmus.instrs, fstagedP, List.getD_eq_getElem?_getD, List.getElem?_range hl]

/-- The position `j` of the thread `l` of `fstagedP n k`. -/
def fpos {n k : ℕ} (l j : ℕ) (hl : l < n) (hj : j ≤ k * 11 + 1) : InstrPos (fstagedP n k) :=
  ⟨(l, j), show l < _ ∧ j ≤ _ by rw [fthreads, finstrs hl, ftlen]; exact ⟨hl, hj⟩⟩

/-- The instruction at `j` of `fstagedT n k l` is one of a stage, the final store, or none. -/
theorem fclass (n k l j : ℕ) :
    (∃ q o, q < k ∧ o < 11 ∧ j = q * 11 + o ∧ (fstagedT n k l)[j]? = (fstage n k l q)[o]?) ∨
    (j = k * 11 ∧ (fstagedT n k l)[j]? = some (.st (k * n + n + l) 1 (.reg 1) .weak .cta)) ∨
    (fstagedT n k l)[j]? = none := by
  rcases lt_trichotomy j (k * 11) with h | rfl | h
  · refine .inl ⟨j / 11, j % 11, by omega, by omega, by omega, ?_⟩
    have := fget (n := n) (k := k) (l := l) (q := j / 11) (o := j % 11) (by omega) (by omega)
    have hj : j / 11 * 11 + j % 11 = j := by omega
    rwa [hj] at this
  · refine .inr (.inl ⟨rfl, ?_⟩)
    rw [fstagedT, List.getElem?_append_right (by rw [blocks_length _ (fstage_len n k l)]),
      blocks_length _ (fstage_len n k l), Nat.sub_self]
    rfl
  · refine .inr (.inr ?_)
    rw [List.getElem?_eq_none]
    rw [ftlen]; omega

/-- The stores of `fstagedT n k l`: one byte, weak, the staging byte `k * n + l` at the position 1
of a stage, or the output byte `k * n + n + l` at the end. -/
theorem fst_st {n k l j a sz : ℕ} {src : Src} {s : PTX.Sem} {sc : PTX.Scope}
    (h : (fstagedT n k l)[j]? = some (.st a sz src s sc)) :
    sz = 1 ∧ s = .weak ∧
      ((∃ q, q < k ∧ j = q * 11 + 1 ∧ a = k * n + l) ∨ (j = k * 11 ∧ a = k * n + n + l)) := by
  rcases fclass n k l j with ⟨q, o, hq, ho, rfl, h'⟩ | ⟨rfl, h'⟩ | h'
  · rw [h'] at h
    interval_cases o <;> simp [fstage] at h
    obtain ⟨h1, h2, -, h3, -⟩ := h
    subst h1 h2 h3
    exact ⟨rfl, rfl, .inl ⟨q, hq, rfl, rfl⟩⟩
  · rw [h'] at h
    simp only [Option.some.injEq, Instr.st.injEq] at h
    obtain ⟨h1, h2, -, h3, -⟩ := h
    subst h1 h2 h3
    exact ⟨rfl, rfl, .inr ⟨rfl, rfl⟩⟩
  · simp [h'] at h

/-- The loads of `fstagedT n k l`: one byte, the input byte `q * n + l` at the position 0 of the
stage `q`, or the staging byte `k * n + (n - 1 - l)` at its position 6. -/
theorem fst_ld {n k l j r a sz : ℕ} {s : PTX.Sem} {sc : PTX.Scope}
    (h : (fstagedT n k l)[j]? = some (.ld r a sz s sc)) :
    sz = 1 ∧ ((∃ q, q < k ∧ j = q * 11 ∧ a = q * n + l) ∨
      (∃ q, q < k ∧ j = q * 11 + 6 ∧ a = k * n + (n - 1 - l))) := by
  rcases fclass n k l j with ⟨q, o, hq, ho, rfl, h'⟩ | ⟨rfl, h'⟩ | h'
  · rw [h'] at h
    interval_cases o <;> simp [fstage] at h
    · obtain ⟨-, h1, h2, -⟩ := h
      subst h1 h2
      exact ⟨rfl, .inl ⟨q, hq, by omega, rfl⟩⟩
    · obtain ⟨-, h1, h2, -⟩ := h
      subst h1 h2
      exact ⟨rfl, .inr ⟨q, hq, rfl, rfl⟩⟩
  · rw [h'] at h
    simp at h
  · simp [h'] at h

/-- The label of a position that accesses the byte `ℓ` is that of a load, which does not write,
or of a store, with its semantics; its bytes hold `ℓ` (every program). -/
theorem lab_acc {P : Litmus} {p : InstrPos P} {ℓ : ℕ} (h : (posLabel P p).Byte ℓ) :
    (∃ r a sz s sc, (P.instrs p.1.1)[p.1.2]? = some (.ld r a sz s sc) ∧
      ¬ (posLabel P p).IsWrite ∧ a ≤ ℓ ∧ ℓ < a + sz) ∨
    (∃ a sz src s sc, (P.instrs p.1.1)[p.1.2]? = some (.st a sz src s sc) ∧
      (posLabel P p).sem = s ∧ a ≤ ℓ ∧ ℓ < a + sz) := by
  obtain ⟨hm, h1, h2⟩ := h
  rcases hi : (P.instrs p.1.1)[p.1.2]? with _ | i
  · simp [PTX.Label.IsMem, PTX.Label.IsRead, PTX.Label.IsWrite, (posLabel_exit hi).1] at hm
  · cases i
    case ld r a sz s sc =>
      obtain ⟨hk, -, ha, hs⟩ := posLabel_ld hi
      exact .inl ⟨r, a, sz, s, sc, rfl, by simp [PTX.Label.IsWrite, hk], by omega, by omega⟩
    case st a sz src s sc =>
      obtain ⟨-, hsem, ha, hs⟩ := posLabel_st hi
      exact .inr ⟨a, sz, src, s, sc, rfl, hsem, by omega, by omega⟩
    all_goals
      simp [posLabel, hi, evLabel, request, PTX.Label.IsMem, PTX.Label.IsRead,
        PTX.Label.IsWrite] at hm

/-! ### The barrier phases of `fstagedT` -/

/-- An arrive at `id` raises the count of arrives at `id` before the next position by one. -/
theorem arrivePhase_succ {is : List Instr} {id j : ℕ} (h : is[j]? = some (.arrive id)) :
    arrivePhase is id (j + 1) = arrivePhase is id j + 1 := by
  simp [arrivePhase, List.take_add_one, h, List.filter_append]

/-- An instruction with its memory access erased: a load or a store becomes a weak fence; the
barrier operations and fences are kept. -/
def eraseAcc : Instr → Instr
  | .ld _ _ _ _ _ => .fence .weak .cta
  | .st _ _ _ _ _ => .fence .weak .cta
  | .arrive id => .arrive id
  | .wait id => .wait id
  | .fence s sc => .fence s sc

/-- The arrive counts of a thread depend only on its instructions with their accesses erased. -/
theorem arrivePhase_erase (is : List Instr) (id j : ℕ) :
    arrivePhase is id j = arrivePhase (is.map eraseAcc) id j := by
  unfold arrivePhase
  rw [← List.map_take, List.filter_map, List.length_map]
  congr 2
  funext i
  cases i <;> rfl

/-- The threads of `fstagedP n k` differ only in their accesses. -/
theorem ferase (n k l : ℕ) : (fstagedT n k l).map eraseAcc = (fstagedT n k 0).map eraseAcc := by
  simp only [fstagedT, List.map_append, List.map_flatMap]
  rfl

/-- **The threads of `fstagedP n k` count the arrives at the barrier 0 alike** at each position. -/
theorem fphase (n k l l' j : ℕ) :
    arrivePhase (fstagedT n k l) 0 j = arrivePhase (fstagedT n k l') 0 j := by
  rw [arrivePhase_erase, ferase n k l, ← ferase n k l', ← arrivePhase_erase]

/-! ### Every conflict of the fenced staged program is ordered -/

/-- The label of a fence of `fstagedP n k` in a candidate. -/
theorem fl_fence {n k : ℕ} {X : PTX.Cand} {pos : X.E ≃ InstrPos (fstagedP n k)}
    (hlab : ∀ e, X.lab e = posLabel (fstagedP n k) (pos e)) {e : X.E} {l j : ℕ} {s : PTX.Sem}
    {sc : PTX.Scope} (h1 : (pos e).1.1 = l) (h2 : (pos e).1.2 = j)
    (h : (fstagedT n k l)[j]? = some (.fence s sc)) :
    (X.lab e).kind = .fence ∧ (X.lab e).sem = s ∧ (X.lab e).scope = sc ∧ (X.lab e).gpu = 0 ∧
      (X.lab e).cluster = 0 ∧ (X.lab e).cta = 0 := by
  rw [hlab]
  subst h1 h2
  have hl : (pos e).1.1 < n := lt_of_lt_of_eq (pos e).2.1 (fthreads n k)
  simp only [posLabel, finstrs hl, h]
  exact ⟨rfl, rfl, rfl, rfl, rfl, rfl⟩

/-- The label of an arrive of `fstagedP n k` in a candidate. -/
theorem fl_arrive {n k : ℕ} {X : PTX.Cand} {pos : X.E ≃ InstrPos (fstagedP n k)}
    (hlab : ∀ e, X.lab e = posLabel (fstagedP n k) (pos e)) {e : X.E} {l j id : ℕ}
    (h1 : (pos e).1.1 = l) (h2 : (pos e).1.2 = j) (h : (fstagedT n k l)[j]? = some (.arrive id)) :
    (X.lab e).kind = .barArrive ∧ (X.lab e).bar = id ∧
      (X.lab e).phase = arrivePhase (fstagedT n k l) id j ∧ (X.lab e).gpu = 0 ∧
      (X.lab e).cluster = 0 ∧ (X.lab e).cta = 0 := by
  rw [hlab]
  subst h1 h2
  have hl : (pos e).1.1 < n := lt_of_lt_of_eq (pos e).2.1 (fthreads n k)
  simp only [posLabel, finstrs hl, h]
  exact ⟨rfl, rfl, rfl, rfl, rfl, rfl⟩

/-- The label of a wait of `fstagedP n k` in a candidate. -/
theorem fl_wait {n k : ℕ} {X : PTX.Cand} {pos : X.E ≃ InstrPos (fstagedP n k)}
    (hlab : ∀ e, X.lab e = posLabel (fstagedP n k) (pos e)) {e : X.E} {l j id : ℕ}
    (h1 : (pos e).1.1 = l) (h2 : (pos e).1.2 = j) (h : (fstagedT n k l)[j]? = some (.wait id)) :
    (X.lab e).kind = .barWait ∧ (X.lab e).bar = id ∧
      (X.lab e).phase = waitedPhase (fstagedT n k l) id j ∧ (X.lab e).gpu = 0 ∧
      (X.lab e).cluster = 0 ∧ (X.lab e).cta = 0 := by
  rw [hlab]
  subst h1 h2
  have hl : (pos e).1.1 < n := lt_of_lt_of_eq (pos e).2.1 (fthreads n k)
  simp only [posLabel, finstrs hl, h]
  exact ⟨rfl, rfl, rfl, rfl, rfl, rfl⟩

/-- **A fenced barrier of `fstagedP n k` synchronizes two threads** (AMDGPU-BAR-SW,
`Cand.HsaBarSync`; every candidate): the release fence at `q * 11 + o` of the thread `m` (`o` is
2 or 7) and the acquire fence at `q * 11 + o + 3` of another thread `m'`, through `m`'s arrive
and `m'`'s wait of one phase (`fphase`). -/
theorem fsync {n k : ℕ} {X : PTX.Cand} (pos : X.E ≃ InstrPos (fstagedP n k))
    (hlab : ∀ e, X.lab e = posLabel (fstagedP n k) (pos e))
    (hpo : ∀ e e', X.po e e' ↔ (pos e).1.1 = (pos e').1.1 ∧ (pos e).1.2 < (pos e').1.2)
    {m m' q o : ℕ} (hm : m < n) (hm' : m' < n) (hne : m ≠ m') (hq : q < k) (ho : o = 2 ∨ o = 7)
    {F G : X.E} (hF1 : (pos F).1.1 = m) (hF2 : (pos F).1.2 = q * 11 + o)
    (hG1 : (pos G).1.1 = m') (hG2 : (pos G).1.2 = q * 11 + o + 3) : X.HsaBarSync F G := by
  have hi : ∀ l d, d < 4 → (fstagedT n k l)[q * 11 + o + d]? = (fstage n k l q)[o + d]? :=
    fun l d hd => by rw [Nat.add_assoc]; exact fget (o := o + d) hq (by omega)
  have iF : (fstagedT n k m)[q * 11 + o]? = some (.fence .release .cta) := by
    rw [fget (o := o) hq (by omega)]; rcases ho with rfl | rfl <;> rfl
  have iA : ∀ l, (fstagedT n k l)[q * 11 + o + 1]? = some (.arrive 0) := fun l => by
    rw [hi l 1 (by norm_num)]; rcases ho with rfl | rfl <;> rfl
  have iW : (fstagedT n k m')[q * 11 + o + 2]? = some (.wait 0) := by
    rw [hi m' 2 (by norm_num)]; rcases ho with rfl | rfl <;> rfl
  have iG : (fstagedT n k m')[q * 11 + o + 3]? = some (.fence .acquire .cta) := by
    rw [hi m' 3 (by norm_num)]; rcases ho with rfl | rfl <;> rfl
  have hj1 : q * 11 + o + 1 ≤ k * 11 + 1 := by omega
  have hj2 : q * 11 + o + 2 ≤ k * 11 + 1 := by omega
  obtain ⟨A, eA1, eA2⟩ : ∃ A : X.E, (pos A).1.1 = m ∧ (pos A).1.2 = q * 11 + o + 1 :=
    ⟨pos.symm (fpos m _ hm hj1), by simp [fpos], by simp [fpos]⟩
  obtain ⟨W, eW1, eW2⟩ : ∃ W : X.E, (pos W).1.1 = m' ∧ (pos W).1.2 = q * 11 + o + 2 :=
    ⟨pos.symm (fpos m' _ hm' hj2), by simp [fpos], by simp [fpos]⟩
  obtain ⟨kF, sF, cF, gF, clF, tF⟩ := fl_fence hlab hF1 hF2 iF
  obtain ⟨kG, sG, cG, gG, clG, tG⟩ := fl_fence hlab hG1 hG2 iG
  obtain ⟨kA, bA, pA, gA, clA, tA⟩ := fl_arrive hlab eA1 eA2 (iA m)
  obtain ⟨kW, bW, pW, gW, clW, tW⟩ := fl_wait hlab eW1 eW2 iW
  have hph : (X.lab A).phase = (X.lab W).phase := by
    rw [pA, pW, waitedPhase, show q * 11 + o + 2 = q * 11 + o + 1 + 1 by omega,
      arrivePhase_succ (iA m'), Nat.add_sub_cancel]
    exact fphase n k m m' _
  refine ⟨kF, .inl sF, kG, .inl sG, ⟨?_, ?_⟩, A, W, (hpo F A).2 ⟨by omega, by omega⟩, kA,
    .single ⟨.inl kA, .inr kW, .inr ⟨⟨kA, kW, bA.trans bW.symm, hph,
      ⟨gA.trans gW.symm, clA.trans clW.symm⟩, tA.trans tW.symm⟩,
      fun h => hne (by have := ((hpo W A).1 h).1; omega)⟩⟩, kW,
    (hpo W G).2 ⟨by omega, by omega⟩⟩
  all_goals simp [PTX.Label.hsaNorm, PTX.Label.Includes, PTX.Label.SameCta,
    PTX.Label.SameCluster, cF, cG, gF, gG, clF, clG, tF, tG]

/-- **A staging store of `fstagedP n k` precedes in HSA-happens-before another thread's staging
load of its stage or of a later one** (every candidate, with `Frag.Cands`' labels and program
order): the store of the stage `q` precedes the load of a stage `q' ≥ q` through the stage `q`'s
first fenced barrier (`fsync`). -/
theorem fcross_le {n k : ℕ} {X : PTX.Cand} (pos : X.E ≃ InstrPos (fstagedP n k))
    (hlab : ∀ e, X.lab e = posLabel (fstagedP n k) (pos e))
    (hpo : ∀ e e', X.po e e' ↔ (pos e).1.1 = (pos e').1.1 ∧ (pos e).1.2 < (pos e').1.2)
    {a b : X.E} {q q' : ℕ} (hla : (pos a).1.1 < n) (hlb : (pos b).1.1 < n)
    (hth : (pos a).1.1 ≠ (pos b).1.1) (hq : q < k) (h : q ≤ q')
    (ha : (pos a).1.2 = q * 11 + 1) (hb : (pos b).1.2 = q' * 11 + 6) : X.HsaHB a b := by
  have hj : q * 11 + 2 ≤ k * 11 + 1 := by omega
  have hj' : q * 11 + 2 + 3 ≤ k * 11 + 1 := by omega
  obtain ⟨F, eF1, eF2⟩ : ∃ F : X.E, (pos F).1.1 = (pos a).1.1 ∧ (pos F).1.2 = q * 11 + 2 :=
    ⟨pos.symm (fpos _ _ hla hj), by simp [fpos], by simp [fpos]⟩
  obtain ⟨G, eG1, eG2⟩ : ∃ G : X.E, (pos G).1.1 = (pos b).1.1 ∧ (pos G).1.2 = q * 11 + 2 + 3 :=
    ⟨pos.symm (fpos _ _ hlb hj'), by simp [fpos], by simp [fpos]⟩
  exact .tail (.tail (.single (.inl ((hpo a F).2 ⟨by omega, by omega⟩)))
    (.inr (.inr (fsync pos hlab hpo hla hlb hth hq (.inl rfl) eF1 eF2 eG1 eG2))))
    (.inl ((hpo G b).2 ⟨by omega, by omega⟩))

/-- **Another thread's staging load of an earlier stage precedes a staging store of
`fstagedP n k` in HSA-happens-before** (every candidate, with `Frag.Cands`' labels and program
order): the load of a stage `q' < q` precedes the store of the stage `q` through the stage
`q'`'s second fenced barrier (`fsync`). -/
theorem fcross_gt {n k : ℕ} {X : PTX.Cand} (pos : X.E ≃ InstrPos (fstagedP n k))
    (hlab : ∀ e, X.lab e = posLabel (fstagedP n k) (pos e))
    (hpo : ∀ e e', X.po e e' ↔ (pos e).1.1 = (pos e').1.1 ∧ (pos e).1.2 < (pos e').1.2)
    {a b : X.E} {q q' : ℕ} (hla : (pos a).1.1 < n) (hlb : (pos b).1.1 < n)
    (hth : (pos a).1.1 ≠ (pos b).1.1) (hq' : q' < k) (h : q' < q)
    (ha : (pos a).1.2 = q * 11 + 1) (hb : (pos b).1.2 = q' * 11 + 6) : X.HsaHB b a := by
  have hj : q' * 11 + 7 ≤ k * 11 + 1 := by omega
  have hj' : q' * 11 + 7 + 3 ≤ k * 11 + 1 := by omega
  obtain ⟨F, eF1, eF2⟩ : ∃ F : X.E, (pos F).1.1 = (pos b).1.1 ∧ (pos F).1.2 = q' * 11 + 7 :=
    ⟨pos.symm (fpos _ _ hlb hj), by simp [fpos], by simp [fpos]⟩
  obtain ⟨G, eG1, eG2⟩ : ∃ G : X.E, (pos G).1.1 = (pos a).1.1 ∧ (pos G).1.2 = q' * 11 + 7 + 3 :=
    ⟨pos.symm (fpos _ _ hla hj'), by simp [fpos], by simp [fpos]⟩
  exact .tail (.tail (.single (.inl ((hpo b F).2 ⟨by omega, by omega⟩)))
    (.inr (.inr (fsync pos hlab hpo hlb hla (Ne.symm hth) hq' (.inr rfl) eF1 eF2 eG1 eG2))))
    (.inl ((hpo G a).2 ⟨by omega, by omega⟩))

/-- **A staging store and a staging load of two threads of `fstagedP n k` are ordered by
HSA-happens-before** (every candidate): the store of the stage `q` precedes the load of a stage
`q' ≥ q` (`fcross_le`); the load of a stage `q' < q` precedes the store (`fcross_gt`). -/
theorem fcross {n k : ℕ} {X : PTX.Cand} (pos : X.E ≃ InstrPos (fstagedP n k))
    (hlab : ∀ e, X.lab e = posLabel (fstagedP n k) (pos e))
    (hpo : ∀ e e', X.po e e' ↔ (pos e).1.1 = (pos e').1.1 ∧ (pos e).1.2 < (pos e').1.2)
    {a b : X.E} {q q' : ℕ} (hla : (pos a).1.1 < n) (hlb : (pos b).1.1 < n)
    (hth : (pos a).1.1 ≠ (pos b).1.1) (hq : q < k) (hq' : q' < k)
    (ha : (pos a).1.2 = q * 11 + 1) (hb : (pos b).1.2 = q' * 11 + 6) :
    X.HsaHB a b ∨ X.HsaHB b a :=
  (le_or_gt q q').imp (fun h => fcross_le pos hlab hpo hla hlb hth hq h ha hb)
    (fun h => fcross_gt pos hlab hpo hla hlb hth hq' h ha hb)

/-- A conflict of a candidate of `fstagedP n k` whose first event writes is ordered by
HSA-happens-before: within a thread by program order; across threads the only conflicts are a
staging store and a staging load (`fcross`). -/
theorem fhb_w {n k : ℕ} {X : PTX.Cand} (pos : X.E ≃ InstrPos (fstagedP n k))
    (hlab : ∀ e, X.lab e = posLabel (fstagedP n k) (pos e))
    (hpo : ∀ e e', X.po e e' ↔ (pos e).1.1 = (pos e').1.1 ∧ (pos e).1.2 < (pos e').1.2)
    {a b : X.E} {ℓ : ℕ} (hne : a ≠ b) (hw : (X.lab a).IsWrite) (ha : (X.lab a).Byte ℓ)
    (hb : (X.lab b).Byte ℓ) : X.HsaHB a b ∨ X.HsaHB b a := by
  have hla : (pos a).1.1 < n := lt_of_lt_of_eq (pos a).2.1 (fthreads n k)
  have hlb : (pos b).1.1 < n := lt_of_lt_of_eq (pos b).2.1 (fthreads n k)
  by_cases hth : (pos a).1.1 = (pos b).1.1
  · rcases lt_trichotomy (pos a).1.2 (pos b).1.2 with h | h | h
    · exact .inl (.single (.inl ((hpo a b).2 ⟨hth, h⟩)))
    · exact (hne (pos.injective (Subtype.ext (Prod.ext hth h)))).elim
    · exact .inr (.single (.inl ((hpo b a).2 ⟨hth.symm, h⟩)))
  rw [hlab] at hw ha hb
  rcases lab_acc ha with ⟨r, ad, sz, s, sc, hi, hnw, h1, h2⟩ |
      ⟨ad, sz, src, s, sc, hi, -, h1, h2⟩
  · exact (hnw hw).elim
  rw [finstrs hla] at hi
  obtain ⟨rfl, -, ⟨q, hq, hj, rfl⟩ | ⟨hj, rfl⟩⟩ := fst_st hi
  · rcases lab_acc hb with ⟨r', ad', sz', s', sc', hi', -, h1', h2'⟩ |
        ⟨ad', sz', src', s', sc', hi', -, h1', h2'⟩
    · rw [finstrs hlb] at hi'
      obtain ⟨rfl, ⟨q', hq', -, rfl⟩ | ⟨q', hq', hj', rfl⟩⟩ := fst_ld hi'
      · have := Nat.mul_le_mul_right n (show q' + 1 ≤ k by omega)
        rw [Nat.add_mul, Nat.one_mul] at this
        omega
      · exact fcross pos hlab hpo hla hlb hth hq hq' hj hj'
    · rw [finstrs hlb] at hi'
      obtain ⟨rfl, -, ⟨q', -, -, rfl⟩ | ⟨-, rfl⟩⟩ := fst_st hi'
      · exact (hth (by omega)).elim
      · omega
  · rcases lab_acc hb with ⟨r', ad', sz', s', sc', hi', -, h1', h2'⟩ |
        ⟨ad', sz', src', s', sc', hi', -, h1', h2'⟩
    · rw [finstrs hlb] at hi'
      obtain ⟨rfl, ⟨q', hq', -, rfl⟩ | ⟨q', -, -, rfl⟩⟩ := fst_ld hi'
      · have := Nat.mul_le_mul_right n (show q' + 1 ≤ k by omega)
        rw [Nat.add_mul, Nat.one_mul] at this
        omega
      · omega
    · rw [finstrs hlb] at hi'
      obtain ⟨rfl, -, ⟨q', -, -, rfl⟩ | ⟨-, rfl⟩⟩ := fst_st hi'
      · omega
      · exact (hth (by omega)).elim

/-- **Every conflict of the fenced staged block program is ordered by HSA-happens-before**
(every `n`, `k`, launch and candidate of `fstagedP n k`, so every run's,
`cands_of_run`): `fhb_w`, at the writing event of the pair. -/
theorem fstaged_hb {n k : ℕ} {L : Launch} {X : PTX.Cand} (hC : Cands (fstagedP n k) L X)
    {a b : X.E} {ℓ : ℕ} (h : X.Conflict a b ℓ) : X.HsaHB a b ∨ X.HsaHB b a := by
  obtain ⟨-, -, pos, hlab, hpo, -⟩ := hC
  obtain ⟨hne, ha, hb, hw | hw⟩ := h
  · exact fhb_w pos hlab hpo hne hw ha hb
  · exact (fhb_w pos hlab hpo (Ne.symm hne) hw hb ha).symm

/-- **The HSA model's value theorem at the fenced staged block programs** (every
`n`, `k`, launch at which the program is placed, run and Fence-SC order): `amd_value_bar` with
its ordering premise discharged (`fstaged_hb`); the premises left are that the HSA model allows
the run's candidate (`hX`) and that it terminates (`hT`). -/
theorem fstaged_amd_value (n k : ℕ) {L : Launch} (hL : (fstagedP n k).Placed L)
    (R : Run (fstagedP n k) L) (sc : R.1.E → R.1.E → Prop) (hX : (R.cand sc).AMDConsistent)
    (hT : Terminates (R.cand sc)) :
    ∃ (tr : PTX.Interleaving) (e : R.1.E ≃ Fin tr.n), IsInterleaving (R.cand sc) tr e ∧
      RunValues R tr e :=
  amd_value_bar R sc hX hT fun _ _ _ h => fstaged_hb (cands_of_run hL R sc) h

/-- **The mirrored lane `n - 1 - l` is another lane exactly when `2 * l + 1 ≠ n`** (for every `n` and lane `l < n`): at the middle lane of an odd `n`, `l = (n - 1) / 2`, it is
`l` itself, so `fstaged_rf`'s load at `n = 3`, `l = 1` reads its own thread's store. -/
theorem mirror_ne_iff {n l : ℕ} (hl : l < n) : n - 1 - l ≠ l ↔ 2 * l + 1 ≠ n := by omega

/-- **Every candidate of `fstagedP n k` that the HSA model allows reads each staging load from the
mirrored lane's store of its stage** (for every `n`, `k`, candidate
allowed by the HSA model and numbering `pos` of its events by the positions with `Frag.Cands`'
labels and program order): the load at `q * 11 + 6` of the thread `l` reads the staging byte
`k * n + (n - 1 - l)` from the store at `q * 11 + 1` of the thread `n - 1 - l`, the mirrored
lane, another thread exactly when `2 * l + 1 ≠ n` (`mirror_ne_iff`). The store
precedes the load in HSA-happens-before (by program order when `n - 1 - l = l`, else
`fcross_le`), so by the HSA model's laws (`amd_laws`) the load reads neither the initial value
(`noReadStale`) nor a store of an earlier stage, which precedes the store in program order and so
in coherence (`coOrd`, `noReadStale`), nor one of a later stage, which the load precedes
(`fcross_gt`, `noReadFuture`); the other writes are of the output bytes. -/
theorem fstaged_rf {n k : ℕ} {X : PTX.Cand} (pos : X.E ≃ InstrPos (fstagedP n k))
    (hlab : ∀ e, X.lab e = posLabel (fstagedP n k) (pos e))
    (hpo : ∀ e e', X.po e e' ↔ (pos e).1.1 = (pos e').1.1 ∧ (pos e).1.2 < (pos e').1.2)
    (hX : X.AMDConsistent) {l q : ℕ} (hl : l < n) (hq : q < k) {w r : X.E}
    (hw : (pos w).1 = (n - 1 - l, q * 11 + 1)) (hr : (pos r).1 = (l, q * 11 + 6)) :
    X.rf w r (k * n + (n - 1 - l)) := by
  have hV := amd_laws hX
  have hw1 : (pos w).1.1 = n - 1 - l := congrArg Prod.fst hw
  have hw2 : (pos w).1.2 = q * 11 + 1 := congrArg Prod.snd hw
  have hr1 : (pos r).1.1 = l := congrArg Prod.fst hr
  have hr2 : (pos r).1.2 = q * 11 + 6 := congrArg Prod.snd hr
  have hm : n - 1 - l < n := by omega
  have hiw : ((fstagedP n k).instrs (pos w).1.1)[(pos w).1.2]? =
      some (.st (k * n + (n - 1 - l)) 1 (.reg 0) .weak .cta) := by
    rw [hw1, hw2, finstrs hm, fget hq (by norm_num)]
    rfl
  have hir : ((fstagedP n k).instrs (pos r).1.1)[(pos r).1.2]? =
      some (.ld 1 (k * n + (n - 1 - l)) 1 .weak .cta) := by
    rw [hr1, hr2, finstrs hl, fget hq (by norm_num)]
    rfl
  obtain ⟨kw, -, aw, sw⟩ := posLabel_st hiw
  obtain ⟨kr, -, ar, sr⟩ := posLabel_ld hir
  have hW : (X.lab w).IsWrite := by
    rw [hlab]
    exact Or.inl kw
  have hWB : (X.lab w).Byte (k * n + (n - 1 - l)) := by
    rw [hlab]
    exact ⟨Or.inr (Or.inl kw), by omega, by omega⟩
  have hRB : (X.lab r).IsRead ∧ (X.lab r).Byte (k * n + (n - 1 - l)) := by
    rw [hlab]
    exact ⟨Or.inl kr, Or.inl (Or.inl kr), by omega, by omega⟩
  have hwr : X.HsaHB w r := by
    by_cases he : n - 1 - l = l
    · exact .single (.inl ((hpo w r).2 ⟨by omega, by omega⟩))
    · exact fcross_le pos hlab hpo (a := w) (b := r) (by omega) (by omega) (by omega) hq le_rfl
        hw2 hr2
  have hns := hV.noReadStale w r (k * n + (n - 1 - l)) hwr
  by_contra hn
  by_cases hs : ∃ w', X.rf w' r (k * n + (n - 1 - l))
  swap
  · exact hns ⟨hW, hWB, Or.inr ⟨hRB.1, hRB.2, fun w' h => hs ⟨w', h⟩⟩⟩
  obtain ⟨w', hw'⟩ := hs
  obtain ⟨hw'W, -, hw'B, -⟩ := hX.1.1 w' r _ hw'
  have hl' : (pos w').1.1 < n := lt_of_lt_of_eq (pos w').2.1 (fthreads n k)
  have hB' : (posLabel (fstagedP n k) (pos w')).Byte (k * n + (n - 1 - l)) := by
    rw [← hlab]
    exact hw'B
  rcases lab_acc hB' with ⟨_, _, _, _, _, -, hnw, -⟩ | ⟨ad, sz, src, s, sc, hi, -, h1, h2⟩
  · exact hnw (by rw [← hlab]; exact hw'W)
  rw [finstrs hl'] at hi
  obtain ⟨rfl, -, ⟨q', hq', hj, rfl⟩ | ⟨-, rfl⟩⟩ := fst_st hi
  · have ht : (pos w').1.1 = n - 1 - l := by omega
    rcases lt_trichotomy q' q with h | h | h
    · exact hns ⟨hW, hWB, Or.inl ⟨w', hw', hV.coOrd w' w hw'W hW ⟨_, hw'B, hWB⟩
        (.single (.inl ((hpo w' w).2 ⟨by omega, by omega⟩)))⟩⟩
    · obtain rfl : w' = w := pos.injective (Subtype.ext (Prod.ext (by omega) (by omega)))
      exact hn hw'
    · refine hV.noReadFuture r w' (k * n + (n - 1 - l)) ?_ hw'
      by_cases he : n - 1 - l = l
      · exact .single (.inl ((hpo r w').2 ⟨by omega, by omega⟩))
      · exact fcross_gt pos hlab hpo (a := w') (b := r) (by omega) (by omega) (by omega) hq h
          hj hr2
  · omega

/-- `fstagedP n k` with the initial bytes `ι` (for every `n`, `k` and `ι`): the same threads,
places and bytes. -/
def fstagedI (n k : ℕ) (ι : ℕ → UInt8) : Litmus := { fstagedP n k with init := ι }

/-- **Every run of the fenced staged block program that the HSA model allows returns at each
staging load the byte that the mirrored lane's store of its stage wrote** (for
every `n`, `k`, initial bytes `ι`, launch at which the program is placed, run, and Fence-SC order
at which the HSA model allows the run's candidate): in a numbering of the run's events by the
positions with `Frag.Cands`' labels and program order (`cands_of_run`), the load at `q * 11 + 6`
of the thread `l` reads the staging byte `k * n + (n - 1 - l)` from the store at `q * 11 + 1` of
the thread `n - 1 - l` (`fstaged_rf`), the mirrored lane, another thread exactly when
`2 * l + 1 ≠ n` (`mirror_ne_iff`; at `n = 3` the lane `1` reads its own store), so its reply byte
there is the byte that store wrote (`Frag.reply_rf`). Which byte the store wrote is not stated:
the chase of the registers is done at the witness runs only (`fstaged_value_witness`). -/
theorem fstaged_reads {n k : ℕ} {ι : ℕ → UInt8} {L : Launch} (hL : (fstagedI n k ι).Placed L)
    (R : Run (fstagedI n k ι) L) (sc : R.1.E → R.1.E → Prop) (hX : (R.cand sc).AMDConsistent) :
    ∃ pos : R.1.E ≃ InstrPos (fstagedI n k ι),
      (∀ e, (R.cand sc).lab e = posLabel (fstagedI n k ι) (pos e)) ∧
      (∀ e e', R.1.po e e' ↔ (pos e).1.1 = (pos e').1.1 ∧ (pos e).1.2 < (pos e').1.2) ∧
      ∀ {l q : ℕ}, l < n → q < k → ∀ {w r : R.1.E}, (pos w).1 = (n - 1 - l, q * 11 + 1) →
        (pos r).1 = (l, q * 11 + 6) → R.1.rf w r (k * n + (n - 1 - l)) ∧
          replyByte R r (k * n + (n - 1 - l)) = writeByte R w (k * n + (n - 1 - l)) := by
  obtain ⟨-, -, pos, hlab, hpo, -⟩ := cands_of_run hL R sc
  refine ⟨pos, hlab, hpo, fun {l q} hl hq {w r} hw hr => ?_⟩
  have h : R.1.rf w r (k * n + (n - 1 - l)) :=
    fstaged_rf (n := n) (k := k) (X := R.cand sc) pos hlab hpo hX hl hq hw hr
  exact ⟨h, reply_rf R h⟩

/-! ### Runs at two threads: the unfenced program's race and the fenced program's published value

B321: the witness that `fstaged_amd_value`'s premises hold at a run; the
unfenced program's stale read is in the next section (`staged_stale`). -/

/-- The positions of a program of two threads of `m` instructions each, numbered in lockstep: the
position `j` of the thread `a` is `2 * j + a` (for every such program). -/
def lock2 (P : Litmus) (hl : P.threads.length = 2) {m : ℕ}
    (hP : ∀ a < 2, (P.instrs a).length = m) : Fin (2 * (m + 1)) ≃ InstrPos P where
  toFun i := ⟨(i.val % 2, i.val / 2), by
    have hi := i.isLt
    have h1 : i.val % 2 < 2 := Nat.mod_lt _ (by norm_num)
    have h2 : (P.instrs (i.val % 2)).length = m := hP _ h1
    show i.val % 2 < P.threads.length ∧ i.val / 2 ≤ (P.instrs (i.val % 2)).length
    constructor <;> omega⟩
  invFun p := ⟨2 * p.1.2 + p.1.1, by
    have h1 : p.1.1 < 2 := hl ▸ p.2.1
    have h2 : p.1.2 ≤ m := hP _ h1 ▸ p.2.2
    omega⟩
  left_inv i := Fin.ext (show 2 * (i.val / 2) + i.val % 2 = i.val by omega)
  right_inv p := by
    have h1 : p.1.1 < 2 := hl ▸ p.2.1
    apply Subtype.ext
    apply Prod.ext
    · show (2 * p.1.2 + p.1.1) % 2 = p.1.1
      omega
    · show (2 * p.1.2 + p.1.1) / 2 = p.1.2
      omega

/-- The lockstep numbering extends program order (for every program of two threads of `m`
instructions each). -/
theorem lock2_po (P : Litmus) (hl : P.threads.length = 2) {m : ℕ}
    (hP : ∀ a < 2, (P.instrs a).length = m) (p q : InstrPos P) (h : PosPo P p q) :
    (lock2 P hl hP).symm p < (lock2 P hl hP).symm q := by
  obtain ⟨h1, h2⟩ := h
  show 2 * p.1.2 + p.1.1 < 2 * q.1.2 + q.1.1
  omega

/-- Each thread of `stagedP 2 k` has `k * 7 + 1` instructions (every `k`). -/
theorem s2len (k : ℕ) : ∀ a < 2, ((stagedP 2 k).instrs a).length = k * 7 + 1 :=
  fun _ ha => by rw [sinstrs ha, stlen]

/-- **The unfenced staged block program has runs, and `hrace` fails at each** (B321; two
examples, `stagedP 2 1` and `stagedP 2 2` at `lbL`): the candidate of the lockstep numbering
(`lock2`, `lin_cands`) is a run's (`run_of_cands`), and `staged_no_hrace` holds at it, so
`staged_no_hrace` is not vacuous. -/
theorem staged_races :
    (∃ (R : Run (stagedP 2 1) lbL) (sc : R.1.E → R.1.E → Prop),
      ¬ ∀ a b ℓ, (R.cand sc).Conflict a b ℓ → (R.cand sc).HsaHB a b ∨ (R.cand sc).HsaHB b a) ∧
    ∃ (R : Run (stagedP 2 2) lbL) (sc : R.1.E → R.1.E → Prop),
      ¬ ∀ a b ℓ, (R.cand sc).Conflict a b ℓ → (R.cand sc).HsaHB a b ∨ (R.cand sc).HsaHB b a := by
  have h : ∀ k, 1 ≤ k → (stagedP 2 k).Placed lbL → (stagedP 2 k).InBounds →
      ∃ (R : Run (stagedP 2 k) lbL) (sc : R.1.E → R.1.E → Prop),
        ¬ ∀ a b ℓ, (R.cand sc).Conflict a b ℓ →
          (R.cand sc).HsaHB a b ∨ (R.cand sc).HsaHB b a := by
    intro k hk hL hB
    obtain ⟨R, sc, -⟩ :=
      run_of_cands (lin_cands hL hB _ (lock2_po (stagedP 2 k) (sthreads 2 k) (s2len k)))
    exact ⟨R, sc, staged_no_hrace le_rfl hk hL R sc⟩
  exact ⟨h 1 le_rfl (by decide +kernel) (by decide +kernel),
    h 2 (by norm_num) (by decide +kernel) (by decide +kernel)⟩

/-- Each thread of `fstagedP 2 k` has `k * 11 + 1` instructions (every `k`). -/
theorem f2len (k : ℕ) : ∀ a < 2, ((fstagedP 2 k).instrs a).length = k * 11 + 1 :=
  fun _ ha => by rw [finstrs ha, ftlen]

/-- The lockstep interleaving of `fstagedP 2 k`: its positions numbered by `lock2`, with the
dependencies of `Frag.Cands` (`linTr`; every `k`). -/
abbrev fT (k : ℕ) : PTX.Interleaving :=
  linTr (fstagedP 2 k) (lock2 (fstagedP 2 k) (fthreads 2 k) (f2len k)).symm

/-- A run of `P` at `L` that publishes a value under the HSA model: the model allows its
candidate, it terminates, a byte that a write `w` of one thread writes is read from `w` by a read
`r` of another thread after a barrier wait `W` of the reader's (reads-from, `Cand.rf`), and
`amd_value_bar`'s conclusion holds at it. -/
def RunPublishes (P : Litmus) (L : Launch) : Prop :=
  ∃ (R : Run P L) (sc : R.1.E → R.1.E → Prop), (R.cand sc).AMDConsistent ∧
    Terminates (R.cand sc) ∧
    (∃ (w r W : R.1.E) (ℓ : ℕ), (R.cand sc).rf w r ℓ ∧
      ¬ ((R.cand sc).lab w).SameThread ((R.cand sc).lab r) ∧
      ((R.cand sc).lab W).kind = .barWait ∧ (R.cand sc).po W r) ∧
    ∃ (tr : PTX.Interleaving) (e : R.1.E ≃ Fin tr.n), IsInterleaving (R.cand sc) tr e ∧
      RunValues R tr e

/-- **A run of `fstagedP 2 k` publishes a value** (for every `k` at which the program is placed
at `lbL` and in bounds and its lockstep interleaving `fT k` has each barrier wait after the
arrives it waits for (`hsw`), each thread arriving at each wait's barrier and phase (`htid`,
`hu`) and a cross-thread reads-from edge after a wait (`hrf`, `hth`, `hW`, `hWr`); each is
decided at `k = 1` and `k = 2` in `fstaged_witness`): the lockstep candidate is a run's
(`run_of_cands`); it is valid and its dependencies are of one thread, so it is SC-consistent
and allowed by the HSA model (`SCConsistent.amdConsistent`); it terminates
(`terminates_of_time_dep` at the position in the trace); and `fstaged_amd_value` applies. -/
theorem fwit (k : ℕ) (hB : (fstagedP 2 k).InBounds) (hP : (fstagedP 2 k).Placed lbL)
    (hsw : ∀ a b : Fin (fT k).n, (fT k).toCand.BarSW a b → a < b)
    (htid : ∀ x, ((fT k).lab x).tid ∈ ([(0, 0, 0, 0), (0, 0, 0, 1)] : List (ℕ × ℕ × ℕ × ℕ)))
    (hu : ∀ b, ((fT k).lab b).kind = .barWait →
      ∀ t ∈ ([(0, 0, 0, 0), (0, 0, 0, 1)] : List (ℕ × ℕ × ℕ × ℕ)), ∃ a,
        ((fT k).lab a).kind = .barArrive ∧ ((fT k).lab a).tid = t ∧
          ((fT k).lab a).bar = ((fT k).lab b).bar ∧ ((fT k).lab a).phase = ((fT k).lab b).phase)
    (w r W : Fin (fT k).n) (ℓ : ℕ) (hrf : (fT k).LastWrite w r ℓ)
    (hth : ¬ ((fT k).lab w).SameThread ((fT k).lab r)) (hW : ((fT k).lab W).kind = .barWait)
    (hWr : W < r ∧ ((fT k).lab W).SameThread ((fT k).lab r)) : RunPublishes (fstagedP 2 k) lbL := by
  obtain ⟨R, sc, ⟨i⟩⟩ :=
    run_of_cands (lin_cands hP hB _ (lock2_po (fstagedP 2 k) (fthreads 2 k) (f2len k)))
  have hv : (fT k).Valid := ⟨fun _ _ h => h.1.1, fun _ _ h => h.1.1, hsw⟩
  have hX := i.amdConsistent.1 ((PTX.Interleaving.scConsistent_iff hv).2
    ⟨fun _ _ h => h.1.2, fun _ _ h => h.1.2⟩).amdConsistent
  have hbn : ∀ a b : Fin (fT k).n, (fT k).toCand.BarNeeds a b → a.val < b.val := by
    rintro a b (h | ⟨hk, x, -, hx, -⟩)
    · exact hsw a b h
    · exact (hx (hu b hk _ (htid x))).elim
  have hT : Terminates (R.cand sc) :=
    terminates_of_time_dep i (fun a => a.val) (fun _ _ h => h.1) (fun _ _ _ h => h.1) hbn
      (fun _ _ h => h.1.1) (fun _ _ h => h.1.1)
  have hl : ∀ c, (R.cand sc).lab (i.e.symm c) = (fT k).lab c := fun c => by
    rw [← i.lab, i.e.apply_symm_apply]
  refine ⟨R, sc, hX, hT, ⟨i.e.symm w, i.e.symm r, i.e.symm W, ℓ, ?_, ?_, ?_, ?_⟩,
    fstaged_amd_value 2 k hP R sc hX hT⟩
  · exact (i.rf _ _ ℓ).1 (by rw [i.e.apply_symm_apply, i.e.apply_symm_apply]; exact hrf)
  · rw [hl, hl]
    exact hth
  · rw [hl]
    exact hW
  · exact (i.po _ _).1 (by rw [i.e.apply_symm_apply, i.e.apply_symm_apply]; exact hWr)

/-- **The completion witness of `fstaged_amd_value`** (B321; two examples,
`fstagedP 2 1` and `fstagedP 2 2` at `lbL`, every premise discharged): `fwit`, its conditions
decided. In the lockstep run thread 0's first staging store (the event 2, the byte `2 * k`) is
read by thread 1's first staging load (the event 13), after thread 1's first wait (the event 9);
the two threads' release fences, arrives, waits and acquire fences (the events 4 to 11) order
them (`fstaged_hb`). -/
theorem fstaged_witness : RunPublishes (fstagedP 2 1) lbL ∧ RunPublishes (fstagedP 2 2) lbL := by
  constructor
  · refine fwit 1 (by decide +kernel) (by decide +kernel) ?_ (by decide +kernel)
      (by decide +kernel) ⟨2, by decide⟩ ⟨13, by decide⟩ ⟨9, by decide⟩ 2 ?_ (by decide +kernel)
      (by decide +kernel) (by decide +kernel)
    · unfold PTX.Cand.BarSW PTX.Label.SameCta PTX.Label.SameCluster
      decide +kernel
    · refine ⟨by decide, ?_, ?_, ?_, ?_, ?_⟩ <;> (try unfold PTX.Label.Byte) <;>
        (try unfold PTX.Label.IsMem) <;> (try unfold PTX.Label.IsWrite) <;>
        (try unfold PTX.Label.IsRead) <;> decide +kernel
  · refine fwit 2 (by decide +kernel) (by decide +kernel) ?_ (by decide +kernel)
      (by decide +kernel) ⟨2, by decide⟩ ⟨13, by decide⟩ ⟨9, by decide⟩ 4 ?_ (by decide +kernel)
      (by decide +kernel) (by decide +kernel)
    · unfold PTX.Cand.BarSW PTX.Label.SameCta PTX.Label.SameCluster
      decide +kernel
    · refine ⟨by decide, ?_, ?_, ?_, ?_, ?_⟩ <;> (try unfold PTX.Label.Byte) <;>
        (try unfold PTX.Label.IsMem) <;> (try unfold PTX.Label.IsWrite) <;>
        (try unfold PTX.Label.IsRead) <;> decide +kernel

/-! ### The unfenced program's stale read, which the HSA model allows

B321 (R182-M1's rest): `staged_races` shows only that the ordering premise fails at the unfenced
runs. `staged_stale` gives a run of `stagedP 2 1` and one of `stagedP 2 2` whose candidates the
HSA model allows, that terminate, and in which the thread 0's load of the thread 1's staging byte,
after the thread 0's barrier wait, reads the initial value although the thread 1 stored the byte
before its arrive at that barrier phase. -/

/-- **The HSA clauses admit the candidate of an interleaving whose happens-before steps follow the
trace** (for every interleaving `tr` whose `Cand.HsaStep` steps go forwards in trace order):
reads-from, coherence and from-reads follow trace order in the candidate of `tr`
(`Interleaving.toCand`, `Interleaving.fr_lt`), so neither happens-before nor the order of a byte
has a cycle, and no clause is broken. Barrier synchronization (`Cand.BarSW`) need not follow the
trace: without fences it is not HSA-happens-before. -/
theorem amd_of_trace {tr : PTX.Interleaving} (h : ∀ a b, tr.toCand.HsaStep a b → a < b) :
    tr.toCand.AMDConsistent := by
  have hb : ∀ {a b}, tr.toCand.HsaHB a b → a < b := fun hab => tr.lt_of_transGen h hab
  have hfr : ∀ {r w ℓ}, r ≠ w → tr.toCand.ReadsBefore r w ℓ → r < w :=
    fun hne hr => tr.fr_lt ⟨hne, _, hr⟩
  have hloc : ∀ ℓ a b, tr.toCand.HsaLocStep ℓ a b → a < b := by
    rintro ℓ a b ⟨-, -, h | h | h | ⟨e, h⟩⟩
    · exact hb h
    · exact h.1
    · exact h.1
    · exact hfr e h
  refine ⟨tr.wellFormed, fun w w' hne hw₁ hw₂ _ =>
      (lt_or_gt_of_ne hne).imp (fun h => ⟨h, hw₁, hw₂⟩) (fun h => ⟨h, hw₂, hw₁⟩),
    fun w w' hc hb' => lt_asymm hc.1 (hb hb'), fun a h => lt_irrefl a (hb h),
    ⟨fun r w ℓ h hrf => lt_asymm hrf.1 (hb h), fun w r ℓ h hr => ?_⟩,
    ⟨fun _ w _ hc => lt_irrefl w hc.1,
      fun _ a b c _ _ _ hab hbc => ⟨hab.1.trans hbc.1, hab.2.1, hbc.2.2⟩⟩,
    fun ℓ a hc => lt_irrefl a (tr.lt_of_transGen (hloc ℓ) hc), ?_⟩
  · by_cases e : r = w
    · subst e
      exact lt_irrefl r (hb h)
    · exact lt_asymm (hb h) (hfr e hr)
  · rintro r w - - - - - - ⟨ℓ, hrf⟩ ℓ' hr
    exact lt_asymm hrf.1 (hfr (ne_of_gt hrf.1) hr)

/-- The order of `ahead`: the place `t` holds the number `2 * t` below the place 5, the number
`2 * (t - 5) + 1` from 5 to 9, and `t` from 10 on. -/
def aheadF (t : ℕ) : ℕ := if t < 5 then 2 * t else if t < 10 then 2 * (t - 5) + 1 else t

/-- The place of the number `s` in the order of `ahead` (`aheadF`'s inverse). -/
def aheadG (s : ℕ) : ℕ := if s < 10 then (if s % 2 = 0 then s / 2 else 5 + s / 2) else s

/-- `aheadG` undoes `aheadF` (every place). -/
theorem aheadG_F (t : ℕ) : aheadG (aheadF t) = t := by
  unfold aheadF
  split_ifs <;> (unfold aheadG; split_ifs <;> omega)

/-- `aheadF` undoes `aheadG` (every number). -/
theorem aheadF_G (s : ℕ) : aheadF (aheadG s) = s := by
  unfold aheadG
  split_ifs <;> (unfold aheadF; split_ifs <;> omega)

/-- The permutation of `Fin N` (for every `N ≥ 10`) that lists the even numbers below 10, then the
odd numbers below 10, then the numbers from 10 in order (`aheadF`, `aheadG`). -/
def ahead (N : ℕ) (hN : 10 ≤ N) : Fin N ≃ Fin N where
  toFun t := ⟨aheadF t.val, by have := t.isLt; unfold aheadF; split_ifs <;> omega⟩
  invFun s := ⟨aheadG s.val, by have := s.isLt; unfold aheadG; split_ifs <;> omega⟩
  left_inv t := Fin.ext (aheadG_F t.val)
  right_inv s := Fin.ext (aheadF_G s.val)

/-- The numbering of `stagedP 2 k`'s positions (every `k ≥ 1`) in which the thread 0's first five
positions, its load of the thread 1's staging byte the fifth, precede the thread 1's first five,
and the rest are in lockstep: `lock2`'s numbering after `ahead`. -/
abbrev sE (k : ℕ) (hk : 1 ≤ k) : InstrPos (stagedP 2 k) ≃ Fin (2 * (k * 7 + 1 + 1)) :=
  (lock2 (stagedP 2 k) (sthreads 2 k) (s2len k)).symm.trans (ahead _ (by omega)).symm

/-- `sE` extends program order (every `k ≥ 1`). -/
theorem sE_po (k : ℕ) (hk : 1 ≤ k) (p q : InstrPos (stagedP 2 k)) (h : PosPo _ p q) :
    sE k hk p < sE k hk q := by
  have h1 : p.1.1 < 2 := lt_of_lt_of_eq p.2.1 (sthreads 2 k)
  obtain ⟨h2, h3⟩ := h
  show aheadG (2 * p.1.2 + p.1.1) < aheadG (2 * q.1.2 + q.1.1)
  unfold aheadG
  split_ifs <;> omega

/-- The interleaving of `stagedP 2 k` in the numbering `sE` (every `k ≥ 1`; `linTr`). -/
abbrev sT (k : ℕ) (hk : 1 ≤ k) : PTX.Interleaving := linTr (stagedP 2 k) (sE k hk)

/-- The time of the event `c` of `sT k hk`: the lockstep number (`lock2`) of its position. -/
def sτ (k : ℕ) (hk : 1 ≤ k) (c : Fin (sT k hk).n) : ℕ :=
  2 * ((sE k hk).symm c).1.2 + ((sE k hk).symm c).1.1

/-- A run of `P` at `L` with a stale cross-thread read that the HSA model allows: the model allows
its candidate, it terminates, and a read `r` reads a byte `ℓ` from the initial value
(`Cand.ReadsInit`), though a write `w` of another thread writes `ℓ` before, in its program order,
an arrive `A` that synchronizes (`Cand.BarSW`: the same barrier and phase) with a barrier wait `W`
before `r` in the reader's program order. -/
def RunStale (P : Litmus) (L : Launch) : Prop :=
  ∃ (R : Run P L) (sc : R.1.E → R.1.E → Prop), (R.cand sc).AMDConsistent ∧
    Terminates (R.cand sc) ∧
    ∃ (w A W r : R.1.E) (ℓ : ℕ), (R.cand sc).ReadsInit r ℓ ∧ ((R.cand sc).lab w).IsWrite ∧
      ((R.cand sc).lab w).Byte ℓ ∧ ¬ ((R.cand sc).lab w).SameThread ((R.cand sc).lab r) ∧
      (R.cand sc).po w A ∧ (R.cand sc).BarSW A W ∧ (R.cand sc).po W r

/-- **`RunStale`'s facts at a run whose candidate is isomorphic to `sT k hk`** (for every program,
launch, run, Fence-SC order and isomorphism `i`, and every `k ≥ 1` with `swit`'s conditions): the
HSA-happens-before of `sT k hk` is program order (`staged_step_po`), which follows the trace, so
the HSA model allows the candidate (`amd_of_trace`); it terminates, by the time `sτ`, along which
program order, the dependencies, the barrier waits and reads-from go forwards
(`terminates_of_time_dep`); and the events `w`, `A`, `W`, `r` keep their facts through `i`. -/
theorem stale_iso (k : ℕ) (hk : 1 ≤ k) {P : Litmus} {L : Launch} {R : Run P L}
    {sc : R.1.E → R.1.E → Prop} (i : (R.cand sc).Iso (sT k hk).toCand)
    (hB : (stagedP 2 k).InBounds) (hP : (stagedP 2 k).Placed lbL)
    (hsw : ∀ a b : Fin (sT k hk).n, (sT k hk).toCand.BarSW a b → sτ k hk a < sτ k hk b)
    (htid : ∀ x, ((sT k hk).lab x).tid ∈ ([(0, 0, 0, 0), (0, 0, 0, 1)] : List (ℕ × ℕ × ℕ × ℕ)))
    (hu : ∀ b, ((sT k hk).lab b).kind = .barWait →
      ∀ t ∈ ([(0, 0, 0, 0), (0, 0, 0, 1)] : List (ℕ × ℕ × ℕ × ℕ)), ∃ a,
        ((sT k hk).lab a).kind = .barArrive ∧ ((sT k hk).lab a).tid = t ∧
          ((sT k hk).lab a).bar = ((sT k hk).lab b).bar ∧
          ((sT k hk).lab a).phase = ((sT k hk).lab b).phase)
    (hx : ∀ c d : Fin (sT k hk).n, c < d → sτ k hk d ≤ sτ k hk c → ((sT k hk).lab c).IsWrite →
      ((sT k hk).lab c).addr + ((sT k hk).lab c).size ≤ ((sT k hk).lab d).addr ∨
        ((sT k hk).lab d).addr + ((sT k hk).lab d).size ≤ ((sT k hk).lab c).addr)
    (w A W r : Fin (sT k hk).n) (ℓ : ℕ)
    (hr : ((sT k hk).lab r).IsRead ∧ ((sT k hk).lab r).Byte ℓ ∧
      ∀ w', w' < r → ((sT k hk).lab w').IsWrite → ¬ ((sT k hk).lab w').Byte ℓ)
    (hw : ((sT k hk).lab w).IsWrite ∧ ((sT k hk).lab w).Byte ℓ)
    (hth : ¬ ((sT k hk).lab w).SameThread ((sT k hk).lab r))
    (hwA : w < A ∧ ((sT k hk).lab w).SameThread ((sT k hk).lab A))
    (hAW : (sT k hk).toCand.BarSW A W)
    (hWr : W < r ∧ ((sT k hk).lab W).SameThread ((sT k hk).lab r)) :
    (R.cand sc).AMDConsistent ∧ Terminates (R.cand sc) ∧ (R.cand sc).ReadsInit (i.e.symm r) ℓ ∧
      ((R.cand sc).lab (i.e.symm w)).IsWrite ∧ ((R.cand sc).lab (i.e.symm w)).Byte ℓ ∧
      ¬ ((R.cand sc).lab (i.e.symm w)).SameThread ((R.cand sc).lab (i.e.symm r)) ∧
      (R.cand sc).po (i.e.symm w) (i.e.symm A) ∧ (R.cand sc).BarSW (i.e.symm A) (i.e.symm W) ∧
      (R.cand sc).po (i.e.symm W) (i.e.symm r) := by
  have he := sE_po k hk
  obtain ⟨-, -, pos, hlab, -⟩ := lin_cands hP hB _ he
  have hX := i.amdConsistent.1 (amd_of_trace fun _ _ h => (staged_step_po pos hlab h).1)
  have hpoτ : ∀ a b, (sT k hk).toCand.po a b → sτ k hk a < sτ k hk b := by
    rintro a b ⟨hab, hth'⟩
    have hs := (sameThread_iff hP ((sE k hk).symm a) ((sE k hk).symm b)).1 hth'
    show 2 * ((sE k hk).symm a).1.2 + ((sE k hk).symm a).1.1 <
      2 * ((sE k hk).symm b).1.2 + ((sE k hk).symm b).1.1
    rcases lt_trichotomy ((sE k hk).symm a).1.2 ((sE k hk).symm b).1.2 with h | h | h
    · omega
    · exact absurd ((sE k hk).symm.injective (Subtype.ext (Prod.ext hs h))) (ne_of_lt hab)
    · have e1 : (sE k hk) ((sE k hk).symm b) = b := (sE k hk).apply_symm_apply b
      have e2 : (sE k hk) ((sE k hk).symm a) = a := (sE k hk).apply_symm_apply a
      have := he _ _ ⟨hs.symm, h⟩
      rw [e1, e2] at this
      exact absurd hab (not_lt.2 this.le)
  have hrf : ∀ a b ℓ, (sT k hk).toCand.rf a b ℓ → sτ k hk a < sτ k hk b := by
    intro a b ℓ h
    by_contra hn
    obtain ⟨-, h1, h2⟩ := h.2.2.1
    obtain ⟨-, h3, h4⟩ := h.2.2.2.2.1
    rcases hx a b h.1 (not_lt.1 hn) h.2.1 with h5 | h5 <;> omega
  have hbn : ∀ a b, (sT k hk).toCand.BarNeeds a b → sτ k hk a < sτ k hk b := by
    rintro a b (h | ⟨hk', x, -, hx', -⟩)
    · exact hsw a b h
    · exact (hx' (hu b hk' _ (htid x))).elim
  have hT : Terminates (R.cand sc) :=
    terminates_of_time_dep i (sτ k hk) hpoτ hrf hbn (fun a b h => hpoτ a b h.1)
      (fun a b h => hpoτ a b h.1)
  have hl : ∀ c, (R.cand sc).lab (i.e.symm c) = (sT k hk).lab c := fun c => by
    rw [← i.lab, i.e.apply_symm_apply]
  refine ⟨hX, hT, ⟨?_, ?_, fun w' h' => ?_⟩, ?_, ?_, ?_, ?_, ?_, ?_⟩
  · rw [hl]
    exact hr.1
  · rw [hl]
    exact hr.2.1
  · have h'' : (sT k hk).LastWrite (i.e w') r ℓ := by
      have := (i.rf _ _ ℓ).2 h'
      rwa [i.e.apply_symm_apply] at this
    exact hr.2.2 _ h''.1 h''.2.1 h''.2.2.1
  · rw [hl]
    exact hw.1
  · rw [hl]
    exact hw.2
  · rw [hl, hl]
    exact hth
  · exact (i.po _ _).1 (by rw [i.e.apply_symm_apply, i.e.apply_symm_apply]; exact hwA)
  · unfold PTX.Cand.BarSW at hAW ⊢
    rw [hl, hl]
    exact hAW
  · exact (i.po _ _).1 (by rw [i.e.apply_symm_apply, i.e.apply_symm_apply]; exact hWr)

/-- **A run of `stagedP 2 k` reads a stale value that the HSA model allows** (for every `k ≥ 1` at
which the program is placed at `lbL` and in bounds, the barrier synchronization of `sT k hk` goes
forwards in the time `sτ` (`hsw`), each thread arrives at each wait's barrier and phase (`htid`,
`hu`), each write and each later event of `sT k hk` that precedes it in the time access disjoint
bytes (`hx`), `r` reads `ℓ` and no write before it in the trace writes `ℓ` (`hr`), and the events
`w`, `A`, `W` are as `RunStale` asks (`hw` to `hWr`); each is
decided at `k = 1` and `k = 2` in `staged_stale`): the candidate of `sT k hk` is a run's
(`run_of_cands`), and `stale_iso` holds at it: the HSA model allows it and it terminates. -/
theorem swit (k : ℕ) (hk : 1 ≤ k) (hB : (stagedP 2 k).InBounds) (hP : (stagedP 2 k).Placed lbL)
    (hsw : ∀ a b : Fin (sT k hk).n, (sT k hk).toCand.BarSW a b → sτ k hk a < sτ k hk b)
    (htid : ∀ x, ((sT k hk).lab x).tid ∈ ([(0, 0, 0, 0), (0, 0, 0, 1)] : List (ℕ × ℕ × ℕ × ℕ)))
    (hu : ∀ b, ((sT k hk).lab b).kind = .barWait →
      ∀ t ∈ ([(0, 0, 0, 0), (0, 0, 0, 1)] : List (ℕ × ℕ × ℕ × ℕ)), ∃ a,
        ((sT k hk).lab a).kind = .barArrive ∧ ((sT k hk).lab a).tid = t ∧
          ((sT k hk).lab a).bar = ((sT k hk).lab b).bar ∧
          ((sT k hk).lab a).phase = ((sT k hk).lab b).phase)
    (hx : ∀ c d : Fin (sT k hk).n, c < d → sτ k hk d ≤ sτ k hk c → ((sT k hk).lab c).IsWrite →
      ((sT k hk).lab c).addr + ((sT k hk).lab c).size ≤ ((sT k hk).lab d).addr ∨
        ((sT k hk).lab d).addr + ((sT k hk).lab d).size ≤ ((sT k hk).lab c).addr)
    (w A W r : Fin (sT k hk).n) (ℓ : ℕ)
    (hr : ((sT k hk).lab r).IsRead ∧ ((sT k hk).lab r).Byte ℓ ∧
      ∀ w', w' < r → ((sT k hk).lab w').IsWrite → ¬ ((sT k hk).lab w').Byte ℓ)
    (hw : ((sT k hk).lab w).IsWrite ∧ ((sT k hk).lab w).Byte ℓ)
    (hth : ¬ ((sT k hk).lab w).SameThread ((sT k hk).lab r))
    (hwA : w < A ∧ ((sT k hk).lab w).SameThread ((sT k hk).lab A))
    (hAW : (sT k hk).toCand.BarSW A W)
    (hWr : W < r ∧ ((sT k hk).lab W).SameThread ((sT k hk).lab r)) :
    RunStale (stagedP 2 k) lbL := by
  obtain ⟨R, sc, ⟨i⟩⟩ := run_of_cands (lin_cands hP hB _ (sE_po k hk))
  obtain ⟨hX, hT, h⟩ := stale_iso k hk i hB hP hsw htid hu hx w A W r ℓ hr hw hth hwA hAW hWr
  exact ⟨R, sc, hX, hT, _, _, _, _, ℓ, h⟩

/-- **The unfenced staged block program's stale read, which the HSA model allows** (B321, R182-M1's
rest; two examples, `stagedP 2 1` and `stagedP 2 2` at `lbL`, every premise discharged): `swit`,
its conditions decided. In the numbering `sE` the thread 0's load of the staging byte `2 * k + 1`
(the event 4, its position 4) comes after its first barrier wait (the event 3) and before the
thread 1's store of that byte (the event 6, the thread 1's position 1), which precedes the thread
1's first arrive (the event 7, of the wait's barrier and phase); so the load reads the initial
value (`Cand.ReadsInit`). The candidate is allowed by the HSA model and terminates. A candidate,
not the values: every byte of `stagedP` is `0` at the start and the thread 1 stores the input byte
it loaded, so the stale and the published values are both `0`; the read's source, the initial
value and not the thread 1's store, is what differs from `fstaged_witness`, whose read is from the
other thread's store. -/
theorem staged_stale : RunStale (stagedP 2 1) lbL ∧ RunStale (stagedP 2 2) lbL := by
  constructor
  · refine swit 1 le_rfl (by decide +kernel) (by decide +kernel) ?_ (by decide +kernel)
      (by decide +kernel) ?_ ⟨6, by decide⟩ ⟨7, by decide⟩ ⟨3, by decide⟩ ⟨4, by decide⟩ 3 ?_ ?_
      (by decide +kernel) (by decide +kernel) ?_ (by decide +kernel)
    · unfold PTX.Cand.BarSW PTX.Label.SameCta PTX.Label.SameCluster
      decide +kernel
    · unfold PTX.Label.IsWrite
      decide +kernel
    · refine ⟨?_, ?_, ?_⟩
      · unfold PTX.Label.IsRead
        decide +kernel
      all_goals
        unfold PTX.Label.Byte PTX.Label.IsMem PTX.Label.IsWrite PTX.Label.IsRead
        decide +kernel
    · unfold PTX.Label.Byte PTX.Label.IsMem PTX.Label.IsWrite PTX.Label.IsRead
      decide +kernel
    · unfold PTX.Cand.BarSW PTX.Label.SameCta PTX.Label.SameCluster
      decide +kernel
  · refine swit 2 (by norm_num) (by decide +kernel) (by decide +kernel) ?_ (by decide +kernel)
      (by decide +kernel) ?_ ⟨6, by decide⟩ ⟨7, by decide⟩ ⟨3, by decide⟩ ⟨4, by decide⟩ 5 ?_ ?_
      (by decide +kernel) (by decide +kernel) ?_ (by decide +kernel)
    · unfold PTX.Cand.BarSW PTX.Label.SameCta PTX.Label.SameCluster
      decide +kernel
    · unfold PTX.Label.IsWrite
      decide +kernel
    · refine ⟨?_, ?_, ?_⟩
      · unfold PTX.Label.IsRead
        decide +kernel
      all_goals
        unfold PTX.Label.Byte PTX.Label.IsMem PTX.Label.IsWrite PTX.Label.IsRead
        decide +kernel
    · unfold PTX.Label.Byte PTX.Label.IsMem PTX.Label.IsWrite PTX.Label.IsRead
      decide +kernel
    · unfold PTX.Cand.BarSW PTX.Label.SameCta PTX.Label.SameCluster
      decide +kernel

/-! ### The stale read's value

B321 (audit 183 item 6): every byte of `stagedP` is `0` at the start, so in `staged_stale` the
stale value and the value the thread 1 stored are both `0`. `stagedV k` starts with its input
bytes `1`. In its run numbered by `sE`, the thread 0's load of the staging byte `2 * k + 1`
returns the initial `0` (`replyByte`), while the thread 1's store of that byte, before its arrive,
wrote the `1` it had loaded from its input byte `1` (`writeByte`). -/

/-- `stagedP 2 k` with its input bytes `1` at the start (every `k`): the same threads, places and
bytes, the initial value `1` below the byte `2 * k` (the input bytes) and `0` from it (the staging
and output bytes). -/
def stagedV (k : ℕ) : Litmus := { stagedP 2 k with init := fun ℓ => if ℓ < 2 * k then 1 else 0 }

/-- `sE`'s inverse as a numbering of the positions of `stagedV k`, whose threads are those of
`stagedP 2 k` (every `k ≥ 1`). -/
abbrev sV (k : ℕ) (hk : 1 ≤ k) : (sT k hk).toCand.E ≃ InstrPos (stagedV k) := (sE k hk).symm

/-- A run of `P` at `L` with a stale cross-thread read of a byte whose value another thread's
earlier store changed: `RunStale`'s run and events, where the read `r` reads `ℓ` and returns the
initial value there (`replyByte`), and the write `w` writes at `ℓ` a value other than it
(`writeByte`). -/
def RunStaleValue (P : Litmus) (L : Launch) : Prop :=
  ∃ (R : Run P L) (sc : R.1.E → R.1.E → Prop), (R.cand sc).AMDConsistent ∧
    Terminates (R.cand sc) ∧
    ∃ (w A W r : R.1.E) (ℓ : ℕ), (R.cand sc).ReadsInit r ℓ ∧ ((R.cand sc).lab w).IsWrite ∧
      ((R.cand sc).lab w).Byte ℓ ∧ ¬ ((R.cand sc).lab w).SameThread ((R.cand sc).lab r) ∧
      (R.cand sc).po w A ∧ (R.cand sc).BarSW A W ∧ (R.cand sc).po W r ∧
      (R.1.ev r).Reads ℓ ∧ (R.1.ev w).Writes ℓ (writeByte R w ℓ) ∧
      replyByte R r ℓ = P.init ℓ ∧ P.init ℓ ≠ writeByte R w ℓ

/-- **A run of `stagedV k` reads a stale value that the HSA model allows, other than the value the
other thread stored** (for every `k ≥ 1` with `swit`'s conditions, `stagedV k` in bounds (`hBv`),
the store `w` storing at `ℓ` the byte `ℓ'` that the load `m` reads (`hs`, `storeVal`), which no
write writes (`hm`), and the initial values at `ℓ` and `ℓ'` different (`hv`); each is decided at
`k = 1` and `k = 2` in `staged_stale_value`): the run on the events of `sT k hk`, each the step at
its position (`runEv` at `sV`, as `run_of_cands` builds it), whose candidate is isomorphic to
`sT k hk`, so `stale_iso` holds at it; its read `r` returns the initial value at `ℓ`
(`replyByte_init`), and its store `w` writes the chase's byte (`runEv_writes`), the initial value
at `ℓ'` (`nxt_init`). -/
theorem switV (k : ℕ) (hk : 1 ≤ k) (hB : (stagedP 2 k).InBounds) (hP : (stagedP 2 k).Placed lbL)
    (hsw : ∀ a b : Fin (sT k hk).n, (sT k hk).toCand.BarSW a b → sτ k hk a < sτ k hk b)
    (htid : ∀ x, ((sT k hk).lab x).tid ∈ ([(0, 0, 0, 0), (0, 0, 0, 1)] : List (ℕ × ℕ × ℕ × ℕ)))
    (hu : ∀ b, ((sT k hk).lab b).kind = .barWait →
      ∀ t ∈ ([(0, 0, 0, 0), (0, 0, 0, 1)] : List (ℕ × ℕ × ℕ × ℕ)), ∃ a,
        ((sT k hk).lab a).kind = .barArrive ∧ ((sT k hk).lab a).tid = t ∧
          ((sT k hk).lab a).bar = ((sT k hk).lab b).bar ∧
          ((sT k hk).lab a).phase = ((sT k hk).lab b).phase)
    (hx : ∀ c d : Fin (sT k hk).n, c < d → sτ k hk d ≤ sτ k hk c → ((sT k hk).lab c).IsWrite →
      ((sT k hk).lab c).addr + ((sT k hk).lab c).size ≤ ((sT k hk).lab d).addr ∨
        ((sT k hk).lab d).addr + ((sT k hk).lab d).size ≤ ((sT k hk).lab c).addr)
    (w A W r : Fin (sT k hk).n) (ℓ : ℕ)
    (hr : ((sT k hk).lab r).IsRead ∧ ((sT k hk).lab r).Byte ℓ ∧
      ∀ w', w' < r → ((sT k hk).lab w').IsWrite → ¬ ((sT k hk).lab w').Byte ℓ)
    (hw : ((sT k hk).lab w).IsWrite ∧ ((sT k hk).lab w).Byte ℓ)
    (hth : ¬ ((sT k hk).lab w).SameThread ((sT k hk).lab r))
    (hwA : w < A ∧ ((sT k hk).lab w).SameThread ((sT k hk).lab A))
    (hAW : (sT k hk).toCand.BarSW A W)
    (hWr : W < r ∧ ((sT k hk).lab W).SameThread ((sT k hk).lab r))
    (hBv : (stagedV k).InBounds) (m : Fin (sT k hk).n) (ℓ' : ℕ)
    (hs : storeVal (stagedV k) (sV k hk w).1.1 (sV k hk w).1.2 ℓ =
      .inl ((sV k hk m).1.1, (sV k hk m).1.2, ℓ'))
    (hm : ∀ w', ((sT k hk).lab w').IsWrite → ¬ ((sT k hk).lab w').Byte ℓ')
    (hv : (stagedV k).init ℓ ≠ (stagedV k).init ℓ') : RunStaleValue (stagedV k) lbL := by
  have he := sE_po k hk
  obtain ⟨-, -, -, -, -, hrf, hu', hco, hds, -⟩ := lin_cands hP hB _ he
  have hpo : ∀ a b, (sT k hk).toCand.po a b ↔
      (sV k hk a).1.1 = (sV k hk b).1.1 ∧ (sV k hk a).1.2 < (sV k hk b).1.2 := by
    intro a b
    have e1 : (sE k hk) ((sE k hk).symm b) = b := (sE k hk).apply_symm_apply b
    have e2 : (sE k hk) ((sE k hk).symm a) = a := (sE k hk).apply_symm_apply a
    show a < b ∧ (posLabel (stagedP 2 k) ((sE k hk).symm a)).SameThread
        (posLabel (stagedP 2 k) ((sE k hk).symm b)) ↔
      ((sE k hk).symm a).1.1 = ((sE k hk).symm b).1.1 ∧
        ((sE k hk).symm a).1.2 < ((sE k hk).symm b).1.2
    rw [sameThread_iff hP]
    constructor
    · rintro ⟨hab, hth'⟩
      refine ⟨hth', ?_⟩
      rcases lt_trichotomy ((sE k hk).symm a).1.2 ((sE k hk).symm b).1.2 with h | h | h
      · exact h
      · exact absurd ((sE k hk).symm.injective (Subtype.ext (Prod.ext hth' h))) (ne_of_lt hab)
      · have := he _ _ ⟨hth'.symm, h⟩
        rw [e1, e2] at this
        exact absurd hab (not_lt.2 this.le)
    · rintro ⟨hth', h⟩
      have := he _ _ ⟨hth', h⟩
      rw [e1, e2] at this
      exact ⟨this, hth'⟩
  have hfin : Finite (sT k hk).toCand.E := by
    have := pos_finite (stagedV k)
    exact Finite.of_equiv _ (sV k hk).symm
  let R : Run (stagedV k) lbL :=
    ⟨{ E := (sT k hk).toCand.E, ev := runEv (sV k hk) lbL, po := (sT k hk).toCand.po,
        rf := (sT k hk).toCand.rf, co := (sT k hk).toCand.co, sync := fun _ => ∅,
        land := fun _ => none, Φ := fun _ => (), follows := run_follows (sV k hk) hBv hpo,
        readsFrom := run_readsFrom (sV k hk) hBv (fun _ => rfl) hrf hu' },
      hfin, run_complete (sV k hk) hBv⟩
  have hl : ∀ c, (sT k hk).toCand.lab c = evLabel (stagedV k) (runEv (sV k hk) lbL c) :=
    fun c => (runEv_label (sV k hk) (L := lbL) hBv c).symm
  have hd : ∀ a b, (sT k hk).toCand.dep a b ↔
      dataDep (stagedV k) (runEv (sV k hk) lbL) (sT k hk).toCand.po a b := by
    intro a b
    simp only [dataDep, runEv_loadDst (sV k hk) hBv, runEv_storeSrc (sV k hk) hBv, ne_eq]
    exact Iff.rfl
  let i : PTX.Cand.Iso (R.cand (sT k hk).toCand.sc) (sT k hk).toCand :=
    { e := Equiv.refl _, lab := hl, po := fun _ _ => Iff.rfl, rf := fun _ _ _ => Iff.rfl,
      co := fun a b => ⟨fun hc => by
          have h3 := hco a b hc
          rw [hl a, hl b] at h3
          exact ⟨hc, h3⟩, fun hc => hc.1⟩,
      sc := fun _ _ => Iff.rfl, dep := hd, sdep := fun a b => (hds a b).symm.trans (hd a b) }
  obtain ⟨hX, hT, h1, h2, h3, h4, h5, h6, h7⟩ :=
    stale_iso k hk i hB hP hsw htid hu hx w A W r ℓ hr hw hth hwA hAW hWr
  obtain ⟨dst, a', s', q', c', hi', h1', h2'⟩ :=
    posLabel_read (P := stagedV k) (p := sV k hk r) hr.1 hr.2.1
  have hxr : (R.1.ev r).Reads ℓ := by
    show (runEv (sV k hk) lbL r).Reads ℓ
    rw [runEv_load (sV k hk) hBv hi', reads_one]
    exact ⟨rfl, h1', h2'⟩
  have hrep : replyByte R r ℓ = (stagedV k).init ℓ := by
    refine replyByte_init R hxr fun w' h => ?_
    have h' : (sT k hk).LastWrite w' r ℓ := h
    exact hr.2.2 w' h'.1 h'.2.1 h'.2.2.1
  obtain ⟨a'', s'', src, q'', c'', hi, h1w, h2w⟩ :=
    posLabel_write (P := stagedV k) (p := sV k hk w) hw.1 hw.2
  have hn : ¬ ∃ w', (sT k hk).toCand.rf w' m ℓ' := fun ⟨w', h⟩ => hm w' h.2.1 h.2.2.1
  have hval : (stagedV k).init ℓ' = sumVal (reach (nxt (stagedV k) (sV k hk)) 0)
      (storeVal (stagedV k) (sV k hk w).1.1 (sV k hk w).1.2 ℓ) := by
    rw [hs]
    show _ = reach (nxt (stagedV k) (sV k hk)) 0 ((sV k hk m).1.1, (sV k hk m).1.2, ℓ')
    rw [reach_step, nxt_init (sV k hk) (src_none hn)]
    rfl
  have hW : (R.1.ev w).Writes ℓ ((stagedV k).init ℓ') :=
    (runEv_writes (sV k hk) (L := lbL) hBv hi h1w h2w).2 hval
  have hwb : writeByte R w ℓ = (stagedV k).init ℓ' := writeByte_of_writes R hW
  refine ⟨R, (sT k hk).toCand.sc, hX, hT, i.e.symm w, i.e.symm A, i.e.symm W, i.e.symm r, ℓ,
    h1, h2, h3, h4, h5, h6, h7, hxr, ?_, hrep, ?_⟩
  · show (R.1.ev w).Writes ℓ (writeByte R w ℓ)
    rw [hwb]
    exact hW
  · show (stagedV k).init ℓ ≠ writeByte R w ℓ
    rw [hwb]
    exact hv

/-- **The unfenced staged block program's stale read returns a value other than the one the other
thread stored** (B321, audit 183 item 6; two examples, `stagedV 1` and `stagedV 2` at `lbL`, not
a result for every `k`; every premise discharged): `switV`, its conditions decided, at the events
of `staged_stale`. The thread 0's load of the staging byte `2 * k + 1` (the event 4) returns the
initial `0`, while the thread 1's store of that byte (the event 6), before the thread 1's arrive
(the event 7) at the barrier and phase of the thread 0's wait (the event 3), wrote `1`, the byte
the thread 1's load (the event 5) read from the input byte `1`, which no write writes. The HSA
model allows the candidate, `sT k hk` as in `staged_stale`, and it terminates. At the same input
the fenced program (`fstagedV k`) has a run that the HSA model allows, at `k = 1`
and `k = 2`, in which the same load reads from the thread 1's store and returns the `1` it wrote
(`fstaged_value_witness`); and every run of the fenced program that the HSA model allows, for
every `n`, `k` and initial bytes, reads each staging load from the other thread's store of its
stage and returns the byte that store wrote (`fstaged_reads`), so no such run reads the initial
value there. That this byte is `1` in every such run is not proved: the registers are chased at the
witness runs only. -/
theorem staged_stale_value : RunStaleValue (stagedV 1) lbL ∧ RunStaleValue (stagedV 2) lbL := by
  constructor
  · refine switV 1 le_rfl (by decide +kernel) (by decide +kernel) ?_ (by decide +kernel)
      (by decide +kernel) ?_ ⟨6, by decide⟩ ⟨7, by decide⟩ ⟨3, by decide⟩ ⟨4, by decide⟩ 3 ?_ ?_
      (by decide +kernel) (by decide +kernel) ?_ (by decide +kernel) (by decide +kernel)
      ⟨5, by decide⟩ 1 (by decide +kernel) ?_ (by decide +kernel)
    · unfold PTX.Cand.BarSW PTX.Label.SameCta PTX.Label.SameCluster
      decide +kernel
    · unfold PTX.Label.IsWrite
      decide +kernel
    · refine ⟨?_, ?_, ?_⟩
      · unfold PTX.Label.IsRead
        decide +kernel
      all_goals
        unfold PTX.Label.Byte PTX.Label.IsMem PTX.Label.IsWrite PTX.Label.IsRead
        decide +kernel
    · unfold PTX.Label.Byte PTX.Label.IsMem PTX.Label.IsWrite PTX.Label.IsRead
      decide +kernel
    · unfold PTX.Cand.BarSW PTX.Label.SameCta PTX.Label.SameCluster
      decide +kernel
    · unfold PTX.Label.Byte PTX.Label.IsMem PTX.Label.IsWrite PTX.Label.IsRead
      decide +kernel
  · refine switV 2 (by norm_num) (by decide +kernel) (by decide +kernel) ?_ (by decide +kernel)
      (by decide +kernel) ?_ ⟨6, by decide⟩ ⟨7, by decide⟩ ⟨3, by decide⟩ ⟨4, by decide⟩ 5 ?_ ?_
      (by decide +kernel) (by decide +kernel) ?_ (by decide +kernel) (by decide +kernel)
      ⟨5, by decide⟩ 1 (by decide +kernel) ?_ (by decide +kernel)
    · unfold PTX.Cand.BarSW PTX.Label.SameCta PTX.Label.SameCluster
      decide +kernel
    · unfold PTX.Label.IsWrite
      decide +kernel
    · refine ⟨?_, ?_, ?_⟩
      · unfold PTX.Label.IsRead
        decide +kernel
      all_goals
        unfold PTX.Label.Byte PTX.Label.IsMem PTX.Label.IsWrite PTX.Label.IsRead
        decide +kernel
    · unfold PTX.Label.Byte PTX.Label.IsMem PTX.Label.IsWrite PTX.Label.IsRead
      decide +kernel
    · unfold PTX.Cand.BarSW PTX.Label.SameCta PTX.Label.SameCluster
      decide +kernel
    · unfold PTX.Label.Byte PTX.Label.IsMem PTX.Label.IsWrite PTX.Label.IsRead
      decide +kernel

/-! ### The fenced program at the stale read's input

Audit 184 L2: `fstaged_witness` runs the all-zero `fstagedP 2 k`, and the stale read's value is
shown at `stagedV k`, whose input bytes are `1`. `fstagedV k` is the fenced program with
`stagedV k`'s initial bytes; at it the load of `staged_stale_value` returns the other thread's
value (`fstaged_value_witness`), and every run that the HSA model allows reads it from that
thread's store (`fstaged_reads`). -/

/-- `fstagedP 2 k` with `stagedV k`'s initial bytes: `1` at the input bytes `[0, 2 * k)`, `0` at
the staging and output bytes (every `k`). -/
abbrev fstagedV (k : ℕ) : Litmus := fstagedI 2 k (stagedV k).init

/-- `fT k`'s numbering of the positions of `fstagedP 2 k`, the lockstep one (`lock2`; every
`k`). -/
abbrev fE (k : ℕ) : InstrPos (fstagedP 2 k) ≃ Fin (2 * (k * 11 + 1 + 1)) :=
  (lock2 (fstagedP 2 k) (fthreads 2 k) (f2len k)).symm

/-- `fE`'s inverse as a numbering of the positions of `fstagedV k`, whose threads are those of
`fstagedP 2 k` (every `k`). -/
abbrev fV (k : ℕ) : (fT k).toCand.E ≃ InstrPos (fstagedV k) := (fE k).symm

/-- A run of `P` at `L` that publishes, under the HSA model, a value other than the initial one:
the model allows its candidate, it terminates, and a read `r` reads a byte `ℓ` from a write `w`
of another thread (reads-from, `Cand.rf`) that writes `ℓ` before, in its program order, an arrive
`A` that synchronizes (`Cand.BarSW`) with a barrier wait `W` before `r` in the reader's program
order (the events of `RunStaleValue`); `r` returns at `ℓ` the byte `w` wrote there (`replyByte`,
`writeByte`), and that byte is not the initial value at `ℓ`. -/
def RunPublishesValue (P : Litmus) (L : Launch) : Prop :=
  ∃ (R : Run P L) (sc : R.1.E → R.1.E → Prop), (R.cand sc).AMDConsistent ∧
    Terminates (R.cand sc) ∧
    ∃ (w A W r : R.1.E) (ℓ : ℕ), (R.cand sc).rf w r ℓ ∧
      ¬ ((R.cand sc).lab w).SameThread ((R.cand sc).lab r) ∧
      (R.cand sc).po w A ∧ (R.cand sc).BarSW A W ∧ (R.cand sc).po W r ∧
      (R.1.ev r).Reads ℓ ∧ (R.1.ev w).Writes ℓ (writeByte R w ℓ) ∧
      replyByte R r ℓ = writeByte R w ℓ ∧ P.init ℓ ≠ writeByte R w ℓ

/-- **A run of `fstagedV k` publishes a value other than the initial one under the HSA model**
(for every `k` with `fwit`'s conditions, the events `A` and `W` as `RunPublishesValue` asks
(`hwA`, `hAW`, `hWr`), `fstagedV k` in bounds (`hBv`), the store `w` storing at `ℓ` the byte `ℓ'`
that the load `m` reads (`hs`, `storeVal`), which no write writes (`hm`), and the initial values
at `ℓ` and `ℓ'` different (`hv`); each is decided at `k = 1` and `k = 2` in
`fstaged_value_witness`): the run on the events of `fT k`, each the step at its position (`runEv`
at `fV`, as `run_of_cands` builds it), whose candidate is isomorphic to `fT k`'s; as in `fwit`,
the HSA model allows it (`SCConsistent.amdConsistent`) and it terminates
(`terminates_of_time_dep`); its read `r` returns the byte `w` wrote (`Frag.reply_rf`), the initial
value at `ℓ'` (`runEv_writes`, `nxt_init`). -/
theorem fwitV (k : ℕ) (hB : (fstagedP 2 k).InBounds) (hP : (fstagedP 2 k).Placed lbL)
    (hsw : ∀ a b : Fin (fT k).n, (fT k).toCand.BarSW a b → a < b)
    (htid : ∀ x, ((fT k).lab x).tid ∈ ([(0, 0, 0, 0), (0, 0, 0, 1)] : List (ℕ × ℕ × ℕ × ℕ)))
    (hu : ∀ b, ((fT k).lab b).kind = .barWait →
      ∀ t ∈ ([(0, 0, 0, 0), (0, 0, 0, 1)] : List (ℕ × ℕ × ℕ × ℕ)), ∃ a,
        ((fT k).lab a).kind = .barArrive ∧ ((fT k).lab a).tid = t ∧
          ((fT k).lab a).bar = ((fT k).lab b).bar ∧ ((fT k).lab a).phase = ((fT k).lab b).phase)
    (w A W r : Fin (fT k).n) (ℓ : ℕ) (hrf : (fT k).LastWrite w r ℓ)
    (hth : ¬ ((fT k).lab w).SameThread ((fT k).lab r))
    (hwA : w < A ∧ ((fT k).lab w).SameThread ((fT k).lab A))
    (hAW : (fT k).toCand.BarSW A W)
    (hWr : W < r ∧ ((fT k).lab W).SameThread ((fT k).lab r))
    (hBv : (fstagedV k).InBounds) (m : Fin (fT k).n) (ℓ' : ℕ)
    (hs : storeVal (fstagedV k) (fV k w).1.1 (fV k w).1.2 ℓ =
      .inl ((fV k m).1.1, (fV k m).1.2, ℓ'))
    (hm : ∀ w', ((fT k).lab w').IsWrite → ¬ ((fT k).lab w').Byte ℓ')
    (hv : (fstagedV k).init ℓ ≠ (fstagedV k).init ℓ') : RunPublishesValue (fstagedV k) lbL := by
  have he : ∀ p q : InstrPos (fstagedP 2 k), PosPo _ p q → fE k p < fE k q :=
    lock2_po (fstagedP 2 k) (fthreads 2 k) (f2len k)
  obtain ⟨-, -, -, -, -, hrf', hu', hco, hds, -⟩ := lin_cands hP hB _ he
  have hpo : ∀ a b, (fT k).toCand.po a b ↔
      (fV k a).1.1 = (fV k b).1.1 ∧ (fV k a).1.2 < (fV k b).1.2 := by
    intro a b
    have e1 : (fE k) ((fE k).symm b) = b := (fE k).apply_symm_apply b
    have e2 : (fE k) ((fE k).symm a) = a := (fE k).apply_symm_apply a
    show a < b ∧ (posLabel (fstagedP 2 k) ((fE k).symm a)).SameThread
        (posLabel (fstagedP 2 k) ((fE k).symm b)) ↔
      ((fE k).symm a).1.1 = ((fE k).symm b).1.1 ∧ ((fE k).symm a).1.2 < ((fE k).symm b).1.2
    rw [sameThread_iff hP]
    constructor
    · rintro ⟨hab, hth'⟩
      refine ⟨hth', ?_⟩
      rcases lt_trichotomy ((fE k).symm a).1.2 ((fE k).symm b).1.2 with h | h | h
      · exact h
      · exact absurd ((fE k).symm.injective (Subtype.ext (Prod.ext hth' h))) (ne_of_lt hab)
      · have := he _ _ ⟨hth'.symm, h⟩
        rw [e1, e2] at this
        exact absurd hab (not_lt.2 this.le)
    · rintro ⟨hth', h⟩
      have := he _ _ ⟨hth', h⟩
      rw [e1, e2] at this
      exact ⟨this, hth'⟩
  have hfin : Finite (fT k).toCand.E := by
    have := pos_finite (fstagedV k)
    exact Finite.of_equiv _ (fV k).symm
  let R : Run (fstagedV k) lbL :=
    ⟨{ E := (fT k).toCand.E, ev := runEv (fV k) lbL, po := (fT k).toCand.po,
        rf := (fT k).toCand.rf, co := (fT k).toCand.co, sync := fun _ => ∅,
        land := fun _ => none, Φ := fun _ => (), follows := run_follows (fV k) hBv hpo,
        readsFrom := run_readsFrom (fV k) hBv (fun _ => rfl) hrf' hu' },
      hfin, run_complete (fV k) hBv⟩
  have hl : ∀ c, (fT k).toCand.lab c = evLabel (fstagedV k) (runEv (fV k) lbL c) :=
    fun c => (runEv_label (fV k) (L := lbL) hBv c).symm
  have hd : ∀ a b, (fT k).toCand.dep a b ↔
      dataDep (fstagedV k) (runEv (fV k) lbL) (fT k).toCand.po a b := by
    intro a b
    simp only [dataDep, runEv_loadDst (fV k) hBv, runEv_storeSrc (fV k) hBv, ne_eq]
    exact Iff.rfl
  let i : PTX.Cand.Iso (R.cand (fT k).toCand.sc) (fT k).toCand :=
    { e := Equiv.refl _, lab := hl, po := fun _ _ => Iff.rfl, rf := fun _ _ _ => Iff.rfl,
      co := fun a b => ⟨fun hc => by
          have h3 := hco a b hc
          rw [hl a, hl b] at h3
          exact ⟨hc, h3⟩, fun hc => hc.1⟩,
      sc := fun _ _ => Iff.rfl, dep := hd, sdep := fun a b => (hds a b).symm.trans (hd a b) }
  have hv' : (fT k).Valid := ⟨fun _ _ h => h.1.1, fun _ _ h => h.1.1, hsw⟩
  have hX := i.amdConsistent.1 ((PTX.Interleaving.scConsistent_iff hv').2
    ⟨fun _ _ h => h.1.2, fun _ _ h => h.1.2⟩).amdConsistent
  have hbn : ∀ a b : Fin (fT k).n, (fT k).toCand.BarNeeds a b → a.val < b.val := by
    rintro a b (h | ⟨hk, x, -, hx, -⟩)
    · exact hsw a b h
    · exact (hx (hu b hk _ (htid x))).elim
  have hT : Terminates (R.cand (fT k).toCand.sc) :=
    terminates_of_time_dep i (fun a => a.val) (fun _ _ h => h.1) (fun _ _ _ h => h.1) hbn
      (fun _ _ h => h.1.1) (fun _ _ h => h.1.1)
  have hli : ∀ c, (R.cand (fT k).toCand.sc).lab (i.e.symm c) = (fT k).lab c := fun c => by
    rw [← i.lab, i.e.apply_symm_apply]
  obtain ⟨dst, a', s', q', c', hi', h1', h2'⟩ :=
    posLabel_read (P := fstagedV k) (p := fV k r) hrf.2.2.2.1 hrf.2.2.2.2.1
  have hxr : (R.1.ev r).Reads ℓ := by
    show (runEv (fV k) lbL r).Reads ℓ
    rw [runEv_load (fV k) hBv hi', reads_one]
    exact ⟨rfl, h1', h2'⟩
  have hrfR : R.1.rf w r ℓ := hrf
  obtain ⟨a'', s'', src, q'', c'', hi, h1w, h2w⟩ :=
    posLabel_write (P := fstagedV k) (p := fV k w) hrf.2.1 hrf.2.2.1
  have hn : ¬ ∃ w', (fT k).toCand.rf w' m ℓ' := fun ⟨w', h⟩ => hm w' h.2.1 h.2.2.1
  have hval : (fstagedV k).init ℓ' = sumVal (reach (nxt (fstagedV k) (fV k)) 0)
      (storeVal (fstagedV k) (fV k w).1.1 (fV k w).1.2 ℓ) := by
    rw [hs]
    show _ = reach (nxt (fstagedV k) (fV k)) 0 ((fV k m).1.1, (fV k m).1.2, ℓ')
    rw [reach_step, nxt_init (fV k) (src_none hn)]
    rfl
  have hW : (R.1.ev w).Writes ℓ ((fstagedV k).init ℓ') :=
    (runEv_writes (fV k) (L := lbL) hBv hi h1w h2w).2 hval
  have hwb : writeByte R w ℓ = (fstagedV k).init ℓ' := writeByte_of_writes R hW
  refine ⟨R, (fT k).toCand.sc, hX, hT, i.e.symm w, i.e.symm A, i.e.symm W, i.e.symm r, ℓ,
    ?_, ?_, ?_, ?_, ?_, hxr, ?_, reply_rf R hrfR, ?_⟩
  · exact (i.rf _ _ ℓ).1 (by rw [i.e.apply_symm_apply, i.e.apply_symm_apply]; exact hrf)
  · rw [hli, hli]
    exact hth
  · exact (i.po _ _).1 (by rw [i.e.apply_symm_apply, i.e.apply_symm_apply]; exact hwA)
  · unfold PTX.Cand.BarSW at hAW ⊢
    rw [hli, hli]
    exact hAW
  · exact (i.po _ _).1 (by rw [i.e.apply_symm_apply, i.e.apply_symm_apply]; exact hWr)
  · show (R.1.ev w).Writes ℓ (writeByte R w ℓ)
    rw [hwb]
    exact hW
  · show (fstagedV k).init ℓ ≠ writeByte R w ℓ
    rw [hwb]
    exact hv

/-- **The fenced staged block program at the stale read's input publishes the other thread's
value** (two examples, `fstagedV 1` and `fstagedV 2` at `lbL`, the input of
`staged_stale_value`, not a result for every `k`; every premise discharged): `fwitV`, its
conditions decided. In the lockstep run the thread 0's load of the staging byte `2 * k + 1` (the
event 12, its position 6), after its barrier wait (the event 8), reads from the thread 1's store
of that byte (the event 3, the thread 1's position 1), which precedes the thread 1's arrive (the
event 7) at the barrier and phase of that wait, and returns the `1` the store wrote, the byte the
thread 1's load (the event 1) read from the input byte `1`, which no write writes; the staging
byte starts at `0`. These are the roles of `staged_stale_value`'s events in the unfenced
program. Every run of `fstagedV k` that the HSA model allows, for every `k`, reads that load from
that store (`fstaged_reads` at `n = 2`, `l = 0` and `q = 0`). -/
theorem fstaged_value_witness :
    RunPublishesValue (fstagedV 1) lbL ∧ RunPublishesValue (fstagedV 2) lbL := by
  constructor
  · refine fwitV 1 (by decide +kernel) (by decide +kernel) ?_ (by decide +kernel)
      (by decide +kernel) ⟨3, by decide⟩ ⟨7, by decide⟩ ⟨8, by decide⟩ ⟨12, by decide⟩ 3 ?_
      (by decide +kernel) (by decide +kernel) ?_ (by decide +kernel) (by decide +kernel)
      ⟨1, by decide⟩ 1 (by decide +kernel) ?_ (by decide +kernel)
    · unfold PTX.Cand.BarSW PTX.Label.SameCta PTX.Label.SameCluster
      decide +kernel
    · refine ⟨by decide, ?_, ?_, ?_, ?_, ?_⟩ <;> (try unfold PTX.Label.Byte) <;>
        (try unfold PTX.Label.IsMem) <;> (try unfold PTX.Label.IsWrite) <;>
        (try unfold PTX.Label.IsRead) <;> decide +kernel
    · unfold PTX.Cand.BarSW PTX.Label.SameCta PTX.Label.SameCluster
      decide +kernel
    · unfold PTX.Label.Byte PTX.Label.IsMem PTX.Label.IsWrite PTX.Label.IsRead
      decide +kernel
  · refine fwitV 2 (by decide +kernel) (by decide +kernel) ?_ (by decide +kernel)
      (by decide +kernel) ⟨3, by decide⟩ ⟨7, by decide⟩ ⟨8, by decide⟩ ⟨12, by decide⟩ 5 ?_
      (by decide +kernel) (by decide +kernel) ?_ (by decide +kernel) (by decide +kernel)
      ⟨1, by decide⟩ 1 (by decide +kernel) ?_ (by decide +kernel)
    · unfold PTX.Cand.BarSW PTX.Label.SameCta PTX.Label.SameCluster
      decide +kernel
    · refine ⟨by decide, ?_, ?_, ?_, ?_, ?_⟩ <;> (try unfold PTX.Label.Byte) <;>
        (try unfold PTX.Label.IsMem) <;> (try unfold PTX.Label.IsWrite) <;>
        (try unfold PTX.Label.IsRead) <;> decide +kernel
    · unfold PTX.Cand.BarSW PTX.Label.SameCta PTX.Label.SameCluster
      decide +kernel
    · unfold PTX.Label.Byte PTX.Label.IsMem PTX.Label.IsWrite PTX.Label.IsRead
      decide +kernel

/-! ### A byte in group-local memory (B339)

`stagedG k` is `stagedP 2 k` with the staging byte `2 * k + 1`, which the thread 1 stores and the
thread 0 loads (the store and load of `staged_stale_value`), in group-local memory
(`MemKind.groupLocal`); the other bytes stay in device memory (`Litmus.space`'s default). -/

/-- `stagedP 2 k` with the staging byte `2 * k + 1` in group-local memory (every `k`). -/
def stagedG (k : ℕ) : Litmus :=
  { stagedP 2 k with space := fun ℓ => if ℓ = 2 * k + 1 then .groupLocal else .device }

/-- **An access is labelled with the memory kind of its first byte** (B339; two examples,
`stagedG 1` and `stagedG 2`, decided): the thread 1's store at its position 1 and the thread 0's
load at its position 4, both of the staging byte `2 * k + 1`, are labelled group-local
(`posLabel`, through `evLabel`); the thread 1's load of the input byte `1` at its position 0 and
the thread 0's store of the staging byte `2 * k` at its position 1 are labelled device memory. -/
theorem stagedG_mem :
    (posLabel (stagedG 1) ⟨(1, 1), by decide +kernel⟩).mem = .groupLocal ∧
    (posLabel (stagedG 1) ⟨(0, 4), by decide +kernel⟩).mem = .groupLocal ∧
    (posLabel (stagedG 1) ⟨(1, 0), by decide +kernel⟩).mem = .device ∧
    (posLabel (stagedG 1) ⟨(0, 1), by decide +kernel⟩).mem = .device ∧
    (posLabel (stagedG 2) ⟨(1, 1), by decide +kernel⟩).mem = .groupLocal ∧
    (posLabel (stagedG 2) ⟨(0, 4), by decide +kernel⟩).mem = .groupLocal ∧
    (posLabel (stagedG 2) ⟨(1, 0), by decide +kernel⟩).mem = .device ∧
    (posLabel (stagedG 2) ⟨(0, 1), by decide +kernel⟩).mem = .device := by
  decide +kernel

/-- **The default memory kind is device memory** (B339; negative control, at `stagedP 2 1` and
`stagedP 2 2`, decided): the same store as `stagedG_mem`'s first is labelled device memory in
`stagedP 2 k`, which places no byte elsewhere. -/
theorem stagedP_mem :
    (posLabel (stagedP 2 1) ⟨(1, 1), by decide +kernel⟩).mem = .device ∧
    (posLabel (stagedP 2 2) ⟨(1, 1), by decide +kernel⟩).mem = .device := by
  decide +kernel

/-- **A program with bytes of two memory kinds can be of one kind per access** (`Litmus.OneKind` at `stagedG 1` and `stagedG 2`, decided): every access of `stagedG k` is of one
byte, so `posLabel_mem` applies to it, though its staging byte is group-local and its other bytes
device memory. -/
theorem stagedG_oneKind : (stagedG 1).OneKind ∧ (stagedG 2).OneKind := by decide +kernel

end GPUCore.Frag.AMDTest
