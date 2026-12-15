---
id: intrinsic-trap
title: The intrinsic family `Intrinsic.trap`
kind: construct
ref: LLVM LangRef 24.0.0git #llvm-trap-intrinsic
quote: "The ‘llvm.trap’ intrinsic."
lean: MojoProof.LLVM.Intrinsic.ofDecl, MojoProof.LLVM.Intrinsic, MojoProof.Sem.intrinsic, MojoProof.Sym.exec_argsOnly
corpus: tests/corpus/index_fp8_dev2026112705/test_index_fp8_fp8_index_reduce_logits_2596b737.nvptx.ll
tests: MojoProofTest.Rule, MojoProofTest.Corpus, MojoProofTest.Modelled
upstream:
level: L1
---
# The intrinsic family `Intrinsic.trap`

## Rule

LangRef's section on the intrinsic (the quote is the section's first sentence). The importer accepts a declaration of this family only if `Intrinsic.ofDecl` recognizes its name and signature (`Intrinsic.name`, `Intrinsic.sig`). The semantics gives a call its meaning in `MojoProof.Sem.intrinsic`: the run stops with an abort, as LangRef's semantics has it ("lowered to the target-dependent trap instruction", or "a call of the abort() function"). MojoProofTest/Modelled.lean runs a kernel of a call (its row `Intrinsic.trap`), and the run stops with `aborts: llvm.trap: the program aborts`. The block checker (MojoProof/Sym/Rules.lean): `Sym.exec_argsOnly` (llvm.trap, whose node (SNode.callAt) is the abort: its obligation holds at no valuation, so no walk through it passes the admission); refused (with fast-math flags, call-site attributes, or an argument neither an operand nor a closed constant): SState.argsOps gives none.

## Corpus

1 of the 128 corpus files use it (1 uses). The members called: `llvm.trap`.

## Out of scope

Members of the family the corpus does not call. That the semantics gives the family the meaning LLVM gives it rests on reading LangRef (docs/TRUST.md T7).

## Open

L2 needs a recorded GPU run of a test of the construct; there is none.
