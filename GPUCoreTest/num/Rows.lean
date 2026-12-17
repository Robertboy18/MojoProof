module

import GPUCore.Num.Rows

/-! # `GPUCore/Num/Rows.lean` at two rows, sizes and formats

The rows: `voltaRow` and the fp8 rows read `.operand`; the A100-class and Hopper
fp16/bf16 rows carry `floorSubC (-132) (-126)` and `floorSubC (-133) (-126)` read at the operand
exponents (`.onOperands`), as do the tf19 rows; `atOperands` at two rows and two value-exponent
rules; A2's key has target `sm_86`; the tf19 keys carry their shapes; every key with a SASS opcode
carries its shape suffix; `tcgen05Stated` is `.unspecified`. Provenance (paper.txt:941-943): the toolkit and compiler of an Ada entry (CUDA 12.9, GCC 14.2.0), a B200 entry
(CUDA 12.8, GCC 13.1.0) and the V100 and H100 entries (CUDA 12.8, GCC 11.5.0), while the UUID,
driver and data hash stay "not on this box". Membership: `mem_mmaEnvelope` at
`ampereRow` (K = 8 and 16), `hopperRow` (K = 16 and 32) and the tf19 rows; `hopperQgmmaRow_mem`;
`adaFp8Row` in `fp8Envelope`; `adaFp8Row_not_mem` at K = 16 and 32; the mutants `tcRow 22 8
.operand` (22 fractional bits) and `tcRow 24 8 (.onOperands (.floor (-120)))` (a floor above
−126) are in no `mmaEnvelope`; `fp8Envelope.simple` and `mmaEnvelope.simple` at value-exponent
parameter sets, and `voltaRow` and `hopperQgmmaRow` are not `FDPA.Simple`.
`mmaEnvelope.dot_error` at `ampereRow` with bfloat16 inputs and at `hopperRow` with binary16
inputs; `fp8Envelope.dot_error` at `hopperQgmmaRow` with binary16 and bfloat16 inputs;
`mmaEnvelope.step_error_late` at `ampereLate` and `hopperLateV` (the A100-class and Hopper
parameters at value exponents with a late addend: parameter sets, not rows);
`FDPA.dot_error_late` at `hopperLate` and `FDPA.dot_error_late_alternate` at `hopperFp8SyncRow`
with binary16 inputs (B112). `MmaEnv.dot_error`
at the A100 WMMA fp16 key (K = 16) and the Hopper mma m16n8k8 tf32 key (K = 8), and through
`mmaEnv_of_rows`; `mmaEnv_iff` at the A100 WMMA fp16 key and, through `mmaEnv_of_rows`, the B200
mma.sync FP8 key; `Fp8Env.dot_error` through `fp8Env_of_row` at binary16 and bfloat16 inputs.
`FDPA.blockVal_eq_prods` at the A100-class parameters at value exponents with bfloat16 inputs and
the Hopper ones with binary16 inputs, and `FDPA.blockVal_eq_blockSum` at `ampereRow` with
bfloat16 inputs and at `hopperRow` with binary16 inputs. The finite-word link:
`roundReal_of_le` at binary32 toward zero, binary16 to nearest and, at zero, bfloat16 upward;
`FDPA.stepWord_of_inRange` and `FDPA.chainWord_of_inRange` at `ampereRow` with bfloat16 inputs
and at `hopperLate` with binary16 inputs; `FDPA.dot_error_word` at the A100-class (bfloat16) and
Hopper (binary16) parameters at value exponents, and `mmaEnvelope.dot_error_word` at `K = 8` and
`K = 32`. The paper's factorizations (paper.txt:420-433), computed by `norm_num`
for every binary16 word with the stated values: on `voltaRow`, `1.5 × 1.5` gives
`2.25 + 2⁻²²` and `1 × 2.25` gives `2.25` (`volta_three_halves`, `volta_one_mul`; they differ),
and `c = 2.25` with `p₁ = 0` gives `c` (`volta_c`); on `ampereRow`, with four products `2⁻²⁴`,
`ampere_three_halves` and `ampere_one_mul` (`2.25 + 2⁻²²` and `2.25`; they differ). Input flush
on the operand path (B112): at `voltaFtz` (`voltaRow` with `ftzInputs`, a mutant) `c = 0` and
`2⁻²⁴ × y` give `0` (`voltaFtz_flush`), at `voltaRow` `2⁻²⁴ × 1` gives `2⁻²⁴`
(`volta_noFlush`); they differ. The footprints
of `MmaEnv.dot_error` and `Fp8Env.dot_error` print R-MMA-ENV and R-FP8-ENV with their keys; those
of `fp8Env_of_row` and `mmaEnv_of_rows` print, besides, the measured entries of the QGMMA row and
of the fifteen row clauses `MmaEnv` is derived from, with their keys; and the stratum lint accepts
the four E theorems.
Audit 95 F5: the operand path at flushed inputs (`FDPA.blockVal_operand_flush`,
`chainVal_operand_flush` and `dot_error_operand_flush`, with `toReal_flushIn`,
`inAddends_eq_flush`, `flush_of_ftz` and `sum_flushErr_of_ftz`) at `voltaFtz` (binary16, 4
products) and `qgmmaFtz` (bfloat16, 32 products), and the flush term `2⁻²⁴` at `voltaFtz` over
`[[(2⁻²⁴, 1)]]` (`voltaFtz_flushTerm`); R14's statements on `atValues`: `atValues_subset`,
`AlignRule.atOperands_eq_false_iff`, the `simple`, `dot_error`, `step_error_late` and
`dot_error_word` corollaries and `MmaEnv.dot_error_atValues` and `Fp8Env.dot_error_atValues`,
two instances each, `voltaRow` and `ampereRow` outside `atValues`, and the stratum lint at the
two E corollaries.
B112: the late-addend bounds over the envelopes (`mmaEnvelope.step_error_late_weights`,
`mmaEnvelope.dot_error_late`, `mmaEnvelope.dot_error_late_alternate` at `hopperFp8SyncRow`,
`fp8Envelope.dot_error_late`) and the finite-word link for interleaved FDPAs
(`FDPA.stepWord_of_inRange_alternate`, `FDPA.chainWord_of_inRange_alternate`) with the word
bounds `FDPA.dot_error_word_alternate`, `FDPA.dot_error_word_late`,
`FDPA.dot_error_word_late_alternate` and `mmaEnvelope.dot_error_word_late_alternate`, two
instances each, at `ampereLateOp`, `hopperLate`, `hopperAlt`, `ampereAlt` and `qgmmaLate`
(parameter sets, not rows) and the measured row `hopperFp8SyncRow`.
Audit 96 F3 and B126: R14's environments through `ReadsValues`
(`forall_atValues_iff`, `mmaEnv_readsValues_iff`, `fp8Env_readsValues_iff`,
`MmaEnv.dot_error_readsValues`, `Fp8Env.dot_error_readsValues`) at constant profiles of three
value-exponent parameter sets, two instances each, and the measured `AmpereSm80` and
`HopperQgmma` refuting `ReadsValues` at their keys.
B112: the late-addend bounds through the reading clauses, `MmaEnv.dot_error_late` at
the constant profile of `tf19Late` (wmma fp16 key at `K = 16` with binary16 inputs, mma tf32 k4
key at `K = 4` with bfloat16 inputs), `MmaEnv.dot_error_late_alternate` at the measured
`hopperFp8SyncRow` (Hopper key with binary16 inputs, B200 key with bfloat16 inputs) and
`Fp8Env.dot_error_late` at the constant profiles of `qgmmaLate` (`F = 13`, binary16) and
`floorLate` (`F = 22`, bfloat16).
B112: input flush on every chain bound. `FDPA.noFlush` of `ampereFlush` and
`hopperFlush` is `ampereRow` and `hopperRow`, by `rfl`; `FDPA.chainVal_flush` at `ampereFlush`
(bfloat16) and `hopperAltFlush` (binary16, interleaved); `FDPA.dot_error_flush_of` with
`FDPA.dot_error_operand` at `voltaFlush` (binary16, 4 products) and with
`FDPA.dot_error_weights` at `adaFlush` (bfloat16, 16 products); `FDPA.dot_error_weights_flush`,
`FDPA.dot_error_alternate_flush`, `FDPA.dot_error_late_flush` and
`FDPA.dot_error_late_alternate_flush`, two instances each at bfloat16 and binary16 inputs. All
are parameter sets (a measured row with `ftzInputs := true`), not rows: no measured row flushes
its inputs.
-/

namespace GPUCore.Tests.Num.Rows

open FloatLib.Floats.Formats.BinaryInterchange FloatLib.Floats.Formats.BinaryInterchange.FloatFormat
open GPUCore GPUCore.Num

/-! ## Rows and keys -/

example : voltaRow.alignRef = .operand := rfl
example : ampereRow.alignRef = .onOperands (.floorSubC (-132) (-126)) := rfl
example : hopperRow.alignRef = .onOperands (.floorSubC (-133) (-126)) := rfl
example : ampereTf19Row.alignRef = .onOperands (.floorSubC (-132) (-126)) := rfl
example : hopperTf19Row8.alignRef = .onOperands (.floorSubC (-133) (-126)) := rfl
example : adaFp8Row.alignRef = .operand ∧ hopperQgmmaRow.alignRef = .operand := ⟨rfl, rfl⟩
example : voltaRow.alignRef.atOperands = true ∧ hopperRow.alignRef.atOperands = true := ⟨rfl, rfl⟩
example : (AlignRule.floorSubC (-132) (-126)).atOperands = false ∧
    AlignRule.maxExp.atOperands = false := ⟨rfl, rfl⟩
example : wmmaF16Sm86.target = "sm_86" ∧ wmmaBf16Sm86.target = "sm_86" := ⟨rfl, rfl⟩
example : mmaTf32k4Sm80.kind = "m16n8k4.f32.tf32.tf32.f32" := rfl
example : mmaTf32k8Sm90.kind = "m16n8k8.f32.tf32.tf32.f32" := rfl
example : wmmaF16Sm80.sass = some "HMMA.1688" ∧ wmmaF16Sm90.sass = some "HMMA.16816" := ⟨rfl, rfl⟩
example : wgmmaE4m3Sm90a.sass = some "QGMMA.16832" ∧ wgmmaE4m3Sm90a.target = "sm_90a" :=
  ⟨rfl, rfl⟩
example : tc05F16.sass = none ∧ tc05F16.target = "sm_100a" := ⟨rfl, rfl⟩
example : tcgen05Stated = .unspecified := rfl
example : wmmaF16Sm70.kind = "f32.f16.f16.f32" := rfl
example : (match kmAdaFp8.ev with | .measured e => (e.toolkit, e.compiler) | _ => ("", "")) =
    ("CUDA 12.9", "GCC 14.2.0") := rfl
example : (match kmB200Tcgen05.ev with | .measured e => (e.toolkit, e.compiler) | _ => ("", "")) =
    ("CUDA 12.8", "GCC 13.1.0") := rfl
example : (match kmVoltaSm70.ev with | .measured e => (e.toolkit, e.compiler) | _ => ("", "")) =
    ("CUDA 12.8", "GCC 11.5.0") := rfl
example : (match kmHopperSm90.ev with
    | .measured e => (e.toolkit, e.compiler, e.uuid, e.driver, e.dataHash) | _ => ("", "", "", "", "")) =
    ("CUDA 12.8", "GCC 11.5.0", "not on this box", "not on this box", "not on this box") := rfl

/-! ## Membership -/

example : ampereRow ∈ mmaEnvelope 8 := mem_mmaEnvelope (by simp) le_rfl
example : ampereRow ∈ mmaEnvelope 16 := mem_mmaEnvelope (by simp) (by decide)
example : hopperRow ∈ mmaEnvelope 16 := mem_mmaEnvelope (by simp) le_rfl
example : hopperRow ∈ mmaEnvelope 32 := mem_mmaEnvelope (by simp) (by decide)
example : ampereTf19Row ∈ mmaEnvelope 4 := mem_mmaEnvelope (by simp) le_rfl
example : hopperTf19Row8 ∈ mmaEnvelope 8 := mem_mmaEnvelope (by simp) le_rfl
example : hopperQgmmaRow ∈ fp8Envelope := hopperQgmmaRow_mem
example : adaFp8Row ∉ mmaEnvelope 16 := adaFp8Row_not_mem 16
example : adaFp8Row ∉ mmaEnvelope 32 := adaFp8Row_not_mem 32

/-- The Ada fp8 row is in `fp8Envelope` (its F is 13); R-FP8-ENV names only the wgmma key. -/
example : adaFp8Row ∈ fp8Envelope :=
  ⟨by decide, by decide, by decide, by simp [adaFp8Row, tcRow, AlignRule.cap], rfl, rfl, rfl, rfl⟩

/-- `fp8Envelope.simple` and `mmaEnvelope.simple` at value-exponent parameter sets (the measured
rows are at operand exponents, so not `FDPA.Simple`). -/
example : (tcRow 13 32 .maxExp).Simple :=
  fp8Envelope.simple (p := tcRow 13 32 .maxExp)
    ⟨by decide, by decide, by decide, by simp [tcRow, AlignRule.cap], rfl, rfl, rfl, rfl⟩ rfl rfl rfl

example : (tcRow 24 8 (.floorSubC (-132) (-126))).Simple :=
  mmaEnvelope.simple (K := 8) (p := tcRow 24 8 (.floorSubC (-132) (-126)))
    ⟨by decide, le_rfl, by simp [tcRow, AlignRule.cap], rfl, rfl, rfl, rfl⟩ rfl rfl rfl

