---
id: asm-mbar-try-wait-test
title: Inline asm `AsmCall.mbarTryWaitTest` (`mbarrier.try_wait.parity.shared::cta.b64`)
kind: construct
ref: PTX ISA 9.5 #parallel-synchronization-and-communication-instructions-mbarrier-test-wait-try-wait
quote: "Checks whether the mbarrier object has completed the phase."
lean: not stated yet
corpus: none
tests: MojoProofTest.AsmForms, MojoProofTest.Asm, MojoProofTest.Corpus
upstream:
level: L0
---
# Inline asm `AsmCall.mbarTryWaitTest` (`mbarrier.try_wait.parity.shared::cta.b64`)

## Rule

The importer accepts a call `call i1 asm sideeffect "mbarrier.try_wait.parity.shared::cta.b64 $0, [$1], $2;", "=b,r,r"(...)` (`AsmCall.mbarTryWaitTest`, recognized by `AsmCall.ofText?` and checked by `AsmCall.checkCall` in `Module.check`: the template and constraints exactly, `sideeffect`, an `i1` result (`AsmCall.ret`), no fast-math flags or argument attributes, and the operands of the form), at a target at least its `AsmCall.minTarget`. The form is parsed, not modelled: `MojoProof.Sem.exec` has no case for inline assembly and stops the thread with an `unsupported` fault, so no launch that reaches the call is `Kernel.Sound`. The declarations: `MojoProof.LLVM.AsmCall`, `MojoProof.LLVM.AsmCall.ofText?`, `MojoProof.LLVM.AsmCall.checkCall`, `MojoProof.LLVM.AsmCall.minTarget`, `MojoProof.LLVM.Module.check`. The quote is the first sentence of PTX ISA's section on `mbarrier.try_wait`, the instruction the string holds.

## Corpus

No corpus file uses it.

## Out of scope

Everything the mbarrier operation does: no Lean model of it in the grid exists, and the files that call it import, but a run that reaches the call faults there.

## Open

L1 needs a semantics of the operation in the grid in place of the fault: the count model of MojoProof/Sem/Mbarrier.lean (`MbarState`) is not connected to the grid.
