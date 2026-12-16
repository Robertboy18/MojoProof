---
id: asm-redux
title: Inline asm `ReduxAsm` (34 forms of `redux.sync.add.u32`, `redux.sync.add.s32`, `redux.sync.and.b32`, `redux.sync.or.b32`, `redux.sync.xor.b32`, `redux.sync.min.u32`, `redux.sync.max.u32`, `redux.sync.min.s32`, `redux.sync.max.s32`, `redux.sync.min.f32`, `redux.sync.min.NaN.f32`, `redux.sync.min.abs.f32`, `redux.sync.min.abs.NaN.f32`, `redux.sync.max.f32`, `redux.sync.max.NaN.f32`, `redux.sync.max.abs.f32` and `redux.sync.max.abs.NaN.f32`)
kind: construct
ref: PTX ISA 9.5 #parallel-synchronization-and-communication-instructions-redux-sync
quote: "Perform reduction operation on the data from each predicated active thread in the thread group."
lean: not stated yet
corpus: none
tests: MojoProofTest.AsmForms, MojoProofTest.Asm, MojoProofTest.Corpus
upstream:
level: L0
---
# Inline asm `ReduxAsm` (34 forms of `redux.sync.add.u32`, `redux.sync.add.s32`, `redux.sync.and.b32`, `redux.sync.or.b32`, `redux.sync.xor.b32`, `redux.sync.min.u32`, `redux.sync.max.u32`, `redux.sync.min.s32`, `redux.sync.max.s32`, `redux.sync.min.f32`, `redux.sync.min.NaN.f32`, `redux.sync.min.abs.f32`, `redux.sync.min.abs.NaN.f32`, `redux.sync.max.f32`, `redux.sync.max.NaN.f32`, `redux.sync.max.abs.f32` and `redux.sync.max.abs.NaN.f32`)

## Rule

The importer accepts a call of each of the 34 forms of `ReduxAsm.all` (`ReduxAsm.ofText?`: the template and constraints exactly; MojoProofTest/AsmForms.lean lists them, with their result types `float`, `i32`). The importer reads each call before the semantics as a call of the NVVM intrinsic `llvm.nvvm.redux.sync.<op>` of the same operation (`Module.expandRedux`, the `redux` family of `Intrinsic`; docs/TRUST.md T28). The card is L0 all the same: MojoProofTest/Modelled.lean runs no kernel of the call itself. The declarations: `MojoProof.LLVM.ReduxAsm`, `MojoProof.LLVM.ReduxAsm.ofText?`, `MojoProof.LLVM.Module.expandRedux`, `MojoProof.LLVM.Module.expandAsm`. The quote is the first sentence of PTX ISA's section on `redux.sync`, the instruction the string holds.

## Corpus

No corpus file uses it.

## Out of scope

What the call means beyond what the importer writes for it: that reading rests on the trusted item named above.

## Open

L1 needs a row of MojoProofTest/Modelled.lean whose kernel calls a form of the family and whose run returns.
