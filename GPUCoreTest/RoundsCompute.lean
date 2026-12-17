module

public import GPUCoreTest.RoundsOut
public import GPUCoreTest.RoundsSync
public import GPUCore.FragCompute

/-! # The computing copy: an output store that writes a function of the byte it loaded (F1)

GPUCoreTest/RoundsOut.lean's copy `roL md n m I` stores, at the lane `i`'s output byte `i`, the
byte its last load returned. Its fragment has no arithmetic. This module runs the same program
under GPUCore/FragCompute.lean's computing semantics (`CProg`, `csem`), with the compute step
`mapAt h c 1`: right before the output store at `c = 3 + 4 * (wsync md).length`, the register `1`
becomes the one byte `h` of its first byte, for an arbitrary byte function `h` (an arithmetic
operation of TorchLean's, say).

* `cp_key` (every `md` with a barrier of at least one instruction, run, positions of
  `ccands_pos`, synchronization at which `XValue` holds at `roF pos`): the last load of each lane
  `i` reads from the mirrored lane's store, it returns `I (n - 1 - i)`, and the output store writes
  `h (I (n - 1 - i))` at the byte `i`.
* `cp_val`: at `cpL h 1 n m I`, on every placed computing run PTX95 allows at some option or
  that is SC-consistent, with the positions preserving labels and program order, the embedding of
  `roR n` and the barrier edges, the output store at `(i, 11)` writing `h (I (n - 1 - i))`.
* `cp_hsa`: the same at `cpL h 2 n m I` on every placed HSA-consistent computing run, the output
  store at `(i, 19)`.
* `cp_out`: with TorchLean's copy (`copy_vendor`'s premises), every such PTX95 or SC run of
  `cpL h 1 n m I` terminates, and each output store is a reached write of the byte `i` whose byte
  is `h` of TorchLean's `out[i]`.

The memory-model verdicts used here are about `ccand`, the candidate at the fragment program's
dependencies (`dataDep`), which `ccands_pos` shows to be one of the fragment program's. The
compute step `mapAt h c 1` gives each register from itself alone (`cpL_reads`), so the
dependencies it induces (GPUCore/FragCompute.lean's `cdep` at `idOps`) are `dataDep` and the
computed candidate `dcand idOps` is `ccand` (`dcand_id`): `cp_val`, `cp_hsa` and `cp_out` hold at
the computed candidate.
-/

@[expose] public section

namespace GPUCore.Par.Rounds.FragTest

open GPUCore GPUCore.Frag GPUCore.Frag.Test GPUCore.Frag.AMDTest PTX

/-- The compute step that, at the position `c`, sets the register `r` to the one byte `h` of its
first byte, and keeps every register at every other position. -/
def mapAt (h : UInt8 → UInt8) (c r : ℕ) : ℕ → ℕ → (ℕ → List UInt8) → (ℕ → List UInt8) :=
  fun _ j regs => if j = c then setReg regs r [h ((regs r).getD 0 0)] else regs

/-- **The computing copy**: `roL md n m I` with the compute step `mapAt h c 1` at the output
store's position `c = 3 + 4 * (wsync md).length`. -/
def cpL (h : UInt8 → UInt8) (md n m : ℕ) (I : ℕ → UInt8) : CProg :=
  ⟨roL md n m I, mapAt h (3 + 4 * (wsync md).length) 1⟩

/-- `mapAt` keeps the registers off its position. -/
theorem mapAt_keep {h : UInt8 → UInt8} {c r a j : ℕ} (hj : j ≠ c) (regs : ℕ → List UInt8) :
    mapAt h c r a j regs = regs := by
  simp [mapAt, hj]

/-- `mapAt` at its position. -/
theorem mapAt_at {h : UInt8 → UInt8} {c r a : ℕ} (regs : ℕ → List UInt8) :
    mapAt h c r a c regs r = [h ((regs r).getD 0 0)] := by
  simp [mapAt, setReg]

/-- **The computing copy's compute step reads each register from itself** (every byte function,
`md`, `n`, `m` and `I`): `mapAt h c 1` gives the register `1` at `c` from the register `1`, and
keeps every other. -/
theorem cpL_reads (h : UInt8 → UInt8) (md n m : ℕ) (I : ℕ → UInt8) :
    (cpL h md n m I).ReadsAlong idOps := by
  intro a j regs regs' r hr
  have h1 : regs r = regs' r := hr r rfl
  show mapAt h _ 1 a j regs r = mapAt h _ 1 a j regs' r
  by_cases hj : j = 3 + 4 * (wsync md).length
  · subst hj
    by_cases h1r : r = 1
    · subst h1r
      simp [mapAt, setReg, h1]
    · simp [mapAt, setReg, h1r, h1]
  · simp [mapAt, hj, h1]

/-- **The embedded run's bytes are the run's** (every fragment program, launch, run, event and
byte): at GPUCore/FragCompute.lean's `Run.toC`, the computing run of `CProg.ofLitmus P` with the
run's events, the bytes written and returned are Frag.lean's `writeByte` and `replyByte`. -/
theorem toC_bytes {P : Litmus} {L : Launch} (R : Run P L) (e : R.1.E) (ℓ : ℕ) :
    cwriteByte R.toC e ℓ = writeByte R e ℓ ∧ creplyByte R.toC e ℓ = replyByte R e ℓ :=
  ⟨rfl, rfl⟩

