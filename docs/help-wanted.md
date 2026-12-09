# Help wanted: Modular kernels to try now

Nine small kernels of Modular's MAX library (modular/modular at `483e1348`) that you, or your
coding agent, can work on today. Each one's compiled LLVM IR is in the corpus under
`tests/sweep/483e1348/`, and for each one the spec-free command `mojo_safe` already runs: with no
specification and no proof line it proves that the kernel is safe (no undefined behaviour, no data
race, one result whatever the schedule) wherever its admission holds, and for seven of them it
decides the admission at one small launch given here. What is left for each is a proof that the
kernel computes its specification, and, for 5, its check at a launch its own Modular test makes
(2, 3, 6, 8 and 9 have it; the tests of 1, 4 and 7 never launch them). The blocks below are
checked on every build of the tests (`MojoProofTest/HelpWanted.lean` holds them all; the bitonic
step's are in `MojoProofTest/SweepSafe.lean`).

None of these kernels is on the coverage page or among the sweep's proved rows (docs/proved.md).

## What runs today, and what it covers

- `mojo_safe k := ir.prog ir.fn_0` proves `k.safe`: for every launch, arguments and memory whose
  pointer bytes name known blocks, `Kernel.Safe` holds **where the admission `Kernel.Admits`
  holds** (`Kernel.admitsWalk` at a fuel for a kernel with a loop). The admission is decided one
  launch at a time: `k.safe` does not say which launches pass.
- With an `at L args m Kernel.SepChoice (fun _ _ => 0) …` clause it also decides the admission
  by evaluation at that one launch `L`, arguments `args` and memory `m`, at the separating address
  choice and the oracle 0, and proves `k.safe_at` there. On the footprint's route (where
  `Kernel.footRoute` passes: cumsum's entry) it evaluates the footprint's launch test and
  `Kernel.Foot.pre?` instead, and `k.safe_at` is the family `k.fam`'s instance. The launches
  below are small ones chosen by hand: each covers that one launch, not its test's launch or data.
  Change the grid, the block, the integers or the cells and run it again; a launch where the check
  fails is refused with the obligation that fails (set_buffer_lengths_to_zero's entry shows one).
- docs/tactics.md (`mojo_safe`) is the command's reference and docs/proofs/safe.md says what is
  proved and what is not.

## What counts

- **With a specification (the coverage page):** a kernel counts when a theorem about it fixes
  every cell of its output tensor at every active element (below the count and inside the
  launch), a soundness term of kind `correct`, and has a witness: a theorem the Lean kernel
  checked that applies it at one launch, arguments, memory and choice with the address check
  ([proofs/safe.md](proofs/safe.md), "The sweep's counts", on roadmap/llvm-ir/kinds.tsv). The
  theorem can come from `mojo_kernel` or be proved by hand (GEMV's `GemvDet.kernel_cells` is
  hand-written).
  docs/new-kernel.md has the steps. `mojo_kernel` generates the whole proof only for binary
  elementwise kernels (`map2`), and none of the nine has that shape. The library's
  `Kernel.sound_mapNWith` (MojoProof/Sym/Kernel.lean) gives the kernel theorem from a per-thread
  premise that you prove, for kernels whose parameters are `byval` buffer structs of one type (none
  is fine), passed with one layout value `z` beside their pointers, followed by any parameters that
  are not `byval`, each with an argument that its attributes take to one fixed value on every
  memory (its `withAttrs` premise); the entries say which kernels fit it.
  For a kernel outside that shape no library theorem has its parameters yet, so the kernel theorem
  would have to be proved first.
- **Without a specification (the sweep):** a kernel counts only once the sweep's witness step
  reads the launch its Modular test makes and the check passes there (docs/proofs/safe.md,
  section "The sweep", step 5). A block at the test's own sizes that you read off the test by hand
  is still a launch chosen by hand: it shows that the check passes there, but it does not count.
  Each entry says where the witness step stops on its test today: the source reader's
  limits (scripts/sweep_*.py) at its last run (checker revision `2a84196d56804f74`, reader
  revision `305e3946923b601f`), not the kernel's.

## How to run one

Build the two modules once (the first build takes a while; `lake exe cache get` fetches Mathlib):

```sh
lake exe cache get
lake build MojoProof.Kernels.SafeCmd MojoProof.Kernels.Witness
```

Make a file `Try.lean` at the repository's root with this header, followed by the entry's block:

```lean
import MojoProof.Kernels.SafeCmd
import MojoProof.Kernels.Witness

open MojoProof MojoProof.LLVM MojoProof.Sem MojoProof.Sym
```

Then run it from the root:

```sh
lake env lean Try.lean
```

Each block ends with `#print axioms`. When the check passes, `lean` prints
`'k.safe_at' depends on axioms: [propext, Classical.choice, Quot.sound]` (or `'k.safe' …`), Lean's
three standard axioms, and exits 0. A failing admission prints
`mojo_safe: the admission does not hold at …` with the first obligation left, and exits 1. Each
block took 10 to 21 s and at most 4.3 GiB of memory on our machine. To check every block on this
page at once, with its expected output pinned by `#guard_msgs`, run
`lake build MojoProofTest.HelpWanted MojoProofTest.SweepSafe` (some run there on the library's imports of
the same files).

In the blocks, `Witness.ptr b` is a pointer to offset 0 of block `b`, `Witness.int w v` an
integer of `w` bits, and `Witness.mem ir.prog.layout [(width, cells), …]` the memory whose
`i`-th buffer, of `width`-byte cells, is block `i + 1` (MojoProof/Kernels/Witness.lean).

## The kernels

| # | Kernel (max/kernels/src/…) | What it does | Proved today | Specification (TorchLean) |
|---|---|---|---|---|
| 1 | `set_buffer_lengths_to_zero` (nn/attention/gpu/mla.mojo:6017) | stores 0 in one cell | `safe`, `safe_at`, `Kernels.setBuf_safe` | `zeros` |
| 2 | `_cumsum_row_chain_clear_kernel` (nn/cumsum.mojo:608) | zeroes cell `i` for each launched x-index `i < count` | `safe`, `safe_at`, the family `Kernels.cumsumClear_safe` | `zeros` |
| 3 | `_transpose_qrscf_to_nk` (nn/conv/gpu/im2col_matmul_3d.mojo:178) | a 3-D conv filter's transpose | `safe`, the family `Kernels.qrscfNk_safe` | `permute`, `reshape` |
| 4 | `_fcrs_to_krsc` (nn/conv/gpu/nvidia/cudnn_filter.mojo:41) | a conv filter's transpose | `safe`, `safe_at`, the family `Kernels.fcrs_safe` | `permute` |
| 5 | `_remap` (nn/indexer_candidates.mojo:227) | remaps column indices to local tokens | `safe`, `safe_at` | `gather`, `select` |
| 6 | `_repeat_interleave_emit_kernel` (nn/repeat_interleave.mojo:231) | copies by an offset map | `safe`, `safe_at` | `gather` |
| 7 | `_transpose_filter_to_nk` (nn/conv/gpu/im2col_matmul_2d.mojo:351) | a filter's transpose, zero-padded | `safe`, `safe_at` | `permute`, `pad` |
| 8 | `_cumsum_serial_kernel` (nn/cumsum.mojo:867) | one line's running sum, in a loop | `safe` (walk mode), `safe_at` | `cumsum` |
| 9 | `bitonic_global_step` (nn/argsort.mojo:341) | one compare-exchange step of a bitonic sort | `safe`, `safe_at`, `Kernels.bitonicT_safe` | none for one step |

The TorchLean operations are at TorchLean v1.5, the version docs/DEPENDENCIES.md lists:
`zeros` TorchLean/Tensor/OfFn.lean:37, `permute` TorchLean/Tensor/Movement.lean:405, `pad`
Movement.lean:654, `gather` Movement.lean:999, `reshape` TorchLean/Tensor/Conversion.lean:147,
`cumsum` TorchLean/Tensor/Cumulative.lean:58, `select` TorchLean/Tensor/Elementwise.lean:262 and
`sort` TorchLean/Tensor/Sort.lean:81.

### 1. `set_buffer_lengths_to_zero`

- **Source:** max/kernels/src/nn/attention/gpu/mla.mojo:6017. It stores the `i32` 0 at cell 0 of
  its one-cell buffer.
- **Compiled file:** `tests/sweep/483e1348/test_mla_prefill_plan_chunk_overflow_nn_attention_gpu_mla_set_buf6A6A6A6A6A6A6A6A_ebe44f31e66accaa.nvptx.ll`.
- **Specification:** `zeros` at shape `[1]`.
- **Proof path:** `Kernels.setBuf_safe` (docs/proved.md), at one thread.
- **Its test never launches it:** the launch is in mla.mojo's `if batch_size == 0:` branch
  (mla.mojo:6097, one thread at 6099-6104), and the test's `batch_size` is 2
  (max/kernels/test/gpu/nn/test_mla_prefill_plan_chunk_overflow.mojo:56), so it takes
  mla.mojo:6095's branch.

```lean
set_option mojo_import.root "tests/sweep" in
mojo_import "483e1348/test_mla_prefill_plan_chunk_overflow_nn_attention_gpu_mla_set_buf6A6A6A6A6A6A6A6A_ebe44f31e66accaa.nvptx.ll" as ir

-- one block of one thread, the buffer of one cell (holding 7) in block 1
mojo_safe k := ir.prog ir.fn_0
  at (launch2 1 1 1 1) [.agg [Witness.ptr 1, .agg [.agg [.agg []], .agg [.agg []]]]]
    (Witness.mem ir.prog.layout [(4, [7])])
    Kernel.SepChoice (fun _ _ => 0) (Witness.mem_bytesIn _ _) (Witness.mem_free _ _)

#print axioms k.safe_at
```

At `(launch2 1 1 2 1)`, two threads, the command refuses: both threads store cell 0, so the
admission does not hold (`race freedom: the trace of the threads, run in turn, has a data race`).

### 2. `_cumsum_row_chain_clear_kernel`

- **Source:** max/kernels/src/nn/cumsum.mojo:608. Thread `i` stores the `u64` 0 at cell `i` for
  `i < count`.
- **Compiled file:** `tests/sweep/483e1348/test_cumsum_gpu_cumsum_row_chain_clear_f8baf2a1.nvptx.ll`.
- **Specification:** the first `min count X` cells are zeros, `X` the launch's x-extent
  `grid.x * block.x`, and the cells after them are unchanged, at a launch one-dimensional in x:
  a thread stores cell `ctaid.x * ntid.x + tid.x` (the compiled file's :10-:17) if it is below
  `count` (:20) and reads no y or z index, so at grid `(1, 2, 1)`, block `(1, 1, 1)` and
  `count = 2` both threads store cell 0 (a race) and neither stores cell 1. It is `zeros [count]`
  on the first `count` cells only when `X` is at least `count` (at one thread and `count = 2`,
  cell 1 is unchanged).
- **Proof path:** a buffer struct, then an `i32`, so `Kernel.sound_mapNWith` fits it; its
  per-thread premise is yours to prove.
- **At its test's launch:** `Kernels.cumsumClear_safe` (MojoProof/Kernels/CumsumFoot.lean) covers
  it (MojoProofTest/CumsumFoot.lean's `safe3`). The witness step stops at `IndexList[1](13)`
  (max/kernels/test/gpu/nn/test_cumsum_gpu.mojo:120) and `_check_shapes` (:167), so the sweep
  credits no row.

```lean
set_option mojo_import.root "tests/sweep" in
mojo_import "483e1348/test_cumsum_gpu_cumsum_row_chain_clear_f8baf2a1.nvptx.ll" as ir

-- two blocks of 5 threads, ten 8-byte cells (each 1) in block 1, count 10
mojo_safe k := ir.prog ir.fn_0
  at (launch2 2 1 5 1) [.agg [Witness.ptr 1, .agg [.agg [Witness.int 64 10], .agg [.agg []]]],
    Witness.int 32 10]
    (Witness.mem ir.prog.layout [(8, List.replicate 10 1)])
    Kernel.SepChoice (fun _ _ => 0) (Witness.mem_bytesIn _ _) (Witness.mem_free _ _)

#print axioms k.safe_at
```

### 3. `_transpose_qrscf_to_nk`

- **Source:** max/kernels/src/nn/conv/gpu/im2col_matmul_3d.mojo:178, at a static filter of
  221,184 `bfloat16` cells. Thread `t < 221184` copies one filter cell to cell `t` of the
  destination.
- **Compiled file:** `tests/sweep/483e1348/test_conv_gpu_conv3d_transpose_qrscf_to_nk_bfloat16_4a6ca6ec.nvptx.ll`.
- **Specification:** `permute` of the `[Q, R, S, C, F]` filter to `[F, Q, R, S, C]`, then
  `reshape` to `[F, Q * R * S * C]`.
- **Proof path:** a buffer struct, then a plain pointer (`ptr noundef`), so
  `Kernel.sound_mapNWith` fits it, with the pointer in its suffix; its per-thread premise is yours
  to prove.
- **Footprint:** `Kernel.footOf` accepts the compiled file: the source read at the bound 221183
  of its index (`Kernel.idxUb`; extent `(221183 + 1) * 2` bytes, never written), the destination
  written at the guard's 221184 cells. Its family is `Kernels.qrscfNk_safe`
  (MojoProof/Kernels/QrscfFoot.lean).
- **At its test's launch:** `Kernels.qrscfNk_safe` covers it at 864 blocks of 256 threads
  (MojoProofTest/QrscfFoot.lean's `qSafe`). The witness step stops at the test's own
  `test_conv3d_gpu` (max/kernels/test/gpu/nn/test_conv_gpu.mojo:1004), a call of unknown completion.

```lean
set_option mojo_import.root "tests/sweep" in
mojo_import "483e1348/test_conv_gpu_conv3d_transpose_qrscf_to_nk_bfloat16_4a6ca6ec.nvptx.ll" as ir

mojo_safe k := ir.prog ir.fn_0

#print axioms k.safe
```

### 4. `_fcrs_to_krsc`

- **Source:** max/kernels/src/nn/conv/gpu/nvidia/cudnn_filter.mojo:41, at width 1. Thread
  `t < vectors`, with `t = f * channels * taps + tap * channels + c`, copies the source cell
  `f * channels * taps + c * taps + tap` to cell `t`.
- **Compiled file:** `tests/sweep/483e1348/test_conv2d_sm100_column_cudnn_filter_fcrs_to_krsc_float32_1_6e66d10b.nvptx.ll`.
- **Specification:** `permute` of `[F, C, R * S]` to `[F, R * S, C]`.
- **Proof path:** two buffer structs of one type, then three `i32`s, so `Kernel.sound_mapNWith`
  fits it, but only at launches where the two structs carry one layout value (its `z`). The test's
  two tensors have different shapes, so the test's launch needs that theorem with a layout value
  per struct.
- **At its test's launch:** none of the five tests that compile it launches it. The dispatcher
  (cudnn_filter.mojo:140-204) takes the row kernel `_fcrs_to_krsc_row` whenever one filter row,
  `channels * taps` cells, fits in 48 KiB of shared memory, and every problem of
  max/kernels/test/gpu/nn/test_conv2d_sm100_column.mojo (:465-489) has rows of at most 6,912
  bytes (192 channels, 3 × 3 taps, `float32`), of the four others at most 2,352
  (test_conv2d_sm100_patch.mojo:270). The row kernel is not in the corpus.

```lean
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

#print axioms k.safe_at
```

### 5. `_remap`

- **Source:** max/kernels/src/nn/indexer_candidates.mojo:227, at `block_kv = 8`. Thread
  `i < count` of row `block_idx.y` loads the column `columns[i]` and stores at `output[i]` its
  local token, `(blocks[column / 8] - starts[0] / 8) * 8 + column % 8` (each in the row), if
  `0 <= column < width`, and -1 otherwise.
- **Compiled file:** `tests/sweep/483e1348/test_indexer_candidates_indexer_remap_b8_048677ff.nvptx.ll`.
- **Specification:** no single operation: a `gather` of the row's `blocks` at `column / 8`,
  integer arithmetic, and a `select` with -1.
- **Proof path:** four plain pointers, then six `i32`s, none `byval`: `Kernel.sound_mapNWith`
  takes all ten as its suffix, with no buffer struct before them; its per-thread premise is yours
  to prove.
- **At its test's launch:** the witness step stops because the launch is under a `for`
  (max/kernels/test/gpu/nn/test_indexer_candidates.mojo:170); `Kernel.footOf` refuses its
  row-strided store.

```lean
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

#print axioms k.safe_at
```

### 6. `_repeat_interleave_emit_kernel`

- **Source:** max/kernels/src/nn/repeat_interleave.mojo:231, at `float32` and
  `BLOCK_SIZE = 256`. Thread `t < outer * out_axis * inner` copies to output cell `t` the input
  cell of its outer and inner positions whose axis position is the offset map's entry for its own.
- **Compiled file:** `tests/sweep/483e1348/test_repeat_interleave_gpu_repeat_interleave_emit_float32_256_038f86d8.nvptx.ll`.
- **Specification:** `gather` along the repeated axis, with the offset map as its indices.
- **Proof path:** buffer structs of two types (the offset map's struct differs), then four `i64`s:
  no library theorem has this parameter shape yet. The footprint reads its guard (the product
  `outer * out_axis * inner`), its floor division's quotient and remainder, its known-false sign
  test and its global index's `sdiv`s (`Kernel.sremBnd`, `Kernel.idxCond`, `Kernel.binOkAt`);
  `Kernel.footOf` refuses its read, whose index adds a loaded map entry (`Kernel.wordW` reads no load).
- **At its test's launch:** `k.safe_at` at `test_repeat_interleave_gpu_tensor_repeats`' launch
  (max/kernels/test/gpu/nn/test_repeat_interleave_gpu.mojo:117-158), one block of 256 threads,
  with its data and the map kernel's result in one modeled allocation (MojoProofTest/RepeatEmit.lean).

```lean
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

#print axioms k.safe_at
```

### 7. `_transpose_filter_to_nk`

- **Source:** max/kernels/src/nn/conv/gpu/im2col_matmul_2d.mojo:351, at `bfloat16` and
  `filter_is_fcrs = False`. Thread `t < F * K_pad` copies one filter cell to cell `t` of
  `[F, K_pad]`, or stores 0 in a padding column (`K = R * S * C` and up).
- **Compiled file:** `tests/sweep/483e1348/test_conv2d_im2col_graph_capture_conv2d_transpose_filter_to_nk_bfloat16_False_32fd60cf.nvptx.ll`.
- **Specification:** `permute` of the `[R, S, C, F]` filter to `[F, R, S, C]`, a `reshape` to
  `[F, K]`, then `pad` with zeros to `[F, K_pad]`, where the filter is read through the compiled
  static strides: cell `(r, s, c, f)` is source cell `r * 20480 + s * 4096 + c * 64 + f`
  computed in `i32` with no overflow flags and then sign-extended (the compiled file's :73-:83),
  so the sum reduced to a signed 32-bit integer, whatever the run-time `R`, `S`, `C` and `F`
  are; it is the sum itself while the sum is below 2^31 (at `r = 2^20` and `s = c = f = 0` the
  sum is `5 * 2^32` and the compiled index is 0). Read as a packed `[R, S, C, F]` tensor it is
  wrong unless those match the strides: at `R = S = F = 1`, `C = 2` and `K_pad = 2`, thread 1
  reads source cell 64, not cell 1.
- **Proof path:** buffer structs of two types, then five `i32`s: no library theorem has this
  parameter shape yet.
- **At its test's launch:** its test never launches it. The one call of
  max/kernels/test/gpu/nn/test_conv2d_im2col_graph_capture.mojo with this filter (:229-231, filter
  `[1, 5, 64, 64]`) fuses the repack: `fuse_ct` holds at compile time and `fuse_transpose` at run
  time (`K_pad * S * C` is 320 · 320 < 2^32), so im2col_matmul_2d.mojo:597-638 is skipped and the
  trailing blocks of `_im2col_nhwc_rows_kernel` repack the filter. The test's other calls fuse the
  repack too or read the filter in place.

```lean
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

#print axioms k.safe_at
```

### 8. `_cumsum_serial_kernel`

- **Source:** max/kernels/src/nn/cumsum.mojo:867, at `float32`, inclusive, forward, with no
  carry. Each thread scans one `[row, :, col]` line in a loop.
- **Compiled file:** `tests/sweep/483e1348/test_cumsum_gpu_cumsum_serial_float32_False_False_False_2b853b00.nvptx.ll`.
- **Specification:** `cumsum` along axis 1 of the `[num_rows, axis_len, stride]` input
  (TorchLean's adds in index order from zero, as the thread does), over FloatLib's floats in the
  kernel's accumulation type, **on a prefix of each launched line**: thread
  `t = ctaid.x * ntid.x + tid.x` (the compiled file's :25-:32) scans the line
  `[t / stride, :, t % stride]` if `t < num_rows * stride` (:35-:37 and :43-:55), the kernel
  clamps its `i32` argument to `[0, axis_len]` and scans only that many cells (:19-:21 and :61),
  and it leaves the rest of each line and every line no thread's `t` names unchanged. Each line
  has one writer only at a launch one-dimensional in x (threads that differ only in y or z have
  one `t`), and every line is scanned only when `grid.x * block.x` is at least
  `num_rows * stride`: at the `[2, 1, 1]` input, argument 1 and one thread, row 1 is untouched.
  The whole-axis `cumsum` needs the argument at least `axis_len` too; at `axis_len = 2` and
  argument 1 the second cell is untouched, whatever the launch.
- **Proof path:** buffer structs of two types, then an `i32`, and a loop: no library theorem has
  this shape yet.
- **At its test's launch:** `k.safe_at` at the `[13]` launch with the test's geometry and logical
  zero-input initialization in one modeled allocation, and at that launch with other data (MojoProofTest/CumsumSerial.lean); not the
  `[9, 4, 5]` and `[37, 63]` launches.

```lean
set_option mojo_import.root "tests/sweep" in
mojo_import "483e1348/test_cumsum_gpu_cumsum_serial_float32_False_False_False_2b853b00.nvptx.ll" as ir

mojo_safe k := ir.prog ir.fn_0 walk 64

#print axioms k.safe
```

### 9. `bitonic_global_step`

- **Source:** max/kernels/src/nn/argsort.mojo:341. Thread `i < n` whose partner
  `p = i xor step` is above it and below `n` compares their values and, if they are out of order
  for the direction bit `i & stage` gives, swaps both the values and the indices.
- **Compiled files:** `tests/sweep/483e1348/test_argsort_bitonic_global_step_True_06300ccc.nvptx.ll`
  (the ascending compare) and `…_False_a4065c82.nvptx.ll`.
- **Specification:** no TorchLean operation is one step. `sort` (and argsort) is the result of the
  whole network, so the step's specification would be the compare-exchange itself.
- **Proof path:** two buffer structs of one type, then three `i32`s, but it stores into both
  buffers, and `Kernel.sound_mapNWith` has one output block. Safety is proved from the footprint at
  every launch of at most 256 threads a block whose arguments and memory meet its
  `Kernel.Foot.Pre` (`Kernels.bitonicF_safe`, `Kernels.bitonicT_safe`,
  MojoProof/Kernels/BitonicFoot.lean); the values (a sort step) are open.
- **At some of its test's launches:** MojoProofTest/BitonicFoot.lean meets those premises at the
  test's launch of 512 cells (2 blocks of 256, `j = 256`, `k = 512`; `safeT`, `safeF`) and its
  three of 1024 (`safeT1024`, `safeF1024`), not yet at the others (`n = 4096`: 16 blocks of
  256 at the same `j`, `k`). The sweep's witness stops at `test_argsort`
  (max/kernels/test/gpu/nn/test_argsort.mojo:135) and `test_argsort_multiblock` (:143), calls of
  unknown completion.
- **Blocks:** `bitonicT` and `bitonicF` in MojoProofTest/SweepSafe.lean (two blocks of 4 threads
  on 8 cells). Run them with `lake build MojoProofTest.SweepSafe`.

## Sending a result

CONTRIBUTING.md says how to build, test and audit a change. A new theorem goes in a test module
under `MojoProofTest/`, with its `#print axioms` pinned by `#guard_msgs`, as in
MojoProofTest/HelpWanted.lean. Say in its docstring whether it covers one launch, a family of
launches or every launch.
