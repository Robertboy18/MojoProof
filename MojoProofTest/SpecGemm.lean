import MojoProof.Kernels.SpecGemm
import MojoProof.Kernels.Witness
import MojoProof.Kernels.Vadd

/-!
# Tests of the strided, widened gemm spec (MojoProof/Kernels/SpecGemm.lean)

At one memory (layout `Kernels.vadd.prog.layout`, all cells `bfloat16` words; block 1 the
destination, the `[2, 2]` matrix `0, 3; 8192, 10` at row stride 3; block 2 the `[2, 4]` matrix
`2^12, 1, 1, -2^12; 1, 2, 3, 1` at row stride 5; block 3 the `[4, 2]` matrix
`2^12, 1; 1, 1; 1, 2; 2^12, 1` at row stride 3; block 4 its transpose, `[2, 4]` at row stride 5):

* `gemmCells`: `Spec.gemm` at the widened step (each `bfloat16` factor cast to `float`, the
  products added in `float` from `0`, `Spec.liftDot`) and the narrowing back (`Spec.lift`) holds
  there, decided by the kernel: entry `(0, 0)`'s products are `2^24, 1, 1, -2^24`, whose `float`
  sum in index order is `0` (each `1` is lost to rounding at `2^24`), and entry `(1, 0)`'s sum
  `8197` narrows to `8192`;
* `gemmTorch`: so, by `Spec.holds_gemm`, for every `[2, 4]` and `[4, 2]` tensor blocks 2 and 3
  hold at strides 5 and 3, block 1 holds TorchLean's narrowed `Tensor.matmul` of the widened
  tensors at stride 3;
* `gemmRev`: the mutant with the inner order reversed (`((1 - 2^24) + 1) + 2^24 = 2` at entry
  `(0, 0)`) is refused;
* `gemmTCells`, `gemmTTorch`: block 4 read transposed (`tb` true, the layout `x Wᵀ`) gives the
  same cells, so block 1 holds the product with TorchLean's transpose of block 4's tensor
  (`Spec.holds_gemmT`);
* `gemmInput`: blocks 2 and 3 hold some tensors (`Spec.mat_exists`, the cells decided by the
  kernel), so `gemmTorch`'s premises are met.

Tests of the spec at hand memories of one shape, not of a kernel.
-/

namespace MojoProofTest.SpecGemm

open MojoProof MojoProof.LLVM MojoProof.Sem MojoProof.Kernels TorchLean FloatLib
  FloatLib.Floats.Formats.BinaryInterchange

/-- The four blocks of the module docstring, `bfloat16` words. -/
def gMem : Mem :=
  Witness.mem Kernels.vadd.prog.layout
    [(2, [0, 16448, 0, 17920, 16672]),
     (2, [17792, 16256, 16256, 50560, 0, 16256, 16384, 16448, 16256]),
     (2, [17792, 16256, 0, 16256, 16256, 0, 16256, 16384, 0, 17792, 16256]),
     (2, [17792, 16256, 16256, 17792, 0, 16256, 16256, 16384, 16256])]

/-- The mutant: entry `(0, 0)` holds `2.0`, the reversed order's sum. -/
def gRev : Mem :=
  Witness.mem Kernels.vadd.prog.layout
    [(2, [16384, 16448, 0, 17920, 16672]),
     (2, [17792, 16256, 16256, 50560, 0, 16256, 16384, 16448, 16256]),
     (2, [17792, 16256, 0, 16256, 16256, 0, 16256, 16384, 0, 17792, 16256])]

/-- The widened step: each `bfloat16` factor cast to `float`, added to the `float` sum. -/
abbrev gStep : Nat → Val → Val → Val → Option Val :=
  Spec.liftDot (Val.float? .float) (Val.float? .bfloat) (Val.ofFloat .float)
    fun s p q => s + Model.cast FloatTy.bfloat.fmt FloatTy.float.fmt p *
      Model.cast FloatTy.bfloat.fmt FloatTy.float.fmt q

/-- The narrowing of the `float` sum to `bfloat16`. -/
abbrev gFin : Val → Option Val :=
  Spec.lift (Val.float? .float) (Val.ofFloat .bfloat)
    fun s => Model.cast FloatTy.float.fmt FloatTy.bfloat.fmt s

/-- The gemm spec at the widened step holds at `gMem`. -/
theorem gemmCells : Spec.gemm Kernels.vadd.prog.layout (.fp .bfloat) (.fp .bfloat) 2 3 1 2 2 2 4 2
    5 3 3 false gStep gFin (Val.ofFloat .float 0) gMem.blocks gMem.blocks = true := by
  decide +kernel

