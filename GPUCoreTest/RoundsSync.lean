module

public import GPUCoreTest.RoundsOut

/-! # The synchronization controls of the copy with its output stores

GPUCoreTest/RoundsOut.lean's `copy_out` states that on every run PTX95, SC or the HSA model
allows, the output store of each lane of `roL md n m I` writes the byte TorchLean's `runBlock`
stores for the lane, and `copy_dst` that it writes it at TorchLean's destination. This module
gives the controls on that program and the HSA race of the controls of round 198.

* `ldst_race`, `cands_race` (every program, launch and candidate in `Frag.Cands` that terminates,
  whose writes are weak and that has no `Cand.HsaBarSync`): a load and a store of one byte in two
  threads are an HSA race (`Cand.HsaRace`): HSA happens-before is program order there
  (`hb_po`), which stays in one thread. `not_wd`: an HSA-consistent candidate with a race refutes
  `AMDWellDefined` of the program.
* `out_stale` (every `n`, `m ≥ n`, block `b`, reader, initial memory `I` holding
  the inputs, and lane `i` with `n - 1 - i ≠ i`): `roL 0 n m I`, `copy_out`'s `roL 1 n m I` with
  its arrives and waits removed (`wsync 0` is empty; it is `dropBars (roL 1 n m I)`, `ro0_drop`),
  the same inputs, initial memory and scratch, has a terminating run that PTX95 allows at every
  option, isomorphic to an SC-consistent candidate, whose candidate the HSA model's clauses admit
  (`AMDConsistent`) and has an HSA race, at which the output store of the lane `i` writes the
  initial scratch byte `I (n + (n - 1 - i))` at its output byte `i` (`OutStale`): where that byte
  is not `I (n - 1 - i)`, the pair (`outAddr n b i`, that byte), the key `b * n + i` with the
  stale byte, is not in TorchLean's output; the byte may be in it at another key (`stale_pair`,
  audit 199 M4). `out_staleS` adds that the run's own candidate is
  SC-consistent (`iso_sc`). `out_controls`: at `n = 2`, `n = 3` (lanes `0`, `2`) and `n = 4`, at
  `copy_reg_insts`' memory, where the two bytes differ.
* `copy_staleR` (`copy_stale`'s premises): `copy_stale`'s HSA witness itself is
  SC-consistent, HSA-consistent, terminating and racy (`copy_staleT`, `rg0_racy`).
* `fen_racy`, `fcopy_racy`, `fen_not_wd`: every terminating candidate of
  `rgFen n m I` in `Frag.Cands` at `n ≥ 2` has an HSA race, so `fcopy_stale`'s run is a racy
  consistent candidate and `rgFen n m I` is not `AMDWellDefined` at `ringL n`.
* `bar_racy`, `bar_runs`, `bar_not_wd`, `obar_racy`, `obar_runs`, `obar_not_wd` (  the missing-fence control: barriers kept, fences removed; every `n ≥ 2`, `m ≥ n` and `I`):
  `rgL 1 n m I` and `roL 1 n m I` have no fence, so their barriers give no HSA synchronization
  (`Cand.HsaBarSync` needs fences); every terminating candidate has an HSA race, each has a
  terminating run PTX95 allows at every option and the HSA model's clauses admit, and neither is
  `AMDWellDefined`. On PTX95 the barrier alone orders: `copy_reg` and `copy_out` at `md = 1`.
* `bar_stale` (every `n ≥ 2`, `m ≥ n` and `I`): a terminating run of `rgL 1 n m I`
  whose candidate the HSA model's clauses admit and that has an HSA race, in which the mirrored
  load of the lane `0` returns the initial scratch byte: a racy consistent candidate, not a run
  of an `AMDWellDefined` program. `obar_stale`: the same for `roL 1 n m I`. `tr_amd`: an
  interleaving without `Cand.HsaBarSync` meets the HSA model's clauses; `stale_run` (every program
  without fences whose candidates terminate): a load whose thread writes none of its byte reads
  the initial byte on such a run; `bars_terminates`, with `rg1_get`, `rg1_lab`, `rg1_terminates`,
  `ro1_get`, `ro1_lab` and `ro1_terminates`: every candidate of `rgL 1 n m I` and `roL 1 n m I`
  terminates.
* `stale_pos` (`stale_run`'s premises): `stale_run` with the positions of its run,
  an equivalence `pos` of its events with the program's positions that preserves the labels and
  program order, the stale load at the position `(a, j)`; `stale_run` is derived from it.
* `bar_fresh`, `obar_fresh` (every `n`, `m`, `I`, launch where the program is
  placed): on every run of `rgL 1 n m I` (`roL 1 n m I`) whose candidate PTX95 allows at an option
  or is SC-consistent, the load at `(0, 8)` does not read the byte `n + (n - 1)` from no write: it
  returns `I (n - 1)`, from the store at `(n - 1, 5)`. `bar_valid`, `bar_invalid`, `bar_lin`, and
  the `obar_` forms: on every valid interleaving (`Interleaving.Valid`) of positions that extend
  program order, that load reads from that store, so the numbering `stale_run` uses (the load
  before every position of the other threads) is not valid at `n ≥ 2`, and no run isomorphic to
  a valid interleaving's candidate has the stale load (`mirror_fresh`: the read of a byte with one
  read and one write position reads from the write). `bar_staleW`, `obar_staleW` (`StaleWit`,
  `staleW_of`): `bar_stale`'s and `obar_stale`'s runs with their positions, neither SC-consistent
  nor allowed by PTX95 at any option. The HSA model's clauses (`Cand.AMDConsistent`) admit these candidates: they are
  candidates of a numbering in which a wait precedes the arrives of its phase.
