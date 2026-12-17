module

public import GPUCoreTest.RoundsCtl

/-! # The register copy with its output store

GPUCoreTest/RoundsReg.lean's `copy_reg` states that the byte the last load of each lane of the
copy `rgL md n m I` returns is the byte TorchLean's `runBlock` stores for the lane; `rgL` has no
store of that byte. This module adds the store: `roL md n m I`, three rounds per lane, the round
`0` loading the input byte `i` into the register `1`, the round `1` storing that register at the
byte `n + i` and loading the byte `n + (n - 1 - i)`, the round `2` storing the register at the
byte `i`, the lane's output byte, each round closed by the barrier `wsync md`.

* `ro_val` (`OutVal`): on every run whose candidate meets a round value, the last load of the lane
  `i` reads from the store of the lane `n - 1 - i`, which depends on that lane's input load, it
  returns `I (n - 1 - i)`, and the output store of the lane `i` depends on that load and writes
  `I (n - 1 - i)` at the byte `i` (`dep_byte`).
* `ro_ptx95`, `ro_sc`, `ro_hsa`: the round value on every run PTX95 (any option), SC or the HSA
  model allows (`ptx95_round_value`, `sc_round_value`, `amd_round_value`). `ro1_pos`:
  at `roL 1 n m I`, the PTX95 and SC cases with the run's events equivalent to the program's
  positions, labels and program order preserved, the embedding read off at those positions;
  `ro2_pos` the same at `roL 2 n m I` under the HSA model (`ro_hsa` its corollary).
