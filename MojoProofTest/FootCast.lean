import MojoProof.Kernels.FootRead
import MojoProofTest.Nightly

/-!
# Tests of the casts the index reader reads

`Sym.Kernel.idxUb` (MojoProof/Kernels/FootRead.lean) reads `trunc` only to fewer bits than its
operand's bound has, and `zext` and `sext` only to more (LangRef, "'trunc' Instruction", "'zext'
Instruction", "'sext' Instruction", Arguments). At the parameter `%3` of `i32` of the naive matrix
product's newer build without `fmul contract` (`Nightly.naiveOffNew`), in a one-block summary
`blk ns` read at its node `j` (`ubW`, the width of the bound or `none`): the widening `sext` and
`zext` to 64 bits and the narrowing `trunc` to 16 bits are read; a `zext` from 64 bits to 32 of
the `sext` (a narrowing `zext`, which LangRef does not define) is refused, as are `zext` and `sext`
to 16 bits, `trunc` to 64 bits, and each cast to 32 bits, the operand's width.

`Sym.Kernel.wordW` (MojoProof/Kernels/Foot.lean), the width of a defined word, reads the same
casts and refuses the same ones (`wordW`, with `%3` a footprint scalar: `words_read`,
`word_zext_narrow`, `words_refused`).
-/

open MojoProof MojoProof.LLVM MojoProof.Sem MojoProof.Sym

namespace MojoProofTest.FootCast

/-- A one-block summary of nodes `ns` that returns. -/
def blk (ns : List SNode) : Summary := { (default : Summary) with nodes := ns, exit := .ret }

/-- The width of the bound `Kernel.idxUb` reads of node `j` of `blk ns` (`none` when it reads
none). -/
def ubW (ns : List SNode) (j : Nat) : Option Nat :=
  (Kernel.idxUb Nightly.naiveOffNew.prog Nightly.naiveOffNew.fn_0 40 [] 8 [blk ns]
    (.node j)).map (·.width)

/-- `%3` is the kernel's parameter 3, of `i32`. -/
theorem p3 : Kernel.paramOf Nightly.naiveOffNew.fn_0 3 = some 3 ∧
    (Nightly.naiveOffNew.fn_0.params[3]?.map (·.ty)) = some (.int 32) := by
  decide +kernel

/-- The widening `sext` and `zext` to 64 bits and the narrowing `trunc` to 16 bits are read. -/
theorem casts_read : ubW [.cast .sext 64 (.reg 3)] 0 = some 64 ∧
    ubW [.cast .zext 64 (.reg 3)] 0 = some 64 ∧ ubW [.cast .trunc 16 (.reg 3)] 0 = some 16 ∧
    ubW [.cast .sext 64 (.reg 3), .cast .trunc 32 (.node 0)] 1 = some 32 := by
  decide +kernel

/-- **The narrowing `zext` is refused**: a `zext` from 64 bits to 32 of the `sext` of `%3`. -/
theorem zext_narrow : ubW [.cast .sext 64 (.reg 3), .cast .zext 32 (.node 0)] 1 = none := by
  decide +kernel

/-- `zext` and `sext` to 16 bits, `trunc` to 64 bits, and each cast to 32 bits (the operand's
width) are refused. -/
theorem casts_refused : ubW [.cast .zext 16 (.reg 3)] 0 = none ∧
    ubW [.cast .sext 16 (.reg 3)] 0 = none ∧ ubW [.cast .trunc 64 (.reg 3)] 0 = none ∧
    ubW [.cast .zext 32 (.reg 3)] 0 = none ∧ ubW [.cast .sext 32 (.reg 3)] 0 = none ∧
    ubW [.cast .trunc 32 (.reg 3)] 0 = none := by
  decide +kernel

/-- The width `Kernel.wordW` reads of node `j` of `blk ns`, with the parameter 3 a footprint
scalar (`none` when it reads none). -/
def wW (ns : List SNode) (j : Nat) : Option Nat :=
  Kernel.wordW Nightly.naiveOffNew.prog Nightly.naiveOffNew.fn_0 40 [3] 8 [blk ns] (.node j)

/-- `Kernel.wordW` reads `%3` at 32 bits, and the widening `sext` and `zext` to 64 bits and the
narrowing `trunc` to 16 bits of it. -/
theorem words_read : Kernel.wordW Nightly.naiveOffNew.prog Nightly.naiveOffNew.fn_0 40 [3] 8
      [blk []] (.reg 3) = some 32 ∧
    wW [.cast .sext 64 (.reg 3)] 0 = some 64 ∧ wW [.cast .zext 64 (.reg 3)] 0 = some 64 ∧
    wW [.cast .trunc 16 (.reg 3)] 0 = some 16 ∧
    wW [.cast .sext 64 (.reg 3), .cast .trunc 32 (.node 0)] 1 = some 32 := by
  decide +kernel

/-- **`Kernel.wordW` refuses the narrowing `zext`**: a `zext` from 64 bits to 32 of the `sext` of
`%3`. -/
theorem word_zext_narrow : wW [.cast .sext 64 (.reg 3), .cast .zext 32 (.node 0)] 1 = none := by
  decide +kernel

/-- `Kernel.wordW` refuses `zext` and `sext` to 16 bits, `trunc` to 64 bits, and each cast to 32
bits (the operand's width). -/
theorem words_refused : wW [.cast .zext 16 (.reg 3)] 0 = none ∧
    wW [.cast .sext 16 (.reg 3)] 0 = none ∧ wW [.cast .trunc 64 (.reg 3)] 0 = none ∧
    wW [.cast .zext 32 (.reg 3)] 0 = none ∧ wW [.cast .sext 32 (.reg 3)] 0 = none ∧
    wW [.cast .trunc 32 (.reg 3)] 0 = none := by
  decide +kernel

end MojoProofTest.FootCast
