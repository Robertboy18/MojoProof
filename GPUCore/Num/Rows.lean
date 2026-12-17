module

public import GPUCore.Lint
public import GPUCore.Registry.Docs

/-!
# The NVIDIA rows of REDESIGN.md section 7.4, the stated envelopes and the finite-word link

LANES.md B5. The rows of REDESIGN.md 7.4's
device table that Khattak and Mikaitis, "Accurate Models of NVIDIA Tensor Cores", arXiv
2512.07004v4 (2026-06-11), measured, as one-line FDPAs (GPUCore/Num/FDPA.lean), each keyed by
full operation keys (`OpKey`, GPUCore/Num/Rule.lean) in a clause (`@[clause]`,
GPUCore/Footprint.lean) over `NumRules` (GPUCore/Progress.lean) whose registry entry names the
paper, its tables, the devices, their target and the date; and the two envelopes of PTX 9.5's
stated text, readings R-MMA-ENV and R-FP8-ENV.

## Rows

Every row truncates in the alignment and in the output rounding into binary32 (Table 3: "Final
Round. Trunc" on every fp32-output row), puts the addend in its one block, and has no
interleave, group, scale or input flush (`tcRow`), except where noted. Every row reads the
addends' operand exponents, not their value exponents: `AlignRule.operand` where
the paper gives no alignment floor, `AlignRule.onOperands` of the floor rule where it gives one
(readings below):

* `ampereRow`: 24 fractional bits, 8 products, `onOperands (floorSubC (-132) (-126))`: fp16 and bf16 into
  fp32 through WMMA (HMMA.1688) on A100 and A30 (sm_80), A2 (sm_86, Table 1: "A2 Ampere 86"),
  L40S and RTX 1000 (sm_89), §4.1.2-4.1.5;
* `hopperRow`: 25, 16, `onOperands (floorSubC (-133) (-126))`: fp16 and bf16 into fp32 through WMMA
  (HMMA.16816) on H100 and H200 (sm_90), B200 (sm_100) and RTX PRO 6000 (sm_120), and through
  `tcgen05.mma` `kind::f16` (UTCHMMA) on B200 (sm_100a), §4.1.6-4.1.8;
* `voltaRow`: 23, 4, `operand`: fp16 (only, §4.1.1) into fp32 through WMMA (HMMA.844) on V100
  (sm_70);
* `ampereTf19Row`: 24, 4, `onOperands (floorSubC (-132) (-126))`: tf19 through WMMA m16n16k8 and mma
  m16n8k4 (HMMA.1684) on the A100-class devices;
* `hopperTf19Row4` and `hopperTf19Row8`: 25, 4 or 8 by shape, `onOperands (floorSubC (-133) (-126))`: tf19
  through WMMA m16n16k8 (HMMA.1684, N_FMA = 4) and mma m16n8k8 (HMMA.1688, N_FMA = 8) on H100,
  H200, B200 and RTX PRO 6000 (§4.1.6: Table 3 reports the maximum, 8);
* `adaFp8Row`: 13, 32 → 16, `operand`: e4m3 through mma.sync m16n8k32 (QMMA.16816) on L40S and
  RTX 1000 (sm_89): 13 bits, 16 products;
* `hopperQgmmaRow`: 13, 32, `operand`: e4m3 through wgmma m64nNk32 (QGMMA.16832) on H100 and
  H200 (sm_90a);
* `hopperFp8SyncRow`: `hopperRow` over alternating pairs (`interleave := some .alternate`) with
  the addend added late to the normalized sum with RNE (`addend := .late`): e4m3 through
  mma.sync m16n8k32 (HMMA.16816, after conversion to fp16) on H100, H200 (sm_90) and B200
  (sm_100), §4.1.6-4.1.7 and Fig. 5(c);
* `blackwellFp8Row`: 25, 32, `operand`: e4m3 through `tcgen05.mma` `kind::f8f6f4` (UTCQMMA) on
  B200 (sm_100a) and through mma.sync m16n8k32 (QMMA.16832) on RTX PRO 6000 (sm_120);
* `toF16 p`: `p` into binary16 with round-to-nearest-even, the fp8 → fp16 rows of the Ada,
  Hopper wgmma and Blackwell fp8 instructions ("same F and N_FMA; RNE").

The exponent source of each row, from the paper's words:

* V100: §4.1.1 (paper.txt:420-433): "partial products are not normalized before accumulation";
  with `p₁ = 2.25 = 1.5 × 1.5` the device returns `2.25 + 2⁻²²` and with `p₁ = 1 × 2.25` it
  returns `2.25`; "(2, 23, 0)" is 2 integer and 23 fractional bits, so `F = 23` at the operand
  exponent of `p₁` (0 for `1.5 × 1.5`, 1 for `1 × 2.25`). The regression tests are in
  GPUCoreTest/num/Rows.lean.
* A100 class: §4.1.2 states its cases (1)-(3) in product exponents ("all product exponents are
  in the fp32 subnormal range", paper.txt:483-484; "some or all product exponents are between
  −132 and −126", :487), and §4.1.6 (:598) says the H100's "products are added in denormalised
  form, same as in the V100 and A100 devices": `onOperands (floorSubC (-132) (-126))`, the
  subnormal case read at operand exponents (`FDPA.opSubnormalCase`).
* H100, H200, B200 and RTX PRO 6000: §4.1.6 (paper.txt:598-602), with the paper's check
  `p₁ = 2.25 = 1.5 × 1.5`, `p₂ = 2⁻²³ + 2⁻²⁴ + 2⁻²⁵`, `p₃ = 2⁻²⁵` giving `2.25 + 2⁻²²`:
  `onOperands (floorSubC (-133) (-126))`.
* The fp8 rows (Ada, Hopper QGMMA, Blackwell): reading R-FDPA-FP8SRC. §4.1 states no fp8
  factorization test; Table 3's note (paper.txt:816) says of every row of the table "The products
  remain denormalised in alignment and accummulation, reflected via 2 integer bits", and the
  table gives no `e_min` for fp8, so these rows are `operand`.

Every key is a PTX 9.5 key (`ptxKey`) with no SKU and no tool: rows that differ only by SKU
share a key and an entry naming every SKU. A key's `sass` is the SASS opcode with its shape
suffix, and `none` for `tcgen05.mma` (UTCHMMA and UTCQMMA carry no shape suffix). The WMMA kinds
of the fp16 and bf16 rows give the types only, since the table gives the SASS shape and not the
WMMA shape; the fp8 rows are keyed at e4m3 only. A row's clause (`AmpereSm80` …) says that the
rule of each of its keys is the row, and its entry (`kmEntry`) is measured, with the toolkit and
compiler of the paper's §4.2 (CUDA 12.9 for the Ada GPUs L40S and RTX 1000 and 12.8 for the
others; GCC 14.2.0 for Ada, 13.1.0 for B200 and 11.5.0 for the others); the fields of the
experiment the paper's text on this box does not give (the UUID, driver, data hash and
measurement date) say so.

Left out, since an FDPA row cannot hold them or their numbers are not here: the fp64 rows (an
FMA chain in each of the four modes, `DMMA.884`, on A100 and on H100, H200, B200 and RTX PRO
6000: a chain of correctly rounded additions, an `FTree`, not one `NumRule`), `tcgen05.mma`
`kind::tf32` (its N_FMA by shape is not on this box), and the block-scaled and AMD rows (not
from Khattak and Mikaitis).

## Envelopes

* `mmaEnvelope K`, reading R-MMA-ENV (`r_mma_env`) of "at least single precision" for wmma and
  mma: every FDPA with at least 23 fractional bits and at most `K` products, any alignment and
  output rounding, alignment floors at most −126 at the addends' value or operand exponents
  (both sources), either addend timing, with or without interleave, no block
  scale, no input flush, no group, and a binary32 output. `MmaEnv N` is the clause: at each f32-accumulator
  key of the measured fp16, bf16 and tf19 rows and of the Hopper and B200 mma.sync FP8 row, with
  `K` the shape's `k`, the rule is a member. Ada's mma.sync FP8 is not among them: its measured
  `F = 13` contradicts the text (`adaFp8Row_not_mem`).
* `fp8Envelope`, reading R-FP8-ENV (`r_fp8_env`) of wgmma's FP8 Note ("higher than half precision
  but lower than single precision"): `mmaEnvelope 32`'s restrictions with `11 ≤ F ≤ 22` in place of
  `F ≥ 23`. `Fp8Env N`: at the wgmma m64nNk32 e4m3 → f32 key on sm_90a, the rule is a member.
* `tcgen05Stated`: PTX 9.5 §9.7.18.10.10.1 states no precision for `tcgen05.mma`, so its stated
  rule is `.unspecified`; no stated envelope holds it, and its bounds hold only through the
  measured rows `B200Tcgen05` and `B200Tcgen05Fp8`.

## Theorems

* `mem_mmaEnvelope`: each measured fp16, bf16 and tf19 row, and the Hopper and B200 mma.sync
  FP8 row, is a member of `mmaEnvelope K` for every `K` at least its `L`;
  `hopperQgmmaRow_mem`: QGMMA is a member of `fp8Envelope`; `adaFp8Row_not_mem`: Ada's FP8 row
  is in no `mmaEnvelope K`.
* `mmaEnvelope.simple`, `fp8Envelope.simple`: a member at value exponents with no interleave and
  the addend in the block is `FDPA.Simple`, so `FDPA.dot_error` holds for it, and
  `mmaEnvelope.step_error_late` is `FDPA.step_error_late` for a member at value exponents with a
  late addend. `mmaEnvelope.dot_error` and `fp8Envelope.dot_error` are `FDPA.dot_error_weights`,
  the chain bound at either exponent source, for every member with no interleave and the addend
  in the block.
* `MmaEnv.dot_error` and `Fp8Env.dot_error` (stratum E): under the reading clause, the rule at
  each of its keys is an envelope member that obeys the chain bound; their footprints print
  R-MMA-ENV and R-FP8-ENV with the keys. `mmaEnv_of_rows` and `fp8Env_of_row` (stratum E): the
  measured rows' clauses give the reading clauses.
* `FDPA.blockVal_eq_prods`: without input flush and at value exponents (`atOperands` false), a
  block's value is the output rounding of the aligned sum of the accumulator and the exact
  products. No measured row is at value exponents: their blocks read the factorization.
* `FDPA.not_monotone`: an FDPA with four products per block whose block value at real products
  is not monotone: raising one product from 3 to 4 lowers the result from 1 to 0, at `F = 1`.