* `copy_done1` (`copy_dstE`'s premises, a run of `roL 1 n m I` PTX95 allows at an
  option or SC-consistent): `DstDone`'s conclusion at `roL 1` without its termination premise
  (`ro1_terminates`): the run terminates, each output store is reached, and the entry `i` of
  TorchLean's output is `(outAddr n b i, that store's byte)`.
-/

@[expose] public section

namespace GPUCore.Par.Rounds.FragTest

open GPUCore GPUCore.Frag GPUCore.Frag.Test GPUCore.Frag.AMDTest PTX

/-! ## HSA races of candidates without HSA synchronization -/

/-- **HSA happens-before without synchronization stays in one thread** (every program, launch,
candidate in `Frag.Cands` whose writes are weak and that has no `Cand.HsaBarSync`, positions
`pos` of `Frag.Cands`): `Cand.HsaSSO` needs a strong write, so every step of HSA happens-before
is program order, which `Frag.Cands` makes the order of the positions of one thread. -/
theorem hb_po {X : PTX.Cand} (hW : ∀ a, (X.lab a).IsWrite → (X.lab a).sem = .weak)
    (hB : ∀ a b, ¬ X.HsaBarSync a b) (ht : ∀ a b c, X.po a b → X.po b c → X.po a c)
    {a b : X.E} (h : X.HsaHB a b) : X.po a b := by
  have step : ∀ a b, X.HsaStep a b → X.po a b := by
    rintro a b (h | h | h)
    · exact h
    · exact absurd (hW a h.1) h.2.1
    · exact absurd h (hB a b)
  unfold PTX.Cand.HsaHB at h
  induction h with
  | single h => exact step _ _ h
  | tail _ h ih => exact ht _ _ _ ih (step _ _ h)

/-- **No HSA synchronization through a barrier without fences or without arrives** (every
program, launch and candidate in `Frag.Cands` with no fence label or no arrive label):
`Cand.HsaBarSync` needs a fence and an arrive. -/
theorem cands_noSync {P : Litmus} {L : Launch} {X : PTX.Cand} (hC : Cands P L X)
    (h : (∀ p, (posLabel P p).kind ≠ .fence) ∨ ∀ p, (posLabel P p).kind ≠ .barArrive)
    (a b : X.E) : ¬ X.HsaBarSync a b := by
  obtain ⟨-, -, pos, hlab, -⟩ := hC
  rintro ⟨hf, -, -, -, -, A, -, -, hA, -⟩
  rcases h with h | h
  · rw [hlab] at hf
    exact h _ hf
  · rw [hlab] at hA
    exact h _ hA

/-- **Two accesses of one byte in two threads, one a write, race** (every program, launch,
terminating candidate in `Frag.Cands` whose writes are weak and that has no `Cand.HsaBarSync`,
positions `p` and `q` of two threads that access the byte `ℓ`, `q` a write): the events at `p` and
`q` are an HSA race (`Cand.HsaRace`): they conflict, are reached, are unordered by HSA
happens-before (`hb_po`) and are not both strong. -/
theorem cands_race {P : Litmus} {L : Launch} {X : PTX.Cand} (hC : Cands P L X)
    (hW : ∀ p, (posLabel P p).IsWrite → (posLabel P p).sem = .weak)
    (hB : ∀ a b, ¬ X.HsaBarSync a b) (hT : Frag.Terminates X) {p q : InstrPos P} {ℓ : ℕ}
    (hto : p.1.1 ≠ q.1.1) (hpl : (posLabel P p).Byte ℓ) (hql : (posLabel P q).Byte ℓ)
    (hqw : (posLabel P q).IsWrite) : X.HsaRace := by
  obtain ⟨-, -, pos, hlab, hpo, -⟩ := hC
  have hW' : ∀ a, (X.lab a).IsWrite → (X.lab a).sem = .weak := fun a h => by
    rw [hlab] at h ⊢
    exact hW _ h
  have ht : ∀ a b c, X.po a b → X.po b c → X.po a c := fun a b c h1 h2 => by
    obtain ⟨g1, g2⟩ := (hpo _ _).1 h1
    obtain ⟨g3, g4⟩ := (hpo _ _).1 h2
    exact (hpo _ _).2 ⟨g1.trans g3, g2.trans g4⟩
  have hth : ∀ a b, X.HsaHB a b → (pos a).1.1 = (pos b).1.1 := fun a b h =>
    ((hpo _ _).1 (hb_po hW' hB ht h)).1
  have ha : pos (pos.symm p) = p := pos.apply_symm_apply p
  have hb : pos (pos.symm q) = q := pos.apply_symm_apply q
  refine ⟨pos.symm p, pos.symm q, ℓ, ⟨⟨fun h => hto ?_, ?_, ?_, .inr ?_⟩, hT _, hT _⟩,
    fun h => hto ?_, fun h => hto ?_, fun h => h.2.1 ?_⟩
  · have := congrArg pos h
    rw [ha, hb] at this
    rw [this]
  · rw [hlab, ha]
    exact hpl
  · rw [hlab, hb]
    exact hql
  · rw [hlab, hb]
    exact hqw
  · have := hth _ _ h
    rwa [ha, hb] at this
  · have := hth _ _ h
    rw [ha, hb] at this
    exact this.symm
  · show (X.lab (pos.symm q)).sem = .weak
    rw [hlab, hb]
    exact hW q hqw

/-- **A load and a store of one byte in two threads race** (`cands_race` at the instructions:
every program, launch, terminating candidate in `Frag.Cands` whose writes are weak and that has
no `Cand.HsaBarSync`, the threads `a ≠ b`, a one-byte load of `ℓ` at the position `j` of `a` and a
one-byte store at `ℓ` at the position `k` of `b`). -/
theorem ldst_race {P : Litmus} {L : Launch} {X : PTX.Cand} (hC : Cands P L X)
    (hW : ∀ p, (posLabel P p).IsWrite → (posLabel P p).sem = .weak)
    (hB : ∀ a b, ¬ X.HsaBarSync a b) (hT : Frag.Terminates X) {a b j k r ℓ : ℕ}
    {s s' : PTX.Sem} {c c' : PTX.Scope} {src : Src} (hab : a ≠ b)
    (ha : a < P.threads.length) (hb : b < P.threads.length)
    (hj : (P.instrs a)[j]? = some (.ld r ℓ 1 s c))
    (hk : (P.instrs b)[k]? = some (.st ℓ 1 src s' c')) : X.HsaRace := by
  let p : InstrPos P := ⟨(a, j), ha, (List.getElem?_eq_some_iff.1 hj).1.le⟩
  let q : InstrPos P := ⟨(b, k), hb, (List.getElem?_eq_some_iff.1 hk).1.le⟩
  have hj' : (P.instrs p.1.1)[p.1.2]? = some (.ld r ℓ 1 s c) := hj
  have hk' : (P.instrs q.1.1)[q.1.2]? = some (.st ℓ 1 src s' c') := hk
  obtain ⟨k1, -, a1, s1⟩ := posLabel_ld hj'
  obtain ⟨k2, -, a2, s2⟩ := posLabel_st hk'
  exact cands_race hC hW hB hT (p := p) (q := q) (ℓ := ℓ) hab
    ⟨.inl (.inl k1), by rw [a1], by rw [a1, s1]; omega⟩
    ⟨.inr (.inl k2), by rw [a2], by rw [a2, s2]; omega⟩ (.inl k2)

/-- **A race refutes the HSA contract's applicability** (every supported program, launch and
candidate in `Frag.Cands` that is HSA-consistent and has an HSA race): `AMDWellDefined` fails. -/
theorem not_wd {P : Litmus} (hS : P.Supported) {L : Launch} {X : PTX.Cand} (hC : Cands P L X)
    (hX : X.AMDConsistent) (hR : X.HsaRace) : ¬ AMDWellDefined (ptxProg P hS) L :=
  fun h => (h X hC hX).1 hR

/-- The writes of a program whose every store is weak are weak (every program and position). -/
theorem weak_of_mem {P : Litmus}
    (h : ∀ a < P.threads.length, ∀ addr size src s c, Instr.st addr size src s c ∈ P.instrs a →
      s = .weak) (p : InstrPos P) (hw : (posLabel P p).IsWrite) : (posLabel P p).sem = .weak := by
  obtain ⟨addr, size, src, s, c, hi, -, -⟩ := posLabel_wr hw
  rw [(posLabel_st hi).2.1]
  exact h _ p.2.1 _ _ _ _ _ (List.mem_of_getElem? hi)

/-- No label of a program without fences is a fence (every program and position). -/
theorem noFence_of_mem {P : Litmus}
    (h : ∀ a < P.threads.length, ∀ s c, Instr.fence s c ∉ P.instrs a) (p : InstrPos P) :
    (posLabel P p).kind ≠ .fence := fun hk => by
  rcases hi : (P.instrs p.1.1)[p.1.2]? with _ | ins
  · rw [(posLabel_exit hi).1] at hk
    cases hk
  · rw [posLabel_at hi] at hk
    cases ins with
    | fence s c => exact h _ p.2.1 s c (List.mem_of_getElem? hi)
    | _ => simp [request, evLabel] at hk

/-- **The mirrored load of the lane `0` and the store of the lane `n - 1` race** (every program
with `n ≥ 2` threads whose stores are weak and that has no fence, launch and terminating
candidate in `Frag.Cands`, with the load of the byte `2 * n - 1` at the position `j` of the lane
`0` and the store to it at the position `k` of the lane `n - 1`; `ldst_race`). -/
theorem mirror_race {P : Litmus} {L : Launch} {X : PTX.Cand} {n j k : ℕ} (hn : 2 ≤ n)
    (hC : Cands P L X) (hT : Frag.Terminates X) (hlen : P.threads.length = n)
    (hW : ∀ a < P.threads.length, ∀ addr size src s c, Instr.st addr size src s c ∈ P.instrs a →
      s = .weak) (hF : ∀ a < P.threads.length, ∀ s c, Instr.fence s c ∉ P.instrs a)
    (hj : (P.instrs 0)[j]? = some (.ld 1 (n + (n - 1)) 1 .weak .cta))
    (hk : (P.instrs (n - 1))[k]? = some (.st (n + (n - 1)) 1 (.reg 1) .weak .cta)) :
    X.HsaRace :=
  ldst_race hC (weak_of_mem hW) (cands_noSync hC (.inl (noFence_of_mem hF))) hT (a := 0)
    (b := n - 1) (by omega) (by omega) (by omega) hj hk

/-! ## The instructions of the controls -/

/-- `roL md n m I` has `n` threads. -/
theorem ro_len {md n m : ℕ} {I : ℕ → UInt8} : (roL md n m I).threads.length = n := by
  simp [roL, regP, roV, vQ]

/-- The instructions of a lane of `rgL 1 n m I`: `copy_reg`'s rounds with the barrier
`wsync 1`, an arrive and a wait, and no fence. -/
theorem rg1_instrs {n m a : ℕ} {I : ℕ → UInt8} (ha : a < n) :
    (rgL 1 n m I).instrs a = [.arrive 0, .wait 0, .ld 1 a 1 .weak .cta, .arrive 0, .wait 0,
      .st (n + a) 1 (.reg 1) .weak .cta, .arrive 0, .wait 0, .ld 1 (n + (n - 1 - a)) 1 .weak .cta,
      .arrive 0, .wait 0] := by
  rw [instrs_reg, vinstrs ha]
  simp [vb, mblk, wsync, mst, mld, regI, List.range_succ]

/-- The instructions of a lane of `roL 1 n m I`: `copy_out`'s three rounds with the barrier
`wsync 1`, an arrive and a wait, and no fence. -/
theorem ro1_instrs {n m a : ℕ} {I : ℕ → UInt8} (ha : a < n) :
    (roL 1 n m I).instrs a = [.arrive 0, .wait 0, .ld 1 a 1 .weak .cta, .arrive 0, .wait 0,
      .st (n + a) 1 (.reg 1) .weak .cta, .arrive 0, .wait 0, .ld 1 (n + (n - 1 - a)) 1 .weak .cta,
      .arrive 0, .wait 0, .st a 1 (.reg 1) .weak .cta, .arrive 0, .wait 0, .arrive 0,
      .wait 0] := by
  rw [instrs_reg, vinstrs ha]
  simp [vb, mblk, wsync, mst, mld, regI, List.range_succ, roP, roQ, roWa]

/-- The instructions of a lane of `roL 0 n m I`: the input load, the store of the register `1` at
the byte `n + a`, the load of the mirrored lane's byte and the output store at the byte `a`. -/
theorem ro0_instrs {n m a : ℕ} {I : ℕ → UInt8} (ha : a < n) :
    (roL 0 n m I).instrs a = [.ld 1 a 1 .weak .cta, .st (n + a) 1 (.reg 1) .weak .cta,
      .ld 1 (n + (n - 1 - a)) 1 .weak .cta, .st a 1 (.reg 1) .weak .cta] := by
  rw [instrs_reg, vinstrs ha]
  simp [vb, mblk, wsync, mst, mld, regI, List.range_succ, roP, roQ, roWa]

/-- **`roL 0 n m I` is `roL 1 n m I` without its barriers** (every lane `a < n`): its
instructions are `dropBars (roL 1 n m I)`'s. -/
theorem ro0_drop {n m a : ℕ} {I : ℕ → UInt8} (ha : a < n) :
    (roL 0 n m I).instrs a = (dropBars (roL 1 n m I)).instrs a := by
  rw [instrs_drop, ro0_instrs ha, ro1_instrs ha]
  simp [Instr.isBar]

/-- The instruction at each position of a lane of `roL 0 n m I`. -/
theorem ro0_get {n m a j : ℕ} {I : ℕ → UInt8} {ins : Instr} (ha : a < n)
    (h : ((roL 0 n m I).instrs a)[j]? = some ins) :
    (j = 0 ∧ ins = .ld 1 a 1 .weak .cta) ∨ (j = 1 ∧ ins = .st (n + a) 1 (.reg 1) .weak .cta) ∨
      (j = 2 ∧ ins = .ld 1 (n + (n - 1 - a)) 1 .weak .cta) ∨
      (j = 3 ∧ ins = .st a 1 (.reg 1) .weak .cta) := by
  rw [ro0_instrs ha] at h
  rcases j with _ | _ | _ | _ | j <;> simp at h <;> subst h <;> simp

/-- Every label of `roL 0 n m I` is weak and a read, a write or an exit. -/
theorem ro0_weak {n m : ℕ} {I : ℕ → UInt8} : AllWeak (roL 0 n m I) := fun x => by
  have ha : x.1.1 < n := lt_of_lt_of_eq x.2.1 ro_len
  cases h : ((roL 0 n m I).instrs x.1.1)[x.1.2]? with
  | none => exact ⟨(posLabel_exit h).2, .inr (.inr (posLabel_exit h).1)⟩
  | some ins =>
    rcases ro0_get ha h with ⟨-, rfl⟩ | ⟨-, rfl⟩ | ⟨-, rfl⟩ | ⟨-, rfl⟩
    · exact ⟨(posLabel_ld h).2.1, .inl (posLabel_ld h).1⟩
    · exact ⟨(posLabel_st h).2.1, .inr (.inl (posLabel_st h).1)⟩
    · exact ⟨(posLabel_ld h).2.1, .inl (posLabel_ld h).1⟩
    · exact ⟨(posLabel_st h).2.1, .inr (.inl (posLabel_st h).1)⟩

/-- A write of `roL 0 n m I` is the store at `1` of its lane `a`, of the byte `n + a`, or the
output store at `3`, of the byte `a`; each of one byte. -/
theorem ro0_wr {n m : ℕ} {I : ℕ → UInt8} {x : InstrPos (roL 0 n m I)}
    (hw : (posLabel _ x).IsWrite) :
    ((posLabel _ x).addr = n + x.1.1 ∧ x.1.2 = 1 ∨ (posLabel _ x).addr = x.1.1 ∧ x.1.2 = 3) ∧
      (posLabel _ x).size = 1 := by
  obtain ⟨addr, size, src, s, sc, h, h1, h2⟩ := posLabel_wr hw
  rcases ro0_get (lt_of_lt_of_eq x.2.1 ro_len) h with ⟨_, h'⟩ | ⟨hj, h'⟩ | ⟨_, h'⟩ | ⟨hj, h'⟩
  · cases h'
  · obtain ⟨rfl, rfl, -⟩ := Instr.st.inj h'
    exact ⟨.inl ⟨h1, hj⟩, h2⟩
  · cases h'
  · obtain ⟨rfl, rfl, -⟩ := Instr.st.inj h'
    exact ⟨.inr ⟨h1, hj⟩, h2⟩

/-- **No two writes of `roL 0 n m I` share a byte**: the lane `a` writes the bytes `n + a` and
`a`, once each. -/
theorem ro0_wd {n m : ℕ} {I : ℕ → UInt8} : WriteDisjoint (roL 0 n m I) :=
  fun p q ℓ hp hq hpl hql => by
    obtain ⟨a1, s1⟩ := ro0_wr hp
    obtain ⟨a2, s2⟩ := ro0_wr hq
    obtain ⟨-, b1, b1'⟩ := hpl
    obtain ⟨-, b2, b2'⟩ := hql
    have h1 : p.1.1 < n := lt_of_lt_of_eq p.2.1 ro_len
    have h2 : q.1.1 < n := lt_of_lt_of_eq q.2.1 ro_len
    rcases a1 with ⟨a1, j1⟩ | ⟨a1, j1⟩ <;> rcases a2 with ⟨a2, j2⟩ | ⟨a2, j2⟩ <;>
      exact Subtype.ext (Prod.ext (by omega) (by omega))

/-- The last load and the output store of the lane `i` of `roL 0 n m I`. -/
theorem ro0_at {n m : ℕ} {I : ℕ → UInt8} (i : Fin n) {p q : InstrPos (roL 0 n m I)}
    (hp : p.1 = ((i : ℕ), 2)) (hq : q.1 = ((i : ℕ), 3)) :
    ((roL 0 n m I).instrs p.1.1)[p.1.2]? = some (.ld 1 (n + (n - 1 - i)) 1 .weak .cta) ∧
      ((roL 0 n m I).instrs q.1.1)[q.1.2]? = some (.st i 1 (.reg 1) .weak .cta) := by
  refine ⟨?_, ?_⟩
  · rw [hp]
    show ((roL 0 n m I).instrs i)[2]? = _
    rw [ro0_instrs i.2]
    rfl
  · rw [hq]
    show ((roL 0 n m I).instrs i)[3]? = _
    rw [ro0_instrs i.2]
    rfl

/-! ## The output-store program without its barriers -/

/-- **Program order of a numbering's candidate is the order of the positions in a thread** (every
placed program and numbering that extends program order): the program-order
clause of `lin_cands`, stated at the numbering itself. -/
theorem lin_po {P : Litmus} {L : Launch} (hL : P.Placed L) {N : ℕ} (e : InstrPos P ≃ Fin N)
    (he : ∀ p q, PosPo P p q → e p < e q) (i j : Fin N) :
    (linTr P e).toCand.po i j ↔
      (e.symm i).1.1 = (e.symm j).1.1 ∧ (e.symm i).1.2 < (e.symm j).1.2 := by
  show i < j ∧ (posLabel P (e.symm i)).SameThread (posLabel P (e.symm j)) ↔ _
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

/-- **The copy with its output stores, without its barriers, stores a stale byte** (every `n`, `m ≥ n`, initial memory `I` and lane `i` with `n - 1 - i ≠ i`): `roL 0 n m I` has
a numbering `e` of its positions whose interleaving is valid and whose candidate is in
`Frag.Cands` at `ringL n`, allowed by PTX95 at every option (`tsc_ww`: no two writes share a
byte, `ro0_wd`), SC-consistent and HSA-consistent, in which the last load `p` of the lane `i`, at
`(i, 2)`, reads its byte `n + (n - 1 - i)` from no write (`lin_first`, `lin_readsInit`: the lane
`i` writes only the bytes `n + i` and `i` before it) and the output store `q` of the lane, at
`(i, 3)`, depends on that load (`linDep`: no position of the lane lies between them); `e`
extends program order (`PosPo`), so the candidate's program order is the order of the positions
in a lane (`lin_po`). -/
theorem ro_staleP {n m : ℕ} (hm : n ≤ m) (I : ℕ → UInt8) (i : Fin n) (hi : n - 1 - i ≠ i) :
    ∃ (N : ℕ) (e : InstrPos (roL 0 n m I) ≃ Fin N) (p q : InstrPos (roL 0 n m I)),
      p.1 = ((i : ℕ), 2) ∧ q.1 = ((i : ℕ), 3) ∧ (∀ x y, PosPo _ x y → e x < e y) ∧
      Cands (roL 0 n m I) (ringL n) (linTr _ e).toCand ∧ (linTr _ e).Valid ∧
      (∀ o, (linTr _ e).toCand.Allowed o) ∧ (linTr _ e).toCand.AMDConsistent ∧
      (linTr _ e).toCand.SCConsistent ∧
      (linTr _ e).toCand.ReadsInit (e p) (n + (n - 1 - i)) ∧
      (linTr _ e).toCand.dep (e p) (e q) := by
  have hP : (roL 0 n m I).Placed (ringL n) :=
    placed_reg 1 I (v_placed 0 rgZ n 3 roP roQ (roWa n) (rgRa n) (n + m))
  have hB := ro_inb (md := 0) hm I
  have hin : (i : ℕ) < n := i.2
  have hlen : 3 ≤ ((roL 0 n m I).instrs i).length := by
    rw [ro0_instrs hin]
    simp
  let p : InstrPos (roL 0 n m I) := ⟨((i : ℕ), 2), by rw [ro_len]; exact hin,
    by show 2 ≤ ((roL 0 n m I).instrs i).length; omega⟩
  let q : InstrPos (roL 0 n m I) := ⟨((i : ℕ), 3), by rw [ro_len]; exact hin, hlen⟩
  obtain ⟨hget, hgetq⟩ := ro0_at i (p := p) (q := q) rfl rfl
  obtain ⟨hk, -, ha, hs⟩ := posLabel_ld hget
  have hpr : (posLabel _ p).IsRead := .inl hk
  have hpl : (posLabel _ p).Byte (n + (n - 1 - i)) :=
    ⟨.inl hpr, by rw [ha], by rw [ha, hs]; omega⟩
  obtain ⟨N, e, he, hfirst⟩ := lin_first _ p
  have hnw : ∀ x, PosPo _ x p → (posLabel _ x).IsWrite →
      ¬ (posLabel _ x).Byte (n + (n - 1 - i)) := fun x hx hxw hxb => by
    have hxi : x.1.1 = i := hx.1
    have hxj : x.1.2 < 2 := hx.2
    obtain ⟨hw, hs'⟩ := ro0_wr hxw
    obtain ⟨-, h1, h2⟩ := hxb
    rcases hw with ⟨ha', hj⟩ | ⟨ha', hj⟩ <;> omega
  obtain ⟨h1, -⟩ := lin_readsInit e he hfirst hpr hpl hnw
  have hv := weak_valid ro0_weak e
  have hX : (linTr _ e).toCand.SCConsistent :=
    (PTX.Interleaving.scConsistent_iff hv).2 ⟨fun _ _ h => h.1.2, fun _ _ h => h.1.2⟩
  have hpq : e p < e q := he p q ⟨rfl, by show 2 < 3; norm_num⟩
  have hdep : (linTr _ e).toCand.dep (e p) (e q) := by
    refine ⟨⟨hpq, (sameThread_iff hP _ _).2 ?_⟩, 1, ⟨n + (n - 1 - i), 1, .weak, .cta, ?_⟩,
      ⟨(i : ℕ), 1, .weak, .cta, ?_⟩, ?_⟩
    · rw [e.symm_apply_apply, e.symm_apply_apply]
    · rw [e.symm_apply_apply]
      exact hget
    · rw [e.symm_apply_apply]
      exact hgetq
    · intro k hk1 hk2 _
      have hk : e (e.symm k) = k := e.apply_symm_apply k
      have hx1 : (e.symm k).1.1 = i := by
        have := (sameThread_iff hP _ _).1 hk1.2
        rw [e.symm_apply_apply] at this
        exact this.symm
      rcases lt_trichotomy (e.symm k).1.2 2 with h | h | h
      · have := he _ _ (show PosPo _ (e.symm k) p from ⟨hx1, h⟩)
        rw [hk] at this
        exact lt_asymm hk1.1 this
      · have h' : e.symm k = p := Subtype.ext (Prod.ext hx1 h)
        exact absurd hk1.1 (by rw [← hk, h']; exact _root_.lt_irrefl _)
      · rcases lt_trichotomy (e.symm k).1.2 3 with h3 | h3 | h3
        · omega
        · have h' : e.symm k = q := Subtype.ext (Prod.ext hx1 h3)
          exact absurd hk2.1 (by rw [← hk, h']; exact _root_.lt_irrefl _)
        · have := he _ _ (show PosPo _ q (e.symm k) from ⟨hx1.symm, h3⟩)
          rw [hk] at this
          exact lt_asymm hk2.1 this
  exact ⟨N, e, p, q, rfl, rfl, he, lin_cands hP hB e he, hv,
    fun o => tsc_ww o hv fun x y _ hx hy hc _ =>
      hc.1 (e.symm.injective (ro0_wd (e.symm x) (e.symm y) _ hx hy hc.2.1 hc.2.2.1)),
    hX.amdConsistent, hX, h1, hdep⟩

/-- **The copy with its output stores, without its barriers, stores a stale byte** (every `n`, `m ≥ n`, initial memory `I` and lane `i` with `n - 1 - i ≠ i`): `ro_staleP`
without its clause that the numbering extends program order. -/
theorem ro_stale {n m : ℕ} (hm : n ≤ m) (I : ℕ → UInt8) (i : Fin n) (hi : n - 1 - i ≠ i) :
    ∃ (N : ℕ) (e : InstrPos (roL 0 n m I) ≃ Fin N) (p q : InstrPos (roL 0 n m I)),
      p.1 = ((i : ℕ), 2) ∧ q.1 = ((i : ℕ), 3) ∧
      Cands (roL 0 n m I) (ringL n) (linTr _ e).toCand ∧ (linTr _ e).Valid ∧
      (∀ o, (linTr _ e).toCand.Allowed o) ∧ (linTr _ e).toCand.AMDConsistent ∧
      (linTr _ e).toCand.SCConsistent ∧
      (linTr _ e).toCand.ReadsInit (e p) (n + (n - 1 - i)) ∧
      (linTr _ e).toCand.dep (e p) (e q) := by
  obtain ⟨N, e, p, q, hp, hq, -, h⟩ := ro_staleP hm I i hi
  exact ⟨N, e, p, q, hp, hq, h⟩

/-- **The stale output store of a run of the output-store program without its barriers** (the
run `R` of `roL 0 n m I`, Fence-SC order `sc`, events `r` and `w`, block `b`, TorchLean's stores
`out`, lane `i`): `r` has the label of the last load of the lane `i` (the position `(i, 2)`) and
`w` that of its output store (the position `(i, 3)`, a store of the byte `i`); `r` reads its byte
`n + (n - 1 - i)` from no write, `w` depends on `r` (`dataDep`) and writes the initial scratch
byte `I (n + (n - 1 - i))` at the output byte `i` (`writeByte`), and where that byte is not
`I (n - 1 - i)`, the pair (`outAddr n b i`, the byte `w` writes), the key `b * n + i` with the
stale byte, is not in `out`. It says nothing of the byte alone: the stale byte
may be in `out` at another key (`stale_pair`: at `n = 2` it is the byte of the mirrored lane). -/
def OutStale {n m : ℕ} {I : ℕ → UInt8} {L : Launch} (R : Run (roL 0 n m I) L)
    (sc : R.1.E → R.1.E → Prop) (r w : R.1.E) (b : ℕ) (out : List (UInt64 × UInt8))
    (i : Fin n) : Prop :=
  (∃ p q : InstrPos (roL 0 n m I), p.1 = ((i : ℕ), 2) ∧ q.1 = ((i : ℕ), 3) ∧
      (R.cand sc).lab r = posLabel _ p ∧ (R.cand sc).lab w = posLabel _ q) ∧
    (R.cand sc).ReadsInit r (n + (n - 1 - i)) ∧
    dataDep (roL 0 n m I) R.1.ev R.1.po r w ∧
    writeByte R w i = I (n + (n - 1 - i)) ∧
    (I (n + (n - 1 - i)) ≠ I (n - 1 - i) → (outAddr n b i, writeByte R w i) ∉ out)

/-- **`OutStale`'s last clause is about a pair, not a byte** (one instance, by
`decide`): at `n = m = 2`, block `0`, the inputs `7` and `9` (`xs 0`, `xs 1`) and the initial
memory `I` with `I 1 = 9` and the stale scratch byte `I 3 = 7`, TorchLean's output is
`[(0, 9), (1, 7)]` (`copy_out`'s list), the stale byte `7` differs from `I 1`, the pair
`(outAddr 2 0 0, 7)` is not in the output, and the byte `7` is, at the key `1`. -/
theorem stale_pair :
    (List.range 2).map (fun ℓ => (TorchLean.Kernel.Block.thread 2 0 ℓ,
      (if 2 - 1 - ℓ = 0 then 7 else 9 : UInt8))) = [(0, 9), (1, 7)] ∧
    (fun ℓ : ℕ => if ℓ = 1 then (9 : UInt8) else 7) (2 + (2 - 1 - 0)) ≠
      (fun ℓ : ℕ => if ℓ = 1 then (9 : UInt8) else 7) (2 - 1 - 0) ∧
    (outAddr 2 0 0, (7 : UInt8)) ∉ [((0 : UInt64), (9 : UInt8)), (1, 7)] ∧
    (7 : UInt8) ∈ [((0 : UInt64), (9 : UInt8)), (1, 7)].map Prod.snd := by
  refine ⟨?_, ?_, ?_, ?_⟩ <;> decide

/-- **A terminating run of `roL 0 n m I` has an HSA race** (every `n ≥ 2`, `m`, `I`, launch and
terminating candidate in `Frag.Cands`): the last load of the lane `0` and the store of the lane
`n - 1` at the byte `2 * n - 1` (`ldst_race`; every access is weak and there is no fence). -/
theorem ro0_racy {n m : ℕ} {I : ℕ → UInt8} {L : Launch} {X : PTX.Cand} (hn : 2 ≤ n)
    (hC : Cands (roL 0 n m I) L X) (hT : Frag.Terminates X) : X.HsaRace := by
  have h0 : 0 < n := by omega
  have h1 : n - 1 - 0 < n := by omega
  exact ldst_race hC (fun p hw => (ro0_weak p).1)
    (cands_noSync hC (.inl fun p h => by rcases (ro0_weak p).2 with k | k | k <;> rw [k] at h <;>
      cases h)) hT (a := 0) (b := n - 1 - 0) (by omega) (by rw [ro_len]; exact h0)
    (by rw [ro_len]; exact h1)
    (show ((roL 0 n m I).instrs 0)[2]? = some (.ld 1 (n + (n - 1 - 0)) 1 .weak .cta) by
      rw [ro0_instrs h0]; rfl)
    (show ((roL 0 n m I).instrs (n - 1 - 0))[1]? =
        some (.st (n + (n - 1 - 0)) 1 (.reg 1) .weak .cta) by
      rw [ro0_instrs h1]; rfl)

/-- **A terminating candidate of `rgL 0 n m I` has an HSA race** (every `n ≥ 2`, `m`, `I`, launch
and terminating candidate in `Frag.Cands`): `copy_stale`'s HSA-consistent run, like
`fcopy_stale`'s, is a racy consistent candidate: the last load of the lane `0` and the store of
the lane `n - 1` at the byte `2 * n - 1` race (`ldst_race`; every access is weak, no fence). -/
theorem rg0_racy {n m : ℕ} {I : ℕ → UInt8} {L : Launch} {X : PTX.Cand} (hn : 2 ≤ n)
    (hC : Cands (rgL 0 n m I) L X) (hT : Frag.Terminates X) : X.HsaRace :=
  mirror_race (j := 2) (k := 1) hn hC hT rg0_len (fun a ha _ _ _ _ _ hm => by
      rw [rg0_instrs (lt_of_lt_of_eq ha rg0_len)] at hm
      simp at hm
      tauto) (fun a ha _ _ hm => by
      rw [rg0_instrs (lt_of_lt_of_eq ha rg0_len)] at hm
      simp at hm)
    (by rw [rg0_instrs (show 0 < n by omega)]; rfl)
    (by rw [rg0_instrs (show n - 1 < n by omega)]; rfl)

/-- **`copy_stale`'s HSA witness terminates and has an HSA race** (`copy_stale`'s
premises, every `n`, `m ≥ n`, block, reader, initial memory holding the inputs and lane `i` not
its own mirror, and every `out` that `runBlock` stores): the run of `copy_staleT`'s second
conjunct, the one `copy_stale` gives with `CopyStale`, is SC-consistent, HSA-consistent and
terminating (`copy_staleT`), and has an HSA race (`rg0_racy`, at `n ≥ 2` since `i` is not its
own mirror): one witness, a racy consistent candidate, so the HSA contract does not apply. -/
theorem copy_staleR (A : TorchLean.Kernel.Arithmetic UInt8) (read : TorchLean.Kernel.Reader UInt8)
    {n m b : ℕ} (hm : n ≤ m) (h64 : (b + 1) * n < 2 ^ 64) (xs : ℕ → UInt8)
    (hx : ∀ ℓ < n, read 0 (TorchLean.Kernel.Block.thread n b ℓ) = .ok (xs ℓ))
    (junk : TorchLean.Kernel.Block.Shared UInt8) {I : ℕ → UInt8} (hI : ∀ ℓ < n, I ℓ = xs ℓ)
    (i : Fin n) (hi : n - 1 - i ≠ i) (out : List (UInt64 × UInt8))
    (ho : (copyB UInt8 n m).runBlock A read b junk = pure out) :
    ∃ (R : Run (rgL 0 n m I) (ringL n)) (sc : R.1.E → R.1.E → Prop) (r : R.1.E),
      (R.cand sc).SCConsistent ∧ (R.cand sc).AMDConsistent ∧ Frag.Terminates (R.cand sc) ∧
      (R.cand sc).HsaRace ∧ CopyStale R sc r b out i := by
  obtain ⟨-, R, sc, r, -, -, -, hS, hA, hT, h⟩ :=
    copy_staleT A read hm h64 xs hx junk hI i hi out ho
  exact ⟨R, sc, r, hS, hA, hT, rg0_racy (by have := i.2; omega) (cands_of_run
    (placed_reg 1 I (v_placed 0 rgZ n 2 rgP rgQ (rgWa n) (rgRa n) (n + m))) R sc) hT, h⟩

/-- **The negative control of `copy_out`, with the positions of the run's events** (`out_stale`'s premises): `out_staleS`'s run with an equivalence `pos` of its events with the
positions of `roL 0 n m I` that preserves the labels (`posLabel`) and makes program order the
order of the positions in a lane, at which `OutStale`'s events `r` and `w` are the positions
`(i, 2)` and `(i, 3)`, the lane `i`'s last load and output store. `pos` is `run_of_cands`'
isomorphism followed by the inverse of `ro_staleP`'s numbering (`lin_po`). -/
theorem out_stalePos (A : TorchLean.Kernel.Arithmetic UInt8)
    (read : TorchLean.Kernel.Reader UInt8) {n m b : ℕ} (hm : n ≤ m) (h64 : (b + 1) * n < 2 ^ 64)
    (xs : ℕ → UInt8) (hx : ∀ ℓ < n, read 0 (TorchLean.Kernel.Block.thread n b ℓ) = .ok (xs ℓ))
    (junk : TorchLean.Kernel.Block.Shared UInt8) {I : ℕ → UInt8} (hI : ∀ ℓ < n, I ℓ = xs ℓ)
    (i : Fin n) (hi : n - 1 - i ≠ i) :
    ∀ out, (copyB UInt8 n m).runBlock A read b junk = pure out →
      ∃ (R : Run (roL 0 n m I) (ringL n)) (sc : R.1.E → R.1.E → Prop) (r w : R.1.E)
        (pos : R.1.E ≃ InstrPos (roL 0 n m I)) (X : PTX.Cand), Nonempty ((R.cand sc).Iso X) ∧
        X.SCConsistent ∧ (R.cand sc).SCConsistent ∧ (∀ o, (R.cand sc).Allowed o) ∧
        (R.cand sc).AMDConsistent ∧ Frag.Terminates (R.cand sc) ∧ (R.cand sc).HsaRace ∧
        (∀ x, (R.cand sc).lab x = posLabel _ (pos x)) ∧
        (∀ x y, (R.cand sc).po x y ↔ (pos x).1.1 = (pos y).1.1 ∧ (pos x).1.2 < (pos y).1.2) ∧
        (pos r).1 = ((i : ℕ), 2) ∧ (pos w).1 = ((i : ℕ), 3) ∧ OutStale R sc r w b out i := by
  intro out ho
  have hrb := (copy_all A read (m := m) h64 xs hx junk).1
  rw [ite_eq_left hm] at hrb
  have hout : out = (List.range n).map
      fun ℓ => (TorchLean.Kernel.Block.thread n b ℓ, xs (n - 1 - ℓ)) := by
    rw [← copy_pure_inj (hrb.symm.trans ho)]
    exact copy_flatten _ _
  have hP : (roL 0 n m I).Placed (ringL n) :=
    placed_reg 1 I (v_placed 0 rgZ n 3 roP roQ (roWa n) (rgRa n) (n + m))
  obtain ⟨hP0, -, -, hS0⟩ := v_prog 0 rgZ n 3 roP roQ (roWa n) (rgRa n) (n + m)
  obtain ⟨N, e, p, q, hp, hq, he, hC, hv, hA, hX, hS, hR, hd⟩ := ro_staleP hm I i hi
  obtain ⟨R, sc, ⟨j⟩⟩ := run_of_cands hC
  obtain ⟨g1, g2, g3⟩ := iso_reply R sc j hR
  obtain ⟨hgp, hgq⟩ := ro0_at i hp hq
  have kd : ∀ x y, (linTr _ e).toCand.dep x y → (R.cand sc).dep (j.e.symm x) (j.e.symm y) :=
    fun x y h => (j.dep _ _).1 (by simpa only [Equiv.apply_symm_apply] using h)
  have kl : ∀ x, (R.cand sc).lab (j.e.symm x) = (linTr _ e).toCand.lab x := fun x => by
    rw [← j.lab, j.e.apply_symm_apply]
  have hd' : dataDep (roL 0 n m I) R.1.ev R.1.po (j.e.symm (e p)) (j.e.symm (e q)) :=
    kd _ _ hd
  have hlp : (R.cand sc).lab (j.e.symm (e p)) = posLabel _ p :=
    g2.trans (congrArg (posLabel _) (e.symm_apply_apply p))
  have hlq : (R.cand sc).lab (j.e.symm (e q)) = posLabel _ q :=
    (kl (e q)).trans (congrArg (posLabel _) (e.symm_apply_apply q))
  have hlp' : evLabel (roL 0 n m I) (R.1.ev (j.e.symm (e p))) = posLabel _ p := hlp
  have hlq' : evLabel (roL 0 n m I) (R.1.ev (j.e.symm (e q))) = posLabel _ q := hlq
  have hb := dep_byte R hd' (k := 0) (by rw [hlq', (posLabel_st hgq).2.2.2]; exact Nat.one_pos)
  rw [hlq', hlp', (posLabel_st hgq).2.2.1, (posLabel_ld hgp).2.2.1] at hb
  simp only [Nat.add_zero] at hb
  have hwb : writeByte R (j.e.symm (e q)) i = I (n + (n - 1 - i)) := hb.trans g3
  have hnot : I (n + (n - 1 - i)) ≠ I (n - 1 - i) →
      (outAddr n b i, writeByte R (j.e.symm (e q)) i) ∉ out := fun hne hmem => by
    rw [hout, List.mem_map] at hmem
    obtain ⟨ℓ, hℓ, he⟩ := hmem
    have h1 : ℓ = i := outAddr_inj (List.mem_range.1 hℓ) i.2 h64 (congrArg Prod.fst he)
    subst h1
    have h2 : xs (n - 1 - i) = writeByte R (j.e.symm (e q)) i := congrArg Prod.snd he
    apply hne
    rw [← hwb, ← h2, hI _ (by have := i.2; omega)]
  have hT := lin_terminates (paired_reg 1 I hP0) (sameBars_reg 1 I hS0) hC hv j
  have hpe : ∀ x : InstrPos (roL 0 n m I), (e.symm (j.e (j.e.symm (e x)))).1 = x.1 := fun x =>
    congrArg Subtype.val ((congrArg e.symm (j.e.apply_symm_apply (e x))).trans
      (e.symm_apply_apply x))
  exact ⟨R, sc, j.e.symm (e p), j.e.symm (e q), j.e.trans e.symm, _, ⟨j⟩, hS, (iso_sc j).1 hS,
    fun o => (j.allowed o).1 (hA o), j.amdConsistent.1 hX, hT,
    ro0_racy (by have := i.2; omega) (cands_of_run hP R sc) hT, fun x => (j.lab x).symm,
    fun x y => (j.po x y).symm.trans (lin_po hP e he _ _), (hpe p).trans hp, (hpe q).trans hq,
    ⟨p, q, hp, hq, hlp, hlq⟩, g1, hd', hwb, hnot⟩

/-- **The negative control of `copy_out`, its run SC-consistent itself** (`out_stale`'s premises): `out_stale`, with the SC consistency of the isomorphic candidate carried
to the run's own candidate (`iso_sc`). The candidate is SC-consistent, HSA-consistent,
terminating and racy: the HSA model's clauses admit it and the contract does not apply. -/
theorem out_staleS (A : TorchLean.Kernel.Arithmetic UInt8)
    (read : TorchLean.Kernel.Reader UInt8) {n m b : ℕ} (hm : n ≤ m) (h64 : (b + 1) * n < 2 ^ 64)
    (xs : ℕ → UInt8) (hx : ∀ ℓ < n, read 0 (TorchLean.Kernel.Block.thread n b ℓ) = .ok (xs ℓ))
    (junk : TorchLean.Kernel.Block.Shared UInt8) {I : ℕ → UInt8} (hI : ∀ ℓ < n, I ℓ = xs ℓ)
    (i : Fin n) (hi : n - 1 - i ≠ i) :
    ∀ out, (copyB UInt8 n m).runBlock A read b junk = pure out →
      ∃ (R : Run (roL 0 n m I) (ringL n)) (sc : R.1.E → R.1.E → Prop) (r w : R.1.E)
        (X : PTX.Cand), Nonempty ((R.cand sc).Iso X) ∧ X.SCConsistent ∧
        (R.cand sc).SCConsistent ∧ (∀ o, (R.cand sc).Allowed o) ∧ (R.cand sc).AMDConsistent ∧
        Frag.Terminates (R.cand sc) ∧ (R.cand sc).HsaRace ∧ OutStale R sc r w b out i := by
  intro out ho
  obtain ⟨R, sc, r, w, -, X, h1, h2, h3, h4, h5, h6, h7, -, -, -, -, h8⟩ :=
    out_stalePos A read hm h64 xs hx junk hI i hi out ho
  exact ⟨R, sc, r, w, X, h1, h2, h3, h4, h5, h6, h7, h8⟩

/-- **The negative control of `copy_out`** (`copy_out`'s premises at `n ≤ m`: every
`n`, `m ≥ n`, block `b` with `(b + 1) * n < 2 ^ 64`, arithmetic and reader over bytes whose input
`0` at the block's thread index of the lane `ℓ < n` is `xs ℓ`, storage `junk`, initial memory `I`
holding `xs ℓ` at each input byte `ℓ < n`; and a lane `i` that is not its own mirror): whenever
`runBlock` of `copyB UInt8 n m` stores `out`, there is a run of `roL 0 n m I` (`copy_out`'s
`roL 1 n m I` without its arrives and waits, `ro0_drop`) at `ringL n`, from the same inputs,
initial memory and scratch, whose candidate PTX95 allows at every option and the HSA model's
clauses admit, isomorphic to an SC-consistent candidate, that terminates (`lin_terminates`), with
events `r` and `w` at which `OutStale` holds: the output store of the lane `i` writes the initial
scratch byte `I (n + (n - 1 - i))`, and where it differs from `I (n - 1 - i)` it is not the byte
TorchLean stores at the lane's destination (`ro_stale`, `run_of_cands`, `iso_reply`, `dep_byte`,
`copy_all`). The candidate has an HSA race (`ro0_racy`): the HSA model calls the program
undefined, so the run is a racy consistent candidate for it. -/
theorem out_stale (A : TorchLean.Kernel.Arithmetic UInt8)
    (read : TorchLean.Kernel.Reader UInt8) {n m b : ℕ} (hm : n ≤ m) (h64 : (b + 1) * n < 2 ^ 64)
    (xs : ℕ → UInt8) (hx : ∀ ℓ < n, read 0 (TorchLean.Kernel.Block.thread n b ℓ) = .ok (xs ℓ))
    (junk : TorchLean.Kernel.Block.Shared UInt8) {I : ℕ → UInt8} (hI : ∀ ℓ < n, I ℓ = xs ℓ)
    (i : Fin n) (hi : n - 1 - i ≠ i) :
    ∀ out, (copyB UInt8 n m).runBlock A read b junk = pure out →
      ∃ (R : Run (roL 0 n m I) (ringL n)) (sc : R.1.E → R.1.E → Prop) (r w : R.1.E)
        (X : PTX.Cand), Nonempty ((R.cand sc).Iso X) ∧ X.SCConsistent ∧
        (∀ o, (R.cand sc).Allowed o) ∧ (R.cand sc).AMDConsistent ∧
        Frag.Terminates (R.cand sc) ∧ (R.cand sc).HsaRace ∧ OutStale R sc r w b out i := by
  intro out ho
  obtain ⟨R, sc, r, w, X, hj, hX, -, h⟩ :=
    out_staleS A read hm h64 xs hx junk hI i hi out ho
  exact ⟨R, sc, r, w, X, hj, hX, h⟩

/-- **The control of `copy_out` at three sizes** (every arithmetic over bytes and storage; the
reader `regRead` and the initial memory of `copy_reg_insts`, the thread indices as bytes):
`out_stale` at `n = 2`, `m = 2`, block `0` for both lanes, at `n = 3`, `m = 3`, block `0` for the
lanes `0` and `2` (the lane `1` is its own mirror), and at `n = 4`, `m = 6`, block `3` for every
lane; at each the scratch byte the stale output store writes differs from the input byte
`runBlock` stores (`copy_controls`' `decide` facts), so `out` holds another byte at the
destination. -/
theorem out_controls (A : TorchLean.Kernel.Arithmetic UInt8)
    (junk : TorchLean.Kernel.Block.Shared UInt8) :
    (∀ (i : Fin 2) out, (copyB UInt8 2 2).runBlock A regRead 0 junk = pure out →
      (∃ (R : Run (roL 0 2 2 fun ℓ => (TorchLean.Kernel.Block.thread 2 0 ℓ).toUInt8) (ringL 2))
        (sc : R.1.E → R.1.E → Prop) (r w : R.1.E),
        (∀ o, (R.cand sc).Allowed o) ∧ (R.cand sc).AMDConsistent ∧
          Frag.Terminates (R.cand sc) ∧ OutStale R sc r w 0 out i)) ∧
    (∀ (i : Fin 3), (i : ℕ) ≠ 1 → ∀ out,
      (copyB UInt8 3 3).runBlock A regRead 0 junk = pure out →
      (∃ (R : Run (roL 0 3 3 fun ℓ => (TorchLean.Kernel.Block.thread 3 0 ℓ).toUInt8) (ringL 3))
        (sc : R.1.E → R.1.E → Prop) (r w : R.1.E),
        (∀ o, (R.cand sc).Allowed o) ∧ (R.cand sc).AMDConsistent ∧
          Frag.Terminates (R.cand sc) ∧ OutStale R sc r w 0 out i)) ∧
    (∀ (i : Fin 4) out, (copyB UInt8 4 6).runBlock A regRead 3 junk = pure out →
      (∃ (R : Run (roL 0 4 6 fun ℓ => (TorchLean.Kernel.Block.thread 4 3 ℓ).toUInt8) (ringL 4))
        (sc : R.1.E → R.1.E → Prop) (r w : R.1.E),
        (∀ o, (R.cand sc).Allowed o) ∧ (R.cand sc).AMDConsistent ∧
          Frag.Terminates (R.cand sc) ∧ OutStale R sc r w 3 out i)) ∧
    (∀ i : Fin 2, (TorchLean.Kernel.Block.thread 2 0 (2 + (2 - 1 - i))).toUInt8 ≠
      (TorchLean.Kernel.Block.thread 2 0 (2 - 1 - i)).toUInt8) ∧
    (∀ i : Fin 3, (TorchLean.Kernel.Block.thread 3 0 (3 + (3 - 1 - i))).toUInt8 ≠
      (TorchLean.Kernel.Block.thread 3 0 (3 - 1 - i)).toUInt8) ∧
    (∀ i : Fin 4, (TorchLean.Kernel.Block.thread 4 3 (4 + (4 - 1 - i))).toUInt8 ≠
      (TorchLean.Kernel.Block.thread 4 3 (4 - 1 - i)).toUInt8) := by
  refine ⟨fun i out ho => ?_, fun i h1 out ho => ?_, fun i out ho => ?_,
    (copy_controls A junk).2.2.2⟩
  · obtain ⟨R, sc, r, w, -, -, -, hA, hX, hT, -, h⟩ := out_stale A regRead le_rfl (by norm_num)
      (fun ℓ => (TorchLean.Kernel.Block.thread 2 0 ℓ).toUInt8) (fun _ _ => rfl) junk
      (fun _ _ => rfl) i (by have := i.2; omega) out ho
    exact ⟨R, sc, r, w, hA, hX, hT, h⟩
  · obtain ⟨R, sc, r, w, -, -, -, hA, hX, hT, -, h⟩ := out_stale A regRead le_rfl (by norm_num)
      (fun ℓ => (TorchLean.Kernel.Block.thread 3 0 ℓ).toUInt8) (fun _ _ => rfl) junk
      (fun _ _ => rfl) i (by have := i.2; omega) out ho
    exact ⟨R, sc, r, w, hA, hX, hT, h⟩
  · obtain ⟨R, sc, r, w, -, -, -, hA, hX, hT, -, h⟩ := out_stale A regRead (by norm_num)
      (by norm_num) (fun ℓ => (TorchLean.Kernel.Block.thread 4 3 ℓ).toUInt8) (fun _ _ => rfl)
      junk (fun _ _ => rfl) i (by have := i.2; omega) out ho
    exact ⟨R, sc, r, w, hA, hX, hT, h⟩

/-! ## The control with its fences kept is a racy consistent candidate -/

/-- **A terminating candidate of `rgFen n m I` has an HSA race** (every `n ≥ 2`,
`m`, `I`, launch and terminating candidate in `Frag.Cands`): `rgFen` has fences and no barrier,
so no `Cand.HsaBarSync`, and its accesses are weak, so no `Cand.HsaSSO`; the last load of the
lane `0` and the store of the lane `n - 1` of the byte `2 * n - 1` race (`ldst_race`). -/
theorem fen_racy {n m : ℕ} {I : ℕ → UInt8} {L : Launch} {X : PTX.Cand} (hn : 2 ≤ n)
    (hC : Cands (rgFen n m I) L X) (hT : Frag.Terminates X) : X.HsaRace := by
  have h0 : 0 < n := by omega
  have h1 : n - 1 - 0 < n := by omega
  exact ldst_race hC (weak_of_mem fun a ha _ _ _ _ _ hm => by
      rw [rgFen_instrs (lt_of_lt_of_eq ha rgFen_len)] at hm
      simp at hm
      tauto)
    (cands_noSync hC (.inr (drop_noArrive _))) hT (a := 0) (b := n - 1 - 0) (by omega)
    (by rw [rgFen_len]; exact h0) (by rw [rgFen_len]; exact h1)
    (show ((rgFen n m I).instrs 0)[8]? = some (.ld 1 (n + (n - 1 - 0)) 1 .weak .cta) by
      rw [rgFen_instrs h0]; rfl)
    (show ((rgFen n m I).instrs (n - 1 - 0))[5]? =
        some (.st (n + (n - 1 - 0)) 1 (.reg 1) .weak .cta) by
      rw [rgFen_instrs h1]; rfl)

/-- **`fcopy_stale`'s run is a racy consistent candidate** (`fcopy_stale`'s
premises): its run of `rgFen n m I`, which PTX95 allows at every option and the HSA model's
clauses admit, terminates and returns the initial scratch byte at the last load of the lane `i`,
has an HSA race (`fen_racy`; `n ≥ 2` since the lane `i` is not its own mirror). The HSA model
calls the program undefined there (`fen_not_wd`): the run is no defined-behavior AMD
counterexample. -/
theorem fcopy_racy (A : TorchLean.Kernel.Arithmetic UInt8)
    (read : TorchLean.Kernel.Reader UInt8) {n m b : ℕ} (hm : n ≤ m) (h64 : (b + 1) * n < 2 ^ 64)
    (xs : ℕ → UInt8) (hx : ∀ ℓ < n, read 0 (TorchLean.Kernel.Block.thread n b ℓ) = .ok (xs ℓ))
    (junk : TorchLean.Kernel.Block.Shared UInt8) {I : ℕ → UInt8} (hI : ∀ ℓ < n, I ℓ = xs ℓ)
    (i : Fin n) (hi : n - 1 - i ≠ i) :
    ∀ out, (copyB UInt8 n m).runBlock A read b junk = pure out →
      ∃ (R : Run (rgFen n m I) (ringL n)) (sc : R.1.E → R.1.E → Prop) (r : R.1.E)
        (X : PTX.Cand), Nonempty ((R.cand sc).Iso X) ∧ X.SCConsistent ∧
        (∀ o, (R.cand sc).Allowed o) ∧ (R.cand sc).AMDConsistent ∧
        Frag.Terminates (R.cand sc) ∧ FCopyStale R sc r b out i ∧ (R.cand sc).HsaRace := by
  intro out ho
  have hP : (rgFen n m I).Placed (ringL n) :=
    placed_drop (placed_reg 1 I (v_placed 2 rgZ n 2 rgP rgQ (rgWa n) (rgRa n) (n + m)))
  obtain ⟨R, sc, r, X, hI', hX, hA, hH, hT, h⟩ :=
    fcopy_stale A read hm h64 xs hx junk hI i hi out ho
  exact ⟨R, sc, r, X, hI', hX, hA, hH, hT, h,
    fen_racy (by have := i.2; omega) (cands_of_run hP R sc) hT⟩

/-- **The register copy without its barriers, fences kept, is not `AMDWellDefined`** (every `n ≥ 2`, `m ≥ n` and `I`): `rg_fstale`'s candidate at the lane `0` has a terminating run
(`run_of_cands`, `lin_terminates`) whose candidate is HSA-consistent and racy (`fen_racy`). -/
theorem fen_not_wd {n m : ℕ} (hn : 2 ≤ n) (hm : n ≤ m) (I : ℕ → UInt8) :
    ¬ AMDWellDefined (ptxProg (rgFen n m I) ⟨inb_drop (rg_inb hm I), paired_drop _⟩)
      (ringL n) := by
  have hP : (rgFen n m I).Placed (ringL n) :=
    placed_drop (placed_reg 1 I (v_placed 2 rgZ n 2 rgP rgQ (rgWa n) (rgRa n) (n + m)))
  obtain ⟨N, e, p, -, hC, hv, -, hX, -, -⟩ :=
    rg_fstale hm I ⟨0, by omega⟩ (by show n - 1 - 0 ≠ 0; omega)
  obtain ⟨R, sc, ⟨j⟩⟩ := run_of_cands hC
  exact not_wd _ (cands_of_run hP R sc) (j.amdConsistent.1 hX)
    (fen_racy hn (cands_of_run hP R sc) (lin_terminates (paired_drop _) (sameBars_drop _) hC hv j))

/-! ## The missing-fence control: barriers kept, fences removed -/

/-- **A terminating candidate of `rgL 1 n m I` has an HSA race** (every `n ≥ 2`,
`m`, `I`, launch and terminating candidate in `Frag.Cands`): `rgL 1 n m I` is `copy_reg`'s
`rgL 2 n m I` without its fences, its barriers kept; `Cand.HsaBarSync` needs a release fence
before the arrive and an acquire fence after the wait, so the barriers give no HSA
happens-before, and the last load of the lane `0` and the store of the lane `n - 1` race. -/
theorem bar_racy {n m : ℕ} {I : ℕ → UInt8} {L : Launch} {X : PTX.Cand} (hn : 2 ≤ n)
    (hC : Cands (rgL 1 n m I) L X) (hT : Frag.Terminates X) : X.HsaRace :=
  mirror_race (j := 8) (k := 5) hn hC hT rg0_len (fun a ha _ _ _ _ _ hm => by
      rw [rg1_instrs (lt_of_lt_of_eq ha rg0_len)] at hm
      simp at hm
      tauto) (fun a ha _ _ hm => by
      rw [rg1_instrs (lt_of_lt_of_eq ha rg0_len)] at hm
      simp at hm)
    (by rw [rg1_instrs (show 0 < n by omega)]; rfl)
    (by rw [rg1_instrs (show n - 1 < n by omega)]; rfl)

/-- **The register copy without its fences has a racy terminating run** (every
`n ≥ 2`, `m ≥ n` and `I`): `rg_runs`' run of `rgL 1 n m I` at `ringL n`, which PTX95 allows at
every option (where `copy_reg` gives it the right bytes: bar.sync orders without fences) and the
HSA model's clauses admit, terminates and has an HSA race (`bar_racy`). -/
theorem bar_runs {n m : ℕ} (hn : 2 ≤ n) (hm : n ≤ m) (I : ℕ → UInt8) :
    ∃ (R : Run (rgL 1 n m I) (ringL n)) (sc : R.1.E → R.1.E → Prop),
      (∀ o, (R.cand sc).Allowed o) ∧ (R.cand sc).AMDConsistent ∧
      Frag.Terminates (R.cand sc) ∧ (R.cand sc).HsaRace := by
  obtain ⟨R, sc, -, -, -, hO, hA, hT⟩ := rg_runs (.inl rfl) hm I
  exact ⟨R, sc, hO, hA, hT, bar_racy hn (cands_of_run
    (placed_reg 1 I (v_placed 1 rgZ n 2 rgP rgQ (rgWa n) (rgRa n) (n + m))) R sc) hT⟩

/-- **The register copy without its fences is not `AMDWellDefined`** (every
`n ≥ 2`, `m ≥ n` and `I`; `bar_runs`, `not_wd`): the HSA contract does not apply to it. -/
theorem bar_not_wd {n m : ℕ} (hn : 2 ≤ n) (hm : n ≤ m) (I : ℕ → UInt8) :
    ¬ AMDWellDefined (ptxProg (rgL 1 n m I)
      ⟨rg_inb hm I, paired_reg 1 I (v_prog 1 rgZ n 2 rgP rgQ (rgWa n) (rgRa n) (n + m)).1⟩)
      (ringL n) := by
  obtain ⟨R, sc, -, hA, -, hR⟩ := bar_runs hn hm I
  exact not_wd _ (cands_of_run
    (placed_reg 1 I (v_placed 1 rgZ n 2 rgP rgQ (rgWa n) (rgRa n) (n + m))) R sc) hA hR

/-- **The HSA model's clauses hold of every interleaving without barrier synchronization** (every
interleaving whose candidate has no `Cand.HsaBarSync` edge): HSA happens-before
then follows the trace (program order, and `Cand.HsaSSO` through reads-from and coherence, which
do), coherence is the trace order on writes, and a read reads before a write only when it comes
first (`Interleaving.readsBefore_le`). No validity of the interleaving is assumed: a barrier wait
may come before the arrives it waits for. -/
theorem tr_amd (tr : PTX.Interleaving) (hB : ∀ a b, ¬ tr.toCand.HsaBarSync a b) :
    tr.toCand.AMDConsistent := by
  have hb : ∀ a b, tr.toCand.HsaHB a b → a < b := fun a b h =>
    tr.lt_of_transGen (fun x y s => by
      rcases s with s | s | s
      · exact s.1
      · obtain ⟨ℓ, hr | ⟨w, hc, hr⟩⟩ := s.2.2.2.2.2.2.2.2
        · exact hr.1
        · exact hc.1.trans hr.1
      · exact absurd s (hB x y)) h
  have hrb : ∀ r w ℓ, tr.toCand.ReadsBefore r w ℓ → r ≤ w := fun _ _ _ h => tr.readsBefore_le h
  refine ⟨tr.wellFormed, fun w w' hne hw hw' _ => (lt_or_gt_of_ne hne).imp
      (fun h => ⟨h, hw, hw'⟩) (fun h => ⟨h, hw', hw⟩),
    fun w w' hc h => lt_asymm hc.1 (hb _ _ h), fun a h => _root_.lt_irrefl a (hb _ _ h),
    ⟨fun r w ℓ h hrf => lt_asymm hrf.1 (hb _ _ h),
      fun w r ℓ h hr => not_le.2 (hb _ _ h) (hrb _ _ _ hr)⟩,
    ⟨fun ℓ w _ h => _root_.lt_irrefl w h.1,
      fun ℓ a b c _ _ _ h h' => ⟨h.1.trans h'.1, h.2.1, h'.2.2⟩⟩,
    fun ℓ a h => _root_.lt_irrefl a (tr.lt_of_transGen (fun x y s => by
      rcases s.2.2 with s | s | s | ⟨hne, s⟩
      · exact hb _ _ s
      · exact s.1
      · exact s.1
      · exact lt_of_le_of_ne (hrb _ _ _ s) hne) h),
    fun r w _ _ _ _ _ _ ⟨ℓ, hrf⟩ ℓ' hr => not_le.2 hrf.1 (hrb _ _ _ hr)⟩

/-- **A program whose barrier synchronization and reads-from go forwards in the thread positions
terminates** (every program `P` of at most `N` threads, launch and candidate in `Frag.Cands` with
no `Cand.BarHold`): when an arrive comes before every wait of its phase in the positions and every
write that a read may read from (one byte, not later in the read's thread) is at an earlier
position, the time `j * N + a` of the position `(a, j)` increases along program order,
reads-from, the barrier synchronization and the dependencies (`terminates_of_time_dep`). -/
theorem bars_terminates {P : Litmus} {L : Launch} {X : PTX.Cand} (N : ℕ)
    (hN : ∀ x : InstrPos P, x.1.1 < N) (hH : ∀ a b, ¬ X.BarHold a b)
    (hbar : ∀ x y : InstrPos P, (posLabel P x).kind = .barArrive →
      (posLabel P y).kind = .barWait → (posLabel P x).phase = (posLabel P y).phase →
      x.1.2 < y.1.2)
    (hrd : ∀ (x y : InstrPos P) (ℓ : ℕ), (posLabel P x).IsWrite → (posLabel P x).Byte ℓ →
      (posLabel P y).IsRead → (posLabel P y).Byte ℓ → ¬ (y.1.1 = x.1.1 ∧ y.1.2 < x.1.2) →
      x.1.2 < y.1.2)
    (hC : Cands P L X) : Frag.Terminates X := by
  obtain ⟨-, -, pos, hlab, hpo, hrf, -, -, hds, hdep⟩ := hC
  have := pos_finite P
  have : Finite X.E := Finite.of_equiv _ pos.symm
  have key : ∀ x y : X.E, (pos x).1.2 < (pos y).1.2 →
      (pos x).1.2 * N + (pos x).1.1 < (pos y).1.2 * N + (pos y).1.1 := fun x y h => by
    have hx := hN (pos x)
    have := Nat.mul_le_mul_right N (show (pos x).1.2 + 1 ≤ (pos y).1.2 from h)
    rw [Nat.add_mul, Nat.one_mul] at this
    omega
  have hpo' : ∀ a b, X.po a b → (pos a).1.2 < (pos b).1.2 := fun a b h => ((hpo a b).1 h).2
  refine ValueTest.terminates_of_time_dep (Y := X)
    { e := Equiv.refl _, lab := fun _ => rfl, po := fun _ _ => Iff.rfl,
      rf := fun _ _ _ => Iff.rfl, co := fun _ _ => Iff.rfl, sc := fun _ _ => Iff.rfl,
      dep := fun _ _ => Iff.rfl, sdep := fun _ _ => Iff.rfl }
    (fun x => (pos x).1.2 * N + (pos x).1.1) (fun a b h => key a b (hpo' a b h)) ?_ ?_
    (fun a b h => key a b (hpo' a b ((hdep a b).1 h).1))
    (fun a b h => key a b (hpo' a b ((hdep a b).1 ((hds a b).2 h)).1))
  · intro w r ℓ h
    obtain ⟨hw, hwb, hr, hrb, -, hnp⟩ := hrf w r ℓ h
    rw [hlab] at hw hwb hr hrb
    exact key w r (hrd _ _ ℓ hw hwb hr hrb fun h' => hnp ((hpo r w).2 h'))
  · rintro a b (⟨k1, k2, -, k4, -⟩ | h)
    · simp only [hlab] at k1 k2 k4
      exact key a b (hbar _ _ k1 k2 k4)
    · exact absurd h (hH a b)

/-- The label of a position at its number in the interleaving of a numbering (every program,
numbering and position). -/
theorem lin_lab {P : Litmus} {N : ℕ} (e : InstrPos P ≃ Fin N) (x : InstrPos P) :
    (linTr P e).lab (e x) = posLabel P x := congrArg (posLabel P) (e.symm_apply_apply x)

/-- A position of a program at an instruction it holds (every program, thread and index). -/
theorem pos_get {P : Litmus} {a j : ℕ} {ins : Instr} (ha : a < P.threads.length)
    (h : (P.instrs a)[j]? = some ins) :
    ∃ q : InstrPos P, q.1.1 = a ∧ q.1.2 = j ∧ (P.instrs q.1.1)[q.1.2]? = some ins :=
  ⟨⟨(a, j), ha, (List.getElem?_eq_some_iff.1 h).1.le⟩, rfl, rfl, h⟩

/-- At a program whose threads are all of the CTA `0` of the cluster `0` of the GPU `0`, two
positions' labels are of one CTA (`Label.SameCta`; `posLabel_tid`). -/
theorem pos0_cta {P : Litmus} (hP : ∀ t, P.pos t = (0, 0, 0, t)) (x y : InstrPos P) :
    (posLabel P x).SameCta (posLabel P y) := by
  have h1 := posLabel_tid P x
  have h2 := posLabel_tid P y
  rw [hP] at h1 h2
  simp only [PTX.Label.tid, Prod.mk.injEq] at h1 h2
  exact ⟨⟨h1.1.trans h2.1.symm, h1.2.1.trans h2.2.1.symm⟩, h1.2.2.1.trans h2.2.2.1.symm⟩

/-- **A valid numbering puts an arrive before each wait it synchronizes with** (every program,
numbering whose interleaving is valid, `PTXLaws`' `Interleaving.Valid`, and positions of an arrive
and a wait of one barrier and phase, of one CTA): the positions are a `Cand.BarSW` edge of the
interleaving's candidate. -/
theorem lin_barLt {P : Litmus} {N : ℕ} (e : InstrPos P ≃ Fin N) (hv : (linTr P e).Valid)
    {x y : InstrPos P} (hx : (posLabel P x).kind = .barArrive)
    (hy : (posLabel P y).kind = .barWait) (hb : (posLabel P x).bar = (posLabel P y).bar)
    (hph : (posLabel P x).phase = (posLabel P y).phase)
    (hc : (posLabel P x).SameCta (posLabel P y)) : e x < e y := by
  have h := e.symm_apply_apply x
  have h' := e.symm_apply_apply y
  refine hv.2.2 _ _ ⟨?_, ?_, ?_, ?_, ?_⟩
  · show (posLabel P (e.symm (e x))).kind = _
    rw [h]
    exact hx
  · show (posLabel P (e.symm (e y))).kind = _
    rw [h']
    exact hy
  · show (posLabel P (e.symm (e x))).bar = (posLabel P (e.symm (e y))).bar
    rw [h, h']
    exact hb
  · show (posLabel P (e.symm (e x))).phase = (posLabel P (e.symm (e y))).phase
    rw [h, h']
    exact hph
  · show (posLabel P (e.symm (e x))).SameCta (posLabel P (e.symm (e y)))
    rw [h, h']
    exact hc

/-- **`stale_run` with the positions of its run** (`stale_run`'s premises: every
program `P` without fences whose candidates all terminate, launch at which it is placed, and load
`ld r ℓ 1` at the position `(a, j)` whose thread writes no byte `ℓ`): a run of `P` at `L`, with
an equivalence `pos` of its events with `P`'s positions that preserves the labels (`posLabel`)
and makes program order the order of the positions in a thread, whose event `e` at the position
`(a, j)` reads `ℓ` from no write and returns `P.init ℓ`, whose candidate meets the HSA model's
clauses and terminates. `pos` is the isomorphism of `run_of_cands` followed by the inverse of
`lin_first`'s numbering, which puts `(a, j)` before every position of the other threads; that
numbering need not be a valid interleaving (`bar_invalid`, `obar_invalid`: at `rgL 1` and
`roL 1` it is not). -/
theorem stale_pos {P : Litmus} {L : Launch} (hP : P.Placed L) (hB : P.InBounds)
    (hF : ∀ q, (posLabel P q).kind ≠ .fence) (hT : ∀ X, Cands P L X → Frag.Terminates X)
    {a j r ℓ : ℕ} {s : PTX.Sem} {c : PTX.Scope} (ha : a < P.threads.length)
    (hget : (P.instrs a)[j]? = some (.ld r ℓ 1 s c))
    (hnw : ∀ x : InstrPos P, x.1.1 = a → (posLabel P x).IsWrite → ¬ (posLabel P x).Byte ℓ) :
    ∃ (R : Run P L) (sc : R.1.E → R.1.E → Prop) (e : R.1.E) (pos : R.1.E ≃ InstrPos P),
      (∀ x, (R.cand sc).lab x = posLabel P (pos x)) ∧
      (∀ x y, (R.cand sc).po x y ↔ (pos x).1.1 = (pos y).1.1 ∧ (pos x).1.2 < (pos y).1.2) ∧
      (pos e).1 = (a, j) ∧ (R.cand sc).AMDConsistent ∧ Frag.Terminates (R.cand sc) ∧
      (R.cand sc).ReadsInit e ℓ ∧ replyByte R e ℓ = P.init ℓ := by
  let p : InstrPos P := ⟨(a, j), ha, (List.getElem?_eq_some_iff.1 hget).1.le⟩
  obtain ⟨hk, -, hd, hs⟩ := posLabel_ld (p := p) hget
  obtain ⟨N, e, he, hfirst⟩ := lin_first P p
  obtain ⟨h1, -⟩ := lin_readsInit e he hfirst (.inl hk)
    ⟨.inl (.inl hk), by rw [hd], by rw [hd, hs]; omega⟩ fun x hx => hnw x hx.1
  have hC := lin_cands hP hB e he
  obtain ⟨R, sc, ⟨i⟩⟩ := run_of_cands hC
  obtain ⟨g1, -, g3⟩ := iso_reply R sc i h1
  refine ⟨R, sc, i.e.symm (e p), i.e.trans e.symm, fun x => (i.lab x).symm,
    fun x y => (i.po x y).symm.trans (lin_po hP e he _ _), ?_,
    i.amdConsistent.1 (tr_amd _ (cands_noSync hC (.inl hF))), hT _ (cands_of_run hP R sc), g1, g3⟩
  exact congrArg Subtype.val ((congrArg e.symm (i.e.apply_symm_apply (e p))).trans
    (e.symm_apply_apply p))

/-- **A load reads the initial byte on a terminating run that the HSA model's clauses admit** (every
program `P` without fences whose candidates all terminate, launch at which it is placed, and load
`ld r ℓ 1` at the position `(a, j)` whose thread writes no byte `ℓ`): `lin_first`'s numbering puts
that load before every position of the other threads, so it reads `ℓ` from no write; the run
isomorphic to it (`run_of_cands`) terminates, its candidate meets the HSA model's clauses
(`tr_amd`, no `Cand.HsaBarSync` without fences), and its load at `(a, j)` returns `P.init ℓ`
(`iso_reply`). The numbering need not be a valid interleaving (at `rgL 1` and `roL 1` it is not:
`bar_invalid`, `obar_invalid`). `stale_pos` also gives the positions of the
run's events. -/
theorem stale_run {P : Litmus} {L : Launch} (hP : P.Placed L) (hB : P.InBounds)
    (hF : ∀ q, (posLabel P q).kind ≠ .fence) (hT : ∀ X, Cands P L X → Frag.Terminates X)
    {a j r ℓ : ℕ} {s : PTX.Sem} {c : PTX.Scope} (ha : a < P.threads.length)
    (hget : (P.instrs a)[j]? = some (.ld r ℓ 1 s c))
    (hnw : ∀ x : InstrPos P, x.1.1 = a → (posLabel P x).IsWrite → ¬ (posLabel P x).Byte ℓ) :
    ∃ (R : Run P L) (sc : R.1.E → R.1.E → Prop) (e : R.1.E),
      (R.cand sc).AMDConsistent ∧ Frag.Terminates (R.cand sc) ∧
      (∃ p : InstrPos P, p.1 = (a, j) ∧ (R.cand sc).lab e = posLabel P p) ∧
      (R.cand sc).ReadsInit e ℓ ∧ replyByte R e ℓ = P.init ℓ := by
  obtain ⟨R, sc, e, pos, hlab, -, hpe, hA, hT', h1, h2⟩ := stale_pos hP hB hF hT ha hget hnw
  exact ⟨R, sc, e, hA, hT', ⟨pos e, hpe, hlab e⟩, h1, h2⟩

/-- **What a stale witness is**: a run `R` of `P` with a Fence-SC order
`sc`, an event `r` and a numbering `pos` of the run's events by `P`'s positions, at which the run's
candidate has the positions' labels and program order, `r` is at the position `q`, the candidate
meets the HSA model's clauses, terminates and has an HSA race, `r` reads the byte `ℓ` from no write
and returns `P.init ℓ`, and the candidate is not SC-consistent and PTX95 allows it at no option. -/
def StaleWit {P : Litmus} {L : Launch} (R : Run P L) (sc : R.1.E → R.1.E → Prop) (r : R.1.E)
    (pos : R.1.E ≃ InstrPos P) (q : ℕ × ℕ) (ℓ : ℕ) : Prop :=
  (∀ x, (R.cand sc).lab x = posLabel P (pos x)) ∧
    (∀ x y, (R.cand sc).po x y ↔ (pos x).1.1 = (pos y).1.1 ∧ (pos x).1.2 < (pos y).1.2) ∧
    (pos r).1 = q ∧ (R.cand sc).AMDConsistent ∧ Frag.Terminates (R.cand sc) ∧
    (R.cand sc).HsaRace ∧ (R.cand sc).ReadsInit r ℓ ∧ replyByte R r ℓ = P.init ℓ ∧
    ¬ (R.cand sc).SCConsistent ∧ ∀ o, ¬ (R.cand sc).Allowed o

/-- **A stale witness from a race and an exclusion** (`stale_pos`'s premises, and
that every terminating candidate in `Frag.Cands` has an HSA race and that no run whose candidate
PTX95 allows at some option or that is SC-consistent has its event at `(a, j)` reading `ℓ` from no
write): `stale_pos`'s run is a `StaleWit` at `(a, j)` and `ℓ`. -/
theorem staleW_of {P : Litmus} {L : Launch} (hP : P.Placed L) (hB : P.InBounds)
    (hF : ∀ q, (posLabel P q).kind ≠ .fence) (hT : ∀ X, Cands P L X → Frag.Terminates X)
    {a j r ℓ : ℕ} {s : PTX.Sem} {c : PTX.Scope} (ha : a < P.threads.length)
    (hget : (P.instrs a)[j]? = some (.ld r ℓ 1 s c))
    (hnw : ∀ x : InstrPos P, x.1.1 = a → (posLabel P x).IsWrite → ¬ (posLabel P x).Byte ℓ)
    (hR : ∀ X, Cands P L X → Frag.Terminates X → X.HsaRace)
    (hfr : ∀ (R : Run P L) (sc : R.1.E → R.1.E → Prop) (e : R.1.E) (p : InstrPos P),
      p.1 = (a, j) → (R.cand sc).lab e = posLabel P p →
      ((∃ o, (R.cand sc).Allowed o) ∨ (R.cand sc).SCConsistent) → ¬ (R.cand sc).ReadsInit e ℓ) :
    ∃ (R : Run P L) (sc : R.1.E → R.1.E → Prop) (e : R.1.E) (pos : R.1.E ≃ InstrPos P),
      StaleWit R sc e pos (a, j) ℓ := by
  obtain ⟨R, sc, e, pos, hlab, hpo, hpe, hA, hT', h1, h2⟩ := stale_pos hP hB hF hT ha hget hnw
  have hf := fun h => hfr R sc e (pos e) hpe (hlab e) h h1
  exact ⟨R, sc, e, pos, hlab, hpo, hpe, hA, hT', hR _ (cands_of_run hP R sc) hT', h1, h2,
    fun h => hf (.inr h), fun o h => hf (.inl ⟨o, h⟩)⟩

/-- The instruction at each position of a lane of `rgL 1 n m I`, with the phase of its barrier
operations: the arrives at the positions `3 k` (phase `k`), the waits at `3 k + 1` (waited phase
`k`), the loads at `2` and `8` and the store at `5`. -/
theorem rg1_get {n m a j : ℕ} {I : ℕ → UInt8} {ins : Instr} (ha : a < n)
    (h : ((rgL 1 n m I).instrs a)[j]? = some ins) :
    (ins = .arrive 0 ∧ j % 3 = 0 ∧ arrivePhase ((rgL 1 n m I).instrs a) 0 j = j / 3) ∨
      (ins = .wait 0 ∧ j % 3 = 1 ∧ waitedPhase ((rgL 1 n m I).instrs a) 0 j = j / 3) ∨
      (j = 2 ∧ ins = .ld 1 a 1 .weak .cta) ∨ (j = 5 ∧ ins = .st (n + a) 1 (.reg 1) .weak .cta) ∨
      (j = 8 ∧ ins = .ld 1 (n + (n - 1 - a)) 1 .weak .cta) := by
  have h0 := h
  rw [rg1_instrs ha] at h0
  rw [waitedPhase, rg1_instrs ha]
  rcases j with _ | _ | _ | _ | _ | _ | _ | _ | _ | _ | _ | j <;> simp at h0 <;> subst h0 <;>
    first
    | exact .inl ⟨rfl, rfl, rfl⟩
    | exact .inr (.inl ⟨rfl, rfl, rfl⟩)
    | simp

/-- What the label of a position of `rgL 1 n m I` says of the position: an arrive is at `3 k` of
phase `k`, a wait at `3 k + 1` of waited phase `k`, a write is the store at `5` of the one byte
`n + a` of its lane `a`, a read the load at `2` of the byte `a` or at `8` of `n + (n - 1 - a)`. -/
theorem rg1_lab {n m : ℕ} {I : ℕ → UInt8} (x : InstrPos (rgL 1 n m I)) :
    ((posLabel _ x).kind = .barArrive → x.1.2 % 3 = 0 ∧ (posLabel _ x).phase = x.1.2 / 3) ∧
    ((posLabel _ x).kind = .barWait → x.1.2 % 3 = 1 ∧ (posLabel _ x).phase = x.1.2 / 3) ∧
    ((posLabel _ x).IsWrite → x.1.2 = 5 ∧ (posLabel _ x).addr = n + x.1.1 ∧
      (posLabel _ x).size = 1) ∧
    ((posLabel _ x).IsRead → (x.1.2 = 2 ∧ (posLabel _ x).addr = x.1.1 ∨
      x.1.2 = 8 ∧ (posLabel _ x).addr = n + (n - 1 - x.1.1)) ∧ (posLabel _ x).size = 1) := by
  have ha : x.1.1 < n := lt_of_lt_of_eq x.2.1 rg0_len
  cases h : ((rgL 1 n m I).instrs x.1.1)[x.1.2]? with
  | none => simp [PTX.Label.IsWrite, PTX.Label.IsRead, (posLabel_exit h).1]
  | some ins =>
    rcases rg1_get ha h with ⟨rfl, h1, h2⟩ | ⟨rfl, h1, h2⟩ | ⟨h1, rfl⟩ | ⟨h1, rfl⟩ | ⟨h1, rfl⟩
    · obtain ⟨g1, -, g3⟩ := posLabel_arrive h
      simp [PTX.Label.IsWrite, PTX.Label.IsRead, g1, g3, h1, h2]
    · obtain ⟨g1, -, g3⟩ := posLabel_wait h
      simp [PTX.Label.IsWrite, PTX.Label.IsRead, g1, g3, h1, h2]
    · obtain ⟨g1, -, g3, g4⟩ := posLabel_ld h
      simp [PTX.Label.IsWrite, PTX.Label.IsRead, g1, g3, g4, h1]
    · obtain ⟨g1, -, g3, g4⟩ := posLabel_st h
      simp [PTX.Label.IsWrite, PTX.Label.IsRead, g1, g3, g4, h1]
    · obtain ⟨g1, -, g3, g4⟩ := posLabel_ld h
      simp [PTX.Label.IsWrite, PTX.Label.IsRead, g1, g3, g4, h1]

/-- **Every candidate of `rgL 1 n m I` terminates** (every `n`, `m`, `I`, launch and candidate in
`Frag.Cands`, valid interleaving or not): along program order, reads-from (the store at `5` to the
load at `8`), the barrier synchronization (an arrive at `3 k` to a wait at `3 k + 1`) and the
dependencies, the time `j * n + a` of the position `(a, j)` increases, and no wait is held
(`cands_noHold`; `terminates_of_time_dep`). With `bar_racy`, every candidate of `rgL 1 n m I` in
`Frag.Cands` at `n ≥ 2` has an HSA race. -/
theorem rg1_terminates {n m : ℕ} {I : ℕ → UInt8} {L : Launch} {X : PTX.Cand}
    (hC : Cands (rgL 1 n m I) L X) : Frag.Terminates X := by
  obtain ⟨hP0, -, -, hS0⟩ := v_prog 1 rgZ n 2 rgP rgQ (rgWa n) (rgRa n) (n + m)
  refine bars_terminates n (fun x => lt_of_lt_of_eq x.2.1 rg0_len)
    (cands_noHold (paired_reg 1 I hP0) (sameBars_reg 1 I hS0) hC) (fun x y hx hy hp => ?_)
    (fun x y ℓ hw hwb hr hrb _ => ?_) hC
  · obtain ⟨p1, p2⟩ := (rg1_lab x).1 hx
    obtain ⟨q1, q2⟩ := (rg1_lab y).2.1 hy
    omega
  · obtain ⟨w5, wa, ws⟩ := (rg1_lab x).2.2.1 hw
    obtain ⟨hr', rs⟩ := (rg1_lab y).2.2.2 hr
    obtain ⟨-, b1, b2⟩ := hwb
    obtain ⟨-, b3, b4⟩ := hrb
    have hrn : y.1.1 < n := lt_of_lt_of_eq y.2.1 rg0_len
    omega

/-- The read of the byte `n + (n - 1)` in `rgL 1 n m I` is the mirrored load of the lane `0`, at
`(0, 8)` (every `n`, `m`, `I` and position; `rg1_lab`). -/
theorem rg1_rd {n m : ℕ} {I : ℕ → UInt8} {x : InstrPos (rgL 1 n m I)}
    (hr : (posLabel _ x).IsRead) (hb : (posLabel _ x).Byte (n + (n - 1))) : x.1 = (0, 8) := by
  have ha : x.1.1 < n := lt_of_lt_of_eq x.2.1 rg0_len
  obtain ⟨h, hs⟩ := (rg1_lab x).2.2.2 hr
  obtain ⟨-, b1, b2⟩ := hb
  have h' : x.1.1 = 0 ∧ x.1.2 = 8 := by omega
  exact Prod.ext h'.1 h'.2

/-- The write of the byte `n + (n - 1)` in `rgL 1 n m I` is the store of the lane `n - 1`, at
`(n - 1, 5)` (every `n`, `m`, `I` and position; `rg1_lab`). -/
theorem rg1_wr {n m : ℕ} {I : ℕ → UInt8} {x : InstrPos (rgL 1 n m I)}
    (hw : (posLabel _ x).IsWrite) (hb : (posLabel _ x).Byte (n + (n - 1))) :
    x.1 = (n - 1, 5) := by
  have ha : x.1.1 < n := lt_of_lt_of_eq x.2.1 rg0_len
  obtain ⟨h5, hd, hs⟩ := (rg1_lab x).2.2.1 hw
  obtain ⟨-, b1, b2⟩ := hb
  have h' : x.1.1 = n - 1 := by omega
  exact Prod.ext h' h5

/-- **A read of a byte with one read and one write position reads from the write** (every placed program `P`, run `R`, Fence-SC order `sc` and byte `ℓ` whose reads are all at the
position `(a, j)` and writes all at `b`, events `u`, `v` with `u` reading `ℓ` from `v` and returning
`y`, and event `e` labelled as the load at `(a, j)`): `e` is `u`, so it does not read `ℓ` from no
write, returns `y`, and reads `ℓ` from an event labelled as a position at `b`. -/
theorem mirror_fresh {P : Litmus} {L : Launch} (hL : P.Placed L) (R : Run P L)
    (sc : R.1.E → R.1.E → Prop) {ℓ a j : ℕ} {b : ℕ × ℕ}
    (hrd : ∀ {x : InstrPos P}, (posLabel P x).IsRead → (posLabel P x).Byte ℓ → x.1 = (a, j))
    (hwr : ∀ {x : InstrPos P}, (posLabel P x).IsWrite → (posLabel P x).Byte ℓ → x.1 = b)
    {u v : R.1.E} (huv : (R.cand sc).rf v u ℓ) {y : UInt8} (hy : replyByte R u ℓ = y)
    {e : R.1.E} {p : InstrPos P} (hp : p.1 = (a, j)) (hr : (R.cand sc).lab e = posLabel P p)
    {r : ℕ} {s : PTX.Sem} {c : PTX.Scope} (hget : (P.instrs a)[j]? = some (.ld r ℓ 1 s c)) :
    ¬ (R.cand sc).ReadsInit e ℓ ∧ replyByte R e ℓ = y ∧
      ∃ (w : R.1.E) (q : InstrPos P), q.1 = b ∧ (R.cand sc).lab w = posLabel P q ∧
        (R.cand sc).rf w e ℓ := by
  obtain ⟨-, -, pos, hlab, -, hrfC, -⟩ := cands_of_run hL R sc
  obtain ⟨hw1, hw2, hr1, hr2, -⟩ := hrfC _ _ _ huv
  obtain ⟨kp, -, dp, sp⟩ := posLabel_ld (p := p) (by rw [hp]; exact hget)
  have hlab' : ∀ x : R.1.E, (R.cand sc).lab x = posLabel _ (pos x) := hlab
  rw [hlab'] at hr1 hr2 hw1 hw2
  have hrr : (posLabel P (pos e)).IsRead := by rw [← hlab', hr]; exact .inl kp
  have hrb : (posLabel P (pos e)).Byte ℓ := by
    rw [← hlab', hr]
    exact ⟨.inl (.inl kp), by omega, by omega⟩
  obtain rfl : e = u := pos.injective (Subtype.ext ((hrd hrr hrb).trans (hrd hr1 hr2).symm))
  exact ⟨fun h => h.2.2 _ huv, hy, v, pos v, hwr hw1 hw2, hlab' v, huv⟩

/-- **No run of `rgL 1 n m I` that PTX95 allows or that is SC-consistent has the stale mirrored
load** (every `n`, `m`, `I`, launch at which it is placed, run `R`, Fence-SC order
`sc` at which `R.cand sc` is allowed by PTX95 at some option or is SC-consistent, and event `r`
labelled as the position `(0, 8)`, the mirrored load of the lane `0`): `r` does not read the byte
`n + (n - 1)` from no write (not `Cand.ReadsInit`), it returns the lane `n - 1`'s input byte
`I (n - 1)`, and it reads that byte from an event labelled as the store at `(n - 1, 5)`.
`rg_ptx95` and `rg_sc` give `RegVal` at an embedding, whose last load of the lane `0` is `r`: the
read of that byte is one position (`rg1_rd`). So `bar_stale`'s run is neither (`bar_staleW`). -/
theorem bar_fresh {n m : ℕ} {I : ℕ → UInt8} {L : Launch} (hL : (rgL 1 n m I).Placed L)
    (R : Run (rgL 1 n m I) L) (sc : R.1.E → R.1.E → Prop)
    (hX : (∃ o, (R.cand sc).Allowed o) ∨ (R.cand sc).SCConsistent) (r : R.1.E)
    (p : InstrPos (rgL 1 n m I)) (hp : p.1 = (0, 8)) (hr : (R.cand sc).lab r = posLabel _ p) :
    ¬ (R.cand sc).ReadsInit r (n + (n - 1)) ∧ replyByte R r (n + (n - 1)) = I (n - 1) ∧
      ∃ (w : R.1.E) (q : InstrPos (rgL 1 n m I)), q.1 = (n - 1, 5) ∧
        (R.cand sc).lab w = posLabel _ q ∧ (R.cand sc).rf w r (n + (n - 1)) := by
  have hn : 0 < n := by have := lt_of_lt_of_eq p.2.1 rg0_len; omega
  obtain ⟨f, hv⟩ : ∃ f, RegVal R f := hX.elim (fun ⟨_, hA⟩ => (rg_ptx95 hL R sc hA).imp
    fun _ h => h.2.2) fun hS => (rg_sc hL R sc hS).imp fun _ h => h.2.2
  obtain ⟨hrf, -, hrep⟩ := hv ⟨0, hn⟩
  exact mirror_fresh hL R sc rg1_rd rg1_wr hrf hrep hp hr (by rw [rg1_instrs hn]; rfl)

/-- **On every valid numbering of `rgL 1 n m I` the mirrored load of the lane `0` reads from the
store of the lane `n - 1`** (every `n`, `m`, `I`, numbering `e` of the positions
that extends program order and whose interleaving is valid, `Interleaving.Valid`): in the
candidate of the interleaving (`linTr`), the load at `(0, 8)` reads the byte `n + (n - 1)` from
the store at `(n - 1, 5)`: that store is before the arrive at `(n - 1, 6)`, which a valid
numbering puts before the wait at `(0, 7)` of its phase `2` (`lin_barLt`), before the load; the
store is the one write of that byte (`rg1_wr`). So the load does not read the initial byte. -/
theorem bar_valid {n m : ℕ} {I : ℕ → UInt8} {N : ℕ} (e : InstrPos (rgL 1 n m I) ≃ Fin N)
    (he : ∀ x y, PosPo _ x y → e x < e y) (hv : (linTr _ e).Valid)
    (p : InstrPos (rgL 1 n m I)) (hp : p.1 = (0, 8)) :
    ∃ q : InstrPos (rgL 1 n m I), q.1 = (n - 1, 5) ∧
      (linTr _ e).toCand.rf (e q) (e p) (n + (n - 1)) := by
  have hp1 : p.1.1 = 0 := congrArg Prod.fst hp
  have hp2 : p.1.2 = 8 := congrArg Prod.snd hp
  have hn : 0 < n := by have := lt_of_lt_of_eq p.2.1 rg0_len; omega
  have hl : n - 1 < (rgL 1 n m I).threads.length := by rw [rg0_len]; omega
  have hz : 0 < (rgL 1 n m I).threads.length := by rw [rg0_len]; omega
  obtain ⟨q5, a5, j5, g5⟩ := pos_get hl (show ((rgL 1 n m I).instrs (n - 1))[5]? =
    some (.st (n + (n - 1)) 1 (.reg 1) .weak .cta) by rw [rg1_instrs (by omega)]; rfl)
  obtain ⟨q6, a6, j6, g6⟩ := pos_get hl (show ((rgL 1 n m I).instrs (n - 1))[6]? =
    some (.arrive 0) by rw [rg1_instrs (by omega)]; rfl)
  obtain ⟨q7, a7, j7, g7⟩ := pos_get hz (show ((rgL 1 n m I).instrs 0)[7]? =
    some (.wait 0) by rw [rg1_instrs hn]; rfl)
  have gp : ((rgL 1 n m I).instrs p.1.1)[p.1.2]? = some (.ld 1 (n + (n - 1)) 1 .weak .cta) := by
    rw [hp1, hp2, rg1_instrs hn]
    rfl
  obtain ⟨k5, -, d5, s5⟩ := posLabel_st g5
  obtain ⟨kp, -, dp, sp⟩ := posLabel_ld gp
  obtain ⟨k6, b6, -⟩ := posLabel_arrive g6
  obtain ⟨k7, b7, -⟩ := posLabel_wait g7
  obtain ⟨-, ph6⟩ := (rg1_lab q6).1 k6
  obtain ⟨-, ph7⟩ := (rg1_lab q7).2.1 k7
  have h67 := lin_barLt e hv k6 k7 (b6.trans b7.symm) (by rw [ph6, ph7]; omega)
    (pos0_cta (fun _ => rfl) _ _)
  have h57 : e q5 < e p :=
    (he q5 q6 ⟨a5.trans a6.symm, by omega⟩).trans
      (h67.trans (he q7 p ⟨a7.trans hp1.symm, by omega⟩))
  obtain ⟨w, hw⟩ := (linTr _ e).exists_lastWrite (ℓ := n + (n - 1)) h57
    (by rw [lin_lab]; exact .inl k5) (by rw [lin_lab]; exact ⟨.inr (.inl k5), by omega, by omega⟩)
    (by rw [lin_lab]; exact .inl kp)
    (by rw [lin_lab]; exact ⟨.inl (.inl kp), by omega, by omega⟩)
  refine ⟨e.symm w, rg1_wr (x := e.symm w) hw.2.1 hw.2.2.1, ?_⟩
  erw [e.apply_symm_apply]
  exact hw

/-- **`stale_run`'s numbering of `rgL 1 n m I` is not a valid interleaving** (every
`n ≥ 2`, `m`, `I`, and numbering that extends program order and puts the position `(0, 8)` before
every position of the other lanes, as `lin_first`'s does in `bar_stale`): on a valid one the
store at `(n - 1, 5)` would precede the load (`bar_valid`). -/
theorem bar_invalid {n m : ℕ} {I : ℕ → UInt8} (hn : 2 ≤ n) {N : ℕ}
    (e : InstrPos (rgL 1 n m I) ≃ Fin N) (he : ∀ x y, PosPo _ x y → e x < e y)
    (p : InstrPos (rgL 1 n m I)) (hp : p.1 = (0, 8))
    (hfirst : ∀ x : InstrPos (rgL 1 n m I), x.1.1 ≠ p.1.1 → e p < e x) :
    ¬ (linTr _ e).Valid := fun hv => by
  obtain ⟨q, hq, hrf⟩ := bar_valid e he hv p hp
  have h1 : q.1.1 = n - 1 := congrArg Prod.fst hq
  have h2 : p.1.1 = 0 := congrArg Prod.fst hp
  exact lt_asymm hrf.1 (hfirst q (by omega))

/-- **No run of `rgL 1 n m I` isomorphic to a valid numbering's candidate has the stale mirrored
load** (every `n`, `m`, `I`, launch, run, Fence-SC order, numbering that extends
program order with a valid interleaving, isomorphism of the run's candidate with the numbering's,
and event): the event does not read the byte `n + (n - 1)` from no write: the read of that byte
is the position `(0, 8)` (`rg1_rd`), which reads it from the store at `(n - 1, 5)`
(`bar_valid`). So the stale runs of `rgL 1` (`bar_stale`) are runs of no valid interleaving. -/
theorem bar_lin {n m : ℕ} {I : ℕ → UInt8} {L : Launch} (R : Run (rgL 1 n m I) L)
    (sc : R.1.E → R.1.E → Prop) {N : ℕ} (e : InstrPos (rgL 1 n m I) ≃ Fin N)
    (he : ∀ x y, PosPo _ x y → e x < e y) (hv : (linTr _ e).Valid)
    (i : (R.cand sc).Iso (linTr _ e).toCand) (r : R.1.E) :
    ¬ (R.cand sc).ReadsInit r (n + (n - 1)) := by
  intro h
  have h' := (i.readsInit r _).2 h
  have hq := rg1_rd (x := e.symm (i.e r)) h'.1 h'.2.1
  obtain ⟨q, -, hrf⟩ := bar_valid e he hv _ hq
  erw [e.apply_symm_apply] at hrf
  exact h'.2.2 _ hrf

/-- **What `bar_stale`'s run is and is not** (every `n ≥ 2`, `m ≥ n` and `I`;
`StaleWit`, from `staleW_of`): a run of `rgL 1 n m I` at `ringL n` with the positions of its events
(`stale_pos`: labels and program order), whose event at the position `(0, 8)`, the mirrored load of
the lane `0`, reads the byte `n + (n - 1)` from no write and returns the initial scratch byte; its
candidate meets the HSA model's clauses (`tr_amd`), terminates (`rg1_terminates`) and has an HSA
race (`bar_racy`); it is not SC-consistent and PTX95 allows it at no option (`bar_fresh`). It is
built from `lin_first`'s numbering, which is not a valid interleaving (`bar_invalid`), and no run
isomorphic to a valid one has the stale load (`bar_lin`). A racy candidate, to which the AMD
contract gives no defined behaviour (`bar_not_wd`); nothing is claimed of hardware. -/
theorem bar_staleW {n m : ℕ} (hn : 2 ≤ n) (hm : n ≤ m) (I : ℕ → UInt8) :
    ∃ (R : Run (rgL 1 n m I) (ringL n)) (sc : R.1.E → R.1.E → Prop) (r : R.1.E)
      (pos : R.1.E ≃ InstrPos (rgL 1 n m I)), StaleWit R sc r pos (0, 8) (n + (n - 1)) := by
  have hP : (rgL 1 n m I).Placed (ringL n) :=
    placed_reg 1 I (v_placed 1 rgZ n 2 rgP rgQ (rgWa n) (rgRa n) (n + m))
  refine staleW_of hP (rg_inb hm I) (noFence_of_mem fun a ha _ _ h => by
      rw [rg1_instrs (lt_of_lt_of_eq ha rg0_len)] at h; simp at h) (fun _ => rg1_terminates)
    (by rw [rg0_len]; omega) (by rw [rg1_instrs (show 0 < n by omega)]; rfl) (fun x _ hw hb => ?_)
    (fun _ => bar_racy hn) fun R sc r p hp hr h => (bar_fresh hP R sc h r p hp hr).1
  obtain ⟨-, h1, h2⟩ := hb
  have := (rg1_lab x).2.2.1 hw
  omega

/-- **The register copy without its fences reads the initial scratch byte on a terminating run
whose candidate the HSA model's clauses admit** (every `n ≥ 2`,
`m ≥ n` and `I`): `bar_staleW`'s run of `rgL 1 n m I` at `ringL n`. Its candidate meets the HSA
model's clauses (`tr_amd`: no `Cand.HsaBarSync` without fences), terminates (`rg1_terminates`) and
has an HSA race (`bar_racy`), and the mirrored load of the lane `0`, at `(0, 8)`, reads the byte
`n + (n - 1)` from no write and returns the initial scratch byte `I (n + (n - 1))`
(`iso_reply`). The run is built from `lin_first`'s numbering, which lets the lane `0` pass its
waits before the other lanes arrive and is not a valid interleaving (`bar_invalid`); no run
isomorphic to a valid interleaving's candidate has the stale load (`bar_lin`), and the run is not
SC-consistent and PTX95 allows it at no option (`bar_staleW`; on those runs the load returns
`I (n - 1)` from the store at `(n - 1, 5)`, `bar_fresh`). A racy candidate that the HSA clauses
admit, to which the AMD contract gives no defined behaviour (`bar_not_wd`); it is not shown to be
an execution of hardware. -/
theorem bar_stale {n m : ℕ} (hn : 2 ≤ n) (hm : n ≤ m) (I : ℕ → UInt8) :
    ∃ (R : Run (rgL 1 n m I) (ringL n)) (sc : R.1.E → R.1.E → Prop) (r : R.1.E),
      (R.cand sc).AMDConsistent ∧ Frag.Terminates (R.cand sc) ∧ (R.cand sc).HsaRace ∧
      (∃ p : InstrPos (rgL 1 n m I), p.1 = (0, 8) ∧ (R.cand sc).lab r = posLabel _ p) ∧
      (R.cand sc).ReadsInit r (n + (n - 1)) ∧ replyByte R r (n + (n - 1)) = I (n + (n - 1)) := by
  obtain ⟨R, sc, r, pos, hlab, -, hpr, hA, hT, hR, hI, hy, -⟩ := bar_staleW hn hm I
  exact ⟨R, sc, r, hA, hT, hR, ⟨pos r, hpr, hlab r⟩, hI, hy⟩

/-- **A terminating candidate of `roL 1 n m I` has an HSA race** (every `n ≥ 2`,
`m`, `I`, launch and terminating candidate in `Frag.Cands`): `bar_racy`'s argument on
`copy_out`'s program without fences. -/
theorem obar_racy {n m : ℕ} {I : ℕ → UInt8} {L : Launch} {X : PTX.Cand} (hn : 2 ≤ n)
    (hC : Cands (roL 1 n m I) L X) (hT : Frag.Terminates X) : X.HsaRace :=
  mirror_race (j := 8) (k := 5) hn hC hT ro_len (fun a ha _ _ _ _ _ hm => by
      rw [ro1_instrs (lt_of_lt_of_eq ha ro_len)] at hm
      simp at hm
      tauto) (fun a ha _ _ hm => by
      rw [ro1_instrs (lt_of_lt_of_eq ha ro_len)] at hm
      simp at hm)
    (by rw [ro1_instrs (show 0 < n by omega)]; rfl)
    (by rw [ro1_instrs (show n - 1 < n by omega)]; rfl)

/-- **The output-store copy without its fences has a racy terminating run** (every `n ≥ 2`, `m ≥ n` and `I`): `ro_runs`' run of `roL 1 n m I` at `ringL n`, which PTX95
allows at every option (where `copy_out` and `copy_dst` give its output stores TorchLean's bytes
and destinations) and the HSA model's clauses admit, terminates and has an HSA race
(`obar_racy`). -/
theorem obar_runs {n m : ℕ} (hn : 2 ≤ n) (hm : n ≤ m) (I : ℕ → UInt8) :
    ∃ (R : Run (roL 1 n m I) (ringL n)) (sc : R.1.E → R.1.E → Prop),
      (∀ o, (R.cand sc).Allowed o) ∧ (R.cand sc).AMDConsistent ∧
      Frag.Terminates (R.cand sc) ∧ (R.cand sc).HsaRace := by
  obtain ⟨R, sc, -, -, -, hO, hA, hT⟩ := ro_runs (.inl rfl) hm I
  exact ⟨R, sc, hO, hA, hT, obar_racy hn (cands_of_run
    (placed_reg 1 I (v_placed 1 rgZ n 3 roP roQ (roWa n) (rgRa n) (n + m))) R sc) hT⟩

/-- **The output-store copy without its fences is not `AMDWellDefined`** (every
`n ≥ 2`, `m ≥ n` and `I`; `obar_runs`, `not_wd`). -/
theorem obar_not_wd {n m : ℕ} (hn : 2 ≤ n) (hm : n ≤ m) (I : ℕ → UInt8) :
    ¬ AMDWellDefined (ptxProg (roL 1 n m I)
      ⟨ro_inb hm I, paired_reg 1 I (v_prog 1 rgZ n 3 roP roQ (roWa n) (rgRa n) (n + m)).1⟩)
      (ringL n) := by
  obtain ⟨R, sc, -, hA, -, hR⟩ := obar_runs hn hm I
  exact not_wd _ (cands_of_run
    (placed_reg 1 I (v_placed 1 rgZ n 3 roP roQ (roWa n) (rgRa n) (n + m))) R sc) hA hR

/-- The instruction at each position of a lane of `roL 1 n m I`, with the phase of its barrier
operations: the arrives at `0`, `3`, ..., `12` and `14`, the waits one later, each of phase
`(j + 1) / 3` at the position `j`, the loads at `2` and `8` and the stores at `5` and `11`. -/
theorem ro1_get {n m a j : ℕ} {I : ℕ → UInt8} {ins : Instr} (ha : a < n)
    (h : ((roL 1 n m I).instrs a)[j]? = some ins) :
    (ins = .arrive 0 ∧ (j % 3 = 0 ∧ j ≤ 12 ∨ j = 14) ∧
        arrivePhase ((roL 1 n m I).instrs a) 0 j = (j + 1) / 3) ∨
      (ins = .wait 0 ∧ (j % 3 = 1 ∧ j ≤ 13 ∨ j = 15) ∧
        waitedPhase ((roL 1 n m I).instrs a) 0 j = (j + 1) / 3) ∨
      (j = 2 ∧ ins = .ld 1 a 1 .weak .cta) ∨ (j = 5 ∧ ins = .st (n + a) 1 (.reg 1) .weak .cta) ∨
      (j = 8 ∧ ins = .ld 1 (n + (n - 1 - a)) 1 .weak .cta) ∨
      (j = 11 ∧ ins = .st a 1 (.reg 1) .weak .cta) := by
  have h0 := h
  rw [ro1_instrs ha] at h0
  rw [waitedPhase, ro1_instrs ha]
  rcases j with _ | _ | _ | _ | _ | _ | _ | _ | _ | _ | _ | _ | _ | _ | _ | _ | j <;> simp at h0 <;>
    subst h0 <;>
    first
    | exact .inl ⟨rfl, by omega, rfl⟩
    | exact .inr (.inl ⟨rfl, by omega, rfl⟩)
    | simp

/-- What the label of a position of `roL 1 n m I` says of the position: an arrive is at `3 k`
(`k ≤ 4`) or `14`, a wait at `3 k + 1` (`k ≤ 4`) or `15`, each of phase `(j + 1) / 3`; a write is
the store at `5` of the byte `n + a` or at `11` of the byte `a` of its lane `a`, a read the load at
`2` of the byte `a` or at `8` of `n + (n - 1 - a)`. -/
theorem ro1_lab {n m : ℕ} {I : ℕ → UInt8} (x : InstrPos (roL 1 n m I)) :
    ((posLabel _ x).kind = .barArrive → (x.1.2 % 3 = 0 ∧ x.1.2 ≤ 12 ∨ x.1.2 = 14) ∧
      (posLabel _ x).phase = (x.1.2 + 1) / 3) ∧
    ((posLabel _ x).kind = .barWait → (x.1.2 % 3 = 1 ∧ x.1.2 ≤ 13 ∨ x.1.2 = 15) ∧
      (posLabel _ x).phase = (x.1.2 + 1) / 3) ∧
    ((posLabel _ x).IsWrite → (x.1.2 = 5 ∧ (posLabel _ x).addr = n + x.1.1 ∨
      x.1.2 = 11 ∧ (posLabel _ x).addr = x.1.1) ∧ (posLabel _ x).size = 1) ∧
    ((posLabel _ x).IsRead → (x.1.2 = 2 ∧ (posLabel _ x).addr = x.1.1 ∨
      x.1.2 = 8 ∧ (posLabel _ x).addr = n + (n - 1 - x.1.1)) ∧ (posLabel _ x).size = 1) := by
  have ha : x.1.1 < n := lt_of_lt_of_eq x.2.1 ro_len
  cases h : ((roL 1 n m I).instrs x.1.1)[x.1.2]? with
  | none => simp [PTX.Label.IsWrite, PTX.Label.IsRead, (posLabel_exit h).1]
  | some ins =>
    rcases ro1_get ha h with ⟨rfl, h1, h2⟩ | ⟨rfl, h1, h2⟩ | ⟨h1, rfl⟩ | ⟨h1, rfl⟩ | ⟨h1, rfl⟩ |
      ⟨h1, rfl⟩
    · obtain ⟨g1, -, g3⟩ := posLabel_arrive h
      exact ⟨fun _ => ⟨h1, g3.trans h2⟩, fun hk => by simp [g1] at hk,
        fun hw => by simp [PTX.Label.IsWrite, g1] at hw,
        fun hr => by simp [PTX.Label.IsRead, g1] at hr⟩
    · obtain ⟨g1, -, g3⟩ := posLabel_wait h
      exact ⟨fun hk => by simp [g1] at hk, fun _ => ⟨h1, g3.trans h2⟩,
        fun hw => by simp [PTX.Label.IsWrite, g1] at hw,
        fun hr => by simp [PTX.Label.IsRead, g1] at hr⟩
    · obtain ⟨g1, -, g3, g4⟩ := posLabel_ld h
      simp [PTX.Label.IsWrite, PTX.Label.IsRead, g1, g3, g4, h1]
    · obtain ⟨g1, -, g3, g4⟩ := posLabel_st h
      simp [PTX.Label.IsWrite, PTX.Label.IsRead, g1, g3, g4, h1]
    · obtain ⟨g1, -, g3, g4⟩ := posLabel_ld h
      simp [PTX.Label.IsWrite, PTX.Label.IsRead, g1, g3, g4, h1]
    · obtain ⟨g1, -, g3, g4⟩ := posLabel_st h
      simp [PTX.Label.IsWrite, PTX.Label.IsRead, g1, g3, g4, h1]

/-- **Every candidate of `roL 1 n m I` terminates** (every `n`, `m`, `I`, launch and candidate in
`Frag.Cands`; `bars_terminates`): a wait comes after the arrive of its phase in the positions;
a reads-from edge into the load at `8`, if there is one, is from the store at `5` of the
mirrored lane, at an earlier position (the candidate need not have it: the load may read the
initial byte, `obar_stale`); the store at `11` of the byte `a` is after the load of that byte in
its lane, which the candidate's reads-from excludes. So no termination premise is needed at
`roL 1` (`copy_done1`). -/
theorem ro1_terminates {n m : ℕ} {I : ℕ → UInt8} {L : Launch} {X : PTX.Cand}
    (hC : Cands (roL 1 n m I) L X) : Frag.Terminates X := by
  obtain ⟨hP0, -, -, hS0⟩ := v_prog 1 rgZ n 3 roP roQ (roWa n) (rgRa n) (n + m)
  refine bars_terminates n (fun x => lt_of_lt_of_eq x.2.1 ro_len)
    (cands_noHold (paired_reg 1 I hP0) (sameBars_reg 1 I hS0) hC) (fun x y hx hy hp => ?_)
    (fun x y ℓ hw hwb hr hrb hnp => ?_) hC
  · obtain ⟨p1, p2⟩ := (ro1_lab x).1 hx
    obtain ⟨q1, q2⟩ := (ro1_lab y).2.1 hy
    omega
  · obtain ⟨wa, ws⟩ := (ro1_lab x).2.2.1 hw
    obtain ⟨hr', rs⟩ := (ro1_lab y).2.2.2 hr
    obtain ⟨-, b1, b2⟩ := hwb
    obtain ⟨-, b3, b4⟩ := hrb
    have hrn : y.1.1 < n := lt_of_lt_of_eq y.2.1 ro_len
    have hxn : x.1.1 < n := lt_of_lt_of_eq x.2.1 ro_len
    omega

/-- The read of the byte `n + (n - 1)` in `roL 1 n m I` is the mirrored load of the lane `0`, at
`(0, 8)` (every `n`, `m`, `I` and position; `ro1_lab`). -/
theorem ro1_rd {n m : ℕ} {I : ℕ → UInt8} {x : InstrPos (roL 1 n m I)}
    (hr : (posLabel _ x).IsRead) (hb : (posLabel _ x).Byte (n + (n - 1))) : x.1 = (0, 8) := by
  have ha : x.1.1 < n := lt_of_lt_of_eq x.2.1 ro_len
  obtain ⟨h, hs⟩ := (ro1_lab x).2.2.2 hr
  obtain ⟨-, b1, b2⟩ := hb
  have h' : x.1.1 = 0 ∧ x.1.2 = 8 := by omega
  exact Prod.ext h'.1 h'.2

/-- The write of the byte `n + (n - 1)` in `roL 1 n m I` is the store of the lane `n - 1`, at
`(n - 1, 5)` (every `n`, `m`, `I` and position; `ro1_lab`). -/
theorem ro1_wr {n m : ℕ} {I : ℕ → UInt8} {x : InstrPos (roL 1 n m I)}
    (hw : (posLabel _ x).IsWrite) (hb : (posLabel _ x).Byte (n + (n - 1))) :
    x.1 = (n - 1, 5) := by
  have ha : x.1.1 < n := lt_of_lt_of_eq x.2.1 ro_len
  obtain ⟨h, hs⟩ := (ro1_lab x).2.2.1 hw
  obtain ⟨-, b1, b2⟩ := hb
  have h' : x.1.1 = n - 1 ∧ x.1.2 = 5 := by omega
  exact Prod.ext h'.1 h'.2

/-- **No run of `roL 1 n m I` that PTX95 allows or that is SC-consistent has the stale mirrored
load** (every `n`, `m`, `I`, launch at which it is placed, run `R`, Fence-SC order
`sc` at which `R.cand sc` is allowed by PTX95 at some option or is SC-consistent, and event `r`
labelled as the position `(0, 8)`, the mirrored load of the lane `0`): `r` does not read the byte
`n + (n - 1)` from no write (not `Cand.ReadsInit`), it returns the lane `n - 1`'s input byte
`I (n - 1)`, and it reads that byte from an event labelled as the store at `(n - 1, 5)`.
`ro_ptx95` and `ro_sc` give `OutVal` at an embedding, whose last load of the lane `0` is `r`: the
read of that byte is one position (`ro1_rd`). So `obar_stale`'s run is neither (`obar_staleW`). -/
theorem obar_fresh {n m : ℕ} {I : ℕ → UInt8} {L : Launch} (hL : (roL 1 n m I).Placed L)
    (R : Run (roL 1 n m I) L) (sc : R.1.E → R.1.E → Prop)
    (hX : (∃ o, (R.cand sc).Allowed o) ∨ (R.cand sc).SCConsistent) (r : R.1.E)
    (p : InstrPos (roL 1 n m I)) (hp : p.1 = (0, 8)) (hr : (R.cand sc).lab r = posLabel _ p) :
    ¬ (R.cand sc).ReadsInit r (n + (n - 1)) ∧ replyByte R r (n + (n - 1)) = I (n - 1) ∧
      ∃ (w : R.1.E) (q : InstrPos (roL 1 n m I)), q.1 = (n - 1, 5) ∧
        (R.cand sc).lab w = posLabel _ q ∧ (R.cand sc).rf w r (n + (n - 1)) := by
  have hn : 0 < n := by have := lt_of_lt_of_eq p.2.1 ro_len; omega
  obtain ⟨f, hv⟩ : ∃ f, OutVal R f := hX.elim (fun ⟨_, hA⟩ => (ro_ptx95 hL R sc hA).imp
    fun _ h => h.2.2) fun hS => (ro_sc hL R sc hS).imp fun _ h => h.2.2
  obtain ⟨hrf, -, -, hrep, -⟩ := hv ⟨0, hn⟩
  exact mirror_fresh hL R sc ro1_rd ro1_wr hrf hrep hp hr (by rw [ro1_instrs hn]; rfl)

/-- **On every valid numbering of `roL 1 n m I` the mirrored load of the lane `0` reads from the
store of the lane `n - 1`** (every `n`, `m`, `I`, numbering `e` of the positions
that extends program order and whose interleaving is valid, `Interleaving.Valid`): in the
candidate of the interleaving (`linTr`), the load at `(0, 8)` reads the byte `n + (n - 1)` from
the store at `(n - 1, 5)`: that store is before the arrive at `(n - 1, 6)`, which a valid
numbering puts before the wait at `(0, 7)` of its phase `2` (`lin_barLt`), before the load; the
store is the one write of that byte (`ro1_wr`). So the load does not read the initial byte. -/
theorem obar_valid {n m : ℕ} {I : ℕ → UInt8} {N : ℕ} (e : InstrPos (roL 1 n m I) ≃ Fin N)
    (he : ∀ x y, PosPo _ x y → e x < e y) (hv : (linTr _ e).Valid)
    (p : InstrPos (roL 1 n m I)) (hp : p.1 = (0, 8)) :
    ∃ q : InstrPos (roL 1 n m I), q.1 = (n - 1, 5) ∧
      (linTr _ e).toCand.rf (e q) (e p) (n + (n - 1)) := by
  have hp1 : p.1.1 = 0 := congrArg Prod.fst hp
  have hp2 : p.1.2 = 8 := congrArg Prod.snd hp
  have hn : 0 < n := by have := lt_of_lt_of_eq p.2.1 ro_len; omega
  have hl : n - 1 < (roL 1 n m I).threads.length := by rw [ro_len]; omega
  have hz : 0 < (roL 1 n m I).threads.length := by rw [ro_len]; omega
  obtain ⟨q5, a5, j5, g5⟩ := pos_get hl (show ((roL 1 n m I).instrs (n - 1))[5]? =
    some (.st (n + (n - 1)) 1 (.reg 1) .weak .cta) by rw [ro1_instrs (by omega)]; rfl)
  obtain ⟨q6, a6, j6, g6⟩ := pos_get hl (show ((roL 1 n m I).instrs (n - 1))[6]? =
    some (.arrive 0) by rw [ro1_instrs (by omega)]; rfl)
  obtain ⟨q7, a7, j7, g7⟩ := pos_get hz (show ((roL 1 n m I).instrs 0)[7]? =
    some (.wait 0) by rw [ro1_instrs hn]; rfl)
  have gp : ((roL 1 n m I).instrs p.1.1)[p.1.2]? = some (.ld 1 (n + (n - 1)) 1 .weak .cta) := by
    rw [hp1, hp2, ro1_instrs hn]
    rfl
  obtain ⟨k5, -, d5, s5⟩ := posLabel_st g5
  obtain ⟨kp, -, dp, sp⟩ := posLabel_ld gp
  obtain ⟨k6, b6, -⟩ := posLabel_arrive g6
  obtain ⟨k7, b7, -⟩ := posLabel_wait g7
  obtain ⟨-, ph6⟩ := (ro1_lab q6).1 k6
  obtain ⟨-, ph7⟩ := (ro1_lab q7).2.1 k7
  have h67 := lin_barLt e hv k6 k7 (b6.trans b7.symm) (by rw [ph6, ph7]; omega)
    (pos0_cta (fun _ => rfl) _ _)
  have h57 : e q5 < e p :=
    (he q5 q6 ⟨a5.trans a6.symm, by omega⟩).trans
      (h67.trans (he q7 p ⟨a7.trans hp1.symm, by omega⟩))
  obtain ⟨w, hw⟩ := (linTr _ e).exists_lastWrite (ℓ := n + (n - 1)) h57
    (by rw [lin_lab]; exact .inl k5) (by rw [lin_lab]; exact ⟨.inr (.inl k5), by omega, by omega⟩)
    (by rw [lin_lab]; exact .inl kp)
    (by rw [lin_lab]; exact ⟨.inl (.inl kp), by omega, by omega⟩)
  refine ⟨e.symm w, ro1_wr (x := e.symm w) hw.2.1 hw.2.2.1, ?_⟩
  erw [e.apply_symm_apply]
  exact hw

/-- **`stale_run`'s numbering of `roL 1 n m I` is not a valid interleaving** (every
`n ≥ 2`, `m`, `I`, and numbering that extends program order and puts the position `(0, 8)` before
every position of the other lanes, as `lin_first`'s does in `obar_stale`): on a valid one the
store at `(n - 1, 5)` would precede the load (`obar_valid`). -/
theorem obar_invalid {n m : ℕ} {I : ℕ → UInt8} (hn : 2 ≤ n) {N : ℕ}
    (e : InstrPos (roL 1 n m I) ≃ Fin N) (he : ∀ x y, PosPo _ x y → e x < e y)
    (p : InstrPos (roL 1 n m I)) (hp : p.1 = (0, 8))
    (hfirst : ∀ x : InstrPos (roL 1 n m I), x.1.1 ≠ p.1.1 → e p < e x) :
    ¬ (linTr _ e).Valid := fun hv => by
  obtain ⟨q, hq, hrf⟩ := obar_valid e he hv p hp
  have h1 : q.1.1 = n - 1 := congrArg Prod.fst hq
  have h2 : p.1.1 = 0 := congrArg Prod.fst hp
  exact lt_asymm hrf.1 (hfirst q (by omega))

/-- **No run of `roL 1 n m I` isomorphic to a valid numbering's candidate has the stale mirrored
load** (every `n`, `m`, `I`, launch, run, Fence-SC order, numbering that extends
program order with a valid interleaving, isomorphism of the run's candidate with the numbering's,
and event): the event does not read the byte `n + (n - 1)` from no write: the read of that byte
is the position `(0, 8)` (`ro1_rd`), which reads it from the store at `(n - 1, 5)`
(`obar_valid`). So the stale runs of `roL 1` (`obar_stale`) are runs of no valid interleaving. -/
theorem obar_lin {n m : ℕ} {I : ℕ → UInt8} {L : Launch} (R : Run (roL 1 n m I) L)
    (sc : R.1.E → R.1.E → Prop) {N : ℕ} (e : InstrPos (roL 1 n m I) ≃ Fin N)
    (he : ∀ x y, PosPo _ x y → e x < e y) (hv : (linTr _ e).Valid)
    (i : (R.cand sc).Iso (linTr _ e).toCand) (r : R.1.E) :
    ¬ (R.cand sc).ReadsInit r (n + (n - 1)) := by
  intro h
  have h' := (i.readsInit r _).2 h
  have hq := ro1_rd (x := e.symm (i.e r)) h'.1 h'.2.1
  obtain ⟨q, -, hrf⟩ := obar_valid e he hv _ hq
  erw [e.apply_symm_apply] at hrf
  exact h'.2.2 _ hrf

/-- **What `obar_stale`'s run is and is not** (every `n ≥ 2`, `m ≥ n` and `I`;
`StaleWit`, from `staleW_of`): a run of `roL 1 n m I` at `ringL n` with the positions of its events
(`stale_pos`: labels and program order), whose event at the position `(0, 8)`, the mirrored load of
the lane `0`, reads the byte `n + (n - 1)` from no write and returns the initial scratch byte; its
candidate meets the HSA model's clauses (`tr_amd`), terminates (`ro1_terminates`) and has an HSA
race (`obar_racy`); it is not SC-consistent and PTX95 allows it at no option (`obar_fresh`). It is
built from `lin_first`'s numbering, which is not a valid interleaving (`obar_invalid`), and no run
isomorphic to a valid one has the stale load (`obar_lin`). A racy candidate, to which the AMD
contract gives no defined behaviour (`obar_not_wd`); nothing is claimed of hardware. -/
theorem obar_staleW {n m : ℕ} (hn : 2 ≤ n) (hm : n ≤ m) (I : ℕ → UInt8) :
    ∃ (R : Run (roL 1 n m I) (ringL n)) (sc : R.1.E → R.1.E → Prop) (r : R.1.E)
      (pos : R.1.E ≃ InstrPos (roL 1 n m I)), StaleWit R sc r pos (0, 8) (n + (n - 1)) := by
  have hP : (roL 1 n m I).Placed (ringL n) :=
    placed_reg 1 I (v_placed 1 rgZ n 3 roP roQ (roWa n) (rgRa n) (n + m))
  refine staleW_of hP (ro_inb hm I) (noFence_of_mem fun a ha _ _ h => by
      rw [ro1_instrs (lt_of_lt_of_eq ha ro_len)] at h; simp at h) (fun _ => ro1_terminates)
    (by rw [ro_len]; omega) (by rw [ro1_instrs (show 0 < n by omega)]; rfl) (fun x _ hw hb => ?_)
    (fun _ => obar_racy hn) fun R sc r p hp hr h => (obar_fresh hP R sc h r p hp hr).1
  obtain ⟨-, h1, h2⟩ := hb
  have := (ro1_lab x).2.2.1 hw
  omega

/-- **The output-store copy without its fences reads the initial scratch byte on a terminating
run whose candidate the HSA model's clauses admit** (every `n ≥ 2`,
`m ≥ n` and `I`): as `bar_stale` for `roL 1 n m I`, `copy_out`'s program at `md = 1`:
`obar_staleW`'s run at `ringL n`, whose candidate the HSA model's clauses admit, that terminates
(`ro1_terminates`) and has an HSA race (`obar_racy`), in which the mirrored load of the lane `0`,
at `(0, 8)`, reads the byte `n + (n - 1)` from no write and returns the initial scratch byte. Its
numbering is not a valid interleaving (`obar_invalid`), no run isomorphic to a valid
interleaving's candidate has the stale load (`obar_lin`), and the run is not SC-consistent and
PTX95 allows it at no option (`obar_staleW`, `obar_fresh`; `copy_out` states the runs they admit
at `md = 1`). A racy candidate, to which the AMD contract gives no defined behaviour
(`obar_not_wd`). -/
theorem obar_stale {n m : ℕ} (hn : 2 ≤ n) (hm : n ≤ m) (I : ℕ → UInt8) :
    ∃ (R : Run (roL 1 n m I) (ringL n)) (sc : R.1.E → R.1.E → Prop) (r : R.1.E),
      (R.cand sc).AMDConsistent ∧ Frag.Terminates (R.cand sc) ∧ (R.cand sc).HsaRace ∧
      (∃ p : InstrPos (roL 1 n m I), p.1 = (0, 8) ∧ (R.cand sc).lab r = posLabel _ p) ∧
      (R.cand sc).ReadsInit r (n + (n - 1)) ∧ replyByte R r (n + (n - 1)) = I (n + (n - 1)) := by
  obtain ⟨R, sc, r, pos, hlab, -, hpr, hA, hT, hR, hI, hy, -⟩ := obar_staleW hn hm I
  exact ⟨R, sc, r, hA, hT, hR, ⟨pos r, hpr, hlab r⟩, hI, hy⟩

/-- **The completed output stores at `roL 1` without a termination premise** (`copy_dstE`'s premises, an output `out` that `runBlock` stores, launch `L` at which `roL 1 n m I`
is placed, run `R` and Fence-SC order `sc` at which PTX95 allows `R.cand sc` at an option or it is
SC-consistent): the run's candidate terminates (`ro1_terminates`: every candidate of
`roL 1 n m I` does), and `DstDone`'s conclusion holds: an embedding `f` of `roR n` with `OutVal`
and `OutDst`, each lane's output store reached and TorchLean's entry `i` the index
`outAddr n b i` with that store's byte. At `roL 2` `DstDone` keeps its premise. -/
theorem copy_done1 (A : TorchLean.Kernel.Arithmetic UInt8) (read : TorchLean.Kernel.Reader UInt8)
    {n m b : ℕ} (hm : n ≤ m) (h64 : (b + 1) * n < 2 ^ 64) (xs : ℕ → UInt8)
    (hx : ∀ ℓ < n, read 0 (TorchLean.Kernel.Block.thread n b ℓ) = .ok (xs ℓ))
    (junk : TorchLean.Kernel.Block.Shared UInt8) {I : ℕ → UInt8} (hI : ∀ ℓ < n, I ℓ = xs ℓ)
    {out} (ho : (copyB UInt8 n m).runBlock A read b junk = pure out) {L : Launch}
    (hL : (roL 1 n m I).Placed L) (R : Run (roL 1 n m I) L) (sc : R.1.E → R.1.E → Prop)
    (hX : (∃ o, (R.cand sc).Allowed o) ∨ (R.cand sc).SCConsistent) :
    Frag.Terminates (R.cand sc) ∧
      ∃ f, CandEmbeds (roR n) (R.cand sc) f ∧ OutVal R f ∧ OutDst b R sc f out ∧
        ∀ i : Fin n, Replay.Reached (R.cand sc).PreservedRfBar (f (roSt n i)) ∧
          out[(i : ℕ)]? = some (outAddr n b i, writeByte R (f (roSt n i)) i) := by
  have hT := ro1_terminates (cands_of_run hL R sc)
  exact ⟨hT, (((copy_dstE A read hm h64 xs hx junk hI).2.1 out ho).2 L).1 hL R sc hX hT⟩

/-- **The controls' verdicts at two sizes**: `fen_not_wd`, `bar_not_wd` and `obar_not_wd` at
`n = m = 2` and at `n = 4`, `m = 6`, for every initial memory. -/
theorem sync_insts (I : ℕ → UInt8) :
    ¬ AMDWellDefined (ptxProg (rgFen 2 2 I) ⟨inb_drop (rg_inb le_rfl I), paired_drop _⟩)
      (ringL 2) ∧
    ¬ AMDWellDefined (ptxProg (rgFen 4 6 I) ⟨inb_drop (rg_inb (by norm_num) I), paired_drop _⟩)
      (ringL 4) ∧
    ¬ AMDWellDefined (ptxProg (rgL 1 2 2 I)
      ⟨rg_inb le_rfl I, paired_reg 1 I (v_prog 1 rgZ 2 2 rgP rgQ (rgWa 2) (rgRa 2) (2 + 2)).1⟩)
      (ringL 2) ∧
    ¬ AMDWellDefined (ptxProg (rgL 1 4 6 I)
      ⟨rg_inb (by norm_num) I,
        paired_reg 1 I (v_prog 1 rgZ 4 2 rgP rgQ (rgWa 4) (rgRa 4) (4 + 6)).1⟩) (ringL 4) ∧
    ¬ AMDWellDefined (ptxProg (roL 1 2 2 I)
      ⟨ro_inb le_rfl I, paired_reg 1 I (v_prog 1 rgZ 2 3 roP roQ (roWa 2) (rgRa 2) (2 + 2)).1⟩)
      (ringL 2) ∧
    ¬ AMDWellDefined (ptxProg (roL 1 4 6 I)
      ⟨ro_inb (by norm_num) I,
        paired_reg 1 I (v_prog 1 rgZ 4 3 roP roQ (roWa 4) (rgRa 4) (4 + 6)).1⟩) (ringL 4) :=
  ⟨fen_not_wd le_rfl le_rfl I, fen_not_wd (by norm_num) (by norm_num) I,
    bar_not_wd le_rfl le_rfl I, bar_not_wd (by norm_num) (by norm_num) I,
    obar_not_wd le_rfl le_rfl I, obar_not_wd (by norm_num) (by norm_num) I⟩

end GPUCore.Par.Rounds.FragTest
