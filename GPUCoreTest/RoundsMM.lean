module

public import GPUCore.FragCompute
public import GPUCoreTest.RoundsStaged

/-! # A computing lane of TorchLean's staged matrix product (F1, B301)

GPUCoreTest/RoundsStaged.lean's `mm_val` gives each step read of the staged product the operand
value TorchLean's step sums (`Matmul.Staged.leftOf`, `rightOf`); what the step computes from them
is TorchLean's (`eval_step`). This module computes it on the machine's registers: a thread of a
computing fragment program (GPUCore/FragCompute.lean) whose compute step is `mmComp` folds the
bytes its loads return into the sums TorchLean's lane holds, at bytes (`UInt8`) and at every
arithmetic `A` of bytes.

* The lane layout (`o`, `K ≥ 258`): the round `ρ` starts at the position `o + ρ * K`; at the term
  `t < terms s ρ` the positions `o + ρ * K + 8 t + k`, `k < 8`, load into the register `1 + k`
  (`k < 4` the row `k`'s left operand, `k ≥ 4` the column `k - 4`'s right one). The registers
  `16 + σ` hold the round's partial sums and `32 + σ` the lane's sums, `σ < 16` (TorchLean's
  `laneTile` slots); the positions from `o + ρ * K + 258` on are the round's others (its stage
  stores and barrier).
