---
id: asm-cvt-ex2
title: Inline asm `CvtAsm` (one form of `ex2.approx.ftz.f32`)
kind: construct
ref: PTX ISA 9.5 #floating-point-instructions-ex2
quote: "Find the base-2 exponential of a value."
lean: not stated yet
corpus: none
tests: MojoProofTest.AsmForms, MojoProofTest.Asm, MojoProofTest.Corpus
upstream:
level: L0
---
# Inline asm `CvtAsm` (one form of `ex2.approx.ftz.f32`)

## Rule

The importer accepts a call of the one form of `CvtAsm.all` that holds `ex2`, of its 7 (`CvtAsm.ofText?`: the template and constraints exactly; MojoProofTest/AsmForms.lean lists them, with their result types `float`). The importer writes each call before the semantics as a call of the NVVM intrinsic of the same PTX instruction (`Func.expandCvt`, `CvtAsm.intrinsic`; docs/TRUST.md T30, and T32 for `ex2`, `lg2` and `sqrt`), with or without `sideeffect`. The card is L0 all the same: MojoProofTest/Modelled.lean runs no kernel of the call itself. The declarations: `MojoProof.LLVM.CvtAsm`, `MojoProof.LLVM.CvtAsm.ofText?`, `MojoProof.LLVM.Func.expandCvt`, `MojoProof.LLVM.Module.expandAsm`. The quote is the first sentence of PTX ISA's section on `ex2`, the instruction the string holds.

## Corpus

No corpus file uses it.

## Out of scope

What the call means beyond what the importer writes for it: that reading rests on the trusted item named above.

## Open

L1 needs a row of MojoProofTest/Modelled.lean whose kernel calls a form of the family and whose run returns.
