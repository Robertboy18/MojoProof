import MojoProof.Kernels.SpecMatmul
import MojoProof.Kernels.SpecElem
import MojoProof.Kernels.Witness
import MojoProof.Kernels.Vadd

/-!
# Tests of the matmul and gemv spec (MojoProof/Kernels/SpecMatmul.lean)

At one memory (layout `Kernels.vadd.prog.layout`; block 1 the `[2, 3]` `float32` matrix with
rows `2^24, 1, 1` and `1, 2, 3`, block 2 the `[3, 2]` matrix of six `1.0`s, block 3 the four
cells `2^24, 2^24, 6, 6`):

* `mmCells`: `Spec.matmul` at FloatLib's `s + a * b` (`Spec.lift3`) from `0` holds there, the
  fold decided by the kernel; in index order each `+ 1` to `2^24` rounds away;
* `mmTorch`: so, by `Spec.holds_matmul`, for every `[2, 3]` and `[3, 2]` tensor blocks 1 and 2
  hold, block 3 holds TorchLean's `Tensor.matmul` of them;
* `mmLoop`, `mmBound`: the spec at the loop step `Spec.dotStepVal` with the contraction off (the
  oracle numbers 0) holds there too, so by `Spec.matmul_error` every cell reads the loop word,
  within `dotBound` of TorchLean's real product when finite;
* `mmRev`: the mutant with the wrong inner order: a destination holding the reversed folds
  (`(1 + 1) + 2^24 = 2^24 + 2` in row 0) is refused;
* `mmTCells`, `mmTTorch`: block 2 read as a `[2, 3]` matrix used transposed (`Spec.matmulT`, the
  layout `x Wᵀ`) gives the same cells, so block 3 holds TorchLean's `Tensor.matmul` of block 1
  and the transpose of block 2 (`Spec.holds_matmulT`);
* `mvCells`, `mvTorch`: the gemv spec (`P = 1`, block 2 read as a vector of three `1.0`s, block 3
  the cells `2^24`, `6`) holds, so block 3 holds TorchLean's matrix-vector `Tensor.matmul`
  (`Spec.holds_matvec`).

Tests of the spec at hand memories of one shape, not of a kernel.
-/

namespace MojoProofTest.SpecMatmul

open MojoProof MojoProof.LLVM MojoProof.Sem MojoProof.Kernels TorchLean
  FloatLib.Floats.Formats.BinaryInterchange

/-- Block 1 the rows `2^24, 1, 1` and `1, 2, 3`, block 2 six `1.0`s, block 3 the product
`2^24, 2^24, 6, 6`, all `float32` words. -/
def mmMem : Mem :=
  Witness.mem Kernels.vadd.prog.layout
    [(4, [1266679808, 1065353216, 1065353216, 1065353216, 1073741824, 1077936128]),
     (4, List.replicate 6 1065353216),
     (4, [1266679808, 1266679808, 1086324736, 1086324736])] [true, true, false]

/-- The matmul spec at FloatLib's `s + a * b` from `0` holds at `mmMem`. -/
theorem mmCells : Spec.matmul Kernels.vadd.prog.layout (.fp .float) (.fp .float) 1 2 3 4 4 2 3 2
    (Spec.lift3 (Val.float? .float) (Val.ofFloat .float) fun _ s a b => s + a * b)
    (Val.ofFloat .float 0) mmMem.blocks mmMem.blocks = true := by
  decide +kernel

/-- Every `[2, 3]` and `[3, 2]` tensor blocks 1 and 2 hold have their TorchLean `Tensor.matmul`
in block 3. -/
theorem mmTorch (x : Tensor (Model FloatTy.float.fmt) [2, 3])
    (y : Tensor (Model FloatTy.float.fmt) [3, 2])
    (hx : Spec.Holds Kernels.vadd.prog.layout (.fp .float) (Val.ofFloat .float) 1 4
      (Shape.size [2, 3]) x mmMem.blocks)
    (hy : Spec.Holds Kernels.vadd.prog.layout (.fp .float) (Val.ofFloat .float) 2 4
      (Shape.size [3, 2]) y mmMem.blocks) :
    Spec.Holds Kernels.vadd.prog.layout (.fp .float) (Val.ofFloat .float) 3 4 (Shape.size [2, 2])
      (Tensor.matmul x y : Tensor (Model FloatTy.float.fmt) [2, 2]) mmMem.blocks :=
  Spec.holds_matmul (Spec.lift3_enc (Val.float?_ofFloat _)) mmCells hx hy

/-- The matmul spec at the loop step with the contraction off (oracle numbers 0) holds at
`mmMem`. -/
theorem mmLoop : Spec.matmul Kernels.vadd.prog.layout (.fp .float) (.fp .float) 1 2 3 4 4 2 3 2
    (Spec.dotStepVal .float false fun _ => (0, 0))
    (Val.ofFloat .float (Model.zero FloatTy.float.fmt false)) mmMem.blocks mmMem.blocks = true := by
  decide +kernel

