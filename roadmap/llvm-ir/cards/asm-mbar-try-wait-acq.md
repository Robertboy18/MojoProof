---
id: asm-mbar-try-wait-acq
title: Inline asm `AsmCall.mbarTryWaitAcq` (`mbarrier.try_wait.parity.acquire.cluster.shared::cta.b64`)
kind: construct
ref: PTX ISA 9.5 #parallel-synchronization-and-communication-instructions-mbarrier-test-wait-try-wait
quote: "Checks whether the mbarrier object has completed the phase."
lean: not stated yet
corpus: none
tests: MojoProofTest.AsmForms, MojoProofTest.Asm, MojoProofTest.Corpus
upstream:
level: L0
---
# Inline asm `AsmCall.mbarTryWaitAcq` (`mbarrier.try_wait.parity.acquire.cluster.shared::cta.b64`)

## Rule

The importer accepts a call `call void asm sideeffect "{\0A            .reg .pred P1;\0A            LAB_WAIT:\0A            mbarrier.try_wait.parity.acquire.cluster.shared::cta.b64 P1, [$0], $1;\0A            @P1 bra DONE;\0A            bra LAB_WAIT;\0A            DONE:\0A            }", "r,r"(...)` (`AsmCall.mbarTryWaitAcq`, recognized by `AsmCall.ofText?` and checked by `AsmCall.checkCall` in `Module.check`: the template and constraints exactly, `sideeffect`, a `void` result (`AsmCall.ret`), no fast-math flags or argument attributes, and the operands of the form), at a target at least its `AsmCall.minTarget`. The form is parsed, not modelled: `MojoProof.Sem.exec` has no case for inline assembly and stops the thread with an `unsupported` fault, so no launch that reaches the call is `Kernel.Sound`. The declarations: `MojoProof.LLVM.AsmCall`, `MojoProof.LLVM.AsmCall.ofText?`, `MojoProof.LLVM.AsmCall.checkCall`, `MojoProof.LLVM.AsmCall.minTarget`, `MojoProof.LLVM.Module.check`. The quote is the first sentence of PTX ISA's section on `mbarrier.try_wait`, the instruction the string holds.

## Corpus

No corpus file uses it.

## Out of scope

Everything the mbarrier operation does: no Lean model of it in the grid exists, and the files that call it import, but a run that reaches the call faults there.

## Open

L1 needs a semantics of the operation in the grid in place of the fault: the count model of MojoProof/Sem/Mbarrier.lean (`MbarState`) is not connected to the grid.