* The finite-word link of R-FDPA-REAL (FDPA.lean; B112), for every FDPA without interleave:
  `FDPA.stepWord` and `FDPA.chainWord` are `stepVal` and `chainVal` with each rounding into
  `out` the word of FloatLib's `Model.roundReal` (IEEE 754-2019 clauses 4.3 and 7.4), from an
  accumulator word. `roundReal_of_le`: a rounding at most the largest finite value is a finite
  word with that value; `FDPA.stepWord_of_inRange` and `FDPA.chainWord_of_inRange`: where no
  rounding passes the largest finite value of `out` (`FDPA.StepInRange`, `FDPA.ChainInRange`)
  and the accumulator word is finite, the word is finite and has the real model's value; so
  `FDPA.dot_error_word` (every `FDPA.Simple` FDPA) is `FDPA.dot_error` on words and
  `mmaEnvelope.dot_error_word` is `FDPA.dot_error_weights` on words, with REDESIGN 7.4's premises on a finite result. That a device
  returns this word, and that its inputs are finite (the model reads any word's `toReal`), stays
  the device row's obligation.
* R14's envelopes: `atValues S`, the members of `S` at value exponents, is R14's
  domain, and `atValues_subset` puts it in `S`. On `atValues (mmaEnvelope K)` and
  `atValues fp8Envelope` R14's envelope statements hold word for word, with the domain renamed:
  the exact-product bounds `mmaEnvelope.dot_error_atValues`, `fp8Envelope.dot_error_atValues` and
  `mmaEnvelope.dot_error_word_atValues`, and `mmaEnvelope.simple_atValues`,
  `fp8Envelope.simple_atValues` and `mmaEnvelope.step_error_late_atValues`, each a corollary.
  R14's clause statements do not (B126): since audit 94 F1 `MmaEnv` and `Fp8Env`
  admit rules at operand exponents, and every measured row is one, so
  `MmaEnv.dot_error_atValues` and `Fp8Env.dot_error_atValues` (stratum E) take the premise `hv`
  that the rule at the key reads value exponents. `ReadsValues N ks` states that premise once,
  for every key of `ks`: `mmaEnv_readsValues_iff` and `fp8Env_readsValues_iff` (stratum E) say
  `MmaEnv N ∧ ReadsValues N (mmaEnvKeys.map Prod.fst)` and
  `Fp8Env N ∧ ReadsValues N [wgmmaE4m3Sm90a]` are R14's `MmaEnv` and `Fp8Env` on `atValues`,
  and `MmaEnv.dot_error_readsValues` and `Fp8Env.dot_error_readsValues` (stratum E) are R14's
  `MmaEnv.dot_error` and `Fp8Env.dot_error` under them, without `hv`. The measured rows' clauses
  refute `ReadsValues` at their keys (GPUCoreTest/num/Rows.lean).
* The late addend and interleave (B112): `mmaEnvelope.step_error_late_weights`,
  `mmaEnvelope.dot_error_late`, `mmaEnvelope.dot_error_late_alternate` and
  `fp8Envelope.dot_error_late` are `FDPA.step_error_late_weights`, `FDPA.dot_error_late` and
  `FDPA.dot_error_late_alternate` (either exponent source) over the envelopes; the finite-word
  link for interleaved FDPAs, `FDPA.stepWord_of_inRange_alternate` and
  `FDPA.chainWord_of_inRange_alternate`, where no rounding of an interleaved invocation, its
  blocks' roundings included, passes the largest finite value of `out` (`FDPA.AltInRange`,
  `FDPA.ChainInRangeAlt`), both instances of `FDPA.chainWord_of_steps` (a chain's word link from
  its invocations'); and the word bounds `FDPA.dot_error_word_alternate`,
  `FDPA.dot_error_word_late`, `FDPA.dot_error_word_late_alternate` and
  `mmaEnvelope.dot_error_word_late_alternate`, whose member `hopperFp8SyncRow` is measured.
  Since round 97 the late-addend bounds hold through the reading clauses too:
  `MmaEnv.dot_error_late`, `MmaEnv.dot_error_late_alternate` and `Fp8Env.dot_error_late`
  (stratum E) are `mmaEnvelope.dot_error_late`, `mmaEnvelope.dot_error_late_alternate` and
  `fp8Envelope.dot_error_late` at the rule of the key, as `MmaEnv.dot_error` and
  `Fp8Env.dot_error` are `mmaEnvelope.dot_error` and `fp8Envelope.dot_error`.
* Input flush (B112): `FDPA.blockVal_flush`, `FDPA.stepVal_flush` and
  `FDPA.chainVal_flush`: for every FDPA, at every interleave and addend timing and at value or
  operand exponents, the FDPA with input flush is `FDPA.noFlush` (the FDPA without it) at the
  flushed inputs `FDPA.flush`. So `FDPA.dot_error_flush_of` turns a chain bound without input
  flush over the flushed blocks into one over the original blocks plus the flush errors
  `Σ FDPA.flushErr B`, and `FDPA.dot_error_weights_flush`, `FDPA.dot_error_alternate_flush`,
  `FDPA.dot_error_late_flush` and `FDPA.dot_error_late_alternate_flush` are
  `FDPA.dot_error_weights`, `FDPA.dot_error_alternate`, `FDPA.dot_error_late` and
  `FDPA.dot_error_late_alternate` with the premise `ftzInputs = false` dropped and that term
  added (it is `0` without input flush, `FDPA.sum_flushErr_of_ftz`).
-/

@[expose] public section

namespace GPUCore.Num

open FloatLib.Floats.Formats.BinaryInterchange
open GPUCore.Registry (ptx)

/-! ## Rows -/

/-- An FDPA row with `F` fractional bits, `L` products per block and the reference rule `r`,
truncating in its alignment and in its output rounding into binary32, the addend in its one
block, and no interleave, group, block scale or input flush. -/
def tcRow (F L : ℕ) (r : AlignRule) : FDPA :=
  { L := L, F := F, alignRnd := .towardZero, alignRef := r, addend := .inBlock,
    interleave := none, group := none, out := .binary32, outRnd := .towardZero,
    ftzInputs := false, scale := none }

/-- The A100-class fp16/bf16 → fp32 row: 24 fractional bits, 8 products, `floorSubC (-132)
(-126)` at the operand exponents, truncation (§4.1.2-4.1.5). -/
def ampereRow : FDPA := tcRow 24 8 (.onOperands (.floorSubC (-132) (-126)))

/-- The Hopper and Blackwell fp16/bf16 → fp32 row: 25 fractional bits, 16 products,
`floorSubC (-133) (-126)` at the operand exponents, truncation (§4.1.6-4.1.8). -/
def hopperRow : FDPA := tcRow 25 16 (.onOperands (.floorSubC (-133) (-126)))

/-- The V100 fp16 → fp32 row: 23 fractional bits, 4 products, no floor, the largest operand
exponent (products "not normalized before accumulation", §4.1.1, paper.txt:420), truncation. -/
def voltaRow : FDPA := tcRow 23 4 .operand

/-- The A100-class tf19 row (WMMA m16n16k8 and mma m16n8k4, HMMA.1684): 24 fractional bits,
4 products, `floorSubC (-132) (-126)` at the operand exponents, truncation. -/
def ampereTf19Row : FDPA := tcRow 24 4 (.onOperands (.floorSubC (-132) (-126)))

/-- The Hopper and Blackwell tf19 row at HMMA.1684 (WMMA m16n16k8): 25 fractional bits,
4 products, `floorSubC (-133) (-126)` at the operand exponents, truncation (§4.1.6). -/
def hopperTf19Row4 : FDPA := tcRow 25 4 (.onOperands (.floorSubC (-133) (-126)))

/-- The Hopper and Blackwell tf19 row at HMMA.1688 (mma m16n8k8): 25 fractional bits,
8 products, `floorSubC (-133) (-126)` at the operand exponents, truncation (§4.1.6). -/
def hopperTf19Row8 : FDPA := tcRow 25 8 (.onOperands (.floorSubC (-133) (-126)))

/-- The Ada fp8 → fp32 row (mma.sync m16n8k32, QMMA.16816): 13 fractional bits, 16 products,
no floor, the largest operand exponent (reading R-FDPA-FP8SRC), truncation. -/
def adaFp8Row : FDPA := tcRow 13 16 .operand

/-- The Hopper wgmma fp8 → fp32 row (m64nNk32, QGMMA.16832): 13 fractional bits, 32 products,
no floor, the largest operand exponent (reading R-FDPA-FP8SRC), truncation. -/
def hopperQgmmaRow : FDPA := tcRow 13 32 .operand

/-- The Hopper and B200 mma.sync fp8 → fp32 row (HMMA.16816 after conversion to fp16): two
`hopperRow` blocks over alternating pairs, the addend added to the normalized sum with
round-to-nearest-even (§4.1.6-4.1.7, Fig. 5(c)). -/
def hopperFp8SyncRow : FDPA := { hopperRow with addend := .late, interleave := some .alternate }

/-- The Blackwell fp8 → fp32 row (`tcgen05.mma` `kind::f8f6f4`, UTCQMMA, on B200; mma.sync
m16n8k32, QMMA.16832, on RTX PRO 6000): 25 fractional bits, 32 products, no floor, the largest
operand exponent (reading R-FDPA-FP8SRC), truncation. -/
def blackwellFp8Row : FDPA := tcRow 25 32 .operand

/-- The fp8 → fp16 version of an fp8 row: the same parameters, into binary16 with
round-to-nearest-even. -/
def toF16 (p : FDPA) : FDPA := { p with out := .binary16, outRnd := .nearest }

/-! ## Keys -/

/-- A PTX 9.5 operation key for the operation `op` with shape and types `kind` on `target`, with
the SASS opcode `sass` (with its shape suffix), no SKU, no tool and the default mode (no `.ftz`,
no `.satfinite`, no mode register). -/
def ptxKey (op kind target : String) (sass : Option String) : OpKey :=
  { isa := "ptx-9.5", op := op, kind := kind, target := target, sass := sass, sku := none,
    mode := { ftz := false, satfinite := false, registers := [] }, tool := none }

/-- WMMA, fp16 inputs and an fp32 accumulator, on sm_80 (HMMA.1688). -/
def wmmaF16Sm80 : OpKey := ptxKey "wmma.mma" "f32.f16.f16.f32" "sm_80" (some "HMMA.1688")
/-- WMMA, bf16 inputs and an fp32 accumulator, on sm_80 (HMMA.1688). -/
def wmmaBf16Sm80 : OpKey := ptxKey "wmma.mma" "f32.bf16.bf16.f32" "sm_80" (some "HMMA.1688")
/-- WMMA, fp16 inputs and an fp32 accumulator, on sm_86 (HMMA.1688). -/
def wmmaF16Sm86 : OpKey := ptxKey "wmma.mma" "f32.f16.f16.f32" "sm_86" (some "HMMA.1688")
/-- WMMA, bf16 inputs and an fp32 accumulator, on sm_86 (HMMA.1688). -/
def wmmaBf16Sm86 : OpKey := ptxKey "wmma.mma" "f32.bf16.bf16.f32" "sm_86" (some "HMMA.1688")
/-- WMMA, fp16 inputs and an fp32 accumulator, on sm_89 (HMMA.1688). -/
def wmmaF16Sm89 : OpKey := ptxKey "wmma.mma" "f32.f16.f16.f32" "sm_89" (some "HMMA.1688")
/-- WMMA, bf16 inputs and an fp32 accumulator, on sm_89 (HMMA.1688). -/
def wmmaBf16Sm89 : OpKey := ptxKey "wmma.mma" "f32.bf16.bf16.f32" "sm_89" (some "HMMA.1688")
/-- WMMA, fp16 inputs and an fp32 accumulator, on sm_90 (HMMA.16816). -/
def wmmaF16Sm90 : OpKey := ptxKey "wmma.mma" "f32.f16.f16.f32" "sm_90" (some "HMMA.16816")
/-- WMMA, bf16 inputs and an fp32 accumulator, on sm_90 (HMMA.16816). -/
def wmmaBf16Sm90 : OpKey := ptxKey "wmma.mma" "f32.bf16.bf16.f32" "sm_90" (some "HMMA.16816")
/-- WMMA, fp16 inputs and an fp32 accumulator, on sm_100 (HMMA.16816). -/
def wmmaF16Sm100 : OpKey := ptxKey "wmma.mma" "f32.f16.f16.f32" "sm_100" (some "HMMA.16816")
/-- WMMA, bf16 inputs and an fp32 accumulator, on sm_100 (HMMA.16816). -/
def wmmaBf16Sm100 : OpKey := ptxKey "wmma.mma" "f32.bf16.bf16.f32" "sm_100" (some "HMMA.16816")
/-- WMMA, fp16 inputs and an fp32 accumulator, on sm_120 (HMMA.16816). -/
def wmmaF16Sm120 : OpKey := ptxKey "wmma.mma" "f32.f16.f16.f32" "sm_120" (some "HMMA.16816")
/-- WMMA, bf16 inputs and an fp32 accumulator, on sm_120 (HMMA.16816). -/
def wmmaBf16Sm120 : OpKey := ptxKey "wmma.mma" "f32.bf16.bf16.f32" "sm_120" (some "HMMA.16816")
/-- `tcgen05.mma` `kind::f16` with fp16 inputs and an fp32 accumulator, on sm_100a (UTCHMMA). -/
def tc05F16 : OpKey := ptxKey "tcgen05.mma" "kind::f16.f32.f16.f16" "sm_100a" none
/-- `tcgen05.mma` `kind::f16` with bf16 inputs and an fp32 accumulator, on sm_100a (UTCHMMA). -/
def tc05Bf16 : OpKey := ptxKey "tcgen05.mma" "kind::f16.f32.bf16.bf16" "sm_100a" none
/-- WMMA, fp16 inputs and an fp32 accumulator, on sm_70 (HMMA.844). -/
def wmmaF16Sm70 : OpKey := ptxKey "wmma.mma" "f32.f16.f16.f32" "sm_70" (some "HMMA.844")
/-- WMMA m16n16k8, tf32 inputs, on sm_80 (HMMA.1684). -/
def wmmaTf32Sm80 : OpKey :=
  ptxKey "wmma.mma" "m16n16k8.f32.tf32.tf32.f32" "sm_80" (some "HMMA.1684")
/-- mma m16n8k4, tf32 inputs, on sm_80 (HMMA.1684). -/
def mmaTf32k4Sm80 : OpKey :=
  ptxKey "mma.sync" "m16n8k4.f32.tf32.tf32.f32" "sm_80" (some "HMMA.1684")
/-- WMMA m16n16k8, tf32 inputs, on sm_86 (HMMA.1684). -/
def wmmaTf32Sm86 : OpKey :=
  ptxKey "wmma.mma" "m16n16k8.f32.tf32.tf32.f32" "sm_86" (some "HMMA.1684")
/-- mma m16n8k4, tf32 inputs, on sm_86 (HMMA.1684). -/
def mmaTf32k4Sm86 : OpKey :=
  ptxKey "mma.sync" "m16n8k4.f32.tf32.tf32.f32" "sm_86" (some "HMMA.1684")
/-- WMMA m16n16k8, tf32 inputs, on sm_89 (HMMA.1684). -/
def wmmaTf32Sm89 : OpKey :=
  ptxKey "wmma.mma" "m16n16k8.f32.tf32.tf32.f32" "sm_89" (some "HMMA.1684")
/-- mma m16n8k4, tf32 inputs, on sm_89 (HMMA.1684). -/
def mmaTf32k4Sm89 : OpKey :=
  ptxKey "mma.sync" "m16n8k4.f32.tf32.tf32.f32" "sm_89" (some "HMMA.1684")
/-- WMMA m16n16k8, tf32 inputs, on sm_90 (HMMA.1684). -/
def wmmaTf32Sm90 : OpKey :=
  ptxKey "wmma.mma" "m16n16k8.f32.tf32.tf32.f32" "sm_90" (some "HMMA.1684")
/-- mma m16n8k8, tf32 inputs, on sm_90 (HMMA.1688). -/
def mmaTf32k8Sm90 : OpKey :=
  ptxKey "mma.sync" "m16n8k8.f32.tf32.tf32.f32" "sm_90" (some "HMMA.1688")
/-- WMMA m16n16k8, tf32 inputs, on sm_100 (HMMA.1684). -/
def wmmaTf32Sm100 : OpKey :=
  ptxKey "wmma.mma" "m16n16k8.f32.tf32.tf32.f32" "sm_100" (some "HMMA.1684")
/-- mma m16n8k8, tf32 inputs, on sm_100 (HMMA.1688). -/
def mmaTf32k8Sm100 : OpKey :=
  ptxKey "mma.sync" "m16n8k8.f32.tf32.tf32.f32" "sm_100" (some "HMMA.1688")
/-- WMMA m16n16k8, tf32 inputs, on sm_120 (HMMA.1684). -/
def wmmaTf32Sm120 : OpKey :=
  ptxKey "wmma.mma" "m16n16k8.f32.tf32.tf32.f32" "sm_120" (some "HMMA.1684")
/-- mma m16n8k8, tf32 inputs, on sm_120 (HMMA.1688). -/
def mmaTf32k8Sm120 : OpKey :=
  ptxKey "mma.sync" "m16n8k8.f32.tf32.tf32.f32" "sm_120" (some "HMMA.1688")
/-- mma.sync m16n8k32, e4m3 inputs, fp32 accumulator, on sm_89 (QMMA.16816). -/
def mmaE4m3Sm89 : OpKey :=
  ptxKey "mma.sync" "m16n8k32.f32.e4m3.e4m3.f32" "sm_89" (some "QMMA.16816")
/-- mma.sync m16n8k32, e4m3 inputs, fp16 accumulator, on sm_89 (QMMA.16816). -/
def mmaE4m3F16Sm89 : OpKey :=
  ptxKey "mma.sync" "m16n8k32.f16.e4m3.e4m3.f16" "sm_89" (some "QMMA.16816")
/-- wgmma m64nNk32, e4m3 inputs, fp32 accumulator, on sm_90a (QGMMA.16832). -/
def wgmmaE4m3Sm90a : OpKey :=
  ptxKey "wgmma.mma_async" "m64nNk32.f32.e4m3.e4m3" "sm_90a" (some "QGMMA.16832")
/-- wgmma m64nNk32, e4m3 inputs, fp16 accumulator, on sm_90a (QGMMA.16832). -/
def wgmmaE4m3F16Sm90a : OpKey :=
  ptxKey "wgmma.mma_async" "m64nNk32.f16.e4m3.e4m3" "sm_90a" (some "QGMMA.16832")
/-- mma.sync m16n8k32, e4m3 inputs, fp32 accumulator, on sm_90 (HMMA.16816). -/
def mmaE4m3Sm90 : OpKey :=
  ptxKey "mma.sync" "m16n8k32.f32.e4m3.e4m3.f32" "sm_90" (some "HMMA.16816")
/-- mma.sync m16n8k32, e4m3 inputs, fp32 accumulator, on sm_100 (HMMA.16816). -/
def mmaE4m3Sm100 : OpKey :=
  ptxKey "mma.sync" "m16n8k32.f32.e4m3.e4m3.f32" "sm_100" (some "HMMA.16816")
/-- `tcgen05.mma` `kind::f8f6f4`, e4m3 inputs, fp32 accumulator, on sm_100a (UTCQMMA). -/
def tc05E4m3 : OpKey := ptxKey "tcgen05.mma" "kind::f8f6f4.f32.e4m3.e4m3" "sm_100a" none
/-- `tcgen05.mma` `kind::f8f6f4`, e4m3 inputs, fp16 accumulator, on sm_100a (UTCQMMA). -/
def tc05E4m3F16 : OpKey := ptxKey "tcgen05.mma" "kind::f8f6f4.f16.e4m3.e4m3" "sm_100a" none
/-- mma.sync m16n8k32, e4m3 inputs, fp32 accumulator, on sm_120 (QMMA.16832). -/
def mmaE4m3Sm120 : OpKey :=
  ptxKey "mma.sync" "m16n8k32.f32.e4m3.e4m3.f32" "sm_120" (some "QMMA.16832")
/-- mma.sync m16n8k32, e4m3 inputs, fp16 accumulator, on sm_120 (QMMA.16832). -/
def mmaE4m3F16Sm120 : OpKey :=
  ptxKey "mma.sync" "m16n8k32.f16.e4m3.e4m3.f16" "sm_120" (some "QMMA.16832")

/-! ## Entries and clauses -/

/-- A row measured by Khattak and Mikaitis: the entry `id`, of kind `"num"`, measured, active and
equal to its source, on the devices `device` of target `arch`, built with the CUDA toolkit
`toolkit` and the compiler `compiler` of the paper's §4.2 (CUDA 12.9 for Ada and 12.8 for every
other GPU; GCC 14.2.0 for Ada, 13.1.0 for B200 and 11.5.0 for the others), with the paper, tables
and sections `source`. The paper's text on this box does not give the UUID, driver or data hash
of the experiment, or its measurement date; those fields say so. -/
def kmEntry (id device arch toolkit compiler source : String) : Entry :=
  { id := id, kind := "num", status := .active, dir := "equal",
    ev := .measured
      { device := device, uuid := "not on this box", arch := arch,
        toolkit := toolkit, driver := "not on this box",
        compiler := compiler,
        date := "2026-06-11 (arXiv 2512.07004v4; the measurement date is not on this box)",
        sampling := "models validated on 10^7 random vectors", source := source,
        dataHash := "not on this box" } }

/-- The entry of `AmpereSm80`. -/
def kmAmpereSm80 : Entry := kmEntry "KM-AMPERE-SM80" "A100, A30" "sm_80" "CUDA 12.8" "GCC 11.5.0"
  "Khattak and Mikaitis, Accurate Models of NVIDIA Tensor Cores, arXiv 2512.07004v4: Table 1, Tables 3-4, §4.1.2-4.1.3"
/-- The entry of `AmpereSm86`. -/
def kmAmpereSm86 : Entry := kmEntry "KM-AMPERE-SM86" "A2" "sm_86" "CUDA 12.8" "GCC 11.5.0"
  "Khattak and Mikaitis, Accurate Models of NVIDIA Tensor Cores, arXiv 2512.07004v4: Table 1 (A2 Ampere 86), Tables 3-4, §4.1.3"
/-- The entry of `AmpereSm89`. -/
def kmAmpereSm89 : Entry := kmEntry "KM-AMPERE-SM89" "L40S, RTX 1000" "sm_89" "CUDA 12.9" "GCC 14.2.0"
  "Khattak and Mikaitis, Accurate Models of NVIDIA Tensor Cores, arXiv 2512.07004v4: Table 1, Tables 3-4, §4.1.4-4.1.5"
/-- The entry of `HopperSm90`. -/
def kmHopperSm90 : Entry := kmEntry "KM-HOPPER-SM90" "H100, H200" "sm_90" "CUDA 12.8" "GCC 11.5.0"
  "Khattak and Mikaitis, Accurate Models of NVIDIA Tensor Cores, arXiv 2512.07004v4: Table 1, Tables 3-4, §4.1.6"
/-- The entry of `HopperSm100`. -/
def kmHopperSm100 : Entry := kmEntry "KM-HOPPER-SM100" "B200" "sm_100" "CUDA 12.8" "GCC 13.1.0"
  "Khattak and Mikaitis, Accurate Models of NVIDIA Tensor Cores, arXiv 2512.07004v4: Table 1, Tables 3-4, §4.1.7"
/-- The entry of `HopperSm120`. -/
def kmHopperSm120 : Entry := kmEntry "KM-HOPPER-SM120" "RTX PRO 6000" "sm_120" "CUDA 12.8" "GCC 11.5.0"
  "Khattak and Mikaitis, Accurate Models of NVIDIA Tensor Cores, arXiv 2512.07004v4: Table 1, Tables 3-4, §4.1.8"
/-- The entry of `B200Tcgen05`. -/
def kmB200Tcgen05 : Entry := kmEntry "KM-B200-TCGEN05-F16" "B200" "sm_100a" "CUDA 12.8" "GCC 13.1.0"
  "Khattak and Mikaitis, Accurate Models of NVIDIA Tensor Cores, arXiv 2512.07004v4: Table 1, Tables 3-4, §4.1.7"
/-- The entry of `VoltaSm70`. -/
def kmVoltaSm70 : Entry := kmEntry "KM-VOLTA-SM70" "V100" "sm_70" "CUDA 12.8" "GCC 11.5.0"
  "Khattak and Mikaitis, Accurate Models of NVIDIA Tensor Cores, arXiv 2512.07004v4: Table 1, Tables 3-4, §4.1.1"
/-- The entry of `AmpereTf19Sm80`. -/
def kmAmpereTf19Sm80 : Entry := kmEntry "KM-AMPERE-TF19-SM80" "A100, A30" "sm_80" "CUDA 12.8" "GCC 11.5.0"
  "Khattak and Mikaitis, Accurate Models of NVIDIA Tensor Cores, arXiv 2512.07004v4: Table 1, Tables 3-4, §4.1.2-4.1.3"
/-- The entry of `AmpereTf19Sm86`. -/
def kmAmpereTf19Sm86 : Entry := kmEntry "KM-AMPERE-TF19-SM86" "A2" "sm_86" "CUDA 12.8" "GCC 11.5.0"
  "Khattak and Mikaitis, Accurate Models of NVIDIA Tensor Cores, arXiv 2512.07004v4: Table 1 (A2 Ampere 86), Tables 3-4, §4.1.3"
