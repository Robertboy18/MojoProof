module

public import FloatLib.Floats.Formats.BinaryInterchange.Analysis.HalfUlp
public import FloatLib.Floats.Formats.BinaryInterchange.Operations.Compare.Runtime
public import FloatLib.Floats.Formats.BinaryInterchange.Format.Catalog
public import FloatLib.Floats.Formats.BinaryInterchange.Analysis.MixedError.Attribute
public import FloatLib.Floats.Formats.BinaryInterchange.Algebraic.Rounding.DirectedEnclosureProof
public import FloatLib.Floats.Formats.BinaryInterchange.Rounding.Comparison.Overflow

/-!
# The FDPA family, its one-block error bound and its chains

The fused dot-product-add family of REDESIGN.md section 7.4 (the design notes), over FloatLib v4.1.0's `FloatFormat`, for every input and output format.

* `AlignRule`: how the reference exponent `e_ref` is chosen: the largest addend exponent
  (`maxExp`), raised to a floor (`floor e`, the −132 and −133 floors of the A100-class and Hopper
  rows), or the floor `e` with `e_ref = eSub` in the subnormal case, the addend `c` a nonzero
  subnormal and every product in the binary32 subnormal range (`floorSubC e eSub`, the −126
  subnormal-c rule, as REDESIGN.md section 7.4 states it; `FDPA.subnormalCase`), or, since shift
  94, the largest operand exponent (`operand`, R-FDPA-EXP: `FDPA.blockVal` then aligns at
  `opExp` and is `FDPA.opBlockVal`, `FDPA.blockVal_operand`), or, since round 95,
  any rule `r` read at the operand exponents (`onOperands r`: `r`'s floors and subnormal case
  applied to the largest operand exponent, `FDPA.opSubnormalCase`). `AlignRule.atOperands` is
  the exponent source: true for `operand` and `onOperands r`.
  `AlignRule.cap` is the highest exponent a rule can put under `e_ref` beyond `E`.
