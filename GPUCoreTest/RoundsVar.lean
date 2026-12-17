module

public import GPUCoreTest.RoundsWit

/-! # Candidates of the fragment programs whose counts differ (B301)

GPUCoreTest/RoundsMulti.lean's round program `vR z n k p q wa ra`, whose word size `z r i` and
counts `p r i` and `q r i` depend on the round `r` and the worker `i`, and its fragment program
`vQ md z n k p q wa ra B` at the launch `ringL n` of one CTA of `n` threads, with a candidate of
`Frag.Cands` exhibited at every such program in bounds, whatever its counts.

* Candidates: every program has a candidate of `Frag.Cands` at a launch exactly
  when it is placed there and in bounds (`cands_exist_iff`: `lin_cands` at the numbering of the
  positions in program order, `lin_exists`); so `vQ md z n k p q wa ra B` has one at `ringL n`
  exactly when it is in bounds (`v_cands_iff`, `v_placed`), at every `md`, `z`, `n`, `k`, `p`,
  `q`, `wa`, `ra` and `B`. The theorems of every candidate of GPUCoreTest/RoundsMulti.lean
  (`v_embed`, `v_noRace`, `v_ptx95_all`, `v_sc_all`, `v_hsa_all`) apply at a candidate there is
  wherever `v_inb`'s word premise holds; what the counts left open was a candidate that the
  models allow.
* Consistent candidates (B301): every program whose threads are paired (`Litmus.Paired`) and take
  their barrier operations from one list `G`, each thread those of `G` at the barriers it takes
  (`ProjBars`; the threads may take different barriers, `Litmus.SameBars` is the case where each
  takes every barrier, `proj_of_same`), has a valid interleaving whose numbering extends program
  order and puts each arrive before every wait of its barrier and phase (`bars_lin_proj`: the rank
  is the length of the prefix of `G` that holds the thread's barrier operations before the
  position, `cutAt`, then the position, with `paired_wait` and `arrivePhase_proj`), and at every
  launch where the program is placed and in bounds its candidate is in `Frag.Cands`,
  SC-consistent and allowed by the HSA model (`bars_cands_proj`); `bars_lin` and `bars_cands` are
  the `Litmus.SameBars` case. The instances `dbP2` (two threads at `lbL`) and `dbP3` (three
  threads at `ringL 3`) take different barrier operations (`db_runs`); the control `crP`, whose
  two threads take the barriers `0` and `1` in opposite orders, is not in the class (`cr_proj`)
  and has no terminating candidate at `lbL` (`cr_not_terminates`). So every `vQ` in
  bounds whose round program has `DisjointWrites`, at `md` 1 or 2, has a candidate in
  `Frag.Cands` at `ringL n` that is SC-consistent, allowed by the HSA model and by PTX95 at every
  option, has no data race at any fence proxy and causality shape, and embeds `vR` (`v_lin_disj`,
  whatever the counts and word sizes of each round and worker); every round program over `ℕ`
  with disjoint writes and its locations in range below `B` has one of its one-byte program
  `sQ md P B` at `ringL P.workers` that embeds it (`s_lin_disj`).
* The instances: `v_misaligned_noCands`, the program of round 192's
  `v_instB` (worker `1` stores a two-byte word at the byte `3`, and `3 % 2 = 1`), has
  `DisjointWrites` and no candidate at any `md` and launch, so `v_instB`, round 192's statement
  (restored in round 194), holds by vacuity; GPUCoreTest/RoundsMulti.lean's `v_instBa` (shift
  193's `v_instB`, renamed) is the instance at the aligned bases `waV`. `v_instC` (`zC`, `pC`,
  `waC`, `raC`: two workers and two rounds, the word size `r + i + 1` and `r + 2 - i` written
  words of the worker `i` in the round `r`, 12 bytes) is a second instance whose word sizes
  differ, of another size, its word sizes and counts differing between the workers and between
  the rounds. `v_runs` exhibits the candidate of `v_lin_disj` at the programs of `v_instA`,
  `v_instBa` and `v_instC`, and `s_runs` that of `s_lin_disj` at GPUCoreTest/RoundsWit.lean's
  `sP2` and `sP3`, at `md` 1 and 2.

Which premise each launch meets: at `v_instA` every word is one byte (aligned), the writes are the
bytes `0`, `2` and `3` and the reads `0` to `3`, below 4; at `v_instBa` the word of the worker `i`
is `i + 1` bytes at `i * (i + 1)` (`0`, `2`, `6`), its reads at `0` and `3`, multiples of `i + 1`,
the last byte `8`, below 9; at `v_instC` the word `j` of the worker `i` in the round `r` is
`r + i + 1` bytes at `6 * i + (r + i + 1) * j` and its read at `6 * (1 - i)`, multiples of the
word size as `r + i + 1` divides 6, the last byte `11`, below 12; at `sP2` and `sP3` the words are
one byte, the locations below 4 and 12. Each launch `ringL n` has the program's `n` threads in one
CTA (`v_placed`).

