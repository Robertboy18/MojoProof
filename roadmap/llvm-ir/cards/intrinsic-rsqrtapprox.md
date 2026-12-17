---
id: intrinsic-rsqrtapprox
title: The intrinsic family `Intrinsic.rsqrtApprox`
kind: construct
ref: PTX ISA 9.5 #floating-point-instructions-rsqrt
quote: "Take the reciprocal of the square root of a value."
lean: MojoProof.LLVM.Intrinsic.ofDecl, MojoProof.LLVM.Intrinsic, MojoProof.Sem.intrinsic, MojoProof.Sem.rsqrt, MojoProof.Sem.rsqrtOk, MojoProof.Sym.exec_chOnly
corpus: tests/corpus/layernorm/ln_rowwise_block_t0_r1_ax0_w1_bs1024_c4d21970.nvptx.ll, tests/corpus/layernorm/ln_rowwise_block_t0_r1_ax0_w1_bs128_847b1b53.nvptx.ll, tests/corpus/layernorm/ln_rowwise_block_t0_r1_ax0_w1_bs256_762bdc07.nvptx.ll, tests/corpus/layernorm/ln_rowwise_block_t0_r1_ax0_w1_bs64_f6f88241.nvptx.ll, tests/corpus/layernorm/ln_rowwise_block_t0_r1_ax0_w4_bs1024_43a5be9b.nvptx.ll
files: 36
tests: MojoProofTest.Rule, MojoProofTest.Corpus, MojoProofTest.Modelled
upstream:
level: L1
---
# The intrinsic family `Intrinsic.rsqrtApprox`

## Rule

PTX ISA's section on the instruction NVPTX lowers it to (the quote is the section's first sentence). The importer accepts a declaration of this family only if `Intrinsic.ofDecl` recognizes its name and signature (`Intrinsic.name`, `Intrinsic.sig`). The semantics gives a call its meaning in `MojoProof.Sem.intrinsic`. MojoProofTest/Modelled.lean runs a kernel of a call (its row `Intrinsic.rsqrtApprox`), and the run returns. The block checker (MojoProof/Sym/Rules.lean): `Sym.exec_chOnly` (an intrinsic whose value its arguments and its step's oracle numbers alone give (Intrinsic.chooses): no fast-math flags or call-site attributes, each argument an operand or a closed constant (SNode.callAt, at its statement's oracle numbers)); refused (with fast-math flags, call-site attributes, or an argument neither an operand nor a closed constant): SState.argsOps gives none.

## Corpus

36 of the 128 corpus files use it (84 uses); `corpus` lists the first 5 in path order. The members called: `llvm.nvvm.rsqrt.approx.ftz.f`.

## Out of scope

Members of the family the corpus does not call. The NVPTX backend's documentation of the NVVM intrinsics is not quoted (no local copy); that the intrinsic is the PTX instruction cited rests on reading the PTX ISA (docs/TRUST.md T7, T10).