/-- The entry of `AmpereTf19Sm89`. -/
def kmAmpereTf19Sm89 : Entry := kmEntry "KM-AMPERE-TF19-SM89" "L40S, RTX 1000" "sm_89" "CUDA 12.9" "GCC 14.2.0"
  "Khattak and Mikaitis, Accurate Models of NVIDIA Tensor Cores, arXiv 2512.07004v4: Table 1, Tables 3-4, §4.1.4-4.1.5"
/-- The entry of `HopperTf19Sm90`. -/
def kmHopperTf19Sm90 : Entry := kmEntry "KM-HOPPER-TF19-SM90" "H100, H200" "sm_90" "CUDA 12.8" "GCC 11.5.0"
  "Khattak and Mikaitis, Accurate Models of NVIDIA Tensor Cores, arXiv 2512.07004v4: Table 1, Tables 3-4, §4.1.6"
/-- The entry of `HopperTf19Sm100`. -/
def kmHopperTf19Sm100 : Entry := kmEntry "KM-HOPPER-TF19-SM100" "B200" "sm_100" "CUDA 12.8" "GCC 13.1.0"
  "Khattak and Mikaitis, Accurate Models of NVIDIA Tensor Cores, arXiv 2512.07004v4: Table 1, Tables 3-4, §4.1.6-4.1.7"
/-- The entry of `HopperTf19Sm120`. -/
def kmHopperTf19Sm120 : Entry := kmEntry "KM-HOPPER-TF19-SM120" "RTX PRO 6000" "sm_120" "CUDA 12.8" "GCC 11.5.0"
  "Khattak and Mikaitis, Accurate Models of NVIDIA Tensor Cores, arXiv 2512.07004v4: Table 1, Tables 3-4, §4.1.6, §4.1.8"
/-- The entry of `AdaFp8`. -/
def kmAdaFp8 : Entry := kmEntry "KM-ADA-FP8" "L40S, RTX 1000" "sm_89" "CUDA 12.9" "GCC 14.2.0"
  "Khattak and Mikaitis, Accurate Models of NVIDIA Tensor Cores, arXiv 2512.07004v4: Table 1, Tables 3-4, §4.1.4-4.1.5"
/-- The entry of `HopperQgmma`. -/
def kmHopperQgmma : Entry := kmEntry "KM-HOPPER-QGMMA" "H100, H200" "sm_90a" "CUDA 12.8" "GCC 11.5.0"
  "Khattak and Mikaitis, Accurate Models of NVIDIA Tensor Cores, arXiv 2512.07004v4: Table 1, Tables 3-4, §4.1.6"
/-- The entry of `HopperFp8Sync`. -/
def kmHopperFp8Sync : Entry := kmEntry "KM-HOPPER-FP8-SYNC-SM90" "H100, H200" "sm_90" "CUDA 12.8" "GCC 11.5.0"
  "Khattak and Mikaitis, Accurate Models of NVIDIA Tensor Cores, arXiv 2512.07004v4: Table 1, Tables 3-4, §4.1.6-4.1.7, Fig. 5(c)"
/-- The entry of `B200Fp8Sync`. -/
def kmB200Fp8Sync : Entry := kmEntry "KM-HOPPER-FP8-SYNC-SM100" "B200" "sm_100" "CUDA 12.8" "GCC 13.1.0"
  "Khattak and Mikaitis, Accurate Models of NVIDIA Tensor Cores, arXiv 2512.07004v4: Table 1, Tables 3-4, §4.1.7, Fig. 5(c)"
/-- The entry of `B200Tcgen05Fp8`. -/
def kmB200Tcgen05Fp8 : Entry := kmEntry "KM-B200-TCGEN05-FP8" "B200" "sm_100a" "CUDA 12.8" "GCC 13.1.0"
  "Khattak and Mikaitis, Accurate Models of NVIDIA Tensor Cores, arXiv 2512.07004v4: Table 1, Tables 3-4, §4.1.7"
/-- The entry of `RtxProFp8`. -/
def kmRtxProFp8 : Entry := kmEntry "KM-RTXPRO-FP8" "RTX PRO 6000" "sm_120" "CUDA 12.8" "GCC 11.5.0"
  "Khattak and Mikaitis, Accurate Models of NVIDIA Tensor Cores, arXiv 2512.07004v4: Table 1, Tables 3-4, §4.1.8"

/-- **A100 and A30 (sm_80)**: WMMA with fp16 or bf16 inputs into fp32 is `ampereRow`. -/
@[clause kmAmpereSm80]
def AmpereSm80 (N : NumRules) : Prop :=
  N wmmaF16Sm80 = ⟨.binary32, .fdpa ampereRow⟩ ∧ N wmmaBf16Sm80 = ⟨.binary32, .fdpa ampereRow⟩

/-- **A2 (sm_86)**: WMMA with fp16 or bf16 inputs into fp32 is `ampereRow`. -/
@[clause kmAmpereSm86]
def AmpereSm86 (N : NumRules) : Prop :=
  N wmmaF16Sm86 = ⟨.binary32, .fdpa ampereRow⟩ ∧ N wmmaBf16Sm86 = ⟨.binary32, .fdpa ampereRow⟩

/-- **L40S and RTX 1000 (sm_89)**: WMMA with fp16 or bf16 inputs into fp32 is `ampereRow`. -/
@[clause kmAmpereSm89]
def AmpereSm89 (N : NumRules) : Prop :=
  N wmmaF16Sm89 = ⟨.binary32, .fdpa ampereRow⟩ ∧ N wmmaBf16Sm89 = ⟨.binary32, .fdpa ampereRow⟩

/-- **H100 and H200 (sm_90)**: WMMA with fp16 or bf16 inputs into fp32 is `hopperRow`. -/
@[clause kmHopperSm90]
def HopperSm90 (N : NumRules) : Prop :=
  N wmmaF16Sm90 = ⟨.binary32, .fdpa hopperRow⟩ ∧ N wmmaBf16Sm90 = ⟨.binary32, .fdpa hopperRow⟩

/-- **B200 (sm_100)**: WMMA with fp16 or bf16 inputs into fp32 is `hopperRow`. -/
@[clause kmHopperSm100]
def HopperSm100 (N : NumRules) : Prop :=
  N wmmaF16Sm100 = ⟨.binary32, .fdpa hopperRow⟩ ∧ N wmmaBf16Sm100 = ⟨.binary32, .fdpa hopperRow⟩

/-- **RTX PRO 6000 (sm_120)**: WMMA with fp16 or bf16 inputs into fp32 is `hopperRow`. -/
@[clause kmHopperSm120]
def HopperSm120 (N : NumRules) : Prop :=
  N wmmaF16Sm120 = ⟨.binary32, .fdpa hopperRow⟩ ∧ N wmmaBf16Sm120 = ⟨.binary32, .fdpa hopperRow⟩

/-- **B200 (sm_100a)**: `tcgen05.mma` `kind::f16` with fp16 or bf16 inputs into fp32 is
`hopperRow`. -/
@[clause kmB200Tcgen05]
def B200Tcgen05 (N : NumRules) : Prop :=
  N tc05F16 = ⟨.binary32, .fdpa hopperRow⟩ ∧ N tc05Bf16 = ⟨.binary32, .fdpa hopperRow⟩

/-- **V100 (sm_70)**: WMMA with fp16 inputs into fp32 is `voltaRow`. -/
@[clause kmVoltaSm70]
def VoltaSm70 (N : NumRules) : Prop := N wmmaF16Sm70 = ⟨.binary32, .fdpa voltaRow⟩

/-- **A100 and A30 (sm_80), tf19**: WMMA m16n16k8 and mma m16n8k4 are `ampereTf19Row`. -/
@[clause kmAmpereTf19Sm80]
def AmpereTf19Sm80 (N : NumRules) : Prop :=
  N wmmaTf32Sm80 = ⟨.binary32, .fdpa ampereTf19Row⟩ ∧
    N mmaTf32k4Sm80 = ⟨.binary32, .fdpa ampereTf19Row⟩

/-- **A2 (sm_86), tf19**: WMMA m16n16k8 and mma m16n8k4 are `ampereTf19Row`. -/
@[clause kmAmpereTf19Sm86]
def AmpereTf19Sm86 (N : NumRules) : Prop :=
  N wmmaTf32Sm86 = ⟨.binary32, .fdpa ampereTf19Row⟩ ∧
    N mmaTf32k4Sm86 = ⟨.binary32, .fdpa ampereTf19Row⟩

/-- **L40S and RTX 1000 (sm_89), tf19**: WMMA m16n16k8 and mma m16n8k4 are `ampereTf19Row`. -/
@[clause kmAmpereTf19Sm89]
def AmpereTf19Sm89 (N : NumRules) : Prop :=
  N wmmaTf32Sm89 = ⟨.binary32, .fdpa ampereTf19Row⟩ ∧
    N mmaTf32k4Sm89 = ⟨.binary32, .fdpa ampereTf19Row⟩

/-- **H100 and H200 (sm_90), tf19**: WMMA m16n16k8 is `hopperTf19Row4` and mma m16n8k8 is
`hopperTf19Row8`. -/
@[clause kmHopperTf19Sm90]
def HopperTf19Sm90 (N : NumRules) : Prop :=
  N wmmaTf32Sm90 = ⟨.binary32, .fdpa hopperTf19Row4⟩ ∧
    N mmaTf32k8Sm90 = ⟨.binary32, .fdpa hopperTf19Row8⟩

/-- **B200 (sm_100), tf19**: WMMA m16n16k8 is `hopperTf19Row4` and mma m16n8k8 is
`hopperTf19Row8`. -/
@[clause kmHopperTf19Sm100]
def HopperTf19Sm100 (N : NumRules) : Prop :=
  N wmmaTf32Sm100 = ⟨.binary32, .fdpa hopperTf19Row4⟩ ∧
    N mmaTf32k8Sm100 = ⟨.binary32, .fdpa hopperTf19Row8⟩

/-- **RTX PRO 6000 (sm_120), tf19**: WMMA m16n16k8 is `hopperTf19Row4` and mma m16n8k8 is
`hopperTf19Row8`. -/
@[clause kmHopperTf19Sm120]
def HopperTf19Sm120 (N : NumRules) : Prop :=
  N wmmaTf32Sm120 = ⟨.binary32, .fdpa hopperTf19Row4⟩ ∧
    N mmaTf32k8Sm120 = ⟨.binary32, .fdpa hopperTf19Row8⟩

/-- **L40S and RTX 1000 (sm_89), fp8**: mma.sync m16n8k32 with e4m3 inputs is `adaFp8Row` into
fp32 and `toF16 adaFp8Row` into fp16. -/
@[clause kmAdaFp8]
def AdaFp8 (N : NumRules) : Prop :=
  N mmaE4m3Sm89 = ⟨.binary32, .fdpa adaFp8Row⟩ ∧
    N mmaE4m3F16Sm89 = ⟨.binary16, .fdpa (toF16 adaFp8Row)⟩

/-- **H100 and H200 (sm_90a), fp8**: wgmma m64nNk32 with e4m3 inputs is `hopperQgmmaRow` into
fp32 and `toF16 hopperQgmmaRow` into fp16. -/
@[clause kmHopperQgmma]
def HopperQgmma (N : NumRules) : Prop :=
  N wgmmaE4m3Sm90a = ⟨.binary32, .fdpa hopperQgmmaRow⟩ ∧
    N wgmmaE4m3F16Sm90a = ⟨.binary16, .fdpa (toF16 hopperQgmmaRow)⟩

/-- **H100 and H200 (sm_90), fp8**: mma.sync m16n8k32 with e4m3 inputs into fp32 is
`hopperFp8SyncRow`. -/
@[clause kmHopperFp8Sync]
def HopperFp8Sync (N : NumRules) : Prop := N mmaE4m3Sm90 = ⟨.binary32, .fdpa hopperFp8SyncRow⟩

/-- **B200 (sm_100), fp8**: mma.sync m16n8k32 with e4m3 inputs into fp32 is `hopperFp8SyncRow`. -/
@[clause kmB200Fp8Sync]
def B200Fp8Sync (N : NumRules) : Prop := N mmaE4m3Sm100 = ⟨.binary32, .fdpa hopperFp8SyncRow⟩

/-- **B200 (sm_100a), fp8**: `tcgen05.mma` `kind::f8f6f4` with e4m3 inputs is `blackwellFp8Row`
into fp32 and `toF16 blackwellFp8Row` into fp16. -/
@[clause kmB200Tcgen05Fp8]
def B200Tcgen05Fp8 (N : NumRules) : Prop :=
  N tc05E4m3 = ⟨.binary32, .fdpa blackwellFp8Row⟩ ∧
    N tc05E4m3F16 = ⟨.binary16, .fdpa (toF16 blackwellFp8Row)⟩

/-- **RTX PRO 6000 (sm_120), fp8**: mma.sync m16n8k32 with e4m3 inputs is `blackwellFp8Row` into
fp32 and `toF16 blackwellFp8Row` into fp16. -/
@[clause kmRtxProFp8]
def RtxProFp8 (N : NumRules) : Prop :=
  N mmaE4m3Sm120 = ⟨.binary32, .fdpa blackwellFp8Row⟩ ∧
    N mmaE4m3F16Sm120 = ⟨.binary16, .fdpa (toF16 blackwellFp8Row)⟩

/-- The rule PTX 9.5 states for `tcgen05.mma`: none. §9.7.18.10.10.1 says nothing of the
precision, order, rounding or subnormal handling of its accumulation, so the stated rule is
`unspecified`, and its bounds hold only through the measured rows (`B200Tcgen05`,
`B200Tcgen05Fp8`). -/
def tcgen05Stated : NumRule .binary32 := .unspecified

/-! ## Envelopes -/

/-- **`mmaEnvelope K`** (reading R-MMA-ENV): the FDPAs with at least 23 fractional bits and at
most `K` products per block, alignment floors at most −126 at the addends' value or operand
exponents (either source), no block scale, no input flush, no group and a binary32
output; any alignment and output rounding, either addend timing, with or without
interleave. -/
def mmaEnvelope (K : ℕ) : Set FDPA :=
  {p | 23 ≤ p.F ∧ p.L ≤ K ∧ (∀ e ∈ p.alignRef.cap, e ≤ -126) ∧
    p.scale = none ∧ p.ftzInputs = false ∧ p.group = none ∧ p.out = .binary32}

/-- **`fp8Envelope`** (reading R-FP8-ENV): `mmaEnvelope 32`'s restrictions with `11 ≤ F ≤ 22`
in place of `F ≥ 23`. -/
def fp8Envelope : Set FDPA :=
  {p | 11 ≤ p.F ∧ p.F ≤ 22 ∧ p.L ≤ 32 ∧ (∀ e ∈ p.alignRef.cap, e ≤ -126) ∧
    p.scale = none ∧ p.ftzInputs = false ∧ p.group = none ∧ p.out = .binary32}

/-- The entry of `MmaEnv`: reading R-MMA-ENV of PTX 9.5's "at least single precision" for wmma
(§9.7.16.4.5) and mma (§9.7.16.5.14). -/
def r_mma_env : Entry :=
  { id := "R-MMA-ENV", kind := "num",
    ev := .reading
      [⟨ptx, "9.7.16.4.5", "When .ctype or .dtype is .f32, accumulation of the intermediate values is performed with at least single precision."⟩,
       ⟨ptx, "9.7.16.4.5", "Accumulation of the intermediate values is performed with at least single precision. The accumulation order, rounding and handling of subnormal inputs is unspecified."⟩,
       ⟨ptx, "9.7.16.5.14", "When .ctype or .dtype is .f32, accumulation of the intermediate values is performed with at least single precision."⟩,
       ⟨ptx, "9.7.16.5.14", "Accumulation of the intermediate values is performed with at least single precision. The accumulation order, rounding, and handling of subnormal inputs are unspecified."⟩]
      "mmaEnvelope K (GPUCore/Num/Rows.lean): at an f32-accumulator wmma or mma key whose shape has k = K, the rule is an FDPA with F at least 23 and L at most K, alignment floors at most -126 at value or operand exponents, any alignment and output rounding, either addend timing, with or without interleave, unscaled, with no input flush or group, into binary32; not used for Ada mma.sync FP8, whose measured F = 13 contradicts the text",
    status := .active, dir := "reading" }

/-- The entry of `Fp8Env`: reading R-FP8-ENV of PTX 9.5's wgmma FP8 Note (§9.7.17.5.2). -/
def r_fp8_env : Entry :=
  { id := "R-FP8-ENV", kind := "num",
    ev := .reading
      [⟨ptx, "9.7.17.5.2", "For .atype and .btype as .e4m3 or .e5m2 with .dtype as .f32, current implementation does accumulation at higher than half precision but lower than single precision."⟩]
      "fp8Envelope (GPUCore/Num/Rows.lean): at the wgmma m64nNk32 e4m3 key with an f32 accumulator, the rule is an FDPA with F from 11 to 22 and L at most 32, alignment floors at most -126 at value or operand exponents, any alignment and output rounding, either addend timing, with or without interleave, unscaled, with no input flush or group, into binary32",
    status := .active, dir := "reading" }

/-- The keys of `MmaEnv`, each with the `k` of its shape: the f32-accumulator keys of the
measured fp16, bf16 and tf19 rows, and of the Hopper and B200 mma.sync FP8 row. -/
def mmaEnvKeys : List (OpKey × ℕ) :=
  [(wmmaF16Sm70, 16), (wmmaF16Sm80, 16), (wmmaBf16Sm80, 16), (wmmaF16Sm86, 16),
    (wmmaBf16Sm86, 16), (wmmaF16Sm89, 16), (wmmaBf16Sm89, 16), (wmmaF16Sm90, 16),
    (wmmaBf16Sm90, 16), (wmmaF16Sm100, 16), (wmmaBf16Sm100, 16), (wmmaF16Sm120, 16),
    (wmmaBf16Sm120, 16), (wmmaTf32Sm80, 8), (mmaTf32k4Sm80, 4), (wmmaTf32Sm86, 8),
    (mmaTf32k4Sm86, 4), (wmmaTf32Sm89, 8), (mmaTf32k4Sm89, 4), (wmmaTf32Sm90, 8),
    (mmaTf32k8Sm90, 8), (wmmaTf32Sm100, 8), (mmaTf32k8Sm100, 8), (wmmaTf32Sm120, 8),
    (mmaTf32k8Sm120, 8), (mmaE4m3Sm90, 32), (mmaE4m3Sm100, 32)]

