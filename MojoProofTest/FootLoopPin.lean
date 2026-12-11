import MojoProof.Kernels.FootLoopPin
import MojoProofTest.FootLoopAcc

/-!
# Tests of a counted loop's pins from the path into the loop

MojoProof/Kernels/FootLoopPin.lean, on `MojoProofTest.FootLoopAcc`'s fixture (the written
round's block of the contract-off naive matrix product's file, at `strVc` and `cellArgs`):

* `Kernel.pinsKept` on the written round: no `phi` of the file's kernel and no block of the
  round sets register 26, and a `phi` sets the counter's register 50, which the check refuses;
* `Kernel.pins_loop` on a path into the loop of two blocks whose last leaves the constant 1000
  in register 26 and exits with `phi`s to the header 47: `Kernel.idxUb` reads register 26's
  operand as the exact bound 1000 at 32 bits, every premise is proved, and the conclusion gives
  layer 3's `hpin` and `hpw` for that pin at every head of the loop, at either flag. The path's
  blocks are fixtures (its first returns) and the round is not traversed: the file's own path,
  round and back edge are MojoProofTest/FootLoopJoin.lean's.
-/

open MojoProof MojoProof.LLVM MojoProof.Sem MojoProof.Sym

namespace MojoProofTest.FootLoopPin

open MojoProofTest.FootLoop MojoProofTest.FootLoopAcc

/-- The first block of the path into the loop: no node, no register, exit `ret`. -/
def entS : Summary := { (default : Summary) with exit := .ret }

/-- The last block of the path into the loop: it sets register 26 to the 32-bit constant 1000
and exits with `phi`s to block 47, the loop's header. -/
def preS : Summary := { phiS (.int 1 1) 47 47 with regs := [(26, .int 32 1000)] }

/-- The pin `Kernel.idxUb` reads for register 26 on that path: the exact bound 1000 at 32 bits,
with no obligation. -/
def pinE : Kernel.IdxBnd := ⟨.const 1000, 32, true, []⟩

-- The round keeps the pin's register, and not the counter's, which a `phi` of the kernel sets.
#guard Kernel.pinsKept offFn (strS .mul (.int 32 3)) [] [(26, pinE)] &&
  !Kernel.pinsKept offFn (strS .mul (.int 32 3)) [] [(50, pinE)]

/-- **`Kernel.pins_loop` at one valuation**: from `strVc` along the path of `entS`'s block and
then `preS`'s into the loop, and the written round's block as the loop's rounds, at either flag
and after every number `n` of rounds, register 26's pin `pinE` holds of its value under its
obligations and its value is a 32-bit word (layer 3's `hpin` and `hpw`). A test of the
general theorem at one valuation, not a kernel theorem and not a back edge: `entS` returns, and
the round is not shown to be taken. -/
theorem pins_heads (c : Bool) (n : Nat) :
    (∀ r B, [(26, pinE)].lookup r = some B → ∀ u,
      ((Valuation.roundWith c 47 (strS .mul (.int 32 3)) [])^[n]
        ((strVc.lastWith false 1 entS [(46, [], preS)]).1.intoWith c 46 preS)).regs r =
          some u → B.Ok cellArgs → B.Holds cellArgs u) ∧
    (∀ r B, [(26, pinE)].lookup r = some B → ∀ u,
      ((Valuation.roundWith c 47 (strS .mul (.int 32 3)) [])^[n]
        ((strVc.lastWith false 1 entS [(46, [], preS)]).1.intoWith c 46 preS)).regs r =
          some u → ∃ b : BitVec B.width, u = .bits B.width b) := by
  have hl : ∀ r B, [(26, pinE)].lookup r = some B → r = 26 ∧ B = pinE := by
    intro r B h
    by_cases e : r = 26
    · subst e
      simp only [List.lookup, beq_self_eq_true, Option.some.injEq] at h
      exact ⟨rfl, h.symm⟩
    · have hb : (r == 26) = false := by simpa using e
      simp only [List.lookup, hb] at h
      cases h
  exact Kernel.pins_loop (P := offP) (fn := offFn) (fuel := 40) (gs := []) (d := 64)
    (ds := []) (ps := []) c
    (by
      intro b hb x d e
      simp only [List.mem_singleton] at hb
      subst hb
      intro h
      cases h)
    rfl rfl strVc_reg (by simp)
    (by
      intro r B h
      obtain ⟨rfl, rfl⟩ := hl r B h
      decide +kernel)
    (by
      intro r B h
      obtain ⟨rfl, rfl⟩ := hl r B h
      exact ⟨BitVec.ofInt 32 1000, rfl⟩)
    (by decide +kernel) n

/-- info: 'MojoProofTest.FootLoopPin.pins_heads' depends on axioms: [propext, Classical.choice,
Quot.sound] -/
#guard_msgs (whitespace := lax) in
#print axioms pins_heads

end MojoProofTest.FootLoopPin
