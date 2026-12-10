import MojoProof.Kernels.FootCmd
import MojoProof.Kernels.Vadd

/-!
# The family of repeat_interleave's emit kernel

`mojo_foot` (MojoProof/Kernels/FootCmd.lean) at one sweep kernel whose footprint has a map: the
kernel `_repeat_interleave_emit_kernel` of Modular's max/kernels/src/nn/repeat_interleave.mojo at
commit 483e1348 (its definition at line 231, its launch at lines 420-436), as compiled for the
test max/kernels/test/gpu/nn/test_repeat_interleave_gpu.mojo at `float32` and 256 threads a block
(IR file
tests/sweep/483e1348/test_repeat_interleave_gpu_repeat_interleave_emit_float32_256_038f86d8.nvptx.ll
with SHA-256 `01c1876dbbb4bae7287c77ecb6de1fe1ad2ec06f4c4bd54b14a9f5c42661b9af`). Its parameters are
three read-only `byval` buffer structs, the input (parameter 0), the output (parameter 1) and the
offset map (parameter 2, whose layout holds one run-time extent), and the `i64` arguments in_axis
(parameter 3), out_axis (parameter 4), outer (parameter 5) and inner (parameter 6). Thread `i`
(the global index `ctaid.x * 256 + tid.x`, as an `i64`) returns when `i ≥ outer * out_axis *
inner`; otherwise it loads the map's `i32` entry `e` at `i`'s position on the output axis (`i /
inner` modulo out_axis), loads the input's `float` at `(i / (out_axis * inner) * in_axis + e) *
inner + i mod inner` (`invariant.load`) and stores it at the output's cell `i`.

The input's index adds an entry loaded from the map, so it has a bound only from the map's
entries (`Kernel.idxUbMaps`), and is a word only with the held integer loads read (`Kernel.accOf`,
`Kernel.wordWith`; they are words, `Kernel.Foot.load_ints`): the footprint `Kernel.footOf` gives
has the one map `[(2, .word 3)]` (`Kernel.Foot.maps`), the first of its candidate lists at which
a footprint exists. Its caller's side `Kernel.Foot.Pre` has, with the buffers' and the scalars'
fields, the field `maps` (`Kernel.Foot.Pre.maps`, `Kernel.mapsOk`): the argument of parameter 2
names a block of the memory, and each `i32` cell of that block (four bytes from a multiple of 4
within the block's size) that decodes to a word holds one below the value of parameter 3,
in_axis. A cell that decodes to no word, such as poison bytes, is not constrained, and the field
`data` (`Kernel.Foot.Pre.data`) asks data bytes only through the buffer's extent, which can be
less than the block's size (`Mem.Buffer`). That is the caller's side the source provides: the
offset map kernel it launches first (`_repeat_offset_map_kernel`) writes, at each position of the
output axis, the input axis's index that position repeats, each below in_axis.

* `repeatEmit`: the program (`mojo_import`).
* `repeat_safe`: `Kernel.Safe` for the observation of the blocks at every launch of its
  footprint's launch test (`hL`), every arguments and memory of its caller's side (`hP`,
  `Kernel.Foot.Pre`, the map's field among its fields) and every admission, by `mojo_foot`,
  which adds its paths and their check (`mojo_kernel`, `repeat_safe.covers`), the footprint
  `repeat_safe.foot`, its equation `repeat_safe.foot_eq` and its witness `repeat_safe.wit` (the
  launch test and `Kernel.Foot.Pre` at one thread on zero-initialized buffers of 4, 4 and 0
  bytes). It says nothing of the values stored.

It covers this one specialization's IR (the rank, element type and block size above) at every
launch meeting its premises; another specialization is another IR file. The offset map kernel's
launch and the order of the two launches are not modeled: the map is the caller's side. A caller
at the test's launch is in MojoProofTest/RepeatFoot.lean. It imports MojoProof/Kernels/Vadd.lean
so that vector_addition's intrinsic declarations are named, not redone.
-/

namespace MojoProof.Kernels

open MojoProof.LLVM MojoProof.Sem MojoProof.Sym

set_option mojo_import.root "tests/sweep" in
mojo_import "483e1348/test_repeat_interleave_gpu_repeat_interleave_emit_float32_256_038f86d8.nvptx.ll"
  as repeatEmit

mojo_foot repeat_safe := Kernels.repeatEmit.prog Kernels.repeatEmit.fn_0

end MojoProof.Kernels