* `FDPA`: the parameters of one device row (REDESIGN.md section 7.4's record): `L` products per
  fused sum, `F` fractional alignment bits, the alignment rounding `alignRnd`, the reference rule
  `alignRef`, the addend position (`AddendPos.inBlock` or `.late`), `interleave`, `group`, the
  output format `out`, its rounding `outRnd`, `ftzInputs` and `scale`.
* `FDPA.stepVal`: the value of one invocation. `FDPA.blockVal` is one fused block: the addend
  and the exact products of the input pairs, each rounded by `alignRnd` to a multiple of
  `2 ^ (e_ref - F)` (`alignAt`), summed exactly (`alignedSumAt`), and rounded once into `out` by
  `outRnd` (FloatLib's `Model.roundAt`). A late addend (`.late`) is the block at `c = 0`, then
  `c` added to its value with round-to-nearest-even; an interleaved invocation (`.alternate`) is
  two blocks, over the pairs at even and at odd positions, the second accumulating onto the
  first. With `ftzInputs`, a subnormal input is read as zero. `stepVal` does not read `group`
  or `scale`: grouped and block-scaled rows (REDESIGN.md section 7.4's table, B5) wait for their
  semantics, and `FDPA.Simple` requires both to be `none`.
* `FDPA.chainVal`: the invocations over a list of blocks, each accumulating onto the last.
* The tree language `FTree` and the rule `NumRule.fdpa` are in GPUCore/Num/Rule.lean, which
  imports this file.

Readings, printed as such , where this file differs in form from
REDESIGN.md section 7.4's `FDPA.step_error` (v5: `p.step a b c` a word, premises `hin` on finite
inputs and `hout` on a finite result, and the cap term `(L+1) · 2 ^ (p.capOr - p.F)`):

* **R-FDPA-REAL** (the values are reals): `stepVal` is a real, the value of the output word
  whenever that word is finite (FloatLib's `Model.roundAt` has an unbounded exponent range), and
  the accumulator `c` is a real; so the bounds below need neither `hin` nor `hout`. The
  finite-word link is proved in GPUCore/Num/Rows.lean for every FDPA without interleave
  (`FDPA.chainWord_of_inRange`, `FDPA.dot_error_word`: the words of FloatLib's
  `Model.roundReal` are finite with the value `stepVal` wherever no rounding passes `out`'s
  largest finite value); that a device row returns those words, and that its inputs are finite
  words, is **the obligation of the device row** (B5, B112).
* **R-FDPA-CAP** (the cap term): `capTerm rule F` is `2 ^ (cap - F)` for `floor` and
  `floorSubC`, `r`'s for `onOperands r`, and `0` for `maxExp` (and `operand`, which `step_error`
  does not cover). Under
  this model the `maxExp` alignment rounds every addend to a multiple of `2 ^ (E - F)`, `E` the
  largest addend exponent, with no floor above it, so each addend's alignment error is at most
  `2 ^ (E - F) ≤ 2^-F · Σ|x|` and no cap term is needed
  (`two_zpow_ref_sub_le`; audit 91: "Setting the `maxExp` cap term to zero is justified by the
  model"). v5's term `2 ^ (capOr - F)`, read with `capOr = cap.getD d` for any `d`, bounds it
  (`capTerm_le_getD`), and `step_error_capOr` is `step_error` with v5's term.
* **R-FDPA-EXP** (the addend exponent): in `alignedSumAt`, and so in `blockVal` and `chainVal`
  under every rule with `atOperands` false, the exponent of an addend is `⌊log₂ |x|⌋` of its
  exact value, the reading of the exact-product model. A tensor-core fused aligning adder at
  operand exponents gives a product the sum of its factors' exponents instead, each `⌊log₂⌋`
  raised to the least normal exponent of the input format, and the accumulator its `⌊log₂⌋`
  raised to that of `out` (`opExp`; zero has the exponent `max 0 emin`, which no alignment
  reads, since only nonzero addends set `e_ref`). That source is `opExp`, `opAddends`,
  `alignedSumOf`, `FDPA.opBlockVal` and `FDPA.opChainVal`, with the reference exponent the
  largest operand exponent and the addend inside the block; a row selects it by
  `alignRef := .operand`, and then `blockVal` is `opBlockVal` (`blockVal_operand`),
  or by `alignRef := .onOperands r`, and then `blockVal` aligns the read addends at
  `r`'s reference exponent from the largest operand exponent (`alignedSumOfAt`).
  The operand path reads the inputs as the value path does (`FDPA.inVal`; round 95, B112): with
  `ftzInputs` a subnormal input is read as zero, so its product is a zero addend
  (`FDPA.inAddends`, which is `opAddends` without input flush, `FDPA.inAddends_of_ftz`).
* **R-FDPA-SUBC** (`floorSubC`'s subnormal case): at value exponents (`FDPA.subnormalCase`), `c`
  nonzero and below the least normal of `out`, every product below `2^-126`, a zero product
  counted as in the range; at operand exponents (`FDPA.opSubnormalCase`), the same `c`
  and every nonzero read product's operand exponent `opExp a + opExp b` below `-126`, the inputs
  read by `FDPA.inVal` (Khattak and Mikaitis §4.1.2 case (2): "all product exponents are in the
  fp32 subnormal range").
* **R-FDPA-FP8SRC** (the fp8 rows' exponent source, GPUCore/Num/Rows.lean): §4.1 of Khattak and
  Mikaitis states no fp8 factorization test; the note under Table 3 says of all its rows "The
  products remain denormalised in alignment and accummulation, reflected via 2 integer bits", so
  the fp8 rows are `AlignRule.operand` (no floor: the table gives no `e_min` for fp8).

Main statements, for every FDPA, every input format and every input:

* `alignedSumAt_floorSubC_eq`: for `e ≤ eSub` and the subnormal case read at `2 ^ eSub`, v5's
  `floorSubC e eSub` aligns every list where the shift-91 definition (`floor eSub` when `c` is a
  nonzero subnormal, `floor e` otherwise) did; on the table's rows `eSub = −126` and the output is
  binary32, so this is `FDPA.blockVal`'s case. For other parameters the two differ (the test
  module computes audit 91 F6's example).
* `abs_alignedSumAt_sub_le`: an aligned sum of `n` addends misses their exact sum by at most
  `n · (2^-F · Σ|x| + capTerm)`, where `capTerm rule F` is `2 ^ (cap - F)` (`0` for `maxExp`).
* `capTerm_le_getD`: `capTerm rule F ≤ 2 ^ (rule.cap.getD d - F)` for every `d` (R-FDPA-CAP).
* `FDPA.step_error`: for `FDPA.Simple p` (no scale, no input flush, one block, the addend
  inside it, floors at most −126, value exponents) and at most `L` pairs, the value misses
  `c + Σ prods` by at most
  `uOut · |c + Σ prods| + ηOut + (1 + uOut) · ((L+1) · 2^-F · (Σ|prods| + |c|) + (L+1) · capTerm)`,
  with `uOut` and `ηOut` FloatLib's `unitRoundoffIn` and `underflowErrorIn` of `out` and `outRnd`.
  `FDPA.step_error_capOr`: the same with v5's `(L+1) · 2 ^ (capOr - F)`, `capOr` read as
  `p.alignRef.cap.getD d`.
* `FDPA.dot_error`: over `J` blocks of at most `L` pairs from `c`, the chain misses the exact
  dot product plus `c` by at most `((1 + α)^J - 1) · (|c| + Σ|prods| + β / α)`, with
  `α = uOut + (1 + uOut)(L+1)2^-F` (`FDPA.rate`) and `β = ηOut + (1 + uOut)(L+1) capTerm`
  (`FDPA.slack`), by `chain_error`'s induction over the blocks.
* `FDPA.step_error_late`: the late addend (the block at `c = 0`, then a nearest rounding of `c`
  plus its value), by composition with `step_error`. The interleaved pair is below
  (`FDPA.dot_error_alternate`).

At operand exponents (R-FDPA-EXP), for every mode, `F`, input format `fi` and output format `fc`:

* `abs_alignedSumOf_sub_le`: an aligned sum of `n` addends, each with an exponent `e` such that
  `2 ^ e ≤ W` when the addend is nonzero, misses their exact sum by at most `n · 2^-F · W`.
* `abs_alignedSumOf_opAddends_sub_le`: at the operand exponents of `c` and the pairs `ps`, the
  aligned sum misses `c + Σ prods` by at most
  `(|ps| + 1) · 2^-F · (|c| + 2 ^ emin_fc + Σ opWeight a · opWeight b)`, with `opWeight x`
  `|x|` raised to `2 ^ emin_fi`.
* `FDPA.opBlock_error`, `FDPA.opChain_error` and `FDPA.opDot_error`: for every FDPA (only `out`,
  `F`, `alignRnd`, `outRnd` and `L` are read) and blocks of at most `L` pairs, the block misses
  `c + Σ prods` by at most `rate · (|c| + 2 ^ emin_out + Σ opWeight a · opWeight b) + ηOut`, and
  the chain of `J` blocks from `c` misses the exact dot product plus `c` by at most
  `((1 + rate)^J - 1) · (|c| + 2 ^ emin_out + Σ opWeight a · opWeight b + ηOut / rate)`.
* `FDPA.blockVal_operand_flush`, `FDPA.chainVal_operand_flush` and
  `FDPA.dot_error_operand_flush`: for every FDPA with `alignRef = .operand`, with
  or without input flush (and, for the chain, no interleave and the addend inside the block),
  `blockVal` is `opBlockVal` and `chainVal` is `opChainVal` at the flushed inputs (`FDPA.flush`),
  and `chainVal` misses the original inputs' exact dot product by `opDot_error`'s bound over
  their weights plus the flush error `Σ FDPA.flushErr B`. `FDPA.blockVal_operand`,
  `FDPA.chainVal_operand` and `FDPA.dot_error_operand` are these without input flush, where
  `flush` is the identity and the flush error `0`, corollaries.
* `abs_alignedSumOfAt_sub_le`: under every rule, an aligned sum of `n` addends at their own
  exponents misses their exact sum by at most `n · (2^-F · W + capTerm)`.
* `FDPA.block_error`, `FDPA.chain_error_weights` and `FDPA.dot_error_weights` (one
  bound over both exponent sources): for every FDPA without input flush (and, for the chain, no
  interleave and the addend inside the block), at value or operand exponents under every rule,
  the block misses `c + Σ prods` by at most
  `rate · (|c| + 2 ^ emin_out + Σ opWeight a · opWeight b) + slack`, and the chain of `J` blocks
  by at most `((1 + rate)^J - 1) · (|c| + 2 ^ emin_out + Σ opWeight a · opWeight b + slack / rate)`.
  At value exponents `FDPA.dot_error`'s `Σ|prods|` form is tighter; at operand exponents a
  product of subnormal factors can have `2 ^ (opExp a + opExp b)` far above `|a b|`, so only the
  `opWeight` form holds.
* `FDPA.chainVal_alternate` and `FDPA.dot_error_alternate` (B112, the interleaved invocation):
  for every FDPA with `interleave = some .alternate` and the addend inside the block, the chain
  over `Bs` is the chain of the one-block version `{ p with interleave := none }` over
  `FDPA.splitBlocks Bs` (each block replaced by its pairs at even and at odd positions); without
  input flush, at value or operand exponents under every rule, over `J` blocks of at most `2 L`
  pairs it misses `c` plus the exact dot product by at most
  `((1 + rate)^(2 J) - 1) · (|c| + 2 ^ emin_out + Σ opWeight a · opWeight b + slack / rate)`, a
  corollary of `FDPA.dot_error_weights`.
* `FDPA.step_error_late_weights`, `step_error_late_alternate`, `dot_error_late` and
  `dot_error_late_alternate` (B112, the late addend at either exponent source): for every FDPA
  without input flush and with the late addend, at value or operand exponents under every rule,
  one invocation of at most `L` pairs (without interleave) or `2 L` pairs (with
  `interleave = some .alternate`) misses `c + Σ prods` by the nearest rounding's error of `c`
  plus the block's value, the block at `c = 0` within `FDPA.block_error`'s or
  `FDPA.dot_error_alternate`'s bound; over `J` such invocations the chain misses `c` plus the
  exact dot product by at most
  `((1 + α)^J - 1) · (|c| + 2 ^ emin_out + Σ opWeight a · opWeight b + β / α)`, with
  `α = lateRate κ = u + (1 + u) κ` and `β = lateSlack σ = η + (1 + u) σ` (`u` and `η` the
  round-to-nearest unit roundoff and underflow error of `out`), `κ = rate` and `σ = slack`
  without interleave, `κ = (1 + rate)^2 - 1` and `σ = κ · (slack / rate)` with it.
* `fuseRound` (the fused adder's output rounding: toward zero up to the largest finite magnitude
  `M`, then `M`, then the native overflow value): `fuseRound_eq_roundAt`, for every format,
  a finite word with the value `Model.roundAt … .towardZero` up to the largest finite
  magnitude; `isFinite_fuseRound`, finite below `2 ^ (emax + 1)`; for every IEEE format,
  `fuseRound_toReal_of_isFinite`, a finite word always has the toward-zero rounding's value, and
  `fuseRound_eq_nativeOverflow`, an infinity from `2 ^ (emax + 1)` on;
  `toReal_overflowLimit_of_isIEEE`, FloatLib's overflow limit is `2 ^ (emax + 1)`.
* `fuseAcc_ok`: the word-level fused block accumulation `fuseAcc` (over the rationals:
  toward-zero truncation `fuseTrunc`, operand exponents `fuseExp`, the aligned pass `fuseSum`,
  one pass `fuseStep` and the passes `fuseFold`) misses the exact dot product plus `c` by at most
  `((1 + rate)^⌈K/n⌉ - 1) · (Σ opWeight a · opWeight b + |c| + 2 ^ emin_fc + ηOut / rate)` at
  `fuseFDPA fc n p`, for every IEEE accumulator format, input format, `n ≥ 1`, `p` and `K`, as a
  corollary of the bound at either exponent source, `FDPA.dot_error_weights` (B112):
  a finite pass is `FDPA.opBlockVal` at `fuseFDPA fc n p` (`fuseStep_toReal`, through
  `fuseSum_cast` and `fuseRound_toReal_of_isFinite`), a finite fold is `FDPA.opChainVal` over
  `fuseBlocks` (`fuseFold_toReal`), and `fuseFDPA` reads `AlignRule.operand`, so that chain is
  `FDPA.chainVal` (`FDPA.chainVal_operand`) and its cap term is `0`.

The file imports only FloatLib: besides the format catalog and the error analysis, rational
rounding (`Algebraic/Rounding/DirectedEnclosureProof.lean`, `roundRat_eq_roundReal`) and the
overflow boundary (`Rounding/Comparison/Overflow.lean`).

Sources: GPUCoreTest/num/FDPA.lean, section "Sources of the fused accumulation", gives the
front-end definition each operand-exponent and `fuse` definition here restates, with file:line.
-/

@[expose] public section

namespace GPUCore.Num

open FloatLib.Floats.Formats.BinaryInterchange

/-- How an FDPA chooses its reference exponent `e_ref` from the largest exponent `E` of its
nonzero addends (REDESIGN.md section 7.4). -/
inductive AlignRule where
  /-- `e_ref = E`. -/
  | maxExp
  /-- `e_ref = max E e`. -/
  | floor (e : ℤ)
  /-- REDESIGN.md section 7.4: "floor e, and e_ref = eSub when c is a nonzero subnormal and
  every product is in the fp32 subnormal range": `e_ref = eSub` in that case
  (`FDPA.subnormalCase`) and `max E e` otherwise. Measured: (−132, −126) on the A100-class rows
  (A100, A30, A2, L40S, RTX 1000; Khattak and Mikaitis, arXiv 2512.07004v4, §4.1.2 case (2),
  paper.txt:483-486, and §4.1.3-4.1.5) and (−133, −126) on H100, H200, B200 and RTX PRO 6000
  (§4.1.6-4.1.8). Round 91 had `max E eSub` whenever `c` alone was a nonzero subnormal
 ; `alignedSumAt_floorSubC_eq` is the agreement on the table's rows. -/
  | floorSubC (e eSub : ℤ)
  /-- R-FDPA-EXP: `e_ref` is the largest operand exponent `E` of the
  nonzero addends (`opExp`: the accumulator's `⌊log₂ |c|⌋` raised to the least normal exponent
  of `out`, a product's the sum of its factors' `⌊log₂⌋`, each raised to that of the input
  format), not the largest `⌊log₂ |x|⌋` of their values. `FDPA.blockVal` then is
  `FDPA.opBlockVal` (`FDPA.blockVal_operand`); `FDPA.Simple` excludes it, and
  `FDPA.dot_error_operand` is its chain bound. It has the reference exponent of
  `onOperands maxExp`. -/
  | operand
  /-- Audit 94 F1: the rule `r` read at the addends' operand exponents, not at their
  value exponents: `e_ref` is `r`'s reference exponent from the largest operand exponent `E`
  (`opExp`), with `r`'s subnormal case read at operand exponents (`FDPA.opSubnormalCase`). Khattak
  and Mikaitis (arXiv 2512.07004v4) measure products "added in denormalised form" on the V100
  (§4.1.1, paper.txt:420-433), A100 (§4.1.2) and H100 (§4.1.6, paper.txt:598) rows, so
  `onOperands (floorSubC (-132) (-126))` is the A100-class rule and
  `onOperands (floorSubC (-133) (-126))` the Hopper and Blackwell rule. -/
  | onOperands (r : AlignRule)
  deriving DecidableEq, Repr

/-- The reference exponent rule `r` gives from the largest addend exponent `E`, where `cSub`
says the block is in `floorSubC`'s subnormal case (`FDPA.subnormalCase`: the addend a nonzero
subnormal and every product in the binary32 subnormal range). -/
def AlignRule.ref : AlignRule → Bool → ℤ → ℤ
  | .maxExp, _, E => E
  | .floor e, _, E => max E e
  | .floorSubC e eSub, cSub, E => if cSub then eSub else max E e
  | .operand, _, E => E
  | .onOperands r, cSub, E => r.ref cSub E

/-- The highest exponent rule `r` can put under the reference exponent beyond `E`; `none` for
`maxExp` and `operand` (whose `E` is already the largest operand exponent), and `r`'s for
`onOperands r`. -/
def AlignRule.cap : AlignRule → Option ℤ
  | .maxExp => none
  | .floor e => some e
  | .floorSubC e eSub => some (max e eSub)
  | .operand => none
  | .onOperands r => r.cap

/-- The exponent source of a rule: `true` when `e_ref` is read from the addends'
operand exponents (`operand` and `onOperands r`), `false` when from their value exponents. -/
def AlignRule.atOperands : AlignRule → Bool
  | .operand => true
  | .onOperands _ => true
  | _ => false

/-- Where the addend `c` enters: in the fused block with the products, or after it, added to
the block's rounded value (REDESIGN.md section 7.4). -/
inductive AddendPos where
  | inBlock
  | late
  deriving DecidableEq, Repr

/-- How one invocation is split into blocks: `alternate` is two blocks, over the pairs at even
and at odd positions. -/
inductive Interleave where
  | alternate
  deriving DecidableEq, Repr

/-- The block scaling of a block-scaled row: the number of elements per scale and the scale
format. Its semantics waits for B5. -/
structure BlockScale where
  size : ℕ
  scaleFormat : FloatFormat

/-- One FDPA device row: REDESIGN.md section 7.4's parameters. -/
structure FDPA where
  /-- Products per fused sum (`N_FMA`). -/
  L : ℕ
  /-- Fractional alignment bits. -/
  F : ℕ
  /-- The rounding of each addend to a multiple of `2 ^ (e_ref - F)`: truncation on every
  measured NVIDIA row. -/
  alignRnd : Model.IEEERoundingMode
  alignRef : AlignRule
  addend : AddendPos
  interleave : Option Interleave
  group : Option ℕ
  out : FloatFormat
  /-- The rounding into `out`: truncation for fp32 outputs on NVIDIA, round-to-nearest-even for
  fp16 outputs and on CDNA3. -/
  outRnd : Model.IEEERoundingMode
  ftzInputs : Bool
  scale : Option BlockScale

/-- The class `FDPA.step_error` covers: no block scale, no input flush, one block (no interleave,
no group), the addend inside the block, alignment floors at most −126, and the addends' value
exponents (`AlignRule.atOperands` false; the bound at either source is `FDPA.dot_error_weights`,
and `FDPA.dot_error_operand` that of `AlignRule.operand`). -/
def FDPA.Simple (p : FDPA) : Prop :=
  p.scale = none ∧ p.ftzInputs = false ∧ p.interleave = none ∧ p.group = none ∧
    p.addend = .inBlock ∧ (∀ e ∈ p.alignRef.cap, e ≤ -126) ∧ p.alignRef.atOperands = false

/-! ## Alignment -/

/-- The integer that the rounding mode `m` gives the real `x`: truncation, floor, ceiling and
away from zero for the directed modes, and the nearest integer, ties to even or away from zero,
for the two nearest modes. -/
noncomputable def alignInt : Model.IEEERoundingMode → ℝ → ℤ
  | .towardZero, x => if 0 ≤ x then ⌊x⌋ else ⌈x⌉
  | .down, x => ⌊x⌋
  | .up, x => ⌈x⌉
  | .away, x => if 0 ≤ x then ⌈x⌉ else ⌊x⌋
  | .nearest, x => if Int.fract x = 1 / 2 then (if Even ⌊x⌋ then ⌊x⌋ else ⌈x⌉) else round x
  | .nearestAway, x =>
      if Int.fract x = 1 / 2 then (if 0 ≤ x then ⌈x⌉ else ⌊x⌋) else round x

/-- `x` rounded by `m` to a multiple of `2 ^ e`. -/
noncomputable def alignAt (m : Model.IEEERoundingMode) (e : ℤ) (x : ℝ) : ℝ :=
  (alignInt m (x / 2 ^ e) : ℝ) * 2 ^ e

/-- The largest exponent `⌊log₂ |x|⌋` of a nonzero addend of `xs`; `none` when every addend is
zero. -/
noncomputable def topExp (xs : List ℝ) : Option ℤ :=
  ((xs.filter (· ≠ 0)).map fun x => Int.log 2 |x|).max?

/-- The aligned sum of the addends `xs`: each rounded by `m` to a multiple of
`2 ^ (e_ref - F)`, `e_ref` the reference exponent `rule` gives (with `cSub` its subnormal-addend
flag), and summed exactly; `0` when every addend is zero. -/
noncomputable def alignedSumAt (m : Model.IEEERoundingMode) (F : ℕ) (rule : AlignRule)
    (cSub : Bool) (xs : List ℝ) : ℝ :=
  match topExp xs with
  | none => 0
  | some E => (xs.map fun x => alignAt m (rule.ref cSub E - F) x).sum

/-- The cap term of `rule` at `F` fractional bits: `2 ^ (cap - F)`, and `0` for `maxExp`. -/
noncomputable def capTerm (rule : AlignRule) (F : ℕ) : ℝ :=
  match rule.cap with
  | none => 0
  | some e => 2 ^ (e - F)

theorem capTerm_nonneg (rule : AlignRule) (F : ℕ) : 0 ≤ capTerm rule F := by
  unfold capTerm
  split
  · exact le_rfl
  · positivity

/-- **REDESIGN.md section 7.4's cap term bounds `capTerm`** (reading R-FDPA-CAP, in the module
docstring): v5's `step_error` adds `(L+1) · 2 ^ (capOr - F)` for every rule. With `capOr` read as
the rule's cap, or any exponent `d` for `maxExp` and `operand`, which have none, `capTerm rule F`
is at most `2 ^ (capOr - F)`: equal to it for `floor` and `floorSubC`, `0` for `maxExp` and
`operand`, and `r`'s for `onOperands r`. -/
theorem capTerm_le_getD (rule : AlignRule) (F : ℕ) (d : ℤ) :
    capTerm rule F ≤ 2 ^ (rule.cap.getD d - F) := by
  unfold capTerm
  cases h : rule.cap with
  | none => simp only [Option.getD_none]; positivity
  | some e => simp only [Option.getD_some, le_refl]

/-- Every mode's integer is within `1` of `x`. -/
theorem abs_alignInt_sub_le (m : Model.IEEERoundingMode) (x : ℝ) :
    |(alignInt m x : ℝ) - x| ≤ 1 := by
  have hf : |((⌊x⌋ : ℤ) : ℝ) - x| ≤ 1 := by
    rw [abs_le]; constructor <;> linarith [Int.floor_le x, Int.lt_floor_add_one x]
  have hc : |((⌈x⌉ : ℤ) : ℝ) - x| ≤ 1 := by
    rw [abs_le]; constructor <;> linarith [Int.le_ceil x, Int.ceil_lt_add_one x]
  have hr : |((round x : ℤ) : ℝ) - x| ≤ 1 := by
    rw [abs_sub_comm]; exact (abs_sub_round x).trans (by norm_num)
  cases m <;> simp only [alignInt] <;> first | assumption | (split_ifs <;> assumption)

/-- Rounding to a multiple of `2 ^ e` moves `x` by at most `2 ^ e`, in every mode. -/
theorem abs_alignAt_sub_le (m : Model.IEEERoundingMode) (e : ℤ) (x : ℝ) :
    |alignAt m e x - x| ≤ 2 ^ e := by
  have hq : (0 : ℝ) < 2 ^ e := zpow_pos (by norm_num) e
  have h := abs_alignInt_sub_le m (x / 2 ^ e)
  have he : alignAt m e x - x = ((alignInt m (x / 2 ^ e) : ℝ) - x / 2 ^ e) * 2 ^ e := by
    unfold alignAt; rw [sub_mul, div_mul_cancel₀ x hq.ne']
  rw [he, abs_mul, abs_of_pos hq]
  exact mul_le_of_le_one_left hq.le h

private theorem abs_sum_alignAt_sub_le (m : Model.IEEERoundingMode) (e : ℤ) (xs : List ℝ) :
    |(xs.map fun x => alignAt m e x).sum - xs.sum| ≤ xs.length * 2 ^ e := by
  induction xs with
  | nil => simp
  | cons y ys ih =>
    simp only [List.map_cons, List.sum_cons, List.length_cons, Nat.cast_succ]
    calc |alignAt m e y + (ys.map fun x => alignAt m e x).sum - (y + ys.sum)|
        = |(alignAt m e y - y) + ((ys.map fun x => alignAt m e x).sum - ys.sum)| := by
          congr 1; ring
      _ ≤ |alignAt m e y - y| + |(ys.map fun x => alignAt m e x).sum - ys.sum| := abs_add_le _ _
      _ ≤ 2 ^ e + ys.length * 2 ^ e := add_le_add (abs_alignAt_sub_le m e y) ih
      _ = (ys.length + 1) * 2 ^ e := by ring

private theorem sum_abs_nonneg (xs : List ℝ) : 0 ≤ (xs.map (|·|)).sum :=
  List.sum_nonneg fun y hy => by
    obtain ⟨z, -, rfl⟩ := List.mem_map.mp hy
    exact abs_nonneg z

private theorem abs_le_sum_abs {xs : List ℝ} {x : ℝ} (hx : x ∈ xs) :
    |x| ≤ (xs.map (|·|)).sum := by
  induction xs with
  | nil => simp at hx
  | cons y ys ih =>
    simp only [List.map_cons, List.sum_cons]
    rcases List.mem_cons.mp hx with rfl | h
    · linarith [sum_abs_nonneg ys]
    · linarith [ih h, abs_nonneg y]

private theorem abs_sum_le_sum_abs' (xs : List ℝ) : |xs.sum| ≤ (xs.map (|·|)).sum := by
  induction xs with
  | nil => simp
  | cons y ys ih =>
    simp only [List.map_cons, List.sum_cons]
    exact (abs_add_le _ _).trans (by linarith)

private theorem two_zpow_max_sub_le (E g c : ℤ) (F : ℕ) (hg : g ≤ c) :
    (2 : ℝ) ^ (max E g - F) ≤ 2 ^ (-(F : ℤ)) * 2 ^ E + 2 ^ (c - F) := by
  have h1 : (2 : ℝ) ^ (-(F : ℤ)) * 2 ^ E = 2 ^ (E - F) := by
    rw [← zpow_add₀ two_ne_zero]; congr 1; ring
  rw [h1]
  rcases le_total E g with h | h
  · rw [max_eq_right h]
    have : (2 : ℝ) ^ (g - F) ≤ 2 ^ (c - F) := zpow_le_zpow_right₀ (by norm_num) (by omega)
    have : (0 : ℝ) ≤ 2 ^ (E - F) := by positivity
    linarith
  · rw [max_eq_left h]
    have : (0 : ℝ) < 2 ^ (c - F) := by positivity
    linarith

/-- The alignment unit `2 ^ (e_ref - F)` is at most `2^-F · 2^E` plus the cap term. -/
theorem two_zpow_ref_sub_le (rule : AlignRule) (cSub : Bool) (E : ℤ) (F : ℕ) :
    (2 : ℝ) ^ (rule.ref cSub E - F) ≤ 2 ^ (-(F : ℤ)) * 2 ^ E + capTerm rule F := by
  induction rule with
  | onOperands r ih => simpa only [AlignRule.ref, capTerm, AlignRule.cap] using ih
  | maxExp | operand =>
    simp only [AlignRule.ref, capTerm, AlignRule.cap, add_zero]
    rw [← zpow_add₀ two_ne_zero]; apply le_of_eq; congr 1; ring
  | floor e => exact two_zpow_max_sub_le E e e F le_rfl
  | floorSubC e eSub =>
    simp only [AlignRule.ref, capTerm, AlignRule.cap]
    split_ifs
    · have h1 : (2 : ℝ) ^ (eSub - F) ≤ 2 ^ (max e eSub - F) :=
        zpow_le_zpow_right₀ (by norm_num) (by omega)
      have h2 : (0 : ℝ) ≤ 2 ^ (-(F : ℤ)) * 2 ^ E := by positivity
      linarith
    · exact two_zpow_max_sub_le E e _ F (le_max_left _ _)

/-- **An aligned sum misses the exact sum by at most `n · (2^-F · Σ|x| + capTerm)`**, for every
mode, every `F`, every rule and every list of `n` addends. -/
theorem abs_alignedSumAt_sub_le (m : Model.IEEERoundingMode) (F : ℕ) (rule : AlignRule)
    (cSub : Bool) (xs : List ℝ) :
    |alignedSumAt m F rule cSub xs - xs.sum| ≤
      xs.length * (2 ^ (-(F : ℤ)) * (xs.map (|·|)).sum + capTerm rule F) := by
  have hB : 0 ≤ 2 ^ (-(F : ℤ)) * (xs.map (|·|)).sum + capTerm rule F :=
    add_nonneg (mul_nonneg (by positivity) (sum_abs_nonneg xs)) (capTerm_nonneg rule F)
  unfold alignedSumAt topExp
  split
  · rename_i hn
    have hnil : (xs.filter (· ≠ 0)).map (fun x => Int.log 2 |x|) = [] :=
      List.max?_eq_none_iff.mp hn
    have hz : xs.sum = 0 := by
      apply List.sum_eq_zero
      intro v hv
      by_contra hne
      have hm : Int.log 2 |v| ∈ (xs.filter (· ≠ 0)).map (fun x => Int.log 2 |x|) :=
        List.mem_map.mpr ⟨v, List.mem_filter.mpr ⟨hv, by simpa using hne⟩, rfl⟩
      rw [hnil] at hm
      simp at hm
    rw [hz, sub_zero, abs_zero]
    exact mul_nonneg (Nat.cast_nonneg _) hB
  · rename_i E hE
    obtain ⟨x, hx, hxE⟩ := List.mem_map.mp (List.max?_mem hE)
    have hx' := List.mem_filter.mp hx
    have hx0 : x ≠ 0 := by simpa using hx'.2
    have h2 : (2 : ℝ) ^ E ≤ (xs.map (|·|)).sum := by
      rw [← hxE]
      have hl := Int.zpow_log_le_self (R := ℝ) (b := 2) (by norm_num) (abs_pos.mpr hx0)
      push_cast at hl
      exact hl.trans (abs_le_sum_abs hx'.1)
    calc _ ≤ (xs.length : ℝ) * (2 : ℝ) ^ (rule.ref cSub E - F) := abs_sum_alignAt_sub_le m _ xs
      _ ≤ _ := by
        gcongr
        exact (two_zpow_ref_sub_le rule cSub E F).trans (by gcongr)

private theorem log_le_of_topExp {xs : List ℝ} {E : ℤ} (hE : topExp xs = some E) {x : ℝ}
    (hx : x ∈ xs) (hx0 : x ≠ 0) : Int.log 2 |x| ≤ E :=
  (List.max?_le_iff hE).1 le_rfl _
    (List.mem_map.mpr ⟨x, List.mem_filter.mpr ⟨hx, by simpa using hx0⟩, rfl⟩)

private theorem exists_of_topExp {xs : List ℝ} {E : ℤ} (hE : topExp xs = some E) :
    ∃ x ∈ xs, x ≠ 0 ∧ Int.log 2 |x| = E := by
  obtain ⟨x, hx, hxE⟩ := List.mem_map.mp (List.max?_mem hE)
  have hx' := List.mem_filter.mp hx
  exact ⟨x, hx'.1, by simpa using hx'.2, hxE⟩

/-- **Agreement with the shift-91 `floorSubC`**. For every mode, every `F`, every
`e ≤ eSub`, every addend `c` and every list of products, with the subnormal case read at
`2 ^ eSub` (`c` nonzero and below it, every product below it), `floorSubC e eSub` aligns
`c :: prods` as the shift-91 definition did: as `floor eSub` when `c` is nonzero and below
`2 ^ eSub`, and as `floor e` otherwise. On REDESIGN.md section 7.4's rows `eSub = −126` and the
output is binary32, whose least normal is `2^-126`, so the case is `FDPA.subnormalCase`. -/
theorem alignedSumAt_floorSubC_eq (m : Model.IEEERoundingMode) (F : ℕ) {e eSub : ℤ}
    (he : e ≤ eSub) (c : ℝ) (prods : List ℝ) :
    alignedSumAt m F (.floorSubC e eSub)
        (decide ((c ≠ 0 ∧ |c| < 2 ^ eSub) ∧ ∀ x ∈ prods, |x| < (2 : ℝ) ^ eSub)) (c :: prods) =
      alignedSumAt m F (.floor (if c ≠ 0 ∧ |c| < 2 ^ eSub then eSub else e)) false
        (c :: prods) := by
  have h2 : (1 : ℕ) < 2 := by norm_num
  have key : ∀ E, topExp (c :: prods) = some E →
      (AlignRule.floorSubC e eSub).ref
          (decide ((c ≠ 0 ∧ |c| < 2 ^ eSub) ∧ ∀ x ∈ prods, |x| < (2 : ℝ) ^ eSub)) E =
        (AlignRule.floor (if c ≠ 0 ∧ |c| < 2 ^ eSub then eSub else e)).ref false E := by
    intro E hE
    simp only [AlignRule.ref]
    by_cases hc : c ≠ 0 ∧ |c| < 2 ^ eSub
    · rw [ite_eq_left hc]
      by_cases hp : ∀ x ∈ prods, |x| < (2 : ℝ) ^ eSub
      · rw [ite_eq_left (decide_eq_true ⟨hc, hp⟩)]
        obtain ⟨x, hx, hx0, hxE⟩ := exists_of_topExp hE
        have hlt : |x| < (2 : ℝ) ^ eSub := by
          rcases List.mem_cons.mp hx with rfl | h
          · exact hc.2
          · exact hp x h
        have := (Int.lt_zpow_iff_log_lt h2 (abs_pos.mpr hx0)).1 (by exact_mod_cast hlt)
        omega
      · rw [ite_eq_right (by simp only [decide_eq_true_eq]; tauto)]
        push Not at hp
        obtain ⟨x, hx, hxe⟩ := hp
        have h0 : (0 : ℝ) < 2 ^ eSub := by positivity
        have hpos : (0 : ℝ) < |x| := lt_of_lt_of_le h0 hxe
        have h1 := (Int.zpow_le_iff_le_log h2 hpos).1 (by exact_mod_cast hxe)
        have h3 := log_le_of_topExp hE (List.mem_cons_of_mem _ hx) (abs_pos.mp hpos)
        omega
    · rw [ite_eq_right hc, ite_eq_right (by simp only [decide_eq_true_eq]; tauto)]
  unfold alignedSumAt
  rcases hE : topExp (c :: prods) with _ | E
  · rfl
  · simp only [key E hE]

private theorem round_compose {r s X u η B : ℝ} (hu : 0 ≤ u) (hr : |r - s| ≤ u * |s| + η)
    (hs : |s - X| ≤ B) : |r - X| ≤ u * |X| + η + (1 + u) * B := by
  have h1 := abs_sub_le r s X
  have h2 : |s| ≤ |X| + |s - X| := by
    have := abs_add_le (s - X) X
    rw [sub_add_cancel] at this
    linarith
  have h3 := mul_le_mul_of_nonneg_left h2 hu
  have h4 := mul_le_mul_of_nonneg_left hs hu
  linarith

private theorem chain_step {E E' D W u η κ C a b t M α β : ℝ} (hu : 0 ≤ u) (hκ : 0 ≤ κ)
    (hα : α = u + (1 + u) * κ) (hβ : β = η + (1 + u) * C) (hαM : α * M = α * W + β)
    (e0 : E ≤ E' + D) (es : E' ≤ u * a + η + (1 + u) * (κ * b + C))
    (ha : a ≤ W + D) (hb : b ≤ W + D) (hD : D ≤ (t - 1) * M) :
    E ≤ ((1 + α) * t - 1) * M := by
  have f3 := mul_le_mul_of_nonneg_left ha hu
  have f4 := mul_le_mul_of_nonneg_left hb hκ
  have f5 := mul_le_mul_of_nonneg_left f4 (by linarith : (0 : ℝ) ≤ 1 + u)
  have h1α : 0 ≤ 1 + α := by rw [hα]; positivity
  have f6 := mul_le_mul_of_nonneg_left hD h1α
  subst hα hβ
  linarith

/-! ## The FDPA step -/

/-! ## Operand exponents (R-FDPA-EXP)

A tensor-core fused aligning adder at operand exponents gives each addend an exponent of its
own instead of `⌊log₂ |x|⌋` of its exact value: the accumulator `c` of format `fc` gets
`opExp fc c`, `⌊log₂ |c|⌋` raised to `fc`'s least normal exponent, and the product of a pair of
words of format `fi` gets the sum of its factors' `opExp fi`. Its reference exponent is the
largest of these over the nonzero addends. A row selects this source by
`alignRef := .operand` or `alignRef := .onOperands r`; `alignedSumAt` reads only the addends'
values, so `FDPA.blockVal` reads `alignedSumOfAt` over `FDPA.inAddends` (the read addends,
`opAddends` without input flush) under those rules, with `r`'s reference exponent and floors
applied to the largest operand exponent. -/

/-- The exponent an aligning adder gives the value `x` of format `f`: `⌊log₂ |x|⌋`, raised to
`f`'s least normal exponent, so every nonzero subnormal gets the least normal exponent. Zero gets
`max 0 emin` (Mathlib's `Int.log 2 0` is `0`): `0` for the formats with `emin ≤ 0`, binary32's
`opExp binary32 0 = 0` among them, not the least normal exponent. No alignment reads it, since
`topExpOf` skips zero addends. -/
noncomputable def opExp (f : FloatFormat) (x : ℝ) : ℤ :=
  max (Int.log 2 |x|) f.minNormalExponent

/-- The magnitude of a word `x` of format `f` at its operand exponent: `|x|`, raised to `f`'s
least normal number `2 ^ emin`. -/
noncomputable def opWeight {f : FloatFormat} (x : Model f) : ℝ :=
  max |x.toReal| ((2 : ℝ) ^ f.minNormalExponent)

/-- The addends of one block with their operand exponents: the accumulator value `c` with
`opExp fc c`, then each pair's exact product with the sum of its factors' exponents `opExp fi`
(a word that is not finite has the value `0`). -/
noncomputable def opAddends (fc : FloatFormat) {fi : FloatFormat} (c : ℝ)
    (ps : List (Model fi × Model fi)) : List (ℝ × ℤ) :=
  (c, opExp fc c) :: ps.map fun q =>
    (q.1.toReal * q.2.toReal, opExp fi q.1.toReal + opExp fi q.2.toReal)

/-- The largest exponent of a nonzero addend of `xs`, each addend a value and its exponent;
`none` when every addend is zero. -/
noncomputable def topExpOf (xs : List (ℝ × ℤ)) : Option ℤ :=
  ((xs.filter (·.1 ≠ 0)).map (·.2)).max?

/-- The aligned sum of the addends `xs` at their own exponents: each value rounded by `m` to a
multiple of `2 ^ (E - F)`, `E = topExpOf xs`, and summed exactly; `0` when every addend is zero.
At `m = .towardZero` this is the fused adder's aligned pass over the reals (`fuseSum_cast`). -/
noncomputable def alignedSumOf (m : Model.IEEERoundingMode) (F : ℕ) (xs : List (ℝ × ℤ)) : ℝ :=
  match topExpOf xs with
  | none => 0
  | some E => (xs.map fun x => alignAt m (E - F) x.1).sum

/-- The aligned sum of the addends `xs` at their own exponents under the rule `rule`: each value
rounded by `m` to a multiple of `2 ^ (e_ref - F)`, `e_ref = rule.ref cSub E` from the largest
exponent `E = topExpOf xs` of a nonzero addend (with `cSub` the subnormal-addend flag), and summed
exactly; `0` when every addend is zero. Under `maxExp` and `operand` it is `alignedSumOf`
(`alignedSumOfAt_operand`). -/
noncomputable def alignedSumOfAt (m : Model.IEEERoundingMode) (F : ℕ) (rule : AlignRule)
    (cSub : Bool) (xs : List (ℝ × ℤ)) : ℝ :=
  match topExpOf xs with
  | none => 0
  | some E => (xs.map fun x => alignAt m (rule.ref cSub E - F) x.1).sum

/-- For every mode, `F`, flag and list of addends with exponents, `alignedSumOfAt` under
`AlignRule.operand` is `alignedSumOf`. -/
theorem alignedSumOfAt_operand (m : Model.IEEERoundingMode) (F : ℕ) (cSub : Bool)
    (xs : List (ℝ × ℤ)) : alignedSumOfAt m F .operand cSub xs = alignedSumOf m F xs := rfl

namespace FDPA

/-- The value an FDPA reads from the input word `x`: zero when `ftzInputs` and `x` is
subnormal, and `x`'s value otherwise. -/
noncomputable def inVal (p : FDPA) {fi : FloatFormat} (x : Model fi) : ℝ :=
  if p.ftzInputs = true ∧ |x.toReal| < Model.minNormalAt fi then 0 else x.toReal

/-- The exact products of the pairs `ps`. -/
noncomputable def exactProds {fi : FloatFormat} (ps : List (Model fi × Model fi)) : List ℝ :=
  ps.map fun q => q.1.toReal * q.2.toReal

/-- `floorSubC`'s subnormal case (REDESIGN.md section 7.4: "c is a nonzero subnormal and every
product is in the fp32 subnormal range"), printed as reading R-FDPA-SUBC: `c` is nonzero and
below the least normal of the output format, and every product is below `2^-126`, binary32's
least normal; a zero product counts as in the range. -/
noncomputable def subnormalCase (p : FDPA) (c : ℝ) (prods : List ℝ) : Bool :=
  decide ((c ≠ 0 ∧ |c| < Model.minNormalAt p.out) ∧ ∀ x ∈ prods, |x| < (2 : ℝ) ^ (-126 : ℤ))

/-- `floorSubC`'s subnormal case at operand exponents, printed as reading
R-FDPA-SUBC: `c` is nonzero and below the least normal of the output format, and every pair
of `ps` has a zero read product or the operand exponent `opExp fi a + opExp fi b` of its read
product below `-126`, binary32's least normal exponent (Khattak and Mikaitis §4.1.2 case (2),
paper.txt:483-484: "all product exponents are in the fp32 subnormal range"), the inputs read by
`inVal` (B112). -/
noncomputable def opSubnormalCase (p : FDPA) {fi : FloatFormat} (c : ℝ)
    (ps : List (Model fi × Model fi)) : Bool :=
  decide ((c ≠ 0 ∧ |c| < Model.minNormalAt p.out) ∧ ∀ q ∈ ps,
    p.inVal q.1 * p.inVal q.2 = 0 ∨ opExp fi (p.inVal q.1) + opExp fi (p.inVal q.2) < -126)

/-- The addends of one block at their operand exponents with the inputs read by `inVal` (shift
95, B112: `ftzInputs` on the operand path): the accumulator value `c` with `opExp out c`, then
each pair's read product with the sum of its read factors' exponents `opExp fi`. A flushed input
reads `0`, so its product is a zero addend, which no alignment reads. -/
noncomputable def inAddends (p : FDPA) {fi : FloatFormat} (c : ℝ)
    (ps : List (Model fi × Model fi)) : List (ℝ × ℤ) :=
  (c, opExp p.out c) :: ps.map fun q =>
    (p.inVal q.1 * p.inVal q.2, opExp fi (p.inVal q.1) + opExp fi (p.inVal q.2))

/-- **Without input flush the read addends are the operand addends**: for every FDPA with
`ftzInputs = false`, every input format, every `c` and every list of pairs, `inAddends` is
`opAddends out`. -/
theorem inAddends_of_ftz (p : FDPA) (hftz : p.ftzInputs = false) {fi : FloatFormat} (c : ℝ)
    (ps : List (Model fi × Model fi)) : p.inAddends c ps = opAddends p.out c ps := by
  simp [inAddends, opAddends, inVal, hftz]

/-- One fused block from the accumulator value `c` over the pairs `ps`: the aligned sum of `c`
and the products of the read inputs, at the reference exponent of `alignRef` with the subnormal
case `subnormalCase`, rounded once into `out` by `outRnd`. When `alignRef.atOperands`
(`AlignRule.operand` and `AlignRule.onOperands r`) the aligned sum is `alignedSumOfAt` over
`inAddends c ps`, the read addends at their operand exponents (`opAddends out c ps` without input
flush, `inAddends_of_ftz`) with the subnormal case `opSubnormalCase`. -/
noncomputable def blockVal (p : FDPA) {fi : FloatFormat} (c : ℝ)
    (ps : List (Model fi × Model fi)) : ℝ :=
  Model.roundAt p.out
    (if p.alignRef.atOperands then
      alignedSumOfAt p.alignRnd p.F p.alignRef (p.opSubnormalCase c ps) (p.inAddends c ps)
    else alignedSumAt p.alignRnd p.F p.alignRef
      (p.subnormalCase c (ps.map fun q => p.inVal q.1 * p.inVal q.2))
      (c :: ps.map fun q => p.inVal q.1 * p.inVal q.2)) p.outRnd

/-- The pairs at even positions and at odd positions of `ps`. -/
def evenOddSplit {α : Type} : List α → List α × List α
  | [] => ([], [])
  | x :: xs => (x :: (evenOddSplit xs).2, (evenOddSplit xs).1)

/-- The value of one invocation from the accumulator value `c` over the pairs `ps`. -/
noncomputable def stepVal (p : FDPA) {fi : FloatFormat} (c : ℝ)
    (ps : List (Model fi × Model fi)) : ℝ :=
  let run : ℝ → ℝ := fun c' => match p.interleave with
    | none => p.blockVal c' ps
    | some .alternate => p.blockVal (p.blockVal c' (evenOddSplit ps).1) (evenOddSplit ps).2
  match p.addend with
  | .inBlock => run c
  | .late => Model.roundAt p.out (c + run 0) .nearest

/-- The invocations over the blocks `Bs` from the accumulator value `c`, each accumulating onto
the last. -/
noncomputable def chainVal (p : FDPA) {fi : FloatFormat} :
    ℝ → List (List (Model fi × Model fi)) → ℝ
  | c, [] => c
  | c, B :: Bs => p.chainVal (p.stepVal c B) Bs

/-- The unit roundoff of the output rounding. -/
noncomputable def uOut (p : FDPA) : ℝ := Model.unitRoundoffIn p.out p.outRnd

/-- The underflow allowance of the output rounding. -/
noncomputable def ηOut (p : FDPA) : ℝ := Model.underflowErrorIn p.out p.outRnd

/-- The per-block rate `α = uOut + (1 + uOut)(L+1)2^-F` of `dot_error`. -/
noncomputable def rate (p : FDPA) : ℝ :=
  p.uOut + (1 + p.uOut) * ((p.L + 1) * 2 ^ (-(p.F : ℤ)))

/-- The per-block absolute term `β = ηOut + (1 + uOut)(L+1) capTerm` of `dot_error`. -/
noncomputable def slack (p : FDPA) : ℝ :=
  p.ηOut + (1 + p.uOut) * ((p.L + 1) * capTerm p.alignRef p.F)

theorem uOut_pos (p : FDPA) : 0 < p.uOut := Model.unitRoundoffIn_pos _ _

theorem rate_pos (p : FDPA) : 0 < p.rate := by
  have := p.uOut_pos
  unfold rate
  positivity

/-- **The one-block error bound** (REDESIGN.md section 7.4's `FDPA.step_error`), for every
`FDPA.Simple` FDPA, every input format, every accumulator value `c` and every list of at most
`L` pairs. -/
theorem step_error (p : FDPA) (hp : p.Simple) {fi : FloatFormat} (c : ℝ)
    (ps : List (Model fi × Model fi)) (hL : ps.length ≤ p.L) :
    |p.stepVal c ps - (c + (exactProds ps).sum)|
      ≤ p.uOut * |c + (exactProds ps).sum| + p.ηOut
        + (1 + p.uOut) * ((p.L + 1) * 2 ^ (-(p.F : ℤ)) * (((exactProds ps).map (|·|)).sum + |c|)
                          + (p.L + 1) * capTerm p.alignRef p.F) := by
  unfold Simple at hp
  obtain ⟨-, hftz, hil, -, had, -, hop⟩ := hp
  have hread : (ps.map fun q => p.inVal q.1 * p.inVal q.2) = exactProds ps := by
    simp [inVal, exactProds, hftz]
  have hstep : p.stepVal c ps = Model.roundAt p.out
      (alignedSumAt p.alignRnd p.F p.alignRef (p.subnormalCase c (exactProds ps))
        (c :: exactProds ps)) p.outRnd := by
    simp only [stepVal, hil, had, blockVal, hop, Bool.false_eq_true, ite_false, hread]
  rw [hstep]
  have h := abs_alignedSumAt_sub_le p.alignRnd p.F p.alignRef
    (p.subnormalCase c (exactProds ps)) (c :: exactProds ps)
  simp only [List.map_cons, List.sum_cons, List.length_cons, Nat.cast_succ] at h
  have hlen : (exactProds ps).length = ps.length := by simp [exactProds]
  have hB : 0 ≤ 2 ^ (-(p.F : ℤ)) * (|c| + ((exactProds ps).map (|·|)).sum)
      + capTerm p.alignRef p.F :=
    add_nonneg (mul_nonneg (by positivity) (add_nonneg (abs_nonneg c) (sum_abs_nonneg _)))
      (capTerm_nonneg _ _)
  have hn : ((exactProds ps).length : ℝ) + 1 ≤ p.L + 1 := by
    rw [hlen]; exact_mod_cast Nat.succ_le_succ hL
  have hs := h.trans (mul_le_mul_of_nonneg_right hn hB)
  refine (round_compose (u := p.uOut) (η := p.ηOut) p.uOut_pos.le
    (Model.abs_roundAt_sub_le_mode p.out _ p.outRnd) hs).trans (le_of_eq ?_)
  ring

/-- **`step_error` with REDESIGN.md section 7.4's cap term**: the bound of `step_error` with
`(L+1) · 2 ^ (capOr - F)` for `(L+1) · capTerm`, `capOr` read as `p.alignRef.cap.getD d` for any
`d` (reading R-FDPA-CAP, `capTerm_le_getD`). -/
theorem step_error_capOr (p : FDPA) (hp : p.Simple) {fi : FloatFormat} (c : ℝ)
    (ps : List (Model fi × Model fi)) (hL : ps.length ≤ p.L) (d : ℤ) :
    |p.stepVal c ps - (c + (exactProds ps).sum)|
      ≤ p.uOut * |c + (exactProds ps).sum| + p.ηOut
        + (1 + p.uOut) * ((p.L + 1) * 2 ^ (-(p.F : ℤ)) * (((exactProds ps).map (|·|)).sum + |c|)
                          + (p.L + 1) * 2 ^ (p.alignRef.cap.getD d - p.F)) := by
  refine (p.step_error hp c ps hL).trans ?_
  have h1 : 0 ≤ 1 + p.uOut := by linarith [p.uOut_pos]
  have h2 : (0 : ℝ) ≤ p.L + 1 := by positivity
  have h3 := mul_le_mul_of_nonneg_left (capTerm_le_getD p.alignRef p.F d) h2
  have h4 := mul_le_mul_of_nonneg_left (add_le_add_left h3
    ((p.L + 1) * 2 ^ (-(p.F : ℤ)) * (((exactProds ps).map (|·|)).sum + |c|))) h1
  linarith

/-- The chain bound from any accumulated error: started `j` blocks in, with error at most
`((1 + α)^j - 1) · M`, the chain over `Bs` ends within `((1 + α)^(j + |Bs|) - 1) · M`, where
`M = W + β / α` and `W` bounds the running exact value plus the magnitudes still to come. -/
theorem chain_error (p : FDPA) (hp : p.Simple) {fi : FloatFormat} {W : ℝ} :
    ∀ (Bs : List (List (Model fi × Model fi))) (r x : ℝ) (j : ℕ), (∀ B ∈ Bs, B.length ≤ p.L) →
      |r - x| ≤ ((1 + p.rate) ^ j - 1) * (W + p.slack / p.rate) →
      |x| + (Bs.map fun B => ((exactProds B).map (|·|)).sum).sum ≤ W →
      |p.chainVal r Bs - (x + (Bs.map fun B => (exactProds B).sum).sum)| ≤
        ((1 + p.rate) ^ (j + Bs.length) - 1) * (W + p.slack / p.rate)
  | [], r, x, j, _, hD, _ => by simpa [chainVal] using hD
  | B :: Bs, r, x, j, hL, hD, hW => by
    simp only [chainVal, List.map_cons, List.sum_cons, List.length_cons] at hW ⊢
    have hR : 0 ≤ (Bs.map fun B => ((exactProds B).map (|·|)).sum).sum :=
      List.sum_nonneg fun y hy => by
        obtain ⟨B', -, rfl⟩ := List.mem_map.mp hy
        exact sum_abs_nonneg _
    have hPQ : |(exactProds B).sum| ≤ ((exactProds B).map (|·|)).sum := abs_sum_le_sum_abs' _
    have e0 := abs_sub_le (p.stepVal r B) (r + (exactProds B).sum) (x + (exactProds B).sum)
    rw [show r + (exactProds B).sum - (x + (exactProds B).sum) = r - x by ring] at e0
    have ha : |r + (exactProds B).sum| ≤ W + |r - x| := by
      have e1 := abs_add_le (r - x) (x + (exactProds B).sum)
      rw [show r - x + (x + (exactProds B).sum) = r + (exactProds B).sum by ring] at e1
      have e2 := abs_add_le x (exactProds B).sum
      linarith
    have hb : ((exactProds B).map (|·|)).sum + |r| ≤ W + |r - x| := by
      have e1 := abs_add_le (r - x) x
      rw [sub_add_cancel] at e1
      linarith
    have hαM : p.rate * (W + p.slack / p.rate) = p.rate * W + p.slack := by
      rw [mul_add, mul_div_cancel₀ _ p.rate_pos.ne']
    have hstep := chain_step (u := p.uOut) (η := p.ηOut)
      (κ := (p.L + 1) * 2 ^ (-(p.F : ℤ))) (C := (p.L + 1) * capTerm p.alignRef p.F)
      (α := p.rate) (β := p.slack) p.uOut_pos.le (by positivity) rfl rfl hαM e0
      (p.step_error hp r B (hL B (List.mem_cons_self ..))) ha hb hD
    have hstep' : |p.stepVal r B - (x + (exactProds B).sum)| ≤
        ((1 + p.rate) ^ (j + 1) - 1) * (W + p.slack / p.rate) :=
      hstep.trans (le_of_eq (by ring))
    have := chain_error p hp Bs (p.stepVal r B) (x + (exactProds B).sum) (j + 1)
      (fun B' h => hL B' (List.mem_cons_of_mem _ h)) hstep'
      (by have := abs_add_le x (exactProds B).sum; linarith)
    rw [show j + (Bs.length + 1) = j + 1 + Bs.length by omega, ← add_assoc x]
    exact this

/-- **The chain bound** (REDESIGN.md section 7.4's `dot_error`), for every `FDPA.Simple` FDPA,
every input format, every accumulator value `c` and every list of `J` blocks of at most `L`
pairs: the chain misses `c` plus the exact dot product by at most
`((1 + α)^J - 1) · (|c| + Σ|prods| + β / α)`. -/
theorem dot_error (p : FDPA) (hp : p.Simple) {fi : FloatFormat} (c : ℝ)
    (Bs : List (List (Model fi × Model fi))) (hL : ∀ B ∈ Bs, B.length ≤ p.L) :
    |p.chainVal c Bs - (c + (Bs.map fun B => (exactProds B).sum).sum)| ≤
      ((1 + p.rate) ^ Bs.length - 1) *
        (|c| + (Bs.map fun B => ((exactProds B).map (|·|)).sum).sum + p.slack / p.rate) := by
  have h := p.chain_error hp Bs c c 0 hL (by simp) le_rfl
  rwa [zero_add] at h

/-- **The late addend, by composition**: for an FDPA whose in-block version is `FDPA.Simple`,
every input format, every `c` and at most `L` pairs, the late-addend value misses
`c + Σ prods` by the nearest rounding's error of `c` plus the block's value, the block at
`c = 0` within `step_error`'s bound. -/
theorem step_error_late (p : FDPA) (hp : ({ p with addend := .inBlock } : FDPA).Simple)
    (had : p.addend = .late) {fi : FloatFormat} (c : ℝ) (ps : List (Model fi × Model fi))
    (hL : ps.length ≤ p.L) :
    |p.stepVal c ps - (c + (exactProds ps).sum)|
      ≤ Model.unitRoundoffIn p.out .nearest * |c + (exactProds ps).sum|
        + Model.underflowErrorIn p.out .nearest
        + (1 + Model.unitRoundoffIn p.out .nearest) *
          (p.uOut * |(exactProds ps).sum| + p.ηOut
            + (1 + p.uOut) * ((p.L + 1) * 2 ^ (-(p.F : ℤ)) * ((exactProds ps).map (|·|)).sum
              + (p.L + 1) * capTerm p.alignRef p.F)) := by
  have hil : p.interleave = none := by unfold Simple at hp; exact hp.2.2.1
  have h0 : |({ p with addend := .inBlock } : FDPA).stepVal 0 ps - (exactProds ps).sum| ≤
      p.uOut * |(exactProds ps).sum| + p.ηOut
        + (1 + p.uOut) * ((p.L + 1) * 2 ^ (-(p.F : ℤ)) * ((exactProds ps).map (|·|)).sum
          + (p.L + 1) * capTerm p.alignRef p.F) := by
    have h := FDPA.step_error _ hp 0 ps hL
    simp only [zero_add, abs_zero, add_zero] at h
    exact h
  have hstep : p.stepVal c ps = Model.roundAt p.out
      (c + ({ p with addend := .inBlock } : FDPA).stepVal 0 ps) .nearest := by
    simp only [stepVal, blockVal, subnormalCase, inVal, hil, had]
    rfl
  rw [hstep]
  refine round_compose (Model.unitRoundoffIn_pos _ _).le
    (Model.abs_roundAt_sub_le_mode p.out _ .nearest) ?_
  rw [show c + ({ p with addend := .inBlock } : FDPA).stepVal 0 ps - (c + (exactProds ps).sum) =
    ({ p with addend := .inBlock } : FDPA).stepVal 0 ps - (exactProds ps).sum by ring]
  exact h0

end FDPA

/-! ## Operand exponents: the bounds -/

/-- **An aligned sum at the addends' own exponents misses the exact sum by at most
`n · 2^-F · W`**, for every mode `m`, every `F`, every list of `n` addends with exponents and
every `W ≥ 0` that is at least `2 ^ e` for the exponent `e` of each nonzero addend. -/
theorem abs_alignedSumOf_sub_le (m : Model.IEEERoundingMode) (F : ℕ) (xs : List (ℝ × ℤ))
    {W : ℝ} (hW : 0 ≤ W) (h : ∀ x ∈ xs, x.1 ≠ 0 → (2 : ℝ) ^ x.2 ≤ W) :
    |alignedSumOf m F xs - (xs.map (·.1)).sum| ≤ xs.length * (2 ^ (-(F : ℤ)) * W) := by
  unfold alignedSumOf topExpOf
  split
  · rename_i hn
    have hnil : (xs.filter (·.1 ≠ 0)).map (·.2) = [] := List.max?_eq_none_iff.mp hn
    have hz : (xs.map (·.1)).sum = 0 := by
      apply List.sum_eq_zero
      intro v hv
      obtain ⟨x, hx, rfl⟩ := List.mem_map.mp hv
      by_contra hne
      have hm : x.2 ∈ (xs.filter (·.1 ≠ 0)).map (·.2) :=
        List.mem_map.mpr ⟨x, List.mem_filter.mpr ⟨hx, by simpa using hne⟩, rfl⟩
      rw [hnil] at hm
      simp at hm
    rw [hz, sub_zero, abs_zero]
    positivity
  · rename_i E hE
    obtain ⟨x, hx, hxE⟩ := List.mem_map.mp (List.max?_mem hE)
    have hx' := List.mem_filter.mp hx
    have h2 : (2 : ℝ) ^ E ≤ W := by
      rw [← hxE]; exact h x hx'.1 (by simpa using hx'.2)
    have hs := abs_sum_alignAt_sub_le m (E - F) (xs.map (·.1))
    rw [List.map_map, List.length_map] at hs
    have he : (2 : ℝ) ^ (E - F) = 2 ^ (-(F : ℤ)) * 2 ^ E := by
      rw [← zpow_add₀ two_ne_zero]; ring_nf
    calc _ ≤ (xs.length : ℝ) * (2 : ℝ) ^ (E - F) := hs
      _ ≤ _ := by rw [he]; gcongr

/-- **An aligned sum at the addends' own exponents under a rule misses the exact sum by at most
`n · (2^-F · W + capTerm)`**, for every mode `m`, every `F`, every rule, every
flag, every list of `n` addends with exponents and every `W ≥ 0` that is at least `2 ^ e` for the
exponent `e` of each nonzero addend. -/
theorem abs_alignedSumOfAt_sub_le (m : Model.IEEERoundingMode) (F : ℕ) (rule : AlignRule)
    (cSub : Bool) (xs : List (ℝ × ℤ)) {W : ℝ} (hW : 0 ≤ W)
    (h : ∀ x ∈ xs, x.1 ≠ 0 → (2 : ℝ) ^ x.2 ≤ W) :
    |alignedSumOfAt m F rule cSub xs - (xs.map (·.1)).sum| ≤
      xs.length * (2 ^ (-(F : ℤ)) * W + capTerm rule F) := by
  have hB : 0 ≤ 2 ^ (-(F : ℤ)) * W + capTerm rule F :=
    add_nonneg (by positivity) (capTerm_nonneg rule F)
  unfold alignedSumOfAt topExpOf
  split
  · rename_i hn
    have hnil : (xs.filter (·.1 ≠ 0)).map (·.2) = [] := List.max?_eq_none_iff.mp hn
    have hz : (xs.map (·.1)).sum = 0 := by
      apply List.sum_eq_zero
      intro v hv
      obtain ⟨x, hx, rfl⟩ := List.mem_map.mp hv
      by_contra hne
      have hm : x.2 ∈ (xs.filter (·.1 ≠ 0)).map (·.2) :=
        List.mem_map.mpr ⟨x, List.mem_filter.mpr ⟨hx, by simpa using hne⟩, rfl⟩
      rw [hnil] at hm
      simp at hm
    rw [hz, sub_zero, abs_zero]
    exact mul_nonneg (Nat.cast_nonneg _) hB
  · rename_i E hE
    obtain ⟨x, hx, hxE⟩ := List.mem_map.mp (List.max?_mem hE)
    have hx' := List.mem_filter.mp hx
    have h2 : (2 : ℝ) ^ E ≤ W := by
      rw [← hxE]; exact h x hx'.1 (by simpa using hx'.2)
    have hs := abs_sum_alignAt_sub_le m (rule.ref cSub E - F) (xs.map (·.1))
    rw [List.map_map, List.length_map] at hs
    calc _ ≤ (xs.length : ℝ) * (2 : ℝ) ^ (rule.ref cSub E - F) := hs
      _ ≤ _ := by
        gcongr
        exact (two_zpow_ref_sub_le rule cSub E F).trans (by gcongr)

private theorem two_zpow_opExp_le (f : FloatFormat) {x : ℝ} (hx : x ≠ 0) :
    (2 : ℝ) ^ opExp f x ≤ max |x| ((2 : ℝ) ^ f.minNormalExponent) := by
  unfold opExp
  rcases le_total (Int.log 2 |x|) f.minNormalExponent with h | h
  · rw [max_eq_right h]; exact le_max_right _ _
  · rw [max_eq_left h]
    have := Int.zpow_log_le_self (R := ℝ) (b := 2) (by norm_num) (abs_pos.mpr hx)
    push_cast at this
    exact this.trans (le_max_left _ _)

theorem opWeight_nonneg {f : FloatFormat} (x : Model f) : 0 ≤ opWeight x :=
  (abs_nonneg _).trans (le_max_left _ _)

private theorem sum_opWeight_nonneg {fi : FloatFormat} (ps : List (Model fi × Model fi)) :
    0 ≤ (ps.map fun q => opWeight q.1 * opWeight q.2).sum :=
  List.sum_nonneg fun _ hx => by
    obtain ⟨y, -, rfl⟩ := List.mem_map.mp hx
    exact mul_nonneg (opWeight_nonneg _) (opWeight_nonneg _)

private theorem sum_abs_exactProds_le {fi : FloatFormat} (ps : List (Model fi × Model fi)) :
    ((FDPA.exactProds ps).map (|·|)).sum ≤ (ps.map fun q => opWeight q.1 * opWeight q.2).sum := by
  induction ps with
  | nil => simp [FDPA.exactProds]
  | cons q ps ih =>
    simp only [FDPA.exactProds, List.map_cons, List.sum_cons] at ih ⊢
    refine add_le_add ?_ ih
    rw [abs_mul]
    exact mul_le_mul (le_max_left _ _) (le_max_left _ _) (abs_nonneg _) (opWeight_nonneg _)

private theorem abs_sum_exactProds_le {fi : FloatFormat} (ps : List (Model fi × Model fi)) :
    |(FDPA.exactProds ps).sum| ≤ (ps.map fun q => opWeight q.1 * opWeight q.2).sum := by
  induction ps with
  | nil => simp [FDPA.exactProds]
  | cons q ps ih =>
    simp only [FDPA.exactProds, List.map_cons, List.sum_cons] at ih ⊢
    refine (abs_add_le _ _).trans (add_le_add ?_ ih)
    rw [abs_mul]
    exact mul_le_mul (le_max_left _ _) (le_max_left _ _) (abs_nonneg _) (opWeight_nonneg _)

private theorem two_zpow_le_of_mem_opAddends (fc : FloatFormat) {fi : FloatFormat} (c : ℝ)
    (ps : List (Model fi × Model fi)) :
    ∀ x ∈ opAddends fc c ps, x.1 ≠ 0 → (2 : ℝ) ^ x.2 ≤
      |c| + 2 ^ fc.minNormalExponent + (ps.map fun q => opWeight q.1 * opWeight q.2).sum := by
  have hm : (0 : ℝ) < 2 ^ fc.minNormalExponent := zpow_pos (by norm_num) _
  have hw := sum_opWeight_nonneg ps
  intro x hx hx0
  rcases List.mem_cons.mp hx with rfl | hx
  · dsimp only at hx0 ⊢
    have h1 := two_zpow_opExp_le fc hx0
    have h2 : max |c| ((2 : ℝ) ^ fc.minNormalExponent) ≤ |c| + 2 ^ fc.minNormalExponent :=
      max_le (le_add_of_nonneg_right hm.le) (le_add_of_nonneg_left (abs_nonneg _))
    linarith
  · obtain ⟨y, hy, rfl⟩ := List.mem_map.mp hx
    dsimp only at hx0 ⊢
    simp only [ne_eq, mul_eq_zero, not_or] at hx0
    rw [zpow_add₀ two_ne_zero]
    have ha : (2 : ℝ) ^ opExp fi y.1.toReal ≤ opWeight y.1 := two_zpow_opExp_le fi hx0.1
    have hb : (2 : ℝ) ^ opExp fi y.2.toReal ≤ opWeight y.2 := two_zpow_opExp_le fi hx0.2
    have hy' : opWeight y.1 * opWeight y.2 ≤
        (ps.map fun q => opWeight q.1 * opWeight q.2).sum :=
      List.single_le_sum (fun _ hz => by
        obtain ⟨z, -, rfl⟩ := List.mem_map.mp hz
        exact mul_nonneg (opWeight_nonneg _) (opWeight_nonneg _)) _
        (List.mem_map.mpr ⟨y, hy, rfl⟩)
    have := mul_le_mul ha hb (zpow_pos (by norm_num) _).le (opWeight_nonneg _)
    have : (0 : ℝ) ≤ |c| := abs_nonneg _
    linarith

/-- **The per-term bound at operand exponents**: for every mode `m`, every `F`, every pair of
formats `fc` (the accumulator's) and `fi` (the inputs'), every accumulator value `c` and every
list of `n` pairs, the aligned sum of `opAddends fc c ps` misses `c + Σ prods` by at most
`(n + 1) · 2^-F · (|c| + 2 ^ emin(fc) + Σ opWeight x · opWeight y)`: each addend's operand
exponent `e` has `2 ^ e` at most `|c| + 2 ^ emin(fc)` for `c` and `opWeight x · opWeight y` for a
product. -/
theorem abs_alignedSumOf_opAddends_sub_le (m : Model.IEEERoundingMode) (F : ℕ)
    (fc : FloatFormat) {fi : FloatFormat} (c : ℝ) (ps : List (Model fi × Model fi)) :
    |alignedSumOf m F (opAddends fc c ps) - (c + (FDPA.exactProds ps).sum)| ≤
      (ps.length + 1) * (2 ^ (-(F : ℤ)) * (|c| + 2 ^ fc.minNormalExponent +
        (ps.map fun q => opWeight q.1 * opWeight q.2).sum)) := by
  have hm : (0 : ℝ) < 2 ^ fc.minNormalExponent := zpow_pos (by norm_num) _
  have hw := sum_opWeight_nonneg ps
  have hW : (0 : ℝ) ≤ |c| + 2 ^ fc.minNormalExponent +
      (ps.map fun q => opWeight q.1 * opWeight q.2).sum := by positivity
  have hv : ((opAddends fc c ps).map (·.1)).sum = c + (FDPA.exactProds ps).sum := by
    simp [opAddends, FDPA.exactProds, Function.comp_def]
  have hl : ((opAddends fc c ps).length : ℝ) = ps.length + 1 := by
    simp [opAddends]
  have h := abs_alignedSumOf_sub_le m F (opAddends fc c ps) hW
    (two_zpow_le_of_mem_opAddends fc c ps)
  rwa [hv, hl] at h

private theorem op_chain_step {E E' D W α η M P b : ℝ} (hα : 0 ≤ α)
    (hαM : α * M = α * W + η) (e0 : E ≤ E' + D) (es : E' ≤ α * b + η) (hb : b ≤ W + D)
    (hD : D ≤ (P - 1) * M) : E ≤ ((1 + α) * P - 1) * M := by
  have f1 := mul_le_mul_of_nonneg_left hb hα
  have f2 := mul_le_mul_of_nonneg_left hD (by linarith : (0 : ℝ) ≤ 1 + α)
  linarith

/-- The word of a fused aligning adder's rounding of the rational `s` into the format `fc`:
FloatLib's `roundRat` toward
zero when `|s|` is at most the largest finite magnitude `M`; `M` with the sign of `s` beyond it
and below `2 ^ (emax + 1)`; the format's native overflow value of the sign of `s` from there
on. -/
def fuseRound (fc : FloatFormat) (s : ℚ) : Model fc :=
  if |s| ≤ (Model.posMaxFinite fc).toRat?.getD 0 then
    Model.AlgebraicRounding.roundRat fc .towardZero s
  else if |s| < 2 ^ (fc.maxNormalExponent + 1) then Model.maxFinite fc (decide (s < 0))
  else Model.nativeOverflow fc (decide (s < 0))

/-- A largest finite word is a point of its format's grid: every mode's `Model.roundAt` fixes
its value. -/
private theorem roundAt_toReal_maxFinite (fc : FloatFormat) (b : Bool)
    (mode : Model.IEEERoundingMode) :
    Model.roundAt fc (Model.maxFinite fc b).toReal mode = (Model.maxFinite fc b).toReal := by
  rw [Model.roundAt_eq_round]
  exact FloatLib.Floats.Formats.Flocq.round_preserves_generic _ _
    (Model.toReal_genericFormat_of_isFinite _ (Model.isFinite_maxFinite fc b))

/-- In an IEEE format `fc`, FloatLib's overflow limit (the first grid magnitude beyond the largest
finite one, `Model.overflowLimit`) is `2 ^ (emax + 1)`, `emax = fc.maxNormalExponent`. -/
theorem toReal_overflowLimit_of_isIEEE {fc : FloatFormat} (hfc : fc.isIEEE = true) :
    (Model.overflowLimit fc).toReal = 2 ^ (fc.maxNormalExponent + 1) := by
  have he := FloatFormat.encoding_eq_ieee_of_isIEEE fc hfc
  have hmf : fc.maxFiniteFracField = 2 ^ fc.fracWidth - 1 := by
    simp [FloatFormat.maxFiniteFracField, FloatFormat.fracMaskNat, he]
  have hsig : Model.pow2 fc.fracWidth + fc.maxFiniteFracField + 1 = 2 ^ (fc.fracWidth + 1) := by
    rw [hmf, Model.pow2_eq_two_pow, pow_succ]
    have := Nat.one_le_two_pow (n := fc.fracWidth)
    omega
  simp only [Model.overflowLimit, Model.maxFiniteDyadic, FloatLib.Numerics.Dyadic.toReal_mk_false]
  rw [hsig]
  push_cast
  rw [← zpow_natCast, ← zpow_add₀ two_ne_zero]
  congr 1
  rw [Int.ofNat_eq_natCast]
  push_cast
  ring

/-- **Below the largest finite magnitude, `fuseRound` is `Model.roundAt … .towardZero`**: for
every format `fc` and every rational `s` with `|s|` at most the largest finite magnitude of
`fc`, `fuseRound fc s` is a finite word whose value is `Model.roundAt fc s .towardZero`, the
toward-zero rounding on FloatLib's unbounded grid. -/
theorem fuseRound_eq_roundAt (fc : FloatFormat) {s : ℚ}
    (hs : |(s : ℝ)| ≤ (Model.posMaxFinite fc).toReal) :
    (fuseRound fc s).isFinite = true ∧
      (fuseRound fc s).toReal = Model.roundAt fc s .towardZero := by
  have hpm : Model.posMaxFinite fc = Model.maxFinite fc false := rfl
  obtain ⟨q, hq, hqr⟩ := Model.Algebraic.exists_toRat?_of_isFinite
    (Model.isFinite_maxFinite fc false)
  have h : |s| ≤ (Model.posMaxFinite fc).toRat?.getD 0 := by
    rw [hpm, hq, Option.getD_some]
    rw [hpm, hqr] at hs
    exact_mod_cast hs
  unfold fuseRound
  rw [ite_eq_left h, Model.AlgebraicRounding.roundRat_eq_roundReal]
  by_cases h0 : (s : ℝ) = 0
  · rw [h0]
    simp only [Model.roundReal_zero, Model.zero, Bool.false_and, Bool.false_eq_true, ↓reduceIte]
    exact ⟨Model.isFinite_posZero fc, by simp⟩
  have hfix := fun b => roundAt_toReal_maxFinite fc b .towardZero
  have hin : |Model.roundAt fc (s : ℝ) .towardZero| ≤ (Model.posMaxFinite fc).toReal := by
    have ht := hfix false
    have hb := hfix true
    rw [Model.toReal_maxFinite] at ht hb
    simp only [Bool.false_eq_true, ↓reduceIte, one_mul, neg_one_mul] at ht hb
    rcases abs_le.mp hs with ⟨h1, h2⟩
    have u := Model.roundAt_mono fc h2 .towardZero
    have l := Model.roundAt_mono fc h1 .towardZero
    rw [ht] at u
    rw [hb] at l
    exact abs_le.mpr ⟨l, u⟩
  exact (Model.roundReal_roundsTo (fmt := fc) .towardZero h0).finite hin

/-- Beyond the largest finite magnitude, `fuseRound`'s first test fails. -/
private theorem fuseRound_not_le {fc : FloatFormat} {s : ℚ}
    (hM : (Model.posMaxFinite fc).toReal < |(s : ℝ)|) :
    ¬ |s| ≤ (Model.posMaxFinite fc).toRat?.getD 0 := by
  have hpm : Model.posMaxFinite fc = Model.maxFinite fc false := rfl
  obtain ⟨q, hq, hqr⟩ := Model.Algebraic.exists_toRat?_of_isFinite
    (Model.isFinite_maxFinite fc false)
  rw [hpm, hq, Option.getD_some]
  rw [hpm, hqr] at hM
  intro h
  exact absurd (by exact_mod_cast h : |(s : ℝ)| ≤ q) (not_le.mpr hM)

/-- The largest finite magnitude lies below FloatLib's overflow limit, in every format. -/
theorem toReal_posMaxFinite_lt_overflowLimit (fc : FloatFormat) :
    (Model.posMaxFinite fc).toReal < (Model.overflowLimit fc).toReal := by
  rw [← Model.Dyadic.toReal_maxFiniteDyadic]
  simp only [Model.overflowLimit, Model.maxFiniteDyadic, FloatLib.Numerics.Dyadic.toReal_mk_false]
  have : (0 : ℝ) < 2 ^ (fc.maxNormalExponent - Int.ofNat fc.fracWidth) := by positivity
  push_cast
  nlinarith

/-- **`fuseRound` is finite below `2 ^ (emax + 1)`**: for every format `fc` and every rational
`s` with `|s| < 2 ^ (emax + 1)`, `emax = fc.maxNormalExponent`, `fuseRound fc s` is a finite
word. -/
theorem isFinite_fuseRound (fc : FloatFormat) {s : ℚ}
    (hs : |(s : ℝ)| < 2 ^ (fc.maxNormalExponent + 1)) : (fuseRound fc s).isFinite = true := by
  by_cases h1 : |(s : ℝ)| ≤ (Model.posMaxFinite fc).toReal
  · exact (fuseRound_eq_roundAt fc h1).1
  have h2 : |s| < 2 ^ (fc.maxNormalExponent + 1) :=
    (Rat.cast_lt (K := ℝ)).mp (by push_cast; exact hs)
  unfold fuseRound
  rw [ite_eq_right (fuseRound_not_le (lt_of_not_ge h1)), ite_eq_left h2]
  exact Model.isFinite_maxFinite fc _

/-- **From `2 ^ (emax + 1)` on, `fuseRound` overflows**: for every IEEE format `fc` and every
rational `s` with `2 ^ (emax + 1) ≤ |s|`, `fuseRound fc s` is the format's native overflow value
(an infinity) of the sign of `s`. -/
theorem fuseRound_eq_nativeOverflow {fc : FloatFormat} (hfc : fc.isIEEE = true) {s : ℚ}
    (hs : 2 ^ (fc.maxNormalExponent + 1) ≤ |(s : ℝ)|) :
    fuseRound fc s = Model.nativeOverflow fc (decide (s < 0)) := by
  have hM : (Model.posMaxFinite fc).toReal < |(s : ℝ)| := by
    have := toReal_posMaxFinite_lt_overflowLimit fc
    rw [toReal_overflowLimit_of_isIEEE hfc] at this
    exact this.trans_le hs
  have h2 : ¬ |s| < 2 ^ (fc.maxNormalExponent + 1) := fun h =>
    absurd hs (not_le.mpr (by have := (Rat.cast_lt (K := ℝ)).mpr h; push_cast at this; exact this))
  unfold fuseRound
  rw [ite_eq_right (fuseRound_not_le hM), ite_eq_right h2]

/-- **A finite `fuseRound` word is the toward-zero rounding**: for every IEEE format `fc` and
every rational `s`, if `fuseRound fc s` is finite then its value is `Model.roundAt fc s
.towardZero`. Between the largest finite magnitude `M` and `2 ^ (emax + 1)` the toward-zero
rounding of `s` is `M` with the sign of `s`, the word `fuseRound` returns there; from
`2 ^ (emax + 1)` on `fuseRound` returns an infinity, which is not finite. -/
theorem fuseRound_toReal_of_isFinite {fc : FloatFormat} (hfc : fc.isIEEE = true) {s : ℚ}
    (hf : (fuseRound fc s).isFinite = true) :
    (fuseRound fc s).toReal = Model.roundAt fc s .towardZero := by
  by_cases h1 : |(s : ℝ)| ≤ (Model.posMaxFinite fc).toReal
  · exact (fuseRound_eq_roundAt fc h1).2
  have hM : (Model.posMaxFinite fc).toReal < |(s : ℝ)| := lt_of_not_ge h1
  have h1' := fuseRound_not_le hM
  by_cases h2 : |s| < 2 ^ (fc.maxNormalExponent + 1)
  · have hval : fuseRound fc s = Model.maxFinite fc (decide (s < 0)) := by
      unfold fuseRound
      rw [ite_eq_right h1', ite_eq_left h2]
    rw [hval]
    have h2' : |(s : ℝ)| < 2 ^ (fc.maxNormalExponent + 1) := by
      have := (Rat.cast_lt (K := ℝ)).mpr h2
      push_cast at this
      exact this
    have hMpos := Model.toReal_posMaxFinite_pos fc
    have ht : 0 < |(s : ℝ)| := hMpos.trans hM
    have hno := (Model.AlgebraicRounding.posMaxFinite_lt_abs_roundAt_iff (fmt := fc)
      .towardZero (decide (s < 0)) ht).not.mpr (by
        change ¬ (Model.overflowLimit fc).toReal ≤ |(s : ℝ)|
        rw [toReal_overflowLimit_of_isIEEE hfc]
        exact not_le.mpr h2')
    have hfix := roundAt_toReal_maxFinite fc
    have ht0 := hfix false .towardZero
    have ht1 := hfix true .towardZero
    rw [Model.toReal_maxFinite] at ht0 ht1 ⊢
    simp only [Bool.false_eq_true, ↓reduceIte, one_mul, neg_one_mul] at ht0 ht1
    rcases lt_or_ge s 0 with hs | hs
    · have hs' : (s : ℝ) < 0 := by exact_mod_cast hs
      have habs : |(s : ℝ)| = -(s : ℝ) := abs_of_neg hs'
      simp only [hs, decide_true, ↓reduceIte, neg_one_mul] at hno ⊢
      rw [habs, neg_neg] at hno
      have l := Model.roundAt_mono fc (show (s : ℝ) ≤ -(Model.posMaxFinite fc).toReal by
        rw [habs] at hM; linarith) .towardZero
      rw [ht1] at l
      have := (abs_le.mp (not_lt.mp hno)).1
      linarith
    · have hs' : (0 : ℝ) ≤ s := by exact_mod_cast hs
      have habs : |(s : ℝ)| = (s : ℝ) := abs_of_nonneg hs'
      simp only [not_lt.mpr hs, decide_false, Bool.false_eq_true, ↓reduceIte, one_mul] at hno ⊢
      rw [habs] at hno
      have u := Model.roundAt_mono fc (show (Model.posMaxFinite fc).toReal ≤ s by
        rw [habs] at hM; linarith) .towardZero
      rw [ht0] at u
      have := (abs_le.mp (not_lt.mp hno)).2
      linarith
  · exfalso
    have hval : fuseRound fc s = Model.nativeOverflow fc (decide (s < 0)) := by
      unfold fuseRound
      rw [ite_eq_right h1', ite_eq_right h2]
    rw [hval, Model.isFinite_nativeOverflow hfc] at hf
    exact Bool.false_ne_true hf

namespace FDPA

/-- One fused block at the operand exponents (R-FDPA-EXP): the aligned sum `alignedSumOf` of
`opAddends p.out c ps` by `alignRnd` at `F` bits, rounded once into `out` by `outRnd`. It reads
`out`, `F`, `alignRnd` and `outRnd` only. -/
noncomputable def opBlockVal (p : FDPA) {fi : FloatFormat} (c : ℝ)
    (ps : List (Model fi × Model fi)) : ℝ :=
  Model.roundAt p.out (alignedSumOf p.alignRnd p.F (opAddends p.out c ps)) p.outRnd

/-- The blocks `Bs` at the operand exponents from the accumulator value `c`, each block from the
value of the last. -/
noncomputable def opChainVal (p : FDPA) {fi : FloatFormat} :
    ℝ → List (List (Model fi × Model fi)) → ℝ
  | c, [] => c
  | c, B :: Bs => p.opChainVal (p.opBlockVal c B) Bs

/-- **The one-block bound at the operand exponents**, for every FDPA's `out`, `F`, `alignRnd` and
`outRnd`, every input format, every accumulator value `c` and every list of at most `L` pairs:
the block misses `c + Σ prods` by at most `rate · (|c| + 2 ^ emin(out) + Σ opWeight x ·
opWeight y) + ηOut`, with `rate = uOut + (1 + uOut)(L+1)2^-F`. -/
theorem opBlock_error (p : FDPA) {fi : FloatFormat} (c : ℝ) (ps : List (Model fi × Model fi))
    (hL : ps.length ≤ p.L) :
    |p.opBlockVal c ps - (c + (exactProds ps).sum)| ≤
      p.rate * (|c| + 2 ^ p.out.minNormalExponent +
        (ps.map fun q => opWeight q.1 * opWeight q.2).sum) + p.ηOut := by
  have h := abs_alignedSumOf_opAddends_sub_le p.alignRnd p.F p.out c ps
  have hm : (0 : ℝ) < 2 ^ p.out.minNormalExponent := zpow_pos (by norm_num) _
  have hw := sum_opWeight_nonneg ps
  have hX : |c + (exactProds ps).sum| ≤ |c| + 2 ^ p.out.minNormalExponent +
      (ps.map fun q => opWeight q.1 * opWeight q.2).sum := by
    have := abs_add_le c (exactProds ps).sum
    have := abs_sum_exactProds_le ps
    linarith
  generalize (ps.map fun q => opWeight q.1 * opWeight q.2).sum = S at h hw hX ⊢
  generalize hWd : |c| + 2 ^ p.out.minNormalExponent + S = W at h hX ⊢
  have hW : 0 ≤ W := by rw [← hWd]; positivity
  have hn : (ps.length : ℝ) + 1 ≤ p.L + 1 := by exact_mod_cast Nat.succ_le_succ hL
  have hs := h.trans (mul_le_mul_of_nonneg_right hn (by positivity))
  have hr := round_compose (u := p.uOut) (η := p.ηOut) p.uOut_pos.le
    (Model.abs_roundAt_sub_le_mode p.out _ p.outRnd) hs
  have hu := mul_le_mul_of_nonneg_left hX p.uOut_pos.le
  have e : p.rate * W = p.uOut * W + (1 + p.uOut) * ((p.L + 1) * (2 ^ (-(p.F : ℤ)) * W)) := by
    unfold rate; ring
  unfold opBlockVal
  linarith

/-- The chain bound at the operand exponents from any accumulated error: started `j` blocks in,
with error at most `((1 + α)^j - 1) · M`, the chain over `Bs` ends within
`((1 + α)^(j + |Bs|) - 1) · M`, where `M = W + ηOut / α` and `W` bounds the running exact value,
`2 ^ emin(out)` and the weights still to come. -/
theorem opChain_error (p : FDPA) {fi : FloatFormat} {W : ℝ} :
    ∀ (Bs : List (List (Model fi × Model fi))) (r x : ℝ) (j : ℕ), (∀ B ∈ Bs, B.length ≤ p.L) →
      |r - x| ≤ ((1 + p.rate) ^ j - 1) * (W + p.ηOut / p.rate) →
      |x| + 2 ^ p.out.minNormalExponent +
          (Bs.map fun B => (B.map fun q => opWeight q.1 * opWeight q.2).sum).sum ≤ W →
      |p.opChainVal r Bs - (x + (Bs.map fun B => (exactProds B).sum).sum)| ≤
        ((1 + p.rate) ^ (j + Bs.length) - 1) * (W + p.ηOut / p.rate)
  | [], r, x, j, _, hD, _ => by simpa [opChainVal] using hD
  | B :: Bs, r, x, j, hL, hD, hW => by
    simp only [opChainVal, List.map_cons, List.sum_cons, List.length_cons] at hW ⊢
    have hR : 0 ≤ (Bs.map fun B => (B.map fun q => opWeight q.1 * opWeight q.2).sum).sum :=
      List.sum_nonneg fun y hy => by
        obtain ⟨B', -, rfl⟩ := List.mem_map.mp hy
        exact sum_opWeight_nonneg _
    have hPQ := abs_sum_exactProds_le B
    have e0 := abs_sub_le (p.opBlockVal r B) (r + (exactProds B).sum) (x + (exactProds B).sum)
    rw [show r + (exactProds B).sum - (x + (exactProds B).sum) = r - x by ring] at e0
    have hb : |r| + 2 ^ p.out.minNormalExponent +
        (B.map fun q => opWeight q.1 * opWeight q.2).sum ≤ W + |r - x| := by
      have e1 := abs_add_le (r - x) x
      rw [sub_add_cancel] at e1
      linarith
    have hαM : p.rate * (W + p.ηOut / p.rate) = p.rate * W + p.ηOut := by
      rw [mul_add, mul_div_cancel₀ _ p.rate_pos.ne']
    have hstep := op_chain_step p.rate_pos.le hαM e0
      (p.opBlock_error r B (hL B (List.mem_cons_self ..))) hb hD
    have hstep' : |p.opBlockVal r B - (x + (exactProds B).sum)| ≤
        ((1 + p.rate) ^ (j + 1) - 1) * (W + p.ηOut / p.rate) :=
      hstep.trans (le_of_eq (by ring))
    have := p.opChain_error Bs (p.opBlockVal r B) (x + (exactProds B).sum) (j + 1)
      (fun B' h => hL B' (List.mem_cons_of_mem _ h)) hstep'
      (by have := abs_add_le x (exactProds B).sum; linarith)
    rw [show j + (Bs.length + 1) = j + 1 + Bs.length by omega, ← add_assoc x]
    exact this

/-- **The chain bound at the operand exponents**, for every FDPA's `out`, `F`, `alignRnd`, `outRnd`
and `L`, every input format, every accumulator value `c` and every list of `J` blocks of at most
`L` pairs: the chain misses `c` plus the exact dot product by at most
`((1 + α)^J - 1) · (|c| + 2 ^ emin(out) + Σ opWeight x · opWeight y + ηOut / α)`, with
`α = rate`. -/
theorem opDot_error (p : FDPA) {fi : FloatFormat} (c : ℝ)
    (Bs : List (List (Model fi × Model fi))) (hL : ∀ B ∈ Bs, B.length ≤ p.L) :
    |p.opChainVal c Bs - (c + (Bs.map fun B => (exactProds B).sum).sum)| ≤
      ((1 + p.rate) ^ Bs.length - 1) *
        (|c| + 2 ^ p.out.minNormalExponent +
          (Bs.map fun B => (B.map fun q => opWeight q.1 * opWeight q.2).sum).sum +
            p.ηOut / p.rate) := by
  have h := p.opChain_error Bs c c 0 hL (by simp) le_rfl
  rwa [zero_add] at h

/-! ### The operand path at flushed inputs

Since round 95 (B112) the operand path reads the inputs through `inVal`, so under `ftzInputs` a
subnormal input reads `0`. `flushIn` is that read as a word, `flush` the pairs so read, and
`flushErr` what the read moves the exact products by; at `ftzInputs = false` `flush` is the
identity and `flushErr` is `0`. -/

/-- The input word an FDPA reads for `x`: positive zero when `ftzInputs` and `x` is subnormal
(`inVal`'s flush), and `x` otherwise. -/
noncomputable def flushIn (p : FDPA) {fi : FloatFormat} (x : Model fi) : Model fi :=
  if p.ftzInputs = true ∧ |x.toReal| < Model.minNormalAt fi then Model.zero fi false else x

/-- For every FDPA, input format and word `x`, the value of the flushed word is `inVal x`. -/
theorem toReal_flushIn (p : FDPA) {fi : FloatFormat} (x : Model fi) :
    (p.flushIn x).toReal = p.inVal x := by
  unfold flushIn inVal
  split_ifs <;> simp

/-- The pairs `ps` with each input read by `flushIn`. -/
noncomputable def flush (p : FDPA) {fi : FloatFormat} (ps : List (Model fi × Model fi)) :
    List (Model fi × Model fi) :=
  ps.map fun q => (p.flushIn q.1, p.flushIn q.2)

/-- For every FDPA without input flush and every input format, `flush` is the identity. -/
theorem flush_of_ftz (p : FDPA) (hftz : p.ftzInputs = false) {fi : FloatFormat} :
    (p.flush : List (Model fi × Model fi) → List (Model fi × Model fi)) = id :=
  funext fun ps => by simp [flush, flushIn, hftz]

/-- **The read addends are the operand addends of the flushed pairs**: for every FDPA, input
format, `c` and list of pairs, `inAddends c ps` is `opAddends out c (flush ps)`. -/
theorem inAddends_eq_flush (p : FDPA) {fi : FloatFormat} (c : ℝ)
    (ps : List (Model fi × Model fi)) : p.inAddends c ps = opAddends p.out c (p.flush ps) := by
  simp [inAddends, opAddends, flush, toReal_flushIn]

/-- The flush error of the pairs `ps`: `Σ |x · y - inVal x · inVal y|`, what reading the inputs
by `inVal` moves the exact products by. -/
noncomputable def flushErr (p : FDPA) {fi : FloatFormat} (ps : List (Model fi × Model fi)) : ℝ :=
  (ps.map fun q => |q.1.toReal * q.2.toReal - p.inVal q.1 * p.inVal q.2|).sum

/-- For every FDPA without input flush, every input format and every list of blocks, the flush
errors sum to `0`. -/
theorem sum_flushErr_of_ftz (p : FDPA) (hftz : p.ftzInputs = false) {fi : FloatFormat}
    (Bs : List (List (Model fi × Model fi))) : (Bs.map p.flushErr).sum = 0 :=
  List.sum_eq_zero fun x hx => by
    obtain ⟨B, -, rfl⟩ := List.mem_map.mp hx
    simp [flushErr, inVal, hftz]

private theorem abs_sum_flush_sub_le (p : FDPA) {fi : FloatFormat}
    (ps : List (Model fi × Model fi)) :
    |(exactProds (p.flush ps)).sum - (exactProds ps).sum| ≤ p.flushErr ps := by
  have e : exactProds (p.flush ps) = ps.map fun q => p.inVal q.1 * p.inVal q.2 := by
    simp [exactProds, flush, toReal_flushIn]
  rw [e]
  clear e
  induction ps with
  | nil => simp [exactProds, flushErr]
  | cons q ps ih =>
    simp only [exactProds, flushErr, List.map_cons, List.sum_cons] at ih ⊢
    rw [show p.inVal q.1 * p.inVal q.2 + (ps.map fun q => p.inVal q.1 * p.inVal q.2).sum -
        (q.1.toReal * q.2.toReal + (ps.map fun q => q.1.toReal * q.2.toReal).sum) =
        (p.inVal q.1 * p.inVal q.2 - q.1.toReal * q.2.toReal) +
          ((ps.map fun q => p.inVal q.1 * p.inVal q.2).sum -
            (ps.map fun q => q.1.toReal * q.2.toReal).sum) by ring]
    refine (abs_add_le _ _).trans (add_le_add ?_ ih)
    rw [abs_sub_comm]

/-- For every FDPA, input format and list of blocks, the flushed blocks' exact dot product is
within the flush errors `Σ flushErr B` of the original blocks'. -/
theorem abs_sum_blocks_flush_sub_le (p : FDPA) {fi : FloatFormat}
    (Bs : List (List (Model fi × Model fi))) :
    |((Bs.map p.flush).map fun B => (exactProds B).sum).sum -
        (Bs.map fun B => (exactProds B).sum).sum| ≤ (Bs.map p.flushErr).sum := by
  induction Bs with
  | nil => simp
  | cons B Bs ih =>
    simp only [List.map_cons, List.sum_cons] at ih ⊢
    rw [show (exactProds (p.flush B)).sum +
        ((Bs.map p.flush).map fun B => (exactProds B).sum).sum -
        ((exactProds B).sum + (Bs.map fun B => (exactProds B).sum).sum) =
        ((exactProds (p.flush B)).sum - (exactProds B).sum) +
          (((Bs.map p.flush).map fun B => (exactProds B).sum).sum -
            (Bs.map fun B => (exactProds B).sum).sum) by ring]
    exact (abs_add_le _ _).trans (add_le_add (p.abs_sum_flush_sub_le B) ih)

private theorem opWeight_flushIn_le (p : FDPA) {fi : FloatFormat} (x : Model fi) :
    opWeight (p.flushIn x) ≤ opWeight x := by
  unfold flushIn
  split_ifs
  · simp only [opWeight, Model.toReal_zero, abs_zero]
    exact max_le_max (abs_nonneg _) le_rfl
  · exact le_rfl

/-- For every FDPA, input format and list of blocks, the flushed blocks' weights
`Σ opWeight x · opWeight y` are at most the original blocks'. -/
theorem sum_blocks_opWeight_flush_le (p : FDPA) {fi : FloatFormat}
    (Bs : List (List (Model fi × Model fi))) :
    ((Bs.map p.flush).map fun B => (B.map fun q => opWeight q.1 * opWeight q.2).sum).sum ≤
      (Bs.map fun B => (B.map fun q => opWeight q.1 * opWeight q.2).sum).sum := by
  have hB : ∀ B : List (Model fi × Model fi),
      ((p.flush B).map fun q => opWeight q.1 * opWeight q.2).sum ≤
        (B.map fun q => opWeight q.1 * opWeight q.2).sum := by
    intro B
    induction B with
    | nil => simp [flush]
    | cons q B ih =>
      simp only [flush, List.map_cons, List.sum_cons] at ih ⊢
      exact add_le_add (mul_le_mul (p.opWeight_flushIn_le _) (p.opWeight_flushIn_le _)
        (opWeight_nonneg _) (opWeight_nonneg _)) ih
  induction Bs with
  | nil => simp
  | cons B Bs ih =>
    simp only [List.map_cons, List.sum_cons] at ih ⊢
    exact add_le_add (hB B) ih

/-- **A row at the operand exponents is `opBlockVal` at the flushed inputs**: for every FDPA
with `alignRef = .operand`, with or without input flush, every input format, every `c` and
every list of pairs, `blockVal c ps` is `opBlockVal c (flush ps)`. -/
theorem blockVal_operand_flush (p : FDPA) (hp : p.alignRef = .operand) {fi : FloatFormat}
    (c : ℝ) (ps : List (Model fi × Model fi)) :
    p.blockVal c ps = p.opBlockVal c (p.flush ps) := by
  simp only [blockVal, opBlockVal, hp, AlignRule.atOperands, ite_true, alignedSumOfAt_operand,
    p.inAddends_eq_flush]

/-- For every FDPA with `alignRef = .operand`, no interleave and the addend inside the block,
with or without input flush, every input format, every `c` and every list of blocks, `chainVal`
is `opChainVal` over the flushed blocks. -/
theorem chainVal_operand_flush (p : FDPA) (hp : p.alignRef = .operand)
    (hil : p.interleave = none) (had : p.addend = .inBlock) {fi : FloatFormat} :
    ∀ (c : ℝ) (Bs : List (List (Model fi × Model fi))),
      p.chainVal c Bs = p.opChainVal c (Bs.map p.flush)
  | _, [] => rfl
  | c, B :: Bs => by
    simp only [chainVal, opChainVal, stepVal, hil, had, List.map_cons,
      blockVal_operand_flush p hp]
    exact chainVal_operand_flush p hp hil had _ Bs

/-- **The chain bound of a row at the operand exponents at flushed inputs** (`opDot_error` over
`flush`): for every FDPA with `alignRef = .operand`, no interleave and the addend inside the
block, with or without input flush, every input format, every `c` and every list of `J` blocks
of at most `L` pairs, the chain misses `c` plus the exact dot product of the original inputs by
at most `((1 + α)^J - 1) · (|c| + 2 ^ emin(out) + Σ opWeight x · opWeight y + ηOut / α)`, the
weights of the original inputs and `α = rate`, plus the flush errors `Σ flushErr B`. -/
theorem dot_error_operand_flush (p : FDPA) (hp : p.alignRef = .operand)
    (hil : p.interleave = none) (had : p.addend = .inBlock) {fi : FloatFormat} (c : ℝ)
    (Bs : List (List (Model fi × Model fi))) (hL : ∀ B ∈ Bs, B.length ≤ p.L) :
    |p.chainVal c Bs - (c + (Bs.map fun B => (exactProds B).sum).sum)| ≤
      ((1 + p.rate) ^ Bs.length - 1) *
        (|c| + 2 ^ p.out.minNormalExponent +
          (Bs.map fun B => (B.map fun q => opWeight q.1 * opWeight q.2).sum).sum +
            p.ηOut / p.rate) + (Bs.map p.flushErr).sum := by
  have hL' : ∀ B ∈ Bs.map p.flush, B.length ≤ p.L := by
    intro B hB
    obtain ⟨B', hB', rfl⟩ := List.mem_map.mp hB
    simpa [flush] using hL B' hB'
  have h := p.opDot_error c (Bs.map p.flush) hL'
  rw [List.length_map, ← p.chainVal_operand_flush hp hil had] at h
  have hw := p.sum_blocks_opWeight_flush_le Bs
  have he := p.abs_sum_blocks_flush_sub_le Bs
  have hk : 0 ≤ (1 + p.rate) ^ Bs.length - 1 := by
    have := one_le_pow₀ (n := Bs.length) (by linarith [p.rate_pos] : (1 : ℝ) ≤ 1 + p.rate)
    linarith
  have hm := mul_le_mul_of_nonneg_left (a := (1 + p.rate) ^ Bs.length - 1)
    (b := |c| + 2 ^ p.out.minNormalExponent +
      ((Bs.map p.flush).map fun B => (B.map fun q => opWeight q.1 * opWeight q.2).sum).sum +
        p.ηOut / p.rate)
    (c := |c| + 2 ^ p.out.minNormalExponent +
      (Bs.map fun B => (B.map fun q => opWeight q.1 * opWeight q.2).sum).sum +
        p.ηOut / p.rate) (by linarith) hk
  have e3 := abs_sub_le (p.chainVal c Bs)
    (c + ((Bs.map p.flush).map fun B => (exactProds B).sum).sum)
    (c + (Bs.map fun B => (exactProds B).sum).sum)
  rw [show c + ((Bs.map p.flush).map fun B => (exactProds B).sum).sum -
      (c + (Bs.map fun B => (exactProds B).sum).sum) =
      ((Bs.map p.flush).map fun B => (exactProds B).sum).sum -
        (Bs.map fun B => (exactProds B).sum).sum by ring] at e3
  linarith

/-- **A row at the operand exponents is `opBlockVal`** (`blockVal_operand_flush` with `flush` the
identity, a corollary): for every FDPA with `alignRef = .operand` and no input flush, every input
format, every `c` and every list of pairs, `blockVal` is `opBlockVal`. -/
theorem blockVal_operand (p : FDPA) (hp : p.alignRef = .operand) (hftz : p.ftzInputs = false)
    {fi : FloatFormat} (c : ℝ) (ps : List (Model fi × Model fi)) :
    p.blockVal c ps = p.opBlockVal c ps := by
  simp only [p.blockVal_operand_flush hp, p.flush_of_ftz hftz, id_eq]

/-- For every FDPA with `alignRef = .operand`, no input flush, no interleave and the addend
inside the block, every input format, every `c` and every list of blocks, `chainVal` is
`opChainVal` (`chainVal_operand_flush` with `flush` the identity, a corollary). -/
theorem chainVal_operand (p : FDPA) (hp : p.alignRef = .operand) (hftz : p.ftzInputs = false)
    (hil : p.interleave = none) (had : p.addend = .inBlock) {fi : FloatFormat} :
    ∀ (c : ℝ) (Bs : List (List (Model fi × Model fi))), p.chainVal c Bs = p.opChainVal c Bs :=
  fun c Bs => by simp only [p.chainVal_operand_flush hp hil had, p.flush_of_ftz hftz, List.map_id]

/-- **The chain bound of a row at the operand exponents** (`dot_error_operand_flush` with no
flush error, a corollary): for every FDPA with `alignRef = .operand`, no input flush, no
interleave and the addend inside the block, every input format, every `c` and every list of `J`
blocks of at most `L` pairs, the chain misses `c` plus the exact dot product by at most
`((1 + α)^J - 1) · (|c| + 2 ^ emin(out) + Σ opWeight x · opWeight y + ηOut / α)`, `α = rate`. -/
theorem dot_error_operand (p : FDPA) (hp : p.alignRef = .operand) (hftz : p.ftzInputs = false)
    (hil : p.interleave = none) (had : p.addend = .inBlock) {fi : FloatFormat} (c : ℝ)
    (Bs : List (List (Model fi × Model fi))) (hL : ∀ B ∈ Bs, B.length ≤ p.L) :
    |p.chainVal c Bs - (c + (Bs.map fun B => (exactProds B).sum).sum)| ≤
      ((1 + p.rate) ^ Bs.length - 1) *
        (|c| + 2 ^ p.out.minNormalExponent +
          (Bs.map fun B => (B.map fun q => opWeight q.1 * opWeight q.2).sum).sum +
            p.ηOut / p.rate) := by
  simpa only [p.sum_flushErr_of_ftz hftz, add_zero] using
    p.dot_error_operand_flush hp hil had c Bs hL

/-- **The one-block bound at either exponent source**: for every FDPA without
input flush, every input format, every accumulator value `c` and every list of at most `L`
pairs, the block misses `c + Σ prods` by at most
`rate · (|c| + 2 ^ emin(out) + Σ opWeight x · opWeight y) + slack`, whether `alignRef` reads the
addends' value exponents or their operand exponents (`AlignRule.atOperands`), under every
rule. -/
theorem block_error (p : FDPA) (hftz : p.ftzInputs = false) {fi : FloatFormat} (c : ℝ)
    (ps : List (Model fi × Model fi)) (hL : ps.length ≤ p.L) :
    |p.blockVal c ps - (c + (exactProds ps).sum)| ≤
      p.rate * (|c| + 2 ^ p.out.minNormalExponent +
        (ps.map fun q => opWeight q.1 * opWeight q.2).sum) + p.slack := by
  have hm : (0 : ℝ) < 2 ^ p.out.minNormalExponent := zpow_pos (by norm_num) _
  have hw := sum_opWeight_nonneg ps
  have hX : |c + (exactProds ps).sum| ≤ |c| + 2 ^ p.out.minNormalExponent +
      (ps.map fun q => opWeight q.1 * opWeight q.2).sum := by
    have := abs_add_le c (exactProds ps).sum
    have := abs_sum_exactProds_le ps
    linarith
  have hP := sum_abs_exactProds_le ps
  have hWa := two_zpow_le_of_mem_opAddends p.out c ps
  generalize (ps.map fun q => opWeight q.1 * opWeight q.2).sum = S at hw hX hP hWa ⊢
  generalize hWd : |c| + 2 ^ p.out.minNormalExponent + S = W at hX hWa ⊢
  have hW : 0 ≤ W := by rw [← hWd]; positivity
  have hn : (ps.length : ℝ) + 1 ≤ p.L + 1 := by exact_mod_cast Nat.succ_le_succ hL
  have hB : 0 ≤ 2 ^ (-(p.F : ℤ)) * W + capTerm p.alignRef p.F :=
    add_nonneg (by positivity) (capTerm_nonneg _ _)
  unfold blockVal
  refine (round_compose (u := p.uOut) (η := p.ηOut)
    (B := (p.L + 1) * (2 ^ (-(p.F : ℤ)) * W + capTerm p.alignRef p.F)) p.uOut_pos.le
    (Model.abs_roundAt_sub_le_mode p.out _ p.outRnd) ?_).trans ?_
  · split
    · rw [p.inAddends_of_ftz hftz]
      have h := abs_alignedSumOfAt_sub_le p.alignRnd p.F p.alignRef (p.opSubnormalCase c ps)
        (opAddends p.out c ps) hW hWa
      have hv : ((opAddends p.out c ps).map (·.1)).sum = c + (exactProds ps).sum := by
        simp [opAddends, exactProds, Function.comp_def]
      have hl : ((opAddends p.out c ps).length : ℝ) = ps.length + 1 := by simp [opAddends]
      rw [hv, hl] at h
      exact h.trans (mul_le_mul_of_nonneg_right hn hB)
    · have hread : (ps.map fun q => p.inVal q.1 * p.inVal q.2) = exactProds ps := by
        simp [inVal, exactProds, hftz]
      rw [hread]
      have h := abs_alignedSumAt_sub_le p.alignRnd p.F p.alignRef
        (p.subnormalCase c (exactProds ps)) (c :: exactProds ps)
      simp only [List.map_cons, List.sum_cons, List.length_cons, Nat.cast_succ] at h
      have hlen : ((exactProds ps).length : ℝ) = ps.length := by simp [exactProds]
      rw [hlen] at h
      refine h.trans ?_
      have h1 : |c| + ((exactProds ps).map (|·|)).sum ≤ W := by rw [← hWd]; linarith
      have h2 : (0 : ℝ) ≤ 2 ^ (-(p.F : ℤ)) := by positivity
      have h3 := mul_le_mul_of_nonneg_left h1 h2
      have h4 : 0 ≤ 2 ^ (-(p.F : ℤ)) * (|c| + ((exactProds ps).map (|·|)).sum) +
          capTerm p.alignRef p.F :=
        add_nonneg (mul_nonneg h2 (add_nonneg (abs_nonneg _) (sum_abs_nonneg _)))
          (capTerm_nonneg _ _)
      exact mul_le_mul hn (by linarith) h4 (by positivity)
  · have hu := mul_le_mul_of_nonneg_left hX p.uOut_pos.le
    have e : p.rate * W + p.slack = p.uOut * W + p.ηOut +
        (1 + p.uOut) * ((p.L + 1) * (2 ^ (-(p.F : ℤ)) * W + capTerm p.alignRef p.F)) := by
      unfold rate slack; ring
    linarith

/-- The chain bound at either exponent source from any accumulated error: for
every FDPA without input flush or interleave and with the addend inside the block, started `j`
blocks in with error at most `((1 + α)^j - 1) · M`, the chain over `Bs` ends within
`((1 + α)^(j + |Bs|) - 1) · M`, where `M = W + β / α` and `W` bounds the running exact value,
`2 ^ emin(out)` and the weights still to come. -/
theorem chain_error_weights (p : FDPA) (hftz : p.ftzInputs = false) (hil : p.interleave = none)
    (had : p.addend = .inBlock) {fi : FloatFormat} {W : ℝ} :
    ∀ (Bs : List (List (Model fi × Model fi))) (r x : ℝ) (j : ℕ), (∀ B ∈ Bs, B.length ≤ p.L) →
      |r - x| ≤ ((1 + p.rate) ^ j - 1) * (W + p.slack / p.rate) →
      |x| + 2 ^ p.out.minNormalExponent +
          (Bs.map fun B => (B.map fun q => opWeight q.1 * opWeight q.2).sum).sum ≤ W →
      |p.chainVal r Bs - (x + (Bs.map fun B => (exactProds B).sum).sum)| ≤
        ((1 + p.rate) ^ (j + Bs.length) - 1) * (W + p.slack / p.rate)
  | [], r, x, j, _, hD, _ => by simpa [chainVal] using hD
  | B :: Bs, r, x, j, hL, hD, hW => by
    simp only [chainVal, List.map_cons, List.sum_cons, List.length_cons] at hW ⊢
    have hsv : p.stepVal r B = p.blockVal r B := by simp only [stepVal, hil, had]
    rw [hsv]
    have hR : 0 ≤ (Bs.map fun B => (B.map fun q => opWeight q.1 * opWeight q.2).sum).sum :=
      List.sum_nonneg fun y hy => by
        obtain ⟨B', -, rfl⟩ := List.mem_map.mp hy
        exact sum_opWeight_nonneg _
    have hPQ := abs_sum_exactProds_le B
    have e0 := abs_sub_le (p.blockVal r B) (r + (exactProds B).sum) (x + (exactProds B).sum)
    rw [show r + (exactProds B).sum - (x + (exactProds B).sum) = r - x by ring] at e0
    have hb : |r| + 2 ^ p.out.minNormalExponent +
        (B.map fun q => opWeight q.1 * opWeight q.2).sum ≤ W + |r - x| := by
      have e1 := abs_add_le (r - x) x
      rw [sub_add_cancel] at e1
      linarith
    have hαM : p.rate * (W + p.slack / p.rate) = p.rate * W + p.slack := by
      rw [mul_add, mul_div_cancel₀ _ p.rate_pos.ne']
    have hstep := op_chain_step p.rate_pos.le hαM e0
      (p.block_error hftz r B (hL B (List.mem_cons_self ..))) hb hD
    have hstep' : |p.blockVal r B - (x + (exactProds B).sum)| ≤
        ((1 + p.rate) ^ (j + 1) - 1) * (W + p.slack / p.rate) :=
      hstep.trans (le_of_eq (by ring))
    have := p.chain_error_weights hftz hil had Bs (p.blockVal r B) (x + (exactProds B).sum)
      (j + 1) (fun B' h => hL B' (List.mem_cons_of_mem _ h)) hstep'
      (by have := abs_add_le x (exactProds B).sum; linarith)
    rw [show j + (Bs.length + 1) = j + 1 + Bs.length by omega, ← add_assoc x]
    exact this

/-- **The chain bound at either exponent source**: for every FDPA without input
flush or interleave and with the addend inside the block, at value or operand exponents under
every rule, every input format, every accumulator value `c` and every list of `J` blocks of at
most `L` pairs, the chain misses `c` plus the exact dot product by at most
`((1 + α)^J - 1) · (|c| + 2 ^ emin(out) + Σ opWeight x · opWeight y + β / α)`, with `α = rate`
and `β = slack`. -/
theorem dot_error_weights (p : FDPA) (hftz : p.ftzInputs = false) (hil : p.interleave = none)
    (had : p.addend = .inBlock) {fi : FloatFormat} (c : ℝ)
    (Bs : List (List (Model fi × Model fi))) (hL : ∀ B ∈ Bs, B.length ≤ p.L) :
    |p.chainVal c Bs - (c + (Bs.map fun B => (exactProds B).sum).sum)| ≤
      ((1 + p.rate) ^ Bs.length - 1) *
        (|c| + 2 ^ p.out.minNormalExponent +
          (Bs.map fun B => (B.map fun q => opWeight q.1 * opWeight q.2).sum).sum +
            p.slack / p.rate) := by
  have h := p.chain_error_weights hftz hil had Bs c c 0 hL (by simp) le_rfl
  rwa [zero_add] at h

/-! ### The interleaved invocation (B112)

An invocation with `interleave = some .alternate` is two blocks of the one-block version
`{ p with interleave := none }`: the pairs at even positions, then those at odd positions,
accumulating onto the first. So a chain of interleaved invocations over `Bs` is the one-block
chain over `splitBlocks Bs`, each block replaced by its two halves (`chainVal_alternate`), and
its bound is `dot_error_weights` at the one-block version over twice as many blocks
(`dot_error_alternate`). -/

/-- Each block of `Bs` replaced by its pairs at even positions, then its pairs at odd
positions. -/
def splitBlocks {α : Type} (Bs : List (List α)) : List (List α) :=
  Bs.flatMap fun B => [(evenOddSplit B).1, (evenOddSplit B).2]

private theorem sum_map_evenOddSplit {α : Type} (f : α → ℝ) :
    ∀ l : List α, ((evenOddSplit l).1.map f).sum + ((evenOddSplit l).2.map f).sum =
      (l.map f).sum
  | [] => by simp [evenOddSplit]
  | y :: ys => by
    have ih := sum_map_evenOddSplit f ys
    simp only [evenOddSplit, List.map_cons, List.sum_cons]
    linarith

private theorem length_evenOddSplit {α : Type} : ∀ l : List α,
    (evenOddSplit l).1.length = (l.length + 1) / 2 ∧ (evenOddSplit l).2.length = l.length / 2
  | [] => by simp [evenOddSplit]
  | x :: xs => by
    obtain ⟨h1, h2⟩ := length_evenOddSplit xs
    refine ⟨?_, ?_⟩
    · show (evenOddSplit xs).2.length + 1 = (xs.length + 1 + 1) / 2
      omega
    · show (evenOddSplit xs).1.length = (xs.length + 1) / 2
      exact h1

private theorem sum_splitBlocks {α : Type} (f : List α → ℝ)
    (hf : ∀ B, f (evenOddSplit B).1 + f (evenOddSplit B).2 = f B) :
    ∀ Bs : List (List α), ((splitBlocks Bs).map f).sum = (Bs.map f).sum
  | [] => rfl
  | B :: Bs => by
    have ih := sum_splitBlocks f hf Bs
    simp only [splitBlocks, List.flatMap_cons, List.cons_append, List.nil_append,
      List.map_cons, List.sum_cons] at ih ⊢
    rw [ih, ← hf B]
    ring

private theorem length_splitBlocks {α : Type} :
    ∀ Bs : List (List α), (splitBlocks Bs).length = 2 * Bs.length
  | [] => rfl
  | B :: Bs => by
    have ih := length_splitBlocks Bs
    simp only [splitBlocks, List.flatMap_cons, List.cons_append, List.nil_append,
      List.length_cons] at ih ⊢
    omega

private theorem chainVal_split (p q : FDPA) {fi : FloatFormat}
    (hstep : ∀ (c : ℝ) (B : List (Model fi × Model fi)),
      p.stepVal c B = q.stepVal (q.stepVal c (evenOddSplit B).1) (evenOddSplit B).2) :
    ∀ (c : ℝ) (Bs : List (List (Model fi × Model fi))),
      p.chainVal c Bs = q.chainVal c (splitBlocks Bs)
  | _, [] => rfl
  | c, B :: Bs => by
    show p.chainVal (p.stepVal c B) Bs = _
    rw [hstep, chainVal_split p q hstep _ Bs]
    simp only [splitBlocks, List.flatMap_cons, List.cons_append, List.nil_append, chainVal]

/-- **An interleaved chain is a one-block chain over the split blocks**: for every FDPA with
`interleave = some .alternate` and the addend inside the block, every input format, every `c`
and every list of blocks `Bs`, `chainVal` is the chain of the one-block version
`{ p with interleave := none }` over `splitBlocks Bs`. -/
theorem chainVal_alternate (p : FDPA) (hil : p.interleave = some .alternate)
    (had : p.addend = .inBlock) {fi : FloatFormat} :
    ∀ (c : ℝ) (Bs : List (List (Model fi × Model fi))),
      p.chainVal c Bs = ({ p with interleave := none } : FDPA).chainVal c (splitBlocks Bs) := by
  have hq : ∀ (x : ℝ) (B : List (Model fi × Model fi)),
      ({ p with interleave := none } : FDPA).stepVal x B = p.blockVal x B := by
    intro x B
    simp only [stepVal, had]
    rfl
  refine chainVal_split p _ fun c B => ?_
  rw [hq, hq]
  simp only [stepVal, hil, had]

/-- **The chain bound of interleaved invocations** (`dot_error_weights` at the one-block
version, a corollary): for every FDPA without input flush, with `interleave = some .alternate`
and the addend inside the block, at value or operand exponents under every rule, every input
format, every accumulator value `c` and every list of `J` blocks of at most `2 L` pairs, the
chain misses `c` plus the exact dot product by at most
`((1 + α)^(2 J) - 1) · (|c| + 2 ^ emin(out) + Σ opWeight x · opWeight y + β / α)`, with
`α = rate` and `β = slack`. -/
theorem dot_error_alternate (p : FDPA) (hftz : p.ftzInputs = false)
    (hil : p.interleave = some .alternate) (had : p.addend = .inBlock) {fi : FloatFormat}
    (c : ℝ) (Bs : List (List (Model fi × Model fi))) (hL : ∀ B ∈ Bs, B.length ≤ 2 * p.L) :
    |p.chainVal c Bs - (c + (Bs.map fun B => (exactProds B).sum).sum)| ≤
      ((1 + p.rate) ^ (2 * Bs.length) - 1) *
        (|c| + 2 ^ p.out.minNormalExponent +
          (Bs.map fun B => (B.map fun q => opWeight q.1 * opWeight q.2).sum).sum +
            p.slack / p.rate) := by
  have hL' : ∀ B ∈ splitBlocks Bs, B.length ≤ ({ p with interleave := none } : FDPA).L := by
    intro B hB
    obtain ⟨B', hB', hm⟩ := List.mem_flatMap.mp hB
    obtain ⟨h1, h2⟩ := length_evenOddSplit B'
    have h := hL B' hB'
    simp only [List.mem_cons, List.not_mem_nil, or_false] at hm
    rcases hm with rfl | rfl
    · rw [h1]; show _ ≤ p.L; omega
    · rw [h2]; show _ ≤ p.L; omega
  have h := ({ p with interleave := none } : FDPA).dot_error_weights hftz rfl had c
    (splitBlocks Bs) hL'
  have e1 : ({ p with interleave := none } : FDPA).rate = p.rate := rfl
  have e2 : ({ p with interleave := none } : FDPA).slack = p.slack := rfl
  have e3 : ({ p with interleave := none } : FDPA).out = p.out := rfl
  rw [e1, e2, e3] at h
  rw [sum_splitBlocks (fun B => (exactProds B).sum) (fun B => by
      simpa only [exactProds] using sum_map_evenOddSplit (fun q => q.1.toReal * q.2.toReal) B),
    sum_splitBlocks (fun B : List (Model fi × Model fi) =>
        (B.map fun q => opWeight q.1 * opWeight q.2).sum)
      (fun B => by
        simpa only using sum_map_evenOddSplit (fun q => opWeight q.1 * opWeight q.2) B),
    length_splitBlocks] at h
  rw [p.chainVal_alternate hil had]
  exact h

/-- **The late addend at either exponent source** (`block_error` at `c = 0`, by composition):
for every FDPA without input flush, without interleave and with the late addend, at value or
operand exponents under every rule, every input format, every `c` and at most `L` pairs, the
late-addend value misses `c + Σ prods` by the nearest rounding's error of `c` plus the block's
value, the block at `c = 0` within `rate · (2 ^ emin(out) + Σ opWeight x · opWeight y) + slack`. -/
theorem step_error_late_weights (p : FDPA) (hftz : p.ftzInputs = false)
    (hil : p.interleave = none) (had : p.addend = .late) {fi : FloatFormat} (c : ℝ)
    (ps : List (Model fi × Model fi)) (hL : ps.length ≤ p.L) :
    |p.stepVal c ps - (c + (exactProds ps).sum)| ≤
      Model.unitRoundoffIn p.out .nearest * |c + (exactProds ps).sum| +
        Model.underflowErrorIn p.out .nearest +
        (1 + Model.unitRoundoffIn p.out .nearest) *
          (p.rate * (2 ^ p.out.minNormalExponent +
            (ps.map fun q => opWeight q.1 * opWeight q.2).sum) + p.slack) := by
  have h0 := p.block_error hftz 0 ps hL
  simp only [zero_add, abs_zero] at h0
  have hstep : p.stepVal c ps = Model.roundAt p.out (c + p.blockVal 0 ps) .nearest := by
    simp only [stepVal, hil, had]
  rw [hstep]
  refine round_compose (Model.unitRoundoffIn_pos _ _).le
    (Model.abs_roundAt_sub_le_mode p.out _ .nearest) ?_
  rw [show c + p.blockVal 0 ps - (c + (exactProds ps).sum) =
    p.blockVal 0 ps - (exactProds ps).sum by ring]
  exact h0

/-- **The late addend with interleave** (`dot_error_alternate` at `c = 0` and one block, by
composition): for every FDPA without input flush, with `interleave = some .alternate` and the
late addend, at value or operand exponents under every rule, every input format, every `c` and
at most `2 L` pairs, the value misses `c + Σ prods` by the nearest rounding's error of `c` plus
the interleaved block's value, that block at `c = 0` within
`((1 + α)^2 - 1) · (2 ^ emin(out) + Σ opWeight x · opWeight y + β / α)`, with `α = rate` and
`β = slack`. -/
theorem step_error_late_alternate (p : FDPA) (hftz : p.ftzInputs = false)
    (hil : p.interleave = some .alternate) (had : p.addend = .late) {fi : FloatFormat} (c : ℝ)
    (ps : List (Model fi × Model fi)) (hL : ps.length ≤ 2 * p.L) :
    |p.stepVal c ps - (c + (exactProds ps).sum)| ≤
      Model.unitRoundoffIn p.out .nearest * |c + (exactProds ps).sum| +
        Model.underflowErrorIn p.out .nearest +
        (1 + Model.unitRoundoffIn p.out .nearest) *
          (((1 + p.rate) ^ 2 - 1) * (2 ^ p.out.minNormalExponent +
            (ps.map fun q => opWeight q.1 * opWeight q.2).sum + p.slack / p.rate)) := by
  have h0 := ({ p with addend := .inBlock } : FDPA).dot_error_alternate hftz hil rfl 0 [ps]
    (by simpa using hL)
  have e1 : ({ p with addend := .inBlock } : FDPA).rate = p.rate := rfl
  have e2 : ({ p with addend := .inBlock } : FDPA).slack = p.slack := rfl
  have e3 : ({ p with addend := .inBlock } : FDPA).out = p.out := rfl
  rw [e1, e2, e3] at h0
  simp only [List.map_cons, List.map_nil, List.sum_cons, List.sum_nil, add_zero, zero_add,
    abs_zero, List.length_cons, List.length_nil, mul_one] at h0
  have hstep : p.stepVal c ps =
      Model.roundAt p.out (c + ({ p with addend := .inBlock } : FDPA).chainVal 0 [ps])
        .nearest := by
    show (match p.addend with
      | .inBlock => _
      | .late => Model.roundAt p.out (c + (match p.interleave with
          | none => p.blockVal 0 ps
          | some .alternate => p.blockVal (p.blockVal 0 (evenOddSplit ps).1)
              (evenOddSplit ps).2)) .nearest) = _
    rw [had, hil]
    rfl
  rw [hstep]
  refine round_compose (Model.unitRoundoffIn_pos _ _).le
    (Model.abs_roundAt_sub_le_mode p.out _ .nearest) ?_
  rw [show c + ({ p with addend := .inBlock } : FDPA).chainVal 0 [ps] -
      (c + (exactProds ps).sum) =
    ({ p with addend := .inBlock } : FDPA).chainVal 0 [ps] - (exactProds ps).sum by ring]
  exact h0

/-- The per-invocation rate of a late-addend chain whose block has the rate `κ`:
`u + (1 + u) κ`, with `u` the round-to-nearest unit roundoff of `out`. -/
noncomputable def lateRate (p : FDPA) (κ : ℝ) : ℝ :=
  Model.unitRoundoffIn p.out .nearest + (1 + Model.unitRoundoffIn p.out .nearest) * κ

/-- The per-invocation absolute term of a late-addend chain whose block has the absolute term
`σ`: `η + (1 + u) σ`, with `u` and `η` the round-to-nearest unit roundoff and underflow error of
`out`. -/
noncomputable def lateSlack (p : FDPA) (σ : ℝ) : ℝ :=
  Model.underflowErrorIn p.out .nearest + (1 + Model.unitRoundoffIn p.out .nearest) * σ

private theorem lateRate_pos (p : FDPA) {κ : ℝ} (hκ : 0 ≤ κ) : 0 < p.lateRate κ := by
  have := Model.unitRoundoffIn_pos p.out .nearest
  unfold lateRate
  positivity

/-- A chain whose every step of at most `n` pairs misses `r + Σ prods` by at most
`α · (|r| + 2 ^ emin(out) + Σ opWeight x · opWeight y) + β` misses its exact value by the
`(1 + α)`-geometric bound. -/
private theorem chain_of_step (p : FDPA) {fi : FloatFormat} {n : ℕ} {α β : ℝ} (hα : 0 < α)
    (hs : ∀ (r : ℝ) (B : List (Model fi × Model fi)), B.length ≤ n →
      |p.stepVal r B - (r + (exactProds B).sum)| ≤
        α * (|r| + 2 ^ p.out.minNormalExponent +
          (B.map fun q => opWeight q.1 * opWeight q.2).sum) + β) {W : ℝ} :
    ∀ (Bs : List (List (Model fi × Model fi))) (r x : ℝ) (j : ℕ), (∀ B ∈ Bs, B.length ≤ n) →
      |r - x| ≤ ((1 + α) ^ j - 1) * (W + β / α) →
      |x| + 2 ^ p.out.minNormalExponent +
          (Bs.map fun B => (B.map fun q => opWeight q.1 * opWeight q.2).sum).sum ≤ W →
      |p.chainVal r Bs - (x + (Bs.map fun B => (exactProds B).sum).sum)| ≤
        ((1 + α) ^ (j + Bs.length) - 1) * (W + β / α)
  | [], r, x, j, _, hD, _ => by simpa [chainVal] using hD
  | B :: Bs, r, x, j, hL, hD, hW => by
    simp only [chainVal, List.map_cons, List.sum_cons, List.length_cons] at hW ⊢
    have hR : 0 ≤ (Bs.map fun B => (B.map fun q => opWeight q.1 * opWeight q.2).sum).sum :=
      List.sum_nonneg fun y hy => by
        obtain ⟨B', -, rfl⟩ := List.mem_map.mp hy
        exact sum_opWeight_nonneg _
    have hPQ := abs_sum_exactProds_le B
    have e0 := abs_sub_le (p.stepVal r B) (r + (exactProds B).sum) (x + (exactProds B).sum)
    rw [show r + (exactProds B).sum - (x + (exactProds B).sum) = r - x by ring] at e0
    have hb : |r| + 2 ^ p.out.minNormalExponent +
        (B.map fun q => opWeight q.1 * opWeight q.2).sum ≤ W + |r - x| := by
      have e1 := abs_add_le (r - x) x
      rw [sub_add_cancel] at e1
      linarith
    have hαM : α * (W + β / α) = α * W + β := by
      rw [mul_add, mul_div_cancel₀ _ hα.ne']
    have hstep := op_chain_step hα.le hαM e0 (hs r B (hL B (List.mem_cons_self ..))) hb hD
    have hstep' : |p.stepVal r B - (x + (exactProds B).sum)| ≤
        ((1 + α) ^ (j + 1) - 1) * (W + β / α) :=
      hstep.trans (le_of_eq (by ring))
    have := chain_of_step p hα hs Bs (p.stepVal r B) (x + (exactProds B).sum) (j + 1)
      (fun B' h => hL B' (List.mem_cons_of_mem _ h)) hstep'
      (by have := abs_add_le x (exactProds B).sum; linarith)
    rw [show j + (Bs.length + 1) = j + 1 + Bs.length by omega, ← add_assoc x]
    exact this

/-- **The chain bound of late-addend invocations** (`step_error_late_weights`, by composition):
for every FDPA without input flush or interleave and with the late addend, at value or operand
exponents under every rule, every input format, every accumulator value `c` and every list of
`J` blocks of at most `L` pairs, the chain misses `c` plus the exact dot product by at most
`((1 + α)^J - 1) · (|c| + 2 ^ emin(out) + Σ opWeight x · opWeight y + β / α)`, with
`α = lateRate rate` and `β = lateSlack slack`. -/
theorem dot_error_late (p : FDPA) (hftz : p.ftzInputs = false) (hil : p.interleave = none)
    (had : p.addend = .late) {fi : FloatFormat} (c : ℝ)
    (Bs : List (List (Model fi × Model fi))) (hL : ∀ B ∈ Bs, B.length ≤ p.L) :
    |p.chainVal c Bs - (c + (Bs.map fun B => (exactProds B).sum).sum)| ≤
      ((1 + p.lateRate p.rate) ^ Bs.length - 1) *
        (|c| + 2 ^ p.out.minNormalExponent +
          (Bs.map fun B => (B.map fun q => opWeight q.1 * opWeight q.2).sum).sum +
            p.lateSlack p.slack / p.lateRate p.rate) := by
  have hs : ∀ (r : ℝ) (B : List (Model fi × Model fi)), B.length ≤ p.L →
      |p.stepVal r B - (r + (exactProds B).sum)| ≤
        p.lateRate p.rate * (|r| + 2 ^ p.out.minNormalExponent +
          (B.map fun q => opWeight q.1 * opWeight q.2).sum) + p.lateSlack p.slack := by
    intro r B hB
    have h := p.step_error_late_weights hftz hil had r B hB
    have hu := (Model.unitRoundoffIn_pos p.out .nearest).le
    have hr := p.rate_pos.le
    have hm : (0 : ℝ) < 2 ^ p.out.minNormalExponent := zpow_pos (by norm_num) _
    have hS := abs_sum_exactProds_le B
    have h1 : |r + (exactProds B).sum| ≤ |r| + 2 ^ p.out.minNormalExponent +
        (B.map fun q => opWeight q.1 * opWeight q.2).sum :=
      (abs_add_le _ _).trans (by linarith)
    have h2 := mul_le_mul_of_nonneg_left h1 hu
    have h3 : 2 ^ p.out.minNormalExponent + (B.map fun q => opWeight q.1 * opWeight q.2).sum ≤
        |r| + 2 ^ p.out.minNormalExponent +
          (B.map fun q => opWeight q.1 * opWeight q.2).sum := by
      linarith [abs_nonneg r]
    have h4 := mul_le_mul_of_nonneg_left (mul_le_mul_of_nonneg_left h3 hr)
      (by linarith : (0 : ℝ) ≤ 1 + Model.unitRoundoffIn p.out .nearest)
    unfold lateRate lateSlack
    linarith
  have h := chain_of_step p (p.lateRate_pos p.rate_pos.le) hs Bs c c 0 hL (by simp) le_rfl
  rwa [zero_add] at h

/-- **The chain bound of interleaved late-addend invocations** (`step_error_late_alternate`, by
composition): for every FDPA without input flush, with `interleave = some .alternate` and the
late addend, at value or operand exponents under every rule, every input format, every
accumulator value `c` and every list of `J` blocks of at most `2 L` pairs, the chain misses `c`
plus the exact dot product by at most
`((1 + α)^J - 1) · (|c| + 2 ^ emin(out) + Σ opWeight x · opWeight y + β / α)`, with
`α = lateRate κ`, `β = lateSlack (κ · (slack / rate))` and `κ = (1 + rate)^2 - 1`. -/
theorem dot_error_late_alternate (p : FDPA) (hftz : p.ftzInputs = false)
    (hil : p.interleave = some .alternate) (had : p.addend = .late) {fi : FloatFormat} (c : ℝ)
    (Bs : List (List (Model fi × Model fi))) (hL : ∀ B ∈ Bs, B.length ≤ 2 * p.L) :
    |p.chainVal c Bs - (c + (Bs.map fun B => (exactProds B).sum).sum)| ≤
      ((1 + p.lateRate ((1 + p.rate) ^ 2 - 1)) ^ Bs.length - 1) *
        (|c| + 2 ^ p.out.minNormalExponent +
          (Bs.map fun B => (B.map fun q => opWeight q.1 * opWeight q.2).sum).sum +
            p.lateSlack (((1 + p.rate) ^ 2 - 1) * (p.slack / p.rate)) /
              p.lateRate ((1 + p.rate) ^ 2 - 1)) := by
  have hk : 0 ≤ (1 + p.rate) ^ 2 - 1 := by nlinarith [p.rate_pos]
  have hs : ∀ (r : ℝ) (B : List (Model fi × Model fi)), B.length ≤ 2 * p.L →
      |p.stepVal r B - (r + (exactProds B).sum)| ≤
        p.lateRate ((1 + p.rate) ^ 2 - 1) * (|r| + 2 ^ p.out.minNormalExponent +
          (B.map fun q => opWeight q.1 * opWeight q.2).sum) +
            p.lateSlack (((1 + p.rate) ^ 2 - 1) * (p.slack / p.rate)) := by
    intro r B hB
    have h := p.step_error_late_alternate hftz hil had r B hB
    have hu := (Model.unitRoundoffIn_pos p.out .nearest).le
    have hm : (0 : ℝ) < 2 ^ p.out.minNormalExponent := zpow_pos (by norm_num) _
    have hS := abs_sum_exactProds_le B
    have h1 : |r + (exactProds B).sum| ≤ |r| + 2 ^ p.out.minNormalExponent +
        (B.map fun q => opWeight q.1 * opWeight q.2).sum :=
      (abs_add_le _ _).trans (by linarith)
    have h2 := mul_le_mul_of_nonneg_left h1 hu
    have h3 : 2 ^ p.out.minNormalExponent + (B.map fun q => opWeight q.1 * opWeight q.2).sum ≤
        |r| + 2 ^ p.out.minNormalExponent +
          (B.map fun q => opWeight q.1 * opWeight q.2).sum := by
      linarith [abs_nonneg r]
    have h4 := mul_le_mul_of_nonneg_left (mul_le_mul_of_nonneg_left h3 hk)
      (by linarith : (0 : ℝ) ≤ 1 + Model.unitRoundoffIn p.out .nearest)
    unfold lateRate lateSlack
    linarith
  have h := chain_of_step p (p.lateRate_pos hk) hs Bs c c 0 hL (by simp) le_rfl
  rwa [zero_add] at h

end FDPA

/-! ## The fused block accumulation at operand exponents, as an operand-exponent chain

A word-level tensor-core fused aligning adder over the rationals, with the prefix `fuse`:
toward-zero truncation `fuseTrunc`, operand exponents `fuseExp`, the largest nonzero addend's
exponent `fuseTopExp`, the aligned pass `fuseSum`, the product addend `fuseAddend`, one pass
`fuseStep`, the passes `fuseFold` and the accumulation `fuseAcc`, with `fuseRound` above. A finite
result of `fuseAcc` is the value of `FDPA.opChainVal` at `fuseFDPA` over `fuseBlocks`
(`fuseFold_toReal`), which is `FDPA.chainVal` there (`fuseFDPA` reads `AlignRule.operand`,
`FDPA.chainVal_operand`), so its error bound `fuseAcc_ok` is a corollary of the bound at either
exponent source, `FDPA.dot_error_weights` (B112). -/

/-- `x` truncated toward zero to a multiple of `2 ^ e`, for every integer `e`. -/
def fuseTrunc (e : ℤ) (x : ℚ) : ℚ :=
  ((if 0 ≤ x then ⌊x / 2 ^ e⌋ else ⌈x / 2 ^ e⌉ : ℤ) : ℚ) * 2 ^ e

/-- The exponent an aligning adder gives the rational `x` of format `f`: `⌊log₂ |x|⌋`, raised to
`f`'s least normal exponent (`opExp` over the rationals, `fuseExp_eq_opExp`). -/
def fuseExp (f : FloatFormat) (x : ℚ) : ℤ := max (Int.log 2 |x|) f.minNormalExponent

/-- The largest exponent of a nonzero addend of `xs`, pairs of a value and its exponent; `none`
when every addend is zero. -/
def fuseTopExp (xs : List (ℚ × ℤ)) : Option ℤ := ((xs.filter (·.1 ≠ 0)).map (·.2)).max?

/-- One pass of the aligning adder over the addends `xs`: each value truncated toward zero to a
multiple of `2 ^ (E - p)`, `E = fuseTopExp xs`, and summed exactly; `0` when every addend is
zero. -/
def fuseSum (p : ℕ) (xs : List (ℚ × ℤ)) : ℚ :=
  match fuseTopExp xs with
  | none => 0
  | some E => (xs.map fun x => fuseTrunc (E - p) x.1).sum

/-- The addend of an input pair of format `fi`: the exact product of their values (`toRat?`, `0`
for a word that is not finite) and the sum of their exponents `fuseExp fi`. -/
def fuseAddend {fi : FloatFormat} (q : Model fi × Model fi) : ℚ × ℤ :=
  ((q.1.toRat?.getD 0) * (q.2.toRat?.getD 0),
    fuseExp fi (q.1.toRat?.getD 0) + fuseExp fi (q.2.toRat?.getD 0))

/-- One pass of the adder over the block `ps` from the running word `r` (with its exponent
`fuseExp fc`): `fuseRound` of `fuseSum p`; `r` itself when it is not finite. -/
def fuseStep {fi fc : FloatFormat} (p : ℕ) (r : Model fc) (ps : List (Model fi × Model fi)) :
    Model fc :=
  match r.toRat? with
  | none => r
  | some q => fuseRound fc (fuseSum p ((q, fuseExp fc q) :: ps.map fuseAddend))

/-- `J` passes of the adder from `r`, each over the next `n` pairs of `ps`. -/
def fuseFold {fi fc : FloatFormat} (n p : ℕ) :
    ℕ → Model fc → List (Model fi × Model fi) → Model fc
  | 0, r, _ => r
  | J + 1, r, ps => fuseFold n p J (fuseStep p r (ps.take n)) (ps.drop n)

/-- **The fused block accumulation**: the `K` pairs `(a k, b k)` in order, `n` to a block,
folded from `c` by `fuseStep p` in `⌈K / n⌉` passes. -/
def fuseAcc (fi fc : FloatFormat) (n p : ℕ) {K : ℕ} (a b : Fin K → Model fi) (c : Model fc) :
    Model fc :=
  fuseFold n p ((K + n - 1) / n) c (List.ofFn fun k => (a k, b k))

/-- The FDPA whose blocks `fuseStep` computes: blocks of `n` pairs, `p` fractional bits,
truncation in the alignment and into `fc`, the operand exponents (`AlignRule.operand`, so its
`blockVal` is `opBlockVal`, `FDPA.blockVal_operand`; round 95, B112), the addend inside the
block. -/
def fuseFDPA (fc : FloatFormat) (n p : ℕ) : FDPA :=
  { L := n, F := p, alignRnd := .towardZero, alignRef := .operand, addend := .inBlock,
    interleave := none, group := none, out := fc, outRnd := .towardZero, ftzInputs := false,
    scale := none }

/-- The blocks of `J` passes over `ps`, `n` elements to a pass (`fuseFold`'s `take` and
`drop`). -/
def fuseBlocks {α : Type*} (n : ℕ) : ℕ → List α → List (List α)
  | 0, _ => []
  | J + 1, ps => ps.take n :: fuseBlocks n J (ps.drop n)

/-- `fuseTrunc` is `alignAt .towardZero` over the rationals, for every `e` and `x`. -/
theorem fuseTrunc_cast (e : ℤ) (x : ℚ) :
    ((fuseTrunc e x : ℚ) : ℝ) = alignAt .towardZero e x := by
  have h2 : (0 : ℚ) < 2 ^ e := by positivity
  have hq : ((x / 2 ^ e : ℚ) : ℝ) = (x : ℝ) / 2 ^ e := by push_cast; rfl
  unfold fuseTrunc alignAt
  simp only [alignInt]
  rw [← hq, Rat.floor_cast, Rat.ceil_cast]
  have hiff : (0 : ℝ) ≤ ((x / 2 ^ e : ℚ) : ℝ) ↔ 0 ≤ x := by
    rw [Rat.cast_nonneg, le_div_iff₀ h2, zero_mul]
  by_cases hx : 0 ≤ x
  · rw [ite_eq_left hx, ite_eq_left (hiff.mpr hx)]; push_cast; rfl
  · rw [ite_eq_right hx, ite_eq_right (fun h => hx (hiff.mp h))]; push_cast; rfl

/-- `Int.log 2` of a rational is `Int.log 2` of its real cast. -/
private theorem int_log_ratCast (q : ℚ) : Int.log 2 (q : ℝ) = Int.log 2 q := by
  rcases le_or_gt q 0 with h | h
  · rw [Int.log_of_right_le_zero _ h, Int.log_of_right_le_zero _ (by exact_mod_cast h)]
  have hr : (0 : ℝ) < q := by exact_mod_cast h
  have key : ∀ x : ℤ, x ≤ Int.log 2 (q : ℝ) ↔ x ≤ Int.log 2 q := fun x => by
    rw [← Int.zpow_le_iff_le_log (by norm_num) hr, ← Int.zpow_le_iff_le_log (by norm_num) h]
    rw [show ((2 : ℕ) : ℝ) ^ x = ((((2 : ℕ) : ℚ) ^ x : ℚ) : ℝ) by push_cast; rfl]
    exact Rat.cast_le
  exact le_antisymm ((key _).mp le_rfl) ((key _).mpr le_rfl)

/-- `fuseExp` is `opExp` at the real cast, for every format and rational. -/
theorem fuseExp_eq_opExp (f : FloatFormat) (x : ℚ) : fuseExp f x = opExp f (x : ℝ) := by
  unfold fuseExp opExp
  rw [← Rat.cast_abs, int_log_ratCast]

/-- `fuseTopExp` is `topExpOf` at the real casts of the values, for every list of addends. -/
theorem fuseTopExp_eq (xs : List (ℚ × ℤ)) :
    fuseTopExp xs = topExpOf (xs.map fun x => ((x.1 : ℝ), x.2)) := by
  unfold fuseTopExp topExpOf
  rw [List.filter_map, List.map_map]
  congr 2
  apply List.filter_congr
  intro x _
  simp

/-- **`fuseSum` is the toward-zero `alignedSumOf`**: for every `p` and every list of addends, the
real cast of `fuseSum p xs` is `alignedSumOf .towardZero p` of the addends cast to the reals. -/
theorem fuseSum_cast (p : ℕ) (xs : List (ℚ × ℤ)) :
    ((fuseSum p xs : ℚ) : ℝ) = alignedSumOf .towardZero p (xs.map fun x => ((x.1 : ℝ), x.2)) := by
  unfold fuseSum alignedSumOf
  rw [← fuseTopExp_eq]
  cases fuseTopExp xs with
  | none => simp
  | some E =>
    simp only [Rat.cast_list_sum, List.map_map]
    congr 1
    apply List.map_congr_left
    intro x _
    simp [fuseTrunc_cast]

/-- The rational value of a finite word, cast to the reals, is its value. -/
private theorem toRat?_getD_cast {f : FloatFormat} {x : Model f} (hx : x.isFinite = true) :
    ((x.toRat?.getD 0 : ℚ) : ℝ) = x.toReal := by
  obtain ⟨q, hq, hqr⟩ := Model.Algebraic.exists_toRat?_of_isFinite hx
  rw [hq, Option.getD_some, hqr]

/-- **A finite pass is an operand-exponent block**: for every IEEE format `fc`, input format
`fi`, `n` and `p`, a finite running word `r` and a list `ps` of pairs of finite words, if
`fuseStep p r ps` is finite then its value is `(fuseFDPA fc n p).opBlockVal r.toReal ps`. -/
theorem fuseStep_toReal {fi fc : FloatFormat} (hfc : fc.isIEEE = true) (n p : ℕ) {r : Model fc}
    (hr : r.isFinite = true) {ps : List (Model fi × Model fi)}
    (hps : ∀ q ∈ ps, q.1.isFinite = true ∧ q.2.isFinite = true)
    (hf : (fuseStep p r ps).isFinite = true) :
    (fuseStep p r ps).toReal = (fuseFDPA fc n p).opBlockVal r.toReal ps := by
  obtain ⟨q, hq, hqr⟩ := Model.Algebraic.exists_toRat?_of_isFinite hr
  have hstep :
      fuseStep p r ps = fuseRound fc (fuseSum p ((q, fuseExp fc q) :: ps.map fuseAddend)) := by
    simp only [fuseStep, hq]
  rw [hstep] at hf ⊢
  rw [fuseRound_toReal_of_isFinite hfc hf, fuseSum_cast]
  unfold FDPA.opBlockVal opAddends
  simp only [fuseFDPA, List.map_cons, List.map_map, hqr, fuseExp_eq_opExp]
  congr 3
  apply List.map_congr_left
  intro y hy
  have h1 := toRat?_getD_cast (hps y hy).1
  have h2 := toRat?_getD_cast (hps y hy).2
  simp only [Function.comp_apply, fuseAddend, Rat.cast_mul, h1, h2, fuseExp_eq_opExp]

/-- A finite pass starts from a finite word. -/
private theorem fuseStep_finite {fi fc : FloatFormat} (p : ℕ) {r : Model fc}
    (ps : List (Model fi × Model fi)) (h : (fuseStep p r ps).isFinite = true) :
    r.isFinite = true := by
  unfold fuseStep at h
  cases hq : r.toRat? with
  | none => rw [hq] at h; exact h
  | some q => exact Model.Algebraic.isFinite_of_toRat?_eq_some hq

/-- A finite fold starts from a finite word. -/
private theorem fuseFold_finite {fi fc : FloatFormat} (n p : ℕ) :
    ∀ (J : ℕ) (r : Model fc) (ps : List (Model fi × Model fi)),
      (fuseFold n p J r ps).isFinite = true → r.isFinite = true
  | 0, _, _, h => h
  | J + 1, _, _, h => fuseStep_finite p _ (fuseFold_finite n p J _ _ h)

/-- **A finite fold is an operand-exponent chain**: for every IEEE format `fc`, input format `fi`,
`n`, `p` and `J`, every running word `r` and every list `ps` of pairs of finite words, if
`fuseFold n p J r ps` is finite then its value is `(fuseFDPA fc n p).opChainVal r.toReal` over the
blocks `fuseBlocks n J ps`. -/
theorem fuseFold_toReal {fi fc : FloatFormat} (hfc : fc.isIEEE = true) (n p : ℕ) :
    ∀ (J : ℕ) (r : Model fc) (ps : List (Model fi × Model fi)),
      (∀ q ∈ ps, q.1.isFinite = true ∧ q.2.isFinite = true) →
      (fuseFold n p J r ps).isFinite = true →
      (fuseFold n p J r ps).toReal = (fuseFDPA fc n p).opChainVal r.toReal (fuseBlocks n J ps)
  | 0, r, ps, _, _ => rfl
  | J + 1, r, ps, hps, hf => by
    have hf' : (fuseStep p r (ps.take n)).isFinite = true := fuseFold_finite n p J _ _ hf
    have hr := fuseStep_finite p _ hf'
    have e := fuseFold_toReal hfc n p J _ (ps.drop n)
      (fun q hq => hps q (List.mem_of_mem_drop hq)) hf
    show (fuseFold n p J (fuseStep p r (ps.take n)) (ps.drop n)).toReal = _
    rw [e, fuseStep_toReal hfc n p hr (fun q hq => hps q (List.mem_of_mem_take hq)) hf']
    rfl

/-- There are `J` blocks of `J` passes, for every `n` and list. -/
theorem length_fuseBlocks {α : Type*} (n : ℕ) :
    ∀ (J : ℕ) (ps : List α), (fuseBlocks n J ps).length = J
  | 0, _ => rfl
  | J + 1, ps => by simp [fuseBlocks, length_fuseBlocks n J]

/-- Every block of `fuseBlocks n J ps` has at most `n` elements. -/
theorem length_le_of_mem_fuseBlocks {α : Type*} (n : ℕ) :
    ∀ (J : ℕ) (ps : List α), ∀ B ∈ fuseBlocks n J ps, B.length ≤ n
  | 0, _, B, hB => by simp [fuseBlocks] at hB
  | J + 1, ps, B, hB => by
    rcases List.mem_cons.mp hB with rfl | hB
    · exact List.length_take_le n ps
    · exact length_le_of_mem_fuseBlocks n J _ B hB

/-- When `ps` has at most `J · n` elements, the blocks of `J` passes cover it: for every
`g : α → ℝ`, the sum of `g` over the blocks is the sum over `ps`. -/
theorem sum_fuseBlocks {α : Type*} (n : ℕ) (g : α → ℝ) :
    ∀ (J : ℕ) (ps : List α), ps.length ≤ J * n →
      ((fuseBlocks n J ps).map fun B => (B.map g).sum).sum = (ps.map g).sum
  | 0, ps, hl => by
    have : ps = [] := List.eq_nil_of_length_eq_zero (by simpa using hl)
    subst this
    rfl
  | J + 1, ps, hl => by
    simp only [fuseBlocks, List.map_cons, List.sum_cons]
    rw [sum_fuseBlocks n g J (ps.drop n) (by rw [List.length_drop, Nat.succ_mul] at *; omega),
      ← List.sum_append, ← List.map_append, List.take_append_drop]

/-- **The fused block accumulation's error bound, from `FDPA.dot_error_weights`** (B112: the
general bound at either exponent source, through `FDPA.chainVal_operand`, `fuseFDPA` reading
`AlignRule.operand`, whose cap term is `0`): for every
IEEE accumulator format `fc`, input format `fi`, block size `n ≥ 1`, `p`, `K`, finite input words
`a k`, `b k` and accumulator word `c`, a finite `fuseAcc fi fc n p a b c` is within
`((1 + α)^J - 1) · (Σ_k opWeight (a k) · opWeight (b k) + (|c| + 2 ^ emin) + η / α)` of
`Σ_k a_k b_k + c`, with `J = ⌈K / n⌉`, `α = (fuseFDPA fc n p).rate` and
`η = (fuseFDPA fc n p).ηOut` (`underflowErrorIn fc .towardZero`). `c` need not be assumed
finite: a finite result has a finite start. -/
theorem fuseAcc_ok {fi fc : FloatFormat} (hfc : fc.isIEEE = true) {n : ℕ} (hn : 0 < n) (p : ℕ)
    {K : ℕ} (a b : Fin K → Model fi) (c : Model fc) (ha : ∀ k, (a k).isFinite = true)
    (hb : ∀ k, (b k).isFinite = true) (hf : (fuseAcc fi fc n p a b c).isFinite = true) :
    |(fuseAcc fi fc n p a b c).toReal - (∑ k, (a k).toReal * (b k).toReal + c.toReal)| ≤
      ((1 + (fuseFDPA fc n p).rate) ^ ((K + n - 1) / n) - 1) *
        (∑ k, opWeight (a k) * opWeight (b k) + (|c.toReal| + 2 ^ fc.minNormalExponent) +
          (fuseFDPA fc n p).ηOut / (fuseFDPA fc n p).rate) := by
  set ps := List.ofFn fun k => (a k, b k) with hps
  set J := (K + n - 1) / n with hJ
  have hK : ps.length ≤ J * n := by
    rw [hps, List.length_ofFn, hJ, Nat.mul_comm]
    have h1 := Nat.div_add_mod (K + n - 1) n
    have h2 := Nat.mod_lt (K + n - 1) hn
    generalize (K + n - 1) / n = q at h1 ⊢
    generalize n * q = t at h1 ⊢
    omega
  have hfin : ∀ q ∈ ps, q.1.isFinite = true ∧ q.2.isFinite = true := fun q hq => by
    obtain ⟨k, rfl⟩ := List.mem_ofFn.mp hq
    exact ⟨ha k, hb k⟩
  have hval := fuseFold_toReal hfc n p J c ps hfin hf
  have e := (fuseFDPA fc n p).dot_error_weights rfl rfl rfl c.toReal (fuseBlocks n J ps)
    (length_le_of_mem_fuseBlocks n J ps)
  have hsl : (fuseFDPA fc n p).slack = (fuseFDPA fc n p).ηOut := by
    simp [FDPA.slack, capTerm, fuseFDPA, AlignRule.cap]
  rw [(fuseFDPA fc n p).chainVal_operand rfl rfl rfl rfl, length_fuseBlocks, hsl] at e
  unfold fuseAcc
  rw [← hJ, ← hps, hval]
  have h1 := sum_fuseBlocks n (fun q : Model fi × Model fi => q.1.toReal * q.2.toReal) J ps hK
  have h2 := sum_fuseBlocks n (fun q : Model fi × Model fi => opWeight q.1 * opWeight q.2) J ps hK
  simp only [FDPA.exactProds] at e
  rw [h1, h2] at e
  have hs1 : (ps.map fun q => q.1.toReal * q.2.toReal).sum = ∑ k, (a k).toReal * (b k).toReal := by
    rw [hps, List.map_ofFn, List.sum_ofFn]; rfl
  have hs2 :
      (ps.map fun q => opWeight q.1 * opWeight q.2).sum = ∑ k, opWeight (a k) * opWeight (b k) := by
    rw [hps, List.map_ofFn, List.sum_ofFn]; rfl
  rw [hs1, hs2] at e
  have hout : (fuseFDPA fc n p).out = fc := rfl
  rw [hout, add_comm c.toReal] at e
  refine e.trans (le_of_eq ?_)
  ring_nf

end GPUCore.Num
