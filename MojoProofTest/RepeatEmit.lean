import MojoProofTest.HelpWanted

/-!
# _repeat_interleave_emit_kernel at its test's launch

`k.safe_at`: `Kernel.Safe` (no undefined behaviour, no data race, one result whatever the
schedule) of the kernel `_repeat_interleave_emit_kernel`
(max/kernels/src/nn/repeat_interleave.mojo:231 at modular 483e1348, at `float32` and 256 threads a
block; the compiled file
tests/sweep/483e1348/test_repeat_interleave_gpu_repeat_interleave_emit_float32_256_038f86d8.nvptx.ll,
the program `MojoProofTest.HelpWanted.RepeatEmit.ir`) at **one launch, its arguments and its
memory**, at the separating address choice `Kernel.SepChoice` and the oracle 0, by `mojo_safe`
with an `at` clause: the admission is decided by evaluation at that launch. The theorem covers
that one launch; it says nothing of another launch, other arguments or other data. A proof of
this kernel at every launch by `mojo_foot` would supersede it.

The launch is the one max/kernels/test/gpu/nn/test_repeat_interleave_gpu.mojo (at 483e1348) makes
in test_repeat_interleave_gpu_tensor_repeats (:117-:158): the input `[10, 20, 30]`
(`row_major[3]`), the repeats `[2, 0, 3]` (a buffer of 3, so per-element repeats), axis 0 and an
output of 5 (`row_major[5]`). `_repeat_interleave_gpu` (repeat_interleave.mojo:289) collapses the
shapes around the axis to `[1, 3, 1]` and `[1, 5, 1]` (`_collapse_dims_around_axis`, :43; in_axis
3, out_axis 5), skips the scalar-repeats branch (:336, 3 repeats), launches
`_repeat_offset_map_kernel` (:392-:399), which writes the offset map of out_axis `i32` cells,
`[0, 0, 2, 2, 2]` at these repeats, and then this kernel (:420-:436) at grid
`ceildiv(1 * 5 * 1, 256)`, so 1, and block 256, with the input, the output, the map (its one
extent 5 a run-time value) and the `i64` arguments in_axis 3, out_axis 5, outer 1 and inner 1.
Threads 0 to 4 each store one output cell; threads 5 to 255 return.

* The memory: the input's 3 floats (the words of 10, 20 and 30) in block 1, the output's 5 cells
  in block 2, 0 here (the test does not initialize its device buffer, and the kernel reads none
  of its cells), and the map `[0, 0, 2, 2, 2]` in block 3: the map kernel's result, taken as this
  launch's memory (the map kernel's launch and the order of the two launches are not modeled).
  The test's geometry and logical initialization in one modeled allocation (`Kernel.SepChoice`
  places the blocks, the oracle answers 0), not the test's device addresses or buffers.
* The file is this call's: the test file compiled by Mojo 1.3.0.dev2026112705 emits this file
  (the same bytes) and three other `float32` specializations of the kernel, and the test file cut
  to this one test emits six kernel files, this file the only emit specialization among them (the
  others: the offset map kernel and four `elementwise` kernels).

Not here: the rank-2 call test_repeat_interleave_gpu_tensor_repeats_axis1 (:161-:200), whose
specialization (rank-2 layouts) is another file, the `int32` call (:211), and the map kernel.
`#guard_msgs` pins the theorem's axioms.
-/

open MojoProof MojoProof.LLVM MojoProof.Sem MojoProof.Sym MojoProofTest.HelpWanted

set_option mojo_kernel.share true

namespace MojoProofTest.RepeatEmit

open MojoProofTest.HelpWanted.RepeatEmit (buf0)

mojo_safe k := RepeatEmit.ir.prog RepeatEmit.ir.fn_0
  at (launch2 1 1 256 1)
    [buf0 1, buf0 2, .agg [Witness.ptr 3, .agg [.agg [Witness.int 64 5], .agg [.agg []]]],
      Witness.int 64 3, Witness.int 64 5, Witness.int 64 1, Witness.int 64 1]
    (Witness.mem RepeatEmit.ir.prog.layout
      [(4, [1092616192, 1101004800, 1106247680]), (4, List.replicate 5 0), (4, [0, 0, 2, 2, 2])])
    Kernel.SepChoice (fun _ _ => 0) (Witness.mem_bytesIn _ _) (Witness.mem_free _ _)

/-- info: 'MojoProofTest.RepeatEmit.k.safe_at' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in
#print axioms k.safe_at

end MojoProofTest.RepeatEmit