The candidate of `v_lin_disj` and `s_lin_disj` is at the named launch `ringL n` and is
`bars_lin`'s numbering; the lockstep one (`lockN`) is proved a candidate only at constant counts
(GPUCoreTest/RoundsMulti.lean's `m_lin_disj`, `m_counts_lin`). Not proved here: candidates of
`vQ` at launches of more than one CTA (`bars_cands` holds at every launch where the program is
placed, and `v_placed` proves `vQ` placed at `ringL n`); round programs (`Par.Rounds`) whose
workers take different barrier operations, since every round of `Par.Rounds` ends at a barrier of
all its workers (`bars_lin_proj` is about fragment programs, of every launch); and the lockstep
candidate where the counts differ.
-/

@[expose] public section

namespace GPUCore.Par.Rounds.FragTest

open GPUCore GPUCore.Frag GPUCore.Frag.Test GPUCore.Frag.AMDTest PTX

/-! ## Candidates of every program placed and in bounds -/

/-- **A program has a candidate of `Frag.Cands` at a launch exactly when it is placed there and in
bounds** (every program `P` and launch `L`): `Frag.Cands` asks both, and the
numbering of the positions in program order is a candidate (`lin_exists` at the position in the
thread, `lin_cands`). -/
theorem cands_exist_iff (P : Litmus) (L : Launch) :
    (∃ X, Cands P L X) ↔ P.Placed L ∧ P.InBounds := by
  refine ⟨fun ⟨_, h⟩ => ⟨h.1, h.2.1⟩, fun ⟨hL, hB⟩ => ?_⟩
  obtain ⟨_, e, he⟩ := lin_exists P (·.1.2) (PosPo P) fun _ _ h => h.2
  exact ⟨_, lin_cands hL hB e he⟩

/-! ## Threads whose barrier operations differ (B301) -/

/-- The instruction is an arrive or a wait at a barrier `b` with `S b`. -/
def barIn (S : ℕ → Bool) : Instr → Bool
  | .arrive b => S b
  | .wait b => S b
  | _ => false

/-- **The threads of `P` take their barrier operations from one list** (B301): there is a list
`G` such that the arrives and waits of each thread, in program order, are those of `G` at the
barriers the thread takes (`G.filter (barIn S)` for a set `S` of barriers of each thread). Two
threads that take the same barriers take them in the same order; a barrier operation of `G` at
a barrier `b` is taken by every thread that takes `b`. `Litmus.SameBars` is the case where every
thread takes every barrier of `G` (`proj_of_same`); GPUCoreTest/Frag.lean's `crP`, whose two
threads take the barriers `0` and `1` in opposite orders, is not in the class (`cr_proj`). -/
def ProjBars (P : Litmus) : Prop :=
  ∃ G : List Instr, ∀ t ∈ P.threads, ∃ S : ℕ → Bool, t.filter Instr.isBar = G.filter (barIn S)

/-- **Threads that take the same barrier operations in the same order take them from one list**
(every program `P` with `Litmus.SameBars`): the list of the first thread, every barrier taken. -/
theorem proj_of_same {P : Litmus} (h : P.SameBars) : ProjBars P := by
  rcases hP : P.threads with _ | ⟨t0, ts⟩
  · exact ⟨[], fun t ht => by simp [hP] at ht⟩
  · refine ⟨t0.filter Instr.isBar, fun t ht => ⟨fun _ => true, ?_⟩⟩
    rw [h t ht t0 (by simp [hP]), List.filter_filter]
    exact List.filter_congr fun i _ => by cases i <;> rfl

/-- The length of the shortest prefix of `G` with `k` elements that satisfy `p` (all of `G` when it
has fewer). -/
def cutAt {α : Type} (p : α → Bool) : List α → ℕ → ℕ
  | [], _ => 0
  | _ :: _, 0 => 0
  | a :: G, k + 1 => (if p a then cutAt p G k else cutAt p G (k + 1)) + 1

/-- **The first `k` elements of `G` that satisfy `p` are those of the prefix `cutAt p G k`**
(every predicate, list and `k`). -/
theorem cutAt_take {α : Type} (p : α → Bool) (G : List α) (k : ℕ) :
    (G.take (cutAt p G k)).filter p = (G.filter p).take k := by
  induction G generalizing k with
  | nil => simp [cutAt]
  | cons a G ih =>
    cases k with
    | zero => simp [cutAt]
    | succ k =>
      cases hp : p a <;> simp [cutAt, hp, ih]

/-- **`cutAt p G` grows with `k`** (every predicate and list, `k ≤ k'`). -/
theorem cutAt_mono {α : Type} (p : α → Bool) (G : List α) {k k' : ℕ} (h : k ≤ k') :
    cutAt p G k ≤ cutAt p G k' := by
  induction G generalizing k k' with
  | nil => simp [cutAt]
  | cons a G ih =>
    cases k with
    | zero => simp [cutAt]
    | succ k =>
      obtain ⟨j, rfl⟩ : ∃ j, k' = j + 1 := ⟨k' - 1, by omega⟩
      cases hp : p a
      · simp only [cutAt, hp, Bool.false_eq_true, ↓reduceIte]
        exact Nat.succ_le_succ (ih h)
      · simp only [cutAt, hp, ↓reduceIte]
        exact Nat.succ_le_succ (ih (by omega))

/-- **The arrive count of a thread that takes its barrier operations from `G` is read off a prefix
of `G`** (every list `G`, set `S`, instructions `t` whose barrier operations are `G.filter (barIn
S)`, barrier `b` with `S b` and position `pc`): the arrives at `b` before `pc` are those of the
prefix `cutAt (barIn S) G c` of `G`, `c` the number of barrier operations before `pc`. -/
theorem arrivePhase_proj {G : List Instr} {S : ℕ → Bool} {t : List Instr}
    (h : t.filter Instr.isBar = G.filter (barIn S)) {b : ℕ} (hb : S b = true) (pc : ℕ) :
    arrivePhase t b pc =
      ((G.take (cutAt (barIn S) G ((t.take pc).filter Instr.isBar).length)).filter
        (· == .arrive b)).length := by
  rw [arrivePhase_bars, h, ← cutAt_take, List.filter_filter]
  congr 1
  refine List.filter_congr fun i _ => ?_
  cases i with
  | arrive b' => by_cases hb' : b' = b <;> simp [barIn, hb', hb]
  | _ => simp [barIn]

