import MojoProof.Kernels.SpecGemmTree
import MojoProof.Kernels.Vadd
import MojoProof.Kernels.Witness

/-!
# Tests of the gemm spec at a reduction tree (MojoProof/Kernels/SpecGemmTree.lean)

At hand memories (layout `Kernels.vadd.prog.layout`, all cells `float32` words) of a `[1, 4]` by
`[4, 1]` product: block 2 the left factor `2 ^ 26, 1, -2 ^ 26, 1`, block 3 the right factor
`1, 1, 1, 1`, block 1 a one-cell destination; the product and the addition are FloatLib's rounded
binary32 ones.

* `treeLane`: at the lane-tree order over two lanes (`Float.laneTree 1 4`: lane 0 adds products
  0 and 2, lane 1 products 1 and 3, then the lanes) the destination `2` holds `Spec.gemmTreeAt`;
* `treeFold`: at the index order (`Float.foldTree id 4`) the destination `1` holds it, since
  `2 ^ 26 + 1` rounds to `2 ^ 26`;
* `treeLaneOne`: at the lane-tree order the destination `1` is refused;
* `treeBatch`: the batched form at one batch and no offset holds where `treeLane` does.

Tests of the spec at hand memories of one shape, not of a kernel.
-/

namespace MojoProofTest.SpecGemmTree

open MojoProof MojoProof.LLVM MojoProof.Sem MojoProof.Kernels FloatLib

/-- The binary32 product of two `float` values. -/
def tMul (u v : Val) : Option Val :=
  (Val.float? .float u).bind fun x => (Val.float? .float v).map fun y => Val.ofFloat .float (x * y)

/-- The binary32 sum of two `float` values. -/
def tAdd (u v : Val) : Option Val :=
  (Val.float? .float u).bind fun x => (Val.float? .float v).map fun y => Val.ofFloat .float (x + y)

/-- The factors of the module docstring and a destination cell of bits `d`. -/
def tMem (d : Nat) : Mem :=
  Witness.mem Kernels.vadd.prog.layout
    [(4, [d]), (4, [1283457024, 1065353216, 3430940672, 1065353216]),
      (4, [1065353216, 1065353216, 1065353216, 1065353216])]

/-- The lane-tree order over two lanes gives `2` (bits `0x40000000`). -/
theorem treeLane : Spec.gemmTreeAt Kernels.vadd.prog.layout (.fp .float) (.fp .float) (.fp .float)
    2 3 1 4 4 4 1 1 4 1 1 false tMul tAdd (fun _ _ v => some v) (Val.ofFloat .float 0)
    (Float.laneTree 1 4) (tMem 1073741824).blocks (tMem 1073741824).blocks = true := by
  decide +kernel

/-- The index order gives `1` (bits `0x3f800000`). -/
theorem treeFold : Spec.gemmTreeAt Kernels.vadd.prog.layout (.fp .float) (.fp .float) (.fp .float)
    2 3 1 4 4 4 1 1 4 1 1 false tMul tAdd (fun _ _ v => some v) (Val.ofFloat .float 0)
    (Float.foldTree id 4) (tMem 1065353216).blocks (tMem 1065353216).blocks = true := by
  decide +kernel

/-- At the lane-tree order the destination `1` is refused. -/
theorem treeLaneOne : Spec.gemmTreeAt Kernels.vadd.prog.layout (.fp .float) (.fp .float)
    (.fp .float) 2 3 1 4 4 4 1 1 4 1 1 false tMul tAdd (fun _ _ v => some v)
    (Val.ofFloat .float 0) (Float.laneTree 1 4) (tMem 1065353216).blocks
    (tMem 1065353216).blocks = false := by
  decide +kernel

/-- The batched form at one batch and no offset holds at the destination `2`. -/
theorem treeBatch : Spec.bmmTreeAt Kernels.vadd.prog.layout (.fp .float) (.fp .float)
    (.fp .float) 2 3 1 4 4 4 1 1 4 1 1 false tMul tAdd (fun _ _ _ v => some v)
    (Val.ofFloat .float 0) (Float.laneTree 1 4) 1 (fun _ _ => 0) (tMem 1073741824).blocks
    (tMem 1073741824).blocks = true := by
  decide +kernel

end MojoProofTest.SpecGemmTree