/-- The four accesses of the lane `i` of `roL md n m I`: its input load, its scratch store, its
last load and its output store. -/
theorem ro_instrs (md n m : ℕ) (I : ℕ → UInt8) {i : ℕ} (hi : i < n) :
    ((roL md n m I).instrs i)[(wsync md).length]? = some (.ld 1 i 1 .weak .cta) ∧
    ((roL md n m I).instrs i)[1 + 2 * (wsync md).length]? =
      some (.st (n + i) 1 (.reg 1) .weak .cta) ∧
    ((roL md n m I).instrs i)[2 + 3 * (wsync md).length]? =
      some (.ld 1 (n + (n - 1 - i)) 1 .weak .cta) ∧
    ((roL md n m I).instrs i)[3 + 4 * (wsync md).length]? =
      some (.st i 1 (.reg 1) .weak .cta) := by
  refine ⟨?_, ?_, ?_, ?_⟩
  · rw [show (wsync md).length = vst md rgZ roP roQ (roWa n) (rgRa n) i 0 +
      (roP 0 i + (wsync md).length + 0) by simp [vst],
      ro_get hi (by norm_num)
        (by show 0 + (wsync md).length + 0 < 0 + 1 + 2 * (wsync md).length; omega),
      mblk_ld_at (q := roQ 0 i) (by exact Nat.one_pos)]
    simp [mld, regI]
  · rw [show 1 + 2 * (wsync md).length = vst md rgZ roP roQ (roWa n) (rgRa n) i 1 + 0
      by rw [ro_vst1]; omega, ro_get hi (by norm_num)
        (by show 0 < 1 + 1 + 2 * (wsync md).length; omega),
      mblk_st_at (p := roP 1 i) (by exact Nat.one_pos)]
    simp [mst, regI]
  · rw [show 2 + 3 * (wsync md).length = vst md rgZ roP roQ (roWa n) (rgRa n) i 1 +
      (roP 1 i + (wsync md).length + 0) by
        rw [ro_vst1]
        show _ = 1 + 2 * (wsync md).length + (1 + (wsync md).length + 0)
        omega,
      ro_get hi (by norm_num)
        (by show 1 + (wsync md).length + 0 < 1 + 1 + 2 * (wsync md).length; omega),
      mblk_ld_at (q := roQ 1 i) (by exact Nat.one_pos)]
    simp [mld, regI]
  · rw [show 3 + 4 * (wsync md).length = vst md rgZ roP roQ (roWa n) (rgRa n) i 2 + 0
      by rw [ro_vst2]; omega, ro_get hi (by norm_num)
        (by show 0 < 1 + 0 + 2 * (wsync md).length; omega),
      mblk_st_at (p := roP 2 i) (by exact Nat.one_pos)]
    simp [mst, regI]

