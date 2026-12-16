---
id: asm-mbar-arrive-expect-tx
title: Inline asm `AsmCall.mbarArriveExpectTx` (`mbarrier.arrive.expect_tx.shared::cta.b64`)
kind: construct
ref: PTX ISA 9.5 #parallel-synchronization-and-communication-instructions-mbarrier-arrive
quote: "Performs arrive-on operation on the mbarrier object."
lean: not stated yet
corpus: none
tests: MojoProofTest.AsmForms, MojoProofTest.Asm, MojoProofTest.Corpus
upstream:
level: L0
---
# Inline asm `AsmCall.mbarArriveExpectTx` (`mbarrier.arrive.expect_tx.shared::cta.b64`)

## Rule

The importer accepts a call `call void asm sideeffect "{\0A        .reg .pred %p;\0A        .reg .b64 %state;\0A        setp.ne.s32 %p, $2, 0;\0A        @%p mbarrier.arrive.expect_tx.shared::cta.b64 %state, [$0], $1;\0A        }", "r,r,r"(...)` (`AsmCall.mbarArriveExpectTx`, recognized by `AsmCall.ofText?` and checked by `AsmCall.checkCall` in `Module.check`: the template and constraints exactly, `sideeffect`, a `void` result (`AsmCall.ret`), no fast-math flags or argument attributes, and the operands of the form), at a target at least its `AsmCall.minTarget`. The form is parsed, not modelled: `MojoProof.Sem.exec` has no case for inline assembly and stops the thread with an `unsupported` fault, so no launch that reaches the call is `Kernel.Sound`. The declarations: `MojoProof.LLVM.AsmCall`, `MojoProof.LLVM.AsmCall.ofText?`, `MojoProof.LLVM.AsmCall.checkCall`, `MojoProof.LLVM.AsmCall.minTarget`, `MojoProof.LLVM.Module.check`. The quote is the first sentence of PTX ISA's section on `mbarrier.arrive`, the instruction the string holds.

## Corpus

No corpus file uses it.

## Out of scope

Everything the mbarrier operation does: no Lean model of it in the grid exists, and the files that call it import, but a run that reaches the call faults there.

## Open

L1 needs a semantics of the operation in the grid in place of the fault: the count model of MojoProof/Sem/Mbarrier.lean (`MbarState`) is not connected to the grid.
