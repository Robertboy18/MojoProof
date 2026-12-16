---
id: atomics
title: atomics, atomicrmw with a commutative operation and an unused result
kind: construct
ref: LLVM LangRef 24.0.0git #atomicrmw-instruction
quote: ""
lean: MojoProof.LLVM.RmwOp, MojoProof.LLVM.Stmt.checkAtomic, MojoProof.Sem.rmw, MojoProof.Sem.rmw_comm, MojoProof.Sem.exec_atomic, MojoProof.Sem.step_atomic, MojoProof.Sem.Grid.advance_atomic_comm
corpus: none
tests: MojoProofTest.Atomics, MojoProofTest.Confluence.atomic_comm, MojoProofTest.Confluence.atomic_diamond
upstream:
depends: launch
level: L1
---

# Atomics

**The rule.** `atomicrmw op ptr, v seq_cst` reads the value at `ptr`, writes `op` of it and
`v`, and returns the old value, as one indivisible step.

**In Lean.** The semantics admits `atomicrmw` only `seq_cst` at system scope, with an operation
that commutes and associates and with the result unused (`Stmt.checkAtomic`); then two atomic
updates commute (`MojoProof.Sem.rmw_comm`, `Grid.advance_atomic_comm`). The importer reads `load
atomic` and `store atomic` and writes each as the plain load or store of the same operands,
dropping its ordering and scope (`Module.expandAtomic`, MojoProof/LLVM/ExpandAtomic.lean;
docs/TRUST.md, T33); it refuses one at an address space other than 0, 1 and 3, of a type LangRef
does not allow, `volatile`, or with a metadata attachment (`Inst.atomicBad`,
`Module.expandAtomic`), and an ordering LangRef forbids on a load or a store
(`Ordering.accessBad`). A `fence` is read and does nothing (MojoProof/Sem/Thread.lean), adding
no happens-before edge; `cmpxchg` is not in the subset.

**Open.** L2: no recorded GPU run. L3: no proved kernel has an atomic (the reduction does).
Ref: quote to be added.
