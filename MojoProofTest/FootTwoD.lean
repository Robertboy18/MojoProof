import MojoProof.Kernels.FootTwoD

/-!
# Tests of the two-dimensional global index and cell

`Sem.Kernel.twoD`, `Sem.Kernel.twoD_index`, `Sem.Kernel.cellXY_lt` and `Sem.Kernel.cellXY_inj`
(MojoProof/Kernels/FootTwoD.lean) at the launch of the naive matrix product in the modular
repository's test max/kernels/test/gpu/linalg/test_multistage_gemm_kernel.mojo: a grid of
2 × 3142 blocks of 16 × 16 threads (`naive`) and the row stride 50257, the matrix's `N`. The last
thread, 1608703, has row 31 and column 50271, past the stride: the launch does not bound the
column below `N`, the kernel's guard does. So the launch test at the row stride 50257
(`Sem.Kernel.twoDAt`) refuses it, with its reason (`Sem.Kernel.twoDWhy`), and the test at 50272
accepts it, every thread's cell then in the matrix and distinct (`Sem.Kernel.cellXY_lt_at`,
`Sem.Kernel.cellXY_inj_at`).
-/

open MojoProof.Sem

namespace MojoProofTest.FootTwoD

/-- The naive matrix product's launch: a grid of 2 × 3142 blocks of 16 × 16 threads. -/
abbrev naive : Launch := launch2 2 3142 16 16

/-- The naive launch is valid (`launch2_valid`). -/
theorem naive_valid : naive.Valid := launch2_valid (by decide)

#guard Kernel.twoD naive
#guard naive.index 1608703 .x == 31 && naive.index 1608703 .y == 50271
#guard naive.index 1608703 .z == 0
#guard Kernel.cellXY naive 50257 1608703 == 31 * 50257 + 50271

/-- **Every thread of the naive launch has row below 32, column below 50272 and index 0 in
`z`** (`Kernel.twoD_index`). -/
theorem naive_index (n : Nat) :
    naive.index n .x < 32 ∧ naive.index n .y < 50272 ∧ naive.index n .z = 0 :=
  Kernel.twoD_index naive_valid rfl n

/-- **A thread of the naive launch whose column is below 50257 has its cell at the row stride
50257 below `32 * 50257`** (`Kernel.cellXY_lt`). -/
theorem naive_cell_lt {n : Nat} (h : naive.index n .y < 50257) :
    Kernel.cellXY naive 50257 n < 32 * 50257 :=
  Kernel.cellXY_lt naive_valid h

/-- **The naive launch's threads whose columns are below 50257 have distinct cells at the row
stride 50257** (`Kernel.cellXY_inj`). -/
theorem naive_cell_inj :
    Function.Injective fun t : {n // n < 6284 * 256 ∧ naive.index n .y < 50257} =>
      Kernel.cellXY naive 50257 t.1 :=
  Kernel.cellXY_inj naive_valid rfl

/-- info: false -/
#guard_msgs in #eval Kernel.twoDAt 50257 naive

/-- info: some "columns 50272 (grid.y * block.y) above the row stride 50257" -/
#guard_msgs in #eval Kernel.twoDWhy 50257 naive

/-- info: none -/
#guard_msgs in #eval Kernel.twoDWhy 50272 naive

/-- info: some "not two-dimensional: grid.z 2, block.z 1" -/
#guard_msgs in
#eval Kernel.twoDWhy 50272 { naive with grid := fun | .x => 2 | .y => 3142 | .z => 2 }

/-- **Every thread of the naive launch has its cell at the row stride 50272 below `32 * 50272`**
(`Kernel.cellXY_lt_at`: the launch passes the test at 50272). -/
theorem naive_cell_lt_at (n : Nat) : Kernel.cellXY naive 50272 n < 32 * 50272 :=
  Kernel.cellXY_lt_at naive_valid (by decide) n

/-- **The naive launch's threads have distinct cells at the row stride 50272**
(`Kernel.cellXY_inj_at`, no premise on the column). -/
theorem naive_cell_inj_at :
    Function.Injective fun t : {n // n < 6284 * 256} => Kernel.cellXY naive 50272 t.1 :=
  Kernel.cellXY_inj_at naive_valid (by decide)

end MojoProofTest.FootTwoD