/-- **R-MMA-ENV**: at each key of `mmaEnvKeys` (written out, so that the clause names its keys),
with the `k` of its shape, the rule is a member of `mmaEnvelope k` into binary32. -/
@[clause r_mma_env]
def MmaEnv (N : NumRules) : Prop :=
  ∀ kK ∈ ([(wmmaF16Sm70, 16), (wmmaF16Sm80, 16), (wmmaBf16Sm80, 16), (wmmaF16Sm86, 16),
    (wmmaBf16Sm86, 16), (wmmaF16Sm89, 16), (wmmaBf16Sm89, 16), (wmmaF16Sm90, 16),
    (wmmaBf16Sm90, 16), (wmmaF16Sm100, 16), (wmmaBf16Sm100, 16), (wmmaF16Sm120, 16),
    (wmmaBf16Sm120, 16), (wmmaTf32Sm80, 8), (mmaTf32k4Sm80, 4), (wmmaTf32Sm86, 8),
    (mmaTf32k4Sm86, 4), (wmmaTf32Sm89, 8), (mmaTf32k4Sm89, 4), (wmmaTf32Sm90, 8),
    (mmaTf32k8Sm90, 8), (wmmaTf32Sm100, 8), (mmaTf32k8Sm100, 8), (wmmaTf32Sm120, 8),
    (mmaTf32k8Sm120, 8), (mmaE4m3Sm90, 32), (mmaE4m3Sm100, 32)] : List (OpKey × ℕ)),
    ∃ p ∈ mmaEnvelope kK.2, N kK.1 = ⟨.binary32, .fdpa p⟩

/-- **R-FP8-ENV**: at the wgmma m64nNk32 e4m3 key with an f32 accumulator on sm_90a, the rule is
a member of `fp8Envelope` into binary32. -/
@[clause r_fp8_env]
def Fp8Env (N : NumRules) : Prop :=
  ∃ p ∈ fp8Envelope, N wgmmaE4m3Sm90a = ⟨.binary32, .fdpa p⟩

/-- `MmaEnv` is the envelope condition at every key of `mmaEnvKeys`. -/
@[stratum E]
theorem mmaEnv_iff (N : NumRules) :
    MmaEnv N ↔ ∀ kK ∈ mmaEnvKeys, ∃ p ∈ mmaEnvelope kK.2, N kK.1 = ⟨.binary32, .fdpa p⟩ :=
  Iff.rfl

/-! ## Membership -/

/-- **Each measured fp16, bf16 and tf19 row, and the Hopper and B200 mma.sync FP8 row, is a
member of `mmaEnvelope K`** for every `K` at least its number of products. -/
theorem mem_mmaEnvelope {p : FDPA}
    (hp : p ∈ [voltaRow, ampereRow, hopperRow, ampereTf19Row, hopperTf19Row4, hopperTf19Row8,
      hopperFp8SyncRow])
    {K : ℕ} (hK : p.L ≤ K) : p ∈ mmaEnvelope K := by
  simp only [List.mem_cons, List.not_mem_nil, or_false] at hp
  rcases hp with rfl | rfl | rfl | rfl | rfl | rfl | rfl <;>
    refine ⟨by decide, hK, fun e he => ?_, rfl, rfl, rfl, rfl⟩ <;>
    simp [tcRow, voltaRow, ampereRow, hopperRow, ampereTf19Row, hopperTf19Row4, hopperTf19Row8,
      hopperFp8SyncRow, AlignRule.cap] at he <;> omega

/-- **QGMMA is a member of `fp8Envelope`**: `hopperQgmmaRow` (13 fractional bits, 32 products). -/
theorem hopperQgmmaRow_mem : hopperQgmmaRow ∈ fp8Envelope :=
  ⟨by decide, by decide, by decide,
    fun e he => by simp [hopperQgmmaRow, tcRow, AlignRule.cap] at he, rfl, rfl, rfl, rfl⟩

/-- **Ada's FP8 row is in no `mmaEnvelope K`**: its 13 fractional bits are fewer than 23, so
R-MMA-ENV is contradicted there. -/
theorem adaFp8Row_not_mem (K : ℕ) : adaFp8Row ∉ mmaEnvelope K := by
  rintro ⟨hF, -⟩
  exact absurd hF (by decide)

/-- A member of `mmaEnvelope K` at value exponents with no interleave and the addend in its
block is `FDPA.Simple`. -/
theorem mmaEnvelope.simple {K : ℕ} {p : FDPA} (hp : p ∈ mmaEnvelope K)
    (hv : p.alignRef.atOperands = false) (hi : p.interleave = none)
    (ha : p.addend = .inBlock) : p.Simple := by
  obtain ⟨-, -, hc, hs, hf, hg, -⟩ := hp
  exact ⟨hs, hf, hi, hg, ha, hc, hv⟩

/-- A member of `fp8Envelope` at value exponents with no interleave and the addend in its block
is `FDPA.Simple`. -/
theorem fp8Envelope.simple {p : FDPA} (hp : p ∈ fp8Envelope)
    (hv : p.alignRef.atOperands = false) (hi : p.interleave = none)
    (ha : p.addend = .inBlock) : p.Simple := by
  obtain ⟨-, -, -, hc, hs, hf, hg, -⟩ := hp
  exact ⟨hs, hf, hi, hg, ha, hc, hv⟩

/-- **The chain bound over `mmaEnvelope K`**: for every member, at value or operand exponents,
with no interleave and the addend in its block, every input format, every accumulator value `c`
and every list of blocks of at most `L` pairs, `FDPA.dot_error_weights`'s bound. -/
theorem mmaEnvelope.dot_error {K : ℕ} {p : FDPA} (hp : p ∈ mmaEnvelope K)
    (hi : p.interleave = none) (ha : p.addend = .inBlock) {fi : FloatFormat} (c : ℝ)
    (Bs : List (List (Model fi × Model fi))) (hL : ∀ B ∈ Bs, B.length ≤ p.L) :
    |p.chainVal c Bs - (c + (Bs.map fun B => (FDPA.exactProds B).sum).sum)| ≤
      ((1 + p.rate) ^ Bs.length - 1) *
        (|c| + 2 ^ p.out.minNormalExponent +
          (Bs.map fun B => (B.map fun q => opWeight q.1 * opWeight q.2).sum).sum +
            p.slack / p.rate) :=
  p.dot_error_weights hp.2.2.2.2.1 hi ha c Bs hL

/-- **The chain bound over `fp8Envelope`**: for every member, at value or operand exponents,
with no interleave and the addend in its block, every input format, every accumulator value `c`
and every list of blocks of at most `L` pairs, `FDPA.dot_error_weights`'s bound. -/
theorem fp8Envelope.dot_error {p : FDPA} (hp : p ∈ fp8Envelope)
    (hi : p.interleave = none) (ha : p.addend = .inBlock) {fi : FloatFormat} (c : ℝ)
    (Bs : List (List (Model fi × Model fi))) (hL : ∀ B ∈ Bs, B.length ≤ p.L) :
    |p.chainVal c Bs - (c + (Bs.map fun B => (FDPA.exactProds B).sum).sum)| ≤
      ((1 + p.rate) ^ Bs.length - 1) *
        (|c| + 2 ^ p.out.minNormalExponent +
          (Bs.map fun B => (B.map fun q => opWeight q.1 * opWeight q.2).sum).sum +
            p.slack / p.rate) :=
  p.dot_error_weights hp.2.2.2.2.2.1 hi ha c Bs hL

/-- **The late-addend bound over `mmaEnvelope K`**: for every member at value exponents with no
interleave and a late addend, every input format, every `c` and at most `L` pairs,
`FDPA.step_error_late`'s bound. -/
theorem mmaEnvelope.step_error_late {K : ℕ} {p : FDPA} (hp : p ∈ mmaEnvelope K)
    (hv : p.alignRef.atOperands = false)
    (hi : p.interleave = none) (ha : p.addend = .late) {fi : FloatFormat} (c : ℝ)
    (ps : List (Model fi × Model fi)) (hL : ps.length ≤ p.L) :
    |p.stepVal c ps - (c + (FDPA.exactProds ps).sum)|
      ≤ Model.unitRoundoffIn p.out .nearest * |c + (FDPA.exactProds ps).sum|
        + Model.underflowErrorIn p.out .nearest
        + (1 + Model.unitRoundoffIn p.out .nearest) *
          (p.uOut * |(FDPA.exactProds ps).sum| + p.ηOut
            + (1 + p.uOut) * ((p.L + 1) * 2 ^ (-(p.F : ℤ)) *
              ((FDPA.exactProds ps).map (|·|)).sum + (p.L + 1) * capTerm p.alignRef p.F)) := by
  obtain ⟨h1, h2, h3, h4, h5, h6, h7⟩ := hp
  have hp' : ({ p with addend := .inBlock } : FDPA) ∈ mmaEnvelope K :=
    ⟨h1, h2, h3, h4, h5, h6, h7⟩
  exact p.step_error_late (mmaEnvelope.simple hp' hv hi rfl) ha c ps hL

/-! ## The envelope bounds through the reading clauses -/

/-- **R-MMA-ENV's chain bound**: under `MmaEnv N`, at each key `k` of `mmaEnvKeys` with the `k`
`K` of its shape, the rule is a member `p` of `mmaEnvelope K` into binary32, and when `p` has no
interleave and the addend in its block, its chain obeys `FDPA.dot_error_weights`'s bound (at
either exponent source) at every input format, accumulator value and list of blocks of at most
`L` pairs. -/
@[stratum E]
theorem MmaEnv.dot_error {N : NumRules} (hN : MmaEnv N) {k : OpKey} {K : ℕ}
    (hk : (k, K) ∈ mmaEnvKeys) :
    ∃ p ∈ mmaEnvelope K, N k = ⟨.binary32, .fdpa p⟩ ∧
      (p.interleave = none → p.addend = .inBlock →
        ∀ {fi : FloatFormat} (c : ℝ) (Bs : List (List (Model fi × Model fi))),
          (∀ B ∈ Bs, B.length ≤ p.L) →
          |p.chainVal c Bs - (c + (Bs.map fun B => (FDPA.exactProds B).sum).sum)| ≤
            ((1 + p.rate) ^ Bs.length - 1) *
              (|c| + 2 ^ p.out.minNormalExponent +
                (Bs.map fun B => (B.map fun q => opWeight q.1 * opWeight q.2).sum).sum +
                  p.slack / p.rate)) := by
  obtain ⟨p, hp, he⟩ := (mmaEnv_iff N).1 hN (k, K) hk
  exact ⟨p, hp, he, fun hi ha {_} c Bs hL => mmaEnvelope.dot_error hp hi ha c Bs hL⟩

/-- **R-FP8-ENV's chain bound**: under `Fp8Env N`, the rule at the wgmma m64nNk32 e4m3 key on
sm_90a is a member `p` of `fp8Envelope` into binary32, and when `p` has no interleave and the
addend in its block, its chain obeys `FDPA.dot_error_weights`'s bound (at either exponent
source) at every input format, accumulator value and list of blocks of at most `L` pairs. -/
@[stratum E]
theorem Fp8Env.dot_error {N : NumRules} (hN : Fp8Env N) :
    ∃ p ∈ fp8Envelope, N wgmmaE4m3Sm90a = ⟨.binary32, .fdpa p⟩ ∧
      (p.interleave = none → p.addend = .inBlock →
        ∀ {fi : FloatFormat} (c : ℝ) (Bs : List (List (Model fi × Model fi))),
          (∀ B ∈ Bs, B.length ≤ p.L) →
          |p.chainVal c Bs - (c + (Bs.map fun B => (FDPA.exactProds B).sum).sum)| ≤
            ((1 + p.rate) ^ Bs.length - 1) *
              (|c| + 2 ^ p.out.minNormalExponent +
                (Bs.map fun B => (B.map fun q => opWeight q.1 * opWeight q.2).sum).sum +
                  p.slack / p.rate)) := by
  obtain ⟨p, hp, he⟩ := hN
  exact ⟨p, hp, he, fun hi ha {_} c Bs hL => fp8Envelope.dot_error hp hi ha c Bs hL⟩

/-- **The measured rows give R-MMA-ENV**: the clauses of the measured fp16, bf16 and tf19 rows
and of the Hopper and B200 mma.sync FP8 row give `MmaEnv`. -/
@[stratum E]
theorem mmaEnv_of_rows {N : NumRules} (h70 : VoltaSm70 N) (h80 : AmpereSm80 N)
    (h86 : AmpereSm86 N) (h89 : AmpereSm89 N) (h90 : HopperSm90 N) (h100 : HopperSm100 N)
    (h120 : HopperSm120 N) (t80 : AmpereTf19Sm80 N) (t86 : AmpereTf19Sm86 N)
    (t89 : AmpereTf19Sm89 N) (t90 : HopperTf19Sm90 N) (t100 : HopperTf19Sm100 N)
    (t120 : HopperTf19Sm120 N) (s90 : HopperFp8Sync N) (s100 : B200Fp8Sync N) : MmaEnv N := by
  refine (mmaEnv_iff N).2 fun kK hk => ?_
  simp only [mmaEnvKeys, List.mem_cons, List.not_mem_nil, or_false] at hk
  rcases hk with rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl |
    rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl
  · exact ⟨_, mem_mmaEnvelope (by simp) (by decide), h70⟩
  · exact ⟨_, mem_mmaEnvelope (by simp) (by decide), h80.1⟩
  · exact ⟨_, mem_mmaEnvelope (by simp) (by decide), h80.2⟩
  · exact ⟨_, mem_mmaEnvelope (by simp) (by decide), h86.1⟩
  · exact ⟨_, mem_mmaEnvelope (by simp) (by decide), h86.2⟩
  · exact ⟨_, mem_mmaEnvelope (by simp) (by decide), h89.1⟩
  · exact ⟨_, mem_mmaEnvelope (by simp) (by decide), h89.2⟩
  · exact ⟨_, mem_mmaEnvelope (by simp) (by decide), h90.1⟩
  · exact ⟨_, mem_mmaEnvelope (by simp) (by decide), h90.2⟩
  · exact ⟨_, mem_mmaEnvelope (by simp) (by decide), h100.1⟩
  · exact ⟨_, mem_mmaEnvelope (by simp) (by decide), h100.2⟩
  · exact ⟨_, mem_mmaEnvelope (by simp) (by decide), h120.1⟩
  · exact ⟨_, mem_mmaEnvelope (by simp) (by decide), h120.2⟩
  · exact ⟨_, mem_mmaEnvelope (by simp) (by decide), t80.1⟩
  · exact ⟨_, mem_mmaEnvelope (by simp) (by decide), t80.2⟩
  · exact ⟨_, mem_mmaEnvelope (by simp) (by decide), t86.1⟩
  · exact ⟨_, mem_mmaEnvelope (by simp) (by decide), t86.2⟩
  · exact ⟨_, mem_mmaEnvelope (by simp) (by decide), t89.1⟩
  · exact ⟨_, mem_mmaEnvelope (by simp) (by decide), t89.2⟩
  · exact ⟨_, mem_mmaEnvelope (by simp) (by decide), t90.1⟩
  · exact ⟨_, mem_mmaEnvelope (by simp) (by decide), t90.2⟩
  · exact ⟨_, mem_mmaEnvelope (by simp) (by decide), t100.1⟩
  · exact ⟨_, mem_mmaEnvelope (by simp) (by decide), t100.2⟩
  · exact ⟨_, mem_mmaEnvelope (by simp) (by decide), t120.1⟩
  · exact ⟨_, mem_mmaEnvelope (by simp) (by decide), t120.2⟩
  · exact ⟨_, mem_mmaEnvelope (by simp) (by decide), s90⟩
  · exact ⟨_, mem_mmaEnvelope (by simp) (by decide), s100⟩

/-- **The QGMMA row gives R-FP8-ENV**: `HopperQgmma N` gives `Fp8Env N`. -/
@[stratum E]
theorem fp8Env_of_row {N : NumRules} (h : HopperQgmma N) : Fp8Env N :=
  ⟨_, hopperQgmmaRow_mem, h.1⟩

/-! ## Non-monotonicity -/

/-- **A block at real products**: for every FDPA with no input flush whose reference rule reads
the addends' value exponents (`AlignRule.atOperands` false), a block's value is the output
rounding of the aligned sum of the accumulator and the exact products, for every input format,
accumulator value and list of pairs. No measured row reads value exponents. -/
theorem FDPA.blockVal_eq_prods (p : FDPA) (hf : p.ftzInputs = false)
    (hr : p.alignRef.atOperands = false) {fi : FloatFormat} (c : ℝ) (ps : List (Model fi × Model fi)) :
    p.blockVal c ps = Model.roundAt p.out (alignedSumAt p.alignRnd p.F p.alignRef
      (p.subnormalCase c (exactProds ps)) (c :: exactProds ps)) p.outRnd := by
  simp [blockVal, inVal, hf, hr, exactProds]

private theorem nlog_two : Nat.log 2 2 = 1 :=
  (Nat.log_eq_iff (by norm_num)).2 ⟨by norm_num, by norm_num⟩

private theorem nlog_three : Nat.log 2 3 = 1 :=
  (Nat.log_eq_iff (by norm_num)).2 ⟨by norm_num, by norm_num⟩

private theorem nlog_four : Nat.log 2 4 = 2 :=
  (Nat.log_eq_iff (by norm_num)).2 ⟨by norm_num, by norm_num⟩

private theorem alignAt_tz_nonneg {e : ℤ} {x : ℝ} (n : ℤ) (hx : 0 ≤ x)
    (h1 : (n : ℝ) ≤ x / 2 ^ e) (h2 : x / 2 ^ e < n + 1) :
    alignAt .towardZero e x = n * 2 ^ e := by
  have h0 : 0 ≤ x / 2 ^ e := div_nonneg hx (by positivity)
  simp only [alignAt, alignInt, h0, ↓reduceIte, Int.floor_eq_iff.2 ⟨h1, h2⟩]

