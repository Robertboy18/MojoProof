module

public import GPUCoreTest.RoundsStaged
public import GPUCoreTest.RoundsCtl
public import GPUCoreTest.RoundsSync
public import GPUCoreTest.RoundsMem

/-! # The class of staged block programs without barriers, at runs of the vendors' executions

GPUCoreTest/RoundsStaged.lean's `copy_blk_frag` is the control of the class of
TorchLean's staged block programs at candidates: `sQ 0` of the copy's class program has
candidates in `Frag.Cands` that PTX95 allows at every option and that are HSA-consistent and
SC-consistent, at which a load reads from no write, and its compared value is `rfVal`'s external
valuation. Here (STATE Next 2, logs/s200/a/attic/vendor-level/README) the same control
is at Frag runs with the run's own reply and initial memory, as GPUCoreTest/RoundsCtl.lean's
`copy_stale` is for the register copy:

* `reg_s0_stale`: for every round program `P` over `ℕ` whose `sQ 0 P B` is in bounds and every
  read of a byte the lane does not itself write up to that round, `regP (sQ 0 P B) 1 I` (each
  store's source the register `1`, the initial memory `I`) has a numbering at which that read reads
  from no write, both in `linSep`, which PTX95 allows at every option, and in the candidate of the
  numbering, HSA-consistent and SC-consistent, each in `Frag.Cands` (`s0_stale`'s statement at
  `regP`, by `posLabel_reg`).
* `copy_blk_run`: at the copy's class program at `n = 2`, a run whose candidate PTX95 allows at
  every option and a terminating run whose own candidate is HSA-consistent and SC-consistent, each
  with the load of the lane `0` in the round `0` at the position `(0, 1)` reading the byte `1` from
  no write and returning the initial byte `I 1`; when `I 1` is TorchLean's starting storage at that
  slot, that is `blkAt junk m 1`, while TorchLean's storage after the round holds `xs 1` there.

Round 202 (B301's vendor-level form; audit 200 M5's rest):

* `reg_s0_po` and `copy_blk_pos`: `reg_s0_stale` and `copy_blk_run` with their numberings
  extending program order and the runs' events equivalent to the program's positions, labels and
  program order preserved (`reg_s0_stale` and `copy_blk_run` are corollaries).
* `copy_vendor` (every `n ≤ m`, block `b` with `(b + 1) * n < 2 ^ 64`, TorchLean's inputs `xs` and
  starting storage `junk`, the initial memory `I` holding `xs` at the inputs and `junk`'s slots at
  the scratch bytes): `runBlock` of `copyB UInt8 n m` stores `out`, whose entry `i` is the index
  `outAddr n b i` with `xs (n - 1 - i)`; with barriers (`roL 1 n m I`), on every placed run whose
  candidate PTX95 allows at an option or is SC-consistent, the run terminates and the output store
  of every lane `i`, at the position `(i, 11)`, is reached and writes `xs (n - 1 - i)`, TorchLean's
  value; without them (`roL 0 n m I`, the same lanes with the barriers dropped, `ro0_drop`), at
  every lane `i` with `n - 1 - i ≠ i`, a terminating racy run that PTX95 allows at every option,
  HSA-consistent and SC-consistent, whose load at `(i, 2)` reads the scratch byte from no write
  and whose store at `(i, 3)`, depending on it, writes `junk`'s slot, not in `out` when that slot
  differs from `xs (n - 1 - i)`. Instances at `(n, m, b) = (2, 2, 0)` and `(4, 6, 3)`.
* `copy_vendor_hsa`: the positive part at `roL 2 n m I` (barriers with fences) on every
  terminating run the HSA model allows, the output store at `(i, 19)` (`ro2_pos`); instances at
  the same sizes.
* `staleW_sp`, `glo_obarW`, `glo_stale`, `GloDst`, `GloDone` and `copy_dst_glo`: `obar_staleW`,
  `out_stalePos`, `DstAll` and `DstDone` (`copy_dstE`, `copy_done1`) over the copy with
  group-local scratch `glO md n m I` (GPUCoreTest/RoundsMem.lean) at the run's own candidate,
  its labels with the group-local kinds, as `copy_out_glE` states `GloOwn`.

What is not modelled: the stores of `regP (sQ 0 P B) 1 I` store the register `1`, not TorchLean's
staged values (`copyW xs` stages `xs ℓ`, which no instruction of the class program loads first),
so the run's written bytes are not TorchLean's (B301: Frag moves bytes and has no arithmetic). The
control is at one size (`n = 2` lanes, every `m ≥ 2` slots), at the barrier-free program, a racy
program outside the HSA contract's domain; nothing is claimed of hardware.
-/

@[expose] public section

namespace GPUCore.Par.Rounds.FragTest

open GPUCore GPUCore.Frag GPUCore.Frag.Test GPUCore.Frag.AMDTest PTX

/-- **Without the barriers, a read of a round program's class program with register stores and an
initial memory reads from no write** (every round program `P` over `ℕ`, byte count `B` at which
`sQ 0 P B` is in bounds, initial memory `I`, round `r`, lane `i`, read `j` of the lane `i` in the
round `r` whose byte the lane `i` writes in no round up to `r`): `regP (sQ 0 P B) 1 I` has a
numbering `e` of its positions such that the read at `p` (the lane `i`'s position of that read)
reads its byte from no write (`Cand.ReadsInit`), both in `linSep _ e`, in `Frag.Cands` at
`ringL P.workers` and allowed by PTX95 at every option, and in the candidate of `e`, in
`Frag.Cands`, HSA-consistent and SC-consistent; `e` extends program order (`PosPo`), so the two
candidates' program order is the order of the positions in a lane (`lin_po`).
`s0_stale`'s proof at `regP`: the labels are `sQ 0 P B`'s at `regPos` (`posLabel_reg`), every
access weak (`s0_label`), and `lin_first`'s numbering puts `p` before every position of the other
lanes. -/
theorem reg_s0_po (P : Rounds ℕ) {B : ℕ} (hB : (sQ 0 P B).InBounds) (I : ℕ → UInt8) {r i j : ℕ}
    (hr : r < P.rounds) (hi : i < P.workers) (hj : j < (P.reads r i).length)
    (hown : ∀ r' ≤ r, (P.reads r i).getD j 0 ∉ P.writes r' i) :
    ∃ (N : ℕ) (e : InstrPos (regP (sQ 0 P B) 1 I) ≃ Fin N) (p : InstrPos (regP (sQ 0 P B) 1 I)),
      p.1 = (i, sst 0 P i r + ((P.writes r i).length + j)) ∧
      (∀ x y, PosPo _ x y → e x < e y) ∧
      Cands (regP (sQ 0 P B) 1 I) (ringL P.workers) (linSep _ e) ∧ (∀ o, (linSep _ e).Allowed o) ∧
      (linSep _ e).ReadsInit (e p) ((P.reads r i).getD j 0) ∧
      Cands (regP (sQ 0 P B) 1 I) (ringL P.workers) (linTr _ e).toCand ∧
      (linTr _ e).toCand.AMDConsistent ∧ (linTr _ e).toCand.SCConsistent ∧
      (linTr _ e).toCand.ReadsInit (e p) ((P.reads r i).getD j 0) := by
  have hP : (regP (sQ 0 P B) 1 I).Placed (ringL P.workers) :=
    placed_reg 1 I (v_placed 0 _ _ _ _ _ _ _ B)
  have hB' : (regP (sQ 0 P B) 1 I).InBounds := inb_reg 1 I hB
  have hL : ∀ x : InstrPos (regP (sQ 0 P B) 1 I),
      posLabel _ x = posLabel (sQ 0 P B) (regPos _ 1 I x) := posLabel_reg _ 1 I
  have hW : AllWeak (regP (sQ 0 P B) 1 I) := fun x => by
    rw [hL x]
    refine ⟨(s0_label P _).2, ?_⟩
    rcases (s0_label P (regPos _ 1 I x)).1 with ⟨h, -⟩ | h | h
    · exact .inr (.inl h)
    · exact .inl h
    · exact .inr (.inr h)
  have hlen : sst 0 P i r + ((P.writes r i).length + j) ≤ ((sQ 0 P B).instrs i).length := by
    have h1 := sst_lt P (a := i) (Nat.lt_add_one r)
    have h2 : sst 0 P i (r + 1) ≤ ((sQ 0 P B).instrs i).length := by
      rw [vlen hi]
      exact bl_le _ hr
    omega
  let p0 : InstrPos (sQ 0 P B) :=
    ⟨(i, sst 0 P i r + ((P.writes r i).length + j)), by rw [vthreads]; exact hi, hlen⟩
  have hget : ((sQ 0 P B).instrs p0.1.1)[p0.1.2]? =
      some (.ld 1 ((P.reads r i).getD j 0) 1 .weak .cta) := by
    have h := mblk_ld_at (md := 0) (z := 1) (p := (P.writes r i).length)
      (q := (P.reads r i).length) (a := fun j => (P.writes r i).getD j 0)
      (b := fun j => (P.reads r i).getD j 0) hj
    exact (vget (md := 0) (B := B) hi hr (by show _ < _ + _ + 2 * 0; omega)).trans h
  obtain ⟨hk, -, ha, hs⟩ := posLabel_ld hget
  let p : InstrPos (regP (sQ 0 P B) 1 I) := (regPos _ 1 I).symm p0
  have hp0 : posLabel _ p = posLabel (sQ 0 P B) p0 := hL p
  have hpr : (posLabel _ p).IsRead := by rw [hp0]; exact .inl hk
  have hpl : (posLabel _ p).Byte ((P.reads r i).getD j 0) := by
    rw [hp0]
    exact ⟨.inl (.inl hk), by rw [ha], by rw [ha, hs]; omega⟩
  obtain ⟨N, e, he, hfirst⟩ := lin_first _ p
  have hnw : ∀ x, PosPo _ x p → (posLabel _ x).IsWrite →
      ¬ (posLabel _ x).Byte ((P.reads r i).getD j 0) := fun x hx hxw hxb => by
    rw [hL x] at hxw hxb
    have hxi : (regPos _ 1 I x).1.1 = i := hx.1
    have hxl : (regPos _ 1 I x).1.2 < sst 0 P i r + ((P.writes r i).length + j) := hx.2
    rcases (s0_label P (regPos _ 1 I x)).1 with ⟨-, hs', r', o, -, ho, hxo, ha'⟩ | hk' | hk'
    · obtain ⟨-, h1, h2⟩ := hxb
      rw [ha'] at h1 h2
      rw [hs'] at h2
      rw [hxi] at ho hxo h1 h2
      have hrr : r' ≤ r := by
        by_contra hc
        have := sst_lt P (a := i) (show r < r' by omega)
        omega
      refine hown r' hrr ?_
      rw [show (P.reads r i).getD j 0 = (P.writes r' i).getD o 0 by omega,
        List.getD_eq_getElem?_getD, List.getElem?_eq_getElem ho, Option.getD_some]
      exact List.getElem_mem _
    · rcases hxw with w | w <;> rw [hk'] at w <;> cases w
    · rcases hxw with w | w <;> rw [hk'] at w <;> cases w
  obtain ⟨h1, h2⟩ := lin_readsInit e he hfirst hpr hpl hnw
  exact ⟨N, e, p, rfl, he, linSep_cands hP hB' e he, linSep_allowed hW e, h2,
    lin_cands hP hB' e he, weak_amd hW e, (PTX.Interleaving.scConsistent_iff (weak_valid hW e)).2
      ⟨fun _ _ h => h.1.2, fun _ _ h => h.1.2⟩, h1⟩

/-- **Without the barriers, a read of a round program's class program with register stores and an
initial memory reads from no write** (every round program `P` over `ℕ`, byte count `B` at which
`sQ 0 P B` is in bounds, initial memory `I`, round `r`, lane `i`, read `j` of the lane `i` in the
round `r` whose byte the lane `i` writes in no round up to `r`): `reg_s0_po` without its clause
that the numbering extends program order. -/
theorem reg_s0_stale (P : Rounds ℕ) {B : ℕ} (hB : (sQ 0 P B).InBounds) (I : ℕ → UInt8) {r i j : ℕ}
    (hr : r < P.rounds) (hi : i < P.workers) (hj : j < (P.reads r i).length)
    (hown : ∀ r' ≤ r, (P.reads r i).getD j 0 ∉ P.writes r' i) :
    ∃ (N : ℕ) (e : InstrPos (regP (sQ 0 P B) 1 I) ≃ Fin N) (p : InstrPos (regP (sQ 0 P B) 1 I)),
      p.1 = (i, sst 0 P i r + ((P.writes r i).length + j)) ∧
      Cands (regP (sQ 0 P B) 1 I) (ringL P.workers) (linSep _ e) ∧ (∀ o, (linSep _ e).Allowed o) ∧
      (linSep _ e).ReadsInit (e p) ((P.reads r i).getD j 0) ∧
      Cands (regP (sQ 0 P B) 1 I) (ringL P.workers) (linTr _ e).toCand ∧
      (linTr _ e).toCand.AMDConsistent ∧ (linTr _ e).toCand.SCConsistent ∧
      (linTr _ e).toCand.ReadsInit (e p) ((P.reads r i).getD j 0) := by
  obtain ⟨N, e, p, hp, -, h⟩ := reg_s0_po P hB I hr hi hj hown
  exact ⟨N, e, p, hp, h⟩

/-- **Two loads of the copy's class program at `n = 2` have one label**: the lane
`0` loads the byte `1` at its positions `(0, 1)` and `(0, 3)`, in the rounds `0` and `1`, and a
label (`posLabel`, `evLabel`) does not record the position in the lane, so a run's event labelled
as the position `(0, 1)` may be the load at `(0, 3)`. `copy_blk_pos` names the position. -/
example {m : ℕ} (xs : ℕ → UInt8) (I : ℕ → UInt8)
    (p q : InstrPos (regP (sQ 0 (blkR 2 2 m (copyW xs) (copyRd 2)) ([m].length * m)) 1 I))
    (hp : p.1 = (0, 1)) (hq : q.1 = (0, 3)) : posLabel _ p = posLabel _ q := by
  have h : ∀ r < 2,
      ((sQ 0 (blkR 2 2 m (copyW xs) (copyRd 2)) ([m].length * m)).instrs 0)[
        sst 0 (blkR 2 2 m (copyW xs) (copyRd 2)) 0 r + (1 + (wsync 0).length + 0)]? =
        some (.ld 1 (blkLoc m ((0 : ℕ), (2 - 1 - 0 : ℕ).toUInt64)) 1 .weak .cta) := fun r hr =>
    (vget (md := 0) (B := [m].length * m) (a := 0) Nat.two_pos hr
      (by show 1 + 0 + 0 < 1 + 1 + 2 * 0; norm_num)).trans
      (mblk_ld_at (md := 0) (z := 1) (p := 1) (q := 1) (d := 0) Nat.one_pos)
  obtain ⟨⟨a, j⟩, hpv⟩ := p
  obtain ⟨⟨a', j'⟩, hqv⟩ := q
  obtain ⟨rfl, rfl⟩ := Prod.mk.inj hp
  obtain ⟨rfl, rfl⟩ := Prod.mk.inj hq
  rw [posLabel_reg, posLabel_reg, posLabel_at (p := regPos _ 1 I ⟨(0, 1), hpv⟩) (h 0 Nat.two_pos),
    posLabel_at (p := regPos _ 1 I ⟨(0, 3), hqv⟩) (h 1 Nat.one_lt_two)]
  rfl

/-- **The copy's class program without its barriers, at runs of the vendors' executions, with the
positions of the runs' events** (every `m ≥ 2`, bytes `xs`, starting storage `junk`
and initial memory `I` whose byte `1` is `junk`'s slot `1`, `blkAt junk m 1`):
`regP (sQ 0 (blkR 2 2 m (copyW xs) (copyRd 2)) ([m].length * m)) 1 I`, the copy's class program at
`n = 2` with register stores and the initial memory `I`, has a run at `ringL 2` whose candidate
PTX95 allows at every option and a run whose own candidate is HSA-consistent, SC-consistent and
terminating, each with an equivalence `pos` of its events with
the program's positions that preserves the labels (`posLabel`) and makes program order the order
of the positions in a lane, and an event `r` at the position `(0, 1)` (the lane `0`'s load in the
round `0` of the slot `1`, byte `1`; the lane `0`'s load at `(0, 3)` has the same label) that reads
the byte `1` from no write and returns the initial byte `I 1`, which is `blkAt junk m 1`, while
TorchLean's storage after the round holds `xs 1` there. `pos` is `run_of_cands`' isomorphism
followed by the inverse of `reg_s0_po`'s numbering, which extends program order (`lin_po`).
One size of lanes, every number of slots; the stores' bytes are the register `1`, not TorchLean's
`xs`. -/
theorem copy_blk_pos {m : ℕ} (hm : 2 ≤ m) (xs : ℕ → UInt8)
    (junk : TorchLean.Kernel.Block.Shared UInt8) (I : ℕ → UInt8) (hI : I 1 = blkAt junk m 1) :
    (∃ (R : Run (regP (sQ 0 (blkR 2 2 m (copyW xs) (copyRd 2)) ([m].length * m)) 1 I) (ringL 2))
      (sc : R.1.E → R.1.E → Prop) (r : R.1.E)
      (pos : R.1.E ≃
        InstrPos (regP (sQ 0 (blkR 2 2 m (copyW xs) (copyRd 2)) ([m].length * m)) 1 I)),
      (∀ x, (R.cand sc).lab x = posLabel _ (pos x)) ∧
      (∀ x y, (R.cand sc).po x y ↔ (pos x).1.1 = (pos y).1.1 ∧ (pos x).1.2 < (pos y).1.2) ∧
      (pos r).1 = (0, 1) ∧ (∀ o, (R.cand sc).Allowed o) ∧
      (R.cand sc).ReadsInit r 1 ∧ replyByte R r 1 = blkAt junk m 1) ∧
    (∃ (R : Run (regP (sQ 0 (blkR 2 2 m (copyW xs) (copyRd 2)) ([m].length * m)) 1 I) (ringL 2))
      (sc : R.1.E → R.1.E → Prop) (r : R.1.E)
      (pos : R.1.E ≃
        InstrPos (regP (sQ 0 (blkR 2 2 m (copyW xs) (copyRd 2)) ([m].length * m)) 1 I)),
      (∀ x, (R.cand sc).lab x = posLabel _ (pos x)) ∧
      (∀ x y, (R.cand sc).po x y ↔ (pos x).1.1 = (pos y).1.1 ∧ (pos x).1.2 < (pos y).1.2) ∧
      (pos r).1 = (0, 1) ∧ (R.cand sc).AMDConsistent ∧
      (R.cand sc).SCConsistent ∧ Frag.Terminates (R.cand sc) ∧
      (R.cand sc).ReadsInit r 1 ∧ replyByte R r 1 = blkAt junk m 1) ∧
    blkAt (blkS 2 (copyW xs) junk 1) m 1 = xs 1 := by
  have hP := copy_blkOk (n := 2) hm (by norm_num) xs
  have hB := s_inb 0 _ (blkR_bounds hP)
  have hl1 : blkLoc m ((0 : ℕ), (1 : ℕ).toUInt64) = 1 := by
    show 0 * m + ((1 : ℕ).toUInt64).toNat = 1
    rw [TorchLean.Nat.toNat_toUInt64_of_lt (by norm_num), Nat.zero_mul]
  have hl0 : blkLoc m ((0 : ℕ), (0 : ℕ).toUInt64) = 0 := by
    show 0 * m + ((0 : ℕ).toUInt64).toNat = 0
    rw [TorchLean.Nat.toNat_toUInt64_of_lt (by norm_num), Nat.zero_mul]
  have hr1 : ((blkR 2 2 m (copyW xs) (copyRd 2)).reads 0 0).getD 0 0 = 1 := hl1
  obtain ⟨N, e, p, hp, he, hC1, hA1, hR1, hC2, hX2, hS2, hR2⟩ :=
    reg_s0_po (blkR 2 2 m (copyW xs) (copyRd 2)) hB I (r := 0) (i := 0) (j := 0) Nat.two_pos
      Nat.two_pos (by simp [blkR, copyRd]) fun r' hr' h => by
        obtain rfl : r' = 0 := by omega
        rw [hr1] at h
        change 1 ∈ [blkLoc m ((0 : ℕ), (0 : ℕ).toUInt64)] at h
        rw [List.mem_singleton, hl0] at h
        exact absurd h (by norm_num)
  rw [hr1] at hR1 hR2
  have hp' : p.1 = (0, 1) := by
    rw [hp]
    rfl
  have hk1 : blkKey m 1 = ((0 : ℕ), (1 : ℕ).toUInt64) := by
    have := blkKey_loc (E := m) (k := ((0 : ℕ), (1 : ℕ).toUInt64)) (by
      show ((1 : ℕ).toUInt64).toNat < m
      rw [TorchLean.Nat.toNat_toUInt64_of_lt (by norm_num)]
      omega)
    rwa [hl1] at this
  have hj : ∀ S : TorchLean.Kernel.Block.Shared UInt8, blkAt S m 1 = S 0 (1 : ℕ).toUInt64 :=
    fun S => by unfold blkAt; rw [hk1]
  obtain ⟨hP0, -, -, hS0⟩ := v_prog 0 (fun _ _ => 1) (blkR 2 2 m (copyW xs) (copyRd 2)).workers
    (blkR 2 2 m (copyW xs) (copyRd 2)).rounds
    (fun r i => ((blkR 2 2 m (copyW xs) (copyRd 2)).writes r i).length)
    (fun r i => ((blkR 2 2 m (copyW xs) (copyRd 2)).reads r i).length)
    (fun r i j => ((blkR 2 2 m (copyW xs) (copyRd 2)).writes r i).getD j 0)
    (fun r i j => ((blkR 2 2 m (copyW xs) (copyRd 2)).reads r i).getD j 0) ([m].length * m)
  have hW : AllWeak (regP (sQ 0 (blkR 2 2 m (copyW xs) (copyRd 2)) ([m].length * m)) 1 I) :=
    fun x => by
      rw [posLabel_reg _ 1 I x]
      refine ⟨(s0_label _ _).2, ?_⟩
      rcases (s0_label _ (regPos _ 1 I x)).1 with ⟨h, -⟩ | h | h
      · exact .inr (.inl h)
      · exact .inl h
      · exact .inr (.inr h)
  obtain ⟨R, sc, ⟨i1⟩⟩ := run_of_cands hC1
  obtain ⟨R', sc', ⟨i2⟩⟩ := run_of_cands hC2
  obtain ⟨g1, -, g3⟩ := iso_reply R sc i1 hR1
  obtain ⟨g1', -, g3'⟩ := iso_reply R' sc' i2 hR2
  have hPl : (regP (sQ 0 (blkR 2 2 m (copyW xs) (copyRd 2)) ([m].length * m)) 1 I).Placed
      (ringL 2) := placed_reg 1 I (v_placed 0 _ _ _ _ _ _ _ _)
  refine ⟨⟨R, sc, i1.e.symm (e p), i1.e.trans e.symm, fun x => (i1.lab x).symm,
      fun x y => (i1.po x y).symm.trans (lin_po hPl e he _ _),
      (congrArg Subtype.val ((congrArg e.symm (i1.e.apply_symm_apply (e p))).trans
        (e.symm_apply_apply p))).trans hp',
      fun o => (i1.allowed o).1 (hA1 o), g1, g3.trans hI⟩,
    ⟨R', sc', i2.e.symm (e p), i2.e.trans e.symm, fun x => (i2.lab x).symm,
      fun x y => (i2.po x y).symm.trans (lin_po hPl e he _ _),
      (congrArg Subtype.val ((congrArg e.symm (i2.e.apply_symm_apply (e p))).trans
        (e.symm_apply_apply p))).trans hp',
      i2.amdConsistent.1 hX2, (iso_sc i2).1 hS2,
      lin_terminates (paired_reg 1 I hP0) (sameBars_reg 1 I hS0) hC2 (weak_valid hW e) i2,
      g1', g3'.trans hI⟩, ?_⟩
  rw [hj]
  exact copy_blkS (n := 2) hm (by norm_num) xs junk 0 (i := 1) (by norm_num)


/-- **The copy's class program without its barriers, at runs of the vendors' executions** (shift
201, STATE Next 2: `copy_blk_frag` at the vendor level; every `m ≥ 2`, bytes `xs`, starting
storage `junk` and initial memory `I` whose byte `1` is `junk`'s slot `1`, `blkAt junk m 1`):
`regP (sQ 0 (blkR 2 2 m (copyW xs) (copyRd 2)) ([m].length * m)) 1 I`, the copy's class program at
`n = 2` with register stores and the initial memory `I`, has a run at `ringL 2` whose candidate
PTX95 allows at every option and a run whose own candidate is HSA-consistent, SC-consistent and
terminating, each with an event `r` labelled as the position `(0, 1)` (the lane `0`'s load in the
round `0` of the slot `1`, byte `1`) that reads the byte `1` from no write and returns the initial
byte `I 1`, which is `blkAt junk m 1`, while TorchLean's storage after the round holds `xs 1` there
(`copy_blk_pos`). One size
of lanes, every number of slots; the stores' bytes are the register `1`, not TorchLean's `xs`. -/
theorem copy_blk_run {m : ℕ} (hm : 2 ≤ m) (xs : ℕ → UInt8)
    (junk : TorchLean.Kernel.Block.Shared UInt8) (I : ℕ → UInt8) (hI : I 1 = blkAt junk m 1) :
    (∃ (R : Run (regP (sQ 0 (blkR 2 2 m (copyW xs) (copyRd 2)) ([m].length * m)) 1 I) (ringL 2))
      (sc : R.1.E → R.1.E → Prop) (r : R.1.E)
      (p : InstrPos (regP (sQ 0 (blkR 2 2 m (copyW xs) (copyRd 2)) ([m].length * m)) 1 I)),
      p.1 = (0, 1) ∧ (R.cand sc).lab r = posLabel _ p ∧ (∀ o, (R.cand sc).Allowed o) ∧
      (R.cand sc).ReadsInit r 1 ∧ replyByte R r 1 = blkAt junk m 1) ∧
    (∃ (R : Run (regP (sQ 0 (blkR 2 2 m (copyW xs) (copyRd 2)) ([m].length * m)) 1 I) (ringL 2))
      (sc : R.1.E → R.1.E → Prop) (r : R.1.E)
      (p : InstrPos (regP (sQ 0 (blkR 2 2 m (copyW xs) (copyRd 2)) ([m].length * m)) 1 I)),
      p.1 = (0, 1) ∧ (R.cand sc).lab r = posLabel _ p ∧ (R.cand sc).AMDConsistent ∧
      (R.cand sc).SCConsistent ∧ Frag.Terminates (R.cand sc) ∧
      (R.cand sc).ReadsInit r 1 ∧ replyByte R r 1 = blkAt junk m 1) ∧
    blkAt (blkS 2 (copyW xs) junk 1) m 1 = xs 1 := by
  obtain ⟨⟨R, sc, r, pos, hl, -, hp, h1⟩, ⟨R', sc', r', pos', hl', -, hp', h2⟩, h3⟩ :=
    copy_blk_pos hm xs junk I hI
  exact ⟨⟨R, sc, r, pos r, hp, hl r, h1⟩, ⟨R', sc', r', pos' r', hp', hl' r', h2⟩, h3⟩

/-- **The copy with its output stores at runs of the vendors' executions, against TorchLean's
values** (STATE Next 2; every `n`, `m ≥ n`, block `b` with `(b + 1) * n < 2 ^ 64`,
arithmetic `A` and reader `read` over bytes whose input `0` at the block's thread index of the
lane `ℓ < n` is `xs ℓ`, starting storage `junk`, initial memory `I` holding `xs ℓ` at each input
byte `ℓ < n` and TorchLean's starting slot `k` of `junk`, `blkAt junk m k`, at each scratch byte
`n + k`, `k < n`, and output `out` that `runBlock` of `copyB UInt8 n m` stores):

* TorchLean's entry `i` is the index `outAddr n b i` (`b * n + i`) with `xs (n - 1 - i)`.
* With the barriers: at every launch `L` at which `roL 1 n m I` is placed, on every run `R` whose
  candidate PTX95 allows at some option or that is SC-consistent, the candidate terminates
  (`ro1_terminates`), and there is an equivalence `pos` of the run's events with the program's
  positions that preserves the labels and makes program order the order of the positions in a
  lane (`ro1_pos`), at which, for every lane `i`, the event `w` at the position `(i, 11)`, the
  lane's output store, writes the byte `i`, is reached (`Replay.Reached`), and writes
  `xs (n - 1 - i)`, TorchLean's byte at the entry `i` (`ro_val`, `copy_all`).
* Without the barriers (`roL 0 n m I`, whose lanes are those of `roL 1 n m I` without its
  barriers, `ro0_drop`): for every lane `i` other than its own mirror, a run at `ringL n` whose
  candidate PTX95 allows at every option and that is HSA-consistent, SC-consistent, terminating and
  racy, with such an equivalence `pos`, at which the event `r` at `(i, 2)`, the lane's last load,
  reads its scratch byte from no write, and the event `w` at `(i, 3)`, the lane's output store,
  depends on `r` and writes TorchLean's starting slot `blkAt junk m (n - 1 - i)`; where that
  slot is not `xs (n - 1 - i)`, the byte `w` writes is not TorchLean's and the pair of the
  index `outAddr n b i` and that byte is not in `out` (`out_stalePos`).

A racy candidate is outside the HSA contract's domain; nothing is claimed of hardware. The
program is the register copy `roL`, not the class program `blkR` of `copy_blk_pos`, whose stores
store a register no load of TorchLean's staged values fills (B301). -/
theorem copy_vendor (A : TorchLean.Kernel.Arithmetic UInt8)
    (read : TorchLean.Kernel.Reader UInt8) {n m b : ℕ} (hm : n ≤ m) (h64 : (b + 1) * n < 2 ^ 64)
    (xs : ℕ → UInt8) (hx : ∀ ℓ < n, read 0 (TorchLean.Kernel.Block.thread n b ℓ) = .ok (xs ℓ))
    (junk : TorchLean.Kernel.Block.Shared UInt8) {I : ℕ → UInt8} (hI : ∀ ℓ < n, I ℓ = xs ℓ)
    (hJ : ∀ k < n, I (n + k) = blkAt junk m k) {out : List (UInt64 × UInt8)}
    (ho : (copyB UInt8 n m).runBlock A read b junk = pure out) :
    (∀ i : Fin n, out[(i : ℕ)]? = some (outAddr n b i, xs (n - 1 - i))) ∧
    (∀ {L : Launch}, (roL 1 n m I).Placed L → ∀ (R : Run (roL 1 n m I) L)
      (sc : R.1.E → R.1.E → Prop), ((∃ o, (R.cand sc).Allowed o) ∨ (R.cand sc).SCConsistent) →
      Frag.Terminates (R.cand sc) ∧ ∃ pos : R.1.E ≃ InstrPos (roL 1 n m I),
        (∀ x, (R.cand sc).lab x = posLabel _ (pos x)) ∧
        (∀ x y, (R.cand sc).po x y ↔ (pos x).1.1 = (pos y).1.1 ∧ (pos x).1.2 < (pos y).1.2) ∧
        ∀ i : Fin n, ∃ w : R.1.E, (pos w).1 = ((i : ℕ), 11) ∧ ((R.cand sc).lab w).IsWrite ∧
          ((R.cand sc).lab w).Byte i ∧ Replay.Reached (R.cand sc).PreservedRfBar w ∧
          writeByte R w i = xs (n - 1 - i) ∧
          out[(i : ℕ)]? = some (outAddr n b i, writeByte R w i)) ∧
    (∀ a < n, (roL 0 n m I).instrs a = (dropBars (roL 1 n m I)).instrs a) ∧
    ∀ i : Fin n, n - 1 - i ≠ i →
      ∃ (R : Run (roL 0 n m I) (ringL n)) (sc : R.1.E → R.1.E → Prop) (r w : R.1.E)
        (pos : R.1.E ≃ InstrPos (roL 0 n m I)),
        (∀ x, (R.cand sc).lab x = posLabel _ (pos x)) ∧
        (∀ x y, (R.cand sc).po x y ↔ (pos x).1.1 = (pos y).1.1 ∧ (pos x).1.2 < (pos y).1.2) ∧
        (pos r).1 = ((i : ℕ), 2) ∧ (pos w).1 = ((i : ℕ), 3) ∧
        (∀ o, (R.cand sc).Allowed o) ∧ (R.cand sc).AMDConsistent ∧ (R.cand sc).SCConsistent ∧
        Frag.Terminates (R.cand sc) ∧ (R.cand sc).HsaRace ∧
        (R.cand sc).ReadsInit r (n + (n - 1 - i)) ∧ dataDep (roL 0 n m I) R.1.ev R.1.po r w ∧
        writeByte R w i = blkAt junk m (n - 1 - i) ∧
        (blkAt junk m (n - 1 - i) ≠ xs (n - 1 - i) →
          writeByte R w i ≠ xs (n - 1 - i) ∧ (outAddr n b i, writeByte R w i) ∉ out) := by
  have hrb := (copy_all A read (m := m) h64 xs hx junk).1
  rw [ite_eq_left hm] at hrb
  have hout : out = (List.range n).map
      fun ℓ => (TorchLean.Kernel.Block.thread n b ℓ, xs (n - 1 - ℓ)) := by
    rw [← copy_pure_inj (hrb.symm.trans ho)]
    exact copy_flatten _ _
  have hent : ∀ i : Fin n, out[(i : ℕ)]? = some (outAddr n b i, xs (n - 1 - i)) := fun i => by
    rw [hout, List.getElem?_map, List.getElem?_range i.2]
    rfl
  refine ⟨hent, fun hL R sc hX => ?_, fun a ha => ro0_drop ha, fun i hi => ?_⟩
  · obtain ⟨pos, hlab, hpo, hpos, hE, -, hv⟩ := ro1_pos hL R sc hX
    have hT := ro1_terminates (cands_of_run hL R sc)
    refine ⟨hT, pos, hlab, hpo, fun i => ?_⟩
    have hwr := (hE.wr (roF pos (roSt n i)) i).2 ⟨roSt n i, rfl, by rw [wloc_vwrE]; simp⟩
    have hw : writeByte R (roF pos (roSt n i)) i = xs (n - 1 - i) :=
      (hv i).2.2.2.2.trans (hI _ (by have := i.2; omega))
    refine ⟨roF pos (roSt n i), ?_, hwr.1, hwr.2, hT _, hw, by rw [hw]; exact hent i⟩
    rw [hpos]
    exact (ro_pos 1 n m i).2.2.2
  · obtain ⟨R, sc, r, w, pos, X, -, -, hS, hA, hX, hT, hR, hl, hp, hpr, hpw, h⟩ :=
      out_stalePos A read hm h64 xs hx junk hI i hi out ho
    obtain ⟨-, hri, hd, hwb, -⟩ := h
    have hj : I (n + (n - 1 - i)) = blkAt junk m (n - 1 - i) := hJ _ (by have := i.2; omega)
    have hw : writeByte R w i = blkAt junk m (n - 1 - i) := hwb.trans hj
    refine ⟨R, sc, r, w, pos, hl, hp, hpr, hpw, hA, hX, hS, hT, hR, hri, hd, hw, fun hne => ?_⟩
    have hne' : writeByte R w i ≠ xs (n - 1 - i) := by rw [hw]; exact hne
    refine ⟨hne', fun hmem => ?_⟩
    rw [hout, List.mem_map] at hmem
    obtain ⟨ℓ, hℓ, he⟩ := hmem
    have h1 : ℓ = i := outAddr_inj (List.mem_range.1 hℓ) i.2 h64 (congrArg Prod.fst he)
    subst h1
    exact hne' (congrArg Prod.snd he).symm

/-- **`copy_vendor` at two sizes** (every arithmetic over bytes; the reader
`regRead`, the inputs the thread indices as bytes, the starting storage `200` at every slot and the
initial memory of the inputs at the input bytes and `200` elsewhere): at `n = 2`, `m = 2`, block `0`
and at `n = 4`, `m = 6`, block `3`, TorchLean stores an output; every run of `roL 1` that PTX95
allows at some option or that is SC-consistent terminates and has an equivalence `pos` of its events
with the program's positions that preserves the labels and program order, at which each lane `i`'s
event at `(i, 11)` is a store to the byte `i`, is reached and writes TorchLean's byte, the entry `i`
of the output with the index `outAddr n b i`; and the run without barriers, with such an `pos`, has
the lane `0`'s load at `(0, 2)` read its scratch byte from no write, and its output store at
`(0, 3)`, a store to the byte `0` that depends on that load, write `200`, which is not TorchLean's
byte, so the pair is not in the output. -/
example (A : TorchLean.Kernel.Arithmetic UInt8) :
    (∃ out, (copyB UInt8 2 2).runBlock A regRead 0 (fun _ _ => 200) = pure out) ∧
    (∃ out, (copyB UInt8 4 6).runBlock A regRead 3 (fun _ _ => 200) = pure out) ∧
    ∀ (n m b : ℕ), (n, m, b) = (2, 2, 0) ∨ (n, m, b) = (4, 6, 3) →
      ∀ out, (copyB UInt8 n m).runBlock A regRead b (fun _ _ => 200) = pure out →
      let I : ℕ → UInt8 := fun ℓ =>
        if ℓ < n then (TorchLean.Kernel.Block.thread n b ℓ).toUInt8 else 200
      (∀ {L : Launch}, (roL 1 n m I).Placed L → ∀ (R : Run (roL 1 n m I) L)
        (sc : R.1.E → R.1.E → Prop), ((∃ o, (R.cand sc).Allowed o) ∨ (R.cand sc).SCConsistent) →
        Frag.Terminates (R.cand sc) ∧ ∃ pos : R.1.E ≃ InstrPos (roL 1 n m I),
          (∀ x, (R.cand sc).lab x = posLabel _ (pos x)) ∧
          (∀ x y, (R.cand sc).po x y ↔ (pos x).1.1 = (pos y).1.1 ∧ (pos x).1.2 < (pos y).1.2) ∧
          ∀ i : Fin n, ∃ w : R.1.E, (pos w).1 = ((i : ℕ), 11) ∧ ((R.cand sc).lab w).IsWrite ∧
            ((R.cand sc).lab w).Byte i ∧ Replay.Reached (R.cand sc).PreservedRfBar w ∧
            writeByte R w i = I (n - 1 - i) ∧
            out[(i : ℕ)]? = some (outAddr n b i, writeByte R w i)) ∧
      ∃ (R : Run (roL 0 n m I) (ringL n)) (sc : R.1.E → R.1.E → Prop) (r w : R.1.E)
        (pos : R.1.E ≃ InstrPos (roL 0 n m I)),
        (∀ x, (R.cand sc).lab x = posLabel _ (pos x)) ∧
        (∀ x y, (R.cand sc).po x y ↔ (pos x).1.1 = (pos y).1.1 ∧ (pos x).1.2 < (pos y).1.2) ∧
        (pos r).1 = (0, 2) ∧ (pos w).1 = (0, 3) ∧ ((R.cand sc).lab w).IsWrite ∧
        ((R.cand sc).lab w).Byte 0 ∧ (∀ o, (R.cand sc).Allowed o) ∧ (R.cand sc).AMDConsistent ∧
        (R.cand sc).SCConsistent ∧ Frag.Terminates (R.cand sc) ∧ (R.cand sc).HsaRace ∧
        (R.cand sc).ReadsInit r (n + (n - 1)) ∧ dataDep (roL 0 n m I) R.1.ev R.1.po r w ∧
        writeByte R w 0 = 200 ∧ writeByte R w 0 ≠ I (n - 1) ∧
        (outAddr n b 0, writeByte R w 0) ∉ out := by
  have hex : ∀ {n m b : ℕ}, n ≤ m → (b + 1) * n < 2 ^ 64 →
      ∃ out, (copyB UInt8 n m).runBlock A regRead b (fun _ _ => 200) = pure out :=
      fun {n m b} hm h64 => by
    have hrb := (copy_all A regRead (m := m) h64
      (fun ℓ => (TorchLean.Kernel.Block.thread _ _ ℓ).toUInt8) (fun _ _ => rfl)
      (fun _ _ => (200 : UInt8))).1
    rw [ite_eq_left hm] at hrb
    exact ⟨_, hrb⟩
  refine ⟨hex le_rfl (by norm_num), hex (by norm_num) (by norm_num), ?_⟩
  intro n m b hs out ho I
  have hm : n ≤ m := by rcases hs with h | h <;> cases h <;> norm_num
  have h64 : (b + 1) * n < 2 ^ 64 := by rcases hs with h | h <;> cases h <;> norm_num
  have hn : 2 ≤ n := by rcases hs with h | h <;> cases h <;> norm_num
  have hb : b * n + n < 200 := by rcases hs with h | h <;> cases h <;> norm_num
  obtain ⟨-, hpos, -, hneg⟩ := copy_vendor A regRead hm h64
    (fun ℓ => (TorchLean.Kernel.Block.thread n b ℓ).toUInt8) (fun _ _ => rfl) (fun _ _ => 200)
    (I := I) (fun ℓ hℓ => ite_eq_left hℓ) (fun k _ => ite_eq_right (by omega)) ho
  refine ⟨fun hL R sc hX => ?_, ?_⟩
  · obtain ⟨hT, pos, hl, hp, h⟩ := hpos hL R sc hX
    refine ⟨hT, pos, hl, hp, fun i => ?_⟩
    obtain ⟨w, hw, hW, hB, hR, hb', ho'⟩ := h i
    exact ⟨w, hw, hW, hB, hR, hb'.trans (ite_eq_left (by have := i.2; omega)).symm, ho'⟩
  · have h0 : 0 < n := by omega
    obtain ⟨R, sc, r, w, pos, hl, hp, hpr, hpw, hA, hX, hS, hT, hR, hri, hd, hw, hne⟩ :=
      hneg ⟨0, h0⟩ (by show n - 1 - 0 ≠ 0; omega)
    have hd' : blkAt (fun _ _ => (200 : UInt8)) m (n - 1 - 0) ≠
        (TorchLean.Kernel.Block.thread n b (n - 1 - 0)).toUInt8 := by
      rcases hs with h | h <;> cases h <;> decide
    obtain ⟨h1, h2⟩ := hne hd'
    obtain ⟨hk, -, ha, hz⟩ := posLabel_st (ro0_at ⟨0, h0⟩ hpr hpw).2
    rw [← hl w] at hk ha hz
    have hW : ((R.cand sc).lab w).IsWrite := .inl hk
    refine ⟨R, sc, r, w, pos, hl, hp, hpr, hpw, hW, ⟨.inr hW, by rw [ha], by rw [ha, hz]; simp⟩,
      hA, hX, hS, hT, hR, hri, hd, hw, ?_, h2⟩
    have hI0 : I (n - 1) = (TorchLean.Kernel.Block.thread n b (n - 1)).toUInt8 :=
      ite_eq_left (by omega)
    rw [hI0]
    exact h1

/-- **`copy_vendor`'s positive part under the HSA model** (`copy_vendor`'s premises
but the scratch bytes' `hJ`): with the barriers and the fences around them (`roL 2 n m I`), at
every launch `L` at which it is placed, on every run `R` whose candidate the HSA model allows and
TERMINATES (no theorem gives termination at `roL 2`), there is an equivalence `pos` of the run's
events with the program's positions that preserves the labels and makes program order the order
of the positions in a lane (`ro2_pos`), at which, for every lane `i`, the event `w` at the
position `(i, 19)`, the lane's output store, writes the byte `i`, is reached, and writes
`xs (n - 1 - i)`, the byte of TorchLean's entry `i`, whose index is `outAddr n b i`. -/
theorem copy_vendor_hsa (A : TorchLean.Kernel.Arithmetic UInt8)
    (read : TorchLean.Kernel.Reader UInt8) {n m b : ℕ} (hm : n ≤ m) (h64 : (b + 1) * n < 2 ^ 64)
    (xs : ℕ → UInt8) (hx : ∀ ℓ < n, read 0 (TorchLean.Kernel.Block.thread n b ℓ) = .ok (xs ℓ))
    (junk : TorchLean.Kernel.Block.Shared UInt8) {I : ℕ → UInt8} (hI : ∀ ℓ < n, I ℓ = xs ℓ)
    {out : List (UInt64 × UInt8)} (ho : (copyB UInt8 n m).runBlock A read b junk = pure out)
    {L : Launch} (hL : (roL 2 n m I).Placed L) (R : Run (roL 2 n m I) L)
    (sc : R.1.E → R.1.E → Prop) (hX : (R.cand sc).AMDConsistent)
    (hT : Frag.Terminates (R.cand sc)) :
    ∃ pos : R.1.E ≃ InstrPos (roL 2 n m I), (∀ x, (R.cand sc).lab x = posLabel _ (pos x)) ∧
      (∀ x y, (R.cand sc).po x y ↔ (pos x).1.1 = (pos y).1.1 ∧ (pos x).1.2 < (pos y).1.2) ∧
      ∀ i : Fin n, ∃ w : R.1.E, (pos w).1 = ((i : ℕ), 19) ∧ ((R.cand sc).lab w).IsWrite ∧
        ((R.cand sc).lab w).Byte i ∧ Replay.Reached (R.cand sc).PreservedRfBar w ∧
        writeByte R w i = xs (n - 1 - i) ∧
        out[(i : ℕ)]? = some (outAddr n b i, writeByte R w i) := by
  have hrb := (copy_all A read (m := m) h64 xs hx junk).1
  rw [ite_eq_left hm] at hrb
  have hout : out = (List.range n).map
      fun ℓ => (TorchLean.Kernel.Block.thread n b ℓ, xs (n - 1 - ℓ)) := by
    rw [← copy_pure_inj (hrb.symm.trans ho)]
    exact copy_flatten _ _
  obtain ⟨pos, hlab, hpo, hpos, hE, -, hv⟩ := ro2_pos hL R sc hX
  refine ⟨pos, hlab, hpo, fun i => ?_⟩
  have hwr := (hE.wr (roF pos (roSt n i)) i).2 ⟨roSt n i, rfl, by rw [wloc_vwrE]; simp⟩
  have hw : writeByte R (roF pos (roSt n i)) i = xs (n - 1 - i) :=
    (hv i).2.2.2.2.trans (hI _ (by have := i.2; omega))
  refine ⟨roF pos (roSt n i), ?_, hwr.1, hwr.2, hT _, hw, ?_⟩
  · rw [hpos]
    exact (ro_pos 2 n m i).2.2.2
  · rw [hw, hout, List.getElem?_map, List.getElem?_range i.2]
    rfl

/-- **`copy_vendor_hsa` at two sizes** (as `copy_vendor`'s instances): at `n = 2`,
`m = 2`, block `0` and at `n = 4`, `m = 6`, block `3`, every terminating run of `roL 2` the HSA
model allows has an equivalence `pos` of its events with the program's positions that preserves
the labels and program order, at which each lane `i`'s event at `(i, 19)` is a store to the byte
`i`, is reached and writes TorchLean's byte, the entry `i` of the output with the index
`outAddr n b i`. -/
example (A : TorchLean.Kernel.Arithmetic UInt8) :
    ∀ (n m b : ℕ), (n, m, b) = (2, 2, 0) ∨ (n, m, b) = (4, 6, 3) →
      ∀ out, (copyB UInt8 n m).runBlock A regRead b (fun _ _ => 200) = pure out →
      let I : ℕ → UInt8 := fun ℓ =>
        if ℓ < n then (TorchLean.Kernel.Block.thread n b ℓ).toUInt8 else 200
      ∀ {L : Launch}, (roL 2 n m I).Placed L → ∀ (R : Run (roL 2 n m I) L)
        (sc : R.1.E → R.1.E → Prop), (R.cand sc).AMDConsistent → Frag.Terminates (R.cand sc) →
        ∃ pos : R.1.E ≃ InstrPos (roL 2 n m I), (∀ x, (R.cand sc).lab x = posLabel _ (pos x)) ∧
          (∀ x y, (R.cand sc).po x y ↔ (pos x).1.1 = (pos y).1.1 ∧ (pos x).1.2 < (pos y).1.2) ∧
          ∀ i : Fin n, ∃ w : R.1.E, (pos w).1 = ((i : ℕ), 19) ∧ ((R.cand sc).lab w).IsWrite ∧
            ((R.cand sc).lab w).Byte i ∧ Replay.Reached (R.cand sc).PreservedRfBar w ∧
            writeByte R w i = I (n - 1 - i) ∧
            out[(i : ℕ)]? = some (outAddr n b i, writeByte R w i) := by
  intro n m b hs out ho I L hL R sc hX hT
  have hm : n ≤ m := by rcases hs with h | h <;> cases h <;> norm_num
  have h64 : (b + 1) * n < 2 ^ 64 := by rcases hs with h | h <;> cases h <;> norm_num
  obtain ⟨pos, hl, hp, h⟩ := copy_vendor_hsa A regRead hm h64
    (fun ℓ => (TorchLean.Kernel.Block.thread n b ℓ).toUInt8) (fun _ _ => rfl) (fun _ _ => 200)
    (I := I) (fun ℓ hℓ => ite_eq_left hℓ) ho hL R sc hX hT
  refine ⟨pos, hl, hp, fun i => ?_⟩
  obtain ⟨w, hw, hW, hB, hR, hb', ho'⟩ := h i
  exact ⟨w, hw, hW, hB, hR, hb'.trans (ite_eq_left (by have := i.2; omega)).symm, ho'⟩

/-! ## The completed output stores and the controls over the copy with group-local scratch

audit 200 M5's rest: `copy_dst`, `DstDone` and the controls `out_stalePos` and `obar_staleW`
over GPUCoreTest/RoundsMem.lean's `glO md n m I`, at the run's own candidate (its labels with
the group-local kinds), as `copy_out_glE` states `GloOwn`. -/

/-- **A stale witness carries to the program with other kinds** (every program `P`
all of whose bytes are device memory, kinds `s`, launch, run `R`, Fence-SC order `sc`, event `r`,
equivalence `pos`, position `q` and byte `ℓ`): a `StaleWit` of `R` is one of `runSp s R`, the run
read with the kinds `s`, at its own candidate, with the same positions (`lab_sp`, `dev_runs`,
`terminates_dev`, `hsaRace_dev`, `readsInit_dev`). -/
theorem staleW_sp {P : Litmus} (s : ℕ → MemKind) (hP : ∀ ℓ, P.space ℓ = .device) {L : Launch}
    {R : Run P L} {sc : R.1.E → R.1.E → Prop} {r : R.1.E} {pos : R.1.E ≃ InstrPos P}
    {q : ℕ × ℕ} {ℓ : ℕ} (h : StaleWit R sc r pos q ℓ) : StaleWit (runSp s R) sc r pos q ℓ := by
  obtain ⟨hl, hpo, hq, hA, hT, hR, hI, hy, hS, hO⟩ := h
  have hD := dev_runs s hP (runSp s R) sc
  exact ⟨lab_sp s R sc pos hl, hpo, hq, hD.2.1.1 hA, (terminates_dev s hP (runSp s R) sc).1 hT,
    (hsaRace_dev s hP (runSp s R) sc).1 hR, (readsInit_dev s hP (runSp s R) sc r ℓ).1 hI,
    (hD.2.2.2.1 r ℓ).symm.trans hy, fun h => hS (hD.2.2.1.2 h),
    fun o h => hO o ((hD.1 o).2 h)⟩

/-- **`obar_stale`'s witness with group-local scratch** (every `n ≥ 2`, `m ≥ n` and
`I`): a run of `glO 1 n m I` at `ringL n` with a `StaleWit` at the position `(0, 8)` and the byte
`n + (n - 1)` at its own candidate (`obar_staleW`, `staleW_sp`): its labels those of
`glO 1 n m I`'s positions, HSA-consistent, terminating and racy, the mirrored load of the lane `0`
reading from no write, not SC-consistent and allowed by PTX95 at no option; the stale load's
label is of group-local memory. -/
theorem glo_obarW {n m : ℕ} (hn : 2 ≤ n) (hm : n ≤ m) (I : ℕ → UInt8) :
    ∃ (R : Run (glO 1 n m I) (ringL n)) (sc : R.1.E → R.1.E → Prop) (r : R.1.E)
      (pos : R.1.E ≃ InstrPos (glO 1 n m I)), StaleWit R sc r pos (0, 8) (n + (n - 1)) ∧
      (posLabel (glO 1 n m I) (pos r)).mem = .groupLocal := by
  obtain ⟨R, sc, r, pos, h⟩ := obar_staleW hn hm I
  refine ⟨runSp (glSpace n m) R, sc, r, pos, staleW_sp (glSpace n m) (fun _ => rfl) h, ?_⟩
  obtain ⟨-, -, hp, -⟩ := id h
  have hg : ((glO 1 n m I).instrs (pos r).1.1)[(pos r).1.2]? =
      some (.ld 1 (n + (n - 1)) 1 .weak .cta) := by
    rw [hp]
    show ((roL 1 n m I).instrs 0)[8]? = _
    rw [ro1_instrs (by omega)]
    rfl
  exact (posLabel_ldMem hg).trans (ite_eq_left ⟨by omega, by omega⟩)

/-- **`out_stalePos` with group-local scratch** (`out_stalePos`'s premises): a run
of `glO 0 n m I` at `ringL n` (`runSp` of `out_stalePos`'s run) whose own candidate PTX95 allows
at every option and that is HSA-consistent, SC-consistent, terminating and racy, with an
equivalence `pos` of its events with the positions of `glO 0 n m I` that preserves its labels
(`lab_sp`) and makes program order the order of the positions in a lane, at which the event `r`
at `(i, 2)`, the lane's last load, a load of group-local memory, reads its scratch byte from no
write, and the event `w` at `(i, 3)`, the lane's output store, a store of device memory, depends
on `r` and writes the initial scratch byte `I (n + (n - 1 - i))`; where that byte is not
`I (n - 1 - i)`, the pair of the index `outAddr n b i` and the byte `w` writes is not in `out`. -/
theorem glo_stale (A : TorchLean.Kernel.Arithmetic UInt8)
    (read : TorchLean.Kernel.Reader UInt8) {n m b : ℕ} (hm : n ≤ m) (h64 : (b + 1) * n < 2 ^ 64)
    (xs : ℕ → UInt8) (hx : ∀ ℓ < n, read 0 (TorchLean.Kernel.Block.thread n b ℓ) = .ok (xs ℓ))
    (junk : TorchLean.Kernel.Block.Shared UInt8) {I : ℕ → UInt8} (hI : ∀ ℓ < n, I ℓ = xs ℓ)
    (i : Fin n) (hi : n - 1 - i ≠ i) :
    ∀ out, (copyB UInt8 n m).runBlock A read b junk = pure out →
      ∃ (R : Run (glO 0 n m I) (ringL n)) (sc : R.1.E → R.1.E → Prop) (r w : R.1.E)
        (pos : R.1.E ≃ InstrPos (glO 0 n m I)),
        (∀ o, (R.cand sc).Allowed o) ∧ (R.cand sc).AMDConsistent ∧ (R.cand sc).SCConsistent ∧
        Frag.Terminates (R.cand sc) ∧ (R.cand sc).HsaRace ∧
        (∀ x, (R.cand sc).lab x = posLabel _ (pos x)) ∧
        (∀ x y, (R.cand sc).po x y ↔ (pos x).1.1 = (pos y).1.1 ∧ (pos x).1.2 < (pos y).1.2) ∧
        (pos r).1 = ((i : ℕ), 2) ∧ (pos w).1 = ((i : ℕ), 3) ∧
        (posLabel (glO 0 n m I) (pos r)).mem = .groupLocal ∧
        (posLabel (glO 0 n m I) (pos w)).mem = .device ∧
        (R.cand sc).ReadsInit r (n + (n - 1 - i)) ∧ dataDep (glO 0 n m I) R.1.ev R.1.po r w ∧
        writeByte R w i = I (n + (n - 1 - i)) ∧
        (I (n + (n - 1 - i)) ≠ I (n - 1 - i) → (outAddr n b i, writeByte R w i) ∉ out) := by
  intro out ho
  obtain ⟨R, sc, r, w, pos, -, -, -, hS, hA, hX, hT, hR, hl, hpo, hpr, hpw, h⟩ :=
    out_stalePos A read hm h64 xs hx junk hI i hi out ho
  obtain ⟨-, hri, hd, hwb, hno⟩ := h
  have hD := dev_runs (P := roL 0 n m I) (glSpace n m) (fun _ => rfl) (runSp (glSpace n m) R) sc
  have hin : (i : ℕ) < n := i.2
  have hgr : ((glO 0 n m I).instrs (pos r).1.1)[(pos r).1.2]? =
      some (.ld 1 (n + (n - 1 - i)) 1 .weak .cta) := by
    rw [hpr]
    show ((roL 0 n m I).instrs i)[2]? = _
    rw [ro0_instrs hin]
    rfl
  have hgw : ((glO 0 n m I).instrs (pos w).1.1)[(pos w).1.2]? =
      some (.st i 1 (.reg 1) .weak .cta) := by
    rw [hpw]
    show ((roL 0 n m I).instrs i)[3]? = _
    rw [ro0_instrs hin]
    rfl
  refine ⟨runSp (glSpace n m) R, sc, r, w, pos, fun o => (hD.1 o).1 (hA o), hD.2.1.1 hX,
    hD.2.2.1.1 hS,
    (terminates_dev (P := roL 0 n m I) (glSpace n m) (fun _ => rfl) (runSp (glSpace n m) R)
      sc).1 hT,
    (hsaRace_dev (P := roL 0 n m I) (glSpace n m) (fun _ => rfl) (runSp (glSpace n m) R) sc).1 hR,
    lab_sp (glSpace n m) R sc pos hl, hpo, hpr, hpw, ?_, ?_,
    (readsInit_dev (P := roL 0 n m I) (glSpace n m) (fun _ => rfl) (runSp (glSpace n m) R) sc r
      _).1 hri, hd, hwb,
    hno⟩
  · exact (posLabel_ldMem hgr).trans (ite_eq_left ⟨by omega, by omega⟩)
  · exact (posLabel_stMem hgw).trans (ite_eq_right (by omega))

/-- **The output stores of the copy with group-local scratch at TorchLean's destinations**
(`n` lanes, `m` slots, block `b`, arithmetic `A` and reader `read` over bytes,
storage `junk`, initial memory `I`): `DstAll` over `glO`: whenever `runBlock` of `copyB UInt8 n m`
stores `out`, at every launch `L`, on every run `R` of `glO 1 n m I` at `L`, where it is placed,
whose own candidate PTX95 allows at an option or is SC-consistent, and on every run of
`glO 2 n m I` at `L`, where it is placed, whose own candidate the HSA model allows, an embedding
`f` of `roR n` into the run's own candidate (`CandEmbeds`) at which `OutVal (gloDev R) f` and
`OutDst b (gloDev R) sc f out` hold (`gloDev R`: `R`'s events and relations, its labels with
device kinds). -/
def GloDst (n m b : ℕ) (A : TorchLean.Kernel.Arithmetic UInt8)
    (read : TorchLean.Kernel.Reader UInt8) (junk : TorchLean.Kernel.Block.Shared UInt8)
    (I : ℕ → UInt8) : Prop :=
  ∀ out, (copyB UInt8 n m).runBlock A read b junk = pure out → ∀ L,
    ((glO 1 n m I).Placed L → ∀ (R : Run (glO 1 n m I) L) sc,
      ((∃ o, (R.cand sc).Allowed o) ∨ (R.cand sc).SCConsistent) →
      ∃ f, CandEmbeds (roR n) (R.cand sc) f ∧ OutVal (gloDev R) f ∧
        OutDst b (gloDev R) sc f out) ∧
    ((glO 2 n m I).Placed L → ∀ (R : Run (glO 2 n m I) L) sc, (R.cand sc).AMDConsistent →
      ∃ f, CandEmbeds (roR n) (R.cand sc) f ∧ OutVal (gloDev R) f ∧
        OutDst b (gloDev R) sc f out)

/-- **The completed output stores of the copy with group-local scratch** (as
`GloDst`): `DstDone` over `glO` at the run's own candidate: whenever `runBlock` stores `out`, its
keys are distinct (`OutKeys`); on every run of `glO 1 n m I`, where it is placed, whose own
candidate PTX95 allows at an option or is SC-consistent, the candidate terminates (no premise:
`ro1_terminates`), and on every terminating run of `glO 2 n m I`, where it is placed, whose own
candidate the HSA model allows, there is an embedding `f` as in `GloDst` at which every lane's
output store is reached in the run's own candidate (`Replay.Reached` at `Cand.PreservedRfBar`)
and the entry `i` of `out` is the index `outAddr n b i` with the byte that store writes. -/
def GloDone (n m b : ℕ) (A : TorchLean.Kernel.Arithmetic UInt8)
    (read : TorchLean.Kernel.Reader UInt8) (junk : TorchLean.Kernel.Block.Shared UInt8)
    (I : ℕ → UInt8) : Prop :=
  ∀ out, (copyB UInt8 n m).runBlock A read b junk = pure out → OutKeys out ∧ ∀ L,
    ((glO 1 n m I).Placed L → ∀ (R : Run (glO 1 n m I) L) sc,
      ((∃ o, (R.cand sc).Allowed o) ∨ (R.cand sc).SCConsistent) →
      Frag.Terminates (R.cand sc) ∧
      ∃ f, CandEmbeds (roR n) (R.cand sc) f ∧ OutVal (gloDev R) f ∧
        OutDst b (gloDev R) sc f out ∧
        ∀ i : Fin n, Replay.Reached (R.cand sc).PreservedRfBar (f (roSt n i)) ∧
          out[(i : ℕ)]? = some (outAddr n b i, writeByte R (f (roSt n i)) i)) ∧
    ((glO 2 n m I).Placed L → ∀ (R : Run (glO 2 n m I) L) sc, (R.cand sc).AMDConsistent →
      Frag.Terminates (R.cand sc) →
      ∃ f, CandEmbeds (roR n) (R.cand sc) f ∧ OutVal (gloDev R) f ∧
        OutDst b (gloDev R) sc f out ∧
        ∀ i : Fin n, Replay.Reached (R.cand sc).PreservedRfBar (f (roSt n i)) ∧
          out[(i : ℕ)]? = some (outAddr n b i, writeByte R (f (roSt n i)) i))

/-- **TorchLean's copy against the completed output stores of the copy with group-local scratch**
(B416; `copy_dstE`'s premises): `GloDst` and `GloDone` (`copy_dstE` and
`copy_done1` at `gloDev R`, carried to the run's own candidate by `dev_runs`, `embeds_dev` and
`terminates_dev`), and whenever `runBlock` stores `out`, a terminating run of `glO 1 n m I` at
`ringL n` that PTX95 allows at every option and a terminating run of `glO 2 n m I` at `ringL n`
that the HSA model allows, each with an embedding into its own candidate at which `OutDst`
holds (`runSp` of `copy_dstE`'s runs). -/
theorem copy_dst_glo (A : TorchLean.Kernel.Arithmetic UInt8)
    (read : TorchLean.Kernel.Reader UInt8) {n m b : ℕ} (hm : n ≤ m) (h64 : (b + 1) * n < 2 ^ 64)
    (xs : ℕ → UInt8) (hx : ∀ ℓ < n, read 0 (TorchLean.Kernel.Block.thread n b ℓ) = .ok (xs ℓ))
    (junk : TorchLean.Kernel.Block.Shared UInt8) {I : ℕ → UInt8} (hI : ∀ ℓ < n, I ℓ = xs ℓ) :
    GloDst n m b A read junk I ∧ GloDone n m b A read junk I ∧
      ∀ out, (copyB UInt8 n m).runBlock A read b junk = pure out →
      (∃ (R : Run (glO 1 n m I) (ringL n)) (sc : R.1.E → R.1.E → Prop) (f : (roR n).Ev → R.1.E),
        (∀ o, (R.cand sc).Allowed o) ∧ Frag.Terminates (R.cand sc) ∧
          CandEmbeds (roR n) (R.cand sc) f ∧ OutDst b (gloDev R) sc f out) ∧
      ∃ (R : Run (glO 2 n m I) (ringL n)) (sc : R.1.E → R.1.E → Prop) (f : (roR n).Ev → R.1.E),
        (R.cand sc).AMDConsistent ∧ Frag.Terminates (R.cand sc) ∧
          CandEmbeds (roR n) (R.cand sc) f ∧ OutDst b (gloDev R) sc f out := by
  obtain ⟨hdst, hdone, hruns⟩ := copy_dstE A read hm h64 xs hx junk hI
  refine ⟨fun out ho L => ⟨fun hL R sc hX => ?_, fun hL R sc hX => ?_⟩,
    fun out ho => ⟨(hdone out ho).1, fun L => ⟨fun hL R sc hX => ?_, fun hL R sc hX hT => ?_⟩⟩,
    fun out ho => ?_⟩
  · have hD := dev_runs (P := roL 1 n m I) (glSpace n m) (fun _ => rfl) R sc
    obtain ⟨f, hE, hv, hd⟩ := (hdst out ho L).1 hL (gloDev R) sc
      (hX.imp (fun ⟨o, h⟩ => ⟨o, (hD.1 o).2 h⟩) hD.2.2.1.2)
    exact ⟨f, embeds_dev (P := roL 1 n m I) (glSpace n m) (fun _ => rfl) R sc hE, hv, hd⟩
  · have hD := dev_runs (P := roL 2 n m I) (glSpace n m) (fun _ => rfl) R sc
    obtain ⟨f, hE, hv, hd⟩ := (hdst out ho L).2 hL (gloDev R) sc (hD.2.1.2 hX)
    exact ⟨f, embeds_dev (P := roL 2 n m I) (glSpace n m) (fun _ => rfl) R sc hE, hv, hd⟩
  · have hD := dev_runs (P := roL 1 n m I) (glSpace n m) (fun _ => rfl) R sc
    obtain ⟨hT, f, hE, hv, hd, he⟩ := copy_done1 A read hm h64 xs hx junk hI ho hL (gloDev R) sc
      (hX.imp (fun ⟨o, h⟩ => ⟨o, (hD.1 o).2 h⟩) hD.2.2.1.2)
    have hT' := (terminates_dev (P := roL 1 n m I) (glSpace n m) (fun _ => rfl) R sc).1 hT
    exact ⟨hT', f, embeds_dev (P := roL 1 n m I) (glSpace n m) (fun _ => rfl) R sc hE, hv, hd,
      fun i => ⟨hT' _, (he i).2⟩⟩
  · have hD := dev_runs (P := roL 2 n m I) (glSpace n m) (fun _ => rfl) R sc
    obtain ⟨f, hE, hv, hd, he⟩ := ((hdone out ho).2 L).2 hL (gloDev R) sc (hD.2.1.2 hX)
      ((terminates_dev (P := roL 2 n m I) (glSpace n m) (fun _ => rfl) R sc).2 hT)
    exact ⟨f, embeds_dev (P := roL 2 n m I) (glSpace n m) (fun _ => rfl) R sc hE, hv, hd,
      fun i => ⟨hT _, (he i).2⟩⟩
  · obtain ⟨⟨R1, sc1, f1, hO, hT1, hE1, hd1⟩, R2, sc2, f2, hA, hT2, hE2, hd2⟩ := hruns out ho
    have d1 := dev_runs (P := roL 1 n m I) (glSpace n m) (fun _ => rfl)
      (runSp (glSpace n m) R1) sc1
    have d2 := dev_runs (P := roL 2 n m I) (glSpace n m) (fun _ => rfl)
      (runSp (glSpace n m) R2) sc2
    exact ⟨⟨runSp (glSpace n m) R1, sc1, f1, fun o => (d1.1 o).1 (hO o),
        (terminates_dev (P := roL 1 n m I) (glSpace n m) (fun _ => rfl)
          (runSp (glSpace n m) R1) sc1).1 hT1,
        embeds_dev (P := roL 1 n m I) (glSpace n m) (fun _ => rfl) (runSp (glSpace n m) R1) sc1
          hE1, hd1⟩,
      runSp (glSpace n m) R2, sc2, f2, d2.2.1.1 hA,
        (terminates_dev (P := roL 2 n m I) (glSpace n m) (fun _ => rfl)
          (runSp (glSpace n m) R2) sc2).1 hT2,
        embeds_dev (P := roL 2 n m I) (glSpace n m) (fun _ => rfl) (runSp (glSpace n m) R2) sc2
          hE2, hd2⟩

/-- **The group-local results at two sizes** (every arithmetic over bytes, storage and initial
memory; the reader `regRead` and inputs the thread indices as bytes): `GloDst` and `GloDone` at
`n = 2`, `m = 2`, block `0` and at `n = 4`, `m = 6`, block `3` (`copy_dst_glo`), and
`glo_obarW`'s and `glo_stale`'s runs at both sizes. -/
example (A : TorchLean.Kernel.Arithmetic UInt8) (junk : TorchLean.Kernel.Block.Shared UInt8) :
    (GloDst 2 2 0 A regRead junk (fun ℓ => (TorchLean.Kernel.Block.thread 2 0 ℓ).toUInt8) ∧
      GloDone 2 2 0 A regRead junk (fun ℓ => (TorchLean.Kernel.Block.thread 2 0 ℓ).toUInt8)) ∧
    (GloDst 4 6 3 A regRead junk (fun ℓ => (TorchLean.Kernel.Block.thread 4 3 ℓ).toUInt8) ∧
      GloDone 4 6 3 A regRead junk (fun ℓ => (TorchLean.Kernel.Block.thread 4 3 ℓ).toUInt8)) ∧
    (∀ I, ∃ (R : Run (glO 1 2 2 I) (ringL 2)) (sc : R.1.E → R.1.E → Prop) (r : R.1.E)
      (pos : R.1.E ≃ InstrPos (glO 1 2 2 I)), StaleWit R sc r pos (0, 8) (2 + (2 - 1))) ∧
    (∀ I, ∃ (R : Run (glO 1 4 6 I) (ringL 4)) (sc : R.1.E → R.1.E → Prop) (r : R.1.E)
      (pos : R.1.E ≃ InstrPos (glO 1 4 6 I)), StaleWit R sc r pos (0, 8) (4 + (4 - 1))) ∧
    (∀ out, (copyB UInt8 2 2).runBlock A regRead 0 junk = pure out →
      ∃ (R : Run (glO 0 2 2 (fun ℓ => (TorchLean.Kernel.Block.thread 2 0 ℓ).toUInt8)) (ringL 2))
        (sc : R.1.E → R.1.E → Prop) (r : R.1.E), (∀ o, (R.cand sc).Allowed o) ∧
        (R.cand sc).ReadsInit r (2 + (2 - 1 - 0))) ∧
    (∀ out, (copyB UInt8 4 6).runBlock A regRead 3 junk = pure out →
      ∃ (R : Run (glO 0 4 6 (fun ℓ => (TorchLean.Kernel.Block.thread 4 3 ℓ).toUInt8)) (ringL 4))
        (sc : R.1.E → R.1.E → Prop) (r : R.1.E), (∀ o, (R.cand sc).Allowed o) ∧
        (R.cand sc).ReadsInit r (4 + (4 - 1 - 0))) := by
  have g1 := copy_dst_glo A regRead (n := 2) (m := 2) (b := 0) le_rfl (by norm_num)
    (fun ℓ => (TorchLean.Kernel.Block.thread 2 0 ℓ).toUInt8) (fun _ _ => rfl) junk
    (fun _ _ => rfl)
  have g2 := copy_dst_glo A regRead (n := 4) (m := 6) (b := 3) (by norm_num) (by norm_num)
    (fun ℓ => (TorchLean.Kernel.Block.thread 4 3 ℓ).toUInt8) (fun _ _ => rfl) junk
    (fun _ _ => rfl)
  refine ⟨⟨g1.1, g1.2.1⟩, ⟨g2.1, g2.2.1⟩, fun I => ?_, fun I => ?_, fun out ho => ?_,
    fun out ho => ?_⟩
  · obtain ⟨R, sc, r, pos, h, -⟩ := glo_obarW (n := 2) (m := 2) le_rfl le_rfl I
    exact ⟨R, sc, r, pos, h⟩
  · obtain ⟨R, sc, r, pos, h, -⟩ := glo_obarW (n := 4) (m := 6) (by norm_num) (by norm_num) I
    exact ⟨R, sc, r, pos, h⟩
  · obtain ⟨R, sc, r, -, -, hA, -, -, -, -, -, -, -, -, -, -, hI, -⟩ :=
      glo_stale A regRead (n := 2) (m := 2) (b := 0) le_rfl (by norm_num)
        (fun ℓ => (TorchLean.Kernel.Block.thread 2 0 ℓ).toUInt8) (fun _ _ => rfl) junk
        (fun _ _ => rfl) ⟨0, by norm_num⟩ (by norm_num) out ho
    exact ⟨R, sc, r, hA, hI⟩
  · obtain ⟨R, sc, r, -, -, hA, -, -, -, -, -, -, -, -, -, -, hI, -⟩ :=
      glo_stale A regRead (n := 4) (m := 6) (b := 3) (by norm_num) (by norm_num)
        (fun ℓ => (TorchLean.Kernel.Block.thread 4 3 ℓ).toUInt8) (fun _ _ => rfl) junk
        (fun _ _ => rfl) ⟨0, by norm_num⟩ (by norm_num) out ho
    exact ⟨R, sc, r, hA, hI⟩

end GPUCore.Par.Rounds.FragTest
