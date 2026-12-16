---
id: asm-cp-async-cg
title: Inline asm `AsmCall.cpAsyncCg` (`cp.async.cg.shared.global`)
kind: construct
ref: PTX ISA 9.5 #data-movement-and-conversion-instructions-cp-async
quote: "Initiates an asynchronous copy operation from one state space to another."
lean: not stated yet
corpus: tests/corpus/mgemm/g_multistage_gemm_kernel_bfloat16_bfloat16_bfloat16_False_126ea5ea.nvptx.ll, tests/corpus/mgemm/g_multistage_gemm_kernel_bfloat16_bfloat16_bfloat16_False_d7e21bec.nvptx.ll, tests/corpus/mgemm/g_multistage_gemm_kernel_bfloat16_bfloat16_bfloat16_True_c8f5de2a.nvptx.ll, tests/corpus/mgemm/g_multistage_gemm_kernel_compute_fn_float32_float32_float32_True_b_933c66779e5fed79.nvptx.ll, tests/corpus/mgemm/g_multistage_gemm_kernel_float32_bfloat16_bfloat16_True_6b56a724.nvptx.ll
files: 8
tests: MojoProofTest.AsmForms, MojoProofTest.Asm, MojoProofTest.Corpus
upstream:
level: L0
---
# Inline asm `AsmCall.cpAsyncCg` (`cp.async.cg.shared.global`)

## Rule

The importer accepts a call `call void asm sideeffect "cp.async.cg.shared.global [$0], [$1], $2;", "r,l,n"(...)` (`AsmCall.cpAsyncCg`, recognized by `AsmCall.ofText?` and checked by `AsmCall.checkCall` in `Module.check`: the template and constraints exactly, `sideeffect`, a `void` result (`AsmCall.ret`), no fast-math flags or argument attributes, and the operands of the form), at a target at least its `AsmCall.minTarget`. The form is parsed, not modelled: `MojoProof.Sem.exec` has no case for inline assembly and stops the thread with an `unsupported` fault, so no launch that reaches the call is `Kernel.Sound`. The declarations: `MojoProof.LLVM.AsmCall`, `MojoProof.LLVM.AsmCall.ofText?`, `MojoProof.LLVM.AsmCall.checkCall`, `MojoProof.LLVM.AsmCall.minTarget`, `MojoProof.LLVM.Module.check`. The quote is the first sentence of PTX ISA's section on `cp.async`, the instruction the string holds.

## Corpus

8 of the 128 corpus files use it (256 uses); `corpus` lists the first 5 in path order.

## Out of scope

Everything the copy does: no Lean model of it in the grid exists, and the files that call it import, but a run that reaches the call faults there.

## Open

L1 needs a semantics of the copy (pending until its group's `cp.async.wait.group`) in place of the fault.
