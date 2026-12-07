import MojoProof.Kernels.FootCmd
import MojoProof.Kernels.Vadd

/-!
# The family of conv3d's QRSCF filter transpose

`mojo_foot` (MojoProof/Kernels/FootCmd.lean) at one sweep kernel, in one line: the kernel
`_transpose_qrscf_to_nk` of Modular's max/kernels/src/nn/conv/gpu/im2col_matmul_3d.mojo at commit
483e1348 (its definition at lines 177-213, its launch at lines 380-409), as compiled for the test
max/kernels/test/gpu/nn/test_conv_gpu.mojo at its `bfloat16` filter of static shape
`[3, 1, 1, 192, 384]` (IR file
tests/sweep/483e1348/test_conv_gpu_conv3d_transpose_qrscf_to_nk_bfloat16_4a6ca6ec.nvptx.ll,
SHA-256 `a632e935517f49e61db734dbb10527df498a18a77d8fea0b91caa4275fc3546d`). Its parameters are
the filter, a `byval({ ptr, { { {}, {}, {}, {}, {} }, { {}, {}, {}, {}, {} } } })` struct whose
layout is all static (no runtime field), read-only, and the destination pointer: thread `i` (the
global index `ctaid.x * ntid.x + tid.x`, as an `i64`) returns when `i ≥ 221184` (the filter's
`384 * 576` elements) and otherwise loads the `bfloat` at the filter's cell of `i`'s
`(q, r, s, c, f)` (`invariant.load`) and stores it at the destination's cell `i`. The extents are
literals: both buffers are 442,368 bytes, past the witness's old limit of `2 ^ 16` bytes;
`mojo_foot`'s witness proves its caller's side without reading a byte of them
(`Kernel.Foot.pre?_of_data`, MojoProof/Kernels/WitnessPre.lean).

* `qrscfNk`: the program (`mojo_import`).
* `qrscfNk_safe`: `Kernel.Safe` for the observation of the blocks at every launch of its
  footprint's launch test (`hL`), every arguments and memory of its caller's side (`hP`,
  `Kernel.Foot.Pre`) and every admission, by `mojo_foot`, which adds its paths and their check
  (`mojo_kernel`, `qrscfNk_safe.covers`), the footprint `qrscfNk_safe.foot`, its equation
  `qrscfNk_safe.foot_eq` and its witness `qrscfNk_safe.wit` (the launch test and
  `Kernel.Foot.Pre` at one thread on two blocks of 442,368 zero bytes, the filter's read-only).
  It says nothing of the values stored.

It covers this one specialization's IR (the shape and element type above) at every launch meeting
its premises; another shape or element type is another IR file. The source's launch attribute
`pdl_launch_attributes(PDLLevel.ON)` and its `with PDL()` block are not modeled: the IR, for
sm_80, holds no instruction of them. A caller at the source's launch is in
MojoProofTest/QrscfFoot.lean. It imports MojoProof/Kernels/Vadd.lean so that vector_addition's
three intrinsic declarations are named, not redone.
-/

namespace MojoProof.Kernels

open MojoProof.LLVM MojoProof.Sem MojoProof.Sym

set_option mojo_import.root "tests/sweep" in
mojo_import "483e1348/test_conv_gpu_conv3d_transpose_qrscf_to_nk_bfloat16_4a6ca6ec.nvptx.ll"
  as qrscfNk

mojo_foot qrscfNk_safe := Kernels.qrscfNk.prog Kernels.qrscfNk.fn_0

end MojoProof.Kernels