/-- **A paired program whose threads take their barrier operations from one list has a valid
interleaving along program order** (B301; every `P` with `Litmus.Paired` and `ProjBars`, no premise
on the launch; the threads may take different barriers): a numbering of the positions that extends
program order and puts each arrive before every wait of its barrier and phase, so that its
interleaving (`linTr`) is valid. It ranks each position by the length `c` of the prefix of `G` that
holds its thread's barrier operations before it (`cutAt`), then by the position: program order
keeps `c` or raises it (`cutAt_mono`); at an arrive and a wait of one barrier `b` and phase, both
threads take `b`, so both arrive counts are those of prefixes of `G` (`arrivePhase_proj`), and the
waiting thread has arrived at `b` before the wait (`paired_wait`), so its prefix is longer. -/
theorem bars_lin_proj {P : Litmus} (hP : P.Paired) (hB : ProjBars P) :
    ∃ n, ∃ e : InstrPos P ≃ Fin n, (∀ p q, PosPo P p q → e p < e q) ∧ (linTr P e).Valid := by
  classical
  obtain ⟨G, hG⟩ := hB
  have mem : ∀ x : InstrPos P, P.instrs x.1.1 ∈ P.threads := fun x => instrs_mem x.2.1
  obtain ⟨T, hT⟩ : ∃ T : ℕ → ℕ → Bool, ∀ x : InstrPos P,
      (P.instrs x.1.1).filter Instr.isBar = G.filter (barIn (T x.1.1)) :=
    ⟨fun j => if h : P.instrs j ∈ P.threads then Classical.choose (hG _ h) else fun _ => false,
      fun x => by dsimp only; rw [dite_eq_left (mem x)]; exact Classical.choose_spec (hG _ (mem x))⟩
  obtain ⟨c, hc⟩ : ∃ c : InstrPos P → ℕ, ∀ x, c x = cutAt (barIn (T x.1.1)) G
      (((P.instrs x.1.1).take x.1.2).filter Instr.isBar).length := ⟨_, fun _ => rfl⟩
  obtain ⟨M, hM⟩ : ∃ M, ∀ x : InstrPos P, x.1.2 < M :=
    ⟨(P.threads.map List.length).sum + 1,
      fun x => Nat.lt_succ_of_le (x.2.2.trans (length_le_sum (mem x)))⟩
  have hin : ∀ {x : InstrPos P} {i : Instr}, (P.instrs x.1.1)[x.1.2]? = some i →
      i.isBar = true → barIn (T x.1.1) i = true := fun {x} {i} hi hbar => by
    have h : i ∈ (P.instrs x.1.1).filter Instr.isBar :=
      List.mem_filter.2 ⟨List.mem_of_getElem? hi, hbar⟩
    rw [hT x] at h
    exact (List.mem_filter.1 h).2
  have hsw : ∀ x y : InstrPos P, (posLabel P x).kind = .barArrive →
      (posLabel P y).kind = .barWait → (posLabel P x).bar = (posLabel P y).bar →
      (posLabel P x).phase = (posLabel P y).phase → c x < c y := by
    intro x y hka hkw hb hph
    obtain ⟨ia, pa⟩ := (posLabel_instr x).2.2.1 hka
    obtain ⟨iw, pw⟩ := (posLabel_instr y).2.2.2 hkw
    have hpos := (paired_wait (hP _ (mem y)) iw).resolve_left (by simp)
    have hx : T x.1.1 (posLabel P y).bar = true := hb ▸ hin ia rfl
    have hy : T y.1.1 (posLabel P y).bar = true := hin iw rfl
    rw [pa, pw, waitedPhase, hb, arrivePhase_proj (hT x) hx, arrivePhase_proj (hT y) hy, ← hc,
      ← hc] at hph
    rw [arrivePhase_proj (hT y) hy, ← hc] at hpos
    by_contra hle
    have := filter_take_le (· == Instr.arrive (posLabel P y).bar) G (not_lt.1 hle)
    omega
  obtain ⟨n, e, he⟩ := lin_exists P (fun x => M * c x + x.1.2)
    (fun x y => PosPo P x y ∨ ((posLabel P x).kind = .barArrive ∧
      (posLabel P y).kind = .barWait ∧ (posLabel P x).bar = (posLabel P y).bar ∧
      (posLabel P x).phase = (posLabel P y).phase)) (by
      rintro x y (⟨ht, hlt⟩ | ⟨hka, hkw, hb, hph⟩)
      · have h1 : c x ≤ c y := by
          rw [hc, hc, ht]
          exact cutAt_mono _ _ (filter_take_le _ _ hlt.le)
        have := Nat.mul_le_mul (le_refl M) h1
        show M * c x + x.1.2 < M * c y + y.1.2
        omega
      · have h2 : M * (c x + 1) ≤ M * c y := Nat.mul_le_mul (le_refl M) (hsw x y hka hkw hb hph)
        rw [Nat.mul_add, Nat.mul_one] at h2
        have := hM x
        show M * c x + x.1.2 < M * c y + y.1.2
        omega)
  refine ⟨n, e, fun p q h => he p q (.inl h), fun _ _ h => h.1.1, fun _ _ h => h.1.1,
    fun a b h => ?_⟩
  exact lt_of_eq_of_lt (e.apply_symm_apply a).symm (lt_of_lt_of_eq (he (e.symm a) (e.symm b)
    (.inr ⟨h.1, h.2.1, h.2.2.1, h.2.2.2.1⟩)) (e.apply_symm_apply b))