* `ro_runs`: `roL md n m I` (`md` 1 or 2, `m ≥ n`) has a terminating run at `ringL n` that PTX95
  allows at every option and the HSA model allows (`rg_runs`' argument).
* `copy_out` (every `n`, `m ≥ n`, block `b`, reader over bytes with inputs `xs`,
  initial memory `I` holding `xs` at the input bytes): `OutAll`, the byte each lane's output store
  writes is the byte `runBlock` stores for the lane on every such run, and such runs exist, at
  `md = 1` with PTX95 at every option and at `md = 2` with the HSA model, and terminate.
-/

@[expose] public section

namespace GPUCore.Par.Rounds.FragTest

open GPUCore GPUCore.Frag GPUCore.Frag.Test GPUCore.Frag.AMDTest PTX

/-- No store in the round `0`, one in the rounds `1` and `2`. -/
abbrev roP : ℕ → ℕ → ℕ := fun r _ => if r = 0 then 0 else 1
/-- One load in the rounds `0` and `1`, none in the round `2`. -/
abbrev roQ : ℕ → ℕ → ℕ := fun r _ => if r = 2 then 0 else 1
/-- The lane `i` stores at the byte `n + i` in the round `1` and at its output byte `i` in the
round `2`. -/
abbrev roWa (n : ℕ) : ℕ → ℕ → ℕ → ℕ := fun r i _ => if r = 2 then i else n + i

/-- The round program of the copy of `n` lanes with its output stores. -/
abbrev roR (n : ℕ) : Rounds ℕ := vR rgZ n 3 roP roQ (roWa n) (rgRa n)

/-- The fragment program of `roR n` with immediate stores, `n` input bytes and `m` shared bytes. -/
abbrev roV (md n m : ℕ) : Litmus := vQ md rgZ n 3 roP roQ (roWa n) (rgRa n) (n + m)

/-- **The copy's fragment program with its output stores**: `roV md n m` with each store storing
the register `1` and the initial memory `I`. -/
abbrev roL (md n m : ℕ) (I : ℕ → UInt8) : Litmus := regP (roV md n m) 1 I

/-- The last load of the lane `i`. -/
abbrev roRd (n : ℕ) (i : Fin n) : (roR n).Ev := vrdE 1 i 0 (by simp)

/-- The round-`1` store of the lane `n - 1 - i`. -/
abbrev roWr (n : ℕ) (i : Fin n) : (roR n).Ev :=
  vwrE 1 ⟨n - 1 - i, by have := i.2; omega⟩ 0 (by simp)

/-- The input load of the lane `n - 1 - i`. -/
abbrev roLd (n : ℕ) (i : Fin n) : (roR n).Ev :=
  vrdE 0 ⟨n - 1 - i, by have := i.2; omega⟩ 0 (by simp)

/-- The output store of the lane `i`. -/
abbrev roSt (n : ℕ) (i : Fin n) : (roR n).Ev := vwrE 2 i 0 (by simp)

/-- The map of `roR n`'s events to a candidate's at the positions `pos`. -/
abbrev roF {md n m : ℕ} {I : ℕ → UInt8} {E : Type} (pos : E ≃ InstrPos (roL md n m I))
    (x : (roR n).Ev) : E :=
  (pos.trans (regPos _ 1 I)).symm (vp md rgZ n 3 roP roQ (roWa n) (rgRa n) (n + m) x)

/-- The stores of `roR n` are disjoint. -/
theorem roD (n : ℕ) : (roR n).DisjointWrites :=
  v_disj fun r _ i _ i' _ j hj j' hj' hne => by
    change j < (if r = 0 then 0 else 1) at hj
    change j' < (if r = 0 then 0 else 1) at hj'
    simp only [ne_eq, Prod.mk.injEq] at hne
    show (if r = 2 then i else n + i) + 1 ≤ (if r = 2 then i' else n + i') ∨
      (if r = 2 then i' else n + i') + 1 ≤ (if r = 2 then i else n + i)
    by_cases h0 : r = 0
    · simp [h0] at hj
    · simp only [h0, ↓reduceIte] at hj hj'
      by_cases h2 : r = 2 <;> simp [h2] <;> omega

/-- The start of the round `1` of a lane. -/
theorem ro_vst1 (md n a : ℕ) :
    vst md rgZ roP roQ (roWa n) (rgRa n) a 1 = 1 + 2 * (wsync md).length := by
  simp [vst, vb_len, roP, roQ]

/-- The start of the round `2` of a lane. -/
theorem ro_vst2 (md n a : ℕ) :
    vst md rgZ roP roQ (roWa n) (rgRa n) a 2 = 3 + 4 * (wsync md).length := by
  simp [vst, vb_len, List.range_succ, roP, roQ]
  omega

/-- The instructions of `roL md n m I` in the round `r` of the lane `a`. -/
theorem ro_get {md n m a r o : ℕ} {I : ℕ → UInt8} (ha : a < n) (hr : r < 3)
    (ho : o < roP r a + roQ r a + 2 * (wsync md).length) :
    ((roL md n m I).instrs a)[vst md rgZ roP roQ (roWa n) (rgRa n) a r + o]? =
      ((mblk md 1 (roP r a) (roQ r a) (roWa n r a) (rgRa n r a))[o]?).map (regI 1) := by
  rw [instrs_reg, List.getElem?_map, vget ha hr ho]

/-- The positions of the four accesses `ro_val` follows. -/
theorem ro_pos (md n m : ℕ) (i : Fin n) :
    (vp md rgZ n 3 roP roQ (roWa n) (rgRa n) (n + m) (roLd n i)).1 =
      (n - 1 - i, (wsync md).length) ∧
    (vp md rgZ n 3 roP roQ (roWa n) (rgRa n) (n + m) (roWr n i)).1 =
      (n - 1 - i, 1 + 2 * (wsync md).length) ∧
    (vp md rgZ n 3 roP roQ (roWa n) (rgRa n) (n + m) (roRd n i)).1 =
      ((i : ℕ), 2 + 3 * (wsync md).length) ∧
    (vp md rgZ n 3 roP roQ (roWa n) (rgRa n) (n + m) (roSt n i)).1 =
      ((i : ℕ), 3 + 4 * (wsync md).length) := by
  refine ⟨?_, ?_, ?_, ?_⟩
  · simp [vp, vpos, roLd, vrdE, voff, vst, roP, rgZ]
  · simp [vp, vpos, roWr, vwrE, voff, ro_vst1, rgZ]
  · simp [vp, vpos, roRd, vrdE, voff, ro_vst1, roP, rgZ]
    omega
  · simp [vp, vpos, roSt, vwrE, voff, ro_vst2, rgZ]

/-- **What the copy's run does, at the round program's map** (`OutVal`; `n`, `m`, `I`, run `R`
of `roL md n m I` at `L` and map `f` of `roR n`'s events): for each lane `i`, its last load reads
the byte `n + (n - 1 - i)` from the store of the lane `n - 1 - i`, that store depends on that
lane's input load (`dataDep`), the lane's output store depends on the last load, the last load
returns `I (n - 1 - i)` and the output store writes `I (n - 1 - i)` at the byte `i`. -/
def OutVal {md n m : ℕ} {I : ℕ → UInt8} {L : Launch} (R : Run (roL md n m I) L)
    (f : (roR n).Ev → R.1.E) : Prop :=
  ∀ i : Fin n, R.1.rf (f (roWr n i)) (f (roRd n i)) (n + (n - 1 - i)) ∧
    dataDep (roL md n m I) R.1.ev R.1.po (f (roLd n i)) (f (roWr n i)) ∧
    dataDep (roL md n m I) R.1.ev R.1.po (f (roRd n i)) (f (roSt n i)) ∧
    replyByte R (f (roRd n i)) (n + (n - 1 - i)) = I (n - 1 - i) ∧
    writeByte R (f (roSt n i)) i = I (n - 1 - i)

/-- **The copy's run from the round value** (every `md`, `n`, `m`, `I`, launch, run `R` of
`roL md n m I`, Fence-SC order `sc`, positions `pos` with `Frag.Cands`' program order,
dependencies and labels, one source per byte, and synchronization `s` at which `XValue` holds at
`roF pos`): `OutVal` at `roF pos`. As `rg_val`: the last load reads from the mirrored lane's store
(`xv_rf`), which writes the byte its input load returned (`dep_byte`), which reads from no store
(`xv_rf`: the only store at an input byte is a round-`2` one), so it is the initial byte
(`reply_init`); the output store writes the byte the last load returned (`dep_byte`). -/
theorem ro_val {md n m : ℕ} {I : ℕ → UInt8} {L : Launch} (R : Run (roL md n m I) L)
    (sc : R.1.E → R.1.E → Prop) (pos : R.1.E ≃ InstrPos (roL md n m I))
    (hpo : ∀ e e', R.1.po e e' ↔ (pos e).1.1 = (pos e').1.1 ∧ (pos e).1.2 < (pos e').1.2)
    (hdep : ∀ w e, dataDep (roL md n m I) R.1.ev R.1.po w e ↔ R.1.po w e ∧ ∃ r,
      (∃ addr size s sc,
        ((roL md n m I).instrs (pos w).1.1)[(pos w).1.2]? = some (.ld r addr size s sc)) ∧
      (∃ addr size s sc,
        ((roL md n m I).instrs (pos e).1.1)[(pos e).1.2]? = some (.st addr size (.reg r) s sc)) ∧
      ∀ m', R.1.po w m' → R.1.po m' e → ¬ ∃ addr size s sc,
        ((roL md n m I).instrs (pos m').1.1)[(pos m').1.2]? = some (.ld r addr size s sc))
    (hlab : ∀ e, evLabel (roL md n m I) (R.1.ev e) = posLabel (roL md n m I) (pos e))
    (hu : ∀ w w' e ℓ, R.1.rf w e ℓ → R.1.rf w' e ℓ → w = w') {s : R.1.E → R.1.E → Prop}
    (hv : XValue (R.cand sc) (roF pos) s) : OutVal R (roF pos) := by
  intro i
  have hi : (i : ℕ) < n := i.2
  have hj : n - 1 - (i : ℕ) < n := by omega
  have hpos : ∀ x, (pos (roF pos x)).1 =
      (vp md rgZ n 3 roP roQ (roWa n) (rgRa n) (n + m) x).1 :=
    fun x => by simp only [roF, Equiv.symm_trans_apply, Equiv.apply_symm_apply]; rfl
  obtain ⟨pLd, pWr, pRd, pSt⟩ := ro_pos md n m i
  have hLd := (hpos (roLd n i)).trans pLd
  have hWr := (hpos (roWr n i)).trans pWr
  have hRd := (hpos (roRd n i)).trans pRd
  have hSt := (hpos (roSt n i)).trans pSt
  -- the four instructions
  have hldI : ((roL md n m I).instrs (pos (roF pos (roLd n i))).1.1)[(pos (roF pos
      (roLd n i))).1.2]? = some (.ld 1 (n - 1 - i) 1 .weak .cta) := by
    rw [hLd]
    show ((roL md n m I).instrs (n - 1 - i))[(wsync md).length]? = _
    rw [show (wsync md).length = vst md rgZ roP roQ (roWa n) (rgRa n) (n - 1 - i) 0 +
      (roP 0 (n - 1 - i) + (wsync md).length + 0) by simp [vst],
      ro_get hj (by norm_num)
        (by show 0 + (wsync md).length + 0 < 0 + 1 + 2 * (wsync md).length; omega),
      mblk_ld_at (q := roQ 0 (n - 1 - i)) (by exact Nat.one_pos)]
    simp [mld, regI]
  have hstI : ((roL md n m I).instrs (pos (roF pos (roWr n i))).1.1)[(pos (roF pos
      (roWr n i))).1.2]? = some (.st (n + (n - 1 - i)) 1 (.reg 1) .weak .cta) := by
    rw [hWr]
    show ((roL md n m I).instrs (n - 1 - i))[1 + 2 * (wsync md).length]? = _
    rw [show 1 + 2 * (wsync md).length = vst md rgZ roP roQ (roWa n) (rgRa n) (n - 1 - i) 1 + 0
      by rw [ro_vst1]; omega, ro_get hj (by norm_num)
        (by show 0 < 1 + 1 + 2 * (wsync md).length; omega),
      mblk_st_at (p := roP 1 (n - 1 - i)) (by exact Nat.one_pos)]
    simp [mst, regI]
  have hrdI : ((roL md n m I).instrs (pos (roF pos (roRd n i))).1.1)[(pos (roF pos
      (roRd n i))).1.2]? = some (.ld 1 (n + (n - 1 - i)) 1 .weak .cta) := by
    rw [hRd]
    show ((roL md n m I).instrs i)[2 + 3 * (wsync md).length]? = _
    rw [show 2 + 3 * (wsync md).length = vst md rgZ roP roQ (roWa n) (rgRa n) i 1 +
      (roP 1 i + (wsync md).length + 0) by
        rw [ro_vst1]
        show _ = 1 + 2 * (wsync md).length + (1 + (wsync md).length + 0)
        omega,
      ro_get hi (by norm_num)
        (by show 1 + (wsync md).length + 0 < 1 + 1 + 2 * (wsync md).length; omega),
      mblk_ld_at (q := roQ 1 i) (by exact Nat.one_pos)]
    simp [mld, regI]
  have hsoI : ((roL md n m I).instrs (pos (roF pos (roSt n i))).1.1)[(pos (roF pos
      (roSt n i))).1.2]? = some (.st i 1 (.reg 1) .weak .cta) := by
    rw [hSt]
    show ((roL md n m I).instrs i)[3 + 4 * (wsync md).length]? = _
    rw [show 3 + 4 * (wsync md).length = vst md rgZ roP roQ (roWa n) (rgRa n) i 2 + 0
      by rw [ro_vst2]; omega, ro_get hi (by norm_num)
        (by show 0 < 1 + 0 + 2 * (wsync md).length; omega),
      mblk_st_at (p := roP 2 i) (by exact Nat.one_pos)]
    simp [mst, regI]
  -- a load and a later store of the register `1` in one lane, with only a barrier between them
  have mk : ∀ (w e : R.1.E) (a r c : ℕ) (hr : r < 3) (ha : a < n)
      (hc : vst md rgZ roP roQ (roWa n) (rgRa n) a r + roP r a = c) (hq : roQ r a = 1)
      (hw : (pos w).1 = (a, c + (wsync md).length))
      (he : (pos e).1 = (a, c + 1 + 2 * (wsync md).length))
      (h1 : ∃ addr size s sc,
        ((roL md n m I).instrs (pos w).1.1)[(pos w).1.2]? = some (.ld 1 addr size s sc))
      (h2 : ∃ addr size s sc,
        ((roL md n m I).instrs (pos e).1.1)[(pos e).1.2]? = some (.st addr size (.reg 1) s sc)),
      dataDep (roL md n m I) R.1.ev R.1.po w e := by
    intro w e a r c hr ha hc hq hw he h1 h2
    refine (hdep _ _).2 ⟨(hpo _ _).2 ⟨by rw [hw, he], ?_⟩, 1, h1, h2, ?_⟩
    · rw [hw, he]
      show c + (wsync md).length < c + 1 + 2 * (wsync md).length
      omega
    · intro m' g1 g2 ⟨addr, size, s', sc', hl⟩
      obtain ⟨ht1, hp1⟩ := (hpo _ _).1 g1
      obtain ⟨ht2, hp2⟩ := (hpo _ _).1 g2
      rw [hw] at ht1 hp1
      rw [he] at ht2 hp2
      rcases hq' : pos m' with ⟨⟨a', pc'⟩, hq''⟩
      rw [hq'] at ht1 hp1 ht2 hp2 hl
      change a = a' at ht1
      change c + (wsync md).length < pc' at hp1
      change pc' < c + 1 + 2 * (wsync md).length at hp2
      subst ht1
      change ((roL md n m I).instrs a)[pc']? = _ at hl
      rw [show pc' = vst md rgZ roP roQ (roWa n) (rgRa n) a r +
        (roP r a + (wsync md).length + roQ r a + (pc' - c - (wsync md).length - 1)) by omega,
        ro_get ha hr (by omega), mblk_bar2 (by omega)] at hl
      cases hw' : (wsync md)[pc' - c - (wsync md).length - 1]? with
      | none => rw [hw'] at hl; exact nomatch hl
      | some w =>
        rw [hw'] at hl
        cases w with
        | ld dst a b c d => exact wsync_ld hw'
        | _ => simp [regI] at hl
  have hdd : dataDep (roL md n m I) R.1.ev R.1.po (roF pos (roLd n i)) (roF pos (roWr n i)) :=
    mk _ _ (n - 1 - i) 0 0 (by norm_num) hj (by simp [vst, roP]) (by simp [roQ])
      (hLd.trans (Prod.ext rfl (by show _ = 0 + _; omega)))
      (hWr.trans (Prod.ext rfl (by show 1 + 2 * (wsync md).length = 0 + 1 + _; omega)))
      ⟨_, _, _, _, hldI⟩ ⟨_, _, _, _, hstI⟩
  have hdd2 : dataDep (roL md n m I) R.1.ev R.1.po (roF pos (roRd n i)) (roF pos (roSt n i)) :=
    mk _ _ i 1 (2 + 2 * (wsync md).length) (by norm_num) hi
      (by rw [ro_vst1]; show 1 + 2 * (wsync md).length + 1 = _; omega) (by simp [roQ])
      (hRd.trans (Prod.ext rfl (by show 2 + 3 * (wsync md).length = _ + (wsync md).length; omega)))
      (hSt.trans (Prod.ext rfl (by show 3 + 4 * (wsync md).length = _ + 1 + _; omega)))
      ⟨_, _, _, _, hrdI⟩ ⟨_, _, _, _, hsoI⟩
  -- the last load reads from the mirrored lane's store
  have hrf : R.1.rf (roF pos (roWr n i)) (roF pos (roRd n i)) (n + (n - 1 - i)) :=
    (xv_rf hv hu (y := roRd n i) (ℓ := n + (n - 1 - i)) (by rw [rloc_vrdE]; simp)).1
      (roWr n i) (by rw [wloc_vwrE]; simp) le_rfl fun _ _ h => h
  -- the input load reads from no store
  have hrl : (roR n).rloc (roLd n i) = some (n - 1 - i) := by rw [rloc_vrdE]; simp
  have hno : ∀ w, ¬ R.1.rf w (roF pos (roLd n i)) (n - 1 - i) :=
    (xv_rf hv hu (y := roLd n i) (ℓ := n - 1 - i) hrl).2 fun x hx => by
      rcases x with ⟨r', i', t | _ | _ | _ | _ | _⟩ <;> simp [Rounds.wloc] at hx
      show 0 < (r' : ℕ)
      rcases Nat.eq_zero_or_pos (r' : ℕ) with h | h
      · exfalso
        have := t.2
        simp [vR, rgZ, roP, h] at this
      · exact h
  have hlw := (hlab _).trans (posLabel_at hstI)
  have hll := (hlab _).trans (posLabel_at hldI)
  have hb := dep_byte R hdd (k := 0) (by rw [hlw]; exact Nat.one_pos)
  rw [hlw, hll] at hb
  change writeByte R _ (n + (n - 1 - i) + 0) = replyByte R _ (n - 1 - i + 0) at hb
  have hlo := (hlab _).trans (posLabel_at hsoI)
  have hlr := (hlab _).trans (posLabel_at hrdI)
  have hb2 := dep_byte R hdd2 (k := 0) (by rw [hlo]; exact Nat.one_pos)
  rw [hlo, hlr] at hb2
  change writeByte R _ (i + 0) = replyByte R _ (n + (n - 1 - i) + 0) at hb2
  simp only [Nat.add_zero] at hb hb2
  obtain ⟨a, x, y, hev⟩ := acc_of_loadDst R hdd.2.choose_spec.1
  have hrd : (R.1.ev (roF pos (roLd n i))).Reads (n - 1 - i) := by
    have h1 : (evLabel (roL md n m I) (R.1.ev (roF pos (roLd n i)))).IsRead := by
      rw [hll]; exact .inl rfl
    have h2 : (evLabel (roL md n m I) (R.1.ev (roF pos (roLd n i)))).Byte (n - 1 - i) := by
      rw [hll]; exact ⟨.inl (.inl rfl), le_rfl, Nat.lt_succ_self _⟩
    rw [hev] at h1 h2 ⊢
    exact reads_acc _ h1 h2
  have hrep : replyByte R (roF pos (roRd n i)) (n + (n - 1 - i)) = I (n - 1 - i) := by
    rw [reply_rf R hrf, hb]
    exact reply_init R hrd hno
  exact ⟨hrf, hdd, hdd2, hrep, hb2.trans hrep⟩

/-- **The copy's runs PTX95 allows at an option or that are SC-consistent, with the positions of
their events** (every `n`, `m`, `I`, launch `L` at which `roL 1 n m I` is placed,
run `R` and Fence-SC order `sc` at which PTX95 allows `R.cand sc` at some option or it is
SC-consistent): an equivalence `pos` of the run's events with the positions of `roL 1 n m I`
that preserves the labels (`posLabel`) and makes program order the order of the positions in a
lane (`cands_of_run`), at whose map `roF pos`, which sends each event of `roR n` to the event at
its position (`vp`, through `regPos`), the candidate embeds `roR n` (`v_embed`), each barrier is
a `Cand.BarSW` edge (`v_bar`) and `OutVal` holds (`ro_val` at `ptx95_round_value` or
`sc_round_value`). By `ro_pos`, the output store of the lane `i` is at `(i, 11)`. -/
theorem ro1_pos {n m : ℕ} {I : ℕ → UInt8} {L : Launch} (hL : (roL 1 n m I).Placed L)
    (R : Run (roL 1 n m I) L) (sc : R.1.E → R.1.E → Prop)
    (hX : (∃ o, (R.cand sc).Allowed o) ∨ (R.cand sc).SCConsistent) :
    ∃ pos : R.1.E ≃ InstrPos (roL 1 n m I), (∀ x, (R.cand sc).lab x = posLabel _ (pos x)) ∧
      (∀ x y, (R.cand sc).po x y ↔ (pos x).1.1 = (pos y).1.1 ∧ (pos x).1.2 < (pos y).1.2) ∧
      (∀ x, (pos (roF pos x)).1 = (vp 1 rgZ n 3 roP roQ (roWa n) (rgRa n) (n + m) x).1) ∧
      CandEmbeds (roR n) (R.cand sc) (roF pos) ∧
      (∀ x y, (roR n).Bar x y → (R.cand sc).BarSW (roF pos x) (roF pos y)) ∧
      OutVal R (roF pos) := by
  obtain ⟨-, -, pos, hlab, hpo, hrf, hu, -, -, hdep⟩ := cands_of_run hL R sc
  obtain ⟨hlab', hpo', _, hvw, hg⟩ := reg_frame pos hlab hpo
  have hE := v_embed (.inl rfl) _ hlab' hpo'
  have hbar := v_bar _ hlab'
  have hpos : ∀ x, (pos (roF pos x)).1 =
      (vp 1 rgZ n 3 roP roQ (roWa n) (rgRa n) (n + m) x).1 :=
    fun x => by simp only [roF, Equiv.symm_trans_apply, Equiv.apply_symm_apply]; rfl
  rcases hX with ⟨o, hA⟩ | hS
  · exact ⟨pos, hlab, hpo, hpos, hE, hbar, ro_val R sc pos hpo hdep hlab hu
      fun V rv wv init hrv hi y ℓ hy =>
        ptx95_round_value (roD n) hA hvw hg (fun w r ℓ h => (hrf w r ℓ h).2.2.2.2.1)
          (v_irrefl _ hlab' hpo' _) hE hbar rv wv init hrv hi hy⟩
  · exact ⟨pos, hlab, hpo, hpos, hE, hbar, ro_val R sc pos hpo hdep hlab hu
      fun V rv wv init hrv hi y ℓ hy => sc_round_value (roD n) hS hE hbar rv wv init hrv hi hy⟩

/-- **The copy's runs PTX95 allows** (every `n`, `m`, `I`, launch `L` at which `roL 1 n m I` is
placed, run `R`, Fence-SC order `sc` and option `o` at which PTX95 allows `R.cand sc`): the
candidate embeds `roR n` at `roF` (`v_embed` through `regPos`), each barrier is a `Cand.BarSW`
edge (`v_bar`), and `OutVal` (`ro_val` at `ptx95_round_value`; `ro1_pos`). -/
theorem ro_ptx95 {n m : ℕ} {I : ℕ → UInt8} {L : Launch} (hL : (roL 1 n m I).Placed L)
    (R : Run (roL 1 n m I) L) (sc : R.1.E → R.1.E → Prop) {o : PTXOptions}
    (hA : (R.cand sc).Allowed o) :
    ∃ f, CandEmbeds (roR n) (R.cand sc) f ∧
      (∀ x y, (roR n).Bar x y → (R.cand sc).BarSW (f x) (f y)) ∧ OutVal R f := by
  obtain ⟨pos, -, -, -, h⟩ := ro1_pos hL R sc (.inl ⟨o, hA⟩)
  exact ⟨roF pos, h⟩

/-- **The copy's SC-consistent runs** (every `n`, `m`, `I`, launch `L` at which `roL 1 n m I` is
placed, run `R` and Fence-SC order `sc` at which `R.cand sc` is SC-consistent): as `ro_ptx95`, at
`sc_round_value` (`ro1_pos`). -/
theorem ro_sc {n m : ℕ} {I : ℕ → UInt8} {L : Launch} (hL : (roL 1 n m I).Placed L)
    (R : Run (roL 1 n m I) L) (sc : R.1.E → R.1.E → Prop) (hX : (R.cand sc).SCConsistent) :
    ∃ f, CandEmbeds (roR n) (R.cand sc) f ∧
      (∀ x y, (roR n).Bar x y → (R.cand sc).BarSW (f x) (f y)) ∧ OutVal R f := by
  obtain ⟨pos, -, -, -, h⟩ := ro1_pos hL R sc (.inr hX)
  exact ⟨roF pos, h⟩

/-- **The copy's runs the HSA model allows, with the positions of their events** (every `n`, `m`, `I`, launch `L` at which `roL 2 n m I` is placed, run `R` and Fence-SC order `sc`
at which `R.cand sc` is HSA-consistent): as `ro1_pos`, at `roL 2 n m I`, each barrier a
`Cand.HsaBarSync` edge (`v_hsa`) and `OutVal` from `amd_round_value`. By `ro_pos`, the output
store of the lane `i` is at `(i, 19)`. -/
theorem ro2_pos {n m : ℕ} {I : ℕ → UInt8} {L : Launch} (hL : (roL 2 n m I).Placed L)
    (R : Run (roL 2 n m I) L) (sc : R.1.E → R.1.E → Prop) (hX : (R.cand sc).AMDConsistent) :
    ∃ pos : R.1.E ≃ InstrPos (roL 2 n m I), (∀ x, (R.cand sc).lab x = posLabel _ (pos x)) ∧
      (∀ x y, (R.cand sc).po x y ↔ (pos x).1.1 = (pos y).1.1 ∧ (pos x).1.2 < (pos y).1.2) ∧
      (∀ x, (pos (roF pos x)).1 = (vp 2 rgZ n 3 roP roQ (roWa n) (rgRa n) (n + m) x).1) ∧
      CandEmbeds (roR n) (R.cand sc) (roF pos) ∧
      (∀ x y, (roR n).Bar x y → (R.cand sc).HsaBarSync (roF pos x) (roF pos y)) ∧
      OutVal R (roF pos) := by
  obtain ⟨-, -, pos, hlab, hpo, hrf, hu, -, -, hdep⟩ := cands_of_run hL R sc
  obtain ⟨hlab', hpo', _, -⟩ := reg_frame pos hlab hpo
  have hE := v_embed (.inr rfl) _ hlab' hpo'
  have hbar := v_hsa _ hlab' hpo'
  have hpos : ∀ x, (pos (roF pos x)).1 =
      (vp 2 rgZ n 3 roP roQ (roWa n) (rgRa n) (n + m) x).1 :=
    fun x => by simp only [roF, Equiv.symm_trans_apply, Equiv.apply_symm_apply]; rfl
  exact ⟨pos, hlab, hpo, hpos, hE, hbar, ro_val R sc pos hpo hdep hlab hu
    fun V rv wv init hrv hi y ℓ hy =>
      amd_round_value (roD n) hX (fun w r ℓ h => (hrf w r ℓ h).2.2.2.2.1) hE hbar rv wv init hrv
        hi hy⟩

/-- **The copy's runs the HSA model allows** (every `n`, `m`, `I`, launch `L` at which
`roL 2 n m I` is placed, run `R` and Fence-SC order `sc` at which `R.cand sc` is HSA-consistent):
the candidate embeds `roR n` at `roF`, each barrier is a `Cand.HsaBarSync` edge (`v_hsa`), and
`OutVal` (`ro_val` at `amd_round_value`; `ro2_pos`). -/
theorem ro_hsa {n m : ℕ} {I : ℕ → UInt8} {L : Launch} (hL : (roL 2 n m I).Placed L)
    (R : Run (roL 2 n m I) L) (sc : R.1.E → R.1.E → Prop) (hX : (R.cand sc).AMDConsistent) :
    ∃ f, CandEmbeds (roR n) (R.cand sc) f ∧
      (∀ x y, (roR n).Bar x y → (R.cand sc).HsaBarSync (f x) (f y)) ∧ OutVal R f := by
  obtain ⟨pos, -, -, -, h⟩ := ro2_pos hL R sc hX
  exact ⟨roF pos, h⟩

/-! ## The runs exist and terminate -/

/-- **`roL md n m I` is in bounds at `m ≥ n`** (every `md`, `n`, `m ≥ n` and `I`; `v_inb`: the
stores of the lane `j` at `n + j` and `j`, its loads at `j` and `n + (n - 1 - j)`, below
`n + m`). -/
theorem ro_inb {md n m : ℕ} (hm : n ≤ m) (I : ℕ → UInt8) : (roL md n m I).InBounds :=
  inb_reg 1 I (v_inb fun r _ i hi => ⟨Nat.one_pos, fun j _ => ⟨Nat.mod_one _, by
      show (if r = 2 then i else n + i) + 1 ≤ n + m
      split <;> omega⟩, fun j _ => ⟨Nat.mod_one _, by
      show (if r = 0 then i else n + (n - 1 - i)) + 1 ≤ n + m
      split <;> omega⟩⟩)

/-- **No candidate of the copy with its output stores has a PTX95 data race** (`md` 1 or 2,
every `n`, `m`, `I`, launch, candidate in `Frag.Cands`, fence proxy and causality shape):
`reg_noRace` at `roD`. -/
theorem ro_noRace {md n m : ℕ} {I : ℕ → UInt8} (hmd : md = 1 ∨ md = 2) {L : Launch}
    {X : PTX.Cand} (hC : Cands (roL md n m I) L X) (fp : FenceProxy) (cs : CausalityShape) :
    ¬ X.DataRace fp cs :=
  reg_noRace hmd (roD n) hC fp cs

/-- **The copy with its output stores has a terminating run every model allows** (`md` 1 or 2, every `n`, `m ≥ n` and `I`): a run of `roL md n m I` at `ringL n` and a Fence-SC
order at which PTX95 allows its candidate at every option and the HSA model allows it, isomorphic
to an SC-consistent candidate, whose every event is reached (`Frag.Terminates`); as `rg_lin` and
`rg_runs`: `bars_cands`, `tsc_ww` at `ro_noRace`, `run_of_cands`, `lin_terminates`. -/
theorem ro_runs {md n m : ℕ} (hmd : md = 1 ∨ md = 2) (hm : n ≤ m) (I : ℕ → UInt8) :
    ∃ (R : Run (roL md n m I) (ringL n)) (sc : R.1.E → R.1.E → Prop) (X : PTX.Cand),
      Nonempty ((R.cand sc).Iso X) ∧ X.SCConsistent ∧ (∀ o, (R.cand sc).Allowed o) ∧
      (R.cand sc).AMDConsistent ∧ Frag.Terminates (R.cand sc) := by
  obtain ⟨hP, -, -, hS⟩ := v_prog md rgZ n 3 roP roQ (roWa n) (rgRa n) (n + m)
  obtain ⟨N, e, hC, hv, hX, hA⟩ := bars_cands
    (placed_reg 1 I (v_placed md rgZ n 3 roP roQ (roWa n) (rgRa n) (n + m))) (ro_inb hm I)
    (paired_reg 1 I hP) (sameBars_reg 1 I hS)
  have hO : ∀ o, (linTr _ e).toCand.Allowed o := fun o => tsc_ww o hv fun w w' ℓ _ _ hc hr =>
    ro_noRace hmd hC o.fenceProxy o.causality ⟨w, w', ℓ, hc, hr⟩
  obtain ⟨R, sc, ⟨i⟩⟩ := run_of_cands hC
  exact ⟨R, sc, _, ⟨i⟩, hX, fun o => (i.allowed o).1 (hO o), i.amdConsistent.1 hA,
    lin_terminates (paired_reg 1 I hP) (sameBars_reg 1 I hS) hC hv i⟩

/-! ## TorchLean's copy at the output stores -/

/-- **The copy's output stores store TorchLean's output** (`n` lanes, `m` slots, block `b`,
arithmetic `A` and reader `read` over bytes, storage `junk`, initial memory `I`): whenever
`runBlock` of `copyB UInt8 n m` stores `out`, at every launch `L`, on every run `R` of
`roL 1 n m I` at `L`, where it is placed, whose candidate PTX95 allows at an option or is
SC-consistent, and on every run of `roL 2 n m I` at `L`, where it is placed, whose candidate the
HSA model allows, there is an embedding `f` of `roR n` with each barrier synchronizing
(`Cand.BarSW`; `Cand.HsaBarSync`) at which `OutVal R f` holds and the entry `i` of `out` is the
thread index of the lane `i` with the byte the output store of the lane `i` writes at the byte
`i` (`writeByte`). -/
def OutAll (n m b : ℕ) (A : TorchLean.Kernel.Arithmetic UInt8)
    (read : TorchLean.Kernel.Reader UInt8) (junk : TorchLean.Kernel.Block.Shared UInt8)
    (I : ℕ → UInt8) : Prop :=
  ∀ out, (copyB UInt8 n m).runBlock A read b junk = pure out → ∀ L,
    ((roL 1 n m I).Placed L → ∀ (R : Run (roL 1 n m I) L) sc,
      ((∃ o, (R.cand sc).Allowed o) ∨ (R.cand sc).SCConsistent) →
      ∃ f, CandEmbeds (roR n) (R.cand sc) f ∧
        (∀ x y, (roR n).Bar x y → (R.cand sc).BarSW (f x) (f y)) ∧ OutVal R f ∧
        ∀ i : Fin n, out[(i : ℕ)]? = some (TorchLean.Kernel.Block.thread n b i,
          writeByte R (f (roSt n i)) i)) ∧
    ((roL 2 n m I).Placed L → ∀ (R : Run (roL 2 n m I) L) sc, (R.cand sc).AMDConsistent →
      ∃ f, CandEmbeds (roR n) (R.cand sc) f ∧
        (∀ x y, (roR n).Bar x y → (R.cand sc).HsaBarSync (f x) (f y)) ∧ OutVal R f ∧
        ∀ i : Fin n, out[(i : ℕ)]? = some (TorchLean.Kernel.Block.thread n b i,
          writeByte R (f (roSt n i)) i))

/-- **TorchLean's copy against the output stores of the copy's runs, which exist** (every `n`, `m ≥ n`, block `b` with `(b + 1) * n < 2 ^ 64`, arithmetic `A` and reader `read` over
bytes whose input `0` at the block's thread index of the lane `ℓ < n` is `xs ℓ`, storage `junk`,
and initial memory `I` holding `xs ℓ` at each input byte `ℓ < n`): `OutAll` (`ro_ptx95`, `ro_sc`,
`ro_hsa`: the output store of the lane `i` writes `I (n - 1 - i) = xs (n - 1 - i)`, the byte
`runBlock` stores for the lane `i` by `copy_all`); and whenever `runBlock` stores `out`, a
terminating run of `roL 1 n m I` at `ringL n` that PTX95 allows at every option and a terminating
run of `roL 2 n m I` at `ringL n` that the HSA model allows (`ro_runs`), each with an embedding at
which `OutVal` holds and the entry `i` of `out` is the byte the lane's output store writes. -/
theorem copy_out (A : TorchLean.Kernel.Arithmetic UInt8) (read : TorchLean.Kernel.Reader UInt8)
    {n m b : ℕ} (hm : n ≤ m) (h64 : (b + 1) * n < 2 ^ 64) (xs : ℕ → UInt8)
    (hx : ∀ ℓ < n, read 0 (TorchLean.Kernel.Block.thread n b ℓ) = .ok (xs ℓ))
    (junk : TorchLean.Kernel.Block.Shared UInt8) {I : ℕ → UInt8} (hI : ∀ ℓ < n, I ℓ = xs ℓ) :
    OutAll n m b A read junk I ∧ ∀ out, (copyB UInt8 n m).runBlock A read b junk = pure out →
      (∃ (R : Run (roL 1 n m I) (ringL n)) (sc : R.1.E → R.1.E → Prop) (f : (roR n).Ev → R.1.E),
        (∀ o, (R.cand sc).Allowed o) ∧ Frag.Terminates (R.cand sc) ∧ OutVal R f ∧
        ∀ i : Fin n, out[(i : ℕ)]? = some (TorchLean.Kernel.Block.thread n b i,
          writeByte R (f (roSt n i)) i)) ∧
      ∃ (R : Run (roL 2 n m I) (ringL n)) (sc : R.1.E → R.1.E → Prop) (f : (roR n).Ev → R.1.E),
        (R.cand sc).AMDConsistent ∧ Frag.Terminates (R.cand sc) ∧ OutVal R f ∧
        ∀ i : Fin n, out[(i : ℕ)]? = some (TorchLean.Kernel.Block.thread n b i,
          writeByte R (f (roSt n i)) i) := by
  have hrb := (copy_all A read (m := m) h64 xs hx junk).1
  rw [ite_eq_left hm] at hrb
  have key : ∀ {md : ℕ} {L : Launch} (R : Run (roL md n m I) L) (f : (roR n).Ev → R.1.E) out,
      OutVal R f → (copyB UInt8 n m).runBlock A read b junk = pure out → ∀ i : Fin n,
        out[(i : ℕ)]? = some (TorchLean.Kernel.Block.thread n b i,
          writeByte R (f (roSt n i)) i) := fun R f out hv ho i => by
    rw [← copy_pure_inj (hrb.symm.trans ho),
      copy_flatten (fun ℓ => (TorchLean.Kernel.Block.thread n b ℓ, xs (n - 1 - ℓ))),
      List.getElem?_map, List.getElem?_range i.2, (hv i).2.2.2.2, hI _ (by have := i.2; omega)]
    rfl
  have hall : OutAll n m b A read junk I := by
    intro out ho L
    refine ⟨fun hL R sc hA => ?_, fun hL R sc hX => ?_⟩
    · rcases hA with ⟨o, hA⟩ | hA
      · obtain ⟨f, hE, hb, hv⟩ := ro_ptx95 hL R sc hA
        exact ⟨f, hE, hb, hv, key R f out hv ho⟩
      · obtain ⟨f, hE, hb, hv⟩ := ro_sc hL R sc hA
        exact ⟨f, hE, hb, hv, key R f out hv ho⟩
    · obtain ⟨f, hE, hb, hv⟩ := ro_hsa hL R sc hX
      exact ⟨f, hE, hb, hv, key R f out hv ho⟩
  refine ⟨hall, fun out ho => ⟨?_, ?_⟩⟩
  · obtain ⟨R, sc, -, -, -, hO, -, hT⟩ := ro_runs (.inl rfl) hm I
    obtain ⟨f, -, -, hv, he⟩ := (hall out ho _).1
      (placed_reg 1 I (v_placed 1 rgZ n 3 roP roQ (roWa n) (rgRa n) (n + m))) R sc
      (.inl ⟨_, hO (PTXOptions.bot .generic .rfFr)⟩)
    exact ⟨R, sc, f, hO, hT, hv, he⟩
  · obtain ⟨R, sc, -, -, -, -, hA, hT⟩ := ro_runs (.inr rfl) hm I
    obtain ⟨f, -, -, hv, he⟩ := (hall out ho _).2
      (placed_reg 1 I (v_placed 2 rgZ n 3 roP roQ (roWa n) (rgRa n) (n + m))) R sc hA
    exact ⟨R, sc, f, hA, hT, hv, he⟩

/-! ## The destination of the output stores -/

/-- **The address map from the fragment's output bytes to TorchLean's indices** (`n` lanes, block
`b`, byte `a`): a map, not a store. It sends the fragment address `a` (the
block-local output byte the output store of the lane `a` writes) to TorchLean's index
`Block.thread n b a`, the number `b * n + a` (`outAddr_toNat`), at which `copyB`'s `runBlock`
stores the lane `a`'s state. Which store writes there, and whether it is reached, are
`OutDst`'s and `DstDone`'s. -/
def outAddr (n b a : ℕ) : UInt64 := TorchLean.Kernel.Block.thread n b a

/-- The address map is `b * n + a` (every `a < n` and block `b` with `(b + 1) * n < 2 ^ 64`). -/
theorem outAddr_toNat {n b a : ℕ} (ha : a < n) (h64 : (b + 1) * n < 2 ^ 64) :
    (outAddr n b a).toNat = b * n + a :=
  TorchLean.Nat.toNat_toUInt64_of_lt
    (Nat.lt_trans (by rw [Nat.add_one_mul]; exact Nat.add_lt_add_left ha _) h64)

/-- The address map is injective on the block's bytes (every `a, a' < n` and block `b` with
`(b + 1) * n < 2 ^ 64`). -/
theorem outAddr_inj {n b a a' : ℕ} (ha : a < n) (ha' : a' < n) (h64 : (b + 1) * n < 2 ^ 64)
    (h : outAddr n b a = outAddr n b a') : a = a' := by
  have h' := congrArg UInt64.toNat h
  rw [outAddr_toNat ha h64, outAddr_toNat ha' h64] at h'
  exact Nat.add_left_cancel h'

/-- **The destination correspondence of the output stores** (block `b`, run `R` of
`roL md n m I`, Fence-SC order `sc`, map `f` of `roR n`'s events, TorchLean output `out`): for
each lane `i`, the run's event `f (roSt n i)` (the output store) is a write of the fragment byte
`i`, the address map `outAddr`, from the fragment address to TorchLean's index, sends `i` to
`b * n + i`, and every entry of `out` with the key `outAddr n b i` has the byte that store writes
at `i` (`writeByte`), and one does; and every entry of `out` is at the image of some lane's output
byte. This is uniqueness of the value at a key, not of the entry: it holds of `out ++ out` too
(the key list is `Nodup` in `OutKeys`), and it says nothing of the store being reached (a run may
be a hang; `DstDone` assumes termination and gives `Replay.Reached`). -/
def OutDst {md n m : ℕ} {I : ℕ → UInt8} {L : Launch} (b : ℕ) (R : Run (roL md n m I) L)
    (sc : R.1.E → R.1.E → Prop) (f : (roR n).Ev → R.1.E) (out : List (UInt64 × UInt8)) :
    Prop :=
  (∀ i : Fin n, ((R.cand sc).lab (f (roSt n i))).IsWrite ∧
    ((R.cand sc).lab (f (roSt n i))).Byte i ∧ (outAddr n b i).toNat = b * n + i ∧
    ∀ v, (outAddr n b i, v) ∈ out ↔ v = writeByte R (f (roSt n i)) i) ∧
  ∀ d v, (d, v) ∈ out → ∃ i : Fin n, d = outAddr n b i

/-- **TorchLean's output has one entry per key** (`out` its list of index and byte
pairs): the list of the keys is `Nodup`. With `OutDst`, the entry at `outAddr n b i` is unique. -/
def OutKeys (out : List (UInt64 × UInt8)) : Prop := (out.map Prod.fst).Nodup

/-- **The copy's output has one entry per key** (every `n`, block `b` with
`(b + 1) * n < 2 ^ 64` and bytes `xs`): `runBlock`'s list of the lanes' indices with the mirrored
lane's input, `copy_dst`'s `hout`, satisfies `OutKeys` (`outAddr_inj`). -/
theorem out_keys {n b : ℕ} {xs : ℕ → UInt8} (h64 : (b + 1) * n < 2 ^ 64) :
    OutKeys ((List.range n).map
      fun ℓ => (TorchLean.Kernel.Block.thread n b ℓ, xs (n - 1 - ℓ))) := by
  unfold OutKeys
  rw [List.map_map]
  exact List.Nodup.map_on (fun a ha a' ha' h =>
    outAddr_inj (List.mem_range.1 ha) (List.mem_range.1 ha') h64 h) List.nodup_range

/-- **`OutDst` from the output values** (every `md`, `n`, `m`, block `b` with
`(b + 1) * n < 2 ^ 64`, `I`, launch, run `R`, `sc`, embedding `f` of `roR n`, inputs `xs` and
TorchLean output `out`, the list of the lanes' indices with the mirrored lane's input): when the
entry `i` of `out` is the lane `i`'s index with the byte its output store writes, `OutDst` holds
(`outAddr_inj`: no other entry is at that index). -/
theorem out_dst {md n m b : ℕ} {I : ℕ → UInt8} {L : Launch} {R : Run (roL md n m I) L}
    {sc : R.1.E → R.1.E → Prop} {f : (roR n).Ev → R.1.E} {xs : ℕ → UInt8}
    {out : List (UInt64 × UInt8)} (h64 : (b + 1) * n < 2 ^ 64)
    (hout : out = (List.range n).map
      fun ℓ => (TorchLean.Kernel.Block.thread n b ℓ, xs (n - 1 - ℓ)))
    (hE : CandEmbeds (roR n) (R.cand sc) f)
    (h : ∀ i : Fin n, out[(i : ℕ)]? = some (TorchLean.Kernel.Block.thread n b i,
      writeByte R (f (roSt n i)) i)) :
    OutDst b R sc f out := by
  have hw : ∀ i : Fin n, writeByte R (f (roSt n i)) i = xs (n - 1 - i) := fun i => by
    have h' := h i
    rw [hout, List.getElem?_map, List.getElem?_range i.2] at h'
    exact (congrArg Prod.snd (Option.some.inj h')).symm
  refine ⟨fun i => ⟨((hE.wr (f (roSt n i)) i).2 ⟨roSt n i, rfl, by rw [wloc_vwrE]; simp⟩).1,
    ((hE.wr (f (roSt n i)) i).2 ⟨roSt n i, rfl, by rw [wloc_vwrE]; simp⟩).2,
    outAddr_toNat i.2 h64, fun v => ?_⟩, fun d v hd => ?_⟩
  · rw [hout, List.mem_map]
    constructor
    · rintro ⟨ℓ, hℓ, he⟩
      have h1 : ℓ = i := outAddr_inj (List.mem_range.1 hℓ) i.2 h64 (congrArg Prod.fst he)
      subst h1
      rw [hw i]
      exact (congrArg Prod.snd he).symm
    · rintro rfl
      exact ⟨i, List.mem_range.2 i.2, by rw [hw i]; rfl⟩
  · rw [hout, List.mem_map] at hd
    obtain ⟨ℓ, hℓ, he⟩ := hd
    exact ⟨⟨ℓ, List.mem_range.1 hℓ⟩, (congrArg Prod.fst he).symm⟩

/-- **The output stores at TorchLean's destinations** (`n` lanes, `m` slots, block `b`,
arithmetic `A` and reader `read` over bytes, storage `junk`, initial memory `I`):
whenever `runBlock` of `copyB UInt8 n m` stores `out`, at every launch `L`, on every run `R` of
`roL 1 n m I` at `L`, where it is placed, whose candidate PTX95 allows at an option or is
SC-consistent, and on every run of `roL 2 n m I` at `L`, where it is placed, whose candidate the
HSA model allows, there is an embedding `f` of `roR n` at which `OutVal R f` and the destination
correspondence `OutDst b R sc f out` hold. No termination is assumed: every run has an event at
each instruction position (`Run` is `Complete`), so the output store `f (roSt n i)` is an event
of every such run, but on a run that hangs it need not be reached; `DstDone` assumes
`Frag.Terminates` and gives each output store reached. -/
def DstAll (n m b : ℕ) (A : TorchLean.Kernel.Arithmetic UInt8)
    (read : TorchLean.Kernel.Reader UInt8) (junk : TorchLean.Kernel.Block.Shared UInt8)
    (I : ℕ → UInt8) : Prop :=
  ∀ out, (copyB UInt8 n m).runBlock A read b junk = pure out → ∀ L,
    ((roL 1 n m I).Placed L → ∀ (R : Run (roL 1 n m I) L) sc,
      ((∃ o, (R.cand sc).Allowed o) ∨ (R.cand sc).SCConsistent) →
      ∃ f, CandEmbeds (roR n) (R.cand sc) f ∧ OutVal R f ∧ OutDst b R sc f out) ∧
    ((roL 2 n m I).Placed L → ∀ (R : Run (roL 2 n m I) L) sc, (R.cand sc).AMDConsistent →
      ∃ f, CandEmbeds (roR n) (R.cand sc) f ∧ OutVal R f ∧ OutDst b R sc f out)

/-- **The completed output stores at TorchLean's destinations** (`n` lanes, `m` slots, block `b`,
arithmetic `A` and reader `read` over bytes, storage `junk`, initial memory `I`): whenever `runBlock` of `copyB UInt8 n m` stores `out`, its keys are distinct (`OutKeys`), and
at every launch `L`, on every TERMINATING run `R` (`Frag.Terminates`) of `roL 1 n m I` at `L`,
where it is placed, whose candidate PTX95 allows at an option or is SC-consistent, and on every
terminating run of `roL 2 n m I` at `L`, where it is placed, whose candidate the HSA model
allows, there is an embedding `f` of `roR n` at which `OutVal R f` and `OutDst b R sc f out` hold,
and for every lane `i` the output store `f (roSt n i)`, a write of the fragment byte `i`, is
reached (`Replay.Reached` at `Cand.PreservedRfBar`) and the entry `i` of `out` is the index
`outAddr n b i` (`b * n + i`) with the byte that store writes. Termination is used only for the
reachability. -/
def DstDone (n m b : ℕ) (A : TorchLean.Kernel.Arithmetic UInt8)
    (read : TorchLean.Kernel.Reader UInt8) (junk : TorchLean.Kernel.Block.Shared UInt8)
    (I : ℕ → UInt8) : Prop :=
  ∀ out, (copyB UInt8 n m).runBlock A read b junk = pure out → OutKeys out ∧ ∀ L,
    ((roL 1 n m I).Placed L → ∀ (R : Run (roL 1 n m I) L) sc,
      ((∃ o, (R.cand sc).Allowed o) ∨ (R.cand sc).SCConsistent) → Frag.Terminates (R.cand sc) →
      ∃ f, CandEmbeds (roR n) (R.cand sc) f ∧ OutVal R f ∧ OutDst b R sc f out ∧
        ∀ i : Fin n, Replay.Reached (R.cand sc).PreservedRfBar (f (roSt n i)) ∧
          out[(i : ℕ)]? = some (outAddr n b i, writeByte R (f (roSt n i)) i)) ∧
    ((roL 2 n m I).Placed L → ∀ (R : Run (roL 2 n m I) L) sc, (R.cand sc).AMDConsistent →
      Frag.Terminates (R.cand sc) →
      ∃ f, CandEmbeds (roR n) (R.cand sc) f ∧ OutVal R f ∧ OutDst b R sc f out ∧
        ∀ i : Fin n, Replay.Reached (R.cand sc).PreservedRfBar (f (roSt n i)) ∧
          out[(i : ℕ)]? = some (outAddr n b i, writeByte R (f (roSt n i)) i))

/-- **TorchLean's copy against the completed output stores, with the embeddings** (`copy_dst`'s premises): `DstAll` (no termination assumed), `DstDone` (on terminating runs:
every lane's output store reached, at the index `outAddr n b i` with TorchLean's byte, and the
output's keys distinct), and whenever `runBlock` stores `out`, a terminating run of `roL 1 n m I`
at `ringL n` that PTX95 allows at every option and a terminating run of `roL 2 n m I` at
`ringL n` that the HSA model allows (`ro_runs`), each with the embedding `f` (`CandEmbeds`) at
which `OutDst` holds. -/
theorem copy_dstE (A : TorchLean.Kernel.Arithmetic UInt8) (read : TorchLean.Kernel.Reader UInt8)
    {n m b : ℕ} (hm : n ≤ m) (h64 : (b + 1) * n < 2 ^ 64) (xs : ℕ → UInt8)
    (hx : ∀ ℓ < n, read 0 (TorchLean.Kernel.Block.thread n b ℓ) = .ok (xs ℓ))
    (junk : TorchLean.Kernel.Block.Shared UInt8) {I : ℕ → UInt8} (hI : ∀ ℓ < n, I ℓ = xs ℓ) :
    DstAll n m b A read junk I ∧ DstDone n m b A read junk I ∧
      ∀ out, (copyB UInt8 n m).runBlock A read b junk = pure out →
      (∃ (R : Run (roL 1 n m I) (ringL n)) (sc : R.1.E → R.1.E → Prop) (f : (roR n).Ev → R.1.E),
        (∀ o, (R.cand sc).Allowed o) ∧ Frag.Terminates (R.cand sc) ∧
          CandEmbeds (roR n) (R.cand sc) f ∧ OutDst b R sc f out) ∧
      ∃ (R : Run (roL 2 n m I) (ringL n)) (sc : R.1.E → R.1.E → Prop) (f : (roR n).Ev → R.1.E),
        (R.cand sc).AMDConsistent ∧ Frag.Terminates (R.cand sc) ∧
          CandEmbeds (roR n) (R.cand sc) f ∧ OutDst b R sc f out := by
  have hall := (copy_out A read hm h64 xs hx junk hI).1
  have hrb := (copy_all A read (m := m) h64 xs hx junk).1
  rw [ite_eq_left hm] at hrb
  have hout : ∀ out, (copyB UInt8 n m).runBlock A read b junk = pure out →
      out = (List.range n).map
        fun ℓ => (TorchLean.Kernel.Block.thread n b ℓ, xs (n - 1 - ℓ)) := fun out ho => by
    rw [← copy_pure_inj (hrb.symm.trans ho)]
    exact copy_flatten _ _
  have hdst : DstAll n m b A read junk I := by
    intro out ho L
    refine ⟨fun hL R sc hA => ?_, fun hL R sc hX => ?_⟩
    · obtain ⟨f, hE, -, hv, he⟩ := (hall out ho L).1 hL R sc hA
      exact ⟨f, hE, hv, out_dst h64 (hout out ho) hE he⟩
    · obtain ⟨f, hE, -, hv, he⟩ := (hall out ho L).2 hL R sc hX
      exact ⟨f, hE, hv, out_dst h64 (hout out ho) hE he⟩
  have hdone : DstDone n m b A read junk I := by
    intro out ho
    refine ⟨by rw [hout out ho]; exact out_keys h64, fun L => ⟨fun hL R sc hA hT => ?_,
      fun hL R sc hX hT => ?_⟩⟩
    · obtain ⟨f, hE, -, hv, he⟩ := (hall out ho L).1 hL R sc hA
      exact ⟨f, hE, hv, out_dst h64 (hout out ho) hE he, fun i => ⟨hT _, he i⟩⟩
    · obtain ⟨f, hE, -, hv, he⟩ := (hall out ho L).2 hL R sc hX
      exact ⟨f, hE, hv, out_dst h64 (hout out ho) hE he, fun i => ⟨hT _, he i⟩⟩
  refine ⟨hdst, hdone, fun out ho => ⟨?_, ?_⟩⟩
  · obtain ⟨R, sc, -, -, -, hO, -, hT⟩ := ro_runs (.inl rfl) hm I
    obtain ⟨f, hE, -, hd⟩ := (hdst out ho _).1
      (placed_reg 1 I (v_placed 1 rgZ n 3 roP roQ (roWa n) (rgRa n) (n + m))) R sc
      (.inl ⟨_, hO (PTXOptions.bot .generic .rfFr)⟩)
    exact ⟨R, sc, f, hO, hT, hE, hd⟩
  · obtain ⟨R, sc, -, -, -, -, hA, hT⟩ := ro_runs (.inr rfl) hm I
    obtain ⟨f, hE, -, hd⟩ := (hdst out ho _).2
      (placed_reg 1 I (v_placed 2 rgZ n 3 roP roQ (roWa n) (rgRa n) (n + m))) R sc hA
    exact ⟨R, sc, f, hA, hT, hE, hd⟩

/-- **TorchLean's copy against the destinations of the copy's output stores, on runs that exist**
(every `n`, `m ≥ n`, block `b` with `(b + 1) * n < 2 ^ 64`, arithmetic `A` and
reader `read` over bytes whose input `0` at the block's thread index of the lane `ℓ < n` is
`xs ℓ`, storage `junk`, and initial memory `I` holding `xs ℓ` at each input byte `ℓ < n`):
`DstAll` (from `copy_out`'s `OutAll` and `out_dst`: the output store of the lane `i` writes its
byte `i`, which the address map `outAddr` sends to TorchLean's index `b * n + i`, and every
entry of `out` with that key has that store's byte); and whenever `runBlock` stores `out`, a
terminating run of `roL 1 n m I` at `ringL n` that PTX95 allows at every option and a
terminating run of `roL 2 n m I` at `ringL n` that the HSA model allows (`ro_runs`), each with an
embedding at which `OutDst` holds (`copy_dstE`, which also exports the embeddings and
`DstDone`). `outAddr` is the map from the fragment address `i` to TorchLean's index; `DstAll`
assumes no termination and so does not say the store is reached; `DstDone` (`copy_dstE`) does, on
terminating runs. -/
theorem copy_dst (A : TorchLean.Kernel.Arithmetic UInt8) (read : TorchLean.Kernel.Reader UInt8)
    {n m b : ℕ} (hm : n ≤ m) (h64 : (b + 1) * n < 2 ^ 64) (xs : ℕ → UInt8)
    (hx : ∀ ℓ < n, read 0 (TorchLean.Kernel.Block.thread n b ℓ) = .ok (xs ℓ))
    (junk : TorchLean.Kernel.Block.Shared UInt8) {I : ℕ → UInt8} (hI : ∀ ℓ < n, I ℓ = xs ℓ) :
    DstAll n m b A read junk I ∧ ∀ out, (copyB UInt8 n m).runBlock A read b junk = pure out →
      (∃ (R : Run (roL 1 n m I) (ringL n)) (sc : R.1.E → R.1.E → Prop) (f : (roR n).Ev → R.1.E),
        (∀ o, (R.cand sc).Allowed o) ∧ Frag.Terminates (R.cand sc) ∧ OutDst b R sc f out) ∧
      ∃ (R : Run (roL 2 n m I) (ringL n)) (sc : R.1.E → R.1.E → Prop) (f : (roR n).Ev → R.1.E),
        (R.cand sc).AMDConsistent ∧ Frag.Terminates (R.cand sc) ∧ OutDst b R sc f out := by
  obtain ⟨hd, -, hr⟩ := copy_dstE A read hm h64 xs hx junk hI
  refine ⟨hd, fun out ho => ?_⟩
  obtain ⟨⟨R, sc, f, hO, hT, -, h1⟩, R', sc', f', hA, hT', -, h2⟩ := hr out ho
  exact ⟨⟨R, sc, f, hO, hT, h1⟩, R', sc', f', hA, hT', h2⟩

/-- **The destination correspondence at two sizes** (every arithmetic over bytes and storage; the
reader `regRead` and the initial memory of the thread indices as bytes): `copy_dst`'s `DstAll` at
`n = 2`, `m = 2`, block `0` and at `n = 4`, `m = 6`, block `3`, where the lane `0`'s output byte
`0` is TorchLean's index `12`. -/
theorem dst_insts (A : TorchLean.Kernel.Arithmetic UInt8)
    (junk : TorchLean.Kernel.Block.Shared UInt8) :
    DstAll 2 2 0 A regRead junk (fun ℓ => (TorchLean.Kernel.Block.thread 2 0 ℓ).toUInt8) ∧
      DstAll 4 6 3 A regRead junk (fun ℓ => (TorchLean.Kernel.Block.thread 4 3 ℓ).toUInt8) ∧
      (outAddr 4 3 0).toNat = 12 :=
  ⟨(copy_dst A regRead le_rfl (by norm_num)
      (fun ℓ => (TorchLean.Kernel.Block.thread 2 0 ℓ).toUInt8) (fun _ _ => rfl) junk
      (fun _ _ => rfl)).1,
    (copy_dst A regRead (by norm_num) (by norm_num)
      (fun ℓ => (TorchLean.Kernel.Block.thread 4 3 ℓ).toUInt8) (fun _ _ => rfl) junk
      (fun _ _ => rfl)).1,
    outAddr_toNat (by norm_num) (by norm_num)⟩

end GPUCore.Par.Rounds.FragTest