* `mmComp`: at the round's start the partials are `zero`; after the eighth load of each term each
  partial is `A.fma` of its row's and column's bytes and itself (`blockDot`'s chain); at the offset
  `257` each sum is TorchLean's `updated` of itself and the partial. Nothing else changes.
* `mm_round_on` and `mm_lane_on` (every computing program, thread, replies, arithmetic, problem,
  `zero`, `start`, operand values, block, lane and layout whose thread's compute step is `mmComp`
  and whose loads are into the registers below `16` at the rounds' positions, with the layout's
  loads, and whose replies at the layout's loads are the operand values `MmVal` names): the sums
  registers at the start of the round `ρ ≤ rounds s` are TorchLean's
  `Matmul.Staged.sums A s zero start load b ℓ ρ`, by induction over the rounds from the start
  value, and within a round over the terms, so at `rounds s` each is `kernelEntry` of its row and
  column (`sums_rounds`), TorchLean's output entry; `mm_lane_store_on`: on a
  computing run (`crun_pos`), with the run's own replies (`crep`), the byte a store of the
  register `32 + σ` writes after the last round is that entry (`cstore_byte`). `mm_round`,
  `mm_lane`, `mm_lane_out` and `mm_lane_store` are their corollaries with the premises at every
  position, which force the start sums `0`.
* The start: `mm_seed` gives the start sums from a prologue that loads them into
  `32 + σ` before the rounds; `mmC` is a one-thread program with that prologue and the layout at
  every problem, and `mm_seeded` its output entries with the replies `mmReply` at every `start`,
  starting tensor and operands, every premise discharged; instances at `start = true` with the
  starting entries `7` at `mmS1` (one round) and `mmS2` (two rounds).

Not proved here (B301): a fragment program with this layout whose candidates embed the round
program `blkR` of the product (the premise on the replies then follows from `mm_val` through
`creply_rf`), and whose stage stores write the loaded operand bytes.
-/

@[expose] public section

namespace GPUCore.Par.Rounds.FragTest

open GPUCore GPUCore.Frag
open TorchLean.Kernel.Matmul.Staged (sums terms leftOf rightOf width updated laneTile)

-- TorchLean's round count of the staged product (`GPUCore.Par.Rounds.rounds` shadows the name)
local notation "mmRounds" => TorchLean.Kernel.Matmul.Staged.rounds

/-- The first byte of the register `r`, `0` when it is empty. -/
def regB (regs : ℕ → List UInt8) (r : ℕ) : UInt8 := (regs r).getD 0 0

/-- **The compute step of a lane of the staged product** (arithmetic `A` of bytes, problem `s`,
`zero`, `start`, layout start `o` and round width `K`), at the position `j` with the offset
`q = (j - o) % K` in the round `(j - o) / K`: at `q = 0` the partials `16 + σ` are `zero`; at
`q = 8 (t + 1)`, `t < terms s ρ`, each partial `16 + σ` is `A.fma` of the row register
`1 + σ / 4`, the column register `5 + σ % 4` and itself; at `q = 257` each sum `32 + σ` is
`updated A start ρ` of itself and its partial. -/
def mmComp (A : TorchLean.Kernel.Arithmetic UInt8) (s : TorchLean.Kernel.Matmul.Problem)
    (zero : UInt8) (start : Bool) (o K j : ℕ) (regs : ℕ → List UInt8) : ℕ → List UInt8 := fun r =>
  if o ≤ j ∧ (j - o) % K = 0 then
    if 16 ≤ r ∧ r < 32 then [zero] else regs r
  else if o ≤ j ∧ (j - o) % K % 8 = 0 ∧ (j - o) % K / 8 ≤ terms s ((j - o) / K) then
    if 16 ≤ r ∧ r < 32 then
      [A.fma (regB regs (1 + (r - 16) / 4)) (regB regs (5 + (r - 16) % 4)) (regB regs r)]
    else regs r
  else if o ≤ j ∧ (j - o) % K = 257 then
    if 32 ≤ r ∧ r < 48 then [updated A start ((j - o) / K) (regB regs r) (regB regs (r - 16))]
    else regs r
  else regs r

section Comp

variable {A : TorchLean.Kernel.Arithmetic UInt8} {s : TorchLean.Kernel.Matmul.Problem}
  {zero : UInt8} {start : Bool} {o K j : ℕ} {regs : ℕ → List UInt8} {r : ℕ}

/-- `mmComp` keeps the registers below `16`. -/
theorem mmComp_lo (hr : r < 16) : mmComp A s zero start o K j regs r = regs r := by
  unfold mmComp
  split_ifs <;> first | rfl | omega

/-- `mmComp` keeps the partials off the round's start and its terms' ends. -/
theorem mmComp_part (_h0 : (j - o) % K ≠ 0)
    (hf : ¬ ((j - o) % K % 8 = 0 ∧ (j - o) % K / 8 ≤ terms s ((j - o) / K))) (hr : 16 ≤ r)
    (hr' : r < 32) : mmComp A s zero start o K j regs r = regs r := by
  unfold mmComp
  split_ifs <;> first | rfl | omega

/-- `mmComp` keeps the sums off the offset `257`. -/
theorem mmComp_sum (hq : (j - o) % K ≠ 257) (hr : 32 ≤ r) :
    mmComp A s zero start o K j regs r = regs r := by
  unfold mmComp
  split_ifs <;> first | rfl | omega

/-- At a round's start `mmComp` sets the partials to `zero`. -/
theorem mmComp_zero (ho : o ≤ j) (hq : (j - o) % K = 0) (hr : 16 ≤ r) (hr' : r < 32) :
    mmComp A s zero start o K j regs r = [zero] := by
  unfold mmComp
  split_ifs <;> first | rfl | omega

/-- At a term's end `mmComp` adds the term's product to each partial (`A.fma`). -/
theorem mmComp_fma (ho : o ≤ j) (h0 : (j - o) % K ≠ 0) (h8 : (j - o) % K % 8 = 0)
    (ht : (j - o) % K / 8 ≤ terms s ((j - o) / K)) (hr : 16 ≤ r) (hr' : r < 32) :
    mmComp A s zero start o K j regs r =
      [A.fma (regB regs (1 + (r - 16) / 4)) (regB regs (5 + (r - 16) % 4)) (regB regs r)] := by
  unfold mmComp
  split_ifs <;> first | rfl | omega

/-- At the offset `257` `mmComp` updates each sum with its partial (`updated`). -/
theorem mmComp_upd (ho : o ≤ j) (hq : (j - o) % K = 257) (hr : 32 ≤ r) (hr' : r < 48) :
    mmComp A s zero start o K j regs r =
      [updated A start ((j - o) / K) (regB regs r) (regB regs (r - 16))] := by
  unfold mmComp
  split_ifs <;> first | rfl | omega

end Comp

/-- The registers at a position are the compute step's there (every program, thread, replies and
position). -/
theorem cregs_comp (C : CProg) (a : ℕ) (y : ℕ → Option (List UInt8)) (j : ℕ) :
    ∃ regs, cregs C a y j = C.comp a j regs := by
  cases j with
  | zero => exact ⟨_, rfl⟩
  | succ j => exact ⟨_, rfl⟩

/-- One more term of `blockDot` is one more fused multiply-add. -/
theorem blockDot_succ {β : Type} (f : β → β → β → β) (z : β) (u v : ℕ → β) (lo t : ℕ) :
    FloatLib.Numerics.BlockedDot.blockDot f z u v lo (lo + (t + 1)) =
      f (u (lo + t)) (v (lo + t)) (FloatLib.Numerics.BlockedDot.blockDot f z u v lo (lo + t)) := by
  simp only [FloatLib.Numerics.BlockedDot.blockDot, Nat.add_sub_cancel_left, List.range'_concat,
    List.foldl_append, List.foldl_cons, List.foldl_nil, Nat.one_mul]

/-- **One round of a computing lane of the staged product** (every computing program `C`, thread
`a`, replies `y`, arithmetic `A` of bytes, problem `s`, `zero`, `start`, operand values `load`,
block `b`, lane `ℓ`, layout `o`, `K ≥ 258`, and round `ρ` starting at `p0`; premises: `C`'s compute
step of `a` is `mmComp` at the round's positions `p0 ≤ j ≤ p0 + K`, `a` loads only into registers
below `16` at `p0 ≤ j < p0 + K` (no premise outside the round), loads into `1 + k` at
`p0 + 8 t + k` for each term `t < terms s ρ` and `k < 8`, and the replies there are the row's
`leftOf` and the column's `rightOf` at the term `ρ * width + t`): the sum `32 + σ` at `p0 + K` is
`updated A start ρ` of the sum at `p0` and of `blockDot A.fma zero` of the slot's row and column
over the round's terms, TorchLean's step of the round. -/
theorem mm_round_on {C : CProg} {a : ℕ} (y : ℕ → Option (List UInt8))
    (A : TorchLean.Kernel.Arithmetic UInt8) (s : TorchLean.Kernel.Matmul.Problem) (zero : UInt8)
    (start : Bool) (load : ℕ → UInt64 → UInt8) (b ℓ : ℕ) {o K p0 ρ : ℕ}
    (hC : ∀ j, p0 ≤ j → j ≤ p0 + K → ∀ regs, C.comp a j regs = mmComp A s zero start o K j regs)
    (hlo : ∀ j, p0 ≤ j → j < p0 + K → ∀ dst addr size sm sc,
      (C.prog.instrs a)[j]? = some (Instr.ld dst addr size sm sc) → dst < 16)
    (hK : 258 ≤ K) (hp : o ≤ p0)
    (hq : ∀ c ≤ K, (p0 + c - o) % K = c % K ∧ (c < K → (p0 + c - o) / K = ρ))
    (hld : ∀ t < terms s ρ, ∀ k < 8, ∃ addr size sm sc,
      (C.prog.instrs a)[p0 + 8 * t + k]? = some (Instr.ld (1 + k) addr size sm sc))
    (hrow : ∀ t < terms s ρ, ∀ i : Fin laneTile.rows,
      ((y (p0 + 8 * t + i)).getD []).getD 0 0 = leftOf s load b ℓ i (ρ * width + t))
    (hcol : ∀ t < terms s ρ, ∀ j : Fin laneTile.cols,
      ((y (p0 + 8 * t + 4 + j)).getD []).getD 0 0 = rightOf s load b ℓ j (ρ * width + t))
    (σ : Fin laneTile.slots) :
    regB (cregs C a y (p0 + K)) (32 + σ) =
      updated A start ρ (regB (cregs C a y p0) (32 + σ))
        (FloatLib.Numerics.BlockedDot.blockDot A.fma zero (leftOf s load b ℓ (laneTile.row σ))
          (rightOf s load b ℓ (laneTile.col σ)) (ρ * width) (ρ * width + terms s ρ)) := by
  have hT : terms s ρ ≤ 32 := by
    by_contra h
    exact absurd (mm_terms_lt (s := s) (ρ := ρ) (t := 32) (by omega)) (by omega)
  have hσ : (σ : ℕ) < 16 := σ.isLt
  -- the offsets in the round
  have hm : ∀ c < K, (p0 + c - o) % K = c := fun c hc => by
    rw [(hq c hc.le).1, Nat.mod_eq_of_lt hc]
  have hd : ∀ c < K, (p0 + c - o) / K = ρ := fun c hc => (hq c hc.le).2 hc
  -- no instruction of `a` loads into a register from `16` on
  have hnl : ∀ j, p0 ≤ j → j < p0 + K → ∀ r, 16 ≤ r → ∀ addr size sm sc,
      (C.prog.instrs a)[j]? ≠ some (Instr.ld r addr size sm sc) :=
    fun j h1 h2 r hr addr size sm sc he => absurd (hlo j h1 h2 r addr size sm sc he) (by omega)
  -- the registers below `16` at `j + 1` are the absorbed ones
  have hab : ∀ j, p0 ≤ j → j < p0 + K → ∀ r < 16,
      absorb C.prog a (j + 1) (cregs C a y j) (y j) r = cregs C a y (j + 1) r :=
    fun j h1 h2 r hr => by
      show _ = C.comp a (j + 1) _ r
      rw [hC (j + 1) (by omega) (by omega), mmComp_lo hr]
  -- after a term's loads, its registers hold the replies
  have hB : ∀ t < terms s ρ, ∀ k < 8,
      cregs C a y (p0 + 8 * t + 8) (1 + k) = (y (p0 + 8 * t + k)).getD [] := by
    intro t ht k hk
    obtain ⟨addr, size, sm, sc, hi⟩ := hld t ht k hk
    have hT8 : 8 * t + 8 ≤ 256 := by
      have := mm_terms_lt (s := s) (ρ := ρ) (t := t) ht
      omega
    have h1 := cregs_ld_keep (C := C) y hi
      (fun regs => by rw [hC (p0 + 8 * t + k + 1) (by omega) (by omega), mmComp_lo (by omega)])
    have h2 := cregs_keep_range (C := C) (a := a) (r := 1 + k) (j0 := p0 + 8 * t + k + 1) y
      (7 - k) (fun j hj1 hj2 addr' size' sm' sc' he => by
        obtain ⟨_, _, _, _, hi'⟩ := hld t ht (j - (p0 + 8 * t)) (by omega)
        rw [show p0 + 8 * t + (j - (p0 + 8 * t)) = j by omega, he] at hi'
        simp only [Option.some.injEq, GPUCore.Frag.Instr.ld.injEq] at hi'
        omega)
      (fun j hj1 hj2 regs => by rw [hC j (by omega) (by omega), mmComp_lo (by omega)])
    rw [show p0 + 8 * t + k + 1 + (7 - k) = p0 + 8 * t + 8 by omega] at h2
    rw [h2, h1]
  -- the partials after `t` terms
  have hpart : ∀ t ≤ terms s ρ, ∀ σ' : Fin laneTile.slots,
      regB (cregs C a y (p0 + 8 * t)) (16 + σ') =
        FloatLib.Numerics.BlockedDot.blockDot A.fma zero (leftOf s load b ℓ (laneTile.row σ'))
          (rightOf s load b ℓ (laneTile.col σ')) (ρ * width) (ρ * width + t) := by
    intro t ht
    induction t with
    | zero =>
      intro σ'
      have hσ' : (σ' : ℕ) < 16 := σ'.isLt
      obtain ⟨regs, hr⟩ := cregs_comp C a y p0
      unfold regB
      rw [Nat.mul_zero, Nat.add_zero, hr, hC p0 le_rfl (by omega),
        mmComp_zero hp (by have := hm 0 (by omega); rwa [Nat.add_zero] at this) (by omega)
          (by omega)]
      simp [FloatLib.Numerics.BlockedDot.blockDot]
    | succ t ih =>
      intro σ'
      have hσ' : (σ' : ℕ) < 16 := σ'.isLt
      have ht' : t < terms s ρ := by omega
      have e : p0 + 8 * (t + 1) = p0 + 8 * t + 7 + 1 := by omega
      have hc : (p0 + 8 * t + 7 + 1 - o) % K = 8 * t + 8 := by
        rw [show p0 + 8 * t + 7 + 1 = p0 + (8 * t + 8) by omega]; exact hm _ (by omega)
      have hc' : (p0 + 8 * t + 7 + 1 - o) / K = ρ := by
        rw [show p0 + 8 * t + 7 + 1 = p0 + (8 * t + 8) by omega]; exact hd _ (by omega)
      have hs : 16 + (σ' : ℕ) - 16 = σ' := by omega
      -- the absorbed registers before the term's end
      have hr1 : regB (absorb C.prog a (p0 + 8 * t + 7 + 1) (cregs C a y (p0 + 8 * t + 7))
          (y (p0 + 8 * t + 7))) (1 + (σ' : ℕ) / 4) =
          leftOf s load b ℓ (laneTile.row σ') (ρ * width + t) := by
        unfold regB
        rw [hab (p0 + 8 * t + 7) (by omega) (by omega) _ (by omega),
          show p0 + 8 * t + 7 + 1 = p0 + 8 * t + 8 by omega, hB t ht' _ (by omega)]
        exact hrow t ht' (laneTile.row σ')
      have hr2 : regB (absorb C.prog a (p0 + 8 * t + 7 + 1) (cregs C a y (p0 + 8 * t + 7))
          (y (p0 + 8 * t + 7))) (5 + (σ' : ℕ) % 4) =
          rightOf s load b ℓ (laneTile.col σ') (ρ * width + t) := by
        unfold regB
        rw [hab (p0 + 8 * t + 7) (by omega) (by omega) _ (by omega),
          show p0 + 8 * t + 7 + 1 = p0 + 8 * t + 8 by omega, show 5 + (σ' : ℕ) % 4 = 1 + (4 + (σ' : ℕ) % 4) by omega,
          hB t ht' _ (by omega), ← Nat.add_assoc]
        exact hcol t ht' (laneTile.col σ')
      have hp7 : regB (absorb C.prog a (p0 + 8 * t + 7 + 1) (cregs C a y (p0 + 8 * t + 7))
          (y (p0 + 8 * t + 7))) (16 + σ') = regB (cregs C a y (p0 + 8 * t)) (16 + σ') := by
        unfold regB
        rw [absorb_keep _ _ (hnl (p0 + 8 * t + 7) (by omega) (by omega) _ (by omega))]
        rw [cregs_keep_range (C := C) (a := a) (r := 16 + σ') (j0 := p0 + 8 * t) y 7
          (fun j hj1 hj2 => hnl j (by omega) (by omega) _ (by omega))
          (fun j hj1 hj2 regs => by
            rw [hC j (by omega) (by omega)]
            have h1 : (j - o) % K = j - p0 := by
              have := hm (j - p0) (by omega)
              rwa [show p0 + (j - p0) = j by omega] at this
            refine mmComp_part (by omega) (fun h => ?_) (by omega) (by omega)
            rw [h1] at h
            omega)]
      rw [e]
      show ((C.comp a _ _) (16 + (σ' : ℕ))).getD 0 0 = _
      rw [hC (p0 + 8 * t + 7 + 1) (by omega) (by omega), mmComp_fma (by omega) (by omega) (by omega) (by rw [hc, hc']; omega) (by omega)
        (by omega), List.getD_cons_zero, hs, hr1, hr2, hp7, ih (by omega) σ', blockDot_succ]
  -- the offsets and the round of the positions in the round
  have hm' : ∀ j, p0 ≤ j → j < p0 + K → (j - o) % K = j - p0 ∧ (j - o) / K = ρ := fun j h1 h2 => by
    have h := hm (j - p0) (by omega)
    have h' := hd (j - p0) (by omega)
    rw [show p0 + (j - p0) = j by omega] at h h'
    exact ⟨h, h'⟩
  have habk : ∀ j, p0 ≤ j → j < p0 + K → ∀ r, 16 ≤ r →
      regB (absorb C.prog a (j + 1) (cregs C a y j) (y j)) r = regB (cregs C a y j) r :=
    fun j h1 h2 r hr => by unfold regB; rw [absorb_keep _ _ (hnl _ h1 h2 _ hr)]
  -- the sum is kept up to the offset `256`
  have hsum0 : regB (cregs C a y (p0 + 256)) (32 + σ) = regB (cregs C a y p0) (32 + σ) := by
    unfold regB
    rw [cregs_keep_range (C := C) (a := a) (r := 32 + σ) (j0 := p0) y 256
      (fun j hj1 hj2 => hnl j (by omega) (by omega) _ (by omega))
      (fun j hj1 hj2 regs => by
        rw [hC j (by omega) (by omega)]; exact mmComp_sum (by rw [(hm' j (by omega) (by omega)).1]; omega) (by omega))]
  -- the partial is the round's `blockDot` up to the offset `256`
  have hpartE : regB (cregs C a y (p0 + 256)) (16 + σ) =
      FloatLib.Numerics.BlockedDot.blockDot A.fma zero (leftOf s load b ℓ (laneTile.row σ))
        (rightOf s load b ℓ (laneTile.col σ)) (ρ * width) (ρ * width + terms s ρ) := by
    rw [← hpart (terms s ρ) le_rfl σ]
    unfold regB
    rw [show p0 + 256 = p0 + 8 * terms s ρ + (256 - 8 * terms s ρ) by omega,
      cregs_keep_range (C := C) (a := a) (r := 16 + σ) (j0 := p0 + 8 * terms s ρ) y _
      (fun j hj1 hj2 => hnl j (by omega) (by omega) _ (by omega))
      (fun j hj1 hj2 regs => by
        rw [hC j (by omega) (by omega)]
        obtain ⟨h1, h2⟩ := hm' j (by omega) (by omega)
        exact mmComp_part (by rw [h1]; omega) (by rw [h1, h2]; omega) (by omega) (by omega))]
  -- the update at the offset `257`
  have hupd : regB (cregs C a y (p0 + 256 + 1)) (32 + σ) =
      updated A start ρ (regB (cregs C a y p0) (32 + σ))
        (FloatLib.Numerics.BlockedDot.blockDot A.fma zero (leftOf s load b ℓ (laneTile.row σ))
          (rightOf s load b ℓ (laneTile.col σ)) (ρ * width) (ρ * width + terms s ρ)) := by
    obtain ⟨h1, h2⟩ := hm' (p0 + 256 + 1) (by omega) (by omega)
    rw [show p0 + 256 + 1 - p0 = 257 by omega] at h1
    show ((C.comp a (p0 + 256 + 1) _) (32 + (σ : ℕ))).getD 0 0 = _
    rw [hC (p0 + 256 + 1) (by omega) (by omega), mmComp_upd (by omega) h1 (by omega) (by omega),
      List.getD_cons_zero, h2, show 32 + (σ : ℕ) - 16 = 16 + σ by omega,
      habk (p0 + 256) (by omega) (by omega) _ (by omega),
      habk (p0 + 256) (by omega) (by omega) _ (by omega), hsum0,
      hpartE]
  -- the sum is kept to the round's end
  have hfin : regB (cregs C a y (p0 + K)) (32 + σ) =
      regB (cregs C a y (p0 + 256 + 1)) (32 + σ) := by
    unfold regB
    rw [show p0 + K = p0 + 256 + 1 + (K - 257) by omega,
      cregs_keep_range (C := C) (a := a) (r := 32 + σ) (j0 := p0 + 256 + 1) y _
      (fun j hj1 hj2 => hnl j (by omega) (by omega) _ (by omega))
      (fun j hj1 hj2 regs => by
        rw [hC j (by omega) (by omega)]
        refine mmComp_sum ?_ (by omega)
        rcases Nat.lt_or_ge j (p0 + K) with hj | hj
        · rw [(hm' j (by omega) hj).1]; omega
        · rw [show j = p0 + K by omega, (hq K le_rfl).1, Nat.mod_self]; omega)]
  rw [hfin, hupd]

/-- **One round of a computing lane of the staged product** (`mm_round_on` with its premises at
every position): the compute step of `a` is `mmComp` everywhere and `a` loads only into registers
below `16`. -/
theorem mm_round {C : CProg} {a : ℕ} (y : ℕ → Option (List UInt8))
    (A : TorchLean.Kernel.Arithmetic UInt8) (s : TorchLean.Kernel.Matmul.Problem) (zero : UInt8)
    (start : Bool) (load : ℕ → UInt64 → UInt8) (b ℓ : ℕ) {o K p0 ρ : ℕ}
    (hC : ∀ j regs, C.comp a j regs = mmComp A s zero start o K j regs)
    (hlo : ∀ (j : ℕ) dst addr size sm sc,
      (C.prog.instrs a)[j]? = some (Instr.ld dst addr size sm sc) → dst < 16)
    (hK : 258 ≤ K) (hp : o ≤ p0)
    (hq : ∀ c ≤ K, (p0 + c - o) % K = c % K ∧ (c < K → (p0 + c - o) / K = ρ))
    (hld : ∀ t < terms s ρ, ∀ k < 8, ∃ addr size sm sc,
      (C.prog.instrs a)[p0 + 8 * t + k]? = some (Instr.ld (1 + k) addr size sm sc))
    (hrow : ∀ t < terms s ρ, ∀ i : Fin laneTile.rows,
      ((y (p0 + 8 * t + i)).getD []).getD 0 0 = leftOf s load b ℓ i (ρ * width + t))
    (hcol : ∀ t < terms s ρ, ∀ j : Fin laneTile.cols,
      ((y (p0 + 8 * t + 4 + j)).getD []).getD 0 0 = rightOf s load b ℓ j (ρ * width + t))
    (σ : Fin laneTile.slots) :
    regB (cregs C a y (p0 + K)) (32 + σ) =
      updated A start ρ (regB (cregs C a y p0) (32 + σ))
        (FloatLib.Numerics.BlockedDot.blockDot A.fma zero (leftOf s load b ℓ (laneTile.row σ))
          (rightOf s load b ℓ (laneTile.col σ)) (ρ * width) (ρ * width + terms s ρ)) :=
  mm_round_on y A s zero start load b ℓ (fun j _ _ regs => hC j regs) (fun j _ _ => hlo j) hK hp hq
    hld hrow hcol σ

/-- **The sums of a computing lane of the staged product are TorchLean's** (every
computing program `C`, thread `a`, replies `y`, arithmetic `A` of bytes, problem `s`, `zero`,
`start`, operand values `load`, block `b`, lane `ℓ`, layout `o` and `K ≥ 258`; premises only on
the rounds' positions: `C`'s compute step of `a` is `mmComp` at `o ≤ j ≤ o + rounds s * K`, `a`
loads only into registers below `16` at `o ≤ j < o + rounds s * K`, and at each round `ρ < rounds s`,
term `t < terms s ρ` and `k < 8` loads into `1 + k` at `o + ρ * K + 8 t + k`, the replies being the
row's `leftOf` and the column's `rightOf` at the term `ρ * width + t` (what `MmVal` gives each step
read), and the sums at `o` are TorchLean's start sums, which the positions before `o` may load,
`mm_seed`): at the start of each round `ρ ≤ rounds s`
the register `32 + σ` holds `Matmul.Staged.sums A s zero start load b ℓ ρ σ`, TorchLean's lane
state, by induction over the rounds (`mm_round`). -/
theorem mm_lane_on {C : CProg} {a : ℕ} (y : ℕ → Option (List UInt8))
    (A : TorchLean.Kernel.Arithmetic UInt8) (s : TorchLean.Kernel.Matmul.Problem) (zero : UInt8)
    (start : Bool) (load : ℕ → UInt64 → UInt8) (b ℓ : ℕ) {o K : ℕ}
    (hC : ∀ j, o ≤ j → j ≤ o + mmRounds s * K → ∀ regs,
      C.comp a j regs = mmComp A s zero start o K j regs)
    (hlo : ∀ j, o ≤ j → j < o + mmRounds s * K → ∀ dst addr size sm sc,
      (C.prog.instrs a)[j]? = some (Instr.ld dst addr size sm sc) → dst < 16)
    (hK : 258 ≤ K)
    (hld : ∀ ρ < mmRounds s, ∀ t < terms s ρ, ∀ k < 8, ∃ addr size sm sc,
      (C.prog.instrs a)[o + ρ * K + 8 * t + k]? = some (Instr.ld (1 + k) addr size sm sc))
    (hrow : ∀ ρ < mmRounds s, ∀ t < terms s ρ, ∀ i : Fin laneTile.rows,
      ((y (o + ρ * K + 8 * t + i)).getD []).getD 0 0 = leftOf s load b ℓ i (ρ * width + t))
    (hcol : ∀ ρ < mmRounds s, ∀ t < terms s ρ, ∀ j : Fin laneTile.cols,
      ((y (o + ρ * K + 8 * t + 4 + j)).getD []).getD 0 0 = rightOf s load b ℓ j (ρ * width + t))
    (h0 : ∀ σ : Fin laneTile.slots,
      regB (cregs C a y o) (32 + σ) = sums A s zero start load b ℓ 0 σ) :
    ∀ ρ ≤ mmRounds s, ∀ σ : Fin laneTile.slots,
      regB (cregs C a y (o + ρ * K)) (32 + σ) = sums A s zero start load b ℓ ρ σ := by
  intro ρ
  induction ρ with
  | zero =>
    intro _ σ
    rw [Nat.zero_mul, Nat.add_zero]
    exact h0 σ
  | succ ρ ih =>
    intro hρ σ
    have hq : ∀ c ≤ K, (o + ρ * K + c - o) % K = c % K ∧
        (c < K → (o + ρ * K + c - o) / K = ρ) := by
      intro c _
      rw [Nat.add_assoc, Nat.add_sub_cancel_left, Nat.add_comm (ρ * K) c,
        Nat.add_mul_mod_self_right]
      refine ⟨rfl, fun hc' => ?_⟩
      rw [Nat.add_mul_div_right _ _ (by omega), Nat.div_eq_of_lt hc', Nat.zero_add]
    have hRK : o + ρ * K + K ≤ o + mmRounds s * K := by
      have := Nat.mul_le_mul_right K (show ρ + 1 ≤ mmRounds s by omega)
      rw [Nat.add_mul, Nat.one_mul] at this
      omega
    rw [show o + (ρ + 1) * K = o + ρ * K + K by rw [Nat.add_mul, Nat.one_mul, Nat.add_assoc],
      mm_round_on y A s zero start load b ℓ (fun j h1 h2 => hC j (by omega) (by omega))
        (fun j h1 h2 => hlo j (by omega) (by omega)) hK (Nat.le_add_right _ _) hq
        (hld ρ (by omega)) (hrow ρ (by omega)) (hcol ρ (by omega)) σ, ih (by omega) σ]
    rfl

/-- **The sums of a computing lane of the staged product are TorchLean's** (`mm_lane_on` with its
premises at every position): the compute step of `a` is `mmComp` everywhere and `a` loads only
into registers below `16`, so the sums at `o` are the empty registers' first bytes (`0`), and
`h0` holds only when TorchLean's start sums are `0`. -/
theorem mm_lane {C : CProg} {a : ℕ} (y : ℕ → Option (List UInt8))
    (A : TorchLean.Kernel.Arithmetic UInt8) (s : TorchLean.Kernel.Matmul.Problem) (zero : UInt8)
    (start : Bool) (load : ℕ → UInt64 → UInt8) (b ℓ : ℕ) {o K : ℕ}
    (hC : ∀ j regs, C.comp a j regs = mmComp A s zero start o K j regs)
    (hlo : ∀ (j : ℕ) dst addr size sm sc,
      (C.prog.instrs a)[j]? = some (Instr.ld dst addr size sm sc) → dst < 16)
    (hK : 258 ≤ K)
    (hld : ∀ ρ < mmRounds s, ∀ t < terms s ρ, ∀ k < 8, ∃ addr size sm sc,
      (C.prog.instrs a)[o + ρ * K + 8 * t + k]? = some (Instr.ld (1 + k) addr size sm sc))
    (hrow : ∀ ρ < mmRounds s, ∀ t < terms s ρ, ∀ i : Fin laneTile.rows,
      ((y (o + ρ * K + 8 * t + i)).getD []).getD 0 0 = leftOf s load b ℓ i (ρ * width + t))
    (hcol : ∀ ρ < mmRounds s, ∀ t < terms s ρ, ∀ j : Fin laneTile.cols,
      ((y (o + ρ * K + 8 * t + 4 + j)).getD []).getD 0 0 = rightOf s load b ℓ j (ρ * width + t))
    (h0 : ∀ σ : Fin laneTile.slots,
      regB (cregs C a y o) (32 + σ) = sums A s zero start load b ℓ 0 σ) :
    ∀ ρ ≤ mmRounds s, ∀ σ : Fin laneTile.slots,
      regB (cregs C a y (o + ρ * K)) (32 + σ) = sums A s zero start load b ℓ ρ σ :=
  mm_lane_on y A s zero start load b ℓ (fun j _ _ regs => hC j regs) (fun j _ _ => hlo j) hK hld
    hrow hcol h0

/-- **A computing lane of the staged product ends with TorchLean's output entries** (`mm_lane`'s
premises, which hold only when TorchLean's start sums are `0`; `mm_lane_on` and
`sums_rounds` give the entries at every start): after the last round, at `o + rounds s * K`, the register `32 + σ` holds `kernelEntry`
of the slot's row and column over the problem's `k` terms in blocks of `width`, from the start
value when `start` is set (TorchLean's `sums_rounds`), the entry TorchLean's `runBlock` stores. -/
theorem mm_lane_out {C : CProg} {a : ℕ} (y : ℕ → Option (List UInt8))
    (A : TorchLean.Kernel.Arithmetic UInt8) (s : TorchLean.Kernel.Matmul.Problem) (zero : UInt8)
    (start : Bool) (load : ℕ → UInt64 → UInt8) (b ℓ : ℕ) {o K : ℕ}
    (hC : ∀ j regs, C.comp a j regs = mmComp A s zero start o K j regs)
    (hlo : ∀ (j : ℕ) dst addr size sm sc,
      (C.prog.instrs a)[j]? = some (Instr.ld dst addr size sm sc) → dst < 16)
    (hK : 258 ≤ K)
    (hld : ∀ ρ < mmRounds s, ∀ t < terms s ρ, ∀ k < 8, ∃ addr size sm sc,
      (C.prog.instrs a)[o + ρ * K + 8 * t + k]? = some (Instr.ld (1 + k) addr size sm sc))
    (hrow : ∀ ρ < mmRounds s, ∀ t < terms s ρ, ∀ i : Fin laneTile.rows,
      ((y (o + ρ * K + 8 * t + i)).getD []).getD 0 0 = leftOf s load b ℓ i (ρ * width + t))
    (hcol : ∀ ρ < mmRounds s, ∀ t < terms s ρ, ∀ j : Fin laneTile.cols,
      ((y (o + ρ * K + 8 * t + 4 + j)).getD []).getD 0 0 = rightOf s load b ℓ j (ρ * width + t))
    (h0 : ∀ σ : Fin laneTile.slots,
      regB (cregs C a y o) (32 + σ) = sums A s zero start load b ℓ 0 σ)
    (σ : Fin laneTile.slots) :
    regB (cregs C a y (o + mmRounds s * K)) (32 + σ) =
      FloatLib.Numerics.BlockedDot.kernelEntry A.fma (A.binary .add) zero
        (leftOf s load b ℓ (laneTile.row σ)) (rightOf s load b ℓ (laneTile.col σ)) width s.k
        (if start then
          some (load 2 (TorchLean.Kernel.Matmul.Staged.startAt s b ℓ (laneTile.row σ)
            (laneTile.col σ)).toUInt64)
        else none) :=
  (mm_lane y A s zero start load b ℓ hC hlo hK hld hrow hcol h0 _ le_rfl σ).trans
    (TorchLean.Kernel.Matmul.Staged.sums_rounds A zero start load b ℓ σ)

/-- **A computing run's store of a lane's sum writes TorchLean's output entry** (every computing
program `C`, launch, run `R`, `pos` and `hev` as `crun_pos` gives them, and `mm_lane_on`'s
premises at the replies `crep R pos a` of the run's events at the thread `a`'s positions, the
compute and load premises up to the store's position; an event `e` at the position
`o + rounds s * K + c`, `c ≤ 256`, whose instruction stores the register `32 + σ` at `addr`): the
byte `e` writes at `addr` is `kernelEntry` of the slot's row and column (`mm_lane_on`,
`sums_rounds`, `cstore_byte`). -/
theorem mm_lane_store_on {C : CProg} {L : Launch} (R : CRun C L) (pos : R.1.E ≃ InstrPos C.prog)
    (hev : ∀ e, R.1.ev e = .step (pos e).1.1
      (creq C.prog (pos e).1.1 (pos e).1.2
        (cregs C (pos e).1.1 (crep R pos (pos e).1.1) (pos e).1.2))
      (evReply (R.1.ev e)))
    (A : TorchLean.Kernel.Arithmetic UInt8) (s : TorchLean.Kernel.Matmul.Problem) (zero : UInt8)
    (start : Bool) (load : ℕ → UInt64 → UInt8) (b ℓ : ℕ) {a o K c : ℕ}
    (hC : ∀ j, o ≤ j → j ≤ o + mmRounds s * K + c → ∀ regs,
      C.comp a j regs = mmComp A s zero start o K j regs)
    (hlo : ∀ j, o ≤ j → j < o + mmRounds s * K + c → ∀ dst addr size sm sc,
      (C.prog.instrs a)[j]? = some (Instr.ld dst addr size sm sc) → dst < 16)
    (hK : 258 ≤ K)
    (hld : ∀ ρ < mmRounds s, ∀ t < terms s ρ, ∀ k < 8, ∃ addr size sm sc,
      (C.prog.instrs a)[o + ρ * K + 8 * t + k]? = some (Instr.ld (1 + k) addr size sm sc))
    (hrow : ∀ ρ < mmRounds s, ∀ t < terms s ρ, ∀ i : Fin laneTile.rows,
      ((crep R pos a (o + ρ * K + 8 * t + i)).getD []).getD 0 0 =
        leftOf s load b ℓ i (ρ * width + t))
    (hcol : ∀ ρ < mmRounds s, ∀ t < terms s ρ, ∀ j : Fin laneTile.cols,
      ((crep R pos a (o + ρ * K + 8 * t + 4 + j)).getD []).getD 0 0 =
        rightOf s load b ℓ j (ρ * width + t))
    (h0 : ∀ σ : Fin laneTile.slots,
      regB (cregs C a (crep R pos a) o) (32 + σ) = sums A s zero start load b ℓ 0 σ)
    {e : R.1.E} {addr size : ℕ} {sm : PTX.Sem} {sc : PTX.Scope} (σ : Fin laneTile.slots)
    (hp : (pos e).1 = (a, o + mmRounds s * K + c)) (hc : c ≤ 256) (hs : 0 < size)
    (hi : (C.prog.instrs a)[o + mmRounds s * K + c]? =
      some (.st addr size (.reg (32 + σ)) sm sc)) :
    cwriteByte R e addr =
      FloatLib.Numerics.BlockedDot.kernelEntry A.fma (A.binary .add) zero
        (leftOf s load b ℓ (laneTile.row σ)) (rightOf s load b ℓ (laneTile.col σ)) width s.k
        (if start then
          some (load 2 (TorchLean.Kernel.Matmul.Staged.startAt s b ℓ (laneTile.row σ)
            (laneTile.col σ)).toUInt64)
        else none) := by
  have h1 : (pos e).1.1 = a := congrArg Prod.fst hp
  have h2 : (pos e).1.2 = o + mmRounds s * K + c := congrArg Prod.snd hp
  have hw := cstore_byte R pos hev (e := e) (by rw [h1, h2]; exact hi) hs
  rw [Nat.add_zero, h1, h2] at hw
  have hk := cregs_keep_range (C := C) (a := a) (r := 32 + σ) (j0 := o + mmRounds s * K)
    (crep R pos a) c
    (fun j hj1 hj2 addr' size' sm' sc' he =>
      absurd (hlo j (by omega) (by omega) _ addr' size' sm' sc' he) (by omega))
    (fun j hj1 hj2 regs => by
      rw [hC j (by omega) (by omega)]
      refine mmComp_sum ?_ (by omega)
      have e1 : j - o = (j - (o + mmRounds s * K)) + mmRounds s * K := by omega
      rw [e1, Nat.add_mul_mod_self_right, Nat.mod_eq_of_lt (by omega)]
      omega)
  rw [hw, hk]
  exact (mm_lane_on (crep R pos a) A s zero start load b ℓ
    (fun j h1 h2 => hC j h1 (by omega)) (fun j h1 h2 => hlo j h1 (by omega)) hK hld hrow hcol h0 _
    le_rfl σ).trans (TorchLean.Kernel.Matmul.Staged.sums_rounds A zero start load b ℓ σ)

/-- **A computing run's store of a lane's sum writes TorchLean's output entry** (`mm_lane_store_on`
with its premises at every position, which, as `mm_lane`'s, hold only when TorchLean's start sums
are `0`). -/
theorem mm_lane_store {C : CProg} {L : Launch} (R : CRun C L) (pos : R.1.E ≃ InstrPos C.prog)
    (hev : ∀ e, R.1.ev e = .step (pos e).1.1
      (creq C.prog (pos e).1.1 (pos e).1.2
        (cregs C (pos e).1.1 (crep R pos (pos e).1.1) (pos e).1.2))
      (evReply (R.1.ev e)))
    (A : TorchLean.Kernel.Arithmetic UInt8) (s : TorchLean.Kernel.Matmul.Problem) (zero : UInt8)
    (start : Bool) (load : ℕ → UInt64 → UInt8) (b ℓ : ℕ) {a o K : ℕ}
    (hC : ∀ j regs, C.comp a j regs = mmComp A s zero start o K j regs)
    (hlo : ∀ (j : ℕ) dst addr size sm sc,
      (C.prog.instrs a)[j]? = some (Instr.ld dst addr size sm sc) → dst < 16)
    (hK : 258 ≤ K)
    (hld : ∀ ρ < mmRounds s, ∀ t < terms s ρ, ∀ k < 8, ∃ addr size sm sc,
      (C.prog.instrs a)[o + ρ * K + 8 * t + k]? = some (Instr.ld (1 + k) addr size sm sc))
    (hrow : ∀ ρ < mmRounds s, ∀ t < terms s ρ, ∀ i : Fin laneTile.rows,
      ((crep R pos a (o + ρ * K + 8 * t + i)).getD []).getD 0 0 =
        leftOf s load b ℓ i (ρ * width + t))
    (hcol : ∀ ρ < mmRounds s, ∀ t < terms s ρ, ∀ j : Fin laneTile.cols,
      ((crep R pos a (o + ρ * K + 8 * t + 4 + j)).getD []).getD 0 0 =
        rightOf s load b ℓ j (ρ * width + t))
    (h0 : ∀ σ : Fin laneTile.slots,
      regB (cregs C a (crep R pos a) o) (32 + σ) = sums A s zero start load b ℓ 0 σ)
    {e : R.1.E} {c addr size : ℕ} {sm : PTX.Sem} {sc : PTX.Scope} (σ : Fin laneTile.slots)
    (hp : (pos e).1 = (a, o + mmRounds s * K + c)) (hc : c ≤ 256) (hs : 0 < size)
    (hi : (C.prog.instrs a)[o + mmRounds s * K + c]? =
      some (.st addr size (.reg (32 + σ)) sm sc)) :
    cwriteByte R e addr =
      FloatLib.Numerics.BlockedDot.kernelEntry A.fma (A.binary .add) zero
        (leftOf s load b ℓ (laneTile.row σ)) (rightOf s load b ℓ (laneTile.col σ)) width s.k
        (if start then
          some (load 2 (TorchLean.Kernel.Matmul.Staged.startAt s b ℓ (laneTile.row σ)
            (laneTile.col σ)).toUInt64)
        else none) :=
  mm_lane_store_on R pos hev A s zero start load b ℓ (fun j _ _ regs => hC j regs)
    (fun j _ _ => hlo j) hK hld hrow hcol h0 σ hp hc hs hi

/-- **`mm_lane_out` at the two problem shapes of `mm_insts`**: at `mmS1` (one round) the lane's
entries are in its sums registers at `o + K`, at `mmS2` (two rounds) at `o + 2 * K`. -/
example {C : CProg} {a : ℕ} (y : ℕ → Option (List UInt8)) (A : TorchLean.Kernel.Arithmetic UInt8)
    (zero : UInt8) (load : ℕ → UInt64 → UInt8) (b ℓ : ℕ) {o K : ℕ} (hK : 258 ≤ K)
    (hlo : ∀ (j : ℕ) dst addr size sm sc,
      (C.prog.instrs a)[j]? = some (Instr.ld dst addr size sm sc) → dst < 16)
    (σ : Fin laneTile.slots) :
    ((∀ j regs, C.comp a j regs = mmComp A mmS1 zero false o K j regs) →
      (∀ ρ < mmRounds mmS1, ∀ t < terms mmS1 ρ, ∀ k < 8, ∃ addr size sm sc,
        (C.prog.instrs a)[o + ρ * K + 8 * t + k]? = some (Instr.ld (1 + k) addr size sm sc)) →
      (∀ ρ < mmRounds mmS1, ∀ t < terms mmS1 ρ, ∀ i : Fin laneTile.rows,
        ((y (o + ρ * K + 8 * t + i)).getD []).getD 0 0 = leftOf mmS1 load b ℓ i (ρ * width + t)) →
      (∀ ρ < mmRounds mmS1, ∀ t < terms mmS1 ρ, ∀ j : Fin laneTile.cols,
        ((y (o + ρ * K + 8 * t + 4 + j)).getD []).getD 0 0 =
          rightOf mmS1 load b ℓ j (ρ * width + t)) →
      (∀ σ : Fin laneTile.slots, regB (cregs C a y o) (32 + σ) = zero) →
      regB (cregs C a y (o + K)) (32 + σ) =
        FloatLib.Numerics.BlockedDot.kernelEntry A.fma (A.binary .add) zero
          (leftOf mmS1 load b ℓ (laneTile.row σ)) (rightOf mmS1 load b ℓ (laneTile.col σ)) width
          mmS1.k none) ∧
    ((∀ j regs, C.comp a j regs = mmComp A mmS2 zero false o K j regs) →
      (∀ ρ < mmRounds mmS2, ∀ t < terms mmS2 ρ, ∀ k < 8, ∃ addr size sm sc,
        (C.prog.instrs a)[o + ρ * K + 8 * t + k]? = some (Instr.ld (1 + k) addr size sm sc)) →
      (∀ ρ < mmRounds mmS2, ∀ t < terms mmS2 ρ, ∀ i : Fin laneTile.rows,
        ((y (o + ρ * K + 8 * t + i)).getD []).getD 0 0 = leftOf mmS2 load b ℓ i (ρ * width + t)) →
      (∀ ρ < mmRounds mmS2, ∀ t < terms mmS2 ρ, ∀ j : Fin laneTile.cols,
        ((y (o + ρ * K + 8 * t + 4 + j)).getD []).getD 0 0 =
          rightOf mmS2 load b ℓ j (ρ * width + t)) →
      (∀ σ : Fin laneTile.slots, regB (cregs C a y o) (32 + σ) = zero) →
      regB (cregs C a y (o + 2 * K)) (32 + σ) =
        FloatLib.Numerics.BlockedDot.kernelEntry A.fma (A.binary .add) zero
          (leftOf mmS2 load b ℓ (laneTile.row σ)) (rightOf mmS2 load b ℓ (laneTile.col σ)) width
          mmS2.k none) := by
  have r1 : mmRounds mmS1 = 1 := by decide
  have r2 : mmRounds mmS2 = 2 := by decide
  refine ⟨fun hC hld hrow hcol h0 => ?_, fun hC hld hrow hcol h0 => ?_⟩
  · have := mm_lane_out y A mmS1 zero false load b ℓ hC hlo hK hld hrow hcol h0 σ
    rwa [r1, Nat.one_mul] at this
  · have := mm_lane_out y A mmS2 zero false load b ℓ hC hlo hK hld hrow hcol h0 σ
    rwa [r2] at this

/-- **`mm_round` at a lane's first round** (every computing program, thread, replies, arithmetic,
problem, `zero`, `start`, operand values, block, lane and layout `o`, `K ≥ 258` with `mm_round`'s
premises at `p0 = o`, `ρ = 0`): the sum `32 + σ` at `o + K` is TorchLean's update of the sum at
`o` by the first round's terms. -/
example {C : CProg} {a : ℕ} (y : ℕ → Option (List UInt8)) (A : TorchLean.Kernel.Arithmetic UInt8)
    (s : TorchLean.Kernel.Matmul.Problem) (zero : UInt8) (start : Bool)
    (load : ℕ → UInt64 → UInt8) (b ℓ : ℕ) {o K : ℕ}
    (hC : ∀ j regs, C.comp a j regs = mmComp A s zero start o K j regs)
    (hlo : ∀ (j : ℕ) dst addr size sm sc,
      (C.prog.instrs a)[j]? = some (Instr.ld dst addr size sm sc) → dst < 16)
    (hK : 258 ≤ K)
    (hld : ∀ t < terms s 0, ∀ k < 8, ∃ addr size sm sc,
      (C.prog.instrs a)[o + 8 * t + k]? = some (Instr.ld (1 + k) addr size sm sc))
    (hrow : ∀ t < terms s 0, ∀ i : Fin laneTile.rows,
      ((y (o + 8 * t + i)).getD []).getD 0 0 = leftOf s load b ℓ i (0 * width + t))
    (hcol : ∀ t < terms s 0, ∀ j : Fin laneTile.cols,
      ((y (o + 8 * t + 4 + j)).getD []).getD 0 0 = rightOf s load b ℓ j (0 * width + t))
    (σ : Fin laneTile.slots) :
    regB (cregs C a y (o + K)) (32 + σ) =
      updated A start 0 (regB (cregs C a y o) (32 + σ))
        (FloatLib.Numerics.BlockedDot.blockDot A.fma zero (leftOf s load b ℓ (laneTile.row σ))
          (rightOf s load b ℓ (laneTile.col σ)) (0 * width) (0 * width + terms s 0)) :=
  mm_round y A s zero start load b ℓ hC hlo hK le_rfl
    (fun c _ => ⟨by rw [Nat.add_sub_cancel_left],
      fun hc => by rw [Nat.add_sub_cancel_left, Nat.div_eq_of_lt hc]⟩) hld hrow hcol σ

/-! ### A prologue seeds the sums

`mm_lane_on`'s premises are on the rounds' positions only, so the positions before `o` may load
TorchLean's start sums into the registers `32 + σ` (`mm_seed`); `mmC` is such a program at every
problem, and `mm_seeded` its output entries at every `start`, starting tensor and operands. -/

/-- **A prologue's load seeds a register** (every computing program `C`, thread `a`, replies `y`,
register `r` and positions `p < o` such that the instruction at `p` loads into `r`, none at
`p < j < o` loads into `r`, and the compute steps at `p < j ≤ o` keep `r`): `cregs` at `o` holds
the reply `y p` in `r` (`cregs_ld_keep`, `cregs_keep_range`). -/
theorem cregs_seed {C : CProg} {a r p o addr size : ℕ} {sm : PTX.Sem} {sc : PTX.Scope}
    (y : ℕ → Option (List UInt8)) (hp : p < o)
    (hi : (C.prog.instrs a)[p]? = some (.ld r addr size sm sc))
    (hn : ∀ j, p < j → j < o → ∀ addr size sm sc,
      (C.prog.instrs a)[j]? ≠ some (.ld r addr size sm sc))
    (hk : ∀ j, p < j → j ≤ o → ∀ regs, C.comp a j regs r = regs r) :
    cregs C a y o r = (y p).getD [] := by
  obtain ⟨d, rfl⟩ : ∃ d, o = p + 1 + d := ⟨o - (p + 1), by omega⟩
  rw [cregs_keep_range (C := C) (a := a) (r := r) (j0 := p + 1) y d
      (fun j h1 h2 => hn j (by omega) (by omega)) (fun j h1 h2 => hk j (by omega) (by omega)),
    cregs_ld_keep y hi (hk _ (by omega) (by omega))]

/-- **A prologue seeds a lane's sums with TorchLean's start sums** (every computing program `C`,
thread `a`, replies `y`, arithmetic `A`, problem `s`, `zero`, `start`, operand values `load`,
block `b`, lane `ℓ` and layout `o`, `K`; premises: `C`'s compute step of `a` is `mmComp` at
`j ≤ o`, and for each slot `σ` a position `p σ < o` loads into `32 + σ`, none after it before `o`
does, and the reply there is TorchLean's start sum): `mm_lane_on`'s `h0`. -/
theorem mm_seed {C : CProg} {a : ℕ} (y : ℕ → Option (List UInt8))
    (A : TorchLean.Kernel.Arithmetic UInt8) (s : TorchLean.Kernel.Matmul.Problem) (zero : UInt8)
    (start : Bool) (load : ℕ → UInt64 → UInt8) (b ℓ : ℕ) {o K : ℕ}
    (hC : ∀ j, j ≤ o → ∀ regs, C.comp a j regs = mmComp A s zero start o K j regs)
    (p : Fin laneTile.slots → ℕ) (hp : ∀ σ, p σ < o)
    (hi : ∀ σ : Fin laneTile.slots, ∃ addr size sm sc,
      (C.prog.instrs a)[p σ]? = some (Instr.ld (32 + σ) addr size sm sc))
    (hn : ∀ (σ : Fin laneTile.slots) j, p σ < j → j < o → ∀ addr size sm sc,
      (C.prog.instrs a)[j]? ≠ some (Instr.ld (32 + σ) addr size sm sc))
    (hy : ∀ σ, ((y (p σ)).getD []).getD 0 0 = sums A s zero start load b ℓ 0 σ)
    (σ : Fin laneTile.slots) :
    regB (cregs C a y o) (32 + σ) = sums A s zero start load b ℓ 0 σ := by
  obtain ⟨addr, size, sm, sc, hi'⟩ := hi σ
  unfold regB
  rw [cregs_seed y (hp σ) hi' (hn σ) (fun j _ h2 regs => by
    rw [hC j h2]
    exact mmComp_sum (by rw [Nat.sub_eq_zero_of_le h2, Nat.zero_mod]; omega) (by omega))]
  exact hy σ

/-- The instruction at the position `j` of the seeded lane program of the problem `s`: the
positions `j < 16` load into `32 + j` (the prologue); from `16` on, at the offset
`q = (j - 16) % 258` of the round `(j - 16) / 258`, a load into `1 + q % 8` when
`q < 8 * terms s ρ` (`mm_lane_on`'s layout at `o = 16`, `K = 258`) and into `0` otherwise. -/
def mmInstr (s : TorchLean.Kernel.Matmul.Problem) (j : ℕ) : Instr :=
  if j < 16 then .ld (32 + j) 0 1 .weak .cta
  else if (j - 16) % 258 < 8 * terms s ((j - 16) / 258) then
    .ld (1 + (j - 16) % 258 % 8) 0 1 .weak .cta
  else .ld 0 0 1 .weak .cta

/-- **The seeded lane program of the problem `s`**: one thread of `16 + rounds s * 258`
instructions `mmInstr s`, with the compute step `mmComp` at `o = 16`, `K = 258`. -/
def mmC (A : TorchLean.Kernel.Arithmetic UInt8) (s : TorchLean.Kernel.Matmul.Problem)
    (zero : UInt8) (start : Bool) : CProg :=
  ⟨{ threads := [(List.range (16 + mmRounds s * 258)).map (mmInstr s)]
     pos := fun _ => (0, 0, 0, 0)
     init := fun _ => 0
     bytes := 1 },
   fun _ j regs => mmComp A s zero start 16 258 j regs⟩

/-- The replies of the seeded lane: at `j < 16` TorchLean's start sum of the slot `j`; from `16` on
the row's `leftOf` (offset `q % 8 < 4`) or the column's `rightOf` at the term
`ρ * width + q / 8`. -/
def mmReply (A : TorchLean.Kernel.Arithmetic UInt8) (s : TorchLean.Kernel.Matmul.Problem)
    (zero : UInt8) (start : Bool) (load : ℕ → UInt64 → UInt8) (b ℓ j : ℕ) :
    Option (List UInt8) :=
  if h : j < 16 then some [sums A s zero start load b ℓ 0 ⟨j, h⟩]
  else if hk : (j - 16) % 258 % 8 < 4 then
    some [leftOf s load b ℓ ⟨(j - 16) % 258 % 8, hk⟩ ((j - 16) / 258 * width + (j - 16) % 258 / 8)]
  else
    some [rightOf s load b ℓ ⟨(j - 16) % 258 % 8 - 4, by
      have : laneTile.cols = 4 := rfl
      omega⟩
      ((j - 16) / 258 * width + (j - 16) % 258 / 8)]

/-- The seeded lane program's instruction at a position below its length is `mmInstr`'s. -/
theorem mmC_at (A : TorchLean.Kernel.Arithmetic UInt8) (s : TorchLean.Kernel.Matmul.Problem)
    (zero : UInt8) (start : Bool) {j : ℕ} (hj : j < 16 + mmRounds s * 258) :
    ((mmC A s zero start).prog.instrs 0)[j]? = some (mmInstr s j) := by
  show ([(List.range (16 + mmRounds s * 258)).map (mmInstr s)].getD 0 [])[j]? = _
  simp [hj]

/-- **The seeded lane program ends with TorchLean's output entries** (every
arithmetic `A` of bytes, problem `s`, `zero`, `start`, operand values `load` (so every starting
tensor), block `b`, lane `ℓ` and slot `σ`): at the program `mmC` with the replies `mmReply`, the
register `32 + σ` after the last round holds `kernelEntry` of the slot's row and column from the
start value when `start` is set. All of `mm_lane_on`'s premises are discharged: the prologue
seeds the sums (`mm_seed`), the rounds load into `1 + k` below `16`. -/
theorem mm_seeded (A : TorchLean.Kernel.Arithmetic UInt8) (s : TorchLean.Kernel.Matmul.Problem)
    (zero : UInt8) (start : Bool) (load : ℕ → UInt64 → UInt8) (b ℓ : ℕ) (σ : Fin laneTile.slots) :
    regB (cregs (mmC A s zero start) 0 (mmReply A s zero start load b ℓ) (16 + mmRounds s * 258))
      (32 + σ) =
      FloatLib.Numerics.BlockedDot.kernelEntry A.fma (A.binary .add) zero
        (leftOf s load b ℓ (laneTile.row σ)) (rightOf s load b ℓ (laneTile.col σ)) width s.k
        (if start then
          some (load 2 (TorchLean.Kernel.Matmul.Staged.startAt s b ℓ (laneTile.row σ)
            (laneTile.col σ)).toUInt64)
        else none) := by
  have hl : ∀ ρ < mmRounds s, ∀ t < terms s ρ, ∀ k < 8,
      (16 + ρ * 258 + 8 * t + k - 16) % 258 = 8 * t + k ∧
        (16 + ρ * 258 + 8 * t + k - 16) / 258 = ρ ∧ 16 + ρ * 258 + 8 * t + k < 16 + mmRounds s * 258 :=
    fun ρ hρ t ht k hk => by
      have := mm_terms_lt ht
      refine ⟨by omega, by omega, ?_⟩
      have := Nat.mul_le_mul_right 258 (show ρ + 1 ≤ mmRounds s by omega)
      rw [Nat.add_mul, Nat.one_mul] at this
      omega
  refine (mm_lane_on (C := mmC A s zero start) (a := 0) (o := 16) (K := 258)
    (mmReply A s zero start load b ℓ) A s zero start load b ℓ (fun _ _ _ _ => rfl) ?hlo le_rfl
    ?hld ?hrow ?hcol
    (mm_seed (C := mmC A s zero start) (a := 0) (o := 16) (K := 258) _ A s zero start load b ℓ
      (fun _ _ _ => rfl) Fin.val Fin.isLt ?hi ?hn ?hy) _ le_rfl σ).trans
    (TorchLean.Kernel.Matmul.Staged.sums_rounds A zero start load b ℓ σ)
  case hlo =>
    -- the rounds load below `16`
    intro j h1 h2 dst addr size sm sc he
    rw [mmC_at A s zero start h2] at he
    unfold mmInstr at he
    rw [ite_eq_right (show ¬ j < 16 by omega)] at he
    split at he
    · injection he with he; injection he with he; omega
    · injection he with he; injection he with he; omega
  case hld =>
    -- the layout's loads
    intro ρ hρ t ht k hk
    obtain ⟨e1, e2, e3⟩ := hl ρ hρ t ht k hk
    refine ⟨0, 1, .weak, .cta, ?_⟩
    rw [mmC_at A s zero start e3]
    unfold mmInstr
    rw [ite_eq_right (show ¬ 16 + ρ * 258 + 8 * t + k < 16 by omega), e1, e2,
      ite_eq_left (show 8 * t + k < 8 * terms s ρ by omega), show (8 * t + k) % 8 = k by omega]
  case hrow =>
    -- the row replies
    intro ρ hρ t ht i
    have hi4 : (i : ℕ) < 4 := i.isLt
    obtain ⟨e1, e2, -⟩ := hl ρ hρ t ht i (by omega)
    unfold mmReply
    rw [dite_eq_right (show ¬ 16 + ρ * 258 + 8 * t + ↑i < 16 by omega),
      dite_eq_left (show (16 + ρ * 258 + 8 * t + ↑i - 16) % 258 % 8 < 4 by rw [e1]; omega)]
    show leftOf s load b ℓ _ _ = _
    congr 1
    · exact Fin.ext (show (16 + ρ * 258 + 8 * t + ↑i - 16) % 258 % 8 = ↑i by rw [e1]; omega)
    · rw [e1, e2, show (8 * t + ↑i) / 8 = t by omega]
  case hcol =>
    -- the column replies
    intro ρ hρ t ht j
    have hj4 : (j : ℕ) < 4 := j.isLt
    obtain ⟨e1, e2, -⟩ := hl ρ hρ t ht (4 + ↑j) (by omega)
    rw [← Nat.add_assoc (16 + ρ * 258 + 8 * t)] at e1 e2
    unfold mmReply
    rw [dite_eq_right (show ¬ 16 + ρ * 258 + 8 * t + 4 + ↑j < 16 by omega),
      dite_eq_right (show ¬ (16 + ρ * 258 + 8 * t + 4 + ↑j - 16) % 258 % 8 < 4 by rw [e1]; omega)]
    show rightOf s load b ℓ _ _ = _
    congr 1
    · exact Fin.ext (show (16 + ρ * 258 + 8 * t + 4 + ↑j - 16) % 258 % 8 - 4 = ↑j by rw [e1]; omega)
    · rw [e1, e2, show (8 * t + (4 + ↑j)) / 8 = t by omega]
  case hi =>
    -- the prologue's loads
    intro σ
    have hσ : (σ : ℕ) < 16 := σ.isLt
    refine ⟨0, 1, .weak, .cta, ?_⟩
    rw [mmC_at A s zero start (j := σ) (show (σ : ℕ) < 16 + mmRounds s * 258 by omega)]
    unfold mmInstr
    rw [ite_eq_left hσ]
  case hn =>
    -- nothing else loads into the sums before the rounds
    intro σ j h1 h2 addr size sm sc he
    rw [mmC_at A s zero start (j := j) (show j < 16 + mmRounds s * 258 by omega)] at he
    unfold mmInstr at he
    rw [ite_eq_left h2] at he
    injection he with he; injection he with he; omega
  case hy =>
    -- the prologue's replies
    intro σ
    have hσ : (σ : ℕ) < 16 := σ.isLt
    unfold mmReply
    rw [dite_eq_left hσ]
    rfl

/-- **`mm_seeded` at two problem shapes with a nonzero start** (every arithmetic,
`zero`, block, lane and slot): at `start = true` and every operand value `7`, so every starting
entry is `7`, the seeded lane ends with `kernelEntry` from `some 7`: at `mmS1` (one round of 32
terms) at the position `16 + 258`, at `mmS2` (two rounds, the second of 8 terms) at
`16 + 2 * 258`. -/
example (A : TorchLean.Kernel.Arithmetic UInt8) (zero : UInt8) (b ℓ : ℕ)
    (σ : Fin laneTile.slots) :
    regB (cregs (mmC A mmS1 zero true) 0 (mmReply A mmS1 zero true (fun _ _ => 7) b ℓ)
        (16 + 258)) (32 + σ) =
      FloatLib.Numerics.BlockedDot.kernelEntry A.fma (A.binary .add) zero
        (leftOf mmS1 (fun _ _ => 7) b ℓ (laneTile.row σ))
        (rightOf mmS1 (fun _ _ => 7) b ℓ (laneTile.col σ)) width mmS1.k (some 7) ∧
    regB (cregs (mmC A mmS2 zero true) 0 (mmReply A mmS2 zero true (fun _ _ => 7) b ℓ)
        (16 + 2 * 258)) (32 + σ) =
      FloatLib.Numerics.BlockedDot.kernelEntry A.fma (A.binary .add) zero
        (leftOf mmS2 (fun _ _ => 7) b ℓ (laneTile.row σ))
        (rightOf mmS2 (fun _ _ => 7) b ℓ (laneTile.col σ)) width mmS2.k (some 7) := by
  have r1 : mmRounds mmS1 = 1 := by decide
  have r2 : mmRounds mmS2 = 2 := by decide
  constructor
  · have := mm_seeded A mmS1 zero true (fun _ _ => 7) b ℓ σ
    rw [r1, Nat.one_mul] at this
    exact this
  · have := mm_seeded A mmS2 zero true (fun _ _ => 7) b ℓ σ
    rw [r2] at this
    exact this

end GPUCore.Par.Rounds.FragTest