/-- The measured rows at operand exponents are not `FDPA.Simple`. -/
example : ¬ voltaRow.Simple ∧ ¬ hopperQgmmaRow.Simple := by
  simp [FDPA.Simple, voltaRow, hopperQgmmaRow, tcRow, AlignRule.atOperands]

/-- The mutants: a row with fewer than 23 fractional bits, at either exponent source, and a row
whose floor is above `-126` at the operand exponents, are in no `mmaEnvelope K`. -/
example (K : ℕ) : tcRow 22 8 .operand ∉ mmaEnvelope K := by
  rintro ⟨h, -⟩
  exact absurd h (by decide)

example (K : ℕ) : tcRow 24 8 (.onOperands (.floor (-120))) ∉ mmaEnvelope K := by
  rintro ⟨-, -, h, -⟩
  exact absurd (h (-120) rfl) (by decide)

/-! ## The envelope bounds -/

example (c : ℝ) (Bs : List (List (Model bfloat16 × Model bfloat16)))
    (hL : ∀ B ∈ Bs, B.length ≤ ampereRow.L) :=
  mmaEnvelope.dot_error (K := 8) (mem_mmaEnvelope (by simp) le_rfl) rfl rfl c Bs hL

example (c : ℝ) (Bs : List (List (Model binary16 × Model binary16)))
    (hL : ∀ B ∈ Bs, B.length ≤ hopperRow.L) :=
  mmaEnvelope.dot_error (K := 16) (mem_mmaEnvelope (by simp) le_rfl) rfl rfl c Bs hL

example (c : ℝ) (Bs : List (List (Model binary16 × Model binary16)))
    (hL : ∀ B ∈ Bs, B.length ≤ hopperQgmmaRow.L) :=
  fp8Envelope.dot_error hopperQgmmaRow_mem rfl rfl c Bs hL

example (c : ℝ) (Bs : List (List (Model bfloat16 × Model bfloat16)))
    (hL : ∀ B ∈ Bs, B.length ≤ hopperQgmmaRow.L) :=
  fp8Envelope.dot_error hopperQgmmaRow_mem rfl rfl c Bs hL

/-- `ampereRow`'s parameters at value exponents with a late addend: a parameter set, not a
row. -/
def ampereLate : FDPA := { tcRow 24 8 (.floorSubC (-132) (-126)) with addend := .late }

/-- `hopperRow` with a late addend: a parameter set, not a row. -/
def hopperLate : FDPA := { hopperRow with addend := .late }

/-- `hopperRow`'s parameters at value exponents with a late addend: a parameter set, not a
row. -/
def hopperLateV : FDPA := { tcRow 25 16 (.floorSubC (-133) (-126)) with addend := .late }

example (c : ℝ) (ps : List (Model bfloat16 × Model bfloat16)) (hL : ps.length ≤ ampereLate.L) :=
  mmaEnvelope.step_error_late (K := 8)
    ⟨by decide, le_rfl, by simp [ampereLate, tcRow, AlignRule.cap], rfl, rfl, rfl, rfl⟩ rfl rfl rfl
    c ps hL

example (c : ℝ) (ps : List (Model binary16 × Model binary16)) (hL : ps.length ≤ hopperLateV.L) :=
  mmaEnvelope.step_error_late (K := 16)
    ⟨by decide, le_rfl, by simp [hopperLateV, tcRow, AlignRule.cap], rfl, rfl, rfl, rfl⟩ rfl rfl rfl
    c ps hL

/-- The late-addend chain bounds at operand exponents (B112): `FDPA.dot_error_late` at
`hopperLate` and `FDPA.dot_error_late_alternate` at the measured row `hopperFp8SyncRow`, with
binary16 inputs. -/
example (c : ℝ) (Bs : List (List (Model binary16 × Model binary16)))
    (hL : ∀ B ∈ Bs, B.length ≤ hopperLate.L) :=
  hopperLate.dot_error_late rfl rfl rfl c Bs hL

example (c : ℝ) (Bs : List (List (Model binary16 × Model binary16)))
    (hL : ∀ B ∈ Bs, B.length ≤ 2 * hopperFp8SyncRow.L) :=
  hopperFp8SyncRow.dot_error_late_alternate rfl rfl rfl c Bs hL

/-! ## Through the reading clauses -/

example (N : NumRules) (hN : MmaEnv N) :
    ∃ p ∈ mmaEnvelope 16, N wmmaF16Sm80 = ⟨.binary32, .fdpa p⟩ :=
  (mmaEnv_iff N).1 hN (wmmaF16Sm80, 16) (by simp [mmaEnvKeys])

example (N : NumRules) (hN : MmaEnv N) :=
  MmaEnv.dot_error hN (k := wmmaF16Sm80) (K := 16) (by simp [mmaEnvKeys])

example (N : NumRules) (hN : MmaEnv N) :=
  MmaEnv.dot_error hN (k := mmaTf32k8Sm90) (K := 8) (by simp [mmaEnvKeys])

example (N : NumRules) (h70 : VoltaSm70 N) (h80 : AmpereSm80 N) (h86 : AmpereSm86 N)
    (h89 : AmpereSm89 N) (h90 : HopperSm90 N) (h100 : HopperSm100 N) (h120 : HopperSm120 N)
    (t80 : AmpereTf19Sm80 N) (t86 : AmpereTf19Sm86 N) (t89 : AmpereTf19Sm89 N)
    (t90 : HopperTf19Sm90 N) (t100 : HopperTf19Sm100 N) (t120 : HopperTf19Sm120 N)
    (s90 : HopperFp8Sync N) (s100 : B200Fp8Sync N) :=
  MmaEnv.dot_error (mmaEnv_of_rows h70 h80 h86 h89 h90 h100 h120 t80 t86 t89 t90 t100 t120 s90
    s100) (k := mmaTf32k4Sm86) (K := 4) (by simp [mmaEnvKeys])

example (N : NumRules) (h70 : VoltaSm70 N) (h80 : AmpereSm80 N) (h86 : AmpereSm86 N)
    (h89 : AmpereSm89 N) (h90 : HopperSm90 N) (h100 : HopperSm100 N) (h120 : HopperSm120 N)
    (t80 : AmpereTf19Sm80 N) (t86 : AmpereTf19Sm86 N) (t89 : AmpereTf19Sm89 N)
    (t90 : HopperTf19Sm90 N) (t100 : HopperTf19Sm100 N) (t120 : HopperTf19Sm120 N)
    (s90 : HopperFp8Sync N) (s100 : B200Fp8Sync N) :
    ∃ p ∈ mmaEnvelope 32, N mmaE4m3Sm100 = ⟨.binary32, .fdpa p⟩ :=
  (mmaEnv_iff N).1 (mmaEnv_of_rows h70 h80 h86 h89 h90 h100 h120 t80 t86 t89 t90 t100 t120 s90
    s100) (mmaE4m3Sm100, 32) (by simp [mmaEnvKeys])

example (N : NumRules) (h : HopperQgmma N) (c : ℝ)
    (Bs : List (List (Model binary16 × Model binary16))) :
    ∃ p ∈ fp8Envelope, N wgmmaE4m3Sm90a = ⟨.binary32, .fdpa p⟩ ∧
      (p.interleave = none → p.addend = .inBlock → (∀ B ∈ Bs, B.length ≤ p.L) →
        |p.chainVal c Bs - (c + (Bs.map fun B => (FDPA.exactProds B).sum).sum)| ≤
          ((1 + p.rate) ^ Bs.length - 1) *
            (|c| + 2 ^ p.out.minNormalExponent +
              (Bs.map fun B => (B.map fun q => opWeight q.1 * opWeight q.2).sum).sum +
              p.slack / p.rate)) := by
  obtain ⟨p, hp, he, hb⟩ := Fp8Env.dot_error (fp8Env_of_row h)
  exact ⟨p, hp, he, fun hi ha => hb hi ha c Bs⟩

example (N : NumRules) (h : HopperQgmma N) (c : ℝ)
    (Bs : List (List (Model bfloat16 × Model bfloat16))) :
    ∃ p ∈ fp8Envelope, N wgmmaE4m3Sm90a = ⟨.binary32, .fdpa p⟩ ∧
      (p.interleave = none → p.addend = .inBlock → (∀ B ∈ Bs, B.length ≤ p.L) →
        |p.chainVal c Bs - (c + (Bs.map fun B => (FDPA.exactProds B).sum).sum)| ≤
          ((1 + p.rate) ^ Bs.length - 1) *
            (|c| + 2 ^ p.out.minNormalExponent +
              (Bs.map fun B => (B.map fun q => opWeight q.1 * opWeight q.2).sum).sum +
              p.slack / p.rate)) := by
  obtain ⟨p, hp, he, hb⟩ := Fp8Env.dot_error (fp8Env_of_row h)
  exact ⟨p, hp, he, fun hi ha => hb hi ha c Bs⟩

/-! ## Blocks at real products -/

example (c : ℝ) (ps : List (Model bfloat16 × Model bfloat16)) :=
  (tcRow 24 8 (.floorSubC (-132) (-126))).blockVal_eq_prods rfl rfl c ps

example (c : ℝ) (ps : List (Model binary16 × Model binary16)) :=
  (tcRow 25 16 (.floorSubC (-133) (-126))).blockVal_eq_prods rfl rfl c ps

example (c : ℝ) (ps : List (Model bfloat16 × Model bfloat16)) :=
  ampereRow.blockVal_eq_blockSum c ps

example (c : ℝ) (ps : List (Model binary16 × Model binary16)) :=
  hopperRow.blockVal_eq_blockSum c ps

example := FDPA.not_monotone

/-! ## The finite-word link -/

example (x : ℝ)
    (h : |Model.roundAt binary32 x .towardZero| ≤ (Model.posMaxFinite binary32).toReal) :=
  roundReal_of_le binary32 .towardZero h

example (x : ℝ) (h : |Model.roundAt binary16 x .nearest| ≤ (Model.posMaxFinite binary16).toReal) :=
  roundReal_of_le binary16 .nearest h

example : (Model.roundReal bfloat16 .up 0).isFinite = true :=
  (roundReal_of_le bfloat16 .up (by
    rw [Model.roundAt_zero bfloat16 .up, abs_zero]
    exact (Model.toReal_posMaxFinite_pos bfloat16).le)).1

example (c : Model ampereRow.out) (ps : List (Model bfloat16 × Model bfloat16))
    (h : ampereRow.StepInRange c.toReal ps) :=
  ampereRow.stepWord_of_inRange rfl c ps h

example (c : Model hopperLate.out) (ps : List (Model binary16 × Model binary16))
    (h : hopperLate.StepInRange c.toReal ps) :=
  hopperLate.stepWord_of_inRange rfl c ps h

example (c : Model ampereRow.out) (hc : c.isFinite = true)
    (Bs : List (List (Model bfloat16 × Model bfloat16))) (h : ampereRow.ChainInRange c.toReal Bs) :=
  ampereRow.chainWord_of_inRange rfl c hc Bs h

example (c : Model hopperLate.out) (hc : c.isFinite = true)
    (Bs : List (List (Model binary16 × Model binary16)))
    (h : hopperLate.ChainInRange c.toReal Bs) :=
  hopperLate.chainWord_of_inRange rfl c hc Bs h

example (c : Model ampereRow.out) : ampereRow.chainWord (fi := binary16) c [] = c := rfl

example (c : Model binary32) (hc : c.isFinite = true)
    (Bs : List (List (Model bfloat16 × Model bfloat16)))
    (hL : ∀ B ∈ Bs, B.length ≤ (tcRow 24 8 (.floorSubC (-132) (-126))).L)
    (h : (tcRow 24 8 (.floorSubC (-132) (-126))).ChainInRange c.toReal Bs) :=
  (tcRow 24 8 (.floorSubC (-132) (-126))).dot_error_word
    ⟨rfl, rfl, rfl, rfl, rfl, by simp [tcRow, AlignRule.cap], rfl⟩ c hc Bs hL h

example (c : Model binary32) (hc : c.isFinite = true)
    (Bs : List (List (Model binary16 × Model binary16)))
    (hL : ∀ B ∈ Bs, B.length ≤ (tcRow 25 16 (.floorSubC (-133) (-126))).L)
    (h : (tcRow 25 16 (.floorSubC (-133) (-126))).ChainInRange c.toReal Bs) :=
  (tcRow 25 16 (.floorSubC (-133) (-126))).dot_error_word
    ⟨rfl, rfl, rfl, rfl, rfl, by simp [tcRow, AlignRule.cap], rfl⟩ c hc Bs hL h

example (c : Model ampereRow.out) (hc : c.isFinite = true)
    (Bs : List (List (Model bfloat16 × Model bfloat16))) (hL : ∀ B ∈ Bs, B.length ≤ ampereRow.L)
    (h : ampereRow.ChainInRange c.toReal Bs) :=
  mmaEnvelope.dot_error_word (K := 8) (mem_mmaEnvelope (by simp) le_rfl) rfl rfl c hc Bs hL h

example (c : Model hopperRow.out) (hc : c.isFinite = true)
    (Bs : List (List (Model binary16 × Model binary16))) (hL : ∀ B ∈ Bs, B.length ≤ hopperRow.L)
    (h : hopperRow.ChainInRange c.toReal Bs) :=
  mmaEnvelope.dot_error_word (K := 32) (mem_mmaEnvelope (by simp) (by decide)) rfl rfl c hc Bs hL h

/-! ## Operand exponents: the paper's factorizations