/-- **A paired program in bounds whose threads take their barrier operations from one list has a
candidate of `Frag.Cands` that is SC-consistent and allowed by the HSA model at every launch where
it is placed** (B301; every `P` and `L` with `Litmus.Placed`, `Litmus.InBounds`, `Litmus.Paired`
and `ProjBars`, the launch of any number of CTAs; the threads may take different barriers): the
candidate of `bars_lin_proj`'s valid interleaving (`lin_cands`, `scConsistent_iff`: its
dependencies stay in a thread). -/
theorem bars_cands_proj {P : Litmus} {L : Launch} (hL : P.Placed L) (hB : P.InBounds)
    (hP : P.Paired) (hS : ProjBars P) :
    ∃ n, ∃ e : InstrPos P ≃ Fin n, Cands P L (linTr P e).toCand ∧ (linTr P e).Valid ∧
      (linTr P e).toCand.SCConsistent ∧ (linTr P e).toCand.AMDConsistent := by
  obtain ⟨n, e, he, hv⟩ := bars_lin_proj hP hS
  have hX : (linTr P e).toCand.SCConsistent :=
    (PTX.Interleaving.scConsistent_iff hv).2 ⟨fun _ _ h => h.1.2, fun _ _ h => h.1.2⟩
  exact ⟨n, e, lin_cands hL hB e he, hv, hX, hX.amdConsistent⟩

/-- **A paired program whose threads take the same barrier operations has a valid interleaving
along program order** (B301; every `P` with `Litmus.Paired` and `Litmus.SameBars`, no premise on
the launch): a numbering of the positions that extends program order and puts each arrive before
every wait of its barrier and phase, so that its interleaving (`linTr`) is valid. Since round 194
`bars_lin_proj` at `proj_of_same`: the threads take their barrier operations from one list, the
first thread's, every barrier taken. -/
theorem bars_lin {P : Litmus} (hP : P.Paired) (hS : P.SameBars) :
    ∃ n, ∃ e : InstrPos P ≃ Fin n, (∀ p q, PosPo P p q → e p < e q) ∧ (linTr P e).Valid :=
  bars_lin_proj hP (proj_of_same hS)

/-- **A paired program in bounds whose threads take the same barrier operations has a candidate of
`Frag.Cands` that is SC-consistent and allowed by the HSA model at every launch where it is
placed** (B301; every `P` and `L` with `Litmus.Placed`, `Litmus.InBounds`, `Litmus.Paired` and
`Litmus.SameBars`, the launch of any number of CTAs): `bars_cands_proj` at `proj_of_same`. -/
theorem bars_cands {P : Litmus} {L : Launch} (hL : P.Placed L) (hB : P.InBounds) (hP : P.Paired)
    (hS : P.SameBars) :
    ∃ n, ∃ e : InstrPos P ≃ Fin n, Cands P L (linTr P e).toCand ∧ (linTr P e).Valid ∧
      (linTr P e).toCand.SCConsistent ∧ (linTr P e).toCand.AMDConsistent :=
  bars_cands_proj hL hB hP (proj_of_same hS)

/-! ## The fragment programs `vQ` and `sQ` -/

/-- **`vQ md z n k p q wa ra B` has a candidate of `Frag.Cands` at `ringL n` exactly when it is in
bounds** (every `md`, word size `z`, `n`, `k`, counts `p` and `q` of each round
and worker, `wa`, `ra` and `B`): `cands_exist_iff` at `v_placed`; `v_inb` gives the bounds from
the words. -/
theorem v_cands_iff (md : ℕ) (z : ℕ → ℕ → ℕ) (n k : ℕ) (p q : ℕ → ℕ → ℕ)
    (wa ra : ℕ → ℕ → ℕ → ℕ) (B : ℕ) :
    (∃ X, Cands (vQ md z n k p q wa ra B) (ringL n) X) ↔ (vQ md z n k p q wa ra B).InBounds :=
  (cands_exist_iff _ _).trans (and_iff_right (v_placed md z n k p q wa ra B))

/-- **Every fragment program `vQ` in bounds with disjoint writes has a candidate every model
allows, whatever its counts** (B301; `md` 1 or 2, every word size `z`, `n`, `k`, counts `p` and
`q` of each round and worker, `wa`, `ra` and `B` such that `vQ md z n k p q wa ra B` is in bounds,
`v_inb`, and `vR z n k p q wa ra` has `DisjointWrites`; at the launch `ringL n`): `bars_cands` at
`v_placed` and `v_prog`'s `Litmus.Paired` and `Litmus.SameBars` gives a candidate in
`Frag.Cands` that is SC-consistent and allowed by the HSA model; it has no data race at any fence
proxy and causality shape (`v_noRace`), so PTX95 allows it at every option (`tsc_ww`), and it
embeds `vR z n k p q wa ra` (`v_embed`). -/
theorem v_lin_disj {md : ℕ} {z : ℕ → ℕ → ℕ} {n k : ℕ} {p q : ℕ → ℕ → ℕ}
    {wa ra : ℕ → ℕ → ℕ → ℕ} {B : ℕ} (hmd : md = 1 ∨ md = 2)
    (hB : (vQ md z n k p q wa ra B).InBounds) (hD : (vR z n k p q wa ra).DisjointWrites) :
    ∃ X : PTX.Cand, Cands (vQ md z n k p q wa ra B) (ringL n) X ∧ X.SCConsistent ∧
      X.AMDConsistent ∧ (∀ o, X.Allowed o) ∧ (∀ fp cs, ¬ X.DataRace fp cs) ∧
      ∃ f, CandEmbeds (vR z n k p q wa ra) X f := by
  obtain ⟨hP, -, -, hS⟩ := v_prog md z n k p q wa ra B
  obtain ⟨_, e, hC, hv, hX, hA⟩ := bars_cands (v_placed md z n k p q wa ra B) hB hP hS
  obtain ⟨pos, hlab, hpo, -⟩ := hC.2.2
  exact ⟨_, hC, hX, hA, fun o => tsc_ww o hv fun w w' ℓ _ _ hc hr =>
    v_noRace hmd hD hC o.fenceProxy o.causality ⟨w, w', ℓ, hc, hr⟩,
    fun fp cs => v_noRace hmd hD hC fp cs, _, v_embed hmd pos hlab hpo⟩

