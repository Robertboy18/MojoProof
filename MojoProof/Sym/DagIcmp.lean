import MojoProof.Sem.Eval

/-!
# DagIcmp: `icmp` of two words of its width

`icmp_bits`: `icmpV` at the integer type of `w` bits, of two `w`-bit words, is the boolean of
the predicate on them, for every width, predicate, layout and memory. The block graph's guards
(`icmpV_slt_lt`, MojoProof/Sym/DagRun.lean) and the views' words
(MojoProofTest/Core/ViewWords.lean) use it. It has its own module, which imports only the
semantics' evaluation (`MojoProof.Sem.icmpV`), so a module that uses it does not import the block
graph's modules and is not rebuilt when they change.
-/

namespace MojoProof.Sym

open MojoProof.LLVM MojoProof.Sem

/-- **`icmp` of two words of its width is the predicate on them**, for every width `w`,
predicate `p`, layout, memory and words `a`, `b`: `icmpV` at the integer type of `w` bits is the
boolean `p.holds a b`. -/
theorem icmp_bits {w : Nat} (l : Layout) (m : Mem) (p : ICmp) (a b : BitVec w) :
    icmpV l m p (.int w) (.bits w a) (.bits w b) = .ok (.ofBool (p.holds a b)) := by
  show (if h : w = w then pure (Val.ofBool (p.holds a (b.cast h))) else _ : Except Fault Val) = _
  rw [dite_eq_left rfl, BitVec.cast_eq]
  rfl

end MojoProof.Sym
