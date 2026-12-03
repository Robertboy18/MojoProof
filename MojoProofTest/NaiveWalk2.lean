import MojoProofTest.NaiveWalk
import MojoProofTest.KernelXY

/-!
# The naive matmul kernel safe by walks at six threads in bounds, on inputs of 1536 and 2304 cells

MojoProofTest/NaiveWalk.lean's walk mode (`mojo_safe … walk F … at …`) at the naive matmul
kernel `naive`, with `fmul contract`, at a launch where every thread computes an output cell, on
inputs past the size at which the kernel's evaluation used to stop.

* `x2`, `y2`: a `2 × 768` and a `3 × 768` binary32 matrix whose cells all differ (6144 and 9216
  bytes), with the words of MojoProofTest/Precond.lean's `xN` and `yN`, each built by
  `Tensor.Rep.ofArray` from the list of its cells in row-major order. Built by `Tensor.Rep.ofFn`,
  as `xN` is, a tensor's buffer is `TorchLean.Storage.ofFn`'s fold of `Array.push`, one
  `List.concat` per cell, so the kernel reaches its first cell through all of them: at 1536 cells
  the evaluation of the walks below stops with "deep recursion detected". With the list of the
  cells as the buffer it passes, `tensorBytes` (MojoProof/Sem/Buffer.lean) unchanged.
* `mem2`, `pre2`, `mem2_free`: the caller's memory `Mat.mem` for `x2`, `y2` and an output of row
  stride 50257 at block 1, at alignment 4 and MojoProofTest/NaiveWalk.lean's addresses
  `walkAddr` in both spaces (block 1's 402056 bytes from `2 ^ 34`, block 2's 6144 from
  `2 ^ 34 + 480000`, block 3's 9216 from `2 ^ 34 + 960000`: apart, none at 0, and above the
  threads' `byval` copies). It meets the matmul precondition at `m = 2`, `n = 3` and `K = 4`
  (`Mat.pre_mem`), so its pointer bytes are known (`pre2.closed.bytesIn`), and has no block from
  its `next` on.
* `naiveW2`: `mojo_safe` with `contract` and the fuel 18 (`3 K + 6` blocks) at the launch
  MojoProofTest/KernelXY.lean's `L2x3` (`launch2 1 1 2 3`, one block of 2 × 3 threads; that
  module imports two other tests only, neither of which imports this one), the arguments
  `Mat.args` with `m = 2`, `n = 3` and `K = 4`, `mem2`, the separating choice and the oracle 0:
  all six threads are in bounds and each walks the 18 blocks that `naiveW`'s thread 0 walks (0,
  2, 3, then 4, 6, 3 four times, then 5, 7, 8). Under `mojo_kernel.share` it reuses
  MojoProofTest/SweepSafe.lean's `naiveT.sums`, `naiveT.table` and `naiveT.safe` (checked below:
  `naiveW2.table` and `naiveW2.safe` are not added) and adds `naiveW2.safe_at`, `naiveW2.apart`
  and the witness `naiveW2.obs`, a theorem with no premise (its statement restated below by an
  `example`). No heartbeat option: the default limit of one declaration bounds the elaborator's
  work and the kernel's steps, not the kernel's allocations in the `decide +kernel` of
  `naiveW2.apart` (MojoProof/Kernels/SafeCmd.lean's module docstring).
-/

namespace MojoProofTest.NaiveWalk2

open MojoProof MojoProof.LLVM MojoProof.Sem MojoProof.Sym MojoProofTest.SymPhi TorchLean
  FloatLib.Floats.Formats.BinaryInterchange
open MojoProofTest.Precond MojoProofTest.Kernel MojoProofTest.NaiveWalk
open MojoProofTest.Elementwise (f32)

/-- A `2 × 768` binary32 matrix whose cells all differ: cell `(r, k)` is the word
`0x3f800000 + 768 r + k`, as in `xN`, with the list of its cells in row-major order as its
buffer. -/
def x2 : Tensor (Model FloatTy.float.fmt) [2, 768] :=
  Tensor.Rep.ofArray
    (List.ofFn (n := Shape.size [2, 768]) fun k => f32 (0x3f800000 + k.val)).toArray
    (by rw [List.size_toArray, List.length_ofFn])

/-- A `3 × 768` binary32 matrix whose cells all differ: cell `(r, k)` is the word
`0x40000000 + 768 r + k`, as in `yN`, with the list of its cells in row-major order as its
buffer. -/
def y2 : Tensor (Model FloatTy.float.fmt) [3, 768] :=
  Tensor.Rep.ofArray
    (List.ofFn (n := Shape.size [3, 768]) fun k => f32 (0x40000000 + k.val)).toArray
    (by rw [List.size_toArray, List.length_ofFn])

/-- The caller's memory: `Mat.mem` for `x2`, `y2` and an output of row stride 50257 at naive's
layout, binary32 and alignment 4, with block `i + 1` at address `4 (2 ^ 32 + 120000 i)` in
space 1 and in the generic space (`walkAddr`). -/
def mem2 : Mem :=
  Mat.mem lN (.fp .float) (Val.ofFloat .float) 4 x2 y2 50257 walkAddr walkAddr

/-- **`mem2` meets the matmul precondition** at naive's layout, binary32, alignment 4, the output
at block 1, the inputs at blocks 2 and 3, `m = 2`, `n = 3`, `K = 4` and row strides 768, 768 and
50257 (`Mat.pre_mem`, the address bounds by evaluation). For this one memory. -/
theorem pre2 : Mat.Pre lN (.fp .float) (Val.ofFloat .float) 4 NaiveSpec.z mem2 1 2 3 2 3 4 768
    768 50257 x2 y2 :=
  Mat.pre_mem (Layout.Codec.float lN .float) (fun _ => trivial) 4 x2 y2 (by decide) (by decide)
    walkAddr walkAddr (by decide +kernel) (by decide +kernel) (by decide +kernel) rfl

/-- **`mem2` has no block from its `next` on** (`Mem.alloc_freeAbove` three times). -/
theorem mem2_free : mem2.FreeAbove :=
  Mem.alloc_freeAbove (Mem.alloc_freeAbove (Mem.alloc_freeAbove Mem.empty_freeAbove
    _ _ _ _ _ _ _ _ _) _ _ _ _ _ _ _ _ _) _ _ _ _ _ _ _ _ _

set_option mojo_kernel.share true in
mojo_safe naiveW2 := naive.prog naive.fn_0 contract walk 18
  at KernelXY.L2x3 (Mat.args NaiveSpec.z 1 2 3 2 3 4) mem2 Kernel.SepChoice ω₀
    pre2.closed.bytesIn mem2_free

/-- error: Unknown identifier `naiveW2.table` -/
#guard_msgs in
#check naiveW2.table

/-- error: Unknown identifier `naiveW2.safe` -/
#guard_msgs in
#check naiveW2.safe

/-- `naiveW2.obs`'s statement: the launch is valid, and some complete run at the separating
choice and the oracle 0 is observed with blocks that pass the address check. -/
example : KernelXY.L2x3.Valid ∧
    ∃ y, Kernel.Obs naive.prog naive.fn_0 KernelXY.L2x3
      (Mat.args NaiveSpec.z 1 2 3 2 3 4) mem2 (fun m => some m.blocks) Kernel.SepChoice ω₀ y ∧
      Kernel.Apart (fun a => (naive.prog.layout.ptr a).1) y :=
  naiveW2.obs

end MojoProofTest.NaiveWalk2
