import MojoProof.Kernels.FootCmd
import MojoProof.Kernels.Vadd

/-!
# The family of MLA's buffer-lengths reset

`mojo_foot` (MojoProof/Kernels/FootCmd.lean) at one sweep kernel, one line: the kernel
set_buffer_lengths_to_zero, a function of Modular's max/kernels/src/nn/attention/gpu/mla.mojo
at commit 483e1348, as compiled for its test (the IR's source file name,
test_mla_prefill_plan_chunk_overflow in words), at a buffer of one element (IR file
tests/sweep/483e1348/test_mla_prefill_plan_chunk_overflow_nn_attention_gpu_mla_set_buf6A6A6A6A6A6A6A6A_ebe44f31e66accaa.nvptx.ll,
SHA-256 `66c4c04c8b7a032834f55d8b49e528f34d2091dc6def60de48adeed46890627e`). Its one parameter is
a buffer `byval({ ptr, { { {} }, { {} } } })` of `i32` words; the kernel stores the word 0 at the
buffer's pointer, the struct's field 0, with no index (the source's loop over the buffer's static
length, 1 here, unrolled). Its source launches it at one block of one thread (`grid_dim=1`,
`block_dim=1`). `Kernel.footOf` (MojoProof/Kernels/Foot.lean) reads the store, at a pointer the
same at every thread, as an access at the buffer's base (`Kernel.baseAcc`): element 0, of extent
one word, and so its launch test asks a launch of one thread (`Kernel.pathBase`,
`Kernel.footOf_one_written`); a launch of more threads would have each of them store to the same
word.

* `setBuf`: the program (`mojo_import`).
* `setBuf_safe`: `Kernel.Safe` for the observation of the blocks at every launch of the
  footprint's launch test (`hL`), every arguments and memory of its caller's side (`hP`,
  `Kernel.Foot.Pre`) and every admission, by `mojo_foot`, which adds the paths and their check
  (`mojo_kernel`, `.covers`), the footprint `.foot`, its equation `.foot_eq` and its witness
  `.wit`. The footprint: the buffer (parameter 0) written at element 0, one 4-byte word; no
  scalar. It says nothing of the word stored.

One program per file, every launch of one thread; the premises are the footprint's only. It
imports MojoProof/Kernels/Vadd.lean so that vector_addition's exit block summary is named, not
redone.
-/

namespace MojoProof.Kernels

open MojoProof.LLVM MojoProof.Sem MojoProof.Sym

set_option mojo_import.root "tests/sweep" in
mojo_import "483e1348/test_mla_prefill_plan_chunk_overflow_nn_attention_gpu_mla_set_buf6A6A6A6A6A6A6A6A_ebe44f31e66accaa.nvptx.ll" as setBuf

mojo_foot setBuf_safe := Kernels.setBuf.prog Kernels.setBuf.fn_0

end MojoProof.Kernels