private theorem alignAt_tz_neg {e : ℤ} {x : ℝ} (n : ℤ) (hx : x < 0)
    (h1 : (n : ℝ) - 1 < x / 2 ^ e) (h2 : x / 2 ^ e ≤ n) :
    alignAt .towardZero e x = n * 2 ^ e := by
  have h0 : ¬ 0 ≤ x / 2 ^ e := not_le.2 (div_neg_of_neg_of_pos hx (by positivity))
  simp only [alignAt, alignInt, h0, ↓reduceIte, Int.ceil_eq_iff.2 ⟨h1, h2⟩]

private theorem notMono_lo (b : Bool) :
    alignedSumAt .towardZero 1 .maxExp b [1, 3, 1, -2, -2] = 1 := by
  have ht : topExp [(1 : ℝ), 3, 1, -2, -2] = some 1 := by
    have hl : (([(1 : ℝ), 3, 1, -2, -2].filter (· ≠ 0)).map fun x => Int.log 2 |x|) =
        [0, 1, 0, 1, 1] := by
      simp [nlog_two, nlog_three]
    rw [topExp, hl]
    rfl
  have he : AlignRule.ref .maxExp b 1 - ((1 : ℕ) : ℤ) = 0 := by simp [AlignRule.ref]
  have a1 := alignAt_tz_nonneg (e := 0) (x := 1) 1 (by norm_num) (by norm_num) (by norm_num)
  have a3 := alignAt_tz_nonneg (e := 0) (x := 3) 3 (by norm_num) (by norm_num) (by norm_num)
  have a2 := alignAt_tz_neg (e := 0) (x := -2) (-2) (by norm_num) (by norm_num) (by norm_num)
  simp only [alignedSumAt, ht, he, List.map_cons, List.map_nil, a1, a3, a2, List.sum_cons,
    List.sum_nil]
  norm_num

private theorem notMono_hi (b : Bool) :
    alignedSumAt .towardZero 1 .maxExp b [1, 4, 1, -2, -2] = 0 := by
  have ht : topExp [(1 : ℝ), 4, 1, -2, -2] = some 2 := by
    have hl : (([(1 : ℝ), 4, 1, -2, -2].filter (· ≠ 0)).map fun x => Int.log 2 |x|) =
        [0, 2, 0, 1, 1] := by
      simp [nlog_two, nlog_four]
    rw [topExp, hl]
    rfl
  have he : AlignRule.ref .maxExp b 2 - ((1 : ℕ) : ℤ) = 1 := by simp [AlignRule.ref]
  have a1 := alignAt_tz_nonneg (e := 1) (x := 1) 0 (by norm_num) (by norm_num) (by norm_num)
  have a4 := alignAt_tz_nonneg (e := 1) (x := 4) 2 (by norm_num) (by norm_num) (by norm_num)
  have a2 := alignAt_tz_neg (e := 1) (x := -2) (-1) (by norm_num) (by norm_num) (by norm_num)
  simp only [alignedSumAt, ht, he, List.map_cons, List.map_nil, a1, a4, a2, List.sum_cons,
    List.sum_nil]
  norm_num

/-- **An FDPA block is not monotone in its products** (REDESIGN.md section 7.4's
`FDPA.not_monotone`, at real products; `FDPA.blockVal_eq_prods` gives a block's value at word
inputs in this form): some FDPA with at least four products per block, some accumulator value and
two lists of at most `L` products, the second at least the first entry by entry, where the block
value at the second is below that at the first. The witness: `tcRow 1 4 .maxExp` (1 fractional
bit, 4 products), `c = 1`, the products `3, 1, −2, −2` and `4, 1, −2, −2`, whose block values are
`1` and `0`: raising the largest product from 3 to 4 moves the reference exponent from 1 to 2 and
truncates `c` and the product 1 away. -/
theorem FDPA.not_monotone : ∃ (p : FDPA) (c : ℝ) (xs ys : List ℝ), 4 ≤ p.L ∧
    ys.length ≤ p.L ∧ List.Forall₂ (· ≤ ·) xs ys ∧
    Model.roundAt p.out (alignedSumAt p.alignRnd p.F p.alignRef (p.subnormalCase c ys) (c :: ys))
        p.outRnd <
      Model.roundAt p.out
        (alignedSumAt p.alignRnd p.F p.alignRef (p.subnormalCase c xs) (c :: xs)) p.outRnd := by
  refine ⟨tcRow 1 4 .maxExp, 1, [3, 1, -2, -2], [4, 1, -2, -2], le_rfl, by decide,
    .cons (by norm_num) (.cons le_rfl (.cons le_rfl (.cons le_rfl .nil))), ?_⟩
  simp only [tcRow, notMono_lo, notMono_hi, Model.roundAt_zero, Model.roundAt_one]
  norm_num

/-! ## The finite-word link (R-FDPA-REAL, B112) -/

/-- **A rounding in range is a finite word**: for every format `fmt`, direction `m` and real `x`
whose rounding `Model.roundAt fmt x m` is at most the largest finite value of `fmt`, FloatLib's
word `Model.roundReal fmt m x` (IEEE 754-2019 clauses 4.3 and 7.4) is finite and has the value
`Model.roundAt fmt x m`. -/
theorem roundReal_of_le (fmt : FloatFormat) (m : Model.IEEERoundingMode) {x : ℝ}
    (h : |Model.roundAt fmt x m| ≤ (Model.posMaxFinite fmt).toReal) :
    (Model.roundReal fmt m x).isFinite = true ∧
      (Model.roundReal fmt m x).toReal = Model.roundAt fmt x m := by
  by_cases hx : x = 0
  · subst hx
    exact ⟨by simp [Model.zero], by simp⟩
  · exact (Model.roundReal_roundsTo m hx).finite h

namespace FDPA

/-- The sum that `blockVal` rounds into `out`: the aligned sum of the accumulator value `c` and
the read products, at operand exponents when `alignRef.atOperands`. -/
noncomputable def blockSum (p : FDPA) {fi : FloatFormat} (c : ℝ)
    (ps : List (Model fi × Model fi)) : ℝ :=
  if p.alignRef.atOperands then
    alignedSumOfAt p.alignRnd p.F p.alignRef (p.opSubnormalCase c ps) (p.inAddends c ps)
  else alignedSumAt p.alignRnd p.F p.alignRef
    (p.subnormalCase c (ps.map fun q => p.inVal q.1 * p.inVal q.2))
    (c :: ps.map fun q => p.inVal q.1 * p.inVal q.2)

/-- For every FDPA, input format, accumulator value and pairs, `blockVal` is `blockSum` rounded
into `out` by `outRnd`. -/
theorem blockVal_eq_blockSum (p : FDPA) {fi : FloatFormat} (c : ℝ)
    (ps : List (Model fi × Model fi)) :
    p.blockVal c ps = Model.roundAt p.out (p.blockSum c ps) p.outRnd := rfl

/-- One fused block as a word of `out`: `blockSum` rounded by FloatLib's `Model.roundReal`, the
rounding of IEEE 754-2019 with the overflow results of its clause 7.4. -/
noncomputable def blockWord (p : FDPA) {fi : FloatFormat} (c : ℝ)
    (ps : List (Model fi × Model fi)) : Model p.out :=
  Model.roundReal p.out p.outRnd (p.blockSum c ps)

