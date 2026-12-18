import MojoProof.Kernels.SpecBmm
import MojoProofTest.SpecGemm

/-!
# Tests of the batched gemm spec (MojoProof/Kernels/SpecBmm.lean)

At one memory (layout `Kernels.vadd.prog.layout`, all cells `bfloat16` words) of two batches of
the `[1, 2]` by `[2, 1]` product: block 1 the destination `5, 6` (one cell a batch), block 2 the
left factors `1, 2 | 2, 2` (two cells a batch), block 3 the right factors `3, 1 | 1, 2` (two cells
a batch); the byte offsets `bOff z n` are `2 z` in block 1 and `4 z` in the others:

* `bmmCells`: `Spec.bmmAt` at MojoProofTest/SpecGemm.lean's widened step and narrowing holds
  there, decided by the kernel (`1 * 3 + 2 * 1 = 5`, `2 * 1 + 2 * 2 = 6`);
* `bmmOneCell`: the mutant reading the factors at the destination's offsets (one cell a batch) is
  refused (batch 1 would be `2 * 1 + 2 * 1 = 4`);
* `bmmTorch`: so, by `Spec.holds_bmm`, for every `[2, 1, 2]` and `[2, 2, 1]` tensors whose slices
  the views hold, the view of block 1 at each batch holds the slice of TorchLean's narrowed
  `Tensor.matmulCommonBatch` of the widened tensors; `bmmTorch1`: batch 1's slice is in block 1 from
  cell 1 on (`Spec.mat_shift`);
* `bmmTCells`, `bmmTTorch`: block 3 read transposed (`tb` true, row stride 2) gives the same cells,
  so the destination holds the products with TorchLean's transposes (`Spec.holds_bmmT`);
* `bmmOne`: MojoProofTest/SpecGemm.lean's single product `gemmCells` is the batched spec at one
  batch and no offset (`Spec.bmmAt_one`);
* `bmmInput`: the views hold some slices at both batches (`Spec.mat_exists`, the cells decided by
  the kernel), so `bmmTorch`'s premises are met.

Tests of the spec at hand memories of one shape, not of a kernel.
-/

namespace MojoProofTest.SpecBmm

open MojoProof MojoProof.LLVM MojoProof.Sem MojoProof.Kernels TorchLean FloatLib
  FloatLib.Floats.Formats.BinaryInterchange MojoProofTest.SpecGemm

/-- The three blocks of the module docstring, `bfloat16` words. -/
def bMem : Mem :=
  Witness.mem Kernels.vadd.prog.layout
    [(2, [16544, 16576]), (2, [16256, 16384, 16384, 16384]), (2, [16448, 16256, 16256, 16384])]

/-- The byte offsets: `2 z` in block 1, `4 z` in the others. -/
def bOff (z n : Nat) : Nat := if n = 1 then 2 * z else 4 * z

/-- The batched spec at the widened step holds at `bMem`. -/
theorem bmmCells : Spec.bmmAt Kernels.vadd.prog.layout (.fp .bfloat) (.fp .bfloat) 2 3 1 2 2 1 2 1
    2 1 1 false gStep (fun _ _ _ => gFin) (Val.ofFloat .float 0) 2 bOff bMem.blocks
    bMem.blocks = true := by
  decide +kernel

/-- Reading the factors at the destination's offsets is refused. -/
theorem bmmOneCell : Spec.bmmAt Kernels.vadd.prog.layout (.fp .bfloat) (.fp .bfloat) 2 3 1 2 2 1 2
    1 2 1 1 false gStep (fun _ _ _ => gFin) (Val.ofFloat .float 0) 2 (fun z _ => 2 * z)
    bMem.blocks bMem.blocks = false := by
  decide +kernel

/-- The narrowed batched product of the widened tensors. -/
abbrev bProd (X : Tensor (Model FloatTy.bfloat.fmt) [2, 1, 2])
    (Y : Tensor (Model FloatTy.bfloat.fmt) [2, 2, 1]) :
    Tensor (Model FloatTy.bfloat.fmt) [2, 1, 1] :=
  Tensor.map (fun s => Model.cast FloatTy.float.fmt FloatTy.bfloat.fmt s)
    (Tensor.matmulCommonBatch (batch := [2])
      (Tensor.map (fun a => Model.cast FloatTy.bfloat.fmt FloatTy.float.fmt a) X)
      (Tensor.map (fun a => Model.cast FloatTy.bfloat.fmt FloatTy.float.fmt a) Y))

/-- Every tensors whose slices the views hold have their narrowed batched product's slices in
the views of block 1. -/
theorem bmmTorch (X : Tensor (Model FloatTy.bfloat.fmt) [2, 1, 2])
    (Y : Tensor (Model FloatTy.bfloat.fmt) [2, 2, 1])
    (hx : ∀ z : Fin 2, Spec.Mat Kernels.vadd.prog.layout (.fp .bfloat) (Val.ofFloat .bfloat) 2 2 2
      (Tensor.unstack X z) (Spec.shift bMem.blocks (bOff z)))
    (hy : ∀ z : Fin 2, Spec.Mat Kernels.vadd.prog.layout (.fp .bfloat) (Val.ofFloat .bfloat) 3 2 1
      (Tensor.unstack Y z) (Spec.shift bMem.blocks (bOff z))) (z : Fin 2) :
    Spec.Mat Kernels.vadd.prog.layout (.fp .bfloat) (Val.ofFloat .bfloat) 1 2 1
      (Tensor.unstack (bProd X Y) z) (Spec.shift bMem.blocks (bOff z)) :=
  Spec.holds_bmm (Spec.liftDot_enc (Val.float?_ofFloat _) (Val.float?_ofFloat _))
    (Spec.lift_enc (Val.float?_ofFloat _)) bmmCells hx hy z

