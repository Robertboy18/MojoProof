module

import GPUCore.Num.Dot
import GPUCore.Num.Order
import GPUCore.Num.Rms
import GPUCore.Num.Rows

/-! # `GPUCore/Num/Order.lean` at two sizes and two formats each

Round 98. Every statement is an `example`: the constructors of `OrderSet` with their
depths (butterflies at 8 and 32 lanes, chains of 3 and 5 leaves, a graft, an FDPA chain of 2 and 3
blocks, `anyTree` at 3 and 6 leaves, the lane permutations decided), the error bound at a chain
(binary32, 3 leaves; bfloat16, 5 leaves), a butterfly-then-chain graft (bfloat16, 8 lanes of 4;
binary32, 32 lanes of 2) and the faithful corollary (binary16, any tree; binary32, a chain),
wrapping (8 bits, a chain, decided; 32 bits, the 32-lane butterfly) and saturation (int8 and
int32 ranges), `exact_of_cert` (binary32 integers through a chain; bfloat16 multiples of
`2 ^ -3` through the 8-lane butterfly), `FDPA.blockVal_eq_of_cert` at the V100 row (operand
exponents, binary16 inputs, grid `2 ^ -22`) and the A100-class parameters at value exponents
(bfloat16 inputs, grid `2 ^ -24`), `FDPA.chainVal_eq_of_cert` over two blocks at the same two
rows (grids `2 ^ -22` and `2 ^ -24`), and the reviewers' counterexample at binary32 (`25165824 + 3`) and
binary16 (`3072 + 3`). GPUCoreTest/Release.lean imports GPUCore.Num.Order; its `#lint_release`
skips it, as outside `releaseCone` (it imports nothing that imports GPUCore/Footprint.lean).

Round 99: the review's case as theorems, `r98_b16_case` (binary16, two
leaves `2 ^ 15`, `q = 15`, `M = 2 ^ 16`: the certificate's premises hold and `M` is above the
largest finite value `65504`, `b16_posMax_eq`) and `r98_b16_not_yields` (no tree over them
rounding to nearest yields a value); `OrderSet.not_yields_of_cert` again at four binary16 leaves
`2 ^ 14`; `NumRule.MeetsGrid` at `cr`, `faithful`, `oneOf` and `exact` in two formats each;
`FTree.AddsBy.yields_sum_of_grid` (bfloat16, a tree of 3 leaves; binary16, a chain of 4
subnormal leaves); `OrderSet.yields_of_cert_cr` and `OrderSet.exists_word_of_cert` (binary16, any
tree of 2 leaves `2 ^ 14`; binary32, a faithful chain of 4 integers with `Σ |n| < 2 ^ 24`).
`FDPA.chainInRange_of_cert` and `FDPA.chainWord_of_cert` (GPUCore/Num/Rms.lean) at the V100 row
(binary16 inputs) and the A100-class parameters at value exponents (bfloat16 inputs), every
certificate with `M ≤ 2 ^ 24`; `OrderSet.splitK` with its depth, its leaf count and its rules
(bfloat16, 4 chunks of 16 under a chain; binary32, 8 chunks of 4 under the 8-lane butterfly).