/-- One invocation as a word of `out` from the accumulator word `c`: `stepVal` with each of its
roundings the word of `Model.roundReal`, each block reading the value of the word before it. -/
noncomputable def stepWord (p : FDPA) {fi : FloatFormat} (c : Model p.out)
    (ps : List (Model fi × Model fi)) : Model p.out :=
  let run : ℝ → Model p.out := fun c' => match p.interleave with
    | none => p.blockWord c' ps
    | some .alternate => p.blockWord (p.blockWord c' (evenOddSplit ps).1).toReal (evenOddSplit ps).2
  match p.addend with
  | .inBlock => run c.toReal
  | .late => Model.roundReal p.out .nearest (c.toReal + (run 0).toReal)

/-- No rounding of one invocation without interleave passes the largest finite value of `out`:
the invocation's value, and under a late addend the block from zero. -/
def StepInRange (p : FDPA) {fi : FloatFormat} (c : ℝ) (ps : List (Model fi × Model fi)) : Prop :=
  |p.stepVal c ps| ≤ (Model.posMaxFinite p.out).toReal ∧
    (p.addend = .late → |p.blockVal 0 ps| ≤ (Model.posMaxFinite p.out).toReal)

/-- The invocations over the blocks `Bs` as words of `out` from the accumulator word `c`, each
accumulating onto the last. -/
noncomputable def chainWord (p : FDPA) {fi : FloatFormat} :
    Model p.out → List (List (Model fi × Model fi)) → Model p.out
  | c, [] => c
  | c, B :: Bs => p.chainWord (p.stepWord c B) Bs

/-- `StepInRange` at every invocation of the chain from the accumulator value `c` over `Bs`. -/
def ChainInRange (p : FDPA) {fi : FloatFormat} : ℝ → List (List (Model fi × Model fi)) → Prop
  | _, [] => True
  | c, B :: Bs => p.StepInRange c B ∧ p.ChainInRange (p.stepVal c B) Bs

/-- **The finite-word link of one invocation**: for every FDPA without interleave, every input
format, accumulator word `c` and pairs `ps` at which no rounding of the invocation passes the
largest finite value of `out`, the word `stepWord` is finite and has the value `stepVal` at
`c`'s value. -/
theorem stepWord_of_inRange (p : FDPA) (hi : p.interleave = none) {fi : FloatFormat}
    (c : Model p.out) (ps : List (Model fi × Model fi)) (h : p.StepInRange c.toReal ps) :
    (p.stepWord c ps).isFinite = true ∧ (p.stepWord c ps).toReal = p.stepVal c.toReal ps := by
  obtain ⟨hs, hl⟩ := h
  cases ha : p.addend with
  | inBlock =>
    have hw : p.stepWord c ps = Model.roundReal p.out p.outRnd (p.blockSum c.toReal ps) := by
      simp [stepWord, blockWord, hi, ha]
    have hv : p.stepVal c.toReal ps = Model.roundAt p.out (p.blockSum c.toReal ps) p.outRnd := by
      simp [stepVal, hi, ha, blockVal_eq_blockSum]
    rw [hv] at hs
    rw [hw, hv]
    exact roundReal_of_le p.out p.outRnd hs
  | late =>
    obtain ⟨-, hb⟩ := roundReal_of_le p.out p.outRnd (x := p.blockSum 0 ps) (hl ha)
    have hw : p.stepWord c ps = Model.roundReal p.out .nearest (c.toReal + p.blockVal 0 ps) := by
      simp only [stepWord, blockWord, hi, ha]
      rw [hb, ← blockVal_eq_blockSum]
    have hv :
        p.stepVal c.toReal ps = Model.roundAt p.out (c.toReal + p.blockVal 0 ps) .nearest := by
      simp [stepVal, hi, ha]
    rw [hv] at hs
    rw [hw, hv]
    exact roundReal_of_le p.out .nearest hs

/-- **The finite-word link of a chain from that of its invocations**: for every FDPA, every
input format, every condition `R` on an accumulator value and a block at which an invocation's
word from any accumulator word of that value is finite and has the value `stepVal`, every
condition `C` on a chain that gives `R` at its first block and `C` on the rest from that block's
`stepVal`, every finite accumulator word `c` and blocks `Bs` with `C`, the word `chainWord` is
finite and has the value `chainVal` at `c`'s value. `chainWord_of_inRange` and
`chainWord_of_inRange_alternate` are its instances. -/
theorem chainWord_of_steps (p : FDPA) {fi : FloatFormat}
    (R : ℝ → List (Model fi × Model fi) → Prop) (C : ℝ → List (List (Model fi × Model fi)) → Prop)
    (hR : ∀ (c : Model p.out) (ps : List (Model fi × Model fi)), R c.toReal ps →
      (p.stepWord c ps).isFinite = true ∧ (p.stepWord c ps).toReal = p.stepVal c.toReal ps)
    (hC : ∀ c B Bs, C c (B :: Bs) → R c B ∧ C (p.stepVal c B) Bs)
    (c : Model p.out) (hc : c.isFinite = true) (Bs : List (List (Model fi × Model fi)))
    (h : C c.toReal Bs) :
    (p.chainWord c Bs).isFinite = true ∧ (p.chainWord c Bs).toReal = p.chainVal c.toReal Bs := by
  induction Bs generalizing c with
  | nil => exact ⟨hc, rfl⟩
  | cons B Bs ih =>
    obtain ⟨h1, h2⟩ := hC _ B Bs h
    obtain ⟨hf, hv⟩ := hR c B h1
    rw [← hv] at h2
    show (p.chainWord (p.stepWord c B) Bs).isFinite = true ∧
      (p.chainWord (p.stepWord c B) Bs).toReal = p.chainVal (p.stepVal c.toReal B) Bs
    rw [← hv]
    exact ih (p.stepWord c B) hf h2

/-- **The finite-word link of a chain**: for every FDPA without interleave, every input format,
finite accumulator word `c` and blocks `Bs` at which no rounding of any invocation passes the
largest finite value of `out`, the word `chainWord` is finite and has the value `chainVal` at
`c`'s value. -/
theorem chainWord_of_inRange (p : FDPA) (hi : p.interleave = none) {fi : FloatFormat}
    (c : Model p.out) (hc : c.isFinite = true) (Bs : List (List (Model fi × Model fi)))
    (h : p.ChainInRange c.toReal Bs) :
    (p.chainWord c Bs).isFinite = true ∧ (p.chainWord c Bs).toReal = p.chainVal c.toReal Bs :=
  p.chainWord_of_steps p.StepInRange p.ChainInRange (p.stepWord_of_inRange hi) (fun _ _ _ h => h) c
    hc Bs h

/-- **The chain bound on words** (REDESIGN.md section 7.4's `dot_error` with its premises on a
finite accumulator word and on no overflow): for every `FDPA.Simple` FDPA, every input format,
every finite accumulator word `c` and every list of blocks of at most `L` pairs at which no
rounding of any invocation passes the largest finite value of `out`, the chain's word is finite
and misses `c` plus the exact dot product by `FDPA.dot_error`'s bound. -/
theorem dot_error_word (p : FDPA) (hp : p.Simple) {fi : FloatFormat} (c : Model p.out)
    (hc : c.isFinite = true) (Bs : List (List (Model fi × Model fi)))
    (hL : ∀ B ∈ Bs, B.length ≤ p.L) (hout : p.ChainInRange c.toReal Bs) :
    (p.chainWord c Bs).isFinite = true ∧
      |(p.chainWord c Bs).toReal - (c.toReal + (Bs.map fun B => (exactProds B).sum).sum)| ≤
        ((1 + p.rate) ^ Bs.length - 1) *
          (|c.toReal| + (Bs.map fun B => ((exactProds B).map (|·|)).sum).sum +
            p.slack / p.rate) := by
  obtain ⟨hf, hv⟩ := p.chainWord_of_inRange hp.2.2.1 c hc Bs hout
  refine ⟨hf, ?_⟩
  rw [hv]
  exact p.dot_error hp c.toReal Bs hL

end FDPA

/-- **The chain bound on words over `mmaEnvelope K`**: for every member, at value or operand
exponents, with no interleave and the addend in its block, every input format, every finite
accumulator word `c` and every list of blocks of at most `L` pairs at which no rounding passes
binary32's largest finite value, the chain's word is finite and obeys
`FDPA.dot_error_weights`'s bound. -/
theorem mmaEnvelope.dot_error_word {K : ℕ} {p : FDPA} (hp : p ∈ mmaEnvelope K)
    (hi : p.interleave = none) (ha : p.addend = .inBlock) {fi : FloatFormat} (c : Model p.out)
    (hc : c.isFinite = true) (Bs : List (List (Model fi × Model fi)))
    (hL : ∀ B ∈ Bs, B.length ≤ p.L) (hout : p.ChainInRange c.toReal Bs) :
    (p.chainWord c Bs).isFinite = true ∧
      |(p.chainWord c Bs).toReal - (c.toReal + (Bs.map fun B => (FDPA.exactProds B).sum).sum)| ≤
        ((1 + p.rate) ^ Bs.length - 1) *
          (|c.toReal| + 2 ^ p.out.minNormalExponent +
            (Bs.map fun B => (B.map fun q => opWeight q.1 * opWeight q.2).sum).sum +
              p.slack / p.rate) := by
  obtain ⟨hf, hv⟩ := p.chainWord_of_inRange hi c hc Bs hout
  exact ⟨hf, hv ▸ p.dot_error_weights hp.2.2.2.2.1 hi ha c.toReal Bs hL⟩

/-! ## R14's envelopes: the value-exponent members

At R14 `mmaEnvelope K` and `fp8Envelope` had the conjunct `p.alignRef ≠ .operand`, which before
`AlignRule.onOperands` was `p.alignRef.atOperands = false` (`AlignRule.atOperands_eq_false_iff`).
Since audit 94 F1 the envelopes admit either exponent source. `atValues` names R14's domain, and
each R14 envelope statement whose meaning changed holds on it word for word, with the domain
renamed (MIGRATION.md G1): the exact-product bounds `mmaEnvelope.dot_error_atValues`,
`fp8Envelope.dot_error_atValues` and `mmaEnvelope.dot_error_word_atValues`, and
`mmaEnvelope.simple_atValues`, `fp8Envelope.simple_atValues` and
`mmaEnvelope.step_error_late_atValues` without the value-exponent premise. The clause statements
`MmaEnv.dot_error_atValues` and `Fp8Env.dot_error_atValues` are not word for word: they take the
premise `hv` that the rule at the key reads value exponents, because `MmaEnv` and `Fp8Env` now
admit rules at operand exponents, as every measured row is. R14's clause
statements without `hv` are `MmaEnv.dot_error_readsValues` and `Fp8Env.dot_error_readsValues`,
under `ReadsValues` (the last section). -/

/-- A rule reads value exponents exactly when it is neither `operand` nor `onOperands`. -/
theorem AlignRule.atOperands_eq_false_iff (r : AlignRule) :
    r.atOperands = false ↔ r ≠ .operand ∧ ∀ s, r ≠ .onOperands s := by
  cases r <;> simp [AlignRule.atOperands]

/-- The members of `S` at the addends' value exponents (`AlignRule.atOperands` false): R14's
envelope domain as `atValues (mmaEnvelope K)` and `atValues fp8Envelope`. -/
def atValues (S : Set FDPA) : Set FDPA := {p | p ∈ S ∧ p.alignRef.atOperands = false}

/-- For every set of FDPAs, its value-exponent members are members of it. -/
theorem atValues_subset (S : Set FDPA) : atValues S ⊆ S := fun _ h => h.1

/-- R14's `mmaEnvelope.simple` on `atValues (mmaEnvelope K)`: a member with no interleave and
the addend in its block is `FDPA.Simple`. -/
theorem mmaEnvelope.simple_atValues {K : ℕ} {p : FDPA} (hp : p ∈ atValues (mmaEnvelope K))
    (hi : p.interleave = none) (ha : p.addend = .inBlock) : p.Simple :=
  mmaEnvelope.simple hp.1 hp.2 hi ha

/-- R14's `fp8Envelope.simple` on `atValues fp8Envelope`: a member with no interleave and the
addend in its block is `FDPA.Simple`. -/
theorem fp8Envelope.simple_atValues {p : FDPA} (hp : p ∈ atValues fp8Envelope)
    (hi : p.interleave = none) (ha : p.addend = .inBlock) : p.Simple :=
  fp8Envelope.simple hp.1 hp.2 hi ha

/-- R14's `mmaEnvelope.dot_error` on `atValues (mmaEnvelope K)`: for every member with no
interleave and the addend in its block, every input format, every accumulator value `c` and
every list of blocks of at most `L` pairs, `FDPA.dot_error`'s exact-product bound. -/
theorem mmaEnvelope.dot_error_atValues {K : ℕ} {p : FDPA} (hp : p ∈ atValues (mmaEnvelope K))
    (hi : p.interleave = none) (ha : p.addend = .inBlock) {fi : FloatFormat} (c : ℝ)
    (Bs : List (List (Model fi × Model fi))) (hL : ∀ B ∈ Bs, B.length ≤ p.L) :
    |p.chainVal c Bs - (c + (Bs.map fun B => (FDPA.exactProds B).sum).sum)| ≤
      ((1 + p.rate) ^ Bs.length - 1) *
        (|c| + (Bs.map fun B => ((FDPA.exactProds B).map (|·|)).sum).sum + p.slack / p.rate) :=
  p.dot_error (mmaEnvelope.simple_atValues hp hi ha) c Bs hL

/-- R14's `fp8Envelope.dot_error` on `atValues fp8Envelope`: for every member with no
interleave and the addend in its block, every input format, every accumulator value `c` and
every list of blocks of at most `L` pairs, `FDPA.dot_error`'s exact-product bound. -/
theorem fp8Envelope.dot_error_atValues {p : FDPA} (hp : p ∈ atValues fp8Envelope)
    (hi : p.interleave = none) (ha : p.addend = .inBlock) {fi : FloatFormat} (c : ℝ)
    (Bs : List (List (Model fi × Model fi))) (hL : ∀ B ∈ Bs, B.length ≤ p.L) :
    |p.chainVal c Bs - (c + (Bs.map fun B => (FDPA.exactProds B).sum).sum)| ≤
      ((1 + p.rate) ^ Bs.length - 1) *
        (|c| + (Bs.map fun B => ((FDPA.exactProds B).map (|·|)).sum).sum + p.slack / p.rate) :=
  p.dot_error (fp8Envelope.simple_atValues hp hi ha) c Bs hL

/-- R14's `mmaEnvelope.step_error_late` on `atValues (mmaEnvelope K)`: for every member with no
interleave and a late addend, every input format, every `c` and at most `L` pairs,
`FDPA.step_error_late`'s bound. -/
theorem mmaEnvelope.step_error_late_atValues {K : ℕ} {p : FDPA}
    (hp : p ∈ atValues (mmaEnvelope K))
    (hi : p.interleave = none) (ha : p.addend = .late) {fi : FloatFormat} (c : ℝ)
    (ps : List (Model fi × Model fi)) (hL : ps.length ≤ p.L) :
    |p.stepVal c ps - (c + (FDPA.exactProds ps).sum)|
      ≤ Model.unitRoundoffIn p.out .nearest * |c + (FDPA.exactProds ps).sum|
        + Model.underflowErrorIn p.out .nearest
        + (1 + Model.unitRoundoffIn p.out .nearest) *
          (p.uOut * |(FDPA.exactProds ps).sum| + p.ηOut
            + (1 + p.uOut) * ((p.L + 1) * 2 ^ (-(p.F : ℤ)) *
              ((FDPA.exactProds ps).map (|·|)).sum + (p.L + 1) * capTerm p.alignRef p.F)) :=
  mmaEnvelope.step_error_late hp.1 hp.2 hi ha c ps hL

/-- R14's `MmaEnv.dot_error` on the value-exponent domain: under `MmaEnv N`, at each key `k` of
`mmaEnvKeys` with the `k` `K` of its shape whose rule reads value exponents, the rule is a
member `p` of `atValues (mmaEnvelope K)` into binary32, and when `p` has no interleave and the
addend in its block, its chain obeys `FDPA.dot_error`'s exact-product bound at every input
format, accumulator value and list of blocks of at most `L` pairs. -/
@[stratum E]
theorem MmaEnv.dot_error_atValues {N : NumRules} (hN : MmaEnv N) {k : OpKey} {K : ℕ}
    (hk : (k, K) ∈ mmaEnvKeys)
    (hv : ∀ p : FDPA, N k = ⟨.binary32, .fdpa p⟩ → p.alignRef.atOperands = false) :
    ∃ p ∈ atValues (mmaEnvelope K), N k = ⟨.binary32, .fdpa p⟩ ∧
      (p.interleave = none → p.addend = .inBlock →
        ∀ {fi : FloatFormat} (c : ℝ) (Bs : List (List (Model fi × Model fi))),
          (∀ B ∈ Bs, B.length ≤ p.L) →
          |p.chainVal c Bs - (c + (Bs.map fun B => (FDPA.exactProds B).sum).sum)| ≤
            ((1 + p.rate) ^ Bs.length - 1) *
              (|c| + (Bs.map fun B => ((FDPA.exactProds B).map (|·|)).sum).sum +
                p.slack / p.rate)) :=
  let ⟨p, hp, he, _⟩ := hN.dot_error hk
  ⟨p, ⟨hp, hv p he⟩, he, fun hi ha {_} c Bs hL =>
    mmaEnvelope.dot_error_atValues ⟨hp, hv p he⟩ hi ha c Bs hL⟩

/-- R14's `Fp8Env.dot_error` on the value-exponent domain: under `Fp8Env N`, when the rule at
the wgmma m64nNk32 e4m3 key on sm_90a reads value exponents, it is a member `p` of
`atValues fp8Envelope` into binary32, and when `p` has no interleave and the addend in its
block, its chain obeys `FDPA.dot_error`'s exact-product bound at every input format,
accumulator value and list of blocks of at most `L` pairs. -/
@[stratum E]
theorem Fp8Env.dot_error_atValues {N : NumRules} (hN : Fp8Env N)
    (hv : ∀ p : FDPA, N wgmmaE4m3Sm90a = ⟨.binary32, .fdpa p⟩ →
      p.alignRef.atOperands = false) :
    ∃ p ∈ atValues fp8Envelope, N wgmmaE4m3Sm90a = ⟨.binary32, .fdpa p⟩ ∧
      (p.interleave = none → p.addend = .inBlock →
        ∀ {fi : FloatFormat} (c : ℝ) (Bs : List (List (Model fi × Model fi))),
          (∀ B ∈ Bs, B.length ≤ p.L) →
          |p.chainVal c Bs - (c + (Bs.map fun B => (FDPA.exactProds B).sum).sum)| ≤
            ((1 + p.rate) ^ Bs.length - 1) *
              (|c| + (Bs.map fun B => ((FDPA.exactProds B).map (|·|)).sum).sum +
                p.slack / p.rate)) :=
  let ⟨p, hp, he⟩ := hN
  ⟨p, ⟨hp, hv p he⟩, he, fun hi ha {_} c Bs hL =>
    fp8Envelope.dot_error_atValues ⟨hp, hv p he⟩ hi ha c Bs hL⟩

/-- R14's `mmaEnvelope.dot_error_word` on `atValues (mmaEnvelope K)`: for every member with no
interleave and the addend in its block, every input format, every finite accumulator word `c`
and every list of blocks of at most `L` pairs at which no rounding passes binary32's largest
finite value, the chain's word is finite and obeys `FDPA.dot_error`'s exact-product bound. -/
theorem mmaEnvelope.dot_error_word_atValues {K : ℕ} {p : FDPA}
    (hp : p ∈ atValues (mmaEnvelope K))
    (hi : p.interleave = none) (ha : p.addend = .inBlock) {fi : FloatFormat} (c : Model p.out)
    (hc : c.isFinite = true) (Bs : List (List (Model fi × Model fi)))
    (hL : ∀ B ∈ Bs, B.length ≤ p.L) (hout : p.ChainInRange c.toReal Bs) :
    (p.chainWord c Bs).isFinite = true ∧
      |(p.chainWord c Bs).toReal - (c.toReal + (Bs.map fun B => (FDPA.exactProds B).sum).sum)| ≤
        ((1 + p.rate) ^ Bs.length - 1) *
          (|c.toReal| + (Bs.map fun B => ((FDPA.exactProds B).map (|·|)).sum).sum +
            p.slack / p.rate) :=
  p.dot_error_word (mmaEnvelope.simple_atValues hp hi ha) c hc Bs hL hout

/-! ## The late addend and interleave on the envelopes and on words (B112)

The late-addend bounds at either exponent source over the envelopes
(`mmaEnvelope.step_error_late_weights`, `mmaEnvelope.dot_error_late`,
`mmaEnvelope.dot_error_late_alternate`, `fp8Envelope.dot_error_late`), and the finite-word link
for interleaved FDPAs: `FDPA.AltInRange` and `FDPA.ChainInRangeAlt` (no rounding of an
interleaved invocation, its blocks' roundings included, passes the largest finite value of
`out`), `FDPA.stepWord_of_inRange_alternate`, `FDPA.chainWord_of_inRange_alternate`, and the word
bounds `FDPA.dot_error_word_alternate`, `FDPA.dot_error_word_late`,
`FDPA.dot_error_word_late_alternate` and `mmaEnvelope.dot_error_word_late_alternate` (whose
member `hopperFp8SyncRow` is a measured row). -/

/-- **The late-addend bound over `mmaEnvelope K` at either exponent source**: for every member
with no interleave and a late addend, every input format, every `c` and at most `L` pairs,
`FDPA.step_error_late_weights`'s bound. -/
theorem mmaEnvelope.step_error_late_weights {K : ℕ} {p : FDPA} (hp : p ∈ mmaEnvelope K)
    (hi : p.interleave = none) (ha : p.addend = .late) {fi : FloatFormat} (c : ℝ)
    (ps : List (Model fi × Model fi)) (hL : ps.length ≤ p.L) :
    |p.stepVal c ps - (c + (FDPA.exactProds ps).sum)| ≤
      Model.unitRoundoffIn p.out .nearest * |c + (FDPA.exactProds ps).sum| +
        Model.underflowErrorIn p.out .nearest +
        (1 + Model.unitRoundoffIn p.out .nearest) *
          (p.rate * (2 ^ p.out.minNormalExponent +
            (ps.map fun q => opWeight q.1 * opWeight q.2).sum) + p.slack) :=
  p.step_error_late_weights hp.2.2.2.2.1 hi ha c ps hL

/-- **The late-addend chain bound over `mmaEnvelope K` at either exponent source**: for every
member with no interleave and a late addend, every input format, every accumulator value `c` and
every list of blocks of at most `L` pairs, `FDPA.dot_error_late`'s bound. -/
theorem mmaEnvelope.dot_error_late {K : ℕ} {p : FDPA} (hp : p ∈ mmaEnvelope K)
    (hi : p.interleave = none) (ha : p.addend = .late) {fi : FloatFormat} (c : ℝ)
    (Bs : List (List (Model fi × Model fi))) (hL : ∀ B ∈ Bs, B.length ≤ p.L) :
    |p.chainVal c Bs - (c + (Bs.map fun B => (FDPA.exactProds B).sum).sum)| ≤
      ((1 + p.lateRate p.rate) ^ Bs.length - 1) *
        (|c| + 2 ^ p.out.minNormalExponent +
          (Bs.map fun B => (B.map fun q => opWeight q.1 * opWeight q.2).sum).sum +
            p.lateSlack p.slack / p.lateRate p.rate) :=
  p.dot_error_late hp.2.2.2.2.1 hi ha c Bs hL

/-- **The interleaved late-addend chain bound over `mmaEnvelope K` at either exponent source**:
for every member with `interleave = some .alternate` and a late addend (the measured
`hopperFp8SyncRow` among them), every input format, every accumulator value `c` and every list
of blocks of at most `2 L` pairs, `FDPA.dot_error_late_alternate`'s bound. -/
theorem mmaEnvelope.dot_error_late_alternate {K : ℕ} {p : FDPA} (hp : p ∈ mmaEnvelope K)
    (hi : p.interleave = some .alternate) (ha : p.addend = .late) {fi : FloatFormat} (c : ℝ)
    (Bs : List (List (Model fi × Model fi))) (hL : ∀ B ∈ Bs, B.length ≤ 2 * p.L) :
    |p.chainVal c Bs - (c + (Bs.map fun B => (FDPA.exactProds B).sum).sum)| ≤
      ((1 + p.lateRate ((1 + p.rate) ^ 2 - 1)) ^ Bs.length - 1) *
        (|c| + 2 ^ p.out.minNormalExponent +
          (Bs.map fun B => (B.map fun q => opWeight q.1 * opWeight q.2).sum).sum +
            p.lateSlack (((1 + p.rate) ^ 2 - 1) * (p.slack / p.rate)) /
              p.lateRate ((1 + p.rate) ^ 2 - 1)) :=
  p.dot_error_late_alternate hp.2.2.2.2.1 hi ha c Bs hL

/-- **The late-addend chain bound over `fp8Envelope` at either exponent source**: for every
member with no interleave and a late addend, every input format, every accumulator value `c` and
every list of blocks of at most `L` pairs, `FDPA.dot_error_late`'s bound. -/
theorem fp8Envelope.dot_error_late {p : FDPA} (hp : p ∈ fp8Envelope)
    (hi : p.interleave = none) (ha : p.addend = .late) {fi : FloatFormat} (c : ℝ)
    (Bs : List (List (Model fi × Model fi))) (hL : ∀ B ∈ Bs, B.length ≤ p.L) :
    |p.chainVal c Bs - (c + (Bs.map fun B => (FDPA.exactProds B).sum).sum)| ≤
      ((1 + p.lateRate p.rate) ^ Bs.length - 1) *
        (|c| + 2 ^ p.out.minNormalExponent +
          (Bs.map fun B => (B.map fun q => opWeight q.1 * opWeight q.2).sum).sum +
            p.lateSlack p.slack / p.lateRate p.rate) :=
  p.dot_error_late hp.2.2.2.2.2.1 hi ha c Bs hL

namespace FDPA

/-- No rounding of one interleaved invocation passes the largest finite value of `out`: the
invocation's value; with the addend in the block, the first block's value from `c`; with a late
addend, the first block's value from zero and the second block's after it. -/
def AltInRange (p : FDPA) {fi : FloatFormat} (c : ℝ) (ps : List (Model fi × Model fi)) : Prop :=
  |p.stepVal c ps| ≤ (Model.posMaxFinite p.out).toReal ∧
    (p.addend = .inBlock →
      |p.blockVal c (evenOddSplit ps).1| ≤ (Model.posMaxFinite p.out).toReal) ∧
    (p.addend = .late →
      |p.blockVal 0 (evenOddSplit ps).1| ≤ (Model.posMaxFinite p.out).toReal ∧
        |p.blockVal (p.blockVal 0 (evenOddSplit ps).1) (evenOddSplit ps).2| ≤
          (Model.posMaxFinite p.out).toReal)

/-- `AltInRange` at every invocation of the chain from the accumulator value `c` over `Bs`. -/
def ChainInRangeAlt (p : FDPA) {fi : FloatFormat} :
    ℝ → List (List (Model fi × Model fi)) → Prop
  | _, [] => True
  | c, B :: Bs => p.AltInRange c B ∧ p.ChainInRangeAlt (p.stepVal c B) Bs

/-- **The finite-word link of one interleaved invocation**: for every FDPA with
`interleave = some .alternate`, either addend timing, every input format, accumulator word `c`
and pairs `ps` at which no rounding of the invocation passes the largest finite value of `out`
(`AltInRange`), the word `stepWord` is finite and has the value `stepVal` at `c`'s value. -/
theorem stepWord_of_inRange_alternate (p : FDPA) (hi : p.interleave = some .alternate)
    {fi : FloatFormat} (c : Model p.out) (ps : List (Model fi × Model fi))
    (h : p.AltInRange c.toReal ps) :
    (p.stepWord c ps).isFinite = true ∧ (p.stepWord c ps).toReal = p.stepVal c.toReal ps := by
  obtain ⟨hs, hb, hl⟩ := h
  cases ha : p.addend with
  | inBlock =>
    obtain ⟨-, h1⟩ := roundReal_of_le p.out p.outRnd
      (x := p.blockSum c.toReal (evenOddSplit ps).1) (hb ha)
    have hw : p.stepWord c ps = Model.roundReal p.out p.outRnd
        (p.blockSum (p.blockVal c.toReal (evenOddSplit ps).1) (evenOddSplit ps).2) := by
      simp only [stepWord, blockWord, hi, ha]
      rw [h1, ← blockVal_eq_blockSum]
    have hv : p.stepVal c.toReal ps = Model.roundAt p.out
        (p.blockSum (p.blockVal c.toReal (evenOddSplit ps).1) (evenOddSplit ps).2) p.outRnd := by
      simp only [stepVal, hi, ha]
      rfl
    rw [hv] at hs
    rw [hw, hv]
    exact roundReal_of_le p.out p.outRnd hs
  | late =>
    obtain ⟨hb1, hb2⟩ := hl ha
    obtain ⟨-, h1⟩ := roundReal_of_le p.out p.outRnd
      (x := p.blockSum 0 (evenOddSplit ps).1) hb1
    obtain ⟨-, h2⟩ := roundReal_of_le p.out p.outRnd
      (x := p.blockSum (p.blockVal 0 (evenOddSplit ps).1) (evenOddSplit ps).2) hb2
    have hw : p.stepWord c ps = Model.roundReal p.out .nearest
        (c.toReal + p.blockVal (p.blockVal 0 (evenOddSplit ps).1) (evenOddSplit ps).2) := by
      simp only [stepWord, blockWord, hi, ha]
      rw [h1, ← blockVal_eq_blockSum, h2, ← blockVal_eq_blockSum]
    have hv : p.stepVal c.toReal ps = Model.roundAt p.out
        (c.toReal + p.blockVal (p.blockVal 0 (evenOddSplit ps).1) (evenOddSplit ps).2)
          .nearest := by
      simp only [stepVal, hi, ha]
    rw [hv] at hs
    rw [hw, hv]
    exact roundReal_of_le p.out .nearest hs

/-- **The finite-word link of an interleaved chain**: for every FDPA with
`interleave = some .alternate`, either addend timing, every input format, finite accumulator
word `c` and blocks `Bs` at which no rounding of any invocation passes the largest finite value
of `out` (`ChainInRangeAlt`), the word `chainWord` is finite and has the value `chainVal` at
`c`'s value. -/
theorem chainWord_of_inRange_alternate (p : FDPA) (hi : p.interleave = some .alternate)
    {fi : FloatFormat} (c : Model p.out) (hc : c.isFinite = true)
    (Bs : List (List (Model fi × Model fi))) (h : p.ChainInRangeAlt c.toReal Bs) :
    (p.chainWord c Bs).isFinite = true ∧ (p.chainWord c Bs).toReal = p.chainVal c.toReal Bs :=
  p.chainWord_of_steps p.AltInRange p.ChainInRangeAlt (p.stepWord_of_inRange_alternate hi)
    (fun _ _ _ h => h) c hc Bs h

/-- **The interleaved chain bound on words**: for every FDPA without input flush, with
`interleave = some .alternate` and the addend in the block, at value or operand exponents, every
input format, every finite accumulator word `c` and every list of blocks of at most `2 L` pairs
at which no rounding passes the largest finite value of `out`, the chain's word is finite and
obeys `dot_error_alternate`'s bound. -/
theorem dot_error_word_alternate (p : FDPA) (hftz : p.ftzInputs = false)
    (hi : p.interleave = some .alternate) (ha : p.addend = .inBlock) {fi : FloatFormat}
    (c : Model p.out) (hc : c.isFinite = true) (Bs : List (List (Model fi × Model fi)))
    (hL : ∀ B ∈ Bs, B.length ≤ 2 * p.L) (hout : p.ChainInRangeAlt c.toReal Bs) :
    (p.chainWord c Bs).isFinite = true ∧
      |(p.chainWord c Bs).toReal - (c.toReal + (Bs.map fun B => (exactProds B).sum).sum)| ≤
        ((1 + p.rate) ^ (2 * Bs.length) - 1) *
          (|c.toReal| + 2 ^ p.out.minNormalExponent +
            (Bs.map fun B => (B.map fun q => opWeight q.1 * opWeight q.2).sum).sum +
              p.slack / p.rate) := by
  obtain ⟨hf, hv⟩ := p.chainWord_of_inRange_alternate hi c hc Bs hout
  refine ⟨hf, ?_⟩
  rw [hv]
  exact p.dot_error_alternate hftz hi ha c.toReal Bs hL

/-- **The late-addend chain bound on words**: for every FDPA without input flush or interleave
and with the late addend, at value or operand exponents, every input format, every finite
accumulator word `c` and every list of blocks of at most `L` pairs at which no rounding passes
the largest finite value of `out`, the chain's word is finite and obeys `dot_error_late`'s
bound. -/
theorem dot_error_word_late (p : FDPA) (hftz : p.ftzInputs = false) (hi : p.interleave = none)
    (ha : p.addend = .late) {fi : FloatFormat} (c : Model p.out) (hc : c.isFinite = true)
    (Bs : List (List (Model fi × Model fi))) (hL : ∀ B ∈ Bs, B.length ≤ p.L)
    (hout : p.ChainInRange c.toReal Bs) :
    (p.chainWord c Bs).isFinite = true ∧
      |(p.chainWord c Bs).toReal - (c.toReal + (Bs.map fun B => (exactProds B).sum).sum)| ≤
        ((1 + p.lateRate p.rate) ^ Bs.length - 1) *
          (|c.toReal| + 2 ^ p.out.minNormalExponent +
            (Bs.map fun B => (B.map fun q => opWeight q.1 * opWeight q.2).sum).sum +
              p.lateSlack p.slack / p.lateRate p.rate) := by
  obtain ⟨hf, hv⟩ := p.chainWord_of_inRange hi c hc Bs hout
  refine ⟨hf, ?_⟩
  rw [hv]
  exact p.dot_error_late hftz hi ha c.toReal Bs hL

/-- **The interleaved late-addend chain bound on words**: for every FDPA without input flush,
with `interleave = some .alternate` and the late addend, at value or operand exponents, every
input format, every finite accumulator word `c` and every list of blocks of at most `2 L` pairs
at which no rounding passes the largest finite value of `out`, the chain's word is finite and
obeys `dot_error_late_alternate`'s bound. -/
theorem dot_error_word_late_alternate (p : FDPA) (hftz : p.ftzInputs = false)
    (hi : p.interleave = some .alternate) (ha : p.addend = .late) {fi : FloatFormat}
    (c : Model p.out) (hc : c.isFinite = true) (Bs : List (List (Model fi × Model fi)))
    (hL : ∀ B ∈ Bs, B.length ≤ 2 * p.L) (hout : p.ChainInRangeAlt c.toReal Bs) :
    (p.chainWord c Bs).isFinite = true ∧
      |(p.chainWord c Bs).toReal - (c.toReal + (Bs.map fun B => (exactProds B).sum).sum)| ≤
        ((1 + p.lateRate ((1 + p.rate) ^ 2 - 1)) ^ Bs.length - 1) *
          (|c.toReal| + 2 ^ p.out.minNormalExponent +
            (Bs.map fun B => (B.map fun q => opWeight q.1 * opWeight q.2).sum).sum +
              p.lateSlack (((1 + p.rate) ^ 2 - 1) * (p.slack / p.rate)) /
                p.lateRate ((1 + p.rate) ^ 2 - 1)) := by
  obtain ⟨hf, hv⟩ := p.chainWord_of_inRange_alternate hi c hc Bs hout
  refine ⟨hf, ?_⟩
  rw [hv]
  exact p.dot_error_late_alternate hftz hi ha c.toReal Bs hL

end FDPA

/-- **The interleaved late-addend chain bound on words over `mmaEnvelope K`**: for every member
with `interleave = some .alternate` and a late addend (the measured `hopperFp8SyncRow` among
them), every input format, every finite accumulator word `c` and every list of blocks of at most
`2 L` pairs at which no rounding passes binary32's largest finite value, the chain's word is
finite and obeys `FDPA.dot_error_late_alternate`'s bound. -/
theorem mmaEnvelope.dot_error_word_late_alternate {K : ℕ} {p : FDPA} (hp : p ∈ mmaEnvelope K)
    (hi : p.interleave = some .alternate) (ha : p.addend = .late) {fi : FloatFormat}
    (c : Model p.out) (hc : c.isFinite = true) (Bs : List (List (Model fi × Model fi)))
    (hL : ∀ B ∈ Bs, B.length ≤ 2 * p.L) (hout : p.ChainInRangeAlt c.toReal Bs) :
    (p.chainWord c Bs).isFinite = true ∧
      |(p.chainWord c Bs).toReal - (c.toReal + (Bs.map fun B => (FDPA.exactProds B).sum).sum)| ≤
        ((1 + p.lateRate ((1 + p.rate) ^ 2 - 1)) ^ Bs.length - 1) *
          (|c.toReal| + 2 ^ p.out.minNormalExponent +
            (Bs.map fun B => (B.map fun q => opWeight q.1 * opWeight q.2).sum).sum +
              p.lateSlack (((1 + p.rate) ^ 2 - 1) * (p.slack / p.rate)) /
                p.lateRate ((1 + p.rate) ^ 2 - 1)) :=
  p.dot_error_word_late_alternate hp.2.2.2.2.1 hi ha c hc Bs hL hout

/-! ## R14's environments: `ReadsValues` (BUGS.md B126)

Since audit 94 F1 `MmaEnv` and `Fp8Env` admit rules at operand exponents, and every measured row
is one, so `MmaEnv.dot_error_atValues` and `Fp8Env.dot_error_atValues` take the premise `hv`
that the rule at the key reads value exponents. `ReadsValues N ks` states it once, for every key
of `ks`: `MmaEnv N ∧ ReadsValues N (mmaEnvKeys.map Prod.fst)` and
`Fp8Env N ∧ ReadsValues N [wgmmaE4m3Sm90a]` are R14's `MmaEnv` and `Fp8Env`, with the domain
renamed to `atValues` (`mmaEnv_readsValues_iff`, `fp8Env_readsValues_iff`), and over them
`MmaEnv.dot_error_readsValues` and `Fp8Env.dot_error_readsValues` are R14's `MmaEnv.dot_error`
and `Fp8Env.dot_error` word for word, with the environment and the domain renamed. -/

/-- **`ReadsValues N ks`**: every FDPA rule of `N` at a key of `ks`, into any format, aligns at
the addends' value exponents (`AlignRule.atOperands` false). -/
def ReadsValues (N : NumRules) (ks : List OpKey) : Prop :=
  ∀ k ∈ ks, ∀ (f : FloatFormat) (p : FDPA), N k = ⟨f, .fdpa p⟩ → p.alignRef.atOperands = false

/-- For every list `is`, keys `key` and sets of FDPAs `S`: the rule at each `key i` is a member
of `atValues (S i)` into binary32 exactly when it is a member of `S i` into binary32 and
`ReadsValues N (is.map key)`. -/
theorem forall_atValues_iff {ι : Type} {N : NumRules} (is : List ι) (key : ι → OpKey)
    (S : ι → Set FDPA) :
    (∀ i ∈ is, ∃ p ∈ atValues (S i), N (key i) = ⟨.binary32, .fdpa p⟩) ↔
      (∀ i ∈ is, ∃ p ∈ S i, N (key i) = ⟨.binary32, .fdpa p⟩) ∧ ReadsValues N (is.map key) := by
  refine ⟨fun h => ⟨fun i hi => ?_, fun k hk f q he => ?_⟩, fun ⟨h, hv⟩ i hi => ?_⟩
  · obtain ⟨p, hp, he⟩ := h i hi
    exact ⟨p, hp.1, he⟩
  · obtain ⟨i, hi, rfl⟩ := List.mem_map.1 hk
    obtain ⟨p, hp, he'⟩ := h i hi
    rw [he'] at he
    cases he
    exact hp.2
  · obtain ⟨p, hp, he⟩ := h i hi
    exact ⟨p, ⟨hp, hv _ (List.mem_map_of_mem hi) _ p he⟩, he⟩

/-- **R14's `MmaEnv`**: `MmaEnv N` with `ReadsValues` at its keys is, at every key of
`mmaEnvKeys` with the `k` of its shape, a member of `atValues (mmaEnvelope k)` into binary32. -/
@[stratum E]
theorem mmaEnv_readsValues_iff (N : NumRules) :
    MmaEnv N ∧ ReadsValues N (mmaEnvKeys.map Prod.fst) ↔
      ∀ kK ∈ mmaEnvKeys, ∃ p ∈ atValues (mmaEnvelope kK.2), N kK.1 = ⟨.binary32, .fdpa p⟩ :=
  (forall_atValues_iff mmaEnvKeys Prod.fst fun kK => mmaEnvelope kK.2).symm

/-- **R14's `Fp8Env`**: `Fp8Env N` with `ReadsValues` at its key is a member of
`atValues fp8Envelope` into binary32 at the wgmma m64nNk32 e4m3 key on sm_90a. -/
@[stratum E]
theorem fp8Env_readsValues_iff (N : NumRules) :
    Fp8Env N ∧ ReadsValues N [wgmmaE4m3Sm90a] ↔
      ∃ p ∈ atValues fp8Envelope, N wgmmaE4m3Sm90a = ⟨.binary32, .fdpa p⟩ := by
  -- `show`, not `simp [Fp8Env]`: unfolding it by `simp` realizes the untagged equation lemma
  -- `Fp8Env.eq_1` here, which reaches the clause, and `#lint_release` rejects it.
  show (∃ p ∈ fp8Envelope, N wgmmaE4m3Sm90a = ⟨.binary32, .fdpa p⟩) ∧ _ ↔ _
  simpa using (forall_atValues_iff (N := N) [()] (fun _ => wgmmaE4m3Sm90a)
    fun _ => fp8Envelope).symm

/-- **R14's `MmaEnv.dot_error`**: under `MmaEnv N` with `ReadsValues` at its keys, at each key
`k` of `mmaEnvKeys` with the `k` `K` of its shape, the rule is a member `p` of
`atValues (mmaEnvelope K)` into binary32, and when `p` has no interleave and the addend in its
block, its chain obeys `FDPA.dot_error`'s exact-product bound at every input format, accumulator
value and list of blocks of at most `L` pairs. -/
@[stratum E]
theorem MmaEnv.dot_error_readsValues {N : NumRules}
    (hN : MmaEnv N ∧ ReadsValues N (mmaEnvKeys.map Prod.fst)) {k : OpKey} {K : ℕ}
    (hk : (k, K) ∈ mmaEnvKeys) :
    ∃ p ∈ atValues (mmaEnvelope K), N k = ⟨.binary32, .fdpa p⟩ ∧
      (p.interleave = none → p.addend = .inBlock →
        ∀ {fi : FloatFormat} (c : ℝ) (Bs : List (List (Model fi × Model fi))),
          (∀ B ∈ Bs, B.length ≤ p.L) →
          |p.chainVal c Bs - (c + (Bs.map fun B => (FDPA.exactProds B).sum).sum)| ≤
            ((1 + p.rate) ^ Bs.length - 1) *
              (|c| + (Bs.map fun B => ((FDPA.exactProds B).map (|·|)).sum).sum +
                p.slack / p.rate)) :=
  hN.1.dot_error_atValues hk (hN.2 k (List.mem_map_of_mem hk) .binary32)

/-- **R14's `Fp8Env.dot_error`**: under `Fp8Env N` with `ReadsValues` at its key, the rule at
the wgmma m64nNk32 e4m3 key on sm_90a is a member `p` of `atValues fp8Envelope` into binary32,
and when `p` has no interleave and the addend in its block, its chain obeys `FDPA.dot_error`'s
exact-product bound at every input format, accumulator value and list of blocks of at most `L`
pairs. -/
@[stratum E]
theorem Fp8Env.dot_error_readsValues {N : NumRules}
    (hN : Fp8Env N ∧ ReadsValues N [wgmmaE4m3Sm90a]) :
    ∃ p ∈ atValues fp8Envelope, N wgmmaE4m3Sm90a = ⟨.binary32, .fdpa p⟩ ∧
      (p.interleave = none → p.addend = .inBlock →
        ∀ {fi : FloatFormat} (c : ℝ) (Bs : List (List (Model fi × Model fi))),
          (∀ B ∈ Bs, B.length ≤ p.L) →
          |p.chainVal c Bs - (c + (Bs.map fun B => (FDPA.exactProds B).sum).sum)| ≤
            ((1 + p.rate) ^ Bs.length - 1) *
              (|c| + (Bs.map fun B => ((FDPA.exactProds B).map (|·|)).sum).sum +
                p.slack / p.rate)) :=
  hN.1.dot_error_atValues (hN.2 _ (List.mem_singleton_self _) .binary32)

/-! ## The late-addend bounds through the reading clauses (B112)

`mmaEnvelope.dot_error_late`, `mmaEnvelope.dot_error_late_alternate` and
`fp8Envelope.dot_error_late` through `MmaEnv` and `Fp8Env`, at value or operand exponents, as
`MmaEnv.dot_error` and `Fp8Env.dot_error` give `mmaEnvelope.dot_error` and `fp8Envelope.dot_error`:
the rule at the key is a member of the envelope into binary32, and when it has a late addend (and
no interleave, or the alternate interleave), its chain obeys the envelope's late-addend bound.
The measured `hopperFp8SyncRow` at the Hopper and B200 mma.sync FP8 keys has a late addend and the
alternate interleave. -/

/-- **R-MMA-ENV's late-addend chain bound**: under `MmaEnv N`, at each key `k` of `mmaEnvKeys`
with the `k` `K` of its shape, the rule is a member `p` of `mmaEnvelope K` into binary32, and
when `p` has no interleave and a late addend, its chain obeys `FDPA.dot_error_late`'s bound (at
either exponent source) at every input format, accumulator value and list of blocks of at most
`L` pairs. -/
@[stratum E]
theorem MmaEnv.dot_error_late {N : NumRules} (hN : MmaEnv N) {k : OpKey} {K : ℕ}
    (hk : (k, K) ∈ mmaEnvKeys) :
    ∃ p ∈ mmaEnvelope K, N k = ⟨.binary32, .fdpa p⟩ ∧
      (p.interleave = none → p.addend = .late →
        ∀ {fi : FloatFormat} (c : ℝ) (Bs : List (List (Model fi × Model fi))),
          (∀ B ∈ Bs, B.length ≤ p.L) →
          |p.chainVal c Bs - (c + (Bs.map fun B => (FDPA.exactProds B).sum).sum)| ≤
            ((1 + p.lateRate p.rate) ^ Bs.length - 1) *
              (|c| + 2 ^ p.out.minNormalExponent +
                (Bs.map fun B => (B.map fun q => opWeight q.1 * opWeight q.2).sum).sum +
                  p.lateSlack p.slack / p.lateRate p.rate)) :=
  let ⟨p, hp, he⟩ := (mmaEnv_iff N).1 hN (k, K) hk
  ⟨p, hp, he, fun hi ha {_} c Bs hL => mmaEnvelope.dot_error_late hp hi ha c Bs hL⟩

/-- **R-MMA-ENV's interleaved late-addend chain bound**: under `MmaEnv N`, at each key `k` of
`mmaEnvKeys` with the `k` `K` of its shape, the rule is a member `p` of `mmaEnvelope K` into
binary32, and when `p` has the alternate interleave and a late addend (the measured
`hopperFp8SyncRow` at the Hopper and B200 mma.sync FP8 keys), its chain obeys
`FDPA.dot_error_late_alternate`'s bound (at either exponent source) at every input format,
accumulator value and list of blocks of at most `2 L` pairs. -/
@[stratum E]
theorem MmaEnv.dot_error_late_alternate {N : NumRules} (hN : MmaEnv N) {k : OpKey} {K : ℕ}
    (hk : (k, K) ∈ mmaEnvKeys) :
    ∃ p ∈ mmaEnvelope K, N k = ⟨.binary32, .fdpa p⟩ ∧
      (p.interleave = some .alternate → p.addend = .late →
        ∀ {fi : FloatFormat} (c : ℝ) (Bs : List (List (Model fi × Model fi))),
          (∀ B ∈ Bs, B.length ≤ 2 * p.L) →
          |p.chainVal c Bs - (c + (Bs.map fun B => (FDPA.exactProds B).sum).sum)| ≤
            ((1 + p.lateRate ((1 + p.rate) ^ 2 - 1)) ^ Bs.length - 1) *
              (|c| + 2 ^ p.out.minNormalExponent +
                (Bs.map fun B => (B.map fun q => opWeight q.1 * opWeight q.2).sum).sum +
                  p.lateSlack (((1 + p.rate) ^ 2 - 1) * (p.slack / p.rate)) /
                    p.lateRate ((1 + p.rate) ^ 2 - 1))) :=
  let ⟨p, hp, he⟩ := (mmaEnv_iff N).1 hN (k, K) hk
  ⟨p, hp, he, fun hi ha {_} c Bs hL => mmaEnvelope.dot_error_late_alternate hp hi ha c Bs hL⟩

/-- **R-FP8-ENV's late-addend chain bound**: under `Fp8Env N`, the rule at the wgmma m64nNk32
e4m3 key on sm_90a is a member `p` of `fp8Envelope` into binary32, and when `p` has no
interleave and a late addend, its chain obeys `FDPA.dot_error_late`'s bound (at either exponent
source) at every input format, accumulator value and list of blocks of at most `L` pairs. -/
@[stratum E]
theorem Fp8Env.dot_error_late {N : NumRules} (hN : Fp8Env N) :
    ∃ p ∈ fp8Envelope, N wgmmaE4m3Sm90a = ⟨.binary32, .fdpa p⟩ ∧
      (p.interleave = none → p.addend = .late →
        ∀ {fi : FloatFormat} (c : ℝ) (Bs : List (List (Model fi × Model fi))),
          (∀ B ∈ Bs, B.length ≤ p.L) →
          |p.chainVal c Bs - (c + (Bs.map fun B => (FDPA.exactProds B).sum).sum)| ≤
            ((1 + p.lateRate p.rate) ^ Bs.length - 1) *
              (|c| + 2 ^ p.out.minNormalExponent +
                (Bs.map fun B => (B.map fun q => opWeight q.1 * opWeight q.2).sum).sum +
                  p.lateSlack p.slack / p.lateRate p.rate)) :=
  let ⟨p, hp, he⟩ := hN
  ⟨p, hp, he, fun hi ha {_} c Bs hL => fp8Envelope.dot_error_late hp hi ha c Bs hL⟩