Khattak and Mikaitis §4.1.1 (paper.txt:420-433): with `c = 0`, `p₁ = 2.25` and
`p₂ = p₃ = 2⁻²³`, V100 returns `2.25 + 2⁻²²` when `p₁ = 1.5 × 1.5` and `2.25` when
`p₁ = 1 × 2.25`; with `c = 2.25`, `p₁ = 0` and `p₂ = p₃ = 2⁻²³` it returns `c`. The words are any
binary16 words with the stated values (`2⁻²³ = 2⁻¹² · 2⁻¹¹`). The second row is `ampereRow`
(24 fractional bits, operand exponents since audit 94 F1): with `p₁ = 1.5 × 1.5` it keeps four
products `2⁻²⁴ = 2⁻¹² · 2⁻¹²`, and with `p₁ = 1 × 2.25` it truncates them. -/

private theorem log2_eq {r : ℝ} (z : ℤ) (h1 : (2 : ℝ) ^ z ≤ r) (h2 : r < (2 : ℝ) ^ (z + 1)) :
    Int.log 2 r = z := by
  have hr : 0 < r := lt_of_lt_of_le (by positivity) h1
  have h2' := (Int.lt_zpow_iff_log_lt (b := 2) (by norm_num) hr).1 (by exact_mod_cast h2)
  have h1' := (Int.zpow_le_iff_le_log (b := 2) (by norm_num) hr).1 (by exact_mod_cast h1)
  omega

private theorem opExp16 {x : ℝ} (z : ℤ) (hz : -14 ≤ z) (h1 : (2 : ℝ) ^ z ≤ |x|)
    (h2 : |x| < 2 ^ (z + 1)) : opExp binary16 x = z := by
  rw [opExp, log2_eq z h1 h2, show binary16.minNormalExponent = -14 from by decide]
  exact max_eq_left hz

private theorem opExp32 {x : ℝ} (z : ℤ) (hz : -126 ≤ z) (h1 : (2 : ℝ) ^ z ≤ |x|)
    (h2 : |x| < 2 ^ (z + 1)) : opExp binary32 x = z := by
  rw [opExp, log2_eq z h1 h2, show binary32.minNormalExponent = -126 from by decide]
  exact max_eq_left hz

private theorem alignTz {e : ℤ} {x : ℝ} (n : ℤ) (hx : 0 ≤ x)
    (h1 : (n : ℝ) ≤ x / 2 ^ e) (h2 : x / 2 ^ e < n + 1) :
    alignAt .towardZero e x = n * 2 ^ e := by
  have h0 : 0 ≤ x / 2 ^ e := div_nonneg hx (by positivity)
  simp only [alignAt, alignInt, h0, ↓reduceIte, Int.floor_eq_iff.2 ⟨h1, h2⟩]

private theorem alignTz0 (e : ℤ) : alignAt .towardZero e 0 = 0 := by
  simp [alignAt, alignInt]

/-- A real `m · 2^e` with `m < 2^24` and `e ≥ -149` is a binary32 value, fixed by every
rounding. -/
private theorem round32 {x : ℝ} (m : ℕ) (e : ℤ) (hx : x = m * 2 ^ e) (hm : m < 2 ^ 24)
    (he : -149 ≤ e) (mode : Model.IEEERoundingMode) : Model.roundAt binary32 x mode = x := by
  have h := Model.Dyadic.genericFormat_of_eq_mul_pow2 binary32 ⟨false, m, e⟩ m 0 (by simp)
    (hm.trans_eq (by decide)) (by rw [show binary32.minSubnormalExponent = -149 from by decide]; exact he)
  rw [FloatLib.Numerics.Dyadic.toReal_mk_false, ← hx] at h
  exact Model.roundAt_of_genericFormat binary32 h mode

/-- **V100, `p₁ = 1.5 × 1.5`** (paper.txt:425): `d = 2.25 + 2⁻²²`. -/
theorem volta_three_halves (a x y : Model binary16) (ha : a.toReal = 3 / 2)
    (hx : x.toReal = 2 ^ (-12 : ℤ)) (hy : y.toReal = 2 ^ (-11 : ℤ)) :
    voltaRow.blockVal 0 [(a, a), (x, y), (x, y)] = 9 / 4 + 2 ^ (-22 : ℤ) := by
  have ea : opExp binary16 a.toReal = 0 := opExp16 0 (by norm_num)
    (by rw [ha]; norm_num) (by rw [ha]; norm_num)
  have ex : opExp binary16 x.toReal = -12 := opExp16 (-12) (by norm_num)
    (by rw [hx, abs_of_pos (by positivity)]) (by rw [hx, abs_of_pos (by positivity)]; norm_num)
  have ey : opExp binary16 y.toReal = -11 := opExp16 (-11) (by norm_num)
    (by rw [hy, abs_of_pos (by positivity)]) (by rw [hy, abs_of_pos (by positivity)]; norm_num)
  have hA : opAddends binary32 0 [(a, a), (x, y), (x, y)] =
      [(0, opExp binary32 0), (9 / 4, 0), (2 ^ (-23 : ℤ), -23), (2 ^ (-23 : ℤ), -23)] := by
    simp only [opAddends, List.map_cons, List.map_nil, ea, ex, ey]
    simp only [ha, hx, hy]
    norm_num
  have ht : topExpOf [((0 : ℝ), opExp binary32 0), (9 / 4, 0), (2 ^ (-23 : ℤ), -23),
      (2 ^ (-23 : ℤ), -23)] = some 0 := by
    simp [topExpOf]
  change Model.roundAt binary32 (alignedSumOf .towardZero 23
    (opAddends binary32 0 [(a, a), (x, y), (x, y)])) .towardZero = _
  rw [hA, alignedSumOf, ht]
  simp only [List.map_cons, List.map_nil, List.sum_cons, List.sum_nil, alignTz0,
    alignTz (e := 0 - ((23 : ℕ) : ℤ)) (x := 9 / 4) (9 * 2 ^ 21) (by norm_num) (by norm_num)
      (by norm_num),
    alignTz (e := 0 - ((23 : ℕ) : ℤ)) (x := 2 ^ (-23 : ℤ)) 1 (by positivity) (by norm_num)
      (by norm_num)]
  rw [round32 9437185 (-22) ?_ (by norm_num) (by norm_num)] <;> norm_num

/-- **V100, `p₁ = 1 × 2.25`** (paper.txt:425-426): `d = 2.25`. -/
theorem volta_one_mul (b d x y : Model binary16) (hb : b.toReal = 1) (hd : d.toReal = 9 / 4)
    (hx : x.toReal = 2 ^ (-12 : ℤ)) (hy : y.toReal = 2 ^ (-11 : ℤ)) :
    voltaRow.blockVal 0 [(b, d), (x, y), (x, y)] = 9 / 4 := by
  have eb : opExp binary16 b.toReal = 0 := opExp16 0 (by norm_num)
    (by rw [hb]; norm_num) (by rw [hb]; norm_num)
  have ed : opExp binary16 d.toReal = 1 := opExp16 1 (by norm_num)
    (by rw [hd]; norm_num) (by rw [hd]; norm_num)
  have ex : opExp binary16 x.toReal = -12 := opExp16 (-12) (by norm_num)
    (by rw [hx, abs_of_pos (by positivity)]) (by rw [hx, abs_of_pos (by positivity)]; norm_num)
  have ey : opExp binary16 y.toReal = -11 := opExp16 (-11) (by norm_num)
    (by rw [hy, abs_of_pos (by positivity)]) (by rw [hy, abs_of_pos (by positivity)]; norm_num)
  have hA : opAddends binary32 0 [(b, d), (x, y), (x, y)] =
      [(0, opExp binary32 0), (9 / 4, 1), (2 ^ (-23 : ℤ), -23), (2 ^ (-23 : ℤ), -23)] := by
    simp only [opAddends, List.map_cons, List.map_nil, eb, ed, ex, ey]
    simp only [hb, hd, hx, hy]
    norm_num
  have ht : topExpOf [((0 : ℝ), opExp binary32 0), (9 / 4, 1), (2 ^ (-23 : ℤ), -23),
      (2 ^ (-23 : ℤ), -23)] = some 1 := by
    simp [topExpOf]
  change Model.roundAt binary32 (alignedSumOf .towardZero 23
    (opAddends binary32 0 [(b, d), (x, y), (x, y)])) .towardZero = _
  rw [hA, alignedSumOf, ht]
  simp only [List.map_cons, List.map_nil, List.sum_cons, List.sum_nil, alignTz0,
    alignTz (e := 1 - ((23 : ℕ) : ℤ)) (x := 9 / 4) (9 * 2 ^ 20) (by norm_num) (by norm_num)
      (by norm_num),
    alignTz (e := 1 - ((23 : ℕ) : ℤ)) (x := 2 ^ (-23 : ℤ)) 0 (by positivity) (by norm_num)
      (by norm_num)]
  rw [round32 9 (-2) ?_ (by norm_num) (by norm_num)] <;> norm_num

/-- The two factorizations of `p₁ = 2.25` give different results on `voltaRow`. -/
example (a b d x y : Model binary16) (ha : a.toReal = 3 / 2) (hb : b.toReal = 1)
    (hd : d.toReal = 9 / 4) (hx : x.toReal = 2 ^ (-12 : ℤ)) (hy : y.toReal = 2 ^ (-11 : ℤ)) :
    voltaRow.blockVal 0 [(a, a), (x, y), (x, y)] ≠ voltaRow.blockVal 0 [(b, d), (x, y), (x, y)] := by
  rw [volta_three_halves a x y ha hx hy, volta_one_mul b d x y hb hd hx hy]
  norm_num

/-- **V100, `c = 2.25`, `p₁ = 0`** (paper.txt:430): `d = c`. -/
theorem volta_c (z x y : Model binary16) (hz : z.toReal = 0)
    (hx : x.toReal = 2 ^ (-12 : ℤ)) (hy : y.toReal = 2 ^ (-11 : ℤ)) :
    voltaRow.blockVal (9 / 4) [(z, z), (x, y), (x, y)] = 9 / 4 := by
  have ec : opExp binary32 (9 / 4) = 1 := opExp32 1 (by norm_num) (by norm_num) (by norm_num)
  have ex : opExp binary16 x.toReal = -12 := opExp16 (-12) (by norm_num)
    (by rw [hx, abs_of_pos (by positivity)]) (by rw [hx, abs_of_pos (by positivity)]; norm_num)
  have ey : opExp binary16 y.toReal = -11 := opExp16 (-11) (by norm_num)
    (by rw [hy, abs_of_pos (by positivity)]) (by rw [hy, abs_of_pos (by positivity)]; norm_num)
  have hA : opAddends binary32 (9 / 4) [(z, z), (x, y), (x, y)] =
      [(9 / 4, 1), (0, opExp binary16 0 + opExp binary16 0), (2 ^ (-23 : ℤ), -23),
        (2 ^ (-23 : ℤ), -23)] := by
    simp only [opAddends, List.map_cons, List.map_nil, ec, ex, ey]
    simp only [hz, hx, hy]
    norm_num
  have ht : topExpOf [((9 / 4 : ℝ), (1 : ℤ)), (0, opExp binary16 0 + opExp binary16 0),
      (2 ^ (-23 : ℤ), -23), (2 ^ (-23 : ℤ), -23)] = some 1 := by
    simp [topExpOf]
  change Model.roundAt binary32 (alignedSumOf .towardZero 23
    (opAddends binary32 (9 / 4) [(z, z), (x, y), (x, y)])) .towardZero = _
  rw [hA, alignedSumOf, ht]
  simp only [List.map_cons, List.map_nil, List.sum_cons, List.sum_nil, alignTz0,
    alignTz (e := 1 - ((23 : ℕ) : ℤ)) (x := 9 / 4) (9 * 2 ^ 20) (by norm_num) (by norm_num)
      (by norm_num),
    alignTz (e := 1 - ((23 : ℕ) : ℤ)) (x := 2 ^ (-23 : ℤ)) 0 (by positivity) (by norm_num)
      (by norm_num)]
  rw [round32 9 (-2) ?_ (by norm_num) (by norm_num)] <;> norm_num

/-- **A100, `p₁ = 1.5 × 1.5`** with four products `2⁻²⁴`: `d = 2.25 + 2⁻²²`. -/
theorem ampere_three_halves (a w : Model binary16) (ha : a.toReal = 3 / 2)
    (hw : w.toReal = 2 ^ (-12 : ℤ)) :
    ampereRow.blockVal 0 [(a, a), (w, w), (w, w), (w, w), (w, w)] = 9 / 4 + 2 ^ (-22 : ℤ) := by
  have ea : opExp binary16 a.toReal = 0 := opExp16 0 (by norm_num)
    (by rw [ha]; norm_num) (by rw [ha]; norm_num)
  have ew : opExp binary16 w.toReal = -12 := opExp16 (-12) (by norm_num)
    (by rw [hw, abs_of_pos (by positivity)]) (by rw [hw, abs_of_pos (by positivity)]; norm_num)
  have hA : opAddends binary32 0 [(a, a), (w, w), (w, w), (w, w), (w, w)] =
      [(0, opExp binary32 0), (9 / 4, 0), (2 ^ (-24 : ℤ), -24), (2 ^ (-24 : ℤ), -24),
        (2 ^ (-24 : ℤ), -24), (2 ^ (-24 : ℤ), -24)] := by
    simp only [opAddends, List.map_cons, List.map_nil, ea, ew]
    simp only [ha, hw]
    norm_num
  have ht : topExpOf [((0 : ℝ), opExp binary32 0), (9 / 4, 0), (2 ^ (-24 : ℤ), -24),
      (2 ^ (-24 : ℤ), -24), (2 ^ (-24 : ℤ), -24), (2 ^ (-24 : ℤ), -24)] = some 0 := by
    simp [topExpOf]
  have hs : ampereRow.opSubnormalCase 0 [(a, a), (w, w), (w, w), (w, w), (w, w)] = false := by
    simp [FDPA.opSubnormalCase]
  have he : AlignRule.ref (.onOperands (.floorSubC (-132) (-126))) false 0 - ((24 : ℕ) : ℤ) =
      -24 := by norm_num [AlignRule.ref]
  change Model.roundAt binary32 (alignedSumOfAt .towardZero 24
    (.onOperands (.floorSubC (-132) (-126)))
    (ampereRow.opSubnormalCase 0 [(a, a), (w, w), (w, w), (w, w), (w, w)])
    (opAddends binary32 0 [(a, a), (w, w), (w, w), (w, w), (w, w)])) .towardZero = _
  rw [hs, hA, alignedSumOfAt, ht]
  simp only [he, List.map_cons, List.map_nil, List.sum_cons, List.sum_nil, alignTz0,
    alignTz (e := -24) (x := 9 / 4) (9 * 2 ^ 22) (by norm_num) (by norm_num) (by norm_num),
    alignTz (e := -24) (x := 2 ^ (-24 : ℤ)) 1 (by positivity) (by norm_num) (by norm_num)]
  rw [round32 9437185 (-22) ?_ (by norm_num) (by norm_num)] <;> norm_num