/-- Every `[2, 4]` and `[4, 2]` tensor blocks 2 and 3 hold have the narrowed `Tensor.matmul` of
their widenings in block 1. -/
theorem gemmTorch (x : Tensor (Model FloatTy.bfloat.fmt) [2, 4])
    (y : Tensor (Model FloatTy.bfloat.fmt) [4, 2])
    (hx : Spec.Mat Kernels.vadd.prog.layout (.fp .bfloat) (Val.ofFloat .bfloat) 2 2 5 x gMem.blocks)
    (hy : Spec.Mat Kernels.vadd.prog.layout (.fp .bfloat) (Val.ofFloat .bfloat) 3 2 3 y gMem.blocks) :
    Spec.Mat Kernels.vadd.prog.layout (.fp .bfloat) (Val.ofFloat .bfloat) 1 2 3
      (Tensor.map (fun s => Model.cast FloatTy.float.fmt FloatTy.bfloat.fmt s)
        (Tensor.matmul (Tensor.map (fun a => Model.cast FloatTy.bfloat.fmt FloatTy.float.fmt a) x)
          (Tensor.map (fun a => Model.cast FloatTy.bfloat.fmt FloatTy.float.fmt a) y))) gMem.blocks :=
  Spec.holds_gemm (Spec.liftDot_enc (Val.float?_ofFloat _) (Val.float?_ofFloat _))
    (Spec.lift_enc (Val.float?_ofFloat _)) gemmCells hx hy

/-- The reversed inner order's destination is refused. -/
theorem gemmRev : Spec.gemm Kernels.vadd.prog.layout (.fp .bfloat) (.fp .bfloat) 2 3 1 2 2 2 4 2
    5 3 3 false gStep gFin (Val.ofFloat .float 0) gRev.blocks gRev.blocks = false := by
  decide +kernel

/-- Block 4 read transposed gives the same cells. -/
theorem gemmTCells : Spec.gemm Kernels.vadd.prog.layout (.fp .bfloat) (.fp .bfloat) 2 4 1 2 2 2 4 2
    5 5 3 true gStep gFin (Val.ofFloat .float 0) gMem.blocks gMem.blocks = true := by
  decide +kernel

/-- So block 1 holds the narrowed product with TorchLean's transpose of what block 4 holds. -/
theorem gemmTTorch (x : Tensor (Model FloatTy.bfloat.fmt) [2, 4])
    (z : Tensor (Model FloatTy.bfloat.fmt) [2, 4])
    (hx : Spec.Mat Kernels.vadd.prog.layout (.fp .bfloat) (Val.ofFloat .bfloat) 2 2 5 x gMem.blocks)
    (hz : Spec.Mat Kernels.vadd.prog.layout (.fp .bfloat) (Val.ofFloat .bfloat) 4 2 5 z gMem.blocks) :
    Spec.Mat Kernels.vadd.prog.layout (.fp .bfloat) (Val.ofFloat .bfloat) 1 2 3
      (Tensor.map (fun s => Model.cast FloatTy.float.fmt FloatTy.bfloat.fmt s)
        (Tensor.matmul (Tensor.map (fun a => Model.cast FloatTy.bfloat.fmt FloatTy.float.fmt a) x)
          (Tensor.map (fun a => Model.cast FloatTy.bfloat.fmt FloatTy.float.fmt a)
            (Tensor.permute z (Shape.adjacentSwap [2, 4] 0) [4, 2])))) gMem.blocks :=
  Spec.holds_gemmT (Spec.liftDot_enc (Val.float?_ofFloat _) (Val.float?_ofFloat _))
    (Spec.lift_enc (Val.float?_ofFloat _)) gemmTCells hx hz

/-- Blocks 2 and 3 hold some `[2, 4]` and `[4, 2]` tensors at strides 5 and 3. -/
theorem gemmInput :
    (∃ x : Tensor (Model FloatTy.bfloat.fmt) [2, 4],
      Spec.Mat Kernels.vadd.prog.layout (.fp .bfloat) (Val.ofFloat .bfloat) 2 2 5 x gMem.blocks) ∧
    ∃ y : Tensor (Model FloatTy.bfloat.fmt) [4, 2],
      Spec.Mat Kernels.vadd.prog.layout (.fp .bfloat) (Val.ofFloat .bfloat) 3 2 3 y gMem.blocks :=
  ⟨Spec.mat_exists (Layout.onto_float _ _) (by decide +kernel),
    Spec.mat_exists (Layout.onto_float _ _) (by decide +kernel)⟩

end MojoProofTest.SpecGemm
