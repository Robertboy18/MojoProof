---
id: asm-pred
title: Inline asm `PredAsm` (20 forms of `ld.global.b16`, `st.global.b16`, `ld.global.b32`, `st.global.b32`, `ld.global.b64`, `st.global.b64`, `ld.global.v2.b32`, `st.global.v2.b32`, `ld.global.v2.b64`, `st.global.v2.b64`, `ld.global.v4.b32` and `st.global.v4.b32`)
kind: construct
ref: PTX ISA 9.5 #data-movement-and-conversion-instructions-ld
quote: "Load a register variable from an addressable state space variable."
lean: not stated yet
corpus: none
tests: MojoProofTest.AsmForms, MojoProofTest.Asm, MojoProofTest.Corpus
upstream:
level: L0
---
# Inline asm `PredAsm` (20 forms of `ld.global.b16`, `st.global.b16`, `ld.global.b32`, `st.global.b32`, `ld.global.b64`, `st.global.b64`, `ld.global.v2.b32`, `st.global.v2.b32`, `ld.global.v2.b64`, `st.global.v2.b64`, `ld.global.v4.b32` and `st.global.v4.b32`)

## Rule

The importer accepts a call of each of the 20 forms of `PredAsm.all` (`PredAsm.ofText?`: the template and constraints exactly; MojoProofTest/AsmForms.lean lists them, with their result types `i16`, `i32`, `i64`, `void`, `{ i32, i32 }`, `{ i32, i32, i32, i32 }`, `{ i64, i64 }`). The importer expands each call before the semantics into a branch on the predicate around a plain `load` or `store` (`Func.expandAsm`; the meaning of each template is trusted, docs/TRUST.md T25). The card is L0 all the same: MojoProofTest/Modelled.lean runs no kernel of the call itself. The declarations: `MojoProof.LLVM.PredAsm`, `MojoProof.LLVM.PredAsm.ofText?`, `MojoProof.LLVM.Func.expandAsm`, `MojoProof.LLVM.Module.expandAsm`. The quote is the first sentence of PTX ISA's section on `ld`, the instruction the string holds.

## Corpus

No corpus file uses it.

## Out of scope

What the call means beyond what the importer writes for it: that reading rests on the trusted item named above.

## Open

L1 needs a row of MojoProofTest/Modelled.lean whose kernel calls a form of the family and whose run returns.