/-- **A100, `p₁ = 1 × 2.25`** with four products `2⁻²⁴`: `d = 2.25`. -/
theorem ampere_one_mul (b d w : Model binary16) (hb : b.toReal = 1) (hd : d.toReal = 9 / 4)
    (hw : w.toReal = 2 ^ (-12 : ℤ)) :
    ampereRow.blockVal 0 [(b, d), (w, w), (w, w), (w, w), (w, w)] = 9 / 4 := by
  have eb : opExp binary16 b.toReal = 0 := opExp16 0 (by norm_num)
    (by rw [hb]; norm_num) (by rw [hb]; norm_num)
  have ed : opExp binary16 d.toReal = 1 := opExp16 1 (by norm_num)
    (by rw [hd]; norm_num) (by rw [hd]; norm_num)
  have ew : opExp binary16 w.toReal = -12 := opExp16 (-12) (by norm_num)
    (by rw [hw, abs_of_pos (by positivity)]) (by rw [hw, abs_of_pos (by positivity)]; norm_num)
  have hA : opAddends binary32 0 [(b, d), (w, w), (w, w), (w, w), (w, w)] =
      [(0, opExp binary32 0), (9 / 4, 1), (2 ^ (-24 : ℤ), -24), (2 ^ (-24 : ℤ), -24),
        (2 ^ (-24 : ℤ), -24), (2 ^ (-24 : ℤ), -24)] := by
    simp only [opAddends, List.map_cons, List.map_nil, eb, ed, ew]
    simp only [hb, hd, hw]
    norm_num
  have ht : topExpOf [((0 : ℝ), opExp binary32 0), (9 / 4, 1), (2 ^ (-24 : ℤ), -24),
      (2 ^ (-24 : ℤ), -24), (2 ^ (-24 : ℤ), -24), (2 ^ (-24 : ℤ), -24)] = some 1 := by
    simp [topExpOf]
  have hs : ampereRow.opSubnormalCase 0 [(b, d), (w, w), (w, w), (w, w), (w, w)] = false := by
    simp [FDPA.opSubnormalCase]
  have he : AlignRule.ref (.onOperands (.floorSubC (-132) (-126))) false 1 - ((24 : ℕ) : ℤ) =
      -23 := by norm_num [AlignRule.ref]
  change Model.roundAt binary32 (alignedSumOfAt .towardZero 24
    (.onOperands (.floorSubC (-132) (-126)))
    (ampereRow.opSubnormalCase 0 [(b, d), (w, w), (w, w), (w, w), (w, w)])
    (opAddends binary32 0 [(b, d), (w, w), (w, w), (w, w), (w, w)])) .towardZero = _
  rw [hs, hA, alignedSumOfAt, ht]
  simp only [he, List.map_cons, List.map_nil, List.sum_cons, List.sum_nil, alignTz0,
    alignTz (e := -23) (x := 9 / 4) (9 * 2 ^ 21) (by norm_num) (by norm_num) (by norm_num),
    alignTz (e := -23) (x := 2 ^ (-24 : ℤ)) 0 (by positivity) (by norm_num) (by norm_num)]
  rw [round32 9 (-2) ?_ (by norm_num) (by norm_num)] <;> norm_num

/-- The two factorizations give different results on `ampereRow`. -/
example (a b d w : Model binary16) (ha : a.toReal = 3 / 2) (hb : b.toReal = 1)
    (hd : d.toReal = 9 / 4) (hw : w.toReal = 2 ^ (-12 : ℤ)) :
    ampereRow.blockVal 0 [(a, a), (w, w), (w, w), (w, w), (w, w)] ≠
      ampereRow.blockVal 0 [(b, d), (w, w), (w, w), (w, w), (w, w)] := by
  rw [ampere_three_halves a w ha hw, ampere_one_mul b d w hb hd hw]
  norm_num

/-! ## Input flush on the operand path (B112)

Since round 95 the operand path reads its inputs through `FDPA.inVal`, as the value path does:
with `ftzInputs` a subnormal input reads as zero (`FDPA.inAddends`). At `voltaFtz`, `voltaRow`
with its inputs flushed (a mutant, not a row), `c = 0` and the one pair `2⁻²⁴ × y` (the least
binary16 subnormal times any word) give `d = 0`; at `voltaRow`, `2⁻²⁴ × 1` gives `2⁻²⁴`. -/

/-- `voltaRow` with input flush: a mutant, not a row. -/
def voltaFtz : FDPA := { voltaRow with ftzInputs := true }

/-- **`voltaFtz`, `c = 0`, `2⁻²⁴ × y`**: the subnormal input is flushed, `d = 0`, for every
binary16 word `y`. -/
theorem voltaFtz_flush (x y : Model binary16) (hx : x.toReal = 2 ^ (-24 : ℤ)) :
    voltaFtz.blockVal 0 [(x, y)] = 0 := by
  have hm : Model.minNormalAt binary16 = (2 : ℝ) ^ (-14 : ℤ) := by
    rw [Model.minNormalAt, FloatLib.Floats.Formats.Flocq.bpow_binaryRadix]
    rfl
  have h1 : voltaFtz.inVal x = 0 := by
    have hlt : |x.toReal| < Model.minNormalAt binary16 := by
      rw [hx, hm, abs_of_pos (by positivity)]
      exact zpow_lt_zpow_right₀ (by norm_num) (by norm_num)
    exact ite_eq_left ⟨rfl, hlt⟩
  have hA : voltaFtz.inAddends 0 [(x, y)] =
      [(0, opExp voltaFtz.out 0), (0 * voltaFtz.inVal y,
        opExp binary16 (voltaFtz.inVal x) + opExp binary16 (voltaFtz.inVal y))] := by
    rw [FDPA.inAddends, List.map_cons, List.map_nil, h1]
  have ht : topExpOf (voltaFtz.inAddends 0 [(x, y)]) = none := by
    rw [hA]
    simp [topExpOf]
  change Model.roundAt binary32 (alignedSumOf .towardZero 23
    (voltaFtz.inAddends 0 [(x, y)])) .towardZero = _
  rw [alignedSumOf, ht]
  exact Model.roundAt_zero binary32 .towardZero

/-- **`voltaRow`, `c = 0`, `2⁻²⁴ × 1`**: without the flush, `d = 2⁻²⁴`. -/
theorem volta_noFlush (x y : Model binary16) (hx : x.toReal = 2 ^ (-24 : ℤ))
    (hy : y.toReal = 1) : voltaRow.blockVal 0 [(x, y)] = 2 ^ (-24 : ℤ) := by
  have ex : opExp binary16 x.toReal = -14 := by
    have h : Int.log 2 |x.toReal| = -24 := by
      rw [hx, abs_of_pos (by positivity)]
      exact_mod_cast Int.log_zpow (R := ℝ) (by norm_num : 1 < 2) (-24)
    rw [opExp, h, show binary16.minNormalExponent = -14 from by decide]
    norm_num
  have ey : opExp binary16 y.toReal = 0 := opExp16 0 (by norm_num)
    (by rw [hy]; norm_num) (by rw [hy]; norm_num)
  have hA : opAddends binary32 0 [(x, y)] = [(0, opExp binary32 0), (2 ^ (-24 : ℤ), -14)] := by
    simp only [opAddends, List.map_cons, List.map_nil, ex, ey]
    simp only [hx, hy]
    norm_num
  have ht : topExpOf [((0 : ℝ), opExp binary32 0), (2 ^ (-24 : ℤ), -14)] = some (-14) := by
    simp [topExpOf]
  rw [FDPA.blockVal, voltaRow.inAddends_of_ftz rfl]
  change Model.roundAt binary32 (alignedSumOf .towardZero 23
    (opAddends binary32 0 [(x, y)])) .towardZero = _
  rw [hA, alignedSumOf, ht]
  simp only [List.map_cons, List.map_nil, List.sum_cons, List.sum_nil, alignTz0,
    alignTz (e := -14 - ((23 : ℕ) : ℤ)) (x := 2 ^ (-24 : ℤ)) (2 ^ 13) (by positivity)
      (by norm_num) (by norm_num)]
  rw [round32 1 (-24) ?_ (by norm_num) (by norm_num)] <;> norm_num

/-- The flush changes the block's value: `voltaFtz` and `voltaRow` differ at `2⁻²⁴ × 1`. -/
example (x y : Model binary16) (hx : x.toReal = 2 ^ (-24 : ℤ)) (hy : y.toReal = 1) :
    voltaFtz.blockVal 0 [(x, y)] ≠ voltaRow.blockVal 0 [(x, y)] := by
  rw [voltaFtz_flush x y hx, volta_noFlush x y hx hy]
  exact ne_of_lt (by positivity)

/-! ## The operand path at flushed inputs

`FDPA.blockVal_operand_flush`, `chainVal_operand_flush` and `dot_error_operand_flush` hold with
or without input flush; here at `voltaFtz` (binary16 inputs, 4 products) and `qgmmaFtz`
(`hopperQgmmaRow` with its inputs flushed, a mutant; bfloat16 inputs, 32 products), one line
each, with `toReal_flushIn`, `inAddends_eq_flush`, `flush_of_ftz` and `sum_flushErr_of_ftz` at
two rows each. At `voltaFtz` over the one block `[(2⁻²⁴, 1)]` the flush term of
`dot_error_operand_flush` is `2⁻²⁴`, not `0` (`voltaFtz_flushTerm`). -/

/-- `hopperQgmmaRow` with input flush: a mutant, not a row. -/
def qgmmaFtz : FDPA := { hopperQgmmaRow with ftzInputs := true }

example (x : Model binary16) := voltaFtz.toReal_flushIn x

example (x : Model bfloat16) := qgmmaFtz.toReal_flushIn x

example (c : ℝ) (ps : List (Model binary16 × Model binary16)) := voltaFtz.inAddends_eq_flush c ps

example (c : ℝ) (ps : List (Model bfloat16 × Model bfloat16)) := qgmmaFtz.inAddends_eq_flush c ps

example : (voltaRow.flush : List (Model binary16 × Model binary16) → _) = id :=
  voltaRow.flush_of_ftz rfl

example : (hopperQgmmaRow.flush : List (Model bfloat16 × Model bfloat16) → _) = id :=
  hopperQgmmaRow.flush_of_ftz rfl

example (Bs : List (List (Model binary16 × Model binary16))) :=
  voltaRow.sum_flushErr_of_ftz rfl Bs

example (Bs : List (List (Model bfloat16 × Model bfloat16))) :=
  hopperQgmmaRow.sum_flushErr_of_ftz rfl Bs

example (c : ℝ) (ps : List (Model binary16 × Model binary16)) :=
  voltaFtz.blockVal_operand_flush rfl c ps

example (c : ℝ) (ps : List (Model bfloat16 × Model bfloat16)) :=
  qgmmaFtz.blockVal_operand_flush rfl c ps

example (c : ℝ) (Bs : List (List (Model binary16 × Model binary16))) :=
  voltaFtz.chainVal_operand_flush rfl rfl rfl c Bs

example (c : ℝ) (Bs : List (List (Model bfloat16 × Model bfloat16))) :=
  qgmmaFtz.chainVal_operand_flush rfl rfl rfl c Bs

example (c : ℝ) (Bs : List (List (Model binary16 × Model binary16)))
    (hL : ∀ B ∈ Bs, B.length ≤ voltaFtz.L) :=
  voltaFtz.dot_error_operand_flush rfl rfl rfl c Bs hL

example (c : ℝ) (Bs : List (List (Model bfloat16 × Model bfloat16)))
    (hL : ∀ B ∈ Bs, B.length ≤ qgmmaFtz.L) :=
  qgmmaFtz.dot_error_operand_flush rfl rfl rfl c Bs hL

