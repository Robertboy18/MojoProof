---
id: inst-call
title: The `call` instruction
kind: construct
ref: LLVM LangRef 24.0.0git #call-instruction
quote: "The ‘call’ instruction represents a simple function call."
lean: MojoProof.LLVM.Parser.inst, MojoProof.LLVM.Inst, MojoProof.Sem.exec, MojoProof.Sym.exec_sreg, MojoProof.Sym.exec_laneid, MojoProof.Sym.exec_griddep, MojoProof.Sym.exec_minmax, MojoProof.Sym.exec_argsOnly, MojoProof.Sym.exec_chOnly, MojoProof.Sym.exec_lifetime
corpus: tests/corpus/gemv/gemv_f32_gemv_kernel_float32_float32_float32_False_b79a852b.nvptx.ll, tests/corpus/gemv/gemv_f32_gevm_kernel_float32_float32_float32_1024_1308aaae.nvptx.ll, tests/corpus/gemv_dev2026112705/gemv_f32_gemv_kernel_float32_float32_float32_False_b79a852b.nvptx.ll, tests/corpus/gemv_dev2026112705/gemv_f32_gevm_kernel_float32_float32_float32_1024_1308aaae.nvptx.ll, tests/corpus/gevm_t512/gevm_f32_t512_gevm_kernel_float32_float32_float32_512_7a789db0.nvptx.ll
files: 128
tests: MojoProofTest.Rule, MojoProofTest.Corpus, MojoProofTest.Modelled
upstream:
level: L3
evidence: L2: tests/gpu/naive/record.txt, tests/gpu/vadd/record.txt, tests/gpu/vmul/record.txt, tests/gpu/vsub/record.txt; L3: naive-matmul, vadd, vmul, vsub
---
# The `call` instruction

## Rule

LangRef's section on `call` (the quote is the first sentence of its overview). The importer reads `call` as `Inst.call` (`Parser.inst`); the semantics gives it a meaning in `MojoProof.Sem.exec`. MojoProofTest/Modelled.lean runs a kernel of it (its row `call`), and the run returns. The block checker (MojoProof/Sym/Rules.lean): `Sym.exec_sreg` (a special register: no arguments, no fast-math flags); `Sym.exec_laneid` (the lane number: no arguments, no fast-math flags); `Sym.exec_griddep` (grid dependency control: no arguments, no fast-math flags; no node and no effect); `Sym.exec_minmax` (a scalar integer maximum or minimum: two operands, no flags or attributes); `Sym.exec_argsOnly` (an intrinsic whose value its arguments alone give: no fast-math flags or call-site attributes, each argument an operand or a closed constant (SNode.callAt)); `Sym.exec_argsOnly` (llvm.trap, whose node (SNode.callAt) is the abort: its obligation holds at no valuation, so no walk through it passes the admission); `Sym.exec_chOnly` (an intrinsic whose value its arguments and its step's oracle numbers alone give (Intrinsic.chooses): no fast-math flags or call-site attributes, each argument an operand or a closed constant (SNode.callAt, at its statement's oracle numbers)); `Sym.exec_lifetime` (a lifetime marker, with SState.alloca on: one argument, no flags or call-site attributes (SState.lifeAt), the effect SEff.live; on poison, with SState.alloca on or off: no node and no effect (SState.lifeNoop)); refused (another callee, arguments or fast-math flags): SState.stmt takes the calls of its rules only.

## Corpus

128 of the 128 corpus files use it (48801 uses); `corpus` lists the first 5 in path order.

The programs of the library's `mojo_kernel` theorems use it (`tests/corpus/vadd/vadd_vector_addition_vector_addition6A6A_793e5fe36a195e73.nvptx.ll`, `tests/corpus/vmul/vector_multiply_vector_multiply_vector_multiply6A6A_227fc544da3deaff.nvptx.ll`, `tests/corpus/vsub/vector_subtraction_vector_subtraction_vector_subtr6A6A_a0b4d9d2b6e652e1.nvptx.ll`).

## GPU runs

A conformance test, not a proof. The records of GPU runs of corpus kernels whose IR uses it: tests/gpu/naive/record.txt, tests/gpu/vadd/record.txt, tests/gpu/vmul/record.txt, tests/gpu/vsub/record.txt. In each, the grid evaluator ran the imported corpus program on the inputs of the GPU run, and its output buffer agreed with the GPU's, bit for bit over the whole buffer, on every launch the record lists. That covers the forms of the construct those kernels use, on those inputs and launches, and nothing else.

## Proved kernels

Used by a proved kernel, not proved on its own. The kernel cards with L2 evidence whose `Kernel.Sound` theorems are about a program whose IR uses it, with those theorems: naive-matmul (`MojoProofTest.NaiveKernel.correct`); vadd (`MojoProof.Kernels.vadd.correct`); vmul (`MojoProof.Kernels.vmul.correct`); vsub (`MojoProof.Kernels.vsub.correct`). A theorem's program is the corpus file `mojo_import` or `mojo_corpus` binds it to; the other files a kernel card cites do not count. Each such theorem covers the forms of the construct in the IR of the program it is about, at the launches and on the memories its premises admit.

## Out of scope

Forms of the instruction the corpus does not use are read by the same parser case, but no corpus file exercises them. That the semantics gives `call` the meaning LLVM gives it rests on reading LangRef (docs/TRUST.md T7), and on the GPU runs above for their inputs, not on a check against LLVM.

## Open

L3 is the top of the construct ladder. It says the construct is used by a proved kernel, not that it has a theorem of its own: the forms of it that no proved kernel's IR uses are covered by no theorem.