/-- Batch 1's slice of the product is in block 1 from cell 1 on. -/
theorem bmmTorch1 (X : Tensor (Model FloatTy.bfloat.fmt) [2, 1, 2])
    (Y : Tensor (Model FloatTy.bfloat.fmt) [2, 2, 1])
    (hx : ∀ z : Fin 2, Spec.Mat Kernels.vadd.prog.layout (.fp .bfloat) (Val.ofFloat .bfloat) 2 2 2
      (Tensor.unstack X z) (Spec.shift bMem.blocks (bOff z)))
    (hy : ∀ z : Fin 2, Spec.Mat Kernels.vadd.prog.layout (.fp .bfloat) (Val.ofFloat .bfloat) 3 2 1
      (Tensor.unstack Y z) (Spec.shift bMem.blocks (bOff z))) (i k : Fin 1) :
    (Spec.cell bMem.blocks 1 2 (1 + (i * 1 + k))).bind
        (Kernels.vadd.prog.layout.decode (.fp .bfloat)) =
      some (Val.ofFloat .bfloat (Tensor.get2 (Tensor.unstack (bProd X Y) 1) i k)) :=
  (Spec.mat_shift (off := bOff 1) (o := 1) rfl).mp (bmmTorch X Y hx hy 1) i k

/-- Block 3 read transposed gives the same cells. -/
theorem bmmTCells : Spec.bmmAt Kernels.vadd.prog.layout (.fp .bfloat) (.fp .bfloat) 2 3 1 2 2 1 2 1
    2 2 1 true gStep (fun _ _ _ => gFin) (Val.ofFloat .float 0) 2 bOff bMem.blocks
    bMem.blocks = true := by
  decide +kernel

/-- So block 1's views hold the narrowed products with TorchLean's transposes of block 3's
slices. -/
theorem bmmTTorch (X : Tensor (Model FloatTy.bfloat.fmt) [2, 1, 2])
    (W : Tensor (Model FloatTy.bfloat.fmt) [2, 1, 2])
    (hx : ∀ z : Fin 2, Spec.Mat Kernels.vadd.prog.layout (.fp .bfloat) (Val.ofFloat .bfloat) 2 2 2
      (Tensor.unstack X z) (Spec.shift bMem.blocks (bOff z)))
    (hw : ∀ z : Fin 2, Spec.Mat Kernels.vadd.prog.layout (.fp .bfloat) (Val.ofFloat .bfloat) 3 2 2
      (Tensor.unstack W z) (Spec.shift bMem.blocks (bOff z))) (z : Fin 2) :
    Spec.Mat Kernels.vadd.prog.layout (.fp .bfloat) (Val.ofFloat .bfloat) 1 2 1
      (Tensor.map (fun s => Model.cast FloatTy.float.fmt FloatTy.bfloat.fmt s)
        (Tensor.matmul
          (Tensor.map (fun a => Model.cast FloatTy.bfloat.fmt FloatTy.float.fmt a)
            (Tensor.unstack X z))
          (Tensor.map (fun a => Model.cast FloatTy.bfloat.fmt FloatTy.float.fmt a)
            (Tensor.permute (Tensor.unstack W z) (Shape.adjacentSwap [1, 2] 0) [2, 1]))))
      (Spec.shift bMem.blocks (bOff z)) :=
  Spec.holds_bmmT (Spec.liftDot_enc (Val.float?_ofFloat _) (Val.float?_ofFloat _))
    (Spec.lift_enc (Val.float?_ofFloat _)) bmmTCells hx hw z

/-- The single product of MojoProofTest/SpecGemm.lean is the batched spec at one batch. -/
theorem bmmOne : Spec.bmmAt Kernels.vadd.prog.layout (.fp .bfloat) (.fp .bfloat) 2 3 1 2 2 2 4 2
    5 3 3 false gStep (fun _ _ _ => gFin) (Val.ofFloat .float 0) 1 (fun _ _ => 0) gMem.blocks
    gMem.blocks = true :=
  Spec.bmmAt_one gemmCells

/-- The views hold some slices at both batches. -/
theorem bmmInput (z : Fin 2) :
    (∃ x : Tensor (Model FloatTy.bfloat.fmt) [1, 2],
      Spec.Mat Kernels.vadd.prog.layout (.fp .bfloat) (Val.ofFloat .bfloat) 2 2 2 x
        (Spec.shift bMem.blocks (bOff z))) ∧
    ∃ y : Tensor (Model FloatTy.bfloat.fmt) [2, 1],
      Spec.Mat Kernels.vadd.prog.layout (.fp .bfloat) (Val.ofFloat .bfloat) 3 2 1 y
        (Spec.shift bMem.blocks (bOff z)) := by
  have hd : ∀ z : Fin 2,
      Spec.decodesMat Kernels.vadd.prog.layout (.fp .bfloat) 2 2 2 1 2
          (Spec.shift bMem.blocks (bOff z)) = true ∧
        Spec.decodesMat Kernels.vadd.prog.layout (.fp .bfloat) 3 2 1 2 1
          (Spec.shift bMem.blocks (bOff z)) = true := by
    decide +kernel
  exact ⟨Spec.mat_exists (Layout.onto_float _ _) (hd z).1,
    Spec.mat_exists (Layout.onto_float _ _) (hd z).2⟩

end MojoProofTest.SpecBmm