/-- **Every round program over `ℕ` with disjoint writes has a candidate of its one-byte fragment
program that every model allows and that embeds it, whatever its counts** (B301; every
`P : Rounds ℕ`, `md` 1 or 2 and `B` such that each location of `P.writes r i` and `P.reads r i`
is below `B` at every `r < P.rounds` and `i < P.workers`, and `P` has `DisjointWrites`; at the
launch `ringL P.workers`): `v_lin_disj` at `sQ md P B` (`v_inb`: one-byte words below `B`;
`vR_self`) and `v_embed_self`. -/
theorem s_lin_disj (P : Rounds ℕ) {md B : ℕ} (hmd : md = 1 ∨ md = 2)
    (hB : ∀ r < P.rounds, ∀ i < P.workers, (∀ ℓ ∈ P.writes r i, ℓ < B) ∧ ∀ ℓ ∈ P.reads r i, ℓ < B)
    (hD : P.DisjointWrites) :
    ∃ X : PTX.Cand, Cands (sQ md P B) (ringL P.workers) X ∧ X.SCConsistent ∧ X.AMDConsistent ∧
      (∀ o, X.Allowed o) ∧ (∀ fp cs, ¬ X.DataRace fp cs) ∧ ∃ f, CandEmbeds P X f := by
  have hw : ∀ (l : List ℕ), (∀ ℓ ∈ l, ℓ < B) → ∀ j < l.length, l.getD j 0 % 1 = 0 ∧
      l.getD j 0 + 1 ≤ B := fun l h j hj => ⟨Nat.mod_one _, by
    rw [List.getD_eq_getElem?_getD, List.getElem?_eq_getElem hj, Option.getD_some]
    exact h _ (List.getElem_mem _)⟩
  rw [← vR_self P] at hD
  obtain ⟨X, hC, hX, hA, hO, hR, -⟩ := v_lin_disj hmd (v_inb (md := md) (B := B)
    (z := fun _ _ => 1) (n := P.workers) (k := P.rounds) (p := fun r i => (P.writes r i).length)
    (q := fun r i => (P.reads r i).length) (wa := fun r i j => (P.writes r i).getD j 0)
    (ra := fun r i j => (P.reads r i).getD j 0) fun r hr i hi =>
      ⟨Nat.one_pos, hw _ (hB r hr i hi).1, hw _ (hB r hr i hi).2⟩) hD
  obtain ⟨pos, hlab, hpo, -⟩ := hC.2.2
  exact ⟨X, hC, hX, hA, hO, hR, v_embed_self P hmd pos hlab hpo⟩

/-! ## Round 192's `v_instB` -/

/-- **The program of round 192's `v_instB` has no candidate** (every `md`, launch
`L` and candidate `X`): its round program has `DisjointWrites`, the premise of the value theorems,
but the worker `1` stores its two-byte word at `waB 0 1 = 3`, and `Litmus.InBoundsInstr` asks
`3 % 2 = 0`, so the program is not in bounds and `Frag.Cands` is empty, and `v_instB` holds by
vacuity. -/
theorem v_misaligned_noCands :
    (vR zB 3 1 (fun _ _ => 1) qB waB raB).DisjointWrites ∧
      ∀ md L X, ¬ Cands (vQ md zB 3 1 (fun _ _ => 1) qB waB raB 9) L X := by
  refine ⟨show ∀ r < 1, ((List.range 3).flatMap
    ((vR zB 3 1 (fun _ _ => 1) qB waB raB).writes r)).Nodup by decide, fun md L X hC => ?_⟩
  have ht : (List.range 1).flatMap (vb md zB (fun _ _ => 1) qB waB raB 1) ∈
      (vQ md zB 3 1 (fun _ _ => 1) qB waB raB 9).threads :=
    List.mem_map.2 ⟨1, List.mem_range.2 (by omega), rfl⟩
  have h0 := hC.2.1 _ ht _ (List.mem_flatMap.2 ⟨0, List.mem_range.2 Nat.one_pos,
    List.mem_of_getElem? (mblk_st_at (md := md) (z := zB 0 1) (q := qB 0 1) (a := waB 0 1)
      (b := raB 0 1) (show 0 < 1 from Nat.one_pos))⟩)
  exact absurd h0.2.2 (by decide)

/-- **Round 192's `v_instB`, a statement that holds by vacuity** (restored in round 194 to its statement at ac9ea2aa): the `v` theorems' conclusions at three workers
and one round at the misaligned bases `waB`, whose fragment program has no candidate at any `md`
and launch (`v_misaligned_noCands`), so each conclusion about candidates holds by `absurd`. The
instance at the aligned bases `waV`, with candidates, is GPUCoreTest/RoundsMulti.lean's
`v_instBa`. -/
theorem v_instB :
    zB 0 0 ≠ zB 0 1 ∧ qB 0 0 ≠ qB 0 1 ∧
    (vR zB 3 1 (fun _ _ => 1) qB waB raB).DisjointWrites ∧
    (∀ L X, Cands (vQ 1 zB 3 1 (fun _ _ => 1) qB waB raB 9) L X → ∀ o, X.Allowed o →
      ∃ f, CandEmbeds (vR zB 3 1 (fun _ _ => 1) qB waB raB) X f ∧
        (∀ x y, (vR zB 3 1 (fun _ _ => 1) qB waB raB).Bar x y → X.BarSW (f x) (f y)) ∧
        XValue X f (X.SW o.fenceProxy)) ∧
    (∀ L X, Cands (vQ 1 zB 3 1 (fun _ _ => 1) qB waB raB 9) L X → X.SCConsistent →
      ∃ f, CandEmbeds (vR zB 3 1 (fun _ _ => 1) qB waB raB) X f ∧
        (∀ x y, (vR zB 3 1 (fun _ _ => 1) qB waB raB).Bar x y → X.BarSW (f x) (f y)) ∧
        XValue X f fun a b => X.Com a b ∨ X.BarSW a b ∨ X.sc a b) ∧
    (∀ L X, Cands (vQ 2 zB 3 1 (fun _ _ => 1) qB waB raB 9) L X → X.AMDConsistent →
      ∃ f, CandEmbeds (vR zB 3 1 (fun _ _ => 1) qB waB raB) X f ∧
        (∀ x y, (vR zB 3 1 (fun _ _ => 1) qB waB raB).Bar x y → X.HsaBarSync (f x) (f y)) ∧
        XValue X f fun a b => X.HsaSSO a b ∨ X.HsaBarSync a b) ∧
    ∀ md, (md = 1 ∨ md = 2) → ∀ L X, Cands (vQ md zB 3 1 (fun _ _ => 1) qB waB raB 9) L X →
      ∀ fp cs, ¬ X.DataRace fp cs :=
  ⟨by decide, by decide, v_misaligned_noCands.1,
    fun L X hC => absurd hC (v_misaligned_noCands.2 1 L X),
    fun L X hC => absurd hC (v_misaligned_noCands.2 1 L X),
    fun L X hC => absurd hC (v_misaligned_noCands.2 2 L X),
    fun md _ L X hC => absurd hC (v_misaligned_noCands.2 md L X)⟩

