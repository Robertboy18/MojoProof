import MojoProof.Kernels.SpecGemv
import MojoProof.Kernels.Vadd
import MojoProof.Kernels.Witness

/-!
# Tests of the warp's gemv spec at a destination row stride (MojoProof/Kernels/SpecGemv.lean)

At two memories (layout `Kernels.vadd.prog.layout`, all cells `bfloat16` words) of a `2 × 2`
gemv at one lane (`k = 0`) of one accumulator (`v = 0`): the matrix rows `1, 2` and `3, 1` at
row stride 3 (block 1; cell 2 between the rows holds `7`, unread), the vector `1, 2` (block 2)
and the destination at row stride 2 (block 3): row `i` is `y[2 i]`, so the products give
`0 + 1 * 1 + 2 * 2 = 5` at cell 0 and `0 + 3 * 1 + 1 * 2 = 5` at cell 2, and cell 1 is not
written. `gPre` is the memory before the run (the destination all `+0.0`), `gPost` after it:

* `gemvCells`: `Spec.gemvAt` at `lda = 3`, `ldc = 2` holds from `gPre` to `gPost`, decided by
  the kernel;
* `gemvUnit`: the mutant at destination stride 1 (row 1 at cell 1, which holds `+0.0`) is
  refused;
* `gemvTorch`: so, by `Spec.holds_gemv`, every matrix and vector blocks 1 and 2 hold in `gPre`
  give the warp's value `Spec.warpMatvec 0 0 id x y i` at cell `2 i` of block 3 of `gPost`;
* `gemvInput`: blocks 1 and 2 of `gPre` hold some matrix and vector, so `gemvTorch`'s premises
  are met.

Tests of the spec at hand memories of one size, not of a kernel.
-/

namespace MojoProofTest.SpecGemv

open MojoProof MojoProof.LLVM MojoProof.Sem MojoProof.Kernels TorchLean FloatLib
  FloatLib.Floats.Formats.BinaryInterchange

/-- Before the run: the matrix rows `1, 2` and `3, 1` at stride 3, the vector `1, 2`, the
destination all `+0.0`. -/
def gPre : Mem :=
  Witness.mem Kernels.vadd.prog.layout
    [(2, [16256, 16384, 16608, 16448, 16256]), (2, [16256, 16384]), (2, [0, 0, 0])]

/-- After the run: `5` at cells 0 and 2 of the destination. -/
def gPost : Mem :=
  Witness.mem Kernels.vadd.prog.layout
    [(2, [16256, 16384, 16608, 16448, 16256]), (2, [16256, 16384]), (2, [16544, 0, 16544])]

/-- The `bfloat16` step `s + p * q` of FloatLib. -/
def gStep : Nat → Val → Val → Val → Option Val :=
  Spec.liftDot (Val.float? .bfloat) (Val.float? .bfloat) (Val.ofFloat .bfloat)
    (fun s p q => s + p * q)

/-- The `bfloat16` combination `s + s'`. -/
def gComb : Val → Val → Option Val :=
  Spec.lift2 (Val.float? .bfloat) (Val.ofFloat .bfloat) (· + ·)

/-- The gemv spec holds from `gPre` to `gPost` at matrix stride 3 and destination stride 2. -/
theorem gemvCells : Spec.gemvAt Kernels.vadd.prog.layout (.fp .bfloat) (.fp .bfloat) 1 2 3 2 2
    2 2 3 2 0 0 gStep gComb (fun _ => some) (Val.ofFloat .bfloat 0) gPre.blocks gPost.blocks =
    true := by
  decide +kernel

/-- At destination stride 1 the spec is refused. -/
theorem gemvUnit : Spec.gemvAt Kernels.vadd.prog.layout (.fp .bfloat) (.fp .bfloat) 1 2 3 2 2
    2 2 3 1 0 0 gStep gComb (fun _ => some) (Val.ofFloat .bfloat 0) gPre.blocks gPost.blocks =
    false := by
  decide +kernel

/-- Every matrix and vector blocks 1 and 2 hold before the run give the warp's value at cell
`2 i` of block 3 after it. -/
theorem gemvTorch (x : Tensor (Model FloatTy.bfloat.fmt) [2, 2])
    (y : Tensor (Model FloatTy.bfloat.fmt) [2])
    (hx : Spec.Mat Kernels.vadd.prog.layout (.fp .bfloat) (Val.ofFloat .bfloat) 1 2 3 x
      gPre.blocks)
    (hy : Spec.Holds Kernels.vadd.prog.layout (.fp .bfloat) (Val.ofFloat .bfloat) 2 2
      (Shape.size [2]) y gPre.blocks) (i : Fin 2) :
    (Spec.cell gPost.blocks 3 2 (i.val * 2)).bind
        (Kernels.vadd.prog.layout.decode (.fp .bfloat)) =
      some (Val.ofFloat .bfloat (Spec.warpMatvec 0 0 id x y i)) :=
  Spec.holds_gemv (u := id) (h := fun _ s => s)
    (Spec.liftDot_enc (Val.float?_ofFloat _) (Val.float?_ofFloat _))
    (Spec.lift2_enc (Val.float?_ofFloat _)) (fun _ _ => rfl) gemvCells hx hy i

/-- Blocks 1 and 2 of `gPre` hold some matrix (at stride 3) and vector. -/
theorem gemvInput :
    (∃ x : Tensor (Model FloatTy.bfloat.fmt) [2, 2],
      Spec.Mat Kernels.vadd.prog.layout (.fp .bfloat) (Val.ofFloat .bfloat) 1 2 3 x
        gPre.blocks) ∧
    ∃ y : Tensor (Model FloatTy.bfloat.fmt) [2],
      Spec.Holds Kernels.vadd.prog.layout (.fp .bfloat) (Val.ofFloat .bfloat) 2 2
        (Shape.size [2]) y gPre.blocks :=
  ⟨Spec.mat_exists (Layout.onto_float _ _) (by decide +kernel),
    Spec.holds_exists (Layout.onto_float _ _) (by decide +kernel)⟩

/-- info: 'MojoProofTest.SpecGemv.gemvTorch' depends on axioms: [propext, Classical.choice,
Quot.sound] -/
#guard_msgs (whitespace := lax) in
#print axioms gemvTorch

end MojoProofTest.SpecGemv