/-- So every cell of block 3 reads the loop word over its row and column, within `dotBound` of
TorchLean's real product when finite. -/
theorem mmBound (x : Tensor (Model FloatTy.float.fmt) [2, 3])
    (y : Tensor (Model FloatTy.float.fmt) [3, 2])
    (hx : Spec.Holds Kernels.vadd.prog.layout (.fp .float) (Val.ofFloat .float) 1 4
      (Shape.size [2, 3]) x mmMem.blocks)
    (hy : Spec.Holds Kernels.vadd.prog.layout (.fp .float) (Val.ofFloat .float) 2 4
      (Shape.size [3, 2]) y mmMem.blocks) (i : Fin 2) (j : Fin 2)
    (hf : (dotLoop false (fun _ => (0, 0)) (Model.zero FloatTy.float.fmt false)
      (matmulPairs x y i j)).isFinite = true) :
    |(dotLoop false (fun _ => (0, 0)) (Model.zero FloatTy.float.fmt false)
        (matmulPairs x y i j)).toReal -
      Tensor.get2 (Tensor.matmul (Tensor.map Model.toReal x) (Tensor.map Model.toReal y) :
        Tensor ℝ [2, 2]) i j| ≤
      dotBound FloatTy.float.fmt 3
        ((matmulPairs x y i j).map fun ab => |ab.1.toReal * ab.2.toReal|).sum :=
  (Spec.matmul_error (by decide) false _ mmLoop hx (Spec.holds_get2 hy) i j).2 hf

/-- The mutant with the inner order reversed: row 0's cells hold `(1 + 1) + 2^24 = 2^24 + 2`
(`0x4b800001`); the spec, in index order, refuses it. -/
theorem mmRev : Spec.matmul Kernels.vadd.prog.layout (.fp .float) (.fp .float) 1 2 3 4 4 2 3 2
    (Spec.lift3 (Val.float? .float) (Val.ofFloat .float) fun _ s a b => s + a * b)
    (Val.ofFloat .float 0) mmMem.blocks (Witness.mem Kernels.vadd.prog.layout
      [(4, [1266679808, 1065353216, 1065353216, 1065353216, 1073741824, 1077936128]),
       (4, List.replicate 6 1065353216),
       (4, [1266679809, 1266679809, 1086324736, 1086324736])] [true, true, false]).blocks =
      false := by
  decide +kernel

/-- The matmul spec against a transposed right factor (`[2, 3]`, read at `j * 3 + k`) at FloatLib's
`s + a * b` from `0` holds at `mmMem`. -/
theorem mmTCells : Spec.matmulT Kernels.vadd.prog.layout (.fp .float) (.fp .float) 1 2 3 4 4 2 3 2
    (Spec.lift3 (Val.float? .float) (Val.ofFloat .float) fun _ s a b => s + a * b)
    (Val.ofFloat .float 0) mmMem.blocks mmMem.blocks = true := by
  decide +kernel

/-- Every two `[2, 3]` tensors blocks 1 and 2 hold have TorchLean's `Tensor.matmul` of the first
and the transpose of the second in block 3. -/
theorem mmTTorch (x z : Tensor (Model FloatTy.float.fmt) [2, 3])
    (hx : Spec.Holds Kernels.vadd.prog.layout (.fp .float) (Val.ofFloat .float) 1 4
      (Shape.size [2, 3]) x mmMem.blocks)
    (hz : Spec.Holds Kernels.vadd.prog.layout (.fp .float) (Val.ofFloat .float) 2 4
      (Shape.size [2, 3]) z mmMem.blocks) :
    Spec.Holds Kernels.vadd.prog.layout (.fp .float) (Val.ofFloat .float) 3 4 (Shape.size [2, 2])
      (Tensor.matmul x (Tensor.permute z (Shape.adjacentSwap [2, 3] 0) [3, 2]) :
        Tensor (Model FloatTy.float.fmt) [2, 2]) mmMem.blocks :=
  Spec.holds_matmulT (Spec.lift3_enc (Val.float?_ofFloat _)) mmTCells hx hz

/-- Block 1 as in `mmMem`, block 2 three `1.0`s, block 3 the matrix-vector product `2^24, 6`. -/
def mvMem : Mem :=
  Witness.mem Kernels.vadd.prog.layout
    [(4, [1266679808, 1065353216, 1065353216, 1065353216, 1073741824, 1077936128]),
     (4, List.replicate 3 1065353216), (4, [1266679808, 1086324736])] [true, true, false]

/-- The gemv spec (`P = 1`) at FloatLib's `s + a * b` from `0` holds at `mvMem`. -/
theorem mvCells : Spec.matmul Kernels.vadd.prog.layout (.fp .float) (.fp .float) 1 2 3 4 4 2 3 1
    (Spec.lift3 (Val.float? .float) (Val.ofFloat .float) fun _ s a b => s + a * b)
    (Val.ofFloat .float 0) mvMem.blocks mvMem.blocks = true := by
  decide +kernel

/-- Every `[2, 3]` matrix and `[3]` vector blocks 1 and 2 hold have their TorchLean
matrix-vector `Tensor.matmul` in block 3. -/
theorem mvTorch (x : Tensor (Model FloatTy.float.fmt) [2, 3])
    (v : Tensor (Model FloatTy.float.fmt) [3])
    (hx : Spec.Holds Kernels.vadd.prog.layout (.fp .float) (Val.ofFloat .float) 1 4
      (Shape.size [2, 3]) x mvMem.blocks)
    (hv : Spec.Holds Kernels.vadd.prog.layout (.fp .float) (Val.ofFloat .float) 2 4
      (Shape.size [3]) v mvMem.blocks) :
    Spec.Holds Kernels.vadd.prog.layout (.fp .float) (Val.ofFloat .float) 3 4 (Shape.size [2])
      (Tensor.matmul x v : Tensor (Model FloatTy.float.fmt) [2]) mvMem.blocks :=
  Spec.holds_matvec (Spec.lift3_enc (Val.float?_ofFloat _)) mvCells hx hv

/-- info: 'MojoProofTest.SpecMatmul.mmBound' depends on axioms: [propext, Classical.choice,
Quot.sound] -/
#guard_msgs (whitespace := lax) in
#print axioms mmBound

end MojoProofTest.SpecMatmul
