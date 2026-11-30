import MojoProofTest.SweepSafe
import MojoProofTest.Precond

/-!
# The naive matmul kernel safe by walks, at one launch on a separated memory

The spec-free mode by walks (`mojo_safe … walk F`, MojoProof/Sym/Walk.lean) at the naive matmul
kernel `naive` (MojoProofTest/SymPhi.lean), compiled with `fmul contract`, whose `K` loop has no
loop clause here: each thread's path is its walk through the table of the blocks' summaries,
unrolled at the one launch, choice and oracle.

* `xW`, `yW`, `walkAddr`, `memW`, `preW`, `memW_free`: the caller's memory `Mat.mem` for two
  `1 × 768` binary32 inputs, with the output of row stride 50257 at block 1, at alignment 4 and
  addresses `4 (2 ^ 32 + 120000 i)` in both spaces (block 1's 201028 bytes from `2 ^ 34`, block
  2's 3072 from `2 ^ 34 + 480000`, block 3's 3072 from `2 ^ 34 + 960000`: apart, none at 0, and
  above the threads' `byval` copies, which `Kernel.SepChoice` places at `4096 (i + 1)` times
  their alignment for this launch's small indices `i`: a separated memory above the last copy).
  It meets the matmul precondition at `m = n = 1` and `K = 4` (`Mat.pre_mem`), so its pointer
  bytes are known (`preW.closed.bytesIn`), and has no block from its `next` on.
* The inputs and the addresses are chosen for the evaluation, not for the theorem (`naiveT.safe`
  holds at every launch, arguments and memory of its admission). At inputs of `2 × 768` and
  `3 × 768` (MojoProofTest/Precond.lean's `xN`, `yN`: 6144 and 9216 bytes) the kernel's
  evaluation of the walks stops with "deep recursion detected" at the first walked block that
  reads an input (the loop's header after the body), while it passes at 3072 bytes and at input
  blocks of 9216 bytes of `List.replicate`: the depth grows with the cells of the tensors that
  `Mat.mem` (MojoProof/Sem/Precond.lean:510) encodes, whose buffer `Tensor.Rep.ofFn` builds by
  `TorchLean.Storage.ofFn`'s fold of `Array.push`, one `List.concat` per cell, which the kernel
  unfolds down to the first cell. At `1 × 768` the evaluation stays within the limit; with the
  list of the cells as the buffer (`Tensor.Rep.ofArray`) it passes at `2 × 768` and `3 × 768`
  (MojoProofTest/NaiveWalk2.lean).
* `naiveW`: `mojo_safe` with `contract` and the fuel 18 (`3 K + 6` blocks: an in-bounds thread
  walks the blocks 0, 2, 3, then 4, 6, 3 `K` times, then 5, 7, 8) at the launch
  `launch2 1 1 2 3` of one block of 2 × 3 threads (MojoProofTest/KernelXY.lean's `L2x3`, written
  out; thread 0 in bounds, the five others out of bounds), the arguments
  `Mat.args` with `m = n = 1` and `K = 4`, `memW`, the separating choice and the oracle 0. Under
  `mojo_kernel.share` it reuses MojoProofTest/SweepSafe.lean's `naiveT.sums`, `naiveT.table` and
  `naiveT.safe` (the same statements; checked below: `naiveW.table` and `naiveW.safe` are not
  added), so one `safe` stays for the kernel and the fuel, and adds `naiveW.safe_at`,
  `naiveW.apart` and the witness `naiveW.obs`, a theorem with no premise (its statement restated
  below by an `example`).
* The refused twins, each the only test of its refusal: the fuel 17 (one block short of thread
  0's walk: the walks' admission refused, `walkFail`), and the flag off (block `%52`, the loop's
  body, has `fmul contract`: the walk mode's own summary refused, before any table).
-/

namespace MojoProofTest.NaiveWalk

open MojoProof MojoProof.LLVM MojoProof.Sem MojoProof.Sym MojoProofTest.SymPhi TorchLean
  FloatLib.Floats.Formats.BinaryInterchange
open MojoProofTest.Precond MojoProofTest.Kernel
open MojoProofTest.Elementwise (f32)

/-- A `1 × 768` binary32 row whose cells all differ: cell `k` is the word `0x3f800000 + k`. -/
def xW : Tensor (Model FloatTy.float.fmt) [1, 768] :=
  Tensor.Rep.ofFn fun c => f32 (0x3f800000 + c.2.1.val)

/-- A `1 × 768` binary32 row whose cells all differ: cell `k` is the word `0x40000000 + k`. -/
def yW : Tensor (Model FloatTy.float.fmt) [1, 768] :=
  Tensor.Rep.ofFn fun c => f32 (0x40000000 + c.2.1.val)

/-- Block `i + 1`'s address, in units of the alignment 4: `2 ^ 32 + 120000 i`. -/
def walkAddr : Fin 3 → Nat := fun i => 2 ^ 32 + 120000 * i.val

/-- The caller's memory: `Mat.mem` for `xW`, `yW` and an output of row stride 50257 at naive's
layout, binary32 and alignment 4, with block `i + 1` at address `4 (2 ^ 32 + 120000 i)` in
space 1 and in the generic space. -/
def memW : Mem :=
  Mat.mem lN (.fp .float) (Val.ofFloat .float) 4 xW yW 50257 walkAddr walkAddr

/-- **`memW` meets the matmul precondition** at naive's layout, binary32, alignment 4, the output
at block 1, the inputs at blocks 2 and 3, `m = n = 1`, `K = 4` and row strides 768, 768 and
50257 (`Mat.pre_mem`, the address bounds by evaluation). For this one memory. -/
theorem preW : Mat.Pre lN (.fp .float) (Val.ofFloat .float) 4 NaiveSpec.z memW 1 2 3 1 1 4 768
    768 50257 xW yW :=
  Mat.pre_mem (Layout.Codec.float lN .float) (fun _ => trivial) 4 xW yW (by decide) (by decide)
    walkAddr walkAddr (by decide +kernel) (by decide +kernel) (by decide +kernel) rfl

/-- **`memW` has no block from its `next` on** (`Mem.alloc_freeAbove` three times). -/
theorem memW_free : memW.FreeAbove :=
  Mem.alloc_freeAbove (Mem.alloc_freeAbove (Mem.alloc_freeAbove Mem.empty_freeAbove
    _ _ _ _ _ _ _ _ _) _ _ _ _ _ _ _ _ _) _ _ _ _ _ _ _ _ _

set_option mojo_kernel.share true in
mojo_safe naiveW := naive.prog naive.fn_0 contract walk 18
  at (launch2 1 1 2 3) (Mat.args NaiveSpec.z 1 2 3 1 1 4) memW Kernel.SepChoice ω₀
    preW.closed.bytesIn memW_free

/-- error: Unknown identifier `naiveW.table` -/
#guard_msgs in
#check naiveW.table

/-- error: Unknown identifier `naiveW.safe` -/
#guard_msgs in
#check naiveW.safe

/-- `naiveW.obs`'s statement: the launch is valid, and some complete run at the separating
choice and the oracle 0 is observed with blocks that pass the address check. -/
example : (launch2 1 1 2 3).Valid ∧
    ∃ y, Kernel.Obs naive.prog naive.fn_0 (launch2 1 1 2 3)
      (Mat.args NaiveSpec.z 1 2 3 1 1 4) memW (fun m => some m.blocks) Kernel.SepChoice ω₀ y ∧
      Kernel.Apart (fun a => (naive.prog.layout.ptr a).1) y :=
  naiveW.obs

/--
error: mojo_safe: the admission does not hold at (launch2 1 1 2 3): thread 0: its walk from the
entry block reaches no ret within 17 blocks (the fuel), or stops at a branch whose condition is
not a word or at an edge that enters its block other than after its phis (naive.fn_0)
-/
#guard_msgs (whitespace := lax) in
set_option mojo_kernel.share true in
mojo_safe naiveW17 := naive.prog naive.fn_0 contract walk 17
  at (launch2 1 1 2 3) (Mat.args NaiveSpec.z 1 2 3 1 1 4) memW Kernel.SepChoice ω₀
    preW.closed.bytesIn memW_free

/--
error: mojo_safe: block %52 (block 6 of naive.fn_0) is outside the checker's fragment
(naive.fn_0)
-/
#guard_msgs (whitespace := lax) in
mojo_safe naiveWOff := naive.prog naive.fn_0 walk 18

end MojoProofTest.NaiveWalk
