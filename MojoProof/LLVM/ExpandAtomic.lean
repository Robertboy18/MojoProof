import MojoProof.LLVM.Target

/-!
# Expand: atomic loads and stores as plain accesses

LangRef reads `load atomic` and `store atomic` as a load and a store with "an extra ordering and
optional syncscope("<target-scope>") argument" ("'load' Instruction" and "'store' Instruction",
Arguments). The importer writes each as the plain `load` or `store` of the same type, operands,
`volatile` flag and alignment (`Module.expandAtomic`), so the semantics runs it as the access it
already reads; the ordering and the scope are dropped. What that reading gives, and its limits:

* **Each access is indivisible.** A plain access is one step of its thread over one memory: it
  reads or writes all its bytes at once, as LangRef's "Accesses which return a defined value
  cannot tear" asks of an atomic one, and its alignment is checked as a plain access's is ("The
  constant align argument specifies the alignment of the operation ... Overestimating the
  alignment results in undefined behavior").
* **No ordering adds an edge.** An ordering or a scope makes an atomic access synchronize with
  others (LangRef, "Atomic Memory Ordering Constraints"; PTX ISA 9.5, section 8, the memory
  consistency model with its scopes). The semantics adds no edge for one: the happens-before of
  `Grid.RaceFree` (MojoProof/Sem/Spec.lean) is program order and the barriers of one block of
  threads, so two accesses of different threads to overlapping bytes that conflict
  (`Access.conflict`: at least one a write, and not two `atomicrmw`s of one commuting operation on
  the same bytes) and that no barrier orders are a race there, at every ordering and every scope.
  That is stricter than LLVM, for which two atomic accesses to the exact same bytes at scopes that
  meet the target's requirements form no data race (LangRef, "Memory Model for Concurrent
  Operations"). The theorems use it this way: `Grid.start_sound` (MojoProof/Sem/Determinism.lean)
  assumes one run of finitely many steps from the start's grid, for one start (its arguments,
  address choice and oracle) on a caller's memory whose pointer bytes are known, that ends with
  every thread returned, is not bad (no fault, no racy trace, no broken promise of
  `!invariant.load`) and observes `y` with `R y`, through an observation `obs` that reads only the
  memory's blocks; it concludes `Grid.Sound`: no reachable grid faults, has a racy trace or
  breaks that promise, every reachable grid with a thread not returned has a step, every run is
  finite, and every reachable grid in which every thread has returned has the observation `y`
  (agreement of `obs` on the blocks, not equality of the whole memory with its trace). Two
  unordered atomic stores of different values to one byte make every such run racy, so no
  witness run exists for them. A kernel whose threads communicate through atomics (a flag one
  thread releases and another acquires, a counter whose old value is read) has a race in this
  sense, and no theorem with such a witness applies to it.
* **On a run without such a race the plain access reads what LangRef lets the atomic one read.**
  A plain and an atomic load or store of the same operands are one step of the semantics here (the
  expansion makes them the same instruction), so the semantics cannot tell them apart; what is
  trusted is that LLVM's atomic access on such a run reads a value LangRef's rule allows that
  agrees with the interleaving's. LangRef's rule for a read Rbyte: "Rbyte may see any write to the
  same byte, except: If write1 happens before write2, and write2 happens before Rbyte, then Rbyte
  does not see write1. If Rbyte happens before write3, then Rbyte does not see write3", and "If
  there is no write to the same byte that happens before Rbyte, Rbyte returns undef" (both
  "Memory Model for Concurrent Operations"). Three cases, on a run with no racy trace:
  - no write of the run to the byte precedes the read in the interleaving: every later write to
    it conflicts with the read, so program order or a barrier of their block orders it after the
    read (two threads of different blocks never touch it both, one writing), and the read sees none
    of them. It reads the byte the block held before the run: the caller's (written before the
    launch) in an argument's buffer, and `MemByte.undef` in a block the run made live (its bytes
    as it is made live, `Sem.Mem.setLive`), of which a load of a scalar gives `undef`
    (`Sem.Layout.scalarOf`), LangRef's `undef` when no write precedes;
  - the writes to the byte that precede the read are plain or atomic stores, or `atomicrmw`s
    whose updates conflict: each two of them conflict, so program order or a barrier orders them,
    and each conflicts with the read, so each is ordered before it; the last one is the only write
    the rule above leaves, the one the interleaving reads;
  - the last writes before the read, after every other write, are `atomicrmw`s of one commuting
    operation on the same bytes, which `Access.conflict` exempts from one another: these need not
    be ordered with each other, so the happens-before exclusions leave all of them and select no
    unique write. Each is ordered after the other writes and before the read (each conflicts with
    those), and every order of them gives the same bytes because the operations commute
    (`MojoProof.Sem.rmw_comm`): the read gets that value in every interleaving, which is the value
    the location holds after all of them in any order LLVM gives them.
  The scope changes nothing here: the pairs the semantics orders are in program order or across a
  barrier of their block, and PTX makes a data race only of "Two conflicting memory operations
  ... not related in causality order and ... not morally strong" (PTX ISA 9.5, section 8.7.1),
  whatever their scopes.

