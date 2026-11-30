---
id: intrinsic-minmax
title: The intrinsic family `Intrinsic.minmax`
kind: construct
ref: LLVM LangRef 24.0.0git #llvm-smax-intrinsic
quote: "Return the larger of %a and %b comparing the values as signed integers."
lean: MojoProof.LLVM.Intrinsic.ofDecl, MojoProof.LLVM.Intrinsic, MojoProof.Sem.intrinsic, MojoProof.Sem.intMinMax, MojoProof.Sym.exec_minmax, MojoProof.Sym.exec_argsOnly
corpus: tests/corpus/gemv/gemv_f32_gemv_kernel_float32_float32_float32_False_b79a852b.nvptx.ll, tests/corpus/gemv/gemv_f32_gevm_kernel_float32_float32_float32_1024_1308aaae.nvptx.ll, tests/corpus/gemv_dev2026112705/gemv_f32_gemv_kernel_float32_float32_float32_False_b79a852b.nvptx.ll, tests/corpus/gemv_dev2026112705/gemv_f32_gevm_kernel_float32_float32_float32_1024_1308aaae.nvptx.ll, tests/corpus/gevm_t512/gevm_f32_t512_gevm_kernel_float32_float32_float32_512_7a789db0.nvptx.ll
tests: MojoProofTest.Rule, MojoProofTest.Corpus, MojoProofTest.Modelled
upstream:
level: L2
evidence: L2: tests/gpu/naive/record.txt
---
# The intrinsic family `Intrinsic.minmax`

## Rule

LangRef's section on the intrinsic (the quote is the section's first sentence). The importer accepts a declaration of this family only if `Intrinsic.ofDecl` recognizes its name and signature (`Intrinsic.name`, `Intrinsic.sig`). The family is `llvm.smax`, `llvm.smin`, `llvm.umax` and `llvm.umin`; the ref is the section on `llvm.smax`. The semantics gives a call its meaning in `MojoProof.Sem.intrinsic`. MojoProofTest/Modelled.lean runs a kernel of a call (its row `Intrinsic.minmax`), and the run returns. The block checker (MojoProof/Sym/Rules.lean): `Sym.exec_minmax` (a scalar integer maximum or minimum: two operands, no flags or attributes); `Sym.exec_argsOnly` (an intrinsic whose value its arguments alone give: no fast-math flags or call-site attributes, each argument an operand or a closed constant (SNode.callAt)); refused (with fast-math flags, call-site attributes, or an argument neither an operand nor a closed constant): SState.argsOps gives none.

## Corpus

90 of the 127 corpus files use it (476 uses); `corpus` lists the first 5 in path order. The members called: `llvm.smax.i64`, `llvm.smin.i64`.

## GPU runs

A conformance test, not a proof. The records of GPU runs of corpus kernels whose IR uses it: tests/gpu/naive/record.txt. In each, the grid evaluator ran the imported corpus program on the inputs of the GPU run, and its output buffer agreed with the GPU's, bit for bit over the whole buffer, on every launch the record lists. That covers the forms of the construct those kernels use, on those inputs and launches, and nothing else.

## Out of scope

Members of the family the corpus does not call. That the semantics gives the family the meaning LLVM gives it rests on reading LangRef (docs/TRUST.md T7).

## Open

L3 needs a kernel card (roadmap/kernels/) with L2 evidence witnessed with the address check, a proved kernel, with a theorem about a program whose IR uses the construct; there is none.