/-! ## Input flush on every chain bound (B112)

The chain bounds of FDPA.lean other than the `_flush` ones take `ftzInputs = false`, directly
or through `FDPA.Simple`. An FDPA with input flush is the FDPA without it (`FDPA.noFlush`) at
the flushed inputs (`FDPA.flush`): `FDPA.blockVal_flush`, `FDPA.stepVal_flush` and
`FDPA.chainVal_flush`, for every FDPA, every interleave and addend timing, at value or operand
exponents. So a bound `k · (|c| + 2 ^ emin(out) + Σ opWeight x · opWeight y + M)`, `k ≥ 0`, on
the chain without input flush over the flushed blocks gives the same bound with or without
input flush over the original inputs' exact dot product and weights, plus the flush errors
`Σ FDPA.flushErr B` (`FDPA.dot_error_flush_of`): `FDPA.dot_error_weights_flush`,
`FDPA.dot_error_alternate_flush`, `FDPA.dot_error_late_flush` and
`FDPA.dot_error_late_alternate_flush` are the bounds of `FDPA.dot_error_weights`,
`FDPA.dot_error_alternate`, `FDPA.dot_error_late` and `FDPA.dot_error_late_alternate` with
`hftz` dropped and the flush errors added. -/

namespace FDPA

/-- The FDPA `p` without input flush. -/
def noFlush (p : FDPA) : FDPA := { p with ftzInputs := false }

