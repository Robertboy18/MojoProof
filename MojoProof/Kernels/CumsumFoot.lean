import MojoProof.Kernels.FootCmd
import MojoProof.Kernels.Vadd

/-!
# The family of cumsum's mask-clearing kernel

`mojo_foot` (MojoProof/Kernels/FootCmd.lean) at one sweep kernel, in one line: the kernel
`_cumsum_row_chain_clear_kernel` of Modular's max/kernels/src/nn/cumsum.mojo at commit 483e1348 (its
definition at lines 602-618, its launch at lines 1314-1323), as compiled for the test
max/kernels/test/gpu/nn/test_cumsum_gpu.mojo (IR file
tests/sweep/483e1348/test_cumsum_gpu_cumsum_row_chain_clear_f8baf2a1.nvptx.ll, SHA-256
`dd09f5baf19a8347e0b172f0c45c732b6eac3e18a06c9d92f91d0a7d00f34322`). Its parameters are a buffer
`byval({ ptr, { { i64 }, { {} } } })` of masks, element type `uint64` (`i64`; no float), and an
`i32` count: thread `i` (the global index `ctaid.x * ntid.x + tid.x`) stores the 64-bit 0 at cell
`i` when `i < count`. Its entry block computes the cell's address (`getelementptr inbounds i64`)
before the bound check, and only the block the check takes stores through it: `Kernel.footOf`
accepts such an address by `Kernel.gepOk` (MojoProof/Kernels/Foot.lean). Its IR limits a block to
128 threads (`"nvvm.maxntid"="128"`), the source's `_CUMSUM_CHAIN_CLEAR_THREADS`.

* `cumsumClear`: the program (`mojo_import`).
* `cumsumClear_safe`: `Kernel.Safe` for the observation of the blocks at every launch of its
  footprint's launch test (`hL`), every arguments and memory of its caller's side (`hP`,
  `Kernel.Foot.Pre`) and every admission, by `mojo_foot`, which adds its paths and their check
  (`mojo_kernel`, `cumsumClear_safe.covers`), the footprint `cumsumClear_safe.foot`, its
  equation `cumsumClear_safe.foot_eq` and its witness `cumsumClear_safe.wit` (the launch test and
  `Kernel.Foot.Pre` at one thread, no masks and the count 0, by `decide +kernel`). The footprint:
  the masks written, of extent the count times 8 bytes at alignment 8, through a generic pointer
  (address space 0); the count a 32-bit scalar below `2 ^ 31`. It says nothing of the bytes stored.

One program (this IR), every launch; its premises are the footprint's only. A caller at the
source's launch is in MojoProofTest/CumsumFoot.lean. It imports MojoProof/Kernels/Vadd.lean so
that vector_addition's three intrinsic declarations and exit block summary are named, not redone.
-/

namespace MojoProof.Kernels

open MojoProof.LLVM MojoProof.Sem MojoProof.Sym

set_option mojo_import.root "tests/sweep" in
mojo_import "483e1348/test_cumsum_gpu_cumsum_row_chain_clear_f8baf2a1.nvptx.ll" as cumsumClear

mojo_foot cumsumClear_safe := Kernels.cumsumClear.prog Kernels.cumsumClear.fn_0

end MojoProof.Kernels
