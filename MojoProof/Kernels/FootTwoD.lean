import MojoProof.Sem.Index

/-!
# The two-dimensional global index and a thread's cell

The global index of a thread in a dimension is `ctaid * ntid + tid` (`Sem.Launch.index`). A
kernel of a matrix reads each thread's row (its index in `x`) and column (its index in `y`) and
the cell `row * S + col` of a matrix of row stride `S`. For every launch and stride:

* `Sem.Kernel.twoD`: the two-dimensional launch shape, side 1 in `z` for the grid and the block,
  the test beside `Sem.Kernel.oneD` (MojoProof/Kernels/FootPre.lean); `Sem.Kernel.twoD_z`: what
  it checks.
* `Sem.Kernel.twoD_index`: at a valid launch of that shape, every thread's index in `x` is below
  `grid.x * block.x`, its index in `y` below `grid.y * block.y`, and its index in `z` is 0.
* `Sem.Kernel.cellXY`: a thread's cell `row * S + col`; `Sem.Kernel.cellXY_lt`: below
  `grid.x * block.x * S` when the column is below `S`; `Sem.Kernel.cellXY_inj`: injective on the
  threads of a valid launch of that shape whose columns are below `S` (`Sem.Launch.cell_inj`).

The column's extent `grid.y * block.y` may exceed `S`, so the column's bound is a premise: a
kernel's guard gives it. What is not here: reading the index and the guard from a kernel's
paths, and a footprint of two dimensions.
-/

namespace MojoProof.Sem

/-- **The two-dimensional launch shape**: the grid and the block have side 1 in `z`. -/
def Kernel.twoD (L : Launch) : Bool := L.grid .z == 1 && L.block .z == 1

/-- **What the two-dimensional test checks**: for every launch `L` with `Kernel.twoD L`, the grid
and the block have side 1 in `z`. -/
theorem Kernel.twoD_z {L : Launch} (h : Kernel.twoD L = true) :
    L.grid .z = 1 ∧ L.block .z = 1 := by
  simpa only [Kernel.twoD, Bool.and_eq_true, beq_iff_eq] using h

/-- **A two-dimensional launch's global indices are below their extents**: for every valid launch
`L` with `Kernel.twoD L` and every thread number `n` (below the thread count or not), the index
`ctaid * ntid + tid` of `n` (`Launch.index`) is below `L.grid .x * L.block .x` in `x` and below
`L.grid .y * L.block .y` in `y` (`Launch.index_lt_mul`), and is 0 in `z`. -/
theorem Kernel.twoD_index {L : Launch} (hv : L.Valid) (h : Kernel.twoD L = true) (n : Nat) :
    L.index n .x < L.grid .x * L.block .x ∧ L.index n .y < L.grid .y * L.block .y ∧
      L.index n .z = 0 := by
  obtain ⟨gz, bz⟩ := Kernel.twoD_z h
  refine ⟨Launch.index_lt_mul (hv.grid_pos _) (hv.block_pos _) n,
    Launch.index_lt_mul (hv.grid_pos _) (hv.block_pos _) n, ?_⟩
  simp [Launch.index, Launch.env, coord, gz, bz, Nat.mod_one]

/-- **A thread's two-dimensional cell**: for every launch `L`, row stride `S` and thread number
`n`, `row * S + col`, the row and the column `n`'s index in `x` and in `y` (`Launch.index`). -/
def Kernel.cellXY (L : Launch) (S n : Nat) : Nat := L.index n .x * S + L.index n .y

/-- **A thread's cell is in the matrix**: for every valid launch `L`, row stride `S` and thread
number `n` whose column is below `S`, `Kernel.cellXY L S n` is below `L.grid .x * L.block .x * S`,
the rows' extent times `S` (`Launch.index_lt_mul`, `stride_lt`). -/
theorem Kernel.cellXY_lt {L : Launch} (hv : L.Valid) {S n : Nat} (hs : L.index n .y < S) :
    Kernel.cellXY L S n < L.grid .x * L.block .x * S := by
  have := stride_lt S (Launch.index_lt_mul (hv.grid_pos .x) (hv.block_pos .x) n)
  unfold Kernel.cellXY
  omega

/-- **Distinct threads have distinct two-dimensional cells**: for every valid launch `L` with
`Kernel.twoD L` and every row stride `S`, `Kernel.cellXY L S` is injective on the thread numbers
below the thread count whose columns are below `S` (`Launch.cell_inj`), as
Kernel.cellOf_injective is for the one-dimensional cell. -/
theorem Kernel.cellXY_inj {L : Launch} (hv : L.Valid) (h : Kernel.twoD L = true) {S : Nat} :
    Function.Injective fun t : {n // n < volume L.grid * volume L.block ∧ L.index n .y < S} =>
      Kernel.cellXY L S t.1 :=
  fun a b e => Subtype.ext (Launch.cell_inj hv (Kernel.twoD_z h) a.2.1 b.2.1 a.2.2 b.2.2 e)

end MojoProof.Sem