/-- **The flush term at `voltaFtz` is `2⁻²⁴`**: over the one block `[(x, y)]` with `x = 2⁻²⁴`
(the least binary16 subnormal, flushed) and `y = 1`, `FDPA.dot_error_operand_flush`'s flush
term `Σ flushErr B` is `|2⁻²⁴ · 1 - 0 · 1| = 2⁻²⁴`. -/
theorem voltaFtz_flushTerm (x y : Model binary16) (hx : x.toReal = 2 ^ (-24 : ℤ))
    (hy : y.toReal = 1) : ([[(x, y)]].map voltaFtz.flushErr).sum = 2 ^ (-24 : ℤ) := by
  have hm : Model.minNormalAt binary16 = (2 : ℝ) ^ (-14 : ℤ) := by
    rw [Model.minNormalAt, FloatLib.Floats.Formats.Flocq.bpow_binaryRadix]
    rfl
  have h1 : voltaFtz.inVal x = 0 := by
    have hlt : |x.toReal| < Model.minNormalAt binary16 := by
      rw [hx, hm, abs_of_pos (by positivity)]
      exact zpow_lt_zpow_right₀ (by norm_num) (by norm_num)
    exact ite_eq_left ⟨rfl, hlt⟩
  have h2 : voltaFtz.inVal y = 1 := by
    have hn : ¬ (voltaFtz.ftzInputs = true ∧ |y.toReal| < Model.minNormalAt binary16) := by
      rintro ⟨-, h⟩
      rw [hy, hm, abs_one] at h
      norm_num at h
    exact (ite_eq_right_iff.2 fun h => absurd h hn).trans hy
  simp only [List.map_cons, List.map_nil, List.sum_cons, List.sum_nil, FDPA.flushErr, h1, h2,
    hx, hy]
  norm_num

/-- The instance: at `voltaFtz` over `[[(x, y)]]`, `x = 2⁻²⁴` and `y = 1`, the chain bound
with the flush term `2⁻²⁴`. -/
example (x y : Model binary16) (hx : x.toReal = 2 ^ (-24 : ℤ)) (hy : y.toReal = 1) (c : ℝ) :=
  voltaFtz_flushTerm x y hx hy ▸
    voltaFtz.dot_error_operand_flush rfl rfl rfl c [[(x, y)]]
      (by simp [voltaFtz, voltaRow, tcRow])

/-! ## Footprints and strata -/

/-- info: footprint of GPUCore.Num.MmaEnv.dot_error: 1 clause
  GPUCore.Num.MmaEnv: R-MMA-ENV (num), tiers {reading}, status {active}
    operation key GPUCore.Num.wmmaF16Sm70
    operation key GPUCore.Num.wmmaF16Sm80
    operation key GPUCore.Num.wmmaBf16Sm80
    operation key GPUCore.Num.wmmaF16Sm86
    operation key GPUCore.Num.wmmaBf16Sm86
    operation key GPUCore.Num.wmmaF16Sm89
    operation key GPUCore.Num.wmmaBf16Sm89
    operation key GPUCore.Num.wmmaF16Sm90
    operation key GPUCore.Num.wmmaBf16Sm90
    operation key GPUCore.Num.wmmaF16Sm100
    operation key GPUCore.Num.wmmaBf16Sm100
    operation key GPUCore.Num.wmmaF16Sm120
    operation key GPUCore.Num.wmmaBf16Sm120
    operation key GPUCore.Num.wmmaTf32Sm80
    operation key GPUCore.Num.mmaTf32k4Sm80
    operation key GPUCore.Num.wmmaTf32Sm86
    operation key GPUCore.Num.mmaTf32k4Sm86
    operation key GPUCore.Num.wmmaTf32Sm89
    operation key GPUCore.Num.mmaTf32k4Sm89
    operation key GPUCore.Num.wmmaTf32Sm90
    operation key GPUCore.Num.mmaTf32k8Sm90
    operation key GPUCore.Num.wmmaTf32Sm100
    operation key GPUCore.Num.mmaTf32k8Sm100
    operation key GPUCore.Num.wmmaTf32Sm120
    operation key GPUCore.Num.mmaTf32k8Sm120
    operation key GPUCore.Num.mmaE4m3Sm90
    operation key GPUCore.Num.mmaE4m3Sm100 -/
#guard_msgs in
#footprint MmaEnv.dot_error

/-- info: footprint of GPUCore.Num.Fp8Env.dot_error: 1 clause
  GPUCore.Num.Fp8Env: R-FP8-ENV (num), tiers {reading}, status {active}
    operation key GPUCore.Num.wgmmaE4m3Sm90a -/
#guard_msgs in
#footprint Fp8Env.dot_error

/-- info: footprint of GPUCore.Num.fp8Env_of_row: 2 clauses
  GPUCore.Num.Fp8Env: R-FP8-ENV (num), tiers {reading}, status {active}
    operation key GPUCore.Num.wgmmaE4m3Sm90a
  GPUCore.Num.HopperQgmma: KM-HOPPER-QGMMA (num), tiers {measured}, status {active}
    operation key GPUCore.Num.wgmmaE4m3Sm90a
    operation key GPUCore.Num.wgmmaE4m3F16Sm90a -/
#guard_msgs in
#footprint fp8Env_of_row

/-- info: footprint of GPUCore.Num.mmaEnv_of_rows: 16 clauses
  GPUCore.Num.AmpereSm80: KM-AMPERE-SM80 (num), tiers {measured}, status {active}
    operation key GPUCore.Num.wmmaF16Sm80
    operation key GPUCore.Num.wmmaBf16Sm80
  GPUCore.Num.AmpereSm86: KM-AMPERE-SM86 (num), tiers {measured}, status {active}
    operation key GPUCore.Num.wmmaF16Sm86
    operation key GPUCore.Num.wmmaBf16Sm86
  GPUCore.Num.AmpereSm89: KM-AMPERE-SM89 (num), tiers {measured}, status {active}
    operation key GPUCore.Num.wmmaF16Sm89
    operation key GPUCore.Num.wmmaBf16Sm89
  GPUCore.Num.AmpereTf19Sm80: KM-AMPERE-TF19-SM80 (num), tiers {measured}, status {active}
    operation key GPUCore.Num.wmmaTf32Sm80
    operation key GPUCore.Num.mmaTf32k4Sm80
  GPUCore.Num.AmpereTf19Sm86: KM-AMPERE-TF19-SM86 (num), tiers {measured}, status {active}
    operation key GPUCore.Num.wmmaTf32Sm86
    operation key GPUCore.Num.mmaTf32k4Sm86
  GPUCore.Num.AmpereTf19Sm89: KM-AMPERE-TF19-SM89 (num), tiers {measured}, status {active}
    operation key GPUCore.Num.wmmaTf32Sm89
    operation key GPUCore.Num.mmaTf32k4Sm89
  GPUCore.Num.B200Fp8Sync: KM-HOPPER-FP8-SYNC-SM100 (num), tiers {measured}, status {active}
    operation key GPUCore.Num.mmaE4m3Sm100
  GPUCore.Num.HopperFp8Sync: KM-HOPPER-FP8-SYNC-SM90 (num), tiers {measured}, status {active}
    operation key GPUCore.Num.mmaE4m3Sm90
  GPUCore.Num.HopperSm100: KM-HOPPER-SM100 (num), tiers {measured}, status {active}
    operation key GPUCore.Num.wmmaF16Sm100
    operation key GPUCore.Num.wmmaBf16Sm100
  GPUCore.Num.HopperSm120: KM-HOPPER-SM120 (num), tiers {measured}, status {active}
    operation key GPUCore.Num.wmmaF16Sm120
    operation key GPUCore.Num.wmmaBf16Sm120
  GPUCore.Num.HopperSm90: KM-HOPPER-SM90 (num), tiers {measured}, status {active}
    operation key GPUCore.Num.wmmaF16Sm90
    operation key GPUCore.Num.wmmaBf16Sm90
  GPUCore.Num.HopperTf19Sm100: KM-HOPPER-TF19-SM100 (num), tiers {measured}, status {active}
    operation key GPUCore.Num.wmmaTf32Sm100
    operation key GPUCore.Num.mmaTf32k8Sm100
  GPUCore.Num.HopperTf19Sm120: KM-HOPPER-TF19-SM120 (num), tiers {measured}, status {active}
    operation key GPUCore.Num.wmmaTf32Sm120
    operation key GPUCore.Num.mmaTf32k8Sm120
  GPUCore.Num.HopperTf19Sm90: KM-HOPPER-TF19-SM90 (num), tiers {measured}, status {active}
    operation key GPUCore.Num.wmmaTf32Sm90
    operation key GPUCore.Num.mmaTf32k8Sm90
  GPUCore.Num.MmaEnv: R-MMA-ENV (num), tiers {reading}, status {active}
    operation key GPUCore.Num.wmmaF16Sm70
    operation key GPUCore.Num.wmmaF16Sm80
    operation key GPUCore.Num.wmmaBf16Sm80
    operation key GPUCore.Num.wmmaF16Sm86
    operation key GPUCore.Num.wmmaBf16Sm86
    operation key GPUCore.Num.wmmaF16Sm89
    operation key GPUCore.Num.wmmaBf16Sm89
    operation key GPUCore.Num.wmmaF16Sm90
    operation key GPUCore.Num.wmmaBf16Sm90
    operation key GPUCore.Num.wmmaF16Sm100
    operation key GPUCore.Num.wmmaBf16Sm100
    operation key GPUCore.Num.wmmaF16Sm120
    operation key GPUCore.Num.wmmaBf16Sm120
    operation key GPUCore.Num.wmmaTf32Sm80
    operation key GPUCore.Num.mmaTf32k4Sm80
    operation key GPUCore.Num.wmmaTf32Sm86
    operation key GPUCore.Num.mmaTf32k4Sm86
    operation key GPUCore.Num.wmmaTf32Sm89
    operation key GPUCore.Num.mmaTf32k4Sm89
    operation key GPUCore.Num.wmmaTf32Sm90
    operation key GPUCore.Num.mmaTf32k8Sm90
    operation key GPUCore.Num.wmmaTf32Sm100
    operation key GPUCore.Num.mmaTf32k8Sm100
    operation key GPUCore.Num.wmmaTf32Sm120
    operation key GPUCore.Num.mmaTf32k8Sm120
    operation key GPUCore.Num.mmaE4m3Sm90
    operation key GPUCore.Num.mmaE4m3Sm100
  GPUCore.Num.VoltaSm70: KM-VOLTA-SM70 (num), tiers {measured}, status {active}
    operation key GPUCore.Num.wmmaF16Sm70 -/
#guard_msgs in
#footprint mmaEnv_of_rows

/-- info: lint_strata: 4 declarations, no violation -/
#guard_msgs in
#lint_strata MmaEnv.dot_error Fp8Env.dot_error mmaEnv_of_rows fp8Env_of_row

