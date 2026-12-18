import MojoProof.Kernels.FootCell
import MojoProofTest.FootLoopFoot

/-!
# Tests of the two-dimensional cell read off a kernel's paths

MojoProof/Kernels/FootCell.lean at the contract-off naive matrix product's newer build
(`MojoProofTest.Nightly.naiveOffNew`, the build `off` of MojoProofTest/FootLoopJoin.lean), one
kernel: instances of the reader, not a count over kernels (the count over the naive families is
tmp/s188c/loop.sh's).

* `off_cellKey`: the store's index, node 32 of the path in's first block,
  `sext (add i32 (mul i32 (trunc row) 50257) (trunc col))`, is the cell at row stride 50257 read
  from the IR, computed in 32 bits; `Kernel.gepCell` reads it through the store's pointer.
* `off_cellStore`: `Kernel.cellStore` reads the path out's store as a store to parameter 0's
  buffer at that cell, of 4-byte elements.
* `off_loads_refused`: the round's two loads are at no cell (their indices add the loop's
  counter), and the row alone (node 17, the 64-bit global index along `x`) is no cell.
* `cellTest` at row stride 50257: refused at the naive launch (its columns reach 50272), accepted
  at a grid of 2 × 3141 blocks of 16 × 16 threads (50256 columns); `small_cell` is
  `Kernel.cellTest_lt` there.
-/

open MojoProof MojoProof.LLVM MojoProof.Sem MojoProof.Sym
open MojoProofTest.FootLoopEval MojoProofTest.FootTrip MojoProofTest.FootLoopJoin
open MojoProofTest.FootLoopFoot

namespace MojoProofTest.FootCell

/-- `off`'s program (a notation, not a second definition of `Nightly.naiveOffNew.prog`). -/
local notation "offP" => Nightly.naiveOffNew.prog
/-- `off`'s kernel (a notation for `Nightly.naiveOffNew.fn_0`). -/
local notation "offFn" => Nightly.naiveOffNew.fn_0

/-- The path out's first block's summary. -/
def xS : Summary := (offL.X.head?.map (·.2.2)).getD default

/-- The context of the path out's first block: that block, the header, then `ctxO`. -/
def ctxX : List Summary := xS :: offL.H :: ctxO

/-- **The store's index is the cell at row stride 50257**: node 32 of the path in's first block,
the `sext` to 64 bits of the 32-bit `add` of the `mul` of the truncated row by the literal 50257
and the truncated column, is the cell `(50257, 32)` (`Kernel.cellKey`), and `Kernel.gepCell`
reads the same cell through the store's pointer, register 40. -/
theorem off_cellKey : Kernel.cellKey offP offFn 40 [offCF.1.S] (.node 32) = some (50257, 32) ∧
    Kernel.gepCell offP offFn 40 (offL.H :: ctxO) (.reg 40) = some (50257, 32) := by
  decide +kernel

/-- **The path out's store at the cell**: `Kernel.cellStore` reads the store of the path out's
first block (`.store 54 0 (.reg 52) (.reg 40)`) as a store to parameter 0's buffer (the output,
register 10) at the cell `(50257, 32)` with 4-byte elements. -/
theorem off_cellStore :
    xS.effs.map (Kernel.cellStore offP offFn 40 ctxX) =
      [some (0, 50257, 32, 4)] := by
  decide +kernel

/-- **The loads and the row are at no cell**: the round's two loads, through nodes 6 and 10 of
its block, have indices that add the loop's counter, which `Kernel.gepCell` refuses; the row
alone, node 17, is a global index, not a cell (`Kernel.cellKey`). -/
theorem off_loads_refused :
    rB.2.2.effs = [.load 49 7 (.node 6), .load 49 11 (.node 10)] ∧
      Kernel.gepCell offP offFn 40 (rB.2.2 :: offL.H :: ctxO) (.node 6) = none ∧
      Kernel.gepCell offP offFn 40 (rB.2.2 :: offL.H :: ctxO) (.node 10) = none ∧
      Kernel.cellKey offP offFn 40 [offCF.1.S] (.node 17) = none := by
  decide +kernel

/-- The naive matrix product's launch, a grid of 2 × 3142 blocks of 16 × 16 threads, fails the
cell test at row stride 50257 (its columns reach 50272; the kernel's guard bounds them). -/
theorem naive_refused : Kernel.cellTest 50257 32 (launch2 2 3142 16 16) = false := by decide

/-- A grid of 2 × 3141 blocks of 16 × 16 threads: 50256 columns, below the row stride. -/
abbrev small : Launch := launch2 2 3141 16 16

/-- **The smaller launch passes the cell test at `(50257, 32)`**, so every thread's cell meets
`Kernel.cellKey_eval`'s bound (`Kernel.cellTest_lt`). -/
theorem small_cell (n : Nat) : 2 * Kernel.cellXY small 50257 n < 2 ^ 32 :=
  Kernel.cellTest_lt (launch2_valid (by decide)) (by decide) n

/-- info: some (50257, 32) -/
#guard_msgs in #eval Kernel.gepCell offP offFn 40 (offL.H :: ctxO) (.reg 40)

/-- info: none -/
#guard_msgs in #eval Kernel.gepCell offP offFn 40 (rB.2.2 :: offL.H :: ctxO) (.node 6)

/-- info: [some (0, 50257, 32, 4)] -/
#guard_msgs in
#eval xS.effs.map (Kernel.cellStore offP offFn 40 ctxX)

end MojoProofTest.FootCell