/-! ## Instances -/

/-- The word size of the worker `i` of the third instance in the round `r`: `r + i + 1` bytes. -/
abbrev zC : ℕ → ℕ → ℕ := fun r i => r + i + 1

/-- The words the worker `i` of the third instance writes in the round `r`: `r + 2 - i` of them. -/
abbrev pC : ℕ → ℕ → ℕ := fun r i => r + 2 - i

/-- The word `j` the worker `i` of the third instance writes in the round `r`: at
`6 * i + (r + i + 1) * j`. -/
abbrev waC : ℕ → ℕ → ℕ → ℕ := fun r i j => 6 * i + (r + i + 1) * j

/-- The word the worker `i` of the third instance reads: at `6 * (1 - i)`, the other worker's
first. -/
abbrev raC : ℕ → ℕ → ℕ → ℕ := fun _ i _ => 6 * (1 - i)

/-- **The `v` theorems at two workers and two rounds whose word sizes and counts differ** (`zC`,
`pC`, one read word, `waC`, `raC`, 12 bytes): in the round `r` the worker `i` writes `r + 2 - i`
words of `r + i + 1` bytes (the worker `0` the bytes `0` and `1`, then `0` to `5`; the worker `1`
the bytes `6` and `7`, then `6` to `11`) and reads one word of that size at the other worker's
first. The word sizes and the counts differ between the workers and between the rounds.
The writes are disjoint, so the conclusions of `v_ptx95_all`, `v_sc_all`, `v_hsa_all` and
`v_noRace` hold at every candidate of `vQ 1` and `vQ 2` as in `v_instA`; `v_runs` exhibits one. -/
theorem v_instC :
    (zC 0 0 ≠ zC 0 1 ∧ zC 0 0 ≠ zC 1 0) ∧ (pC 0 0 ≠ pC 0 1 ∧ pC 0 0 ≠ pC 1 0) ∧
    (vR zC 2 2 pC (fun _ _ => 1) waC raC).DisjointWrites ∧
    (∀ L X, Cands (vQ 1 zC 2 2 pC (fun _ _ => 1) waC raC 12) L X → ∀ o, X.Allowed o →
      ∃ f, CandEmbeds (vR zC 2 2 pC (fun _ _ => 1) waC raC) X f ∧
        (∀ x y, (vR zC 2 2 pC (fun _ _ => 1) waC raC).Bar x y → X.BarSW (f x) (f y)) ∧
        XValue X f (X.SW o.fenceProxy)) ∧
    (∀ L X, Cands (vQ 1 zC 2 2 pC (fun _ _ => 1) waC raC 12) L X → X.SCConsistent →
      ∃ f, CandEmbeds (vR zC 2 2 pC (fun _ _ => 1) waC raC) X f ∧
        (∀ x y, (vR zC 2 2 pC (fun _ _ => 1) waC raC).Bar x y → X.BarSW (f x) (f y)) ∧
        XValue X f fun a b => X.Com a b ∨ X.BarSW a b ∨ X.sc a b) ∧
    (∀ L X, Cands (vQ 2 zC 2 2 pC (fun _ _ => 1) waC raC 12) L X → X.AMDConsistent →
      ∃ f, CandEmbeds (vR zC 2 2 pC (fun _ _ => 1) waC raC) X f ∧
        (∀ x y, (vR zC 2 2 pC (fun _ _ => 1) waC raC).Bar x y → X.HsaBarSync (f x) (f y)) ∧
        XValue X f fun a b => X.HsaSSO a b ∨ X.HsaBarSync a b) ∧
    ∀ md, (md = 1 ∨ md = 2) → ∀ L X, Cands (vQ md zC 2 2 pC (fun _ _ => 1) waC raC 12) L X →
      ∀ fp cs, ¬ X.DataRace fp cs :=
  have hD : (vR zC 2 2 pC (fun _ _ => 1) waC raC).DisjointWrites := show ∀ r < 2,
    ((List.range 2).flatMap ((vR zC 2 2 pC (fun _ _ => 1) waC raC).writes r)).Nodup by decide
  ⟨by decide, by decide, hD, fun _ _ hC _ hA => v_ptx95_all hD hC hA,
    fun _ _ hC hX => v_sc_all hD hC hX, fun _ _ hC hX => v_hsa_all hD hC hX,
    fun _ hmd _ _ hC fp cs => v_noRace hmd hD hC fp cs⟩

