import MojoProof.Kernels.SpecBmm
import MojoProofTest.SpecGemm
import MojoProof.Kernels.Vadd
import MojoProof.Kernels.Witness

/-!
# Tests of the batched gemm spec at two factor types (MojoProof/Kernels/SpecBmm.lean)

At one memory (layout `Kernels.vadd.prog.layout`) of two batches of the `[1, 2]` by `[2, 1]`
product: block 1 the `bfloat16` destination `5, 6` (one cell a batch), block 2 the `float32` left
factors `1, 2 | 2, 2` (two cells of four bytes a batch), block 3 the `bfloat16` right factors
`3, 1 | 1, 2` (two cells of two bytes a batch); the byte offsets `cOff z n` are `2 z` in block 1,
`8 z` in block 2 and `4 z` in block 3 (the attention product of mha_bmm1 at `bfloat16` values:
`float32` scores times `bfloat16` values):

* `bmm2Cells`: `Spec.bmm2At` at the step `s + p * q` (`q` widened to `float`) and the narrowing to
  `bfloat16` holds there, decided by the kernel (`1 * 3 + 2 * 1 = 5`, `2 * 1 + 2 * 2 = 6`);
* `bmm2OneType`: the one-type spec `Spec.bmmAt` reading the right factor at the left factor's
  type and width is refused;
* `bmm2Torch`: so, by `Spec.holds_bmm2`, for every `[2, 1, 2]` `float32` and `[2, 2, 1]`
  `bfloat16` tensors whose slices the views hold, the view of block 1 at each batch holds the slice
  of TorchLean's narrowed `Tensor.matmulCommonBatch` of the left tensor and the widened right one;
* `bmm2Input`: the views hold some slices at both batches (`Spec.mat_exists`), so `bmm2Torch`'s
  premises are met.

Tests of the spec at hand memories of one shape, not of a kernel.
-/

namespace MojoProofTest.SpecBmm2

open MojoProof MojoProof.LLVM MojoProof.Sem MojoProof.Kernels TorchLean FloatLib
  FloatLib.Floats.Formats.BinaryInterchange
open MojoProofTest.SpecGemm (gFin)

/-- The three blocks of the module docstring. -/
def cMem : Mem :=
  Witness.mem Kernels.vadd.prog.layout
    [(2, [16544, 16576]), (4, [1065353216, 1073741824, 1073741824, 1073741824]),
      (2, [16448, 16256, 16256, 16384])]

/-- The byte offsets: `2 z` in block 1, `8 z` in block 2, `4 z` in block 3. -/
def cOff (z n : Nat) : Nat := if n = 1 then 2 * z else if n = 2 then 8 * z else 4 * z

/-- The step `s + p * q` at a `float` sum, a `float` left factor and a `bfloat16` right factor
widened to `float`. -/
abbrev cStep : Nat → Val → Val → Val → Option Val :=
  Spec.liftDot2 (Val.float? .float) (Val.float? .float) (Val.float? .bfloat) (Val.ofFloat .float)
    fun s p q => s + id p * Model.cast FloatTy.bfloat.fmt FloatTy.float.fmt q

/-- The two-type batched spec holds at `cMem`. -/
theorem bmm2Cells : Spec.bmm2At Kernels.vadd.prog.layout (.fp .float) (.fp .bfloat) (.fp .bfloat)
    2 3 1 4 2 2 1 2 1 2 1 1 false cStep (fun _ _ _ => gFin) (Val.ofFloat .float 0) 2 cOff
    cMem.blocks cMem.blocks = true := by
  decide +kernel

/-- The one-type spec, reading block 3 as `float32` cells of four bytes, is refused. -/
theorem bmm2OneType : Spec.bmmAt Kernels.vadd.prog.layout (.fp .float) (.fp .bfloat) 2 3 1 4 2 1
    2 1 2 1 1 false
    (Spec.liftDot (Val.float? .float) (Val.float? .float) (Val.ofFloat .float)
      fun s p q => s + p * q)
    (fun _ _ _ => gFin) (Val.ofFloat .float 0) 2 cOff cMem.blocks cMem.blocks = false := by
  decide +kernel

/-- Every tensors whose slices the views hold have their narrowed batched product's slices in
the views of block 1. -/
theorem bmm2Torch (X : Tensor (Model FloatTy.float.fmt) [2, 1, 2])
    (Y : Tensor (Model FloatTy.bfloat.fmt) [2, 2, 1])
    (hx : ∀ z : Fin 2, Spec.Mat Kernels.vadd.prog.layout (.fp .float) (Val.ofFloat .float) 2 4 2
      (Tensor.unstack X z) (Spec.shift cMem.blocks (cOff z)))
    (hy : ∀ z : Fin 2, Spec.Mat Kernels.vadd.prog.layout (.fp .bfloat) (Val.ofFloat .bfloat) 3 2 1
      (Tensor.unstack Y z) (Spec.shift cMem.blocks (cOff z))) (z : Fin 2) :
    Spec.Mat Kernels.vadd.prog.layout (.fp .bfloat) (Val.ofFloat .bfloat) 1 2 1
      (Tensor.unstack (Tensor.map (fun s => Model.cast FloatTy.float.fmt FloatTy.bfloat.fmt s)
        (Tensor.matmulCommonBatch (batch := [2]) (Tensor.map id X)
          (Tensor.map (fun a => Model.cast FloatTy.bfloat.fmt FloatTy.float.fmt a) Y))) z)
      (Spec.shift cMem.blocks (cOff z)) :=
  Spec.holds_bmm2
    (Spec.liftDot2_enc (Val.float?_ofFloat _) (Val.float?_ofFloat _) (Val.float?_ofFloat _))
    (Spec.lift_enc (Val.float?_ofFloat _)) bmm2Cells hx hy z

/-- The views hold some slices at both batches. -/
theorem bmm2Input (z : Fin 2) :
    (∃ x : Tensor (Model FloatTy.float.fmt) [1, 2],
      Spec.Mat Kernels.vadd.prog.layout (.fp .float) (Val.ofFloat .float) 2 4 2 x
        (Spec.shift cMem.blocks (cOff z))) ∧
    ∃ y : Tensor (Model FloatTy.bfloat.fmt) [2, 1],
      Spec.Mat Kernels.vadd.prog.layout (.fp .bfloat) (Val.ofFloat .bfloat) 3 2 1 y
        (Spec.shift cMem.blocks (cOff z)) := by
  have hd : ∀ z : Fin 2,
      Spec.decodesMat Kernels.vadd.prog.layout (.fp .float) 2 4 2 1 2
          (Spec.shift cMem.blocks (cOff z)) = true ∧
        Spec.decodesMat Kernels.vadd.prog.layout (.fp .bfloat) 3 2 1 2 1
          (Spec.shift cMem.blocks (cOff z)) = true := by
    decide +kernel
  exact ⟨Spec.mat_exists (Layout.onto_float _ _) (hd z).1,
    Spec.mat_exists (Layout.onto_float _ _) (hd z).2⟩

/-- info: 'MojoProofTest.SpecBmm2.bmm2Torch' depends on axioms: [propext, Classical.choice,
Quot.sound] -/
#guard_msgs (whitespace := lax) in
#print axioms bmm2Torch

end MojoProofTest.SpecBmm2
