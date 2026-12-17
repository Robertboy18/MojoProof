module

import GPUCore.Num.FDPA

/-! # `GPUCore/Num/FDPA.lean` at two formats

`FDPA.step_error`, `FDPA.chain_error` and `FDPA.dot_error` hold for every `FDPA.Simple` FDPA and
every input format, and `FDPA.step_error_late` for every FDPA whose in-block version is. The
examples apply each, one line each, to two parameter sets with inputs and accumulator values left
free: `a100`, the parameters of the A100-class fp16/bf16 → fp32 row
of REDESIGN.md section 7.4's table (F = 24, N_FMA = 8, `floorSubC (-132) (-126)`, truncation),
at bfloat16 inputs and a binary32 output; and `half`, a row-shaped parameter set with binary16
inputs and a binary16 output under round-to-nearest-even (F = 25, N_FMA = 16, floor −133). They
are parameter sets for the examples, not device rows (those are LANES.md B5).
`FDPA.step_error_capOr` (v5's cap term) follows at both, and `capTerm_le_getD` at `maxExp` and
at `a100`'s rule. The cap term of
`a100` is computed (`2^-150`), and the mutant check: `a100` with a late addend is not
`FDPA.Simple`. `abs_alignedSumAt_sub_le` and `abs_alignAt_sub_le` follow at two rules and two
modes.

Audit 91 F6, `floorSubC` as REDESIGN.md section 7.4 states it: `alignedSumAt_floorSubC_eq` (the
agreement with the shift-91 definition when `e ≤ eSub`) at the A100-class and Hopper floors, and
the review's example, one example, computed by `norm_num`: the parameters `f6` (a binary32
output, `floorSubC (-140) (-130)`, `F = 0`, truncation), the accumulator `c = 2^-140` and one
product `3·2^-129`, the product of the bfloat16 factors `3·2^-65` and `2^-64`. The block is in the
subnormal case (`f6_subnormalCase`); v5 aligns at `−130` and the aligned sum is `3·2^-129`
(`f6_v5`); the shift-91 definition aligned at `max (−128) (−130) = −128` and gave `2^-128`
(`f6_shift91`); the two differ. Both are binary32 values; the output rounding of the block is not
computed here.

At operand exponents (R-FDPA-EXP): `abs_alignedSumOf_sub_le` at two modes and widths,
`abs_alignedSumOf_opAddends_sub_le` at bfloat16 into binary32 and binary16 into binary16, and
`FDPA.opBlock_error`, `opChain_error` and `opDot_error` at `a100` and `half`, one line each;
`FDPA.blockVal_operand`, `chainVal_operand` and `dot_error_operand` at `a100op` and `halfop`
(`a100` and `half` with `alignRef := .operand`), one line each, and `FDPA.inAddends_of_ftz` (B112)
at `a100on` and `halfon`; the interleaved invocation (B112): `FDPA.splitBlocks` computed, and
`FDPA.chainVal_alternate` and `dot_error_alternate` at `a100alt` and `halfalt` (`a100on` and
`halfon` with `interleave := some .alternate`), one line each; the late addend at either
exponent source: `FDPA.step_error_late_weights` at `a100late` and `halflate` (`a100on` and
`halfon` with `addend := .late`) and `step_error_late_alternate` at `a100altlate` and
`halfaltlate` (`a100alt` and `halfalt` with `addend := .late`), one line each, and the chain
bounds `dot_error_late` at `a100late` and `halflate` and `dot_error_late_alternate` at
`a100altlate` and `halfaltlate`, one line each; and the mutant `a100` at the
operand exponents is not `FDPA.Simple`. Audit 94 F1: `AlignRule.onOperands` reads its rule's
`ref` and `cap`, and `atOperands` is computed at four rules; the mutant `a100on` (`a100` with its
rule read at the operand exponents) is not `FDPA.Simple`; `alignedSumOfAt_operand` and
`abs_alignedSumOfAt_sub_le` at two modes and widths; `FDPA.block_error`, `chain_error_weights`
and `dot_error_weights` at `a100on` and `halfon`, one line each, and `dot_error_weights` at `a100`
and `halfop`. Review 93 F3, `opExp` of zero is `0` in binary32 and
binary16;
`a100.rate` is MojoProof's `fuseRate binary32 8 24` (by `ring`); the operand exponent of the
bfloat16 subnormal `2^-130` is `−126`. `fuseRound`: `fuseRound_eq_roundAt`,
`fuseRound_toReal_of_isFinite`, `isFinite_fuseRound` and `fuseRound_eq_nativeOverflow` in binary32
and bfloat16; the overflow limit computed in binary32 (`2^128`) and binary16 (`2^16`); and
`fuseRound binary16 (2^17) = +∞`.