/-- Second instances of `fp8Envelope.simple` and `mmaEnvelope.simple` (the first are above, at
`tcRow 13 32 .maxExp` and A100's parameters at value exponents): `F = 22` at 32 products under
`floor (-133)`, and `hopperRow`'s parameters at value exponents. -/
example : (tcRow 22 32 (.floor (-133))).Simple :=
  fp8Envelope.simple (p := tcRow 22 32 (.floor (-133)))
    ⟨by decide, by decide, by decide, by simp [tcRow, AlignRule.cap], rfl, rfl, rfl, rfl⟩
    rfl rfl rfl

example : (tcRow 25 16 (.floorSubC (-133) (-126))).Simple :=
  mmaEnvelope.simple (K := 16) (p := tcRow 25 16 (.floorSubC (-133) (-126)))
    ⟨by decide, le_rfl, by simp [tcRow, AlignRule.cap], rfl, rfl, rfl, rfl⟩ rfl rfl rfl


/-! ## R14's statements on the value-exponent domain

`atValues` names R14's envelope domain. Why `FDPA.blockVal_eq_prods` keeps its new premise:
R14's `alignRef ≠ .operand` holds at `onOperands` rules, which read operand exponents. Two
instances each, at different sizes and formats, of `atValues_subset`,
`AlignRule.atOperands_eq_false_iff`, `mmaEnvelope.simple_atValues`,
`fp8Envelope.simple_atValues`, `mmaEnvelope.dot_error_atValues`,
`fp8Envelope.dot_error_atValues`, `mmaEnvelope.step_error_late_atValues`,
`MmaEnv.dot_error_atValues`, `Fp8Env.dot_error_atValues` (at binary16 and bfloat16 inputs) and
`mmaEnvelope.dot_error_word_atValues`; the measured `voltaRow` and `ampereRow` are not in the
domain; and the stratum lint accepts the two E theorems. -/

example : AlignRule.onOperands .maxExp ≠ .operand ∧
    (AlignRule.onOperands .maxExp).atOperands = true := by decide

example : atValues (mmaEnvelope 16) ⊆ mmaEnvelope 16 := atValues_subset _

example : atValues fp8Envelope ⊆ fp8Envelope := atValues_subset _

example := (AlignRule.floorSubC (-132) (-126)).atOperands_eq_false_iff.1 rfl

example := (AlignRule.floor (-133)).atOperands_eq_false_iff.1 rfl

example : voltaRow ∉ atValues (mmaEnvelope 4) := fun h => absurd h.2 (by decide)

example : ampereRow ∉ atValues (mmaEnvelope 8) := fun h => absurd h.2 (by decide)

example : (tcRow 24 8 (.floorSubC (-132) (-126))).Simple :=
  mmaEnvelope.simple_atValues (K := 8) (p := tcRow 24 8 (.floorSubC (-132) (-126)))
    ⟨⟨by decide, le_rfl, by simp [tcRow, AlignRule.cap], rfl, rfl, rfl, rfl⟩, rfl⟩ rfl rfl

example : (tcRow 25 16 (.floorSubC (-133) (-126))).Simple :=
  mmaEnvelope.simple_atValues (K := 16) (p := tcRow 25 16 (.floorSubC (-133) (-126)))
    ⟨⟨by decide, le_rfl, by simp [tcRow, AlignRule.cap], rfl, rfl, rfl, rfl⟩, rfl⟩ rfl rfl

example : (tcRow 13 32 .maxExp).Simple :=
  fp8Envelope.simple_atValues (p := tcRow 13 32 .maxExp)
    ⟨⟨by decide, by decide, by decide, by simp [tcRow, AlignRule.cap], rfl, rfl, rfl, rfl⟩, rfl⟩
    rfl rfl

example : (tcRow 22 32 (.floor (-133))).Simple :=
  fp8Envelope.simple_atValues (p := tcRow 22 32 (.floor (-133)))
    ⟨⟨by decide, by decide, by decide, by simp [tcRow, AlignRule.cap], rfl, rfl, rfl, rfl⟩, rfl⟩
    rfl rfl

example (c : ℝ) (Bs : List (List (Model bfloat16 × Model bfloat16)))
    (hL : ∀ B ∈ Bs, B.length ≤ (tcRow 24 8 (.floorSubC (-132) (-126))).L) :=
  mmaEnvelope.dot_error_atValues (K := 8) (p := tcRow 24 8 (.floorSubC (-132) (-126)))
    ⟨⟨by decide, le_rfl, by simp [tcRow, AlignRule.cap], rfl, rfl, rfl, rfl⟩, rfl⟩ rfl rfl c Bs hL

example (c : ℝ) (Bs : List (List (Model binary16 × Model binary16)))
    (hL : ∀ B ∈ Bs, B.length ≤ (tcRow 25 16 (.floorSubC (-133) (-126))).L) :=
  mmaEnvelope.dot_error_atValues (K := 16) (p := tcRow 25 16 (.floorSubC (-133) (-126)))
    ⟨⟨by decide, le_rfl, by simp [tcRow, AlignRule.cap], rfl, rfl, rfl, rfl⟩, rfl⟩ rfl rfl c Bs hL

example (c : ℝ) (Bs : List (List (Model binary16 × Model binary16)))
    (hL : ∀ B ∈ Bs, B.length ≤ (tcRow 13 32 .maxExp).L) :=
  fp8Envelope.dot_error_atValues (p := tcRow 13 32 .maxExp)
    ⟨⟨by decide, by decide, by decide, by simp [tcRow, AlignRule.cap], rfl, rfl, rfl, rfl⟩, rfl⟩
    rfl rfl c Bs hL

example (c : ℝ) (Bs : List (List (Model bfloat16 × Model bfloat16)))
    (hL : ∀ B ∈ Bs, B.length ≤ (tcRow 22 32 (.floor (-133))).L) :=
  fp8Envelope.dot_error_atValues (p := tcRow 22 32 (.floor (-133)))
    ⟨⟨by decide, by decide, by decide, by simp [tcRow, AlignRule.cap], rfl, rfl, rfl, rfl⟩, rfl⟩
    rfl rfl c Bs hL

example (c : ℝ) (ps : List (Model bfloat16 × Model bfloat16)) (hL : ps.length ≤ ampereLate.L) :=
  mmaEnvelope.step_error_late_atValues (K := 8) (p := ampereLate)
    ⟨⟨by decide, le_rfl, by simp [ampereLate, tcRow, AlignRule.cap], rfl, rfl, rfl, rfl⟩, rfl⟩
    rfl rfl c ps hL

example (c : ℝ) (ps : List (Model binary16 × Model binary16)) (hL : ps.length ≤ hopperLateV.L) :=
  mmaEnvelope.step_error_late_atValues (K := 16) (p := hopperLateV)
    ⟨⟨by decide, le_rfl, by simp [hopperLateV, tcRow, AlignRule.cap], rfl, rfl, rfl, rfl⟩, rfl⟩
    rfl rfl c ps hL

example (N : NumRules) (hN : MmaEnv N)
    (hv : ∀ p : FDPA, N wmmaF16Sm80 = ⟨.binary32, .fdpa p⟩ → p.alignRef.atOperands = false) :=
  MmaEnv.dot_error_atValues hN (k := wmmaF16Sm80) (K := 16) (by simp [mmaEnvKeys]) hv

example (N : NumRules) (hN : MmaEnv N)
    (hv : ∀ p : FDPA, N mmaTf32k8Sm90 = ⟨.binary32, .fdpa p⟩ → p.alignRef.atOperands = false) :=
  MmaEnv.dot_error_atValues hN (k := mmaTf32k8Sm90) (K := 8) (by simp [mmaEnvKeys]) hv

example (N : NumRules) (hN : Fp8Env N)
    (hv : ∀ p : FDPA, N wgmmaE4m3Sm90a = ⟨.binary32, .fdpa p⟩ → p.alignRef.atOperands = false)
    (c : ℝ) (Bs : List (List (Model binary16 × Model binary16))) :
    ∃ p ∈ atValues fp8Envelope, N wgmmaE4m3Sm90a = ⟨.binary32, .fdpa p⟩ ∧
      (p.interleave = none → p.addend = .inBlock → (∀ B ∈ Bs, B.length ≤ p.L) →
        |p.chainVal c Bs - (c + (Bs.map fun B => (FDPA.exactProds B).sum).sum)| ≤
          ((1 + p.rate) ^ Bs.length - 1) *
            (|c| + (Bs.map fun B => ((FDPA.exactProds B).map (|·|)).sum).sum +
              p.slack / p.rate)) := by
  obtain ⟨p, hp, he, hb⟩ := Fp8Env.dot_error_atValues hN hv
  exact ⟨p, hp, he, fun hi ha => hb hi ha c Bs⟩

example (N : NumRules) (hN : Fp8Env N)
    (hv : ∀ p : FDPA, N wgmmaE4m3Sm90a = ⟨.binary32, .fdpa p⟩ → p.alignRef.atOperands = false)
    (c : ℝ) (Bs : List (List (Model bfloat16 × Model bfloat16))) :
    ∃ p ∈ atValues fp8Envelope, N wgmmaE4m3Sm90a = ⟨.binary32, .fdpa p⟩ ∧
      (p.interleave = none → p.addend = .inBlock → (∀ B ∈ Bs, B.length ≤ p.L) →
        |p.chainVal c Bs - (c + (Bs.map fun B => (FDPA.exactProds B).sum).sum)| ≤
          ((1 + p.rate) ^ Bs.length - 1) *
            (|c| + (Bs.map fun B => ((FDPA.exactProds B).map (|·|)).sum).sum +
              p.slack / p.rate)) := by
  obtain ⟨p, hp, he, hb⟩ := Fp8Env.dot_error_atValues hN hv
  exact ⟨p, hp, he, fun hi ha => hb hi ha c Bs⟩

example (c : Model binary32) (hc : c.isFinite = true)
    (Bs : List (List (Model bfloat16 × Model bfloat16)))
    (hL : ∀ B ∈ Bs, B.length ≤ (tcRow 24 8 (.floorSubC (-132) (-126))).L)
    (h : (tcRow 24 8 (.floorSubC (-132) (-126))).ChainInRange c.toReal Bs) :=
  mmaEnvelope.dot_error_word_atValues (K := 8) (p := tcRow 24 8 (.floorSubC (-132) (-126)))
    ⟨⟨by decide, le_rfl, by simp [tcRow, AlignRule.cap], rfl, rfl, rfl, rfl⟩, rfl⟩ rfl rfl
    c hc Bs hL h

example (c : Model binary32) (hc : c.isFinite = true)
    (Bs : List (List (Model binary16 × Model binary16)))
    (hL : ∀ B ∈ Bs, B.length ≤ (tcRow 25 16 (.floorSubC (-133) (-126))).L)
    (h : (tcRow 25 16 (.floorSubC (-133) (-126))).ChainInRange c.toReal Bs) :=
  mmaEnvelope.dot_error_word_atValues (K := 32) (p := tcRow 25 16 (.floorSubC (-133) (-126)))
    ⟨⟨by decide, by decide, by simp [tcRow, AlignRule.cap], rfl, rfl, rfl, rfl⟩, rfl⟩ rfl rfl
    c hc Bs hL h

/-- info: lint_strata: 2 declarations, no violation -/
#guard_msgs in
#lint_strata MmaEnv.dot_error_atValues Fp8Env.dot_error_atValues

/-! ## The late addend and interleave on the envelopes and on words (B112)

`mmaEnvelope.step_error_late_weights` and `mmaEnvelope.dot_error_late` at `ampereLateOp`
(bfloat16) and `hopperLate` (binary16), `mmaEnvelope.dot_error_late_alternate` at the measured
row `hopperFp8SyncRow` (binary16 at `K = 32`, bfloat16 at `K = 16`), `fp8Envelope.dot_error_late`
at `qgmmaLate` (binary16 and bfloat16); the interleaved word link
`FDPA.stepWord_of_inRange_alternate` and `FDPA.chainWord_of_inRange_alternate` at
`hopperFp8SyncRow` (late addend) and at `hopperAlt` and `ampereAlt` (addend in the block), and
the word bounds `FDPA.dot_error_word_alternate`, `FDPA.dot_error_word_late`,
`FDPA.dot_error_word_late_alternate` and `mmaEnvelope.dot_error_word_late_alternate`, two
instances each. -/

/-- `ampereRow` with a late addend: a parameter set, not a row. -/
def ampereLateOp : FDPA := { ampereRow with addend := .late }

/-- `hopperRow` with the alternate interleave: a parameter set, not a row. -/
def hopperAlt : FDPA := { hopperRow with interleave := some .alternate }

/-- `ampereRow` with the alternate interleave: a parameter set, not a row. -/
def ampereAlt : FDPA := { ampereRow with interleave := some .alternate }

/-- `hopperQgmmaRow` with a late addend: a parameter set, not a row. -/
def qgmmaLate : FDPA := { hopperQgmmaRow with addend := .late }

/-- `ampereLateOp` is a member of `mmaEnvelope 8`. -/
theorem ampereLateOp_mem : ampereLateOp ∈ mmaEnvelope 8 :=
  ⟨by decide, by decide, fun e he => by
    simp [ampereLateOp, ampereRow, tcRow, AlignRule.cap] at he; omega, rfl, rfl, rfl, rfl⟩

/-- `hopperLate` is a member of `mmaEnvelope 16`. -/
theorem hopperLate_mem : hopperLate ∈ mmaEnvelope 16 :=
  ⟨by decide, by decide, fun e he => by
    simp [hopperLate, hopperRow, tcRow, AlignRule.cap] at he; omega, rfl, rfl, rfl, rfl⟩

/-- `qgmmaLate` is a member of `fp8Envelope`. -/
theorem qgmmaLate_mem : qgmmaLate ∈ fp8Envelope :=
  ⟨by decide, by decide, by decide,
    fun e he => by simp [qgmmaLate, hopperQgmmaRow, tcRow, AlignRule.cap] at he, rfl, rfl, rfl, rfl⟩

example (c : ℝ) (ps : List (Model bfloat16 × Model bfloat16)) (hL : ps.length ≤ ampereLateOp.L) :=
  mmaEnvelope.step_error_late_weights ampereLateOp_mem rfl rfl c ps hL

example (c : ℝ) (ps : List (Model binary16 × Model binary16)) (hL : ps.length ≤ hopperLate.L) :=
  mmaEnvelope.step_error_late_weights hopperLate_mem rfl rfl c ps hL

example (c : ℝ) (Bs : List (List (Model bfloat16 × Model bfloat16)))
    (hL : ∀ B ∈ Bs, B.length ≤ ampereLateOp.L) :=
  mmaEnvelope.dot_error_late ampereLateOp_mem rfl rfl c Bs hL

example (c : ℝ) (Bs : List (List (Model binary16 × Model binary16)))
    (hL : ∀ B ∈ Bs, B.length ≤ hopperLate.L) :=
  mmaEnvelope.dot_error_late hopperLate_mem rfl rfl c Bs hL

example (c : ℝ) (Bs : List (List (Model binary16 × Model binary16)))
    (hL : ∀ B ∈ Bs, B.length ≤ 2 * hopperFp8SyncRow.L) :=
  mmaEnvelope.dot_error_late_alternate (K := 32) (p := hopperFp8SyncRow)
    (mem_mmaEnvelope (by simp) (by decide)) rfl rfl c Bs hL

example (c : ℝ) (Bs : List (List (Model bfloat16 × Model bfloat16)))
    (hL : ∀ B ∈ Bs, B.length ≤ 2 * hopperFp8SyncRow.L) :=
  mmaEnvelope.dot_error_late_alternate (K := 16) (p := hopperFp8SyncRow)
    (mem_mmaEnvelope (by simp) (by decide)) rfl rfl c Bs hL

example (c : ℝ) (Bs : List (List (Model binary16 × Model binary16)))
    (hL : ∀ B ∈ Bs, B.length ≤ qgmmaLate.L) :=
  fp8Envelope.dot_error_late qgmmaLate_mem rfl rfl c Bs hL

example (c : ℝ) (Bs : List (List (Model bfloat16 × Model bfloat16)))
    (hL : ∀ B ∈ Bs, B.length ≤ qgmmaLate.L) :=
  fp8Envelope.dot_error_late qgmmaLate_mem rfl rfl c Bs hL

example (c : Model hopperFp8SyncRow.out) (ps : List (Model binary16 × Model binary16))
    (h : hopperFp8SyncRow.AltInRange c.toReal ps) :=
  hopperFp8SyncRow.stepWord_of_inRange_alternate rfl c ps h

example (c : Model hopperAlt.out) (ps : List (Model bfloat16 × Model bfloat16))
    (h : hopperAlt.AltInRange c.toReal ps) :=
  hopperAlt.stepWord_of_inRange_alternate rfl c ps h

example (c : Model hopperFp8SyncRow.out) (hc : c.isFinite = true)
    (Bs : List (List (Model binary16 × Model binary16)))
    (h : hopperFp8SyncRow.ChainInRangeAlt c.toReal Bs) :=
  hopperFp8SyncRow.chainWord_of_inRange_alternate rfl c hc Bs h

example (c : Model ampereAlt.out) (hc : c.isFinite = true)
    (Bs : List (List (Model bfloat16 × Model bfloat16)))
    (h : ampereAlt.ChainInRangeAlt c.toReal Bs) :=
  ampereAlt.chainWord_of_inRange_alternate rfl c hc Bs h

example (c : ℝ) : hopperFp8SyncRow.ChainInRangeAlt (fi := binary16) c [] := trivial

example (c : Model hopperAlt.out) (hc : c.isFinite = true)
    (Bs : List (List (Model binary16 × Model binary16)))
    (hL : ∀ B ∈ Bs, B.length ≤ 2 * hopperAlt.L) (h : hopperAlt.ChainInRangeAlt c.toReal Bs) :=
  hopperAlt.dot_error_word_alternate rfl rfl rfl c hc Bs hL h

example (c : Model ampereAlt.out) (hc : c.isFinite = true)
    (Bs : List (List (Model bfloat16 × Model bfloat16)))
    (hL : ∀ B ∈ Bs, B.length ≤ 2 * ampereAlt.L) (h : ampereAlt.ChainInRangeAlt c.toReal Bs) :=
  ampereAlt.dot_error_word_alternate rfl rfl rfl c hc Bs hL h

example (c : Model hopperLate.out) (hc : c.isFinite = true)
    (Bs : List (List (Model binary16 × Model binary16)))
    (hL : ∀ B ∈ Bs, B.length ≤ hopperLate.L) (h : hopperLate.ChainInRange c.toReal Bs) :=
  hopperLate.dot_error_word_late rfl rfl rfl c hc Bs hL h

example (c : Model ampereLateOp.out) (hc : c.isFinite = true)
    (Bs : List (List (Model bfloat16 × Model bfloat16)))
    (hL : ∀ B ∈ Bs, B.length ≤ ampereLateOp.L) (h : ampereLateOp.ChainInRange c.toReal Bs) :=
  ampereLateOp.dot_error_word_late rfl rfl rfl c hc Bs hL h

example (c : Model hopperFp8SyncRow.out) (hc : c.isFinite = true)
    (Bs : List (List (Model binary16 × Model binary16)))
    (hL : ∀ B ∈ Bs, B.length ≤ 2 * hopperFp8SyncRow.L)
    (h : hopperFp8SyncRow.ChainInRangeAlt c.toReal Bs) :=
  hopperFp8SyncRow.dot_error_word_late_alternate rfl rfl rfl c hc Bs hL h

example (c : Model hopperFp8SyncRow.out) (hc : c.isFinite = true)
    (Bs : List (List (Model bfloat16 × Model bfloat16)))
    (hL : ∀ B ∈ Bs, B.length ≤ 2 * hopperFp8SyncRow.L)
    (h : hopperFp8SyncRow.ChainInRangeAlt c.toReal Bs) :=
  hopperFp8SyncRow.dot_error_word_late_alternate rfl rfl rfl c hc Bs hL h

example (c : Model hopperFp8SyncRow.out) (hc : c.isFinite = true)
    (Bs : List (List (Model binary16 × Model binary16)))
    (hL : ∀ B ∈ Bs, B.length ≤ 2 * hopperFp8SyncRow.L)
    (h : hopperFp8SyncRow.ChainInRangeAlt c.toReal Bs) :=
  mmaEnvelope.dot_error_word_late_alternate (K := 32) (p := hopperFp8SyncRow)
    (mem_mmaEnvelope (by simp) (by decide)) rfl rfl c hc Bs hL h

example (c : Model hopperFp8SyncRow.out) (hc : c.isFinite = true)
    (Bs : List (List (Model bfloat16 × Model bfloat16)))
    (hL : ∀ B ∈ Bs, B.length ≤ 2 * hopperFp8SyncRow.L)
    (h : hopperFp8SyncRow.ChainInRangeAlt c.toReal Bs) :=
  mmaEnvelope.dot_error_word_late_alternate (K := 16) (p := hopperFp8SyncRow)
    (mem_mmaEnvelope (by simp) (by decide)) rfl rfl c hc Bs hL h

/-! ## R14's environments: `ReadsValues` (BUGS.md B126)

`constProfile p` has the FDPA `p` into binary32 at every key. At three value-exponent parameter
sets (not rows) it satisfies R14's environments, through `mmaEnv_readsValues_iff` and
`fp8Env_readsValues_iff`: `MmaEnv` at the A100-class tf19 parameters `tcRow 24 4 (.floorSubC
(-132) (-126))`, and `Fp8Env` at R14's QGMMA parameters `tcRow 13 32 .maxExp` and at
`tcRow 22 32 (.floor (-133))`. `MmaEnv.dot_error_readsValues` at the A100 WMMA fp16 key (K = 16,
binary16 inputs) and the A100 mma m16n8k4 tf32 key (K = 4, bfloat16 inputs), and
`Fp8Env.dot_error_readsValues` at the two fp8 parameter sets (binary16 and bfloat16 inputs), each
giving the parameter set's bound; `forall_atValues_iff` at two keys and at one. The measured rows
refute `ReadsValues` at their keys: `AmpereSm80` at the A100 WMMA fp16 key and `HopperQgmma` at
the wgmma e4m3 key. The stratum lint accepts the four E theorems. -/

/-- The profile with the FDPA `p` into binary32 at every key. -/
def constProfile (p : FDPA) : NumRules := fun _ => ⟨.binary32, .fdpa p⟩

theorem tf19Values_mmaEnv :
    MmaEnv (constProfile (tcRow 24 4 (.floorSubC (-132) (-126)))) ∧
      ReadsValues (constProfile (tcRow 24 4 (.floorSubC (-132) (-126))))
        (mmaEnvKeys.map Prod.fst) :=
  (mmaEnv_readsValues_iff _).2 fun kK hk =>
    ⟨_, ⟨⟨by decide, (by decide : ∀ kK ∈ mmaEnvKeys, 4 ≤ kK.2) kK hk,
      by simp [tcRow, AlignRule.cap], rfl, rfl, rfl, rfl⟩, rfl⟩, rfl⟩

theorem qgmmaValues_fp8Env :
    Fp8Env (constProfile (tcRow 13 32 .maxExp)) ∧
      ReadsValues (constProfile (tcRow 13 32 .maxExp)) [wgmmaE4m3Sm90a] :=
  (fp8Env_readsValues_iff _).2
    ⟨_, ⟨⟨by decide, by decide, by decide, by simp [tcRow, AlignRule.cap], rfl, rfl, rfl, rfl⟩,
      rfl⟩, rfl⟩

theorem floorValues_fp8Env :
    Fp8Env (constProfile (tcRow 22 32 (.floor (-133)))) ∧
      ReadsValues (constProfile (tcRow 22 32 (.floor (-133)))) [wgmmaE4m3Sm90a] :=
  (fp8Env_readsValues_iff _).2
    ⟨_, ⟨⟨by decide, by decide, by decide, by simp [tcRow, AlignRule.cap], rfl, rfl, rfl, rfl⟩,
      rfl⟩, rfl⟩

example (c : ℝ) (Bs : List (List (Model binary16 × Model binary16)))
    (hL : ∀ B ∈ Bs, B.length ≤ 4) :
    |(tcRow 24 4 (.floorSubC (-132) (-126))).chainVal c Bs -
        (c + (Bs.map fun B => (FDPA.exactProds B).sum).sum)| ≤
      ((1 + (tcRow 24 4 (.floorSubC (-132) (-126))).rate) ^ Bs.length - 1) *
        (|c| + (Bs.map fun B => ((FDPA.exactProds B).map (|·|)).sum).sum +
          (tcRow 24 4 (.floorSubC (-132) (-126))).slack /
            (tcRow 24 4 (.floorSubC (-132) (-126))).rate) := by
  obtain ⟨p, _, he, hb⟩ :=
    MmaEnv.dot_error_readsValues tf19Values_mmaEnv (k := wmmaF16Sm80) (K := 16)
      (by simp [mmaEnvKeys])
  cases he
  exact hb rfl rfl c Bs hL

example (c : ℝ) (Bs : List (List (Model bfloat16 × Model bfloat16)))
    (hL : ∀ B ∈ Bs, B.length ≤ 4) :
    |(tcRow 24 4 (.floorSubC (-132) (-126))).chainVal c Bs -
        (c + (Bs.map fun B => (FDPA.exactProds B).sum).sum)| ≤
      ((1 + (tcRow 24 4 (.floorSubC (-132) (-126))).rate) ^ Bs.length - 1) *
        (|c| + (Bs.map fun B => ((FDPA.exactProds B).map (|·|)).sum).sum +
          (tcRow 24 4 (.floorSubC (-132) (-126))).slack /
            (tcRow 24 4 (.floorSubC (-132) (-126))).rate) := by
  obtain ⟨p, _, he, hb⟩ :=
    MmaEnv.dot_error_readsValues tf19Values_mmaEnv (k := mmaTf32k4Sm80) (K := 4)
      (by simp [mmaEnvKeys])
  cases he
  exact hb rfl rfl c Bs hL

example (c : ℝ) (Bs : List (List (Model binary16 × Model binary16)))
    (hL : ∀ B ∈ Bs, B.length ≤ 32) :
    |(tcRow 13 32 .maxExp).chainVal c Bs - (c + (Bs.map fun B => (FDPA.exactProds B).sum).sum)| ≤
      ((1 + (tcRow 13 32 .maxExp).rate) ^ Bs.length - 1) *
        (|c| + (Bs.map fun B => ((FDPA.exactProds B).map (|·|)).sum).sum +
          (tcRow 13 32 .maxExp).slack / (tcRow 13 32 .maxExp).rate) := by
  obtain ⟨p, _, he, hb⟩ := Fp8Env.dot_error_readsValues qgmmaValues_fp8Env
  cases he
  exact hb rfl rfl c Bs hL

example (c : ℝ) (Bs : List (List (Model bfloat16 × Model bfloat16)))
    (hL : ∀ B ∈ Bs, B.length ≤ 32) :
    |(tcRow 22 32 (.floor (-133))).chainVal c Bs -
        (c + (Bs.map fun B => (FDPA.exactProds B).sum).sum)| ≤
      ((1 + (tcRow 22 32 (.floor (-133))).rate) ^ Bs.length - 1) *
        (|c| + (Bs.map fun B => ((FDPA.exactProds B).map (|·|)).sum).sum +
          (tcRow 22 32 (.floor (-133))).slack / (tcRow 22 32 (.floor (-133))).rate) := by
  obtain ⟨p, _, he, hb⟩ := Fp8Env.dot_error_readsValues floorValues_fp8Env
  cases he
  exact hb rfl rfl c Bs hL

example : (∀ i ∈ [wmmaF16Sm80, mmaTf32k4Sm80], ∃ p ∈ atValues (mmaEnvelope 16),
      constProfile (tcRow 24 4 (.floorSubC (-132) (-126))) i = ⟨.binary32, .fdpa p⟩) ↔
    (∀ i ∈ [wmmaF16Sm80, mmaTf32k4Sm80], ∃ p ∈ mmaEnvelope 16,
      constProfile (tcRow 24 4 (.floorSubC (-132) (-126))) i = ⟨.binary32, .fdpa p⟩) ∧
      ReadsValues (constProfile (tcRow 24 4 (.floorSubC (-132) (-126))))
        ([wmmaF16Sm80, mmaTf32k4Sm80].map id) :=
  forall_atValues_iff _ id fun _ => mmaEnvelope 16

example : (∀ i ∈ [wgmmaE4m3Sm90a], ∃ p ∈ atValues fp8Envelope,
      constProfile (tcRow 13 32 .maxExp) i = ⟨.binary32, .fdpa p⟩) ↔
    (∀ i ∈ [wgmmaE4m3Sm90a], ∃ p ∈ fp8Envelope,
      constProfile (tcRow 13 32 .maxExp) i = ⟨.binary32, .fdpa p⟩) ∧
      ReadsValues (constProfile (tcRow 13 32 .maxExp)) ([wgmmaE4m3Sm90a].map id) :=
  forall_atValues_iff _ id fun _ => fp8Envelope

example (N : NumRules) (h : AmpereSm80 N) : ¬ ReadsValues N [wmmaF16Sm80] :=
  fun hv => absurd (hv _ (List.mem_singleton_self _) _ _ h.1) (by decide)

example (N : NumRules) (h : HopperQgmma N) : ¬ ReadsValues N [wgmmaE4m3Sm90a] :=
  fun hv => absurd (hv _ (List.mem_singleton_self _) _ _ h.1) (by decide)

/-- info: lint_strata: 4 declarations, no violation -/
#guard_msgs in
#lint_strata mmaEnv_readsValues_iff fp8Env_readsValues_iff MmaEnv.dot_error_readsValues
  Fp8Env.dot_error_readsValues

/-! ## The late-addend bounds through the reading clauses (B112) -/

/-- The tf19 parameter set `tcRow 24 4 (.floorSubC (-132) (-126))` with a late addend: a
parameter set, not a row. -/
def tf19Late : FDPA := { tcRow 24 4 (.floorSubC (-132) (-126)) with addend := .late }

/-- `tcRow 22 32 (.floor (-133))` with a late addend: a parameter set, not a row. -/
def floorLate : FDPA := { tcRow 22 32 (.floor (-133)) with addend := .late }

theorem tf19Late_mmaEnv : MmaEnv (constProfile tf19Late) :=
  (mmaEnv_iff _).2 fun kK hk =>
    ⟨_, ⟨by decide, (by decide : ∀ kK ∈ mmaEnvKeys, 4 ≤ kK.2) kK hk,
      by simp [tf19Late, tcRow, AlignRule.cap], rfl, rfl, rfl, rfl⟩, rfl⟩

theorem floorLate_mem : floorLate ∈ fp8Envelope :=
  ⟨by decide, by decide, by decide, by simp [floorLate, tcRow, AlignRule.cap], rfl, rfl, rfl, rfl⟩

example (c : ℝ) (Bs : List (List (Model binary16 × Model binary16)))
    (hL : ∀ B ∈ Bs, B.length ≤ tf19Late.L) :
    |tf19Late.chainVal c Bs - (c + (Bs.map fun B => (FDPA.exactProds B).sum).sum)| ≤
      ((1 + tf19Late.lateRate tf19Late.rate) ^ Bs.length - 1) *
        (|c| + 2 ^ tf19Late.out.minNormalExponent +
          (Bs.map fun B => (B.map fun q => opWeight q.1 * opWeight q.2).sum).sum +
            tf19Late.lateSlack tf19Late.slack / tf19Late.lateRate tf19Late.rate) := by
  obtain ⟨p, _, he, hb⟩ :=
    tf19Late_mmaEnv.dot_error_late (k := wmmaF16Sm80) (K := 16) (by simp [mmaEnvKeys])
  cases he
  exact hb rfl rfl c Bs hL

example (c : ℝ) (Bs : List (List (Model bfloat16 × Model bfloat16)))
    (hL : ∀ B ∈ Bs, B.length ≤ tf19Late.L) :
    |tf19Late.chainVal c Bs - (c + (Bs.map fun B => (FDPA.exactProds B).sum).sum)| ≤
      ((1 + tf19Late.lateRate tf19Late.rate) ^ Bs.length - 1) *
        (|c| + 2 ^ tf19Late.out.minNormalExponent +
          (Bs.map fun B => (B.map fun q => opWeight q.1 * opWeight q.2).sum).sum +
            tf19Late.lateSlack tf19Late.slack / tf19Late.lateRate tf19Late.rate) := by
  obtain ⟨p, _, he, hb⟩ :=
    tf19Late_mmaEnv.dot_error_late (k := mmaTf32k4Sm80) (K := 4) (by simp [mmaEnvKeys])
  cases he
  exact hb rfl rfl c Bs hL

example (N : NumRules) (h : MmaEnv N) (hs : HopperFp8Sync N) (c : ℝ)
    (Bs : List (List (Model binary16 × Model binary16)))
    (hL : ∀ B ∈ Bs, B.length ≤ 2 * hopperFp8SyncRow.L) :
    |hopperFp8SyncRow.chainVal c Bs - (c + (Bs.map fun B => (FDPA.exactProds B).sum).sum)| ≤
      ((1 + hopperFp8SyncRow.lateRate ((1 + hopperFp8SyncRow.rate) ^ 2 - 1)) ^ Bs.length - 1) *
        (|c| + 2 ^ hopperFp8SyncRow.out.minNormalExponent +
          (Bs.map fun B => (B.map fun q => opWeight q.1 * opWeight q.2).sum).sum +
            hopperFp8SyncRow.lateSlack (((1 + hopperFp8SyncRow.rate) ^ 2 - 1) *
                (hopperFp8SyncRow.slack / hopperFp8SyncRow.rate)) /
              hopperFp8SyncRow.lateRate ((1 + hopperFp8SyncRow.rate) ^ 2 - 1)) := by
  obtain ⟨p, _, he, hb⟩ :=
    h.dot_error_late_alternate (k := mmaE4m3Sm90) (K := 32) (by simp [mmaEnvKeys])
  rw [hs] at he
  cases he
  exact hb rfl rfl c Bs hL

example (N : NumRules) (h : MmaEnv N) (hs : B200Fp8Sync N) (c : ℝ)
    (Bs : List (List (Model bfloat16 × Model bfloat16)))
    (hL : ∀ B ∈ Bs, B.length ≤ 2 * hopperFp8SyncRow.L) :
    |hopperFp8SyncRow.chainVal c Bs - (c + (Bs.map fun B => (FDPA.exactProds B).sum).sum)| ≤
      ((1 + hopperFp8SyncRow.lateRate ((1 + hopperFp8SyncRow.rate) ^ 2 - 1)) ^ Bs.length - 1) *
        (|c| + 2 ^ hopperFp8SyncRow.out.minNormalExponent +
          (Bs.map fun B => (B.map fun q => opWeight q.1 * opWeight q.2).sum).sum +
            hopperFp8SyncRow.lateSlack (((1 + hopperFp8SyncRow.rate) ^ 2 - 1) *
                (hopperFp8SyncRow.slack / hopperFp8SyncRow.rate)) /
              hopperFp8SyncRow.lateRate ((1 + hopperFp8SyncRow.rate) ^ 2 - 1)) := by
  obtain ⟨p, _, he, hb⟩ :=
    h.dot_error_late_alternate (k := mmaE4m3Sm100) (K := 32) (by simp [mmaEnvKeys])
  rw [hs] at he
  cases he
  exact hb rfl rfl c Bs hL

example (c : ℝ) (Bs : List (List (Model binary16 × Model binary16)))
    (hL : ∀ B ∈ Bs, B.length ≤ qgmmaLate.L) :
    |qgmmaLate.chainVal c Bs - (c + (Bs.map fun B => (FDPA.exactProds B).sum).sum)| ≤
      ((1 + qgmmaLate.lateRate qgmmaLate.rate) ^ Bs.length - 1) *
        (|c| + 2 ^ qgmmaLate.out.minNormalExponent +
          (Bs.map fun B => (B.map fun q => opWeight q.1 * opWeight q.2).sum).sum +
            qgmmaLate.lateSlack qgmmaLate.slack / qgmmaLate.lateRate qgmmaLate.rate) := by
  obtain ⟨p, _, he, hb⟩ := Fp8Env.dot_error_late (N := constProfile qgmmaLate)
    ⟨_, qgmmaLate_mem, rfl⟩
  cases he
  exact hb rfl rfl c Bs hL

example (c : ℝ) (Bs : List (List (Model bfloat16 × Model bfloat16)))
    (hL : ∀ B ∈ Bs, B.length ≤ floorLate.L) :
    |floorLate.chainVal c Bs - (c + (Bs.map fun B => (FDPA.exactProds B).sum).sum)| ≤
      ((1 + floorLate.lateRate floorLate.rate) ^ Bs.length - 1) *
        (|c| + 2 ^ floorLate.out.minNormalExponent +
          (Bs.map fun B => (B.map fun q => opWeight q.1 * opWeight q.2).sum).sum +
            floorLate.lateSlack floorLate.slack / floorLate.lateRate floorLate.rate) := by
  obtain ⟨p, _, he, hb⟩ := Fp8Env.dot_error_late (N := constProfile floorLate)
    ⟨_, floorLate_mem, rfl⟩
  cases he
  exact hb rfl rfl c Bs hL

/-- info: lint_strata: 3 declarations, no violation -/
#guard_msgs in
#lint_strata MmaEnv.dot_error_late MmaEnv.dot_error_late_alternate Fp8Env.dot_error_late

/-! ## Input flush on every chain bound (B112) -/

/-- `ampereRow` with input flush: a parameter set, not a row. -/
def ampereFlush : FDPA := { ampereRow with ftzInputs := true }

/-- `hopperRow` with input flush: a parameter set, not a row. -/
def hopperFlush : FDPA := { hopperRow with ftzInputs := true }

/-- `hopperAlt` with input flush: a parameter set, not a row. -/
def hopperAltFlush : FDPA := { hopperAlt with ftzInputs := true }

/-- `ampereAlt` with input flush: a parameter set, not a row. -/
def ampereAltFlush : FDPA := { ampereAlt with ftzInputs := true }

/-- `hopperLate` with input flush: a parameter set, not a row. -/
def hopperLateFlush : FDPA := { hopperLate with ftzInputs := true }

/-- `ampereLateOp` with input flush: a parameter set, not a row. -/
def ampereLateFlush : FDPA := { ampereLateOp with ftzInputs := true }

/-- `hopperFp8SyncRow` with input flush: a parameter set, not a row. -/
def syncFlush : FDPA := { hopperFp8SyncRow with ftzInputs := true }

/-- `voltaRow` with input flush: a parameter set, not a row. -/
def voltaFlush : FDPA := { voltaRow with ftzInputs := true }

/-- `adaFp8Row` with input flush: a parameter set, not a row. -/
def adaFlush : FDPA := { adaFp8Row with ftzInputs := true }

example : ampereFlush.noFlush = ampereRow := rfl

example : hopperFlush.noFlush = hopperRow := rfl

example (c : ℝ) (Bs : List (List (Model bfloat16 × Model bfloat16))) :
    ampereFlush.chainVal c Bs = ampereRow.chainVal c (Bs.map ampereFlush.flush) :=
  ampereFlush.chainVal_flush c Bs

example (c : ℝ) (Bs : List (List (Model binary16 × Model binary16))) :
    hopperAltFlush.chainVal c Bs = hopperAlt.chainVal c (Bs.map hopperAltFlush.flush) :=
  hopperAltFlush.chainVal_flush c Bs

example (c : ℝ) (Bs : List (List (Model binary16 × Model binary16)))
    (hL : ∀ B ∈ Bs, B.length ≤ voltaFlush.L) :
    |voltaFlush.chainVal c Bs - (c + (Bs.map fun B => (FDPA.exactProds B).sum).sum)| ≤
      ((1 + voltaFlush.rate) ^ Bs.length - 1) *
        (|c| + 2 ^ voltaFlush.out.minNormalExponent +
          (Bs.map fun B => (B.map fun q => opWeight q.1 * opWeight q.2).sum).sum +
            voltaFlush.ηOut / voltaFlush.rate) + (Bs.map voltaFlush.flushErr).sum := by
  have h := voltaRow.dot_error_operand rfl rfl rfl rfl c (Bs.map voltaFlush.flush)
    (voltaFlush.length_flush_le hL)
  rw [List.length_map] at h
  exact voltaFlush.dot_error_flush_of c Bs
    (sub_nonneg.2 (one_le_pow₀ (le_add_of_nonneg_right voltaFlush.rate_pos.le))) h

example (c : ℝ) (Bs : List (List (Model bfloat16 × Model bfloat16)))
    (hL : ∀ B ∈ Bs, B.length ≤ adaFlush.L) :
    |adaFlush.chainVal c Bs - (c + (Bs.map fun B => (FDPA.exactProds B).sum).sum)| ≤
      ((1 + adaFlush.rate) ^ Bs.length - 1) *
        (|c| + 2 ^ adaFlush.out.minNormalExponent +
          (Bs.map fun B => (B.map fun q => opWeight q.1 * opWeight q.2).sum).sum +
            adaFlush.slack / adaFlush.rate) + (Bs.map adaFlush.flushErr).sum := by
  have h := adaFp8Row.dot_error_weights rfl rfl rfl c (Bs.map adaFlush.flush)
    (adaFlush.length_flush_le hL)
  rw [List.length_map] at h
  exact adaFlush.dot_error_flush_of c Bs
    (sub_nonneg.2 (one_le_pow₀ (le_add_of_nonneg_right adaFlush.rate_pos.le))) h

example (c : ℝ) (Bs : List (List (Model bfloat16 × Model bfloat16)))
    (hL : ∀ B ∈ Bs, B.length ≤ ampereFlush.L) :=
  ampereFlush.dot_error_weights_flush rfl rfl c Bs hL

example (c : ℝ) (Bs : List (List (Model binary16 × Model binary16)))
    (hL : ∀ B ∈ Bs, B.length ≤ hopperFlush.L) :=
  hopperFlush.dot_error_weights_flush rfl rfl c Bs hL

example (c : ℝ) (Bs : List (List (Model binary16 × Model binary16)))
    (hL : ∀ B ∈ Bs, B.length ≤ 2 * hopperAltFlush.L) :=
  hopperAltFlush.dot_error_alternate_flush rfl rfl c Bs hL

example (c : ℝ) (Bs : List (List (Model bfloat16 × Model bfloat16)))
    (hL : ∀ B ∈ Bs, B.length ≤ 2 * ampereAltFlush.L) :=
  ampereAltFlush.dot_error_alternate_flush rfl rfl c Bs hL

example (c : ℝ) (Bs : List (List (Model binary16 × Model binary16)))
    (hL : ∀ B ∈ Bs, B.length ≤ hopperLateFlush.L) :=
  hopperLateFlush.dot_error_late_flush rfl rfl c Bs hL

example (c : ℝ) (Bs : List (List (Model bfloat16 × Model bfloat16)))
    (hL : ∀ B ∈ Bs, B.length ≤ ampereLateFlush.L) :=
  ampereLateFlush.dot_error_late_flush rfl rfl c Bs hL

example (c : ℝ) (Bs : List (List (Model binary16 × Model binary16)))
    (hL : ∀ B ∈ Bs, B.length ≤ 2 * syncFlush.L) :=
  syncFlush.dot_error_late_alternate_flush rfl rfl c Bs hL

example (c : ℝ) (Bs : List (List (Model bfloat16 × Model bfloat16)))
    (hL : ∀ B ∈ Bs, B.length ≤ 2 * syncFlush.L) :=
  syncFlush.dot_error_late_alternate_flush rfl rfl c Bs hL

end GPUCore.Tests.Num.Rows
