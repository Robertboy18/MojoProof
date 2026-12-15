---
id: inst-alloca
title: The `alloca` instruction
kind: construct
ref: LLVM LangRef 24.0.0git #alloca-instruction
quote: "The ‘alloca’ instruction allocates memory on the stack frame of the currently executing function, to be automatically released when this function returns to its caller."
lean: MojoProof.LLVM.Parser.inst, MojoProof.LLVM.Inst, MojoProof.Sem.exec, MojoProof.Sym.exec_alloca
corpus: tests/corpus/gemv/gemv_f32_gemv_kernel_float32_float32_float32_False_b79a852b.nvptx.ll, tests/corpus/gemv_dev2026112705/gemv_f32_gemv_kernel_float32_float32_float32_False_b79a852b.nvptx.ll, tests/corpus/index_fp8_dev2026112705/test_index_fp8_fp8_index_reduce_logits_2596b737.nvptx.ll, tests/corpus/layernorm/ln_rowwise_block_t0_r1_ax0_w1_bs1024_c4d21970.nvptx.ll, tests/corpus/layernorm/ln_rowwise_block_t0_r1_ax0_w1_bs128_847b1b53.nvptx.ll
files: 71
tests: MojoProofTest.Rule, MojoProofTest.Corpus, MojoProofTest.Modelled
upstream:
level: L1
---
# The `alloca` instruction

## Rule

LangRef's section on `alloca` (the quote is the first sentence of its overview). The importer reads `alloca` as `Inst.alloca` (`Parser.inst`); the semantics gives it a meaning in `MojoProof.Sem.exec`. MojoProofTest/Modelled.lean runs a kernel of it (its row `alloca`), and the run returns. The block checker (MojoProof/Sym/Rules.lean): `Sym.exec_alloca` (with SState.alloca on: the new block's pointer (SNode.fresh) and its effect (SEff.alloca), at a number no block has); refused (without SState.alloca): SState.stmt takes alloca only with SState.alloca on, which SState.start leaves off.

## Corpus

71 of the 128 corpus files use it (12245 uses); `corpus` lists the first 5 in path order.

## Out of scope

Forms of the instruction the corpus does not use are read by the same parser case, but no corpus file exercises them. That the semantics gives `alloca` the meaning LLVM gives it rests on reading LangRef (docs/TRUST.md T7), not on a check against LLVM.

## Open

L2 needs a recorded GPU run of a test of the construct; there is none.
