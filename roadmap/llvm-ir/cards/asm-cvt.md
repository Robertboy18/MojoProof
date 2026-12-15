---
id: asm-cvt
title: Inline asm `CvtAsm` (7 forms of `cvt.rn.f16x2.e4m3x2`, `cvt.rn.satfinite.e4m3x2.f32`, `cvt.rn.f16x2.e5m2x2`, `cvt.rn.satfinite.e5m2x2.f32`, `ex2.approx.ftz.f32`, `lg2.approx.ftz.f32` and `sqrt.approx.ftz.f32`)
kind: construct
ref: PTX ISA 9.5 #data-movement-and-conversion-instructions-cvt
quote: "Convert a value from one type to another."
lean: not stated yet
corpus: tests/corpus/mgemm/g_matmul_kernel_naive_float8_e4m3fn_bfloat16_bfloat16_True_16_c159_00c8af24fa246f7a.nvptx.ll, tests/corpus/mgemm/g_matmul_split_k_reduce_r2_w16_b256_gs_False_623520a3.nvptx.ll, tests/corpus/mgemm/g_matmul_split_k_reduce_r2_w16_b256_gs_False_fee81d5b.nvptx.ll, tests/corpus/mgemm/g_matmul_split_k_reduce_r2_w16_b256_gs_True_2e0d4661.nvptx.ll, tests/corpus/mgemm/g_matmul_split_k_reduce_r2_w16_b256_gs_True_7946e0b2.nvptx.ll
files: 7
tests: MojoProofTest.AsmForms, MojoProofTest.Asm, MojoProofTest.Corpus
upstream:
level: L0
---
# Inline asm `CvtAsm` (7 forms of `cvt.rn.f16x2.e4m3x2`, `cvt.rn.satfinite.e4m3x2.f32`, `cvt.rn.f16x2.e5m2x2`, `cvt.rn.satfinite.e5m2x2.f32`, `ex2.approx.ftz.f32`, `lg2.approx.ftz.f32` and `sqrt.approx.ftz.f32`)

## Rule

The importer accepts a call of each of the 7 forms of `CvtAsm.all` (`CvtAsm.ofText?`: the template and constraints exactly; MojoProofTest/AsmForms.lean lists them, with their result types `float`, `i16`, `i32`). The importer writes each call before the semantics as a call of the NVVM intrinsic of the same PTX instruction (`Func.expandCvt`, `CvtAsm.intrinsic`; docs/TRUST.md T30, and T32 for `ex2`, `lg2` and `sqrt`), with or without `sideeffect`. The card is L0 all the same: MojoProofTest/Modelled.lean runs no kernel of the call itself. The declarations: `MojoProof.LLVM.CvtAsm`, `MojoProof.LLVM.CvtAsm.ofText?`, `MojoProof.LLVM.Func.expandCvt`, `MojoProof.LLVM.Module.expandAsm`. The quote is the first sentence of PTX ISA's section on `cvt`, the instruction the string holds.

## Corpus

7 of the 128 corpus files use it (1293 uses); `corpus` lists the first 5 in path order.

## Out of scope

What the call means beyond what the importer writes for it: that reading rests on the trusted item named above.

## Open

L1 needs a row of MojoProofTest/Modelled.lean whose kernel calls a form of the family and whose run returns.
