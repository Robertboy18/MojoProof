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
* `Sem.Kernel.twoDAt`: the launch test at a row stride `S`, that shape with the columns' extent
  `grid.y * block.y` at most `S`; `Sem.Kernel.twoDWhy`: the reason a launch fails it
  (`Sem.Kernel.twoDWhy_none`); `Sem.Kernel.twoDAt_col`: at a valid launch of the test every
  column is below `S`, so `Sem.Kernel.cellXY_lt_at` and `Sem.Kernel.cellXY_inj_at` hold for
  every thread with no premise on its column.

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

/-- **The two-dimensional launch test at row stride `S`**: the launch has the two-dimensional
shape (`Kernel.twoD`) and the columns' extent `grid.y * block.y` is at most `S`, so that every
thread's column (its index in `y`) is below `S` (`Kernel.twoDAt_col`). -/
def Kernel.twoDAt (S : Nat) (L : Launch) : Bool :=
  Kernel.twoD L && decide (L.grid .y * L.block .y ≤ S)

/-- **Why a launch fails the two-dimensional test at row stride `S`**: `none` when it passes
(`Kernel.twoDWhy_none`), else the first reason: a side other than 1 in `z`, or a columns' extent
`grid.y * block.y` above `S`. -/
def Kernel.twoDWhy (S : Nat) (L : Launch) : Option String :=
  if !Kernel.twoD L then some s!"not two-dimensional: grid.z {L.grid .z}, block.z {L.block .z}"
  else if S < L.grid .y * L.block .y then
    some s!"columns {L.grid .y * L.block .y} (grid.y * block.y) above the row stride {S}"
  else none

/-- **The reason is `none` exactly at a launch of the test**: for every row stride `S` and launch
`L`, `Kernel.twoDWhy S L = none` if and only if `Kernel.twoDAt S L`. -/
theorem Kernel.twoDWhy_none {S : Nat} {L : Launch} :
    Kernel.twoDWhy S L = none ↔ Kernel.twoDAt S L = true := by
  unfold Kernel.twoDWhy Kernel.twoDAt
  cases Kernel.twoD L <;> simp

/-- **A launch of the test at row stride `S` has every column below `S`**: for every valid launch
`L` with `Kernel.twoDAt S L` and every thread number `n`, `n`'s index in `y` is below `S`
(`Kernel.twoD_index`). -/
theorem Kernel.twoDAt_col {L : Launch} (hv : L.Valid) {S : Nat} (h : Kernel.twoDAt S L = true)
    (n : Nat) : L.index n .y < S := by
  simp only [Kernel.twoDAt, Bool.and_eq_true, decide_eq_true_eq] at h
  exact Nat.lt_of_lt_of_le (Kernel.twoD_index hv h.1 n).2.1 h.2

/-- **At a launch of the test at row stride `S` every thread's cell is in the matrix**: for every
valid launch `L` with `Kernel.twoDAt S L` and every thread number `n`, `Kernel.cellXY L S n` is
below `L.grid .x * L.block .x * S` (`Kernel.cellXY_lt` at `Kernel.twoDAt_col`). -/
theorem Kernel.cellXY_lt_at {L : Launch} (hv : L.Valid) {S : Nat} (h : Kernel.twoDAt S L = true)
    (n : Nat) : Kernel.cellXY L S n < L.grid .x * L.block .x * S :=
  Kernel.cellXY_lt hv (Kernel.twoDAt_col hv h n)

/-- **At a launch of the test at row stride `S` distinct threads have distinct cells**: for every
valid launch `L` with `Kernel.twoDAt S L`, `Kernel.cellXY L S` is injective on the thread numbers
below the thread count (`Kernel.cellXY_inj`, its column premise given by `Kernel.twoDAt_col`). -/
theorem Kernel.cellXY_inj_at {L : Launch} (hv : L.Valid) {S : Nat}
    (h : Kernel.twoDAt S L = true) :
    Function.Injective fun t : {n // n < volume L.grid * volume L.block} =>
      Kernel.cellXY L S t.1 := by
  intro a b e
  have h2 : Kernel.twoD L = true := by
    simp only [Kernel.twoDAt, Bool.and_eq_true] at h
    exact h.1
  have he := Kernel.cellXY_inj (S := S) hv h2 (a₁ := ⟨a.1, a.2, Kernel.twoDAt_col hv h a.1⟩)
    (a₂ := ⟨b.1, b.2, Kernel.twoDAt_col hv h b.1⟩) e
  exact Subtype.ext (Subtype.mk.inj he)

end MojoProof.Sem
