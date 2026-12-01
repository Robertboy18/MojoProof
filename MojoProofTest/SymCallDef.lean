import MojoProof.Sym.Term

/-!
# Calls of defined functions in the block checker: the first step

docs/proofs/safe.md, "Calls of defined functions (plan)", gives a called function's formal
parameters and its result fresh nodes `SNode.arg x` (MojoProof/Sym/Term.lean), each at its
operand `x`: an argument's operand in the caller, or the `ret` operand in the callee. Here:
`SNode.arg x`'s value is operand `x`'s under every valuation and node values, and it has no
`fmul contract` operands (`SNode.factors`), as `exec` gives a callee's formal and the caller's
result register none. No summary the block checker makes has such a node yet: it refuses a call
of a function with blocks.
-/

namespace MojoProofTest.SymCallDef

open MojoProof MojoProof.LLVM MojoProof.Sem MojoProof.Sym

-- `SNode.arg x` evaluates as `x` and has no `fmul contract` operands
example (V : Valuation) (vs : List (Except Fault Val)) (x : SVal) :
    (SNode.arg x).eval V vs = x.eval V vs ∧ (SNode.arg x).factors = none :=
  ⟨rfl, rfl⟩

end MojoProofTest.SymCallDef