/-- For every FDPA, input format and word `x`, the FDPA without input flush reads the flushed
word `flushIn x` as `p` reads `x`. -/
theorem inVal_noFlush_flushIn (p : FDPA) {fi : FloatFormat} (x : Model fi) :
    p.noFlush.inVal (p.flushIn x) = p.inVal x := by
  rw [← p.toReal_flushIn x]
  simp [inVal, noFlush]

/-- For every function `f` and list `l`, splitting `l.map f` at even and odd positions is
splitting `l` and mapping `f` over both. -/
theorem evenOddSplit_map {α β : Type} (f : α → β) :
    ∀ l : List α, evenOddSplit (l.map f) = ((evenOddSplit l).1.map f, (evenOddSplit l).2.map f)
  | [] => rfl
  | x :: xs => by simp [evenOddSplit, evenOddSplit_map f xs]

/-- **A block with input flush is a block without it at the flushed inputs**: for every FDPA `p`,
input format, `c` and list of pairs `ps`, `p.blockVal c ps = p.noFlush.blockVal c (p.flush ps)`. -/
theorem blockVal_flush (p : FDPA) {fi : FloatFormat} (c : ℝ) (ps : List (Model fi × Model fi)) :
    p.blockVal c ps = p.noFlush.blockVal c (p.flush ps) := by
  simp only [blockVal, inAddends, opSubnormalCase, subnormalCase, flush, List.map_map,
    Function.comp_def, inVal_noFlush_flushIn, List.forall_mem_map]
  rfl

/-- For every FDPA `p`, input format, `c` and list of pairs `ps`, at every interleave and addend
timing, `p.stepVal c ps = p.noFlush.stepVal c (p.flush ps)`. -/
theorem stepVal_flush (p : FDPA) {fi : FloatFormat} (c : ℝ) (ps : List (Model fi × Model fi)) :
    p.stepVal c ps = p.noFlush.stepVal c (p.flush ps) := by
  have he : evenOddSplit (p.flush ps) =
      (p.flush (evenOddSplit ps).1, p.flush (evenOddSplit ps).2) := evenOddSplit_map _ ps
  simp only [stepVal, he, blockVal_flush p]
  rfl

/-- **A chain with input flush is a chain without it over the flushed blocks**: for every FDPA
`p`, input format, `c` and list of blocks `Bs`, at every interleave and addend timing,
`p.chainVal c Bs = p.noFlush.chainVal c (Bs.map p.flush)`. -/
theorem chainVal_flush (p : FDPA) {fi : FloatFormat} :
    ∀ (c : ℝ) (Bs : List (List (Model fi × Model fi))),
      p.chainVal c Bs = p.noFlush.chainVal c (Bs.map p.flush)
  | _, [] => rfl
  | c, B :: Bs => by
    rw [List.map_cons, chainVal, chainVal, stepVal_flush p c B]
    exact chainVal_flush p _ Bs

/-- For every FDPA, input format, bound `n` and list of blocks of at most `n` pairs, the flushed
blocks have at most `n` pairs. -/
theorem length_flush_le (p : FDPA) {fi : FloatFormat} {n : ℕ}
    {Bs : List (List (Model fi × Model fi))} (hL : ∀ B ∈ Bs, B.length ≤ n) :
    ∀ B ∈ Bs.map p.flush, B.length ≤ n := by
  intro B hB
  obtain ⟨B', hB', rfl⟩ := List.mem_map.mp hB
  simpa [flush] using hL B' hB'

/-- **A chain bound without input flush gives one with or without it**: for every FDPA `p`,
input format, `c`, list of blocks `Bs`, `k ≥ 0` and `M`, if `p.noFlush`'s chain over the flushed
blocks misses `c` plus their exact dot product by at most
`k · (|c| + 2 ^ emin(out) + Σ opWeight x · opWeight y + M)` (their weights), then `p`'s chain
over `Bs` misses `c` plus the exact dot product of `Bs` by at most that bound at the weights of
`Bs`, plus the flush errors `Σ flushErr B`. -/
theorem dot_error_flush_of (p : FDPA) {fi : FloatFormat} (c : ℝ)
    (Bs : List (List (Model fi × Model fi))) {k M : ℝ} (hk : 0 ≤ k)
    (h : |p.noFlush.chainVal c (Bs.map p.flush) -
        (c + ((Bs.map p.flush).map fun B => (exactProds B).sum).sum)| ≤
      k * (|c| + 2 ^ p.out.minNormalExponent +
        ((Bs.map p.flush).map fun B => (B.map fun q => opWeight q.1 * opWeight q.2).sum).sum +
          M)) :
    |p.chainVal c Bs - (c + (Bs.map fun B => (exactProds B).sum).sum)| ≤
      k * (|c| + 2 ^ p.out.minNormalExponent +
        (Bs.map fun B => (B.map fun q => opWeight q.1 * opWeight q.2).sum).sum + M) +
        (Bs.map p.flushErr).sum := by
  rw [← p.chainVal_flush c Bs] at h
  have hm := mul_le_mul_of_nonneg_left (add_le_add_right (add_le_add_left
    (p.sum_blocks_opWeight_flush_le Bs) (|c| + 2 ^ p.out.minNormalExponent)) M) hk
  have e3 := abs_sub_le (p.chainVal c Bs)
    (c + ((Bs.map p.flush).map fun B => (exactProds B).sum).sum)
    (c + (Bs.map fun B => (exactProds B).sum).sum)
  rw [show c + ((Bs.map p.flush).map fun B => (exactProds B).sum).sum -
      (c + (Bs.map fun B => (exactProds B).sum).sum) =
      ((Bs.map p.flush).map fun B => (exactProds B).sum).sum -
        (Bs.map fun B => (exactProds B).sum).sum by ring] at e3
  linarith [p.abs_sum_blocks_flush_sub_le Bs]

/-- **`FDPA.dot_error_weights` with or without input flush**: for every FDPA with no interleave
and the addend in its block, at value or operand exponents, every input format, every `c` and
every list of blocks of at most `L` pairs, `FDPA.dot_error_weights`'s bound plus the flush
errors `Σ flushErr B`. -/
theorem dot_error_weights_flush (p : FDPA) (hil : p.interleave = none)
    (had : p.addend = .inBlock) {fi : FloatFormat} (c : ℝ)
    (Bs : List (List (Model fi × Model fi))) (hL : ∀ B ∈ Bs, B.length ≤ p.L) :
    |p.chainVal c Bs - (c + (Bs.map fun B => (exactProds B).sum).sum)| ≤
      ((1 + p.rate) ^ Bs.length - 1) *
        (|c| + 2 ^ p.out.minNormalExponent +
          (Bs.map fun B => (B.map fun q => opWeight q.1 * opWeight q.2).sum).sum +
            p.slack / p.rate) + (Bs.map p.flushErr).sum :=
  p.dot_error_flush_of c Bs (sub_nonneg.2 (one_le_pow₀ (le_add_of_nonneg_right p.rate_pos.le)))
    (by simpa only [List.length_map, show p.noFlush.rate = p.rate from rfl,
        show p.noFlush.slack = p.slack from rfl, show p.noFlush.out = p.out from rfl] using
      p.noFlush.dot_error_weights rfl hil had c _ (p.length_flush_le hL))

/-- **`FDPA.dot_error_alternate` with or without input flush**: for every FDPA with
`interleave = some .alternate` and the addend in its block, at value or operand exponents, every
input format, every `c` and every list of blocks of at most `2 L` pairs,
`FDPA.dot_error_alternate`'s bound plus the flush errors `Σ flushErr B`. -/
theorem dot_error_alternate_flush (p : FDPA) (hil : p.interleave = some .alternate)
    (had : p.addend = .inBlock) {fi : FloatFormat} (c : ℝ)
    (Bs : List (List (Model fi × Model fi))) (hL : ∀ B ∈ Bs, B.length ≤ 2 * p.L) :
    |p.chainVal c Bs - (c + (Bs.map fun B => (exactProds B).sum).sum)| ≤
      ((1 + p.rate) ^ (2 * Bs.length) - 1) *
        (|c| + 2 ^ p.out.minNormalExponent +
          (Bs.map fun B => (B.map fun q => opWeight q.1 * opWeight q.2).sum).sum +
            p.slack / p.rate) + (Bs.map p.flushErr).sum :=
  p.dot_error_flush_of c Bs (sub_nonneg.2 (one_le_pow₀ (le_add_of_nonneg_right p.rate_pos.le)))
    (by simpa only [List.length_map, show p.noFlush.rate = p.rate from rfl,
        show p.noFlush.slack = p.slack from rfl, show p.noFlush.out = p.out from rfl] using
      p.noFlush.dot_error_alternate rfl hil had c _ (p.length_flush_le hL))

/-- For every FDPA and `κ ≥ 0`, `lateRate κ ≥ 0`. -/
theorem lateRate_nonneg (p : FDPA) {κ : ℝ} (hκ : 0 ≤ κ) : 0 ≤ p.lateRate κ := by
  have := Model.unitRoundoffIn_pos p.out .nearest
  unfold lateRate
  positivity

/-- **`FDPA.dot_error_late` with or without input flush**: for every FDPA with no interleave and
a late addend, at value or operand exponents, every input format, every `c` and every list of
blocks of at most `L` pairs, `FDPA.dot_error_late`'s bound plus the flush errors
`Σ flushErr B`. -/
theorem dot_error_late_flush (p : FDPA) (hil : p.interleave = none) (had : p.addend = .late)
    {fi : FloatFormat} (c : ℝ) (Bs : List (List (Model fi × Model fi)))
    (hL : ∀ B ∈ Bs, B.length ≤ p.L) :
    |p.chainVal c Bs - (c + (Bs.map fun B => (exactProds B).sum).sum)| ≤
      ((1 + p.lateRate p.rate) ^ Bs.length - 1) *
        (|c| + 2 ^ p.out.minNormalExponent +
          (Bs.map fun B => (B.map fun q => opWeight q.1 * opWeight q.2).sum).sum +
            p.lateSlack p.slack / p.lateRate p.rate) + (Bs.map p.flushErr).sum :=
  p.dot_error_flush_of c Bs
    (sub_nonneg.2 (one_le_pow₀ (le_add_of_nonneg_right (p.lateRate_nonneg p.rate_pos.le))))
    (by simpa only [List.length_map, show p.noFlush.rate = p.rate from rfl,
        show p.noFlush.slack = p.slack from rfl, show p.noFlush.out = p.out from rfl,
        show ∀ κ, p.noFlush.lateRate κ = p.lateRate κ from fun _ => rfl,
        show ∀ σ, p.noFlush.lateSlack σ = p.lateSlack σ from fun _ => rfl] using
      p.noFlush.dot_error_late rfl hil had c _ (p.length_flush_le hL))

/-- **`FDPA.dot_error_late_alternate` with or without input flush**: for every FDPA with
`interleave = some .alternate` and a late addend, at value or operand exponents, every input
format, every `c` and every list of blocks of at most `2 L` pairs,
`FDPA.dot_error_late_alternate`'s bound plus the flush errors `Σ flushErr B`. -/
theorem dot_error_late_alternate_flush (p : FDPA) (hil : p.interleave = some .alternate)
    (had : p.addend = .late) {fi : FloatFormat} (c : ℝ)
    (Bs : List (List (Model fi × Model fi))) (hL : ∀ B ∈ Bs, B.length ≤ 2 * p.L) :
    |p.chainVal c Bs - (c + (Bs.map fun B => (exactProds B).sum).sum)| ≤
      ((1 + p.lateRate ((1 + p.rate) ^ 2 - 1)) ^ Bs.length - 1) *
        (|c| + 2 ^ p.out.minNormalExponent +
          (Bs.map fun B => (B.map fun q => opWeight q.1 * opWeight q.2).sum).sum +
            p.lateSlack (((1 + p.rate) ^ 2 - 1) * (p.slack / p.rate)) /
              p.lateRate ((1 + p.rate) ^ 2 - 1)) + (Bs.map p.flushErr).sum :=
  p.dot_error_flush_of c Bs
    (sub_nonneg.2 (one_le_pow₀ (le_add_of_nonneg_right (p.lateRate_nonneg
      (sub_nonneg.2 (one_le_pow₀ (le_add_of_nonneg_right p.rate_pos.le)))))))
    (by simpa only [List.length_map, show p.noFlush.rate = p.rate from rfl,
        show p.noFlush.slack = p.slack from rfl, show p.noFlush.out = p.out from rfl,
        show ∀ κ, p.noFlush.lateRate κ = p.lateRate κ from fun _ => rfl,
        show ∀ σ, p.noFlush.lateSlack σ = p.lateSlack σ from fun _ => rfl] using
      p.noFlush.dot_error_late_alternate rfl hil had c _ (p.length_flush_le hL))

end FDPA

end GPUCore.Num
