import MojoProof.Kernels
import MojoProof.Kernels.SafeCmd
import MojoProof.Kernels.Witness
import MojoProofTest.SymPhi
import MojoProof.Kernels.CumsumFoot

/-!
# The kernels of docs/help-wanted.md

Each namespace below is one entry of docs/help-wanted.md: a Modular kernel of
tests/sweep/483e1348/ checked by `mojo_safe` (MojoProof/Kernels/SafeCmd.lean) with no
specification. The page shows each namespace's body as the block a contributor runs;
`lake build MojoProofTest` builds this module with every test module, so every block on the page
is checked with the tests. What is proved:

* `k.safe`, for each of the eight kernels: the kernel is safe (`Kernel.Safe`: no undefined
  behaviour, no data race, one result whatever the schedule) at every launch, arguments and memory
  whose pointer bytes name known blocks, **where the admission holds**: `Kernel.Admits`, decided
  only at a given launch (for _cumsum_serial_kernel, which has a loop, `Kernel.admitsWalk` at
  fuel 64). It is a theorem over every launch, conditional on a check that is run at one launch
  at a time; it does not say which launches pass.
* `k.safe_at`, for six of them: the admission decided by evaluation at one small launch, with
  arguments and memory chosen by hand here, at the separating address choice `Kernel.SepChoice`
  and the oracle 0. Each covers that one launch, not the launch the kernel's test makes, and not
  the test's data.
* set_buffer_lengths_to_zero at two threads is refused (both threads store cell 0: a data race);
  its call site launches one thread (grid_dim=1, block_dim=1, mla.mojo:6099-6104), so its check
  at one thread is at that launch's geometry, with a buffer holding 7, not the test's data.