MojoProof's fused accumulation: the cast lemmas (`fuseTrunc_cast`, `fuseExp_eq_opExp`,
`fuseTopExp_eq`, `fuseSum_cast`), `fuseStep_toReal`, `fuseFold_toReal` and `fuseAcc_ok` (since
round 95 a corollary of `FDPA.dot_error_weights`: `fuseFDPA` reads `AlignRule.operand`, B112) at
bfloat16 into binary32 (blocks of 8, 24 bits, MojoProof's `gridAcc`) and binary16 into binary16
(blocks of 16, 25 bits), with a finite pass `blockVal` at `fuseFDPA` at both; the block lemmas at two block sizes, and `fuseBlocks 2 3` computed;
`fuseTrunc` computed at three points. `mojo_fuseAcc_ok` restates MojoProof's `AccBy`,
`fuseRate` and `fuseBound` here and derives MojoProof's statement of `fuseAcc_ok` from
`GPUCore.Num.fuseAcc_ok` (`fuseFDPA_rate`: the FDPA's rate is `fuseRate`, by `ring`), at the two
parameter sets.
-/

namespace GPUCore.Tests.Num.FDPA

open FloatLib.Floats.Formats.BinaryInterchange FloatLib.Floats.Formats.BinaryInterchange.FloatFormat
open GPUCore.Num

/-- The A100-class fp16/bf16 → fp32 parameters, at a binary32 output. -/
def a100 : FDPA where
  L := 8
  F := 24
  alignRnd := .towardZero
  alignRef := .floorSubC (-132) (-126)
  addend := .inBlock
  interleave := none
  group := none
  out := binary32
  outRnd := .towardZero
  ftzInputs := false
  scale := none

/-- A binary16-output parameter set with round-to-nearest-even. -/
def half : FDPA where
  L := 16
  F := 25
  alignRnd := .towardZero
  alignRef := .floor (-133)
  addend := .inBlock
  interleave := none
  group := none
  out := binary16
  outRnd := .nearest
  ftzInputs := false
  scale := none

private theorem a100_simple : a100.Simple := by
  refine ⟨rfl, rfl, rfl, rfl, rfl, ?_, by decide⟩
  intro e he
  simp only [a100, AlignRule.cap, Option.mem_def, Option.some.injEq] at he
  omega

private theorem half_simple : half.Simple := by
  refine ⟨rfl, rfl, rfl, rfl, rfl, ?_, by decide⟩
  intro e he
  simp only [half, AlignRule.cap, Option.mem_def, Option.some.injEq] at he
  omega

example (c : ℝ) (ps : List (Model bfloat16 × Model bfloat16)) (hL : ps.length ≤ a100.L) :=
  a100.step_error a100_simple c ps hL

example (c : ℝ) (ps : List (Model binary16 × Model binary16)) (hL : ps.length ≤ half.L) :=
  half.step_error half_simple c ps hL

example (c : ℝ) (Bs : List (List (Model bfloat16 × Model bfloat16)))
    (hL : ∀ B ∈ Bs, B.length ≤ a100.L) :=
  a100.dot_error a100_simple c Bs hL

example (c : ℝ) (Bs : List (List (Model binary16 × Model binary16)))
    (hL : ∀ B ∈ Bs, B.length ≤ half.L) :=
  half.dot_error half_simple c Bs hL

example {W : ℝ} (Bs : List (List (Model bfloat16 × Model bfloat16))) (r x : ℝ) (j : ℕ) :=
  a100.chain_error a100_simple (W := W) Bs r x j

example {W : ℝ} (Bs : List (List (Model binary16 × Model binary16))) (r x : ℝ) (j : ℕ) :=
  half.chain_error half_simple (W := W) Bs r x j

example (c : ℝ) (ps : List (Model bfloat16 × Model bfloat16)) (hL : ps.length ≤ a100.L) :=
  a100.step_error_capOr a100_simple c ps hL 0

example (c : ℝ) (ps : List (Model binary16 × Model binary16)) (hL : ps.length ≤ half.L) :=
  half.step_error_capOr half_simple c ps hL 0

/-- R-FDPA-CAP at `maxExp`: the cap term `0` is below v5's `2 ^ (d - F)` for every `d`. -/
example (F : ℕ) (d : ℤ) := capTerm_le_getD .maxExp F d

/-- R-FDPA-CAP at the A100-class rule: v5's term is the cap term. -/
example : capTerm a100.alignRef a100.F ≤ 2 ^ ((-126 : ℤ) - 24) := capTerm_le_getD _ _ 0

/-- The cap term of the A100-class parameters: `2 ^ (max (-132) (-126) - 24) = 2^-150`. -/
example : capTerm a100.alignRef a100.F = 2 ^ (-150 : ℤ) := by
  simp only [a100, capTerm, AlignRule.cap]
  norm_num

/-- The mutant: with a late addend the parameters leave the class `step_error` covers. -/
example : ¬ ({ a100 with addend := .late } : FDPA).Simple := by
  simp [FDPA.Simple]

/-- The second mutant: at the operand exponents the parameters leave the class too. -/
example : ¬ ({ a100 with alignRef := .operand } : FDPA).Simple := by
  simp [FDPA.Simple, AlignRule.atOperands]

example (c : ℝ) (ps : List (Model bfloat16 × Model bfloat16)) (hL : ps.length ≤ a100.L) :=
  FDPA.step_error_late { a100 with addend := .late } a100_simple rfl c ps hL

example (c : ℝ) (ps : List (Model binary16 × Model binary16)) (hL : ps.length ≤ half.L) :=
  FDPA.step_error_late { half with addend := .late } half_simple rfl c ps hL

example (cSub : Bool) (xs : List ℝ) :=
  abs_alignedSumAt_sub_le .towardZero 24 (.floorSubC (-132) (-126)) cSub xs

example (xs : List ℝ) :=
  abs_alignedSumAt_sub_le .nearest 13 .maxExp false xs

example (e : ℤ) (x : ℝ) := abs_alignAt_sub_le .towardZero e x

example (e : ℤ) (x : ℝ) := abs_alignAt_sub_le .nearest e x

/-! ## Audit 91 F6: `floorSubC` as REDESIGN.md section 7.4 states it -/

/-- `alignedSumAt_floorSubC_eq` at the A100-class floor and at the Hopper floor. -/
example (m : Model.IEEERoundingMode) (F : ℕ) (c : ℝ) (prods : List ℝ) :=
  alignedSumAt_floorSubC_eq m F (by norm_num : (-132 : ℤ) ≤ -126) c prods

example (m : Model.IEEERoundingMode) (F : ℕ) (c : ℝ) (prods : List ℝ) :=
  alignedSumAt_floorSubC_eq m F (by norm_num : (-133 : ℤ) ≤ -126) c prods

/-- Audit 91 F6's parameters: a binary32 output, `floorSubC (-140) (-130)`, `F = 0` and
truncating alignment and output rounding. A parameter set for the example, not a device row. -/
def f6 : FDPA where
  L := 1
  F := 0
  alignRnd := .towardZero
  alignRef := .floorSubC (-140) (-130)
  addend := .inBlock
  interleave := none
  group := none
  out := binary32
  outRnd := .towardZero
  ftzInputs := false
  scale := none

private theorem minNormal_binary32 : Model.minNormalAt binary32 = (2 : ℝ) ^ (-126 : ℤ) := by
  rw [Model.minNormalAt, FloatLib.Floats.Formats.Flocq.bpow_binaryRadix]
  rfl

private theorem log_c : Int.log 2 |(2 : ℝ) ^ (-140 : ℤ)| = -140 := by
  rw [abs_of_pos (by positivity)]
  exact_mod_cast Int.log_zpow (R := ℝ) (by norm_num : 1 < 2) (-140)

private theorem log_prod : Int.log 2 |(3 : ℝ) * 2 ^ (-129 : ℤ)| = -128 := by
  have h2 : (1 : ℕ) < 2 := by norm_num
  have hpos : (0 : ℝ) < 3 * 2 ^ (-129 : ℤ) := by positivity
  rw [abs_of_pos hpos]
  apply le_antisymm
  · have h := (Int.lt_zpow_iff_log_lt (x := -127) h2 hpos).1 (by norm_num)
    omega
  · exact (Int.zpow_le_iff_le_log h2 hpos).1 (by norm_num)

private theorem topExp_f6 :
    topExp [(2 : ℝ) ^ (-140 : ℤ), 3 * 2 ^ (-129 : ℤ)] = some (-128) := by
  have h1 : (2 : ℝ) ^ (-140 : ℤ) ≠ 0 := by positivity
  have h2 : (3 : ℝ) * 2 ^ (-129 : ℤ) ≠ 0 := by positivity
  simp only [topExp, List.filter_cons, h1, h2, ne_eq, not_false_eq_true, decide_true,
    ite_true, List.filter_nil, List.map_cons, List.map_nil, log_c, log_prod]
  rfl

/-- The product of the bfloat16 factors `3·2^-65` and `2^-64` is `3·2^-129`. -/
example : (3 * 2 ^ (-65 : ℤ) : ℝ) * 2 ^ (-64 : ℤ) = 3 * 2 ^ (-129 : ℤ) := by
  rw [mul_assoc, ← zpow_add₀ two_ne_zero]
  norm_num

/-- The block is in `floorSubC`'s subnormal case: `c = 2^-140` is a nonzero binary32 subnormal
and the product `3·2^-129` is below `2^-126`. -/
theorem f6_subnormalCase : f6.subnormalCase (2 ^ (-140 : ℤ)) [3 * 2 ^ (-129 : ℤ)] = true := by
  simp only [FDPA.subnormalCase, f6, minNormal_binary32, decide_eq_true_eq]
  refine ⟨⟨by positivity, ?_⟩, ?_⟩
  · rw [abs_of_pos (by positivity)]; norm_num
  · intro x hx
    rw [List.mem_singleton.mp hx, abs_of_pos (by positivity)]
    norm_num

/-- **v5's alignment of the example**: `e_ref = eSub = −130`; the product, `6 · 2^-130`, is kept
and `c = 2^-10 · 2^-130` truncates to zero, so the aligned sum is `3·2^-129`. -/
theorem f6_v5 :
    alignedSumAt f6.alignRnd f6.F f6.alignRef
      (f6.subnormalCase (2 ^ (-140 : ℤ)) [3 * 2 ^ (-129 : ℤ)])
      [2 ^ (-140 : ℤ), 3 * 2 ^ (-129 : ℤ)] = 3 * 2 ^ (-129 : ℤ) := by
  rw [f6_subnormalCase]
  simp only [alignedSumAt, topExp_f6, f6, AlignRule.ref, ite_true, List.map_cons, List.map_nil,
    List.sum_cons, List.sum_nil, alignAt, alignInt]
  norm_num

/-- **The shift-91 alignment of the example**: `max E eSub = max (−128) (−130) = −128`, the rule
`floor (−130)`; the product, `1.5 · 2^-128`, truncates to `2^-128` and `c` to zero, so the
aligned sum is `2^-128`. -/
theorem f6_shift91 :
    alignedSumAt .towardZero 0 (.floor (-130)) false
      [2 ^ (-140 : ℤ), 3 * 2 ^ (-129 : ℤ)] = (2 : ℝ) ^ (-128 : ℤ) := by
  simp only [alignedSumAt, topExp_f6, AlignRule.ref, List.map_cons, List.map_nil,
    List.sum_cons, List.sum_nil, alignAt, alignInt]
  norm_num

/-- The two alignments differ on the example. -/
example : alignedSumAt f6.alignRnd f6.F f6.alignRef
      (f6.subnormalCase (2 ^ (-140 : ℤ)) [3 * 2 ^ (-129 : ℤ)])
      [2 ^ (-140 : ℤ), 3 * 2 ^ (-129 : ℤ)] ≠
    alignedSumAt .towardZero 0 (.floor (-130)) false [2 ^ (-140 : ℤ), 3 * 2 ^ (-129 : ℤ)] := by
  rw [f6_v5, f6_shift91]
  norm_num

/-! ## Operand exponents (R-FDPA-EXP): `opAddends`, `alignedSumOf`, `fuseRound` -/

/-- `abs_alignedSumOf_sub_le` at two modes and widths. -/
example (xs : List (ℝ × ℤ)) {W : ℝ} (hW : 0 ≤ W) (h : ∀ x ∈ xs, x.1 ≠ 0 → (2 : ℝ) ^ x.2 ≤ W) :=
  abs_alignedSumOf_sub_le .towardZero 24 xs hW h

example (xs : List (ℝ × ℤ)) {W : ℝ} (hW : 0 ≤ W) (h : ∀ x ∈ xs, x.1 ≠ 0 → (2 : ℝ) ^ x.2 ≤ W) :=
  abs_alignedSumOf_sub_le .nearest 13 xs hW h

/-- The per-term bound at operand exponents for bfloat16 inputs into binary32 (MojoProof's
measured pair, 24 bits) and for binary16 inputs into binary16 (25 bits, nearest). -/
example (c : ℝ) (ps : List (Model bfloat16 × Model bfloat16)) :=
  abs_alignedSumOf_opAddends_sub_le .towardZero 24 binary32 c ps

example (c : ℝ) (ps : List (Model binary16 × Model binary16)) :=
  abs_alignedSumOf_opAddends_sub_le .nearest 25 binary16 c ps

/-- `fuseRound_eq_roundAt` in binary32 and in bfloat16. -/
example (s : ℚ) (hs : |(s : ℝ)| ≤ (Model.posMaxFinite binary32).toReal) :=
  fuseRound_eq_roundAt binary32 hs

example (s : ℚ) (hs : |(s : ℝ)| ≤ (Model.posMaxFinite bfloat16).toReal) :=
  fuseRound_eq_roundAt bfloat16 hs

/-- The block, chain and dot-product bounds at operand exponents, at `a100` (blocks of 8,
24 bits, bfloat16 into binary32) and at `half` (blocks of 16, 25 bits, binary16). -/
example (c : ℝ) (ps : List (Model bfloat16 × Model bfloat16)) (hL : ps.length ≤ a100.L) :=
  a100.opBlock_error c ps hL

example (c : ℝ) (ps : List (Model binary16 × Model binary16)) (hL : ps.length ≤ half.L) :=
  half.opBlock_error c ps hL

example {W : ℝ} (Bs : List (List (Model bfloat16 × Model bfloat16))) (r x : ℝ) (j : ℕ) :=
  a100.opChain_error (W := W) Bs r x j

example {W : ℝ} (Bs : List (List (Model binary16 × Model binary16))) (r x : ℝ) (j : ℕ) :=
  half.opChain_error (W := W) Bs r x j

example (c : ℝ) (Bs : List (List (Model bfloat16 × Model bfloat16)))
    (hL : ∀ B ∈ Bs, B.length ≤ a100.L) :=
  a100.opDot_error c Bs hL

example (c : ℝ) (Bs : List (List (Model binary16 × Model binary16)))
    (hL : ∀ B ∈ Bs, B.length ≤ half.L) :=
  half.opDot_error c Bs hL

/-- `a100` and `half` at the operand exponents (`AlignRule.operand`). -/
def a100op : FDPA := { a100 with alignRef := .operand }

/-- `half` at the operand exponents. -/
def halfop : FDPA := { half with alignRef := .operand }

/-- `blockVal_operand`, `chainVal_operand` and `dot_error_operand` (`opDot_error` through
`AlignRule.operand`) at `a100op` (bfloat16 into binary32) and `halfop` (binary16). -/
example (c : ℝ) (ps : List (Model bfloat16 × Model bfloat16)) :=
  a100op.blockVal_operand rfl rfl c ps

example (c : ℝ) (ps : List (Model binary16 × Model binary16)) :=
  halfop.blockVal_operand rfl rfl c ps

example (c : ℝ) (Bs : List (List (Model bfloat16 × Model bfloat16))) :=
  a100op.chainVal_operand rfl rfl rfl rfl c Bs

example (c : ℝ) (Bs : List (List (Model binary16 × Model binary16))) :=
  halfop.chainVal_operand rfl rfl rfl rfl c Bs

example (c : ℝ) (Bs : List (List (Model bfloat16 × Model bfloat16)))
    (hL : ∀ B ∈ Bs, B.length ≤ a100op.L) :=
  a100op.dot_error_operand rfl rfl rfl rfl c Bs hL

example (c : ℝ) (Bs : List (List (Model binary16 × Model binary16)))
    (hL : ∀ B ∈ Bs, B.length ≤ halfop.L) :=
  halfop.dot_error_operand rfl rfl rfl rfl c Bs hL

/-- `a100` and `half` with their rules read at the operand exponents (`AlignRule.onOperands`). -/
def a100on : FDPA := { a100 with alignRef := .onOperands (.floorSubC (-132) (-126)) }

/-- `half` with its rule read at the operand exponents. -/
def halfon : FDPA := { half with alignRef := .onOperands (.floor (-133)) }

/-- `AlignRule.onOperands` reads its rule's reference exponent and cap; `atOperands` holds at
`operand` and `onOperands`, and not at the value-exponent rules. -/
example (b : Bool) (E : ℤ) :
    (AlignRule.onOperands (.floorSubC (-132) (-126))).ref b E =
      (AlignRule.floorSubC (-132) (-126)).ref b E := rfl

example : (AlignRule.onOperands (.floor (-133))).cap = some (-133) ∧
    (AlignRule.onOperands .maxExp).cap = none := ⟨rfl, rfl⟩

example : a100on.alignRef.atOperands = true ∧ a100op.alignRef.atOperands = true ∧
    a100.alignRef.atOperands = false ∧ half.alignRef.atOperands = false := ⟨rfl, rfl, rfl, rfl⟩

/-- The mutant: `a100` with its rule at the operand exponents is not `FDPA.Simple`. -/
example : ¬ a100on.Simple := by
  simp [FDPA.Simple, a100on, AlignRule.atOperands]

/-- `alignedSumOfAt_operand` at two modes and widths. -/
example (b : Bool) (xs : List (ℝ × ℤ)) := alignedSumOfAt_operand .towardZero 24 b xs
example (b : Bool) (xs : List (ℝ × ℤ)) := alignedSumOfAt_operand .nearest 25 b xs

/-- `abs_alignedSumOfAt_sub_le` at two rules, modes and widths. -/
example (b : Bool) (xs : List (ℝ × ℤ)) {W : ℝ} (hW : 0 ≤ W)
    (h : ∀ x ∈ xs, x.1 ≠ 0 → (2 : ℝ) ^ x.2 ≤ W) :=
  abs_alignedSumOfAt_sub_le .towardZero 24 (.onOperands (.floorSubC (-132) (-126))) b xs hW h

example (b : Bool) (xs : List (ℝ × ℤ)) {W : ℝ} (hW : 0 ≤ W)
    (h : ∀ x ∈ xs, x.1 ≠ 0 → (2 : ℝ) ^ x.2 ≤ W) :=
  abs_alignedSumOfAt_sub_le .nearest 25 .operand b xs hW h

/-- `FDPA.block_error`, `chain_error_weights` and `dot_error_weights` (both exponent sources) at
`a100on` (bfloat16 into binary32) and `halfon` (binary16 into binary16), and `dot_error_weights`
at the value-exponent `a100` and the operand-exponent `halfop`. -/
example (c : ℝ) (ps : List (Model bfloat16 × Model bfloat16)) (hL : ps.length ≤ a100on.L) :=
  a100on.block_error rfl c ps hL

example (c : ℝ) (ps : List (Model binary16 × Model binary16)) (hL : ps.length ≤ halfon.L) :=
  halfon.block_error rfl c ps hL

example {W : ℝ} (Bs : List (List (Model bfloat16 × Model bfloat16))) (r x : ℝ) (j : ℕ) :=
  a100on.chain_error_weights (W := W) rfl rfl rfl Bs r x j

example {W : ℝ} (Bs : List (List (Model binary16 × Model binary16))) (r x : ℝ) (j : ℕ) :=
  halfon.chain_error_weights (W := W) rfl rfl rfl Bs r x j

example (c : ℝ) (Bs : List (List (Model bfloat16 × Model bfloat16)))
    (hL : ∀ B ∈ Bs, B.length ≤ a100on.L) :=
  a100on.dot_error_weights rfl rfl rfl c Bs hL

example (c : ℝ) (Bs : List (List (Model binary16 × Model binary16)))
    (hL : ∀ B ∈ Bs, B.length ≤ halfon.L) :=
  halfon.dot_error_weights rfl rfl rfl c Bs hL

example (c : ℝ) (Bs : List (List (Model bfloat16 × Model bfloat16)))
    (hL : ∀ B ∈ Bs, B.length ≤ a100.L) :=
  a100.dot_error_weights rfl rfl rfl c Bs hL

example (c : ℝ) (Bs : List (List (Model binary16 × Model binary16)))
    (hL : ∀ B ∈ Bs, B.length ≤ halfop.L) :=
  halfop.dot_error_weights rfl rfl rfl c Bs hL

/-- B112: without input flush the read addends are `opAddends`, at `a100on` (bfloat16 into
binary32) and `halfon` (binary16 into binary16). -/
example (c : ℝ) (ps : List (Model bfloat16 × Model bfloat16)) :=
  a100on.inAddends_of_ftz rfl c ps

example (c : ℝ) (ps : List (Model binary16 × Model binary16)) :=
  halfon.inAddends_of_ftz rfl c ps

/-- `a100on` with the alternate interleave (B112): a parameter set, not a row. -/
def a100alt : FDPA := { a100on with interleave := some .alternate }

/-- `halfon` with the alternate interleave: a parameter set, not a row. -/
def halfalt : FDPA := { halfon with interleave := some .alternate }

/-- `splitBlocks` computed: each block's pairs at even positions, then at odd positions. -/
example : FDPA.splitBlocks [[1, 2, 3], [4, 5]] = [[1, 3], [2], [4], [5]] := rfl

/-- `chainVal_alternate` and `dot_error_alternate` at `a100alt` (bfloat16 into binary32) and
`halfalt` (binary16). -/
example (c : ℝ) (Bs : List (List (Model bfloat16 × Model bfloat16))) :=
  a100alt.chainVal_alternate rfl rfl c Bs

example (c : ℝ) (Bs : List (List (Model binary16 × Model binary16))) :=
  halfalt.chainVal_alternate rfl rfl c Bs

example (c : ℝ) (Bs : List (List (Model bfloat16 × Model bfloat16)))
    (hL : ∀ B ∈ Bs, B.length ≤ 2 * a100alt.L) :=
  a100alt.dot_error_alternate rfl rfl rfl c Bs hL

example (c : ℝ) (Bs : List (List (Model binary16 × Model binary16)))
    (hL : ∀ B ∈ Bs, B.length ≤ 2 * halfalt.L) :=
  halfalt.dot_error_alternate rfl rfl rfl c Bs hL

/-- `a100on` with the late addend: a parameter set, not a row. -/
def a100late : FDPA := { a100on with addend := .late }

/-- `halfon` with the late addend: a parameter set, not a row. -/
def halflate : FDPA := { halfon with addend := .late }

/-- `a100alt` with the late addend: a parameter set, not a row. -/
def a100altlate : FDPA := { a100alt with addend := .late }

/-- `halfalt` with the late addend: a parameter set, not a row. -/
def halfaltlate : FDPA := { halfalt with addend := .late }

/-- `step_error_late_weights` at `a100late` (bfloat16 into binary32) and `halflate` (binary16),
and `step_error_late_alternate` at `a100altlate` and `halfaltlate`. -/
example (c : ℝ) (ps : List (Model bfloat16 × Model bfloat16)) (hL : ps.length ≤ a100late.L) :=
  a100late.step_error_late_weights rfl rfl rfl c ps hL

example (c : ℝ) (ps : List (Model binary16 × Model binary16)) (hL : ps.length ≤ halflate.L) :=
  halflate.step_error_late_weights rfl rfl rfl c ps hL

example (c : ℝ) (ps : List (Model bfloat16 × Model bfloat16))
    (hL : ps.length ≤ 2 * a100altlate.L) :=
  a100altlate.step_error_late_alternate rfl rfl rfl c ps hL

example (c : ℝ) (ps : List (Model binary16 × Model binary16))
    (hL : ps.length ≤ 2 * halfaltlate.L) :=
  halfaltlate.step_error_late_alternate rfl rfl rfl c ps hL

/-- `dot_error_late` at `a100late` (bfloat16 into binary32) and `halflate` (binary16), and
`dot_error_late_alternate` at `a100altlate` and `halfaltlate`. -/
example (c : ℝ) (Bs : List (List (Model bfloat16 × Model bfloat16)))
    (hL : ∀ B ∈ Bs, B.length ≤ a100late.L) :=
  a100late.dot_error_late rfl rfl rfl c Bs hL

example (c : ℝ) (Bs : List (List (Model binary16 × Model binary16)))
    (hL : ∀ B ∈ Bs, B.length ≤ halflate.L) :=
  halflate.dot_error_late rfl rfl rfl c Bs hL

example (c : ℝ) (Bs : List (List (Model bfloat16 × Model bfloat16)))
    (hL : ∀ B ∈ Bs, B.length ≤ 2 * a100altlate.L) :=
  a100altlate.dot_error_late_alternate rfl rfl rfl c Bs hL

example (c : ℝ) (Bs : List (List (Model binary16 × Model binary16)))
    (hL : ∀ B ∈ Bs, B.length ≤ 2 * halfaltlate.L) :=
  halfaltlate.dot_error_late_alternate rfl rfl rfl c Bs hL

/-- `a100`'s rate is MojoProof's `fuseRate binary32 8 24`,
`(n + 1) 2^-p (1 + U) + U` with `U` the toward-zero unit roundoff of binary32. -/
example : a100.rate = (8 + 1) * (2 : ℝ) ^ (-(24 : ℕ) : ℤ) *
    (1 + Model.unitRoundoffIn binary32 .towardZero) + Model.unitRoundoffIn binary32 .towardZero := by
  simp only [FDPA.rate, FDPA.uOut, a100]
  push_cast
  ring

/-- Review 93 F3: the operand exponent of zero is `max 0 emin` (`Int.log 2 0 = 0`), not the least
normal exponent: `0` in binary32 (emin −126) and in binary16 (emin −14). -/
example : opExp binary32 0 = 0 := by
  rw [opExp, abs_zero, Int.log_zero_right, show binary32.minNormalExponent = -126 from by decide]
  rfl

example : opExp binary16 0 = 0 := by
  rw [opExp, abs_zero, Int.log_zero_right, show binary16.minNormalExponent = -14 from by decide]
  rfl

/-- Operand exponents differ from value exponents: the bfloat16 subnormal `2^-130` has the
operand exponent `−126`, bfloat16's least normal exponent, where `⌊log₂⌋` gives `−130`. -/
example : opExp bfloat16 ((2 : ℝ) ^ (-130 : ℤ)) = -126 := by
  have h : Int.log 2 |(2 : ℝ) ^ (-130 : ℤ)| = -130 := by
    rw [abs_of_pos (by positivity)]
    exact_mod_cast Int.log_zpow (R := ℝ) (by norm_num : 1 < 2) (-130)
  rw [opExp, h, show bfloat16.minNormalExponent = -126 from by decide]
  rfl

/-- `toReal_overflowLimit_of_isIEEE`: FloatLib's overflow limit is `2^128` in binary32 and `2^16`
in binary16. `toReal_posMaxFinite_lt_overflowLimit` in bfloat16 and binary16. -/
example : (Model.overflowLimit binary32).toReal = 2 ^ 128 := by
  rw [toReal_overflowLimit_of_isIEEE (by decide),
    show binary32.maxNormalExponent = 127 from by decide]
  norm_num

example : (Model.overflowLimit binary16).toReal = 2 ^ 16 := by
  rw [toReal_overflowLimit_of_isIEEE (by decide),
    show binary16.maxNormalExponent = 15 from by decide]
  norm_num

example := toReal_posMaxFinite_lt_overflowLimit bfloat16
example := toReal_posMaxFinite_lt_overflowLimit binary16

/-- `fuseRound_toReal_of_isFinite`, `isFinite_fuseRound` and `fuseRound_eq_nativeOverflow` in
binary32 and in bfloat16, and the overflow branch computed in binary16 at `2^17`: `fuseRound`
returns `+∞` there. -/
example (s : ℚ) (hf : (fuseRound binary32 s).isFinite = true) :=
  fuseRound_toReal_of_isFinite (by decide) hf

example (s : ℚ) (hf : (fuseRound bfloat16 s).isFinite = true) :=
  fuseRound_toReal_of_isFinite (by decide) hf

example (s : ℚ) (hs : |(s : ℝ)| < 2 ^ (binary32.maxNormalExponent + 1)) :=
  isFinite_fuseRound binary32 hs

example (s : ℚ) (hs : |(s : ℝ)| < 2 ^ (bfloat16.maxNormalExponent + 1)) :=
  isFinite_fuseRound bfloat16 hs

example (s : ℚ) (hs : 2 ^ (binary32.maxNormalExponent + 1) ≤ |(s : ℝ)|) :=
  fuseRound_eq_nativeOverflow (by decide) hs

example (s : ℚ) (hs : 2 ^ (bfloat16.maxNormalExponent + 1) ≤ |(s : ℝ)|) :=
  fuseRound_eq_nativeOverflow (by decide) hs

example : fuseRound binary16 (2 ^ 17) = Model.nativeOverflow binary16 false := by
  have h := fuseRound_eq_nativeOverflow (fc := binary16) (s := 2 ^ 17) (by decide) (by
    rw [show binary16.maxNormalExponent = 15 from by decide]
    norm_num)
  rw [h]
  norm_num

/-! ## The fused block accumulation (`fuseAcc`) from `dot_error_weights` -/

-- The cast lemmas at two arguments each.
example (x : ℚ) := fuseTrunc_cast (-24) x
example (x : ℚ) := fuseTrunc_cast 3 x
example (x : ℚ) := fuseExp_eq_opExp binary32 x
example (x : ℚ) := fuseExp_eq_opExp bfloat16 x
example (xs : List (ℚ × ℤ)) := fuseTopExp_eq xs
example := fuseTopExp_eq [((1 : ℚ), (3 : ℤ)), (0, 7), (2, -1)]
/-- `fuseTopExp` computed: the zero addend's exponent `7` is skipped. -/
example : fuseTopExp [(1, 3), (0, 7), (2, -1)] = some 3 := by decide
-- `opWeight_nonneg` in binary32 and bfloat16.
example (x : Model binary32) := opWeight_nonneg x
example (x : Model bfloat16) := opWeight_nonneg x
example (xs : List (ℚ × ℤ)) := fuseSum_cast 24 xs
example (xs : List (ℚ × ℤ)) := fuseSum_cast 13 xs

/-- `fuseTrunc` computed: `5/2` and `-5/2` truncate toward zero to `2` and `-2` at `e = 0`, and
`3/8` to `1/4` at `e = -2`. -/
example : fuseTrunc 0 (5 / 2) = 2 ∧ fuseTrunc 0 (-5 / 2) = -2 ∧ fuseTrunc (-2) (3 / 8) = 1 / 4 := by
  refine ⟨?_, ?_, ?_⟩ <;> norm_num [fuseTrunc]

-- A pass and a fold at bfloat16 into binary32 (blocks of 8, 24 bits) and binary16 into
-- binary16 (blocks of 16, 25 bits).
example (r : Model binary32) (hr : r.isFinite = true) (ps : List (Model bfloat16 × Model bfloat16))
    (hps : ∀ q ∈ ps, q.1.isFinite = true ∧ q.2.isFinite = true)
    (hf : (fuseStep 24 r ps).isFinite = true) :=
  fuseStep_toReal (by decide) 8 24 hr hps hf
example (r : Model binary16) (hr : r.isFinite = true) (ps : List (Model binary16 × Model binary16))
    (hps : ∀ q ∈ ps, q.1.isFinite = true ∧ q.2.isFinite = true)
    (hf : (fuseStep 25 r ps).isFinite = true) :=
  fuseStep_toReal (by decide) 16 25 hr hps hf
example (J : ℕ) (r : Model binary32) (ps : List (Model bfloat16 × Model bfloat16)) :=
  fuseFold_toReal (by decide) 8 24 J r ps
example (J : ℕ) (r : Model binary16) (ps : List (Model binary16 × Model binary16)) :=
  fuseFold_toReal (by decide) 16 25 J r ps
-- B112: `fuseFDPA` reads the operand exponents, so a finite pass is its `blockVal`, at the two
-- parameter sets.
example (fc : FloatFormat) (n p : ℕ) : (fuseFDPA fc n p).alignRef = .operand := rfl
example (r : Model binary32) (hr : r.isFinite = true) (ps : List (Model bfloat16 × Model bfloat16))
    (hps : ∀ q ∈ ps, q.1.isFinite = true ∧ q.2.isFinite = true)
    (hf : (fuseStep 24 r ps).isFinite = true) :
    (fuseStep 24 r ps).toReal = (fuseFDPA binary32 8 24).blockVal r.toReal ps :=
  (fuseStep_toReal (by decide) 8 24 hr hps hf).trans
    ((fuseFDPA binary32 8 24).blockVal_operand rfl rfl _ _).symm
example (r : Model binary16) (hr : r.isFinite = true) (ps : List (Model binary16 × Model binary16))
    (hps : ∀ q ∈ ps, q.1.isFinite = true ∧ q.2.isFinite = true)
    (hf : (fuseStep 25 r ps).isFinite = true) :
    (fuseStep 25 r ps).toReal = (fuseFDPA binary16 16 25).blockVal r.toReal ps :=
  (fuseStep_toReal (by decide) 16 25 hr hps hf).trans
    ((fuseFDPA binary16 16 25).blockVal_operand rfl rfl _ _).symm

-- The blocks: their number, their size and their cover, at two block sizes.
example (ps : List ℕ) := length_fuseBlocks 8 3 ps
example (ps : List ℕ) := length_fuseBlocks 16 2 ps
example (ps : List ℕ) := length_le_of_mem_fuseBlocks 8 3 ps
example (ps : List ℕ) := length_le_of_mem_fuseBlocks 16 2 ps
example (g : ℕ → ℝ) (ps : List ℕ) (h : ps.length ≤ 3 * 8) := sum_fuseBlocks 8 g 3 ps h
example (g : ℕ → ℝ) (ps : List ℕ) (h : ps.length ≤ 2 * 16) := sum_fuseBlocks 16 g 2 ps h
example : fuseBlocks 2 3 [1, 2, 3, 4, 5] = [[1, 2], [3, 4], [5]] := rfl

/-! ## Sources of the fused accumulation

GPUCore/Num/FDPA.lean's operand-exponent and `fuse` definitions restate MojoProof's tensor-core
semantics, compared by reading only (MojoProof is not imported), so a theorem about them carries over only as
far as the two texts agree:

* `fuseExp` (and `opExp` over the reals): `expAt`, Sem/TensorCoreDef.lean:228.
* `fuseTrunc` (and `alignAt .towardZero`, `fuseTrunc_cast`): `truncAt`, Sem/TensorCoreDef.lean:231.
* `fuseTopExp` (and `topExpOf`): `topExp`, Sem/TensorCoreDef.lean:236.
* `fuseSum` (and `alignedSumOf .towardZero`, `fuseSum_cast`): `fuseSum`,
  Sem/TensorCoreDef.lean:241.
* `fuseRound`: `fuseRound`, Sem/TensorCoreDef.lean:250.
* `fuseAddend` (and `opAddends`' product entries): `prodAddend`, Sem/TensorCoreDef.lean:258.
* `fuseStep` (and `FDPA.opBlockVal` at `fuseFDPA`, `fuseStep_toReal`): `fuseStep`,
  Sem/TensorCoreDef.lean:265.
* `fuseFold` (and `FDPA.opChainVal` over `fuseBlocks`, `fuseFold_toReal`): `fuseFold`,
  Sem/TensorCoreDef.lean:272.
* `fuseAcc`: `fuseAcc`, Sem/TensorCoreDef.lean:279.
* `opWeight`: `wt`, Sem/TensorCoreAcc.lean:221.
* `(fuseFDPA fc n p).rate`: `fuseRate`, Sem/TensorCoreAcc.lean:226 (`fuseFDPA_rate` below); the
  bound of `FDPA.opDot_error` there: `fuseBound`, Sem/TensorCoreAcc.lean:232.
* `abs_alignedSumOf_sub_le` at `.towardZero`: `fuseSum_err`, Sem/TensorCoreAcc.lean:76.
* `FDPA.opBlock_error`: `fuseStep_err`, Sem/TensorCoreAcc.lean:290, over the reals.
* `FDPA.opDot_error` (and the form of `FDPA.dot_error`): `fuseFold_err`,
  Sem/TensorCoreAcc.lean:380, over the reals.
* `GPUCore.Num.fuseAcc_ok`: MojoProof's `fuseAcc_ok`, Sem/TensorCoreAcc.lean:452,

  ```
  theorem fuseAcc_ok {fi fc : FloatFormat} (hfc : fc.isIEEE = true) {n : ℕ} (hn : 0 < n) (p : ℕ)
      {K : ℕ} :
      AccBy (K := K) (fun x y => wt x * wt y) (fun c => |c.toReal| + 2 ^ fc.minNormalExponent)
        (fuseBound fc n p ((K + n - 1) / n)) (fuseAcc fi fc n p)
  ```

  with `AccBy` of Sem/TensorCore.lean:469; `mojo_fuseAcc_ok` below is that statement over the
  restated `AccBy`, `fuseRate` and `fuseBound`, derived from `GPUCore.Num.fuseAcc_ok`, which
  does not assume `c` finite. -/

/-- MojoProof's contract `AccBy` (Sem/TensorCore.lean:469), its `fuseRate` and `fuseBound`
(Sem/TensorCoreAcc.lean:226-233), restated here for the corollary in MojoProof's form. -/
def AccBy {fi fc : FloatFormat} {K : Nat} (mag : Model fi → Model fi → ℝ) (magC : Model fc → ℝ)
    (bnd : ℝ → ℝ) (acc : (Fin K → Model fi) → (Fin K → Model fi) → Model fc → Model fc) : Prop :=
  ∀ a b c, (∀ k, (a k).isFinite = true) → (∀ k, (b k).isFinite = true) → c.isFinite = true →
    (acc a b c).isFinite = true →
    |(acc a b c).toReal - (∑ k, (a k).toReal * (b k).toReal + c.toReal)| ≤
      bnd (∑ k, mag (a k) (b k) + magC c)

noncomputable def fuseRate (fc : FloatFormat) (n p : ℕ) : ℝ :=
  (n + 1) * (2 : ℝ) ^ (-(p : ℤ)) * (1 + Model.unitRoundoffIn fc .towardZero) +
    Model.unitRoundoffIn fc .towardZero

noncomputable def fuseBound (fc : FloatFormat) (n p J : ℕ) (W : ℝ) : ℝ :=
  ((1 + fuseRate fc n p) ^ J - 1) * (W + Model.underflowErrorIn fc .towardZero / fuseRate fc n p)

theorem fuseFDPA_rate (fc : FloatFormat) (n p : ℕ) : (fuseFDPA fc n p).rate = fuseRate fc n p := by
  simp only [FDPA.rate, FDPA.uOut, fuseFDPA, fuseRate]
  ring

/-- **MojoProof's `fuseAcc_ok`, in its form**: `AccBy` with the magnitudes `wt a · wt b`
(`opWeight`) and `|c| + 2 ^ emin`, and the bound `fuseBound fc n p ⌈K / n⌉`, for every IEEE `fc`,
every `fi`, `n ≥ 1`, `p` and `K`, from `GPUCore.Num.fuseAcc_ok`. -/
theorem mojo_fuseAcc_ok {fi fc : FloatFormat} (hfc : fc.isIEEE = true) {n : ℕ} (hn : 0 < n)
    (p : ℕ) {K : ℕ} :
    AccBy (K := K) (fun x y => opWeight x * opWeight y)
      (fun c => |c.toReal| + 2 ^ fc.minNormalExponent)
      (fuseBound fc n p ((K + n - 1) / n)) (fuseAcc fi fc n p) := by
  intro a b c ha hb _ hf
  have h := fuseAcc_ok hfc hn p a b c ha hb hf
  rwa [fuseFDPA_rate] at h

/-- `mojo_fuseAcc_ok` at MojoProof's `gridAcc` parameters (bfloat16 into binary32, blocks of 8,
24 bits) and at binary16 into binary16 with blocks of 16 and 25 bits. -/
example {K : ℕ} := mojo_fuseAcc_ok (fi := bfloat16) (fc := binary32) (K := K) (by decide)
  (by norm_num : 0 < 8) 24
example {K : ℕ} := mojo_fuseAcc_ok (fi := binary16) (fc := binary16) (K := K) (by decide)
  (by norm_num : 0 < 16) 25

-- `fuseAcc_ok` itself at the same two parameter sets.
example {K : ℕ} (a b : Fin K → Model bfloat16) (c : Model binary32) (ha : ∀ k, (a k).isFinite = true)
    (hb : ∀ k, (b k).isFinite = true) (hf : (fuseAcc bfloat16 binary32 8 24 a b c).isFinite = true) :=
  fuseAcc_ok (by decide) (by norm_num) 24 a b c ha hb hf
example {K : ℕ} (a b : Fin K → Model binary16) (c : Model binary16) (ha : ∀ k, (a k).isFinite = true)
    (hb : ∀ k, (b k).isFinite = true) (hf : (fuseAcc binary16 binary16 16 25 a b c).isFinite = true) :=
  fuseAcc_ok (by decide) (by norm_num) 25 a b c ha hb hf

end GPUCore.Tests.Num.FDPA