/-- **The programs of `v_instA`, `v_instBa` and `v_instC` have a candidate every model allows**
(B301; `md` 1 or 2): `v_lin_disj` at each, in bounds by `v_inb`, with its
`DisjointWrites`; at `ringL 2`, `ringL 3` and `ringL 2`. -/
theorem v_runs (md : ℕ) (hmd : md = 1 ∨ md = 2) :
    (∃ X : PTX.Cand, Cands (vQ md zA 2 2 pA qA waA raA 4) (ringL 2) X ∧ X.SCConsistent ∧
      X.AMDConsistent ∧ (∀ o, X.Allowed o) ∧ (∀ fp cs, ¬ X.DataRace fp cs) ∧
      ∃ f, CandEmbeds (vR zA 2 2 pA qA waA raA) X f) ∧
    (∃ X : PTX.Cand, Cands (vQ md zB 3 1 (fun _ _ => 1) qB waV raB 9) (ringL 3) X ∧
      X.SCConsistent ∧ X.AMDConsistent ∧ (∀ o, X.Allowed o) ∧ (∀ fp cs, ¬ X.DataRace fp cs) ∧
      ∃ f, CandEmbeds (vR zB 3 1 (fun _ _ => 1) qB waV raB) X f) ∧
    (∃ X : PTX.Cand, Cands (vQ md zC 2 2 pC (fun _ _ => 1) waC raC 12) (ringL 2) X ∧
      X.SCConsistent ∧ X.AMDConsistent ∧ (∀ o, X.Allowed o) ∧ (∀ fp cs, ¬ X.DataRace fp cs) ∧
      ∃ f, CandEmbeds (vR zC 2 2 pC (fun _ _ => 1) waC raC) X f) :=
  ⟨v_lin_disj hmd (v_inb (by decide)) v_instA.2.2.1, v_lin_disj hmd (v_inb (by decide))
    v_instBa.2.2.1, v_lin_disj hmd (v_inb (by decide)) v_instC.2.2.1⟩

/-- **`sP2` and `sP3` have a candidate of their one-byte fragment programs every model allows**
(B301; `md` 1 or 2): `s_lin_disj` at each, with its locations below 4 and 12 and
its `DisjointWrites`; at `ringL 2` and `ringL 3`. -/
theorem s_runs (md : ℕ) (hmd : md = 1 ∨ md = 2) :
    (∃ X : PTX.Cand, Cands (sQ md sP2 4) (ringL 2) X ∧ X.SCConsistent ∧ X.AMDConsistent ∧
      (∀ o, X.Allowed o) ∧ (∀ fp cs, ¬ X.DataRace fp cs) ∧ ∃ f, CandEmbeds sP2 X f) ∧
    (∃ X : PTX.Cand, Cands (sQ md sP3 12) (ringL 3) X ∧ X.SCConsistent ∧ X.AMDConsistent ∧
      (∀ o, X.Allowed o) ∧ (∀ fp cs, ¬ X.DataRace fp cs) ∧ ∃ f, CandEmbeds sP3 X f) :=
  ⟨s_lin_disj sP2 hmd (by decide)
      (show ∀ r < 1, ((List.range 2).flatMap (sP2.writes r)).Nodup by decide),
    s_lin_disj sP3 hmd (by decide)
      (show ∀ r < 2, ((List.range 3).flatMap (sP3.writes r)).Nodup by decide)⟩

-- Audit 193 L1: at zero workers or zero rounds `v_lin_disj`'s premises hold vacuously, so it gives
-- a candidate every model allows at every word size, `z = 0` included.
example (md : ℕ) (hmd : md = 1 ∨ md = 2) (z : ℕ → ℕ → ℕ) (k : ℕ) (p q : ℕ → ℕ → ℕ)
    (wa ra : ℕ → ℕ → ℕ → ℕ) (B : ℕ) :
    ∃ X : PTX.Cand, Cands (vQ md z 0 k p q wa ra B) (ringL 0) X ∧ X.SCConsistent ∧
      X.AMDConsistent ∧ (∀ o, X.Allowed o) ∧ (∀ fp cs, ¬ X.DataRace fp cs) ∧
      ∃ f, CandEmbeds (vR z 0 k p q wa ra) X f :=
  v_lin_disj hmd (v_inb fun _ _ i hi => absurd hi (Nat.not_lt_zero i)) fun _ _ => List.nodup_nil

example (md : ℕ) (hmd : md = 1 ∨ md = 2) (z : ℕ → ℕ → ℕ) (n : ℕ) (p q : ℕ → ℕ → ℕ)
    (wa ra : ℕ → ℕ → ℕ → ℕ) (B : ℕ) :
    ∃ X : PTX.Cand, Cands (vQ md z n 0 p q wa ra B) (ringL n) X ∧ X.SCConsistent ∧
      X.AMDConsistent ∧ (∀ o, X.Allowed o) ∧ (∀ fp cs, ¬ X.DataRace fp cs) ∧
      ∃ f, CandEmbeds (vR z n 0 p q wa ra) X f :=
  v_lin_disj hmd (v_inb fun r hr => absurd hr (Nat.not_lt_zero r))
    fun r hr => absurd hr (Nat.not_lt_zero r)


/-! ## Instances whose threads take different barrier operations, and `crP` (B301) -/

/-- Two threads of one CTA that take different barrier operations: `t0` stores `1` at the byte
`0` and takes the barriers `0` and `1` (`bar.sync 0; bar.sync 1`), `t1` takes the barrier `0`
alone and then loads the byte `0`. -/
def dbP2 : Litmus where
  threads := [[.st 0 1 (.imm [1]) .relaxed .gpu, .arrive 0, .wait 0, .arrive 1, .wait 1],
    [.arrive 0, .wait 0, .ld 0 0 1 .relaxed .gpu]]
  pos t := (0, 0, 0, t)
  init _ := 0
  bytes := 1

