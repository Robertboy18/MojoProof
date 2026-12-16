---
id: asm-pred-ld
title: Inline asm `PredAsm` (14 forms of `ld.global.b16`, `ld.global.b32`, `ld.global.b64`, `ld.global.v2.b32`, `ld.global.v2.b64` and `ld.global.v4.b32`)
kind: construct
ref: PTX ISA 9.5 #data-movement-and-conversion-instructions-ld
quote: "Load a register variable from an addressable state space variable."
lean: not stated yet
corpus: none
tests: MojoProofTest.AsmForms, MojoProofTest.Asm, MojoProofTest.Corpus
upstream:
level: L0
---
# Inline asm `PredAsm` (14 forms of `ld.global.b16`, `ld.global.b32`, `ld.global.b64`, `ld.global.v2.b32`, `ld.global.v2.b64` and `ld.global.v4.b32`)

## Rule

The importer recognizes a call of each of the 14 forms of `PredAsm.all` that hold `ld`, of its 20 (`PredAsm.ofText?`: the template and constraints exactly; MojoProofTest/AsmForms.lean lists them, with their result types `i16`, `i32`, `i64`, `{ i32, i32 }`, `{ i32, i32, i32, i32 }`, `{ i64, i64 }`). The expansion refuses 6 of them and expands the other 8: in each it refuses, the template writes an output before it reads an input that may share the output's register (`Asm.clobber?`; MojoProofTest/Triton.lean pins the 6: `PredAsm.ld 1 64 (PredSrc.zero)` (output `$0`, input `$1`), `PredAsm.ld 1 64 (PredSrc.mov)` (output `$0`, input `$2`), `PredAsm.ld 2 32 (PredSrc.mov)` (output `$0`, input `$3`), `PredAsm.ld 2 64 (PredSrc.zero)` (output `$0`, input `$2`), `PredAsm.ld 2 64 (PredSrc.mov)` (output `$0`, input `$3`), `PredAsm.ld 4 32 (PredSrc.mov)` (output `$0`, input `$5`)). The importer expands each call it does not refuse before the semantics into a branch on the predicate around a plain `load` or `store` (`Func.expandAsm`; the meaning of each template is trusted, docs/TRUST.md T25). The card is L0 all the same: MojoProofTest/Modelled.lean runs no kernel of the call itself. The declarations: `MojoProof.LLVM.PredAsm`, `MojoProof.LLVM.PredAsm.ofText?`, `MojoProof.LLVM.Func.expandAsm`, `MojoProof.LLVM.Module.expandAsm`. The quote is the first sentence of PTX ISA's section on `ld`, the instruction the string holds.

## Corpus

No corpus file uses it.

## Out of scope

What the call means beyond what the importer writes for it: that reading rests on the trusted item named above.

## Open

L1 needs a row of MojoProofTest/Modelled.lean whose kernel calls a form of the family and whose run returns.