So the semantics gives atomic loads and stores no ordering guarantee beyond the interleaving of
steps, and the proofs never rely on one. That the plain access is the atomic one's meaning on
runs with no race in the sense above is trusted (docs/TRUST.md, T33).

What is admitted: every ordering LangRef allows on each (`unordered`, `monotonic`, `acquire`,
`seq_cst` on a load; `unordered`, `monotonic`, `release`, `seq_cst` on a store), every scope
(`syncscope`, none for the system scope; the reading above uses no scope, and LangRef leaves the
scope strings to the target), every alignment the parser reads (a power of two; the plain access
checks it at run time as it checks its own), and the address spaces 0 (generic), 1 (global) and 3
(shared) only, where PTX gives the scoped accesses: "`.relaxed` and `.acquire`: May be used with
`.global`, `.shared` spaces, or with generic addressing where the address points to `.global` or
`.shared` space" (PTX ISA 9.5, section 9.7.10.8, `ld`, Description), and the same of
`.relaxed` and `.release` for `st` (section 9.7.10.11). An atomic access at any other space (5,
local; 4, const; 101, param) is refused (`Inst.atomicBad`). A generic pointer that points into
local, const or param memory is not told apart: the semantics has no state spaces behind the
generic one, so such an access runs as the plain access of its block, and that PTX would not
allow it is trusted (docs/TRUST.md, T33).