/-- Three threads of one CTA that take different barrier operations: `t1` stores `1` at the byte
`0` and takes the barrier `0`, `t0` takes the barriers `0` and then `1`, and `t2` takes the
barrier `1` and then loads the byte `0`. -/
def dbP3 : Litmus where
  threads := [[.arrive 0, .wait 0, .arrive 1, .wait 1],
    [.st 0 1 (.imm [1]) .relaxed .gpu, .arrive 0, .wait 0],
    [.arrive 1, .wait 1, .ld 0 0 1 .relaxed .gpu]]
  pos t := (0, 0, 0, t)
  init _ := 0
  bytes := 1

/-- **`dbP2` and `dbP3` take their barrier operations from one list** (`ProjBars`): the list
`bar.sync 0; bar.sync 1`, every barrier for `dbP2`'s `t0` and `dbP3`'s `t0`, the barrier `0` for
`dbP2`'s `t1` and `dbP3`'s `t1`, the barrier `1` for `dbP3`'s `t2`. -/
theorem db_proj : ProjBars dbP2 ∧ ProjBars dbP3 := by
  refine ⟨⟨[.arrive 0, .wait 0, .arrive 1, .wait 1], fun t ht => ?_⟩,
    ⟨[.arrive 0, .wait 0, .arrive 1, .wait 1], fun t ht => ?_⟩⟩
  · simp only [dbP2, List.mem_cons, List.not_mem_nil, or_false] at ht
    rcases ht with rfl | rfl
    · exact ⟨fun _ => true, by decide⟩
    · exact ⟨fun b => b == 0, by decide⟩
  · simp only [dbP3, List.mem_cons, List.not_mem_nil, or_false] at ht
    rcases ht with rfl | rfl | rfl
    · exact ⟨fun _ => true, by decide⟩
    · exact ⟨fun b => b == 0, by decide⟩
    · exact ⟨fun b => b == 1, by decide⟩

/-- **`dbP2` and `dbP3` have a candidate every model allows although their threads take different
barrier operations** (B301; two programs of two and three threads): each is paired, in bounds,
placed at `lbL` and `ringL 3`, fails `Litmus.SameBars` and takes its barrier operations from one
list (`db_proj`), so `bars_cands_proj` gives a candidate of `Frag.Cands` there that is
SC-consistent and allowed by the HSA model. -/
theorem db_runs :
    (dbP2.Paired ∧ ¬ dbP2.SameBars ∧ ∃ X : PTX.Cand, Cands dbP2 lbL X ∧ X.SCConsistent ∧
      X.AMDConsistent) ∧
    (dbP3.Paired ∧ ¬ dbP3.SameBars ∧ ∃ X : PTX.Cand, Cands dbP3 (ringL 3) X ∧ X.SCConsistent ∧
      X.AMDConsistent) := by
  obtain ⟨n, e, hC, -, hX, hA⟩ := bars_cands_proj (L := lbL) (by decide) (by decide) (by decide)
    db_proj.1
  obtain ⟨n', e', hC', -, hX', hA'⟩ := bars_cands_proj (L := ringL 3) (by decide) (by decide)
    (by decide) db_proj.2
  exact ⟨⟨by decide, by decide, _, hC, hX, hA⟩, ⟨by decide, by decide, _, hC', hX', hA'⟩⟩

/-- In a thread whose barrier operations are `G.filter (barIn S)` and that takes the barriers `0`
and `1`, its operations at those two barriers are `G`'s. -/
theorem proj_01 {G t : List Instr} {S : ℕ → Bool} (h : t.filter Instr.isBar = G.filter (barIn S))
    (h0 : Instr.arrive 0 ∈ t) (h1 : Instr.arrive 1 ∈ t) :
    (t.filter Instr.isBar).filter (barIn fun b => b == 0 || b == 1) =
      G.filter (barIn fun b => b == 0 || b == 1) := by
  have hS : ∀ b, Instr.arrive b ∈ t → S b = true := fun b hb => by
    have hm : Instr.arrive b ∈ t.filter Instr.isBar := List.mem_filter.2 ⟨hb, rfl⟩
    rw [h] at hm
    exact (List.mem_filter.1 hm).2
  rw [h, List.filter_filter]
  refine List.filter_congr fun i _ => ?_
  cases i with
  | arrive b =>
    by_cases hb0 : b = 0
    · subst hb0; simp [barIn, hS 0 h0]
    · by_cases hb1 : b = 1
      · subst hb1; simp [barIn, hS 1 h1]
      · simp [barIn, hb0, hb1]
  | wait b =>
    by_cases hb0 : b = 0
    · subst hb0; simp [barIn, hS 0 h0]
    · by_cases hb1 : b = 1
      · subst hb1; simp [barIn, hS 1 h1]
      · simp [barIn, hb0, hb1]
  | _ => simp [barIn]

/-- **`crP` does not take its barrier operations from one list** (the control of `ProjBars`;
audit 174 H2's crossed program, GPUCoreTest/Frag.lean): its two threads both take the barriers
`0` and `1`, so both would take `G`'s operations at those barriers in `G`'s order (`proj_01`), but
`t0` takes `bar.sync 0; bar.sync 1` and `t1` `bar.sync 1; bar.sync 0`. It is paired and fails
`Litmus.SameBars` (`cr_prog`), and no candidate of it at `lbL` terminates (`cr_not_terminates`),
so the class `bars_lin_proj` needs excludes it. -/
theorem cr_proj : ¬ ProjBars crP := by
  rintro ⟨G, hG⟩
  obtain ⟨S, hS⟩ := hG [.arrive 0, .wait 0, .arrive 1, .wait 1] (by decide)
  obtain ⟨S', hS'⟩ := hG [.arrive 1, .wait 1, .arrive 0, .wait 0] (by decide)
  have h := (proj_01 hS (by decide) (by decide)).trans (proj_01 hS' (by decide) (by decide)).symm
  exact absurd h (by decide)

end GPUCore.Par.Rounds.FragTest