/-- **Between a round's load and its store there is no load into the register `1`** (every
`md`, `n`, `m`, `I`, lane `a < n`, round `r < 3` with one load, position `pc` strictly between the
round's load at `c + (wsync md).length` and its store at `c + 1 + 2 * (wsync md).length`, where
`c` is the round's start plus its store count): the barrier's instructions are no loads
(`mblk_bar2`, `wsync_ld`). -/
theorem ro_noLd {md n m a r c pc : ℕ} {I : ℕ → UInt8} (hr : r < 3) (ha : a < n)
    (hc : vst md rgZ roP roQ (roWa n) (rgRa n) a r + roP r a = c) (hq : roQ r a = 1)
    (h1 : c + (wsync md).length < pc) (h2 : pc < c + 1 + 2 * (wsync md).length) :
    ∀ addr size s sc, ((roL md n m I).instrs a)[pc]? ≠ some (.ld 1 addr size s sc) := by
  intro addr size s' sc' hl
  rw [show pc = vst md rgZ roP roQ (roWa n) (rgRa n) a r +
    (roP r a + (wsync md).length + roQ r a + (pc - c - (wsync md).length - 1)) by omega,
    ro_get ha hr (by omega), mblk_bar2 (by omega)] at hl
  cases hw' : (wsync md)[pc - c - (wsync md).length - 1]? with
  | none => rw [hw'] at hl; exact nomatch hl
  | some w =>
    rw [hw'] at hl
    cases w with
    | ld dst a b c d => exact wsync_ld hw'
    | _ => simp [regI] at hl

/-- **What the computing copy's run does, at the round program's map** (every `md` whose barrier
`wsync md` has an instruction, `n`, `m`, `I`, byte function `h`, launch, computing run `R` of
`cpL h md n m I`, Fence-SC order `sc`, equivalence `pos` of its events with the positions at
which each event is its position's step (`ccands_pos`), one source per byte, and synchronization
`s` at which `XValue` holds at `roF pos`): for each lane `i`, the last load reads the byte
`n + (n - 1 - i)` from the store of the lane `n - 1 - i` and returns `I (n - 1 - i)`, and the
output store writes `h (I (n - 1 - i))` at the byte `i`. As `ro_val`, with the registers of
`cregs`: the input load's reply is the initial byte (`creply_init`), kept in the register `1`
through the barrier (`cregs_keep_range`, `ro_noLd`) to the scratch store (`cstore_byte`), read by
the mirrored lane's last load (`creply_rf`), kept through the next barrier and mapped by `h` at
the output store. -/
theorem cp_key {md n m : ℕ} {I : ℕ → UInt8} {h : UInt8 → UInt8} {L : Launch}
    (hW : 0 < (wsync md).length) (R : CRun (cpL h md n m I) L) (sc : R.1.E → R.1.E → Prop)
    (pos : R.1.E ≃ InstrPos (roL md n m I))
    (hev : ∀ e, R.1.ev e = .step (pos e).1.1
      (creq (roL md n m I) (pos e).1.1 (pos e).1.2
        (cregs (cpL h md n m I) (pos e).1.1 (crep R pos (pos e).1.1) (pos e).1.2))
      (evReply (R.1.ev e)))
    (hu : ∀ w w' e ℓ, R.1.rf w e ℓ → R.1.rf w' e ℓ → w = w') {s : R.1.E → R.1.E → Prop}
    (hv : XValue (R.ccand sc) (roF pos) s) (i : Fin n) :
    R.1.rf (roF pos (roWr n i)) (roF pos (roRd n i)) (n + (n - 1 - i)) ∧
      creplyByte R (roF pos (roRd n i)) (n + (n - 1 - i)) = I (n - 1 - i) ∧
      cwriteByte R (roF pos (roSt n i)) i = h (I (n - 1 - i)) := by
  have hi : (i : ℕ) < n := i.2
  have hj : n - 1 - (i : ℕ) < n := by omega
  set W := (wsync md).length with hWdef
  have hpos : ∀ x, (pos (roF pos x)).1 =
      (vp md rgZ n 3 roP roQ (roWa n) (rgRa n) (n + m) x).1 :=
    fun x => by simp only [roF, Equiv.symm_trans_apply, Equiv.apply_symm_apply]; rfl
  obtain ⟨pLd, pWr, pRd, pSt⟩ := ro_pos md n m i
  have hLd := (hpos (roLd n i)).trans pLd
  have hWr := (hpos (roWr n i)).trans pWr
  have hRd := (hpos (roRd n i)).trans pRd
  have hSt := (hpos (roSt n i)).trans pSt
  obtain ⟨iLd, iWr, -, -⟩ := ro_instrs md n m I hj
  obtain ⟨-, -, iRd, iSt⟩ := ro_instrs md n m I hi
  have hcomp : ∀ a j, j ≠ 3 + 4 * W → ∀ regs, (cpL h md n m I).comp a j regs 1 = regs 1 :=
    fun a j hj' regs => by
      show mapAt h (3 + 4 * W) 1 a j regs 1 = regs 1
      rw [mapAt_keep hj']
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
  -- the input load's step
  have hevLd : R.1.ev (roF pos (roLd n i)) = .step (pos (roF pos (roLd n i))).1.1
      (.access [⟨false, n - 1 - i, 1, .weak, .cta, [], (pos (roF pos (roLd n i))).1.2⟩])
      (evReply (R.1.ev (roF pos (roLd n i)))) := by
    refine (hev _).trans ?_
    have hI : ((roL md n m I).instrs (pos (roF pos (roLd n i))).1.1)[(pos (roF pos
        (roLd n i))).1.2]? = some (.ld 1 (n - 1 - i) 1 .weak .cta) := by
      rw [hLd]; exact iLd
    simp only [creq, hI, request]
  have hevRd : R.1.ev (roF pos (roRd n i)) = .step (pos (roF pos (roRd n i))).1.1
      (.access [⟨false, n + (n - 1 - i), 1, .weak, .cta, [], (pos (roF pos (roRd n i))).1.2⟩])
      (evReply (R.1.ev (roF pos (roRd n i)))) := by
    refine (hev _).trans ?_
    have hI : ((roL md n m I).instrs (pos (roF pos (roRd n i))).1.1)[(pos (roF pos
        (roRd n i))).1.2]? = some (.ld 1 (n + (n - 1 - i)) 1 .weak .cta) := by
      rw [hRd]; exact iRd
    simp only [creq, hI, request]
  have hrd : (R.1.ev (roF pos (roLd n i))).Reads (n - 1 - i) := by
    rw [hevLd, reads_one]
    exact ⟨rfl, le_rfl, Nat.lt_succ_self _⟩
  have hinit : creplyByte R (roF pos (roLd n i)) (n - 1 - i) = I (n - 1 - i) :=
    creply_init R hrd hno
  -- the scratch store writes the input load's byte
  have hWb : cwriteByte R (roF pos (roWr n i)) (n + (n - 1 - i)) = I (n - 1 - i) := by
    have hb := cstore_byte (C := cpL h md n m I) R pos hev (e := roF pos (roWr n i))
      (addr := n + (n - 1 - i)) (r := 1) (k := 0) (s := .weak) (sc := .cta)
      (by show ((roL md n m I).instrs (pos (roF pos (roWr n i))).1.1)[(pos (roF pos
            (roWr n i))).1.2]? = _
          rw [hWr]; exact iWr) Nat.one_pos
    rw [Nat.add_zero] at hb
    rw [hb]
    show (cregs (cpL h md n m I) (pos (roF pos (roWr n i))).1.1
      (crep R pos (pos (roF pos (roWr n i))).1.1) (pos (roF pos (roWr n i))).1.2 1).getD 0 0 = _
    rw [hWr]
    show (cregs (cpL h md n m I) (n - 1 - i) (crep R pos (n - 1 - i)) (1 + 2 * W) 1).getD 0 0 = _
    rw [show 1 + 2 * W = W + 1 + W by omega, cregs_keep_range _ W (fun j h1 h2 => ro_noLd (r := 0) (c := 0) (by norm_num) hj
        (by simp [vst, roP]) (by simp [roQ]) (by omega) (by omega))
        (fun j h1 h2 => hcomp _ j (by omega)),
      cregs_ld_keep _ iLd (hcomp _ _ (by omega))]
    rw [show crep R pos (n - 1 - i) W = crep R pos (pos (roF pos (roLd n i))).1.1
      (pos (roF pos (roLd n i))).1.2 by rw [hLd]]
    erw [crep_at R pos (roF pos (roLd n i))]
    have hy := crep_byte R hevLd (n - 1 - i)
    simp only [Nat.sub_self] at hy
    rw [hy, hinit]
  have hrep : creplyByte R (roF pos (roRd n i)) (n + (n - 1 - i)) = I (n - 1 - i) := by
    rw [creply_rf R hrf, hWb]
  refine ⟨hrf, hrep, ?_⟩
  -- the output store writes `h` of the last load's byte
  have hb := cstore_byte (C := cpL h md n m I) R pos hev (e := roF pos (roSt n i))
    (addr := i) (r := 1) (k := 0) (s := .weak) (sc := .cta)
    (by show ((roL md n m I).instrs (pos (roF pos (roSt n i))).1.1)[(pos (roF pos
          (roSt n i))).1.2]? = _
        rw [hSt]; exact iSt) Nat.one_pos
  rw [Nat.add_zero] at hb
  rw [hb]
  show (cregs (cpL h md n m I) (pos (roF pos (roSt n i))).1.1
    (crep R pos (pos (roF pos (roSt n i))).1.1) (pos (roF pos (roSt n i))).1.2 1).getD 0 0 = _
  rw [hSt]
  have h10 : ∀ addr size s sc, ((roL md n m I).instrs i)[2 + 4 * W]? ≠
      some (.ld 1 addr size s sc) :=
    ro_noLd (r := 1) (c := 2 + 2 * W) (by norm_num) hi
      (by rw [ro_vst1]; show 1 + 2 * W + 1 = _; omega) (by simp [roQ]) (by omega) (by omega)
  show (cregs (cpL h md n m I) i (crep R pos i) (3 + 4 * W) 1).getD 0 0 = _
  rw [show 3 + 4 * W = 2 + 4 * W + 1 by omega]
  have hc : cregs (cpL h md n m I) i (crep R pos i) (2 + 4 * W + 1) 1 =
      [h ((cregs (cpL h md n m I) i (crep R pos i) (2 + 4 * W) 1).getD 0 0)] := by
    show mapAt h (3 + 4 * W) 1 i (2 + 4 * W + 1)
      (absorb (roL md n m I) i (2 + 4 * W + 1) (cregs (cpL h md n m I) i (crep R pos i)
        (2 + 4 * W)) (crep R pos i (2 + 4 * W))) 1 = _
    rw [show 2 + 4 * W + 1 = 3 + 4 * W by omega, mapAt_at,
      show 3 + 4 * W = 2 + 4 * W + 1 by omega, absorb_keep _ _ h10]
  rw [hc]
  show h _ = _
  congr 1
  rw [show 2 + 4 * W = 2 + 3 * W + 1 + (W - 1) by omega,
    cregs_keep_range _ (W - 1) (fun j h1 h2 => ro_noLd (r := 1) (c := 2 + 2 * W) (by norm_num) hi
        (by rw [ro_vst1]; show 1 + 2 * W + 1 = _; omega) (by simp [roQ]) (by omega) (by omega))
        (fun j h1 h2 => hcomp _ j (by omega)),
    cregs_ld_keep _ iRd (hcomp _ _ (by omega)),
    show crep R pos i (2 + 3 * W) = crep R pos (pos (roF pos (roRd n i))).1.1
      (pos (roF pos (roRd n i))).1.2 by rw [hRd]]
  erw [crep_at R pos (roF pos (roRd n i))]
  have hy := crep_byte R hevRd (n + (n - 1 - i))
  simp only [Nat.sub_self] at hy
  rw [hy, hrep]

/-- **The computing copy's runs PTX95 allows at an option or that are SC-consistent** (F1; every
`n`, `m`, `I`, byte function `h`, launch `L` at which `roL 1 n m I` is placed, computing run `R`
of `cpL h 1 n m I` and Fence-SC order `sc` at which PTX95 allows `R.ccand sc` at some option or it
is SC-consistent): an equivalence `pos` of the run's events with the positions of `roL 1 n m I`
preserving labels and program order (`ccands_pos`), at whose map `roF pos` the candidate embeds
`roR n` (`v_embed`), each barrier is a `Cand.BarSW` edge (`v_bar`), and for each lane `i` the
output store is at `(i, 11)`, the last load reads from the mirrored lane's store and returns
`I (n - 1 - i)`, and the output store writes `h (I (n - 1 - i))` at the byte `i` (`cp_key` at
`ptx95_round_value` or `sc_round_value`). -/
theorem cp_val {n m : ℕ} {I : ℕ → UInt8} {h : UInt8 → UInt8} {L : Launch}
    (hL : (roL 1 n m I).Placed L) (R : CRun (cpL h 1 n m I) L) (sc : R.1.E → R.1.E → Prop)
    (hX : (∃ o, (R.ccand sc).Allowed o) ∨ (R.ccand sc).SCConsistent) :
    ∃ pos : R.1.E ≃ InstrPos (roL 1 n m I), (∀ x, (R.ccand sc).lab x = posLabel _ (pos x)) ∧
      (∀ x y, (R.ccand sc).po x y ↔ (pos x).1.1 = (pos y).1.1 ∧ (pos x).1.2 < (pos y).1.2) ∧
      CandEmbeds (roR n) (R.ccand sc) (roF pos) ∧
      (∀ x y, (roR n).Bar x y → (R.ccand sc).BarSW (roF pos x) (roF pos y)) ∧
      ∀ i : Fin n, (pos (roF pos (roSt n i))).1 = ((i : ℕ), 11) ∧
        R.1.rf (roF pos (roWr n i)) (roF pos (roRd n i)) (n + (n - 1 - i)) ∧
        creplyByte R (roF pos (roRd n i)) (n + (n - 1 - i)) = I (n - 1 - i) ∧
        cwriteByte R (roF pos (roSt n i)) i = h (I (n - 1 - i)) := by
  obtain ⟨-, -, pos, hev, hlab, hpo, hrf, hu, -, -, -⟩ := ccands_pos hL R sc
  let pos : R.1.E ≃ InstrPos (roL 1 n m I) := pos
  obtain ⟨hlab', hpo', _, hvw, hg⟩ := reg_frame (P := roV 1 n m) (r := 1) (I := I) (X := R.ccand sc) pos hlab hpo
  have hE := v_embed (.inl rfl) _ hlab' hpo'
  have hbar := v_bar _ hlab'
  have hst : ∀ i : Fin n, (pos (roF pos (roSt n i))).1 = ((i : ℕ), 11) := fun i => by
    rw [show (pos (roF pos (roSt n i))).1 =
      (vp 1 rgZ n 3 roP roQ (roWa n) (rgRa n) (n + m) (roSt n i)).1 by
        simp only [roF, Equiv.symm_trans_apply, Equiv.apply_symm_apply]; rfl,
      (ro_pos 1 n m i).2.2.2]
    rfl
  rcases hX with ⟨o, hA⟩ | hS
  · exact ⟨pos, hlab, hpo, hE, hbar, fun i => ⟨hst i, cp_key (by decide) R sc pos hev hu
      (fun V rv wv init hrv hi y ℓ hy =>
        ptx95_round_value (roD n) hA hvw hg (fun w r ℓ h => (hrf w r ℓ h).2.2.2.2.1)
          (v_irrefl _ hlab' hpo' _) hE hbar rv wv init hrv hi hy) i⟩⟩
  · exact ⟨pos, hlab, hpo, hE, hbar, fun i => ⟨hst i, cp_key (by decide) R sc pos hev hu
      (fun V rv wv init hrv hi y ℓ hy => sc_round_value (roD n) hS hE hbar rv wv init hrv hi hy)
      i⟩⟩

/-- **The computing copy's runs the HSA model allows** (F1; every `n`, `m`, `I`, `h`, launch `L`
at which `roL 2 n m I` is placed, computing run `R` of `cpL h 2 n m I` and Fence-SC order `sc` at
which `R.ccand sc` is HSA-consistent): as `cp_val`, each barrier a `Cand.HsaBarSync` edge
(`v_hsa`), the output store at `(i, 19)` (`cp_key` at `amd_round_value`). -/
theorem cp_hsa {n m : ℕ} {I : ℕ → UInt8} {h : UInt8 → UInt8} {L : Launch}
    (hL : (roL 2 n m I).Placed L) (R : CRun (cpL h 2 n m I) L) (sc : R.1.E → R.1.E → Prop)
    (hX : (R.ccand sc).AMDConsistent) :
    ∃ pos : R.1.E ≃ InstrPos (roL 2 n m I), (∀ x, (R.ccand sc).lab x = posLabel _ (pos x)) ∧
      (∀ x y, (R.ccand sc).po x y ↔ (pos x).1.1 = (pos y).1.1 ∧ (pos x).1.2 < (pos y).1.2) ∧
      CandEmbeds (roR n) (R.ccand sc) (roF pos) ∧
      (∀ x y, (roR n).Bar x y → (R.ccand sc).HsaBarSync (roF pos x) (roF pos y)) ∧
      ∀ i : Fin n, (pos (roF pos (roSt n i))).1 = ((i : ℕ), 19) ∧
        R.1.rf (roF pos (roWr n i)) (roF pos (roRd n i)) (n + (n - 1 - i)) ∧
        creplyByte R (roF pos (roRd n i)) (n + (n - 1 - i)) = I (n - 1 - i) ∧
        cwriteByte R (roF pos (roSt n i)) i = h (I (n - 1 - i)) := by
  obtain ⟨-, -, pos, hev, hlab, hpo, hrf, hu, -, -, -⟩ := ccands_pos hL R sc
  let pos : R.1.E ≃ InstrPos (roL 2 n m I) := pos
  obtain ⟨hlab', hpo', _, -⟩ := reg_frame (P := roV 2 n m) (r := 1) (I := I) (X := R.ccand sc) pos hlab hpo
  have hE := v_embed (.inr rfl) _ hlab' hpo'
  have hbar := v_hsa _ hlab' hpo'
  have hst : ∀ i : Fin n, (pos (roF pos (roSt n i))).1 = ((i : ℕ), 19) := fun i => by
    rw [show (pos (roF pos (roSt n i))).1 =
      (vp 2 rgZ n 3 roP roQ (roWa n) (rgRa n) (n + m) (roSt n i)).1 by
        simp only [roF, Equiv.symm_trans_apply, Equiv.apply_symm_apply]; rfl,
      (ro_pos 2 n m i).2.2.2]
    rfl
  exact ⟨pos, hlab, hpo, hE, hbar, fun i => ⟨hst i, cp_key (by decide) R sc pos hev hu
    (fun V rv wv init hrv hi y ℓ hy =>
      amd_round_value (roD n) hX (fun w r ℓ h => (hrf w r ℓ h).2.2.2.2.1) hE hbar rv wv init hrv
        hi hy) i⟩⟩

/-- **The computing copy's output against TorchLean's copy** (F1; `copy_vendor`'s premises
without the scratch slots `hJ`: every arithmetic and reader of bytes, `n ≤ m`, `(b + 1) * n <
2 ^ 64`, inputs `xs` the reader returns at the lanes' threads, starting storage `junk`, `I`
holding `xs` at the input bytes, and TorchLean's output `out` of `copyB UInt8 n m`; every byte
function `h`, launch `L` at which `roL 1 n m I` is placed, computing run `R` of `cpL h 1 n m I` and
Fence-SC order `sc` at which PTX95 allows `R.ccand sc` at some option or it is SC-consistent): the
candidate terminates (`ro1_terminates` at `ccands_of_run`), and an equivalence `pos` preserves
labels and program order at which, for every lane `i`, the event `w` at `(i, 11)`, the output
store, is a write of the byte `i`, is reached (`Replay.Reached`), and writes the byte `h x`, where
`(outAddr n b i, x)` is TorchLean's output entry `i` (`cp_val`, `copy_all`), as `copy_vendor`'s
positive control with the store's byte computed. -/
theorem cp_out (A : TorchLean.Kernel.Arithmetic UInt8)
    (read : TorchLean.Kernel.Reader UInt8) {n m b : ℕ} (hm : n ≤ m) (h64 : (b + 1) * n < 2 ^ 64)
    (xs : ℕ → UInt8) (hx : ∀ ℓ < n, read 0 (TorchLean.Kernel.Block.thread n b ℓ) = .ok (xs ℓ))
    (junk : TorchLean.Kernel.Block.Shared UInt8) {I : ℕ → UInt8} (hI : ∀ ℓ < n, I ℓ = xs ℓ)
    {out : List (UInt64 × UInt8)} (ho : (copyB UInt8 n m).runBlock A read b junk = pure out)
    (h : UInt8 → UInt8) {L : Launch} (hL : (roL 1 n m I).Placed L) (R : CRun (cpL h 1 n m I) L)
    (sc : R.1.E → R.1.E → Prop)
    (hX : (∃ o, (R.ccand sc).Allowed o) ∨ (R.ccand sc).SCConsistent) :
    Frag.Terminates (R.ccand sc) ∧ ∃ pos : R.1.E ≃ InstrPos (roL 1 n m I),
      (∀ x, (R.ccand sc).lab x = posLabel _ (pos x)) ∧
      (∀ x y, (R.ccand sc).po x y ↔ (pos x).1.1 = (pos y).1.1 ∧ (pos x).1.2 < (pos y).1.2) ∧
      ∀ i : Fin n, ∃ w : R.1.E, (pos w).1 = ((i : ℕ), 11) ∧ ((R.ccand sc).lab w).IsWrite ∧
        ((R.ccand sc).lab w).Byte i ∧ Replay.Reached (R.ccand sc).PreservedRfBar w ∧ ∃ x,
        out[(i : ℕ)]? = some (outAddr n b i, x) ∧ cwriteByte R w i = h x := by
  have hrb := (copy_all A read (m := m) h64 xs hx junk).1
  rw [ite_eq_left hm] at hrb
  have hout : out = (List.range n).map
      fun ℓ => (TorchLean.Kernel.Block.thread n b ℓ, xs (n - 1 - ℓ)) := by
    rw [← copy_pure_inj (hrb.symm.trans ho)]
    exact copy_flatten _ _
  have hent : ∀ i : Fin n, out[(i : ℕ)]? = some (outAddr n b i, xs (n - 1 - i)) := fun i => by
    rw [hout, List.getElem?_map, List.getElem?_range i.2]
    rfl
  have hC : Cands (roL 1 n m I) L (R.ccand sc) := ccands_of_run hL R sc
  have hT := ro1_terminates hC
  obtain ⟨pos, hlab, hpo, hE, -, hv⟩ := cp_val hL R sc hX
  refine ⟨hT, pos, hlab, hpo, fun i => ?_⟩
  have hwr := (hE.wr (roF pos (roSt n i)) i).2 ⟨roSt n i, rfl, by rw [wloc_vwrE]; simp⟩
  refine ⟨roF pos (roSt n i), (hv i).1, hwr.1, hwr.2, hT _, xs (n - 1 - i), hent i, ?_⟩
  rw [(hv i).2.2.2, hI _ (by have := i.2; omega)]

/-- **`cp_out` at a size** (F1; every arithmetic over bytes; the reader `regRead`, the inputs the
thread indices as bytes, the starting storage `200` at every slot and the initial memory of the
inputs at the input bytes and `200` elsewhere; the byte function `(· + 1)`): at `n = 2`, `m = 2`,
block `0`, TorchLean stores an output `out`, and every run of `cpL (· + 1) 1 2 2 I` that PTX95
allows at some option or that is SC-consistent terminates and has an equivalence `pos` of its
events with the program's positions that preserves the labels and program order, at which each
lane `i`'s event at `(i, 11)` is a store to the byte `i`, is reached and writes `x + 1`, where
`(outAddr 2 0 i, x)` is `out`'s entry `i`. -/
example (A : TorchLean.Kernel.Arithmetic UInt8) :
    ∃ out, (copyB UInt8 2 2).runBlock A regRead 0 (fun _ _ => 200) = pure out ∧
      let I : ℕ → UInt8 := fun ℓ =>
        if ℓ < 2 then (TorchLean.Kernel.Block.thread 2 0 ℓ).toUInt8 else 200
      ∀ {L : Launch}, (roL 1 2 2 I).Placed L → ∀ (R : CRun (cpL (· + 1) 1 2 2 I) L)
        (sc : R.1.E → R.1.E → Prop), ((∃ o, (R.ccand sc).Allowed o) ∨ (R.ccand sc).SCConsistent) →
        Frag.Terminates (R.ccand sc) ∧ ∃ pos : R.1.E ≃ InstrPos (roL 1 2 2 I),
          (∀ x, (R.ccand sc).lab x = posLabel _ (pos x)) ∧
          (∀ x y, (R.ccand sc).po x y ↔ (pos x).1.1 = (pos y).1.1 ∧ (pos x).1.2 < (pos y).1.2) ∧
          ∀ i : Fin 2, ∃ w : R.1.E, (pos w).1 = ((i : ℕ), 11) ∧ ((R.ccand sc).lab w).IsWrite ∧
            ((R.ccand sc).lab w).Byte i ∧ Replay.Reached (R.ccand sc).PreservedRfBar w ∧ ∃ x,
            out[(i : ℕ)]? = some (outAddr 2 0 i, x) ∧ cwriteByte R w i = x + 1 := by
  have hrb := (copy_all A regRead (n := 2) (m := 2) (b := 0) (by norm_num)
    (fun ℓ => (TorchLean.Kernel.Block.thread 2 0 ℓ).toUInt8) (fun _ _ => rfl)
    (fun _ _ => (200 : UInt8))).1
  rw [ite_eq_left le_rfl] at hrb
  refine ⟨_, hrb, ?_⟩
  intro I L hL R sc hX
  exact cp_out A regRead le_rfl (by norm_num) _ (fun _ _ => rfl) _ (I := I)
    (fun ℓ hℓ => ite_eq_left hℓ) hrb (· + 1) hL R sc hX

/-- **`cp_hsa` at a size** (F1; every initial memory `I`, launch at which `roL 2 4 6 I` is placed,
computing run of `cpL (· * 3) 2 4 6 I` and HSA-consistent candidate): an equivalence `pos` of the
run's events with the program's positions that preserves the labels and program order, at which
each lane `i`'s event at `(i, 19)` is a store to the byte `i` and writes `I (4 - 1 - i) * 3`. -/
example {I : ℕ → UInt8} {L : Launch} (hL : (roL 2 4 6 I).Placed L)
    (R : CRun (cpL (· * 3) 2 4 6 I) L) (sc : R.1.E → R.1.E → Prop)
    (hX : (R.ccand sc).AMDConsistent) :
    ∃ pos : R.1.E ≃ InstrPos (roL 2 4 6 I), (∀ x, (R.ccand sc).lab x = posLabel _ (pos x)) ∧
      (∀ x y, (R.ccand sc).po x y ↔ (pos x).1.1 = (pos y).1.1 ∧ (pos x).1.2 < (pos y).1.2) ∧
      ∀ i : Fin 4, ∃ w : R.1.E, (pos w).1 = ((i : ℕ), 19) ∧ ((R.ccand sc).lab w).IsWrite ∧
        ((R.ccand sc).lab w).Byte i ∧ cwriteByte R w i = I (4 - 1 - i) * 3 := by
  obtain ⟨pos, hl, hp, hE, -, hv⟩ := cp_hsa hL R sc hX
  refine ⟨pos, hl, hp, fun i => ?_⟩
  have hwr := (hE.wr (roF pos (roSt 4 i)) i).2 ⟨roSt 4 i, rfl, by rw [wloc_vwrE]; simp⟩
  exact ⟨_, (hv i).1, hwr.1, hwr.2, (hv i).2.2.2⟩

/-- **`cp_val` at the computed candidate** (every `n`, `m`, `I`, byte function,
placed launch, computing run of `cpL h 1 n m I` and Fence-SC order at which the candidate at the
computed dependencies `R.dcand idOps sc` is PTX95-allowed at some option or SC-consistent): the
copy's compute step reads along `idOps` (`cpL_reads`), and each lane `i`'s output store writes
`h (I (n - 1 - i))` (`dcand_id`, `cp_val`). -/
example {n m : ℕ} {I : ℕ → UInt8} {h : UInt8 → UInt8} {L : Launch}
    (hL : (roL 1 n m I).Placed L) (R : CRun (cpL h 1 n m I) L) (sc : R.1.E → R.1.E → Prop)
    (hX : (∃ o, (R.dcand idOps sc).Allowed o) ∨ (R.dcand idOps sc).SCConsistent) :
    (cpL h 1 n m I).ReadsAlong idOps ∧
      ∀ i : Fin n, ∃ w : R.1.E, cwriteByte R w i = h (I (n - 1 - i)) := by
  rw [dcand_id] at hX
  obtain ⟨pos, -, -, -, -, hv⟩ := cp_val hL R sc hX
  exact ⟨cpL_reads h 1 n m I, fun i => ⟨_, (hv i).2.2.2⟩⟩

/-- **`cp_hsa` at the computed candidate** (every `n`, `m`, `I`, byte function,
placed launch, computing run of `cpL h 2 n m I` and Fence-SC order at which `R.dcand idOps sc` is
HSA-consistent): each lane `i`'s output store writes `h (I (n - 1 - i))` (`dcand_id`, `cp_hsa`). -/
example {n m : ℕ} {I : ℕ → UInt8} {h : UInt8 → UInt8} {L : Launch}
    (hL : (roL 2 n m I).Placed L) (R : CRun (cpL h 2 n m I) L) (sc : R.1.E → R.1.E → Prop)
    (hX : (R.dcand idOps sc).AMDConsistent) :
    ∀ i : Fin n, ∃ w : R.1.E, cwriteByte R w i = h (I (n - 1 - i)) := by
  rw [dcand_id] at hX
  obtain ⟨_, -, -, -, -, hv⟩ := cp_hsa hL R sc hX
  exact fun i => ⟨_, (hv i).2.2.2⟩

/-- **`cp_out` at the computed candidate** (`cp_out`'s data, every byte function,
placed launch, computing run of `cpL h 1 n m I` and Fence-SC order at which `R.dcand idOps sc` is
PTX95-allowed at some option or SC-consistent): the computed candidate terminates and each lane
`i`'s output store writes `h x`, `(outAddr n b i, x)` being TorchLean's output entry `i`
(`dcand_id`, `cp_out`). -/
example (A : TorchLean.Kernel.Arithmetic UInt8)
    (read : TorchLean.Kernel.Reader UInt8) {n m b : ℕ} (hm : n ≤ m) (h64 : (b + 1) * n < 2 ^ 64)
    (xs : ℕ → UInt8) (hx : ∀ ℓ < n, read 0 (TorchLean.Kernel.Block.thread n b ℓ) = .ok (xs ℓ))
    (junk : TorchLean.Kernel.Block.Shared UInt8) {I : ℕ → UInt8} (hI : ∀ ℓ < n, I ℓ = xs ℓ)
    {out : List (UInt64 × UInt8)} (ho : (copyB UInt8 n m).runBlock A read b junk = pure out)
    (h : UInt8 → UInt8) {L : Launch} (hL : (roL 1 n m I).Placed L) (R : CRun (cpL h 1 n m I) L)
    (sc : R.1.E → R.1.E → Prop)
    (hX : (∃ o, (R.dcand idOps sc).Allowed o) ∨ (R.dcand idOps sc).SCConsistent) :
    Frag.Terminates (R.dcand idOps sc) ∧ ∀ i : Fin n, ∃ (w : R.1.E) (x : UInt8),
      out[(i : ℕ)]? = some (outAddr n b i, x) ∧ cwriteByte R w i = h x := by
  rw [dcand_id] at hX ⊢
  obtain ⟨hT, _, -, -, hv⟩ := cp_out A read hm h64 xs hx junk hI ho h hL R sc hX
  refine ⟨hT, fun i => ?_⟩
  obtain ⟨w, -, -, -, -, x, h1, h2⟩ := hv i
  exact ⟨w, x, h1, h2⟩

/-- **The embedded run's computed candidate and bytes are the run's** (every fragment program,
launch, run and Fence-SC order): the step that changes nothing reads along `idOps`
(`ofLitmus_reads`), and the candidate at its dependencies and the bytes are the run's
(`toC_dcand`, `toC_bytes`). -/
example {P : Litmus} {L : Launch} (R : Run P L) (sc : R.1.E → R.1.E → Prop) :
    (CProg.ofLitmus P).ReadsAlong idOps ∧ R.toC.dcand idOps sc = R.cand sc ∧
      ∀ e ℓ, cwriteByte R.toC e ℓ = writeByte R e ℓ :=
  ⟨ofLitmus_reads P, toC_dcand R sc, fun e ℓ => (toC_bytes R e ℓ).1⟩

/-- **The computing copy's registers read only their last loads** (every byte
function, `md`, `n`, `m`, `I`, thread `a`, replies `y` and `y'`, position `k` and register `r`):
replies that agree at each position `p < k` whose load into `r` is the last before `k` give the
same register `r` at `k` (`cregs_congr` at `cpL_reads`, `cflow_id`). -/
example (h : UInt8 → UInt8) (md n m : ℕ) (I : ℕ → UInt8) (a : ℕ)
    (y y' : ℕ → Option (List UInt8)) (k r : ℕ)
    (hy : ∀ p, p < k → LoadsAt (roL md n m I) a p r →
      (∀ j, p < j → j < k → ¬ LoadsAt (roL md n m I) a j r) → y p = y' p) :
    cregs (cpL h md n m I) a y k r = cregs (cpL h md n m I) a y' k r :=
  cregs_congr (cpL_reads h md n m I) a k r fun p hp => by
    obtain ⟨h1, h2, h3⟩ := (cflow_id (roL md n m I) a k r p).1 hp
    exact hy p h1 h2 h3

end GPUCore.Par.Rounds.FragTest