Refused, with the reason: an atomic access of a type LangRef does not allow ("The type of the
pointee must be an integer, pointer, floating-point, or vector type whose bit width is a power of
two greater than or equal to eight", `Inst.atomicBad`) or at an address space other than 0, 1 and
3 (`Inst.atomicBad`, above), and one with metadata attachments (this library's restriction:
LangRef's "'llvm.access.group' Metadata" may be attached to any instruction that may access
memory, and the semantics reads no attachment of an atomic access). An address that is no
pointer and an ordering LangRef does not allow on a load (release, acq_rel) or a store (acquire,
acq_rel) are refused before the expansion, on the source module, by the parser and by
`Inst.staticBad` (`Inst.operandBad`, `Ordering.accessBad`; `Module.sourceBad`), so the expansion
drops only an ordering that LangRef allows. The parser refuses a missing alignment, and
`elementwise`, which this library does not read (LangRef, "Elementwise Atomic Operations": each
lane a scalar atomic access, unordered with the others). A
`volatile` atomic access is refused here (LangRef, "Volatile Memory Accesses": "A volatile load or
store may have additional target-specific semantics ... any volatile operation can read and/or
modify state which is not accessible via a regular load or store in this module"): the
semantics reads only a non-atomic `volatile` load or store, as the plain access (TRUST T57,
`Stmt.checkMd`), and refuses a `volatile` `atomicrmw`. `atomicrmw` is not rewritten here (the
semantics reads it itself, `seq_cst` at system scope only). This module is executable code with
no theorems.
-/

namespace MojoProof.LLVM

/-- Why the atomic load or store `i` is not of a type LangRef allows, or not at an address space
whose plain access is the atomic one's meaning, or `none`. The type (LangRef, "'load'
Instruction" and "'store' Instruction", Arguments: "The type of the pointee must be an integer,
pointer, floating-point, or vector type whose bit width is a power of two greater than or equal to
eight"): the class is read from the type, the width by `Ty.rmwWide pw`, LangRef's condition on
`atomicrmw` too, with pointers of space `a` being `pw a` bits. The space: an address of a pointer
type of a space other than 0 (generic), 1 (global) and 3 (shared), where PTX ISA 9.5 (section
9.7.10.8, `ld`, and 9.7.10.11, `st`, Description) admits the scoped relaxed, acquire and release
accesses on `.global`, `.shared` and generic addresses only (the module docstring); an address of
no pointer type is `Inst.operandBad`'s. Every other instruction gives `none`. -/
def Inst.atomicBad (pw : Nat → Nat) : Inst → Option String
  | .loadAtomic _ t (.mk p _) _ _ _ => why "load atomic" t p
  | .storeAtomic _ (.mk t _) (.mk p _) _ _ _ => why "store atomic" t p
  | _ => none
where
  /-- The reason for an access `what` of type `t` at an address of type `p`, or `none`. -/
  why (what : String) (t p : Ty) : Option String :=
    if !((t matches .int _ | .fp _ | .ptr _ | .vec _ (.int _) | .vec _ (.fp _) | .vec _ (.ptr _)) &&
        t.rmwWide pw) then
      some s!"unsupported: {what} of a type that is no integer, pointer, floating-point or \
        vector type whose bit width is a power of two of at least 8, where LangRef (\"'load' \
        Instruction\", \"'store' Instruction\") requires one"
    else match p with
      | .ptr a => if a == 0 || a == 1 || a == 3 then none
        else some s!"unsupported: {what} at address space {a}, where PTX ISA 9.5 (\"ld\" and \
          \"st\", Description) admits the scoped relaxed, acquire and release accesses only \
          \"with .global, .shared spaces, or with generic addressing\" (address spaces 1, 3 \
          and 0)"
      | _ => none

/-- Statement `st` with its atomic load or store written as the plain access of the same type,
operands, `volatile` flag and alignment, or `st` itself for any other instruction. -/
def Stmt.plainAtomic (st : Stmt) : Stmt :=
  match st.inst with
  | .loadAtomic v t p _ _ al => { st with inst := .load v t p (some al) }
  | .storeAtomic v x p _ _ al => { st with inst := .store v x p (some al) }
  | _ => st

/-- Module `m` with every atomic load and store written as its plain access (`Stmt.plainAtomic`, the
module docstring), after checking each one's type at the pointer sizes of the layout `m` is read at
(`Inst.atomicBad`, `Module.layoutText`, `Sem.Layout.parse`) and its address space
(`Inst.atomicBad`: 0, 1 or 3), that it is not `volatile` and that it
carries no metadata attachment; `m` itself when it has none. An error names the first access
refused. -/
def Module.expandAtomic (m : Module) : Except String Module := do
  let atomic (st : Stmt) : Bool := st.inst matches .loadAtomic .. | .storeAtomic ..
  unless m.funcs.any (·.blocks.any (·.stmts.any atomic)) do return m
  let l ← Sem.Layout.parse m.layoutText
  for f in m.funcs do
    for b in f.blocks do
      for st in b.stmts do
        if let some e := st.inst.atomicBad fun a => (l.ptr a).1 then throw s!"{e} in @{f.name}"
        if st.inst matches .loadAtomic true .. | .storeAtomic true .. then
          throw s!"unsupported: a volatile atomic load or store in @{f.name}, where LangRef \
            (\"Volatile Memory Accesses\") says a volatile access \"can read and/or modify state \
            which is not accessible via a regular load or store in this module\""
        if atomic st && !st.md.isEmpty then
          throw s!"unsupported: metadata attachments on an atomic load or store in @{f.name}, \
            where LangRef lists only !invariant.group for them"
  return { m with funcs := m.funcs.map fun f =>
    { f with blocks := f.blocks.map fun b => { b with stmts := b.stmts.map Stmt.plainAtomic } } }

end MojoProof.LLVM