Round 100 (audit 98 F1's remainder): `FDPA.word_of_cert` (GPUCore/Num/Rms.lean) at every
addend timing and interleave, at four rows and two output formats: `hopperFp8SyncRow` (a late
addend, two interleaved blocks of 16; binary16 inputs, binary32 out, `M ≤ 2 ^ 24`), its fp8 → fp16
version `toF16 hopperFp8SyncRow` (bfloat16 inputs, binary16 out, `M ≤ 65504`), the Hopper row with a
late addend and no interleave (bfloat16 inputs, binary32 out) and the Ada fp8 row's fp8 → fp16
version interleaved with the addend in the block (13 fractional bits, binary16 inputs and out);
`FDPA.chain_of_cert` at `hopperFp8SyncRow` (`FDPA.ChainInRangeAlt`); and
`FDPA.stepsDivide_of_chainDivides` at the V100 row. The sharp chain bound
`OrderSet.chainPerm_abs_sub_sum_le_sharp` (binary32, 3 leaves; bfloat16, 5 leaves, both in any
order) and `FTree.abs_sub_sum_le_chain` with `NumRule.nearestLe_cr_nearest` (binary16, a chain of 4
leaves). The sharp bound at every tree `OrderSet.abs_sub_sum_le_sharp` (binary32, every nearest-even
tree of 4 leaves through `anyTree`; bfloat16, the 8-lane butterfly, balanced trees of depth 3).

Round 101: the tree bound `FTree.Yields.abs_sub_sum_le_tree` and
`OrderSet.abs_sub_sum_le_tree` (the chain statements derived for every rule and chain; binary16,
a balanced tree of 4 leaves; binary32, every tree of 4 leaves; bfloat16, the 8-lane butterfly);
`NumRule.abs_sub_le_sub_ufp` (binary16 and bfloat16, every real in range); the `n · u` chain
bound for rounded leaves `FTree.abs_sub_dot_le_chain` (binary16, a chain of 4 rounded products)
and `OrderSet.chainPerm_abs_sub_dot_le` (bfloat16, 5 rounded values in any order); its tree
form `FTree.Yields.abs_sub_dot_le_tree` (binary16, a balanced tree of 4 rounded products) and
`OrderSet.abs_sub_dot_le_tree` (bfloat16, the 8-lane butterfly); and B134's
property as round 100 worded it, `BetweenAboveUfp`, false for nearest-even binary16
(`not_betweenAboveUfp_b16`, one 5-term inner product, with `b16_roundAt_16393`).

Round 102: the inner-product theorems tested above moved to GPUCore/Num/Dot.lean, which
this file imports; their tests stay here, since they use `b16_posMax_eq` and `bf16_posMax_eq`
with the tests of GPUCore/Num/Order.lean. B134 (a), the `n · u` bound under `NumRule.ErrLe` at `u`
itself with `NumRule.NearestLe` and `NumRule.KeepsPow2`, is false: `not_dot_le_errLe_b16` and
`not_dot_le_errLe_bf16` (two leaves each, with `b16_roundAt_16785409` and `bf16_roundAt_263169`).
B134 (b): `FTree.Yields.abs_sub_dot_le_tree_of_mul_le` (binary16, the balanced tree of 4 rounded
products, `7` against `9`) and `OrderSet.abs_sub_dot_le_tree_of_mul_le` (bfloat16, the 8-lane
butterfly, `15` against `27`), and the exact-leaf term `(n - 1) (1 + u) ^ D` false for rounded
leaves (`not_dot_le_pred_b16`).

Round 111 (A62-GPU-14B): a fused node yields the FDPA's step value.
`FTree.yields_fusedChain` over one block and two blocks at the A100-class parameters at value exponents (bfloat16 inputs, 2
and 2 + 3 products) and the Hopper-class parameters at value exponents (binary16 inputs, 4 and
4 + 1 products), each leaf a real valued as itself (`id`), the blocks the exact products of the
operand words; at each, the kept bound `OrderSet.fdpaChain_abs_sub_sum_le` (rate `FDPA.rate`,
slack `FDPA.slack`) bounds the value yielded, the chain value `FDPA.chainVal`; and
`FTree.Yields.abs_sub_sum_le_errsWithin` at one mixed tree, a two-operand addition over a fused
node (binary32).
-/

namespace GPUCore.Tests.Num.Order

open FloatLib.Floats.Formats.BinaryInterchange FloatLib.Floats.Formats.BinaryInterchange.FloatFormat
open FloatLib.Floats.Formats.Flocq
open FloatLib.Numerics (binaryRadix)
open GPUCore GPUCore.Num

/-! ## Constructors and depths -/

/-- The lane permutations of the butterflies at 8 and 32 lanes, decided. -/
example : ∀ i < 8, (FTree.bflyLeaves [4, 2, 1] i).Perm (List.range 8) := by decide +kernel

example : ∀ i < 32, (FTree.bflyLeaves [16, 8, 4, 2, 1] i).Perm (List.range 32) := by
  decide +kernel

/-- An offset list that is not a butterfly: lane 0 sees lane 1 twice. -/
example : ¬ (FTree.bflyLeaves [1, 1] 0).Perm (List.range 4) := by decide +kernel

example : (OrderSet.butterfly (fo := binary32) (.cr .nearest) 8 [4, 2, 1]
    (by decide +kernel)).depth = 3 := rfl

example : (OrderSet.butterfly (fo := bfloat16) (.cr .nearest) 32 [16, 8, 4, 2, 1]
    (by decide +kernel)).depth = 5 := rfl

example (r : NumRule binary32) (i : ℕ) : (FTree.bfly r [16, 8, 4, 2, 1] i).depth = 5 :=
  FTree.depth_bfly r _ i

example (r : NumRule binary32) : (FTree.bfly r [4, 2, 1] 5).leaves = [5, 1, 7, 3, 4, 0, 6, 2] := by
  rw [FTree.bfly, FTree.leaves_bflyRev]
  decide

example (r : NumRule binary32) : (OrderSet.chainPerm r [0, 1, 2]).depth = 2 := rfl

example (r : NumRule bfloat16) : (OrderSet.chainPerm r [0, 1, 2, 3, 4]).depth = 4 := rfl

/-- A chain of 5 leaves in another order is a tree of the order set, of depth 4. -/
example (r : NumRule bfloat16) :
    FTree.chain r 3 [1, 4, 0, 2] ∈ (OrderSet.chainPerm r [0, 1, 2, 3, 4]).trees ∧
      (FTree.chain r 3 [1, 4, 0, 2]).depth = 4 :=
  ⟨⟨3, [1, 4, 0, 2], by decide, rfl⟩, FTree.depth_chain r 3 _⟩

example (r : NumRule binary32) : (FTree.chain r 2 [0, 1]).leaves = [2, 0, 1] :=
  FTree.leaves_chain r 2 _

/-- The graft of the 8-lane butterfly with chains of 4: 32 leaves, a permutation of `[0, 32)`,
depth `3 + 3`. -/
example (r : NumRule bfloat16) :
    (OrderSet.bflyChains r 8 [4, 2, 1] (by decide +kernel) 4).depth = 6 ∧
      (OrderSet.bflyChains r 8 [4, 2, 1] (by decide +kernel) 4).leaves.Perm (List.range 32) :=
  ⟨rfl, show ((List.range 8).flatMap (OrderSet.laneLeaves 8 4)).Perm (List.range 32) by
    decide +kernel⟩

example (r : NumRule binary32) :
    (OrderSet.bflyChains r 32 [16, 8, 4, 2, 1] (by decide +kernel) 2).depth = 6 := rfl

/-- A tree of the graft: lane 5's butterfly tree with each lane `j` replaced by a chain of its
values `j`, `j + 8`, `j + 16` and `j + 24`, of depth at most `6`. -/
example (r : NumRule bfloat16) :
    (FTree.bfly r [4, 2, 1] 5).bindLeaves (fun j => FTree.chain r j [j + 8, j + 16, j + 24]) ∈
      (OrderSet.bflyChains r 8 [4, 2, 1] (by decide +kernel) 4).trees := by
  refine ⟨_, ⟨5, by decide, rfl⟩, _, fun j _ => ⟨j, [j + 8, j + 16, j + 24], ?_, rfl⟩, rfl⟩
  simp only [OrderSet.laneLeaves]
  simp [List.range_succ]

example (p : FDPA) :
    (OrderSet.fdpaChain (fo := binary32) p 0 [[1, 2], [3, 4]]).depth = 2 ∧
      (FTree.fusedChain (fo := binary32) p 0 [[1, 2], [3, 4], [5, 6]]).depth = 3 :=
  ⟨rfl, FTree.depth_fusedChain p 0 _⟩

example (p : FDPA) :
    (FTree.fusedChain (fo := bfloat16) p 0 [[1, 2, 3, 4], [5, 6, 7, 8]]).leaves =
      [0, 1, 2, 3, 4, 5, 6, 7, 8] :=
  FTree.leaves_fusedChain p 0 _

example (P : NumRule binary16 → Prop) : (OrderSet.anyTree P [0, 1, 2]).depth = 2 := rfl

example (P : NumRule binary32 → Prop) : (OrderSet.anyTree P [0, 1, 2, 3, 4, 5]).depth = 5 := rfl

/-- The fixed tree `((0 + 1) + (2 + 3))`, of depth 2 over 4 leaves. -/
example (r : NumRule binary32) :
    (OrderSet.fixedTree (.add r (.add r (.leaf 0) (.leaf 1)) (.add r (.leaf 2) (.leaf 3)) :
      FTree binary32 ℕ)).depth = 2 := by
  simp [OrderSet.fixedTree, FTree.depth]

/-- The fixed chain of 4 binary16 leaves, of depth 3. -/
example (r : NumRule binary16) : (OrderSet.fixedTree (FTree.chain r 0 [1, 2, 3])).depth = 3 :=
  FTree.depth_chain r 0 _

/-! ## The error bound -/

/-- A chain of 3 binary32 values, nearest-even: `u = 2 ^ -24`, `η = 2 ^ -150`. -/
example (v : ℕ → ℝ) {t : FTree binary32 ℕ}
    (ht : t ∈ (OrderSet.chainPerm (.cr .nearest) [0, 1, 2]).trees) {y : ℝ} (hy : t.Yields v y) :
    |y - (v 0 + v 1 + v 2)| ≤ ((1 + 2 ^ (-24 : ℤ)) ^ 2 - 1) * (|v 0| + |v 1| + |v 2|) +
      2 * (1 + 2 ^ (-24 : ℤ)) ^ 2 * 2 ^ (-150 : ℤ) := by
  have h := OrderSet.chainPerm_abs_sub_sum_le [0, 1, 2] v ht hy
  have hu : Model.unitRoundoffAt binary32 = 2 ^ (-24 : ℤ) := by
    rw [Model.unitRoundoffAt, bpow_binaryRadix]; rfl
  have hη : Model.underflowErrorAt binary32 = 2 ^ (-150 : ℤ) := by
    rw [Model.underflowErrorAt, bpow_binaryRadix, show binary32.minSubnormalExponent - 1 = -150 by
      decide]
  rw [hu, hη] at h
  norm_num [add_assoc] at h ⊢
  linarith

/-- A chain of 5 bfloat16 values in any order, nearest-even: `u = 2 ^ -8`, `η = 2 ^ -134`. -/
example (v : ℕ → ℝ) {t : FTree bfloat16 ℕ}
    (ht : t ∈ (OrderSet.chainPerm (.cr .nearest) [0, 1, 2, 3, 4]).trees) {y : ℝ}
    (hy : t.Yields v y) :
    |y - ([0, 1, 2, 3, 4].map v).sum| ≤
      ((1 + 2 ^ (-8 : ℤ)) ^ 4 - 1) * ([0, 1, 2, 3, 4].map fun i => |v i|).sum +
        4 * (1 + 2 ^ (-8 : ℤ)) ^ 4 * 2 ^ (-134 : ℤ) := by
  have h := OrderSet.chainPerm_abs_sub_sum_le [0, 1, 2, 3, 4] v ht hy
  have hu : Model.unitRoundoffAt bfloat16 = 2 ^ (-8 : ℤ) := by
    rw [Model.unitRoundoffAt, bpow_binaryRadix]; rfl
  have hη : Model.underflowErrorAt bfloat16 = 2 ^ (-134 : ℤ) := by
    rw [Model.underflowErrorAt, bpow_binaryRadix, show bfloat16.minSubnormalExponent - 1 = -134 by
      decide]
  rw [hu, hη] at h
  norm_num at h
  norm_num
  linarith

/-- The butterfly-then-chain graft at bfloat16: 8 lanes of 4 values, depth 6, 32 leaves. -/
example (v : ℕ → ℝ) {t : FTree bfloat16 ℕ}
    (ht : t ∈ (OrderSet.bflyChains (.cr .nearest) 8 [4, 2, 1] (by decide +kernel) 4).trees)
    {y : ℝ} (hy : t.Yields v y) :
    |y - (((List.range 8).flatMap (OrderSet.laneLeaves 8 4)).map v).sum| ≤
      ((1 + 2 ^ (-8 : ℤ)) ^ 6 - 1) *
          (((List.range 8).flatMap (OrderSet.laneLeaves 8 4)).map fun i => |v i|).sum +
        31 * (1 + 2 ^ (-8 : ℤ)) ^ 6 * 2 ^ (-134 : ℤ) := by
  have h := OrderSet.bflyChains_abs_sub_sum_le v ht hy
  have hu : Model.unitRoundoffAt bfloat16 = 2 ^ (-8 : ℤ) := by
    rw [Model.unitRoundoffAt, bpow_binaryRadix]; rfl
  have hη : Model.underflowErrorAt bfloat16 = 2 ^ (-134 : ℤ) := by
    rw [Model.underflowErrorAt, bpow_binaryRadix, show bfloat16.minSubnormalExponent - 1 = -134 by
      decide]
  have hn : (((List.range 8).flatMap (OrderSet.laneLeaves 8 4)).length : ℝ) - 1 = 31 := by
    rw [show ((List.range 8).flatMap (OrderSet.laneLeaves 8 4)).length = 32 by decide]
    norm_num
  rw [hu, hη, hn] at h
  exact h

/-- The graft at binary32: 32 lanes of 2 values, depth 6, 64 leaves. -/
example (v : ℕ → ℝ) {t : FTree binary32 ℕ}
    (ht : t ∈ (OrderSet.bflyChains (.cr .nearest) 32 [16, 8, 4, 2, 1] (by decide +kernel)
      2).trees)
    {y : ℝ} (hy : t.Yields v y) :
    |y - (((List.range 32).flatMap (OrderSet.laneLeaves 32 2)).map v).sum| ≤
      ((1 + 2 ^ (-24 : ℤ)) ^ 6 - 1) *
          (((List.range 32).flatMap (OrderSet.laneLeaves 32 2)).map fun i => |v i|).sum +
        63 * (1 + 2 ^ (-24 : ℤ)) ^ 6 * 2 ^ (-150 : ℤ) := by
  have h := OrderSet.bflyChains_abs_sub_sum_le v ht hy
  have hu : Model.unitRoundoffAt binary32 = 2 ^ (-24 : ℤ) := by
    rw [Model.unitRoundoffAt, bpow_binaryRadix]; rfl
  have hη : Model.underflowErrorAt binary32 = 2 ^ (-150 : ℤ) := by
    rw [Model.underflowErrorAt, bpow_binaryRadix, show binary32.minSubnormalExponent - 1 = -150 by
      decide]
  have hn : (((List.range 32).flatMap (OrderSet.laneLeaves 32 2)).length : ℝ) - 1 = 63 := by
    rw [show ((List.range 32).flatMap (OrderSet.laneLeaves 32 2)).length = 64 by decide]
    norm_num
  rw [hu, hη, hn] at h
  exact h

/-- Any tree of 6 binary16 values whose additions are each correctly rounded in some mode or
faithful: the directed constants `2 ^ -10` and `2 ^ -24`, depth 5. -/
example (v : ℕ → ℝ) {t : FTree binary16 ℕ}
    (ht : t ∈ (OrderSet.anyTree (fun r => (∃ m, r = .cr m) ∨ r = .faithful)
      [0, 1, 2, 3, 4, 5]).trees) {y : ℝ} (hy : t.Yields v y) :
    |y - ([0, 1, 2, 3, 4, 5].map v).sum| ≤
      ((1 + 2 ^ (-10 : ℤ)) ^ 5 - 1) * ([0, 1, 2, 3, 4, 5].map fun i => |v i|).sum +
        5 * (1 + 2 ^ (-10 : ℤ)) ^ 5 * 2 ^ (-24 : ℤ) := by
  have h := OrderSet.abs_sub_sum_le_faithful _ v ht ht.1 hy
  have hu : Model.unitRoundoffIn binary16 .down = 2 ^ (-10 : ℤ) := by
    simp only [Model.unitRoundoffIn, Model.unitRoundoffAt, bpow_binaryRadix,
      Model.IEEERoundingMode.halfUlps, show binary16.fracWidth = 10 from rfl]
    norm_num
  have hη : Model.underflowErrorIn binary16 .down = 2 ^ (-24 : ℤ) := by
    rw [Model.underflowErrorIn, Model.underflowErrorAt, bpow_binaryRadix,
      show binary16.minSubnormalExponent - 1 = -25 by decide]
    norm_num [Model.IEEERoundingMode.halfUlps]
  rw [hu, hη] at h
  simp only [OrderSet.anyTree] at h
  norm_num at h ⊢
  linarith

/-- A chain of 3 binary32 values under round-up additions. -/
example (v : ℕ → ℝ) {t : FTree binary32 ℕ}
    (ht : t ∈ (OrderSet.chainPerm (.cr .up) [0, 1, 2]).trees) {y : ℝ} (hy : t.Yields v y) :
    |y - (v 0 + v 1 + v 2)| ≤ ((1 + 2 ^ (-23 : ℤ)) ^ 2 - 1) * (|v 0| + |v 1| + |v 2|) +
      2 * (1 + 2 ^ (-23 : ℤ)) ^ 2 * 2 ^ (-149 : ℤ) := by
  have h := OrderSet.abs_sub_sum_le_faithful _ v ht
    ((OrderSet.addsBy_of_mem_chainPerm ht).mono fun r hr => .inl ⟨.up, hr⟩) hy
  have hu : Model.unitRoundoffIn binary32 .down = 2 ^ (-23 : ℤ) := by
    simp only [Model.unitRoundoffIn, Model.unitRoundoffAt, bpow_binaryRadix,
      Model.IEEERoundingMode.halfUlps, show binary32.fracWidth = 23 from rfl]
    norm_num
  have hη : Model.underflowErrorIn binary32 .down = 2 ^ (-149 : ℤ) := by
    rw [Model.underflowErrorIn, Model.underflowErrorAt, bpow_binaryRadix,
      show binary32.minSubnormalExponent - 1 = -150 by decide]
    norm_num [Model.IEEERoundingMode.halfUlps]
  rw [hu, hη] at h
  simp only [OrderSet.chainPerm] at h
  norm_num [add_assoc] at h ⊢
  linarith

/-! ## FDPA chains: the value a fused node yields and its bound (A62-GPU-14B) -/

/-- The A100-class parameters at value exponents: 24 fractional bits, 8 products, truncation,
`floorSubC (-132) (-126)` at the value exponents. -/
def rowA : FDPA := tcRow 24 8 (.floorSubC (-132) (-126))

/-- The Hopper-class parameters at value exponents: 25 fractional bits, 16 products, truncation,
`floorSubC (-133) (-126)` at the value exponents. -/
def rowH : FDPA := tcRow 25 16 (.floorSubC (-133) (-126))

/-- `rowA` is `FDPA.Simple`. -/
theorem rowA_simple : rowA.Simple :=
  ⟨rfl, rfl, rfl, rfl, rfl, by simp [rowA, tcRow, AlignRule.cap], rfl⟩

/-- `rowH` is `FDPA.Simple`. -/
theorem rowH_simple : rowH.Simple :=
  ⟨rfl, rfl, rfl, rfl, rfl, by simp [rowH, tcRow, AlignRule.cap], rfl⟩

/-- One block of 2 bfloat16 products: the fused chain yields `rowA.chainVal c [P]`. -/
example (c : ℝ) (x y x' y' : Model bfloat16) :
    (FTree.fusedChain (fo := binary32) rowA c [FDPA.exactProds [(x, y), (x', y')]]).Yields id
      (rowA.chainVal c [[(x, y), (x', y')]]) :=
  FTree.yields_fusedChain rowA c (.cons (List.map_id _) .nil)

/-- Two blocks of 2 and 3 bfloat16 products: the fused chain yields the chain value. -/
example (c : ℝ) (a b d e g h k l m n : Model bfloat16) :
    (FTree.fusedChain (fo := binary32) rowA c
      [FDPA.exactProds [(a, b), (d, e)], FDPA.exactProds [(g, h), (k, l), (m, n)]]).Yields id
      (rowA.chainVal c [[(a, b), (d, e)], [(g, h), (k, l), (m, n)]]) :=
  FTree.yields_fusedChain rowA c (.cons (List.map_id _) (.cons (List.map_id _) .nil))

/-- One block of 4 binary16 products: the fused chain yields `rowH.chainVal c [P]`. -/
example (c : ℝ) (a b d e g h k l : Model binary16) :
    (FTree.fusedChain (fo := binary32) rowH c
      [FDPA.exactProds [(a, b), (d, e), (g, h), (k, l)]]).Yields id
      (rowH.chainVal c [[(a, b), (d, e), (g, h), (k, l)]]) :=
  FTree.yields_fusedChain rowH c (.cons (List.map_id _) .nil)

/-- Two blocks of 4 and 1 binary16 products: the fused chain yields the chain value. -/
example (c : ℝ) (a b d e g h k l m n : Model binary16) :
    (FTree.fusedChain (fo := binary32) rowH c
      [FDPA.exactProds [(a, b), (d, e), (g, h), (k, l)], FDPA.exactProds [(m, n)]]).Yields id
      (rowH.chainVal c [[(a, b), (d, e), (g, h), (k, l)], [(m, n)]]) :=
  FTree.yields_fusedChain rowH c (.cons (List.map_id _) (.cons (List.map_id _) .nil))

/-- The kept bound at one block of 2 bfloat16 products bounds the chain value: depth 1, 3
leaves. -/
example (c : ℝ) (x y x' y' : Model bfloat16) :
    |rowA.chainVal c [[(x, y), (x', y')]] -
        ((c :: FDPA.exactProds [(x, y), (x', y')]).map id).sum| ≤
      ((1 + rowA.rate) ^ 1 - 1) *
          ((c :: FDPA.exactProds [(x, y), (x', y')]).map fun i => |id i|).sum +
        (((c :: FDPA.exactProds [(x, y), (x', y')]).length : ℝ) - 1) * (1 + rowA.rate) ^ 1 *
          rowA.slack :=
  OrderSet.fdpaChain_abs_sub_sum_le (fo := binary32) rowA rowA_simple c
    (by simp [FDPA.exactProds, rowA, tcRow]) id
    (FTree.yields_fusedChain rowA c (.cons (List.map_id _) .nil))

/-- The kept bound at two blocks of 2 and 3 bfloat16 products bounds the chain value: depth 2, 6
leaves. -/
example (c : ℝ) (a b d e g h k l m n : Model bfloat16) :
    |rowA.chainVal c [[(a, b), (d, e)], [(g, h), (k, l), (m, n)]] -
        ((c :: (FDPA.exactProds [(a, b), (d, e)] ++ FDPA.exactProds [(g, h), (k, l), (m, n)])).map
          id).sum| ≤
      ((1 + rowA.rate) ^ 2 - 1) *
          ((c :: (FDPA.exactProds [(a, b), (d, e)] ++
            FDPA.exactProds [(g, h), (k, l), (m, n)])).map fun i => |id i|).sum +
        (((c :: (FDPA.exactProds [(a, b), (d, e)] ++
            FDPA.exactProds [(g, h), (k, l), (m, n)])).length : ℝ) - 1) *
          (1 + rowA.rate) ^ 2 * rowA.slack := by
  have h := OrderSet.fdpaChain_abs_sub_sum_le (fo := binary32) rowA rowA_simple c
    (Bs := [FDPA.exactProds [(a, b), (d, e)], FDPA.exactProds [(g, h), (k, l), (m, n)]])
    (by simp [FDPA.exactProds, rowA, tcRow]) id
    (FTree.yields_fusedChain rowA c (.cons (List.map_id _) (.cons (List.map_id _) .nil)))
  simpa only [List.flatten_cons, List.flatten_nil, List.append_nil, List.length_cons,
    List.length_nil, id_eq, zero_add, Nat.reduceAdd] using h

/-- The kept bound at one block of 4 binary16 products bounds the chain value: depth 1, 5
leaves. -/
example (c : ℝ) (a b d e g h k l : Model binary16) :
    |rowH.chainVal c [[(a, b), (d, e), (g, h), (k, l)]] -
        ((c :: FDPA.exactProds [(a, b), (d, e), (g, h), (k, l)]).map id).sum| ≤
      ((1 + rowH.rate) ^ 1 - 1) *
          ((c :: FDPA.exactProds [(a, b), (d, e), (g, h), (k, l)]).map fun i => |id i|).sum +
        (((c :: FDPA.exactProds [(a, b), (d, e), (g, h), (k, l)]).length : ℝ) - 1) *
          (1 + rowH.rate) ^ 1 * rowH.slack := by
  have h := OrderSet.fdpaChain_abs_sub_sum_le (fo := binary32) rowH rowH_simple c
    (Bs := [FDPA.exactProds [(a, b), (d, e), (g, h), (k, l)]])
    (by simp [FDPA.exactProds, rowH, tcRow]) id
    (FTree.yields_fusedChain rowH c (.cons (List.map_id _) .nil))
  simpa only [List.flatten_cons, List.flatten_nil, List.append_nil, List.length_cons,
    List.length_nil, id_eq, zero_add] using h

/-- The kept bound at two blocks of 4 and 1 binary16 products bounds the chain value: depth 2, 6
leaves. -/
example (c : ℝ) (a b d e g h k l m n : Model binary16) :
    |rowH.chainVal c [[(a, b), (d, e), (g, h), (k, l)], [(m, n)]] -
        ((c :: (FDPA.exactProds [(a, b), (d, e), (g, h), (k, l)] ++ FDPA.exactProds [(m, n)])).map
          id).sum| ≤
      ((1 + rowH.rate) ^ 2 - 1) *
          ((c :: (FDPA.exactProds [(a, b), (d, e), (g, h), (k, l)] ++
            FDPA.exactProds [(m, n)])).map fun i => |id i|).sum +
        (((c :: (FDPA.exactProds [(a, b), (d, e), (g, h), (k, l)] ++
            FDPA.exactProds [(m, n)])).length : ℝ) - 1) * (1 + rowH.rate) ^ 2 * rowH.slack := by
  have h := OrderSet.fdpaChain_abs_sub_sum_le (fo := binary32) rowH rowH_simple c
    (Bs := [FDPA.exactProds [(a, b), (d, e), (g, h), (k, l)], FDPA.exactProds [(m, n)]])
    (by simp [FDPA.exactProds, rowH, tcRow]) id
    (FTree.yields_fusedChain rowH c (.cons (List.map_id _) (.cons (List.map_id _) .nil)))
  simpa only [List.flatten_cons, List.flatten_nil, List.append_nil, List.length_cons,
    List.length_nil, id_eq, zero_add, Nat.reduceAdd] using h

/-- A mixed tree: a nearest-even binary32 addition of a leaf to a fused node of `rowA` over two
bfloat16 products. It yields the rounded sum of `c` and the step value, and
`FTree.Yields.abs_sub_sum_le_errsWithin` bounds it at depth 2 with the larger of the two rates
and slacks. -/
example (c : ℝ) (x y x' y' : Model bfloat16) {u η : ℝ} (hu : 0 ≤ u) (hη : 0 ≤ η)
    (hbu : rowA.BlockErrLe 2 u η) (hr : (NumRule.cr .nearest : NumRule binary32).ErrLe u η)
    {z : ℝ} (hz : (FTree.add (.cr .nearest) (.leaf c)
      (.fused rowA ((FDPA.exactProds [(x, y), (x', y')]).map .leaf) (.leaf (0 : ℝ))) :
        FTree binary32 ℝ).Yields id z) :
    |z - ((c :: (0 :: FDPA.exactProds [(x, y), (x', y')])).map id).sum| ≤
      ((1 + u) ^ 2 - 1) *
          ((c :: (0 :: FDPA.exactProds [(x, y), (x', y')])).map fun i => |id i|).sum +
        (((c :: (0 :: FDPA.exactProds [(x, y), (x', y')])).length : ℝ) - 1) * (1 + u) ^ 2 * η := by
  have h := hz.abs_sub_sum_le_errsWithin hu hη
    (.add hr (.leaf _) (.fused (by exact hbu) (by simp [FDPA.exactProds])
      (.leaf _))) (D := 2) (by simp [FTree.depth, FTree.depthList, FDPA.exactProds])
  simpa [FTree.leaves, FTree.leavesList, FDPA.exactProds] using h

/-! ## The parts of the FDPA chain bound, at `rowA` and `rowH`

Each general lemma behind `OrderSet.fdpaChain_abs_sub_sum_le`, at both rows: the slack is
nonnegative, a simple FDPA's block errs at its rate and slack, a fused chain errs within them, a
two-operand tree errs within the bounds of its additions, every tree has a leaf, the bound of an
order set's tree, and a second mixed tree. -/

/-- `FDPA.slack_nonneg` at `rowA`. -/
example : 0 ≤ rowA.slack := rowA.slack_nonneg

/-- `FDPA.slack_nonneg` at `rowH`. -/
example : 0 ≤ rowH.slack := rowH.slack_nonneg

/-- `FDPA.blockErrLe_of_simple` at `rowA`, blocks of 2 products. -/
example : rowA.BlockErrLe 2 rowA.rate rowA.slack :=
  rowA.blockErrLe_of_simple rowA_simple (by simp [rowA, tcRow])

/-- `FDPA.blockErrLe_of_simple` at `rowH`, blocks of 4 products. -/
example : rowH.BlockErrLe 4 rowH.rate rowH.slack :=
  rowH.blockErrLe_of_simple rowH_simple (by simp [rowH, tcRow])

/-- `FTree.errsWithin_fusedChain` at `rowA`, one block of 2 bfloat16 products. -/
example (c : ℝ) (x y x' y' : Model bfloat16) :
    (FTree.fusedChain (fo := binary32) rowA c [FDPA.exactProds [(x, y), (x', y')]]).ErrsWithin
      rowA.rate rowA.slack :=
  FTree.errsWithin_fusedChain rowA rowA_simple c (by simp [FDPA.exactProds, rowA, tcRow])

/-- `FTree.errsWithin_fusedChain` at `rowH`, two blocks of 4 and 1 binary16 products. -/
example (c : ℝ) (a b d e g h k l m n : Model binary16) :
    (FTree.fusedChain (fo := binary32) rowH c
      [FDPA.exactProds [(a, b), (d, e), (g, h), (k, l)], FDPA.exactProds [(m, n)]]).ErrsWithin
      rowH.rate rowH.slack :=
  FTree.errsWithin_fusedChain rowH rowH_simple c (by simp [FDPA.exactProds, rowH, tcRow])

/-- `FTree.AddsBy.errsWithin` at one nearest-even binary32 addition. -/
example (a b : ℝ) {u η : ℝ} (hr : (NumRule.cr .nearest : NumRule binary32).ErrLe u η) :
    (FTree.add (.cr .nearest) (.leaf a) (.leaf b) : FTree binary32 ℝ).ErrsWithin u η :=
  FTree.AddsBy.errsWithin (.add hr (.leaf a) (.leaf b))

/-- `FTree.AddsBy.errsWithin` at two binary16 additions toward zero, depth 2. -/
example (a b d : ℝ) {u η : ℝ} (hr : (NumRule.cr .towardZero : NumRule binary16).ErrLe u η) :
    (FTree.add (.cr .towardZero) (.add (.cr .towardZero) (.leaf a) (.leaf b)) (.leaf d) :
      FTree binary16 ℝ).ErrsWithin u η :=
  FTree.AddsBy.errsWithin (.add hr (.add hr (.leaf a) (.leaf b)) (.leaf d))

/-- `FTree.one_le_length_leaves` at a fused chain of `rowA`. -/
example (c : ℝ) (x y x' y' : Model bfloat16) :
    1 ≤ (FTree.fusedChain (fo := binary32) rowA c
      [FDPA.exactProds [(x, y), (x', y')]]).leaves.length :=
  FTree.one_le_length_leaves _

/-- `FTree.one_le_length_leaves` at one binary16 addition of two leaves. -/
example (a b : ℕ) :
    1 ≤ (FTree.add (.cr .nearest) (.leaf a) (.leaf b) : FTree binary16 ℕ).leaves.length :=
  FTree.one_le_length_leaves _

/-- `OrderSet.abs_sub_sum_le_errsWithin` at `OrderSet.fdpaChain rowA c [B]`, 2 bfloat16
products: depth 1, 3 leaves. -/
example (c : ℝ) (x y x' y' : Model bfloat16) {z : ℝ}
    (hz : (FTree.fusedChain (fo := binary32) rowA c
      [FDPA.exactProds [(x, y), (x', y')]]).Yields id z) :
    |z - ((c :: FDPA.exactProds [(x, y), (x', y')]).map id).sum| ≤
      ((1 + rowA.rate) ^ 1 - 1) *
          ((c :: FDPA.exactProds [(x, y), (x', y')]).map fun i => |id i|).sum +
        (((c :: FDPA.exactProds [(x, y), (x', y')]).length : ℝ) - 1) * (1 + rowA.rate) ^ 1 *
          rowA.slack :=
  (OrderSet.fdpaChain (fo := binary32) rowA c
    [FDPA.exactProds [(x, y), (x', y')]]).abs_sub_sum_le_errsWithin rowA.rate_pos.le
    rowA.slack_nonneg id (Set.mem_singleton _)
    (FTree.errsWithin_fusedChain rowA rowA_simple c (by simp [FDPA.exactProds, rowA, tcRow])) hz

/-- `OrderSet.abs_sub_sum_le_errsWithin` at `OrderSet.fdpaChain rowH c [B]`, 2 binary16
products: depth 1, 3 leaves. -/
example (c : ℝ) (x y x' y' : Model binary16) {z : ℝ}
    (hz : (FTree.fusedChain (fo := binary32) rowH c
      [FDPA.exactProds [(x, y), (x', y')]]).Yields id z) :
    |z - ((c :: FDPA.exactProds [(x, y), (x', y')]).map id).sum| ≤
      ((1 + rowH.rate) ^ 1 - 1) *
          ((c :: FDPA.exactProds [(x, y), (x', y')]).map fun i => |id i|).sum +
        (((c :: FDPA.exactProds [(x, y), (x', y')]).length : ℝ) - 1) * (1 + rowH.rate) ^ 1 *
          rowH.slack :=
  (OrderSet.fdpaChain (fo := binary32) rowH c
    [FDPA.exactProds [(x, y), (x', y')]]).abs_sub_sum_le_errsWithin rowH.rate_pos.le
    rowH.slack_nonneg id (Set.mem_singleton _)
    (FTree.errsWithin_fusedChain rowH rowH_simple c (by simp [FDPA.exactProds, rowH, tcRow])) hz

/-- A second mixed tree for `FTree.Yields.abs_sub_sum_le_errsWithin`: a binary32 addition toward
zero of a leaf to a fused node of `rowH` over two binary16 products, at depth 2. -/
example (c : ℝ) (x y x' y' : Model binary16) {u η : ℝ} (hu : 0 ≤ u) (hη : 0 ≤ η)
    (hbu : rowH.BlockErrLe 2 u η) (hr : (NumRule.cr .towardZero : NumRule binary32).ErrLe u η)
    {z : ℝ} (hz : (FTree.add (.cr .towardZero) (.leaf c)
      (.fused rowH ((FDPA.exactProds [(x, y), (x', y')]).map .leaf) (.leaf (0 : ℝ))) :
        FTree binary32 ℝ).Yields id z) :
    |z - ((c :: (0 :: FDPA.exactProds [(x, y), (x', y')])).map id).sum| ≤
      ((1 + u) ^ 2 - 1) *
          ((c :: (0 :: FDPA.exactProds [(x, y), (x', y')])).map fun i => |id i|).sum +
        (((c :: (0 :: FDPA.exactProds [(x, y), (x', y')])).length : ℝ) - 1) * (1 + u) ^ 2 * η := by
  have h := hz.abs_sub_sum_le_errsWithin hu hη
    (.add hr (.leaf _) (.fused (by exact hbu) (by simp [FDPA.exactProds])
      (.leaf _))) (D := 2) (by simp [FTree.depth, FTree.depthList, FDPA.exactProds])
  simpa [FTree.leaves, FTree.leavesList, FDPA.exactProds] using h

/-! ## Sums of squares -/

/-- The squares of 32 binary32 values through the 32-lane butterfly, nearest-even: depth 5. -/
example (x : ℕ → ℝ) (B : ℝ) (hB : ∀ i < 32, x i ^ 2 ≤ B) (i : ℕ) (hi : i < 32) {y : ℝ}
    (hy : (FTree.bfly (fo := binary32) (.cr .nearest) [16, 8, 4, 2, 1] i).Yields
      (fun j => x j ^ 2) y) :
    |y - ((List.range 32).map fun j => x j ^ 2).sum| ≤
        ((1 + 2 ^ (-24 : ℤ)) ^ 5 - 1) * ((List.range 32).map fun j => x j ^ 2).sum +
          31 * (1 + 2 ^ (-24 : ℤ)) ^ 5 * 2 ^ (-150 : ℤ) ∧
      |y| ≤ (1 + 2 ^ (-24 : ℤ)) ^ 5 * (32 * B + 31 * 2 ^ (-150 : ℤ)) := by
  have h := (OrderSet.butterfly (.cr .nearest) 32 _ (by decide +kernel)).abs_sub_sum_le_of_nonneg
    (η := Model.underflowErrorIn binary32 .nearest) (Model.unitRoundoffIn_pos binary32 .nearest).le
    (mul_nonneg (Nat.cast_nonneg _) (Model.underflowErrorAt_pos binary32).le) (fun j => x j ^ 2)
    (fun j _ => sq_nonneg _) (fun j hj => hB j (List.mem_range.1 hj)) ⟨i, hi, rfl⟩
    ((FTree.addsBy_bfly _ _ i).mono fun r hr => hr ▸ NumRule.errLe_cr .nearest) hy
  have hu : Model.unitRoundoffIn binary32 .nearest = 2 ^ (-24 : ℤ) := by
    rw [Model.unitRoundoffIn_nearest, Model.unitRoundoffAt, bpow_binaryRadix]; rfl
  have hη : Model.underflowErrorIn binary32 .nearest = 2 ^ (-150 : ℤ) := by
    rw [Model.underflowErrorIn_nearest, Model.underflowErrorAt, bpow_binaryRadix,
      show binary32.minSubnormalExponent - 1 = -150 by decide]
  rw [hu, hη] at h
  simp only [OrderSet.butterfly, List.length_range] at h
  norm_num at h ⊢
  exact ⟨h.1, h.2.1⟩

/-- The squares of 5 bfloat16 values through any chain, faithful additions: depth 4, the directed
constants `2 ^ -7` and `2 ^ -133`. -/
example (x : ℕ → ℝ) (B : ℝ) (hB : ∀ i ∈ [0, 1, 2, 3, 4], x i ^ 2 ≤ B) {t : FTree bfloat16 ℕ}
    (ht : t ∈ (OrderSet.chainPerm .faithful [0, 1, 2, 3, 4]).trees) {y : ℝ}
    (hy : t.Yields (fun j => x j ^ 2) y) :
    |y - ([0, 1, 2, 3, 4].map fun j => x j ^ 2).sum| ≤
        ((1 + 2 ^ (-7 : ℤ)) ^ 4 - 1) * ([0, 1, 2, 3, 4].map fun j => x j ^ 2).sum +
          4 * (1 + 2 ^ (-7 : ℤ)) ^ 4 * 2 ^ (-133 : ℤ) ∧
      |y| ≤ (1 + 2 ^ (-7 : ℤ)) ^ 4 * (5 * B + 4 * 2 ^ (-133 : ℤ)) := by
  have h := (OrderSet.chainPerm .faithful [0, 1, 2, 3, 4]).abs_sub_sum_le_of_nonneg
    (η := Model.underflowErrorIn bfloat16 .down) (Model.unitRoundoffIn_pos bfloat16 .down).le
    (mul_nonneg (Nat.cast_nonneg _) (Model.underflowErrorAt_pos bfloat16).le) (fun j => x j ^ 2)
    (fun j _ => sq_nonneg _) hB ht
    ((OrderSet.addsBy_of_mem_chainPerm ht).mono fun r hr => hr ▸ NumRule.errLe_faithful) hy
  have hu : Model.unitRoundoffIn bfloat16 .down = 2 ^ (-7 : ℤ) := by
    simp only [Model.unitRoundoffIn, Model.unitRoundoffAt, bpow_binaryRadix,
      Model.IEEERoundingMode.halfUlps, show bfloat16.fracWidth = 7 from rfl]
    norm_num
  have hη : Model.underflowErrorIn bfloat16 .down = 2 ^ (-133 : ℤ) := by
    rw [Model.underflowErrorIn, Model.underflowErrorAt, bpow_binaryRadix,
      show bfloat16.minSubnormalExponent - 1 = -134 by decide]
    norm_num [Model.IEEERoundingMode.halfUlps]
  rw [hu, hη] at h
  simp only [OrderSet.chainPerm] at h
  norm_num at h ⊢
  exact ⟨h.1, h.2.1⟩

/-! ## Integer rules -/

/-- Wrapping at 8 bits: `100 + 100 + 100 = 300` wraps to `44` in every chain order, decided. -/
example :
    (FTree.chain (fo := binary32) (.cr .nearest) 0 [1, 2]).intVal (.wrap 8) (fun _ => 100) = 44 ∧
      (FTree.chain (fo := binary32) (.cr .nearest) 2 [1, 0]).intVal (.wrap 8) (fun _ => 100) =
        44 := by
  decide +kernel

example (r : NumRule binary32) (v : ℕ → ℤ) {t t' : FTree binary32 ℕ}
    (ht : t ∈ (OrderSet.chainPerm r [0, 1, 2]).trees)
    (ht' : t' ∈ (OrderSet.chainPerm r [0, 1, 2]).trees) :
    t.intVal (.wrap 8) v = t'.intVal (.wrap 8) v :=
  OrderSet.intWrap_orderFree _ 8 v ht ht'

/-- Wrapping at 32 bits on the 32-lane butterfly: every lane holds the wrapped sum. -/
example (r : NumRule binary32) (v : ℕ → ℤ) (i : ℕ) (hi : i < 32) :
    (FTree.bfly r [16, 8, 4, 2, 1] i).intVal (.wrap 32) v =
      Int.bmod ((List.range 32).map v).sum (2 ^ 32) :=
  OrderSet.intVal_wrap (OrderSet.butterfly r 32 _ (by decide +kernel)) 32 v ⟨i, hi, rfl⟩

/-- Saturation to the int8 range under the certificate `Σ |v| ≤ 127`. -/
example (r : NumRule binary16) (v : ℕ → ℤ) (hv : |v 0| + |v 1| + |v 2| ≤ 127)
    {t : FTree binary16 ℕ} (ht : t ∈ (OrderSet.chainPerm r [0, 1, 2]).trees) :
    t.intVal (.satfinite (-128) 127) v = v 0 + v 1 + v 2 := by
  have h := OrderSet.intVal_satfinite _ (lo := -128) (hi := 127) (C := 127) (by norm_num) le_rfl
    v (by simpa [OrderSet.chainPerm, add_assoc] using hv) ht
  simpa [OrderSet.chainPerm, add_assoc] using h

/-- Saturation to the int32 range on the 8-lane butterfly, `PTX .satfinite` with
`Σ |v| ≤ MAX_INT32`. -/
example (r : NumRule binary32) (v : ℕ → ℤ)
    (hv : ((List.range 8).map fun i => |v i|).sum ≤ 2 ^ 31 - 1) (i : ℕ) (hi : i < 8) :
    (FTree.bfly r [4, 2, 1] i).intVal (.satfinite (-2 ^ 31) (2 ^ 31 - 1)) v =
      ((List.range 8).map v).sum :=
  OrderSet.intVal_satfinite (OrderSet.butterfly r 8 _ (by decide +kernel)) (by norm_num) le_rfl v
    hv ⟨i, hi, rfl⟩

/-! ## Exactness on a power-of-two grid -/

/-- Integers through any chain of 4 binary32 values, nearest-even, are exact while
`Σ |n| < 2 ^ 24`. -/
example (n : ℕ → ℤ) (hn : ([0, 1, 2, 3].map fun i => |(n i : ℝ)|).sum < 2 ^ 24)
    {t : FTree binary32 ℕ} (ht : t ∈ (OrderSet.chainPerm (.cr .nearest) [0, 1, 2, 3]).trees)
    {y : ℝ} (hy : t.Yields (fun i => (n i : ℝ)) y) :
    y = ([0, 1, 2, 3].map fun i => (n i : ℝ)).sum :=
  OrderSet.exact_of_cert_cr _ _
    ⟨0, _, by
      intro x hx
      obtain ⟨i, -, rfl⟩ := List.mem_map.1 hx
      exact ⟨n i, by simp⟩, le_rfl⟩ (show binary32.minSubnormalExponent ≤ 0 by decide)
    (by simpa [OrderSet.chainPerm, List.map_map, Function.comp_def,
      show binary32.fracWidth = 23 from rfl] using hn) ht
    ((OrderSet.addsBy_of_mem_chainPerm ht).mono fun r hr => .inl ⟨.nearest, hr⟩) hy

/-- Multiples of `2 ^ -3` through the 8-lane bfloat16 butterfly, round toward zero, are exact
while `Σ |k| 2 ^ -3 < 2 ^ 8 · 2 ^ -3`. -/
example (k : ℕ → ℤ)
    (hk : ((List.range 8).map fun i => |(k i : ℝ) * 2 ^ (-3 : ℤ)|).sum < 2 ^ 8 * 2 ^ (-3 : ℤ))
    (i : ℕ) (hi : i < 8) {y : ℝ}
    (hy : (FTree.bfly (fo := bfloat16) (.cr .towardZero) [4, 2, 1] i).Yields
      (fun j => (k j : ℝ) * 2 ^ (-3 : ℤ)) y) :
    y = ((List.range 8).map fun j => (k j : ℝ) * 2 ^ (-3 : ℤ)).sum :=
  OrderSet.exact_of_cert (OrderSet.butterfly _ 8 _ (by decide +kernel)) _
    ⟨-3, _, by
      intro x hx
      obtain ⟨j, -, rfl⟩ := List.mem_map.1 hx
      exact ⟨k j, rfl⟩, le_rfl⟩ (show bfloat16.minSubnormalExponent ≤ -3 by decide)
    (by simpa [OrderSet.butterfly, List.map_map, Function.comp_def,
      show bfloat16.fracWidth = 7 from rfl] using hk) ⟨i, hi, rfl⟩
    ((FTree.addsBy_bfly _ _ i).mono fun r hr => hr ▸ NumRule.fixesGrid_cr .towardZero) hy

/-! ## One FDPA block and a chain of blocks on a power-of-two grid -/

/-- V100 (`voltaRow`: 23 fractional bits at operand exponents, binary16 inputs; Khattak and
Mikaitis §4.1.1, paper.txt:425): `c = 0`, `p₁ = 1.5 × 1.5` and `p₂ = p₃ = 2⁻¹² · 2⁻¹⁰` on the
grid `2⁻²²`, where `e_ref - F = 0 - 23` divides it and `Σ |x| < 2 ^ 24 · 2⁻²²`, so the block is
exact, `2.25 + 2⁻²¹`. The certificate is sufficient, not necessary: at the paper's
`p₂ = p₃ = 2⁻²³` the grid is `2⁻²³`, `Σ |x| = 2.25 + 2⁻²²` is above `2 ^ 24 · 2⁻²³`, and the block
is still exact (`volta_three_halves` in GPUCoreTest/num/Rows.lean); at `p₁ = 1 × 2.25`,
`e_ref - F = 1 - 23` does not divide `2⁻²³` and the block drops both products
(`volta_one_mul`). -/
example (a x y : Model binary16) (ha : a.toReal = 3 / 2) (hx : x.toReal = 2 ^ (-12 : ℤ))
    (hy : y.toReal = 2 ^ (-10 : ℤ)) :
    voltaRow.blockVal 0 [(a, a), (x, y), (x, y)] = 9 / 4 + 2 ^ (-21 : ℤ) := by
  have hl : ∀ z : ℤ, Int.log 2 |(2 : ℝ) ^ z| = z := fun z => by
    rw [abs_of_pos (zpow_pos (by norm_num) z)]
    exact_mod_cast Int.log_zpow (R := ℝ) (b := 2) (by norm_num) z
  have ea : opExp binary16 a.toReal = 0 := by
    rw [opExp, ha, abs_of_pos (by norm_num : (0 : ℝ) < 3 / 2),
      Int.log_of_one_le_right 2 (by norm_num : (1 : ℝ) ≤ 3 / 2),
      (Nat.floor_eq_iff (n := 1) (by norm_num)).2 ⟨by norm_num, by norm_num⟩, Nat.log_one_right]
    exact max_eq_left (by decide)
  have ex : opExp binary16 x.toReal = -12 := by
    rw [opExp, hx, hl]
    exact max_eq_left (by decide)
  have ey : opExp binary16 y.toReal = -10 := by
    rw [opExp, hy, hl]
    exact max_eq_left (by decide)
  have hv : ([(a, a), (x, y), (x, y)].map fun q => voltaRow.inVal q.1 * voltaRow.inVal q.2) =
      [9 / 4, 2 ^ (-22 : ℤ), 2 ^ (-22 : ℤ)] := by
    norm_num [FDPA.inVal, voltaRow, tcRow, ha, hx, hy]
  have hA : voltaRow.inAddends 0 [(a, a), (x, y), (x, y)] =
      [(0, opExp voltaRow.out 0), (9 / 4, 0), (2 ^ (-22 : ℤ), -22), (2 ^ (-22 : ℤ), -22)] := by
    rw [FDPA.inAddends_of_ftz _ rfl]
    simp only [opAddends, List.map_cons, List.map_nil, ea, ex, ey]
    simp only [ha, hx, hy]
    norm_num
  have ht : topExpOf [((0 : ℝ), opExp voltaRow.out 0), (9 / 4, 0), (2 ^ (-22 : ℤ), -22),
      (2 ^ (-22 : ℤ), -22)] = some 0 := by
    simp [topExpOf]
  refine (voltaRow.blockVal_eq_of_cert 0 _ ⟨-22, 9 / 4 + 2 ^ (-21 : ℤ), ?_, ?_⟩ ?_ ?_ ?_).trans ?_
  · rw [hv]
    intro z hz
    simp only [List.mem_cons, List.not_mem_nil, or_false] at hz
    rcases hz with rfl | rfl | rfl | rfl
    exacts [⟨0, by simp⟩, ⟨9 * 2 ^ 20, by norm_num⟩, ⟨1, by simp⟩, ⟨1, by simp⟩]
  · rw [hv]
    simp only [List.map_cons, List.map_nil, List.sum_cons, List.sum_nil, abs_zero,
      abs_of_pos (show (0 : ℝ) < 9 / 4 by norm_num),
      abs_of_pos (show (0 : ℝ) < 2 ^ (-22 : ℤ) by positivity)]
    norm_num
  · intro e he
    rw [FDPA.blockRefExp] at he
    simp only [show voltaRow.alignRef.atOperands = true from rfl, ↓reduceIte] at he
    rw [hA, ht] at he
    simp at he
    subst he
    norm_num [voltaRow, tcRow, AlignRule.ref]
  · show voltaRow.out.minSubnormalExponent ≤ -22
    decide
  · show (9 / 4 + 2 ^ (-21 : ℤ) : ℝ) < 2 ^ (voltaRow.out.fracWidth + 1) * 2 ^ (-22 : ℤ)
    rw [show voltaRow.out.fracWidth = 23 from rfl]
    norm_num
  · rw [hv]
    norm_num

/-- The A100-class parameters at value exponents (24 fractional bits, `floorSubC (-132) (-126)`,
bfloat16 inputs): `c = 2⁻¹` and two products `2⁻¹² · 2⁻¹²` on the grid `2⁻²⁴`, where
`e_ref - F = -1 - 24` divides it, so the block is exact, `2⁻¹ + 2⁻²³`. -/
example (x : Model bfloat16) (hx : x.toReal = 2 ^ (-12 : ℤ)) :
    (tcRow 24 8 (.floorSubC (-132) (-126))).blockVal (2 ^ (-1 : ℤ)) [(x, x), (x, x)] =
      2 ^ (-1 : ℤ) + 2 ^ (-23 : ℤ) := by
  have hl : ∀ z : ℤ, Int.log 2 |(2 : ℝ) ^ z| = z := fun z => by
    rw [abs_of_pos (zpow_pos (by norm_num) z)]
    exact_mod_cast Int.log_zpow (R := ℝ) (b := 2) (by norm_num) z
  have hv : ([(x, x), (x, x)].map fun q => (tcRow 24 8 (.floorSubC (-132) (-126))).inVal q.1 *
      (tcRow 24 8 (.floorSubC (-132) (-126))).inVal q.2) = [2 ^ (-24 : ℤ), 2 ^ (-24 : ℤ)] := by
    norm_num [FDPA.inVal, tcRow, hx]
  have ht : topExp [(2 : ℝ) ^ (-1 : ℤ), 2 ^ (-24 : ℤ), 2 ^ (-24 : ℤ)] = some (-1) := by
    rw [topExp, List.filter_eq_self.2 (by simp)]
    simp only [List.map_cons, List.map_nil, hl]
    decide
  refine ((tcRow 24 8 (.floorSubC (-132) (-126))).blockVal_eq_of_cert _ _
    ⟨-24, 2 ^ (-1 : ℤ) + 2 ^ (-23 : ℤ), ?_, ?_⟩ ?_ ?_ ?_).trans ?_
  · rw [hv]
    intro z hz
    simp only [List.mem_cons, List.not_mem_nil, or_false] at hz
    rcases hz with rfl | rfl | rfl
    exacts [⟨2 ^ 23, by norm_num⟩, ⟨1, by simp⟩, ⟨1, by simp⟩]
  · rw [hv]
    simp only [List.map_cons, List.map_nil, List.sum_cons, List.sum_nil,
      abs_of_pos (show (0 : ℝ) < 2 ^ (-1 : ℤ) by positivity),
      abs_of_pos (show (0 : ℝ) < 2 ^ (-24 : ℤ) by positivity)]
    norm_num
  · intro e he
    rw [FDPA.blockRefExp] at he
    simp only [show (tcRow 24 8 (.floorSubC (-132) (-126))).alignRef.atOperands = false from rfl,
      Bool.false_eq_true, ↓reduceIte] at he
    rw [hv, ht] at he
    simp at he
    subst he
    simp only [tcRow, AlignRule.ref]
    split_ifs <;> norm_num
  · show (tcRow 24 8 (.floorSubC (-132) (-126))).out.minSubnormalExponent ≤ -24
    decide
  · show (2 ^ (-1 : ℤ) + 2 ^ (-23 : ℤ) : ℝ) <
      2 ^ ((tcRow 24 8 (.floorSubC (-132) (-126))).out.fracWidth + 1) * 2 ^ (-24 : ℤ)
    rw [show (tcRow 24 8 (.floorSubC (-132) (-126))).out.fracWidth = 23 from rfl]
    norm_num
  · rw [hv]
    norm_num

/-- A chain of two V100 blocks (`voltaRow`, binary16 inputs) from `c = 0`: `1 × 1`, then
`2⁻¹² · 2⁻¹⁰` onto the accumulator `1`, on the grid `2⁻²²`, with `e_ref - F = 0 - 23` at both
blocks: the chain is exact, `1 + 2⁻²²`. -/
example (a x y : Model binary16) (ha : a.toReal = 1) (hx : x.toReal = 2 ^ (-12 : ℤ))
    (hy : y.toReal = 2 ^ (-10 : ℤ)) :
    voltaRow.chainVal 0 [[(a, a)], [(x, y)]] = 1 + 2 ^ (-22 : ℤ) := by
  have hl : ∀ z : ℤ, Int.log 2 |(2 : ℝ) ^ z| = z := fun z => by
    rw [abs_of_pos (zpow_pos (by norm_num) z)]
    exact_mod_cast Int.log_zpow (R := ℝ) (b := 2) (by norm_num) z
  have ea : opExp binary16 a.toReal = 0 := by
    rw [opExp, ha, abs_one, Int.log_one_right]
    exact max_eq_left (by decide)
  have e1 : opExp voltaRow.out 1 = 0 := by
    rw [opExp, abs_one, Int.log_one_right]
    exact max_eq_left (by decide)
  have ex : opExp binary16 x.toReal = -12 := by
    rw [opExp, hx, hl]
    exact max_eq_left (by decide)
  have ey : opExp binary16 y.toReal = -10 := by
    rw [opExp, hy, hl]
    exact max_eq_left (by decide)
  have hv : (([[(a, a)], [(x, y)]] : List (List (Model binary16 × Model binary16))).flatten.map
      fun r => voltaRow.inVal r.1 * voltaRow.inVal r.2) = [1, 2 ^ (-22 : ℤ)] := by
    norm_num [FDPA.inVal, voltaRow, tcRow, ha, hx, hy]
  have hc1 : (0 : ℝ) + ([(a, a)].map fun r => voltaRow.inVal r.1 * voltaRow.inVal r.2).sum = 1 := by
    norm_num [FDPA.inVal, voltaRow, tcRow, ha]
  have hA1 : voltaRow.inAddends 0 [(a, a)] = [(0, opExp voltaRow.out 0), (1, 0)] := by
    rw [FDPA.inAddends_of_ftz _ rfl]
    simp only [opAddends, List.map_cons, List.map_nil, ea]
    simp only [ha]
    norm_num
  have hA2 : voltaRow.inAddends 1 [(x, y)] = [(1, 0), (2 ^ (-22 : ℤ), -22)] := by
    rw [FDPA.inAddends_of_ftz _ rfl]
    simp only [opAddends, List.map_cons, List.map_nil, ex, ey, e1]
    simp only [hx, hy]
    norm_num
  have ht1 : topExpOf [((0 : ℝ), opExp voltaRow.out 0), (1, 0)] = some 0 := by
    simp [topExpOf]
  have ht2 : topExpOf [((1 : ℝ), (0 : ℤ)), (2 ^ (-22 : ℤ), -22)] = some 0 := by
    simp [topExpOf]
  refine (voltaRow.chainVal_eq_of_cert rfl rfl 0 _ ⟨-22, 1 + 2 ^ (-22 : ℤ), ?_, ?_⟩
    ?_ ?_ ?_).trans ?_
  · rw [hv]
    intro z hz
    simp only [List.mem_cons, List.not_mem_nil, or_false] at hz
    rcases hz with rfl | rfl | rfl
    exacts [⟨0, by simp⟩, ⟨2 ^ 22, by norm_num⟩, ⟨1, by simp⟩]
  · rw [hv]
    simp only [List.map_cons, List.map_nil, List.sum_cons, List.sum_nil, abs_zero,
      abs_of_pos (show (0 : ℝ) < 1 by norm_num),
      abs_of_pos (show (0 : ℝ) < 2 ^ (-22 : ℤ) by positivity)]
    norm_num
  · simp only [FDPA.ChainDivides, and_true]
    refine ⟨?_, ?_⟩
    · intro e he
      rw [FDPA.blockRefExp] at he
      simp only [show voltaRow.alignRef.atOperands = true from rfl, ↓reduceIte] at he
      rw [hA1, ht1] at he
      simp at he
      subst he
      norm_num [voltaRow, tcRow, AlignRule.ref]
    · rw [hc1]
      intro e he
      rw [FDPA.blockRefExp] at he
      simp only [show voltaRow.alignRef.atOperands = true from rfl, ↓reduceIte] at he
      rw [hA2, ht2] at he
      simp at he
      subst he
      norm_num [voltaRow, tcRow, AlignRule.ref]
  · show voltaRow.out.minSubnormalExponent ≤ -22
    decide
  · show (1 + 2 ^ (-22 : ℤ) : ℝ) < 2 ^ (voltaRow.out.fracWidth + 1) * 2 ^ (-22 : ℤ)
    rw [show voltaRow.out.fracWidth = 23 from rfl]
    norm_num
  · rw [hv]
    norm_num

/-- A chain of two blocks at the A100-class parameters at value exponents (bfloat16 inputs) from
`c = 2⁻²`: `2⁻¹ · 2⁻¹`, then `2⁻¹² · 2⁻¹²` onto the accumulator `2⁻¹`, on the grid `2⁻²⁴`, with
`e_ref - F` at most `-2 - 24` and `-1 - 24`: the chain is exact, `2⁻¹ + 2⁻²⁴`. -/
example (u x : Model bfloat16) (hu : u.toReal = 2 ^ (-1 : ℤ)) (hx : x.toReal = 2 ^ (-12 : ℤ)) :
    (tcRow 24 8 (.floorSubC (-132) (-126))).chainVal (2 ^ (-2 : ℤ)) [[(u, u)], [(x, x)]] =
      2 ^ (-1 : ℤ) + 2 ^ (-24 : ℤ) := by
  have hl : ∀ z : ℤ, Int.log 2 |(2 : ℝ) ^ z| = z := fun z => by
    rw [abs_of_pos (zpow_pos (by norm_num) z)]
    exact_mod_cast Int.log_zpow (R := ℝ) (b := 2) (by norm_num) z
  have hv : (([[(u, u)], [(x, x)]] : List (List (Model bfloat16 × Model bfloat16))).flatten.map
      fun r => (tcRow 24 8 (.floorSubC (-132) (-126))).inVal r.1 *
        (tcRow 24 8 (.floorSubC (-132) (-126))).inVal r.2) = [2 ^ (-2 : ℤ), 2 ^ (-24 : ℤ)] := by
    norm_num [FDPA.inVal, tcRow, hu, hx]
  have hv1 : ([(u, u)].map fun r => (tcRow 24 8 (.floorSubC (-132) (-126))).inVal r.1 *
      (tcRow 24 8 (.floorSubC (-132) (-126))).inVal r.2) = [2 ^ (-2 : ℤ)] := by
    norm_num [FDPA.inVal, tcRow, hu]
  have hv2 : ([(x, x)].map fun r => (tcRow 24 8 (.floorSubC (-132) (-126))).inVal r.1 *
      (tcRow 24 8 (.floorSubC (-132) (-126))).inVal r.2) = [2 ^ (-24 : ℤ)] := by
    norm_num [FDPA.inVal, tcRow, hx]
  have hc1 : (2 : ℝ) ^ (-2 : ℤ) + ([(u, u)].map fun r =>
      (tcRow 24 8 (.floorSubC (-132) (-126))).inVal r.1 *
        (tcRow 24 8 (.floorSubC (-132) (-126))).inVal r.2).sum = 2 ^ (-1 : ℤ) := by
    rw [hv1]
    norm_num
  have ht1 : topExp [(2 : ℝ) ^ (-2 : ℤ), 2 ^ (-2 : ℤ)] = some (-2) := by
    rw [topExp, List.filter_eq_self.2 (by simp)]
    simp only [List.map_cons, List.map_nil, hl]
    decide
  have ht2 : topExp [(2 : ℝ) ^ (-1 : ℤ), 2 ^ (-24 : ℤ)] = some (-1) := by
    rw [topExp, List.filter_eq_self.2 (by simp)]
    simp only [List.map_cons, List.map_nil, hl]
    decide
  refine ((tcRow 24 8 (.floorSubC (-132) (-126))).chainVal_eq_of_cert rfl rfl _ _
    ⟨-24, 2 ^ (-1 : ℤ) + 2 ^ (-24 : ℤ), ?_, ?_⟩ ?_ ?_ ?_).trans ?_
  · rw [hv]
    intro z hz
    simp only [List.mem_cons, List.not_mem_nil, or_false] at hz
    rcases hz with rfl | rfl | rfl
    exacts [⟨2 ^ 22, by norm_num⟩, ⟨2 ^ 22, by norm_num⟩, ⟨1, by simp⟩]
  · rw [hv]
    simp only [List.map_cons, List.map_nil, List.sum_cons, List.sum_nil,
      abs_of_pos (show (0 : ℝ) < 2 ^ (-2 : ℤ) by positivity),
      abs_of_pos (show (0 : ℝ) < 2 ^ (-24 : ℤ) by positivity)]
    norm_num
  · simp only [FDPA.ChainDivides, and_true]
    refine ⟨?_, ?_⟩
    · intro e he
      rw [FDPA.blockRefExp] at he
      simp only [show (tcRow 24 8 (.floorSubC (-132) (-126))).alignRef.atOperands = false from
        rfl, Bool.false_eq_true, ↓reduceIte] at he
      rw [hv1, ht1] at he
      simp at he
      subst he
      simp only [tcRow, AlignRule.ref]
      split_ifs <;> norm_num
    · rw [hc1]
      intro e he
      rw [FDPA.blockRefExp] at he
      simp only [show (tcRow 24 8 (.floorSubC (-132) (-126))).alignRef.atOperands = false from
        rfl, Bool.false_eq_true, ↓reduceIte] at he
      rw [hv2, ht2] at he
      simp at he
      subst he
      simp only [tcRow, AlignRule.ref]
      split_ifs <;> norm_num
  · show (tcRow 24 8 (.floorSubC (-132) (-126))).out.minSubnormalExponent ≤ -24
    decide
  · show (2 ^ (-1 : ℤ) + 2 ^ (-24 : ℤ) : ℝ) <
      2 ^ ((tcRow 24 8 (.floorSubC (-132) (-126))).out.fracWidth + 1) * 2 ^ (-24 : ℤ)
    rw [show (tcRow 24 8 (.floorSubC (-132) (-126))).out.fracWidth = 23 from rfl]
    norm_num
  · rw [hv]
    norm_num

/-! ## the reviewers' counterexample -/

/-- binary32, the grid `3`, the leaves `3 · 2 ^ 23` and `3`: `|3 · 2 ^ 23| + |3| < 2 ^ 24 · 3`, and
no rounding returns `25165827`. -/
example : |(25165824 : ℝ)| + |(3 : ℝ)| < 2 ^ 24 * 3 ∧
    ∀ m : Model.IEEERoundingMode, Model.roundAt binary32 25165827 m ≠ 25165827 := by
  have h := not_exact_of_grid_three (fo := binary32) (by decide) (by decide)
  norm_num [show binary32.fracWidth = 23 from rfl] at h ⊢
  exact h

/-- binary16: the leaves `3 · 2 ^ 10` and `3`, and no rounding returns `3075`. -/
example : ∀ m : Model.IEEERoundingMode, Model.roundAt binary16 3075 m ≠ 3075 := by
  have h := (not_exact_of_grid_three (fo := binary16) (by decide) (by decide)).2
  norm_num [show binary16.fracWidth = 10 from rfl] at h
  exact h

/-! ## Audit 98 F1: a certificate above the largest finite value, and section 7.5's (iii) -/

/-- The largest finite binary16 value is `65504 = 2047 · 2 ^ 5`. -/
theorem b16_posMax_eq : (Model.posMaxFinite binary16).toReal = 65504 := by
  rw [Model.toReal_posMaxFinite_of_eq binary16 (significand := 2047) (exponent := 5) (by decide)
    (by decide)]
  norm_num

/-- The largest finite bfloat16 value is `255 · 2 ^ 120`. -/
theorem bf16_posMax_eq : (Model.posMaxFinite bfloat16).toReal = 255 * 2 ^ (120 : ℤ) := by
  rw [Model.toReal_posMaxFinite_of_eq bfloat16 (significand := 255) (exponent := 120) (by decide)
    (by decide)]
  norm_num

/-- The largest finite binary32 value is at least `2 ^ 24`. -/
theorem two_pow_24_le_b32_posMax : (2 : ℝ) ^ 24 ≤ (Model.posMaxFinite binary32).toReal := by
  rw [Model.toReal_posMaxFinite_of_eq binary32 (significand := 16777215) (exponent := 104)
    (by decide) (by decide)]
  norm_num

/-- **Audit 98 F1's case meets the certificate's premises**: the binary16 leaves `2 ^ 15` and
`2 ^ 15` are on the grid `2 ^ 15`, `Σ |x| = 2 ^ 16 ≤ M = 2 ^ 16`, the grid is at or above the least
subnormal `2 ^ -24` and `M < 2 ^ 11 · 2 ^ 15`; and `M` is above the largest finite value `65504`,
so the case fails `OrderSet.yields_of_cert`'s premise `M ≤ (Model.posMaxFinite binary16).toReal`. -/
theorem r98_b16_case :
    (∀ x ∈ [0, 1].map (fun _ : ℕ => (32768 : ℝ)), ∃ k : ℤ, x = k * 2 ^ (15 : ℤ)) ∧
      (([0, 1].map fun _ : ℕ => (32768 : ℝ)).map abs).sum ≤ 65536 ∧
      binary16.minSubnormalExponent ≤ 15 ∧
      (65536 : ℝ) < 2 ^ (binary16.fracWidth + 1) * 2 ^ (15 : ℤ) ∧
      ¬ (65536 : ℝ) ≤ (Model.posMaxFinite binary16).toReal := by
  refine ⟨?_, by norm_num, by decide, by norm_num [show binary16.fracWidth = 10 from rfl], ?_⟩
  · intro x hx
    simp only [List.map_cons, List.map_nil, List.mem_cons, List.not_mem_nil, or_false,
      or_self] at hx
    exact ⟨1, by rw [hx]; norm_num⟩
  · rw [b16_posMax_eq]
    norm_num

/-- **Audit 98 F1**: no tree over the two binary16 leaves `2 ^ 15` whose additions round to
nearest yields a value (`OrderSet.not_yields_of_cert`), though their certificate meets
`OrderSet.exact_of_cert`'s premises (`r98_b16_case`): the exact sum `2 ^ 16` is above `65504`, so
no finite binary16 word has it. -/
theorem r98_b16_not_yields {t : FTree binary16 ℕ}
    (ht : t ∈ (OrderSet.anyTree (· = .cr .nearest) [0, 1]).trees) :
    ¬ ∃ y, t.Yields (fun _ => (32768 : ℝ)) y :=
  OrderSet.not_yields_of_cert (OrderSet.anyTree (· = .cr .nearest) [0, 1]) (fun _ => (32768 : ℝ))
    ⟨15, 65536, r98_b16_case.1, r98_b16_case.2.1⟩ r98_b16_case.2.2.1 r98_b16_case.2.2.2.1
    (show 1 < 2 by decide)
    (by
      rw [b16_posMax_eq]
      show (65504 : ℝ) < |([0, 1].map fun _ : ℕ => (32768 : ℝ)).sum|
      norm_num)
    ht (ht.1.mono fun _ hr => .inl ⟨.nearest, hr⟩)

/-- The review's order set has a tree: `0 + 1` rounding to nearest. -/
example : FTree.add (.cr .nearest) (.leaf 0) (.leaf 1) ∈
    (OrderSet.anyTree (fo := binary16) (· = .cr .nearest) [0, 1]).trees :=
  ⟨.add rfl (.leaf 0) (.leaf 1), List.Perm.refl _⟩

/-- `OrderSet.not_yields_of_cert` at four binary16 leaves `2 ^ 14` through any chain rounding
upward (`q = 14`, `M = 2 ^ 16`): the exact sum `2 ^ 16` is above `65504`. -/
example {t : FTree binary16 ℕ} (ht : t ∈ (OrderSet.chainPerm (.cr .up) [0, 1, 2, 3]).trees) :
    ¬ ∃ y, t.Yields (fun _ => (16384 : ℝ)) y :=
  OrderSet.not_yields_of_cert (OrderSet.chainPerm (.cr .up) [0, 1, 2, 3]) (fun _ => (16384 : ℝ))
    ⟨14, 65536, by
      intro x hx
      simp [OrderSet.chainPerm] at hx
      exact ⟨1, by rw [hx]; norm_num⟩, by norm_num [OrderSet.chainPerm]⟩
    (show binary16.minSubnormalExponent ≤ 14 by decide)
    (show (65536 : ℝ) < 2 ^ (binary16.fracWidth + 1) * 2 ^ (14 : ℤ) by
      norm_num [show binary16.fracWidth = 10 from rfl])
    (show 1 < 4 by decide)
    (by
      rw [b16_posMax_eq]
      show (65504 : ℝ) < |([0, 1, 2, 3].map fun _ : ℕ => (16384 : ℝ)).sum|
      norm_num)
    ht ((OrderSet.addsBy_of_mem_chainPerm ht).mono fun _ hr => .inl ⟨.up, hr⟩)

/-- `NumRule.MeetsGrid` at correct rounding, faithful rounding, `oneOf` and the exact rule, in two
formats each. -/
example : (NumRule.cr .towardZero : NumRule binary16).MeetsGrid := NumRule.meetsGrid_cr _
example : (NumRule.cr .nearest : NumRule bfloat16).MeetsGrid := NumRule.meetsGrid_cr _
example : (NumRule.faithful : NumRule binary32).MeetsGrid := NumRule.meetsGrid_faithful
example : (NumRule.faithful : NumRule binary16).MeetsGrid := NumRule.meetsGrid_faithful
example : (NumRule.oneOf [.up, .down] : NumRule binary32).MeetsGrid :=
  NumRule.meetsGrid_of_modes rfl
example : (NumRule.oneOf [.nearest] : NumRule bfloat16).MeetsGrid :=
  NumRule.meetsGrid_of_modes rfl
example : (NumRule.exact : NumRule bfloat16).MeetsGrid := NumRule.meetsGrid_exact
example : (NumRule.exact : NumRule binary32).MeetsGrid := NumRule.meetsGrid_exact

/-- `NumRule.fixesGrid_exact` and `NumRule.fixesGrid_meetsGrid` in two formats. -/
example : (NumRule.exact : NumRule binary16).FixesGrid := NumRule.fixesGrid_exact
example : (NumRule.exact : NumRule binary32).FixesGrid := NumRule.fixesGrid_exact
example : (NumRule.cr .up : NumRule bfloat16).FixesGrid ∧
    (NumRule.cr .up : NumRule bfloat16).MeetsGrid :=
  NumRule.fixesGrid_meetsGrid (.inl ⟨_, rfl⟩)
example : (NumRule.exact : NumRule binary16).FixesGrid ∧
    (NumRule.exact : NumRule binary16).MeetsGrid :=
  NumRule.fixesGrid_meetsGrid (.inr (.inr rfl))

/-- `FTree.AddsBy.yields_sum_of_grid` at the bfloat16 tree `0 + (1 + 2)` rounding to nearest, at
the leaves `1`, `2` and `4` (`q = 0`): it yields `7`. -/
example : (FTree.add (fo := bfloat16) (.cr .nearest) (.leaf 0)
    (.add (.cr .nearest) (.leaf 1) (.leaf 2))).Yields (fun i : ℕ => (2 : ℝ) ^ i) 7 := by
  have h := FTree.AddsBy.yields_sum_of_grid (v := fun i : ℕ => (2 : ℝ) ^ i)
    (t := FTree.add (fo := bfloat16) (.cr .nearest) (.leaf 0)
      (.add (.cr .nearest) (.leaf 1) (.leaf 2)))
    (.add (NumRule.fixesGrid_meetsGrid (.inl ⟨_, rfl⟩)) (.leaf 0)
      (.add (NumRule.fixesGrid_meetsGrid (.inl ⟨_, rfl⟩)) (.leaf 1) (.leaf 2)))
    (q := 0) (by decide) (fun i _ => ⟨2 ^ i, by simp⟩)
    (by norm_num [FTree.leaves, show bfloat16.fracWidth = 7 from rfl])
    (by rw [bf16_posMax_eq]; norm_num [FTree.leaves])
  norm_num [FTree.leaves] at h
  exact h

/-- `FTree.AddsBy.yields_sum_of_grid` at the binary16 chain `((0 + 1) + 2) + 3`, faithful, at four
leaves `2 ^ -24`, the least subnormal (`q = -24`): it yields `4 · 2 ^ -24`. -/
example : (FTree.chain (fo := binary16) .faithful 0 [1, 2, 3]).Yields
    (fun _ : ℕ => (2 : ℝ) ^ (-24 : ℤ)) (4 * 2 ^ (-24 : ℤ)) := by
  have h := FTree.AddsBy.yields_sum_of_grid (v := fun _ : ℕ => (2 : ℝ) ^ (-24 : ℤ))
    ((FTree.addsBy_chain (fo := binary16) .faithful 0 [1, 2, 3]).mono
      fun _ hr => NumRule.fixesGrid_meetsGrid (.inr (.inl hr)))
    (q := -24) (by decide) (fun _ _ => ⟨1, by simp⟩)
    (by rw [FTree.leaves_chain]; norm_num [show binary16.fracWidth = 10 from rfl])
    (by rw [FTree.leaves_chain, b16_posMax_eq]; norm_num)
  rw [FTree.leaves_chain] at h
  convert h using 1
  norm_num

/-- `OrderSet.yields_of_cert_cr` at two binary16 leaves `2 ^ 14` through any tree rounding to
nearest (`q = 14`, `M = 2 ^ 15 ≤ 65504`): every such tree yields `2 ^ 15`, and only it. -/
example {t : FTree binary16 ℕ} (ht : t ∈ (OrderSet.anyTree (· = .cr .nearest) [0, 1]).trees) :
    t.Yields (fun _ => (16384 : ℝ)) 32768 ∧
      ∀ y, t.Yields (fun _ => (16384 : ℝ)) y → y = 32768 := by
  obtain ⟨h1, h2⟩ := OrderSet.yields_of_cert_cr (OrderSet.anyTree (· = .cr .nearest) [0, 1])
    (fun _ => (16384 : ℝ))
    ⟨14, 32768, by
      intro x hx
      simp [OrderSet.anyTree] at hx
      exact ⟨1, by rw [hx]; norm_num⟩, by norm_num [OrderSet.anyTree]⟩
    (show binary16.minSubnormalExponent ≤ 14 by decide)
    (show (32768 : ℝ) < 2 ^ (binary16.fracWidth + 1) * 2 ^ (14 : ℤ) by
      norm_num [show binary16.fracWidth = 10 from rfl])
    (show (32768 : ℝ) ≤ (Model.posMaxFinite binary16).toReal by rw [b16_posMax_eq]; norm_num) ht
    (ht.1.mono fun _ hr => .inl ⟨.nearest, hr⟩)
  have hs : ([0, 1].map fun _ : ℕ => (16384 : ℝ)).sum = 32768 := by norm_num
  exact ⟨hs ▸ h1, hs ▸ h2⟩

/-- `OrderSet.exists_word_of_cert` there: a finite binary16 word of value `2 ^ 15` that every
such tree yields. -/
example {t : FTree binary16 ℕ} (ht : t ∈ (OrderSet.anyTree (· = .cr .nearest) [0, 1]).trees) :
    ∃ w : Model binary16, w.isFinite = true ∧ w.toReal = 32768 ∧
      t.Yields (fun _ => (16384 : ℝ)) w.toReal := by
  have h := OrderSet.exists_word_of_cert (OrderSet.anyTree (· = .cr .nearest) [0, 1])
    (fun _ => (16384 : ℝ))
    ⟨14, 32768, by
      intro x hx
      simp [OrderSet.anyTree] at hx
      exact ⟨1, by rw [hx]; norm_num⟩, by norm_num [OrderSet.anyTree]⟩
    (show binary16.minSubnormalExponent ≤ 14 by decide)
    (show (32768 : ℝ) < 2 ^ (binary16.fracWidth + 1) * 2 ^ (14 : ℤ) by
      norm_num [show binary16.fracWidth = 10 from rfl])
    (show (32768 : ℝ) ≤ (Model.posMaxFinite binary16).toReal by rw [b16_posMax_eq]; norm_num) ht
    (ht.1.mono fun _ hr => NumRule.fixesGrid_meetsGrid (.inl ⟨.nearest, hr⟩))
  have hs : ([0, 1].map fun _ : ℕ => (16384 : ℝ)).sum = 32768 := by norm_num
  exact hs ▸ h

/-- `OrderSet.yields_of_cert_cr` at a faithful binary32 chain of four integers with
`Σ |n| < 2 ^ 24` (`q = 0`, `M = Σ |n| ≤ 2 ^ 24`, below the largest finite value): every such
chain yields `Σ n`, and only it. -/
example (n : ℕ → ℤ) (hn : ([0, 1, 2, 3].map fun i => |(n i : ℝ)|).sum < 2 ^ 24)
    {t : FTree binary32 ℕ} (ht : t ∈ (OrderSet.chainPerm .faithful [0, 1, 2, 3]).trees) :
    t.Yields (fun i => (n i : ℝ)) ([0, 1, 2, 3].map fun i => (n i : ℝ)).sum ∧
      ∀ y, t.Yields (fun i => (n i : ℝ)) y → y = ([0, 1, 2, 3].map fun i => (n i : ℝ)).sum :=
  OrderSet.yields_of_cert_cr (OrderSet.chainPerm .faithful [0, 1, 2, 3]) (fun i => (n i : ℝ))
    ⟨0, _, by
      intro x hx
      obtain ⟨i, -, rfl⟩ := List.mem_map.1 hx
      exact ⟨n i, by simp⟩, le_rfl⟩ (show binary32.minSubnormalExponent ≤ 0 by decide)
    (by simpa [OrderSet.chainPerm, List.map_map, Function.comp_def,
      show binary32.fracWidth = 23 from rfl] using hn)
    (by simpa [OrderSet.chainPerm, List.map_map, Function.comp_def] using
      hn.le.trans two_pow_24_le_b32_posMax) ht
    ((OrderSet.addsBy_of_mem_chainPerm ht).mono fun _ hr => .inr (.inl hr))

/-- `OrderSet.exists_word_of_cert` there: a finite binary32 word of value `Σ n` that every such
chain yields. -/
example (n : ℕ → ℤ) (hn : ([0, 1, 2, 3].map fun i => |(n i : ℝ)|).sum < 2 ^ 24)
    {t : FTree binary32 ℕ} (ht : t ∈ (OrderSet.chainPerm .faithful [0, 1, 2, 3]).trees) :
    ∃ w : Model binary32, w.isFinite = true ∧
      w.toReal = ([0, 1, 2, 3].map fun i => (n i : ℝ)).sum ∧
        t.Yields (fun i => (n i : ℝ)) w.toReal :=
  OrderSet.exists_word_of_cert (OrderSet.chainPerm .faithful [0, 1, 2, 3]) (fun i => (n i : ℝ))
    ⟨0, _, by
      intro x hx
      obtain ⟨i, -, rfl⟩ := List.mem_map.1 hx
      exact ⟨n i, by simp⟩, le_rfl⟩ (show binary32.minSubnormalExponent ≤ 0 by decide)
    (by simpa [OrderSet.chainPerm, List.map_map, Function.comp_def,
      show binary32.fracWidth = 23 from rfl] using hn)
    (by simpa [OrderSet.chainPerm, List.map_map, Function.comp_def] using
      hn.le.trans two_pow_24_le_b32_posMax) ht
    ((OrderSet.addsBy_of_mem_chainPerm ht).mono
      fun _ hr => NumRule.fixesGrid_meetsGrid (.inr (.inl hr)))

/-! ## Audit 98 F1: the finite word of an FDPA chain on a grid in range -/

/-- `FDPA.chainInRange_of_cert` at the V100 row (binary16 inputs, binary32 out): every
certificate with grid at or above `2 ^ -149`, `M < 2 ^ 24 · 2 ^ q` and `M ≤ 2 ^ 24`. -/
example (c : ℝ) (Bs : List (List (Model binary16 × Model binary16)))
    (cert : SpreadCert (c :: Bs.flatten.map fun r => voltaRow.inVal r.1 * voltaRow.inVal r.2))
    (hdiv : voltaRow.ChainDivides cert.q c Bs) (hq : -149 ≤ cert.q)
    (hM : cert.M < 2 ^ 24 * 2 ^ cert.q) (h24 : cert.M ≤ 2 ^ 24) : voltaRow.ChainInRange c Bs :=
  voltaRow.chainInRange_of_cert rfl rfl c Bs cert hdiv (le_trans (by decide) hq) hM
    (h24.trans two_pow_24_le_b32_posMax)

/-- `FDPA.chainInRange_of_cert` at the A100-class parameters at value exponents (bfloat16
inputs). -/
example (c : ℝ) (Bs : List (List (Model bfloat16 × Model bfloat16)))
    (cert : SpreadCert (c :: Bs.flatten.map fun r =>
      (tcRow 24 8 (.floorSubC (-132) (-126))).inVal r.1 *
        (tcRow 24 8 (.floorSubC (-132) (-126))).inVal r.2))
    (hdiv : (tcRow 24 8 (.floorSubC (-132) (-126))).ChainDivides cert.q c Bs)
    (hq : -149 ≤ cert.q) (hM : cert.M < 2 ^ 24 * 2 ^ cert.q) (h24 : cert.M ≤ 2 ^ 24) :
    (tcRow 24 8 (.floorSubC (-132) (-126))).ChainInRange c Bs :=
  (tcRow 24 8 (.floorSubC (-132) (-126))).chainInRange_of_cert rfl rfl c Bs cert hdiv
    (le_trans (by decide) hq) hM (h24.trans two_pow_24_le_b32_posMax)

/-- `FDPA.chainInRange_of_grid` at the V100 row (binary16 inputs, binary32 out):
every chain whose addend and products lie on a grid `2 ^ q` at or above `2 ^ -149`, with
`|c| + Σ |ab| ≤ M`, `M < 2 ^ 24 · 2 ^ q`, `M ≤ 2 ^ 24` and `ChainDivides`, is in range. -/
example {q : ℤ} {M : ℝ} (hq : -149 ≤ q) (hM : M < 2 ^ 24 * 2 ^ q) (h24 : M ≤ 2 ^ 24) (c : ℝ)
    (Bs : List (List (Model binary16 × Model binary16)))
    (hg : ∀ x ∈ c :: Bs.flatten.map (fun r => voltaRow.inVal r.1 * voltaRow.inVal r.2),
      ∃ k : ℤ, x = k * 2 ^ q)
    (hb : |c| + (Bs.flatten.map fun r => |voltaRow.inVal r.1 * voltaRow.inVal r.2|).sum ≤ M)
    (hd : voltaRow.ChainDivides q c Bs) : voltaRow.ChainInRange c Bs :=
  voltaRow.chainInRange_of_grid rfl rfl (le_trans (by decide) hq) hM
    (h24.trans two_pow_24_le_b32_posMax) c Bs hg hb hd

/-- `FDPA.chainInRange_of_grid` at the A100-class parameters at value exponents (bfloat16
inputs), at the same grid and bounds. -/
example {q : ℤ} {M : ℝ} (hq : -149 ≤ q) (hM : M < 2 ^ 24 * 2 ^ q) (h24 : M ≤ 2 ^ 24) (c : ℝ)
    (Bs : List (List (Model bfloat16 × Model bfloat16)))
    (hg : ∀ x ∈ c :: Bs.flatten.map (fun r => (tcRow 24 8 (.floorSubC (-132) (-126))).inVal r.1 *
      (tcRow 24 8 (.floorSubC (-132) (-126))).inVal r.2), ∃ k : ℤ, x = k * 2 ^ q)
    (hb : |c| + (Bs.flatten.map fun r => |(tcRow 24 8 (.floorSubC (-132) (-126))).inVal r.1 *
      (tcRow 24 8 (.floorSubC (-132) (-126))).inVal r.2|).sum ≤ M)
    (hd : (tcRow 24 8 (.floorSubC (-132) (-126))).ChainDivides q c Bs) :
    (tcRow 24 8 (.floorSubC (-132) (-126))).ChainInRange c Bs :=
  (tcRow 24 8 (.floorSubC (-132) (-126))).chainInRange_of_grid rfl rfl (le_trans (by decide) hq)
    hM (h24.trans two_pow_24_le_b32_posMax) c Bs hg hb hd

/-- `FDPA.chainWord_of_cert` at the V100 row: from every finite accumulator word, the chain's
word is finite and of value `c + Σ ab`. -/
example (c : Model voltaRow.out) (hc : c.isFinite = true)
    (Bs : List (List (Model binary16 × Model binary16)))
    (cert : SpreadCert (c.toReal :: Bs.flatten.map fun r =>
      voltaRow.inVal r.1 * voltaRow.inVal r.2))
    (hdiv : voltaRow.ChainDivides cert.q c.toReal Bs) (hq : -149 ≤ cert.q)
    (hM : cert.M < 2 ^ 24 * 2 ^ cert.q) (h24 : cert.M ≤ 2 ^ 24) :
    (voltaRow.chainWord c Bs).isFinite = true ∧ (voltaRow.chainWord c Bs).toReal =
      c.toReal + (Bs.flatten.map fun r => voltaRow.inVal r.1 * voltaRow.inVal r.2).sum :=
  voltaRow.chainWord_of_cert rfl rfl c hc Bs cert hdiv (le_trans (by decide) hq) hM
    (h24.trans two_pow_24_le_b32_posMax)

/-- `FDPA.chainWord_of_cert` at the A100-class parameters at value exponents (bfloat16
inputs). -/
example (c : Model (tcRow 24 8 (.floorSubC (-132) (-126))).out) (hc : c.isFinite = true)
    (Bs : List (List (Model bfloat16 × Model bfloat16)))
    (cert : SpreadCert (c.toReal :: Bs.flatten.map fun r =>
      (tcRow 24 8 (.floorSubC (-132) (-126))).inVal r.1 *
        (tcRow 24 8 (.floorSubC (-132) (-126))).inVal r.2))
    (hdiv : (tcRow 24 8 (.floorSubC (-132) (-126))).ChainDivides cert.q c.toReal Bs)
    (hq : -149 ≤ cert.q) (hM : cert.M < 2 ^ 24 * 2 ^ cert.q) (h24 : cert.M ≤ 2 ^ 24) :
    ((tcRow 24 8 (.floorSubC (-132) (-126))).chainWord c Bs).isFinite = true ∧
      ((tcRow 24 8 (.floorSubC (-132) (-126))).chainWord c Bs).toReal =
        c.toReal + (Bs.flatten.map fun r => (tcRow 24 8 (.floorSubC (-132) (-126))).inVal r.1 *
          (tcRow 24 8 (.floorSubC (-132) (-126))).inVal r.2).sum :=
  (tcRow 24 8 (.floorSubC (-132) (-126))).chainWord_of_cert rfl rfl c hc Bs cert hdiv
    (le_trans (by decide) hq) hM (h24.trans two_pow_24_le_b32_posMax)

/-! ## Audit 98 F1's remainder: every addend timing and interleave -/

/-- `FDPA.word_of_cert` at the Hopper and B200 mma.sync fp8 row (`hopperFp8SyncRow`: a late
addend, two interleaved blocks of 16 products, 25 fractional bits, binary16 inputs after the fp8
conversion, binary32 out): from every finite accumulator word, under every certificate with grid
at or above `2 ^ -149`, `M < 2 ^ 24 · 2 ^ q` and `M ≤ 2 ^ 24`, the chain's word is finite and of
value `c + Σ ab`. -/
example (c : Model hopperFp8SyncRow.out) (hc : c.isFinite = true)
    (Bs : List (List (Model binary16 × Model binary16)))
    (cert : SpreadCert (c.toReal :: Bs.flatten.map fun r =>
      hopperFp8SyncRow.inVal r.1 * hopperFp8SyncRow.inVal r.2))
    (hdiv : hopperFp8SyncRow.StepsDivide cert.q c.toReal Bs) (hq : -149 ≤ cert.q)
    (hM : cert.M < 2 ^ 24 * 2 ^ cert.q) (h24 : cert.M ≤ 2 ^ 24) :
    (hopperFp8SyncRow.chainWord c Bs).isFinite = true ∧ (hopperFp8SyncRow.chainWord c Bs).toReal =
      c.toReal + (Bs.flatten.map fun r =>
        hopperFp8SyncRow.inVal r.1 * hopperFp8SyncRow.inVal r.2).sum :=
  hopperFp8SyncRow.word_of_cert c hc Bs cert hdiv (le_trans (by decide) hq) hM
    (h24.trans two_pow_24_le_b32_posMax)

/-- `FDPA.word_of_cert` at the fp8 → fp16 version of that row (`toF16 hopperFp8SyncRow`: a late
addend, two interleaved blocks, binary16 out rounding to nearest), at bfloat16 inputs: every
certificate with grid at or above `2 ^ -24`, `M < 2 ^ 11 · 2 ^ q` and `M` at most the largest
finite binary16 value `65504`. -/
example (c : Model (toF16 hopperFp8SyncRow).out) (hc : c.isFinite = true)
    (Bs : List (List (Model bfloat16 × Model bfloat16)))
    (cert : SpreadCert (c.toReal :: Bs.flatten.map fun r =>
      (toF16 hopperFp8SyncRow).inVal r.1 * (toF16 hopperFp8SyncRow).inVal r.2))
    (hdiv : (toF16 hopperFp8SyncRow).StepsDivide cert.q c.toReal Bs) (hq : -24 ≤ cert.q)
    (hM : cert.M < 2 ^ 11 * 2 ^ cert.q) (hfin : cert.M ≤ 65504) :
    ((toF16 hopperFp8SyncRow).chainWord c Bs).isFinite = true ∧
      ((toF16 hopperFp8SyncRow).chainWord c Bs).toReal =
        c.toReal + (Bs.flatten.map fun r =>
          (toF16 hopperFp8SyncRow).inVal r.1 * (toF16 hopperFp8SyncRow).inVal r.2).sum :=
  (toF16 hopperFp8SyncRow).word_of_cert c hc Bs cert hdiv (le_trans (by decide) hq) hM
    (hfin.trans b16_posMax_eq.ge)

/-- `FDPA.word_of_cert` with a late addend and no interleave: the Hopper fp16/bf16 row with its
addend added late (16 products, binary32 out), at bfloat16 inputs. -/
example (c : Model ({ hopperRow with addend := .late } : FDPA).out) (hc : c.isFinite = true)
    (Bs : List (List (Model bfloat16 × Model bfloat16)))
    (cert : SpreadCert (c.toReal :: Bs.flatten.map fun r =>
      ({ hopperRow with addend := .late } : FDPA).inVal r.1 *
        ({ hopperRow with addend := .late } : FDPA).inVal r.2))
    (hdiv : ({ hopperRow with addend := .late } : FDPA).StepsDivide cert.q c.toReal Bs)
    (hq : -149 ≤ cert.q) (hM : cert.M < 2 ^ 24 * 2 ^ cert.q) (h24 : cert.M ≤ 2 ^ 24) :
    (({ hopperRow with addend := .late } : FDPA).chainWord c Bs).isFinite = true ∧
      (({ hopperRow with addend := .late } : FDPA).chainWord c Bs).toReal =
        c.toReal + (Bs.flatten.map fun r => ({ hopperRow with addend := .late } : FDPA).inVal r.1 *
          ({ hopperRow with addend := .late } : FDPA).inVal r.2).sum :=
  FDPA.word_of_cert _ c hc Bs cert hdiv (le_trans (by decide) hq) hM
    (h24.trans two_pow_24_le_b32_posMax)

/-- `FDPA.word_of_cert` with the addend in the block and two interleaved blocks: the Ada fp8
row's fp8 → fp16 version interleaved (13 fractional bits, 16 products per block, binary16 out),
at binary16 inputs. -/
example (c : Model ({ toF16 adaFp8Row with interleave := some .alternate } : FDPA).out)
    (hc : c.isFinite = true) (Bs : List (List (Model binary16 × Model binary16)))
    (cert : SpreadCert (c.toReal :: Bs.flatten.map fun r =>
      ({ toF16 adaFp8Row with interleave := some .alternate } : FDPA).inVal r.1 *
        ({ toF16 adaFp8Row with interleave := some .alternate } : FDPA).inVal r.2))
    (hdiv : ({ toF16 adaFp8Row with interleave := some .alternate } : FDPA).StepsDivide cert.q
      c.toReal Bs) (hq : -24 ≤ cert.q) (hM : cert.M < 2 ^ 11 * 2 ^ cert.q)
    (hfin : cert.M ≤ 65504) :
    (({ toF16 adaFp8Row with interleave := some .alternate } : FDPA).chainWord c Bs).isFinite =
        true ∧
      (({ toF16 adaFp8Row with interleave := some .alternate } : FDPA).chainWord c Bs).toReal =
        c.toReal + (Bs.flatten.map fun r =>
          ({ toF16 adaFp8Row with interleave := some .alternate } : FDPA).inVal r.1 *
            ({ toF16 adaFp8Row with interleave := some .alternate } : FDPA).inVal r.2).sum :=
  FDPA.word_of_cert _ c hc Bs cert hdiv (le_trans (by decide) hq) hM
    (hfin.trans b16_posMax_eq.ge)

/-- `FDPA.chain_of_cert` at `hopperFp8SyncRow` (binary16 inputs): the chain's value is
`c + Σ ab`, and no rounding of any interleaved invocation passes the largest finite binary32
value (`FDPA.ChainInRangeAlt`). -/
example (c : ℝ) (Bs : List (List (Model binary16 × Model binary16)))
    (cert : SpreadCert (c :: Bs.flatten.map fun r =>
      hopperFp8SyncRow.inVal r.1 * hopperFp8SyncRow.inVal r.2))
    (hdiv : hopperFp8SyncRow.StepsDivide cert.q c Bs) (hq : -149 ≤ cert.q)
    (hM : cert.M < 2 ^ 24 * 2 ^ cert.q) (h24 : cert.M ≤ 2 ^ 24) :
    hopperFp8SyncRow.chainVal c Bs =
        c + (Bs.flatten.map fun r => hopperFp8SyncRow.inVal r.1 * hopperFp8SyncRow.inVal r.2).sum ∧
      hopperFp8SyncRow.ChainInRangeAlt c Bs :=
  have h := hopperFp8SyncRow.chain_of_cert c Bs cert hdiv (le_trans (by decide) hq) hM
    (h24.trans two_pow_24_le_b32_posMax)
  ⟨h.1, h.2.2 rfl⟩

/-- `FDPA.stepsDivide_of_chainDivides` at the V100 row: `FDPA.ChainDivides` gives the premise
`FDPA.StepsDivide` of `FDPA.word_of_cert`. -/
example (q : ℤ) (c : ℝ) (Bs : List (List (Model binary16 × Model binary16)))
    (h : voltaRow.ChainDivides q c Bs) : voltaRow.StepsDivide q c Bs :=
  voltaRow.stepsDivide_of_chainDivides rfl rfl h

/-! ## The sharp chain bound -/

/-- A chain of 3 binary32 values in any order, nearest-even: `(n - 1) · u = 2 · 2 ^ -24`,
`η = 2 ^ -150`. -/
example (v : ℕ → ℝ) {t : FTree binary32 ℕ}
    (ht : t ∈ (OrderSet.chainPerm (.cr .nearest) [0, 1, 2]).trees) {y : ℝ} (hy : t.Yields v y) :
    |y - (v 0 + v 1 + v 2)| ≤ 2 * 2 ^ (-24 : ℤ) * (|v 0| + |v 1| + |v 2|) +
      2 * (1 + 2 ^ (-24 : ℤ)) ^ 2 * 2 ^ (-150 : ℤ) := by
  have h := OrderSet.chainPerm_abs_sub_sum_le_sharp [0, 1, 2] v ht hy
  have hu : Model.unitRoundoffAt binary32 = 2 ^ (-24 : ℤ) := by
    rw [Model.unitRoundoffAt, bpow_binaryRadix]; rfl
  have hη : Model.underflowErrorAt binary32 = 2 ^ (-150 : ℤ) := by
    rw [Model.underflowErrorAt, bpow_binaryRadix, show binary32.minSubnormalExponent - 1 = -150 by
      decide]
  rw [hu, hη] at h
  norm_num [add_assoc] at h ⊢
  linarith

/-- A chain of 5 bfloat16 values in any order, nearest-even: `(n - 1) · u = 4 · 2 ^ -8`,
`η = 2 ^ -134`. -/
example (v : ℕ → ℝ) {t : FTree bfloat16 ℕ}
    (ht : t ∈ (OrderSet.chainPerm (.cr .nearest) [0, 1, 2, 3, 4]).trees) {y : ℝ}
    (hy : t.Yields v y) :
    |y - ([0, 1, 2, 3, 4].map v).sum| ≤
      4 * 2 ^ (-8 : ℤ) * ([0, 1, 2, 3, 4].map fun i => |v i|).sum +
        4 * (1 + 2 ^ (-8 : ℤ)) ^ 4 * 2 ^ (-134 : ℤ) := by
  have h := OrderSet.chainPerm_abs_sub_sum_le_sharp [0, 1, 2, 3, 4] v ht hy
  have hu : Model.unitRoundoffAt bfloat16 = 2 ^ (-8 : ℤ) := by
    rw [Model.unitRoundoffAt, bpow_binaryRadix]; rfl
  have hη : Model.underflowErrorAt bfloat16 = 2 ^ (-134 : ℤ) := by
    rw [Model.underflowErrorAt, bpow_binaryRadix, show bfloat16.minSubnormalExponent - 1 = -134 by
      decide]
  rw [hu, hη] at h
  norm_num at h
  norm_num
  linarith

/-- The chain `((v 0 + v 1) + v 2) + v 3` of binary16 values, nearest-even, through
`FTree.abs_sub_sum_le_chain` and `NumRule.nearestLe_cr_nearest`: `(n - 1) · u = 3 · 2 ^ -11`,
`η = 2 ^ -25`. -/
example (v : ℕ → ℝ) {y : ℝ}
    (hy : (FTree.chain (fo := binary16) (.cr .nearest) 0 [1, 2, 3]).Yields v y) :
    |y - (v 0 + v 1 + v 2 + v 3)| ≤ 3 * 2 ^ (-11 : ℤ) * (|v 0| + |v 1| + |v 2| + |v 3|) +
      3 * (1 + 2 ^ (-11 : ℤ)) ^ 3 * 2 ^ (-25 : ℤ) := by
  have he := NumRule.errLe_cr (fo := binary16) .nearest
  rw [Model.unitRoundoffIn_nearest, Model.underflowErrorIn_nearest] at he
  have h := FTree.abs_sub_sum_le_chain (Model.unitRoundoffAt_pos binary16).le
    (Model.underflowErrorAt_pos binary16).le he NumRule.nearestLe_cr_nearest v 0 [1, 2, 3] hy
  have hu : Model.unitRoundoffAt binary16 = 2 ^ (-11 : ℤ) := by
    rw [Model.unitRoundoffAt, bpow_binaryRadix]; rfl
  have hη : Model.underflowErrorAt binary16 = 2 ^ (-25 : ℤ) := by
    rw [Model.underflowErrorAt, bpow_binaryRadix, show binary16.minSubnormalExponent - 1 = -25 by
      decide]
  rw [hu, hη] at h
  norm_num [add_assoc] at h ⊢
  linarith

/-- Every nearest-even tree of 4 binary32 values (`anyTree`, every shape and order), through
`OrderSet.abs_sub_sum_le_sharp`: `(n - 1) · u = 3 · 2 ^ -24`, the underflow term
`3 · 2 ^ 3 · 2 ^ -150`. -/
example (v : ℕ → ℝ) {t : FTree binary32 ℕ}
    (ht : t ∈ (OrderSet.anyTree (· = .cr .nearest) [0, 1, 2, 3]).trees) {y : ℝ}
    (hy : t.Yields v y) :
    |y - (v 0 + v 1 + v 2 + v 3)| ≤ 3 * 2 ^ (-24 : ℤ) * (|v 0| + |v 1| + |v 2| + |v 3|) +
      24 * 2 ^ (-150 : ℤ) := by
  have h := OrderSet.abs_sub_sum_le_sharp _ v ht ht.1 hy
  have hu : Model.unitRoundoffAt binary32 = 2 ^ (-24 : ℤ) := by
    rw [Model.unitRoundoffAt, bpow_binaryRadix]; rfl
  have hη : Model.underflowErrorAt binary32 = 2 ^ (-150 : ℤ) := by
    rw [Model.underflowErrorAt, bpow_binaryRadix, show binary32.minSubnormalExponent - 1 = -150 by
      decide]
  rw [hu, hη] at h
  simp only [OrderSet.anyTree] at h
  norm_num [add_assoc] at h ⊢
  linarith

/-- Every lane of the 8-lane bfloat16 butterfly, nearest-even (balanced trees of depth 3), through
`OrderSet.abs_sub_sum_le_sharp`: `(n - 1) · u = 7 · 2 ^ -8`, the underflow term
`7 · 2 ^ 3 · 2 ^ -134`. -/
example (v : ℕ → ℝ) (i : ℕ) (hi : i < 8) {y : ℝ}
    (hy : (FTree.bfly (fo := bfloat16) (.cr .nearest) [4, 2, 1] i).Yields v y) :
    |y - ((List.range 8).map v).sum| ≤
      7 * 2 ^ (-8 : ℤ) * ((List.range 8).map fun j => |v j|).sum + 56 * 2 ^ (-134 : ℤ) := by
  have h := (OrderSet.butterfly (fo := bfloat16) (.cr .nearest) 8 [4, 2, 1]
    (by decide +kernel)).abs_sub_sum_le_sharp v ⟨i, hi, rfl⟩ (FTree.addsBy_bfly _ _ i) hy
  have hu : Model.unitRoundoffAt bfloat16 = 2 ^ (-8 : ℤ) := by
    rw [Model.unitRoundoffAt, bpow_binaryRadix]; rfl
  have hη : Model.underflowErrorAt bfloat16 = 2 ^ (-134 : ℤ) := by
    rw [Model.underflowErrorAt, bpow_binaryRadix, show bfloat16.minSubnormalExponent - 1 = -134 by
      decide]
  rw [hu, hη] at h
  simp only [OrderSet.butterfly, List.length_range] at h
  norm_num at h ⊢
  linarith

/-! ## The tree bound -/

/-- The chain theorem from the tree theorem, for every format, every rule, every `u ≥ 0` and
every chain: `FTree.Yields.abs_sub_sum_le_tree` at the chain's `bs.length + 1` leaves and depth
`bs.length` (`FTree.leaves_chain`, `FTree.depth_chain`) is `FTree.abs_sub_sum_le_chain`'s
statement, with its premises. -/
example {fo : FloatFormat} {ι : Type} {r : NumRule fo} {u η : ℝ} (hu : 0 ≤ u) (hη : 0 ≤ η)
    (hr : r.ErrLe u η) (hn : r.NearestLe) (v : ι → ℝ) (a : ι) (bs : List ι) {y : ℝ}
    (hy : (FTree.chain r a bs).Yields v y) :
    |y - ((a :: bs).map v).sum| ≤
      (bs.length : ℝ) * u * ((a :: bs).map fun i => |v i|).sum +
        (bs.length : ℝ) * (1 + u) ^ bs.length * η := by
  have h := hy.abs_sub_sum_le_tree hu hη hr hn (FTree.addsBy_chain r a bs)
    (FTree.depth_chain r a bs).le
  rw [FTree.leaves_chain] at h
  simpa only [List.length_cons, Nat.cast_add, Nat.cast_one, add_sub_cancel_right] using h

/-- The chain corollary over order sets from the tree one, for every format and every leaf list:
`OrderSet.abs_sub_sum_le_tree` at `chainPerm` (depth `n - 1`) is
`OrderSet.chainPerm_abs_sub_sum_le_sharp`'s statement. -/
example {fo : FloatFormat} {ι : Type} (xs : List ι) (v : ι → ℝ) {t : FTree fo ι}
    (ht : t ∈ (OrderSet.chainPerm (.cr .nearest) xs).trees) {y : ℝ} (hy : t.Yields v y) :
    |y - (xs.map v).sum| ≤
      ((xs.length : ℝ) - 1) * Model.unitRoundoffAt fo * (xs.map fun i => |v i|).sum +
        ((xs.length : ℝ) - 1) * (1 + Model.unitRoundoffAt fo) ^ (xs.length - 1) *
          Model.underflowErrorAt fo :=
  OrderSet.abs_sub_sum_le_tree _ v ht (OrderSet.addsBy_of_mem_chainPerm ht) hy

/-- The balanced tree `(v 0 + v 1) + (v 2 + v 3)` of binary16 values, nearest-even (depth 2),
through `FTree.Yields.abs_sub_sum_le_tree`: `(n - 1) · u = 3 · 2 ^ -11`, the underflow term
`3 · (1 + 2 ^ -11) ^ 2 · 2 ^ -25`. -/
example (v : ℕ → ℝ) {y : ℝ}
    (hy : (FTree.add (fo := binary16) (ι := ℕ) (.cr .nearest)
      (.add (.cr .nearest) (.leaf 0) (.leaf 1)) (.add (.cr .nearest) (.leaf 2) (.leaf 3))).Yields
        v y) :
    |y - (v 0 + v 1 + v 2 + v 3)| ≤ 3 * 2 ^ (-11 : ℤ) * (|v 0| + |v 1| + |v 2| + |v 3|) +
      3 * (1 + 2 ^ (-11 : ℤ)) ^ 2 * 2 ^ (-25 : ℤ) := by
  have he := NumRule.errLe_cr (fo := binary16) .nearest
  rw [Model.unitRoundoffIn_nearest, Model.underflowErrorIn_nearest] at he
  have h := hy.abs_sub_sum_le_tree (Model.unitRoundoffAt_pos binary16).le
    (Model.underflowErrorAt_pos binary16).le he NumRule.nearestLe_cr_nearest
    (.add rfl (.add rfl (.leaf 0) (.leaf 1)) (.add rfl (.leaf 2) (.leaf 3))) (D := 2)
    (by simp [FTree.depth])
  have hu : Model.unitRoundoffAt binary16 = 2 ^ (-11 : ℤ) := by
    rw [Model.unitRoundoffAt, bpow_binaryRadix]; rfl
  have hη : Model.underflowErrorAt binary16 = 2 ^ (-25 : ℤ) := by
    rw [Model.underflowErrorAt, bpow_binaryRadix, show binary16.minSubnormalExponent - 1 = -25 by
      decide]
  rw [hu, hη] at h
  simp only [FTree.leaves] at h
  norm_num [add_assoc] at h ⊢
  linarith

/-- Every nearest-even tree of 4 binary32 values (`anyTree`, every shape and order), through
`OrderSet.abs_sub_sum_le_tree`: `(n - 1) · u = 3 · 2 ^ -24`, the underflow term
`3 · (1 + 2 ^ -24) ^ 3 · 2 ^ -150` (`OrderSet.abs_sub_sum_le_sharp`'s is `3 · 2 ^ 3 · 2 ^ -150`). -/
example (v : ℕ → ℝ) {t : FTree binary32 ℕ}
    (ht : t ∈ (OrderSet.anyTree (· = .cr .nearest) [0, 1, 2, 3]).trees) {y : ℝ}
    (hy : t.Yields v y) :
    |y - (v 0 + v 1 + v 2 + v 3)| ≤ 3 * 2 ^ (-24 : ℤ) * (|v 0| + |v 1| + |v 2| + |v 3|) +
      3 * (1 + 2 ^ (-24 : ℤ)) ^ 3 * 2 ^ (-150 : ℤ) := by
  have h := OrderSet.abs_sub_sum_le_tree _ v ht ht.1 hy
  have hu : Model.unitRoundoffAt binary32 = 2 ^ (-24 : ℤ) := by
    rw [Model.unitRoundoffAt, bpow_binaryRadix]; rfl
  have hη : Model.underflowErrorAt binary32 = 2 ^ (-150 : ℤ) := by
    rw [Model.underflowErrorAt, bpow_binaryRadix, show binary32.minSubnormalExponent - 1 = -150 by
      decide]
  rw [hu, hη] at h
  simp only [OrderSet.anyTree] at h
  norm_num [add_assoc] at h ⊢
  linarith

/-- Every lane of the 8-lane bfloat16 butterfly, nearest-even (balanced trees of depth 3), through
`OrderSet.abs_sub_sum_le_tree`: `(n - 1) · u = 7 · 2 ^ -8`, the underflow term
`7 · (1 + 2 ^ -8) ^ 3 · 2 ^ -134`. -/
example (v : ℕ → ℝ) (i : ℕ) (hi : i < 8) {y : ℝ}
    (hy : (FTree.bfly (fo := bfloat16) (.cr .nearest) [4, 2, 1] i).Yields v y) :
    |y - ((List.range 8).map v).sum| ≤
      7 * 2 ^ (-8 : ℤ) * ((List.range 8).map fun j => |v j|).sum +
        7 * (1 + 2 ^ (-8 : ℤ)) ^ 3 * 2 ^ (-134 : ℤ) := by
  have h := (OrderSet.butterfly (fo := bfloat16) (.cr .nearest) 8 [4, 2, 1]
    (by decide +kernel)).abs_sub_sum_le_tree v ⟨i, hi, rfl⟩ (FTree.addsBy_bfly _ _ i) hy
  have hu : Model.unitRoundoffAt bfloat16 = 2 ^ (-8 : ℤ) := by
    rw [Model.unitRoundoffAt, bpow_binaryRadix]; rfl
  have hη : Model.underflowErrorAt bfloat16 = 2 ^ (-134 : ℤ) := by
    rw [Model.underflowErrorAt, bpow_binaryRadix, show bfloat16.minSubnormalExponent - 1 = -134 by
      decide]
  rw [hu, hη] at h
  simp only [OrderSet.butterfly, List.length_range] at h
  norm_num at h ⊢
  linarith

/-! ## Powers of two and the unit in the first place (B134) -/

/-- `NumRule.abs_sub_le_sub_ufp` at binary16, for every nonzero real `t` with
`-24 ≤ Int.log 2 |t| ≤ 15` and every word `w` meeting nearest-even at `t`:
`|w - t| ≤ |t| - ufp(t)`, with `ufp(t) = 2 ^ Int.log 2 |t| ≤ 2 ^ 15 ≤ 65504` (`b16_posMax_eq`). -/
example {t : ℝ} {w : Model binary16} (hw : (NumRule.cr .nearest).Meets t w) (ht : t ≠ 0)
    (he : -24 ≤ Int.log 2 |t|) (hb : Int.log 2 |t| ≤ 15) :
    |w.toReal - t| ≤ |t| - 2 ^ Int.log 2 |t| :=
  NumRule.abs_sub_le_sub_ufp NumRule.nearestLe_cr_nearest (NumRule.keepsPow2_cr _) hw ht
    (by rw [show binary16.minSubnormalExponent = -24 by decide]; exact he)
    (by
      rw [b16_posMax_eq]
      calc (2 : ℝ) ^ Int.log 2 |t| ≤ 2 ^ (15 : ℤ) := zpow_le_zpow_right₀ (by norm_num) hb
        _ ≤ 65504 := by norm_num)

/-- `NumRule.abs_sub_le_sub_ufp` at bfloat16, for every nonzero real `t` with
`-133 ≤ Int.log 2 |t| ≤ 127` and every word `w` meeting nearest-even at `t`:
`|w - t| ≤ |t| - ufp(t)`, with `ufp(t) ≤ 2 ^ 127 = 128 · 2 ^ 120 ≤ 255 · 2 ^ 120`
(`bf16_posMax_eq`). -/
example {t : ℝ} {w : Model bfloat16} (hw : (NumRule.cr .nearest).Meets t w) (ht : t ≠ 0)
    (he : -133 ≤ Int.log 2 |t|) (hb : Int.log 2 |t| ≤ 127) :
    |w.toReal - t| ≤ |t| - 2 ^ Int.log 2 |t| :=
  NumRule.abs_sub_le_sub_ufp NumRule.nearestLe_cr_nearest (NumRule.keepsPow2_cr _) hw ht
    (by rw [show bfloat16.minSubnormalExponent = -133 by decide]; exact he)
    (by
      rw [bf16_posMax_eq]
      calc (2 : ℝ) ^ Int.log 2 |t| ≤ 2 ^ (127 : ℤ) := zpow_le_zpow_right₀ (by norm_num) hb
        _ ≤ 255 * 2 ^ (120 : ℤ) := by norm_num)

/-- `FTree.abs_sub_dot_le_chain` at binary16: the chain `((p0 + p1) + p2) + p3` of 4 products
`p i = x i * y i`, each rounded to nearest-even (`NumRule.errLe_cr_nearest_div`, `u' = u / (1 + u)
= 1/2049`) and added nearest-even: `n · u = 4 · 2 ^ -11`, the underflow term
`7 · (1 + 1/2049) ^ 3 · 2 ^ -25`. -/
example (x y : ℕ → ℝ) (w : ℕ → Model binary16)
    (hw : ∀ i, (NumRule.cr .nearest : NumRule binary16).Meets (x i * y i) (w i)) {s : ℝ}
    (hy : (FTree.chain (NumRule.cr .nearest : NumRule binary16) (0 : ℕ) [1, 2, 3]).Yields
      (fun i => (w i).toReal) s) :
    |s - (x 0 * y 0 + x 1 * y 1 + x 2 * y 2 + x 3 * y 3)| ≤
      4 * 2 ^ (-11 : ℤ) * (|x 0 * y 0| + |x 1 * y 1| + |x 2 * y 2| + |x 3 * y 3|) +
        7 * (1 + 1 / 2049) ^ 3 * 2 ^ (-25 : ℤ) := by
  have hu : Model.unitRoundoffAt binary16 = 2 ^ (-11 : ℤ) := by
    rw [Model.unitRoundoffAt, bpow_binaryRadix]; rfl
  have hη : Model.underflowErrorAt binary16 = 2 ^ (-25 : ℤ) := by
    rw [Model.underflowErrorAt, bpow_binaryRadix, show binary16.minSubnormalExponent - 1 = -25 by
      decide]
  have he := NumRule.errLe_cr_nearest_div (fo := binary16)
  rw [hu, hη] at he
  have h := FTree.abs_sub_dot_le_chain (u := 2 ^ (-11 : ℤ)) (by positivity) (by positivity)
    (by rw [mul_div_cancel₀ _ (by positivity)]) (by positivity) he NumRule.nearestLe_cr_nearest
    (fun i => (w i).toReal) (fun i => x i * y i) (fun i => he _ _ (hw i)) 0 [1, 2, 3] hy
  norm_num [add_assoc] at h ⊢
  linarith

/-- `OrderSet.chainPerm_abs_sub_dot_le` at bfloat16: every chain of 5 values `p i`, each rounded
to nearest-even, in any of the 120 orders, added nearest-even: `n · u = 5 · 2 ^ -8`, the underflow
term `9 · (1 + 1/257) ^ 4 · 2 ^ -134`. -/
example (p : ℕ → ℝ) (w : ℕ → Model bfloat16)
    (hw : ∀ i, (NumRule.cr .nearest : NumRule bfloat16).Meets (p i) (w i)) {t : FTree bfloat16 ℕ}
    (ht : t ∈ (OrderSet.chainPerm (.cr .nearest) [0, 1, 2, 3, 4]).trees) {s : ℝ}
    (hy : t.Yields (fun i => (w i).toReal) s) :
    |s - (p 0 + p 1 + p 2 + p 3 + p 4)| ≤
      5 * 2 ^ (-8 : ℤ) * (|p 0| + |p 1| + |p 2| + |p 3| + |p 4|) +
        9 * (1 + 1 / 257) ^ 4 * 2 ^ (-134 : ℤ) := by
  have h := OrderSet.chainPerm_abs_sub_dot_le [0, 1, 2, 3, 4] _ p
    (fun i => NumRule.errLe_cr_nearest_div _ _ (hw i)) ht hy
  have hu : Model.unitRoundoffAt bfloat16 = 2 ^ (-8 : ℤ) := by
    rw [Model.unitRoundoffAt, bpow_binaryRadix]; rfl
  have hη : Model.underflowErrorAt bfloat16 = 2 ^ (-134 : ℤ) := by
    rw [Model.underflowErrorAt, bpow_binaryRadix, show bfloat16.minSubnormalExponent - 1 = -134 by
      decide]
  rw [hu, hη] at h
  norm_num [add_assoc] at h ⊢
  linarith

/-- `FTree.Yields.abs_sub_dot_le_tree` at binary16: the balanced tree `(p0 + p1) + (p2 + p3)`
(depth 2) of 4 products `p i = x i * y i`, each rounded to nearest-even
(`NumRule.errLe_cr_nearest_div`, `u' = 1/2049`) and added nearest-even: `n · u = 4 · 2 ^ -11`, the
underflow term `3 ^ 2 · (1 + 1/2049) ^ 2 · 2 ^ -25`. -/
example (x y : ℕ → ℝ) (w : ℕ → Model binary16)
    (hw : ∀ i, (NumRule.cr .nearest : NumRule binary16).Meets (x i * y i) (w i)) {s : ℝ}
    (hy : (FTree.add (fo := binary16) (ι := ℕ) (.cr .nearest)
      (.add (.cr .nearest) (.leaf 0) (.leaf 1)) (.add (.cr .nearest) (.leaf 2) (.leaf 3))).Yields
        (fun i => (w i).toReal) s) :
    |s - (x 0 * y 0 + x 1 * y 1 + x 2 * y 2 + x 3 * y 3)| ≤
      4 * 2 ^ (-11 : ℤ) * (|x 0 * y 0| + |x 1 * y 1| + |x 2 * y 2| + |x 3 * y 3|) +
        9 * (1 + 1 / 2049) ^ 2 * 2 ^ (-25 : ℤ) := by
  have hu : Model.unitRoundoffAt binary16 = 2 ^ (-11 : ℤ) := by
    rw [Model.unitRoundoffAt, bpow_binaryRadix]; rfl
  have hη : Model.underflowErrorAt binary16 = 2 ^ (-25 : ℤ) := by
    rw [Model.underflowErrorAt, bpow_binaryRadix, show binary16.minSubnormalExponent - 1 = -25 by
      decide]
  have he := NumRule.errLe_cr_nearest_div (fo := binary16)
  rw [hu, hη] at he
  have h := hy.abs_sub_dot_le_tree (u := 2 ^ (-11 : ℤ)) (by positivity) (by positivity)
    (by rw [mul_div_cancel₀ _ (by positivity)]) (by positivity) he NumRule.nearestLe_cr_nearest
    (p := fun i => x i * y i) (fun i => he _ _ (hw i))
    (.add rfl (.add rfl (.leaf 0) (.leaf 1)) (.add rfl (.leaf 2) (.leaf 3))) (D := 2)
    (by simp [FTree.depth])
  simp only [FTree.leaves] at h
  norm_num [add_assoc] at h ⊢
  linarith

/-- `OrderSet.abs_sub_dot_le_tree` at bfloat16: every lane of the 8-lane butterfly (balanced trees
of depth 3) over 8 values `p j`, each rounded to nearest-even (`u' = 1/257`) and added
nearest-even: `n · u = 8 · 2 ^ -8`, the underflow term `3 ^ 3 · (1 + 1/257) ^ 3 · 2 ^ -134`. -/
example (p : ℕ → ℝ) (w : ℕ → Model bfloat16)
    (hw : ∀ j, (NumRule.cr .nearest : NumRule bfloat16).Meets (p j) (w j)) (i : ℕ) (hi : i < 8)
    {s : ℝ} (hy : (FTree.bfly (fo := bfloat16) (.cr .nearest) [4, 2, 1] i).Yields
      (fun j => (w j).toReal) s) :
    |s - ((List.range 8).map p).sum| ≤
      8 * 2 ^ (-8 : ℤ) * ((List.range 8).map fun j => |p j|).sum +
        27 * (1 + 1 / 257) ^ 3 * 2 ^ (-134 : ℤ) := by
  have h := (OrderSet.butterfly (fo := bfloat16) (.cr .nearest) 8 [4, 2, 1]
    (by decide +kernel)).abs_sub_dot_le_tree _ p
      (fun j => NumRule.errLe_cr_nearest_div _ _ (hw j)) ⟨i, hi, rfl⟩ (FTree.addsBy_bfly _ _ i) hy
  have hu : Model.unitRoundoffAt bfloat16 = 2 ^ (-8 : ℤ) := by
    rw [Model.unitRoundoffAt, bpow_binaryRadix]; rfl
  have hη : Model.underflowErrorAt bfloat16 = 2 ^ (-134 : ℤ) := by
    rw [Model.underflowErrorAt, bpow_binaryRadix, show bfloat16.minSubnormalExponent - 1 = -134 by
      decide]
  rw [hu, hη] at h
  simp only [OrderSet.butterfly, List.length_range] at h
  norm_num at h ⊢
  linarith

/-- B134's property as round 100 worded it, for a rule `r`: at every node `a + b`, when the unit
in the first place of `a + b` exceeds `S`, a bound on the exact sum `s` (the subtrees' `Σ |xy|`),
every word meeting `r` at `a + b` lies between `s` and `a + b`. -/
def BetweenAboveUfp {fo : FloatFormat} (r : NumRule fo) : Prop :=
  ∀ (a b s S : ℝ) (w : Model fo), r.Meets (a + b) w → |s| ≤ S → S < 2 ^ Int.log 2 |a + b| →
    min s (a + b) ≤ w.toReal ∧ w.toReal ≤ max s (a + b)

/-- FloatLib's nearest-even binary16 rounding of `16393 / 16384` is `1025 / 1024`: the value is
in `[1, 2)`, where one ulp is `2 ^ -10`, the rounding is within half an ulp of it
(`Model.abs_roundAt_sub_le`) and on the grid, a multiple of `2 ^ -10`, and `1025 · 2 ^ -10` is the
only multiple within `2 ^ -11` of `16393 / 16384`. -/
theorem b16_roundAt_16393 : Model.roundAt binary16 (16393 / 16384) .nearest = 1025 / 1024 := by
  have hU : ∀ y : ℝ, 1 ≤ |y| → |y| < 2 → Model.ulpAt binary16 y = 1 / 1024 := by
    intro y hlo hhi
    rw [ulpAt_eq_of_bpow_le binary16 (e := 1) (by norm_num [bpow_binaryRadix]; exact hlo)
      (by norm_num [bpow_binaryRadix]; exact hhi), bpow_binaryRadix,
      show Model.fexpOf binary16 1 = -10 by decide]
    norm_num
  have hR : |Model.roundAt binary16 (16393 / 16384) - 16393 / 16384| ≤
      Model.ulpAt binary16 (16393 / 16384) / 2 := Model.abs_roundAt_sub_le _ _
  have hg := Model.genericFormat_roundAt binary16 (16393 / 16384 : ℝ) .nearest
  rw [hU _ (by norm_num [abs_of_pos]) (by norm_num [abs_of_pos]), abs_le] at hR
  generalize Model.roundAt binary16 (16393 / 16384) .nearest = r at hR hg ⊢
  have hr1 : 1 ≤ |r| := by rw [abs_of_pos (by linarith only [hR.1])]; linarith only [hR.1]
  have hr2 : |r| < 2 := by rw [abs_of_pos (by linarith only [hR.1])]; linarith only [hR.2]
  obtain ⟨m, hm⟩ := exists_int_mul_bpow_of_le_ulpAt binary16 hg (e := -10)
    (by rw [hU r hr1 hr2, bpow_binaryRadix]; norm_num)
  rw [bpow_binaryRadix] at hm
  rw [hm] at hR ⊢
  have h1 := hR.1
  have h2 := hR.2
  norm_num at h1 h2
  have hlo : (1024 : ℤ) < m := by
    have : (1024 : ℝ) < m := by linarith only [h1]
    exact_mod_cast this
  have hhi : m < (1026 : ℤ) := by
    have : (m : ℝ) < 1026 := by linarith only [h2]
    exact_mod_cast this
  obtain rfl : m = 1025 := by omega
  norm_num

/-- **B134's property as worded fails for nearest-even binary16** (one example). The 5-term inner
product of scratch/s101/b/b134-cex.py: `x = (517/2048, 1041/8192, 1035/4096, 521/2048, 521/8192)`,
`y = (1077/1024, 1069/1024, 1083/1024, 1077/1024, 539/512)`, each product rounded, then summed left
to right, reaches the node `â + b̂ = 239/256 + 1097/16384 = 16393/16384` (ufp `1`) with the exact
sum `s = Σ xy = Σ |xy| = 8387981/8388608 < 1`, and FloatLib's nearest-even rounding of the node is
`1025/1024` (`b16_roundAt_16393`), above both `s` and the node. Lean checks the node, `s` and the
rounding of the node; that `â` and `b̂` are the rounded partial sum and product (two of the
earlier roundings are ties) is the script's exact-rational computation, not checked here. -/
theorem not_betweenAboveUfp_b16 : ¬ BetweenAboveUfp (NumRule.cr .nearest : NumRule binary16) := by
  intro h
  have ht : (239 / 256 + 1097 / 16384 : ℝ) = 16393 / 16384 := by norm_num
  have h0 : (16393 / 16384 : ℝ) ≠ 0 := by norm_num
  obtain ⟨hf, hv⟩ := (Model.roundReal_roundsTo (fmt := binary16) .nearest h0).finite
    (by rw [b16_roundAt_16393, b16_posMax_eq]; norm_num [abs_of_pos])
  have hpos : (0 : ℝ) < 16393 / 16384 := by norm_num
  have hlog : Int.log 2 |(16393 / 16384 : ℝ)| = 0 := by
    rw [abs_of_pos hpos]
    refine le_antisymm ?_ ?_
    · have := (Int.lt_zpow_iff_log_lt (b := 2) (by norm_num) (x := 1) hpos).1 (by norm_num)
      omega
    · exact (Int.zpow_le_iff_le_log (b := 2) (by norm_num) (x := 0) hpos).1 (by norm_num)
  have hc := h (239 / 256) (1097 / 16384) (8387981 / 8388608) (8387981 / 8388608) _
    (by rw [ht]; exact ⟨hf, hv⟩) (abs_of_pos (by norm_num)).le
    (by rw [ht, hlog]; norm_num)
  rw [ht, hv, b16_roundAt_16393] at hc
  norm_num at hc

/-- The exact sum of the inner product of `not_betweenAboveUfp_b16`: `Σ xy = 8387981/8388608`,
every product positive. -/
example : (517 / 2048 * (1077 / 1024) + 1041 / 8192 * (1069 / 1024) + 1035 / 4096 * (1083 / 1024) +
    521 / 2048 * (1077 / 1024) + 521 / 8192 * (539 / 512) : ℝ) = 8387981 / 8388608 := by
  norm_num

/-! ## B134 (a): no `n · u` under `ErrLe` at `u` itself; B134 (b): the underflow term `2n - 1` -/

/-- FloatLib's nearest-even binary16 rounding of `16785409 / 1024 = 16392 + 2 ^ -10` is `16400`:
the value is in `[2 ^ 14, 2 ^ 15)`, where one ulp is `2 ^ 4`, the rounding is within half an ulp of
it and on the grid, a multiple of `2 ^ 4`, and `1025 · 2 ^ 4` is the only multiple within `2 ^ 3`
of `16785409 / 1024`. -/
theorem b16_roundAt_16785409 : Model.roundAt binary16 (16785409 / 1024) .nearest = 16400 := by
  have hU : ∀ y : ℝ, 16384 ≤ |y| → |y| < 32768 → Model.ulpAt binary16 y = 16 := by
    intro y hlo hhi
    rw [ulpAt_eq_of_bpow_le binary16 (e := 15) (by norm_num [bpow_binaryRadix]; linarith)
      (by norm_num [bpow_binaryRadix]; linarith), bpow_binaryRadix,
      show Model.fexpOf binary16 15 = 4 by decide]
    norm_num
  have hR : |Model.roundAt binary16 (16785409 / 1024) - 16785409 / 1024| ≤
      Model.ulpAt binary16 (16785409 / 1024) / 2 := Model.abs_roundAt_sub_le _ _
  have hg := Model.genericFormat_roundAt binary16 (16785409 / 1024 : ℝ) .nearest
  rw [hU _ (by norm_num [abs_of_pos]) (by norm_num [abs_of_pos]), abs_le] at hR
  generalize Model.roundAt binary16 (16785409 / 1024) .nearest = r at hR hg ⊢
  have hr1 : 16384 ≤ |r| := by rw [abs_of_pos (by linarith only [hR.1])]; linarith only [hR.1]
  have hr2 : |r| < 32768 := by rw [abs_of_pos (by linarith only [hR.1])]; linarith only [hR.2]
  obtain ⟨m, hm⟩ := exists_int_mul_bpow_of_le_ulpAt binary16 hg (e := 4)
    (by rw [hU r hr1 hr2, bpow_binaryRadix]; norm_num)
  rw [bpow_binaryRadix] at hm
  rw [hm] at hR ⊢
  have h1 := hR.1
  have h2 := hR.2
  norm_num at h1 h2
  have hlo : (1024 : ℤ) < m := by
    have : (1024 : ℝ) < m := by linarith only [h1]
    exact_mod_cast this
  have hhi : m < (1026 : ℤ) := by
    have : (m : ℝ) < 1026 := by linarith only [h2]
    exact_mod_cast this
  obtain rfl : m = 1025 := by omega
  norm_num

/-- **The `n · u` bound for rounded leaves fails under `ErrLe` at `u` itself** (B134 (a), one
example at binary16). Nearest-even binary16 errs by at most `u · |x| + η` at
`u = 2 ^ -11 / (1 + 2 ^ -11) = 1/2049` and `η = 2 ^ -25` (`NumRule.errLe_cr_nearest_div`), is
nearest among its values (`NumRule.nearestLe_cr_nearest`) and keeps every power of two in range
(`NumRule.keepsPow2_cr`); yet the two leaves `v 0 = v 1 = 16785409/2048`, each within `u · |p i|`
of `p i = 34393303041/4198400` (`= v i · 2049/2050`), add nearest-even to `16400`
(`b16_roundAt_16785409`), more than `2 · u · Σ |p| + 2 ^ 16 · η` from `Σ p`. The chain
`FTree.chain r 0 [1]` is the only two-operand tree of two leaves, so under the three properties at
`u`, no bound `n · u · Σ |p| + C · η` with `C ≤ 2 ^ 16` at `n = 2` holds, for chains or for trees.
The leaves are reals within `u · |p i|` of `p i`, not binary16 words, as the leaves of
`FTree.abs_sub_dot_le_chain` may be. -/
theorem not_dot_le_errLe_b16 :
    (NumRule.cr .nearest : NumRule binary16).ErrLe (1 / 2049) (2 ^ (-25 : ℤ)) ∧
      (NumRule.cr .nearest : NumRule binary16).NearestLe ∧
      (NumRule.cr .nearest : NumRule binary16).KeepsPow2 ∧
      ∃ (v p : ℕ → ℝ) (y : ℝ), (∀ i, |v i - p i| ≤ 1 / 2049 * |p i| + 2 ^ (-25 : ℤ)) ∧
        (FTree.chain (NumRule.cr .nearest : NumRule binary16) 0 [1]).Yields v y ∧
        2 * (1 / 2049) * (|p 0| + |p 1|) + 2 ^ 16 * 2 ^ (-25 : ℤ) < |y - (p 0 + p 1)| := by
  have hu : Model.unitRoundoffAt binary16 = 2 ^ (-11 : ℤ) := by
    rw [Model.unitRoundoffAt, bpow_binaryRadix]; rfl
  have hη : Model.underflowErrorAt binary16 = 2 ^ (-25 : ℤ) := by
    rw [Model.underflowErrorAt, bpow_binaryRadix, show binary16.minSubnormalExponent - 1 = -25 by
      decide]
  have he := NumRule.errLe_cr_nearest_div (fo := binary16)
  rw [hu, hη, show (2 : ℝ) ^ (-11 : ℤ) / (1 + 2 ^ (-11 : ℤ)) = 1 / 2049 by norm_num] at he
  have h0 : (16785409 / 2048 + 16785409 / 2048 : ℝ) ≠ 0 := by norm_num
  have hs : (16785409 / 2048 + 16785409 / 2048 : ℝ) = 16785409 / 1024 := by norm_num
  obtain ⟨hf, hv⟩ := (Model.roundReal_roundsTo (fmt := binary16) .nearest h0).finite
    (by rw [hs, b16_roundAt_16785409, b16_posMax_eq]; norm_num [abs_of_pos])
  refine ⟨he, NumRule.nearestLe_cr_nearest, NumRule.keepsPow2_cr _, fun _ => 16785409 / 2048,
    fun _ => 34393303041 / 4198400, _, fun _ => by norm_num [abs_of_pos],
    .add _ (.leaf 0) (.leaf 1) ⟨hf, hv⟩, ?_⟩
  rw [hv, hs, b16_roundAt_16785409]
  norm_num [abs_of_pos]

/-- FloatLib's nearest-even bfloat16 rounding of `263169 / 2048 = 128.5 + 2 ^ -11` is `129`: the
value is in `[2 ^ 7, 2 ^ 8)`, where one ulp is `1`, and `129` is the only integer within `1/2` of
it. -/
theorem bf16_roundAt_263169 : Model.roundAt bfloat16 (263169 / 2048) .nearest = 129 := by
  have hU : ∀ y : ℝ, 128 ≤ |y| → |y| < 256 → Model.ulpAt bfloat16 y = 1 := by
    intro y hlo hhi
    rw [ulpAt_eq_of_bpow_le bfloat16 (e := 8) (by norm_num [bpow_binaryRadix]; linarith)
      (by norm_num [bpow_binaryRadix]; linarith), bpow_binaryRadix,
      show Model.fexpOf bfloat16 8 = 0 by decide]
    norm_num
  have hR : |Model.roundAt bfloat16 (263169 / 2048) - 263169 / 2048| ≤
      Model.ulpAt bfloat16 (263169 / 2048) / 2 := Model.abs_roundAt_sub_le _ _
  have hg := Model.genericFormat_roundAt bfloat16 (263169 / 2048 : ℝ) .nearest
  rw [hU _ (by norm_num [abs_of_pos]) (by norm_num [abs_of_pos]), abs_le] at hR
  generalize Model.roundAt bfloat16 (263169 / 2048) .nearest = r at hR hg ⊢
  have hr1 : 128 ≤ |r| := by rw [abs_of_pos (by linarith only [hR.1])]; linarith only [hR.1]
  have hr2 : |r| < 256 := by rw [abs_of_pos (by linarith only [hR.1])]; linarith only [hR.2]
  obtain ⟨m, hm⟩ := exists_int_mul_bpow_of_le_ulpAt bfloat16 hg (e := 0)
    (by rw [hU r hr1 hr2, bpow_binaryRadix]; norm_num)
  rw [bpow_binaryRadix] at hm
  rw [hm] at hR ⊢
  have h1 := hR.1
  have h2 := hR.2
  norm_num at h1 h2
  have hlo : (128 : ℤ) < m := by
    have : (128 : ℝ) < m := by linarith only [h1]
    exact_mod_cast this
  have hhi : m < (130 : ℤ) := by
    have : (m : ℝ) < 130 := by linarith only [h2]
    exact_mod_cast this
  obtain rfl : m = 129 := by omega
  norm_num

/-- **The same at bfloat16** (B134 (a), one example): nearest-even bfloat16 errs by at most
`u · |x| + η` at `u = 2 ^ -8 / (1 + 2 ^ -8) = 1/257` and `η = 2 ^ -134`, is nearest and keeps the
powers of two; the two leaves `v 0 = v 1 = 263169/4096`, each within `u · |p i|` of
`p i = 22544811/352256` (`= v i · 257/258`), add nearest-even to `129` (`bf16_roundAt_263169`),
more than `2 · u · Σ |p| + 2 ^ 16 · η` from `Σ p`. -/
theorem not_dot_le_errLe_bf16 :
    (NumRule.cr .nearest : NumRule bfloat16).ErrLe (1 / 257) (2 ^ (-134 : ℤ)) ∧
      (NumRule.cr .nearest : NumRule bfloat16).NearestLe ∧
      (NumRule.cr .nearest : NumRule bfloat16).KeepsPow2 ∧
      ∃ (v p : ℕ → ℝ) (y : ℝ), (∀ i, |v i - p i| ≤ 1 / 257 * |p i| + 2 ^ (-134 : ℤ)) ∧
        (FTree.chain (NumRule.cr .nearest : NumRule bfloat16) 0 [1]).Yields v y ∧
        2 * (1 / 257) * (|p 0| + |p 1|) + 2 ^ 16 * 2 ^ (-134 : ℤ) < |y - (p 0 + p 1)| := by
  have hu : Model.unitRoundoffAt bfloat16 = 2 ^ (-8 : ℤ) := by
    rw [Model.unitRoundoffAt, bpow_binaryRadix]; rfl
  have hη : Model.underflowErrorAt bfloat16 = 2 ^ (-134 : ℤ) := by
    rw [Model.underflowErrorAt, bpow_binaryRadix, show bfloat16.minSubnormalExponent - 1 = -134 by
      decide]
  have he := NumRule.errLe_cr_nearest_div (fo := bfloat16)
  rw [hu, hη, show (2 : ℝ) ^ (-8 : ℤ) / (1 + 2 ^ (-8 : ℤ)) = 1 / 257 by norm_num] at he
  have h0 : (263169 / 4096 + 263169 / 4096 : ℝ) ≠ 0 := by norm_num
  have hs : (263169 / 4096 + 263169 / 4096 : ℝ) = 263169 / 2048 := by norm_num
  obtain ⟨hf, hv⟩ := (Model.roundReal_roundsTo (fmt := bfloat16) .nearest h0).finite
    (by rw [hs, bf16_roundAt_263169, bf16_posMax_eq]; norm_num [abs_of_pos])
  refine ⟨he, NumRule.nearestLe_cr_nearest, NumRule.keepsPow2_cr _, fun _ => 263169 / 4096,
    fun _ => 22544811 / 352256, _, fun _ => by norm_num [abs_of_pos],
    .add _ (.leaf 0) (.leaf 1) ⟨hf, hv⟩, ?_⟩
  rw [hv, hs, bf16_roundAt_263169]
  norm_num [abs_of_pos]

/-- **`(n - 1) (1 + u') ^ D` is not an underflow term for rounded leaves** (B134 (b), one example
at binary16): the two leaves `v 0 = v 1 = 2 ^ -24` (the least subnormal), each within `η = 2 ^ -25`
of `p i = 2 ^ -25 + 2 ^ -40`, add nearest-even to `2 ^ -23` (`NumRule.keepsPow2_cr`), which is
more than `n · u · Σ |p| + (n - 1) (1 + u') ^ D · η` from `Σ p` at `n = 2`, `D = 1`, `u = 2 ^ -11`
and `u' = 1/2049`: each leaf pays its own `η`. `FTree.Yields.abs_sub_sum_le_tree`'s
`(n - 1) (1 + u) ^ D` is for exact leaves. -/
theorem not_dot_le_pred_b16 :
    ∃ (v p : ℕ → ℝ) (y : ℝ), (∀ i, |v i - p i| ≤ 1 / 2049 * |p i| + 2 ^ (-25 : ℤ)) ∧
      (FTree.chain (NumRule.cr .nearest : NumRule binary16) 0 [1]).Yields v y ∧
      2 * 2 ^ (-11 : ℤ) * (|p 0| + |p 1|) + (2 - 1) * (1 + 1 / 2049) ^ 1 * 2 ^ (-25 : ℤ) <
        |y - (p 0 + p 1)| := by
  obtain ⟨w, hw, hv⟩ := NumRule.keepsPow2_cr (fo := binary16) .nearest
    (2 ^ (-24 : ℤ) + 2 ^ (-24 : ℤ)) (-23) (by rw [abs_of_pos (by positivity)]; norm_num)
    (by decide) (by rw [abs_of_pos (by positivity), b16_posMax_eq]; norm_num)
  refine ⟨fun _ => 2 ^ (-24 : ℤ), fun _ => 2 ^ (-25 : ℤ) + 2 ^ (-40 : ℤ), _,
    fun _ => by norm_num [abs_of_pos], .add w (.leaf 0) (.leaf 1) hw, ?_⟩
  rw [hv]
  norm_num [abs_of_pos]

/-- `FTree.Yields.abs_sub_dot_le_tree_of_mul_le` at binary16: the balanced tree
`(p0 + p1) + (p2 + p3)` (depth 2) of 4 products `p i = x i * y i`, each rounded to nearest-even
(`u' = 1/2049`) and added nearest-even, `n · u = 4 · 2 ^ -11 ≤ 1`: the underflow term
`7 · (1 + 1/2049) ^ 2 · 2 ^ -25`, below `FTree.Yields.abs_sub_dot_le_tree`'s
`9 · (1 + 1/2049) ^ 2 · 2 ^ -25` at the same tree. -/
example (x y : ℕ → ℝ) (w : ℕ → Model binary16)
    (hw : ∀ i, (NumRule.cr .nearest : NumRule binary16).Meets (x i * y i) (w i)) {s : ℝ}
    (hy : (FTree.add (fo := binary16) (ι := ℕ) (.cr .nearest)
      (.add (.cr .nearest) (.leaf 0) (.leaf 1)) (.add (.cr .nearest) (.leaf 2) (.leaf 3))).Yields
        (fun i => (w i).toReal) s) :
    |s - (x 0 * y 0 + x 1 * y 1 + x 2 * y 2 + x 3 * y 3)| ≤
      4 * 2 ^ (-11 : ℤ) * (|x 0 * y 0| + |x 1 * y 1| + |x 2 * y 2| + |x 3 * y 3|) +
        7 * (1 + 1 / 2049) ^ 2 * 2 ^ (-25 : ℤ) := by
  have hu : Model.unitRoundoffAt binary16 = 2 ^ (-11 : ℤ) := by
    rw [Model.unitRoundoffAt, bpow_binaryRadix]; rfl
  have hη : Model.underflowErrorAt binary16 = 2 ^ (-25 : ℤ) := by
    rw [Model.underflowErrorAt, bpow_binaryRadix, show binary16.minSubnormalExponent - 1 = -25 by
      decide]
  have he := NumRule.errLe_cr_nearest_div (fo := binary16)
  rw [hu, hη] at he
  have h := hy.abs_sub_dot_le_tree_of_mul_le (u := 2 ^ (-11 : ℤ)) (by positivity) (by positivity)
    (by rw [mul_div_cancel₀ _ (by positivity)]) (by positivity) he NumRule.nearestLe_cr_nearest
    (p := fun i => x i * y i) (fun i => he _ _ (hw i))
    (.add rfl (.add rfl (.leaf 0) (.leaf 1)) (.add rfl (.leaf 2) (.leaf 3)))
    (by simp [FTree.leaves]; norm_num) (D := 2) (by simp [FTree.depth])
  simp only [FTree.leaves] at h
  norm_num [add_assoc] at h ⊢
  linarith

/-- `OrderSet.abs_sub_dot_le_tree_of_mul_le` at bfloat16: every lane of the 8-lane butterfly
(balanced trees of depth 3) over 8 values `p j`, each rounded to nearest-even (`u' = 1/257`) and
added nearest-even, `n · u = 8 · 2 ^ -8 ≤ 1`: the underflow term
`15 · (1 + 1/257) ^ 3 · 2 ^ -134`, below `OrderSet.abs_sub_dot_le_tree`'s
`27 · (1 + 1/257) ^ 3 · 2 ^ -134`. -/
example (p : ℕ → ℝ) (w : ℕ → Model bfloat16)
    (hw : ∀ j, (NumRule.cr .nearest : NumRule bfloat16).Meets (p j) (w j)) (i : ℕ) (hi : i < 8)
    {s : ℝ} (hy : (FTree.bfly (fo := bfloat16) (.cr .nearest) [4, 2, 1] i).Yields
      (fun j => (w j).toReal) s) :
    |s - ((List.range 8).map p).sum| ≤
      8 * 2 ^ (-8 : ℤ) * ((List.range 8).map fun j => |p j|).sum +
        15 * (1 + 1 / 257) ^ 3 * 2 ^ (-134 : ℤ) := by
  have hu : Model.unitRoundoffAt bfloat16 = 2 ^ (-8 : ℤ) := by
    rw [Model.unitRoundoffAt, bpow_binaryRadix]; rfl
  have hη : Model.underflowErrorAt bfloat16 = 2 ^ (-134 : ℤ) := by
    rw [Model.underflowErrorAt, bpow_binaryRadix, show bfloat16.minSubnormalExponent - 1 = -134 by
      decide]
  have h := (OrderSet.butterfly (fo := bfloat16) (.cr .nearest) 8 [4, 2, 1]
    (by decide +kernel)).abs_sub_dot_le_tree_of_mul_le _ p
      (fun j => NumRule.errLe_cr_nearest_div _ _ (hw j))
      (by rw [hu]; simp only [OrderSet.butterfly, List.length_range]; norm_num) ⟨i, hi, rfl⟩
      (FTree.addsBy_bfly _ _ i) hy
  rw [hu, hη] at h
  simp only [OrderSet.butterfly, List.length_range] at h
  norm_num at h ⊢
  linarith

/-! ## Split-K -/

/-- Split-K at bfloat16: 4 chunks of 16 leaves, each a faithful chain in any order, combined by a
faithful chain in any order (atomics): 64 leaves, depth `3 + 15`, every tree faithful. -/
example : (OrderSet.splitK (OrderSet.chainPerm (fo := bfloat16) .faithful (List.range 4))
    .faithful 16).depth = 18 := rfl

example : (OrderSet.splitK (OrderSet.chainPerm (fo := bfloat16) .faithful (List.range 4))
    .faithful 16).leaves.length = 64 := by decide +kernel

example {t : FTree bfloat16 ℕ} (ht : t ∈ (OrderSet.splitK
    (OrderSet.chainPerm .faithful (List.range 4)) .faithful 16).trees) :
    t.AddsBy (· = .faithful) :=
  OrderSet.addsBy_of_mem_splitK (fun _ => OrderSet.addsBy_of_mem_chainPerm) rfl ht

/-- Split-K at binary32: 8 chunks of 4 leaves, each a nearest-even chain in any order, combined by
the 8-lane butterfly: 32 leaves, depth `3 + 3`, every tree nearest-even. -/
example : (OrderSet.splitK (OrderSet.butterfly (fo := binary32) (.cr .nearest) 8 [4, 2, 1]
    (by decide +kernel)) (.cr .nearest) 4).depth = 6 := rfl

example : (OrderSet.splitK (OrderSet.butterfly (fo := binary32) (.cr .nearest) 8 [4, 2, 1]
    (by decide +kernel)) (.cr .nearest) 4).leaves.length = 32 := by decide +kernel

example {t : FTree binary32 ℕ} (ht : t ∈ (OrderSet.splitK (OrderSet.butterfly (.cr .nearest) 8
    [4, 2, 1] (by decide +kernel)) (.cr .nearest) 4).trees) :
    t.AddsBy (· = .cr .nearest) :=
  OrderSet.addsBy_of_mem_splitK (fun _ => OrderSet.addsBy_of_mem_butterfly) rfl ht

end GPUCore.Tests.Num.Order