The page's blocks import only MojoProof.Kernels.SafeCmd and MojoProof.Kernels.Witness. This
module also imports MojoProof.Kernels, MojoProof.Kernels.CumsumFoot (whose program ChainClear
names) and MojoProofTest.SymPhi and sets `mojo_kernel.share`, so that a function or block summary
these files have in common with MojoProof.Kernels' `vadd` and `matmul` or MojoProofTest.SymPhi's
`naive` is that earlier definition, not a second one (the audit's `DUPDEF_tests`); the theorems
are the same. `#guard_msgs` pins each theorem's axioms.
None of these theorems is at a test's launch read by the witness step, so none is credited by
the sweep (docs/proofs/safe.md).
-/

open MojoProof MojoProof.LLVM MojoProof.Sem MojoProof.Sym

set_option mojo_kernel.share true

/-! set_buffer_lengths_to_zero (max/kernels/src/nn/attention/gpu/mla.mojo:6017): it stores the
`i32` 0 at cell 0 of its one-cell buffer. -/
namespace MojoProofTest.HelpWanted.SetZero

set_option mojo_import.root "tests/sweep" in
mojo_import "483e1348/test_mla_prefill_plan_chunk_overflow_nn_attention_gpu_mla_set_buf6A6A6A6A6A6A6A6A_ebe44f31e66accaa.nvptx.ll" as ir

-- one block of one thread, the buffer of one cell (holding 7) in block 1
mojo_safe k := ir.prog ir.fn_0
  at (launch2 1 1 1 1) [.agg [Witness.ptr 1, .agg [.agg [.agg []], .agg [.agg []]]]]
    (Witness.mem ir.prog.layout [(4, [7])])
    Kernel.SepChoice (fun _ _ => 0) (Witness.mem_bytesIn _ _) (Witness.mem_free _ _)

/-- info: 'MojoProofTest.HelpWanted.SetZero.k.safe_at' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in
#print axioms k.safe_at

/--
error: mojo_safe: the admission does not hold at (launch2 1 1 2 1): race freedom: the trace of
the threads, run in turn, has a data race (MojoProof.Core.racy) (ir.fn_0)
-/
#guard_msgs (whitespace := lax) in
mojo_safe k2 := ir.prog ir.fn_0
  at (launch2 1 1 2 1) [.agg [Witness.ptr 1, .agg [.agg [.agg []], .agg [.agg []]]]]
    (Witness.mem ir.prog.layout [(4, [7])])
    Kernel.SepChoice (fun _ _ => 0) (Witness.mem_bytesIn _ _) (Witness.mem_free _ _)

end MojoProofTest.HelpWanted.SetZero

/-! _cumsum_row_chain_clear_kernel (max/kernels/src/nn/cumsum.mojo:608): thread `i` stores the
`u64` 0 at cell `i` for `i < count_arg`. -/
namespace MojoProofTest.HelpWanted.ChainClear

-- two blocks of 5 threads, ten 8-byte cells (each 1) in block 1, count 10
mojo_safe k := Kernels.cumsumClear.prog Kernels.cumsumClear.fn_0
  at (launch2 2 1 5 1) [.agg [Witness.ptr 1, .agg [.agg [Witness.int 64 10], .agg [.agg []]]],
    Witness.int 32 10]
    (Witness.mem Kernels.cumsumClear.prog.layout [(8, List.replicate 10 1)])
    Kernel.SepChoice (fun _ _ => 0) (Witness.mem_bytesIn _ _) (Witness.mem_free _ _)

/-- info: 'MojoProofTest.HelpWanted.ChainClear.k.safe_at' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in
#print axioms k.safe_at

end MojoProofTest.HelpWanted.ChainClear

/-! _transpose_qrscf_to_nk (max/kernels/src/nn/conv/gpu/im2col_matmul_3d.mojo:178), at a static
filter of 221,184 `bfloat16` cells: thread `t < 221184` copies one filter cell to cell `t` of the
destination. -/
namespace MojoProofTest.HelpWanted.Qrscf

set_option mojo_import.root "tests/sweep" in
mojo_import "483e1348/test_conv_gpu_conv3d_transpose_qrscf_to_nk_bfloat16_4a6ca6ec.nvptx.ll" as ir

mojo_safe k := ir.prog ir.fn_0

/-- info: 'MojoProofTest.HelpWanted.Qrscf.k.safe' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in
#print axioms k.safe

end MojoProofTest.HelpWanted.Qrscf

/-! _fcrs_to_krsc (max/kernels/src/nn/conv/gpu/nvidia/cudnn_filter.mojo:41), at width = 1:
thread `t < vectors` copies the source cell `f * channels * taps + c * taps + tap` to cell `t`,
where `t = f * channels * taps + tap * channels + c`. -/
namespace MojoProofTest.HelpWanted.Fcrs

set_option mojo_import.root "tests/sweep" in
mojo_import "483e1348/test_conv2d_sm100_column_cudnn_filter_fcrs_to_krsc_float32_1_6e66d10b.nvptx.ll" as ir

/-- A rank-4 buffer struct of block `b` (the kernel reads only its pointer). -/
def buf4 (b : Nat) : Val :=
  .agg [Witness.ptr b, .agg [.agg [Witness.int 64 1, Witness.int 64 2, Witness.int 64 1, Witness.int 64 3],
    .agg [Witness.int 64 6, Witness.int 64 3, Witness.int 64 3, .agg []]]]

-- one block of 6 threads: 6 floats from block 1 to block 2, channels 2, taps 3, vectors 6
mojo_safe k := ir.prog ir.fn_0
  at (launch2 1 1 6 1) [buf4 1, buf4 2, Witness.int 32 2, Witness.int 32 3, Witness.int 32 6]
    (Witness.mem ir.prog.layout [(4, List.range 6), (4, List.replicate 6 0)])
    Kernel.SepChoice (fun _ _ => 0) (Witness.mem_bytesIn _ _) (Witness.mem_free _ _)

/-- info: 'MojoProofTest.HelpWanted.Fcrs.k.safe_at' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in
#print axioms k.safe_at

end MojoProofTest.HelpWanted.Fcrs

/-! _remap (max/kernels/src/nn/indexer_candidates.mojo:227), at block_kv = 8: thread `i < count`
of row block_idx.y loads `columns[i]` and stores the local token of a column below `width`, or
-1, at `output[i]`. -/
namespace MojoProofTest.HelpWanted.Remap

set_option mojo_import.root "tests/sweep" in
mojo_import "483e1348/test_indexer_candidates_indexer_remap_b8_048677ff.nvptx.ll" as ir

-- one block of 4 threads (row 0): columns [0, 1, 2, 3] in block 1 (width 8), blocks [5] in
-- block 2, starts [0] in block 3, the output in block 4, count 4, the strides 4, 1, 1 and 4
mojo_safe k := ir.prog ir.fn_0
  at (launch2 1 1 4 1)
    [Witness.ptr 1, Witness.ptr 2, Witness.ptr 3, Witness.ptr 4, Witness.int 32 4, Witness.int 32 8,
      Witness.int 32 4, Witness.int 32 1, Witness.int 32 1, Witness.int 32 4]
    (Witness.mem ir.prog.layout [(4, [0, 1, 2, 3]), (4, [5]), (4, [0]), (4, List.replicate 4 0)])
    Kernel.SepChoice (fun _ _ => 0) (Witness.mem_bytesIn _ _) (Witness.mem_free _ _)

/-- info: 'MojoProofTest.HelpWanted.Remap.k.safe_at' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in
#print axioms k.safe_at

end MojoProofTest.HelpWanted.Remap

/-! _repeat_interleave_emit_kernel (max/kernels/src/nn/repeat_interleave.mojo:231), at
`float32` and BLOCK_SIZE = 256: thread `t < outer * out_axis * inner` copies the input cell at
the offset map's entry for its axis position to output cell `t`. -/
namespace MojoProofTest.HelpWanted.RepeatEmit

set_option mojo_import.root "tests/sweep" in
mojo_import "483e1348/test_repeat_interleave_gpu_repeat_interleave_emit_float32_256_038f86d8.nvptx.ll" as ir

/-- A buffer struct `{ ptr, { { {} }, { {} } } }` of block `b`. -/
def buf0 (b : Nat) : Val := .agg [Witness.ptr b, .agg [.agg [.agg []], .agg [.agg []]]]

-- one block of 6 threads: input [1, 2, 2] (4 floats) in block 1, output [1, 3, 2] (6 floats) in
-- block 2, the offset map [0, 1, 1] in block 3; in_axis 2, out_axis 3, outer 1, inner 2
mojo_safe k := ir.prog ir.fn_0
  at (launch2 1 1 6 1)
    [buf0 1, buf0 2, .agg [Witness.ptr 3, .agg [.agg [Witness.int 64 3], .agg [.agg []]]],
      Witness.int 64 2, Witness.int 64 3, Witness.int 64 1, Witness.int 64 2]
    (Witness.mem ir.prog.layout [(4, List.range 4), (4, List.replicate 6 0), (4, [0, 1, 1])])
    Kernel.SepChoice (fun _ _ => 0) (Witness.mem_bytesIn _ _) (Witness.mem_free _ _)

/-- info: 'MojoProofTest.HelpWanted.RepeatEmit.k.safe_at' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in
#print axioms k.safe_at

end MojoProofTest.HelpWanted.RepeatEmit

/-! _transpose_filter_to_nk (max/kernels/src/nn/conv/gpu/im2col_matmul_2d.mojo:351), at
`bfloat16` and filter_is_fcrs = False: thread `t < F * K_pad` copies one filter cell to cell `t`
of `[F, K_pad]`, or stores 0 in a padding column (`K = R * S * C` and up). -/
namespace MojoProofTest.HelpWanted.FilterNk

set_option mojo_import.root "tests/sweep" in
mojo_import "483e1348/test_conv2d_im2col_graph_capture_conv2d_transpose_filter_to_nk_bfloat16_False_32fd60cf.nvptx.ll" as ir

-- one block of 4 threads: R = S = C = 1, F = 2, K_pad = 2; the static filter in block 1 (its
-- cells 0 and 1 are read), the destination of 4 cells in block 2
mojo_safe k := ir.prog ir.fn_0
  at (launch2 1 1 4 1)
    [.agg [Witness.ptr 1, .agg [.agg [.agg [], .agg [], .agg [], .agg []], .agg [.agg [], .agg [], .agg [], .agg []]]],
      .agg [Witness.ptr 2, .agg [.agg [Witness.int 64 4, Witness.int 64 1], .agg [Witness.int 64 1, .agg []]]],
      Witness.int 32 1, Witness.int 32 1, Witness.int 32 1, Witness.int 32 2, Witness.int 32 2]
    (Witness.mem ir.prog.layout [(2, [0, 0]), (2, List.replicate 4 0)])
    Kernel.SepChoice (fun _ _ => 0) (Witness.mem_bytesIn _ _) (Witness.mem_free _ _)

/-- info: 'MojoProofTest.HelpWanted.FilterNk.k.safe_at' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in
#print axioms k.safe_at

end MojoProofTest.HelpWanted.FilterNk

/-! _cumsum_serial_kernel (max/kernels/src/nn/cumsum.mojo:867), at `float32`, inclusive, forward,
with no carry: each thread scans one line in a loop, by the mode by walks. -/
namespace MojoProofTest.HelpWanted.Serial

set_option mojo_import.root "tests/sweep" in
mojo_import "483e1348/test_cumsum_gpu_cumsum_serial_float32_False_False_False_2b853b00.nvptx.ll" as ir

mojo_safe k := ir.prog ir.fn_0 walk 64

/-- info: 'MojoProofTest.HelpWanted.Serial.k.safe' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in
#print axioms k.safe

end MojoProofTest.HelpWanted.Serial
