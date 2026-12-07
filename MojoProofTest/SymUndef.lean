import MojoProofTest.SymLifetime

/-!
# `undef` and `poison` operands in the block checker

The block checker's operands (`SState.op`, MojoProof/Sym/Checker.lean) are registers, integer
constants, `null` and float constants: an `undef` or `poison` operand has no entry, so a
statement that reads one stops the fragment, and `summarize` gives no summary of its block. The
kernels are LLVM text (`opText`: `@k(i1 %c, i32 %x)`, one statement, `ret void`), which the
importer accepts (`MojoProofTest.SymLifetime.prog`); the summary is of the entry block from its
first statement (`summ0`). Tests, all by evaluation:

* `select i1 %c, i32 %x, i32 undef`, the same with `poison`, and `select i1 undef, ...` (LangRef,
  "'select' Instruction"): no summary.
* `xor i32 %x, poison` and `xor i32 %x, undef` (LangRef, "Poison Values": "Most instructions
  return 'poison' when one of their arguments is 'poison'"): no summary.
* Their neighbours, `select i1 %c, i32 %x, i32 0` and `xor i32 %x, 1`: a summary, whose last node
  is the statement's.

So the checker gives no summary of such a block, and no theorem rests on one: the stop is a
refusal, which claims nothing of the kernel. Each test is of one program.
-/

namespace MojoProofTest.SymUndef

open MojoProof MojoProof.LLVM MojoProof.Sym MojoProofTest.SymLifetime

/-- The kernel `@k(i1 %c, i32 %x)` whose one block is statement `st`, then `ret void`. -/
def opText (st : String) : String :=
  "define ptx_kernel void @k(i1 %c, i32 %x) {\n  " ++ st ++ "\n  ret void\n}\n"

/-- The block checker's summary of `@k`'s entry block from its first statement (`summarize`). -/
def summ0 (s : String) : Option Summary := do
  let (P, K) ← kern s
  let b ← K.blocks[0]?
  summarize P K b.label 0

/-- The statements that read an `undef` or `poison` operand. -/
def stops : List String :=
  ["%r = select i1 %c, i32 %x, i32 undef", "%r = select i1 %c, i32 %x, i32 poison",
    "%r = select i1 undef, i32 %x, i32 0", "%r = xor i32 %x, poison", "%r = xor i32 %x, undef"]

/-- Their neighbours, whose operands are registers and integer constants. -/
def neighbours : List String :=
  ["%r = select i1 %c, i32 %x, i32 0", "%r = xor i32 %x, 1"]

-- the importer accepts every text
#guard (stops ++ neighbours).all fun s => (prog (opText s)) matches .ok _

-- an `undef` or `poison` operand stops the fragment: no summary
#guard stops.all fun s => (summ0 (opText s)).isNone

-- the neighbours: a summary, its last node the `select`'s and the `xor`'s
#guard neighbours.map (fun s => (summ0 (opText s)).bind (·.nodes.getLast?)) matches
  [some (.select (.int 32) _ _ _), some (.bin .xor _ _ _ _)]

end MojoProofTest.SymUndef
