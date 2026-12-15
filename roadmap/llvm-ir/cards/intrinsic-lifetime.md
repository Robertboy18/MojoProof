---
id: intrinsic-lifetime
title: The intrinsic family `Intrinsic.lifetime`
kind: construct
ref: LLVM LangRef 24.0.0git #llvm-lifetime-start-intrinsic
quote: "The ‘llvm.lifetime.start’ intrinsic specifies the start of a memory object’s lifetime."
lean: MojoProof.LLVM.Intrinsic.ofDecl, MojoProof.LLVM.Intrinsic, MojoProof.Sem.intrinsic, MojoProof.Sem.lifetimeStarted, MojoProof.Sym.exec_lifetime
corpus: tests/corpus/gemv/gemv_f32_gemv_kernel_float32_float32_float32_False_b79a852b.nvptx.ll, tests/corpus/gemv_dev2026112705/gemv_f32_gemv_kernel_float32_float32_float32_False_b79a852b.nvptx.ll, tests/corpus/index_fp8_dev2026112705/test_index_fp8_fp8_index_reduce_logits_2596b737.nvptx.ll, tests/corpus/layernorm/ln_rowwise_block_t0_r1_ax0_w1_bs1024_c4d21970.nvptx.ll, tests/corpus/layernorm/ln_rowwise_block_t0_r1_ax0_w1_bs128_847b1b53.nvptx.ll
files: 71
tests: MojoProofTest.Rule, MojoProofTest.Corpus, MojoProofTest.Modelled
upstream:
level: L1
---
# The intrinsic family `Intrinsic.lifetime`

## Rule

LangRef's section on the intrinsic (the quote is the section's first sentence). The importer accepts a declaration of this family only if `Intrinsic.ofDecl` recognizes its name and signature (`Intrinsic.name`, `Intrinsic.sig`). The family is `llvm.lifetime.start` and `llvm.lifetime.end`; the ref is the section on `llvm.lifetime.start`. The semantics gives a call its meaning in `MojoProof.Sem.intrinsic`. MojoProofTest/Modelled.lean runs a kernel of a call (its row `Intrinsic.lifetime`), and the run returns. The block checker (MojoProof/Sym/Rules.lean): `Sym.exec_lifetime` (a lifetime marker, with SState.alloca on: one argument, no flags or call-site attributes (SState.lifeAt), the effect SEff.live; on poison, with SState.alloca on or off: no node and no effect (SState.lifeNoop)); refused (without SState.alloca on an operand other than poison, or another argument, declaration or flags): SState.stmt takes a lifetime marker on an operand other than poison only with SState.alloca on, which SState.start leaves off.

## Corpus

71 of the 128 corpus files use it (36596 uses); `corpus` lists the first 5 in path order. The members called: `llvm.lifetime.end.p0`, `llvm.lifetime.start.p0`.

## Out of scope

Members of the family the corpus does not call. That the semantics gives the family the meaning LLVM gives it rests on reading LangRef (docs/TRUST.md T7).

## Open

L2 needs a recorded GPU run of a test of the construct; there is none.
